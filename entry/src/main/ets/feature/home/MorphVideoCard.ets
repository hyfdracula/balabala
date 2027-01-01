import { resolvePagePad } from '../../common/Adaptive';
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
import { FollowedUpLabel, TopLeftBadgePlan } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { shouldUseLightweightFeedCardShadow } from '../../common/FreeWindowPolicy';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { LaunchCoverChoreoCoordinator } from '../../common/LaunchCoverChoreoCoordinator';
import {
  resolveAppendEnterDistVp,
  resolveKeepOldMorphDelayRank,
  shouldKeepMorphVisualOverride,
  shouldRunMorphPositionAnim
} from '../../common/HomeRefreshPolicy';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, ENTER_ANIM_GLOW, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import { shouldSyncLoadFeedCardCover } from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { TouchPrewarmGuard } from '../../common/TouchPrewarmGuard';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  HomeFeedCardBoxLayout,
  resolveHomeFeedCardBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { VideoDetailPreview } from './VideoDetailPreviewHost';
import {
  HOME_COVER_ASPECT_DEFAULT,
  resolveHomeListCoverTopOffset,
  resolveHomeListCoverWidth
} from './HomeCoverAspectPolicy';
import { VideoNotInterestedReason, applyVideoNotInterested, isPortraitVideoCard, COVER_MEMORY_READY, markCoverDecodedReady, CardRect, HomeLayoutCalc } from './VideoCardLayoutHelper';

/**
 * 主页专用单树一镜到底变形视频卡：
 * - 外壳、封面、头像、标题与作者行全程保持同一棵 ArkUI 组件树，绝不在切列时卸载重建；
 * - 通过 @Consume 实时响应主页布局模式（list / grid2 / grid3 / large），
 *   每张卡片以统一物理弹簧（灵动档带空间错峰波浪、经典档同步丝滑）优雅飞行并形变至目标位置。
 */
@Reusable
@Component({ freezeWhenInactive: true })
export struct MorphVideoCard {
  @Prop @Watch('onItemChange') item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop hideWatchLater: boolean = false;
  @Prop enableFollowBadge: boolean = false;
  lookupIndex: (id: string) => number = () => 0;
  lookupDistanceVp: (id: string, fallback: number) => number = (_id: string, fb: number) => fb;
  lookupAppendOrder: (id: string) => number = () => -1;
  onReportArea: (id: string, index: number, area: Area) => void = () => {};
  onOpen: (item: VideoCardItem, geoId: string) => void = () => {};
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockKeyword?: () => void;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @Consume('homeLayoutMode') layoutMode: string;
  @Consume('homeFeedWidth') feedWidthVp: number;
  @Consume('homeWinWidth') feedWinWidthVp: number;
  @Consume('homeMorphActive') morphActive: boolean;
  @Consume('homeMorphArmed') @Watch('onMorphArmedChange') morphArmed: boolean;
  @Consume('homeMorphUniform') morphUniform: boolean;
  @Consume('homeMorphAnchor') morphAnchorIdx: number;
  @Consume('homeListEntered') listEntered: boolean;
  @Consume('homeBloomSession') bloomSession: number;
  @Consume('homeBloomActive') bloomActive: boolean;
  @Consume('homeIndexMapRev') indexMapRev: number;
  @Consume('homeDividerAfterIdx') dividerAfterIdx: number;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.HOME_COVER_ASPECT_RATIO) homeCoverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink(StorageKeys.SHOW_COVER_VIEW_COUNT) showCoverViewCount: boolean = SHOW_COVER_VIEW_COUNT_DEFAULT;
  @StorageLink(StorageKeys.SHOW_COVER_PUB_TIME) showCoverPubTime: boolean = SHOW_COVER_PUB_TIME_DEFAULT;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('aiNoticeRev') aiNoticeRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.VIDEO_PUBDATE_REV) videoPubdateRev: number = 0;
  @StorageLink(StorageKeys.GUEST_RCMD_MODE) guestRcmdMode: boolean = false;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('storyAutoAllVideos') storyAutoAllVideos: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink(StorageKeys.FREE_WINDOW_MODE) freeWindowMode: boolean = false;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;
  @State private popupArmed: boolean = false;
  @State private failedLocalCoverUrl: string = '';
  @State private failedLocalFaceUrl: string = '';
  @State private latchedCoverSrc: string = '';
  @State private latchedFaceSrc: string = '';
  @State private coverVisible: boolean = true;
  @State private appendRevealed: boolean = true;
  @State private appendOrder: number = -1;
  @State private reuseMorphSuppressed: boolean = false;
  @State private heroCoverHidden: boolean = false;
  @State private choreoCoverHidden: boolean = false;
  private boundChoreoItemId: string = '';
  private boundCoverRemote: string = '';
  private boundFaceRemote: string = '';
  private coverNeedsFade: boolean = false;
  private coverRevealTimer: number = -1;
  private coverFallbackTimer: number = -1;
  private appendRevealTimer: number = -1;
  private appendClearTimer: number = -1;
  private reuseMorphClearTimer: number = -1;
  private popupArmTimer: number = -1;
  private inReuseTransition: boolean = false;
  private cachedRectIdx: number = -1;
  private cachedRectLayout: string = '';
  private cachedRectFeedW: number = -1;
  private cachedRectWinW: number = -1;
  private cachedRectFs: number = -1;
  private cachedRectDivider: number = -1;
  private cachedRectBoxStyle: string = '';
  private cachedRectCoverAspect: string = '';
  private cachedRect: CardRect | null = null;
  private cachedBoxStyle: string = '';
  private cachedBoxLayout: string = '';
  private cachedBoxWinW: number = -1;
  private cachedBox: HomeFeedCardBoxLayout | null = null;
  private cachedTopLeftKey: string = '';
  private cachedTopLeft: TopLeftBadgePlan | null = null;
  private cachedPubTimeKey: string = '';
  private cachedPubTime: CoverPubTimePlan | null = null;
  private cachedViewCountKey: string = '';
  private cachedViewCount: CoverViewCountPlan | null = null;
  private readonly touchPrewarm: TouchPrewarmGuard = new TouchPrewarmGuard();
  private lastLongPressAt: number = 0;
  private readonly heroCoverId: string = HeroTransition.allocId('mvc');
  private readonly onHeroSourceVisChange: (hidden: boolean) => void = (hidden: boolean): void => {
    if (this.heroCoverHidden !== hidden) {
      this.heroCoverHidden = hidden;
    }
  };
  private readonly onChoreoCoverVisChange: (hidden: boolean) => void = (hidden: boolean): void => {
    if (this.choreoCoverHidden !== hidden) {
      this.choreoCoverHidden = hidden;
    }
  };

  private bindChoreoVisIfNeeded(): void {
    if (this.boundChoreoItemId !== '' && this.boundChoreoItemId !== this.item.id) {
      LaunchCoverChoreoCoordinator.unregisterCoverVisListener(this.boundChoreoItemId, this.onChoreoCoverVisChange);
      this.boundChoreoItemId = '';
      if (this.choreoCoverHidden) {
        this.choreoCoverHidden = false;
      }
    }
    if (!LaunchCoverChoreoCoordinator.hasHiddenTargets()) {
      if (this.choreoCoverHidden) {
        this.choreoCoverHidden = false;
      }
      return;
    }
    if (LaunchCoverChoreoCoordinator.registerCoverVisListener(this.item.id, this.onChoreoCoverVisChange)) {
      this.boundChoreoItemId = this.item.id;
      this.choreoCoverHidden = true;
    } else if (this.choreoCoverHidden) {
      this.choreoCoverHidden = false;
    }
  }

  private clearPlanCaches(): void {
    this.cachedRect = null;
    this.cachedBox = null;
    this.cachedTopLeftKey = '';
    this.cachedTopLeft = null;
    this.cachedPubTimeKey = '';
    this.cachedPubTime = null;
    this.cachedViewCountKey = '';
    this.cachedViewCount = null;
  }

  private onMorphArmedChange(): void {
    if (!this.morphArmed) {
      if (this.reuseMorphClearTimer >= 0) {
        clearTimeout(this.reuseMorphClearTimer);
        this.reuseMorphClearTimer = -1;
      }
      if (this.reuseMorphSuppressed) {
        this.reuseMorphSuppressed = false;
      }
    }
  }

  private armAppendEnterIfNeeded(): void {
    const order: number = this.lookupAppendOrder(this.item.id);
    if (order >= 0 && order < Motion.BLOOM_MAX_ITEMS && !HomeRcmdCache.isUserScrolling() &&
      Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !Motion.isEnterSuppressed()) {
      this.appendOrder = order;
      this.appendRevealed = false;
      this.appendRevealTimer = setTimeout(() => {
        this.appendRevealTimer = -1;
        this.appendRevealed = true;
      }, 24);
      this.appendClearTimer = setTimeout(() => {
        this.appendClearTimer = -1;
        this.appendOrder = -1;
      }, Motion.scaleDuration(950, this.animationSpeed, 520));
    }
  }

  aboutToAppear(): void {
    HeroTransition.registerSourceVisibility(this.heroCoverId, this.onHeroSourceVisChange);
    this.bindChoreoVisIfNeeded();
    this.syncLatchedMedia(true, false);
    this.armAppendEnterIfNeeded();
  }

  aboutToReuse(params: Record<string, Object>): void {
    this.inReuseTransition = true;
    this.onBlockKeyword = params['onBlockKeyword'] as (() => void) | undefined;
    this.onBlockUp = (params['onBlockUp'] as ((item: VideoCardItem) => void) | undefined) ?? null;
    const nextItem: VideoCardItem | undefined = params['item'] as VideoCardItem | undefined;
    if (nextItem !== undefined) {
      this.item = nextItem;
    }
    const nextHideWl: boolean | undefined = params['hideWatchLater'] as boolean | undefined;
    if (nextHideWl !== undefined) {
      this.hideWatchLater = nextHideWl;
    }
    const nextEnableFollow: boolean | undefined = params['enableFollowBadge'] as boolean | undefined;
    if (nextEnableFollow !== undefined) {
      this.enableFollowBadge = nextEnableFollow;
    }
    this.clearAllTimers();
    if (this.menuOpen) {
      this.menuOpen = false;
    }
    if (this.dislikeMenuOpen) {
      this.dislikeMenuOpen = false;
    }
    if (this.popupArmed) {
      this.popupArmed = false;
    }
    this.touchPrewarm.clear();
    this.lastLongPressAt = 0;
    if (this.failedLocalCoverUrl !== '') {
      this.failedLocalCoverUrl = '';
    }
    if (this.failedLocalFaceUrl !== '') {
      this.failedLocalFaceUrl = '';
    }
    this.boundCoverRemote = '';
    this.boundFaceRemote = '';
    if (this.appendOrder !== -1) {
      this.appendOrder = -1;
    }
    if (!this.appendRevealed) {
      this.appendRevealed = true;
    }
    if (this.heroCoverHidden) {
      this.heroCoverHidden = false;
    }
    this.bindChoreoVisIfNeeded();
    this.clearPlanCaches();
    // 仅在切列变形/重排动画期抑制复用节点的首帧位移动画；常规滚动期 morphArmed 本身为 false，
    // 绝不无谓置位 @State reuseMorphSuppressed 并挂 48ms 定时器触发全卡二次重绘。
    // 纵向推挤/删卡补位（morphUniform=true）下复用新卡应全程保持贴位直至本轮 morphArmed 结束（带 960ms 兜底），避免 48ms 后误参与位移动画。
    if (this.morphArmed || this.morphActive) {
      this.reuseMorphSuppressed = true;
      const clearDelayMs: number = this.morphUniform ? 960 : 48;
      this.reuseMorphClearTimer = setTimeout(() => {
        this.reuseMorphClearTimer = -1;
        this.reuseMorphSuppressed = false;
      }, clearDelayMs);
    } else if (this.reuseMorphSuppressed) {
      this.reuseMorphSuppressed = false;
    }
    this.inReuseTransition = false;
    this.syncLatchedMedia(true, true);
    this.armAppendEnterIfNeeded();
  }

  aboutToRecycle(): void {
    this.clearAllTimers();
    if (this.morphArmed || this.morphActive) {
      this.reuseMorphSuppressed = true;
    }
    this.menuOpen = false;
    this.dislikeMenuOpen = false;
    this.touchPrewarm.clear();
    this.heroCoverHidden = false;
    if (this.boundChoreoItemId !== '') {
      LaunchCoverChoreoCoordinator.unregisterCoverVisListener(this.boundChoreoItemId, this.onChoreoCoverVisChange);
      this.boundChoreoItemId = '';
    }
    this.choreoCoverHidden = false;
  }

  aboutToDisappear(): void {
    this.touchPrewarm.clear();
    HeroTransition.unregisterSourceVisibility(this.heroCoverId, this.onHeroSourceVisChange);
    this.heroCoverHidden = false;
    if (this.boundChoreoItemId !== '') {
      LaunchCoverChoreoCoordinator.unregisterCoverVisListener(this.boundChoreoItemId, this.onChoreoCoverVisChange);
      this.boundChoreoItemId = '';
    }
    this.choreoCoverHidden = false;
    this.clearAllTimers();
  }

  private clearAllTimers(): void {
    if (this.appendRevealTimer >= 0) {
      clearTimeout(this.appendRevealTimer);
      this.appendRevealTimer = -1;
    }
    if (this.appendClearTimer >= 0) {
      clearTimeout(this.appendClearTimer);
      this.appendClearTimer = -1;
    }
    if (this.reuseMorphClearTimer >= 0) {
      clearTimeout(this.reuseMorphClearTimer);
      this.reuseMorphClearTimer = -1;
    }
    if (this.popupArmTimer >= 0) {
      clearTimeout(this.popupArmTimer);
      this.popupArmTimer = -1;
    }
    this.clearCoverTimers();
  }

  private clearCoverTimers(): void {
    if (this.coverRevealTimer >= 0) {
      clearTimeout(this.coverRevealTimer);
      this.coverRevealTimer = -1;
    }
    if (this.coverFallbackTimer >= 0) {
      clearTimeout(this.coverFallbackTimer);
      this.coverFallbackTimer = -1;
    }
  }

  private onItemChange(): void {
    if (this.inReuseTransition) {
      return;
    }
    this.clearPlanCaches();
    this.syncLatchedMedia(false, false);
  }

  /**
   * 锁存卡片当前生命周期内的封面与头像解析源：
   * 绝不在后台封面缓存落盘后把已渲染的 https:// 封面中途翻转为 file://，彻底杜绝重载闪烁；
   * 滑动/复用期间或已命中本地与内存解码缓存时首帧满不透明直出，消除滚屏期批量淡入引发的 @State 刷新风暴。
   */
  private syncLatchedMedia(initial: boolean, fromReuse: boolean): void {
    const remoteCover: string = this.item.cover;
    if (remoteCover !== this.boundCoverRemote || (initial && this.latchedCoverSrc === '')) {
      this.clearCoverTimers();
      this.boundCoverRemote = remoteCover;
      const resolved: string = (remoteCover === '' || this.failedLocalCoverUrl === remoteCover)
        ? remoteCover
        : HomeRcmdCache.resolveCover(remoteCover);
      if (this.latchedCoverSrc !== resolved) {
        this.latchedCoverSrc = resolved;
      }
      const readyNow: boolean = fromReuse || HomeRcmdCache.isUserScrolling() ||
        resolved === '' || resolved.startsWith('file://') || COVER_MEMORY_READY.has(resolved);
      this.coverNeedsFade = !readyNow;
      if (this.coverVisible !== readyNow) {
        this.coverVisible = readyNow;
      }
    }
    if (this.layoutMode === 'large' || shouldKeepMorphVisualOverride(this.morphActive, this.morphUniform)) {
      const remoteFace: string = this.item.ownerFace;
      if (remoteFace !== this.boundFaceRemote || (initial && this.latchedFaceSrc === '')) {
        this.boundFaceRemote = remoteFace;
        const resolvedFace: string = (remoteFace === '' || this.failedLocalFaceUrl === remoteFace)
          ? remoteFace
          : HomeRcmdCache.resolveCover(remoteFace);
        if (this.latchedFaceSrc !== resolvedFace) {
          this.latchedFaceSrc = resolvedFace;
        }
      }
    } else if (this.boundFaceRemote !== '' || this.latchedFaceSrc !== '') {
      this.boundFaceRemote = '';
      this.latchedFaceSrc = '';
    }
  }

  private scheduleCoverReveal(): void {
    if (this.coverVisible) {
      return;
    }
    if (this.coverRevealTimer >= 0) {
      return;
    }
    this.coverRevealTimer = setTimeout(() => {
      this.coverRevealTimer = -1;
      this.coverVisible = true;
    }, 0);
  }

  private handleCoverComplete(loadingStatus: number): void {
    const src: string = this.resolvedCoverSrc();
    if (loadingStatus === 1) {
      if (this.coverFallbackTimer >= 0) {
        clearTimeout(this.coverFallbackTimer);
        this.coverFallbackTimer = -1;
      }
      markCoverDecodedReady(src);
      this.scheduleCoverReveal();
    } else if (!this.coverVisible && this.coverFallbackTimer < 0) {
      // 兜底：部分特殊图片格式仅回调 loadingStatus=0 时确保不会长期停留在透明态
      this.coverFallbackTimer = setTimeout(() => {
        this.coverFallbackTimer = -1;
        markCoverDecodedReady(src);
        this.coverVisible = true;
      }, 280);
    }
  }

  private shouldSyncLoadCover(): boolean {
    return shouldSyncLoadFeedCardCover();
  }

  private handleCardTouch(ev: TouchEvent): void {
    if (this.item.isLive || this.item.bvid === '') {
      return;
    }
    this.touchPrewarm.handleVideoTouch(ev, this.item.bvid, this.item.cid);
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

  private topLeftBadgePlan(): TopLeftBadgePlan {
    const fRev: number = this.followUpRev;
    const cRev: number = this.chargeVideoRev;
    if (fRev < -1 || cRev < -1) {
      return {
        showCharge: false,
        chargeCompact: false,
        showFollow: false,
        followCompact: false,
        secondaryBadgeText: ''
      };
    }
    const cw: number = Math.round(this.coverWidthVp());
    const authTag: string = BiliHttp.authIdentityTag();
    const key: string = this.item.id + '|' + String(fRev) + '|' + String(cRev) + '|' + authTag + '|' +
      (this.guestRcmdMode ? '1' : '0') + '|' + (this.showRcmdReason ? '1' : '0') + '|' +
      (this.enableFollowBadge ? '1' : '0') + '|' + this.layoutMode + '|' + String(cw);
    if (this.cachedTopLeft !== null && this.cachedTopLeftKey === key) {
      return this.cachedTopLeft;
    }
    const plan: TopLeftBadgePlan = FollowedUpLabel.resolveTopLeftBadges(this.item, {
      authTag: authTag,
      guestRcmdMode: this.guestRcmdMode,
      showRcmdReason: this.showRcmdReason,
      enableFollowBadge: this.enableFollowBadge,
      isChargeCard: this.isChargeCard(),
      isChargeBadgeText: ChargeContentLabel.isChargeBadgeText(this.item.badgeText),
      compactGrid: this.layoutMode === 'grid3',
      isCompactCover: this.isCompactCoverOverlay(),
      coverWidthVp: cw
    });
    this.cachedTopLeftKey = key;
    this.cachedTopLeft = plan;
    return plan;
  }

  private hasTopLeftOverlay(): boolean {
    const p: TopLeftBadgePlan = this.topLeftBadgePlan();
    return p.showCharge || p.showFollow || p.secondaryBadgeText !== '';
  }

  private showFollowChip(): boolean {
    return this.topLeftBadgePlan().showFollow;
  }

  private followChipCompact(): boolean {
    return this.topLeftBadgePlan().followCompact;
  }

  private chargeChipCompact(): boolean {
    return this.topLeftBadgePlan().chargeCompact;
  }

  private secondaryBadgeText(): string {
    return this.topLeftBadgePlan().secondaryBadgeText;
  }

  private effectivePubdate(): number {
    if (this.item.isLive) {
      return this.item.pubdate;
    }
    const _pRev: number = this.videoPubdateRev;
    if (_pRev < -1) {
      return this.item.pubdate;
    }
    return VideoPubdateCache.resolve(this.item.pubdate, this.item.aid);
  }

  private coverPubTimePlan(): CoverPubTimePlan {
    const pub: number = this.effectivePubdate();
    const cw: number = Math.round(this.coverWidthVp());
    const key: string = this.item.id + '|' + (this.showCoverPubTime ? '1' : '0') + '|' + String(pub) + '|' +
      (this.item.isLive ? '1' : '0') + '|' + this.layoutMode + '|' + String(cw);
    if (this.cachedPubTime !== null && this.cachedPubTimeKey === key) {
      return this.cachedPubTime;
    }
    const plan: CoverPubTimePlan = resolveCoverPubTimePlan({
      enabled: this.showCoverPubTime,
      pubdate: pub,
      isLive: this.item.isLive,
      allowCoverPubTime: true,
      coverWidthVp: cw,
      compactGrid: this.layoutMode === 'grid3',
      isCompactCover: this.isCompactCoverOverlay()
    });
    this.cachedPubTimeKey = key;
    this.cachedPubTime = plan;
    return plan;
  }

  private coverViewCountPlan(): CoverViewCountPlan {
    const cw: number = Math.round(this.coverWidthVp());
    const key: string = this.item.id + '|' + (this.showCoverViewCount ? '1' : '0') + '|' +
      String(this.item.viewCount) + '|' + (this.item.isLive ? '1' : '0') + '|' + this.layoutMode + '|' + String(cw);
    if (this.cachedViewCount !== null && this.cachedViewCountKey === key) {
      return this.cachedViewCount;
    }
    const plan: CoverViewCountPlan = resolveCoverViewCountPlan({
      enabled: this.showCoverViewCount,
      viewCount: this.item.viewCount,
      isLive: this.item.isLive,
      coverWidthVp: cw,
      compactGrid: this.layoutMode === 'grid3',
      isCompactCover: this.isCompactCoverOverlay()
    });
    this.cachedViewCountKey = key;
    this.cachedViewCount = plan;
    return plan;
  }

  private showBottomPubdateText(): boolean {
    return !this.item.isLive && this.effectivePubdate() > 0 && !this.coverPubTimePlan().hideBottomDuplicate;
  }

  private isPortraitCard(): boolean {
    return isPortraitVideoCard(this.item);
  }

  private portraitTagText(): string {
    if ((this.storyAutoVertical || this.storyAutoAllVideos) && (this.layoutMode === 'large' || this.layoutMode === 'list')) {
      return '竖屏·Story';
    }
    return '竖屏';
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
    this.clearCoverTimers();
    this.coverVisible = true;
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

  private currentIndex(): number {
    // 显式读取 indexMapRev 建立响应式依赖，列表增删重排时同步更新卡位
    const _rev: number = this.indexMapRev;
    if (_rev < 0) {
      return 0;
    }
    return this.lookupIndex(this.item.id);
  }

  private homeCardBox(): HomeFeedCardBoxLayout {
    const winW: number = Math.round(this.feedWinWidthVp);
    if (this.cachedBox !== null &&
      this.cachedBoxStyle === this.playerInfoBoxStyle &&
      this.cachedBoxLayout === this.layoutMode &&
      this.cachedBoxWinW === winW) {
      return this.cachedBox;
    }
    const basePad: number = resolvePagePad(this.feedWinWidthVp);
    const listCols: number = this.layoutMode === 'list' ? HomeLayoutCalc.colsFor('list', this.feedWinWidthVp) : 1;
    const box: HomeFeedCardBoxLayout = resolveHomeFeedCardBoxLayout(
      this.playerInfoBoxStyle, this.layoutMode, this.feedWinWidthVp, basePad, listCols
    );
    this.cachedBoxStyle = this.playerInfoBoxStyle;
    this.cachedBoxLayout = this.layoutMode;
    this.cachedBoxWinW = winW;
    this.cachedBox = box;
    return box;
  }

  private cardShellBg(): ResourceColor {
    const box: HomeFeedCardBoxLayout = this.homeCardBox();
    if (shouldKeepMorphVisualOverride(this.morphActive, this.morphUniform)) {
      return this.pal.surface;
    }
    if (!box.showCardChrome) {
      return !this.themeDark ? this.pal.surface : Color.Transparent;
    }
    if (box.continuous) {
      return this.pal.surface;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private cardShellBorder(): BorderOptions {
    const box: HomeFeedCardBoxLayout = this.homeCardBox();
    if (!box.showCardChrome) {
      return { width: { bottom: 0.5 }, color: this.pal.lineSoft };
    }
    if (box.continuous) {
      return (this.themeDark && this.pureBlackDark)
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: 0, color: Color.Transparent };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  private currentRect(): CardRect {
    const idx: number = this.currentIndex();
    const fw: number = Math.round(this.feedWidthVp);
    const ww: number = Math.round(this.feedWinWidthVp);
    const fs: number = Math.round(this.effectiveFontScale * 100);
    if (this.cachedRect !== null &&
      this.cachedRectIdx === idx &&
      this.cachedRectLayout === this.layoutMode &&
      this.cachedRectFeedW === fw &&
      this.cachedRectWinW === ww &&
      this.cachedRectFs === fs &&
      this.cachedRectDivider === this.dividerAfterIdx &&
      this.cachedRectBoxStyle === this.playerInfoBoxStyle &&
      this.cachedRectCoverAspect === this.homeCoverAspectRatio) {
      return this.cachedRect;
    }
    const rect: CardRect = HomeLayoutCalc.rectOf(
      idx,
      this.layoutMode,
      this.feedWidthVp,
      this.feedWinWidthVp,
      this.effectiveFontScale,
      this.dividerAfterIdx,
      this.playerInfoBoxStyle,
      this.homeCoverAspectRatio
    );
    this.cachedRectIdx = idx;
    this.cachedRectLayout = this.layoutMode;
    this.cachedRectFeedW = fw;
    this.cachedRectWinW = ww;
    this.cachedRectFs = fs;
    this.cachedRectDivider = this.dividerAfterIdx;
    this.cachedRectBoxStyle = this.playerInfoBoxStyle;
    this.cachedRectCoverAspect = this.homeCoverAspectRatio;
    this.cachedRect = rect;
    return rect;
  }

  private listCoverW(): number {
    return resolveHomeListCoverWidth(this.currentRect().w);
  }

  private coverWidthVp(): number {
    return this.layoutMode === 'list' ? this.listCoverW() : this.currentRect().w;
  }

  private isCompactCoverOverlay(): boolean {
    return this.layoutMode !== 'large' && this.coverWidthVp() < 156;
  }

  private showCoverDanmaku(): boolean {
    if (this.item.isLive || this.item.danmakuCount <= 0) {
      return false;
    }
    return this.layoutMode === 'grid2' || this.layoutMode === 'large';
  }

  private visibleRank(): number {
    const idx: number = this.currentIndex();
    const diff: number = idx - this.morphAnchorIdx;
    if (diff < 0) {
      return 0;
    }
    return diff > 10 ? 10 : diff;
  }

  private morphAnim(): AnimateParam | null {
    if (!shouldRunMorphPositionAnim(this.morphArmed, this.reuseMorphSuppressed)) {
      return null;
    }
    const rank: number = resolveKeepOldMorphDelayRank(this.morphUniform, this.visibleRank());
    return Motion.layoutMorphAnim(rank, this.motionMode, this.animationSpeed);
  }

  private enableBloom(): boolean {
    if (!this.bloomActive || !Motion.isItemEnterAnimEnabled(this.itemEnterAnim)) {
      return false;
    }
    const idx: number = this.currentIndex();
    return idx < Motion.BLOOM_MAX_ITEMS && this.bloomSession > 0 && !this.morphActive;
  }

  private bloomDistVp(): number {
    return this.currentRect().y;
  }

  private isCardRevealed(): boolean {
    if (!Motion.isItemEnterAnimEnabled(this.itemEnterAnim)) {
      return true;
    }
    if (this.enableBloom() && !this.listEntered) {
      return false;
    }
    return this.appendRevealed;
  }

  private isAnimatingEnter(): boolean {
    if (!Motion.isItemEnterAnimEnabled(this.itemEnterAnim) || !this.isCardRevealed()) {
      return false;
    }
    return (this.enableBloom() && this.listEntered) || (this.appendOrder >= 0 && this.appendRevealed);
  }

  private enterAnimDistVp(): number {
    if (this.appendOrder >= 0) {
      const rect: CardRect = this.currentRect();
      return resolveAppendEnterDistVp(this.appendOrder, rect.cols, rect.h + rect.gapY);
    }
    return this.bloomDistVp();
  }

  private enterStartScale(): number {
    return Motion.itemEnterStartScale(this.itemEnterAnim);
  }

  private enterStartLift(): number {
    return Motion.itemEnterStartLift(this.itemEnterAnim);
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
      hideWatchLater: this.hideWatchLater,
      showFollowBadge: this.enableFollowBadge,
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
      onBlockKeyword: this.onBlockKeyword,
      onBlockUp: this.onBlockUp ?? undefined,
      onNotInterested: this.onNotInterested !== null ? (v: VideoCardItem, reason: VideoNotInterestedReason) => {
        if (this.onNotInterested !== null) {
          this.onNotInterested(v, reason);
        }
      } : undefined
    });
  }

  private showListStatsRow(): boolean {
    return this.layoutMode === 'list' && !this.item.isLive &&
      (this.item.viewCount > 0 || this.item.danmakuCount > 0);
  }

  @Builder
  cardBottomMoreBtn() {
    if (this.popupArmed) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
          .fontSize(this.layoutMode === 'grid3' ? 11.5 : 13.5)
          .maxFontScale(1.15)
          .fontColor([Tokens.dim2])
      }
      .width(this.layoutMode === 'grid3' ? 20 : 24)
      .height(this.layoutMode === 'grid3' ? 20 : 22)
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
          .fontSize(this.layoutMode === 'grid3' ? 11.5 : 13.5)
          .maxFontScale(1.15)
          .fontColor([Tokens.dim2])
      }
      .width(this.layoutMode === 'grid3' ? 20 : 24)
      .height(this.layoutMode === 'grid3' ? 20 : 22)
      .borderRadius(Tokens.rSm)
      .flexShrink(0)
      .accessibilityText('更多操作')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .onClick(() => {
        Haptics.tap();
        this.dislikeMenuOpen = false;
        this.popupArmed = true;
        if (this.popupArmTimer >= 0) {
          clearTimeout(this.popupArmTimer);
        }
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
            .fontColor([Tokens.dim])
          Column({ space: 1 }) {
            Text('不感兴趣')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('选择后将隐藏并减少推荐')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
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
          .color(Tokens.lineSoft)
          .margin({ left: 8, right: 8, top: 2, bottom: 2 })

        this.menuActionRow(
          $r('sys.symbol.hand_thumbsdown'),
          this.item.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
          Tokens.fg,
          () => {
            this.triggerNotInterested('content');
          }
        )
        if (!this.item.isLive) {
          this.menuActionRow($r('sys.symbol.checkmark_circle_fill'), '看过了 / 重复推荐', Tokens.fg, () => {
            this.triggerNotInterested('watched');
          })
          if (this.item.tname.trim() !== '' && this.item.tname.trim() !== '竖屏') {
            this.menuActionRow(
              $r('sys.symbol.funnel'),
              '减少「' + this.item.tname.trim() + '」推荐',
              Tokens.fg,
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
            Tokens.err,
            () => {
              this.triggerNotInterested('up');
            }
          )
        }
      } else {
        if (!this.hideWatchLater && !this.item.isLive && this.item.bvid !== '') {
          this.menuActionRow($r('sys.symbol.clock'), '加入稍后再看', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerWatchLater();
          })
        }
        if (!this.item.isLive && this.item.bvid !== '') {
          this.menuActionRow($r('sys.symbol.play_circle_fill'), '竖屏沉浸连刷', Tokens.fg, () => {
            this.menuOpen = false;
            HeroTransition.clearPendingStorySource();
            this.captureCoverForPlayer(this.homeCardBox().coverTopRadius);
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            pushFreshStoryRoute(this.stack, sp);
          })
          this.menuActionRow($r('sys.symbol.headphones'), '用听音乐播放', Tokens.fg, () => {
            this.menuOpen = false;
            AudioPlayerManager.shared().openVideoCardInMusicPlayer(this.item, '视频卡片', 0);
            Toast.ok('已在「听音乐」中播放');
          })
          this.menuActionRow($r('sys.symbol.link'), '复制视频链接', Tokens.fg, () => {
            this.menuOpen = false;
            if (Format.copyText('https://www.bilibili.com/video/' + this.item.bvid)) {
              Haptics.success();
              Toast.ok('已复制视频链接');
            }
          })
        }
        if (this.item.ownerMid > 0) {
          this.menuActionRow($r('sys.symbol.person'), '进入 UP 主空间', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerOpenUp();
          })
          this.menuActionRow(
            $r('sys.symbol.star_fill'),
            PrefsStore.isWhitelistedUp(this.item.ownerMid) ? '移出白名单' : '加入白名单',
            Tokens.accent,
            () => {
              this.menuOpen = false;
              const added: boolean = PrefsStore.toggleWhitelistUp(this.item.ownerMid, this.item.ownerName);
              Toast.ok(added ? '已加入共享白名单（免受屏蔽词过滤）' : '已移出共享白名单');
            }
          )
        }
        if (((!this.item.isLive && this.item.bvid !== '') || this.item.ownerMid > 0) &&
          (this.onNotInterested !== null || this.item.ownerMid > 0)) {
          Divider()
            .strokeWidth(0.5)
            .color(Tokens.lineSoft)
            .margin({ left: 8, right: 8, top: 2, bottom: 2 })
        }
        if (this.onNotInterested !== null) {
          this.menuActionRow($r('sys.symbol.hand_thumbsdown'), '不感兴趣', Tokens.fg, () => {
            this.dislikeMenuOpen = true;
          }, true)
        }
        if (this.onBlockKeyword !== undefined) {
          Row() {
            this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽关键词', Tokens.fg, () => {
              this.menuOpen = false;
              this.onBlockKeyword?.();
            })
          }
          .id('home_grid_block_keyword')
          .width('100%')
        }
        if (this.item.ownerMid > 0) {
          Row() {
            this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
              this.menuOpen = false;
              this.triggerBlockUp();
            })
          }
          .id('morph_card_block_up')
          .width('100%')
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
          .fontColor([Tokens.dim2])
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

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 中间独立绽放容器专门承载条目入场 opacity/scale/translate 动画，与内层卡片 clickEffect 触控回弹彻底隔离（#678 同款全仓收口）
      Stack({ alignContent: Alignment.TopStart }) {
      // 单树常驻卡片主体（承载视觉样式与点击轻弹）
      Stack({ alignContent: Alignment.TopStart }) {
        // 1. 常驻封面容器（在左侧 148x92 缩略图与顶部全宽封面之间无缝飞移形变）
        Stack({ alignContent: Alignment.BottomStart }) {
          Image(this.resolvedCoverSrc())
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .autoResize(true)
            .draggable(false)
            .syncLoad(this.shouldSyncLoadCover())
            .opacity((this.coverVisible && !this.choreoCoverHidden) ? 1 : 0)
            .animation(this.coverNeedsFade && this.coverVisible ? Motion.fadeOpts(150, this.animationSpeed) : null)
            .onComplete((ev) => {
              this.handleCoverComplete(ev !== undefined ? ev.loadingStatus : 1);
            })
            .onError(() => {
              this.handleCoverLoadError();
            })

          if (this.themeDark && this.darkCoverDim) {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor('#38000000')
              .hitTestBehavior(HitTestMode.None)
          }

          // 底部微暗渐变蒙层（保障白字时长与播放量在明亮封面上清晰可读）
          Row()
            .width('100%')
            .height(this.layoutMode === 'grid3' ? 30 : 36)
            .linearGradient({
              angle: 180,
              colors: [['#00000000', 0.0], [this.layoutMode === 'grid3' ? '#AD000000' : '#9E000000', 1.0]]
            })
            .opacity(this.choreoCoverHidden ? 0 : 1)
            .hitTestBehavior(HitTestMode.None)

          Row() {
            if (this.item.isLive) {
              Row({ space: 3 }) {
                Row()
                  .width(5)
                  .height(5)
                  .borderRadius(3)
                  .backgroundColor('#FFFFFF')
                Text('直播')
                  .fontSize(9.5)
                  .maxFontScale(1.18)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              Blank()
            } else {
              Row() {
                if (this.coverViewCountPlan().showOnCover || this.showCoverDanmaku()) {
                  Row({ space: this.layoutMode === 'large' ? 10 : (this.isCompactCoverOverlay() ? 5 : 7) }) {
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
                      Row({ space: this.isCompactCoverOverlay() ? 2 : 2.5 }) {
                        SymbolGlyph($r('sys.symbol.list_bullet_square'))
                          .fontSize(this.isCompactCoverOverlay() ? 10 : 11)
                          .maxFontScale(1.15)
                          .fontColor(['#F2FFFFFF'])
                          .flexShrink(0)
                        Text(Format.count(this.item.danmakuCount))
                          .fontSize(this.isCompactCoverOverlay() ? 9.5 : 10.5)
                          .maxFontScale(1.15)
                          .fontColor('#F2FFFFFF')
                          .maxLines(1)
                      }
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                    }
                  }
                  .alignItems(VerticalAlign.Center)
                  .constraintSize({ minWidth: 0 })
                  .flexShrink(1)
                }
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .margin({ right: this.layoutMode === 'grid3' ? 3 : 4 })
              .alignItems(VerticalAlign.Center)
              .clip(true)
            }
            if (!this.item.isLive && this.item.duration > 0) {
              Text(Format.duration(this.item.duration))
                .fontSize(this.layoutMode === 'grid3' ? 9 : (this.isCompactCoverOverlay() ? 9.5 : 10.5))
                .maxFontScale(this.layoutMode === 'grid3' ? 1.08 : 1.15)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .padding(this.layoutMode === 'grid3'
                  ? { left: 3.5, right: 3.5, top: 1, bottom: 1 }
                  : {
                    left: this.isCompactCoverOverlay() ? 4 : 5,
                    right: this.isCompactCoverOverlay() ? 4 : 5,
                    top: 1.5,
                    bottom: 1.5
                  })
                .borderRadius(this.layoutMode === 'grid3' ? 4 : 5)
                .backgroundColor('#80000000')
                .flexShrink(0)
            }
          }
          .width('100%')
          .padding({
            left: this.layoutMode === 'grid3' ? 4 : 6,
            right: this.layoutMode === 'grid3' ? 4 : 6,
            bottom: this.layoutMode === 'grid3' ? 4 : 5
          })
          .alignItems(VerticalAlign.Center)
          .opacity(this.choreoCoverHidden ? 0 : 1)
          .hitTestBehavior(HitTestMode.None)

          if (this.hasTopLeftOverlay() || this.coverPubTimePlan().showOnCover) {
            Row({ space: this.layoutMode === 'grid3' ? 3 : 4 }) {
              Row({ space: this.layoutMode === 'grid3' ? 3 : 4 }) {
                if (this.isChargeCard()) {
                  ChargeCoverBadge({
                    compact: this.chargeChipCompact()
                  })
                }
                if (this.showFollowChip()) {
                  Text('已关注')
                    .fontSize(this.followChipCompact() ? 8.5 : 9.5)
                    .maxFontScale(1.15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding(this.followChipCompact()
                      ? { left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 }
                      : { left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(this.followChipCompact() ? 4 : 6)
                    .backgroundColor('#CCFB7299')
                    .maxLines(1)
                    .flexShrink(0)
                }
                if (this.secondaryBadgeText() !== '') {
                  Text(this.secondaryBadgeText())
                    .fontSize(9.5)
                    .maxFontScale(1.18)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)
                    .backgroundColor(this.showFollowChip() ? '#B3181A20' : '#CCFB7299')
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
              left: this.layoutMode === 'grid3' ? 4 : 6,
              right: this.layoutMode === 'grid3' ? 4 : 6,
              top: this.layoutMode === 'grid3' ? 4 : 6
            })
            .alignItems(VerticalAlign.Center)
            .position({ x: 0, y: 0 })
            .opacity(this.choreoCoverHidden ? 0 : 1)
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .id(this.heroCoverId)
        .opacity(this.heroCoverHidden ? 0 : 1)
        .position({
          x: this.layoutMode === 'list' ? this.homeCardBox().listPadH : 0,
          y: this.layoutMode === 'list'
            ? (this.homeCardBox().listPadV + resolveHomeListCoverTopOffset(this.currentRect().infoH, this.currentRect().coverH))
            : 0
        })
        .width(this.layoutMode === 'list' ? this.listCoverW() : this.currentRect().w)
        .height(this.currentRect().coverH)
        .borderRadius({
          topLeft: this.homeCardBox().coverTopRadius,
          topRight: this.homeCardBox().coverTopRadius,
          bottomLeft: this.homeCardBox().coverBottomRadius,
          bottomRight: this.homeCardBox().coverBottomRadius
        })
        .backgroundColor(this.pal.surface2)
        .clip(true)
        .animation(this.morphAnim())

        // 2. 常驻文案与操作区（随布局在封面下方与封面右侧之间优雅滑行贴位）
        Row() {
          // 大封面专属 UP 主圆形头像（非大封面且非四态切列变形期不挂载，彻底消除双列/三列/长条下大量不可见头像的无效下载与解码）
          if (this.item.ownerFace !== '' && (this.layoutMode === 'large' || shouldKeepMorphVisualOverride(this.morphActive, this.morphUniform))) {
            Image(this.resolvedOwnerFaceSrc())
              .width(this.layoutMode === 'large' ? 34 : 0)
              .height(this.layoutMode === 'large' ? 34 : 0)
              .borderRadius(17)
              .margin({ right: this.layoutMode === 'large' ? 10 : 0 })
              .opacity(this.layoutMode === 'large' ? 1 : 0)
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .draggable(false)
              .backgroundColor(Tokens.surface2)
              .animation(this.morphAnim())
              .onError(() => {
                this.handleFaceLoadError();
              })
          }

          Column({ space: this.layoutMode === 'grid3' ? 3 : 4 }) {
            Text(this.item.title)
              .fontSize(this.layoutMode === 'large' ? Tokens.fsSub : (this.layoutMode === 'list' ? Tokens.fsBody : (this.layoutMode === 'grid3' ? 11.8 : 13.5)))
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(2)
              .lineHeight(this.layoutMode === 'large' ? 20 : (this.layoutMode === 'list' ? 20 : (this.layoutMode === 'grid3' ? 16.5 : 18.5)))
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Blank()

            Row({ space: 4 }) {
              if (this.hasAiTag()) {
                AiCardBadge({
                  label: AiContentLabel.cardAiText(this.item, this.layoutMode === 'grid3'),
                  suspected: this.isSuspectedAiCard(),
                  compact: this.layoutMode === 'grid3'
                })
              }
              if (this.isPortraitCard()) {
                Text(this.portraitTagText())
                  .fontSize(this.layoutMode === 'grid3' ? 9 : 10)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({
                    left: this.layoutMode === 'grid3' ? 4 : 5,
                    right: this.layoutMode === 'grid3' ? 4 : 5,
                    top: 1,
                    bottom: 1
                  })
                  .borderRadius(4)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
              }
              Text(
                this.layoutMode === 'large'
                  ? (this.ownerDisplayName()
                    + (this.item.viewCount > 0 ? (' · ' + Format.count(this.item.viewCount) + '播放') : '')
                    + (!this.item.isLive && this.item.danmakuCount > 0 ? (' · ' + Format.count(this.item.danmakuCount) + '弹幕') : '')
                    + (this.showBottomPubdateText() ? (' · ' + Format.relativeTime(this.effectivePubdate())) : ''))
                  : (this.layoutMode === 'grid2' && this.showBottomPubdateText()
                    ? (this.ownerDisplayName() + ' · ' + Format.relativeTime(this.effectivePubdate()))
                    : this.ownerDisplayName())
              )
                .fontSize(this.layoutMode === 'grid3' ? 10.5 : Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (this.layoutMode === 'list' && this.item.viewCount <= 0 && this.item.danmakuCount <= 0 && this.showBottomPubdateText()) {
                Text(Format.relativeTime(this.effectivePubdate()))
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }

              if (!this.showListStatsRow()) {
                this.cardBottomMoreBtn()
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.showListStatsRow()) {
              Row({ space: 6 }) {
                if (this.item.viewCount > 0) {
                  Row({ space: 2.5 }) {
                    SymbolGlyph($r('sys.symbol.play_circle'))
                      .fontSize(11)
                      .maxFontScale(1.18)
                      .fontColor([Tokens.dim2])
                    Text(Format.count(this.item.viewCount))
                      .fontSize(11)
                      .maxFontScale(1.18)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                }
                if (this.item.danmakuCount > 0) {
                  Row({ space: 2.5 }) {
                    SymbolGlyph($r('sys.symbol.list_bullet_square'))
                      .fontSize(11)
                      .maxFontScale(1.18)
                      .fontColor([Tokens.dim2])
                    Text(Format.count(this.item.danmakuCount))
                      .fontSize(11)
                      .maxFontScale(1.18)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                }
                if (this.showBottomPubdateText()) {
                  Text(Format.relativeTime(this.effectivePubdate()))
                    .fontSize(11)
                    .maxFontScale(1.18)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .textAlign(TextAlign.End)
                    .layoutWeight(1)
                } else {
                  Blank()
                }
                this.cardBottomMoreBtn()
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .layoutWeight(1)
          .height('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .position({
          x: this.layoutMode === 'list'
            ? (this.homeCardBox().listPadH + this.listCoverW() + this.homeCardBox().listTextGap)
            : 0,
          y: this.layoutMode === 'list' ? this.homeCardBox().listPadV : this.currentRect().coverH
        })
        .width(this.layoutMode === 'list'
          ? Math.max(100, this.currentRect().w - this.homeCardBox().listPadH - this.listCoverW() -
              this.homeCardBox().listTextGap - this.homeCardBox().listRightPad)
          : this.currentRect().w)
        .height(this.currentRect().infoH)
        .padding(
          this.layoutMode === 'list'
            ? { left: 0, right: 0, top: 0, bottom: 0 }
            : (this.layoutMode === 'large'
              ? { left: this.homeCardBox().gridInfoPadH, right: this.homeCardBox().gridInfoPadRight, top: 10, bottom: 8 }
              : (this.layoutMode === 'grid3'
                ? { left: this.homeCardBox().gridInfoPadH, right: this.homeCardBox().gridInfoPadRight, top: 6, bottom: 5 }
                : { left: this.homeCardBox().gridInfoPadH, right: this.homeCardBox().gridInfoPadRight, top: 8, bottom: 6 }))
        )
        .alignItems(VerticalAlign.Top)
        .animation(this.morphAnim())

        // 微亮落位专属斜向扫光层（卡片显形后延迟扫过并平滑散去，与缩放/上浮拉开鲜明视觉差异）
        if (this.itemEnterAnim === ENTER_ANIM_GLOW && (this.enableBloom() || this.appendOrder >= 0)) {
          Row()
            .width('72%')
            .height('180%')
            .rotate({ z: 1, angle: 18 })
            .translate({ x: this.isCardRevealed() ? '160%' : '-125%', y: '-25%' })
            .animation(this.isAnimatingEnter()
              ? Motion.itemEnterGlowSweepAnim(this.enterAnimDistVp(), this.motionMode, 12, this.animationSpeed)
              : null)
            .linearGradient({
              angle: 90,
              colors: this.themeDark
                ? [['#00FFFFFF', 0.0], ['#4DFFFFFF', 0.24], ['#CCFFFFFF', 0.48], [Tokens.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                : [['#00FFFFFF', 0.0], [Tokens.accentSoft, 0.22], ['#E6FFFFFF', 0.48], [Tokens.accentTintBorder, 0.72], ['#00FFFFFF', 1.0]]
            })
            .opacity(this.isCardRevealed() ? 0 : 0.96)
            .animation(this.isAnimatingEnter()
              ? Motion.itemEnterGlowFadeAnim(this.enterAnimDistVp(), this.motionMode, 12, this.animationSpeed)
              : null)
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height('100%')
      .borderRadius(this.homeCardBox().cardRadius)
      .backgroundColor(this.cardShellBg())
      .border(this.cardShellBorder())
      .shadow((this.homeCardBox().showShadow && !shouldUseLightweightFeedCardShadow(this.freeWindowMode))
        ? Mat.feedCardShadow(this.hdsOn, this.pal)
        : undefined)
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.homeCardBox().showCardChrome ? 0.96 : 0.985 })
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
        this.touchPrewarm.disarm();
        if (!this.item.isLive && this.item.bvid !== '') {
          PlayPreloadCache.warmVideo(this.item.bvid, this.item.cid);
        }
        Haptics.tap();
        this.captureCoverForPlayer(this.homeCardBox().coverTopRadius);
        this.onOpen(this.item, this.geoKey());
      })
      }
      .width('100%')
      .height('100%')
      .animation(null)
      .opacity(this.isCardRevealed() ? 1 : 0)
      .animation(this.isAnimatingEnter()
        ? Motion.itemEnterOpacityAnim(this.enterAnimDistVp(), this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
        : null)
      .scale({
        x: this.isCardRevealed() ? 1 : this.enterStartScale(),
        y: this.isCardRevealed() ? 1 : this.enterStartScale()
      })
      .translate({ y: this.isCardRevealed() ? 0 : this.enterStartLift() })
      .animation(this.isAnimatingEnter()
        ? Motion.itemEnterTransformAnim(this.enterAnimDistVp(), this.motionMode, this.itemEnterAnim, 12, this.animationSpeed)
        : null)
    }
    .position({ x: this.currentRect().x, y: this.currentRect().y })
    .width(this.currentRect().w)
    .height(this.currentRect().h)
    .zIndex(this.morphActive ? Math.max(1, 80 - this.currentIndex()) : 0)
    .animation(this.morphAnim())
  }
}
