import { avSession } from '@kit.AVSessionKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import entryNativeModule from 'libentry.so';
import { LogWindowDebug } from '../common/WindowDebugLog';

const PROTOCOL_VERSION: number = 1;
const SESSION_TAG: string = 'telegram';
const ASSET_ID: string = 'telegram';

export interface MediaState {
  enabled: boolean;
  title: string;
  artist: string;
  status: string;
  duration: number;
  position: number;
  next: boolean;
  previous: boolean;
  playPause: boolean;
  stop: boolean;
}

interface MediaCommandEvent {
  version: number;
  type: string;
  command: string;
  position?: number;
  duration?: number;
}

export class QMediaSession {
  private static instance: QMediaSession | null = null;

  static get(): QMediaSession {
    if (QMediaSession.instance === null) {
      QMediaSession.instance = new QMediaSession();
    }
    return QMediaSession.instance;
  }

  private context: common.UIAbilityContext | null = null;
  private session: avSession.AVSession | null = null;
  private chain: Promise<void> = Promise.resolve();
  private duration: number = 0;

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  update(state: MediaState): void {
    this.duration = state.duration;
    this.chain = this.chain
      .then(() => this.apply(state))
      .catch((error: BusinessError) => {
        LogWindowDebug('QMediaSession: apply failed ' + error.message);
      });
  }

  private async apply(state: MediaState): Promise<void> {
    if (!state.enabled) {
      await this.teardown();
      return;
    }
    const session = await this.ensureSession();
    if (session === null) {
      return;
    }
    const metadata: avSession.AVMetadata = {
      assetId: ASSET_ID,
      title: state.title,
      artist: state.artist,
      duration: state.duration
    };
    await session.setAVMetadata(metadata);
    const playback: avSession.AVPlaybackState = {
      state: this.playbackState(state.status),
      speed: 1,
      position: {
        elapsedTime: state.position,
        updateTime: Date.now()
      }
    };
    await session.setAVPlaybackState(playback);
  }

  private playbackState(status: string): avSession.PlaybackState {
    if (status === 'playing') {
      return avSession.PlaybackState.PLAYBACK_STATE_PLAY;
    } else if (status === 'paused') {
      return avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
    }
    return avSession.PlaybackState.PLAYBACK_STATE_STOP;
  }

  private async ensureSession(): Promise<avSession.AVSession | null> {
    if (this.session !== null) {
      return this.session;
    }
    const context = this.context;
    if (context === null) {
      return null;
    }
    try {
      const session = await avSession.createAVSession(
        context,
        SESSION_TAG,
        'audio');
      this.bindListeners(session);
      await session.activate();
      this.session = session;
      LogWindowDebug('QMediaSession: created');
      return session;
    } catch (error) {
      LogWindowDebug('QMediaSession: create failed '
        + (error as BusinessError).message);
      return null;
    }
  }

  private bindListeners(session: avSession.AVSession): void {
    session.on('play', () => {
      this.sendCommand('play');
    });
    session.on('pause', () => {
      this.sendCommand('pause');
    });
    session.on('stop', () => {
      this.sendCommand('stop');
    });
    session.on('playNext', () => {
      this.sendCommand('next');
    });
    session.on('playPrevious', () => {
      this.sendCommand('previous');
    });
    session.on('seek', (time: number) => {
      this.sendSeek(time);
    });
  }

  private sendCommand(command: string): void {
    const event: MediaCommandEvent = {
      version: PROTOCOL_VERSION,
      type: 'media.command',
      command
    };
    this.send(event);
  }

  private sendSeek(position: number): void {
    const event: MediaCommandEvent = {
      version: PROTOCOL_VERSION,
      type: 'media.command',
      command: 'seek',
      position,
      duration: this.duration
    };
    this.send(event);
  }

  private send(event: MediaCommandEvent): void {
    try {
      entryNativeModule.sendPlatformEvent(JSON.stringify(event));
    } catch (error) {
      LogWindowDebug('QMediaSession: send failed '
        + (error as BusinessError).message);
    }
  }

  private async teardown(): Promise<void> {
    const session = this.session;
    if (session === null) {
      return;
    }
    this.session = null;
    try {
      await session.destroy();
      LogWindowDebug('QMediaSession: destroyed');
    } catch (error) {
      LogWindowDebug('QMediaSession: destroy failed '
        + (error as BusinessError).message);
    }
  }
}
