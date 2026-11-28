import {
  abilityAccessCtrl,
  bundleManager,
  common,
  contextConstant,
  Permissions,
  Want,
  WantAgent,
  wantAgent,
  wantConstant
} from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Environment, fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { notificationManager } from '@kit.NotificationKit';
import hilog from '@ohos.hilog';
import entryNativeModule from 'libentry.so';
import { MediaState, QMediaSession } from './QMediaSession';
import { LOG_DOMAIN, LOG_TAG } from '../common/QtAppConstants';
import { LogWindowDebug } from '../common/WindowDebugLog';
import { QStatusBarTray } from './QStatusBarTray';
import {
  arkWebContentOrNull,
  backArkWeb,
  createArkWeb,
  disposeArkWeb,
  evalArkWeb,
  forwardArkWeb,
  historyArkWeb,
  navigateArkWeb,
  reloadArkWeb,
  respondArkWebDialog,
  setArkWebEmitter
} from './QArkWebHost';

const PROTOCOL_VERSION: number = 1;
const MAX_COMMAND_BYTES: number = 768 * 1024;
const MAX_EVENT_BYTES: number = 16 * 1024;
const MAX_TYPE_LENGTH: number = 64;
const MAX_LABEL_LENGTH: number = 512;
const MAX_TITLE_LENGTH: number = 256;
const MAX_SUBTITLE_LENGTH: number = 256;
const MAX_MESSAGE_LENGTH: number = 4096;
const MAX_ACTION_TEXT_LENGTH: number = 48;
const MAX_ACTIONS: number = 2;
const MAX_OPERATION_ID_LENGTH: number = 20;
const MAX_SYSTEM_ID: number = 0x7FFFFFFF;
const MAX_ACTIVE_NOTIFICATIONS: number = 256;
const MAX_ID_PROBES: number = 64;
const MAX_PENDING_OPERATIONS: number = 128;
const MAX_PUBLISHES_PER_SECOND: number = 8;
const MAX_PUBLISHES_PER_MINUTE: number = 120;
const MAX_AVATAR_PNG_BYTES: number = 144 * 1024;
const MAX_AVATAR_BASE64_BYTES: number = 192 * 1024;
const MAX_ICON_PIXEL_BYTES: number = 192 * 1024;
const MAX_MEDIA_MS: number = 24 * 60 * 60 * 1000;
const MAX_SOUND_WAV_BYTES: number = 256 * 1024;
const MAX_SOUND_BASE64_BYTES: number = 349528;
const MAX_SOUND_CACHE_FILES: number = 32;
const MAX_SOUND_CACHE_BYTES: number = 4 * 1024 * 1024;
const MAX_SOUND_PATH_LENGTH: number = 4096;
const MAX_EXPORT_PATH_LENGTH: number = 4096;
const MAX_EXPORT_NAME_LENGTH: number = 255;
const MAX_PERMISSION_LENGTH: number = 128;
const MAX_MENU_TITLE_LENGTH: number = 128;
const MAX_MENU_ICON_BASE64_LENGTH: number = 96 * 1024;
const MAX_WEBVIEW_URL_LENGTH: number = 8192;
const MAX_WEBVIEW_SCRIPT_LENGTH: number = 256 * 1024;
const EXPORT_BUFFER_BYTES: number = 64 * 1024;
const SOUND_CACHE_DIRECTORY: string = 'notification-sounds-v1';
const APP_PERMISSIONS: string[] = [
  'ohos.permission.CAMERA',
  'ohos.permission.MICROPHONE',
  'ohos.permission.READ_PASTEBOARD',
  'ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY'
];
const TELEGRAM_MARKER: string = 'telegram.desktop.v1';
const MAX_UINT64_DECIMAL: string = '18446744073709551615';
const MAX_INT32_DECIMAL: string = '2147483647';

let nextBridgeGeneration: number = 1;
let activePlatformBridge: PlatformBridge | null = null;

export function dispatchPlatformCommand(serialized: string): void {
  activePlatformBridge?.handle(serialized);
}

interface CommandEnvelope {
  version: number;
  type: string;
  operationId: string;
}

interface NotificationIdentity {
  sessionId: string;
  peerId: string;
  topicRootId: string;
  monoforumPeerId: string;
  messageId: string;
}

interface PublishCommand extends CommandEnvelope, NotificationIdentity {
  type: 'notification.publish';
  id: number;
  label: string;
  appMessageId: string;
  groupName: string;
  title: string;
  subtitle: string;
  message: string;
  silent: boolean;
  actions?: NotificationAction[];
  avatarPng?: string;
  sound?: SoundPayload;
}

type NotificationActionKind = 'reply' | 'markAsRead' | 'callback';

interface NotificationAction {
  kind: NotificationActionKind;
  id: string;
  text: string;
  inputKey?: string;
}

interface SoundPayload {
  cacheKey: string;
  wav?: string;
}

interface CancelCommand extends CommandEnvelope, NotificationIdentity {
  type: 'notification.cancel';
  id: number;
  label: string;
}

type CancelScope = 'topic' | 'sublist' | 'history' | 'session';

interface CancelScopeCommand extends CommandEnvelope {
  type: 'notification.cancelScope';
  scope: CancelScope;
  sessionId: string;
  peerId: string;
  topicRootId: string;
  monoforumPeerId: string;
}

interface CancelAllCommand extends CommandEnvelope {
  type: 'notification.cancelAll';
}

interface BadgeCommand extends CommandEnvelope {
  type: 'badge.set';
  sequence: string;
  count: number;
}

interface PermissionCommand extends CommandEnvelope {
  type: 'permission.request' | 'permission.query';
}

interface OpenSettingsCommand extends CommandEnvelope {
  type: 'notification.openSettings';
}

type AppPermissionKind = 'microphone' | 'camera';

interface OpenPermissionSettingsCommand extends CommandEnvelope {
  type: 'permission.openSettings';
  permission: AppPermissionKind;
}

type ArkWebCommandType = 'webview.create' | 'webview.navigate' | 'webview.eval'
  | 'webview.destroy' | 'webview.reload' | 'webview.back' | 'webview.forward'
  | 'webview.history' | 'webview.dialogAnswer';

interface ArkWebCommand extends CommandEnvelope {
  type: ArkWebCommandType;
  id: number;
  url?: string;
  init?: string;
  requestId?: number;
  accepted?: boolean;
  text?: string;
  isPrompt?: boolean;
}

interface DownloadsCommand extends CommandEnvelope {
  type: 'file.downloads';
}

interface FilePickCommand extends CommandEnvelope {
  type: 'file.pick';
  name: string;
}

interface FileCopyCommand extends CommandEnvelope {
  type: 'file.copy';
  path: string;
  uri: string;
  name: string;
}

interface FileOpenWithCommand extends CommandEnvelope {
  type: 'file.openWith';
  path: string;
  mime: string;
}

interface PermissionsListCommand extends CommandEnvelope {
  type: 'permissions.list';
}

interface PermissionRequestCommand extends CommandEnvelope {
  type: 'permissions.request';
  permission: string;
}

type TrayCommandType = 'tray.create' | 'tray.destroy' | 'tray.menu'
  | 'tray.hover' | 'window.hide' | 'window.show' | 'window.background'
  | 'window.snapshot' | 'app.terminate';

interface TrayCommand {
  version: number;
  type: TrayCommandType;
  title?: string;
  hover?: string;
  color?: string;
  shown?: boolean;
  items?: TrayMenuItemPayload[];
}

interface TrayMenuItemPayload {
  id: string;
  title: string;
  iconPng?: string;
}

type PlatformCommand = PublishCommand | CancelCommand | CancelScopeCommand | CancelAllCommand
  | BadgeCommand | PermissionCommand | OpenSettingsCommand
  | OpenPermissionSettingsCommand | DownloadsCommand | FilePickCommand | FileCopyCommand
  | FileOpenWithCommand
  | PermissionsListCommand | PermissionRequestCommand | ArkWebCommand | TrayCommand
  | MediaUpdateCommand;

interface BridgeReadyEvent {
  version: number;
  type: 'bridge.ready';
  generation: string;
  soundCacheKeys: string[];
}

interface BridgeForegroundEvent {
  version: number;
  type: 'bridge.foreground';
  generation: string;
}

interface DiagnosticEvent {
  version: number;
  type: 'bridge.diagnostic';
  reason: string;
}

interface OperationResultEvent {
  version: number;
  type: 'operation.result';
  operationId: string;
  commandType: string;
  success: boolean;
  errorCode: number;
  actualSystemId?: number;
  downgradeReason?: string;
  soundCacheKey?: string;
  path?: string;
  data?: string;
  uri?: string;
}

interface PermissionStateEvent {
  version: number;
  type: 'permission.state';
  generation: string;
  enabled: boolean;
  reason: string;
}

interface SharedFilesEvent {
  version: number;
  type: 'files.share';
  paths: string[];
}

type PlatformEvent = BridgeReadyEvent | BridgeForegroundEvent | DiagnosticEvent
  | OperationResultEvent | PermissionStateEvent | SharedFilesEvent;

interface MediaUpdateCommand extends MediaState {
  version: number;
  type: 'media.update';
}

interface PermissionStatusEntry {
  id: string;
  granted: boolean;
}

interface AvatarDecodeResult {
  pixelMap?: image.PixelMap;
  downgradeReason?: string;
}

interface SoundPrepareResult {
  uri?: string;
  cacheKey?: string;
  downgradeReason?: string;
}

interface SoundCacheEntry {
  key: string;
  path: string;
  size: number;
  modified: number;
}

interface PermissionRequestResult {
  enabled: boolean;
  errorCode: number;
}

function decimalString(
  object: Record<string, Object>,
  key: string,
  allowZero: boolean
): string | null {
  const value = object[key];
  if (typeof value !== 'string'
    || value.length === 0
    || value.length > MAX_OPERATION_ID_LENGTH
    || !/^[0-9]+$/.test(value)
    || (value.length > 1 && value.startsWith('0'))
    || (value.length === MAX_UINT64_DECIMAL.length
      && value > MAX_UINT64_DECIMAL)
    || (!allowZero && value === '0')) {
    return null;
  }
  return value;
}

function int32DecimalString(
  object: Record<string, Object>,
  key: string,
  allowZero: boolean
): string | null {
  const value = decimalString(object, key, allowZero);
  if (value === null
    || value.length > MAX_INT32_DECIMAL.length
    || (value.length === MAX_INT32_DECIMAL.length
      && value > MAX_INT32_DECIMAL)) {
    return null;
  }
  return value;
}

function decimalGreater(left: string, right: string): boolean {
  return left.length > right.length
    || (left.length === right.length && left > right);
}

function boundedString(
  object: Record<string, Object>,
  key: string,
  maximum: number,
  allowEmpty: boolean
): string | null {
  const value = object[key];
  if (typeof value !== 'string'
    || value.length > maximum
    || (!allowEmpty && value.length === 0)) {
    return null;
  }
  return value;
}

function optionalString(
  object: Record<string, Object>,
  key: string,
  maximum: number
): string | null | undefined {
  return (object[key] === undefined)
    ? undefined
    : boundedString(object, key, maximum, true);
}

function boundedInteger(
  object: Record<string, Object>,
  key: string,
  minimum: number,
  maximum: number
): number | null {
  const value = object[key];
  if (typeof value !== 'number'
    || !Number.isSafeInteger(value)
    || value < minimum
    || value > maximum) {
    return null;
  }
  return value;
}

function boundedBase64(
  object: Record<string, Object>,
  key: string
): string | null | undefined {
  const value = object[key];
  if (value === undefined) {
    return undefined;
  }
  if (typeof value !== 'string'
    || value.length === 0
    || value.length > MAX_AVATAR_BASE64_BYTES
    || value.length % 4 !== 0
    || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(value)) {
    return null;
  }
  return value;
}

function boundedSound(
  object: Record<string, Object>
): SoundPayload | null | undefined {
  const value = object['sound'];
  if (value === undefined) {
    return undefined;
  }
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    return null;
  }
  const sound = value as Record<string, Object>;
  const cacheKey = sound['cacheKey'];
  const wav = sound['wav'];
  if (typeof cacheKey !== 'string'
    || !/^[0-9a-f]{64}$/.test(cacheKey)
    || (wav !== undefined
      && (typeof wav !== 'string'
        || wav.length === 0
        || wav.length > MAX_SOUND_BASE64_BYTES
        || wav.length % 4 !== 0
        || !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/.test(wav)))) {
    return null;
  }
  const result: SoundPayload = { cacheKey };
  if (typeof wav === 'string') {
    result.wav = wav;
  }
  return result;
}

function notificationActions(
  object: Record<string, Object>
): NotificationAction[] | null | undefined {
  const value = object['actions'];
  if (value === undefined) {
    return undefined;
  }
  if (!Array.isArray(value) || value.length === 0 || value.length > MAX_ACTIONS) {
    return null;
  }
  const items: Object[] = value as Object[];
  const result: NotificationAction[] = [];
  for (const item of items) {
    if (typeof item !== 'object' || item === null || Array.isArray(item)) {
      return null;
    }
    const action = item as Record<string, Object>;
    const kind = boundedString(action, 'kind', MAX_TYPE_LENGTH, false);
    const id = boundedString(action, 'id', MAX_TYPE_LENGTH, false);
    const text = boundedString(
      action, 'text', MAX_ACTION_TEXT_LENGTH, false);
    const inputKey = action['inputKey'];
    const callback = typeof id === 'string'
      && /^callbackButton:[0-9]+:[0-9]+$/.test(id);
    if ((kind !== 'reply' && kind !== 'markAsRead' && kind !== 'callback')
      || id === null
      || text === null
      || (kind === 'reply'
        && (id !== 'reply' || inputKey !== 'telegramNotificationReply'))
      || (kind === 'markAsRead'
        && (id !== 'markAsRead' || inputKey !== undefined))
      || (kind === 'callback' && (!callback || inputKey !== undefined))) {
      return null;
    }
    const parsed: NotificationAction = { kind, id, text };
    if (typeof inputKey === 'string') {
      parsed.inputKey = inputKey;
    }
    result.push(parsed);
  }
  return result;
}

function parseIdentity(object: Record<string, Object>): NotificationIdentity | null {
  const sessionId = decimalString(object, 'sessionId', false);
  const peerId = decimalString(object, 'peerId', false);
  const topicRootId = int32DecimalString(object, 'topicRootId', true);
  const monoforumPeerId = decimalString(object, 'monoforumPeerId', true);
  const messageId = int32DecimalString(object, 'messageId', false);
  if (sessionId === null
    || peerId === null
    || topicRootId === null
    || monoforumPeerId === null
    || messageId === null) {
    return null;
  }
  return {
    sessionId,
    peerId,
    topicRootId,
    monoforumPeerId,
    messageId
  };
}

function parseMediaUpdateCommand(
  object: Record<string, Object>,
  version: number
): MediaUpdateCommand | null {
  const title = optionalString(object, 'title', MAX_TITLE_LENGTH);
  const artist = optionalString(object, 'artist', MAX_TITLE_LENGTH);
  const status = optionalString(object, 'status', MAX_TYPE_LENGTH);
  if (title === null || artist === null || status === null) {
    return null;
  }
  return {
    version,
    type: 'media.update',
    enabled: object['enabled'] === true,
    title: title ?? '',
    artist: artist ?? '',
    status: status ?? 'stopped',
    duration: boundedInteger(object, 'duration', 0, MAX_MEDIA_MS) ?? 0,
    position: boundedInteger(object, 'position', 0, MAX_MEDIA_MS) ?? 0,
    next: object['next'] === true,
    previous: object['previous'] === true,
    playPause: object['playPause'] === true,
    stop: object['stop'] === true
  };
}

function parseTrayCommand(
  object: Record<string, Object>,
  version: number,
  type: TrayCommandType
): TrayCommand | null {
  const command: TrayCommand = { version, type };
  if (type === 'tray.create') {
    const title = optionalString(object, 'title', MAX_TITLE_LENGTH);
    if (title === null) {
      return null;
    }
    if (title !== undefined) {
      command.title = title;
    }
  } else if (type === 'window.snapshot') {
    command.shown = object['shown'] === true;
  } else if (type === 'window.background') {
    const color = optionalString(object, 'color', MAX_TITLE_LENGTH);
    if (color === null || color === undefined) {
      return null;
    }
    command.color = color;
  } else if (type === 'tray.hover') {
    const hover = optionalString(object, 'hover', MAX_TITLE_LENGTH);
    if (hover === null || hover === undefined) {
      return null;
    }
    command.hover = hover;
  } else if (type === 'tray.menu') {
    const raw = object['items'];
    if (!Array.isArray(raw)) {
      return null;
    }
    const items: TrayMenuItemPayload[] = [];
    for (const entry of raw as Object[]) {
      if (typeof entry !== 'object' || entry === null) {
        return null;
      }
      const item = entry as Record<string, Object>;
      const id = boundedString(item, 'id', 32, false);
      const title = boundedString(item, 'title', MAX_MENU_TITLE_LENGTH, false);
      if (id === null || title === null) {
        return null;
      }
      const iconPng = optionalString(item, 'iconPng', MAX_MENU_ICON_BASE64_LENGTH);
      if (iconPng === null) {
        return null;
      }
      const parsed: TrayMenuItemPayload = { id, title };
      if (iconPng !== undefined) {
        parsed.iconPng = iconPng;
      }
      items.push(parsed);
    }
    command.items = items;
  }
  return command;
}

function parseCommand(serialized: string): PlatformCommand | null {
  if (serialized.length === 0 || serialized.length > MAX_COMMAND_BYTES) {
    return null;
  }
  let object: Record<string, Object>;
  try {
    const parsed = JSON.parse(serialized) as Object;
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      return null;
    }
    object = parsed as Record<string, Object>;
  } catch (error) {
    return null;
  }
  const version = boundedInteger(
    object,
    'version',
    PROTOCOL_VERSION,
    PROTOCOL_VERSION);
  const type = boundedString(object, 'type', MAX_TYPE_LENGTH, false);
  if (version === null || type === null) {
    return null;
  }
  if (type === 'media.update') {
    return parseMediaUpdateCommand(object, version);
  }
  if (type === 'tray.create' || type === 'tray.destroy'
    || type === 'tray.menu' || type === 'tray.hover'
    || type === 'window.hide' || type === 'window.show'
    || type === 'window.background' || type === 'window.snapshot'
    || type === 'app.terminate') {
    return parseTrayCommand(object, version, type as TrayCommandType);
  }
  const operationId = decimalString(object, 'operationId', false);
  if (operationId === null) {
    return null;
  }
  if (type === 'notification.publish') {
    const id = boundedInteger(object, 'id', 1, MAX_SYSTEM_ID);
    const label = boundedString(object, 'label', MAX_LABEL_LENGTH, false);
    const appMessageId = boundedString(
      object, 'appMessageId', MAX_LABEL_LENGTH, false);
    const groupName = boundedString(
      object, 'groupName', MAX_LABEL_LENGTH, false);
    const title = boundedString(object, 'title', MAX_TITLE_LENGTH, true);
    const subtitle = boundedString(object, 'subtitle', MAX_SUBTITLE_LENGTH, true);
    const message = boundedString(object, 'message', MAX_MESSAGE_LENGTH, true);
    const silent = object['silent'];
    const avatarPng = boundedBase64(object, 'avatarPng');
    const sound = boundedSound(object);
    const actions = notificationActions(object);
    const identity = parseIdentity(object);
    if (id === null
      || label === null
      || appMessageId === null
      || groupName === null
      || title === null
      || subtitle === null
      || message === null
      || typeof silent !== 'boolean'
      || identity === null) {
      LogWindowDebug(
        `PlatformBridge publish validation failed: envelope=${version !== null
          && type !== null && operationId !== null}, id=${id !== null
          }, label=${label !== null}, appMessageId=${appMessageId !== null
          }, group=${groupName !== null}, title=${title !== null
          }, subtitle=${subtitle !== null}, message=${message !== null
          }, silent=${typeof silent === 'boolean'}, identity=${identity !== null}`);
      return null;
    }
    if (avatarPng === null || sound === null || actions === null
      || (silent && sound !== undefined)) {
      LogWindowDebug(
        `PlatformBridge publish optional fields dropped: avatar=${
          avatarPng !== null}, sound=${sound !== null && !silent
          }, actions=${actions !== null}`);
    }
    const command: PublishCommand = {
      version,
      type: 'notification.publish',
      operationId,
      sessionId: identity.sessionId,
      peerId: identity.peerId,
      topicRootId: identity.topicRootId,
      monoforumPeerId: identity.monoforumPeerId,
      messageId: identity.messageId,
      id,
      label,
      appMessageId,
      groupName,
      title,
      subtitle,
      message,
      silent
    };
    if (avatarPng !== undefined && avatarPng !== null) {
      command.avatarPng = avatarPng;
    }
    if (!silent && sound !== undefined && sound !== null) {
      command.sound = sound;
    }
    if (actions !== undefined && actions !== null) {
      command.actions = actions;
    }
    return command;
  }
  if (type === 'notification.cancel') {
    const id = boundedInteger(object, 'id', 1, MAX_SYSTEM_ID);
    const label = boundedString(object, 'label', MAX_LABEL_LENGTH, false);
    const identity = parseIdentity(object);
    if (id === null || label === null || identity === null) {
      return null;
    }
    return {
      version,
      type: 'notification.cancel',
      operationId,
      id,
      label,
      sessionId: identity.sessionId,
      peerId: identity.peerId,
      topicRootId: identity.topicRootId,
      monoforumPeerId: identity.monoforumPeerId,
      messageId: identity.messageId
    };
  }
  if (type === 'notification.cancelScope') {
    const scope = boundedString(object, 'scope', MAX_TYPE_LENGTH, false);
    const sessionId = decimalString(object, 'sessionId', false);
    const peerId = decimalString(object, 'peerId', true);
    const topicRootId = int32DecimalString(object, 'topicRootId', true);
    const monoforumPeerId = decimalString(
      object, 'monoforumPeerId', true);
    if ((scope !== 'topic'
      && scope !== 'sublist'
      && scope !== 'history'
      && scope !== 'session')
      || sessionId === null
      || peerId === null
      || topicRootId === null
      || monoforumPeerId === null
      || (scope !== 'session' && peerId === '0')
      || (scope === 'topic' && topicRootId === '0')
      || (scope === 'sublist' && monoforumPeerId === '0')) {
      return null;
    }
    return {
      version,
      type: 'notification.cancelScope',
      operationId,
      scope,
      sessionId,
      peerId,
      topicRootId,
      monoforumPeerId
    };
  }
  if (type === 'notification.cancelAll') {
    return { version, type: 'notification.cancelAll', operationId };
  }
  if (type === 'badge.set') {
    const sequence = decimalString(object, 'sequence', false);
    const count = boundedInteger(object, 'count', 0, MAX_SYSTEM_ID);
    return sequence === null || count === null
      ? null
      : { version, type: 'badge.set', operationId, sequence, count };
  }
  if (type === 'permission.request' || type === 'permission.query') {
    return { version, type, operationId };
  }
  if (type === 'notification.openSettings') {
    return { version, type: 'notification.openSettings', operationId };
  }
  if (type === 'file.downloads') {
    return { version, type: 'file.downloads', operationId };
  }
  if (type === 'webview.dialogAnswer') {
    const id = boundedInteger(object, 'id', 1, MAX_SYSTEM_ID);
    const requestId = boundedInteger(object, 'requestId', 1, MAX_SYSTEM_ID);
    if (id === null || requestId === null) {
      return null;
    }
    const text = optionalString(object, 'text', MAX_WEBVIEW_SCRIPT_LENGTH);
    if (text === null) {
      return null;
    }
    const command: ArkWebCommand = { version, type, operationId, id };
    command.requestId = requestId;
    command.accepted = object['accepted'] === true;
    command.isPrompt = object['isPrompt'] === true;
    command.text = text;
    return command;
  }
  if (type === 'webview.create' || type === 'webview.navigate'
    || type === 'webview.eval' || type === 'webview.destroy'
    || type === 'webview.reload' || type === 'webview.back'
    || type === 'webview.forward' || type === 'webview.history') {
    const id = boundedInteger(object, 'id', 1, MAX_SYSTEM_ID);
    if (id === null) {
      return null;
    }
    const url = optionalString(object, 'url', MAX_WEBVIEW_URL_LENGTH);
    const init = optionalString(object, 'init', MAX_WEBVIEW_SCRIPT_LENGTH);
    if (url === null || init === null) {
      return null;
    }
    const command: ArkWebCommand = { version, type, operationId, id };
    if (url !== undefined) {
      command.url = url;
    }
    if (init !== undefined) {
      command.init = init;
    }
    return command;
  }
  if (type === 'permissions.list') {
    return { version, type: 'permissions.list', operationId };
  }
  if (type === 'permissions.request') {
    const permission = boundedString(
      object, 'permission', MAX_PERMISSION_LENGTH, false);
    if (permission === null) {
      return null;
    }
    return { version, type: 'permissions.request', operationId, permission };
  }
  if (type === 'file.pick') {
    const name = boundedString(object, 'name', MAX_EXPORT_NAME_LENGTH, false);
    if (name === null) {
      return null;
    }
    return { version, type: 'file.pick', operationId, name };
  }
  if (type === 'file.copy') {
    const path = boundedString(object, 'path', MAX_EXPORT_PATH_LENGTH, false);
    const uri = boundedString(object, 'uri', MAX_EXPORT_PATH_LENGTH, false);
    const name = boundedString(object, 'name', MAX_EXPORT_NAME_LENGTH, false);
    if (path === null || uri === null || name === null) {
      return null;
    }
    return { version, type: 'file.copy', operationId, path, uri, name };
  }
  if (type === 'file.openWith') {
    const path = boundedString(object, 'path', MAX_EXPORT_PATH_LENGTH, false);
    const mime = boundedString(object, 'mime', MAX_EXPORT_NAME_LENGTH, true);
    if (path === null || mime === null) {
      return null;
    }
    return { version, type: 'file.openWith', operationId, path, mime };
  }
  if (type === 'permission.openSettings') {
    const permission = boundedString(
      object, 'permission', MAX_TYPE_LENGTH, false);
    if (permission !== 'microphone' && permission !== 'camera') {
      return null;
    }
    return {
      version,
      type: 'permission.openSettings',
      operationId,
      permission
    };
  }
  return null;
}

function parseRejectedEnvelope(serialized: string): CommandEnvelope | null {
  if (serialized.length === 0 || serialized.length > MAX_COMMAND_BYTES) {
    return null;
  }
  try {
    const parsed = JSON.parse(serialized) as Object;
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
      return null;
    }
    const object = parsed as Record<string, Object>;
    const type = boundedString(object, 'type', MAX_TYPE_LENGTH, false);
    const operationId = decimalString(object, 'operationId', false);
    if (type === null || operationId === null) {
      return null;
    }
    return {
      version: PROTOCOL_VERSION,
      type,
      operationId
    };
  } catch (error) {
    return null;
  }
}

export class PlatformBridge {
  private readonly context: common.UIAbilityContext;
  private readonly generation: string;
  private readonly soundCacheDirectory: string;
  private permissionRequest: Promise<PermissionRequestResult> | null = null;
  private released: boolean = false;
  private pendingOperations: number = 0;
  private publishTimes: number[] = [];
  private mutationQueue: Promise<void> = Promise.resolve();
  private badgeQueue: Promise<void> = Promise.resolve();
  private latestBadgeSequence: string | null = null;
  private failedBadgeCount: number | null = null;
  private badgeUnsupported: boolean = false;
  private accessTokenId: number = -1;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
    this.generation = `${nextBridgeGeneration++}`;
    const applicationContext = context.getApplicationContext();
    applicationContext.area = contextConstant.AreaMode.EL1;
    this.soundCacheDirectory =
      `${applicationContext.filesDir}/${SOUND_CACHE_DIRECTORY}`;
    activePlatformBridge = this;
  }

  ready(): void {
    this.sendEvent({
      version: PROTOCOL_VERSION,
      type: 'bridge.ready',
      generation: this.generation,
      soundCacheKeys: this.soundCacheInventory()
    });
    setArkWebEmitter((event: Record<string, Object>): void => {
      event['version'] = PROTOCOL_VERSION;
      entryNativeModule.sendPlatformEvent(JSON.stringify(event));
    });
  }

  release(): void {
    this.released = true;
    if (activePlatformBridge === this) {
      activePlatformBridge = null;
    }
  }

  async refreshPermission(reason: string): Promise<void> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      this.sendPermission(enabled, reason);
    } catch (error) {
      this.logFailure('permission_refresh', error as Object);
    }
  }

  foreground(): void {
    this.sendEvent({
      version: PROTOCOL_VERSION,
      type: 'bridge.foreground',
      generation: this.generation
    });
    this.refreshPermission('foreground');
  }

  handle(serialized: string): void {
    if (this.released) {
      return;
    }
    const command = parseCommand(serialized);
    if (command === null) {
      const envelope = parseRejectedEnvelope(serialized);
      LogWindowDebug('PlatformBridge notification command rejected');
      if (envelope === null) {
        this.sendDiagnostic('command_rejected');
      } else {
        this.sendResult(envelope, false, 400);
      }
      return;
    }
    if (command.type === 'notification.publish') {
      this.runMutation(command, () => this.publish(command));
    } else if (command.type === 'notification.cancel') {
      this.runMutation(command, () => this.cancel(command));
    } else if (command.type === 'notification.cancelScope') {
      this.runMutation(command, () => this.cancelScope(command));
    } else if (command.type === 'notification.cancelAll') {
      this.runMutation(command, () => this.cancelAll(command));
    } else if (command.type === 'badge.set') {
      this.runBadge(command);
    } else if (command.type === 'permission.request') {
      this.run(command, () => this.requestPermission(command));
    } else if (command.type === 'permission.query') {
      this.run(command, () => this.queryPermission(command, 'query'));
    } else if (command.type === 'notification.openSettings') {
      this.run(command, () => this.openSettings(command));
    } else if (command.type === 'permission.openSettings') {
      this.run(
        command,
        () => this.openPermissionSettings(command));
    } else if (command.type === 'file.downloads') {
      this.run(command, () => this.provideDownloads(command));
    } else if (command.type === 'file.pick') {
      this.run(command, () => this.pickFile(command));
    } else if (command.type === 'file.copy') {
      this.run(command, () => this.copyFile(command));
    } else if (command.type === 'file.openWith') {
      this.run(command, () => this.openWith(command));
    } else if (command.type === 'webview.create'
      || command.type === 'webview.navigate'
      || command.type === 'webview.eval'
      || command.type === 'webview.destroy'
      || command.type === 'webview.reload'
      || command.type === 'webview.back'
      || command.type === 'webview.forward'
      || command.type === 'webview.history') {
      this.run(command, () => this.handleArkWeb(command));
    } else if (command.type === 'permissions.list') {
      this.run(command, () => this.providePermissions(command));
    } else if (command.type === 'permissions.request') {
      this.run(command, () => this.requestAppPermission(command));
    } else if (command.type === 'tray.create') {
      QStatusBarTray.get().create(command.title ?? 'Telegram');
    } else if (command.type === 'tray.destroy') {
      QStatusBarTray.get().destroy();
    } else if (command.type === 'tray.menu') {
      QStatusBarTray.get().updateMenu(command.items ?? []);
    } else if (command.type === 'tray.hover') {
      QStatusBarTray.get().updateHover(command.hover ?? '');
    } else if (command.type === 'window.hide') {
      QStatusBarTray.get().hideToStatusBar();
    } else if (command.type === 'media.update') {
      QMediaSession.get().update(command);
    } else if (command.type === 'window.snapshot') {
      LogWindowDebug('PlatformBridge snapshot: shown=' + String(command.shown === true));
      AppStorage.setOrCreate<boolean>('windowSnapshotVisible', command.shown === true);
    } else if (command.type === 'window.background') {
      QStatusBarTray.get().setWindowBackgroundColor(command.color ?? '');
    } else if (command.type === 'window.show') {
      QStatusBarTray.get().showFromStatusBar();
    } else if (command.type === 'app.terminate') {
      QStatusBarTray.get().terminate();
    }
  }

  private runMutation(
    command: CommandEnvelope,
    operation: () => Promise<void>
  ): void {
    if (this.pendingOperations >= MAX_PENDING_OPERATIONS) {
      this.sendResult(command, false, 429);
      return;
    }
    this.pendingOperations++;
    this.mutationQueue = this.mutationQueue.then(
      operation,
      operation
    ).finally(() => {
      this.pendingOperations--;
    });
  }

  private run(
    command: CommandEnvelope,
    operation: () => Promise<void>
  ): void {
    if (this.pendingOperations >= MAX_PENDING_OPERATIONS) {
      this.sendResult(command, false, 429);
      return;
    }
    this.pendingOperations++;
    operation().finally(() => {
      this.pendingOperations--;
    });
  }

  private runBadge(command: BadgeCommand): void {
    if (this.pendingOperations >= MAX_PENDING_OPERATIONS) {
      this.sendResult(command, false, 429);
      return;
    }
    this.pendingOperations++;
    this.badgeQueue = this.badgeQueue.then(
      () => this.setBadge(command),
      () => this.setBadge(command)
    ).finally(() => {
      this.pendingOperations--;
    });
  }

  private sendEvent(event: PlatformEvent): void {
    if (this.released) {
      return;
    }
    const serialized = JSON.stringify(event);
    if (serialized.length > 0 && serialized.length <= MAX_EVENT_BYTES) {
      entryNativeModule.sendPlatformEvent(serialized);
    }
  }

  private sendDiagnostic(reason: string): void {
    this.sendEvent({
      version: PROTOCOL_VERSION,
      type: 'bridge.diagnostic',
      reason
    });
  }

  private async ensureDownloadsPermission(): Promise<boolean> {
    const permission: Permissions = 'ohos.permission.READ_WRITE_DOWNLOAD_DIRECTORY';
    if (this.permissionGranted(permission)) {
      return true;
    }
    const manager = abilityAccessCtrl.createAtManager();
    try {
      const direct = await manager.requestPermissionsFromUser(
        this.context,
        [permission]);
      hilog.info(
        LOG_DOMAIN,
        LOG_TAG,
        `Downloads permission result: ${JSON.stringify(direct.authResults)}`);
      if (direct.authResults.length > 0 && direct.authResults[0] === 0) {
        return true;
      }
      const settings = await manager.requestPermissionOnSetting(
        this.context,
        [permission]);
      hilog.info(
        LOG_DOMAIN,
        LOG_TAG,
        `Downloads permission settings result: ${JSON.stringify(settings)}`);
      return settings.length > 0 && settings[0] === 0;
    } catch (error) {
      this.logFailure('downloads_permission', error as Object);
      return false;
    }
  }

  private async provideDownloads(command: DownloadsCommand): Promise<void> {
    const granted = await this.ensureDownloadsPermission();
    if (!granted) {
      this.sendResult(command, false, 201);
      return;
    }
    try {
      const base = Environment.getUserDownloadDir();
      if (base.length === 0) {
        this.sendResult(command, false, 202);
        return;
      }
      const directory = base + '/' + this.context.abilityInfo.bundleName;
      if (!fileIo.accessSync(directory)) {
        fileIo.mkdirSync(directory);
      }
      hilog.info(
        LOG_DOMAIN,
        LOG_TAG,
        `Downloads directory resolved: ${directory}`);
      this.sendResult(command, true, 0, undefined, undefined, undefined, directory);
    } catch (error) {
      this.logFailure('downloads_directory', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async pickFile(command: FilePickCommand): Promise<void> {
    LogWindowDebug('PlatformBridge pick: ' + command.name);
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [command.name];
    const documentPicker = new picker.DocumentViewPicker(this.context);
    let uris: Array<string> = [];
    try {
      uris = await documentPicker.save(options);
    } catch (error) {
      this.logFailure('file_pick_picker', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
      return;
    }
    if (uris.length === 0 || uris[0].length === 0) {
      LogWindowDebug('PlatformBridge pick cancelled: ' + command.name);
      this.sendResult(command, false, 499);
      return;
    }
    LogWindowDebug('PlatformBridge pick done: ' + command.name);
    this.sendResult(command, true, 0, undefined, undefined, undefined, undefined, undefined, uris[0]);
  }

  handleSharedUris(uris: string[]): void {
    if (this.released || uris.length === 0) {
      return;
    }
    const directory: string = this.context.cacheDir + '/shared';
    try {
      if (!fileIo.accessSync(directory)) {
        fileIo.mkdirSync(directory, true);
      }
    } catch (error) {
      this.logFailure('file_share_directory', error as Object);
      return;
    }
    const paths: string[] = [];
    for (let i = 0; i < uris.length; ++i) {
      const target: string = directory + '/' + this.sharedFileName(uris[i], i);
      if (this.copyUriToPath(uris[i], target)) {
        paths.push(target);
      }
    }
    if (paths.length === 0) {
      return;
    }
    LogWindowDebug('PlatformBridge share: ' + String(paths.length) + ' file(s)');
    this.sendEvent({
      version: PROTOCOL_VERSION,
      type: 'files.share',
      paths: paths
    });
  }

  private sharedFileName(uri: string, index: number): string {
    const slash: number = uri.lastIndexOf('/');
    let name: string = slash >= 0 ? uri.substring(slash + 1) : '';
    try {
      name = decodeURIComponent(name);
    } catch (error) {
      name = '';
    }
    name = name.replace(/[\\/:*?"<>|]/g, '_');
    if (name.length === 0) {
      name = 'shared-' + String(index);
    }
    return name;
  }

  private copyUriToPath(uri: string, target: string): boolean {
    let source: fileIo.File | undefined = undefined;
    let destination: fileIo.File | undefined = undefined;
    try {
      source = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      destination = fileIo.openSync(
        target,
        fileIo.OpenMode.READ_WRITE
          | fileIo.OpenMode.CREATE
          | fileIo.OpenMode.TRUNC);
      const buffer: ArrayBuffer = new ArrayBuffer(EXPORT_BUFFER_BYTES);
      let read: number = fileIo.readSync(source.fd, buffer);
      while (read > 0) {
        const chunk: ArrayBuffer = read === EXPORT_BUFFER_BYTES
          ? buffer
          : buffer.slice(0, read);
        fileIo.writeSync(destination.fd, chunk);
        read = fileIo.readSync(source.fd, buffer);
      }
      return true;
    } catch (error) {
      this.logFailure('file_share_copy', error as Object);
      return false;
    } finally {
      if (destination !== undefined) {
        fileIo.closeSync(destination);
      }
      if (source !== undefined) {
        fileIo.closeSync(source);
      }
    }
  }

  private async openWith(command: FileOpenWithCommand): Promise<void> {
    let uri: string = '';
    try {
      uri = fileUri.getUriFromPath(command.path);
    } catch (error) {
      this.logFailure('file_open_with_uri', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
      return;
    }
    let type: string = 'general.file';
    try {
      const utd = uniformTypeDescriptor.getUniformDataTypeByMIMEType(command.mime);
      if (typeof utd === 'string' && utd.length > 0) {
        type = utd;
      }
    } catch (error) {
      LogWindowDebug('PlatformBridge openWith: no utd for ' + command.mime);
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      uri: uri,
      type: type,
      flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
        | wantConstant.Flags.FLAG_AUTH_WRITE_URI_PERMISSION
    };
    try {
      await this.context.startAbility(want);
      LogWindowDebug('PlatformBridge openWith: ' + command.path + ' as ' + type);
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('file_open_with', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async copyFile(command: FileCopyCommand): Promise<void> {
    let source: fileIo.File | undefined = undefined;
    let destination: fileIo.File | undefined = undefined;
    try {
      source = fileIo.openSync(command.path, fileIo.OpenMode.READ_ONLY);
      destination = fileIo.openSync(
        command.uri,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      const buffer: ArrayBuffer = new ArrayBuffer(EXPORT_BUFFER_BYTES);
      let read: number = fileIo.readSync(source.fd, buffer);
      while (read > 0) {
        const chunk: ArrayBuffer = read === EXPORT_BUFFER_BYTES
          ? buffer
          : buffer.slice(0, read);
        fileIo.writeSync(destination.fd, chunk);
        read = fileIo.readSync(source.fd, buffer);
      }
      LogWindowDebug('PlatformBridge copy done: ' + command.name);
      this.sendResult(command, true, 0);
    } catch (error) {
      LogWindowDebug(
        'PlatformBridge copy failed: '
          + this.errorCode(error as Object));
      this.logFailure('file_copy', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    } finally {
      if (destination !== undefined) {
        fileIo.closeSync(destination);
      }
      if (source !== undefined) {
        fileIo.closeSync(source);
      }
    }
  }

  private currentTokenId(): number {
    if (this.accessTokenId < 0) {
      try {
        const info = bundleManager.getBundleInfoForSelfSync(
          bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
        this.accessTokenId = info.appInfo.accessTokenId;
      } catch (error) {
        this.logFailure('access_token', error as Object);
        this.accessTokenId = 0;
      }
    }
    return this.accessTokenId;
  }

  private permissionGranted(permission: string): boolean {
    const token = this.currentTokenId();
    if (token <= 0) {
      return false;
    }
    try {
      return abilityAccessCtrl.createAtManager().checkAccessTokenSync(
        token,
        permission as Permissions)
        === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (error) {
      this.logFailure('permission_check', error as Object);
      return false;
    }
  }

  private arkWebEmit(event: Record<string, Object>): void {
    event['version'] = PROTOCOL_VERSION;
    entryNativeModule.sendPlatformEvent(JSON.stringify(event));
  }

  private async handleArkWeb(command: ArkWebCommand): Promise<void> {
    try {
      if (command.type === 'webview.create') {
        const created = createArkWeb(
          command.id,
          command.url ?? '',
          command.init ?? '',
          '#ffffff');
        let handle = 0;
        if (created) {
          const content = arkWebContentOrNull(command.id);
          if (content !== null) {
            const value = entryNativeModule.getContentNodeHandle(content);
            if (typeof value === 'number') {
              handle = value;
            }
          }
        }
        LogWindowDebug(`arkweb create id=${command.id} ok=${created
          } handle=${handle}`);
        this.arkWebEmit({
          'type': 'webview.created',
          'id': command.id,
          'handle': handle
        });
      } else if (command.type === 'webview.navigate') {
        navigateArkWeb(command.id, command.url ?? '');
      } else if (command.type === 'webview.eval') {
        evalArkWeb(command.id, command.url ?? '');
      } else if (command.type === 'webview.reload') {
        reloadArkWeb(command.id);
      } else if (command.type === 'webview.back') {
        backArkWeb(command.id);
      } else if (command.type === 'webview.forward') {
        forwardArkWeb(command.id);
      } else if (command.type === 'webview.history') {
        historyArkWeb(command.id);
      } else if (command.type === 'webview.destroy') {
        disposeArkWeb(command.id);
      } else if (command.type === 'webview.dialogAnswer') {
        respondArkWebDialog(
          command.requestId ?? 0,
          command.accepted === true,
          command.text ?? '',
          command.isPrompt === true);
      }
      this.sendResult(command, true, 0);
    } catch (error) {
      LogWindowDebug('arkweb_command failed: ' + JSON.stringify(error));
      this.logFailure('arkweb_command', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async providePermissions(
    command: PermissionsListCommand
  ): Promise<void> {
    const list: PermissionStatusEntry[] = [];
    for (const permission of APP_PERMISSIONS) {
      list.push({
        id: permission,
        granted: this.permissionGranted(permission)
      });
    }
    this.sendResult(
      command,
      true,
      0,
      undefined,
      undefined,
      undefined,
      undefined,
      JSON.stringify(list));
  }

  private async requestAppPermission(
    command: PermissionRequestCommand
  ): Promise<void> {
    const permission = command.permission;
    if (APP_PERMISSIONS.indexOf(permission) < 0) {
      this.sendResult(command, false, 400);
      return;
    }
    if (this.permissionGranted(permission)) {
      this.sendResult(command, true, 0);
      return;
    }
    const manager = abilityAccessCtrl.createAtManager();
    try {
      const direct = await manager.requestPermissionsFromUser(
        this.context,
        [permission as Permissions]);
      if (direct.authResults.length > 0 && direct.authResults[0] === 0) {
        this.sendResult(command, true, 0);
        return;
      }
      const settings = await manager.requestPermissionOnSetting(
        this.context,
        [permission as Permissions]);
      const granted = settings.length > 0 && settings[0] === 0;
      hilog.info(
        LOG_DOMAIN,
        LOG_TAG,
        `Permission request result: ${permission} ${granted}`);
      this.sendResult(command, granted, granted ? 0 : 201);
    } catch (error) {
      this.logFailure('permission_request', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private sendResult(
    command: CommandEnvelope,
    success: boolean,
    errorCode: number,
    actualSystemId?: number,
    downgradeReason?: string,
    soundCacheKey?: string,
    path?: string,
    data?: string,
    uri?: string
  ): void {
    const event: OperationResultEvent = {
      version: PROTOCOL_VERSION,
      type: 'operation.result',
      operationId: command.operationId,
      commandType: command.type,
      success,
      errorCode
    };
    if (actualSystemId !== undefined) {
      event.actualSystemId = actualSystemId;
    }
    if (downgradeReason !== undefined) {
      event.downgradeReason = downgradeReason;
    }
    if (soundCacheKey !== undefined) {
      event.soundCacheKey = soundCacheKey;
    }
    if (path !== undefined) {
      event.path = path;
    }
    if (data !== undefined) {
      event.data = data;
    }
    if (uri !== undefined) {
      event.uri = uri;
    }
    this.sendEvent(event);
  }

  private sendPermission(enabled: boolean, reason: string): void {
    this.sendEvent({
      version: PROTOCOL_VERSION,
      type: 'permission.state',
      generation: this.generation,
      enabled,
      reason
    });
  }

  private errorCode(error: Object): number {
    const businessError = error as BusinessError;
    return Number.isSafeInteger(businessError.code) && businessError.code >= 0
      ? businessError.code
      : 0;
  }

  private logFailure(stage: string, error: Object): void {
    const code = this.errorCode(error);
    hilog.error(LOG_DOMAIN, LOG_TAG, `Notification ${stage} failed: ${code}`);
    LogWindowDebug(`PlatformBridge notification ${stage} failed: ${code}`);
  }

  private validWav(bytes: Uint8Array): boolean {
    return bytes.length >= 12
      && bytes.length <= MAX_SOUND_WAV_BYTES
      && bytes[0] === 0x52
      && bytes[1] === 0x49
      && bytes[2] === 0x46
      && bytes[3] === 0x46
      && bytes[8] === 0x57
      && bytes[9] === 0x41
      && bytes[10] === 0x56
      && bytes[11] === 0x45;
  }

  private validSoundFile(path: string): SoundCacheEntry | null {
    let file: fileIo.File | undefined;
    try {
      const stat = fileIo.statSync(path);
      if (stat.size < 12 || stat.size > MAX_SOUND_WAV_BYTES) {
        return null;
      }
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const header = new ArrayBuffer(12);
      if (fileIo.readSync(file.fd, header) !== 12
        || !this.validWav(new Uint8Array(header))) {
        return null;
      }
      const name = path.substring(path.lastIndexOf('/') + 1);
      return {
        key: name.substring(0, name.length - 4),
        path,
        size: stat.size,
        modified: stat.mtime
      };
    } catch (error) {
      return null;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (error) {
          this.logFailure('sound_cache_close', error as Object);
        }
      }
    }
  }

  private soundCacheEntries(): SoundCacheEntry[] {
    if (this.soundCacheDirectory.length > MAX_SOUND_PATH_LENGTH) {
      return [];
    }
    try {
      if (!fileIo.accessSync(this.soundCacheDirectory)) {
        fileIo.mkdirSync(this.soundCacheDirectory, true);
      }
      const names = fileIo.listFileSync(this.soundCacheDirectory);
      const entries: SoundCacheEntry[] = [];
      for (const name of names) {
        const path = `${this.soundCacheDirectory}/${name}`;
        if (!/^[0-9a-f]{64}\.wav$/.test(name)
          || path.length > MAX_SOUND_PATH_LENGTH) {
          try {
            fileIo.unlinkSync(path);
          } catch (error) {
            this.logFailure('sound_cache_prune', error as Object);
          }
          continue;
        }
        const entry = this.validSoundFile(path);
        if (entry === null) {
          try {
            fileIo.unlinkSync(path);
          } catch (error) {
            this.logFailure('sound_cache_corrupt', error as Object);
          }
        } else {
          entries.push(entry);
        }
      }
      return entries;
    } catch (error) {
      this.logFailure('sound_cache_inventory', error as Object);
      return [];
    }
  }

  private pruneSoundCache(entries: SoundCacheEntry[]): SoundCacheEntry[] {
    entries.sort((left, right) =>
      right.modified - left.modified || left.key.localeCompare(right.key));
    const retained: SoundCacheEntry[] = [];
    let retainedBytes = 0;
    for (const entry of entries) {
      if (retained.length < MAX_SOUND_CACHE_FILES
        && retainedBytes + entry.size <= MAX_SOUND_CACHE_BYTES) {
        retained.push(entry);
        retainedBytes += entry.size;
      } else {
        try {
          fileIo.unlinkSync(entry.path);
        } catch (error) {
          this.logFailure('sound_cache_prune', error as Object);
        }
      }
    }
    return retained;
  }

  private soundCacheInventory(): string[] {
    return this.pruneSoundCache(this.soundCacheEntries())
      .map((entry) => entry.key);
  }

  private materializeSound(
    cacheKey: string,
    bytes: Uint8Array
  ): string | null {
    if (!this.validWav(bytes)) {
      return null;
    }
    const path = `${this.soundCacheDirectory}/${cacheKey}.wav`;
    const temporary = `${this.soundCacheDirectory}/${cacheKey}.tmp`;
    if (path.length > MAX_SOUND_PATH_LENGTH
      || temporary.length > MAX_SOUND_PATH_LENGTH) {
      return null;
    }
    let file: fileIo.File | undefined;
    try {
      if (!fileIo.accessSync(this.soundCacheDirectory)) {
        fileIo.mkdirSync(this.soundCacheDirectory, true);
      }
      if (fileIo.accessSync(temporary)) {
        fileIo.unlinkSync(temporary);
      }
      file = fileIo.openSync(
        temporary,
        fileIo.OpenMode.CREATE
          | fileIo.OpenMode.WRITE_ONLY
          | fileIo.OpenMode.TRUNC);
      if (fileIo.writeSync(file.fd, bytes.buffer) !== bytes.length) {
        throw new Error('sound_write_short');
      }
      fileIo.closeSync(file);
      file = undefined;
      fileIo.renameSync(temporary, path);
      if (this.validSoundFile(path) === null) {
        fileIo.unlinkSync(path);
        return null;
      }
      this.pruneSoundCache(this.soundCacheEntries());
      return this.validSoundFile(path) === null ? null : path;
    } catch (error) {
      this.logFailure('sound_cache_write', error as Object);
      try {
        if (fileIo.accessSync(temporary)) {
          fileIo.unlinkSync(temporary);
        }
      } catch (cleanupError) {
        this.logFailure('sound_cache_cleanup', cleanupError as Object);
      }
      return null;
    } finally {
      if (file !== undefined) {
        try {
          fileIo.closeSync(file);
        } catch (error) {
          this.logFailure('sound_cache_close', error as Object);
        }
      }
    }
  }

  private prepareSound(command: PublishCommand): SoundPrepareResult {
    if (command.silent || command.sound === undefined) {
      return {};
    }
    return { downgradeReason: 'sound_dynamic_unsupported' };
  }

  private async createWantAgent(
    command: PublishCommand,
    action?: NotificationAction
  ): Promise<WantAgent | undefined> {
    const actionKind = action?.kind ?? 'activate';
    const actionId = action?.id ?? 'activate';
    const identity = `${command.label}:${actionKind}:${actionId}`;
    const digest = this.wantDigest(identity);
    const requestCode = (Number.parseInt(digest.substring(0, 8), 16)
      & MAX_SYSTEM_ID) || 1;
    const parameters: Record<string, Object> = {};
    parameters['telegramNotification'] = 'true';
    parameters['telegramActionKind'] = actionKind;
    parameters['sessionId'] = command.sessionId;
    parameters['peerId'] = command.peerId;
    parameters['topicRootId'] = command.topicRootId;
    parameters['monoforumPeerId'] = command.monoforumPeerId;
    parameters['messageId'] = command.messageId;
    if (action?.kind === 'callback') {
      parameters['telegramActionId'] = action.id;
    } else if (action?.kind === 'reply' && action.inputKey !== undefined) {
      parameters['telegramReplyInputKey'] = action.inputKey;
    }
    try {
      return await wantAgent.getWantAgent({
        wants: [{
          bundleName: this.context.abilityInfo.bundleName,
          abilityName: this.context.abilityInfo.name,
          uri: `telegram-notification://v1/${digest}`,
          parameters
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      });
    } catch (error) {
      this.logFailure('want_agent', error as Object);
      return undefined;
    }
  }

  private wantDigest(value: string): string {
    let first = 0x811C9DC5;
    let second = 0x9E3779B9;
    for (let index = 0; index < value.length; index++) {
      const code = value.charCodeAt(index);
      first = Math.imul(first ^ code, 0x01000193) >>> 0;
      second = Math.imul(second ^ code, 0x85EBCA6B) >>> 0;
      second ^= second >>> 13;
    }
    return first.toString(16).padStart(8, '0')
      + second.toString(16).padStart(8, '0');
  }

  private async createActionButtons(
    command: PublishCommand
  ): Promise<notificationManager.NotificationActionButton[]> {
    const result: notificationManager.NotificationActionButton[] = [];
    for (const action of command.actions ?? []) {
      const activation = action.kind === 'reply'
        ? await this.createWantAgent(command)
        : await this.createWantAgent(command, action);
      if (activation === undefined) {
        continue;
      }
      const button: notificationManager.NotificationActionButton = {
        title: action.text,
        wantAgent: activation
      };
      result.push(button);
    }
    return result;
  }

  private telegramIdentity(
    request: notificationManager.NotificationRequest
  ): NotificationIdentity | null {
    const extra = request.extraInfo;
    if (extra === undefined
      || extra['telegramMarker'] !== TELEGRAM_MARKER
      || typeof extra['telegramLabel'] !== 'string'
      || extra['telegramLabel'] !== request.label) {
      return null;
    }
    return parseIdentity(extra as Record<string, Object>);
  }

  private matchingIdentity(
    left: NotificationIdentity,
    right: NotificationIdentity
  ): boolean {
    return left.sessionId === right.sessionId
      && left.peerId === right.peerId
      && left.topicRootId === right.topicRootId
      && left.monoforumPeerId === right.monoforumPeerId
      && left.messageId === right.messageId;
  }

  private async activeNotifications(): Promise<
    notificationManager.NotificationRequest[]
  > {
    const active = await notificationManager.getActiveNotifications();
    if (active.length > MAX_ACTIVE_NOTIFICATIONS) {
      throw new Error('active_limit');
    }
    return active;
  }

  private resolveSystemId(
    command: PublishCommand,
    active: notificationManager.NotificationRequest[]
  ): number | null {
    for (let offset = 0; offset < MAX_ID_PROBES; offset++) {
      const candidate = ((command.id - 1 + offset) % MAX_SYSTEM_ID) + 1;
      const occupied = active.filter((request) => request.id === candidate);
      if (occupied.length === 0) {
        return candidate;
      }
      if (occupied.some((request) => request.label === command.label
        && this.telegramIdentity(request) !== null)) {
        return candidate;
      }
    }
    return null;
  }

  private allowPublish(): boolean {
    const now = Date.now();
    this.publishTimes = this.publishTimes.filter(
      (value) => value > now - 60000);
    const recent = this.publishTimes.filter(
      (value) => value > now - 1000).length;
    if (recent >= MAX_PUBLISHES_PER_SECOND
      || this.publishTimes.length >= MAX_PUBLISHES_PER_MINUTE) {
      return false;
    }
    this.publishTimes.push(now);
    return true;
  }

  private async decodeAvatar(
    command: PublishCommand
  ): Promise<AvatarDecodeResult> {
    if (command.avatarPng === undefined) {
      return {};
    }
    let source: image.ImageSource | undefined;
    let pixelMap: image.PixelMap | undefined;
    try {
      const bytes = new util.Base64Helper().decodeSync(command.avatarPng);
      if (bytes.length === 0 || bytes.length > MAX_AVATAR_PNG_BYTES) {
        return { downgradeReason: 'large_icon_transport' };
      }
      source = image.createImageSource(bytes.buffer);
      pixelMap = await source.createPixelMap();
      const pixelBytes = pixelMap.getPixelBytesNumber();
      if (pixelBytes <= 0 || pixelBytes > MAX_ICON_PIXEL_BYTES) {
        await pixelMap.release();
        pixelMap = undefined;
        return { downgradeReason: 'large_icon_pixels' };
      }
      return { pixelMap };
    } catch (error) {
      if (pixelMap !== undefined) {
        try {
          await pixelMap.release();
        } catch (releaseError) {
          this.logFailure(
            'large_icon_decode_release',
            releaseError as Object);
        }
      }
      this.logFailure('large_icon_decode', error as Object);
      return { downgradeReason: 'large_icon_decode' };
    } finally {
      if (source !== undefined) {
        try {
          await source.release();
        } catch (error) {
          this.logFailure('large_icon_source_release', error as Object);
        }
      }
    }
  }

  private createNotificationRequest(
    command: PublishCommand,
    actualSystemId: number,
    activation: WantAgent | undefined,
    actions: notificationManager.NotificationActionButton[],
    pixelMap: image.PixelMap | undefined,
    soundUri: string | undefined
  ): notificationManager.NotificationRequest {
    const request: notificationManager.NotificationRequest = {
      id: actualSystemId,
      label: command.label,
      appMessageId: command.appMessageId,
      groupName: command.groupName,
      extraInfo: {
        telegramMarker: TELEGRAM_MARKER,
        telegramLabel: command.label,
        sessionId: command.sessionId,
        peerId: command.peerId,
        topicRootId: command.topicRootId,
        monoforumPeerId: command.monoforumPeerId,
        messageId: command.messageId
      },
      notificationSlotType: command.silent
        ? notificationManager.SlotType.CONTENT_INFORMATION
        : notificationManager.SlotType.SOCIAL_COMMUNICATION,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: command.title,
          text: command.message,
          additionalText: command.subtitle
        }
      },
      wantAgent: activation,
      tapDismissed: true
    };
    if (pixelMap !== undefined) {
      request.largeIcon = pixelMap;
    }
    if (actions.length > 0) {
      request.actionButtons = actions;
    }
    if (soundUri !== undefined) {
      request.sound = soundUri;
    }
    return request;
  }

  private createBasicNotificationRequest(
    command: PublishCommand,
    actualSystemId: number
  ): notificationManager.NotificationRequest {
    return {
      id: actualSystemId,
      label: command.label,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: {
          title: command.title,
          text: command.message,
          additionalText: command.subtitle
        }
      }
    };
  }

  private iconPublishFailure(error: Object): boolean {
    const code = this.errorCode(error);
    const message = (error as BusinessError).message;
    if ((code !== 401 && code !== 1600002)
      || typeof message !== 'string') {
      return false;
    }
    const normalized = message.toLowerCase();
    return normalized.includes('icon')
      || normalized.includes('pixelmap')
      || normalized.includes('largeicon')
      || normalized.includes('large icon');
  }

  private soundPublishFailure(error: Object): boolean {
    const message = (error as BusinessError).message;
    if (typeof message !== 'string') {
      return false;
    }
    const normalized = message.toLowerCase();
    return normalized.includes('sound')
      || normalized.includes('audio')
      || normalized.includes('uri');
  }

  private async publish(command: PublishCommand): Promise<void> {
    LogWindowDebug(
      `PlatformBridge notification publish begin: ${command.operationId}`);
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      if (!enabled) {
        LogWindowDebug('PlatformBridge notification publish disabled');
        this.sendPermission(false, 'publish');
        this.sendResult(command, false, 403);
        return;
      }
    } catch (error) {
      this.logFailure('permission_publish', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
      return;
    }
    if (!this.allowPublish()) {
      this.sendResult(command, false, 429);
      return;
    }
    let actualSystemId = command.id;
    let queryDowngraded = false;
    try {
      const active = await this.activeNotifications();
      const resolved = this.resolveSystemId(command, active);
      if (resolved === null) {
        this.sendResult(command, false, 409);
        return;
      }
      actualSystemId = resolved;
    } catch (error) {
      this.logFailure('active_query_publish', error as Object);
      queryDowngraded = true;
    }
    const activation = await this.createWantAgent(command);
    const actions = await this.createActionButtons(command);
    const avatar = await this.decodeAvatar(command);
    const sound = this.prepareSound(command);
    let removedIcon = false;
    let removedSound = false;
    try {
      for (;;) {
        const request = this.createNotificationRequest(
          command,
          actualSystemId,
          activation,
          actions,
          removedIcon ? undefined : avatar.pixelMap,
          removedSound ? undefined : sound.uri);
        try {
          await notificationManager.publish(request);
          LogWindowDebug(
            `PlatformBridge notification publish enhanced: ${command.operationId}`);
          this.sendResult(
            command,
            true,
            0,
            actualSystemId,
            removedSound
              ? 'sound_publish'
              : removedIcon
                ? 'large_icon_publish'
                : sound.downgradeReason
                  ?? avatar.downgradeReason
                  ?? (activation === undefined ? 'want_agent' : undefined),
            sound.cacheKey);
          return;
        } catch (error) {
          if (!removedSound
            && request.sound !== undefined
            && this.soundPublishFailure(error as Object)) {
            removedSound = true;
            continue;
          }
          if (!removedIcon
            && avatar.pixelMap !== undefined
            && this.iconPublishFailure(error as Object)) {
            removedIcon = true;
            continue;
          }
          this.logFailure('publish_enhanced', error as Object);
          try {
            await notificationManager.publish(
              this.createBasicNotificationRequest(command, actualSystemId));
            LogWindowDebug(
              `PlatformBridge notification publish basic: ${command.operationId}`);
            this.sendResult(
              command,
              true,
              0,
              actualSystemId,
              'basic_publish',
              sound.cacheKey);
            return;
          } catch (basicError) {
            this.logFailure('publish_basic', basicError as Object);
            this.sendResult(
              command,
              false,
              this.errorCode(basicError as Object),
              undefined,
              queryDowngraded ? 'active_query' : undefined,
              sound.cacheKey);
            return;
          }
        }
      }
    } finally {
      if (avatar.pixelMap !== undefined) {
        try {
          await avatar.pixelMap.release();
        } catch (error) {
          this.logFailure('large_icon_release', error as Object);
        }
      }
    }
  }

  private async cancel(command: CancelCommand): Promise<void> {
    try {
      const active = await this.activeNotifications();
      const matches = active.filter((request) => {
        const identity = this.telegramIdentity(request);
        return request.label === command.label
          && identity !== null
          && this.matchingIdentity(identity, command);
      });
      for (const request of matches) {
        if (request.id !== undefined && request.label !== undefined) {
          await notificationManager.cancel(request.id, request.label);
        }
      }
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('cancel', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private scopeMatches(
    identity: NotificationIdentity,
    command: CancelScopeCommand
  ): boolean {
    if (identity.sessionId !== command.sessionId) {
      return false;
    }
    if (command.scope === 'session') {
      return true;
    }
    if (identity.peerId !== command.peerId) {
      return false;
    }
    if (command.scope === 'history') {
      return true;
    }
    return command.scope === 'topic'
      ? identity.topicRootId === command.topicRootId
      : identity.monoforumPeerId === command.monoforumPeerId;
  }

  private async cancelScope(command: CancelScopeCommand): Promise<void> {
    try {
      const active = await this.activeNotifications();
      const matches = active.filter((request) => {
        const identity = this.telegramIdentity(request);
        return identity !== null && this.scopeMatches(identity, command);
      });
      for (const request of matches) {
        if (request.id !== undefined && request.label !== undefined) {
          await notificationManager.cancel(request.id, request.label);
        }
      }
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('cancel_scope', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async cancelAll(command: CancelAllCommand): Promise<void> {
    try {
      await notificationManager.cancelAll();
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('cancel_all', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async setBadge(command: BadgeCommand): Promise<void> {
    if (this.latestBadgeSequence !== null
      && !decimalGreater(command.sequence, this.latestBadgeSequence)) {
      this.sendResult(command, true, 0);
      return;
    }
    this.latestBadgeSequence = command.sequence;
    if (this.badgeUnsupported) {
      this.sendResult(command, false, 801);
      return;
    }
    try {
      await notificationManager.setBadgeNumber(command.count);
      if (this.latestBadgeSequence === command.sequence) {
        this.failedBadgeCount = null;
      }
      this.sendResult(command, true, 0);
    } catch (error) {
      const code = this.errorCode(error as Object);
      if (this.latestBadgeSequence === command.sequence) {
        this.failedBadgeCount = command.count;
        this.badgeUnsupported = code === 801;
      }
      this.logFailure('badge', error as Object);
      this.sendResult(command, false, code);
    }
  }

  private async queryPermission(
    command: PermissionCommand,
    reason: string
  ): Promise<void> {
    try {
      const enabled = await notificationManager.isNotificationEnabled();
      this.sendPermission(enabled, reason);
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('permission_query', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async requestPermission(command: PermissionCommand): Promise<void> {
    if (this.permissionRequest !== null) {
      const result = await this.permissionRequest;
      this.sendPermission(result.enabled, 'request');
      this.sendResult(
        command,
        result.errorCode === 0,
        result.errorCode);
      return;
    }
    const request = this.performPermissionRequest();
    this.permissionRequest = request;
    const result = await request;
    if (this.permissionRequest === request) {
      this.permissionRequest = null;
    }
    this.sendPermission(result.enabled, 'request');
    this.sendResult(
      command,
      result.errorCode === 0,
      result.errorCode);
  }

  private async performPermissionRequest(): Promise<PermissionRequestResult> {
    try {
      if (await notificationManager.isNotificationEnabled()) {
        return { enabled: true, errorCode: 0 };
      }
      await notificationManager.requestEnableNotification(this.context);
      return {
        enabled: await notificationManager.isNotificationEnabled(),
        errorCode: 0
      };
    } catch (error) {
      this.logFailure('permission_request', error as Object);
      return {
        enabled: false,
        errorCode: this.errorCode(error as Object)
      };
    }
  }

  private async openSettings(command: OpenSettingsCommand): Promise<void> {
    try {
      await notificationManager.openNotificationSettings(this.context);
      this.sendResult(command, true, 0);
    } catch (error) {
      this.logFailure('settings', error as Object);
      this.sendResult(command, false, this.errorCode(error as Object));
    }
  }

  private async openPermissionSettings(
    command: OpenPermissionSettingsCommand
  ): Promise<void> {
    const permission: Permissions = command.permission === 'microphone'
      ? 'ohos.permission.MICROPHONE'
      : 'ohos.permission.CAMERA';
    try {
      const manager = abilityAccessCtrl.createAtManager();
      await manager.openPermissionOnSetting(this.context, permission);
    } catch (error) {
      this.logFailure('permission_settings', error as Object);
    }
  }
}
