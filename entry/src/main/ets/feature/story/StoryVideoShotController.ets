import { VideoShotInfo } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { NetUtil } from '../../core/net/NetUtil';
import {
  resolveVideoShotFrame,
  VideoShotCache,
  VideoShotFrameLoc
} from '../../core/player/VideoShotPreview';

/**
 * Story 竖屏连刷进度预览雪碧图响应式状态模型（与 StoryPage 主树隔离，拖动时局部刷新）：
 */
@Observed
export class StoryVideoShotModel {
  sheetUrl: string = '';
  col: number = 0;
  row: number = 0;
  rev: number = 0;
  imgXSize: number = 160;
  imgYSize: number = 90;

  reset(): void {
    this.sheetUrl = '';
    this.col = 0;
    this.row = 0;
    this.rev = 0;
    this.imgXSize = 160;
    this.imgYSize = 90;
  }
}

/**
 * Story 竖屏连刷缩略图雪碧图控制器：
 * - 按当前播放条目按需拉取 `/x/player/videoshot` 元数据，Wi-Fi 下延后静默预热首张雪碧图，避免快划连刷抢占带宽；
 * - 切条目或离页时自动递增代际号并回收 PixelMap，杜绝跨视频串图与原生位图泄漏。
 */
export class StoryVideoShotController {
  readonly model: StoryVideoShotModel = new StoryVideoShotModel();
  readonly cache: VideoShotCache = new VideoShotCache();

  private activeBvid: string = '';
  private activeCid: number = 0;
  private videoShot: VideoShotInfo | null = null;
  private requestedKey: string = '';
  private lastFrameKey: string = '';
  private slideSeq: number = 0;
  private warmTimer: number = -1;
  private disposed: boolean = false;

  resetForSlide(bvid: string, cid: number): void {
    this.clearWarmTimer();
    this.slideSeq += 1;
    this.activeBvid = bvid;
    this.activeCid = cid;
    this.videoShot = null;
    this.requestedKey = '';
    this.lastFrameKey = '';
    this.model.reset();
    this.cache.clear(true);
  }

  preloadForActive(bvid: string, cid: number): void {
    if (this.disposed || bvid === '') {
      return;
    }
    this.activeBvid = bvid;
    if (cid > 0) {
      this.activeCid = cid;
    }
    if (NetUtil.isCellular()) {
      return;
    }
    this.clearWarmTimer();
    const seq: number = this.slideSeq;
    this.warmTimer = setTimeout(() => {
      this.warmTimer = -1;
      if (this.disposed || seq !== this.slideSeq || this.activeBvid !== bvid || NetUtil.isCellular()) {
        return;
      }
      this.requestMeta(bvid, this.activeCid, seq, false, () => false, () => 0);
    }, 2200);
  }

  syncAtMs(
    ms: number,
    bvid: string,
    cid: number,
    isSeekingNow: () => boolean,
    getLatestMs: () => number
  ): void {
    if (this.disposed || bvid === '') {
      this.model.sheetUrl = '';
      this.lastFrameKey = '';
      return;
    }
    if (bvid !== this.activeBvid || (cid > 0 && this.activeCid > 0 && cid !== this.activeCid)) {
      this.resetForSlide(bvid, cid);
    } else if (cid > 0 && this.activeCid <= 0) {
      this.activeCid = cid;
    }

    const shot: VideoShotInfo | null = this.videoShot;
    if (shot === null) {
      this.model.sheetUrl = '';
      this.lastFrameKey = '';
      this.requestMeta(bvid, this.activeCid, this.slideSeq, true, isSeekingNow, getLatestMs);
      return;
    }

    const loc: VideoShotFrameLoc | null = resolveVideoShotFrame(shot, ms);
    if (loc === null) {
      this.model.sheetUrl = '';
      this.lastFrameKey = '';
      return;
    }
    const frameKey: string = String(loc.sheetIdx) + ':' + String(loc.col) + ':' + String(loc.row);
    if (frameKey === this.lastFrameKey &&
      this.model.sheetUrl === loc.sheetUrl &&
      this.cache.hasSheet(loc.sheetUrl)) {
      return;
    }
    if (this.cache.hasSheet(loc.sheetUrl)) {
      this.model.sheetUrl = loc.sheetUrl;
      this.model.col = loc.col;
      this.model.row = loc.row;
      this.model.rev += 1;
      this.lastFrameKey = frameKey;
      if (loc.nextSheetUrl !== '' && !this.cache.hasSheet(loc.nextSheetUrl) && !this.cache.isFailed(loc.nextSheetUrl)) {
        void this.cache.ensureSheet(loc.nextSheetUrl, shot);
      }
      return;
    }
    const reqSeq: number = this.slideSeq;
    void this.cache.ensureSheet(loc.sheetUrl, shot).then((ok: boolean) => {
      if (!ok || this.disposed || reqSeq !== this.slideSeq || this.videoShot !== shot || !isSeekingNow()) {
        return;
      }
      const latestLoc: VideoShotFrameLoc | null = resolveVideoShotFrame(this.videoShot, getLatestMs());
      if (latestLoc === null || !this.cache.hasSheet(latestLoc.sheetUrl)) {
        return;
      }
      this.model.sheetUrl = latestLoc.sheetUrl;
      this.model.col = latestLoc.col;
      this.model.row = latestLoc.row;
      this.model.rev += 1;
      this.lastFrameKey = String(latestLoc.sheetIdx) + ':' + String(latestLoc.col) + ':' + String(latestLoc.row);
    });
  }

  dispose(): void {
    this.disposed = true;
    this.clearWarmTimer();
    this.slideSeq += 1;
    this.videoShot = null;
    this.requestedKey = '';
    this.lastFrameKey = '';
    this.model.reset();
    this.cache.clear(false);
  }

  private clearWarmTimer(): void {
    if (this.warmTimer >= 0) {
      clearTimeout(this.warmTimer);
      this.warmTimer = -1;
    }
  }

  private requestMeta(
    bvid: string,
    cid: number,
    reqSeq: number,
    fromSeek: boolean,
    isSeekingNow: () => boolean,
    getLatestMs: () => number
  ): void {
    const reqKey: string = bvid + ':' + String(cid > 0 ? cid : 0);
    if (this.requestedKey === reqKey) {
      return;
    }
    if (cid <= 0 && this.videoShot !== null) {
      return;
    }
    this.requestedKey = reqKey;
    void BiliVideoApi.fetchVideoShot(bvid, cid).then((vs: VideoShotInfo | null) => {
      if (this.disposed || reqSeq !== this.slideSeq || bvid !== this.activeBvid) {
        return;
      }
      if (cid > 0 && this.activeCid > 0 && cid !== this.activeCid) {
        return;
      }
      if (vs === null) {
        if (this.requestedKey === reqKey) {
          this.requestedKey = '';
        }
        return;
      }
      this.videoShot = vs;
      this.model.imgXSize = vs.imgXSize > 0 ? vs.imgXSize : 160;
      this.model.imgYSize = vs.imgYSize > 0 ? vs.imgYSize : 90;
      if (vs.images.length === 0) {
        return;
      }
      if (fromSeek || isSeekingNow()) {
        if (isSeekingNow()) {
          this.syncAtMs(getLatestMs(), bvid, this.activeCid, isSeekingNow, getLatestMs);
        } else if (!NetUtil.isCellular()) {
          void this.cache.ensureSheet(vs.images[0], vs);
        }
      } else if (!NetUtil.isCellular()) {
        void this.cache.ensureSheet(vs.images[0], vs);
      }
    });
  }
}
