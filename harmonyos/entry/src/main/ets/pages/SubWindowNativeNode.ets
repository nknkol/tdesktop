import { LogWindowDebug } from '../common/WindowDebugLog'

interface SubWindowNativeNodeCreateInfo {
  xComponentId: string
  onAppear: () => void
  onDisAppear: () => void
}

@Entry
@Component
struct SubWindowNativeNode {
  @State private createInfo: SubWindowNativeNodeCreateInfo | undefined = undefined

  aboutToAppear(): void {
    LogWindowDebug('SubWindowNativeNode aboutToAppear')
    const localStorage  = this.getUIContext().getSharedLocalStorage();
    if (localStorage ) {
      this.createInfo = localStorage.get<SubWindowNativeNodeCreateInfo>('createInfo');
    }
    LogWindowDebug('SubWindowNativeNode createInfo: ' + (this.createInfo !== undefined))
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
          LogWindowDebug('SubWindowNativeNode XComponent onAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onAppear()
          }
        })
        .onDisAppear(() => {
          LogWindowDebug('SubWindowNativeNode XComponent onDisAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onDisAppear()
          }
        })
        .width('100%')
        .height('100%')
      }
    }
    .onAppear(() => {
      LogWindowDebug('SubWindowNativeNode Stack onAppear createInfo: ' + (this.createInfo !== undefined))
    })
    .onDisAppear(() => {
      LogWindowDebug('SubWindowNativeNode Stack onDisAppear')
    })
    .width('100%')
    .height('100%')
  }
}
