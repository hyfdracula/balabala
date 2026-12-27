import { InAppPipPayload, VideoCardItem } from '../../common/Types';
import { BiliUserApi, UpCollectionVideosPage, UpVideosCursorPage } from '../../core/api/BiliUserApi';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import {
  appendUpSpaceUniqueVideos,
  findUpSpacePlayingVideoIndex,
  hasUpSpacePlayingTarget,
  isUpSpacePlayingTargetEqual,
  mergeUpSpaceCursorLocatedWindow,
  prependUpSpaceCursorPrevPage,
  resolveUpSpaceEffectivePlayingTarget,
  resolveUpSpaceLiveSyncTarget,
  resolveUpSpacePlayingRowTarget,
  shouldAttemptUpSpaceCursorLocate,
  shouldDockOuterForUpSpaceLocate,
  shouldShowUpSpaceLocatePill,
  UP_SPACE_COLLECTION_LOCATE_MAX_EXTRA_PAGES,
  UpSpaceAppendResult,
  UpSpaceLocateRowTarget,
  UpSpaceMergedVideoWindow,
  UpSpacePlayingTarget,
  UpSpacePrependResult
} from './UpSpacePlayingLocateRules';

export interface UpSpaceCursorLocateOutcome {
  ok: boolean;
  items: VideoCardItem[];
  hasPrev: boolean;
  hasMore: boolean;
  totalCount: number;
  firstAid: number;
  lastAid: number;
}

export interface UpSpaceCursorPrevOutcome {
  ok: boolean;
  items: VideoCardItem[];
  addedCount: number;
  hasPrev: boolean;
  firstAid: number;
}

export interface UpSpaceCursorNextOutcome {
  ok: boolean;
  items: VideoCardItem[];
  addedCount: number;
  hasMore: boolean;
  lastAid: number;
}

export interface UpSpaceColPrefetchOutcome {
  items: VideoCardItem[];
  hasMore: boolean;
  nextPageNum: number;
  totalCount: number;
  found: boolean;
}

export interface UpSpaceExecuteLocateOpts {
  tab: string;
  smooth: boolean;
  forceManual: boolean;
  items: VideoCardItem[];
  cols: number;
  leadingCount: number;
  hasPrevBanner: boolean;
  dockY: number;
  outerScroller: Scroller;
  listScroller: Scroller;
  onSyncDocked: (y: number) => void;
  onAfterLocate: () => void;
}

export interface UpSpacePillEvalOpts {
  activeTab: string;
  hasCollectionFilter: boolean;
  hasActiveCollection: boolean;
  searchKeyword: string;
  loadedItems: VideoCardItem[];
  cols: number;
  leadingCount: number;
  outerDocked: boolean;
  loading: boolean;
}

/**
 * UP 主空间当前播放视频高亮与自动定位控制器：
 * - 从 UpSpacePage 抽离游标定位、前向补页、后向游标分页、合集多页预探与落位校验定时器的状态编排；
 * - 避免在宿主页面引入额外非渲染状态与定时器泄漏。
 */
export class UpSpacePlayingLocateController {
  target: UpSpacePlayingTarget = { bvid: '', aid: 0 };
  videosCursorMode: boolean = false;
  firstRawVideoAid: number = 0;
  initialPage1Videos: VideoCardItem[] = [];
  notInArchive: boolean = false;
  videoVisibleStart: number = -1;
  videoVisibleEnd: number = -1;
  colDetailVisibleStart: number = -1;
  colDetailVisibleEnd: number = -1;
  initialVideoLocateDone: boolean = false;
  initialColLocateDone: boolean = false;
  userTouchedVideoList: boolean = false;
  userTouchedColList: boolean = false;

  private disposed: boolean = false;
  private locateTimer: number = -1;
  private verifyTimer: number = -1;
  private prependTimer: number = -1;

  initFromRouteAndLive(
    routeBvid: string | undefined,
    routeAid: number | undefined,
    spaceMid: number,
    audioActive: boolean
  ): UpSpacePlayingTarget {
    this.disposed = false;
    const pip: InAppPipPayload | undefined = AppStorage.get<InAppPipPayload>('inAppPipPayload');
    const audioTrack = audioActive ? AudioPlayerManager.shared().getCurrentTrack() : null;
    const audioValid: boolean = audioTrack !== null && audioTrack.isLive !== true;
    this.target = resolveUpSpaceEffectivePlayingTarget(
      routeBvid,
      routeAid,
      spaceMid,
      pip !== undefined ? pip.bvid : undefined,
      pip !== undefined ? pip.aid : undefined,
      pip !== undefined ? pip.ownerMid : 0,
      pip !== undefined && pip.isLive === true,
      audioValid,
      audioValid && audioTrack !== null ? audioTrack.bvid : undefined,
      audioValid && audioTrack !== null ? audioTrack.aid : undefined,
      audioValid && audioTrack !== null ? audioTrack.artistMid : 0
    );
    this.notInArchive = false;
    return this.target;
  }

  syncFromLive(spaceMid: number, audioActive: boolean): boolean {
    if (this.disposed) {
      return false;
    }
    const pip: InAppPipPayload | undefined = AppStorage.get<InAppPipPayload>('inAppPipPayload');
    const audioTrack = audioActive ? AudioPlayerManager.shared().getCurrentTrack() : null;
    const audioValid: boolean = audioTrack !== null && audioTrack.isLive !== true;
    const next: UpSpacePlayingTarget = resolveUpSpaceLiveSyncTarget(
      this.target,
      spaceMid,
      pip !== undefined ? pip.bvid : undefined,
      pip !== undefined ? pip.aid : undefined,
      pip !== undefined ? pip.ownerMid : 0,
      pip !== undefined && pip.isLive === true,
      audioValid,
      audioValid && audioTrack !== null ? audioTrack.bvid : undefined,
      audioValid && audioTrack !== null ? audioTrack.aid : undefined,
      audioValid && audioTrack !== null ? audioTrack.artistMid : 0
    );
    if (!isUpSpacePlayingTargetEqual(this.target, next)) {
      this.target = next;
      this.notInArchive = false;
      return true;
    }
    return false;
  }

  hasTarget(): boolean {
    return hasUpSpacePlayingTarget(this.target);
  }

  clearTimers(): void {
    if (this.locateTimer >= 0) {
      clearTimeout(this.locateTimer);
      this.locateTimer = -1;
    }
    if (this.verifyTimer >= 0) {
      clearTimeout(this.verifyTimer);
      this.verifyTimer = -1;
    }
    if (this.prependTimer >= 0) {
      clearTimeout(this.prependTimer);
      this.prependTimer = -1;
    }
  }

  schedulePostPrependScroll(addedCount: number, cols: number, leading: number, scroller: Scroller, onDone: () => void): void {
    if (this.prependTimer >= 0) {
      clearTimeout(this.prependTimer);
      this.prependTimer = -1;
    }
    const addedRows: number = Math.floor(addedCount / Math.max(1, cols));
    this.prependTimer = setTimeout(() => {
      this.prependTimer = -1;
      if (this.disposed) {
        return;
      }
      try {
        scroller.scrollToIndex(leading + Math.max(0, addedRows - 1), false, ScrollAlign.START);
      } catch (_e) {
      }
      onDone();
    }, 24);
  }

  dispose(): void {
    this.disposed = true;
    this.clearTimers();
  }

  resetCursorMode(): void {
    this.videosCursorMode = false;
    this.firstRawVideoAid = 0;
  }

  cachePage1(items: VideoCardItem[]): void {
    this.initialPage1Videos = items.slice();
  }

  shouldAttemptCursorLocate(
    page1Items: VideoCardItem[],
    page1HasMore: boolean,
    sortBy: string,
    searchKeyword: string,
    hasCollectionFilter: boolean
  ): boolean {
    return shouldAttemptUpSpaceCursorLocate(
      this.target,
      page1Items,
      page1HasMore,
      sortBy,
      searchKeyword,
      hasCollectionFilter,
      this.notInArchive
    );
  }

  async fetchCursorLocatedWindow(
    mid: number,
    order: string,
    page1Fallback: VideoCardItem[],
    fallbackTotalCount: number,
    isStillValid: () => boolean
  ): Promise<UpSpaceCursorLocateOutcome> {
    const empty: UpSpaceCursorLocateOutcome = {
      ok: false, items: [], hasPrev: false, hasMore: false, totalCount: fallbackTotalCount, firstAid: 0, lastAid: 0
    };
    if (!this.hasTarget() || this.target.aid <= 0) {
      return empty;
    }
    const locPage: UpVideosCursorPage = await BiliUserApi.fetchUpVideosCursorPage(
      mid,
      this.target.aid,
      order,
      'locate'
    );
    if (this.disposed || !isStillValid()) {
      return empty;
    }
    if (!locPage.ok || locPage.items.length === 0 ||
      findUpSpacePlayingVideoIndex(locPage.items, this.target.bvid, this.target.aid) < 0) {
      if (locPage.notFound === true || (locPage.ok && locPage.items.length > 0)) {
        this.notInArchive = true;
      }
      return empty;
    }
    let prevItems: VideoCardItem[] = [];
    let prevHasPrev: boolean = locPage.hasPrev;
    if (locPage.hasPrev && locPage.firstAid > 0) {
      const prevPage: UpVideosCursorPage = await BiliUserApi.fetchUpVideosCursorPage(
        mid,
        locPage.firstAid,
        order,
        'prev'
      );
      if (this.disposed || !isStillValid()) {
        return empty;
      }
      if (prevPage.ok) {
        prevItems = prevPage.items;
        prevHasPrev = prevPage.hasPrev;
      }
    }
    const merged: UpSpaceMergedVideoWindow = mergeUpSpaceCursorLocatedWindow(
      page1Fallback,
      prevItems,
      prevHasPrev,
      locPage.items,
      locPage.hasNext,
      order === 'pubdate'
    );
    this.videosCursorMode = true;
    this.firstRawVideoAid = merged.firstAid;
    return {
      ok: true,
      items: merged.items,
      hasPrev: merged.hasPrev,
      hasMore: merged.hasMore,
      totalCount: locPage.totalCount > 0 ? locPage.totalCount : fallbackTotalCount,
      firstAid: merged.firstAid,
      lastAid: merged.lastAid
    };
  }

  async fetchCursorPrevPage(
    mid: number,
    order: string,
    currentVideos: VideoCardItem[],
    isStillValid: () => boolean
  ): Promise<UpSpaceCursorPrevOutcome> {
    if (this.firstRawVideoAid <= 0) {
      return { ok: false, items: currentVideos, addedCount: 0, hasPrev: false, firstAid: 0 };
    }
    const prevPage: UpVideosCursorPage = await BiliUserApi.fetchUpVideosCursorPage(
      mid,
      this.firstRawVideoAid,
      order,
      'prev'
    );
    if (this.disposed || !isStillValid() || !prevPage.ok) {
      return { ok: false, items: currentVideos, addedCount: 0, hasPrev: true, firstAid: this.firstRawVideoAid };
    }
    const res: UpSpacePrependResult = prependUpSpaceCursorPrevPage(
      currentVideos,
      prevPage.items,
      prevPage.hasPrev,
      this.initialPage1Videos,
      order === 'pubdate'
    );
    this.firstRawVideoAid = res.firstAid;
    return {
      ok: true,
      items: res.items,
      addedCount: res.addedCount,
      hasPrev: res.hasPrev,
      firstAid: res.firstAid
    };
  }

  async fetchCursorNextPage(
    mid: number,
    order: string,
    currentVideos: VideoCardItem[],
    lastAid: number,
    isStillValid: () => boolean
  ): Promise<UpSpaceCursorNextOutcome> {
    const anchor: number = lastAid > 0
      ? lastAid
      : (currentVideos.length > 0 ? currentVideos[currentVideos.length - 1].aid : 0);
    if (anchor <= 0) {
      return { ok: false, items: currentVideos, addedCount: 0, hasMore: false, lastAid: 0 };
    }
    const nextPage: UpVideosCursorPage = await BiliUserApi.fetchUpVideosCursorPage(
      mid,
      anchor,
      order,
      'next'
    );
    if (this.disposed || !isStillValid() || !nextPage.ok) {
      return { ok: false, items: currentVideos, addedCount: 0, hasMore: true, lastAid: anchor };
    }
    const app: UpSpaceAppendResult = appendUpSpaceUniqueVideos(currentVideos, nextPage.items);
    return {
      ok: true,
      items: app.items,
      addedCount: app.addedCount,
      hasMore: nextPage.hasNext && app.addedCount > 0,
      lastAid: app.lastAid > 0 ? app.lastAid : nextPage.lastAid
    };
  }

  async prefetchCollectionPagesForLocate(
    mid: number,
    colId: number,
    kind: string,
    reverse: boolean,
    upName: string,
    upFace: string,
    page1Items: VideoCardItem[],
    page1HasMore: boolean,
    page1Total: number,
    isStillValid: () => boolean
  ): Promise<UpSpaceColPrefetchOutcome> {
    let items: VideoCardItem[] = page1Items;
    let hasMore: boolean = page1HasMore;
    let nextPage: number = 2;
    let totalCount: number = page1Total;
    if (findUpSpacePlayingVideoIndex(items, this.target.bvid, this.target.aid) >= 0) {
      return { items: items, hasMore: hasMore, nextPageNum: nextPage, totalCount: totalCount, found: true };
    }
    for (let step = 0; step < UP_SPACE_COLLECTION_LOCATE_MAX_EXTRA_PAGES && hasMore; step++) {
      const pageRes: UpCollectionVideosPage = await BiliUserApi.fetchUpCollectionVideosPage(
        mid,
        colId,
        kind,
        nextPage,
        reverse,
        upName,
        upFace
      );
      if (this.disposed || !isStillValid() || !pageRes.ok) {
        break;
      }
      if (pageRes.totalCount > 0) {
        totalCount = pageRes.totalCount;
      }
      const app: UpSpaceAppendResult = appendUpSpaceUniqueVideos(items, pageRes.items);
      items = app.items;
      if (app.addedCount > 0) {
        nextPage += 1;
      }
      hasMore = pageRes.hasMore && app.addedCount > 0;
      if (findUpSpacePlayingVideoIndex(items, this.target.bvid, this.target.aid) >= 0) {
        return { items: items, hasMore: hasMore, nextPageNum: nextPage, totalCount: totalCount, found: true };
      }
    }
    return { items: items, hasMore: hasMore, nextPageNum: nextPage, totalCount: totalCount, found: false };
  }

  scheduleLocate(runFn: () => void): void {
    this.clearTimers();
    this.locateTimer = setTimeout(() => {
      this.locateTimer = -1;
      if (!this.disposed) {
        runFn();
      }
    }, 32);
  }

  executeLocate(opts: UpSpaceExecuteLocateOpts): void {
    if (this.disposed) {
      return;
    }
    if (!opts.forceManual) {
      if (opts.tab === 'video' && this.userTouchedVideoList) {
        return;
      }
      if (opts.tab === 'collection' && this.userTouchedColList) {
        return;
      }
    }
    const flatIdx: number = findUpSpacePlayingVideoIndex(opts.items, this.target.bvid, this.target.aid);
    if (flatIdx < 0) {
      opts.onAfterLocate();
      return;
    }
    const rowTarget: UpSpaceLocateRowTarget = resolveUpSpacePlayingRowTarget(flatIdx, opts.cols, opts.leadingCount);
    if (opts.tab === 'video') {
      this.initialVideoLocateDone = true;
    } else {
      this.initialColLocateDone = true;
    }
    if (shouldDockOuterForUpSpaceLocate(rowTarget.rowIdx, opts.hasPrevBanner)) {
      try {
        opts.outerScroller.scrollTo({ xOffset: 0, yOffset: opts.dockY, animation: false });
        opts.onSyncDocked(opts.dockY);
      } catch (_e) {
      }
      try {
        opts.listScroller.scrollToIndex(rowTarget.listIdx, opts.smooth, ScrollAlign.CENTER);
      } catch (_e) {
      }
      this.verifyTimer = setTimeout(() => {
        this.verifyTimer = -1;
        if (this.disposed) {
          return;
        }
        if (!opts.forceManual &&
          ((opts.tab === 'video' && this.userTouchedVideoList) || (opts.tab === 'collection' && this.userTouchedColList))) {
          return;
        }
        const visStart: number = opts.tab === 'collection' ? this.colDetailVisibleStart : this.videoVisibleStart;
        const visEnd: number = opts.tab === 'collection' ? this.colDetailVisibleEnd : this.videoVisibleEnd;
        const landed: boolean = visStart >= 0 && visEnd >= visStart &&
          rowTarget.listIdx >= visStart && rowTarget.listIdx <= visEnd;
        if (!landed) {
          try {
            opts.listScroller.scrollToIndex(rowTarget.listIdx, false, ScrollAlign.CENTER);
          } catch (_e) {
          }
        }
        opts.onAfterLocate();
      }, 140);
    } else if (opts.forceManual) {
      try {
        opts.listScroller.scrollEdge(Edge.Top);
        opts.outerScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: opts.smooth });
      } catch (_e) {
      }
    }
    opts.onAfterLocate();
  }

  computePillVisible(opts: UpSpacePillEvalOpts): boolean {
    const visStart: number = opts.activeTab === 'collection' ? this.colDetailVisibleStart : this.videoVisibleStart;
    const visEnd: number = opts.activeTab === 'collection' ? this.colDetailVisibleEnd : this.videoVisibleEnd;
    return shouldShowUpSpaceLocatePill({
      activeTab: opts.activeTab,
      hasTarget: this.hasTarget(),
      targetNotInArchive: this.notInArchive,
      hasCollectionFilter: opts.hasCollectionFilter,
      hasActiveCollection: opts.hasActiveCollection,
      searchKeyword: opts.searchKeyword,
      loadedItems: opts.loadedItems,
      targetBvid: this.target.bvid,
      targetAid: this.target.aid,
      cols: Math.max(1, opts.cols),
      leadingCount: opts.leadingCount,
      visibleStart: visStart,
      visibleEnd: visEnd,
      outerDocked: opts.outerDocked,
      loading: opts.loading
    });
  }
}
