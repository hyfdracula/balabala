import { hilog } from '@kit.PerformanceAnalysisKit';
import { PlayStreamBundle } from '../../common/Types';
import { AvPlayerController } from './AvPlayerController';
import {
  PLAYER_INSTANCE_HANDOFF_TTL_MS,
  PlayerInstanceHandoffPayload,
  PlayerInstanceHandoffStore
} from './PlayerInstanceHandoffRules';

export type AvPlayerHandoffPayload = PlayerInstanceHandoffPayload<AvPlayerController, PlayStreamBundle>;

/**
 * 全局 Story <-> PlayerPage 活跃 AvPlayerController 无重载移交桥：
 * - 与 InAppPipManager 相互独立，避免小窗关闭/清理误伤竖屏全屏切屏在途实例；
 * - 底层委托纯泛型 PlayerInstanceHandoffStore 保证双向通道隔离、TTL 4.5s 自动回收与零句柄泄漏。
 */
export class PlayerInstanceHandoff {
  private static readonly store: PlayerInstanceHandoffStore<AvPlayerController, PlayStreamBundle> =
    new PlayerInstanceHandoffStore<AvPlayerController, PlayStreamBundle>(
      (ctrl: AvPlayerController): boolean => ctrl.isDisposed(),
      (ctrl: AvPlayerController): void => {
        ctrl.silenceAndPauseNow(true);
        void ctrl.release();
      }
    );

  static stashStoryToPlayer(
    bvid: string,
    cid: number,
    ctrl: AvPlayerController,
    bundle: PlayStreamBundle | null,
    isHdr: boolean,
    wasPlaying: boolean,
    posMs: number,
    durationMs: number,
    videoW: number,
    videoH: number,
    qualityId: number,
    acceptQualities: number[],
    playbackSpeed: number
  ): boolean {
    const ok: boolean = PlayerInstanceHandoff.store.stash({
      channel: 'story_to_player',
      bvid: bvid,
      cid: cid,
      ctrl: ctrl,
      bundle: bundle !== null ? bundle : ctrl.getActiveStreamBundle(),
      isHdr: isHdr || ctrl.isHdrActive(),
      wasPlaying: wasPlaying,
      posMs: posMs,
      durationMs: durationMs,
      videoW: videoW,
      videoH: videoH,
      qualityId: qualityId,
      acceptQualities: acceptQualities,
      playbackSpeed: playbackSpeed,
      savedAtMs: Date.now()
    }, PLAYER_INSTANCE_HANDOFF_TTL_MS);
    if (ok) {
      hilog.info(0x0000, 'BalaHandoff', '%{public}s',
        'stash story->player bv=' + bvid + ' cid=' + String(cid) + ' playing=' + (wasPlaying ? '1' : '0') + ' pos=' + String(posMs));
    }
    return ok;
  }

  static claimStoryToPlayer(bvid: string, cid: number): AvPlayerHandoffPayload | null {
    const claimed: AvPlayerHandoffPayload | null =
      PlayerInstanceHandoff.store.claim('story_to_player', bvid, cid, PLAYER_INSTANCE_HANDOFF_TTL_MS);
    if (claimed !== null) {
      hilog.info(0x0000, 'BalaHandoff', '%{public}s',
        'claim story->player bv=' + claimed.bvid + ' cid=' + String(claimed.cid) + ' st=' + claimed.ctrl.getState() + ' pos=' + String(claimed.ctrl.getCurrentPosMs()));
    }
    return claimed;
  }

  static stashPlayerToStory(
    bvid: string,
    cid: number,
    ctrl: AvPlayerController,
    bundle: PlayStreamBundle | null,
    isHdr: boolean,
    wasPlaying: boolean,
    posMs: number,
    durationMs: number,
    videoW: number,
    videoH: number,
    qualityId: number,
    acceptQualities: number[],
    playbackSpeed: number
  ): boolean {
    const ok: boolean = PlayerInstanceHandoff.store.stash({
      channel: 'player_to_story',
      bvid: bvid,
      cid: cid,
      ctrl: ctrl,
      bundle: bundle !== null ? bundle : ctrl.getActiveStreamBundle(),
      isHdr: isHdr || ctrl.isHdrActive(),
      wasPlaying: wasPlaying,
      posMs: posMs,
      durationMs: durationMs,
      videoW: videoW,
      videoH: videoH,
      qualityId: qualityId,
      acceptQualities: acceptQualities,
      playbackSpeed: playbackSpeed,
      savedAtMs: Date.now()
    }, PLAYER_INSTANCE_HANDOFF_TTL_MS);
    if (ok) {
      hilog.info(0x0000, 'BalaHandoff', '%{public}s',
        'stash player->story bv=' + bvid + ' cid=' + String(cid) + ' playing=' + (wasPlaying ? '1' : '0') + ' pos=' + String(posMs));
    }
    return ok;
  }

  static claimPlayerToStory(bvid: string, cid: number): AvPlayerHandoffPayload | null {
    const claimed: AvPlayerHandoffPayload | null =
      PlayerInstanceHandoff.store.claim('player_to_story', bvid, cid, PLAYER_INSTANCE_HANDOFF_TTL_MS);
    if (claimed !== null) {
      hilog.info(0x0000, 'BalaHandoff', '%{public}s',
        'claim player->story bv=' + claimed.bvid + ' cid=' + String(claimed.cid) + ' st=' + claimed.ctrl.getState() + ' pos=' + String(claimed.ctrl.getCurrentPosMs()));
    }
    return claimed;
  }

  static clearStoryToPlayer(releaseCtrl: boolean = true): void {
    PlayerInstanceHandoff.store.clearChannel('story_to_player', releaseCtrl);
  }

  static clearPlayerToStory(releaseCtrl: boolean = true): void {
    PlayerInstanceHandoff.store.clearChannel('player_to_story', releaseCtrl);
  }

  static disposeAll(): void {
    PlayerInstanceHandoff.store.disposeAll();
  }
}
