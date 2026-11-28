import { UIContext, ComponentContent, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { picker } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';

interface ArkWebState {
  id: number;
  url: string;
  scripts: Array<ScriptItem>;
  proxy: ArkWebJsProxy;
  controller: webview.WebviewController;
}

type ArkWebEmitter = (event: Record<string, Object>) => void;

class ArkWebJsProxy {
  invoke: (json: string) => void;

  constructor(dispatch: (json: string) => void) {
    this.invoke = (json: string): void => {
      dispatch(json);
    };
  }
}

interface ArkWebEntry {
  id: number;
  controller: webview.WebviewController;
  content: ComponentContent<ArkWebState>;
}

let emitter: ArkWebEmitter | null = null;
let windowStage: window.WindowStage | null = null;
const entries: Map<number, ArkWebEntry> = new Map<number, ArkWebEntry>();
const pendingDialogs: Map<number, JsResult> = new Map<number, JsResult>();
let nextDialogId: number = 1;

export function setArkWebEmitter(next: ArkWebEmitter): void {
  emitter = next;
}

export function setArkWebWindowStage(stage: window.WindowStage): void {
  windowStage = stage;
}

function emit(event: Record<string, Object>): void {
  if (emitter !== null) {
    emitter(event);
  }
}

function queueDialog(
  id: number,
  kind: string,
  url: string,
  message: string,
  value: string,
  result: JsResult
): boolean {
  const requestId = nextDialogId++;
  pendingDialogs.set(requestId, result);
  emit({
    'type': 'webview.dialog',
    'id': id,
    'requestId': requestId,
    'kind': kind,
    'url': url,
    'message': message,
    'value': value
  });
  return true;
}

export function respondArkWebDialog(
  requestId: number,
  accepted: boolean,
  text: string,
  prompt: boolean
): boolean {
  const result = pendingDialogs.get(requestId);
  if (result === undefined) {
    return false;
  }
  pendingDialogs.delete(requestId);
  if (!accepted) {
    result.handleCancel();
  } else if (prompt) {
    result.handlePromptConfirm(text);
  } else {
    result.handleConfirm();
  }
  return true;
}

function hostContextOrNull(): common.Context | null {
  if (windowStage === null) {
    return null;
  }
  const context = windowStage.getMainWindowSync().getUIContext().getHostContext();
  return context === undefined ? null : context;
}

function pickFilesFor(result: FileSelectorResult, selector: FileSelectorParam): void {
  const options = new picker.DocumentSelectOptions();
  const accept = selector.getAcceptType();
  const suffixes: Array<string> = [];
  for (const type of accept) {
    const slash = type.lastIndexOf('/');
    if (slash >= 0 && slash + 1 < type.length && type.indexOf('*') < 0) {
      suffixes.push('.' + type.substring(slash + 1));
    }
  }
  if (suffixes.length > 0) {
    options.fileSuffixFilters = suffixes;
  }
  const multiple = selector.getMode() === FileSelectorMode.FileOpenMode
    ? 1
    : 20;
  options.maxSelectNumber = multiple;
  const context = hostContextOrNull();
  const viewPicker = context === null
    ? new picker.DocumentViewPicker()
    : new picker.DocumentViewPicker(context);
  viewPicker.select(options).then((uris: Array<string>): void => {
    result.handleFileList(uris === undefined ? [] : uris);
  }).catch((error: Error): void => {
    result.handleFileList([]);
  });
}

@Builder
function buildArkWeb(state: ArkWebState) {
  Web({ src: state.url, controller: state.controller })
    .domStorageAccess(true)
    .javaScriptAccess(true)
    .fileAccess(false)
    .javaScriptOnDocumentStart(state.scripts)
    .javaScriptProxy({
      object: state.proxy,
      name: '__tgExternal',
      methodList: ['invoke'],
      controller: state.controller
    })
    .onPageBegin((event: OnPageBeginEvent) => {
      emit({ 'type': 'webview.pageBegin', 'id': state.id, 'url': event.url });
    })
    .onPageEnd((event: OnPageEndEvent) => {
      emit({ 'type': 'webview.pageEnd', 'id': state.id, 'url': event.url });
    })
    .onTitleReceive((event: OnTitleReceiveEvent) => {
      emit({ 'type': 'webview.title', 'id': state.id, 'title': event.title });
    })
    .onProgressChange((event: OnProgressChangeEvent) => {
      emit({
        'type': 'webview.progress',
        'id': state.id,
        'progress': event.newProgress
      });
    })
    .onErrorReceive((event: OnErrorReceiveEvent) => {
      emit({
        'type': 'webview.error',
        'id': state.id,
        'code': event.error.getErrorCode(),
        'description': event.error.getErrorInfo()
      });
    })
    .onRenderExited((event: OnRenderExitedEvent) => {
      emit({
        'type': 'webview.renderExited',
        'id': state.id,
        'reason': event.renderExitReason
      });
    })
    .onAlert((event: OnAlertEvent): boolean => {
      return queueDialog(
        state.id, 'alert', event.url, event.message, '', event.result);
    })
    .onConfirm((event: OnConfirmEvent): boolean => {
      return queueDialog(
        state.id, 'confirm', event.url, event.message, '', event.result);
    })
    .onPrompt((event: OnPromptEvent): boolean => {
      return queueDialog(
        state.id, 'prompt', event.url, event.message, event.value, event.result);
    })
    .onShowFileSelector((event: OnShowFileSelectorEvent): boolean => {
      pickFilesFor(event.result, event.fileSelector);
      return true;
    })
    .onDownloadStart((event: OnDownloadStartEvent): void => {
      emit({
        'type': 'webview.download',
        'id': state.id,
        'url': event.url,
        'mimetype': event.mimetype,
        'contentDisposition': event.contentDisposition
      });
    })
    .onWindowNew((event: OnWindowNewEvent): void => {
      emit({ 'type': 'webview.newWindow', 'id': state.id, 'url': event.targetUrl });
      try {
        event.handler.setWebController(new webview.WebviewController());
      } catch (error) {
        console.error('arkweb newWindow controller: ' + JSON.stringify(error));
      }
    })
    .width('100%')
    .height('100%');
}

const kExternalShim = `
window.external = {
  invoke: function (s) {
    if (window.__tgExternal && window.__tgExternal.invoke) {
      window.__tgExternal.invoke(String(s));
    }
  }
};`;

export function createArkWeb(
  id: number,
  url: string,
  initScript: string,
  backgroundColor: string
): boolean {
  if (windowStage === null) {
    console.error('arkweb create: no window stage');
    return false;
  }
  const uiContext: UIContext = windowStage.getMainWindowSync().getUIContext();
  const controller = new webview.WebviewController();
  const scripts: Array<ScriptItem> = [
    { script: kExternalShim, scriptRules: ['*'] }
  ];
  if (initScript.length > 0) {
    scripts.push({ script: initScript, scriptRules: ['*'] } as ScriptItem);
  }
  const proxy = new ArkWebJsProxy((json: string): void => {
    emit({
      'type': 'webview.message',
      'id': id,
      'json': json,
      'url': controller.getUrl()
    });
  });
  const state: ArkWebState = {
    id: id,
    url: url,
    scripts: scripts,
    proxy: proxy,
    controller: controller
  };
  const content = new ComponentContent<ArkWebState>(
    uiContext, wrapBuilder<[ArkWebState]>(buildArkWeb), state);
  entries.set(id, { id: id, controller: controller, content: content });
  return true;
}

function entryOrNull(id: number): ArkWebEntry | null {
  const entry = entries.get(id);
  return entry === undefined ? null : entry;
}

export function navigateArkWeb(id: number, url: string): boolean {
  const entry = entryOrNull(id);
  if (entry === null) {
    return false;
  }
  entry.controller.loadUrl(url);
  return true;
}

export function evalArkWeb(id: number, script: string): boolean {
  const entry = entryOrNull(id);
  if (entry === null) {
    return false;
  }
  entry.controller.runJavaScript(script);
  return true;
}

export function reloadArkWeb(id: number): boolean {
  const entry = entryOrNull(id);
  if (entry === null) {
    return false;
  }
  entry.controller.refresh();
  return true;
}

export function backArkWeb(id: number): boolean {
  const entry = entryOrNull(id);
  if (entry === null || !entry.controller.accessBackward()) {
    return false;
  }
  entry.controller.backward();
  return true;
}

export function forwardArkWeb(id: number): boolean {
  const entry = entryOrNull(id);
  if (entry === null || !entry.controller.accessForward()) {
    return false;
  }
  entry.controller.forward();
  return true;
}

export function historyArkWeb(id: number): void {
  const entry = entryOrNull(id);
  if (entry === null) {
    return;
  }
  emit({
    'type': 'webview.history',
    'id': id,
    'canGoBack': entry.controller.accessBackward(),
    'canGoForward': entry.controller.accessForward(),
    'url': entry.controller.getUrl()
  });
}

export function disposeArkWeb(id: number): void {
  const entry = entryOrNull(id);
  if (entry === null) {
    return;
  }
  entries.delete(id);
  try {
    entry.controller.stop();
  } catch (error) {
  }
  try {
    entry.content.dispose();
  } catch (error) {
  }
}

export function arkWebContentOrNull(id: number): ComponentContent<ArkWebState> | null {
  const entry = entryOrNull(id);
  return entry === null ? null : entry.content;
}
