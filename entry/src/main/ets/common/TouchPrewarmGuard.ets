import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import { shouldCancelTouchPrewarmByMove } from '../feature/dynamic/DynamicSwipePolicy';
import { Motion } from './Motion';
import {
  shouldArmTouchPrewarmOnDown,
  shouldFlushTouchPrewarmOnUp,
  TOUCH_PREWARM_CONFIRM_DELAY_MS
} from './ScrollPerfRules';

/**
 * 统一触屏预热点击意图确认与位移防误触守卫（全仓视频/番剧/选集/动态/首页卡片共用）：
 * - 鸿蒙 ArkUI 在 Scroll / PanGesture 接管触摸时往往仅派发 Down -> Move -> Up 而不派发 Cancel；
 * - 若在 TouchType.Down 第 0ms 立即启动 PlayPreloadCache.warmOnTouch / warmBangumi，每次滑屏都会在位移超过
 *   10vp 之前就已经发出 detail/playurl 网络请求并触发 AvPlayerController.warmPool() 原生实例创建，引发滚动掉帧；
 * - 本守卫在滚动/转场期间直接跳过，常规按下先装填 56ms 点击意图确认定时器：
 *   1. 若 56ms 内手指滑动 > 10vp 或 Cancel，零网络/零播放器创建直接取消；
 *   2. 若 56ms 内无位移抬手（极速点击），在 TouchType.Up 立即起飞预热，仍早于 onClick 建页；
 *   3. 若按住 >= 56ms 且无位移，定时器到期起飞预热，保留正常点击的秒开收益。
 */
export class TouchPrewarmGuard {
  private downX: number = 0;
  private downY: number = 0;
  private bvid: string = '';
  private cid: number = 0;
  private qn: number | undefined = undefined;
  private pgcSid: number = 0;
  private pgcEp: number = 0;
  private fired: boolean = false;
  private pendingTimer: number = -1;

  private clearPendingTimer(): void {
    if (this.pendingTimer >= 0) {
      clearTimeout(this.pendingTimer);
      this.pendingTimer = -1;
    }
  }

  private resetTrackingOnly(): void {
    this.clearPendingTimer();
    this.bvid = '';
    this.cid = 0;
    this.qn = undefined;
    this.pgcSid = 0;
    this.pgcEp = 0;
    this.fired = false;
  }

  private firePendingNow(): void {
    if (this.fired) {
      return;
    }
    if (HomeRcmdCache.isUserScrolling() || Motion.isTransitionPriorityActive()) {
      this.resetTrackingOnly();
      return;
    }
    if (this.bvid !== '') {
      this.fired = true;
      if (this.qn !== undefined) {
        PlayPreloadCache.warmOnTouch(this.bvid, this.cid, this.qn);
      } else {
        PlayPreloadCache.warmOnTouch(this.bvid, this.cid);
      }
    } else if (this.pgcSid > 0 || this.pgcEp > 0) {
      this.fired = true;
      PlayPreloadCache.warmBangumi(this.pgcSid, this.pgcEp, true);
    }
  }

  /** 已确认进入 onClick 打开链路时调用：仅清理尚未触发的延迟定时器，绝不撤销已起飞的预热缓存。 */
  disarm(): void {
    this.resetTrackingOnly();
  }

  clear(): void {
    this.clearPendingTimer();
    if (this.fired) {
      if (this.bvid !== '') {
        PlayPreloadCache.cancelTouchPrewarm(this.bvid, this.cid);
      }
      if (this.pgcSid > 0 || this.pgcEp > 0) {
        PlayPreloadCache.cancelTouchBangumi(this.pgcSid, this.pgcEp);
      }
    }
    this.bvid = '';
    this.cid = 0;
    this.qn = undefined;
    this.pgcSid = 0;
    this.pgcEp = 0;
    this.fired = false;
  }

  handleMediaTouch(
    ev: TouchEvent,
    bvid: string,
    cid: number = 0,
    qn?: number,
    pgcSid: number = 0,
    pgcEp: number = 0,
    blocked: boolean = false
  ): void {
    if (bvid === '' && pgcSid <= 0 && pgcEp <= 0) {
      return;
    }
    if (ev.type === TouchType.Down && ev.touches.length > 0) {
      if (!shouldArmTouchPrewarmOnDown(
        blocked,
        HomeRcmdCache.isUserScrolling(),
        Motion.isTransitionPriorityActive()
      )) {
        this.clear();
        return;
      }
      this.clear();
      this.downX = ev.touches[0].displayX;
      this.downY = ev.touches[0].displayY;
      this.fired = false;
      if (bvid !== '') {
        this.bvid = bvid;
        this.cid = cid;
        this.qn = qn;
        this.pgcSid = 0;
        this.pgcEp = 0;
      } else {
        this.bvid = '';
        this.cid = 0;
        this.qn = undefined;
        this.pgcSid = pgcSid;
        this.pgcEp = pgcEp;
      }
      this.pendingTimer = setTimeout(() => {
        this.pendingTimer = -1;
        this.firePendingNow();
      }, TOUCH_PREWARM_CONFIRM_DELAY_MS);
    } else if (ev.type === TouchType.Move && ev.touches.length > 0 &&
      (this.bvid !== '' || this.pgcSid > 0 || this.pgcEp > 0)) {
      if (shouldCancelTouchPrewarmByMove(
        this.downX,
        this.downY,
        ev.touches[0].displayX,
        ev.touches[0].displayY
      )) {
        this.clear();
      }
    } else if (ev.type === TouchType.Cancel) {
      this.clear();
    } else if (ev.type === TouchType.Up) {
      const hasPending: boolean = this.pendingTimer >= 0 && !this.fired &&
        (this.bvid !== '' || this.pgcSid > 0 || this.pgcEp > 0);
      this.clearPendingTimer();
      if (shouldFlushTouchPrewarmOnUp(
        hasPending,
        HomeRcmdCache.isUserScrolling(),
        Motion.isTransitionPriorityActive()
      )) {
        this.firePendingNow();
      }
      this.resetTrackingOnly();
    }
  }

  handleVideoTouch(ev: TouchEvent, bvid: string, cid: number = 0, qn?: number, blocked: boolean = false): void {
    this.handleMediaTouch(ev, bvid, cid, qn, 0, 0, blocked);
  }

  handleBangumiTouch(ev: TouchEvent, seasonId: number, epId: number, blocked: boolean = false): void {
    this.handleMediaTouch(ev, '', 0, undefined, seasonId, epId, blocked);
  }
}
