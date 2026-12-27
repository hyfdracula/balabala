import { AiCardBadge, AiContentLabel } from '../../common/AiContentLabel';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import {
  CoverPubTimeBadge,
  CoverPubTimePlan,
  resolveCoverPubTimePlan,
  SHOW_COVER_PUB_TIME_DEFAULT,
  VideoPubdateCache
} from '../../common/CoverPubTimePolicy';
import {
  CoverViewCountBadge,
  CoverViewCountPlan,
  resolveCoverViewCountPlan,
  SHOW_COVER_VIEW_COUNT_DEFAULT
} from '../../common/CoverViewCountPolicy';
import { isFollowBadgeText } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, ENTER_ANIM_GLOW, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CoverWatchProgressOverlay } from '../../common/WatchProgressBar';
import { StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { WATCH_LATER_REMOVE_MENU_LABEL, canRemoveWatchLaterItem } from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { EMPTY_WATCH_PROGRESS_DISPLAY, WatchProgressDisplay } from '../../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../../core/storage/WatchProgressSync';
import { VideoDetailPreview } from './VideoDetailPreviewHost';
import { VideoNotInterestedReason, applyVideoNotInterested, isPortraitVideoCard, markCoverDecodedReady } from './VideoCardLayoutHelper';

export { VideoNotInterestedReason, applyVideoNotInterested, filterListAfterNotInterested, isPortraitVideoCard, CardRect, HomeLayoutCalc } from './VideoCardLayoutHelper';
export { VideoCoverMoreButton } from './VideoCoverMoreButton';
export { MorphVideoCard } from './MorphVideoCard';

/**
 * 通用自适应视频卡片组件（供搜索页、播放页相关推荐、UP 主空间、历史/收藏/稍后再看列表使用）：
 * - 统一采用轻量 clickEffect（避免与手动 scale 叠加造成双重过缩）；
 * - 支持封面 geometryTransition 一镜到底打开播放器。
 */
@Reusable
@Component({ freezeWhenInactive: true })
export struct VideoCardView {
  @Prop @Watch('onItemChange') item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop columns: number = 2;
  @Prop largeCover: boolean = false;
  @Prop compactList: boolean = false;
  @Prop narrowList: boolean = false;
  @Prop flatContinuous: boolean = false;
  @Prop flatPadH: number = Tokens.pagePad;
  @Prop flatPadV: number = 10;
  @Prop flatHideDivider: boolean = false;
  @Prop entered: boolean = true;
  @Prop distanceVp: number = 0;
  @Prop enableBloom: boolean = false;
  @Prop hideWatchLater: boolean = false;
  @Prop showWatchProgress: boolean = false;
  @Prop allowCoverPubTime: boolean = true;
  @Prop isPlayingHighlight: boolean = false;
  onOpen: (item: VideoCardItem, geoId: string) => void = () => {};
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onRemoveWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink(StorageKeys.SHOW_COVER_VIEW_COUNT) showCoverViewCount: boolean = SHOW_COVER_VIEW_COUNT_DEFAULT;
  @StorageLink(StorageKeys.SHOW_COVER_PUB_TIME) showCoverPubTime: boolean = SHOW_COVER_PUB_TIME_DEFAULT;
  @StorageLink(StorageKeys.VIDEO_PUBDATE_REV) videoPubdateRev: number = 0;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('aiNoticeRev') aiNoticeRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('storyAutoAllVideos') storyAutoAllVideos: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;
  @State private popupArmed: boolean = false;
  @State private failedLocalCoverUrl: string = '';
  @State private failedLocalFaceUrl: string = '';
  @State private latchedCoverSrc: string = '';
  @State private latchedFaceSrc: string = '';
  @State private heroCoverHidden: boolean = false;
  private boundCoverRemote: string = '';
  private boundFaceRemote: string = '';
  private popupArmTimer: number = -1;
  private inReuseTransition: boolean = false;
  private cachedPubTimeId: string = '';
  private cachedPubTimeOn: boolean = false;
  private cachedPubTimePub: number = -1;
  private cachedPubTimeCols: number = -1;
  private cachedPubTimeLarge: boolean = false;
  private cachedPubTimeCompact: boolean = false;
  private cachedPubTimeAllow: boolean = true;
  private cachedPubTimeWinW: number = -1;
  private cachedPubTimePlan: CoverPubTimePlan | null = null;
  private cachedViewId: string = '';
  private cachedViewOn: boolean = false;
  private cachedViewCnt: number = -1;
  private cachedViewCols: number = -1;
  private cachedViewLarge: boolean = false;
  private cachedViewCompact: boolean = false;
  private cachedViewWinW: number = -1;
  private cachedViewPlan: CoverViewCountPlan | null = null;
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchWarmed: boolean = false;
  private lastLongPressAt: number = 0;
  private readonly heroCoverId: string = HeroTransition.allocId('mvc');
  private readonly onHeroSourceVisChange: (hidden: boolean) => void = (hidden: boolean): void => {
    if (this.heroCoverHidden !== hidden) {
      this.heroCoverHidden = hidden;
    }
  };

  private clearPopupArmTimer(): void {
    if (this.popupArmTimer >= 0) {
      clearTimeout(this.popupArmTimer);
      this.popupArmTimer = -1;
    }
  }

  private clearPlanCaches(): void {
    this.cachedPubTimePlan = null;
    this.cachedViewPlan = null;
  }

  aboutToAppear(): void {
    HeroTransition.registerSourceVisibility(this.heroCoverId, this.onHeroSourceVisChange);
    this.syncLatchedMedia(true);
  }

  aboutToReuse(params: Record<string, Object>): void {
    this.inReuseTransition = true;
    const nextItem: VideoCardItem | undefined = params['item'] as VideoCardItem | undefined;
    if (nextItem !== undefined) {
      this.item = nextItem;
    }
    const nextCols: number | undefined = params['columns'] as number | undefined;
    if (nextCols !== undefined) {
      this.columns = nextCols;
    }
    const nextCompact: boolean | undefined = params['compactList'] as boolean | undefined;
    if (nextCompact !== undefined) {
      this.compactList = nextCompact;
    }
    const nextNarrow: boolean | undefined = params['narrowList'] as boolean | undefined;
    if (nextNarrow !== undefined) {
      this.narrowList = nextNarrow;
    }
    const nextFlatContinuous: boolean | undefined = params['flatContinuous'] as boolean | undefined;
    this.flatContinuous = nextFlatContinuous === true;
    const nextFlatPadH: number | undefined = params['flatPadH'] as number | undefined;
    this.flatPadH = (nextFlatPadH !== undefined && Number.isFinite(nextFlatPadH)) ? nextFlatPadH : Tokens.pagePad;
    const nextFlatPadV: number | undefined = params['flatPadV'] as number | undefined;
    this.flatPadV = (nextFlatPadV !== undefined && Number.isFinite(nextFlatPadV)) ? nextFlatPadV : 10;
    const nextFlatHideDivider: boolean | undefined = params['flatHideDivider'] as boolean | undefined;
    this.flatHideDivider = nextFlatHideDivider === true;
    const nextLarge: boolean | undefined = params['largeCover'] as boolean | undefined;
    if (nextLarge !== undefined) {
      this.largeCover = nextLarge;
    }
    const nextEntered: boolean | undefined = params['entered'] as boolean | undefined;
    this.entered = nextEntered !== false;
    const nextEnableBloom: boolean | undefined = params['enableBloom'] as boolean | undefined;
    this.enableBloom = nextEnableBloom === true;
    const nextDistanceVp: number | undefined = params['distanceVp'] as number | undefined;
    this.distanceVp = (nextDistanceVp !== undefined && Number.isFinite(nextDistanceVp)) ? nextDistanceVp : 0;
    const nextHideWl: boolean | undefined = params['hideWatchLater'] as boolean | undefined;
    if (nextHideWl !== undefined) {
      this.hideWatchLater = nextHideWl;
    }
    const nextShowWatchProgress: boolean | undefined = params['showWatchProgress'] as boolean | undefined;
    this.showWatchProgress = nextShowWatchProgress === true;
    const nextAllowCoverPubTime: boolean | undefined = params['allowCoverPubTime'] as boolean | undefined;
    this.allowCoverPubTime = nextAllowCoverPubTime !== false;
    const nextIsPlayingHighlight: boolean | undefined = params['isPlayingHighlight'] as boolean | undefined;
    this.isPlayingHighlight = nextIsPlayingHighlight === true;
    const nextOnOpen: ((item: VideoCardItem, geoId: string) => void) | undefined =
      params['onOpen'] as ((item: VideoCardItem, geoId: string) => void) | undefined;
    if (nextOnOpen !== undefined) {
      this.onOpen = nextOnOpen;
    }
    const nextOnWatchLater: ((item: VideoCardItem) => void) | null | undefined =
      params['onWatchLater'] as ((item: VideoCardItem) => void) | null | undefined;
    if (nextOnWatchLater !== undefined) {
      this.onWatchLater = nextOnWatchLater;
    }
    const nextOnRemoveWatchLater: ((item: VideoCardItem) => void) | null | undefined =
      params['onRemoveWatchLater'] as ((item: VideoCardItem) => void) | null | undefined;
    this.onRemoveWatchLater = nextOnRemoveWatchLater !== undefined ? nextOnRemoveWatchLater : null;
    const nextOnOpenUp: ((item: VideoCardItem) => void) | null | undefined =
      params['onOpenUp'] as ((item: VideoCardItem) => void) | null | undefined;
    if (nextOnOpenUp !== undefined) {
      this.onOpenUp = nextOnOpenUp;
    }
    const nextOnBlockUp: ((item: VideoCardItem) => void) | null | undefined =
      params['onBlockUp'] as ((item: VideoCardItem) => void) | null | undefined;
    if (nextOnBlockUp !== undefined) {
      this.onBlockUp = nextOnBlockUp;
    }
    const nextOnNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null | undefined =
      params['onNotInterested'] as ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null | undefined;
    if (nextOnNotInterested !== undefined) {
      this.onNotInterested = nextOnNotInterested;
    }
    this.clearPopupArmTimer();
    if (this.menuOpen) {
      this.menuOpen = false;
    }
    if (this.dislikeMenuOpen) {
      this.dislikeMenuOpen = false;
    }
    if (this.popupArmed) {
      this.popupArmed = false;
    }
    this.touchWarmed = false;
    this.lastLongPressAt = 0;
    if (this.failedLocalCoverUrl !== '') {
      this.failedLocalCoverUrl = '';
    }
    if (this.failedLocalFaceUrl !== '') {
      this.failedLocalFaceUrl = '';
    }
    this.boundCoverRemote = '';
    this.boundFaceRemote = '';
    if (this.heroCoverHidden) {
      this.heroCoverHidden = false;
    }
    this.clearPlanCaches();
    this.inReuseTransition = false;
    this.syncLatchedMedia(true);
  }

  aboutToRecycle(): void {
    this.clearPopupArmTimer();
    if (this.menuOpen) {
      this.menuOpen = false;
    }
    if (this.dislikeMenuOpen) {
      this.dislikeMenuOpen = false;
    }
    this.touchWarmed = false;
    if (this.heroCoverHidden) {
      this.heroCoverHidden = false;
    }
  }

  aboutToDisappear(): void {
    this.clearPopupArmTimer();
    HeroTransition.unregisterSourceVisibility(this.heroCoverId, this.onHeroSourceVisChange);
    this.heroCoverHidden = false;
  }

  private onItemChange(): void {
    if (this.inReuseTransition) {
      return;
    }
    this.clearPlanCaches();
    this.syncLatchedMedia(false);
  }

  private syncLatchedMedia(initial: boolean): void {
    const remoteCover: string = this.item.cover;
    if (remoteCover !== this.boundCoverRemote || (initial && this.latchedCoverSrc === '')) {
      this.boundCoverRemote = remoteCover;
      const nextCover: string = (remoteCover === '' || this.failedLocalCoverUrl === remoteCover)
        ? remoteCover
        : HomeRcmdCache.resolveCover(remoteCover);
      if (this.latchedCoverSrc !== nextCover) {
        this.latchedCoverSrc = nextCover;
      }
    }
    if (this.largeCover) {
      const remoteFace: string = this.item.ownerFace;
      if (remoteFace !== this.boundFaceRemote || (initial && this.latchedFaceSrc === '')) {
        this.boundFaceRemote = remoteFace;
        const nextFace: string = (remoteFace === '' || this.failedLocalFaceUrl === remoteFace)
          ? remoteFace
          : HomeRcmdCache.resolveCover(remoteFace);
        if (this.latchedFaceSrc !== nextFace) {
          this.latchedFaceSrc = nextFace;
        }
      }
    } else if (this.boundFaceRemote !== '' || this.latchedFaceSrc !== '') {
      this.boundFaceRemote = '';
      this.latchedFaceSrc = '';
    }
  }

  private handleCardTouch(ev: TouchEvent): void {
    if (this.item.isLive || this.item.bvid === '') {
      return;
    }
    if (ev.type === TouchType.Down && ev.touches.length > 0) {
      this.touchDownX = ev.touches[0].displayX;
      this.touchDownY = ev.touches[0].displayY;
      this.touchWarmed = true;
      PlayPreloadCache.warmOnTouch(this.item.bvid, this.item.cid);
    } else if (ev.type === TouchType.Move && this.touchWarmed && ev.touches.length > 0) {
      const dx: number = Math.abs(ev.touches[0].displayX - this.touchDownX);
      const dy: number = Math.abs(ev.touches[0].displayY - this.touchDownY);
      if (dx > 14 || dy > 14) {
        this.touchWarmed = false;
        PlayPreloadCache.cancelTouchPrewarm(this.item.bvid, this.item.cid);
      }
    } else if (ev.type === TouchType.Cancel && this.touchWarmed) {
      this.touchWarmed = false;
      PlayPreloadCache.cancelTouchPrewarm(this.item.bvid, this.item.cid);
    }
  }

  private ownerDisplayName(): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return this.item.ownerName;
    }
    return PrefsStore.formatUpName(this.item.ownerMid, this.item.ownerName);
  }

  private hasAiTag(): boolean {
    if (!this.showAiContentLabel || this.aiNoticeRev < 0) {
      return false;
    }
    return AiContentLabel.hasCardAiTag(this.item);
  }

  private isSuspectedAiCard(): boolean {
    return AiContentLabel.resolveCardAiKind(this.item) === 'ai_suspected';
  }

  private isChargeCard(): boolean {
    if (this.chargeVideoRev < 0) {
      return false;
    }
    return ChargeContentLabel.isCardChargeOnly(this.item);
  }

  private showBadgeChip(): boolean {
    if (this.item.badgeText === '' || this.item.isLive || this.item.badgeText === '竖屏') {
      return false;
    }
    if (ChargeContentLabel.isChargeBadgeText(this.item.badgeText) || isFollowBadgeText(this.item.badgeText)) {
      return false;
    }
    if (this.item.badgeText.startsWith('TOP ')) {
      return true;
    }
    return this.showRcmdReason;
  }

  private isPortraitCard(): boolean {
    return isPortraitVideoCard(this.item);
  }

  private portraitTagText(compact: boolean): string {
    if ((this.storyAutoVertical || this.storyAutoAllVideos) && !compact) {
      return '竖屏·Story';
    }
    return '竖屏';
  }

  private listCoverW(): number {
    if (this.compactList) {
      return 108;
    }
    if (this.narrowList) {
      return 124;
    }
    return this.winWidthVp < 350 ? 118 : 148;
  }

  private listCoverH(): number {
    if (this.compactList) {
      return 68;
    }
    if (this.narrowList) {
      return 78;
    }
    return this.winWidthVp < 350 ? 74 : 92;
  }

  private isCompactListCoverOverlay(): boolean {
    return this.columns === 1 && (this.compactList || this.narrowList || this.winWidthVp < 350);
  }

  private effectivePubdate(): number {
    if (this.item.isLive || !this.allowCoverPubTime) {
      return this.item.pubdate;
    }
    const _pRev: number = this.videoPubdateRev;
    if (_pRev < -1) {
      return this.item.pubdate;
    }
    return VideoPubdateCache.resolve(this.item.pubdate, this.item.aid);
  }

  private coverPubTimePlan(): CoverPubTimePlan {
    const effPub: number = this.effectivePubdate();
    const isCompact: boolean = this.isCompactListCoverOverlay();
    const roundedWinW: number = Math.round(this.winWidthVp);
    if (this.cachedPubTimePlan !== null &&
      this.cachedPubTimeId === this.item.id &&
      this.cachedPubTimeOn === this.showCoverPubTime &&
      this.cachedPubTimePub === effPub &&
      this.cachedPubTimeCols === this.columns &&
      this.cachedPubTimeLarge === this.largeCover &&
      this.cachedPubTimeCompact === isCompact &&
      this.cachedPubTimeAllow === this.allowCoverPubTime &&
      this.cachedPubTimeWinW === roundedWinW) {
      return this.cachedPubTimePlan;
    }
    const coverW: number = this.columns === 1
      ? this.listCoverW()
      : (this.largeCover ? this.winWidthVp : Math.floor(this.winWidthVp / Math.max(1, this.columns)));
    const plan: CoverPubTimePlan = resolveCoverPubTimePlan({
      enabled: this.showCoverPubTime,
      pubdate: effPub,
      isLive: this.item.isLive,
      allowCoverPubTime: this.allowCoverPubTime,
      coverWidthVp: coverW,
      compactGrid: this.columns >= 3,
      isCompactCover: isCompact
    });
    this.cachedPubTimeId = this.item.id;
    this.cachedPubTimeOn = this.showCoverPubTime;
    this.cachedPubTimePub = effPub;
    this.cachedPubTimeCols = this.columns;
    this.cachedPubTimeLarge = this.largeCover;
    this.cachedPubTimeCompact = isCompact;
    this.cachedPubTimeAllow = this.allowCoverPubTime;
    this.cachedPubTimeWinW = roundedWinW;
    this.cachedPubTimePlan = plan;
    return plan;
  }

  private coverViewCountPlan(): CoverViewCountPlan {
    const isCompact: boolean = this.isCompactListCoverOverlay();
    const roundedWinW: number = Math.round(this.winWidthVp);
    if (this.cachedViewPlan !== null &&
      this.cachedViewId === this.item.id &&
      this.cachedViewOn === this.showCoverViewCount &&
      this.cachedViewCnt === this.item.viewCount &&
      this.cachedViewCols === this.columns &&
      this.cachedViewLarge === this.largeCover &&
      this.cachedViewCompact === isCompact &&
      this.cachedViewWinW === roundedWinW) {
      return this.cachedViewPlan;
    }
    const coverW: number = this.columns === 1
      ? this.listCoverW()
      : (this.largeCover ? this.winWidthVp : Math.floor(this.winWidthVp / Math.max(1, this.columns)));
    const plan: CoverViewCountPlan = resolveCoverViewCountPlan({
      enabled: this.showCoverViewCount,
      viewCount: this.item.viewCount,
      isLive: this.item.isLive,
      coverWidthVp: coverW,
      compactGrid: this.columns >= 3,
      isCompactCover: isCompact
    });
    this.cachedViewId = this.item.id;
    this.cachedViewOn = this.showCoverViewCount;
    this.cachedViewCnt = this.item.viewCount;
    this.cachedViewCols = this.columns;
    this.cachedViewLarge = this.largeCover;
    this.cachedViewCompact = isCompact;
    this.cachedViewWinW = roundedWinW;
    this.cachedViewPlan = plan;
    return plan;
  }

  private showCoverDanmaku(): boolean {
    if (this.item.isLive || this.item.danmakuCount <= 0) {
      return false;
    }
    return this.largeCover || this.columns === 2;
  }

  private resolvedCardWatchProgress(): WatchProgressDisplay {
    if (this.item.isLive) {
      return EMPTY_WATCH_PROGRESS_DISPLAY;
    }
    if (this.showWatchProgress) {
      const rev: number = this.watchProgressRev;
      return rev >= -1 ? WatchProgressSync.resolveForCard(this.item, true) : EMPTY_WATCH_PROGRESS_DISPLAY;
    }
    if ((this.item.progressSec >= 1 || this.item.progressSec < 0 || this.item.badgeText === '已看完') && this.item.duration > 0) {
      return WatchProgressSync.resolveForCard(this.item, false);
    }
    return EMPTY_WATCH_PROGRESS_DISPLAY;
  }

  private listMetaText(): string {
    const parts: string[] = [];
    if (this.item.isLive) {
      if (this.item.pubdate > 0) {
        parts.push(Format.relativeTime(this.item.pubdate));
      }
      if (this.item.tname !== '') {
        parts.push(this.item.tname);
      }
      if (this.item.liveStatus === 1 && this.item.viewCount > 0) {
        parts.push(Format.count(this.item.viewCount) + '人气');
      }
    } else {
      if (this.showWatchProgress) {
        const prog: WatchProgressDisplay = this.resolvedCardWatchProgress();
        if (prog.hasProgress && prog.label !== '') {
          parts.push(prog.label);
        }
      }
      const effPub: number = this.effectivePubdate();
      if (effPub > 0 && !this.coverPubTimePlan().hideBottomDuplicate) {
        parts.push(Format.relativeTime(effPub));
      }
      if (this.item.danmakuCount > 0) {
        parts.push(Format.count(this.item.danmakuCount) + '弹幕');
      }
    }
    return parts.join(' · ');
  }

  private geoKey(): string {
    return this.item.bvid !== '' ? ('v_' + this.item.bvid) : ('live_' + this.item.roomId);
  }

  private playerMatchKey(): string {
    const bv: string = this.item.bvid !== '' ? this.item.bvid : (this.item.aid > 0 ? avToBv(this.item.aid) : '');
    return HeroTransition.playerMatchKey(bv, this.item.roomId);
  }

  private captureCoverForPlayer(radiusVp: number): void {
    HeroTransition.captureForPlayer(this.getUIContext(), this.heroCoverId, radiusVp, this.playerMatchKey());
  }

  private resolvedCoverSrc(): string {
    if (this.latchedCoverSrc !== '') {
      return this.latchedCoverSrc;
    }
    const remote: string = this.item.cover;
    if (remote === '' || this.failedLocalCoverUrl === remote) {
      return remote;
    }
    return HomeRcmdCache.resolveCover(remote);
  }

  private handleCoverLoadError(): void {
    const remote: string = this.item.cover;
    if (remote !== '' && this.latchedCoverSrc !== remote) {
      HomeRcmdCache.invalidateCover(remote);
      this.failedLocalCoverUrl = remote;
      this.latchedCoverSrc = remote;
    }
  }

  private resolvedOwnerFaceSrc(): string {
    if (this.latchedFaceSrc !== '') {
      return this.latchedFaceSrc;
    }
    const remote: string = this.item.ownerFace;
    if (remote === '' || this.failedLocalFaceUrl === remote) {
      return remote;
    }
    return HomeRcmdCache.resolveCover(remote);
  }

  private handleFaceLoadError(): void {
    const remote: string = this.item.ownerFace;
    if (remote !== '' && this.latchedFaceSrc !== remote) {
      HomeRcmdCache.invalidateCover(remote);
      this.failedLocalFaceUrl = remote;
      this.latchedFaceSrc = remote;
    }
  }

  private canShowRemoveWatchLater(): boolean {
    return this.onRemoveWatchLater !== null &&
      canRemoveWatchLaterItem(this.item.isLive, this.item.bvid, this.item.aid);
  }

  private triggerRemoveWatchLater(): void {
    if (this.onRemoveWatchLater !== null) {
      this.onRemoveWatchLater(this.item);
    }
  }

  private triggerWatchLater(): void {
    if (this.onWatchLater !== null) {
      this.onWatchLater(this.item);
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再加入稍后再看');
      return;
    }
    void BiliVideoApi.addWatchLater(this.item.bvid).then((ok: boolean) => {
      if (ok) {
        Haptics.success();
        Toast.ok('已加入稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err('加入稍后再看失败');
      }
    });
  }

  private triggerOpenUp(): void {
    if (this.onOpenUp !== null) {
      this.onOpenUp(this.item);
      return;
    }
    if (this.item.ownerMid > 0) {
      const up: UpSpaceRouteParam = {
        mid: this.item.ownerMid,
        name: this.item.ownerName,
        face: this.item.ownerFace
      };
      this.stack.pushPathByName('up_space', up);
    }
  }

  private triggerBlockUp(): void {
    if (this.onBlockUp !== null) {
      this.onBlockUp(this.item);
      return;
    }
    if (this.item.ownerMid > 0) {
      BlockUserCoordinator.requestBlockUser({
        mid: this.item.ownerMid,
        uname: this.item.ownerName,
        reSrc: 14
      });
    }
  }

  private triggerNotInterested(reason: VideoNotInterestedReason): void {
    this.menuOpen = false;
    this.dislikeMenuOpen = false;
    if (this.onNotInterested !== null) {
      this.onNotInterested(this.item, reason);
      return;
    }
    const msg: string = applyVideoNotInterested(this.item, reason);
    Haptics.soft();
    Toast.ok(msg);
  }

  private openDetailPreview(): void {
    this.lastLongPressAt = Date.now();
    this.menuOpen = false;
    this.dislikeMenuOpen = false;
    VideoDetailPreview.open({
      item: this.item,
      hideWatchLater: this.hideWatchLater && this.onRemoveWatchLater === null,
      onPlay: (v: VideoCardItem) => {
        this.onOpen(v, this.geoKey());
      },
      onWatchLater: this.onWatchLater !== null ? (v: VideoCardItem) => {
        if (this.onWatchLater !== null) {
          this.onWatchLater(v);
        }
      } : undefined,
      onOpenUp: this.onOpenUp !== null ? (v: VideoCardItem) => {
        if (this.onOpenUp !== null) {
          this.onOpenUp(v);
        }
      } : undefined,
      onBlockUp: this.onBlockUp !== null ? (v: VideoCardItem) => {
        if (this.onBlockUp !== null) {
          this.onBlockUp(v);
        }
      } : undefined,
      onNotInterested: this.onNotInterested !== null ? (v: VideoCardItem, reason: VideoNotInterestedReason) => {
        if (this.onNotInterested !== null) {
          this.onNotInterested(v, reason);
        }
      } : undefined
    });
  }

  @Builder
  cardBottomMoreBtn(compact: boolean) {
    if (this.popupArmed) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
          .fontSize(compact ? 11.5 : 13.5)
          .maxFontScale(1.15)
          .fontColor([this.pal.dim2])
      }
      .width(compact ? 20 : 24)
      .height(compact ? 20 : 22)
      .borderRadius(Tokens.rSm)
      .flexShrink(0)
      .accessibilityText('更多操作')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .onClick(() => {
        Haptics.tap();
        this.dislikeMenuOpen = false;
        this.menuOpen = true;
      })
      .bindPopup(
        this.menuOpen,
        Mat.popupOpts(
          this.hdsOn,
          () => {
            this.moreMenuBuilder();
          },
          Placement.BottomRight,
          { x: 0, y: 4 },
          (visible: boolean) => {
            this.menuOpen = visible;
            if (!visible) {
              this.dislikeMenuOpen = false;
            }
          },
          16,
          Motion.popupMenuTransition(this.motionMode, true, this.animationSpeed)
        )
      )
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
          .fontSize(compact ? 11.5 : 13.5)
          .maxFontScale(1.15)
          .fontColor([this.pal.dim2])
      }
      .width(compact ? 20 : 24)
      .height(compact ? 20 : 22)
      .borderRadius(Tokens.rSm)
      .flexShrink(0)
      .accessibilityText('更多操作')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .onClick(() => {
        Haptics.tap();
        this.dislikeMenuOpen = false;
        this.popupArmed = true;
        this.clearPopupArmTimer();
        this.popupArmTimer = setTimeout(() => {
          this.popupArmTimer = -1;
          this.menuOpen = true;
        }, 16);
      })
    }
  }

  @Builder
  moreMenuBuilder() {
    Column({ space: 2 }) {
      if (this.dislikeMenuOpen) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(14)
            .fontColor([this.pal.dim])
          Column({ space: 1 }) {
            Text('不感兴趣')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('选择后将隐藏并减少推荐')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 8, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tap();
          this.dislikeMenuOpen = false;
        })

        Divider()
          .strokeWidth(0.5)
          .color(this.pal.lineSoft)
          .margin({ left: 8, right: 8, top: 2, bottom: 2 })

        this.menuActionRow(
          $r('sys.symbol.hand_thumbsdown'),
          this.item.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
          this.pal.fg,
          () => {
            this.triggerNotInterested('content');
          }
        )
        if (!this.item.isLive) {
          this.menuActionRow($r('sys.symbol.checkmark_circle_fill'), '看过了 / 重复推荐', this.pal.fg, () => {
            this.triggerNotInterested('watched');
          })
          if (this.item.tname.trim() !== '' && this.item.tname.trim() !== '竖屏') {
            this.menuActionRow(
              $r('sys.symbol.funnel'),
              '减少「' + this.item.tname.trim() + '」推荐',
              this.pal.fg,
              () => {
                this.triggerNotInterested('zone');
              }
            )
          }
        }
        if (this.item.ownerMid > 0) {
          this.menuActionRow(
            $r('sys.symbol.eye_slash'),
            this.item.isLive ? '不想看该主播' : '不想看该 UP 主',
            this.pal.err,
            () => {
              this.triggerNotInterested('up');
            }
          )
        }
      } else {
        if (this.canShowRemoveWatchLater()) {
          Row() {
            this.menuActionRow($r('sys.symbol.trash'), WATCH_LATER_REMOVE_MENU_LABEL, this.pal.err, () => {
              this.menuOpen = false;
              this.triggerRemoveWatchLater();
            })
          }
          .id('video_card_remove_watch_later')
          .width('100%')
        } else if (!this.hideWatchLater && !this.item.isLive && this.item.bvid !== '') {
          this.menuActionRow($r('sys.symbol.clock'), '加入稍后再看', this.pal.fg, () => {
            this.menuOpen = false;
            this.triggerWatchLater();
          })
        }
        if (!this.item.isLive && this.item.bvid !== '') {
          this.menuActionRow($r('sys.symbol.play_circle_fill'), '竖屏沉浸连刷', this.pal.fg, () => {
            this.menuOpen = false;
            HeroTransition.clearPendingStorySource();
            this.captureCoverForPlayer(this.columns >= 3 ? Tokens.rSm : Tokens.rMd);
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            pushFreshStoryRoute(this.stack, sp);
          })
          this.menuActionRow($r('sys.symbol.headphones'), '用听音乐播放', this.pal.fg, () => {
            this.menuOpen = false;
            AudioPlayerManager.shared().openVideoCardInMusicPlayer(this.item, '视频卡片', 0);
            Toast.ok('已在「听音乐」中播放');
          })
          this.menuActionRow($r('sys.symbol.link'), '复制视频链接', this.pal.fg, () => {
            this.menuOpen = false;
            if (Format.copyText('https://www.bilibili.com/video/' + this.item.bvid)) {
              Haptics.success();
              Toast.ok('已复制视频链接');
            }
          })
        }
        if (this.item.ownerMid > 0) {
          this.menuActionRow($r('sys.symbol.person'), '进入 UP 主空间', this.pal.fg, () => {
            this.menuOpen = false;
            this.triggerOpenUp();
          })
          this.menuActionRow(
            $r('sys.symbol.star_fill'),
            PrefsStore.isWhitelistedUp(this.item.ownerMid) ? '移出白名单' : '加入白名单',
            this.pal.accent,
            () => {
              this.menuOpen = false;
              const added: boolean = PrefsStore.toggleWhitelistUp(this.item.ownerMid, this.item.ownerName);
              Toast.ok(added ? '已加入共享白名单（免受屏蔽词过滤）' : '已移出共享白名单');
            }
          )
        }
        if ((this.canShowRemoveWatchLater() || (!this.item.isLive && this.item.bvid !== '') || this.item.ownerMid > 0) &&
          (this.onNotInterested !== null || this.item.ownerMid > 0)) {
          Divider()
            .strokeWidth(0.5)
            .color(this.pal.lineSoft)
            .margin({ left: 8, right: 8, top: 2, bottom: 2 })
        }
        if (this.onNotInterested !== null) {
          this.menuActionRow($r('sys.symbol.hand_thumbsdown'), '不感兴趣', this.pal.fg, () => {
            this.dislikeMenuOpen = true;
          }, true)
        }
        if (this.item.ownerMid > 0) {
          this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', this.pal.err, () => {
            this.menuOpen = false;
            this.triggerBlockUp();
          })
        }
      }
    }
    .width(196)
    .padding(6)
  }

  @Builder
  menuActionRow(sym: Resource, label: string, ink: string, action: () => void, showChevron: boolean = false) {
    Row({ space: 10 }) {
      SymbolGlyph(sym)
        .fontSize(16)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontColor(ink)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([this.pal.dim2])
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(Tokens.rMd)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  @Builder
  coverBox(radius: number, aspect: number) {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(this.resolvedCoverSrc())
        .id(this.heroCoverId)
        .width('100%')
        .aspectRatio(aspect)
        .objectFit(ImageFit.Cover)
        .autoResize(true)
        .draggable(false)
        .backgroundColor(this.pal.surface2)
        .borderRadius(radius)
        .onComplete((ev) => {
          if (ev === undefined || ev.loadingStatus === 1) {
            markCoverDecodedReady(this.resolvedCoverSrc());
          }
        })
        .onError(() => {
          this.handleCoverLoadError();
        })

      if (this.themeDark && this.darkCoverDim) {
        Row()
          .width('100%')
          .aspectRatio(aspect)
          .borderRadius(radius)
          .backgroundColor('#38000000')
          .hitTestBehavior(HitTestMode.None)
      }

      // 微亮落位专属封面斜向扫光层（供播放页相关推荐、搜索等复用 VideoCardView 同步呈现明显微亮落位动效）
      if (this.shouldUseBloom() && this.itemEnterAnim === ENTER_ANIM_GLOW) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('72%')
            .height('190%')
            .rotate({ z: 1, angle: 18 })
            .translate({ x: this.entered ? '160%' : '-125%' })
            .animation(this.entered
              ? Motion.itemEnterGlowSweepAnim(this.distanceVp, this.motionMode, 12, this.animationSpeed)
              : null)
            .linearGradient({
              angle: 90,
              colors: this.themeDark
                ? [['#00FFFFFF', 0.0], ['#4DFFFFFF', 0.24], ['#CCFFFFFF', 0.48], [this.pal.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                : [['#00FFFFFF', 0.0], [this.pal.accentSoft, 0.22], ['#E6FFFFFF', 0.48], [this.pal.accentTintBorder, 0.72], ['#00FFFFFF', 1.0]]
            })
            .opacity(this.entered ? 0 : 0.96)
            .animation(this.entered
              ? Motion.itemEnterGlowFadeAnim(this.distanceVp, this.motionMode, 12, this.animationSpeed)
              : null)
        }
        .width('100%')
        .aspectRatio(aspect)
        .borderRadius(radius)
        .clip(true)
        .hitTestBehavior(HitTestMode.None)
      }

      Row()
        .width('100%')
        .height(this.columns >= 3 ? 30 : 38)
        .borderRadius({ bottomLeft: radius, bottomRight: radius })
        .linearGradient({
          angle: 180,
          colors: [['#00000000', 0.0], [this.columns >= 3 ? '#AD000000' : '#9E000000', 1.0]]
        })
        .hitTestBehavior(HitTestMode.None)

      Row() {
        if (this.item.isLive) {
          if (this.item.liveStatus === 0 || this.item.badgeText === '未开播') {
            Text(this.item.badgeText !== '' ? this.item.badgeText : '未开播')
              .fontSize(9.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E6FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#99000000')
          } else if (this.item.liveStatus === 2 || this.item.badgeText === '轮播中') {
            Text(this.item.badgeText !== '' ? this.item.badgeText : '轮播中')
              .fontSize(9.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFF4D6')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B37A4B00')
          } else {
            Row({ space: 3 }) {
              Row()
                .width(5)
                .height(5)
                .borderRadius(3)
                .backgroundColor('#FFFFFF')
              Text(this.item.badgeText !== '' ? this.item.badgeText : '直播')
                .fontSize(9.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
          }
          Blank()
        } else {
          Row({ space: this.largeCover ? 10 : (this.isCompactListCoverOverlay() ? 4 : 7) }) {
            if (this.coverViewCountPlan().showOnCover) {
              CoverViewCountBadge({
                text: this.coverViewCountPlan().text,
                iconSize: this.coverViewCountPlan().iconSize,
                fontSize: this.coverViewCountPlan().fontSize,
                maxFontScale: this.coverViewCountPlan().maxFontScale,
                gap: this.coverViewCountPlan().gap
              })
            }
            if (this.showCoverDanmaku()) {
              Row({ space: 2.5 }) {
                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                  .fontSize(11)
                  .maxFontScale(1.15)
                  .fontColor(['#F2FFFFFF'])
                  .flexShrink(0)
                Text(Format.count(this.item.danmakuCount))
                  .fontSize(10.5)
                  .maxFontScale(1.15)
                  .fontColor('#F2FFFFFF')
                  .maxLines(1)
              }
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
            }
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .margin({ right: this.columns >= 3 ? 3 : 4 })
          .alignItems(VerticalAlign.Center)
          .clip(true)
        }
        if (!this.item.isLive && this.item.duration > 0) {
          Text(Format.duration(this.item.duration))
            .fontSize(this.columns >= 3 ? 9 : (this.isCompactListCoverOverlay() ? 9.5 : 10.5))
            .maxFontScale(this.columns >= 3 ? 1.08 : (this.isCompactListCoverOverlay() ? 1.1 : 1.15))
            .fontColor('#FFFFFF')
            .maxLines(1)
            .padding(this.columns >= 3
              ? { left: 3.5, right: 3.5, top: 1, bottom: 1 }
              : { left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 })
            .borderRadius(this.columns >= 3 ? 4 : 5)
            .backgroundColor('#80000000')
            .flexShrink(0)
        }
      }
      .width('100%')
      .padding({
        left: this.columns >= 3 ? 4 : 6,
        right: this.columns >= 3 ? 4 : 6,
        bottom: this.resolvedCardWatchProgress().hasProgress ? 7 : (this.columns >= 3 ? 4 : 5)
      })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.None)

      if (!this.item.isLive && (this.showWatchProgress || this.item.progressSec > 0 || this.item.progressSec < 0 || this.item.badgeText === '已看完')) {
        CoverWatchProgressOverlay({
          bvid: this.item.bvid,
          cid: this.item.cid,
          durationSec: this.item.duration,
          epId: this.item.epId ?? 0,
          embeddedProgressSec: this.item.progressSec,
          embeddedCompleted: this.item.badgeText === '已看完' || this.item.progressSec < 0,
          useStoreLookup: this.showWatchProgress,
          barHeight: 3.5,
          bottomRadius: radius
        })
      }

      if (this.isPlayingHighlight || this.isChargeCard() || (this.showBadgeChip() && this.columns < 3) || this.coverPubTimePlan().showOnCover) {
        Row({ space: 4 }) {
          Row({ space: 4 }) {
            if (this.isPlayingHighlight) {
              Row({ space: 2.5 }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(this.columns >= 3 || this.compactList ? 8.5 : 9)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.accentInk])
                  .flexShrink(0)
                Text('正在播放')
                  .fontSize(this.columns >= 3 || this.compactList ? 9 : 9.5)
                  .maxFontScale(1.12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.accentInk)
                  .maxLines(1)
              }
              .id('video_card_playing_badge')
              .padding(this.columns >= 3 || this.compactList
                ? { left: 4.5, right: 5, top: 1.5, bottom: 1.5 }
                : { left: 5.5, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
              .backgroundColor(this.pal.accent)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
            }
            if (this.isChargeCard()) {
              ChargeCoverBadge({
                compact: this.columns >= 3 || this.compactList || this.narrowList ||
                  (this.columns === 1 && (this.showBadgeChip() || this.isPlayingHighlight))
              })
            }
            if (this.showBadgeChip() && this.columns < 3 &&
              !(this.isChargeCard() && (this.compactList || this.narrowList)) &&
              !(this.isPlayingHighlight && (this.compactList || this.narrowList))) {
              Text(this.item.badgeText)
                .fontSize(9.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor('#CCFB7299')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ minWidth: 0 })
                .flexShrink(1)
            }
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(VerticalAlign.Center)
          .clip(true)

          if (this.coverPubTimePlan().showOnCover) {
            CoverPubTimeBadge({
              text: this.coverPubTimePlan().text,
              compact: this.coverPubTimePlan().compact
            })
          }
        }
        .width('100%')
        .padding({
          left: (this.columns >= 3 || this.compactList) ? 4 : 6,
          right: (this.columns >= 3 || this.compactList) ? 4 : 6,
          top: (this.columns >= 3 || this.compactList) ? 4 : 6
        })
        .alignItems(VerticalAlign.Center)
        .position({ x: 0, y: 0 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .opacity(this.heroCoverHidden ? 0 : 1)
  }

  private enterStartScale(): number {
    return Motion.itemEnterStartScale(this.itemEnterAnim);
  }

  private enterStartLift(): number {
    return Motion.itemEnterStartLift(this.itemEnterAnim);
  }

  private shouldUseBloom(): boolean {
    return this.enableBloom && Motion.isItemEnterAnimEnabled(this.itemEnterAnim);
  }

  private singleColCardBorder(): BorderOptions {
    if (this.flatContinuous) {
      if (this.isPlayingHighlight) {
        return {
          width: { left: 3, bottom: this.flatHideDivider ? 0 : 0.5 },
          color: { left: this.pal.accent, bottom: this.pal.lineSoft }
        };
      }
      return this.flatHideDivider
        ? { width: 0, color: Color.Transparent }
        : { width: { bottom: 0.5 }, color: this.pal.lineSoft };
    }
    if (this.isPlayingHighlight) {
      return { width: 1.2, color: this.pal.accentTintBorder };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  private highlightableCardBg(): ResourceColor {
    if (this.isPlayingHighlight) {
      return this.pal.accentTintCard;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private highlightableCardBorder(): BorderOptions {
    if (this.isPlayingHighlight) {
      return { width: 1.2, color: this.pal.accentTintBorder };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  build() {
    // 外层独立容器专门承载条目入场 opacity/scale/translate 动画，与内层卡片的 clickEffect 触控回弹缩放彻底隔离：
    // 防止鸿蒙 ArkUI 同一 RenderNode 上延迟 springMotion scale 与 clickEffect 互抢缩放通道，
    // 导致用户在入场延迟窗口内轻触/滑动卡片时 scale 永久锁死在 0.72 而 opacity 已完成至 1.0。
    Stack() {
      if (this.largeCover) {
        Column() {
        this.coverBox(Tokens.rMd, 1.77)

        Row({ space: 10 }) {
          if (this.item.ownerFace !== '') {
            Image(this.resolvedOwnerFaceSrc())
              .width(34)
              .height(34)
              .borderRadius(17)
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .draggable(false)
              .backgroundColor(this.pal.surface2)
              .onError(() => {
                this.handleFaceLoadError();
              })
          }
          Column({ space: 4 }) {
            Text(this.item.title)
              .fontSize(Tokens.fsSub)
              .fontWeight(this.isPlayingHighlight ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.isPlayingHighlight ? this.pal.accent : this.pal.fg)
              .maxLines(2)
              .lineHeight(20)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Row({ space: 6 }) {
              if (this.hasAiTag()) {
                AiCardBadge({
                  label: AiContentLabel.cardAiText(this.item, false),
                  suspected: this.isSuspectedAiCard(),
                  compact: false
                })
              }
              if (this.isPortraitCard()) {
                Text(this.portraitTagText(false))
                  .fontSize(10)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(4)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
              }
              Text(
                this.ownerDisplayName()
                  + (this.item.viewCount > 0 ? (' · ' + Format.count(this.item.viewCount) + '播放') : '')
                  + (!this.item.isLive && this.item.danmakuCount > 0 ? (' · ' + Format.count(this.item.danmakuCount) + '弹幕') : '')
                  + (!this.item.isLive && this.effectivePubdate() > 0 && !this.coverPubTimePlan().hideBottomDuplicate
                    ? (' · ' + Format.relativeTime(this.effectivePubdate()))
                    : '')
              )
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              this.cardBottomMoreBtn(false)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 12, right: 6, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .borderRadius(Tokens.rLg)
      .backgroundColor(this.highlightableCardBg())
      .border(this.highlightableCardBorder())
      .shadow(Mat.feedCardShadow(this.hdsOn, this.pal))
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            Haptics.long();
            this.openDetailPreview();
          })
      )
      .onTouch((ev: TouchEvent) => {
        this.handleCardTouch(ev);
      })
      .onClick(() => {
        if ((Date.now() - this.lastLongPressAt) < 420) {
          return;
        }
        this.touchWarmed = false;
        if (!this.item.isLive && this.item.bvid !== '') {
          PlayPreloadCache.warmVideo(this.item.bvid, this.item.cid);
        }
        Haptics.tap();
        this.captureCoverForPlayer(Tokens.rMd);
        this.onOpen(this.item, this.geoKey());
      })
    } else if (this.columns === 1) {
      Row({ space: this.compactList ? 8 : (this.narrowList ? 10 : 12) }) {
        Column() {
          this.coverBox(this.flatContinuous ? 6 : Tokens.rMd, 1.6)
        }
        .width(this.listCoverW())
        .flexShrink(0)

        Column({ space: this.compactList ? 4 : 5 }) {
          Text(this.item.title)
            .fontSize(this.compactList ? 13 : (this.narrowList ? 13.5 : Tokens.fsBody))
            .fontWeight(this.isPlayingHighlight ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.isPlayingHighlight ? this.pal.accent : this.pal.fg)
            .maxLines(2)
            .lineHeight(this.compactList ? 17.5 : (this.narrowList ? 18.5 : 19.5))
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Column({ space: this.compactList ? 2 : 3 }) {
            Text(this.ownerDisplayName())
              .fontSize(this.compactList ? 11 : (this.narrowList ? 11.5 : Tokens.fsCaption))
              .fontColor(this.pal.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Row({ space: 5 }) {
              if (this.item.isLive && this.item.liveStatus !== undefined) {
                if (this.item.liveStatus === 1) {
                  Row({ space: 3 }) {
                    Row()
                      .width(5)
                      .height(5)
                      .borderRadius(2.5)
                      .backgroundColor(this.pal.accent)
                    Text('直播中')
                      .fontSize(9.5)
                      .maxFontScale(1.15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .padding({ left: 5, right: 6, top: 1.5, bottom: 1.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                } else {
                  Text(this.item.liveStatus === 2 ? '轮播中' : '未开播')
                    .fontSize(9.5)
                    .maxFontScale(1.15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.item.liveStatus === 2 ? this.pal.warn : this.pal.dim2)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.surface2)
                    .flexShrink(0)
                }
              }
              if (this.hasAiTag()) {
                AiCardBadge({
                  label: AiContentLabel.cardAiText(this.item, this.compactList),
                  suspected: this.isSuspectedAiCard(),
                  compact: this.compactList
                })
              }
              if (this.isPortraitCard()) {
                Text(this.portraitTagText(this.compactList || this.narrowList))
                  .fontSize(9.5)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(4)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
              }
              if (this.listMetaText() !== '') {
                Text(this.listMetaText())
                  .fontSize(this.compactList || this.narrowList ? 10.5 : 11)
                  .fontColor(this.pal.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ minWidth: 0 })
                  .layoutWeight(1)
              } else {
                Blank()
              }
              this.cardBottomMoreBtn(this.compactList)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0, minHeight: this.listCoverH() })
        .justifyContent(FlexAlign.SpaceBetween)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding(this.flatContinuous
        ? { left: this.flatPadH, right: this.flatPadH, top: this.flatPadV, bottom: this.flatPadV }
        : (this.compactList ? 8 : (this.narrowList ? 9 : 10)))
      .borderRadius(this.flatContinuous ? 0 : Tokens.rCard)
      .backgroundColor(this.isPlayingHighlight
        ? this.pal.accentTintCard
        : (this.flatContinuous
          ? (!this.themeDark ? this.pal.surface : Color.Transparent)
          : Mat.cardBg(this.hdsOn, this.pal)))
      .border(this.singleColCardBorder())
      .shadow(this.flatContinuous ? undefined : Mat.feedCardShadow(this.hdsOn, this.pal))
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.flatContinuous ? 0.985 : 0.96 })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            Haptics.long();
            this.openDetailPreview();
          })
      )
      .onTouch((ev: TouchEvent) => {
        this.handleCardTouch(ev);
      })
      .onClick(() => {
        if ((Date.now() - this.lastLongPressAt) < 420) {
          return;
        }
        this.touchWarmed = false;
        if (!this.item.isLive && this.item.bvid !== '') {
          PlayPreloadCache.warmVideo(this.item.bvid, this.item.cid);
        }
        Haptics.tap();
        this.captureCoverForPlayer(this.flatContinuous ? 6 : Tokens.rMd);
        this.onOpen(this.item, this.geoKey());
      })
    } else {
      Column() {
        this.coverBox(this.columns >= 3 ? Tokens.rSm : Tokens.rMd, this.columns >= 3 ? 1.55 : 1.72)

        Column({ space: this.columns >= 3 ? 4 : 5 }) {
          Text(this.item.title)
            .fontSize(this.columns >= 3 ? 12 : 13.5)
            .fontWeight(this.isPlayingHighlight ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.isPlayingHighlight ? this.pal.accent : this.pal.fg)
            .maxLines(2)
            .lineHeight(this.columns >= 3 ? 16.5 : 18.5)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .constraintSize({
              minHeight: Math.ceil((this.columns >= 3 ? 33 : 37) * Math.max(1.0, Math.min(1.75, this.effectiveFontScale)))
            })

          Row({ space: 4 }) {
            if (this.hasAiTag()) {
              AiCardBadge({
                label: AiContentLabel.cardAiText(this.item, this.columns >= 3),
                suspected: this.isSuspectedAiCard(),
                compact: this.columns >= 3
              })
            }
            if (this.isPortraitCard()) {
              Text(this.portraitTagText(true))
                .fontSize(this.columns >= 3 ? 9 : 10)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({
                  left: this.columns >= 3 ? 4 : 5,
                  right: this.columns >= 3 ? 4 : 5,
                  top: 1,
                  bottom: 1
                })
                .borderRadius(4)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
            }
            Text(this.ownerDisplayName())
              .fontSize(this.columns >= 3 ? 10.5 : 11.5)
              .fontColor(this.pal.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            this.cardBottomMoreBtn(this.columns >= 3)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({
          left: this.columns >= 3 ? 6 : 9,
          right: this.columns >= 3 ? 2 : 4,
          top: this.columns >= 3 ? 6 : 8,
          bottom: this.columns >= 3 ? 6 : 7
        })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .borderRadius(this.columns >= 3 ? Tokens.rMd : Tokens.rCard)
      .backgroundColor(this.highlightableCardBg())
      .border(this.highlightableCardBorder())
      .shadow(Mat.feedCardShadow(this.hdsOn, this.pal))
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            Haptics.long();
            this.openDetailPreview();
          })
      )
      .onTouch((ev: TouchEvent) => {
        this.handleCardTouch(ev);
      })
      .onClick(() => {
        if ((Date.now() - this.lastLongPressAt) < 420) {
          return;
        }
        this.touchWarmed = false;
        if (!this.item.isLive && this.item.bvid !== '') {
          PlayPreloadCache.warmVideo(this.item.bvid, this.item.cid);
        }
        Haptics.tap();
        this.captureCoverForPlayer(this.columns >= 3 ? Tokens.rSm : Tokens.rMd);
        this.onOpen(this.item, this.geoKey());
      })
    }
    }
    .width('100%')
    .animation(null)
    .opacity(this.shouldUseBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.shouldUseBloom() && this.entered
      ? Motion.itemEnterOpacityAnim(this.distanceVp, this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
      : null)
    .scale({
      x: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1,
      y: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1
    })
    .translate({ y: this.shouldUseBloom() && !this.entered ? this.enterStartLift() : 0 })
    .animation(this.shouldUseBloom() && this.entered
      ? Motion.itemEnterTransformAnim(this.distanceVp, this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
      : null)
  }
}
