import { common } from '@kit.AbilityKit'
import { fileIo } from '@kit.CoreFileKit'
import { LogWindowDebug } from '../common/WindowDebugLog'

interface WindowNativeNodeCreateInfo {
  xComponentId: string
  onAppear: () => void
  onAttach: () => void
  onDisAppear: () => void
}

@Entry
@Component
struct WindowNativeNode {
  @State private createInfo: WindowNativeNodeCreateInfo | undefined = undefined
  @StorageLink('windowSnapshotVisible') snapshotVisible: boolean = false
  @State private snapshotPath: string = ''

  aboutToAppear(): void {
    LogWindowDebug('MainWindowNativeNode aboutToAppear')
    const localStorage  = this.getUIContext().getSharedLocalStorage();
    if (localStorage ) {
      this.createInfo = localStorage.get<WindowNativeNodeCreateInfo>('createInfo');
    }
    LogWindowDebug('MainWindowNativeNode createInfo: ' + (this.createInfo !== undefined))
    this.snapshotPath = (getContext(this) as common.UIAbilityContext).cacheDir
      + '/window-snapshot.jpg'
    let exists: boolean = true
    try {
      fileIo.accessSync(this.snapshotPath)
    } catch (error) {
      exists = false
    }
    LogWindowDebug('MainWindowNativeNode snapshotPath: ' + this.snapshotPath
      + ' exists=' + String(exists))
  }

  build() {
    Stack() {
      if (this.createInfo !== undefined) {
        XComponent({
          type: XComponentType.NODE,
          id: this.createInfo.xComponentId,
          libraryname: 'qohos'
        })
        .onAttach(() => {
          LogWindowDebug('MainWindowNativeNode XComponent onAttach')
          if (this.createInfo !== undefined) {
            this.createInfo.onAttach()
          }
        })
        .onAppear(() => {
          LogWindowDebug('MainWindowNativeNode XComponent onAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onAppear()
          }
        })
        .onDisAppear(() => {
          LogWindowDebug('MainWindowNativeNode XComponent onDisAppear')
          if (this.createInfo !== undefined) {
            this.createInfo.onDisAppear()
          }
        })
        .width('100%')
        .height('100%')
      }
      Image(this.snapshotPath)
        .objectFit(ImageFit.Fill)
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .visibility(this.snapshotVisible
          ? Visibility.Visible
          : Visibility.None)
    }
    .onAppear(() => {
      LogWindowDebug('MainWindowNativeNode Stack onAppear createInfo: ' + (this.createInfo !== undefined))
    })
    .onDisAppear(() => {
      LogWindowDebug('MainWindowNativeNode Stack onDisAppear')
    })
    .width('100%')
    .height('100%')
  }
}
