import { LogWindowDebug } from '../common/WindowDebugLog'

interface FloatWindowNativeNodeCreateInfo {
  xComponentId: string
  onAppear: () => void
  onDisAppear: () => void
}

@Entry
@Component
struct FloatWindowNativeNode {
  @State private createInfo: FloatWindowNativeNodeCreateInfo | undefined = undefined

  aboutToAppear(): void {
    LogWindowDebug('FloatWindowNativeNode aboutToAppear')
    const localStorage  = this.getUIContext().getSharedLocalStorage();
    if (localStorage ) {
      this.createInfo = localStorage.get<FloatWindowNativeNodeCreateInfo>('createInfo');
    }
    LogWindowDebug('FloatWindowNativeNode createInfo: ' + (this.createInfo !== undefined))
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
          LogWindowDebug('FloatWindowNativeNode XComponent onAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onAppear()
          }
        })
        .onDisAppear(() => {
          LogWindowDebug('FloatWindowNativeNode XComponent onDisAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onDisAppear()
          }
        })
        .width('100%')
        .height('100%')
      }
    }
    .onAppear(() => {
      LogWindowDebug('FloatWindowNativeNode Stack onAppear createInfo: ' + (this.createInfo !== undefined))
    })
    .onDisAppear(() => {
      LogWindowDebug('FloatWindowNativeNode Stack onDisAppear')
    })
    .width('100%')
    .height('100%')
  }
}
