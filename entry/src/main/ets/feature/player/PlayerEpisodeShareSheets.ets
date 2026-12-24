import { ArrayDataSource } from '../../common/ArrayDataSource';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  ResolvedQqShareConfig,
  qqShareStyleLabel,
  resolveEffectiveQqShareConfig
} from '../../common/QqShareProtocol';
import {
  ResolvedWechatShareConfig,
  resolveEffectiveWechatShareConfig,
  wechatShareSceneLabel,
  wechatShareStyleLabel
} from '../../common/WechatShareProtocol';
import { EmotePickerBar } from '../../common/RichEmoteText';
import {
  ShareActionCardStyleTokens,
  resolveShareActionCardStyle
} from '../../common/ShareCardRules';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CoverWatchProgressOverlay, WatchProgressInlineTag } from '../../common/WatchProgressBar';
import {
  VideoPagePart,
  VideoSeasonEpisode,
  VideoViewPoint,
  WhisperSessionItem
} from '../../common/Types';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { formatSeasonSubscribeLabel } from '../../core/api/SeasonSubscribeHelper';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { WatchProgressSummary, formatSeasonWatchedHeader } from '../../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import {
  buildEpisodeLocateSig,
  buildStableChapterListItems,
  ChapterListEntry,
  EPISODE_SMOOTH_SCROLL_MAX_DISTANCE,
  resolveActivePartIndex,
  resolveEpisodeDisplayIndex,
  resolveEpisodeInitialIndex,
  shouldRelocateEpisodeOnExtentChange,
  shouldRetryEpisodeLocateAfterSettle,
  shouldScrollToEpisodeLocate,
  shouldUseSmoothEpisodeScroll
} from './PlayerEpisodeLocateHelpers';
import { formatPlayerSeasonPreviewToggleLabel } from './PlayerSeasonCardHelpers';

interface OrderedSeasonEpisode {
  ep: VideoSeasonEpisode;
  origIdx: number;
  active: boolean;
  stableId: string;
  key: string;
}

interface IndexedPagePart {
  pt: VideoPagePart;
  idx: number;
  active: boolean;
  stableId: string;
  key: string;
}

/** 播放页分 P / 合集 / 番剧正片 / 章节分段三合一选集浮层（支持按下预热流与正序/倒序切换） */
@Component
export struct PlayerEpisodeListSheetView {
  @Prop @Watch('onActiveKindChange') activeKind: string = 'parts'; // 'parts' | 'season' | 'chapters'
  @Prop tabCount: number = 1;
  @Prop hasMultiParts: boolean = false;
  @Prop hasSeasonEpisodes: boolean = false;
  @Prop hasChapters: boolean = false;
  @Prop isBangumi: boolean = false;
  @Prop canSubscribeSeason: boolean = false;
  @Prop seasonSubscribed: boolean = false;
  @Prop seasonSubPending: boolean = false;
  @Prop seasonFavCount: number = 0;
  @Prop videoTitle: string = '';
  @Prop seasonTitle: string = '';
  @Prop @Watch('onEpisodeSourceChange') currentBvid: string = '';
  @Prop @Watch('onEpisodeSourceChange') currentCid: number = 0;
  @Prop currentQuality: number = 80;
  @Prop @Watch('onEpisodeSourceChange') currentPartIdx: number = 0;
  @Prop @Watch('onEpisodeSourceChange') currentSeasonEpIdx: number = 0;
  @Prop @Watch('onChapterStateChange') activeChapterIdx: number = -1;
  @Prop @Watch('onEpisodeSourceChange') pagesDataRev: number = 0;
  @Prop @Watch('onEpisodeSourceChange') seasonDataRev: number = 0;
  @Prop @Watch('onChapterStateChange') metaDataRev: number = 0;
  @Prop @Watch('onChapterLocateNonceChange') chapterLocateNonce: number = 0;
  @Prop @Watch('onSortOrderChange') episodeSortDesc: boolean = false;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  chapterRangeLabelFn: (vp: VideoViewPoint, idx: number) => string = () => '';
  isCurrentSeasonEpFn: (ep: VideoSeasonEpisode) => boolean = () => false;

  onClose: () => void = () => {};
  onSelectKind: (kind: string) => void = () => {};
  onSelectChapter: (vp: VideoViewPoint) => void = () => {};
  onSelectPart: (pt: VideoPagePart) => void = () => {};
  onSelectSeasonEp: (ep: VideoSeasonEpisode) => void = () => {};
  onToggleEpisodeSort: () => void = () => {};
  onToggleSeasonSubscribe: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW) playerSeasonShowPreview: boolean =
    PrefsStore.settings().playerSeasonShowPreview;

  private partsListScroller: ListScroller = new ListScroller();
  private seasonListScroller: ListScroller = new ListScroller();
  private chapterListScroller: ListScroller = new ListScroller();
  private seasonEpSource: ArrayDataSource<OrderedSeasonEpisode> = new ArrayDataSource<OrderedSeasonEpisode>();
  private pagesSource: ArrayDataSource<IndexedPagePart> = new ArrayDataSource<IndexedPagePart>();
  private chaptersSource: ArrayDataSource<ChapterListEntry> = new ArrayDataSource<ChapterListEntry>();
  private lastChapterItems: ChapterListEntry[] = [];
  private disposed: boolean = false;
  private partsListReady: boolean = false;
  private seasonListReady: boolean = false;
  private chapterListReady: boolean = false;
  private partsVisibleStart: number = -1;
  private partsVisibleEnd: number = -1;
  private seasonVisibleStart: number = -1;
  private seasonVisibleEnd: number = -1;
  private chapterVisibleStart: number = -1;
  private chapterVisibleEnd: number = -1;
  private lastPartsListHeightVp: number = 0;
  private lastSeasonListHeightVp: number = 0;
  private lastChapterListHeightVp: number = 0;
  private chapterUserBrowsed: boolean = false;
  private lastLocatedPartSig: string = '';
  private lastLocatedSeasonSig: string = '';
  private lastLocatedChapterSig: string = '';
  private locateTimer: number = -1;
  private partsVerifyTimer: number = -1;
  private seasonVerifyTimer: number = -1;
  private chapterVerifyTimer: number = -1;
  private sortResetTimer: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    this.chapterUserBrowsed = false;
    this.syncEpisodeSources();
    this.syncChapterSource();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearLocateTimer();
    this.clearPartsVerifyTimer();
    this.clearSeasonVerifyTimer();
    this.clearChapterVerifyTimer();
    this.clearSortResetTimer();
    this.partsListReady = false;
    this.seasonListReady = false;
    this.chapterListReady = false;
    this.partsVisibleStart = -1;
    this.partsVisibleEnd = -1;
    this.seasonVisibleStart = -1;
    this.seasonVisibleEnd = -1;
    this.chapterVisibleStart = -1;
    this.chapterVisibleEnd = -1;
    this.lastPartsListHeightVp = 0;
    this.lastSeasonListHeightVp = 0;
    this.lastChapterListHeightVp = 0;
    this.chapterUserBrowsed = false;
    this.lastLocatedPartSig = '';
    this.lastLocatedSeasonSig = '';
    this.lastLocatedChapterSig = '';
  }

  private clearLocateTimer(): void {
    if (this.locateTimer >= 0) {
      clearTimeout(this.locateTimer);
      this.locateTimer = -1;
    }
  }

  private clearPartsVerifyTimer(): void {
    if (this.partsVerifyTimer >= 0) {
      clearTimeout(this.partsVerifyTimer);
      this.partsVerifyTimer = -1;
    }
  }

  private clearSeasonVerifyTimer(): void {
    if (this.seasonVerifyTimer >= 0) {
      clearTimeout(this.seasonVerifyTimer);
      this.seasonVerifyTimer = -1;
    }
  }

  private clearChapterVerifyTimer(): void {
    if (this.chapterVerifyTimer >= 0) {
      clearTimeout(this.chapterVerifyTimer);
      this.chapterVerifyTimer = -1;
    }
  }

  private clearSortResetTimer(): void {
    if (this.sortResetTimer >= 0) {
      clearTimeout(this.sortResetTimer);
      this.sortResetTimer = -1;
    }
  }

  private onActiveKindChange(): void {
    if (this.activeKind === 'chapters') {
      this.chapterUserBrowsed = false;
      this.syncChapterSource();
    } else {
      this.syncEpisodeSources();
    }
    this.scheduleLocateActive(false);
  }

  private onEpisodeSourceChange(): void {
    this.syncEpisodeSources();
    this.syncChapterSource();
    this.scheduleLocateActive(true);
  }

  private onChapterStateChange(): void {
    this.syncChapterSource();
    if (this.activeKind === 'chapters' && (!this.chapterUserBrowsed || this.lastLocatedChapterSig === '')) {
      this.scheduleLocateActive(this.lastLocatedChapterSig !== '');
    }
  }

  private onChapterLocateNonceChange(): void {
    this.chapterUserBrowsed = false;
    this.syncChapterSource();
    if (this.activeKind === 'chapters') {
      this.scheduleLocateActive(false, true);
    }
  }

  private scheduleLocateActive(smooth: boolean, forceRelocate: boolean = false): void {
    this.clearLocateTimer();
    this.locateTimer = setTimeout(() => {
      this.locateTimer = -1;
      if (this.disposed) {
        return;
      }
      if (this.activeKind === 'parts') {
        this.locateParts(smooth, forceRelocate);
      } else if (this.activeKind === 'season') {
        this.locateSeason(smooth, forceRelocate);
      } else if (this.activeKind === 'chapters') {
        this.locateChapters(smooth, forceRelocate);
      }
    }, 16);
  }

  private onSortOrderChange(): void {
    this.syncEpisodeSources();
    const total: number = this.panelData.seasonEpisodes.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.currentSeasonEpIdx, total, this.episodeSortDesc);
    this.lastLocatedSeasonSig = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.seasonDataRev,
      displayIdx,
      total
    );
    this.clearSortResetTimer();
    this.sortResetTimer = setTimeout(() => {
      this.sortResetTimer = -1;
      if (this.disposed || !this.seasonListReady) {
        return;
      }
      try {
        this.seasonListScroller.scrollToIndex(0, false, ScrollAlign.START);
      } catch (_e) {
      }
    }, 16);
  }

  private sheetPages(): VideoPagePart[] {
    return this.pagesDataRev >= 0 ? this.panelData.pages : this.panelData.pages;
  }

  private sheetSeasonEpisodes(): VideoSeasonEpisode[] {
    return this.seasonDataRev >= 0 ? this.panelData.seasonEpisodes : this.panelData.seasonEpisodes;
  }

  private sheetViewPoints(): VideoViewPoint[] {
    return this.metaDataRev >= 0 ? this.panelData.viewPoints : this.panelData.viewPoints;
  }

  private seasonHeaderSubtitle(): string {
    const rev: number = this.watchProgressRev;
    const eps: VideoSeasonEpisode[] = this.sheetSeasonEpisodes();
    const summary: WatchProgressSummary = rev >= -1
      ? WatchProgressSync.countWatchedForEpisodes(eps)
      : { totalCount: eps.length, watchedCount: 0, completedCount: 0 };
    return formatSeasonWatchedHeader(this.currentSeasonEpIdx, eps.length, summary.watchedCount, summary.completedCount);
  }

  private syncEpisodeSources(): void {
    const eps: VideoSeasonEpisode[] = this.panelData.seasonEpisodes;
    const outEp: OrderedSeasonEpisode[] = [];
    const total: number = eps.length;
    const dirTag: string = this.episodeSortDesc ? 'd_' : 'a_';
    if (this.episodeSortDesc) {
      for (let i = total - 1; i >= 0; i--) {
        const ep: VideoSeasonEpisode = eps[i];
        const active: boolean = this.isCurrentSeasonEpFn(ep);
        const stableId: string = 'esheet_' + dirTag + i + '_' + ep.bvid + '_' + ep.cid;
        outEp.push({
          ep: ep,
          origIdx: i,
          active: active,
          stableId: stableId,
          key: stableId + '_' + (active ? '1' : '0')
        });
      }
    } else {
      for (let i = 0; i < total; i++) {
        const ep: VideoSeasonEpisode = eps[i];
        const active: boolean = this.isCurrentSeasonEpFn(ep);
        const stableId: string = 'esheet_' + dirTag + i + '_' + ep.bvid + '_' + ep.cid;
        outEp.push({
          ep: ep,
          origIdx: i,
          active: active,
          stableId: stableId,
          key: stableId + '_' + (active ? '1' : '0')
        });
      }
    }
    this.seasonEpSource.sync(
      outEp,
      (e: OrderedSeasonEpisode) => e.stableId,
      (a: OrderedSeasonEpisode, b: OrderedSeasonEpisode) => a.key === b.key && a.ep === b.ep
    );

    const pts: VideoPagePart[] = this.panelData.pages;
    const activePart: number = resolveActivePartIndex(pts, this.currentCid, this.currentPartIdx);
    const outPts: IndexedPagePart[] = [];
    for (let i = 0; i < pts.length; i++) {
      const pt: VideoPagePart = pts[i];
      const active: boolean = i === activePart;
      const stableId: string = 'psheet_' + i + '_' + pt.cid;
      outPts.push({
        pt: pt,
        idx: i,
        active: active,
        stableId: stableId,
        key: stableId + '_' + (active ? '1' : '0')
      });
    }
    this.pagesSource.sync(
      outPts,
      (p: IndexedPagePart) => p.stableId,
      (a: IndexedPagePart, b: IndexedPagePart) => a.key === b.key && a.pt === b.pt
    );
  }

  private syncChapterSource(): void {
    const out: ChapterListEntry[] = buildStableChapterListItems(
      this.lastChapterItems,
      this.panelData.viewPoints,
      this.activeChapterIdx,
      'csheet'
    );
    this.lastChapterItems = out;
    this.chaptersSource.sync(
      out,
      (c: ChapterListEntry) => c.stableId,
      (a: ChapterListEntry, b: ChapterListEntry) => a === b || (a.key === b.key && a.vp === b.vp)
    );
  }

  private activePartIdx(): number {
    return resolveActivePartIndex(this.panelData.pages, this.currentCid, this.currentPartIdx);
  }

  private partsInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.activePartIdx(), this.panelData.pages.length, false, 1);
  }

  private seasonInitialIndex(): number {
    return resolveEpisodeInitialIndex(
      this.currentSeasonEpIdx,
      this.panelData.seasonEpisodes.length,
      this.episodeSortDesc,
      1
    );
  }

  private chaptersInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.activeChapterIdx, this.panelData.viewPoints.length, false, 1);
  }

  private schedulePartsLocateVerify(targetSig: string, displayIdx: number, total: number, delayMs: number): void {
    this.clearPartsVerifyTimer();
    this.partsVerifyTimer = setTimeout(() => {
      this.partsVerifyTimer = -1;
      if (this.disposed || !this.partsListReady || this.activeKind !== 'parts' || this.lastLocatedPartSig !== targetSig) {
        return;
      }
      if (!shouldRetryEpisodeLocateAfterSettle(displayIdx, total, this.partsVisibleStart, this.partsVisibleEnd)) {
        return;
      }
      try {
        this.partsListScroller.scrollToIndex(
          displayIdx,
          false,
          displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
        );
      } catch (_e) {
      }
    }, delayMs);
  }

  private scheduleSeasonLocateVerify(targetSig: string, displayIdx: number, total: number, delayMs: number): void {
    this.clearSeasonVerifyTimer();
    this.seasonVerifyTimer = setTimeout(() => {
      this.seasonVerifyTimer = -1;
      if (this.disposed || !this.seasonListReady || this.activeKind !== 'season' || this.lastLocatedSeasonSig !== targetSig) {
        return;
      }
      if (!shouldRetryEpisodeLocateAfterSettle(displayIdx, total, this.seasonVisibleStart, this.seasonVisibleEnd)) {
        return;
      }
      try {
        this.seasonListScroller.scrollToIndex(
          displayIdx,
          false,
          displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
        );
      } catch (_e) {
      }
    }, delayMs);
  }

  private scheduleChapterLocateVerify(targetSig: string, displayIdx: number, total: number, delayMs: number): void {
    this.clearChapterVerifyTimer();
    this.chapterVerifyTimer = setTimeout(() => {
      this.chapterVerifyTimer = -1;
      if (this.disposed || !this.chapterListReady || this.activeKind !== 'chapters' ||
        this.chapterUserBrowsed || this.lastLocatedChapterSig !== targetSig) {
        return;
      }
      if (!shouldRetryEpisodeLocateAfterSettle(displayIdx, total, this.chapterVisibleStart, this.chapterVisibleEnd)) {
        return;
      }
      try {
        this.chapterListScroller.scrollToIndex(
          displayIdx,
          false,
          displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
        );
      } catch (_e) {
      }
    }, delayMs);
  }

  private locateParts(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.partsListReady) {
      return;
    }
    const total: number = this.panelData.pages.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.activePartIdx(), total, false);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(this.currentBvid, this.currentCid, this.pagesDataRev, displayIdx, total);
    const prevSig: string = forceRelocate ? '' : this.lastLocatedPartSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, displayIdx, total, forceRelocate)) {
      this.lastLocatedPartSig = sig;
      return;
    }
    const useSmooth: boolean = shouldUseSmoothEpisodeScroll(
      displayIdx,
      this.partsVisibleStart,
      this.partsVisibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    this.clearPartsVerifyTimer();
    try {
      this.partsListScroller.scrollToIndex(
        displayIdx,
        useSmooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedPartSig = sig;
      this.schedulePartsLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 220);
    } catch (_e) {
    }
  }

  private locateSeason(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.seasonListReady) {
      return;
    }
    const total: number = this.panelData.seasonEpisodes.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.currentSeasonEpIdx, total, this.episodeSortDesc);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(this.currentBvid, this.currentCid, this.seasonDataRev, displayIdx, total);
    const prevSig: string = forceRelocate ? '' : this.lastLocatedSeasonSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, displayIdx, total, forceRelocate)) {
      this.lastLocatedSeasonSig = sig;
      return;
    }
    const useSmooth: boolean = shouldUseSmoothEpisodeScroll(
      displayIdx,
      this.seasonVisibleStart,
      this.seasonVisibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    this.clearSeasonVerifyTimer();
    try {
      this.seasonListScroller.scrollToIndex(
        displayIdx,
        useSmooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedSeasonSig = sig;
      this.scheduleSeasonLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 220);
    } catch (_e) {
    }
  }

  private locateChapters(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.chapterListReady) {
      return;
    }
    const total: number = this.panelData.viewPoints.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.activeChapterIdx, total, false);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.panelData.viewPointsDataRev,
      displayIdx,
      total,
      this.chapterLocateNonce
    );
    const forceLocate: boolean = forceRelocate || this.chapterLocateNonce > 0;
    const prevSig: string = forceRelocate ? '' : this.lastLocatedChapterSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, displayIdx, total, forceLocate)) {
      this.lastLocatedChapterSig = sig;
      return;
    }
    const useSmooth: boolean = shouldUseSmoothEpisodeScroll(
      displayIdx,
      this.chapterVisibleStart,
      this.chapterVisibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    this.clearChapterVerifyTimer();
    try {
      this.chapterListScroller.scrollToIndex(
        displayIdx,
        useSmooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedChapterSig = sig;
      this.scheduleChapterLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 220);
    } catch (_e) {
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.activeKind === 'chapters'
              ? '章节'
              : (this.activeKind === 'parts'
                ? '分P'
                : (this.isBangumi ? '正片' : '合集')))
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
              .backgroundColor(Tokens.accent)
            Text(this.activeKind === 'chapters'
              ? (this.videoTitle !== '' ? this.videoTitle : '视频章节分段')
              : (this.activeKind === 'parts'
                ? (this.videoTitle !== '' ? this.videoTitle : '分 P 选集')
                : (this.seasonTitle !== '' ? this.seasonTitle : '视频合集')))
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          if (this.activeKind === 'chapters') {
            Text('共 ' + this.sheetViewPoints().length + ' 个章节' +
              (this.activeChapterIdx >= 0 ? (' · 当前第 ' + (this.activeChapterIdx + 1) + ' 节') : '') +
              ' · 点击直达进度')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.activeKind === 'parts' && this.sheetPages().length > 0) {
            Text('当前播放 P' + (Math.max(0, this.activePartIdx()) + 1) + ' / ' + this.sheetPages().length + ' · 切 P 从头起播')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.sheetSeasonEpisodes().length > 0) {
            Text(this.seasonHeaderSubtitle())
              .id('player_episode_sheet_progress_summary')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.activeKind === 'season' && this.sheetSeasonEpisodes().length > 1) {
          Row({ space: 4 }) {
            SymbolGlyph(this.episodeSortDesc ? $r('sys.symbol.text_and_arrow_up') : $r('sys.symbol.text_and_arrow_down'))
              .fontSize(13)
              .fontColor([this.episodeSortDesc ? Tokens.accent : Tokens.fg])
            Text(this.episodeSortDesc ? '倒序' : '正序')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.episodeSortDesc ? Tokens.accent : Tokens.fg)
          }
          .height(32)
          .padding({ left: 10, right: 11 })
          .borderRadius(16)
          .backgroundColor(this.episodeSortDesc ? Tokens.accentSoft : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onToggleEpisodeSort();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      if (this.activeKind === 'season') {
        Row({ space: 10 }) {
          if (this.canSubscribeSeason) {
            Row({ space: 4 }) {
              if (this.seasonSubPending) {
                LoadingProgress()
                  .width(12)
                  .height(12)
                  .color(this.seasonSubscribed ? Tokens.dim : Tokens.accentInk)
              } else {
                SymbolGlyph(this.seasonSubscribed ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                  .fontSize(12)
                  .maxFontScale(1.15)
                  .fontColor([this.seasonSubscribed ? Tokens.dim : Tokens.accentInk])
              }
              Text(formatSeasonSubscribeLabel(this.seasonSubscribed, false))
                .fontSize(12)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.seasonSubscribed ? Tokens.dim : Tokens.accentInk)
            }
            .id('player_episode_sheet_season_sub_btn')
            .accessibilityText(this.seasonSubscribed ? '取消订阅合集' : '订阅关注合集')
            .height(30)
            .padding({ left: 11, right: 12 })
            .borderRadius(15)
            .backgroundColor(this.seasonSubscribed ? Tokens.surface2 : Tokens.accent)
            .border({
              width: this.seasonSubscribed ? 0.5 : 0,
              color: Tokens.line
            })
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .opacity(this.seasonSubPending ? 0.72 : 1)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.onToggleSeasonSubscribe();
            })

            Text(this.seasonFavCount > 0
              ? (Format.count(this.seasonFavCount) + '人已订阅')
              : '订阅后可在「我的收藏 - 订阅」查看')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
          } else {
            Text('详情页合集显示')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
          }

          Row({ space: 4 }) {
            SymbolGlyph(this.playerSeasonShowPreview
              ? $r('sys.symbol.rectangle_stack')
              : $r('sys.symbol.list_bullet'))
              .fontSize(11.5)
              .maxFontScale(1.15)
              .fontColor([this.playerSeasonShowPreview ? Tokens.accent : Tokens.dim])
            Text(formatPlayerSeasonPreviewToggleLabel(this.playerSeasonShowPreview))
              .fontSize(11.5)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerSeasonShowPreview ? Tokens.accent : Tokens.dim)
          }
          .id('player_episode_sheet_preview_toggle')
          .accessibilityText(this.playerSeasonShowPreview
            ? '当前详情页直接显示合集视频预览，点击切换为精简横条'
            : '当前详情页使用官方精简合集横条，点击恢复显示合集视频预览')
          .height(28)
          .padding({ left: 9, right: 10 })
          .borderRadius(14)
          .backgroundColor(this.playerSeasonShowPreview ? Tokens.accentSoft : Tokens.surface2)
          .border({
            width: 0.5,
            color: this.playerSeasonShowPreview ? Tokens.accentTintBorder : Tokens.lineSoft
          })
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            const next: boolean = !this.playerSeasonShowPreview;
            Haptics.tick();
            PrefsStore.setPlayerSeasonShowPreview(next);
            Toast.ok(next ? '已开启详情页合集视频预览' : '已切换为官方精简合集横条');
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 2 })
        .alignItems(VerticalAlign.Center)
      }

      if (this.tabCount > 1) {
        Row({ space: 8 }) {
          if (this.hasMultiParts) {
            Text('视频分P (' + this.sheetPages().length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'parts' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'parts' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'parts' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('parts');
              })
          }
          if (this.hasSeasonEpisodes) {
            Text('所属合集 (' + this.sheetSeasonEpisodes().length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'season' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'season' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'season' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('season');
              })
          }
          if (this.hasChapters) {
            Text('章节分段 (' + this.sheetViewPoints().length + ')')
              .id('player_episode_sheet_tab_chapters')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'chapters' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'chapters' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'chapters' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('chapters');
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }

      if (this.activeKind === 'chapters' && this.sheetViewPoints().length > 0) {
        List({ space: 8, initialIndex: this.chaptersInitialIndex(), scroller: this.chapterListScroller }) {
          LazyForEach(this.chaptersSource, (entry: ChapterListEntry) => {
            ListItem() {
              Row({ space: 10 }) {
                if (entry.vp.imgUrl !== '') {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    Image(entry.vp.imgUrl)
                      .width(88)
                      .height(50)
                      .borderRadius(Tokens.rSm)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface3)
                    Text(Format.duration(entry.vp.fromSec))
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(4)
                      .backgroundColor('#B3000000')
                      .margin({ right: 4, bottom: 4 })
                  }
                  .width(88)
                  .height(50)
                  .flexShrink(0)
                } else {
                  Text(Format.duration(entry.vp.fromSec))
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(entry.active ? Tokens.accentInk : Tokens.accent)
                    .textAlign(TextAlign.Center)
                    .constraintSize({ minWidth: 48 })
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(entry.active ? Tokens.accent : Tokens.accentSoft)
                    .flexShrink(0)
                }

                Column({ space: 3 }) {
                  Text(String(entry.idx + 1) + '. ' + entry.vp.content)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(entry.active ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(entry.active ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.chapterRangeLabelFn(entry.vp, entry.idx))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (entry.active) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
              }
              .id('player_episode_sheet_chapter_item_' + String(entry.idx))
              .width('100%')
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(entry.active ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: entry.active ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.onSelectChapter(entry.vp);
              })
            }
          }, (entry: ChapterListEntry) => entry.key)
        }
        .id('player_episode_sheet_chapters_list')
        .cachedCount(8)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onScrollIndex((start: number, end: number) => {
          this.chapterVisibleStart = start;
          this.chapterVisibleEnd = end;
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.clearChapterVerifyTimer();
          } else if (ev.type === TouchType.Move) {
            this.chapterUserBrowsed = true;
            this.clearChapterVerifyTimer();
            this.clearLocateTimer();
          }
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            const prevH: number = this.lastChapterListHeightVp;
            this.lastChapterListHeightVp = h;
            const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.panelData.viewPoints.length);
            this.chapterListReady = true;
            if (resized && !this.chapterUserBrowsed) {
              this.scheduleLocateActive(false, true);
            } else if (!this.chapterUserBrowsed || this.lastLocatedChapterSig === '') {
              this.locateChapters(false);
            }
          } else {
            this.chapterListReady = false;
          }
        })
        .onDisAppear(() => {
          this.clearChapterVerifyTimer();
          this.chapterListReady = false;
          this.chapterVisibleStart = -1;
          this.chapterVisibleEnd = -1;
          this.lastChapterListHeightVp = 0;
          this.chapterUserBrowsed = false;
          this.lastLocatedChapterSig = '';
        })
      } else if (this.activeKind === 'parts' && this.sheetPages().length > 0) {
        List({ space: 8, initialIndex: this.partsInitialIndex(), scroller: this.partsListScroller }) {
          LazyForEach(this.pagesSource, (entry: IndexedPagePart) => {
            ListItem() {
              Row({ space: 10 }) {
                Text('P' + String(entry.pt.page > 0 ? entry.pt.page : (entry.idx + 1)))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(entry.active ? Tokens.accentInk : Tokens.dim)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ minWidth: 32 })
                  .height(26)
                  .padding({ left: 6, right: 6 })
                  .borderRadius(13)
                  .backgroundColor(entry.active ? Tokens.accent : Tokens.surface2)

                Column({ space: 3 }) {
                  Text(entry.pt.part !== '' ? entry.pt.part : ('第 ' + String(entry.pt.page > 0 ? entry.pt.page : (entry.idx + 1)) + ' P'))
                    .fontSize(Tokens.fsBody)
                    .fontWeight(entry.active ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(entry.active ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (entry.pt.duration > 0) {
                    Row() {
                      Text(Format.duration(entry.pt.duration))
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                      WatchProgressInlineTag({
                        bvid: this.currentBvid,
                        cid: entry.pt.cid,
                        durationSec: entry.pt.duration,
                        strictCid: true,
                        compact: true,
                        leadingGap: 6
                      })
                    }
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (entry.active) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(entry.active ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: entry.active ? 1 : 0, color: Tokens.accentTintBorder })
              .onTouch((ev: TouchEvent) => {
                if (!entry.active && this.currentBvid !== '') {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(this.currentBvid, entry.pt.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(this.currentBvid, entry.pt.cid);
                  }
                }
              })
              .onClick(() => {
                this.onSelectPart(entry.pt);
              })
            }
          }, (entry: IndexedPagePart) => entry.key)
        }
        .cachedCount(8)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onScrollIndex((start: number, end: number) => {
          this.partsVisibleStart = start;
          this.partsVisibleEnd = end;
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.clearPartsVerifyTimer();
          }
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            const prevH: number = this.lastPartsListHeightVp;
            this.lastPartsListHeightVp = h;
            const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.panelData.pages.length);
            this.partsListReady = true;
            if (resized) {
              this.scheduleLocateActive(false, true);
            } else {
              this.locateParts(false);
            }
          } else {
            this.partsListReady = false;
          }
        })
        .onDisAppear(() => {
          this.clearPartsVerifyTimer();
          this.partsListReady = false;
          this.partsVisibleStart = -1;
          this.partsVisibleEnd = -1;
          this.lastPartsListHeightVp = 0;
          this.lastLocatedPartSig = '';
        })
      } else if (this.sheetSeasonEpisodes().length > 0) {
        List({ space: 8, initialIndex: this.seasonInitialIndex(), scroller: this.seasonListScroller }) {
          LazyForEach(this.seasonEpSource, (entry: OrderedSeasonEpisode) => {
            ListItem() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (entry.ep.cover !== '') {
                    Image(entry.ep.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(22)
                        .fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Tokens.surface)
                  }

                  if (entry.ep.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (entry.ep.duration > 0) {
                    Row()
                      .width('100%')
                      .height(24)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(entry.ep.duration))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 6 })
                      .hitTestBehavior(HitTestMode.None)
                  }

                  CoverWatchProgressOverlay({
                    bvid: entry.ep.bvid,
                    cid: entry.ep.cid,
                    durationSec: entry.ep.duration,
                    epId: entry.ep.epId ?? 0,
                    barHeight: 3.5,
                    bottomRadius: Tokens.rSm
                  })
                    .id('player_episode_progress_bar_' + String(entry.origIdx))
                    .position({ left: 0, bottom: 0 })

                  Text(String(entry.origIdx + 1))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accentInk : '#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accent : '#99000000')
                    .position({ x: 4, y: 4 })
                    .hitTestBehavior(HitTestMode.None)

                  if (ChargeContentLabel.isEpisodeChargeOnly(entry.ep)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ right: 4, top: 4 })
                  } else if (entry.ep.badge !== undefined && entry.ep.badge !== '') {
                    Text(entry.ep.badge)
                      .fontSize(9)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor(Tokens.accent)
                      .position({ right: 4, top: 4 })
                      .hitTestBehavior(HitTestMode.None)
                  }
                }
                .width(108)
                .height(66)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .backgroundColor(Tokens.surface)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(entry.ep.title)
                    .fontSize(Tokens.fsBody)
                    .lineHeight(19)
                    .fontWeight(this.isCurrentSeasonEpFn(entry.ep) ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  Row({ space: 6 }) {
                    if (this.isCurrentSeasonEpFn(entry.ep)) {
                      Text('播放中')
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    if (entry.ep.viewCount !== undefined && entry.ep.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(11)
                          .fontColor([Tokens.dim2])
                        Text(Format.count(entry.ep.viewCount))
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                      .alignItems(VerticalAlign.Center)
                    } else if (!this.isCurrentSeasonEpFn(entry.ep)) {
                      Text('第 ' + String(entry.origIdx + 1) + ' 集')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                    Blank()
                    WatchProgressInlineTag({
                      bvid: entry.ep.bvid,
                      cid: entry.ep.cid,
                      durationSec: entry.ep.duration,
                      epId: entry.ep.epId ?? 0
                    })
                      .id('player_episode_progress_tag_' + String(entry.origIdx))
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .height(66)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 8, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: this.isCurrentSeasonEpFn(entry.ep) ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .onTouch((ev: TouchEvent) => {
                if (!this.isCurrentSeasonEpFn(entry.ep) && entry.ep.bvid !== '' && entry.ep.cid > 0 && !this.isBangumi) {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(entry.ep.bvid, entry.ep.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(entry.ep.bvid, entry.ep.cid);
                  }
                }
              })
              .onClick(() => {
                this.onSelectSeasonEp(entry.ep);
              })
            }
          }, (entry: OrderedSeasonEpisode) => entry.key)
        }
        .cachedCount(8)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onScrollIndex((start: number, end: number) => {
          this.seasonVisibleStart = start;
          this.seasonVisibleEnd = end;
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.clearSeasonVerifyTimer();
          }
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            const prevH: number = this.lastSeasonListHeightVp;
            this.lastSeasonListHeightVp = h;
            const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.panelData.seasonEpisodes.length);
            this.seasonListReady = true;
            if (resized) {
              this.scheduleLocateActive(false, true);
            } else {
              this.locateSeason(false);
            }
          } else {
            this.seasonListReady = false;
          }
        })
        .onDisAppear(() => {
          this.clearSeasonVerifyTimer();
          this.seasonListReady = false;
          this.seasonVisibleStart = -1;
          this.seasonVisibleEnd = -1;
          this.lastSeasonListHeightVp = 0;
          this.lastLocatedSeasonSig = '';
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

/** 播放页官方风格视频转发与分享浮层（视频卡片预览 + 转发至 B 站动态视频卡片 + 私信转发视频卡片 + 鸿蒙系统富媒体卡片分享/快捷复制） */
@Component
export struct PlayerShareSheetView {
  @Prop title: string = '';
  @Prop cover: string = '';
  @Prop ownerName: string = '';
  @Prop bvid: string = '';
  @Prop durationSec: number = 0;
  @Prop shareCount: number = 0;
  @Prop isBangumi: boolean = false;
  @Prop isLive: boolean = false;
  @Prop loggedIn: boolean = false;
  @Prop shareDraft: string = '';
  @Prop busy: boolean = false;
  @Prop shareErrorMsg: string = '';
  @Prop contactsLoading: boolean = false;
  @Prop whisperContacts: WhisperSessionItem[] = [];
  @Prop selectedContactMid: number = 0;
  @Prop bottomInset: number = 20;

  onDraftChange: (v: string) => void = () => {};
  onRepostDynamic: () => void = () => {};
  onSelectContact: (mid: number) => void = () => {};
  onSendWhisperCard: (s: WhisperSessionItem) => void = () => {};
  onReloadContacts: () => void = () => {};
  onSystemShare: () => void = () => {};
  onSharePosterCard: () => void = () => {};
  onShareWechatCard: () => void = () => {};
  onOpenWechatShareSettings: () => void = () => {};
  onShareQqArkCard: () => void = () => {};
  onOpenQqShareSettings: () => void = () => {};
  onCopyLink: () => void = () => {};
  onCopyTitleAndLink: () => void = () => {};
  onCopyBvid: () => void = () => {};
  onOpenLogin: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.GENERAL_REV) generalRev: number = 0;

  @State private shareEmoteOpen: boolean = false;
  @State private wechatGuideExpanded: boolean = false;
  @State private qqGuideExpanded: boolean = false;
  private readonly shareInputCtrl: EmoteRichInputController = new EmoteRichInputController();

  private resolvedWechatConfig(): ResolvedWechatShareConfig {
    if (this.generalRev < 0) {
      return resolveEffectiveWechatShareConfig('', '', '');
    }
    const cfg: AppSettings = PrefsStore.settings();
    return resolveEffectiveWechatShareConfig(cfg.wechatShareAppId, cfg.wechatShareStyle, cfg.wechatShareScene);
  }

  private resolvedQqConfig(): ResolvedQqShareConfig {
    if (this.generalRev < 0) {
      return resolveEffectiveQqShareConfig('', '', '');
    }
    const cfg: AppSettings = PrefsStore.settings();
    return resolveEffectiveQqShareConfig(cfg.qqShareAppId, cfg.qqShareAppKey, cfg.qqShareStyle);
  }

  private externalShareCardStyle(): ShareActionCardStyleTokens {
    return resolveShareActionCardStyle(false, false);
  }

  private externalShareCardBg(): string {
    return this.externalShareCardStyle().cardBgToken === 'accentTintCard'
      ? this.pal.accentTintCard
      : this.pal.surface2;
  }

  private externalShareCardBorderColor(): string {
    return this.externalShareCardStyle().cardBorderToken === 'accentTintBorder'
      ? this.pal.accentTintBorder
      : this.pal.line;
  }

  private externalShareCardBorderWidth(): number {
    return this.externalShareCardStyle().cardBorderWidth;
  }

  private externalShareIconBg(): string {
    return this.externalShareCardStyle().iconBgToken === 'accentSoft'
      ? this.pal.accentSoft
      : this.pal.surface3;
  }

  private selectedContact(): WhisperSessionItem | null {
    if (this.selectedContactMid <= 0) {
      return null;
    }
    for (let i = 0; i < this.whisperContacts.length; i++) {
      if (this.whisperContacts[i].talkerId === this.selectedContactMid) {
        return this.whisperContacts[i];
      }
    }
    return null;
  }

  build() {
    // 单层 Column 直接交由 bindSheet 内置 SheetScroll 垂直滚动，避免无高度约束的嵌套 Scroll 吞掉垂直滑动（对齐 #560）
    Column({ space: 12 }) {
      // 1. 顶部视频内容卡片预览（所见即所得还原官方转发卡片形态）
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          if (this.cover !== '') {
            Image(this.cover)
              .width(104)
              .height(64)
              .borderRadius(Tokens.rSm)
              .objectFit(ImageFit.Cover)
              .backgroundColor(this.pal.surface3)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_video'))
                .fontSize(22)
                .fontColor([this.pal.dim])
            }
            .width(104)
            .height(64)
            .borderRadius(Tokens.rSm)
            .backgroundColor(this.pal.surface3)
          }
          if (this.durationSec > 0 && !this.isLive) {
            Text(Format.duration(this.durationSec))
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(4)
              .backgroundColor('#B3000000')
              .margin({ right: 4, bottom: 4 })
          }
        }
        .width(104)
        .height(64)
        .flexShrink(0)

        Column({ space: 4 }) {
          Text(this.title !== '' ? this.title : this.bvid)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(18)
            .width('100%')
          Row({ space: 6 }) {
            if (this.ownerName !== '') {
              Text(this.ownerName)
                .fontSize(11)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 120 })
            }
            if (this.bvid !== '' && !this.isLive) {
              Text(this.bvid)
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.SpaceBetween)
        .height(64)
      }
      .width('100%')
      .padding(10)
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)
      .border({ width: 0.5, color: this.pal.line })
      .alignItems(VerticalAlign.Center)

      // 2. 转发至 B 站动态（以官方视频卡片形式发布动态，非纯链接）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
              .fontSize(14)
              .fontColor([this.pal.accent])
            Text('转发到 B 站动态（附带视频卡片）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
            Blank()
            if (this.shareCount > 0) {
              Text(Format.count(this.shareCount) + ' 次转发')
                .fontSize(11)
                .fontColor(this.pal.dim)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.loggedIn) {
            EmoteRichInput({
              text: this.shareDraft,
              placeholder: '说说你对这个视频的看法（留空将直接以视频卡片转发）...',
              inputId: 'player_share_repost_input',
              fixedHeightVal: 72,
              fontSizeVal: Tokens.fsFoot,
              borderRadiusVal: Tokens.rMd,
              padLeft: 10,
              padRight: 10,
              padTop: 8,
              padBottom: 8,
              enterKey: EnterKeyType.NEW_LINE,
              inputController: this.shareInputCtrl,
              onDraftChange: (v: string) => {
                this.onDraftChange(v);
              }
            })
              .width('100%')

            if (this.shareEmoteOpen) {
              EmotePickerBar({
                onPick: (tok: string) => {
                  this.shareInputCtrl.insertEmote(tok);
                }
              })
            }

            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.face_smiling'))
                  .fontSize(17)
                  .fontColor([this.shareEmoteOpen ? this.pal.accent : this.pal.dim])
              }
              .id('player_share_repost_emote_btn')
              .accessibilityText('选择表情')
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor(this.shareEmoteOpen ? this.pal.accentSoft : this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                if (!this.shareEmoteOpen) {
                  this.shareInputCtrl.stopEditing();
                }
                this.shareEmoteOpen = !this.shareEmoteOpen;
              })

              Text(this.busy ? '转发中...' : '立即转发到动态')
                .id('player_share_repost_dyn_btn')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accentInk)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 10, bottom: 10 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .opacity(this.busy ? 0.65 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  if (!this.busy) {
                    this.onRepostDynamic();
                  }
                })
            }
            .width('100%')
          } else {
            Row({ space: 10 }) {
              Text('登录 B 站账号即可一键以视频卡片转发到动态或好友私信')
                .fontSize(11.5)
                .fontColor(this.pal.dim)
                .layoutWeight(1)
              Text('去登录')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accentInk)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onOpenLogin();
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
      }

      // 3. 转发给最近 B 站好友（发送官方视频卡片私信 msg_type=7）
      if (!this.isLive && this.loggedIn) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(14)
              .fontColor([this.pal.fg])
            Text('转发给最近私信好友（视频卡片）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
            Blank()
            if (this.contactsLoading) {
              LoadingProgress().width(14).height(14).color(this.pal.accent)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.whisperContacts.length > 0) {
            Scroll() {
              Row({ space: 12 }) {
                ForEach(this.whisperContacts.slice(0, 12), (s: WhisperSessionItem) => {
                  Column({ space: 4 }) {
                    Stack({ alignContent: Alignment.BottomEnd }) {
                      if (s.face !== '') {
                        Image(s.face)
                          .width(44)
                          .height(44)
                          .borderRadius(22)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(this.pal.surface2)
                          .border({
                            width: this.selectedContactMid === s.talkerId ? 2 : 0.5,
                            color: this.selectedContactMid === s.talkerId ? this.pal.accent : this.pal.line
                          })
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.person_fill'))
                            .fontSize(20)
                            .fontColor([this.pal.dim])
                        }
                        .width(44)
                        .height(44)
                        .borderRadius(22)
                        .backgroundColor(this.pal.surface2)
                        .border({
                          width: this.selectedContactMid === s.talkerId ? 2 : 0.5,
                          color: this.selectedContactMid === s.talkerId ? this.pal.accent : this.pal.line
                        })
                      }
                      if (this.selectedContactMid === s.talkerId) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(9)
                            .fontColor([this.pal.accentInk])
                        }
                        .width(16)
                        .height(16)
                        .borderRadius(8)
                        .backgroundColor(this.pal.accent)
                      }
                    }
                    .width(44)
                    .height(44)

                    Text(PrefsStore.formatUpName(s.talkerId, s.uname))
                      .fontSize(10.5)
                      .fontWeight(this.selectedContactMid === s.talkerId ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.selectedContactMid === s.talkerId ? this.pal.accent : this.pal.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width(56)
                      .textAlign(TextAlign.Center)
                  }
                  .id('player_share_whisper_item_' + String(s.talkerId))
                  .width(56)
                  .alignItems(HorizontalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    Haptics.tick();
                    this.onSelectContact(this.selectedContactMid === s.talkerId ? 0 : s.talkerId);
                  })
                }, (s: WhisperSessionItem) => 'swc_' + String(s.talkerId) + '_' + String(s.sessionType ?? 1) + '_' + (this.selectedContactMid === s.talkerId ? '1' : '0'))
              }
              .padding({ top: 2, bottom: 2 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            if (this.selectedContact() !== null) {
              Row() {
                Text(this.busy
                  ? '发送中...'
                  : ('发送视频卡片给 ' + PrefsStore.formatUpName(this.selectedContact()!.talkerId, this.selectedContact()!.uname)))
                  .id('player_share_send_whisper_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .border({ width: 0.8, color: this.pal.accentTintBorder })
                  .opacity(this.busy ? 0.65 : 1)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    const target: WhisperSessionItem | null = this.selectedContact();
                    if (!this.busy && target !== null) {
                      this.onSendWhisperCard(target);
                    }
                  })
              }
              .width('100%')
            }
          } else if (!this.contactsLoading) {
            Row({ space: 8 }) {
              Text('暂无可转发的私信好友')
                .fontSize(11.5)
                .fontColor(this.pal.dim)
                .layoutWeight(1)
              Text('重新加载')
                .id('player_share_reload_contacts_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.onReloadContacts();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
      }

      if (this.shareErrorMsg !== '') {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
            .fontSize(13)
            .fontColor([this.pal.err])
            .flexShrink(0)
          Text(this.shareErrorMsg)
            .id('player_share_whisper_error_tip')
            .fontSize(11.5)
            .fontColor(this.pal.err)
            .lineHeight(16)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rSm)
        .backgroundColor(this.themeDark ? '#26EF4444' : '#14EF4444')
        .alignItems(VerticalAlign.Center)
      }

      // 4. 站外系统卡片分享与快捷复制
      Column({ space: 10 }) {
        Text('站外分享与快捷复制')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .width('100%')

        Row({ space: 10 }) {
          Row({ space: 9 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.paperplane_fill'))
                .fontSize(17)
                .fontColor([this.pal.accent])
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor(this.externalShareIconBg())
            .flexShrink(0)

            Column({ space: 2 }) {
              Text('系统分享')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('链接 / 图卡 / 文案')
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .id('player_share_system_btn')
          .layoutWeight(1)
          .padding({ left: 10, right: 10, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.externalShareCardBg())
          .border({ width: this.externalShareCardBorderWidth(), color: this.externalShareCardBorderColor() })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onSystemShare();
          })

          Row({ space: 9 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([this.pal.accent])
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor(this.externalShareIconBg())
            .flexShrink(0)

            Column({ space: 2 }) {
              Text('封面图卡')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('微信/QQ 带封面扫码')
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .id('player_share_poster_btn')
          .layoutWeight(1)
          .padding({ left: 10, right: 10, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.externalShareCardBg())
          .border({ width: this.externalShareCardBorderWidth(), color: this.externalShareCardBorderColor() })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onSharePosterCard();
          })
        }
        .width('100%')

        // 微信 OpenSDK 带封面缩略图链接卡片入口（统一沿用 resolveShareActionCardStyle 中性无状态样式，对齐 #568 x #572 x #598）
        Column({ space: 8 }) {
          Row({ space: 9 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.message_fill'))
                .fontSize(17)
                .fontColor([this.resolvedWechatConfig().configured ? this.pal.accent : this.pal.fg])
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor(this.externalShareIconBg())
            .flexShrink(0)

            Column({ space: 2 }) {
              Text('微信链接卡片')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.resolvedWechatConfig().configured
                ? ('微信 OpenSDK · ' + wechatShareStyleLabel(this.resolvedWechatConfig().style) + ' · ' +
                  wechatShareSceneLabel(this.resolvedWechatConfig().scene))
                : '带封面缩略图需微信开放平台 AppID')
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text(this.resolvedWechatConfig().configured
              ? '直发微信'
              : (this.wechatGuideExpanded ? '收起' : '待配置'))
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedWechatConfig().configured ? this.pal.accent : this.pal.dim)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface3)
              .flexShrink(0)

            if (this.resolvedWechatConfig().configured) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(15)
                  .fontColor([this.pal.dim])
              }
              .id('player_share_wechat_settings_icon_btn')
              .accessibilityText('微信分享设置')
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(this.pal.surface3)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenWechatShareSettings();
              })
            }
          }
          .id('player_share_wechat_card_btn')
          .width('100%')
          .padding({ left: 10, right: 10, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.externalShareCardBg())
          .border({ width: this.externalShareCardBorderWidth(), color: this.externalShareCardBorderColor() })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (this.resolvedWechatConfig().configured) {
              this.onShareWechatCard();
            } else {
              Haptics.tap();
              this.wechatGuideExpanded = !this.wechatGuideExpanded;
              if (this.wechatGuideExpanded) {
                this.qqGuideExpanded = false;
              }
            }
          })

          if (!this.resolvedWechatConfig().configured && this.wechatGuideExpanded) {
            Column({ space: 8 }) {
              Text('鸿蒙系统分享传给微信的链接会被微信客户端丢弃封面缩略图与副标题；原生带封面链接卡片需企业主体微信开放平台 AppID，未配置前推荐直接用下方「封面图卡」（完整封面 + 扫码直达）。')
                .fontSize(11)
                .fontColor(this.pal.dim)
                .lineHeight(16)
                .width('100%')

              Row({ space: 8 }) {
                Text('配置微信开放平台')
                  .id('player_share_wechat_open_settings_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 8, right: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.accentRev >= 0 ? this.pal.accent : this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.wechatGuideExpanded = false;
                    this.onOpenWechatShareSettings();
                  })

                Text('先用封面图卡分享')
                  .id('player_share_wechat_fallback_poster_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 8, right: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface3)
                  .border({ width: 0.5, color: this.pal.line })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.wechatGuideExpanded = false;
                    this.onSharePosterCard();
                  })
              }
              .width('100%')
            }
            .id('player_share_wechat_guide_box')
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
          }
        }
        .width('100%')

        // QQ 互联 Ark 图片分享卡片入口（统一沿用 resolveShareActionCardStyle 中性无状态样式，对齐 #568 x #573）
        Column({ space: 8 }) {
          Row({ space: 9 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.message_on_message'))
                .fontSize(17)
                .fontColor([this.resolvedQqConfig().configured ? this.pal.accent : this.pal.fg])
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor(this.externalShareIconBg())
            .flexShrink(0)

            Column({ space: 2 }) {
              Text('QQ Ark 图片卡片')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.resolvedQqConfig().configured
                ? ('QQ 互联直发 · ' + qqShareStyleLabel(this.resolvedQqConfig().style))
                : '需配置 QQ 互联 AppID / AppKey')
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text(this.resolvedQqConfig().configured
              ? '直发 QQ'
              : (this.qqGuideExpanded ? '收起' : '待配置'))
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedQqConfig().configured ? this.pal.accent : this.pal.dim)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface3)
              .flexShrink(0)

            if (this.resolvedQqConfig().configured) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(15)
                  .fontColor([this.pal.dim])
              }
              .id('player_share_qq_settings_icon_btn')
              .accessibilityText('QQ 分享设置')
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(this.pal.surface3)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenQqShareSettings();
              })
            }
          }
          .id('player_share_qq_ark_btn')
          .width('100%')
          .padding({ left: 10, right: 10, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.externalShareCardBg())
          .border({ width: this.externalShareCardBorderWidth(), color: this.externalShareCardBorderColor() })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (this.resolvedQqConfig().configured) {
              this.onShareQqArkCard();
            } else {
              Haptics.tap();
              this.qqGuideExpanded = !this.qqGuideExpanded;
              if (this.qqGuideExpanded) {
                this.wechatGuideExpanded = false;
              }
            }
          })

          if (!this.resolvedQqConfig().configured && this.qqGuideExpanded) {
            Column({ space: 8 }) {
              Text('QQ 原生 Ark 图片分享卡片需配置 QQ 互联开放平台 AppID 与 AppKey 计算签名；未配置前也可一键改发高清封面图卡到 QQ。')
                .fontSize(11)
                .fontColor(this.pal.dim)
                .lineHeight(16)
                .width('100%')

              Row({ space: 8 }) {
                Text('前往配置 QQ 互联')
                  .id('player_share_qq_open_settings_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 8, right: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.accentRev >= 0 ? this.pal.accent : this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.qqGuideExpanded = false;
                    this.onOpenQqShareSettings();
                  })

                Text('先用封面图卡分享')
                  .id('player_share_qq_fallback_poster_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 8, right: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface3)
                  .border({ width: 0.5, color: this.pal.line })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.qqGuideExpanded = false;
                    this.onSharePosterCard();
                  })
              }
              .width('100%')
            }
            .id('player_share_qq_guide_box')
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
          }
        }
        .width('100%')

        Row({ space: 8 }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(14)
              .fontColor([this.pal.fg])
            Text('复制链接')
              .fontSize(11.5)
              .fontColor(this.pal.fg)
              .maxLines(1)
          }
          .id('player_share_copy_link_btn')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 9, bottom: 9, left: 6, right: 6 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.onCopyLink();
          })

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.doc_plaintext'))
              .fontSize(14)
              .fontColor([this.pal.fg])
            Text('标题+链接')
              .fontSize(11.5)
              .fontColor(this.pal.fg)
              .maxLines(1)
          }
          .id('player_share_copy_title_link_btn')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 9, bottom: 9, left: 6, right: 6 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.onCopyTitleAndLink();
          })

          if (!this.isLive && this.bvid !== '') {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.play_square'))
                .fontSize(14)
                .fontColor([this.pal.fg])
              Text('复制BV号')
                .fontSize(11.5)
                .fontColor(this.pal.fg)
                .maxLines(1)
            }
            .id('player_share_copy_bvid_btn')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ top: 9, bottom: 9, left: 6, right: 6 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.onCopyBvid();
            })
          }
        }
        .width('100%')

        Text('微信暂未适配鸿蒙系统分享链接缩略图；发微信请用上方「微信链接卡片」或「封面图卡」，QQ 支持 Ark 卡片或「封面图卡」。')
          .id('player_share_wechat_tip')
          .fontSize(10.5)
          .lineHeight(15)
          .fontColor(this.pal.dim)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .width('100%')
    }
    .id('player_share_sheet_body')
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
    .backgroundColor(Color.Transparent)
  }
}
