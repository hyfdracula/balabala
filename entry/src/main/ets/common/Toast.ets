import { AppCtx } from './AppCtx';
import { Haptics } from './Haptics';
import { Motion } from './Motion';
import {
  shouldDispatchToast,
  ToastChannel,
  ToastSeverity
} from './PlaybackToastPolicy';
import { StorageKeys } from './StorageKeys';

/**
 * 全站轻提示出口：
 * - 灵动档：顶层液态玻璃弹簧 Toast（GlassToastHost）+ 语义矢量图标轻弹；
 * - 经典档：系统原生 UIContext.getPromptAction().showToast；
 * - playerInfo / playerOk 走 playback 通道，受「播放时显示提示信息」开关控制（默认开启，报错 err 始终保留）。
 */
export class Toast {
  private static seq: number = 0;

  static ok(msg: string): void {
    Toast.dispatch(msg, 'ok', 1800, 'general');
  }

  static info(msg: string): void {
    Toast.dispatch(msg, 'info', 1900, 'general');
  }

  static playerOk(msg: string, duration: number = 1800): void {
    Toast.dispatch(msg, 'ok', duration, 'playback');
  }

  static playerInfo(msg: string, duration: number = 1900): void {
    Toast.dispatch(msg, 'info', duration, 'playback');
  }

  static err(msg: string): void {
    Haptics.error();
    Toast.dispatch(msg, 'err', 2600, 'general');
  }

  static show(msg: string, duration: number = 1800): void {
    Toast.dispatch(msg, 'info', duration, 'general');
  }

  static dismiss(): void {
    if (Motion.isFlagship()) {
      Toast.seq += 1;
      AppStorage.setOrCreate('glassToastText', '');
      AppStorage.setOrCreate('glassToastSeq', Toast.seq);
    }
  }

  private static dispatch(
    msg: string,
    kind: ToastSeverity,
    duration: number,
    channel: ToastChannel = 'general'
  ): void {
    const hintsOn: boolean | undefined = AppStorage.get<boolean>(StorageKeys.PLAYER_TOAST_HINTS_ON);
    if (!shouldDispatchToast(channel, kind, hintsOn)) {
      return;
    }
    if (Motion.isFlagship()) {
      Toast.seq += 1;
      AppStorage.setOrCreate('glassToastText', msg);
      AppStorage.setOrCreate('glassToastKind', kind);
      AppStorage.setOrCreate('glassToastDur', duration);
      AppStorage.setOrCreate('glassToastSeq', Toast.seq);
      return;
    }
    AppCtx.showToast(msg, duration);
  }
}
