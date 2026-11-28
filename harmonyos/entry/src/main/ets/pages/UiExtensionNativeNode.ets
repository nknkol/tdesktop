import hilog from '@ohos.hilog';
import {LOG_DOMAIN, LOG_TAG} from '../common/QtAppConstants';
import {LogWindowDebug} from '../common/WindowDebugLog';

interface UiExtensionWindowNativeNodeCreateInfo {
  xComponentId: string
  onAttach?: (uiContext: UIContext) => void
  onAppear: () => void
  onDisAppear: () => void
}

@Entry
@Component
struct UiExtensionWindowNativeNode {
  @State private createInfo: UiExtensionWindowNativeNodeCreateInfo | undefined = undefined

  aboutToAppear(): void {
    LogWindowDebug('UiExtensionNativeNode aboutToAppear')
    const localStorage  = this.getUIContext().getSharedLocalStorage();
    if (localStorage ) {
      this.createInfo = localStorage.get<UiExtensionWindowNativeNodeCreateInfo>('createInfo');
    }
    LogWindowDebug('UiExtensionNativeNode createInfo: ' + (this.createInfo !== undefined))
  }

  build() {
    Stack() {
      if (this.createInfo !== undefined) {
        XComponent({
          type: XComponentType.NODE,
          id: this.createInfo.xComponentId,
          libraryname: 'qohos'
        })
          .onAppear(() => {
            LogWindowDebug('UiExtensionNativeNode XComponent onAppear')
            if (this.createInfo !== undefined) {
              this.createInfo.onAppear()
            }
          })
          .onDisAppear(() => {
            LogWindowDebug('UiExtensionNativeNode XComponent onDisAppear')
            if (this.createInfo !== undefined) {
              this.createInfo.onDisAppear()
            }
          })
          .onAttach(() => {
            LogWindowDebug('UiExtensionNativeNode XComponent onAttach')
            if (this.createInfo !== undefined) {
              this.createInfo.onAttach?.(this.getUIContext());
            } else {
              hilog.error(LOG_DOMAIN, LOG_TAG, 'Cannot call onAttach, createInfo is undefined');
            }
          })
          .width('100%')
          .height('100%')
      }
    }
    .onAppear(() => {
      LogWindowDebug('UiExtensionNativeNode Stack onAppear createInfo: ' + (this.createInfo !== undefined))
    })
    .onDisAppear(() => {
      LogWindowDebug('UiExtensionNativeNode Stack onDisAppear')
    })
    .width('100%')
    .height('100%')
  }
}
