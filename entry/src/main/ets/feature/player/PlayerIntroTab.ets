import { LengthMetrics } from '@kit.ArkUI';
import { resolvePagePad } from '../../common/Adaptive';
import { AiContentLabel, AiContentNoticeBanner, ContentNoticeKind } from '../../common/AiContentLabel';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import {
  CoverViewCountBadge,
  CoverViewCountPlan,
  resolveCoverViewCountPlan,
  SHOW_COVER_VIEW_COUNT_DEFAULT
} from '../../common/CoverViewCountPolicy';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { RichEmoteText } from '../../common/RichEmoteText';
import { shouldNotifyPlayerIntroScroll } from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { TouchPrewarmGuard } from '../../common/TouchPrewarmGuard';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CoverWatchProgressOverlay, WatchProgressInlineTag } from '../../common/WatchProgressBar';
import {
  CommentJumpLink,
  VideoBgmTrack,
  VideoCardItem,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoStaffMember,
  VideoViewPoint
} from '../../common/Types';
import { shouldShowCoCreationStaff } from '../../core/api/BiliStaffHelper';
import {
  formatBgmEntryLabel,
  formatBgmEntrySubtitle,
  shouldShowVideoBgmEntry
} from '../../core/api/BiliMusicHelpers';
import { UpCollectionItem } from '../../core/api/BiliUserApi';
import {
  formatSeasonSubscribeLabel,
  shouldShowPlayerSeasonCard
} from '../../core/api/SeasonSubscribeHelper';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView, VideoNotInterestedReason } from '../home/VideoCardView';
import { PlayerActionBarView } from './PlayerActionBar';
import {
  buildEpisodeLocateSig,
  buildStableChapterListItems,
  ChapterListEntry,
  EPISODE_SMOOTH_SCROLL_MAX_DISTANCE,
  hasChapterThumbnails,
  resolveActivePartIndex,
  resolveEpisodeDisplayIndex,
  resolveEpisodeInitialIndex,
  shouldForceRelocateOnPanelVisible,
  shouldRelocateEpisodeOnWidthChange,
  shouldRetryEpisodeLocateAfterSettle,
  shouldScrollToEpisodeLocate,
  shouldUseSmoothEpisodeScroll
} from './PlayerEpisodeLocateHelpers';
import {
  formatIntroChaptersSummaryLabel,
  formatIntroChaptersToggleA11y,
  shouldBuildIntroChapterItems,
  shouldShowIntroChaptersContent,
  shouldShowIntroChaptersToggleBar
} from './PlayerIntroChapterHelpers';
import {
  formatIntroChipsSummaryLabel,
  formatIntroChipsToggleA11y,
  formatIntroCollectionsMoreLabel,
  IntroCollectionSliceResult,
  isIntroCollectionLiveReplay,
  normalizeIntroVideoTags,
  resolveIntroCollectionTitleMaxWidth,
  resolveIntroTagChipMaxWidth,
  resolveIntroVisibleCollections,
  shouldShowIntroChipsContent,
  shouldShowIntroChipsToggleBar,
  shouldShowIntroOwnerCollections,
  shouldShowIntroVideoTags
} from './PlayerIntroChipLayoutHelpers';
import {
  createIntroDescCopyGuardState,
  INTRO_DESC_COPY_ALL_MENU_ID,
  INTRO_DESC_COPY_ALL_MENU_LABEL,
  INTRO_TITLE_LONG_PRESS_DURATION_MS,
  IntroDescCopyGuardState,
  markIntroDescCopied,
  markIntroDescLinkTap,
  markIntroDescSelectionChange,
  markIntroDescTouchDown,
  markIntroTitleLongPressCancel,
  markIntroTitleLongPressStart,
  markIntroTitleTouchDown,
  markIntroTitleTouchFinish,
  resetIntroDescCopyGuard,
  resolveIntroDescCopyAllText,
  resolveIntroDescCopyAllToast,
  resolveIntroDescMaxLines,
  resolveIntroDescPartialCopyToast,
  resolveIntroTitleCopyText,
  resolveIntroTitleCopyToast,
  shouldAllowIntroDescBodyTapExpand,
  shouldAllowIntroHeaderTapToggle,
  shouldEnableIntroDescCopy,
  shouldEnableIntroTitleCopy,
  shouldShowIntroDescCopyBar
} from './PlayerIntroDescCopyRules';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import { resolvePlayerListCachedCount } from './PlayerPipSessionStore';
import {
  PlayerIntroRelatedLayout,
  PlayerIntroSectionStyle,
  resolvePlayerIntroRelatedLayout,
  resolvePlayerIntroSectionStyle
} from './PlayerInfoBoxStylePolicy';
import { PlayerStaffStripView } from './PlayerStaffStrip';
import {
  buildPlayerSeasonCompactViewModel,
  formatPlayerSeasonProgressText,
  PlayerSeasonCompactAction,
  resolvePlayerSeasonBadgeText,
  resolvePlayerSeasonCompactRowAction,
  resolvePlayerSeasonCompactTrailing,
  resolvePlayerSeasonDisplayTitle,
  shouldBuildSeasonCarouselItems
} from './PlayerSeasonCardHelpers';

interface RelatedRowEntry {
  key: string;
  rowIndex: number;
  cols: number;
  items: VideoCardItem[];
}

export interface SeasonEpCarouselItem {
  ep: VideoSeasonEpisode;
  origIdx: number;
  active: boolean;
  stableId: string;
  key: string;
}

/**
 * 构建合集/番剧快选条列表并复用未变化的条目引用：
 * 配合 `PlayerPanelDataStore` 零拷贝数据仓与 `ArrayDataSource.sync(..., sameItem)`，避免 600+ 剧集
 * 在窗口尺寸变更、分屏/小窗最大化或切集时重复分配全量包装对象并触发 `onDataReloaded()` 整条重建卡顿。
 */
export function buildStableSeasonCarouselItems(
  prev: SeasonEpCarouselItem[],
  episodes: VideoSeasonEpisode[],
  episodeSortDesc: boolean,
  seasonHasCover: boolean,
  currentBvid: string,
  currentCid: number
): SeasonEpCarouselItem[] {
  const total: number = episodes.length;
  const prefix: string = episodeSortDesc ? 'd_' : 'a_';
  const coverTag: string = seasonHasCover ? 'c_' : 't_';
  const out: SeasonEpCarouselItem[] = new Array<SeasonEpCarouselItem>(total);
  const canReuseByIndex: boolean = prev.length === total;
  for (let pos = 0; pos < total; pos++) {
    const origIdx: number = episodeSortDesc ? (total - 1 - pos) : pos;
    const ep: VideoSeasonEpisode = episodes[origIdx];
    const active: boolean = (ep.cid > 0 && currentCid > 0)
      ? (ep.cid === currentCid)
      : (ep.bvid !== '' && ep.bvid === currentBvid);
    const stableId: string = 'sep_' + prefix + coverTag + origIdx + '_' + ep.bvid + '_' + ep.cid;
    const key: string = stableId + '_' + (active ? '1' : '0');
    if (canReuseByIndex) {
      const old: SeasonEpCarouselItem = prev[pos];
      if (old.key === key && old.stableId === stableId && old.origIdx === origIdx && old.active === active &&
        old.ep.bvid === ep.bvid && old.ep.cid === ep.cid && old.ep.title === ep.title &&
        old.ep.cover === ep.cover && old.ep.badge === ep.badge && old.ep.duration === ep.duration &&
        old.ep.viewCount === ep.viewCount) {
        out[pos] = old;
        continue;
      }
    }
    out[pos] = {
      ep: ep,
      origIdx: origIdx,
      active: active,
      stableId: stableId,
      key: key
    };
  }
  return out;
}

interface MultiPartCarouselItem {
  pt: VideoPagePart;
  idx: number;
  active: boolean;
  stableId: string;
  key: string;
}

/** 相关推荐虚拟化数据源：配合 List + LazyForEach 仅按需构建可见与邻近卡片，消除 24~48 张卡片同步建树/销毁阻塞 */
class RelatedRowDataSource implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private rows: RelatedRowEntry[] = [];
  private readonly keyPrefix: string;
  private lastItemsRef: VideoCardItem[] | null = null;
  private lastCols: number = -1;

  constructor(keyPrefix: string) {
    this.keyPrefix = keyPrefix;
  }

  totalCount(): number {
    return this.rows.length;
  }

  getData(index: number): RelatedRowEntry {
    return this.rows[index];
  }

  replace(items: VideoCardItem[], rawCols: number): void {
    const cols: number = Math.max(1, rawCols);
    if (this.lastItemsRef === items && this.lastCols === cols) {
      return;
    }
    this.lastItemsRef = items;
    this.lastCols = cols;
    const next: RelatedRowEntry[] = [];
    for (let i = 0; i < items.length; i += cols) {
      const slice: VideoCardItem[] = items.slice(i, i + cols);
      const rowIndex: number = next.length;
      const idPart: string = slice.length === 1
        ? slice[0].id
        : slice.map((v: VideoCardItem) => v.id).join('|');
      next.push({
        key: this.keyPrefix + cols + '_' + rowIndex + '_' + idPart,
        rowIndex: rowIndex,
        cols: cols,
        items: slice
      });
    }
    if (this.rows.length === next.length) {
      let same: boolean = true;
      for (let i = 0; i < next.length; i++) {
        if (this.rows[i].key !== next[i].key) {
          same = false;
          break;
        }
      }
      if (same) {
        this.rows = next;
        return;
      }
    }
    this.rows = next;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }
}

/** 播放页简介 Tab（UP 主/番剧头栏、标题简介、一键互动条、分 P、分段章节、合集/番剧选集、标签与相关推荐） */
@Component
export struct PlayerIntroTabView {
  @Prop hasDetail: boolean = false;
  @Prop isLive: boolean = false;
  @Prop isBangumi: boolean = false;
  @Prop ownerMid: number = 0;
  @Prop ownerName: string = '';
  @Prop ownerFace: string = '';
  @Prop ownerOfficialVerify: number = -1;
  @Prop ownerSubtitle: string = '';
  @Prop ownerFollowed: boolean = false;
  @Prop bangumiFollowed: boolean = false;
  @Prop staffDataRev: number = 0;
  @Prop staffFollowPendingRev: number = 0;

  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop argueMsg: string = '';
  @Prop argueLink: string = '';
  @Prop isAigc: boolean = false;
  @Prop isChargeOnly: boolean = false;
  @Prop isChargePreview: boolean = false;
  @Prop isChargeQa: boolean = false;
  @Prop @Watch('onDescExpandedChange') descExpanded: boolean = false;
  @Prop introChipsExpanded: boolean = false;
  @Prop @Watch('onIntroChaptersVisibilityChange') introChaptersExpanded: boolean = false;
  @Prop viewCount: number = 0;
  @Prop danmakuCount: number = 0;
  @Prop pubdate: number = 0;

  @Prop liked: boolean = false;
  @Prop coined: boolean = false;
  @Prop coinedCount: number = 0;
  @Prop coinCharging: boolean = false;
  @Prop faved: boolean = false;
  @Prop watchLater: boolean = false;
  @Prop tripleCharging: boolean = false;
  @Prop likeCount: number = 0;
  @Prop coinCount: number = 0;
  @Prop favoriteCount: number = 0;
  @Prop shareCount: number = 0;

  @Prop @Watch('onSeasonTrackChange') currentBvid: string = '';
  @Prop @Watch('onCurrentCidChange') currentCid: number = 0;
  @Prop currentQuality: number = 80;
  @Prop @Watch('onPagesTrackChange') pagesDataRev: number = 0;
  @Prop @Watch('onPagesTrackChange') currentPartIdx: number = 0;
  @Prop @Watch('onChaptersTrackChange') metaDataRev: number = 0;
  @Prop @Watch('onChaptersTrackChange') activeChapterIdx: number = -1;
  @Prop @Watch('onChapterLocateNonceChange') chapterLocateNonce: number = 0;
  @Prop seasonTitle: string = '';
  @Prop seasonBadgeText: string = '';
  @Prop seasonCanOpenAll: boolean = false;
  @Prop seasonCanSubscribe: boolean = false;
  @Prop seasonSubscribed: boolean = false;
  @Prop seasonSubPending: boolean = false;
  @Prop seasonFavCount: number = 0;
  @Prop @Watch('onSeasonTrackChange') seasonDataRev: number = 0;
  @Prop @Watch('onSeasonTrackChange') currentSeasonEpIdx: number = 0;
  @Prop @Watch('syncSeasonSource') seasonHasCover: boolean = false;
  @Prop @Watch('onSeasonSortOrderChange') episodeSortDesc: boolean = false;
  @Prop @Watch('onPanelVisibleChange') isPanelVisible: boolean = true;
  @Prop @Watch('onEpisodeLocateNonceChange') episodeLocateNonce: number = 0;

  @Prop @Watch('syncRelatedSource') relatedDataRev: number = 0;
  @Prop @Watch('syncRelatedSource') relatedCols: number = 1;
  @Prop relatedEntered: boolean = false;
  @Prop relatedBloomActive: boolean = false;
  @Prop panelWinW: number = 390;
  @Prop isCompactSplit: boolean = false;
  @Prop isWideSplit: boolean = false;
  @Prop contentTopPad: number = 0;
  @Prop bottomInset: number = 0;
  @Prop preloadReady: boolean = true;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  pendingStaffFollowMids: Set<number> = new Set<number>();
  scroller: Scroller = new Scroller();

  onOpenOwnerSpace: () => void = () => {};
  onToggleOwnerFollow: () => void = () => {};
  onOpenStaffSpace: (member: VideoStaffMember) => void = () => {};
  onToggleStaffFollow: (member: VideoStaffMember) => void = () => {};
  onOpenAllStaff: () => void = () => {};
  onOpenDanmakuList: () => void = () => {};
  onOpenNoticeLink: (url: string) => void = () => {};
  onOpenDescLink: (link: CommentJumpLink) => void = () => {};
  onOpenChargeQa: () => void = () => {};
  onToggleDescExpanded: () => void = () => {};
  onToggleIntroChipsExpanded: () => void = () => {};
  onToggleIntroChaptersExpanded: () => void = () => {};
  onTextSelectionActiveChange: (active: boolean) => void = () => {};
  onStartTripleCharge: (holdMs: number) => void = () => {};
  onStopTripleCharge: () => void = () => {};
  onLike: () => void = () => {};
  onOpenCoinSheet: () => void = () => {};
  onStartCoinCharge: () => void = () => {};
  onStopCoinCharge: () => void = () => {};
  onOpenFavSheet: () => void = () => {};
  onLongPressFavSheet: () => void = () => {};
  onTriple: () => void = () => {};
  onOpenShareSheet: () => void = () => {};
  onAddWatchLater: () => void = () => {};
  onOpenEpisodePicker: (kind: string) => void = () => {};
  onSwitchPart: (pt: VideoPagePart) => void = () => {};
  onSeekToChapter: (vp: VideoViewPoint) => void = () => {};
  onSwitchSeasonEpisode: (ep: VideoSeasonEpisode) => void = () => {};
  onToggleEpisodeSort: () => void = () => {};
  onOpenOwnerCollection: (col: UpCollectionItem | null) => void = () => {};
  onOpenSeasonFullList: () => void = () => {};
  onToggleSeasonSubscribe: () => void = () => {};
  onOpenBgmSheet: (musicId: string) => void = () => {};
  onOpenTagSearch: (tag: string) => void = () => {};
  onOpenRelatedVideo: (v: VideoCardItem) => void = () => {};
  onBlockRelatedUp: (v: VideoCardItem) => void = () => {};
  onNotInterestedRelated: (v: VideoCardItem, reason: VideoNotInterestedReason) => void = () => {};
  onIntroScroll: (yOffset: number) => void = () => {};
  shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource) => boolean = () => false;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink(StorageKeys.SHOW_COVER_VIEW_COUNT) showCoverViewCount: boolean = SHOW_COVER_VIEW_COUNT_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_SEASON_SHOW_PREVIEW) @Watch('onSeasonShowPreviewChange') playerSeasonShowPreview: boolean =
    PrefsStore.settings().playerSeasonShowPreview;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string =
    PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.SHOW_VIDEO_BGM_ENTRY) showVideoBgmEntry: boolean =
    PrefsStore.settings().showVideoBgmEntry;
  @StorageLink(StorageKeys.PLAYER_INTRO_WRAP_CHIPS) playerIntroWrapChips: boolean =
    PrefsStore.settings().playerIntroWrapChips;
  @StorageLink(StorageKeys.PLAYER_INTRO_COLLAPSE_CHIPS) playerIntroCollapseChips: boolean =
    PrefsStore.settings().playerIntroCollapseChips;
  @StorageLink(StorageKeys.PLAYER_INTRO_COLLAPSE_CHAPTERS) @Watch('onIntroChaptersVisibilityChange') playerIntroCollapseChapters: boolean =
    PrefsStore.settings().playerIntroCollapseChapters;
  @StorageLink(StorageKeys.SHOW_VIDEO_TAGS) showVideoTags: boolean =
    PrefsStore.settings().showVideoTags;

  private relatedSource: RelatedRowDataSource = new RelatedRowDataSource('intro_rel_');
  private seasonEpSource: ArrayDataSource<SeasonEpCarouselItem> = new ArrayDataSource<SeasonEpCarouselItem>();
  private lastSeasonItems: SeasonEpCarouselItem[] = [];
  private pagesSource: ArrayDataSource<MultiPartCarouselItem> = new ArrayDataSource<MultiPartCarouselItem>();
  private chaptersSource: ArrayDataSource<ChapterListEntry> = new ArrayDataSource<ChapterListEntry>();
  private lastChapterItems: ChapterListEntry[] = [];
  private partsListScroller: ListScroller = new ListScroller();
  private seasonListScroller: ListScroller = new ListScroller();
  private chaptersListScroller: ListScroller = new ListScroller();
  private disposed: boolean = false;
  private partsListReady: boolean = false;
  private seasonListReady: boolean = false;
  private chaptersListReady: boolean = false;
  private lastLocatedPartSig: string = '';
  private lastLocatedSeasonSig: string = '';
  private lastLocatedChapterSig: string = '';
  private partsVisibleStart: number = -1;
  private partsVisibleEnd: number = -1;
  private seasonVisibleStart: number = -1;
  private seasonVisibleEnd: number = -1;
  private chaptersVisibleStart: number = -1;
  private chaptersVisibleEnd: number = -1;
  private lastPartsListWidthVp: number = 0;
  private lastSeasonListWidthVp: number = 0;
  private lastChaptersListWidthVp: number = 0;
  private partsHiddenResized: boolean = false;
  private seasonHiddenResized: boolean = false;
  private chaptersHiddenResized: boolean = false;
  private pendingSeasonSortReset: boolean = false;
  private partsLocateTimer: number = -1;
  private seasonLocateTimer: number = -1;
  private chaptersLocateTimer: number = -1;
  private partsVerifyTimer: number = -1;
  private seasonVerifyTimer: number = -1;
  private readonly touchPrewarm: TouchPrewarmGuard = new TouchPrewarmGuard();
  private chaptersVerifyTimer: number = -1;
  private seasonSortResetTimer: number = -1;
  private lastReportedIntroScrollY: number = 0;
  private cachedIntroLayoutStyle: string = '';
  private cachedIntroLayoutCompact: boolean = false;
  private cachedIntroLayoutPad: number = -1;
  private cachedIntroLayoutVal: PlayerIntroRelatedLayout | null = null;
  private cachedIntroSecStyleKey: string = '';
  private cachedIntroSecStyleVal: PlayerIntroSectionStyle | null = null;
  private readonly cbOpenRelatedVideo: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.onOpenRelatedVideo(v);
  };
  private readonly cbBlockRelatedUp: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.onBlockRelatedUp(v);
  };
  private readonly cbNotInterestedRelated: (v: VideoCardItem, reason: VideoNotInterestedReason) => void =
    (v: VideoCardItem, reason: VideoNotInterestedReason): void => {
      this.onNotInterestedRelated(v, reason);
    };
  @State private descCloseSelectionRev: number = 0;
  private readonly descCopyGuard: IntroDescCopyGuardState = createIntroDescCopyGuardState();

  aboutToAppear(): void {
    this.disposed = false;
    this.syncRelatedSource();
    this.syncSeasonSource();
    this.syncPagesSource();
    this.syncChaptersSource();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.touchPrewarm.clear();
    this.resetIntroDescSelection();
    this.clearPartsLocateTimer();
    this.clearSeasonLocateTimer();
    this.clearChaptersLocateTimer();
    this.clearPartsVerifyTimer();
    this.clearSeasonVerifyTimer();
    this.clearChaptersVerifyTimer();
    this.clearSeasonSortResetTimer();
    this.partsListReady = false;
    this.seasonListReady = false;
    this.chaptersListReady = false;
    this.partsVisibleStart = -1;
    this.partsVisibleEnd = -1;
    this.seasonVisibleStart = -1;
    this.seasonVisibleEnd = -1;
    this.chaptersVisibleStart = -1;
    this.chaptersVisibleEnd = -1;
    this.lastPartsListWidthVp = 0;
    this.lastSeasonListWidthVp = 0;
    this.lastChaptersListWidthVp = 0;
    this.partsHiddenResized = false;
    this.seasonHiddenResized = false;
    this.chaptersHiddenResized = false;
    this.pendingSeasonSortReset = false;
    this.lastLocatedPartSig = '';
    this.lastLocatedSeasonSig = '';
    this.lastLocatedChapterSig = '';
  }

  private clearPartsLocateTimer(): void {
    if (this.partsLocateTimer >= 0) {
      clearTimeout(this.partsLocateTimer);
      this.partsLocateTimer = -1;
    }
  }

  private clearSeasonLocateTimer(): void {
    if (this.seasonLocateTimer >= 0) {
      clearTimeout(this.seasonLocateTimer);
      this.seasonLocateTimer = -1;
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

  private clearChaptersLocateTimer(): void {
    if (this.chaptersLocateTimer >= 0) {
      clearTimeout(this.chaptersLocateTimer);
      this.chaptersLocateTimer = -1;
    }
  }

  private clearChaptersVerifyTimer(): void {
    if (this.chaptersVerifyTimer >= 0) {
      clearTimeout(this.chaptersVerifyTimer);
      this.chaptersVerifyTimer = -1;
    }
  }

  private clearSeasonSortResetTimer(): void {
    if (this.seasonSortResetTimer >= 0) {
      clearTimeout(this.seasonSortResetTimer);
      this.seasonSortResetTimer = -1;
    }
  }

  private onDescExpandedChange(): void {
    if (!this.descExpanded) {
      this.closeIntroDescSelection();
    }
  }

  private closeIntroDescSelection(): void {
    const wasSelecting: boolean = this.descCopyGuard.textSelecting;
    this.descCopyGuard.textSelecting = false;
    this.descCopyGuard.selectingOnTouchDown = false;
    if (!this.disposed) {
      this.descCloseSelectionRev += 1;
    }
    if (wasSelecting) {
      this.onTextSelectionActiveChange(false);
    }
  }

  private resetIntroDescSelection(): void {
    resetIntroDescCopyGuard(this.descCopyGuard);
    if (!this.disposed) {
      this.descCloseSelectionRev += 1;
    }
    this.onTextSelectionActiveChange(false);
  }

  private handleIntroDescSelectionChange(active: boolean): void {
    markIntroDescSelectionChange(this.descCopyGuard, active, Date.now());
    this.onTextSelectionActiveChange(active);
  }

  private handleIntroDescPartialCopied(copied: string): void {
    markIntroDescCopied(this.descCopyGuard, Date.now());
    this.onTextSelectionActiveChange(false);
    const tip: string = resolveIntroDescPartialCopyToast(copied, this.desc);
    if (tip !== '') {
      Toast.ok(tip);
    }
  }

  private copyFullIntroDesc(): void {
    const fullText: string = resolveIntroDescCopyAllText(this.desc);
    if (fullText === '') {
      return;
    }
    if (Format.copyText(fullText)) {
      Haptics.success();
      Toast.ok(resolveIntroDescCopyAllToast());
    }
    markIntroDescCopied(this.descCopyGuard, Date.now());
    this.closeIntroDescSelection();
  }

  private copyIntroTitle(): void {
    const cleanTitle: string = resolveIntroTitleCopyText(this.title);
    if (cleanTitle === '') {
      return;
    }
    markIntroTitleLongPressStart(this.descCopyGuard, Date.now());
    this.closeIntroDescSelection();
    if (Format.copyText(cleanTitle)) {
      Haptics.success();
      Toast.ok(resolveIntroTitleCopyToast(this.isLive));
    }
  }

  private onCurrentCidChange(): void {
    this.resetIntroDescSelection();
    this.syncSeasonSource();
    this.syncPagesSource();
    this.syncChaptersSource();
    this.pendingSeasonSortReset = false;
    this.clearSeasonSortResetTimer();
    this.schedulePartsLocate(true);
    this.scheduleSeasonLocate(true);
    this.scheduleChaptersLocate(true);
  }

  private onPagesTrackChange(): void {
    this.syncPagesSource();
    this.schedulePartsLocate(true);
  }

  private onChaptersTrackChange(): void {
    this.syncChaptersSource();
    this.scheduleChaptersLocate(true);
  }

  private onChapterLocateNonceChange(): void {
    this.syncChaptersSource();
    this.scheduleChaptersLocate(true);
  }

  private onSeasonTrackChange(): void {
    this.resetIntroDescSelection();
    this.syncSeasonSource();
    this.pendingSeasonSortReset = false;
    this.clearSeasonSortResetTimer();
    this.scheduleSeasonLocate(true);
  }

  private onEpisodeLocateNonceChange(): void {
    this.pendingSeasonSortReset = false;
    this.clearSeasonSortResetTimer();
    this.schedulePartsLocate(true);
    this.scheduleSeasonLocate(true);
  }

  private onPanelVisibleChange(): void {
    if (!this.isPanelVisible) {
      this.resetIntroDescSelection();
      this.clearPartsLocateTimer();
      this.clearSeasonLocateTimer();
      this.clearChaptersLocateTimer();
      this.clearPartsVerifyTimer();
      this.clearSeasonVerifyTimer();
      this.clearChaptersVerifyTimer();
      this.clearSeasonSortResetTimer();
      return;
    }
    const partsTotal: number = this.panelData.pages.length;
    const partsDisplayIdx: number = resolveEpisodeDisplayIndex(this.activePartIdx(), partsTotal, false);
    const forceParts: boolean = shouldForceRelocateOnPanelVisible(
      this.partsHiddenResized,
      partsDisplayIdx,
      partsTotal,
      this.partsVisibleStart,
      this.partsVisibleEnd
    );
    this.partsHiddenResized = false;
    this.schedulePartsLocate(false, 48, forceParts);

    const chaptersTotal: number = this.panelData.viewPoints.length;
    const chaptersDisplayIdx: number = resolveEpisodeDisplayIndex(this.activeChapterIdx, chaptersTotal, false);
    const forceChapters: boolean = shouldForceRelocateOnPanelVisible(
      this.chaptersHiddenResized,
      chaptersDisplayIdx,
      chaptersTotal,
      this.chaptersVisibleStart,
      this.chaptersVisibleEnd
    );
    this.chaptersHiddenResized = false;
    if (shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)) {
      this.scheduleChaptersLocate(false, 48, forceChapters);
    }

    if (this.pendingSeasonSortReset) {
      this.seasonHiddenResized = false;
      this.scheduleSeasonSortReset(48);
    } else {
      const seasonTotal: number = this.panelData.seasonEpisodes.length;
      const seasonDisplayIdx: number = resolveEpisodeDisplayIndex(this.currentSeasonEpIdx, seasonTotal, this.episodeSortDesc);
      const forceSeason: boolean = shouldForceRelocateOnPanelVisible(
        this.seasonHiddenResized,
        seasonDisplayIdx,
        seasonTotal,
        this.seasonVisibleStart,
        this.seasonVisibleEnd
      );
      this.seasonHiddenResized = false;
      this.scheduleSeasonLocate(false, 48, forceSeason);
    }
  }

  private scheduleSeasonSortReset(delayMs: number = 16): void {
    this.clearSeasonSortResetTimer();
    this.clearSeasonLocateTimer();
    this.clearSeasonVerifyTimer();
    this.seasonSortResetTimer = setTimeout(() => {
      this.seasonSortResetTimer = -1;
      if (this.disposed || !this.seasonListReady || !this.isPanelVisible) {
        return;
      }
      this.pendingSeasonSortReset = false;
      const total: number = this.panelData.seasonEpisodes.length;
      const displayIdx: number = resolveEpisodeDisplayIndex(this.currentSeasonEpIdx, total, this.episodeSortDesc);
      this.lastLocatedSeasonSig = buildEpisodeLocateSig(
        this.currentBvid,
        this.currentCid,
        this.seasonDataRev,
        displayIdx,
        total,
        this.episodeLocateNonce
      );
      try {
        this.seasonListScroller.scrollToIndex(0, false, ScrollAlign.START);
      } catch (_e) {
      }
    }, delayMs);
  }

  private onSeasonSortOrderChange(): void {
    this.syncSeasonSource();
    this.seasonVisibleStart = -1;
    this.seasonVisibleEnd = -1;
    this.pendingSeasonSortReset = true;
    if (this.seasonListReady && this.isPanelVisible) {
      this.scheduleSeasonSortReset(16);
    }
  }

  private schedulePartsLocate(smooth: boolean, delayMs: number = 16, forceRelocate: boolean = false): void {
    this.clearPartsLocateTimer();
    this.partsLocateTimer = setTimeout(() => {
      this.partsLocateTimer = -1;
      this.locatePartsCarousel(smooth, forceRelocate);
    }, delayMs);
  }

  private scheduleSeasonLocate(smooth: boolean, delayMs: number = 16, forceRelocate: boolean = false): void {
    this.clearSeasonLocateTimer();
    this.seasonLocateTimer = setTimeout(() => {
      this.seasonLocateTimer = -1;
      this.locateSeasonCarousel(smooth, forceRelocate);
    }, delayMs);
  }

  private scheduleChaptersLocate(smooth: boolean, delayMs: number = 16, forceRelocate: boolean = false): void {
    this.clearChaptersLocateTimer();
    if (!shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)) {
      return;
    }
    this.chaptersLocateTimer = setTimeout(() => {
      this.chaptersLocateTimer = -1;
      this.locateChaptersCarousel(smooth, forceRelocate);
    }, delayMs);
  }

  private scheduleChaptersLocateVerify(targetSig: string, displayIdx: number, total: number, delayMs: number): void {
    this.clearChaptersVerifyTimer();
    if (!shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)) {
      return;
    }
    this.chaptersVerifyTimer = setTimeout(() => {
      this.chaptersVerifyTimer = -1;
      if (this.disposed || !this.chaptersListReady || !this.isPanelVisible ||
        !shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded) ||
        this.lastLocatedChapterSig !== targetSig) {
        return;
      }
      if (!shouldRetryEpisodeLocateAfterSettle(displayIdx, total, this.chaptersVisibleStart, this.chaptersVisibleEnd)) {
        return;
      }
      try {
        this.chaptersListScroller.scrollToIndex(
          displayIdx,
          false,
          displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
        );
      } catch (_e) {
      }
    }, delayMs);
  }

  private schedulePartsLocateVerify(targetSig: string, displayIdx: number, total: number, delayMs: number): void {
    this.clearPartsVerifyTimer();
    this.partsVerifyTimer = setTimeout(() => {
      this.partsVerifyTimer = -1;
      if (this.disposed || !this.partsListReady || !this.isPanelVisible || this.lastLocatedPartSig !== targetSig) {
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
      if (this.disposed || !this.seasonListReady || !this.isPanelVisible || this.lastLocatedSeasonSig !== targetSig) {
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

  private onSeasonShowPreviewChange(): void {
    this.seasonVisibleStart = -1;
    this.seasonVisibleEnd = -1;
    this.lastLocatedSeasonSig = '';
    this.syncSeasonSource();
  }

  private onIntroChaptersVisibilityChange(): void {
    const showContent: boolean = shouldShowIntroChaptersContent(
      this.playerIntroCollapseChapters,
      this.introChaptersExpanded
    );
    if (!showContent) {
      this.clearChaptersLocateTimer();
      this.clearChaptersVerifyTimer();
      this.chaptersListReady = false;
      this.chaptersVisibleStart = -1;
      this.chaptersVisibleEnd = -1;
      this.lastChaptersListWidthVp = 0;
      this.chaptersHiddenResized = false;
      this.lastLocatedChapterSig = '';
      this.syncChaptersSource();
      return;
    }
    this.chaptersVisibleStart = -1;
    this.chaptersVisibleEnd = -1;
    this.lastLocatedChapterSig = '';
    this.syncChaptersSource();
    this.scheduleChaptersLocate(false, 32, true);
  }

  private syncRelatedSource(): void {
    this.relatedSource.replace(this.panelData.related, this.relatedCols);
  }

  private activePartIdx(): number {
    return resolveActivePartIndex(this.panelData.pages, this.currentCid, this.currentPartIdx);
  }

  private partsCarouselInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.activePartIdx(), this.panelData.pages.length, false, 1);
  }

  private chaptersCarouselInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.activeChapterIdx, this.panelData.viewPoints.length, false, 1);
  }

  private chaptersHaveCover(): boolean {
    return hasChapterThumbnails(this.introViewPoints());
  }

  private syncChaptersSource(): void {
    if (!shouldBuildIntroChapterItems(
      this.playerIntroCollapseChapters,
      this.introChaptersExpanded,
      this.panelData.viewPoints.length
    )) {
      if (this.lastChapterItems.length > 0) {
        this.lastChapterItems = [];
        this.chaptersSource.sync(
          [],
          (it: ChapterListEntry) => it.stableId,
          (a: ChapterListEntry, b: ChapterListEntry) => a === b || (a.key === b.key && a.vp === b.vp)
        );
      }
      return;
    }
    const out: ChapterListEntry[] = buildStableChapterListItems(
      this.lastChapterItems,
      this.panelData.viewPoints,
      this.activeChapterIdx,
      'ivp'
    );
    this.lastChapterItems = out;
    this.chaptersSource.sync(
      out,
      (it: ChapterListEntry) => it.stableId,
      (a: ChapterListEntry, b: ChapterListEntry) => a === b || (a.key === b.key && a.vp === b.vp)
    );
  }

  private locateChaptersCarousel(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.chaptersListReady || !this.isPanelVisible ||
      !shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)) {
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
      this.chaptersVisibleStart,
      this.chaptersVisibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    this.clearChaptersVerifyTimer();
    try {
      this.chaptersListScroller.scrollToIndex(
        displayIdx,
        useSmooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedChapterSig = sig;
      this.scheduleChaptersLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 180);
    } catch (_e) {
    }
  }

  private locatePartsCarousel(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.partsListReady || !this.isPanelVisible) {
      return;
    }
    const total: number = this.panelData.pages.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.activePartIdx(), total, false);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.pagesDataRev,
      displayIdx,
      total,
      this.episodeLocateNonce
    );
    const forceLocate: boolean = forceRelocate || this.episodeLocateNonce > 0;
    const prevSig: string = forceRelocate ? '' : this.lastLocatedPartSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, displayIdx, total, forceLocate)) {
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
      this.schedulePartsLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 180);
    } catch (_e) {
    }
  }

  private locateSeasonCarousel(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.seasonListReady || !this.isPanelVisible) {
      return;
    }
    this.pendingSeasonSortReset = false;
    this.clearSeasonSortResetTimer();
    const total: number = this.panelData.seasonEpisodes.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.currentSeasonEpIdx, total, this.episodeSortDesc);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.seasonDataRev,
      displayIdx,
      total,
      this.episodeLocateNonce
    );
    const forceLocate: boolean = forceRelocate || this.episodeLocateNonce > 0;
    const prevSig: string = forceRelocate ? '' : this.lastLocatedSeasonSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, displayIdx, total, forceLocate)) {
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
      this.scheduleSeasonLocateVerify(sig, displayIdx, total, useSmooth ? 340 : 180);
    } catch (_e) {
    }
  }

  private syncPagesSource(): void {
    const pages: VideoPagePart[] = this.panelData.pages;
    const activePart: number = resolveActivePartIndex(pages, this.currentCid, this.currentPartIdx);
    const out: MultiPartCarouselItem[] = [];
    for (let i = 0; i < pages.length; i++) {
      const pt: VideoPagePart = pages[i];
      const active: boolean = i === activePart;
      const stableId: string = 'mp_' + i + '_' + pt.cid;
      out.push({
        pt: pt,
        idx: i,
        active: active,
        stableId: stableId,
        key: stableId + '_' + (active ? '1' : '0')
      });
    }
    this.pagesSource.sync(
      out,
      (it: MultiPartCarouselItem) => it.stableId,
      (a: MultiPartCarouselItem, b: MultiPartCarouselItem) => a.key === b.key && a.pt === b.pt
    );
  }

  private syncSeasonSource(): void {
    if (!shouldBuildSeasonCarouselItems(this.playerSeasonShowPreview, this.panelData.seasonEpisodes.length)) {
      if (this.lastSeasonItems.length > 0) {
        this.lastSeasonItems = [];
        this.seasonEpSource.sync(
          [],
          (it: SeasonEpCarouselItem) => it.stableId,
          (a: SeasonEpCarouselItem, b: SeasonEpCarouselItem) => a === b
        );
      }
      return;
    }
    const out: SeasonEpCarouselItem[] = buildStableSeasonCarouselItems(
      this.lastSeasonItems,
      this.panelData.seasonEpisodes,
      this.episodeSortDesc,
      this.seasonHasCover,
      this.currentBvid,
      this.currentCid
    );
    this.lastSeasonItems = out;
    this.seasonEpSource.sync(
      out,
      (it: SeasonEpCarouselItem) => it.stableId,
      (a: SeasonEpCarouselItem, b: SeasonEpCarouselItem) => a === b || (a.key === b.key && a.ep === b.ep)
    );
  }

  private seasonCarouselInitialIndex(): number {
    return resolveEpisodeInitialIndex(
      this.currentSeasonEpIdx,
      this.panelData.seasonEpisodes.length,
      this.episodeSortDesc,
      1
    );
  }

  private introPages(): VideoPagePart[] {
    return this.pagesDataRev >= 0 ? this.panelData.pages : this.panelData.pages;
  }

  private introSeasonEpisodes(): VideoSeasonEpisode[] {
    return this.seasonDataRev >= 0 ? this.panelData.seasonEpisodes : this.panelData.seasonEpisodes;
  }

  private introViewPoints(): VideoViewPoint[] {
    return this.metaDataRev >= 0 ? this.panelData.viewPoints : this.panelData.viewPoints;
  }

  private activeChapterTitle(): string {
    const list: VideoViewPoint[] = this.introViewPoints();
    if (this.activeChapterIdx >= 0 && this.activeChapterIdx < list.length) {
      return list[this.activeChapterIdx].content;
    }
    return '';
  }

  private introOwnerCollections(): UpCollectionItem[] {
    return this.metaDataRev >= 0 ? this.panelData.ownerCollections : this.panelData.ownerCollections;
  }

  private introCollectionsSlice(): IntroCollectionSliceResult<UpCollectionItem> {
    return resolveIntroVisibleCollections(this.introOwnerCollections(), this.playerIntroWrapChips);
  }

  private introVideoTags(): string[] {
    return this.metaDataRev >= 0 ? this.panelData.videoTags : this.panelData.videoTags;
  }

  private introNormalizedVideoTags(): string[] {
    return normalizeIntroVideoTags(this.introVideoTags());
  }

  private introHasOwnerCollections(): boolean {
    return shouldShowIntroOwnerCollections(this.isLive, this.isBangumi, this.introOwnerCollections().length);
  }

  private introHasVideoTags(): boolean {
    return shouldShowIntroVideoTags(this.showVideoTags, this.isLive, this.introVideoTags());
  }

  private introOwnerCollectionsCount(): number {
    return this.introHasOwnerCollections() ? this.introOwnerCollections().length : 0;
  }

  private introVideoTagsCount(): number {
    return this.introHasVideoTags() ? this.introNormalizedVideoTags().length : 0;
  }

  private introVideoBgmTracks(): VideoBgmTrack[] {
    return this.metaDataRev >= 0 ? this.panelData.videoBgmTracks : this.panelData.videoBgmTracks;
  }

  private introRelated(): VideoCardItem[] {
    return this.relatedDataRev >= 0 ? this.panelData.related : this.panelData.related;
  }

  private shouldShowNoticeBanner(): boolean {
    const k: ContentNoticeKind = AiContentLabel.classify(this.argueMsg, this.isAigc);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.effectiveMessage(this.argueMsg, this.isAigc) !== '';
  }

  private isCurrentSeasonEpisode(ep: VideoSeasonEpisode): boolean {
    if (ep.cid > 0 && this.currentCid > 0) {
      return ep.cid === this.currentCid;
    }
    return ep.bvid !== '' && ep.bvid === this.currentBvid;
  }

  private seasonEpisodeViewCountPlan(ep: VideoSeasonEpisode): CoverViewCountPlan {
    return resolveCoverViewCountPlan({
      enabled: this.showCoverViewCount,
      viewCount: ep.viewCount,
      isLive: false,
      coverWidthVp: 138,
      compactGrid: false,
      isCompactCover: true
    });
  }

  private horizontalPad(): number {
    return this.isCompactSplit ? 10 : (this.isWideSplit ? Tokens.pagePad : resolvePagePad(this.panelWinW));
  }

  private introLayout(): PlayerIntroRelatedLayout {
    const pad: number = this.horizontalPad();
    if (this.cachedIntroLayoutVal !== null &&
      this.cachedIntroLayoutStyle === this.playerInfoBoxStyle &&
      this.cachedIntroLayoutCompact === this.isCompactSplit &&
      this.cachedIntroLayoutPad === pad) {
      return this.cachedIntroLayoutVal;
    }
    const next: PlayerIntroRelatedLayout = resolvePlayerIntroRelatedLayout(this.playerInfoBoxStyle, this.isCompactSplit, pad);
    this.cachedIntroLayoutStyle = this.playerInfoBoxStyle;
    this.cachedIntroLayoutCompact = this.isCompactSplit;
    this.cachedIntroLayoutPad = pad;
    this.cachedIntroLayoutVal = next;
    return next;
  }

  private introSecStyle(): PlayerIntroSectionStyle {
    if (this.cachedIntroSecStyleVal !== null && this.cachedIntroSecStyleKey === this.playerInfoBoxStyle) {
      return this.cachedIntroSecStyleVal;
    }
    const next: PlayerIntroSectionStyle = resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
    this.cachedIntroSecStyleKey = this.playerInfoBoxStyle;
    this.cachedIntroSecStyleVal = next;
    return next;
  }

  private isCinemaSubtitle(): boolean {
    const s: string = this.ownerSubtitle;
    return s.startsWith('影视') || s.startsWith('电影') || s.startsWith('电视剧') ||
      s.startsWith('纪录片') || s.startsWith('综艺');
  }

  private introStaff(): VideoStaffMember[] {
    return this.staffDataRev >= 0 ? this.panelData.staff : this.panelData.staff;
  }

  build() {
    List({ scroller: this.scroller, space: this.introLayout().listSpace }) {
      ListItem() {
        Column() {
        Column({ space: 12 }) {
        // UP 主 / 联合投稿 / 番剧信息条（联合投稿自动展示横向多 UP 共创条；单 UP 与番剧保持原有单行头栏零变动）
        if (shouldShowCoCreationStaff(this.isLive, this.isBangumi, this.introStaff())) {
          PlayerStaffStripView({
            staffDataRev: this.staffDataRev,
            ownerMid: this.ownerMid,
            ownerFollowed: this.ownerFollowed,
            staffFollowPendingRev: this.staffFollowPendingRev,
            isCompactSplit: this.isCompactSplit,
            panelData: this.panelData,
            pendingFollowMids: this.pendingStaffFollowMids,
            onOpenStaffSpace: (member: VideoStaffMember) => {
              this.onOpenStaffSpace(member);
            },
            onToggleStaffFollow: (member: VideoStaffMember) => {
              this.onToggleStaffFollow(member);
            },
            onOpenAllStaff: () => {
              this.onOpenAllStaff();
            }
          })
        } else {
          Row({ space: 10 }) {
            Row({ space: 10 }) {
              VerifiedAvatarView({
                srcUrl: this.ownerFace,
                avatarSize: 40,
                officialVerify: this.isBangumi ? -1 : this.ownerOfficialVerify,
                badgeId: 'player_intro_official_badge'
              })
              Column({ space: 2 }) {
                Text(PrefsStore.formatUpName(this.ownerMid, this.ownerName))
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                if (this.ownerSubtitle !== '') {
                  Text(this.ownerSubtitle)
                    .fontSize(11.5)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                }
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(HorizontalAlign.Start)
            }
            .id('player_intro_owner_entry')
            .accessibilityText(this.ownerMid > 0 ? '进入 UP 主个人主页' : 'UP 主信息')
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .alignItems(VerticalAlign.Center)
            .clickEffect(this.ownerMid > 0 ? { level: ClickEffectLevel.LIGHT, scale: 0.98 } : null)
            .onClick(() => {
              this.onOpenOwnerSpace();
            })

            Text(
              this.isBangumi
                ? (this.bangumiFollowed
                  ? (this.isCinemaSubtitle() ? '已追剧' : '已追番')
                  : (this.isCinemaSubtitle() ? '追剧' : '追番'))
                : (this.ownerFollowed ? '已关注' : '关注')
            )
              .id('player_follow_action_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(
                (this.isBangumi ? this.bangumiFollowed : this.ownerFollowed)
                  ? this.pal.dim
                  : this.pal.accentInk
              )
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(
                (this.isBangumi ? this.bangumiFollowed : this.ownerFollowed)
                  ? this.pal.surface2
                  : this.pal.accent
              )
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleOwnerFollow();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        // 标题、播放量/弹幕/独立发布日期行与可折叠简介（阅读型容器展开/收起采用无回弹 220ms Motion.std）
        Column({ space: 6 }) {
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              Text(this.title)
                .id('player_intro_title_text')
                .fontSize(this.isCompactSplit ? 15.5 : Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .lineHeight(this.isCompactSplit ? 21 : 23)
                .maxLines(this.descExpanded ? 6 : 2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: INTRO_TITLE_LONG_PRESS_DURATION_MS })
                    .onAction(() => {
                      if (!shouldEnableIntroTitleCopy(this.title)) {
                        return;
                      }
                      this.copyIntroTitle();
                    })
                    .onActionCancel(() => {
                      markIntroTitleLongPressCancel(this.descCopyGuard, Date.now());
                    })
                )
              SymbolGlyph(this.descExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(13)
                .fontColor([this.pal.dim2])
                .margin({ top: 4 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)

            if (this.hasDetail || this.viewCount > 0) {
              Column({ space: 3 }) {
                if (this.viewCount > 0 || (this.hasDetail && this.danmakuCount > 0)) {
                  Row({ space: 12 }) {
                    if (this.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(12.5)
                          .fontColor([this.pal.dim2])
                        Text(Format.count(this.viewCount) + '播放')
                          .fontSize(12)
                          .fontColor(this.pal.dim2)
                          .maxLines(1)
                      }
                      .id('player_intro_view_count')
                      .alignItems(VerticalAlign.Center)
                    }

                    if (this.hasDetail) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(12)
                          .fontColor([this.pal.accent])
                        Text(Format.count(this.danmakuCount) + '弹幕')
                          .fontSize(12)
                          .fontColor(this.pal.accent)
                          .maxLines(1)
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(10)
                          .fontColor([this.pal.accent])
                      }
                      .padding({ left: 7, right: 6, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.onOpenDanmakuList();
                      })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }

                if (this.hasDetail && (this.pubdate > 0 || this.isChargeOnly)) {
                  Row({ space: 8 }) {
                    if (this.isChargeOnly) {
                      ChargeInlineBadge({
                        compact: this.isCompactSplit,
                        label: (this.isChargePreview && !this.isCompactSplit) ? '充电专属 · 试看' : '充电专属',
                        toastHint: this.isChargePreview
                          ? '充电专属视频 · 未充电账号当前仅支持试看片段'
                          : '该视频为 UP 主充电专属内容'
                      })
                    }
                    if (this.isChargeQa && this.ownerMid > 0) {
                      Row({ space: 2 }) {
                        Text('专属问答')
                          .fontSize(this.isCompactSplit ? 9 : 10)
                          .maxFontScale(1.15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(ChargeContentLabel.inlineInk(this.themeDark))
                          .maxLines(1)
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(this.isCompactSplit ? 8.5 : 9.5)
                          .fontColor([ChargeContentLabel.inlineInk(this.themeDark)])
                      }
                      .padding({
                        left: this.isCompactSplit ? 5 : 7,
                        right: this.isCompactSplit ? 4 : 5.5,
                        top: 2,
                        bottom: 2
                      })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(ChargeContentLabel.inlineBg(this.themeDark))
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onOpenChargeQa();
                      })
                    }
                    if (this.pubdate > 0) {
                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.clock'))
                          .fontSize(11.5)
                          .fontColor([this.pal.dim2])
                        Text(Format.pubDateTime(this.pubdate))
                          .fontSize(11.5)
                          .fontColor(this.pal.dim2)
                          .maxLines(1)
                      }
                      .alignItems(VerticalAlign.Center)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            if (this.shouldShowNoticeBanner()) {
              AiContentNoticeBanner({
                message: this.argueMsg,
                link: this.argueLink,
                isAigc: this.isAigc,
                compact: this.isCompactSplit,
                onOpenLink: (url: string) => {
                  this.onOpenNoticeLink(url);
                }
              })
                .margin({ top: 2 })
            }
          }
          .id('player_intro_title_toggle')
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              markIntroTitleTouchDown(this.descCopyGuard);
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              markIntroTitleTouchFinish(this.descCopyGuard, Date.now());
            }
          })
          .onClick(() => {
            if (!shouldAllowIntroHeaderTapToggle(this.descCopyGuard, Date.now())) {
              this.closeIntroDescSelection();
              return;
            }
            this.closeIntroDescSelection();
            this.onToggleDescExpanded();
          })

          if (this.hasDetail && this.desc !== '') {
            Column({ space: 6 }) {
              Column() {
                RichEmoteText({
                  content: this.desc,
                  fontSizeVal: Tokens.fsCaption,
                  fontColorVal: this.pal.dim,
                  lineHeightVal: 19,
                  maxLinesVal: resolveIntroDescMaxLines(this.descExpanded),
                  enableLinks: true,
                  copyable: shouldEnableIntroDescCopy(this.hasDetail, this.desc),
                  copyAllMenuLabel: INTRO_DESC_COPY_ALL_MENU_LABEL,
                  copyAllMenuId: INTRO_DESC_COPY_ALL_MENU_ID,
                  closeSelectionRev: this.descCloseSelectionRev,
                  onSelectionActiveChange: (active: boolean) => {
                    this.handleIntroDescSelectionChange(active);
                  },
                  onCopyText: (copied: string) => {
                    this.handleIntroDescPartialCopied(copied);
                  },
                  onCopyAllText: () => {
                    this.copyFullIntroDesc();
                  },
                  onLinkClick: (link: CommentJumpLink) => {
                    markIntroDescLinkTap(this.descCopyGuard, Date.now());
                    this.onOpenDescLink(link);
                  }
                })
                  .id('player_intro_desc_text')
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .onTouch((ev: TouchEvent) => {
                if (ev.type === TouchType.Down) {
                  markIntroDescTouchDown(this.descCopyGuard);
                }
              })
              .parallelGesture(
                TapGesture({ count: 1, distanceThreshold: 12 })
                  .onAction(() => {
                    if (!shouldAllowIntroDescBodyTapExpand(this.descCopyGuard, this.descExpanded, Date.now())) {
                      return;
                    }
                    this.onToggleDescExpanded();
                  })
              )

              if (shouldShowIntroDescCopyBar(this.hasDetail, this.desc, this.descExpanded)) {
                Row({ space: 8 }) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.doc_text'))
                      .fontSize(12)
                      .fontColor([this.pal.accent])
                    Text('复制简介')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .maxLines(1)
                  }
                  .id('player_intro_copy_desc_btn')
                  .accessibilityText('复制完整视频简介')
                  .padding({ left: 9, right: 10, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.copyFullIntroDesc();
                  })

                  if (!this.isCompactSplit) {
                    Text('长按正文可自由选字')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })
                  } else {
                    Blank()
                  }

                  Row({ space: 2 }) {
                    Text('收起')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.dim)
                      .maxLines(1)
                    SymbolGlyph($r('sys.symbol.chevron_up'))
                      .fontSize(11)
                      .fontColor([this.pal.dim2])
                  }
                  .id('player_intro_collapse_desc_btn')
                  .accessibilityText('收起视频简介')
                  .padding({ left: 8, right: 7, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.closeIntroDescSelection();
                    this.onToggleDescExpanded();
                  })
                }
                .id('player_intro_desc_action_bar')
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .padding({ top: 2 })
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        // 可自定义一键互动横栏（显示项 / 排序 / 间距 / 双行大热区 / 三连长按防误触，自适应小窗、折叠双栏与平板分栏）
        if (!this.isLive) {
          PlayerActionBarView({
            idPrefix: 'player_intro',
            liked: this.liked,
            coined: this.coined,
            coinedCount: this.coinedCount,
            coinCharging: this.coinCharging,
            faved: this.faved,
            watchLater: this.watchLater,
            tripleCharging: this.tripleCharging,
            likeCount: this.likeCount,
            coinCount: this.coinCount,
            favoriteCount: this.favoriteCount,
            shareCount: this.shareCount,
            availableWidthVp: Math.max(220, this.panelWinW - this.horizontalPad() * 2),
            isCompactSplit: this.isCompactSplit,
            onStartTripleCharge: (holdMs: number) => {
              this.onStartTripleCharge(holdMs);
            },
            onStopTripleCharge: () => {
              this.onStopTripleCharge();
            },
            onLike: () => {
              this.onLike();
            },
            onOpenCoinSheet: () => {
              this.onOpenCoinSheet();
            },
            onStartCoinCharge: () => {
              this.onStartCoinCharge();
            },
            onStopCoinCharge: () => {
              this.onStopCoinCharge();
            },
            onOpenFavSheet: () => {
              this.onOpenFavSheet();
            },
            onLongPressFavSheet: () => {
              this.onLongPressFavSheet();
            },
            onTriple: () => {
              this.onTriple();
            },
            onOpenShareSheet: () => {
              this.onOpenShareSheet();
            },
            onAddWatchLater: () => {
              this.onAddWatchLater();
            }
          })
        }

        // 分 P 选集横滑条（番剧由下方专属「正片」合集卡片统一承载，避免重复出现两份选集；List + LazyForEach 虚拟化渲染杜绝百 P 视频阻塞）
        if (this.hasDetail && this.introPages().length > 1 && !this.isBangumi) {
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('选集（共 ' + this.introPages().length + ' P）')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Row({ space: 2 }) {
                Text('P' + (Math.max(0, this.activePartIdx()) + 1) + '/' + this.introPages().length + ' 全部')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(12.5)
                  .fontColor([this.pal.accent])
              }
              .padding(this.introSecStyle().continuous
                ? { left: 2, right: 0, top: 3, bottom: 3 }
                : { left: 8, right: 6, top: 3, bottom: 3 })
              .borderRadius(this.introSecStyle().continuous ? 0 : Tokens.rPill)
              .backgroundColor(this.introSecStyle().continuous ? Color.Transparent : this.pal.accentSoft)
              .onClick(() => {
                this.onOpenEpisodePicker('parts');
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            List({ space: 8, initialIndex: this.partsCarouselInitialIndex(), scroller: this.partsListScroller }) {
              LazyForEach(this.pagesSource, (item: MultiPartCarouselItem) => {
                ListItem() {
                  Text('P' + item.pt.page + ' ' + item.pt.part)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(item.active ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(item.active ? this.pal.accent : this.pal.fg)
                    .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                    .borderRadius(this.introSecStyle().chipRadius)
                    .backgroundColor(item.active
                      ? this.pal.accentSoft
                      : (this.introSecStyle().chipTransparentBg ? Color.Transparent : this.pal.surface2))
                    .border({
                      width: item.active
                        ? this.introSecStyle().chipActiveBorderWidth
                        : this.introSecStyle().chipBorderWidth,
                      color: item.active ? this.pal.accent : this.pal.line
                    })
                    .constraintSize({ maxWidth: 180 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .onTouch((ev: TouchEvent) => {
                      if (item.pt.cid !== this.currentCid && this.currentBvid !== '') {
                        this.touchPrewarm.handleVideoTouch(ev, this.currentBvid, item.pt.cid, this.currentQuality);
                      }
                    })
                    .onClick(() => {
                      this.onSwitchPart(item.pt);
                    })
                }
              }, (item: MultiPartCarouselItem) => item.key)
            }
            .listDirection(Axis.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .cachedCount(6)
            .width('100%')
            .height(40)
            .onScrollIndex((start: number, end: number) => {
              this.partsVisibleStart = start;
              this.partsVisibleEnd = end;
            })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down) {
                this.clearPartsVerifyTimer();
              }
            })
            .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
              const w: number = Number(newSize.width);
              if (Number.isFinite(w) && w > 0) {
                const prevW: number = this.lastPartsListWidthVp;
                this.lastPartsListWidthVp = w;
                const resized: boolean = shouldRelocateEpisodeOnWidthChange(prevW, w, this.panelData.pages.length);
                this.partsListReady = true;
                if (this.isPanelVisible) {
                  if (resized || this.partsHiddenResized) {
                    this.partsHiddenResized = false;
                    this.schedulePartsLocate(false, 32, true);
                  } else {
                    this.locatePartsCarousel(false);
                  }
                } else if (resized) {
                  this.partsHiddenResized = true;
                }
              } else {
                this.partsListReady = false;
              }
            })
            .onDisAppear(() => {
              this.clearPartsLocateTimer();
              this.clearPartsVerifyTimer();
              this.partsListReady = false;
              this.partsVisibleStart = -1;
              this.partsVisibleEnd = -1;
              this.lastPartsListWidthVp = 0;
              this.lastLocatedPartSig = '';
            })
          }
          .id('player_intro_parts_section')
          .width('100%')
          .padding(this.introSecStyle().sectionBottomDivider ? { bottom: 10 } : 0)
          .border(this.introSecStyle().sectionBottomDivider
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 0, color: Color.Transparent })
          .alignItems(HorizontalAlign.Start)
        }

        // UP 主分段章节（唯一章节入口：默认折叠为单行摘要入口，点击就地展开并自动定位当前章节；关闭「默认收起视频章节」恢复直接展开）
        if (this.introViewPoints().length > 0) {
          Column({ space: 8 }) {
            if (shouldShowIntroChaptersToggleBar(
              this.playerIntroCollapseChapters,
              this.introViewPoints().length
            )) {
              PlayerIntroChaptersToggleBar({
                chaptersCount: this.introViewPoints().length,
                activeChapterIdx: this.activeChapterIdx,
                activeChapterTitle: this.activeChapterTitle(),
                expanded: this.introChaptersExpanded,
                isCompactSplit: this.isCompactSplit,
                onToggle: () => {
                  this.onToggleIntroChaptersExpanded();
                },
                onOpenAll: () => {
                  this.onOpenEpisodePicker('chapters');
                }
              })
            } else {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.list_bullet'))
                  .fontSize(14)
                  .fontColor([this.pal.accent])
                Text('视频章节（' + this.introViewPoints().length + ' 节）')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                Blank()
                PlayerIntroChaptersAllBtn({
                  label: this.activeChapterIdx >= 0 && this.activeChapterIdx < this.introViewPoints().length
                    ? ('第 ' + (this.activeChapterIdx + 1) + '/' + this.introViewPoints().length + ' 节 · 全部')
                    : '全部章节',
                  compact: false,
                  onTap: () => {
                    this.onOpenEpisodePicker('chapters');
                  }
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            if (shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)) {
            List({ space: 8, initialIndex: this.chaptersCarouselInitialIndex(), scroller: this.chaptersListScroller }) {
              LazyForEach(this.chaptersSource, (entry: ChapterListEntry) => {
                ListItem() {
                  if (entry.vp.imgUrl !== '') {
                    Column({ space: 5 }) {
                      Stack({ alignContent: Alignment.BottomStart }) {
                        Image(entry.vp.imgUrl)
                          .width(120)
                          .height(66)
                          .borderRadius(this.introSecStyle().chapterCoverRadius)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(this.pal.surface3)
                        Row({ space: 4 }) {
                          Text(Format.duration(entry.vp.fromSec))
                            .fontSize(10)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(entry.active ? this.pal.accent : '#B3000000')
                          if (entry.active) {
                            Text('播放中')
                              .fontSize(9.5)
                              .fontWeight(FontWeight.Bold)
                              .fontColor('#FFFFFF')
                              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                              .borderRadius(4)
                              .backgroundColor('#CC000000')
                          }
                        }
                        .margin({ left: 4, bottom: 4 })
                      }
                      .width(120)
                      .height(66)

                      Text(entry.vp.content)
                        .fontSize(11.5)
                        .fontWeight(entry.active ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(entry.active ? this.pal.accent : this.pal.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width(120)
                    }
                    .padding(this.introSecStyle().chapterCardPad)
                    .borderRadius(this.introSecStyle().chapterCardRadius)
                    .backgroundColor(entry.active
                      ? (this.introSecStyle().continuous ? this.pal.accentSoft : this.pal.accentTintCard)
                      : (this.introSecStyle().chipTransparentBg ? Color.Transparent : this.pal.surface2))
                    .border({
                      width: entry.active
                        ? this.introSecStyle().chipActiveBorderWidth
                        : this.introSecStyle().chipBorderWidth,
                      color: entry.active
                        ? (this.introSecStyle().continuous ? this.pal.accent : this.pal.accentTintBorder)
                        : this.pal.line
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      this.onSeekToChapter(entry.vp);
                    })
                  } else {
                    Row({ space: 6 }) {
                      Text(Format.duration(entry.vp.fromSec))
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(entry.active ? this.pal.accentInk : this.pal.accent)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(this.introSecStyle().continuous ? 3 : 5)
                        .backgroundColor(entry.active ? this.pal.accent : this.pal.accentSoft)
                      Text(entry.vp.content)
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(entry.active ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(entry.active ? this.pal.accent : this.pal.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: 164 })
                    }
                    .padding({ left: 9, right: 10, top: 7, bottom: 7 })
                    .borderRadius(this.introSecStyle().chipRadius)
                    .backgroundColor(entry.active
                      ? (this.introSecStyle().continuous ? this.pal.accentSoft : this.pal.accentTintCard)
                      : (this.introSecStyle().chipTransparentBg ? Color.Transparent : this.pal.surface2))
                    .border({
                      width: entry.active
                        ? this.introSecStyle().chipActiveBorderWidth
                        : this.introSecStyle().chipBorderWidth,
                      color: entry.active
                        ? (this.introSecStyle().continuous ? this.pal.accent : this.pal.accentTintBorder)
                        : this.pal.line
                    })
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      this.onSeekToChapter(entry.vp);
                    })
                  }
                }
              }, (entry: ChapterListEntry) => entry.key)
            }
            .id('player_intro_chapters_list')
            .listDirection(Axis.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .cachedCount(6)
            .width('100%')
            .height(this.chaptersHaveCover() ? 108 : 40)
            .onScrollIndex((start: number, end: number) => {
              this.chaptersVisibleStart = start;
              this.chaptersVisibleEnd = end;
            })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down) {
                this.clearChaptersVerifyTimer();
              }
            })
            .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
              const w: number = Number(newSize.width);
              if (Number.isFinite(w) && w > 0) {
                const prevW: number = this.lastChaptersListWidthVp;
                this.lastChaptersListWidthVp = w;
                const resized: boolean = shouldRelocateEpisodeOnWidthChange(prevW, w, this.panelData.viewPoints.length);
                this.chaptersListReady = true;
                if (this.isPanelVisible) {
                  if (resized || this.chaptersHiddenResized) {
                    this.chaptersHiddenResized = false;
                    this.scheduleChaptersLocate(false, 32, true);
                  } else {
                    this.locateChaptersCarousel(false);
                  }
                } else if (resized) {
                  this.chaptersHiddenResized = true;
                }
              } else {
                this.chaptersListReady = false;
              }
            })
            .onDisAppear(() => {
              this.clearChaptersLocateTimer();
              this.clearChaptersVerifyTimer();
              this.chaptersListReady = false;
              this.chaptersVisibleStart = -1;
              this.chaptersVisibleEnd = -1;
              this.lastChaptersListWidthVp = 0;
              this.lastLocatedChapterSig = '';
            })
            }
          }
          .id('player_intro_chapters_section')
          .width('100%')
          .padding(this.introSecStyle().sectionBottomDivider &&
            shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)
            ? { bottom: 10 }
            : 0)
          .border(this.introSecStyle().sectionBottomDivider &&
            shouldShowIntroChaptersContent(this.playerIntroCollapseChapters, this.introChaptersExpanded)
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 0, color: Color.Transparent })
          .alignItems(HorizontalAlign.Start)
        }

        // 官方风格视频合集 / 番剧正片剧集卡片（支持展开预览卡片与官方精简单行横条双模式切换）
        if (shouldShowPlayerSeasonCard(this.hasDetail, this.introSeasonEpisodes().length, this.seasonCanSubscribe)) {
          if (this.playerSeasonShowPreview) {
          Column({ space: 10 }) {
            // 顶部合集/系列横条（UGC 合集标题独占首行确保小屏/分栏不截断，订阅与排序置于下方独立操作行避免误触）
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.rectangle_stack'))
                .fontSize(15)
                .fontColor([this.pal.accent])
              Text(this.seasonBadgeText !== '' ? this.seasonBadgeText : (this.isBangumi ? '正片' : '合集'))
                .fontSize(10)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(5)
                .backgroundColor(this.pal.accent)
                .flexShrink(0)
              Text(this.seasonTitle !== '' ? this.seasonTitle : '视频合集')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (!this.seasonCanSubscribe && this.introSeasonEpisodes().length > 1) {
                Row({ space: 3 }) {
                  SymbolGlyph(this.episodeSortDesc ? $r('sys.symbol.text_and_arrow_up') : $r('sys.symbol.text_and_arrow_down'))
                    .fontSize(11)
                    .maxFontScale(1.15)
                    .fontColor([this.episodeSortDesc ? this.pal.accent : this.pal.dim])
                  Text(this.episodeSortDesc ? '倒序' : '正序')
                    .fontSize(11)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.episodeSortDesc ? this.pal.accent : this.pal.dim)
                }
                .padding({ left: 7, right: 8, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.episodeSortDesc ? this.pal.accentSoft : this.pal.surface2)
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onToggleEpisodeSort();
                })
              }
              if (this.seasonCanOpenAll) {
                Row({ space: 2 }) {
                  Text('全部')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(11)
                    .fontColor([this.pal.accent])
                }
                .padding({ left: 7, right: 6, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenSeasonFullList();
                })
              } else if (this.introSeasonEpisodes().length > 1) {
                Row({ space: 2 }) {
                  Text((this.currentSeasonEpIdx + 1) + '/' + this.introSeasonEpisodes().length)
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(13)
                    .fontColor([this.pal.accent])
                }
                .padding({ left: 2, top: 3, bottom: 3 })
                .flexShrink(0)
                .onClick(() => {
                  this.onOpenEpisodePicker('season');
                })
              } else {
                Text('共 ' + String(this.introSeasonEpisodes().length) + ' 集')
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              if (this.introSeasonEpisodes().length > 1) {
                this.onOpenEpisodePicker('season');
              } else if (this.seasonCanOpenAll) {
                this.onOpenSeasonFullList();
              }
            })

            // UGC 合集专属操作行：一键订阅/已订阅合集 + 订阅人数 + 正序/倒序
            if (this.seasonCanSubscribe) {
              Row({ space: 8 }) {
                Row({ space: 4 }) {
                  if (this.seasonSubPending) {
                    LoadingProgress()
                      .width(12)
                      .height(12)
                      .color(this.seasonSubscribed ? this.pal.dim : this.pal.accentInk)
                  } else {
                    SymbolGlyph(this.seasonSubscribed ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                      .fontSize(11.5)
                      .maxFontScale(1.15)
                      .fontColor([this.seasonSubscribed ? this.pal.dim : this.pal.accentInk])
                  }
                  Text(formatSeasonSubscribeLabel(this.seasonSubscribed, this.isCompactSplit))
                    .fontSize(11.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.seasonSubscribed ? this.pal.dim : this.pal.accentInk)
                }
                .id('player_season_subscribe_btn')
                .accessibilityText(this.seasonSubscribed ? '取消订阅合集' : '订阅关注合集')
                .padding({ left: 9, right: 10, top: 4.5, bottom: 4.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.seasonSubscribed ? this.pal.surface2 : this.pal.accent)
                .border({
                  width: this.seasonSubscribed ? 0.5 : 0,
                  color: this.pal.line
                })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .opacity(this.seasonSubPending ? 0.72 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onToggleSeasonSubscribe();
                })

                if (!this.isCompactSplit && this.seasonFavCount > 0) {
                  Text(Format.count(this.seasonFavCount) + '人订阅')
                    .fontSize(11)
                    .maxFontScale(1.15)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)
                }

                Blank()

                if (this.introSeasonEpisodes().length > 1) {
                  Row({ space: 3 }) {
                    SymbolGlyph(this.episodeSortDesc ? $r('sys.symbol.text_and_arrow_up') : $r('sys.symbol.text_and_arrow_down'))
                      .fontSize(11)
                      .maxFontScale(1.15)
                      .fontColor([this.episodeSortDesc ? this.pal.accent : this.pal.dim])
                    Text(this.episodeSortDesc ? '倒序' : '正序')
                      .fontSize(11)
                      .maxFontScale(1.15)
                      .maxLines(1)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.episodeSortDesc ? this.pal.accent : this.pal.dim)
                  }
                  .padding({ left: 7, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.episodeSortDesc ? this.pal.accentSoft : this.pal.surface2)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.onToggleEpisodeSort();
                  })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            // 卡片内剧集快选条（List + LazyForEach 虚拟化渲染，杜绝 1000+ 集长篇番剧同步建树卡死）
            List({ space: 8, initialIndex: this.seasonCarouselInitialIndex(), scroller: this.seasonListScroller }) {
              LazyForEach(this.seasonEpSource, (item: SeasonEpCarouselItem) => {
                ListItem() {
                  if (this.seasonHasCover) {
                    Column({ space: 0 }) {
                      Stack({ alignContent: Alignment.TopStart }) {
                        if (item.ep.cover !== '') {
                          Image(item.ep.cover)
                            .width('100%')
                            .height('100%')
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(this.pal.surface2)
                        } else {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.play_square'))
                              .fontSize(22)
                              .fontColor([this.pal.dim2])
                          }
                          .width('100%')
                          .height('100%')
                          .backgroundColor(this.pal.surface2)
                        }

                        Row()
                          .width('100%')
                          .height(26)
                          .linearGradient({
                            angle: 180,
                            colors: [['#00000000', 0.0], ['#8A000000', 1.0]]
                          })
                          .position({ left: 0, bottom: 0 })
                          .hitTestBehavior(HitTestMode.None)

                        Text(item.active ? '播放中' : String(item.origIdx + 1))
                          .fontSize(9.5)
                          .maxFontScale(1.15)
                          .maxLines(1)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(item.active ? this.pal.accentInk : '#FFFFFF')
                          .textAlign(TextAlign.Center)
                          .constraintSize({ minWidth: 18 })
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(6)
                          .backgroundColor(item.active ? this.pal.accent : '#A6000000')
                          .margin({ left: 5, top: 5 })

                        if (ChargeContentLabel.isEpisodeChargeOnly(item.ep)) {
                          ChargeCoverBadge({ compact: true })
                            .position({ right: 5, top: 5 })
                        } else if (item.ep.badge !== undefined && item.ep.badge !== '') {
                          Text(item.ep.badge)
                            .fontSize(8.5)
                            .maxFontScale(1.15)
                            .maxLines(1)
                            .fontWeight(FontWeight.Medium)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accent)
                            .position({ right: 5, top: 5 })
                        }

                        if (this.seasonEpisodeViewCountPlan(item.ep).showOnCover || item.ep.duration > 0) {
                          Row() {
                            Row() {
                              if (this.seasonEpisodeViewCountPlan(item.ep).showOnCover) {
                                CoverViewCountBadge({
                                  text: this.seasonEpisodeViewCountPlan(item.ep).text,
                                  iconSize: this.seasonEpisodeViewCountPlan(item.ep).iconSize,
                                  fontSize: this.seasonEpisodeViewCountPlan(item.ep).fontSize,
                                  maxFontScale: this.seasonEpisodeViewCountPlan(item.ep).maxFontScale,
                                  gap: this.seasonEpisodeViewCountPlan(item.ep).gap
                                })
                              }
                            }
                            .layoutWeight(1)
                            .constraintSize({ minWidth: 0 })
                            .margin({ right: 3 })
                            .alignItems(VerticalAlign.Center)
                            .clip(true)

                            if (item.ep.duration > 0) {
                              Text(Format.duration(item.ep.duration))
                                .fontSize(9.5)
                                .maxFontScale(1.12)
                                .maxLines(1)
                                .fontColor('#FFFFFF')
                                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                .borderRadius(4)
                                .backgroundColor('#8C000000')
                                .flexShrink(0)
                            }
                          }
                          .width('100%')
                          .padding({ left: 5, right: 5 })
                          .position({ left: 0, bottom: 7 })
                          .alignItems(VerticalAlign.Center)
                          .hitTestBehavior(HitTestMode.None)
                        }

                        CoverWatchProgressOverlay({
                          bvid: item.ep.bvid,
                          cid: item.ep.cid,
                          durationSec: item.ep.duration,
                          epId: item.ep.epId ?? 0,
                          barHeight: 3.5,
                          bottomRadius: 0
                        })
                          .id('player_intro_season_prog_' + String(item.origIdx))
                          .position({ left: 0, bottom: 0 })
                      }
                      .width('100%')
                      .height(78)
                      .clip(true)

                      Column() {
                        Text(item.ep.title)
                          .fontSize(11.5)
                          .fontWeight(item.active ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(item.active ? this.pal.accent : this.pal.fg)
                          .maxLines(2)
                          .lineHeight(15.5)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width('100%')
                      }
                      .width('100%')
                      .constraintSize({ minHeight: 42 })
                      .padding({ left: 7, right: 7, top: 5, bottom: 6 })
                      .alignItems(HorizontalAlign.Start)
                      .justifyContent(FlexAlign.Start)
                    }
                    .width(138)
                    .borderRadius(this.introSecStyle().seasonEpRadius)
                    .clip(true)
                    .backgroundColor(item.active
                      ? this.pal.accentSoft
                      : (this.introSecStyle().seasonCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn, this.pal)))
                    .border({
                      width: item.active ? 1.5 : (this.introSecStyle().seasonCardFlat ? 0.75 : 0.5),
                      color: item.active
                        ? this.pal.accent
                        : (this.introSecStyle().seasonCardFlat ? this.pal.line : this.pal.lineSoft)
                    })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      this.onSwitchSeasonEpisode(item.ep);
                    })
                  } else {
                    Row() {
                      Row({ space: 6 }) {
                        Text(String(item.origIdx + 1))
                          .fontSize(10.5)
                          .maxFontScale(1.15)
                          .maxLines(1)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(item.active ? this.pal.accentInk : this.pal.dim)
                          .textAlign(TextAlign.Center)
                          .constraintSize({ minWidth: 20, minHeight: 20 })
                          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(item.active ? this.pal.accent : this.pal.surface2)
                          .flexShrink(0)
                        Text(item.ep.title)
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(item.active ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(item.active ? this.pal.accent : this.pal.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 168 })
                        if (ChargeContentLabel.isEpisodeChargeOnly(item.ep)) {
                          ChargeInlineBadge({ compact: true })
                        } else if (item.ep.badge !== undefined && item.ep.badge !== '') {
                          Text(item.ep.badge)
                            .fontSize(9)
                            .maxFontScale(1.15)
                            .maxLines(1)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accent)
                            .flexShrink(0)
                        }
                      }
                      .alignItems(VerticalAlign.Center)
                      WatchProgressInlineTag({
                        bvid: item.ep.bvid,
                        cid: item.ep.cid,
                        durationSec: item.ep.duration,
                        epId: item.ep.epId ?? 0,
                        compact: true,
                        leadingGap: 6
                      })
                    }
                    .padding({ left: 8, right: 10, top: 7, bottom: 7 })
                    .borderRadius(this.introSecStyle().seasonEpTextRadius)
                    .backgroundColor(item.active
                      ? this.pal.accentSoft
                      : (this.introSecStyle().seasonCardFlat ? Color.Transparent : Mat.cardBg(this.hdsOn, this.pal)))
                    .border({
                      width: item.active ? 1 : (this.introSecStyle().seasonCardFlat ? 0.75 : 0.5),
                      color: item.active
                        ? this.pal.accent
                        : (this.introSecStyle().seasonCardFlat ? this.pal.line : this.pal.lineSoft)
                    })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.onSwitchSeasonEpisode(item.ep);
                    })
                  }
                }
              }, (item: SeasonEpCarouselItem) => item.key)
            }
            .listDirection(Axis.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .cachedCount(6)
            .width('100%')
            .height(this.seasonHasCover ? 128 : 40)
            .onScrollIndex((start: number, end: number) => {
              this.seasonVisibleStart = start;
              this.seasonVisibleEnd = end;
            })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down) {
                this.clearSeasonVerifyTimer();
              }
            })
            .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
              const w: number = Number(newSize.width);
              if (Number.isFinite(w) && w > 0) {
                const prevW: number = this.lastSeasonListWidthVp;
                this.lastSeasonListWidthVp = w;
                const resized: boolean = shouldRelocateEpisodeOnWidthChange(prevW, w, this.panelData.seasonEpisodes.length);
                this.seasonListReady = true;
                if (this.isPanelVisible) {
                  if (this.pendingSeasonSortReset) {
                    this.seasonHiddenResized = false;
                    this.scheduleSeasonSortReset(16);
                  } else if (resized || this.seasonHiddenResized) {
                    this.seasonHiddenResized = false;
                    this.scheduleSeasonLocate(false, 32, true);
                  } else {
                    this.locateSeasonCarousel(false);
                  }
                } else if (resized) {
                  this.seasonHiddenResized = true;
                }
              } else {
                this.seasonListReady = false;
              }
            })
            .onDisAppear(() => {
              this.clearSeasonLocateTimer();
              this.clearSeasonVerifyTimer();
              this.clearSeasonSortResetTimer();
              this.seasonListReady = false;
              this.seasonVisibleStart = -1;
              this.seasonVisibleEnd = -1;
              this.lastSeasonListWidthVp = 0;
              this.pendingSeasonSortReset = false;
              this.lastLocatedSeasonSig = '';
            })
          }
          .id('player_season_preview_card')
          .width('100%')
          .padding(this.introSecStyle().seasonCardFlat
            ? { left: 0, right: 0, top: 2, bottom: 10 }
            : this.introSecStyle().seasonCardPad)
          .borderRadius(this.introSecStyle().seasonCardRadius)
          .backgroundColor(this.introSecStyle().seasonCardFlat ? Color.Transparent : this.pal.accentTintCard)
          .border(this.introSecStyle().seasonCardFlat
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 1, color: this.pal.accentTintBorder })
          .alignItems(HorizontalAlign.Start)
          } else {
            // 官方精简单行合集横条：不挂载内层横向预览 List，避免左滑进入评论区时误滑合集视频
            Row({ space: this.isCompactSplit ? 6 : 8 }) {
              SymbolGlyph($r('sys.symbol.rectangle_stack'))
                .fontSize(14.5)
                .fontColor([this.pal.accent])
                .flexShrink(0)
              Text(resolvePlayerSeasonBadgeText(this.seasonBadgeText, this.isBangumi))
                .fontSize(10)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(5)
                .backgroundColor(this.pal.accent)
                .flexShrink(0)
              Text(resolvePlayerSeasonDisplayTitle(this.seasonTitle, this.isBangumi))
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })

              if (resolvePlayerSeasonCompactTrailing(
                this.introSeasonEpisodes().length,
                this.seasonCanOpenAll,
                this.seasonCanSubscribe
              ) === 'all') {
                Row({ space: 2 }) {
                  Text('全部')
                    .fontSize(11)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(11)
                    .fontColor([this.pal.accent])
                }
                .id('player_season_compact_all_btn')
                .padding({ left: 7, right: 6, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenSeasonFullList();
                })
              } else if (resolvePlayerSeasonCompactTrailing(
                this.introSeasonEpisodes().length,
                this.seasonCanOpenAll,
                this.seasonCanSubscribe
              ) === 'progress') {
                Row({ space: 3 }) {
                  if (!this.isCompactSplit) {
                    SymbolGlyph($r('sys.symbol.list_bullet'))
                      .fontSize(11.5)
                      .maxFontScale(1.15)
                      .fontColor([this.pal.accent])
                  }
                  Text(formatPlayerSeasonProgressText(this.currentSeasonEpIdx, this.introSeasonEpisodes().length))
                    .fontSize(12)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(12.5)
                    .fontColor([this.pal.accent])
                }
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
              } else if (resolvePlayerSeasonCompactTrailing(
                this.introSeasonEpisodes().length,
                this.seasonCanOpenAll,
                this.seasonCanSubscribe
              ) === 'subscribe') {
                Row({ space: 4 }) {
                  if (this.seasonSubPending) {
                    LoadingProgress()
                      .width(12)
                      .height(12)
                      .color(this.seasonSubscribed ? this.pal.dim : this.pal.accentInk)
                  } else {
                    SymbolGlyph(this.seasonSubscribed ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                      .fontSize(11.5)
                      .maxFontScale(1.15)
                      .fontColor([this.seasonSubscribed ? this.pal.dim : this.pal.accentInk])
                  }
                  Text(formatSeasonSubscribeLabel(this.seasonSubscribed, true))
                    .fontSize(11.5)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.seasonSubscribed ? this.pal.dim : this.pal.accentInk)
                }
                .id('player_season_compact_subscribe_btn')
                .accessibilityText(this.seasonSubscribed ? '取消订阅合集' : '订阅关注合集')
                .padding({ left: 8, right: 9, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.seasonSubscribed ? this.pal.surface2 : this.pal.accent)
                .border({
                  width: this.seasonSubscribed ? 0.5 : 0,
                  color: this.pal.line
                })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .opacity(this.seasonSubPending ? 0.72 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onToggleSeasonSubscribe();
                })
              } else {
                Text('共 ' + String(this.introSeasonEpisodes().length) + ' 集')
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontColor(this.pal.dim2)
                  .flexShrink(0)
              }
            }
            .id('player_season_compact_bar')
            .accessibilityText(buildPlayerSeasonCompactViewModel(
              this.seasonBadgeText,
              this.seasonTitle,
              this.isBangumi,
              this.introSeasonEpisodes().length,
              this.currentSeasonEpIdx,
              this.seasonCanOpenAll,
              this.seasonCanSubscribe
            ).accessibilityLabel)
            .width('100%')
            .padding(this.introSecStyle().seasonCardFlat
              ? { left: 0, right: 0, top: 8, bottom: 10 }
              : {
                  left: this.isCompactSplit ? 10 : 12,
                  right: this.isCompactSplit ? 8 : 10,
                  top: 10,
                  bottom: 10
                })
            .borderRadius(this.introSecStyle().seasonCompactRadius)
            .backgroundColor(this.introSecStyle().seasonCardFlat ? Color.Transparent : this.pal.accentTintCard)
            .border(this.introSecStyle().seasonCardFlat
              ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
              : { width: 0.5, color: this.pal.accentTintBorder })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
            .onClick(() => {
              const act: PlayerSeasonCompactAction = resolvePlayerSeasonCompactRowAction(
                this.introSeasonEpisodes().length,
                this.seasonCanOpenAll,
                this.seasonCanSubscribe
              );
              if (act === 'open_picker') {
                this.onOpenEpisodePicker('season');
              } else if (act === 'open_full_list') {
                Haptics.tap();
                this.onOpenSeasonFullList();
              }
            })
          }
        }

        // 发现视频音乐（默认由设置开关关闭保留原有简介页；开启后位于当前视频合集与下方折叠合集/标签之间，单行防左滑切评论误触）
        if (shouldShowVideoBgmEntry(this.showVideoBgmEntry, this.isLive, this.introVideoBgmTracks())) {
          Row({ space: this.isCompactSplit ? 8 : 10 }) {
            if (this.introVideoBgmTracks()[0].coverUrl !== '') {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Image(this.introVideoBgmTracks()[0].coverUrl)
                  .width('100%')
                  .height('100%')
                  .borderRadius(this.introSecStyle().bgmCoverRadius)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.pal.surface3)
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.music_fill'))
                    .fontSize(8.5)
                    .fontColor([this.pal.accentInk])
                }
                .width(14)
                .height(14)
                .borderRadius(7)
                .backgroundColor(this.pal.accent)
                .border({ width: 1, color: this.pal.surface2 })
              }
              .width(this.isCompactSplit ? 30 : 34)
              .height(this.isCompactSplit ? 30 : 34)
              .flexShrink(0)
            } else {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.music_fill'))
                  .fontSize(this.isCompactSplit ? 14 : 15)
                  .fontColor([this.pal.accent])
              }
              .width(this.isCompactSplit ? 30 : 34)
              .height(this.isCompactSplit ? 30 : 34)
              .borderRadius(this.introSecStyle().bgmCoverRadius)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
            }

            Column({ space: 2 }) {
              Text(formatBgmEntryLabel(this.introVideoBgmTracks()))
                .fontSize(this.isCompactSplit ? 12.5 : Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              Text(formatBgmEntrySubtitle(this.introVideoBgmTracks()))
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
            .alignItems(HorizontalAlign.Start)

            Row({ space: 2 }) {
              Text(this.introVideoBgmTracks().length > 1
                ? ('全部 ' + String(this.introVideoBgmTracks().length) + ' 首')
                : (this.isCompactSplit ? '详情' : '音乐详情'))
                .fontSize(11)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(11)
                .fontColor([this.pal.accent])
            }
            .padding({ left: 7, right: 6, top: 3.5, bottom: 3.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
          }
          .id('player_bgm_entry_bar')
          .accessibilityText(formatBgmEntryLabel(this.introVideoBgmTracks()))
          .width('100%')
          .padding(this.introSecStyle().bgmBarFlat
            ? { left: 0, right: 0, top: 6, bottom: 10 }
            : {
                left: this.isCompactSplit ? 8 : 10,
                right: this.isCompactSplit ? 8 : 10,
                top: 8,
                bottom: 8
              })
          .borderRadius(this.introSecStyle().bgmBarRadius)
          .backgroundColor(this.introSecStyle().bgmBarFlat ? Color.Transparent : this.pal.surface2)
          .border(this.introSecStyle().bgmBarFlat
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 0.5, color: this.pal.lineSoft })
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
          .onClick(() => {
            const list: VideoBgmTrack[] = this.introVideoBgmTracks();
            if (list.length > 0) {
              Haptics.tap();
              this.onOpenBgmSheet(list[0].musicId);
            }
          })
        }

        // UP 主合集·系列与视频标签区（默认折叠为单行摘要入口，点击就地展开/收起；关闭「默认收起合集·系列与标签」恢复直接展开）
        if (this.introHasOwnerCollections() || this.introHasVideoTags()) {
          Column({ space: 10 }) {
            if (shouldShowIntroChipsToggleBar(
              this.playerIntroCollapseChips,
              this.introHasOwnerCollections(),
              this.introHasVideoTags()
            )) {
              PlayerIntroChipsToggleBar({
                collectionsCount: this.introOwnerCollectionsCount(),
                tagsCount: this.introVideoTagsCount(),
                expanded: this.introChipsExpanded,
                isCompactSplit: this.isCompactSplit,
                onToggle: () => {
                  this.onToggleIntroChipsExpanded();
                }
              })
            }

            if (shouldShowIntroChipsContent(this.playerIntroCollapseChips, this.introChipsExpanded)) {
              // UP 主合集与系列快捷入口（默认多行自动换行完整展示；关闭「合集·系列与标签换行显示」可切回单行横向滑动）
              if (this.introHasOwnerCollections()) {
                if (this.playerIntroWrapChips) {
                  Flex({
                    wrap: FlexWrap.Wrap,
                    alignItems: ItemAlign.Center,
                    space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
                  }) {
                    PlayerIntroCollectionsAllPill({
                      onTap: () => {
                        this.onOpenOwnerCollection(null);
                      }
                    })
                      .flexShrink(0)

                    ForEach(this.introCollectionsSlice().visible, (col: UpCollectionItem) => {
                      PlayerIntroCollectionPill({
                        title: col.title,
                        total: col.total,
                        isLiveReplay: isIntroCollectionLiveReplay(col.kind, col.title, col.isLiveReplay),
                        titleMaxWidth: resolveIntroCollectionTitleMaxWidth(true, this.isCompactSplit),
                        chipId: 'player_up_col_chip_' + col.kind + '_' + col.id,
                        onTap: () => {
                          this.onOpenOwnerCollection(col);
                        }
                      })
                        .flexShrink(0)
                    }, (col: UpCollectionItem) => 'pcol_' + col.kind + '_' + col.id)

                    if (this.introCollectionsSlice().overflowCount > 0) {
                      Row({ space: 2 }) {
                        Text(formatIntroCollectionsMoreLabel(this.introCollectionsSlice().overflowCount))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .maxLines(1)
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(10.5)
                          .fontColor([this.pal.accent])
                      }
                      .id('player_up_collections_more_btn')
                      .accessibilityText('查看 UP 主全部合集与系列')
                      .padding({ left: 9, right: 7, top: 5.5, bottom: 5.5 })
                      .borderRadius(this.introSecStyle().collectionPillRadius)
                      .backgroundColor(this.pal.accentSoft)
                      .border({ width: 0.5, color: this.pal.accentTintBorder })
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onOpenOwnerCollection(null);
                      })
                    }
                  }
                  .id('player_up_collections_wrap')
                  .width('100%')
                } else {
                  Scroll() {
                    Row({ space: 6 }) {
                      PlayerIntroCollectionsAllPill({
                        onTap: () => {
                          this.onOpenOwnerCollection(null);
                        }
                      })
                        .flexShrink(0)

                      ForEach(this.introCollectionsSlice().visible, (col: UpCollectionItem) => {
                        PlayerIntroCollectionPill({
                          title: col.title,
                          total: col.total,
                          isLiveReplay: isIntroCollectionLiveReplay(col.kind, col.title, col.isLiveReplay),
                          titleMaxWidth: resolveIntroCollectionTitleMaxWidth(false, this.isCompactSplit),
                          chipId: 'player_up_col_chip_' + col.kind + '_' + col.id,
                          onTap: () => {
                            this.onOpenOwnerCollection(col);
                          }
                        })
                          .flexShrink(0)
                      }, (col: UpCollectionItem) => 'pcol_' + col.kind + '_' + col.id)
                    }
                  }
                  .id('player_up_collections_scroll')
                  .scrollable(ScrollDirection.Horizontal)
                  .align(Alignment.Start)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
              }

              // 视频标签（独立中性灰描边胶囊；受「详情页显示视频标签」控制，默认开启；开启换行时自动换行完整展示，关闭换行切回单行横滑）
              if (this.introHasVideoTags()) {
                if (this.playerIntroWrapChips) {
                  Flex({
                    wrap: FlexWrap.Wrap,
                    alignItems: ItemAlign.Center,
                    space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) }
                  }) {
                    ForEach(this.introNormalizedVideoTags(), (tag: string) => {
                      PlayerIntroVideoTagPill({
                        tag: tag,
                        maxWidth: resolveIntroTagChipMaxWidth(this.isCompactSplit),
                        onTap: () => {
                          this.onOpenTagSearch(tag);
                        }
                      })
                        .flexShrink(0)
                    }, (tag: string) => 'ptag_' + tag)
                  }
                  .id('player_video_tags_wrap')
                  .width('100%')
                } else {
                  Scroll() {
                    Row({ space: 6 }) {
                      ForEach(this.introNormalizedVideoTags(), (tag: string) => {
                        PlayerIntroVideoTagPill({
                          tag: tag,
                          maxWidth: resolveIntroTagChipMaxWidth(this.isCompactSplit),
                          onTap: () => {
                            this.onOpenTagSearch(tag);
                          }
                        })
                          .flexShrink(0)
                      }, (tag: string) => 'ptag_' + tag)
                    }
                  }
                  .id('player_video_tags_scroll')
                  .scrollable(ScrollDirection.Horizontal)
                  .align(Alignment.Start)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }
              }
            }
          }
          .id('player_intro_chips_section')
          .width('100%')
          .padding(this.introSecStyle().sectionBottomDivider &&
            shouldShowIntroChipsContent(this.playerIntroCollapseChips, this.introChipsExpanded)
            ? { bottom: 10 }
            : 0)
          .border(this.introSecStyle().sectionBottomDivider &&
            shouldShowIntroChipsContent(this.playerIntroCollapseChips, this.introChipsExpanded)
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 0, color: Color.Transparent })
          .alignItems(HorizontalAlign.Start)
        }

        // 相关推荐标题（随简介头部一起滚动，下方卡片由 List + LazyForEach 按需虚拟化渲染）
      }
      .width('100%')
      .padding({
        left: this.introLayout().headerInnerPadH,
        right: this.introLayout().headerInnerPadH,
        top: this.contentTopPad,
        bottom: this.introLayout().headerBottomPad
      })

        if (PrefsStore.settings().showRelatedVideos && this.introRelated().length > 0) {
          if (this.introLayout().showIntroBottomDivider) {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.pal.lineSoft)
          }
          Text('相关推荐')
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .width('100%')
            .padding({
              left: this.introLayout().headerInnerPadH,
              right: this.introLayout().headerInnerPadH,
              top: this.introLayout().continuous ? 12 : 16,
              bottom: this.introLayout().continuous ? 4 : 2
            })
        }
      }
      .width('100%')
      }

      if (PrefsStore.settings().showRelatedVideos) {
        LazyForEach(this.relatedSource, (row: RelatedRowEntry) => {
          ListItem() {
            if (row.cols <= 1) {
              VideoCardView({
                item: row.items[0],
                columns: 1,
                compactList: this.isCompactSplit,
                flatContinuous: this.introLayout().relatedRowFlat,
                flatPadH: this.introLayout().relatedRowPadH,
                flatPadV: this.introLayout().relatedRowPadV,
                enableBloom: this.relatedBloomActive && row.rowIndex < 6,
                entered: this.relatedEntered,
                distanceVp: row.rowIndex * 76,
                onOpen: this.cbOpenRelatedVideo,
                onBlockUp: this.cbBlockRelatedUp,
                onNotInterested: this.cbNotInterestedRelated
              })
                .reuseId(this.introLayout().relatedRowFlat ? 'player_rel_flat_1col' : 'player_rel_card_1col')
            } else {
              Row({ space: this.introLayout().continuous ? 12 : 10 }) {
                ForEach(row.items, (item: VideoCardItem, cIdx: number) => {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      compactList: this.panelWinW < 740,
                      flatContinuous: this.introLayout().relatedRowFlat,
                      flatPadH: this.introLayout().multiColItemPadH,
                      flatPadV: this.introLayout().relatedRowPadV,
                      enableBloom: this.relatedBloomActive && (row.rowIndex * row.cols + cIdx) < 8,
                      entered: this.relatedEntered,
                      distanceVp: (row.rowIndex * row.cols + cIdx) * 68,
                      onOpen: this.cbOpenRelatedVideo,
                      onBlockUp: this.cbBlockRelatedUp,
                      onNotInterested: this.cbNotInterestedRelated
                    })
                      .reuseId(this.introLayout().relatedRowFlat ? 'player_rel_flat_grid' : 'player_rel_card_grid')
                  }
                  .layoutWeight(1)
                }, (item: VideoCardItem) => 'rel_' + item.id)
                if (row.items.length < row.cols) {
                  Blank().layoutWeight(row.cols - row.items.length)
                }
              }
              .width('100%')
              .padding(this.introLayout().continuous
                ? {
                    left: this.introLayout().multiColRowPadH,
                    right: this.introLayout().multiColRowPadH,
                    top: this.introLayout().multiColRowPadV,
                    bottom: this.introLayout().multiColRowPadV
                  }
                : 0)
              .alignItems(VerticalAlign.Top)
            }
          }
        }, (row: RelatedRowEntry) => row.key)
      }

      ListItem() {
        Row()
          .width('100%')
          .height(this.bottomInset + 14)
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.introLayout().listOuterPadH,
      right: this.introLayout().listOuterPadH
    })
    .cachedCount(resolvePlayerListCachedCount(3, this.preloadReady))
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (this.shouldBlockScrollForStageDrag(scrollOffset, scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onDidScroll(() => {
      try {
        const y: number = this.scroller.currentOffset().yOffset;
        if (shouldNotifyPlayerIntroScroll(this.lastReportedIntroScrollY, y, this.relatedBloomActive)) {
          this.lastReportedIntroScrollY = y;
          this.onIntroScroll(y);
        }
      } catch (_e) {
      }
    })
    .onScrollStop(() => {
      try {
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastReportedIntroScrollY = y;
        this.onIntroScroll(y);
      } catch (_e) {
      }
    })
  }
}

/** 播放页独立相关推荐 Tab */
@Component
export struct PlayerRelatedTabView {
  @Prop @Watch('syncRelatedSource') relatedDataRev: number = 0;
  @Prop isCompactSplit: boolean = false;
  @Prop relatedEntered: boolean = false;
  @Prop relatedBloomActive: boolean = false;
  @Prop contentTopPad: number = 0;
  @Prop bottomInset: number = 0;
  @Prop preloadReady: boolean = true;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  scroller: Scroller = new Scroller();
  onOpenVideo: (v: VideoCardItem) => void = () => {};
  onBlockUp: (v: VideoCardItem) => void = () => {};
  onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => void = () => {};
  onRelatedScroll: (yOffset: number) => void = () => {};
  shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource) => boolean = () => false;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string =
    PrefsStore.settings().playerInfoBoxStyle;

  private relatedSource: RelatedRowDataSource = new RelatedRowDataSource('rtab_rel_');
  private lastReportedRelatedScrollY: number = 0;
  private cachedRelLayoutStyle: string = '';
  private cachedRelLayoutCompact: boolean = false;
  private cachedRelLayoutVal: PlayerIntroRelatedLayout | null = null;
  private readonly cbOpenVideo: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.onOpenVideo(v);
  };
  private readonly cbBlockUp: (v: VideoCardItem) => void = (v: VideoCardItem): void => {
    this.onBlockUp(v);
  };
  private readonly cbNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => void =
    (v: VideoCardItem, reason: VideoNotInterestedReason): void => {
      this.onNotInterested(v, reason);
    };

  aboutToAppear(): void {
    this.syncRelatedSource();
  }

  private syncRelatedSource(): void {
    this.relatedSource.replace(this.panelData.related, 1);
  }

  private relatedLayout(): PlayerIntroRelatedLayout {
    if (this.cachedRelLayoutVal !== null &&
      this.cachedRelLayoutStyle === this.playerInfoBoxStyle &&
      this.cachedRelLayoutCompact === this.isCompactSplit) {
      return this.cachedRelLayoutVal;
    }
    const next: PlayerIntroRelatedLayout = resolvePlayerIntroRelatedLayout(
      this.playerInfoBoxStyle,
      this.isCompactSplit,
      this.isCompactSplit ? 10 : Tokens.pagePad
    );
    this.cachedRelLayoutStyle = this.playerInfoBoxStyle;
    this.cachedRelLayoutCompact = this.isCompactSplit;
    this.cachedRelLayoutVal = next;
    return next;
  }

  build() {
    List({ space: this.relatedLayout().listSpace, scroller: this.scroller }) {
      LazyForEach(this.relatedSource, (row: RelatedRowEntry) => {
        ListItem() {
          VideoCardView({
            item: row.items[0],
            columns: 1,
            compactList: this.isCompactSplit,
            flatContinuous: this.relatedLayout().relatedRowFlat,
            flatPadH: this.relatedLayout().relatedRowPadH,
            flatPadV: this.relatedLayout().relatedRowPadV,
            enableBloom: this.relatedBloomActive && row.rowIndex < 6,
            entered: this.relatedEntered,
            distanceVp: row.rowIndex * 76,
            onOpen: this.cbOpenVideo,
            onBlockUp: this.cbBlockUp,
            onNotInterested: this.cbNotInterested
          })
            .reuseId(this.relatedLayout().relatedRowFlat ? 'player_rel_flat_single' : 'player_rel_card_single')
        }
      }, (row: RelatedRowEntry) => row.key)
      ListItem() {
        Row()
          .width('100%')
          .height(this.bottomInset + 14)
      }
    }
    .width('100%')
    .height('100%')
    .contentStartOffset(this.contentTopPad)
    .padding({ left: this.relatedLayout().listOuterPadH, right: this.relatedLayout().listOuterPadH })
    .cachedCount(resolvePlayerListCachedCount(6, this.preloadReady))
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
      if (this.shouldBlockScrollForStageDrag(scrollOffset, scrollSource)) {
        return { offsetRemain: 0 };
      }
      return undefined;
    })
    .onDidScroll(() => {
      try {
        const y: number = this.scroller.currentOffset().yOffset;
        if (shouldNotifyPlayerIntroScroll(this.lastReportedRelatedScrollY, y, this.relatedBloomActive)) {
          this.lastReportedRelatedScrollY = y;
          this.onRelatedScroll(y);
        }
      } catch (_e) {
      }
    })
    .onScrollStop(() => {
      try {
        const y: number = this.scroller.currentOffset().yOffset;
        this.lastReportedRelatedScrollY = y;
        this.onRelatedScroll(y);
      } catch (_e) {
      }
    })
  }
}

/** 播放页简介区「全部章节」快捷入口按钮（单行折叠展开态与直接展开态共用，绑定响应式 ThemePalette，避免静态重复 ID） */
@Component
struct PlayerIntroChaptersAllBtn {
  @Prop label: string = '全部章节';
  @Prop compact: boolean = false;
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 2 }) {
      Text(this.label)
        .fontSize(this.compact ? 11 : 11.5)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.accent)
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(this.compact ? 11 : 12)
        .fontColor([this.pal.accent])
    }
    .id('player_intro_chapters_all_btn')
    .accessibilityText('查看全部视频章节')
    .padding(this.compact ? { left: 7, right: 5, top: 2.5, bottom: 2.5 } : 0)
    .borderRadius(this.compact ? Tokens.rPill : 0)
    .backgroundColor(this.compact ? this.pal.accentSoft : Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

/** 播放页简介区「视频章节」单行折叠/展开切换条（绑定响应式 ThemePalette 与全局圆角/接续样式，展开态附带「全部」弹窗入口） */
@Component
struct PlayerIntroChaptersToggleBar {
  @Prop chaptersCount: number = 0;
  @Prop activeChapterIdx: number = -1;
  @Prop activeChapterTitle: string = '';
  @Prop expanded: boolean = false;
  @Prop isCompactSplit: boolean = false;
  onToggle: () => void = () => {};
  onOpenAll: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private secStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  build() {
    Row({ space: this.isCompactSplit ? 6 : 8 }) {
      SymbolGlyph($r('sys.symbol.list_bullet'))
        .fontSize(13)
        .fontColor([this.expanded ? this.pal.accent : this.pal.dim])
        .flexShrink(0)
      Text(formatIntroChaptersSummaryLabel(
        this.chaptersCount,
        this.activeChapterIdx,
        this.activeChapterTitle,
        this.isCompactSplit
      ))
        .fontSize(this.isCompactSplit ? 11.5 : 12)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.expanded ? this.pal.fg : this.pal.dim)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
      if (this.expanded) {
        PlayerIntroChaptersAllBtn({
          label: '全部',
          compact: true,
          onTap: () => {
            this.onOpenAll();
          }
        })
      }
      Row({ space: 2 }) {
        Text(this.expanded ? '收起' : '展开')
          .fontSize(11)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.expanded ? this.pal.accent : this.pal.dim2)
        SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(11)
          .fontColor([this.expanded ? this.pal.accent : this.pal.dim2])
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .id('player_intro_chapters_toggle_bar')
    .accessibilityText(formatIntroChaptersToggleA11y(
      this.chaptersCount,
      this.activeChapterIdx,
      this.activeChapterTitle,
      this.expanded
    ))
    .width('100%')
    .padding(this.secStyle().continuous
      ? { left: 0, right: 0, top: 6, bottom: this.expanded ? 2 : 8 }
      : {
          left: this.isCompactSplit ? 10 : 11,
          right: this.isCompactSplit ? 8 : 10,
          top: 7,
          bottom: 7
        })
    .borderRadius(this.secStyle().continuous ? 0 : 10)
    .backgroundColor(this.secStyle().continuous ? Color.Transparent : this.pal.surface2)
    .border(this.secStyle().continuous
      ? (this.expanded
        ? { width: 0, color: Color.Transparent }
        : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
      : { width: 0.5, color: this.pal.lineSoft })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.onToggle();
    })
  }
}

/** 播放页简介区「合集·系列与视频标签」单行折叠/展开切换条（绑定响应式 ThemePalette 与全局圆角/接续样式） */
@Component
struct PlayerIntroChipsToggleBar {
  @Prop collectionsCount: number = 0;
  @Prop tagsCount: number = 0;
  @Prop expanded: boolean = false;
  @Prop isCompactSplit: boolean = false;
  onToggle: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private secStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  build() {
    Row({ space: this.isCompactSplit ? 6 : 8 }) {
      SymbolGlyph(this.collectionsCount > 0 ? $r('sys.symbol.rectangle_stack') : $r('sys.symbol.bookmark'))
        .fontSize(13)
        .fontColor([this.expanded ? this.pal.accent : this.pal.dim])
        .flexShrink(0)
      Text(formatIntroChipsSummaryLabel(this.collectionsCount, this.tagsCount, this.isCompactSplit))
        .fontSize(this.isCompactSplit ? 11.5 : 12)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.expanded ? this.pal.fg : this.pal.dim)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
      Row({ space: 2 }) {
        Text(this.expanded ? '收起' : '展开')
          .fontSize(11)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.expanded ? this.pal.accent : this.pal.dim2)
        SymbolGlyph(this.expanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
          .fontSize(11)
          .fontColor([this.expanded ? this.pal.accent : this.pal.dim2])
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .id('player_intro_chips_toggle_bar')
    .accessibilityText(formatIntroChipsToggleA11y(this.collectionsCount, this.tagsCount, this.expanded))
    .width('100%')
    .padding(this.secStyle().continuous
      ? { left: 0, right: 0, top: 6, bottom: this.expanded ? 2 : 8 }
      : {
          left: this.isCompactSplit ? 10 : 11,
          right: this.isCompactSplit ? 8 : 10,
          top: 7,
          bottom: 7
        })
    .borderRadius(this.secStyle().continuous ? 0 : 10)
    .backgroundColor(this.secStyle().continuous ? Color.Transparent : this.pal.surface2)
    .border(this.secStyle().continuous
      ? (this.expanded
        ? { width: 0, color: Color.Transparent }
        : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
      : { width: 0.5, color: this.pal.lineSoft })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.onToggle();
    })
  }
}

/** 播放页简介区「合集·系列」总入口胶囊组件（单行滑动与多行换行共用，绑定响应式 ThemePalette，避免静态重复 ID 告警） */
@Component
struct PlayerIntroCollectionsAllPill {
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private secStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  build() {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.rectangle_stack'))
        .fontSize(11.5)
        .fontColor([this.pal.accent])
      Text('合集·系列')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.accent)
        .maxLines(1)
    }
    .id('player_up_collections_all_btn')
    .padding({ left: 9, right: 9, top: 5.5, bottom: 5.5 })
    .borderRadius(this.secStyle().collectionPillRadius)
    .backgroundColor(this.pal.accentSoft)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

/** 播放页简介区单个「合集·系列」胶囊组件（支持单行滑动与多行换行共用，随响应式 ThemePalette 实时响应） */
@Component
struct PlayerIntroCollectionPill {
  @Prop title: string = '';
  @Prop total: number = 0;
  @Prop isLiveReplay: boolean = false;
  @Prop titleMaxWidth: number = 138;
  @Prop chipId: string = '';
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private secStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  build() {
    Row({ space: 4 }) {
      if (this.isLiveReplay) {
        SymbolGlyph($r('sys.symbol.play_video'))
          .fontSize(11)
          .fontColor([this.pal.accent])
          .flexShrink(0)
      }
      Text(this.title)
        .fontSize(11.5)
        .fontWeight(this.isLiveReplay ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.isLiveReplay ? this.pal.accent : this.pal.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: this.titleMaxWidth })
      if (this.total > 0) {
        Text(String(this.total))
          .fontSize(10)
          .fontColor(this.pal.dim2)
          .flexShrink(0)
      }
    }
    .id(this.chipId)
    .padding({ left: 9, right: 9, top: 5.5, bottom: 5.5 })
    .borderRadius(this.secStyle().collectionPillRadius)
    .backgroundColor(this.isLiveReplay
      ? this.pal.accentSoft
      : (this.secStyle().chipTransparentBg ? Color.Transparent : this.pal.surface2))
    .border({
      width: this.secStyle().chipTransparentBg ? 0.75 : 0.5,
      color: this.isLiveReplay
        ? this.pal.accentTintBorder
        : (this.secStyle().chipTransparentBg ? this.pal.line : this.pal.lineSoft)
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

/** 播放页简介区单个「视频标签」胶囊组件（单行安全截断 + 响应式 ThemePalette 实时响应） */
@Component
struct PlayerIntroVideoTagPill {
  @Prop tag: string = '';
  @Prop maxWidth: number = 240;
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private secStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  build() {
    Text('# ' + this.tag)
      .fontSize(11)
      .fontColor(this.pal.dim2)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .constraintSize({ maxWidth: this.maxWidth })
      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
      .borderRadius(this.secStyle().tagPillRadius)
      .backgroundColor(this.secStyle().chipTransparentBg ? Color.Transparent : this.pal.surface2)
      .border({
        width: this.secStyle().chipTransparentBg ? 0.75 : 0.5,
        color: this.secStyle().chipTransparentBg ? this.pal.line : this.pal.lineSoft
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        Haptics.tap();
        this.onTap();
      })
  }
}
