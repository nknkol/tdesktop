interface EntryNativeModule {
  add(a: number, b: number): number
  registerStartingWindowRemover(callback: () => void): void
  registerPlatformHandler(callback: (command: string) => void): void
  unregisterPlatformHandler(): void
  sendPlatformEvent(event: string): void
  getContentNodeHandle(component: Object): number | undefined
}

declare const entryNativeModule: EntryNativeModule

export default entryNativeModule
