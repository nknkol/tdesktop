import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import process from '@ohos.process';
import { BusinessError } from '@kit.BasicServicesKit';
import QAbilityStage from '../qabilitystage/QAbilityStage';
import UIAbility from '@ohos.app.ability.UIAbility';
import Want from '@ohos.app.ability.Want';
import Window from '@ohos.window'
import hilog from '@ohos.hilog';
import qpa from 'libqohos.so';
import entryNativeModule from 'libentry.so';
import {LOG_DOMAIN, LOG_TAG} from '../common/QtAppConstants';
import {LogWindowDebug} from '../common/WindowDebugLog';
import {PlatformBridge, dispatchPlatformCommand} from './PlatformBridge';
import { setArkWebWindowStage } from './QArkWebHost';
import { QStatusBarTray } from './QStatusBarTray';
import { QMediaSession } from './QMediaSession';

interface NotificationActivationEvent {
  version: number;
  type: string;
  sessionId: string;
  peerId: string;
  topicRootId: string;
  monoforumPeerId: string;
  messageId: string;
  actionKind?: string;
  actionId?: string;
  reply?: string;
}

const NOTIFICATION_REPLY_INPUT_KEY: string = 'telegramNotificationReply';

export default class QAbility extends UIAbility {

  private localStorage: LocalStorage | null = null;
  private platformBridge: PlatformBridge | null = null;
  private quitting: boolean = false;
  private windowStage: Window.WindowStage | null = null;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam) {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onCreate()');
    LogWindowDebug('QAbility::onCreate()');
    LogWindowDebug(
      'QAbility::onCreate pid=' + String(process.pid)
        + ' launchReason=' + String(launchParam.launchReason)
        + ' action=' + (want.action ?? '')
        + ' uri=' + (want.uri ?? ''));
    QAbilityStage.initQtAppContextIfNeeded(this.context.getApplicationContext());
    this.platformBridge = new PlatformBridge(this.context);
    QStatusBarTray.get().setContext(this.context);
    QMediaSession.get().setContext(this.context);
    entryNativeModule.registerPlatformHandler((command: string) => {
      dispatchPlatformCommand(command);
    });
    this.platformBridge.ready();
    this.handleUrlScheme(want);
    this.handleSharedFiles(want);
    this.handleNotificationActivation(want);
    qpa.handleAbilityOnCreate(this, want, launchParam);
  }

  onDestroy(): void | Promise<void> {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onDestroy()');
    LogWindowDebug('QAbility::onDestroy()');
    QStatusBarTray.get().release();
    entryNativeModule.unregisterPlatformHandler();
    this.platformBridge?.release();
    this.platformBridge = null;
    return qpa.handleAbilityOnDestroy(this);
  }

  onPrepareToTerminate(): boolean {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onPrepareToTerminate()');
    LogWindowDebug('QAbility::onPrepareToTerminate()');
    return this.requestApplicationQuit();
  }

  onPrepareToTerminateAsync(): Promise<boolean> {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onPrepareToTerminateAsync()');
    LogWindowDebug('QAbility::onPrepareToTerminateAsync()');
    return Promise.resolve(this.requestApplicationQuit());
  }

  private requestApplicationQuit(): boolean {
    if (this.quitting) {
      return false;
    }
    this.quitting = true;
    QStatusBarTray.get().requestQuit();
    return true;
  }

  private applyWindowBackground(): void {
    const windowStage = this.windowStage;
    if (windowStage === null) {
      return;
    }
    try {
      const value: number = this.context.resourceManager.getColorSync(
        $r('app.color.start_window_background').id) >>> 0;
      const red: number = (value >> 16) & 0xFF;
      const green: number = (value >> 8) & 0xFF;
      const blue: number = value & 0xFF;
      const color: string = '#' + red.toString(16).padStart(2, '0')
        + green.toString(16).padStart(2, '0')
        + blue.toString(16).padStart(2, '0');
      windowStage.getMainWindowSync().setWindowBackgroundColor(color);
      LogWindowDebug('QAbility::applyWindowBackground(): ' + color);
    } catch (error) {
      LogWindowDebug('QAbility::applyWindowBackground(): '
        + (error as BusinessError).message);
    }
  }

  onWindowStageCreate(windowStage: Window.WindowStage) {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onWindowStageCreate()');
    LogWindowDebug('QAbility::onWindowStageCreate()');
    this.windowStage = windowStage;
    this.applyWindowBackground();
    entryNativeModule.registerStartingWindowRemover(() => {
      LogWindowDebug('QAbility::removeStartingWindow()');
      windowStage.removeStartingWindow().then(() => {
        LogWindowDebug('QAbility::removeStartingWindow(): done');
      }).catch((error: BusinessError) => {
        LogWindowDebug('QAbility::removeStartingWindow(): ' + error.message);
      });
    });
    windowStage.setWindowRectAutoSave(true).then(() => {
      LogWindowDebug('QAbility::setWindowRectAutoSave(): done');
    }).catch((error: BusinessError) => {
      LogWindowDebug('QAbility::setWindowRectAutoSave(): ' + error.message);
    });
    setArkWebWindowStage(windowStage);
    LogWindowDebug('QAbility::onWindowStageCreate(): before qpa');
    qpa.handleAbilityOnWindowStageCreate(this, windowStage);
    LogWindowDebug('QAbility::onWindowStageCreate(): after qpa');
  }

  onWindowStageRestore(windowStage: Window.WindowStage): void {
    LogWindowDebug('QAbility::onWindowStageRestore()');
    qpa.handleAbilityOnWindowStageRestore(this, windowStage);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onNewWant()');
    LogWindowDebug('QAbility::onNewWant()');
    this.handleUrlScheme(want);
    this.handleSharedFiles(want);
    this.handleNotificationActivation(want);
    qpa.handleAbilityOnNewWant(this, want, launchParam);
  }

  private handleSharedFiles(want: Want): void {
    const action: string = want.action ?? '';
    LogWindowDebug('QAbility::share(): action=' + action
      + ' uri=' + (want.uri ?? ''));
    if (action !== 'ohos.want.action.sendData'
      && action !== 'ohos.want.action.viewData') {
      return;
    }
    const uris: string[] = [];
    const uri: string | undefined = want.uri;
    if (uri !== undefined && uri.startsWith('file://')) {
      uris.push(uri);
    }
    const parameters: Record<string, Object> = want.parameters ?? {};
    const stream: Object[] | undefined =
      parameters['ability.params.stream'] as Object[] | undefined;
    if (stream !== undefined && Array.isArray(stream)) {
      for (const item of stream) {
        const value: string = item as string;
        if (typeof item === 'string' && value.startsWith('file://')) {
          uris.push(value);
        }
      }
    }
    if (uris.length === 0) {
      return;
    }
    LogWindowDebug('QAbility::share(): files=' + String(uris.length));
    this.platformBridge?.handleSharedUris(uris);
  }

  private handleUrlScheme(want: Want): void {
    const uri = want.uri;
    if (typeof uri !== 'string' || uri.length === 0 || uri.length > 8192) {
      return;
    }
    const colon = uri.indexOf(':');
    if (colon <= 0) {
      return;
    }
    const scheme = uri.slice(0, colon).toLowerCase();
    if (scheme !== 'tg' && scheme !== 'telegram' && scheme !== 'tonsite') {
      return;
    }
    LogWindowDebug(`QAbility::urlScheme(): scheme=${scheme}`);
    entryNativeModule.sendPlatformEvent(JSON.stringify({
      version: 1,
      type: 'urlscheme.open',
      url: uri
    }));
  }

  private handleNotificationActivation(want: Want): void {
    const parameters = want.parameters;
    if (!parameters
      || (parameters['telegramNotification'] as string | undefined) !== 'true') {
      LogWindowDebug('QAbility::notificationActivation(): absent');
      return;
    }
    const sessionId = this.identityValue(parameters, 'sessionId', false);
    const peerId = this.identityValue(parameters, 'peerId', false);
    const topicRootId = this.identityValue(parameters, 'topicRootId', true);
    const monoforumPeerId = this.identityValue(parameters, 'monoforumPeerId', true);
    const messageId = this.identityValue(parameters, 'messageId', false);
    if (sessionId === null
      || peerId === null
      || topicRootId === null
      || monoforumPeerId === null
      || messageId === null) {
      LogWindowDebug('QAbility::notificationActivation(): rejected');
      return;
    }
    const actionKind =
      (parameters['telegramActionKind'] as string | undefined) ?? 'activate';
    const event: NotificationActivationEvent = {
      version: 1,
      type: 'notification.activate',
      sessionId,
      peerId,
      topicRootId,
      monoforumPeerId,
      messageId
    };
    if (actionKind === 'reply') {
      const inputKey = parameters['telegramReplyInputKey'];
      const reply = parameters[NOTIFICATION_REPLY_INPUT_KEY];
      if (inputKey !== NOTIFICATION_REPLY_INPUT_KEY
        || typeof reply !== 'string'
        || reply.length === 0
        || reply.length > 4096) {
        const replyLength = typeof reply === 'string' ? reply.length : -1;
        LogWindowDebug(
          `QAbility::notificationActivation(): reply rejected`
          + ` key=${inputKey === NOTIFICATION_REPLY_INPUT_KEY}`
          + ` type=${typeof reply} length=${replyLength}`);
        return;
      }
      event.type = 'notification.reply';
      event.actionKind = 'reply';
      event.actionId = 'reply';
      event.reply = reply;
    } else if (actionKind === 'markAsRead') {
      event.type = 'notification.action';
      event.actionKind = 'markAsRead';
      event.actionId = 'markAsRead';
    } else if (actionKind === 'callback') {
      const actionId = parameters['telegramActionId'];
      if (typeof actionId !== 'string'
        || !/^callbackButton:[0-9]+:[0-9]+$/.test(actionId)
        || actionId.length > 64) {
        LogWindowDebug('QAbility::notificationActivation(): action rejected');
        return;
      }
      event.type = 'notification.action';
      event.actionKind = 'callback';
      event.actionId = actionId;
    } else if (actionKind !== 'activate') {
      LogWindowDebug('QAbility::notificationActivation(): kind rejected');
      return;
    }
    LogWindowDebug(`QAbility::notificationActivation(): accepted ${actionKind}`);
    entryNativeModule.sendPlatformEvent(JSON.stringify(event));
  }

  private identityValue(
    parameters: Record<string, Object>,
    key: string,
    allowZero: boolean
  ): string | null {
    const value = parameters[key];
    if (typeof value !== 'string'
      || value.length === 0
      || value.length > 20
      || !/^[0-9]+$/.test(value)
      || (value.length > 1 && value.startsWith('0'))
      || (!allowZero && value === '0')) {
      return null;
    }
    return value;
  }

  onForeground() {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onForeground()');
    LogWindowDebug('QAbility::onForeground()');
    this.platformBridge?.foreground();
    QStatusBarTray.get().retry();
    qpa.handleAbilityOnForeground(this);
    this.applyWindowBackground();
  }

  onBackground() {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onBackground()');
    LogWindowDebug('QAbility::onBackground()');
    qpa.handleAbilityOnBackground(this);
  }

  onWindowStageDestroy() {
    hilog.info(LOG_DOMAIN, LOG_TAG, 'QAbility::onStageDestroy()');
    LogWindowDebug('QAbility::onStageDestroy()');
    LogWindowDebug('QAbility::onStageDestroy(): before qpa');
    qpa.handleAbilityOnWindowStageDestroy(this);
    LogWindowDebug('QAbility::onStageDestroy(): after qpa');
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult | Promise<AbilityConstant.OnContinueResult> {
    return qpa.handleAbilityOnContinue(this, wantParam);
  }
}
