import fs from '@ohos.file.fs';
import hilog from '@ohos.hilog';
import {LOG_DOMAIN, LOG_TAG} from './QtAppConstants';

export const WINDOW_DEBUG_LOG_PATH = '/data/storage/el2/base/files/telegram_window_debug.log';

export function LogWindowDebug(message: string): void {
  const line = Date.now().toString() + ' ' + message + '\n';
  hilog.info(LOG_DOMAIN, LOG_TAG, message);

  let file: fs.File | undefined = undefined;
  try {
    file = fs.openSync(
      WINDOW_DEBUG_LOG_PATH,
      fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.APPEND);
    fs.writeSync(file.fd, line);
    fs.fsyncSync(file.fd);
  } catch (error) {
    hilog.error(LOG_DOMAIN, LOG_TAG, 'WindowDebugLog write failed: ' + JSON.stringify(error));
  } finally {
    if (file !== undefined) {
      try {
        fs.closeSync(file);
      } catch (error) {
        hilog.error(LOG_DOMAIN, LOG_TAG, 'WindowDebugLog close failed: ' + JSON.stringify(error));
      }
    }
  }
}
