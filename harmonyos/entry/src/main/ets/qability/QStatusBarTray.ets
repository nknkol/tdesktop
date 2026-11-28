import { common } from '@kit.AbilityKit';
import { BusinessError, emitter } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import process from '@ohos.process';
import { image } from '@kit.ImageKit';
import { display, window } from '@kit.ArkUI';
import { statusBarManager } from '@kit.DeskTopExtensionKit';
import entryNativeModule from 'libentry.so';
import { LogWindowDebug } from '../common/WindowDebugLog';

const TRAY_ICON_VP: number = 24;
const MENU_ICON_VP: number = 18;
const MAX_MENU_ITEMS: number = 20;
const MAX_MENU_TITLE: number = 128;
const MAX_HOVER_LENGTH: number = 100;
const MAX_MENU_ICON_BASE64: number = 96 * 1024;
const PANEL_HEIGHT: number = 1;
const QUIT_FALLBACK_MS: number = 5000;

interface TrayPlatformEvent {
  version: number;
  type: string;
  id?: string;
}

export interface TrayMenuItem {
  id: string;
  title: string;
  iconPng?: string;
}

interface TrayMenuEntry extends statusBarManager.StatusBarMenuItem {
  menuCode?: string;
}

export class QStatusBarTray {
  private static instance: QStatusBarTray | null = null;

  private context: common.UIAbilityContext | null = null;
  private registered: boolean = false;
  private unavailable: boolean = false;
  private registerRequested: boolean = false;
  private title: string = 'Telegram';
  private quitRequested: boolean = false;
  private hover: string = '';
  private items: TrayMenuItem[] = [];
  private menuKey: string = '';
  private iconCache: Map<string, image.PixelMap> = new Map();
  private whiteIcon: image.PixelMap | null = null;
  private blackIcon: image.PixelMap | null = null;

  private readonly iconClickCallback: (event: emitter.EventData) => void =
    (_event: emitter.EventData): void => {
      this.sendEvent(QStatusBarTray.makeEvent('tray.click'));
    };

  private readonly menuClickCallback: (event: emitter.EventData) => void =
    (event: emitter.EventData): void => {
      const match = /"menuCode"\s*:\s*"([^"]+)"/.exec(JSON.stringify(event));
      const code: string = match !== null && match.length > 1 ? match[1] : '';
      if (code.length === 0) {
        LogWindowDebug('QStatusBarTray: menu click without code');
        return;
      }
      const payload: TrayPlatformEvent = {
        version: 1,
        type: 'tray.menu',
        id: code
      };
      this.sendEvent(payload);
    };

  private constructor() {}

  static get(): QStatusBarTray {
    if (QStatusBarTray.instance === null) {
      QStatusBarTray.instance = new QStatusBarTray();
    }
    return QStatusBarTray.instance;
  }

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  release(): void {
    this.remove();
    this.context = null;
  }

  isRegistered(): boolean {
    return this.registered;
  }

  create(title: string): void {
    this.title = title.length > 0 ? title : 'Telegram';
    this.registerRequested = true;
    this.ensureRegistered();
  }

  destroy(): void {
    this.registerRequested = false;
    this.remove();
  }

  async retry(): Promise<void> {
    if (this.registerRequested && !this.registered && !this.unavailable) {
      await this.ensureRegistered();
    }
  }

  async updateMenu(items: TrayMenuItem[]): Promise<void> {
    this.items = items.slice(0, MAX_MENU_ITEMS);
    if (!this.registered) {
      return;
    }
    await this.pushMenu();
  }

  updateHover(text: string): void {
    this.hover = text.length > MAX_HOVER_LENGTH
      ? text.substring(0, MAX_HOVER_LENGTH)
      : text;
    if (!this.registered || this.context === null) {
      return;
    }
    statusBarManager.updateStatusBarHoverTips(this.context, this.hover)
      .catch((error: BusinessError) => {
        LogWindowDebug('QStatusBarTray: hover failed ' + error.message);
      });
  }

  hideToStatusBar(): void {
    const context = this.context;
    LogWindowDebug('QStatusBarTray: hideAbility requested registered='
      + this.registered + ' pid=' + String(process.pid));
    if (context === null || !this.registered) {
      return;
    }
    context.hideAbility().then(() => {
      LogWindowDebug('QStatusBarTray: hideAbility done');
    }).catch((error: BusinessError) => {
      LogWindowDebug(
        `QStatusBarTray: hideAbility failed code=${error.code} message=${error.message}`);
    });
  }

  setWindowBackgroundColor(color: string): void {
    const context = this.context;
    if (context === null || color.length === 0) {
      return;
    }
    window.getLastWindow(context).then((mainWindow: window.Window) => {
      mainWindow.setWindowBackgroundColor(color);
      LogWindowDebug('QStatusBarTray: window background ' + color);
    }).catch((error: BusinessError) => {
      LogWindowDebug('QStatusBarTray: window background failed '
        + error.message);
    });
  }

  requestQuit(): void {
    if (this.quitRequested) {
      return;
    }
    this.quitRequested = true;
    LogWindowDebug('QStatusBarTray: quit requested');
    this.sendEvent(QStatusBarTray.makeEvent('app.quit'));
    setTimeout((): void => {
      LogWindowDebug('QStatusBarTray: quit fallback');
      this.terminate();
    }, QUIT_FALLBACK_MS);
  }

  terminate(): void {
    const context = this.context;
    if (context === null) {
      return;
    }
    context.terminateSelf().then(() => {
      LogWindowDebug('QStatusBarTray: terminateSelf done');
    }).catch((error: BusinessError) => {
      LogWindowDebug(
        `QStatusBarTray: terminateSelf failed code=${error.code} message=${error.message}`);
    });
  }

  showFromStatusBar(): void {
    const context = this.context;
    LogWindowDebug('QStatusBarTray: showAbility requested');
    if (context === null) {
      return;
    }
    context.showAbility().then(() => {
      LogWindowDebug('QStatusBarTray: showAbility done');
    }).catch((error: BusinessError) => {
      LogWindowDebug(
        `QStatusBarTray: showAbility failed code=${error.code} message=${error.message}`);
    });
  }

  private static makeEvent(type: string): TrayPlatformEvent {
    const result: TrayPlatformEvent = { version: 1, type };
    return result;
  }

  private sendEvent(event: TrayPlatformEvent): void {
    try {
      entryNativeModule.sendPlatformEvent(JSON.stringify(event));
    } catch (error) {
      LogWindowDebug('QStatusBarTray: event failed ' + (error as Error).message);
    }
  }

  private async ensureRegistered(): Promise<void> {
    const context = this.context;
    if (context === null || this.registered || this.unavailable) {
      return;
    }
    let supported: boolean = true;
    try {
      supported = await statusBarManager.isStatusBarCapabilitySupported(context);
    } catch (error) {
      LogWindowDebug('QStatusBarTray: capability check failed, assuming supported');
    }
    if (!supported) {
      this.unavailable = true;
      LogWindowDebug('QStatusBarTray: status bar not supported');
      this.sendEvent(QStatusBarTray.makeEvent('tray.unavailable'));
      return;
    }
    try {
      statusBarManager.removeFromStatusBar(context);
    } catch (error) {
    }
    try {
      const icons = await this.loadIcons(context);
      await this.decodeMenuIcons();
      const quickOperation: statusBarManager.QuickOperation = {
        title: this.title,
        height: PANEL_HEIGHT,
        abilityName: ''
      };
      const menus = this.buildMenu();
      const item: statusBarManager.StatusBarItem = {
        icons,
        quickOperation,
        hoverTips: this.hover.length > 0 ? this.hover : this.title
      };
      if (menus.length > 0) {
        item.statusBarGroupMenu = menus;
      }
      statusBarManager.addToStatusBar(context, item);
      statusBarManager.on('statusBarIconClick', this.iconClickCallback);
      statusBarManager.on('rightMenuClick', this.menuClickCallback);
      this.registered = true;
      this.menuKey = this.fingerprint();
      LogWindowDebug('QStatusBarTray: registered');
      this.sendEvent(QStatusBarTray.makeEvent('tray.created'));
    } catch (error) {
      const failure = error as BusinessError;
      LogWindowDebug(
        `QStatusBarTray: add failed code=${failure.code} message=${failure.message}`);
      this.sendEvent(QStatusBarTray.makeEvent('tray.unavailable'));
    }
  }

  private remove(): void {
    const context = this.context;
    if (context === null || !this.registered) {
      return;
    }
    try {
      statusBarManager.off('statusBarIconClick', this.iconClickCallback);
      statusBarManager.off('rightMenuClick', this.menuClickCallback);
      statusBarManager.removeFromStatusBar(context);
    } catch (error) {
      LogWindowDebug('QStatusBarTray: remove failed');
    } finally {
      this.registered = false;
    }
  }

  private fingerprint(): string {
    let result = '';
    for (const item of this.items) {
      result += `${item.id}|${item.title}|${item.iconPng ? item.iconPng.length : 0};`;
    }
    return result;
  }

  private async pushMenu(): Promise<void> {
    const context = this.context;
    if (context === null) {
      return;
    }
    await this.decodeMenuIcons();
    const key = this.fingerprint();
    if (key === this.menuKey) {
      return;
    }
    try {
      statusBarManager.updateStatusBarMenu(context, this.buildMenu());
      this.menuKey = key;
    } catch (error) {
      const failure = error as BusinessError;
      LogWindowDebug(
        `QStatusBarTray: menu failed code=${failure.code} message=${failure.message}`);
    }
  }

  private async decodeMenuIcons(): Promise<void> {
    for (const item of this.items) {
      if (!item.iconPng || this.iconCache.has(item.id)) {
        continue;
      }
      const pixelMap = await this.decodeIcon(item.iconPng, MENU_ICON_VP);
      if (pixelMap !== null) {
        this.iconCache.set(item.id, pixelMap);
      }
    }
    const live: Set<string> = new Set();
    for (const item of this.items) {
      live.add(item.id);
    }
    for (const key of Array.from(this.iconCache.keys())) {
      if (!live.has(key)) {
        this.iconCache.delete(key);
      }
    }
  }

  private buildMenu(): statusBarManager.StatusBarGroupMenu[] {
    const items: TrayMenuEntry[] = [];
    for (const item of this.items) {
      const action: statusBarManager.StatusBarMenuAction = {
        abilityName: 'QAbility',
        notifyOnly: true
      };
      const entry: TrayMenuEntry = {
        title: item.title.substring(0, MAX_MENU_TITLE),
        menuCode: item.id,
        menuAction: action
      };
      const icon = this.iconCache.get(item.id);
      if (icon !== undefined) {
        const itemIcon: statusBarManager.StatusBarItemIcon = {
          white: icon,
          black: icon
        };
        const options: statusBarManager.StatusBarMenuItemOptions = {
          icon: itemIcon
        };
        entry.options = options;
      }
      items.push(entry);
    }
    return items.length > 0 ? [items] : [];
  }

  private async loadIcons(
    context: common.UIAbilityContext
  ): Promise<statusBarManager.StatusBarIcon> {
    if (this.whiteIcon === null || this.blackIcon === null) {
      const density = this.densityPixels();
      const side: number = Math.max(24, Math.round(TRAY_ICON_VP * density));
      this.whiteIcon = await this.loadResource(context, $r('app.media.tray_white').id, side);
      this.blackIcon = await this.loadResource(context, $r('app.media.tray_black').id, side);
    }
    return { white: this.whiteIcon!, black: this.blackIcon! };
  }

  private async loadResource(
    context: common.UIAbilityContext,
    resourceId: number,
    side: number
  ): Promise<image.PixelMap> {
    const buffer: Uint8Array =
      context.resourceManager.getMediaContentSync(resourceId, 120);
    const source: image.ImageSource =
      image.createImageSource(buffer.buffer as ArrayBuffer);
    const options: image.DecodingOptions = {
      desiredSize: { width: side, height: side }
    };
    return source.createPixelMap(options);
  }

  private async decodeIcon(
    base64: string,
    sizeVp: number
  ): Promise<image.PixelMap | null> {
    if (base64.length === 0 || base64.length > MAX_MENU_ICON_BASE64) {
      return null;
    }
    try {
      const bytes: Uint8Array = new util.Base64Helper().decodeSync(base64);
      const source: image.ImageSource =
        image.createImageSource(bytes.buffer as ArrayBuffer);
      const side: number = Math.max(16, Math.round(sizeVp * this.densityPixels()));
      const options: image.DecodingOptions = {
        desiredSize: { width: side, height: side }
      };
      return await source.createPixelMap(options);
    } catch (error) {
      return null;
    }
  }

  private densityPixels(): number {
    try {
      return display.getDefaultDisplaySync().densityPixels;
    } catch (error) {
      return 2;
    }
  }
}
