import { image } from '@kit.ImageKit';
import { BREAKPOINT_SM_END, isSquareOrWideScreen } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import {
  AiCommentTagBadge,
  AiContentLabel,
  ContentNoticeKind,
  StoryAiNoticePill
} from '../../common/AiContentLabel';
import { AppCtx } from '../../common/AppCtx';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import {
  CommentImageStrip,
  CommentPicStrip,
  pickAndUploadCommentPics
} from '../../common/CommentPicHelper';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  HeroPlayerHandler,
  HeroRectVp,
  HeroSearchSnapshot,
  HeroTransition
} from '../../common/HeroTransition';
import { InAppPipManager } from '../../common/InAppPip';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { CommentTimestampBar, EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { SafeArea } from '../../common/SafeArea';
import { SmartGrip } from '../../common/SmartGrip';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  CommentItem,
  CommentJumpLink,
  DanmakuItem,
  FavFolderItem,
  PlayStreamBundle,
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem,
  VideoDetailModel,
  VideoStreamTrack
} from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import {
  BiliUserApi,
  FavFoldersResult,
  OwnerCardStats,
  RelationActionResult,
  UpSpaceInfo
} from '../../core/api/BiliUserApi';
import {
  BiliVideoApi,
  CommentFetchMeta,
  DealFavoriteResult,
  VideoActionResult,
  VideoRelationState
} from '../../core/api/BiliVideoApi';
import { DanmakuHitBridge, DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import { BiliDanmakuApi, DanmakuSegmentResult } from '../../core/danmaku/DanmakuProto';
import {
  DANMAKU_SEND_COLORS,
  DanmakuQuickPanel,
  DanmakuSendColor,
  danmakuColorHexOf
} from '../../core/danmaku/DanmakuSettingsPanel';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { NetUtil } from '../../core/net/NetUtil';
import {
  AvPlayerController,
  computeVideoRenderBox,
  VideoRenderBox
} from '../../core/player/AvPlayerController';
import { PlayPreloadCache, WarmVideoEntry } from '../../core/player/PlayPreloadCache';
import {
  VR_FOV_DEFAULT,
  VR_PROJ_SPHERE,
  VrController,
  vrProjectionLabel
} from '../../core/player/VrController';
import { AvatarCache } from '../../core/storage/AvatarCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  applyFavDeltaToFolders,
  buildFavCommitToast,
  computeFavDiff,
  FavSelectionDiff,
  mergeFavFolderCovers,
  PlayerFavPickSheetView
} from '../player/PlayerMediaSheets';
import { STORY_SPEEDS, STORY_TWO_FINGER_HOLD_MS, STORY_TWO_FINGER_MAX_MOVE_VP, STORY_TWO_FINGER_MAX_PINCH_DELTA_VP, STORY_TWO_FINGER_SUPPRESS_MS, storyQualityLabel, StoryQualityOption, StoryHeartBurst, StoryPlayerSlot, StoryFeedDataSource, StorySlideSurface, storyTouchPointX, storyTouchPointY, storyCollectActiveTouches, storyShouldSkipNextPreload, storyResolveItemBvid, storyEffectiveSlotSurfaceId, storyMarkItemSeen, storyMergeDanmakus, storySpeedUnlockModeNow, storyResolveCurrentUserMid, storyIsLongCommentText, storyCloneCommentWithLike } from './StorySlideAndHelpers';

/**
 * 沉浸式竖屏连刷 Story 模式（官方短视频双级预加载 + 预接力架构）：
 * - 接入 B 站原生竖屏 Story 流接口（app.bilibili.com/x/v2/feed/index/story），真 9:16 竖屏连刷；
 * - Swiper + LazyForEach + cachedCount(1) 为当前与相邻视频提供独立 Surface 与 AVPlayer 槽位：
 *   当前条首帧渲染后自动后台将下一条预加载至 AVPlayer prepared（预解首帧 + 预热首分片 RAM），Wi-Fi 下再前瞻预热 idx+2；
 * - 在 onAnimationStart 动效起手瞬间预接力起播已 prepared 播放器，配合 Curve.Ease 280ms 动效实现上滑秒播；
 * - 严格按蜂窝省流/流量提醒设置克制后台预载，滑出窗口或离页即时回收释放，杜绝内存膨胀与双音串流。
 */
@Component
export struct StoryPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: StoryRouteParam = {};
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('playerWinWidthVp') winWidthVp: number = 390;
  @StorageLink('playerWinHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChange') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;
  @StorageLink('danmakuComposeImmersive') danmakuComposeImmersive: boolean = PrefsStore.settings().danmakuComposeImmersive;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('settingsRev') @Watch('onGlobalSettingsRev') settingsRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('hidePlayerProgressBar') hidePlayerProgressBar: boolean = PrefsStore.settings().hidePlayerProgressBar;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink('storyTwoFingerImmersive') storyTwoFingerImmersive: boolean = PrefsStore.settings().storyTwoFingerImmersive;
  @StorageLink('storyHideImmersiveBtn') storyHideImmersiveBtn: boolean = PrefsStore.settings().storyHideImmersiveBtn;
  @StorageLink('centerPlayBtn') centerPlayBtn: boolean = PrefsStore.settings().centerPlayBtn;
  @StorageLink('centerPlayBtnMinimal') centerPlayBtnMinimal: boolean = PrefsStore.settings().centerPlayBtnMinimal;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;

  @State private items: VideoCardItem[] = [];
  @State private currentIndex: number = 0;
  @State @Watch('onKeepScreenOnDepChange') private isPlaying: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isBuffering: boolean = true;
  @State @Watch('onKeepScreenOnDepChange') private playError: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private isSeeking: boolean = false;
  @State private isPanSeeking: boolean = false;
  @State private panSeekCancelArmed: boolean = false;
  @State private seekPreviewMs: number = 0;
  @State private likedIds: string[] = [];
  @State private favedIds: string[] = [];
  @State private followedMids: number[] = [];
  @State private followPendingMids: number[] = [];
  private likePendingKeys: Set<string> = new Set<string>();
  private relationFetchedKeys: Set<string> = new Set<string>();
  private ownerFollowSyncedMids: Set<number> = new Set<number>();
  private ownerFollowFetchingMids: Set<number> = new Set<number>();
  private ownerFollowRev: Map<number, number> = new Map<number, number>();
  private pendingAttentionByItemId: Map<string, boolean> = new Map<string, boolean>();
  private needsRelationResyncOnShow: boolean = false;
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private favSelectedIds: number[] = [];
  @State private favInitialIds: number[] = [];
  @State private favLoading: boolean = false;
  @State private favSubmitting: boolean = false;
  @State private favLoadError: boolean = false;
  @State private favLoadErrorMsg: string = '';
  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private stageMeasured: boolean = false;
  @State private videoW: number = 9;
  @State private videoH: number = 16;
  @State private storyFillMode: boolean = false;
  @State private storyManualFillOverride: boolean = false;
  @State private activeSlideIsVr: boolean = false;
  @State private activeSlideVrOn: boolean = false;
  @State private vrDragLocked: boolean = false;
  @State private vrGyroOn: boolean = true;
  @State private vrProjectionMode: number = VR_PROJ_SPHERE;
  @State private vrFovDeg: number = VR_FOV_DEFAULT;
  @State private vrFovHudVisible: boolean = false;
  private vrPanLastX: number = 0;
  private vrPanLastY: number = 0;
  private vrPanning: boolean = false;
  private vrPinching: boolean = false;
  private vrFovHudTimer: number = -1;
  private vrAutoToastIds: Set<string> = new Set<string>();
  @State private pureImmersiveMode: boolean = false;

  // 竖屏长按倍速 / 上滑锁定 / 左右调速
  @State private playbackSpeed: number = 1.0;
  @State private longPressBoosting: boolean = false;
  @State private longPressLockArmed: boolean = false;
  @State private speedLockedBySlide: boolean = false;
  @State private speedLockPillVisible: boolean = false;
  @State private longPressEnteredFromLocked: boolean = false;
  @State private longPressUnlockArmed: boolean = false;
  @State private longPressDragOffsetY: number = 0;
  private speedLockPillHideTimer: number = -1;

  // 竖屏弹幕叠层（全量响应自定义样式）& 双击飘心动画
  @State private storyDanmakuOn: boolean = false;
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuSeekRev: number = 0;
  @State private dmOpacity: number = 0.85;
  @State private dmFontScale: number = 0.9;
  @State private dmArea: number = 0.35;
  @State private dmSpeed: number = 1.0;
  @State private dmLineHeight: number = 1.28;
  @State private dmStrokeStyle: string = 'outline';
  @State private dmStrokeWidth: number = 1.4;
  @State private dmFontWeight: string = 'medium';
  @State private dmFontFamily: string = 'default';
  @State private dmTopMargin: number = 2;
  @State private dmDensity: string = 'balanced';
  @State private dmMinWeight: number = 0;
  @State private dmAdaptiveSize: boolean = true;
  @State private dmUniformWhite: boolean = false;
  @State private dmBlockScroll: boolean = false;
  @State private dmBlockTop: boolean = false;
  @State private dmBlockColor: boolean = false;
  @State private dmMergeDup: boolean = true;
  @State private dmMergeScaleOn: boolean = true;
  @State private dmMergeThreshold: number = 2;
  @State private dmMergeRate: number = 0.15;
  @State private dmBlockedWords: string[] = [];
  @State private dmBlockedHashes: string[] = [];
  @State private dmSettingsSheetOpen: boolean = false;
  @State private dmSendColorDec: number = 16777215;
  @State private dmSendMode: number = 1;
  @State private heartBursts: StoryHeartBurst[] = [];
  private dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private loadedDmSegments: Set<number> = new Set<number>();
  private loadingDmSegments: Set<number> = new Set<number>();
  private dmSegFailAt: Map<number, number> = new Map<number, number>();

  // Story 评论抽屉（支持无限分页、热度/时间切换、点赞、楼中楼全部回复及方屏/阔屏铺满展开）& 底部弹幕输入抽屉
  @State private commentSheetOpen: boolean = false;
  @State private commentSheetExpanded: boolean = false;
  @State private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = false;
  @State private commentsLoadingMore: boolean = false;
  @State private commentsHasMore: boolean = true;
  @State private commentLoadError: string = '';
  @State private commentClosed: boolean = false;
  @State private commentFilteredOutCount: number = 0;
  @State private commentServerTotal: number = 0;
  @State private commentSortMode: number = 3;
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentEmoteOpen: boolean = false;
  @State private expandedCommentIds: string[] = [];
  @State private unfoldedAiCommentIds: string[] = [];
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private lastDropFilterSig: string = AiCommentGuard.dropFilterSignature(PrefsStore.settings());
  private readonly aiMainScopeKey: string = 'story_main_' + String(Date.now());
  private readonly aiSubScopeKey: string = 'story_sub_' + String(Date.now());
  @State private subRoot: CommentItem | null = null;
  private commentListScroller: Scroller = new Scroller();
  private readonly shortcutId: string = KeyboardShortcuts.allocId('story');
  private lastCommentLinkTapAt: number = 0;
  private savedCommentScrollY: number = 0;
  private commentScrollRestoreTimer: number = -1;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private dmComposeOpen: boolean = false;
  @State private dmDraft: string = '';
  @State private firstFrameReady: boolean = false;
  @State private isHdrActive: boolean = false;
  @State private slotVisualRev: number = 0;
  @State private itemMetaRev: number = 0;
  @State private activeQuality: number = 0;
  @State private activeAcceptQualities: number[] = [];
  @State private qualitySheetOpen: boolean = false;
  @State private storyFeedSourceLabel: string = '';
  // 首页底部 Story 入口按键一镜到底展开与归位转场状态
  @State private heroActive: boolean = false;
  @State private heroScrimAlpha: number = 0;
  @State private heroBoxW: number = 390;
  @State private heroBoxH: number = 844;
  @State private heroTx: number = 0;
  @State private heroTy: number = 0;
  @State private heroRadius: number = 0;
  @State private heroRimOpacity: number = 0;
  @State private heroShellOpacity: number = 1;
  @State private heroWinW: number = 390;
  @State private heroWinH: number = 844;
  @State private heroContentOpacity: number = 1;
  @State private heroContentScale: number = 1;
  @State private heroOrbIconOpacity: number = 0;
  @State private heroPopFrozen: boolean = false;
  @State private heroPopSnap: image.PixelMap | null = null;
  private sessionQualityOverride: number = 0;
  private storyEntrySeedAid: number = 0;
  private storyEntrySeedBvid: string = '';
  private storySessionPage: number = 0;
  private lastCompletedHeartbeatId: string = '';
  private navDestId: string = '';
  private heroSource: HeroSearchSnapshot | null = null;
  private heroHandlerObj: HeroPlayerHandler | null = null;
  private heroPushDoneFn: (() => void) | null = null;
  private heroPopDoneFn: (() => void) | null = null;
  private heroPushStarted: boolean = false;
  private heroPushRunning: boolean = false;
  private heroGuardTimer: number = -1;
  private heroFallbackTimer: number = -1;
  private heroDeferredPopTimer: number = -1;
  private heroPopSnapSeq: number = 0;
  private popCommitted: boolean = false;
  private rootBoxW: number = 0;
  private rootBoxH: number = 0;

  private readonly darkBarToken: string = SafeArea.newDarkToken('story');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('story_hdr');
  private readonly keepScreenOnToken: string = SafeArea.newDarkToken('story_kso');
  private readonly immersiveBarToken: string = SafeArea.newDarkToken('story_immersive');
  private readonly storyOrientToken: string = SafeArea.newDarkToken('story_orient');
  private lastAreaLandscape: boolean = false;

  private onWindowRotatingChange(): void {
    if (this.pageDisposed || this.windowRotating) {
      if (this.windowRotating) {
        this.resetTwoFingerImmersiveState();
      }
      return;
    }
    if (this.pureImmersiveMode && this.pageActive && !this.appBackgrounded) {
      SafeArea.syncImmersiveBarsNow();
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && !this.isSeeking && !this.isPanSeeking && active.currentMs > 0 && active.currentMs !== this.currentMs) {
      this.currentMs = active.currentMs;
    }
  }

  private syncKeepScreenOnState(force: boolean = false): void {
    const keepOn: boolean = !this.pageDisposed &&
      this.pageActive &&
      !this.appBackgrounded &&
      this.playError === '' &&
      (this.isPlaying || this.isBuffering);
    if (keepOn) {
      SafeArea.enterKeepScreenOn(this.keepScreenOnToken);
      if (force) {
        void SafeArea.syncKeepScreenOnAsync(true);
      }
    } else {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    }
  }

  private onKeepScreenOnDepChange(): void {
    this.syncKeepScreenOnState(false);
  }
  private commentPage: number = 1;
  private commentOid: string = '';
  private commentReqSeq: number = 0;
  private subPage: number = 1;
  private favTargetAid: number = 0;
  private favTargetMid: number = 0;
  private favTargetKey: string = '';
  private favSessionToken: number = 0;
  private favPendingCommitted: boolean = false;
  private favInFlightCommit: Promise<void> | null = null;
  private lastFavLongPressAt: number = 0;
  private actionRailTouchActive: boolean = false;

  private dataSource: StoryFeedDataSource = new StoryFeedDataSource();
  private slots: Map<string, StoryPlayerSlot> = new Map<string, StoryPlayerSlot>();
  private resolvedFaces: Map<string, string> = new Map<string, string>();
  private resolvedViews: Map<string, number> = new Map<string, number>();
  private resolvedArgueMsgs: Map<string, string> = new Map<string, string>();
  private avatarOrigFallbackIds: Set<string> = new Set<string>();
  private metaFetchingIds: Set<string> = new Set<string>();
  private activeSlotId: string = '';
  private initialIndex: number = 0;
  private swiperCtrl: SwiperController = new SwiperController();
  private sessionSeq: number = 0;
  private currentCid: number = 0;
  private loadingFeed: boolean = false;
  private singleTapTimer: number = -1;
  private stallWatchdogTimer: number = -1;
  private pendingNextPrefetch: (() => void) | null = null;
  private nextPrefetchFallbackTimer: number = -1;
  private nextPreloadDelayTimer: number = -1;
  private preloadWindowOpen: boolean = false;
  private pageActive: boolean = true;
  private appBackgrounded: boolean = false;
  private willHideNavPending: boolean = false;
  private willDisappearPending: boolean = false;
  private ownStackIndex: number = -1;
  private pageDisposed: boolean = false;

  private isStillTopDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length === this.ownStackIndex + 1 && names[this.ownStackIndex] === 'story';
  }
  private lastTouchX: number = 195;
  private lastTouchY: number = 420;
  private longPressStartX: number = 0;
  private longPressStartY: number = 0;
  private longPressBaseIdx: number = 2;
  private longPressCurrentIdx: number = 2;
  private lastUiTimeSyncTs: number = 0;
  private speedBeforeBoost: number = 1.0;
  private panStartMs: number = 0;
  private panSeekStartOffsetX: number = 0;
  private heartSeq: number = 0;
  private lastResumeTapMs: number = 0;
  private twoFingerHoldTimer: number = -1;
  private activeFingerCount: number = 0;
  private twoFingerActive: boolean = false;
  private twoFingerTriggered: boolean = false;
  private storyPinching: boolean = false;
  private twoFingerSuppressUntilMs: number = 0;
  private twoFingerId0: number = -1;
  private twoFingerId1: number = -1;
  private twoFingerAnchorX0: number = 0;
  private twoFingerAnchorY0: number = 0;
  private twoFingerAnchorX1: number = 0;
  private twoFingerAnchorY1: number = 0;
  private twoFingerAnchorDist: number = 0;

  private activeSlot(): StoryPlayerSlot | null {
    if (this.activeSlotId !== '') {
      const s: StoryPlayerSlot | undefined = this.slots.get(this.activeSlotId);
      if (s !== undefined) {
        return s;
      }
    }
    const cur: VideoCardItem | null = this.currentItem();
    if (cur !== null) {
      const s2: StoryPlayerSlot | undefined = this.slots.get(cur.id);
      if (s2 !== undefined) {
        return s2;
      }
    }
    return null;
  }

  private activeCtrl(): AvPlayerController | null {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    return slot !== null ? slot.ctrl : null;
  }

  private storyVideoDurationSec(): number {
    return this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : 0;
  }

  private jumpStoryTimestamp(ts: number, label: string = ''): void {
    this.lastCommentLinkTapAt = Date.now();
    if (!Number.isFinite(ts) || ts < 0) {
      return;
    }
    const ctrl: AvPlayerController | null = this.activeCtrl();
    if (ctrl === null) {
      return;
    }
    const safeSec: number = Math.max(0, Math.floor(ts));
    const maxSec: number = this.storyVideoDurationSec();
    const clampedSec: number = maxSec > 0 ? Math.min(safeSec, maxSec) : safeSec;
    const targetMs: number = clampedSec * 1000;
    Haptics.tick();
    this.currentMs = targetMs;
    ctrl.seekTo(targetMs);
    const suffix: string = label.trim() !== '' ? (' · ' + label.trim()) : '';
    Toast.info('已空降至 ' + Format.duration(clampedSec) + suffix);
  }

  private bumpSlotVisualRev(): void {
    this.slotVisualRev = (this.slotVisualRev + 1) % 1000000;
  }

  private bumpItemMetaRev(): void {
    this.itemMetaRev = (this.itemMetaRev + 1) % 1000000;
  }

  private slideOwnerName(item: VideoCardItem, _rev: number): string {
    if (_rev < 0) {
      return item.ownerName;
    }
    return item.ownerName;
  }

  private slideOwnerFace(item: VideoCardItem, _rev: number): string {
    const resolved: string | undefined = this.resolvedFaces.get(item.id);
    const rawFace: string = (resolved !== undefined && resolved !== '') ? resolved : item.ownerFace;
    if (rawFace === '') {
      return '';
    }
    return this.avatarOrigFallbackIds.has(item.id) ? Format.origImgUrl(rawFace) : rawFace;
  }

  private slideViewCount(item: VideoCardItem, _rev: number): number {
    const resolved: number | undefined = this.resolvedViews.get(item.id);
    if (resolved !== undefined && resolved > item.viewCount) {
      return resolved;
    }
    return item.viewCount;
  }

  private slideArgueMsg(item: VideoCardItem, _rev: number): string {
    const resolved: string | undefined = this.resolvedArgueMsgs.get(item.id);
    if (resolved !== undefined && resolved !== '') {
      return resolved;
    }
    if (item.argueMsg !== undefined && item.argueMsg !== '') {
      return item.argueMsg;
    }
    if (item.bvid !== '') {
      const cached = AiContentLabel.getCachedVideoNotice(item.bvid);
      if (cached !== null && cached.msg !== '') {
        return cached.msg;
      }
    }
    return '';
  }

  private shouldShowStoryNotice(item: VideoCardItem, rev: number): boolean {
    const msg: string = this.slideArgueMsg(item, rev);
    const k: ContentNoticeKind = AiContentLabel.classify(msg, item.isAigc === true);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.storyPillText(msg, item.isAigc === true) !== '';
  }

  private handleAvatarLoadError(itemId: string, faceUrl: string): void {
    if (faceUrl === '' || this.avatarOrigFallbackIds.has(itemId)) {
      return;
    }
    const orig: string = Format.origImgUrl(faceUrl);
    if (orig !== '' && orig !== faceUrl) {
      this.avatarOrigFallbackIds.add(itemId);
      this.bumpItemMetaRev();
    }
  }

  private applyDetailMetaToItem(item: VideoCardItem, detail: VideoDetailModel | null): void {
    if (detail === null || this.pageDisposed) {
      return;
    }
    let changed: boolean = false;
    if (detail.ownerFace !== '' && item.ownerFace !== detail.ownerFace) {
      item.ownerFace = detail.ownerFace;
      this.resolvedFaces.set(item.id, detail.ownerFace);
      changed = true;
    } else if (detail.ownerFace !== '' && !this.resolvedFaces.has(item.id)) {
      this.resolvedFaces.set(item.id, detail.ownerFace);
      changed = true;
    }
    let resolvedOwnerMidNow: number = 0;
    if (detail.ownerMid > 0 && item.ownerMid <= 0) {
      item.ownerMid = detail.ownerMid;
      resolvedOwnerMidNow = detail.ownerMid;
      changed = true;
    }
    if (detail.ownerName !== '' && item.ownerName === '') {
      item.ownerName = detail.ownerName;
      changed = true;
    }
    if (detail.viewCount > 0 && detail.viewCount > item.viewCount) {
      item.viewCount = detail.viewCount;
      this.resolvedViews.set(item.id, detail.viewCount);
      changed = true;
    }
    if (detail.likeCount > 0 && item.likeCount <= 0) {
      item.likeCount = detail.likeCount;
    }
    if (detail.danmakuCount > 0 && item.danmakuCount <= 0) {
      item.danmakuCount = detail.danmakuCount;
    }
    if (detail.duration > 0 && item.duration <= 0) {
      item.duration = detail.duration;
      changed = true;
    }
    if (detail.argueMsg !== undefined && detail.argueMsg !== '') {
      if (item.argueMsg !== detail.argueMsg || this.resolvedArgueMsgs.get(item.id) !== detail.argueMsg) {
        item.argueMsg = detail.argueMsg;
        item.argueLink = detail.argueLink;
        item.isAigc = detail.isAigc;
        this.resolvedArgueMsgs.set(item.id, detail.argueMsg);
        changed = true;
      }
    } else if (detail.isAigc === true && item.isAigc !== true) {
      item.isAigc = true;
      this.resolvedArgueMsgs.set(item.id, '含AI生成内容');
      changed = true;
    }
    if (detail.isChargeOnly === true && item.isChargeOnly !== true) {
      item.isChargeOnly = true;
      changed = true;
    }
    if (changed) {
      this.bumpItemMetaRev();
    }
    if (resolvedOwnerMidNow > 0) {
      const pendingAttn: boolean | undefined = this.pendingAttentionByItemId.get(item.id);
      if (pendingAttn !== undefined) {
        this.pendingAttentionByItemId.delete(item.id);
        if ((this.ownerFollowRev.get(resolvedOwnerMidNow) ?? 0) === 0 && !this.isFollowPending(resolvedOwnerMidNow)) {
          this.setOwnerFollowedLocal(resolvedOwnerMidNow, pendingAttn);
          this.ownerFollowSyncedMids.add(resolvedOwnerMidNow);
        }
      } else if (BiliHttp.hasLoginCookie() && !this.ownerFollowSyncedMids.has(resolvedOwnerMidNow)) {
        this.syncOwnerFollowFallback(resolvedOwnerMidNow, false);
      }
    }
  }

  /** 为缺少作者头像或播放量的竖屏卡片（如首页 App 推荐/自动跳竖屏首条）异步补齐作者头像与基础信息，绝不重建播放 Surface */
  private ensureSlideMeta(item: VideoCardItem | null, warmDetailTask: Promise<VideoDetailModel | null> | null = null): void {
    if (item === null || this.pageDisposed) {
      return;
    }
    const hasFace: boolean = this.slideOwnerFace(item, this.itemMetaRev) !== '';
    const hasViews: boolean = this.slideViewCount(item, this.itemMetaRev) > 0;
    const hasOwner: boolean = item.ownerMid > 0 && item.ownerName !== '';
    if (hasFace && hasViews && hasOwner) {
      return;
    }
    const bvid: string = this.resolveItemBvid(item);
    if (bvid === '' && item.aid <= 0 && item.ownerMid <= 0) {
      return;
    }
    if (this.metaFetchingIds.has(item.id)) {
      if (warmDetailTask !== null) {
        void warmDetailTask.then((wd: VideoDetailModel | null) => {
          this.applyDetailMetaToItem(item, wd);
        }).catch(() => {});
      }
      return;
    }
    this.metaFetchingIds.add(item.id);
    void (async (): Promise<void> => {
      try {
        let resolved: VideoDetailModel | null = null;
        if (warmDetailTask !== null) {
          resolved = await warmDetailTask.catch(() => null);
          if (this.pageDisposed) {
            return;
          }
          if (resolved !== null) {
            this.applyDetailMetaToItem(item, resolved);
          }
        }
        if ((this.slideOwnerFace(item, this.itemMetaRev) === '' || this.slideViewCount(item, this.itemMetaRev) <= 0 || item.ownerMid <= 0 || item.ownerName === '') &&
          (bvid !== '' || item.aid > 0) && resolved === null) {
          const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid !== '' ? bvid : String(item.aid));
          if (this.pageDisposed) {
            return;
          }
          if (detail !== null) {
            this.applyDetailMetaToItem(item, detail);
          }
        }
        if (this.slideOwnerFace(item, this.itemMetaRev) === '' && item.ownerMid > 0) {
          const upInfo: UpSpaceInfo | null = await BiliUserApi.fetchUpSpaceInfo(item.ownerMid);
          if (!this.pageDisposed && upInfo !== null && upInfo.face !== '') {
            item.ownerFace = upInfo.face;
            this.resolvedFaces.set(item.id, upInfo.face);
            this.bumpItemMetaRev();
          }
        }
      } finally {
        if (this.slideOwnerFace(item, this.itemMetaRev) === '') {
          this.metaFetchingIds.delete(item.id);
        }
      }
    })();
  }

  private applyActiveHdr(allow: boolean): void {
    this.isHdrActive = allow;
    if (allow && this.pageActive) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private clearSingleTapTimer(): void {
    if (this.singleTapTimer >= 0) {
      clearTimeout(this.singleTapTimer);
      this.singleTapTimer = -1;
    }
  }

  private clearTwoFingerHoldTimer(): void {
    if (this.twoFingerHoldTimer >= 0) {
      clearTimeout(this.twoFingerHoldTimer);
      this.twoFingerHoldTimer = -1;
    }
  }

  private resetTwoFingerImmersiveState(): void {
    this.clearTwoFingerHoldTimer();
    this.activeFingerCount = 0;
    this.twoFingerActive = false;
    this.twoFingerTriggered = false;
    this.storyPinching = false;
    this.twoFingerId0 = -1;
    this.twoFingerId1 = -1;
  }

  private isAnyStorySheetOpen(): boolean {
    return this.commentSheetOpen ||
      this.favSheetOpen ||
      this.dmComposeOpen ||
      this.dmSettingsSheetOpen ||
      this.qualitySheetOpen;
  }

  private shouldBlockSingleFingerForTwoFinger(): boolean {
    if (!this.storyTwoFingerImmersive) {
      return false;
    }
    return this.activeFingerCount >= 2 ||
      this.twoFingerActive ||
      this.twoFingerTriggered ||
      Date.now() < this.twoFingerSuppressUntilMs;
  }

  private touchPointX(t: TouchObject): number { return storyTouchPointX(t); }

  private touchPointY(t: TouchObject): number { return storyTouchPointY(t); }

  private collectActiveTouches(ev: TouchEvent): TouchObject[] { return storyCollectActiveTouches(ev); }

  /**
   * Story 双指长按切换纯净沉浸状态机：
   * - 仅在开启设置「storyTwoFingerImmersive」时激活，默认关闭对现有手势零影响；
   * - 精确追踪双指按下锚点与双指间距，保持静止 >= 450ms（单指漂移 <= 18vp 且双指间距变化 < 12vp）才触发切换；
   * - 一旦间距变化达到捏合阈值或单指位移超限立即让位于双指捏合 / 滑屏，并与单指长按倍速、横滑进度、单击/双击点赞严格互斥。
   */
  private handleTwoFingerImmersiveTouch(ev: TouchEvent): void {
    if (!this.storyTwoFingerImmersive) {
      if (this.twoFingerHoldTimer >= 0 || this.activeFingerCount > 0 || this.twoFingerActive || this.twoFingerTriggered) {
        this.resetTwoFingerImmersiveState();
      }
      return;
    }
    if (ev.type === TouchType.Cancel) {
      this.resetTwoFingerImmersiveState();
      return;
    }
    const active: TouchObject[] = this.collectActiveTouches(ev);
    const count: number = active.length;
    const prevCount: number = this.activeFingerCount;
    this.activeFingerCount = count;

    if (count === 0) {
      this.clearTwoFingerHoldTimer();
      if (this.twoFingerTriggered || this.twoFingerActive || this.storyPinching) {
        const suppressMs: number = this.twoFingerTriggered ? STORY_TWO_FINGER_SUPPRESS_MS : 180;
        this.twoFingerSuppressUntilMs = Math.max(this.twoFingerSuppressUntilMs, Date.now() + suppressMs);
      }
      this.twoFingerActive = false;
      this.twoFingerTriggered = false;
      this.storyPinching = false;
      this.twoFingerId0 = -1;
      this.twoFingerId1 = -1;
      return;
    }

    if (count === 1) {
      this.clearTwoFingerHoldTimer();
      if (ev.type === TouchType.Down && prevCount === 0) {
        this.twoFingerActive = false;
        this.twoFingerTriggered = false;
        this.storyPinching = false;
        this.twoFingerId0 = -1;
        this.twoFingerId1 = -1;
      } else if (this.twoFingerTriggered) {
        this.twoFingerSuppressUntilMs = Math.max(this.twoFingerSuppressUntilMs, Date.now() + STORY_TWO_FINGER_SUPPRESS_MS);
      }
      return;
    }

    if (count >= 3) {
      this.twoFingerActive = true;
      this.clearTwoFingerHoldTimer();
      return;
    }

    // count === 2
    if (this.longPressBoosting) {
      this.clearTwoFingerHoldTimer();
      return;
    }
    this.twoFingerActive = true;
    this.clearSingleTapTimer();
    if (this.twoFingerTriggered || this.storyPinching || this.vrPinching ||
      this.isPanSeeking || this.vrPanning || this.playError !== '' ||
      this.heroActive || this.heroPopFrozen || this.isAnyStorySheetOpen()) {
      this.clearTwoFingerHoldTimer();
      return;
    }

    if (ev.type === TouchType.Down && prevCount < 2) {
      const t0: TouchObject = active[0];
      const t1: TouchObject = active[1];
      const x0: number = this.touchPointX(t0);
      const y0: number = this.touchPointY(t0);
      const x1: number = this.touchPointX(t1);
      const y1: number = this.touchPointY(t1);
      this.twoFingerId0 = t0.id;
      this.twoFingerId1 = t1.id;
      this.twoFingerAnchorX0 = x0;
      this.twoFingerAnchorY0 = y0;
      this.twoFingerAnchorX1 = x1;
      this.twoFingerAnchorY1 = y1;
      this.twoFingerAnchorDist = Math.hypot(x1 - x0, y1 - y0);
      this.clearTwoFingerHoldTimer();
      this.twoFingerHoldTimer = setTimeout(() => {
        this.twoFingerHoldTimer = -1;
        if (this.pageDisposed || !this.pageActive || !this.storyTwoFingerImmersive) {
          return;
        }
        if (this.activeFingerCount !== 2 || this.twoFingerTriggered || this.storyPinching ||
          this.vrPinching || this.longPressBoosting || this.isPanSeeking || this.vrPanning ||
          this.playError !== '' || this.heroActive || this.heroPopFrozen || this.isAnyStorySheetOpen()) {
          return;
        }
        this.twoFingerTriggered = true;
        this.twoFingerSuppressUntilMs = Date.now() + STORY_TWO_FINGER_SUPPRESS_MS;
        this.clearSingleTapTimer();
        this.setPureImmersiveMode(!this.pureImmersiveMode, true);
      }, STORY_TWO_FINGER_HOLD_MS);
    } else if (ev.type === TouchType.Move && this.twoFingerHoldTimer >= 0) {
      let t0: TouchObject | null = null;
      let t1: TouchObject | null = null;
      for (let i = 0; i < active.length; i++) {
        const cur: TouchObject = active[i];
        if (cur.id === this.twoFingerId0) {
          t0 = cur;
        } else if (cur.id === this.twoFingerId1) {
          t1 = cur;
        }
      }
      if (t0 === null || t1 === null) {
        this.clearTwoFingerHoldTimer();
        return;
      }
      const x0: number = this.touchPointX(t0);
      const y0: number = this.touchPointY(t0);
      const x1: number = this.touchPointX(t1);
      const y1: number = this.touchPointY(t1);
      const dx0: number = x0 - this.twoFingerAnchorX0;
      const dy0: number = y0 - this.twoFingerAnchorY0;
      const dx1: number = x1 - this.twoFingerAnchorX1;
      const dy1: number = y1 - this.twoFingerAnchorY1;
      const maxMoveSq: number = STORY_TWO_FINGER_MAX_MOVE_VP * STORY_TWO_FINGER_MAX_MOVE_VP;
      const curDist: number = Math.hypot(x1 - x0, y1 - y0);
      if ((dx0 * dx0 + dy0 * dy0) > maxMoveSq ||
        (dx1 * dx1 + dy1 * dy1) > maxMoveSq ||
        Math.abs(curDist - this.twoFingerAnchorDist) >= STORY_TWO_FINGER_MAX_PINCH_DELTA_VP) {
        this.clearTwoFingerHoldTimer();
      }
    }
  }

  private judgeStoryStageGesture(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    const gType: GestureControl.GestureType = current.getType();
    if (this.actionRailTouchActive &&
      (gType === GestureControl.GestureType.LONG_PRESS_GESTURE || gType === GestureControl.GestureType.PAN_GESTURE)) {
      return GestureJudgeResult.REJECT;
    }
    if (!this.storyTwoFingerImmersive) {
      return GestureJudgeResult.CONTINUE;
    }
    const fingerCount: number = Math.max(
      this.activeFingerCount,
      event.fingerList !== undefined ? event.fingerList.length : 0
    );
    const now: number = Date.now();
    if (gType === GestureControl.GestureType.LONG_PRESS_GESTURE) {
      if (fingerCount >= 2 || this.twoFingerActive || this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
        return GestureJudgeResult.REJECT;
      }
    } else if (gType === GestureControl.GestureType.PAN_GESTURE) {
      if (fingerCount >= 2 || this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
        return GestureJudgeResult.REJECT;
      }
    } else if (gType === GestureControl.GestureType.PINCH_GESTURE) {
      if (this.twoFingerTriggered || now < this.twoFingerSuppressUntilMs) {
        return GestureJudgeResult.REJECT;
      }
    }
    return GestureJudgeResult.CONTINUE;
  }

  private clearStallWatchdog(): void {
    if (this.stallWatchdogTimer >= 0) {
      clearTimeout(this.stallWatchdogTimer);
      this.stallWatchdogTimer = -1;
    }
  }

  private armStallWatchdog(seq: number, slotId: string, bvid: string, cid: number, storyQn: number): void {
    this.clearStallWatchdog();
    if (bvid === '' || cid <= 0) {
      return;
    }
    this.stallWatchdogTimer = setTimeout(() => {
      this.stallWatchdogTimer = -1;
      if (seq !== this.sessionSeq || !this.pageActive || this.activeSlotId !== slotId) {
        return;
      }
      const slot: StoryPlayerSlot | undefined = this.slots.get(slotId);
      if (slot === undefined || this.firstFrameReady || this.currentMs > 100 || this.playError !== '') {
        return;
      }
      // 8 秒仍未出首帧则重建干净实例并自动切换同源 MP4 直链自愈，彻底杜绝无限转圈
      void BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64)).then((mp4: string) => {
        if (seq !== this.sessionSeq || !this.pageActive || this.activeSlotId !== slotId || this.firstFrameReady) {
          return;
        }
        const curSlot: StoryPlayerSlot | undefined = this.slots.get(slotId);
        if (curSlot === undefined) {
          return;
        }
        if (mp4 !== '') {
          void curSlot.ctrl.loadDirectUrl(mp4, 0, this.pageActive, true);
        } else {
          this.isBuffering = false;
          this.playError = '加载超时，点击重试';
        }
      });
    }, 8000);
  }

  private clearPendingNextPrefetch(): void {
    this.pendingNextPrefetch = null;
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
    if (this.nextPreloadDelayTimer >= 0) {
      clearTimeout(this.nextPreloadDelayTimer);
      this.nextPreloadDelayTimer = -1;
    }
  }

  private flushPendingNextPrefetch(): void {
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
    const task: (() => void) | null = this.pendingNextPrefetch;
    this.pendingNextPrefetch = null;
    if (task !== null) {
      task();
    }
  }

  private shouldSkipNextPreload(): boolean { return storyShouldSkipNextPreload(); }

  private resolveStoryQuality(): number {
    const raw: number = this.sessionQualityOverride > 0
      ? this.sessionQualityOverride
      : PrefsStore.settings().storyQuality;
    return PlayPreloadCache.resolveDefaultQuality(raw);
  }

  private storyQualityOptions(): StoryQualityOption[] {
    const opts: StoryQualityOption[] = [{ qn: 0, label: '自动（跟随默认画质）' }];
    const candidates: number[] = this.activeAcceptQualities.length > 0
      ? this.activeAcceptQualities
      : [120, 116, 112, 80, 64, 32];
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < candidates.length; i++) {
      const q: number = candidates[i];
      if (q > 0 && !seen.has(q)) {
        seen.add(q);
        opts.push({ qn: q, label: storyQualityLabel(q) });
      }
    }
    return opts;
  }

  private applyStoryQualityChoice(qn: number): void {
    this.qualitySheetOpen = false;
    this.sessionQualityOverride = qn;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyQuality = qn;
    cfg.storyQualityMigratedV2 = true;
    PrefsStore.saveSettings(cfg);
    if (qn === 126 && !SafeArea.isDisplayDolbyVisionSupported()) {
      Toast.info('当前设备暂不支持杜比视界色彩映射，将自动降级播放');
    } else {
      Toast.info(qn > 0 ? ('竖屏画质已切换为 ' + storyQualityLabel(qn)) : '竖屏画质已设为跟随默认');
    }
    const active: StoryPlayerSlot | null = this.activeSlot();
    if (active !== null && this.pageActive) {
      const resumePos: number = this.currentMs > 800 ? this.currentMs : 0;
      void this.loadSlotMedia(active, this.isPlaying || active.wantPlay, true, resumePos);
    }
  }

  private resolveItemBvid(item: VideoCardItem): string { return storyResolveItemBvid(item); }

  /**
   * 调度下一条视频预加载：
   * - 当前条出首帧后延迟 120ms 启动下一条后台 prepared 预加载（既避免快速连划时浪费流量/解码器，又不抢占当前首帧带宽）；
   * - 弱网兜底 1.1s 释放，确保当前条慢时下一条仍能及时开始预载。
   */
  private scheduleNextPreload(idx: number, seq: number): void {
    this.clearPendingNextPrefetch();
    this.preloadWindowOpen = false;
    if (!this.pageActive || this.shouldSkipNextPreload()) {
      return;
    }
    const runPreload = (): void => {
      if (!this.pageActive || seq !== this.sessionSeq) {
        return;
      }
      if (this.nextPreloadDelayTimer >= 0) {
        clearTimeout(this.nextPreloadDelayTimer);
      }
      this.nextPreloadDelayTimer = setTimeout(() => {
        this.nextPreloadDelayTimer = -1;
        if (this.pageActive && seq === this.sessionSeq) {
          this.preloadWindowOpen = true;
          this.preloadNextSlide(idx);
        }
      }, 120);
    };
    if (this.firstFrameReady) {
      runPreload();
      return;
    }
    this.pendingNextPrefetch = runPreload;
    this.nextPrefetchFallbackTimer = setTimeout(() => {
      this.nextPrefetchFallbackTimer = -1;
      this.flushPendingNextPrefetch();
    }, 1100);
  }

  /** 一级预加载：为 idx+1 预热 playurl + 首段 RAM，并驱动其独立 AVPlayer 提前进入 prepared 状态 */
  private preloadNextSlide(idx: number): void {
    if (!this.pageActive || this.shouldSkipNextPreload()) {
      return;
    }
    const nextIdx: number = idx + 1;
    if (nextIdx < 0 || nextIdx >= this.items.length) {
      return;
    }
    const nxt: VideoCardItem = this.items[nextIdx];
    const bvid: string = this.resolveItemBvid(nxt);
    const storyQn: number = this.resolveStoryQuality();
    if (bvid !== '') {
      PlayPreloadCache.warmVideo(bvid, nxt.cid, storyQn, false, true);
    }
    const nextSlot: StoryPlayerSlot | undefined = this.slots.get(nxt.id);
    if (nextSlot !== undefined && this.effectiveSlotSurfaceId(nextSlot) !== '') {
      if (nextSlot.loadState === 'idle') {
        void this.loadSlotMedia(nextSlot, false, false);
      } else if (nextSlot.preparedReady || nextSlot.loadState === 'prepared') {
        this.prefetchLookaheadItem(idx + 2);
      }
    }
  }

  /** 二级前瞻预热（仅 Wi-Fi，待 idx+1 进入 prepared 后触发）：提前拉取 idx+2 的 playurl 与非固定首段 RAM */
  private prefetchLookaheadItem(lookaheadIdx: number): void {
    if (!this.pageActive || NetUtil.isCellular()) {
      return;
    }
    if (lookaheadIdx < 0 || lookaheadIdx >= this.items.length) {
      return;
    }
    const it: VideoCardItem = this.items[lookaheadIdx];
    const bvid: string = this.resolveItemBvid(it);
    if (bvid !== '') {
      PlayPreloadCache.warmVideo(bvid, it.cid, this.resolveStoryQuality(), false, false);
    }
  }

  private silenceAllSlots(stopping: boolean): void {
    this.slots.forEach((slot: StoryPlayerSlot) => {
      slot.wantPlay = false;
      if (slot.vrCtrl !== null) {
        slot.vrCtrl.setPaused(true);
      }
      slot.ctrl.setAvSessionEnabled(false);
      slot.ctrl.silenceAndPauseNow(stopping);
      if (!stopping && slot.loadState === 'playing') {
        slot.loadState = 'paused';
      }
    });
  }

  private releaseAllSlots(): void {
    const list: StoryPlayerSlot[] = [];
    this.slots.forEach((slot: StoryPlayerSlot) => {
      list.push(slot);
    });
    this.slots.clear();
    this.activeSlotId = '';
    for (let i = 0; i < list.length; i++) {
      const s: StoryPlayerSlot = list[i];
      s.wantPlay = false;
      s.loadSeq += 1;
      if (s.vrCtrl !== null) {
        s.vrCtrl.detach();
        s.vrCtrl = null;
      }
      s.ctrl.setAvSessionEnabled(false);
      s.ctrl.silenceAndPauseNow(true);
      void s.ctrl.release();
    }
  }

  private createSlotController(itemId: string): AvPlayerController {
    const ctrl: AvPlayerController = new AvPlayerController({
      onStateChange: (st: string) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        const isActive: boolean = this.activeSlotId === itemId;
        if (st === 'prepared') {
          slot.preparedReady = true;
          if (!slot.wantPlay) {
            slot.loadState = 'prepared';
            DiagLog.record('STORY', 'preload prepared idx=' + String(slot.idx));
            if (slot.idx === this.currentIndex + 1) {
              this.prefetchLookaheadItem(this.currentIndex + 2);
            }
          }
        } else if (st === 'playing') {
          // 硬隔离：非当前活跃滑块绝不允许后台出声或继续播放
          if (!isActive || !slot.wantPlay) {
            slot.wantPlay = false;
            slot.ctrl.setAvSessionEnabled(false);
            slot.ctrl.silenceAndPauseNow(false);
            slot.loadState = 'paused';
            return;
          }
          slot.loadState = 'playing';
          slot.preparedReady = true;
          slot.firstFrameReady = true;
          slot.errorMsg = '';
          this.bumpSlotVisualRev();
        } else if (st === 'paused' || st === 'stopped') {
          if (slot.loadState === 'playing') {
            slot.loadState = 'paused';
          }
        }

        if (!isActive) {
          return;
        }
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.clearStallWatchdog();
          this.flushPendingNextPrefetch();
        } else if (st === 'paused' || st === 'stopped') {
          this.isBuffering = false;
        } else if (st === 'prepared' && !slot.wantPlay) {
          this.isBuffering = false;
        }
      },
      onFirstFrame: () => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        slot.firstFrameReady = true;
        slot.errorMsg = '';
        this.bumpSlotVisualRev();
        if (this.activeSlotId === itemId) {
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.clearStallWatchdog();
          this.flushPendingNextPrefetch();
        }
      },
      onTimeUpdate: (ms: number) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined) {
          return;
        }
        slot.currentMs = ms;
        if (this.activeSlotId === itemId) {
          this.dmHitBridge.setTimeMs(ms);
          if (this.storyDanmakuOn && this.currentCid > 0) {
            this.ensureStoryDanmakuForMs(ms, this.sessionSeq);
          }
          // 旋转或一镜到底转场窗口内暂停 10Hz @State currentMs 刷新，避免与系统旋转动画抢占主线程；落定后自动补齐
          if (this.heroActive || this.windowRotating || SafeArea.isRotationInProgress()) {
            return;
          }
          if (!this.isSeeking && !this.isPanSeeking) {
            const nowTs: number = Date.now();
            const minGapMs: number = this.pureImmersiveMode ? 500 : (this.longPressBoosting ? 250 : 0);
            if (minGapMs <= 0 || (nowTs - this.lastUiTimeSyncTs) >= minGapMs) {
              this.lastUiTimeSyncTs = nowTs;
              this.currentMs = ms;
            }
          }
        }
      },
      onDuration: (durMs: number) => {
        if (durMs <= 0) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.durationMs = durMs;
        }
        if (this.activeSlotId === itemId) {
          this.durationMs = durMs;
        }
      },
      onBuffering: (buf: boolean) => {
        if (this.activeSlotId === itemId) {
          this.isBuffering = buf;
        }
      },
      onCompleted: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined && !slot.wantPlay) {
          return;
        }
        this.reportActiveStoryHeartbeat(true);
        if (this.currentIndex + 1 < this.items.length) {
          const nextIdx: number = this.currentIndex + 1;
          if (this.appBackgrounded) {
            this.swiperCtrl.changeIndex(nextIdx, false);
            this.activateSlide(nextIdx, false);
          } else {
            this.swiperCtrl.showNext();
          }
        } else if (slot !== undefined) {
          slot.ctrl.seekTo(0);
          slot.ctrl.play();
        }
      },
      onError: (msg: string) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive) {
          return;
        }
        const errText: string = msg !== '' ? msg : '视频流加载失败';
        slot.loadState = 'error';
        slot.preparedReady = false;
        slot.errorMsg = errText;
        if (this.activeSlotId === itemId) {
          this.clearStallWatchdog();
          this.isBuffering = false;
          this.isPlaying = false;
          this.playError = errText;
        }
      },
      onVideoSize: (w: number, h: number) => {
        if (w <= 0 || h <= 0) {
          return;
        }
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.videoW = w;
          slot.videoH = h;
          this.bumpSlotVisualRev();
        }
        if (this.activeSlotId === itemId) {
          this.videoW = w;
          this.videoH = h;
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        const allow: boolean = isHdr && PrefsStore.settings().hdrPlayEnabled;
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.isHdr = allow;
        }
        if (this.activeSlotId === itemId) {
          this.applyActiveHdr(allow);
        }
      },
      onRefreshStream: async (resumeMs: number): Promise<boolean> => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot === undefined || !this.pageActive || this.activeSlotId !== itemId || !slot.wantPlay) {
          return false;
        }
        const bvid: string = slot.bvid;
        const cid: number = slot.cid;
        if (bvid === '' || cid <= 0) {
          return false;
        }
        const loadSeq: number = slot.loadSeq;
        const storyQn: number = this.resolveStoryQuality();
        const freshStream: PlayStreamBundle | null = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
        if (!this.pageActive || this.activeSlotId !== itemId || this.slots.get(itemId) !== slot ||
          slot.loadSeq !== loadSeq || !slot.wantPlay) {
          return false;
        }
        const latestPos: number = this.currentMs > 0 ? this.currentMs : resumeMs;
        if (freshStream !== null && (freshStream.dashVideos.length > 0 || freshStream.durlFallbackUrl !== '')) {
          const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64));
          await slot.ctrl.playBundle(
            freshStream,
            storyQn,
            freshStream.durlFallbackUrl,
            latestPos,
            true,
            false,
            false,
            false,
            mp4Resolver,
            true,
            true
          );
          return true;
        }
        const freshMp4: string = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64));
        if (this.pageActive && this.activeSlotId === itemId && this.slots.get(itemId) === slot &&
          slot.loadSeq === loadSeq && slot.wantPlay && freshMp4 !== '') {
          await slot.ctrl.loadDirectUrl(freshMp4, latestPos, true, true);
          return true;
        }
        return false;
      },
      onExternalSeek: (targetMs: number) => {
        const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
        if (slot !== undefined) {
          slot.currentMs = targetMs;
        }
        if (this.activeSlotId === itemId) {
          this.currentMs = targetMs;
          this.dmHitBridge.setTimeMs(targetMs);
          this.danmakuSeekRev += 1;
          if (this.storyDanmakuOn && this.currentCid > 0) {
            this.ensureStoryDanmakuForMs(targetMs, this.sessionSeq);
          }
        }
      },
      onPlayNext: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        if (this.currentIndex + 1 < this.items.length) {
          const nextIdx: number = this.currentIndex + 1;
          this.swiperCtrl.changeIndex(nextIdx, !this.appBackgrounded);
          if (this.appBackgrounded) {
            this.activateSlide(nextIdx, false);
          }
        } else {
          void this.loadMoreFeed(this.storyEntrySeedAid, this.storyEntrySeedBvid, false);
          Toast.info('正在加载更多视频');
        }
      },
      onPlayPrevious: () => {
        if (this.activeSlotId !== itemId || !this.pageActive) {
          return;
        }
        if (this.currentIndex > 0) {
          const prevIdx: number = this.currentIndex - 1;
          this.swiperCtrl.changeIndex(prevIdx, !this.appBackgrounded);
          if (this.appBackgrounded) {
            this.activateSlide(prevIdx, false);
          }
        } else {
          const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
          if (slot !== undefined) {
            slot.currentMs = 0;
            this.currentMs = 0;
            this.dmHitBridge.setTimeMs(0);
            this.danmakuSeekRev += 1;
            slot.ctrl.seekTo(0);
            slot.ctrl.syncExternalSeekPosition(0);
          }
        }
      }
    });
    ctrl.setCompactBufferMode(true);
    ctrl.setAvSessionEnabled(false);
    return ctrl;
  }

  private clearVrFovHudTimer(): void {
    if (this.vrFovHudTimer >= 0) {
      clearTimeout(this.vrFovHudTimer);
      this.vrFovHudTimer = -1;
    }
  }

  private showVrFovHud(keepOpen: boolean): void {
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = true;
    if (!keepOpen) {
      this.vrFovHudTimer = setTimeout(() => {
        this.vrFovHudTimer = -1;
        this.vrFovHudVisible = false;
      }, 900);
    }
  }

  private isSlideVrActive(itemId: string, _rev: number): boolean {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot !== undefined) {
      return slot.vrActive;
    }
    const item: VideoCardItem | null = this.findItemById(itemId);
    return item !== null && item.is360 === true;
  }

  private effectiveSlotSurfaceId(slot: StoryPlayerSlot): string { return storyEffectiveSlotSurfaceId(slot); }

  private syncActiveVrUiFromSlot(slot: StoryPlayerSlot | null): void {
    if (slot === null) {
      this.activeSlideIsVr = false;
      this.activeSlideVrOn = false;
      this.vrDragLocked = false;
      this.vrFovHudVisible = false;
      return;
    }
    this.activeSlideIsVr = slot.is360;
    this.activeSlideVrOn = slot.vrActive;
    if (!slot.vrActive) {
      this.vrDragLocked = false;
      this.vrFovHudVisible = false;
    } else if (slot.vrCtrl !== null) {
      this.vrProjectionMode = slot.vrCtrl.getProjectionMode();
      this.vrFovDeg = Math.round(slot.vrCtrl.getFovDeg());
    }
  }

  private markSlotAsVr(slot: StoryPlayerSlot): void {
    slot.is360 = true;
    slot.is360Checked = true;
    const isActive: boolean = this.activeSlotId === slot.itemId;
    if (isActive) {
      this.activeSlideIsVr = true;
    }
    if (!slot.vrActive && !slot.vrUserDisabled && isActive) {
      this.enableVrForSlot(slot, true);
    }
  }

  private enableVrForSlot(slot: StoryPlayerSlot, autoTriggered: boolean): void {
    if (!slot.vrActive && slot.surfaceId !== '') {
      slot.ctrl.markSurfaceDetached(slot.surfaceId);
    }
    slot.vrActive = true;
    slot.vrUserDisabled = false;
    this.bumpSlotVisualRev();
    if (this.activeSlotId === slot.itemId) {
      this.activeSlideVrOn = true;
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      if (autoTriggered) {
        if (!this.vrAutoToastIds.has(slot.itemId)) {
          this.vrAutoToastIds.add(slot.itemId);
          Toast.info('已开启 360° 全景视角，横滑或转动手机环顾');
        }
      } else {
        Haptics.tick();
        Toast.ok('已开启 360° 全景视角');
      }
    }
  }

  private disableVrForSlot(slot: StoryPlayerSlot, userManual: boolean): void {
    if (userManual) {
      slot.vrUserDisabled = true;
    }
    slot.vrActive = false;
    const oldVrSid: string = slot.vrVideoSurfaceId;
    slot.vrVideoSurfaceId = '';
    if (slot.vrCtrl !== null) {
      slot.vrCtrl.detach();
      slot.vrCtrl = null;
    }
    if (oldVrSid !== '') {
      slot.ctrl.markSurfaceDetached(oldVrSid);
    }
    this.bumpSlotVisualRev();
    if (this.activeSlotId === slot.itemId) {
      this.activeSlideVrOn = false;
      this.vrDragLocked = false;
      this.vrFovHudVisible = false;
      if (userManual) {
        Haptics.tick();
        Toast.info('已切换为普通平面画面');
      }
    }
  }

  private toggleCurrentVrMode(): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      return;
    }
    if (slot.vrActive) {
      this.disableVrForSlot(slot, true);
    } else {
      this.enableVrForSlot(slot, false);
    }
  }

  private toggleCurrentVrGyro(): void {
    const next: boolean = !this.vrGyroOn;
    this.vrGyroOn = next;
    Haptics.tick();
    const slot: StoryPlayerSlot | null = this.activeSlot();
    const ok: boolean = (slot !== null && slot.vrCtrl !== null) ? slot.vrCtrl.setGyroEnabled(next) : next;
    if (!next) {
      Toast.info('已关闭陀螺仪');
    } else if (!ok) {
      Toast.info('当前设备不支持陀螺仪，可拖曳旋转视角');
    } else {
      Toast.info('已开启陀螺仪体感视角');
    }
  }

  private recenterCurrentVr(): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null || slot.vrCtrl === null) {
      return;
    }
    Haptics.tick();
    slot.vrCtrl.recenterAnimated();
    this.vrFovDeg = VR_FOV_DEFAULT;
    Toast.info('已回正全景视角');
  }

  private setCurrentVrProjection(mode: number): void {
    const slot: StoryPlayerSlot | null = this.activeSlot();
    this.vrProjectionMode = mode;
    if (slot !== null && slot.vrCtrl !== null) {
      slot.vrCtrl.setProjectionMode(mode);
    }
    Haptics.tick();
    Toast.info('全景视图：' + vrProjectionLabel(mode));
  }

  private toggleVrDragLock(): void {
    if (!this.activeSlideVrOn) {
      return;
    }
    this.vrDragLocked = !this.vrDragLocked;
    Haptics.tick();
    Toast.info(this.vrDragLocked ? '已锁定上下切屏，可单指 360° 全向自由拖曳' : '已恢复上下滑切换视频');
  }

  private handleSlideSurfaceLoaded(idx: number, itemId: string, surfaceId: string): void {
    if (!this.pageActive || surfaceId === '') {
      return;
    }
    const item: VideoCardItem | null = (idx >= 0 && idx < this.items.length && this.items[idx].id === itemId)
      ? this.items[idx]
      : this.findItemById(itemId);
    const resolvedIdx: number = item !== null ? this.findIndexById(itemId, idx) : idx;
    let slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot !== undefined) {
      slot.idx = resolvedIdx;
      slot.surfaceId = surfaceId;
      if (slot.vrActive) {
        return;
      }
      if (this.activeSlotId === itemId && slot.wantPlay) {
        const curSt: string = slot.ctrl.getState();
        if (curSt === 'playing' || curSt === 'paused' || curSt === 'prepared') {
          slot.ctrl.updateSurface(surfaceId);
          void slot.ctrl.handleForegroundReturn(surfaceId);
          return;
        }
      }
      void slot.ctrl.init(surfaceId);
    } else {
      const initW: number = (item !== null && item.width !== undefined && item.width > 0) ? item.width : 9;
      const initH: number = (item !== null && item.height !== undefined && item.height > 0) ? item.height : 16;
      const itemIs360: boolean = item !== null && item.is360 === true;
      const ctrl: AvPlayerController = this.createSlotController(itemId);
      slot = {
        itemId: itemId,
        idx: resolvedIdx,
        surfaceId: surfaceId,
        ctrl: ctrl,
        loadSeq: 0,
        loadState: 'idle',
        wantPlay: false,
        firstFrameReady: false,
        preparedReady: false,
        isHdr: false,
        bvid: item !== null ? this.resolveItemBvid(item) : '',
        cid: item !== null ? item.cid : 0,
        videoW: initW,
        videoH: initH,
        durationMs: item !== null ? item.duration * 1000 : 0,
        currentMs: 0,
        currentQuality: 0,
        acceptQualities: [],
        errorMsg: '',
        is360: itemIs360,
        is360Checked: itemIs360,
        vrActive: false,
        vrUserDisabled: false,
        vrVideoSurfaceId: '',
        vrCtrl: null
      };
      this.slots.set(itemId, slot);
      void ctrl.init(surfaceId);
    }

    if (resolvedIdx === this.currentIndex) {
      this.activateSlide(resolvedIdx, false);
    } else if (resolvedIdx === this.currentIndex + 1 && this.preloadWindowOpen) {
      this.preloadNextSlide(this.currentIndex);
    }
  }

  private handleSlideVrSurfaceLoaded(idx: number, itemId: string, videoSurfaceId: string, vrCtrl: VrController): void {
    if (!this.pageActive || videoSurfaceId === '') {
      return;
    }
    const item: VideoCardItem | null = (idx >= 0 && idx < this.items.length && this.items[idx].id === itemId)
      ? this.items[idx]
      : this.findItemById(itemId);
    const resolvedIdx: number = item !== null ? this.findIndexById(itemId, idx) : idx;
    let slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      const initW: number = (item !== null && item.width !== undefined && item.width > 0) ? item.width : 9;
      const initH: number = (item !== null && item.height !== undefined && item.height > 0) ? item.height : 16;
      const ctrl: AvPlayerController = this.createSlotController(itemId);
      slot = {
        itemId: itemId,
        idx: resolvedIdx,
        surfaceId: '',
        ctrl: ctrl,
        loadSeq: 0,
        loadState: 'idle',
        wantPlay: false,
        firstFrameReady: false,
        preparedReady: false,
        isHdr: false,
        bvid: item !== null ? this.resolveItemBvid(item) : '',
        cid: item !== null ? item.cid : 0,
        videoW: initW,
        videoH: initH,
        durationMs: item !== null ? item.duration * 1000 : 0,
        currentMs: 0,
        currentQuality: 0,
        acceptQualities: [],
        errorMsg: '',
        is360: true,
        is360Checked: true,
        vrActive: true,
        vrUserDisabled: false,
        vrVideoSurfaceId: videoSurfaceId,
        vrCtrl: vrCtrl
      };
      this.slots.set(itemId, slot);
    } else {
      slot.idx = resolvedIdx;
      slot.vrActive = true;
      slot.vrVideoSurfaceId = videoSurfaceId;
      slot.vrCtrl = vrCtrl;
    }

    const isActive: boolean = this.activeSlotId === itemId || resolvedIdx === this.currentIndex;
    vrCtrl.setProjectionMode(this.vrProjectionMode);
    vrCtrl.setGyroEnabled(this.vrGyroOn);
    vrCtrl.setPaused(!isActive || this.appBackgrounded);

    if (isActive && slot.wantPlay) {
      const curSt: string = slot.ctrl.getState();
      if (curSt === 'playing' || curSt === 'paused' || curSt === 'prepared') {
        slot.ctrl.updateSurface(videoSurfaceId);
        void slot.ctrl.handleForegroundReturn(videoSurfaceId);
        this.syncActiveVrUiFromSlot(slot);
        return;
      }
    }
    void slot.ctrl.init(videoSurfaceId);
    if (resolvedIdx === this.currentIndex) {
      this.activateSlide(resolvedIdx, false);
    } else if (resolvedIdx === this.currentIndex + 1 && this.preloadWindowOpen) {
      this.preloadNextSlide(this.currentIndex);
    }
  }

  private handleNormalSurfaceDetached(itemId: string, oldSid: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    const sid: string = oldSid !== '' ? oldSid : slot.surfaceId;
    if (sid !== '' && slot.surfaceId === sid) {
      slot.surfaceId = '';
    }
    if (sid !== '' && !slot.vrActive) {
      slot.ctrl.markSurfaceDetached(sid);
    }
  }

  private handleVrSurfaceDetached(itemId: string, oldVideoSid: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    if (oldVideoSid !== '' && slot.vrVideoSurfaceId === oldVideoSid) {
      slot.vrVideoSurfaceId = '';
    }
    if (oldVideoSid !== '') {
      slot.ctrl.markSurfaceDetached(oldVideoSid);
    }
  }

  private handleSlideVrInitFailed(itemId: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    Toast.info('当前设备暂不支持全景渲染，已回退普通画面');
    this.disableVrForSlot(slot, false);
  }

  private handleSlideDisappeared(itemId: string): void {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return;
    }
    // 开启后台播放或切回前台自动续播且当前活跃滑块退后台时，仅解绑旧 Surface 引用而保留播放器实例，切回前台无缝续播不重头开始
    const bgCfg: AppSettings = PrefsStore.settings();
    if ((this.appBackgrounded || AvPlayerController.isAppInBackground()) &&
      (bgCfg.bgPlay || bgCfg.autoResumeOnForeground) && this.activeSlotId === itemId && !this.pageDisposed) {
      const oldSid: string = this.effectiveSlotSurfaceId(slot);
      slot.surfaceId = '';
      slot.vrVideoSurfaceId = '';
      if (slot.vrCtrl !== null) {
        slot.vrCtrl.detach();
        slot.vrCtrl = null;
      }
      slot.ctrl.markSurfaceDetached(oldSid);
      return;
    }
    this.slots.delete(itemId);
    if (this.activeSlotId === itemId) {
      this.activeSlotId = '';
      this.syncActiveVrUiFromSlot(null);
    }
    slot.wantPlay = false;
    slot.loadSeq += 1;
    if (slot.vrCtrl !== null) {
      slot.vrCtrl.detach();
      slot.vrCtrl = null;
    }
    slot.ctrl.setAvSessionEnabled(false);
    slot.ctrl.silenceAndPauseNow(true);
    void slot.ctrl.release();
  }

  private findItemById(itemId: string): VideoCardItem | null {
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === itemId) {
        return this.items[i];
      }
    }
    return null;
  }

  private findIndexById(itemId: string, hintIdx: number): number {
    if (hintIdx >= 0 && hintIdx < this.items.length && this.items[hintIdx].id === itemId) {
      return hintIdx;
    }
    for (let i = 0; i < this.items.length; i++) {
      if (this.items[i].id === itemId) {
        return i;
      }
    }
    return hintIdx;
  }

  private resolveSlideAspectMode(item: VideoCardItem, _rev: number): string {
    if (this.storyManualFillOverride) {
      return this.storyFillMode ? 'fill' : 'fit';
    }
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    let vw: number = 9;
    let vh: number = 16;
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      vw = slot.videoW;
      vh = slot.videoH;
    } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      vw = item.width;
      vh = item.height;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const isPort: boolean = vh > vw * 1.05;
    const raw: string = isPort ? cfg.portraitAspectRatio : cfg.landscapeAspectRatio;
    if (raw === 'fit' || raw === 'fill' || raw === 'stretch' || raw === '16:9' || raw === '4:3' || raw === '1:1') {
      return raw;
    }
    return 'fit';
  }

  private slideCoverFit(item: VideoCardItem, rev: number): ImageFit {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    if (mode === 'fill') {
      return ImageFit.Cover;
    }
    if (mode === 'stretch') {
      return ImageFit.Fill;
    }
    return ImageFit.Contain;
  }

  private slideRenderBox(item: VideoCardItem, _rev: number): VideoRenderBox {
    const slot: StoryPlayerSlot | undefined = this.slots.get(item.id);
    let vw: number = 9;
    let vh: number = 16;
    if (slot !== undefined && slot.videoW > 0 && slot.videoH > 0) {
      vw = slot.videoW;
      vh = slot.videoH;
    } else if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      vw = item.width;
      vh = item.height;
    }
    const mode: string = this.resolveSlideAspectMode(item, _rev);
    return computeVideoRenderBox(this.stageW, this.stageH, vw, vh, mode);
  }

  /**
   * 竖屏 Story 画面纵向视觉上移量（对齐官方 Story 光学居中布局）：
   * - 将非满高视频（16:9 / 4:3 / 1:1 及高长宽比手机上的 9:16）移至顶部返回栏与底部信息/进度/弹幕栏之间的视觉安全区中点，
   *   收缩顶部多余黑边并避免底部文案、进度条与右侧互动按钮挤压遮挡画面；
   * - 严格限制上移后画面顶部不侵入状态栏安全区（topInset），并受舞台高度 11% 上限约束，兼顾平板、折叠屏与分屏小窗；
   * - 双指捏合切入全屏铺满模式（storyFillMode）或视频本身已占满舞台高度时自动归零，零裁切零拉伸。
   */
  private setPureImmersiveMode(on: boolean, fromGesture: boolean = false): void {
    if (this.pureImmersiveMode === on) {
      return;
    }
    if (fromGesture) {
      Haptics.confirm();
    } else {
      Haptics.tick();
    }
    this.pureImmersiveMode = on;
    if (on) {
      this.commentSheetOpen = false;
      this.favSheetOpen = false;
      this.flushStoryFavSelectionOnDismiss();
      this.dmComposeOpen = false;
      this.dmSettingsSheetOpen = false;
      this.qualitySheetOpen = false;
      SafeArea.enterImmersiveBars(this.immersiveBarToken);
      Toast.info(this.storyTwoFingerImmersive
        ? '纯净沉浸模式：双指长按、暂停或按返回键退出'
        : '纯净沉浸模式：暂停或按返回键退出');
    } else {
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      Toast.info('已退出纯净沉浸模式');
    }
  }

  private slideShiftUp(item: VideoCardItem, rev: number): number {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    if (mode === 'fill' || mode === 'stretch' || this.pureImmersiveMode || this.isSlideVrActive(item.id, rev) || !Number.isFinite(this.stageH) || this.stageH <= 100) {
      return 0;
    }
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    const slack: number = this.stageH - box.h;
    if (slack <= 2) {
      return 0;
    }
    const halfSlack: number = slack * 0.5;
    const topSafeMin: number = Math.max(0, Number.isFinite(this.topInset) ? this.topInset : 0);
    const maxShiftUp: number = Math.max(0, halfSlack - topSafeMin);
    if (maxShiftUp <= 0) {
      return 0;
    }
    // 顶部返回键底边约 topInset + 38，底部信息区 + 合并单排发弹幕与进度条约 bottomInset + 156
    const topReserve: number = topSafeMin + 40;
    const bottomSafe: number = Math.max(0, Number.isFinite(this.bottomInset) ? this.bottomInset : 0);
    const bottomReserve: number = bottomSafe + 156;
    const rawShiftUp: number = (bottomReserve - topReserve) * 0.5;
    if (rawShiftUp <= 0) {
      return 0;
    }
    const capByStage: number = this.stageH * 0.11;
    return Math.floor(Math.min(rawShiftUp, maxShiftUp, capByStage));
  }

  private slideCenterY(item: VideoCardItem, rev: number): Length {
    const shiftUp: number = this.slideShiftUp(item, rev);
    if (shiftUp <= 0 || !Number.isFinite(this.stageH) || this.stageH <= 100) {
      return '50%';
    }
    return this.stageH * 0.5 - shiftUp;
  }

  private currentSlideShiftUp(): number {
    const cur: VideoCardItem | null = this.currentItem();
    if (cur === null) {
      return 0;
    }
    return this.slideShiftUp(cur, this.slotVisualRev);
  }

  /** 计算单条视频画面底边距离舞台底部的黑边高度（用于确保竖屏互动组件完全落在视频画面内，杜绝详情键一半视频一半黑边） */
  private slideVideoBottomGap(item: VideoCardItem, rev: number): number {
    const mode: string = this.resolveSlideAspectMode(item, rev);
    if (mode === 'fill' || mode === 'stretch' || this.isSlideVrActive(item.id, rev) || !Number.isFinite(this.stageH) || this.stageH <= 100) {
      return 0;
    }
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    const slack: number = Math.max(0, this.stageH - box.h);
    if (slack <= 2) {
      return 0;
    }
    const shiftUp: number = this.slideShiftUp(item, rev);
    return Math.max(0, slack * 0.5 + shiftUp);
  }

  private storyOrbSize(): number {
    return this.isUltraShortStoryViewport() ? 32 : (this.isCompactStoryViewport() ? 36 : 40);
  }

  private storyRailItemSpace(): number {
    return this.isUltraShortStoryViewport() ? 5 : (this.isCompactStoryViewport() ? 7 : 10);
  }

  private storyRailEstimatedHeight(): number {
    if (this.isUltraShortStoryViewport()) {
      return 162;
    }
    if (this.isCompactStoryViewport()) {
      return 232;
    }
    return 264;
  }

  private storyRailHostWidth(): number {
    return this.storyOrbSize() + 24;
  }

  private storyRailHostHeight(): number {
    return this.storyRailEstimatedHeight() + 24;
  }

  private useNativeStoryRailGlass(idx: number): boolean {
    return Mat.useNativeGlass(this.hdsOn, true, this.materialQuality) && Math.abs(idx - this.currentIndex) <= 1;
  }

  /** 是否启用 Story 顶部/画面控制按钮沉浸光感（默认关闭即原始黑色模糊，受「播放画面控制按钮样式」统一控制） */
  private isStoryControlsImmersiveActive(): boolean {
    return this.glassStrength >= 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private useNativeStoryCtrlGlass(): boolean {
    return this.isStoryControlsImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private storyTopCtrlHostHeight(): number {
    return (this.activeSlideVrOn && !this.pureImmersiveMode) ? 94 : 58;
  }

  /**
   * 竖屏互动栏（点赞、评论、收藏、详情）整体距底视觉抬升高度：
   * - 默认稳定锚定在底部拇指舒适区（与左下角作者/标题信息区齐平，脱离底排发弹幕与进度条遮挡）；
   * - 仅当竖屏高画面（9:16 等，高度占舞台 ≥68% 且高宽比 ≥1.15）底边恰好切过最下方详情键时，
   *   才在有限范围（≤44vp）内微幅上移以避开「一半视频一半黑边」割裂；
   * - 4:3 / 1:1 / 3:4 / 16:9 等非满屏画面严禁跟随视频底边大幅上移至屏幕中上部，避免按钮漂移错位与遮挡字幕。
   */
  private storyActionRailBottomOffset(item: VideoCardItem, rev: number): number {
    const padBottom: number = this.isCompactStoryViewport() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 8);
    const colSpace: number = this.isUltraShortStoryViewport() ? 4 : 6;
    const baseBottom: number = padBottom + 32 + colSpace;
    const baseLift: number = this.isUltraShortStoryViewport() ? 14 : (this.isCompactStoryViewport() ? 24 : 36);
    const minBottom: number = baseBottom + baseLift;
    if (!Number.isFinite(this.stageH) || this.stageH <= 100) {
      return minBottom;
    }
    const topSafeEnd: number = Math.max(0, Number.isFinite(this.topInset) ? this.topInset : 0) + 56;
    const railH: number = this.storyRailEstimatedHeight();
    const maxBottom: number = Math.max(minBottom, Math.floor(this.stageH - topSafeEnd - railH));
    const box: VideoRenderBox = this.slideRenderBox(item, rev);
    const videoBottomGap: number = this.slideVideoBottomGap(item, rev);
    if (videoBottomGap <= 2) {
      return Math.min(maxBottom, minBottom);
    }
    // 仅针对近满屏竖屏视频（如 20:9 屏播放 9:16）在底边刚好切过详情键的小区间内微幅避缝，严禁将横屏/方屏/4:3/3:4 抬至画面中上部
    const isTallPortraitFrame: boolean = box.h >= railH + 8 &&
      box.h >= this.stageH * 0.68 &&
      box.w > 0 &&
      box.h >= box.w * 1.15;
    const maxSeamLiftBand: number = this.isCompactStoryViewport() ? 28 : 44;
    if (isTallPortraitFrame && videoBottomGap > (minBottom - 6) && videoBottomGap <= (minBottom + maxSeamLiftBand)) {
      const seamClearBottom: number = Math.ceil(videoBottomGap + 12);
      return Math.min(maxBottom, Math.max(minBottom, seamClearBottom));
    }
    // 16:9 / 4:3 等横屏画面底部黑区足以完整容纳互动栏时，自然落在画面下方避免点赞按钮切到画面底边
    if (videoBottomGap >= (baseBottom + railH + 6)) {
      const belowVideoBottom: number = Math.max(baseBottom + 4, Math.min(minBottom, Math.floor(videoBottomGap - railH - 10)));
      return Math.min(maxBottom, belowVideoBottom);
    }
    return Math.min(maxBottom, minBottom);
  }

  private isSlideFrameVisible(itemId: string, idx: number, _rev: number): boolean {
    const slot: StoryPlayerSlot | undefined = this.slots.get(itemId);
    if (slot === undefined) {
      return false;
    }
    if (idx === this.currentIndex) {
      return this.firstFrameReady || slot.firstFrameReady;
    }
    return slot.firstFrameReady;
  }

  private async loadSlotMedia(
    slot: StoryPlayerSlot,
    autoPlay: boolean,
    forceFresh: boolean,
    resumeMs: number = 0
  ): Promise<void> {
    if (!this.pageActive || this.effectiveSlotSurfaceId(slot) === '' || this.slots.get(slot.itemId) !== slot) {
      return;
    }
    const item: VideoCardItem | null = (slot.idx >= 0 && slot.idx < this.items.length && this.items[slot.idx].id === slot.itemId)
      ? this.items[slot.idx]
      : this.findItemById(slot.itemId);
    if (item === null) {
      return;
    }
    const seq: number = ++slot.loadSeq;
    const activeSessionSeq: number = this.sessionSeq;
    slot.wantPlay = autoPlay;
    slot.loadState = 'loading';
    slot.preparedReady = false;
    slot.firstFrameReady = false;
    slot.errorMsg = '';
    slot.currentMs = resumeMs;
    slot.ctrl.abortCurrentLoad();
    void slot.ctrl.init(this.effectiveSlotSurfaceId(slot));

    const cfg: AppSettings = PrefsStore.settings();
    const storyQn: number = this.resolveStoryQuality();
    let bvid: string = slot.bvid !== '' ? slot.bvid : this.resolveItemBvid(item);
    let cid: number = slot.cid > 0 ? slot.cid : item.cid;

    const warm: WarmVideoEntry | null = (!forceFresh && bvid !== '') ? PlayPreloadCache.take(bvid, cid) : null;
    let stream: PlayStreamBundle | null = null;
    let prewarmedMp4: string = '';

    if (warm !== null) {
      if (warm.detailTask !== null && (this.slideOwnerFace(item, this.itemMetaRev) === '' || this.slideViewCount(item, this.itemMetaRev) <= 0)) {
        this.ensureSlideMeta(item, warm.detailTask);
      }
      if (cid <= 0 && warm.detailTask !== null) {
        const wd: VideoDetailModel | null = await warm.detailTask;
        if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
          return;
        }
        if (wd !== null) {
          this.applyDetailMetaToItem(item, wd);
          bvid = wd.bvid !== '' ? wd.bvid : bvid;
          cid = wd.cid;
          if (wd.width !== undefined && wd.width > 0 && wd.height !== undefined && wd.height > 0) {
            slot.videoW = wd.width;
            slot.videoH = wd.height;
            this.bumpSlotVisualRev();
          }
          if (wd.duration > 0) {
            slot.durationMs = wd.duration * 1000;
          }
          slot.is360Checked = true;
          if (wd.is360 === true) {
            this.markSlotAsVr(slot);
          }
        }
      }
      stream = await warm.streamTask;
      if (cfg.playerEngine === 'direct_mp4' && warm.mp4Task !== null) {
        prewarmedMp4 = await warm.mp4Task;
      }
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
    }

    if (bvid === '' || cid <= 0) {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid !== '' ? bvid : String(item.aid));
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
      if (detail !== null) {
        this.applyDetailMetaToItem(item, detail);
        bvid = detail.bvid;
        cid = detail.cid;
        if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
          slot.videoW = detail.width;
          slot.videoH = detail.height;
          this.bumpSlotVisualRev();
        }
        if (detail.duration > 0) {
          slot.durationMs = detail.duration * 1000;
        }
        slot.is360Checked = true;
        if (detail.is360 === true) {
          this.markSlotAsVr(slot);
        }
      }
    }

    if (bvid === '' || cid <= 0) {
      slot.loadState = 'error';
      slot.errorMsg = '无法获取该视频播放参数';
      if (this.activeSlotId === slot.itemId) {
        this.isBuffering = false;
        this.playError = slot.errorMsg;
      }
      return;
    }

    slot.bvid = bvid;
    slot.cid = cid;
    // 若当前条尚未核验是否 360° 全景视频（如由 feed 直出 cid 跳过 fetchDetail），并发异步核验，绝不阻塞首帧起播
    if (!slot.is360Checked && bvid !== '') {
      slot.is360Checked = true;
      const probeSlot: StoryPlayerSlot = slot;
      const probeSeq: number = seq;
      void BiliVideoApi.fetchDetail(bvid).then((d: VideoDetailModel | null) => {
        if (!this.pageActive || probeSeq !== probeSlot.loadSeq || this.slots.get(probeSlot.itemId) !== probeSlot) {
          return;
        }
        if (d !== null) {
          this.applyDetailMetaToItem(item, d);
          if (d.is360 === true) {
            this.markSlotAsVr(probeSlot);
          }
        }
      });
    } else if (slot.is360 && !slot.vrActive && !slot.vrUserDisabled && this.activeSlotId === slot.itemId) {
      this.enableVrForSlot(slot, true);
    }
    if (this.activeSlotId === slot.itemId) {
      this.currentCid = cid;
      this.videoW = slot.videoW;
      this.videoH = slot.videoH;
      if (slot.durationMs > 0) {
        this.durationMs = slot.durationMs;
      }
      if (this.storyDanmakuOn && this.danmakus.length === 0) {
        void this.loadDanmakuFor(cid, this.sessionSeq);
      }
    }

    if (stream === null) {
      stream = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
    }
    if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
      return;
    }

    // 优先采用 DASH 视频流真实宽高，确保横屏视频绝不被错误裁成 9:16 竖屏拉伸
    if (stream !== null && stream.dashVideos.length > 0) {
      const tr = stream.dashVideos[0];
      if (tr.width > 0 && tr.height > 0) {
        slot.videoW = tr.width;
        slot.videoH = tr.height;
        this.bumpSlotVisualRev();
        if (this.activeSlotId === slot.itemId) {
          this.videoW = tr.width;
          this.videoH = tr.height;
        }
      }
    }

    const isActiveNow: boolean = this.activeSlotId === slot.itemId;
    const isNextNow: boolean = slot.idx === this.currentIndex + 1;
    // 若加载期间用户已快速滑走，既不是当前条也不是下一条，则直接中止免浪费解码资源
    if (!isActiveNow && !isNextNow) {
      slot.wantPlay = false;
      slot.loadState = 'idle';
      return;
    }

    const shouldPlayNow: boolean = this.pageActive && isActiveNow && slot.wantPlay;
    const directMp4: string = prewarmedMp4 !== '' ? prewarmedMp4 : (stream !== null ? stream.durlFallbackUrl : '');
    const resolvedBvid: string = bvid;
    const resolvedCid: number = cid;
    const mp4FallbackResolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));

    slot.ctrl.setAvSessionEnabled(isActiveNow);
    slot.ctrl.setMetadata(item.title, item.ownerName, item.cover, slot.durationMs);
    if (shouldPlayNow) {
      slot.ctrl.setSpeed(this.playbackSpeed);
      this.playError = '';
      this.isBuffering = true;
      this.armStallWatchdog(isActiveNow ? this.sessionSeq : activeSessionSeq, slot.itemId, resolvedBvid, resolvedCid, storyQn);
    }

    if (stream !== null && (stream.dashVideos.length > 0 || directMp4 !== '')) {
      slot.acceptQualities = stream.acceptQuality.slice();
      const pickedTrack: VideoStreamTrack | null = await slot.ctrl.playBundle(
        stream,
        storyQn,
        directMp4,
        resumeMs,
        shouldPlayNow,
        false,
        false,
        storyQn > 32,
        mp4FallbackResolver,
        forceFresh
      );
      slot.currentQuality = pickedTrack !== null ? pickedTrack.id : (stream.quality > 0 ? stream.quality : storyQn);
      if (this.activeSlotId === slot.itemId) {
        this.activeQuality = slot.currentQuality;
        this.activeAcceptQualities = slot.acceptQualities.slice();
      }
    } else {
      const fbMp4: string = directMp4 !== ''
        ? directMp4
        : await BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));
      if (!this.pageActive || seq !== slot.loadSeq || this.slots.get(slot.itemId) !== slot) {
        return;
      }
      const playAfterFb: boolean = this.pageActive && this.activeSlotId === slot.itemId && slot.wantPlay;
      if (fbMp4 !== '') {
        slot.currentQuality = Math.min(storyQn, 64);
        if (this.activeSlotId === slot.itemId) {
          this.activeQuality = slot.currentQuality;
        }
        await slot.ctrl.loadDirectUrl(fbMp4, resumeMs, playAfterFb, forceFresh);
      } else {
        slot.loadState = 'error';
        slot.errorMsg = '未能解析到可播放地址';
        if (this.activeSlotId === slot.itemId) {
          this.clearStallWatchdog();
          this.isBuffering = false;
          this.playError = slot.errorMsg;
        }
      }
    }
  }

  /**
   * 切换/激活指定索引的 Story 视频（由 onAnimationStart 动效起手瞬间预接力触发）：
   * 1. 若目标槽位已后台 prepared 或刚划回的 paused，0ms 瞬切 play() 免去 reset/prepare；
   * 2. 若目标槽位仍在后台预载中，原地晋升 wantPlay = true，无缝衔接不重复请求；
   * 3. 未命中或手动重试则干净走冷加载；同时调度新 idx+1 预加载与提前补流。
   */
  private markStoryItemSeen(item: VideoCardItem | null): void { storyMarkItemSeen(item); }

  private reportActiveStoryHeartbeat(completed: boolean = false): void {
    const departingItem: VideoCardItem | null = this.currentItem();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const cfg: AppSettings = PrefsStore.settings();
    const incognito: boolean = cfg.incognitoMode;
    const bvid: string = (active !== null && active.bvid !== '')
      ? active.bvid
      : (departingItem !== null ? this.resolveItemBvid(departingItem) : '');
    // 无论停留时长是否满 1 秒、是否已起播，划走瞬间均无条件记入本地跨流硬去重，杜绝快划反复回推
    if (departingItem !== null) {
      this.markStoryItemSeen(departingItem);
    } else if (bvid !== '') {
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), bvid, !incognito);
    }
    const cid: number = (active !== null && active.cid > 0)
      ? active.cid
      : (departingItem !== null ? departingItem.cid : 0);
    const posMs: number = active !== null ? Math.max(active.currentMs, active.ctrl.getCurrentPosMs()) : 0;
    const durMs: number = active !== null
      ? Math.max(active.durationMs, this.durationMs)
      : (departingItem !== null ? departingItem.duration * 1000 : this.durationMs);
    if (bvid !== '' && (completed || posMs >= 1000)) {
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), bvid, !incognito);
    }
    if (incognito || !BiliHttp.hasLoginCookie() || bvid === '' || cid <= 0) {
      return;
    }
    const reportKey: string = active !== null ? active.itemId : (departingItem !== null ? departingItem.id : bvid);
    if (completed) {
      this.lastCompletedHeartbeatId = reportKey;
      void BiliVideoApi.reportHeartbeat(bvid, cid, -1, Math.floor(durMs / 1000)).then(() => {
        AppStorage.setOrCreate('mineHistoryTick', Date.now());
      });
    } else if (posMs >= 1000) {
      if (this.lastCompletedHeartbeatId !== reportKey) {
        void BiliVideoApi.reportHeartbeat(bvid, cid, Math.floor(posMs / 1000), Math.floor(durMs / 1000)).then(() => {
          AppStorage.setOrCreate('mineHistoryTick', Date.now());
        });
      }
    } else if (cfg.storyReportQuickSwipe && this.lastCompletedHeartbeatId !== reportKey) {
      // 用户显式开启「Story 快划上报观看进度」时，1 秒内直接划过也补报轻量进度以加强服务端过滤
      void BiliVideoApi.reportHeartbeat(bvid, cid, 1, Math.floor(durMs / 1000)).then(() => {
        AppStorage.setOrCreate('mineHistoryTick', Date.now());
      });
    }
  }

  private activateSlide(idx: number, forceFresh: boolean = false): void {
    if (!this.pageActive || idx < 0 || idx >= this.items.length) {
      return;
    }
    if (idx !== this.currentIndex) {
      this.reportActiveStoryHeartbeat(false);
    }
    const targetItem: VideoCardItem = this.items[idx];
    this.markStoryItemSeen(targetItem);
    const existingSlot: StoryPlayerSlot | undefined = this.slots.get(targetItem.id);
    if (!forceFresh &&
      idx === this.currentIndex &&
      this.activeSlotId === targetItem.id &&
      existingSlot !== undefined &&
      existingSlot.wantPlay &&
      (existingSlot.loadState === 'playing' || existingSlot.loadState === 'loading')) {
      return;
    }

    const seq: number = ++this.sessionSeq;
    this.currentIndex = idx;
    this.activeSlotId = targetItem.id;
    this.ensureSlideMeta(targetItem);
    this.syncSlideRelation(targetItem);
    this.syncCommentsForSlideSwitch(targetItem);
    this.clearSingleTapTimer();
    this.resetTwoFingerImmersiveState();
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.lastResumeTapMs = 0;
    this.danmakus = [];
    this.dmHitBridge.setItems([]);
    this.dmHitBridge.setTimeMs(0);
    this.loadedDmSegments.clear();
    this.loadingDmSegments.clear();
    this.dmSegFailAt.clear();
    this.danmakuSeekRev += 1;
    this.isSeeking = false;
    this.isPanSeeking = false;
    this.panSeekCancelArmed = false;
    this.vrDragLocked = false;
    this.vrPanning = false;
    this.vrPinching = false;
    this.vrFovHudVisible = false;

    if (PrefsStore.settings().speedResetPerVideo && this.playbackSpeed !== 1.0) {
      this.clearSpeedLockPillHideTimer();
      this.speedLockedBySlide = false;
      this.speedLockPillVisible = false;
      this.longPressBoosting = false;
      this.longPressLockArmed = false;
      this.longPressEnteredFromLocked = false;
      this.longPressUnlockArmed = false;
      this.longPressDragOffsetY = 0;
      this.playbackSpeed = 1.0;
      this.dmHitBridge.setPlaybackSpeed(1.0);
    }

    // 0ms 立即静音并暂停其它所有槽位，仅保留 idx-1 暂停帧（回滑秒开）与 idx+1 预载态
    this.slots.forEach((s: StoryPlayerSlot) => {
      if (s.itemId === targetItem.id) {
        return;
      }
      s.wantPlay = false;
      if (s.vrCtrl !== null) {
        s.vrCtrl.setPaused(true);
      }
      s.ctrl.setAvSessionEnabled(false);
      const st: string = s.ctrl.getState();
      if (st === 'playing' || s.loadState === 'playing') {
        s.ctrl.silenceAndPauseNow(false);
        s.loadState = 'paused';
      } else if (s.loadState === 'loading' && s.idx !== idx + 1) {
        s.loadSeq += 1;
        s.ctrl.abortCurrentLoad();
        s.loadState = 'idle';
      }
    });

    if (idx >= this.items.length - 4) {
      // 翻页沿用进入本次 Story 会话时的原始种子（悬浮球直进时为 0），不把刚划过的任意条变成新种子污染后续推荐
      void this.loadMoreFeed(this.storyEntrySeedAid, this.storyEntrySeedBvid, false);
    }

    if (existingSlot === undefined || this.effectiveSlotSurfaceId(existingSlot) === '') {
      this.syncActiveVrUiFromSlot(existingSlot ?? null);
      this.firstFrameReady = false;
      this.isPlaying = false;
      this.isBuffering = true;
      this.playError = '';
      this.currentMs = 0;
      this.durationMs = targetItem.duration * 1000;
      this.currentCid = targetItem.cid;
      if (targetItem.width !== undefined && targetItem.width > 0 && targetItem.height !== undefined && targetItem.height > 0) {
        this.videoW = targetItem.width;
        this.videoH = targetItem.height;
      }
      this.applyActiveHdr(false);
      this.activeQuality = 0;
      this.activeAcceptQualities = [];
      const bv: string = this.resolveItemBvid(targetItem);
      if (!forceFresh && bv !== '') {
        PlayPreloadCache.warmVideo(bv, targetItem.cid, this.resolveStoryQuality(), false, true);
      }
      return;
    }

    existingSlot.idx = idx;
    existingSlot.ctrl.setAvSessionEnabled(true);
    existingSlot.ctrl.setSpeed(this.playbackSpeed);
    if (existingSlot.is360 && !existingSlot.vrUserDisabled && !existingSlot.vrActive) {
      this.enableVrForSlot(existingSlot, true);
    } else if (existingSlot.vrActive && existingSlot.vrCtrl !== null) {
      existingSlot.vrCtrl.setPaused(false);
      existingSlot.vrCtrl.setGyroEnabled(this.vrGyroOn);
    }
    this.syncActiveVrUiFromSlot(existingSlot);
    this.videoW = existingSlot.videoW;
    this.videoH = existingSlot.videoH;
    this.durationMs = existingSlot.durationMs > 0 ? existingSlot.durationMs : (targetItem.duration * 1000);
    this.currentCid = existingSlot.cid > 0 ? existingSlot.cid : targetItem.cid;
    this.activeQuality = existingSlot.currentQuality;
    this.activeAcceptQualities = existingSlot.acceptQualities.slice();
    this.applyActiveHdr(existingSlot.isHdr);
    if (this.storyDanmakuOn && this.currentCid > 0) {
      void this.loadDanmakuFor(this.currentCid, seq);
    }

    const nativeSt: string = existingSlot.ctrl.getState();
    const storyQn: number = this.resolveStoryQuality();

    // 路径 1：命中后台已 prepared 或刚划过的 paused 槽位 -> 0ms 直接 play() 秒播
    if (!forceFresh &&
      existingSlot.loadState !== 'error' &&
      (nativeSt === 'prepared' || nativeSt === 'paused' || nativeSt === 'completed' || nativeSt === 'playing')) {
      existingSlot.wantPlay = true;
      if (nativeSt === 'completed') {
        existingSlot.ctrl.seekTo(0);
        existingSlot.currentMs = 0;
      }
      this.currentMs = existingSlot.currentMs;
      this.dmHitBridge.setTimeMs(existingSlot.currentMs);
      this.playError = '';
      this.firstFrameReady = existingSlot.firstFrameReady || existingSlot.ctrl.isFirstFrameEmitted();
      this.isBuffering = false;
      existingSlot.ctrl.setMetadata(targetItem.title, targetItem.ownerName, targetItem.cover, this.durationMs);
      const started: boolean = existingSlot.ctrl.play();
      if (started) {
        DiagLog.record('STORY', 'switch hit=' + nativeSt + ' idx=' + String(idx));
        if (!this.firstFrameReady) {
          this.armStallWatchdog(seq, existingSlot.itemId, existingSlot.bvid, existingSlot.cid, storyQn);
        }
        this.scheduleNextPreload(idx, seq);
        return;
      }
    }

    // 路径 2：命中正在后台预加载中的槽位 -> 原地晋升自动起播，不打断已在途的 playurl/prepare
    if (!forceFresh && existingSlot.loadState === 'loading') {
      existingSlot.wantPlay = true;
      this.currentMs = 0;
      this.firstFrameReady = false;
      this.isPlaying = false;
      this.isBuffering = true;
      this.playError = '';
      existingSlot.ctrl.promoteToAutoPlay();
      DiagLog.record('STORY', 'switch hit=loading idx=' + String(idx));
      this.armStallWatchdog(seq, existingSlot.itemId, existingSlot.bvid, existingSlot.cid, storyQn);
      this.scheduleNextPreload(idx, seq);
      return;
    }

    // 路径 3：冷启动 / 预载失败 / 手动重试 -> 干净重拉
    DiagLog.record('STORY', 'switch hit=' + (forceFresh ? 'retry' : 'cold') + ' idx=' + String(idx));
    this.firstFrameReady = false;
    this.isPlaying = false;
    this.isBuffering = true;
    this.playError = '';
    this.currentMs = 0;
    void this.loadSlotMedia(existingSlot, true, forceFresh);
    this.scheduleNextPreload(idx, seq);
  }

  private spawnHeartAt(x: number, y: number): void {
    const id: number = ++this.heartSeq;
    const angle: number = ((id % 5) - 2) * 8;
    const burst: StoryHeartBurst = {
      id: id,
      x: Math.max(48, Math.min(this.stageW - 48, x)),
      y: Math.max(120, Math.min(this.stageH - 180, y)),
      angle: angle,
      flying: false
    };
    const next: StoryHeartBurst[] = this.heartBursts.slice();
    next.push(burst);
    this.heartBursts = next;
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      const updated: StoryHeartBurst[] = [];
      for (let i = 0; i < this.heartBursts.length; i++) {
        const b: StoryHeartBurst = this.heartBursts[i];
        if (b.id === id) {
          updated.push({ id: b.id, x: b.x, y: b.y, angle: b.angle, flying: true });
        } else {
          updated.push(b);
        }
      }
      this.heartBursts = updated;
    }, 24);
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      this.heartBursts = this.heartBursts.filter((b: StoryHeartBurst) => b.id !== id);
    }, 760);
  }

  private resumeCurrentPlayback(): void {
    this.clearSingleTapTimer();
    Haptics.tap();
    if (this.playError !== '') {
      this.activateSlide(this.currentIndex, true);
      return;
    }
    this.lastResumeTapMs = Date.now();
    const slot: StoryPlayerSlot | null = this.activeSlot();
    if (slot === null) {
      this.activateSlide(this.currentIndex, true);
      return;
    }
    slot.wantPlay = true;
    slot.ctrl.setAvSessionEnabled(true);
    const resumed: boolean = slot.ctrl.play();
    if (!resumed) {
      this.activateSlide(this.currentIndex, true);
    } else {
      this.scheduleNextPreload(this.currentIndex, this.sessionSeq);
    }
  }

  private handleStageTap(): void {
    if (this.shouldBlockSingleFingerForTwoFinger()) {
      return;
    }
    if (this.playError !== '') {
      this.clearSingleTapTimer();
      Haptics.tap();
      this.activateSlide(this.currentIndex, true);
      return;
    }
    // 暂停态单击任意舞台区域 0ms 立即续播（避免 220ms 延时被连点/双击点赞吞掉导致无法继续播放）
    if (!this.isPlaying) {
      if (!this.firstFrameReady && this.isBuffering) {
        return;
      }
      if (Date.now() - this.lastResumeTapMs < 320) {
        return;
      }
      this.resumeCurrentPlayback();
      return;
    }
    // 刚恢复播放 320ms 内的第二次点击（如双击续播习惯）不误触重新暂停
    if (Date.now() - this.lastResumeTapMs < 320) {
      return;
    }
    if (this.singleTapTimer >= 0) {
      // 220ms 内再次点击判定为双击点赞 + 飘心动画，取消单击暂停
      this.clearSingleTapTimer();
      Haptics.confirm();
      this.spawnHeartAt(this.lastTouchX, this.lastTouchY);
      this.toggleLikeCurrent(true);
      return;
    }
    this.singleTapTimer = setTimeout(() => {
      this.singleTapTimer = -1;
      Haptics.tap();
      if (this.playError !== '') {
        this.activateSlide(this.currentIndex, true);
        return;
      }
      const slot: StoryPlayerSlot | null = this.activeSlot();
      if (slot !== null) {
        const wasPlaying: boolean = slot.ctrl.getState() === 'playing';
        slot.wantPlay = !wasPlaying;
        if (slot.wantPlay) {
          slot.ctrl.setAvSessionEnabled(true);
        }
        const ok: boolean = slot.ctrl.togglePlayPause();
        if (!ok) {
          this.activateSlide(this.currentIndex, true);
        }
      }
    }, 220);
  }

  private onGlobalSettingsRev(): void {
    this.syncDanmakuFromPrefs();
    this.syncAiCommentGuardFromPrefs();
  }

  private syncAiCommentGuardFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const prevDropSig: string = this.lastDropFilterSig;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    if (nextSig === this.lastAiConfigSig) {
      return;
    }
    const nextDropSig: string = AiCommentGuard.dropFilterSignature(cfg);
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.lastDropFilterSig = nextDropSig;
    this.unfoldedAiCommentIds = [];
    const shouldReload: boolean = prevMode === 'hide' ||
      prevDropSig !== nextDropSig ||
      (this.comments.length === 0 && (this.commentFilteredOutCount > 0 || this.commentLoadError !== ''));
    if (shouldReload && this.commentOid !== '') {
      void this.loadStoryComments(true);
      if (this.subRoot !== null) {
        this.openStorySubReplies(this.subRoot);
      }
      return;
    }
    const upMid: number = this.resolveStoryOwnerMid();
    if (this.comments.length > 0) {
      const prevLen: number = this.comments.length;
      const reapplied: CommentItem[] = HomeFilterEngine.reapplyCommentFilter(this.comments, upMid, false);
      this.comments = reapplied;
      if (reapplied.length === 0 && prevLen > 0) {
        this.commentFilteredOutCount = prevLen;
      }
      this.scheduleStoryMainAvatarScan(this.comments, true);
    }
    if (this.subReplies.length > 0) {
      this.subReplies = HomeFilterEngine.reapplyCommentFilter(this.subReplies, upMid, true);
      this.scheduleStorySubAvatarScan(this.subReplies, true);
    }
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    if (this.unfoldedAiCommentIds.indexOf(key) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([key]);
    }
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockStoryAiCommentUser(c: CommentItem): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    AiCommentGuard.notifyBlockedMidsInScope(c.oid !== '' ? c.oid : this.commentOid, c.type > 0 ? c.type : 1, [c.mid]);
    this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
    this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, c.mid);
    Toast.ok('已拉黑该用户并移除评论');
  }

  private batchBlockStoryAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
  }

  private scheduleStoryMainAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiMainScopeKey,
      list,
      this.resolveStoryOwnerMid(),
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.comments, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.comments = next;
        }
      },
      resetScope
    );
  }

  private scheduleStorySubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiSubScopeKey,
      list,
      this.resolveStoryOwnerMid(),
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.subReplies, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.subReplies = next;
        }
      },
      resetScope,
      true
    );
  }

  private syncDanmakuFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.dmOpacity = cfg.danmakuOpacity;
    this.dmFontScale = cfg.danmakuFontScale;
    this.dmArea = cfg.danmakuArea;
    this.dmSpeed = cfg.danmakuSpeed;
    this.dmLineHeight = cfg.danmakuLineHeight;
    this.dmStrokeStyle = cfg.danmakuStrokeStyle;
    this.dmStrokeWidth = cfg.danmakuStrokeWidth;
    this.dmFontWeight = cfg.danmakuFontWeight;
    this.dmFontFamily = cfg.danmakuFontFamily;
    this.dmTopMargin = cfg.danmakuTopMargin;
    this.dmDensity = cfg.danmakuDensity;
    this.dmMinWeight = cfg.danmakuMinWeight;
    this.dmAdaptiveSize = cfg.danmakuAdaptiveSize;
    this.dmUniformWhite = cfg.danmakuUniformWhite;
    this.dmBlockScroll = cfg.danmakuBlockScroll;
    this.dmBlockTop = cfg.danmakuBlockTop;
    this.dmBlockColor = cfg.danmakuBlockColor;
    this.dmMergeDup = cfg.danmakuMergeDup;
    this.dmMergeScaleOn = cfg.danmakuMergeScaleOn;
    this.dmMergeThreshold = cfg.danmakuMergeThreshold;
    this.dmMergeRate = cfg.danmakuMergeRate;
    this.dmBlockedWords = cfg.danmakuBlockedWords.slice();
    this.dmBlockedHashes = cfg.danmakuBlockedHashes.slice();
  }

  private isStoryDmComposeGlassActive(): boolean {
    return this.glassStrength >= 0 && this.danmakuComposeImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private storyDmComposeSheetOpts(onDisappear: () => void): SheetOptions {
    const _darkDep: boolean = this.themeDark;
    const glassOn: boolean = this.isStoryDmComposeGlassActive();
    if (_darkDep && !glassOn) {
      return this.storyToolSheetOpts(onDisappear, false);
    }
    if (!glassOn) {
      return this.storyToolSheetOpts(onDisappear, false);
    }
    return Mat.danmakuComposeSheetOpts(true, this.hdsOn, onDisappear, true, false, this.glassStrength);
  }

  private storyToolSheetOpts(onDisappear: () => void, scrollablePanel: boolean = false): SheetOptions {
    const w: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
    const h: number = this.winHeightVp > 100 ? this.winHeightVp : 844;
    const landscapeSide: boolean = scrollablePanel && w >= 600 && w > h;
    const sheetH: SheetSize | Length = landscapeSide
      ? SheetSize.LARGE
      : (scrollablePanel && w < 600
        ? Math.max(260, Math.min(540, Math.round(h * 0.66)))
        : SheetSize.FIT_CONTENT);
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, sheetH, onDisappear, false, false, true);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(320, Math.min(400, Math.round(w * 0.52)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    return opts;
  }

  private storyViewportWidth(): number {
    if (this.stageMeasured && this.stageW > 100) {
      return Math.round(this.stageW);
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private storyViewportHeight(): number {
    if (this.stageMeasured && this.stageH > 100) {
      return Math.round(this.stageH);
    }
    return this.winHeightVp > 100 ? this.winHeightVp : 844;
  }

  private isSquareOrWideCommentMode(): boolean {
    return isSquareOrWideScreen(this.storyViewportWidth(), this.storyViewportHeight());
  }

  private isCompactStoryCommentSheet(): boolean {
    return this.isSquareOrWideCommentMode() && this.storyViewportHeight() <= 460;
  }

  private resolveRememberedStoryCommentExpanded(): boolean {
    const mode: string = PrefsStore.settings().storyCommentExpandMode;
    if (mode === 'full') {
      return true;
    }
    if (mode === 'half') {
      return false;
    }
    return this.isSquareOrWideCommentMode();
  }

  private toggleStoryCommentExpanded(): void {
    Haptics.tick();
    const next: boolean = !this.commentSheetExpanded;
    this.commentSheetExpanded = next;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyCommentExpandMode = next ? 'full' : 'half';
    PrefsStore.saveSettings(cfg);
  }

  private storyCommentSheetBg(): ResourceColor {
    if (!this.hdsOn) {
      return Tokens.bg;
    }
    // 叠加于原生 ImmersiveMaterial / Rosen 玻璃之上的校色薄纱：
    // 浅色下防止纯黑视频舞台将玻璃压灰导致深字对比度不足；深色下防止高亮视频画面冲淡次级信息，同时保留动态光感透射。
    return this.themeDark ? '#4D0F131C' : '#B8F6F8FC';
  }

  private storyCommentDimColor(): string {
    if (!this.hdsOn) {
      return Tokens.dim;
    }
    return this.themeDark ? '#C8D0DE' : '#454C59';
  }

  private storyCommentDim2Color(): string {
    if (!this.hdsOn) {
      return Tokens.dim2;
    }
    return this.themeDark ? '#B0BCCE' : '#555D6C';
  }

  private storyCommentCtrlBg(): ResourceColor {
    if (!this.hdsOn) {
      return Tokens.surface2;
    }
    return this.themeDark ? '#24FFFFFF' : '#9EFFFFFF';
  }

  private storyCommentCardBg(): ResourceColor {
    if (!this.hdsOn) {
      return Tokens.surface2;
    }
    return this.themeDark ? '#1AFFFFFF' : '#85FFFFFF';
  }

  private storyCommentDividerColor(): ResourceColor {
    if (!this.hdsOn) {
      return Tokens.lineSoft;
    }
    return this.themeDark ? '#26FFFFFF' : '#240F172A';
  }

  private storyCommentGlassBorder(): BorderOptions {
    if (!this.hdsOn) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.5,
      color: this.themeDark ? '#26FFFFFF' : '#CCFFFFFF'
    };
    return rim;
  }

  private isCompactStoryViewport(): boolean {
    return this.storyViewportHeight() <= 460;
  }

  private isUltraShortStoryViewport(): boolean {
    return this.storyViewportHeight() <= 380;
  }

  private storyCommentSheetOpts(): SheetOptions {
    const expandedFull: boolean = this.commentSheetExpanded;
    const targetHeight: SheetSize | Length = expandedFull ? SheetSize.LARGE : '74%';
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, targetHeight, () => {
      this.commentSheetOpen = false;
      this.subRoot = null;
      this.subReplyTarget = null;
      this.subEmoteOpen = false;
      this.commentEmoteOpen = false;
      this.savedCommentScrollY = 0;
      this.clearCommentScrollRestoreTimer();
    }, false, !expandedFull, true);
    if (expandedFull) {
      const vpW: number = this.storyViewportWidth();
      if (vpW >= BREAKPOINT_SM_END) {
        opts.width = vpW;
      }
      const r: number = this.isCompactStoryCommentSheet() ? 16 : 20;
      const bottomR: number = this.isSquareOrWideCommentMode() ? r : 0;
      opts.radius = { topLeft: r, topRight: r, bottomLeft: bottomR, bottomRight: bottomR };
      opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    }
    const isSideSheet: boolean = opts.preferType === SheetType.SIDE;
    opts.onWillSpringBackWhenDismiss = (springBackAction: SpringBackAction) => {
      // Story 评论/楼中楼半模态下滑关闭不会被 onWillDismiss 拦截，取消默认回弹避免松手抽搐
      if (isSideSheet && (this.subRoot !== null || this.commentEmoteOpen)) {
        springBackAction.springBack();
      }
    };
    opts.onWillDismiss = (action: DismissSheetAction) => {
      const isBackGesture: boolean = action.reason === DismissReason.PRESS_BACK || action.reason === DismissReason.SLIDE;
      if (isBackGesture && this.subRoot !== null) {
        Haptics.tick();
        if (this.subEmoteOpen) {
          this.subEmoteOpen = false;
        } else {
          this.closeStorySubReplies();
        }
        return;
      }
      if (isBackGesture && this.commentEmoteOpen) {
        Haptics.tick();
        this.commentEmoteOpen = false;
        return;
      }
      action.dismiss();
    };
    return opts;
  }

  private setStoryDanmakuEnabled(on: boolean): void {
    this.storyDanmakuOn = on;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyDanmakuOn = on;
    PrefsStore.saveSettings(cfg);
    Toast.info(on ? '已开启竖屏弹幕' : '已关闭竖屏弹幕');
    if (on && this.currentCid > 0) {
      this.ensureStoryDanmakuForMs(Math.max(0, this.currentMs), this.sessionSeq);
    }
  }

  private toggleStoryDanmaku(): void {
    Haptics.toggle(!this.storyDanmakuOn);
    this.setStoryDanmakuEnabled(!this.storyDanmakuOn);
  }

  private mergeStoryDanmakus(existing: DanmakuItem[], incoming: DanmakuItem[]): DanmakuItem[] { return storyMergeDanmakus(existing, incoming); }

  private ensureStoryDanmakuForMs(ms: number, seq: number): void {
    if (!this.storyDanmakuOn || this.currentCid <= 0 || !this.pageActive || seq !== this.sessionSeq) {
      return;
    }
    const safeMs: number = Math.max(0, Number.isFinite(ms) ? ms : 0);
    const curSeg: number = Math.floor(safeMs / 360000) + 1;
    if (!this.loadedDmSegments.has(curSeg) && !this.loadingDmSegments.has(curSeg)) {
      void this.loadDanmakuSegment(this.currentCid, curSeg, seq);
    }
    const offsetInSegMs: number = safeMs % 360000;
    const nextSegStartMs: number = curSeg * 360000;
    if (offsetInSegMs >= 270000 && (this.durationMs <= 0 || nextSegStartMs < this.durationMs)) {
      const nextSeg: number = curSeg + 1;
      if (!this.loadedDmSegments.has(nextSeg) && !this.loadingDmSegments.has(nextSeg)) {
        void this.loadDanmakuSegment(this.currentCid, nextSeg, seq);
      }
    }
  }

  private async loadDanmakuSegment(cid: number, segIdx: number, seq: number): Promise<void> {
    if (cid <= 0 || segIdx <= 0 || seq !== this.sessionSeq || cid !== this.currentCid || !this.pageActive) {
      return;
    }
    if (this.loadedDmSegments.has(segIdx) || this.loadingDmSegments.has(segIdx)) {
      return;
    }
    const lastFailAt: number | undefined = this.dmSegFailAt.get(segIdx);
    if (lastFailAt !== undefined && (Date.now() - lastFailAt) < 4000) {
      return;
    }
    this.loadingDmSegments.add(segIdx);
    const curItem: VideoCardItem | null = this.currentItem();
    const aidVal: number = curItem !== null ? curItem.aid : 0;
    let res: DanmakuSegmentResult = { ok: false, items: [], statusCode: 0 };
    try {
      res = await BiliDanmakuApi.fetchSegmentResult(cid, segIdx, aidVal);
    } finally {
      if (seq === this.sessionSeq && cid === this.currentCid) {
        this.loadingDmSegments.delete(segIdx);
      }
    }
    if (seq !== this.sessionSeq || cid !== this.currentCid || !this.pageActive) {
      return;
    }
    if (!res.ok) {
      this.dmSegFailAt.set(segIdx, Date.now());
      return;
    }
    this.dmSegFailAt.delete(segIdx);
    this.loadedDmSegments.add(segIdx);
    if (res.items.length > 0) {
      const wasEmpty: boolean = this.danmakus.length === 0;
      const merged: DanmakuItem[] = this.mergeStoryDanmakus(this.danmakus, res.items);
      this.danmakus = merged;
      this.dmHitBridge.setItems(merged);
      if (wasEmpty) {
        this.danmakuSeekRev += 1;
      }
    }
  }

  private async loadDanmakuFor(cid: number, seq: number): Promise<void> {
    if (cid <= 0) {
      return;
    }
    const startSeg: number = Math.max(1, Math.floor(Math.max(0, this.currentMs) / 360000) + 1);
    await this.loadDanmakuSegment(cid, startSeg, seq);
  }

  private clearSpeedLockPillHideTimer(): void {
    if (this.speedLockPillHideTimer >= 0) {
      clearTimeout(this.speedLockPillHideTimer);
      this.speedLockPillHideTimer = -1;
    }
  }

  private scheduleSpeedLockPillAutoHide(): void {
    this.clearSpeedLockPillHideTimer();
    this.speedLockPillVisible = true;
    if (PrefsStore.settings().speedLockPillAutoHide) {
      this.speedLockPillHideTimer = setTimeout(() => {
        this.speedLockPillHideTimer = -1;
        this.speedLockPillVisible = false;
      }, 900);
    }
  }

  private isStorySpeedLockedPillShowing(): boolean {
    if (!this.speedLockedBySlide || (this.pureImmersiveMode && this.isPlaying)) {
      return false;
    }
    if (PrefsStore.settings().speedLockPillAutoHide) {
      return this.speedLockPillVisible;
    }
    return true;
  }

  private storySpeedUnlockModeNow(): string { return storySpeedUnlockModeNow(); }

  private isStorySwipeUnlockActive(): boolean {
    return this.longPressEnteredFromLocked && this.storySpeedUnlockModeNow() !== 'long_press';
  }

  private resetStorySpeed(): void {
    this.clearSpeedLockPillHideTimer();
    this.speedLockedBySlide = false;
    this.speedLockPillVisible = false;
    this.longPressBoosting = false;
    this.longPressLockArmed = false;
    this.longPressEnteredFromLocked = false;
    this.longPressUnlockArmed = false;
    this.longPressDragOffsetY = 0;
    this.playbackSpeed = 1.0;
    this.dmHitBridge.setPlaybackSpeed(1.0);
    const ctrl: AvPlayerController | null = this.activeCtrl();
    if (ctrl !== null) {
      ctrl.setLongPressBoostActive(false);
      ctrl.setSpeed(1.0);
    }
  }

  private clearHeroTimers(): void {
    if (this.heroGuardTimer >= 0) {
      clearTimeout(this.heroGuardTimer);
      this.heroGuardTimer = -1;
    }
    if (this.heroFallbackTimer >= 0) {
      clearTimeout(this.heroFallbackTimer);
      this.heroFallbackTimer = -1;
    }
    if (this.heroDeferredPopTimer >= 0) {
      clearTimeout(this.heroDeferredPopTimer);
      this.heroDeferredPopTimer = -1;
    }
  }

  private releaseHeroPopSnap(): void {
    this.heroPopSnapSeq += 1;
    const old: image.PixelMap | null = this.heroPopSnap;
    this.heroPopSnap = null;
    if (old !== null) {
      try {
        void old.release();
      } catch (_e) {
      }
    }
  }

  private finishActiveHeroPushIfAny(): void {
    const fn: (() => void) | null = this.heroPushDoneFn;
    this.heroPushDoneFn = null;
    this.heroPushRunning = false;
    if (fn !== null) {
      try {
        fn();
      } catch (_e) {
      }
    }
  }

  private settleHeroImmediate(): void {
    this.clearHeroTimers();
    this.heroPushRunning = false;
    this.heroPushDoneFn = null;
    this.heroActive = false;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroBoxW = winW;
    this.heroBoxH = winH;
    this.heroTx = 0;
    this.heroTy = 0;
    this.heroRadius = 0;
    this.heroRimOpacity = 0;
    this.heroShellOpacity = 1;
    this.heroScrimAlpha = 0;
    this.heroContentOpacity = 1;
    this.heroContentScale = 1;
    this.heroOrbIconOpacity = 0;
  }

  private resolvePopTargetRect(snap: HeroSearchSnapshot, winW: number): HeroRectVp {
    if (HeroTransition.currentSearchDockSig() === snap.dockSig) {
      return snap.rect;
    }
    const liveRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), snap.nodeId, true);
    if (liveRect === null) {
      return snap.rect;
    }
    if (Math.abs(liveRect.width - snap.rect.width) > 8 || Math.abs(liveRect.height - snap.rect.height) > 8) {
      return snap.rect;
    }
    const safeLeft: number = Math.max(0, Math.min(Math.max(0, winW - liveRect.width), liveRect.left));
    const safeTop: number = Math.abs(liveRect.top - snap.rect.top) <= 12 ? liveRect.top : snap.rect.top;
    return {
      left: safeLeft,
      top: safeTop,
      width: liveRect.width,
      height: liveRect.height
    };
  }

  private canHeroPopToOrb(): boolean {
    if (this.heroSource === null || !HeroTransition.isEnabled() || this.ownStackIndex !== 0) {
      return false;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - this.heroSource.winW) > 6 || Math.abs(curH - this.heroSource.winH) > 6) {
      return false;
    }
    return true;
  }

  private currentStoryCover(): string {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex].cover;
    }
    return '';
  }

  private prepareHeroPopVisualsSyncFallback(): void {
    this.releaseHeroPopSnap();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const hasCover: boolean = this.currentStoryCover().length > 0;
    const highResOrHdr: boolean = active !== null && (active.isHdr || Math.max(active.videoW, active.videoH) > 1280);
    if (active !== null && active.surfaceId !== '' && active.firstFrameReady && (!hasCover || !highResOrHdr)) {
      try {
        this.heroPopSnap = image.createPixelMapFromSurfaceSync(active.surfaceId);
      } catch (_e) {
        this.heroPopSnap = null;
      }
    }
    this.heroPopFrozen = true;
  }

  private prepareHeroPopVisualsAsync(onDone: () => void): void {
    this.releaseHeroPopSnap();
    const active: StoryPlayerSlot | null = this.activeSlot();
    const hasCover: boolean = this.currentStoryCover().length > 0;
    if (active === null || active.surfaceId === '' || !active.firstFrameReady || (active.isHdr && hasCover)) {
      this.heroPopFrozen = true;
      onDone();
      return;
    }
    const snapSeq: number = ++this.heroPopSnapSeq;
    const snapSid: string = active.surfaceId;
    let settled: boolean = false;
    let deadlineTimer: number = -1;
    const finish = (pm: image.PixelMap | null): void => {
      if (settled) {
        if (pm !== null) {
          try {
            void pm.release();
          } catch (_e) {
          }
        }
        return;
      }
      settled = true;
      if (deadlineTimer >= 0) {
        clearTimeout(deadlineTimer);
        deadlineTimer = -1;
      }
      if (this.pageDisposed || this.heroPopSnapSeq !== snapSeq) {
        if (pm !== null) {
          try {
            void pm.release();
          } catch (_e) {
          }
        }
        return;
      }
      this.heroPopSnap = pm;
      this.heroPopFrozen = true;
      onDone();
    };
    deadlineTimer = setTimeout(() => {
      deadlineTimer = -1;
      finish(null);
    }, 42);
    try {
      image.createPixelMapFromSurface(snapSid).then((pm: image.PixelMap) => {
        if (settled || this.pageDisposed || this.heroPopSnapSeq !== snapSeq) {
          try {
            void pm.release();
          } catch (_e) {
          }
          return;
        }
        let maxSide: number = 0;
        try {
          const info: image.ImageInfo = pm.getImageInfoSync();
          maxSide = Math.max(info.size.width, info.size.height);
        } catch (_e) {
          maxSide = 0;
        }
        if (maxSide > 720) {
          const ratio: number = 720 / maxSide;
          pm.scale(ratio, ratio).then(() => {
            finish(pm);
          }).catch(() => {
            finish(pm);
          });
          return;
        }
        finish(pm);
      }).catch(() => {
        finish(null);
      });
    } catch (_e) {
      finish(null);
    }
  }

  private triggerPopWithVisualPrep(hadPushInFlight: boolean): void {
    const commitPop = (): void => {
      if (this.pageDisposed) {
        return;
      }
      this.silenceAllSlots(true);
      if (hadPushInFlight) {
        this.heroDeferredPopTimer = setTimeout(() => {
          this.heroDeferredPopTimer = -1;
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        }, 24);
      } else {
        this.stack.pop();
      }
    };
    if (this.canHeroPopToOrb()) {
      this.prepareHeroPopVisualsAsync(commitPop);
      return;
    }
    commitPop();
  }

  private armHeroPushIfAvailable(): void {
    this.heroShellOpacity = 1;
    this.heroPopFrozen = false;
    this.popCommitted = false;
    const hasInitialItems: boolean = this.param.initialItems !== undefined && this.param.initialItems.length > 0;
    if (hasInitialItems || !HeroTransition.isEnabled()) {
      HeroTransition.clearPendingStorySource();
      return;
    }
    const snap: HeroSearchSnapshot | null = HeroTransition.consumePendingStorySource();
    if (snap === null) {
      return;
    }
    this.heroSource = snap;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : snap.winW;
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : snap.winH;
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroBoxW = snap.rect.width;
    this.heroBoxH = snap.rect.height;
    this.heroTx = snap.rect.left;
    this.heroTy = snap.rect.top;
    this.heroRadius = snap.radiusVp;
    this.heroRimOpacity = 1;
    this.heroShellOpacity = 1;
    this.heroScrimAlpha = 0;
    this.heroContentOpacity = 0;
    this.heroContentScale = 0.9;
    this.heroOrbIconOpacity = 1;
    this.heroPushStarted = false;
    this.heroPushRunning = false;
    this.heroActive = true;
    HeroTransition.registerPendingStory(this.ensureHeroHandler());
    DiagLog.record('HERO', 'story_arm ok');

    this.clearHeroTimers();
    this.heroGuardTimer = setTimeout(() => {
      this.heroGuardTimer = -1;
      if (!this.heroPushStarted && this.heroActive) {
        this.settleHeroImmediate();
      }
    }, 520);
  }

  private ensureHeroHandler(): HeroPlayerHandler {
    if (this.heroHandlerObj !== null) {
      return this.heroHandlerObj;
    }
    const handler: HeroPlayerHandler = {
      canPush: (): boolean => {
        return this.heroSource !== null &&
          HeroTransition.isEnabled() &&
          !this.heroPushStarted;
      },
      runPush: (proxy: NavigationTransitionProxy): void => {
        this.heroPushStarted = true;
        this.heroPushRunning = true;
        this.clearHeroTimers();
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : this.heroWinW);
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : this.heroWinH);
        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroActive = true;
        DiagLog.record('HERO', 'story_push start');

        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPushDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPushDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.settleHeroImmediate();
          DiagLog.record('HERO', 'story_push done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPushDoneFn = done;
        HeroTransition.beginNavTransition('push', done);

        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, Motion.scaleDuration(740, undefined, 480));

        try {
          this.getUIContext().animateTo({
            curve: HeroTransition.searchOpenSpringFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroTx = 0;
            this.heroTy = 0;
            this.heroBoxW = winW;
            this.heroBoxH = winH;
            this.heroRadius = 0;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(175, undefined, 110),
            curve: Motion.smoothDecel,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroScrimAlpha = 0.45;
            this.heroOrbIconOpacity = 0;
            this.heroRimOpacity = 0;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(220, undefined, 135),
            delay: Motion.scaleDelay(65),
            curve: Motion.smoothDecel,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroContentOpacity = 1;
            this.heroContentScale = 1;
          });
        } catch (_e) {
          done();
        }
      },
      onPushEnded: (): void => {
        if (this.heroPushDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPushDoneFn);
          this.heroPushDoneFn = null;
        }
        if (!this.popCommitted) {
          this.settleHeroImmediate();
        } else {
          this.heroPushRunning = false;
        }
      },
      canPop: (): boolean => {
        return this.canHeroPopToOrb();
      },
      runPop: (proxy: NavigationTransitionProxy): void => {
        if (this.heroPushRunning) {
          this.finishActiveHeroPushIfAny();
        }
        this.clearHeroTimers();
        if (!this.heroPopFrozen) {
          this.prepareHeroPopVisualsSyncFallback();
        }
        const snap: HeroSearchSnapshot | null = this.heroSource;
        DiagLog.record('HERO', 'story_pop start');
        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPopDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPopDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.clearHeroTimers();
          DiagLog.record('HERO', 'story_pop done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPopDoneFn = done;
        HeroTransition.beginNavTransition('pop', done);
        if (snap === null) {
          done();
          return;
        }
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : snap.winH);
        const targetRect: HeroRectVp = this.resolvePopTargetRect(snap, winW);
        const targetMaxR: number = Math.min(targetRect.width, targetRect.height) * 0.5;
        const targetRadius: number = snap.radiusVp > 0 ? Math.min(snap.radiusVp, targetMaxR) : targetMaxR;

        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroBoxW = winW;
        this.heroBoxH = winH;
        this.heroTx = 0;
        this.heroTy = 0;
        this.heroRadius = 0;
        this.heroRimOpacity = 0;
        this.heroShellOpacity = 1;
        this.heroScrimAlpha = 0.45;
        this.heroContentOpacity = 1;
        this.heroContentScale = 1;
        this.heroOrbIconOpacity = 0;
        this.heroActive = true;

        const closeDurMs: number = Motion.scaleDuration(295, undefined, 195);
        const tailDurMs: number = Math.max(50, Math.round(closeDurMs * 0.24));
        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, closeDurMs + 180);

        try {
          this.getUIContext().animateTo({
            duration: closeDurMs,
            curve: HeroTransition.playerCloseCurveFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate(),
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroTx = targetRect.left;
            this.heroTy = targetRect.top;
            this.heroBoxW = targetRect.width;
            this.heroBoxH = targetRect.height;
            this.heroRadius = targetRadius;
            this.heroScrimAlpha = 0;
          });
          this.getUIContext().animateTo({
            duration: Math.max(80, Math.round(closeDurMs * 0.38)),
            curve: Motion.smoothDecel,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroContentOpacity = 0;
            this.heroContentScale = 0.9;
          });
          this.getUIContext().animateTo({
            duration: Math.max(95, Math.round(closeDurMs * 0.46)),
            delay: Math.max(35, Math.round(closeDurMs * 0.22)),
            curve: Motion.std,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroOrbIconOpacity = 1;
            this.heroRimOpacity = 1;
          });
          this.getUIContext().animateTo({
            duration: tailDurMs,
            delay: Math.max(0, closeDurMs - tailDurMs),
            curve: Motion.std,
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.heroShellOpacity = 0;
          });
        } catch (_e) {
          done();
        }
      },
      onPopEnded: (): void => {
        if (this.heroPopDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPopDoneFn);
          this.heroPopDoneFn = null;
        }
        this.clearHeroTimers();
        this.heroShellOpacity = 0;
      }
    };
    this.heroHandlerObj = handler;
    return handler;
  }

  private registerHeroHandlers(destId: string): void {
    HeroTransition.registerStory(destId, this.ensureHeroHandler());
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.armHeroPushIfAvailable();
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    SafeArea.enterDarkSurface(this.darkBarToken);
    SafeArea.enterPlayerOrientationScope(this.storyOrientToken);
    this.syncKeepScreenOnState(true);
    this.storyDanmakuOn = PrefsStore.settings().storyDanmakuOn;
    this.syncDanmakuFromPrefs();
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    this.commentSheetExpanded = this.resolveRememberedStoryCommentExpanded();
    // 提前预热全局 AVPlayer 热池与本机 MPD 服务，削减首条与第二条冷启耗时
    AvPlayerController.warmPool();
    BiliFeedApi.beginNewStorySession();
    this.storySessionPage = 0;
    this.storyEntrySeedAid = 0;
    this.storyEntrySeedBvid = '';
    this.lastCompletedHeartbeatId = '';

    if (this.param.initialItems !== undefined && this.param.initialItems.length > 0) {
      const initList: VideoCardItem[] = this.param.initialItems.slice();
      const startIdx: number = this.param.startIndex !== undefined
        ? Math.max(0, Math.min(initList.length - 1, this.param.startIndex))
        : 0;
      this.initialIndex = startIdx;
      this.currentIndex = startIdx;
      this.dataSource.setInitial(initList);
      this.items = initList;
      const first: VideoCardItem = initList[startIdx];
      this.markStoryItemSeen(first);
      if (first.width !== undefined && first.width > 0 && first.height !== undefined && first.height > 0) {
        this.videoW = first.width;
        this.videoH = first.height;
      }
      // 进页瞬间不等 XComponent 挂载即启动首条 playurl + 首段 RAM 预热；若首条缺少作者头像/播放量，顺带并发补齐
      const firstBv: string = this.resolveItemBvid(first);
      this.storyEntrySeedAid = first.aid;
      this.storyEntrySeedBvid = firstBv;
      const needFirstMeta: boolean = first.ownerFace === '' || first.viewCount <= 0 || first.ownerMid <= 0 || first.ownerName === '';
      if (firstBv !== '') {
        const warmFirst: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
          firstBv,
          first.cid,
          this.resolveStoryQuality(),
          needFirstMeta,
          true
        );
        if (needFirstMeta) {
          this.ensureSlideMeta(first, warmFirst !== null ? warmFirst.detailTask : null);
        }
      } else if (needFirstMeta) {
        this.ensureSlideMeta(first);
      }
      this.syncSlideRelation(first);
      // 传入单条竖屏视频时立即异步补齐后续 Story 流，确保立刻可上滑连刷并触发下一条预加载
      if (initList.length < 4) {
        void this.loadMoreFeed(first.aid, firstBv, true);
      }
    } else {
      void this.loadMoreFeed(0, '', false);
    }
  }

  aboutToDisappear(): void {
    this.flushStoryFavSelectionOnDismiss();
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    this.reportActiveStoryHeartbeat();
    PrefsStore.flushRecentSeenImmediate();
    this.pageActive = false;
    this.pageDisposed = true;
    this.clearHeroTimers();
    this.releaseHeroPopSnap();
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterStory(this.navDestId, this.heroHandlerObj);
      this.navDestId = '';
      this.heroHandlerObj = null;
    }
    if (this.heroPushDoneFn !== null) {
      HeroTransition.endNavTransition(this.heroPushDoneFn);
      this.heroPushDoneFn = null;
    }
    if (this.heroPopDoneFn !== null) {
      HeroTransition.endNavTransition(this.heroPopDoneFn);
      this.heroPopDoneFn = null;
    }
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    this.clearSingleTapTimer();
    this.clearSpeedLockPillHideTimer();
    this.resetTwoFingerImmersiveState();
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.clearVrFovHudTimer();
    this.clearCommentScrollRestoreTimer();
    this.sessionSeq += 1;
    SafeArea.leaveImmersiveBars(this.immersiveBarToken);
    SafeArea.leavePlayerOrientationScope(this.storyOrientToken);
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    this.releaseAllSlots();
  }

  private async loadMoreFeed(anchorAid: number, anchorBvid: string = '', blendRelated: boolean = false, retryCount: number = 0): Promise<void> {
    if (this.loadingFeed || !this.pageActive) {
      return;
    }
    this.loadingFeed = true;
    this.storySessionPage += 1;
    const reqPage: number = this.storySessionPage;
    const excludeKeys: Set<string> = new Set<string>();
    for (let i = 0; i < this.items.length; i++) {
      excludeKeys.add(BiliFeedApi.canonicalVideoKey(this.items[i]));
    }
    const res: FeedResult = await BiliFeedApi.fetchStoryFeed(anchorAid, anchorBvid, blendRelated, reqPage, excludeKeys);
    this.loadingFeed = false;
    if (res.sourceLabel !== undefined && res.sourceLabel !== '') {
      this.storyFeedSourceLabel = res.sourceLabel;
    }
    if (!this.pageActive || res.items.length === 0) {
      if (anchorAid > 0 && retryCount < 2 && this.pageActive) {
        this.storyEntrySeedAid = 0;
        this.storyEntrySeedBvid = '';
        void this.loadMoreFeed(0, '', false, retryCount + 1);
      }
      return;
    }
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < this.items.length; i++) {
      seen.add(BiliFeedApi.canonicalVideoKey(this.items[i]));
    }
    const added: VideoCardItem[] = [];
    for (let i = 0; i < res.items.length; i++) {
      const k: string = BiliFeedApi.canonicalVideoKey(res.items[i]);
      if (!seen.has(k)) {
        seen.add(k);
        added.push(res.items[i]);
      }
    }
    // 入口锚点仅用于首批关联扩充（或新视频偏少时提前释放），避免后续翻页长期锁死在单视频小池
    const freshNum: number = res.freshCount !== undefined ? res.freshCount : added.length;
    if (anchorAid > 0 && ((reqPage >= 1 && added.length > 0) || freshNum < 3)) {
      this.storyEntrySeedAid = 0;
      this.storyEntrySeedBvid = '';
    }
    if (added.length === 0) {
      if (retryCount < 2 && this.pageActive) {
        this.storyEntrySeedAid = 0;
        this.storyEntrySeedBvid = '';
        void this.loadMoreFeed(0, '', false, retryCount + 1);
      }
      return;
    }
    const wasEmpty: boolean = this.items.length === 0;
    if (wasEmpty) {
      this.markStoryItemSeen(added[0]);
      const firstBv: string = this.resolveItemBvid(added[0]);
      const needFirstMeta: boolean = added[0].ownerFace === '' || added[0].viewCount <= 0 || added[0].ownerMid <= 0 || added[0].ownerName === '';
      if (firstBv !== '') {
        const warmAdded: WarmVideoEntry | null = PlayPreloadCache.warmVideo(
          firstBv,
          added[0].cid,
          this.resolveStoryQuality(),
          needFirstMeta,
          true
        );
        if (needFirstMeta) {
          this.ensureSlideMeta(added[0], warmAdded !== null ? warmAdded.detailTask : null);
        }
      } else if (needFirstMeta) {
        this.ensureSlideMeta(added[0]);
      }
      this.syncSlideRelation(added[0]);
      this.initialIndex = 0;
      this.currentIndex = 0;
      this.dataSource.setInitial(added);
      this.items = added;
    } else {
      const prevLen: number = this.items.length;
      this.items = this.items.concat(added);
      // 增量追加仅触发 onDataAdd，保持当前正在播放的滑块与 XComponent 零闪烁，同时让 Swiper cachedCount(1) 挂载新下一条
      this.dataSource.appendItems(added);
      // 修复单条进页或滑到批末时：新数据补齐后立即为 currentIndex + 1 启动预加载
      if (this.currentIndex + 1 >= prevLen && this.preloadWindowOpen) {
        this.preloadNextSlide(this.currentIndex);
      } else if (this.currentIndex + 1 >= prevLen && this.firstFrameReady) {
        this.scheduleNextPreload(this.currentIndex, this.sessionSeq);
      }
    }
    // 强去重过滤后若本批有效新条偏少且已接近列表末尾，自动补拉一轮常规流避免滑到底断流
    if (this.pageActive && added.length < 3 && this.currentIndex >= this.items.length - 3 && retryCount < 1) {
      void this.loadMoreFeed(0, '', false, retryCount + 1);
    }
  }

  private currentItem(): VideoCardItem | null {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex];
    }
    return null;
  }

  private isLiked(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.likedIds.indexOf(key) >= 0;
  }

  private isFaved(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.favedIds.indexOf(key) >= 0;
  }

  private isSelfSlideOwner(item: VideoCardItem): boolean {
    const authTick: number = this.authRefreshTick;
    if (authTick < 0) {
      return false;
    }
    const selfMid: number = storyResolveCurrentUserMid();
    return selfMid > 0 && item.ownerMid > 0 && item.ownerMid === selfMid;
  }

  private canFollowSlideOwner(item: VideoCardItem, rev: number): boolean {
    if (rev < 0) {
      return false;
    }
    return item.ownerMid > 0 && !this.isSelfSlideOwner(item);
  }

  private isOwnerFollowed(mid: number): boolean {
    return mid > 0 && this.followedMids.indexOf(mid) >= 0;
  }

  private isFollowPending(mid: number): boolean {
    return mid > 0 && this.followPendingMids.indexOf(mid) >= 0;
  }

  private setOwnerFollowedLocal(mid: number, followed: boolean): void {
    if (mid <= 0) {
      return;
    }
    const has: boolean = this.followedMids.indexOf(mid) >= 0;
    if (followed && !has) {
      this.followedMids = this.followedMids.concat([mid]);
    } else if (!followed && has) {
      this.followedMids = this.followedMids.filter((m: number) => m !== mid);
    }
  }

  private setFollowPendingLocal(mid: number, pending: boolean): void {
    if (mid <= 0) {
      return;
    }
    const has: boolean = this.followPendingMids.indexOf(mid) >= 0;
    if (pending && !has) {
      this.followPendingMids = this.followPendingMids.concat([mid]);
    } else if (!pending && has) {
      this.followPendingMids = this.followPendingMids.filter((m: number) => m !== mid);
    }
  }

  private storyFavListMaxHeight(): number {
    const h: number = this.stageH > 100 ? this.stageH : 800;
    if (h < 460) {
      return Math.max(132, Math.round(h * 0.42));
    }
    return Math.max(220, Math.min(340, Math.round(h * 0.46)));
  }

  private resolveCurrentUserMid(): number { return storyResolveCurrentUserMid(); }

  private storyFavSheetOpts(): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.favSheetOpen = false;
      this.flushStoryFavSelectionOnDismiss();
    }, false, false, true);
    opts.onWillDisappear = () => {
      this.flushStoryFavSelectionOnDismiss();
    };
    return opts;
  }

  private setStoryFavedKey(key: string, faved: boolean): void {
    if (key === '') {
      return;
    }
    const idx: number = this.favedIds.indexOf(key);
    if (faved && idx < 0) {
      this.favedIds = this.favedIds.concat([key]);
    } else if (!faved && idx >= 0) {
      const next: string[] = this.favedIds.slice();
      next.splice(idx, 1);
      this.favedIds = next;
    }
  }

  private openStoryFavPicker(mid: number, aid: number, key: string): void {
    this.favSessionToken += 1;
    const token: number = this.favSessionToken;
    this.favTargetAid = aid;
    this.favTargetMid = mid;
    this.favTargetKey = key;
    this.favLoading = true;
    this.favSubmitting = false;
    this.favLoadError = false;
    this.favLoadErrorMsg = '';
    this.favPendingCommitted = false;
    this.favInitialIds = [];
    this.favSelectedIds = [];
    this.favSheetOpen = true;
    const prevCommit: Promise<void> | null = this.favInFlightCommit;
    const loadFolders = async (): Promise<void> => {
      if (prevCommit !== null) {
        try {
          await prevCommit;
        } catch (_e) {
        }
      }
      const res: FavFoldersResult = await BiliUserApi.fetchFavFoldersDetailed(mid, aid);
      if (this.pageDisposed || token !== this.favSessionToken) {
        return;
      }
      if (!res.ok) {
        this.favLoadError = true;
        this.favLoadErrorMsg = res.message;
        this.favLoading = false;
        return;
      }
      const merged: FavFolderItem[] = mergeFavFolderCovers(res.folders, this.favFolders);
      const initIds: number[] = [];
      for (let i = 0; i < merged.length; i++) {
        if (merged[i].favState === 1) {
          initIds.push(merged[i].id);
        }
      }
      this.favFolders = merged;
      this.favInitialIds = initIds.slice();
      this.favSelectedIds = initIds.slice();
      this.favLoadError = false;
      this.favLoadErrorMsg = '';
      this.favLoading = false;
      this.setStoryFavedKey(key, initIds.length > 0);
      let needCovers: boolean = false;
      for (let i = 0; i < merged.length; i++) {
        if (merged[i].mediaCount > 0 && merged[i].cover === '') {
          needCovers = true;
          break;
        }
      }
      if (needCovers) {
        const filled: FavFolderItem[] = await BiliUserApi.fillFavFolderCovers(merged, 0, mid);
        if (!this.pageDisposed && token === this.favSessionToken) {
          this.favFolders = filled;
        }
      }
    };
    void loadFolders();
  }

  private toggleStoryFavFolder(folder: FavFolderItem): void {
    if (this.favLoading || this.favSubmitting || folder.id <= 0) {
      return;
    }
    const next: number[] = this.favSelectedIds.slice();
    const idx: number = next.indexOf(folder.id);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(folder.id);
    }
    this.favSelectedIds = next;
    Haptics.tick();
  }

  private commitStoryFavSelection(closeAfterCommit: boolean): void {
    if (this.favPendingCommitted || this.favLoading || this.favSubmitting || this.favLoadError) {
      return;
    }
    const aid: number = this.favTargetAid;
    const key: string = this.favTargetKey;
    const diff: FavSelectionDiff = computeFavDiff(this.favInitialIds, this.favSelectedIds);
    if (aid <= 0 || (diff.addIds.length === 0 && diff.delIds.length === 0)) {
      this.favPendingCommitted = true;
      if (closeAfterCommit) {
        this.favSheetOpen = false;
      }
      return;
    }
    this.favPendingCommitted = true;
    const finalSelected: number[] = this.favSelectedIds.slice();
    const foldersSnapshot: FavFolderItem[] = this.favFolders.slice();
    if (closeAfterCommit) {
      this.favSubmitting = true;
    }
    const task: Promise<void> = BiliVideoApi.dealFavoriteFoldersDetailed(aid, diff.addIds, diff.delIds).then((res: DealFavoriteResult) => {
      if (res.ok) {
        if (!this.pageDisposed) {
          this.favFolders = applyFavDeltaToFolders(this.favFolders, diff.addIds, diff.delIds);
          if (this.favTargetAid === aid) {
            this.favInitialIds = finalSelected.slice();
          }
          this.setStoryFavedKey(key, finalSelected.length > 0);
          if (closeAfterCommit) {
            this.favSubmitting = false;
            this.favSheetOpen = false;
          }
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.success();
        const msg: string = buildFavCommitToast(foldersSnapshot, diff.addIds, diff.delIds);
        if (msg !== '') {
          Toast.ok(msg);
        }
      } else {
        if (!this.pageDisposed && closeAfterCommit) {
          this.favSubmitting = false;
          this.favPendingCommitted = false;
        }
        Toast.err(res.message !== '' ? res.message : '收藏更新失败，请稍后重试');
      }
    }).catch(() => {
      if (!this.pageDisposed && closeAfterCommit) {
        this.favSubmitting = false;
        this.favPendingCommitted = false;
      }
      Toast.err('收藏更新失败，请稍后重试');
    }).finally(() => {
      if (this.favInFlightCommit === task) {
        this.favInFlightCommit = null;
      }
    });
    this.favInFlightCommit = task;
    void task;
  }

  private flushStoryFavSelectionOnDismiss(): void {
    this.commitStoryFavSelection(false);
  }

  private async openFavCurrent(forcePicker: boolean = false): Promise<void> {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可收藏到收藏夹');
      return;
    }
    Haptics.tap();
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    let aid: number = it.aid;
    if (aid <= 0 && it.bvid !== '') {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(it.bvid);
      if (detail !== null && detail.aid > 0) {
        aid = detail.aid;
      }
    }
    if (aid <= 0) {
      Toast.err('未能解析视频 ID，暂无法收藏');
      return;
    }
    const mid: number = this.resolveCurrentUserMid();
    if (mid <= 0) {
      Toast.err('登录态缺少用户 ID，请重新登录');
      return;
    }
    if (PrefsStore.settings().quickFavDefault && !forcePicker) {
      const res: FavFoldersResult = await BiliUserApi.fetchFavFoldersDetailed(mid, aid);
      if (this.pageDisposed) {
        return;
      }
      if (res.ok && res.folders.length > 0) {
        this.favFolders = mergeFavFolderCovers(res.folders, this.favFolders);
        const defaultFolder: FavFolderItem = res.folders[0];
        const alreadyInDefault: boolean = defaultFolder.favState === 1;
        const dealRes: DealFavoriteResult = await BiliVideoApi.dealFavoriteFoldersDetailed(
          aid,
          alreadyInDefault ? [] : [defaultFolder.id],
          alreadyInDefault ? [defaultFolder.id] : []
        );
        if (dealRes.ok) {
          if (!this.pageDisposed) {
            let stillFaved: boolean = !alreadyInDefault;
            if (alreadyInDefault) {
              for (let i = 1; i < res.folders.length; i++) {
                if (res.folders[i].favState === 1) {
                  stillFaved = true;
                  break;
                }
              }
            }
            this.setStoryFavedKey(key, stillFaved);
          }
          AppStorage.setOrCreate('mineAssetsTick', Date.now());
          Haptics.success();
          Toast.ok(alreadyInDefault
            ? ('已从「' + defaultFolder.title + '」移出')
            : ('已收藏至「' + defaultFolder.title + '」'));
        } else {
          Toast.err(dealRes.message !== '' ? dealRes.message : '收藏失败，请稍后重试');
        }
        return;
      }
    }
    this.openStoryFavPicker(mid, aid, key);
  }

  private isLongCommentText(content: string): boolean { return storyIsLongCommentText(content); }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private toggleCommentExpanded(key: string): void {
    Haptics.tick();
    const idx: number = this.expandedCommentIds.indexOf(key);
    const next: string[] = this.expandedCommentIds.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(key);
    }
    this.expandedCommentIds = next;
  }

  private onAuthRefresh(): void {
    this.likePendingKeys.clear();
    this.relationFetchedKeys.clear();
    this.ownerFollowSyncedMids.clear();
    this.ownerFollowFetchingMids.clear();
    this.ownerFollowRev.clear();
    this.pendingAttentionByItemId.clear();
    this.followPendingMids = [];
    if (!BiliHttp.hasLoginCookie()) {
      this.likedIds = [];
      this.favedIds = [];
      this.followedMids = [];
      return;
    }
    this.followedMids = [];
    const cur: VideoCardItem | null = this.currentItem();
    if (cur !== null) {
      this.syncSlideRelation(cur, true);
    }
  }

  private syncOwnerFollowFallback(mid: number, force: boolean = false): void {
    if (this.pageDisposed || !BiliHttp.hasLoginCookie() || mid <= 0) {
      return;
    }
    if (!force && this.ownerFollowSyncedMids.has(mid)) {
      return;
    }
    if (this.ownerFollowFetchingMids.has(mid)) {
      return;
    }
    const reqRev: number = this.ownerFollowRev.get(mid) ?? 0;
    this.ownerFollowFetchingMids.add(mid);
    void BiliUserApi.fetchOwnerCardStats(mid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
        return;
      }
      if (stats !== null && stats.hasFollowState) {
        if ((this.ownerFollowRev.get(mid) ?? 0) === reqRev && !this.isFollowPending(mid)) {
          this.setOwnerFollowedLocal(mid, stats.following);
        }
        this.ownerFollowSyncedMids.add(mid);
      }
    }).finally(() => {
      this.ownerFollowFetchingMids.delete(mid);
    });
  }

  private syncSlideRelation(item: VideoCardItem, force: boolean = false): void {
    if (!this.pageActive || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    const bvid: string = this.resolveItemBvid(item);
    if ((bvid === '' && item.aid <= 0) || key === '' || key === '0') {
      if (item.ownerMid > 0) {
        this.syncOwnerFollowFallback(item.ownerMid, force);
      }
      return;
    }
    if (!force && this.relationFetchedKeys.has(key)) {
      if (item.ownerMid > 0 && !this.ownerFollowSyncedMids.has(item.ownerMid)) {
        this.syncOwnerFollowFallback(item.ownerMid, false);
      }
      return;
    }
    this.relationFetchedKeys.add(key);
    const reqMidBefore: number = item.ownerMid;
    const reqRev: number = reqMidBefore > 0 ? (this.ownerFollowRev.get(reqMidBefore) ?? 0) : 0;
    void BiliVideoApi.fetchVideoRelation(bvid, item.aid).then((rel: VideoRelationState | null) => {
      if (rel === null) {
        this.relationFetchedKeys.delete(key);
        if (item.ownerMid > 0) {
          this.syncOwnerFollowFallback(item.ownerMid, force);
        }
        return;
      }
      if (this.pageDisposed || !BiliHttp.hasLoginCookie()) {
        return;
      }
      if (!this.likePendingKeys.has(key)) {
        if (rel.like && this.likedIds.indexOf(key) < 0) {
          this.likedIds = this.likedIds.concat([key]);
        } else if (!rel.like && this.likedIds.indexOf(key) >= 0) {
          this.likedIds = this.likedIds.filter((k: string) => k !== key);
        }
      }
      if (rel.favorite && this.favedIds.indexOf(key) < 0) {
        this.favedIds = this.favedIds.concat([key]);
      } else if (!rel.favorite && this.favedIds.indexOf(key) >= 0) {
        this.favedIds = this.favedIds.filter((k: string) => k !== key);
      }
      if (rel.hasAttention === true) {
        const effMid: number = item.ownerMid;
        if (effMid > 0) {
          if ((this.ownerFollowRev.get(effMid) ?? 0) === reqRev && !this.isFollowPending(effMid)) {
            this.setOwnerFollowedLocal(effMid, rel.attention === true);
          }
          this.ownerFollowSyncedMids.add(effMid);
        } else {
          this.pendingAttentionByItemId.set(item.id, rel.attention === true);
        }
      } else if (item.ownerMid > 0) {
        this.syncOwnerFollowFallback(item.ownerMid, force);
      }
    });
  }

  private toggleFollowSlideOwner(item: VideoCardItem): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const mid: number = item.ownerMid;
    if (mid <= 0 || this.isSelfSlideOwner(item) || this.isFollowPending(mid)) {
      return;
    }
    const already: boolean = this.isOwnerFollowed(mid);
    const next: boolean = !already;
    const nextRev: number = (this.ownerFollowRev.get(mid) ?? 0) + 1;
    this.ownerFollowRev.set(mid, nextRev);
    this.setFollowPendingLocal(mid, true);
    void BiliUserApi.modifyRelationDetailed(mid, next ? 1 : 2).then((res: RelationActionResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        this.setOwnerFollowedLocal(mid, next);
        this.ownerFollowSyncedMids.add(mid);
        if (next) {
          Haptics.success();
          Toast.ok('已关注 UP 主');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '操作失败');
      }
    }).finally(() => {
      if (!this.pageDisposed) {
        this.setFollowPendingLocal(mid, false);
      }
    });
  }

  private toggleLikeCurrent(forceLike: boolean = false): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    const bvid: string = this.resolveItemBvid(it);
    if (bvid === '' && it.aid <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    const already: boolean = this.isLiked(it);
    const next: boolean = forceLike ? true : !already;
    if (already && forceLike) {
      Haptics.confirm();
      return;
    }
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    if (this.likePendingKeys.has(key)) {
      return;
    }
    this.likePendingKeys.add(key);
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    void BiliVideoApi.likeVideoDetailed(bvid, next, it.aid).then((res: VideoActionResult) => {
      if (!this.pageActive) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked !== undefined ? res.liked : next;
        if (finalLiked) {
          if (this.likedIds.indexOf(key) < 0) {
            this.likedIds = this.likedIds.concat([key]);
          }
          Toast.ok(res.alreadySynced === true ? '你已赞过该视频' : '点赞成功');
        } else {
          this.likedIds = this.likedIds.filter((k: string) => k !== key);
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '点赞失败，请稍后重试');
      }
    }).finally(() => {
      this.likePendingKeys.delete(key);
    });
  }

  private async pickStoryCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private async pickStorySubPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null) {
      this.subReplyPics = next;
    }
  }

  private resolveItemCommentOid(item: VideoCardItem): string {
    if (item.aid > 0) {
      return String(item.aid);
    }
    return this.resolveItemBvid(item);
  }

  private syncCommentsForSlideSwitch(targetItem: VideoCardItem): void {
    const nextOid: string = this.resolveItemCommentOid(targetItem);
    if (this.commentOid === nextOid) {
      return;
    }
    this.commentOid = nextOid;
    this.commentReqSeq += 1;
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    this.comments = [];
    this.commentPage = 1;
    this.commentsHasMore = true;
    this.commentsLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.commentServerTotal = 0;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.savedCommentScrollY = 0;
    this.clearCommentScrollRestoreTimer();
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subLoading = false;
    this.subLoadingMore = false;
    this.subHasMore = true;
    this.subPage = 1;
    if (this.commentSheetOpen) {
      void this.loadStoryComments(true);
    } else {
      this.commentsLoading = false;
    }
  }

  private openCommentsCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    Haptics.tap();
    const oid: string = this.resolveItemCommentOid(it);
    this.commentOid = oid;
    this.commentReqSeq += 1;
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    this.comments = [];
    this.commentPage = 1;
    this.commentsHasMore = true;
    this.commentsLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.commentServerTotal = 0;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.savedCommentScrollY = 0;
    this.clearCommentScrollRestoreTimer();
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subEmoteOpen = false;
    this.commentsLoading = true;
    this.commentSheetExpanded = this.resolveRememberedStoryCommentExpanded();
    this.commentSheetOpen = true;
    void this.loadStoryComments(true);
  }

  private resolveStoryOwnerMid(): number {
    const it: VideoCardItem | null = this.currentItem();
    if (it !== null && it.ownerMid > 0) {
      const oid: string = this.resolveItemCommentOid(it);
      if (oid === '' || this.commentOid === '' || oid === this.commentOid) {
        return it.ownerMid;
      }
    }
    return 0;
  }

  private isStoryUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    const ownerMid: number = this.resolveStoryOwnerMid();
    return ownerMid > 0 && c.mid > 0 && c.mid === ownerMid;
  }

  private async loadStoryComments(reset: boolean): Promise<void> {
    const oid: string = this.commentOid;
    if (oid === '') {
      this.commentsLoading = false;
      this.commentsLoadingMore = false;
      return;
    }
    let reqSeq: number = this.commentReqSeq;
    if (reset) {
      reqSeq = ++this.commentReqSeq;
      this.savedCommentScrollY = 0;
      this.clearCommentScrollRestoreTimer();
      this.commentPage = 1;
      this.commentsLoading = true;
      this.commentsHasMore = true;
      this.commentsLoadingMore = false;
      this.commentLoadError = '';
      this.commentClosed = false;
      this.commentFilteredOutCount = 0;
      this.commentServerTotal = 0;
    } else {
      if (this.commentsLoading || this.commentsLoadingMore || !this.commentsHasMore) {
        return;
      }
      this.commentsLoadingMore = true;
    }
    const reqPage: number = reset ? 1 : (this.commentPage + 1);
    const reqSort: number = this.commentSortMode;
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(oid, 1, reqPage, reqSort, this.resolveStoryOwnerMid());
      if (this.pageDisposed || this.commentOid !== oid || this.commentSortMode !== reqSort || reqSeq !== this.commentReqSeq) {
        return;
      }
      const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(oid, 1);
      if (reset) {
        this.comments = list;
        this.commentPage = 1;
        this.commentClosed = meta.closed;
        this.commentLoadError = meta.ok ? '' : (meta.errorMsg !== '' ? meta.errorMsg : '评论加载失败');
        this.commentFilteredOutCount = (meta.ok && !meta.closed && list.length === 0 && meta.rawCount > 0)
          ? meta.filteredOutCount
          : 0;
        this.commentServerTotal = meta.serverTotalCount;
        this.commentsHasMore = meta.ok && !meta.closed && meta.hasMore;
        this.commentsLoading = false;
        AvatarCache.prefetchComments(list, 24);
        this.scheduleStoryMainAvatarScan(list, true);
      } else {
        if (!meta.ok) {
          this.commentsLoadingMore = false;
          Toast.info('加载更多失败：' + (meta.errorMsg !== '' ? meta.errorMsg : '请稍后重试'));
          return;
        }
        if (meta.serverTotalCount > 0) {
          this.commentServerTotal = meta.serverTotalCount;
        }
        if (list.length > 0) {
          const seen: Set<string> = new Set<string>();
          for (let i = 0; i < this.comments.length; i++) {
            seen.add(this.comments[i].rpid);
          }
          const merged: CommentItem[] = this.comments.slice();
          let added: number = 0;
          for (let i = 0; i < list.length; i++) {
            if (!seen.has(list[i].rpid)) {
              seen.add(list[i].rpid);
              merged.push(list[i]);
              added += 1;
            }
          }
          this.comments = merged;
          this.commentFilteredOutCount = 0;
          this.commentPage = reqPage;
          this.commentsHasMore = meta.hasMore;
          AvatarCache.prefetchComments(list, 24);
          this.scheduleStoryMainAvatarScan(list, false);
        } else if (meta.hasMore) {
          this.commentPage = reqPage;
          if (this.comments.length === 0) {
            this.commentFilteredOutCount += meta.filteredOutCount;
          }
          this.commentsHasMore = true;
        } else {
          this.commentsHasMore = false;
        }
        this.commentsLoadingMore = false;
      }
    } catch (_e) {
      if (!this.pageDisposed && this.commentOid === oid && reqSeq === this.commentReqSeq) {
        if (reset) {
          this.commentLoadError = '评论加载异常';
          this.commentsLoading = false;
        } else {
          this.commentsLoadingMore = false;
        }
      }
    }
  }

  private switchStoryCommentSort(mode: number): void {
    if (this.commentSortMode === mode) {
      return;
    }
    Haptics.tick();
    this.commentSortMode = mode;
    this.savedCommentScrollY = 0;
    this.clearCommentScrollRestoreTimer();
    this.comments = [];
    void this.loadStoryComments(true);
  }

  private cloneStoryCommentWithLike(cur: CommentItem, nextLike: boolean): CommentItem { return storyCloneCommentWithLike(cur, nextLike); }

  private syncStoryMainAndSubRootLike(rpid: string, nextLike: boolean): void {
    if (this.subRoot !== null && this.subRoot.rpid === rpid) {
      this.subRoot = this.cloneStoryCommentWithLike(this.subRoot, nextLike);
    }
    let changed: boolean = false;
    const arr: CommentItem[] = this.comments.slice();
    for (let i = 0; i < arr.length; i++) {
      if (arr[i].rpid === rpid) {
        arr[i] = this.cloneStoryCommentWithLike(arr[i], nextLike);
        changed = true;
      }
    }
    if (changed) {
      this.comments = arr;
    }
  }

  private toggleStoryCommentLike(c: CommentItem, _idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncStoryMainAndSubRootLike(c.rpid, nextLike);
      } else if (!ok) {
        Toast.err('点赞失败');
      }
    });
  }

  private toggleStorySubRootLike(): void {
    if (this.subRoot === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const c: CommentItem = this.subRoot;
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncStoryMainAndSubRootLike(c.rpid, nextLike);
      } else if (!ok) {
        Toast.err('点赞失败');
      }
    });
  }

  private hasStoryUpReplied(c: CommentItem): boolean {
    if (c.upReplied === true) {
      return true;
    }
    for (let i = 0; i < c.subReplies.length; i++) {
      if (this.isStoryUpComment(c.subReplies[i])) {
        return true;
      }
    }
    return false;
  }

  private clearCommentScrollRestoreTimer(): void {
    if (this.commentScrollRestoreTimer >= 0) {
      clearTimeout(this.commentScrollRestoreTimer);
      this.commentScrollRestoreTimer = -1;
    }
  }

  private closeStorySubReplies(): void {
    this.subRoot = null;
    this.subReplyTarget = null;
    this.subEmoteOpen = false;
    const targetY: number = this.savedCommentScrollY;
    if (targetY > 1) {
      this.clearCommentScrollRestoreTimer();
      this.commentScrollRestoreTimer = setTimeout(() => {
        this.commentScrollRestoreTimer = -1;
        if (this.pageDisposed || !this.commentSheetOpen || this.subRoot !== null) {
          return;
        }
        try {
          const off = this.commentListScroller.currentOffset();
          const curY: number = off !== undefined ? off.yOffset : 0;
          if (Number.isFinite(curY) && curY < 1 && targetY > 20) {
            this.commentListScroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: false });
          }
        } catch (_e) {
        }
      }, 32);
    }
  }

  private openStorySubReplies(c: CommentItem): void {
    Haptics.tap();
    this.clearCommentScrollRestoreTimer();
    if (this.subRoot === null) {
      try {
        const off = this.commentListScroller.currentOffset();
        const curY: number = off !== undefined ? off.yOffset : 0;
        this.savedCommentScrollY = Number.isFinite(curY) && curY > 0 ? curY : 0;
      } catch (_e) {
        this.savedCommentScrollY = 0;
      }
    }
    this.subRoot = c;
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subReplies = c.subReplies.slice();
    this.subPage = 1;
    this.subHasMore = true;
    this.subLoadingMore = false;
    this.subLoading = true;
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    const targetRpid: string = c.rpid;
    void BiliVideoApi.fetchSubComments(c.oid, c.type, c.rpid, 1, this.resolveStoryOwnerMid()).then((list: CommentItem[]) => {
      if (this.subRoot !== null && this.subRoot.rpid === targetRpid) {
        if (list.length > 0) {
          this.subReplies = list;
          AvatarCache.prefetchComments(list, 20);
          this.scheduleStorySubAvatarScan(list, true);
        }
        this.subHasMore = list.length >= 10;
        this.subLoading = false;
      }
    });
  }

  private async loadMoreStorySubReplies(): Promise<void> {
    if (this.subRoot === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    const root: CommentItem = this.subRoot;
    this.subLoadingMore = true;
    const nextPage: number = this.subPage + 1;
    const more: CommentItem[] = await BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, nextPage, this.resolveStoryOwnerMid());
    if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
      if (more.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.subReplies.length; i++) {
          seen.add(this.subReplies[i].rpid);
        }
        const merged: CommentItem[] = this.subReplies.slice();
        let added: number = 0;
        for (let i = 0; i < more.length; i++) {
          if (!seen.has(more[i].rpid)) {
            seen.add(more[i].rpid);
            merged.push(more[i]);
            added += 1;
          }
        }
        this.subReplies = merged;
        this.subPage = nextPage;
        this.subHasMore = added > 0 && more.length >= 10;
        AvatarCache.prefetchComments(more, 20);
        this.scheduleStorySubAvatarScan(more, false);
      } else {
        this.subHasMore = false;
      }
    }
    this.subLoadingMore = false;
  }

  private toggleStorySubReplyLike(c: CommentItem, sIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok) {
        const arr: CommentItem[] = this.subReplies.slice();
        if (sIdx >= 0 && sIdx < arr.length && arr[sIdx].rpid === c.rpid) {
          const cur: CommentItem = arr[sIdx];
          arr[sIdx] = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: Math.max(0, cur.likeCount + (nextLike ? 1 : -1)),
            replyCount: cur.replyCount, isLiked: nextLike, isDisliked: false, ctime: cur.ctime,
            location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images, jumpLinks: cur.jumpLinks,
            upLiked: cur.upLiked, upReplied: cur.upReplied,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit
          };
          this.subReplies = arr;
        }
      } else {
        Toast.err('点赞失败');
      }
    });
  }

  private submitStorySubReply(): void {
    if (this.subRoot === null) {
      return;
    }
    const raw: string = this.subReplyDraft.trim();
    if (raw === '' && this.subReplyPics.length === 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可回复评论');
      return;
    }
    if (this.subReplyUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.subRoot;
    const target: CommentItem | null = this.subReplyTarget;
    const finalMsg: string = target !== null ? ('回复 @' + target.uname + ' :' + raw) : raw;
    const parentRpid: string = target !== null ? target.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(root.oid, root.type, finalMsg, root.rpid, parentRpid, pics).then((ok: boolean) => {
      if (ok) {
        const posted: CommentItem | null = BiliVideoApi.lastPostedComment;
        this.subReplyDraft = '';
        this.subReplyPics = [];
        this.subReplyTarget = null;
        this.subEmoteOpen = false;
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        void BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, 1, this.resolveStoryOwnerMid()).then((list: CommentItem[]) => {
          if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
            let nextList: CommentItem[] = list.length > 0 ? list.slice() : this.subReplies.slice();
            if (posted !== null && posted.rpid !== '') {
              let hasPosted: boolean = false;
              for (let i = 0; i < nextList.length; i++) {
                if (nextList[i].rpid === posted.rpid) {
                  hasPosted = true;
                  break;
                }
              }
              if (!hasPosted) {
                nextList = [posted].concat(nextList);
              }
            }
            this.subReplies = nextList;
            this.subPage = 1;
            this.subHasMore = list.length >= 10;
            this.scheduleStorySubAvatarScan(nextList, true);
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '回复发送失败');
      }
    });
  }

  private confirmDeleteStoryMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.resolveStoryOwnerMid())) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      const targetOid: string = c.oid !== '' ? c.oid : this.commentOid;
      const targetType: number = c.type > 0 ? c.type : 1;
      void BiliVideoApi.deleteComment(targetOid, targetType, c.rpid).then((ok: boolean) => {
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.comments = this.comments.filter((it: CommentItem) => it.rpid !== c.rpid);
          if (this.commentServerTotal > 0) {
            this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
          }
          if (this.subRoot !== null && this.subRoot.rpid === c.rpid) {
            this.subRoot = null;
            this.subReplies = [];
            this.subReplyTarget = null;
          }
          Haptics.success();
          Toast.ok('已删除评论');
        } else {
          Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除评论失败');
        }
      });
    }, true);
  }

  private confirmDeleteStorySubReply(sc: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(sc, this.resolveStoryOwnerMid())) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subRoot;
      const targetOid: string = sc.oid !== '' ? sc.oid : (root !== null ? root.oid : this.commentOid);
      const targetType: number = sc.type > 0 ? sc.type : (root !== null && root.type > 0 ? root.type : 1);
      void BiliVideoApi.deleteComment(targetOid, targetType, sc.rpid).then((ok: boolean) => {
        if (this.pageDisposed) {
          return;
        }
        if (ok) {
          this.subReplies = this.subReplies.filter((it: CommentItem) => it.rpid !== sc.rpid);
          if (this.subReplyTarget !== null && this.subReplyTarget.rpid === sc.rpid) {
            this.subReplyTarget = null;
          }
          if (this.commentServerTotal > 0) {
            this.commentServerTotal = Math.max(0, this.commentServerTotal - 1);
          }
          Haptics.success();
          Toast.ok('已删除回复');
        } else {
          Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除回复失败');
        }
      });
    }, true);
  }

  private submitStoryComment(): void {
    const it: VideoCardItem | null = this.currentItem();
    const msg: string = this.commentDraft.trim();
    if (it === null || (msg === '' && this.commentPics.length === 0)) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.commentOid !== '' ? this.commentOid : this.resolveItemCommentOid(it);
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(oid, 1, msg, '', '', pics).then((ok: boolean) => {
      if (this.pageDisposed || this.commentOid !== oid) {
        return;
      }
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        this.commentEmoteOpen = false;
        Toast.ok(pics.length > 0 ? '带图评论已发送' : '评论已发送');
        void this.loadStoryComments(true);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '评论发送失败');
      }
    });
  }

  private openDetailCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    this.pageActive = false;
    this.clearPendingNextPrefetch();
    this.silenceAllSlots(false);
    const resolvedCid: number = this.currentCid > 0 ? this.currentCid : it.cid;
    const bv: string = this.resolveItemBvid(it);
    if (bv !== '') {
      PlayPreloadCache.warmVideo(bv, resolvedCid);
    }
    const vw: number = this.videoW > 16 ? this.videoW : (it.width !== undefined ? it.width : 0);
    const vh: number = this.videoH > 16 ? this.videoH : (it.height !== undefined ? it.height : 0);
    const p: PlayerRouteParam = {
      bvid: bv,
      aid: it.aid,
      cid: resolvedCid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: this.slideOwnerFace(it, this.itemMetaRev),
      viewCount: this.slideViewCount(it, this.itemMetaRev),
      duration: it.duration,
      startMs: this.currentMs,
      videoWidth: vw > 0 ? vw : undefined,
      videoHeight: vh > 0 ? vh : undefined,
      is360: this.activeSlideIsVr || this.activeSlideVrOn,
      argueMsg: this.slideArgueMsg(it, this.itemMetaRev) !== '' ? this.slideArgueMsg(it, this.itemMetaRev) : undefined,
      argueLink: it.argueLink,
      forcePlayerPage: true
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private submitStoryDanmaku(): void {
    const it: VideoCardItem | null = this.currentItem();
    const txt: string = this.dmDraft.trim();
    if (it === null || txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    if (this.currentCid <= 0) {
      return;
    }
    Haptics.confirm();
    const cid: number = this.currentCid;
    const bvid: string = it.bvid;
    const posMs: number = Math.max(0, Math.floor(this.currentMs));
    const sendMode: number = this.dmSendMode === 5 ? 5 : 1;
    const sendColor: number = this.dmSendColorDec;
    void BiliDanmakuApi.sendDanmaku(bvid, cid, txt, posMs, sendMode, sendColor, 25).then((ok: boolean) => {
      if (ok) {
        this.dmDraft = '';
        this.dmComposeOpen = false;
        if (!this.storyDanmakuOn) {
          this.storyDanmakuOn = true;
          const cfg: AppSettings = PrefsStore.settings();
          cfg.storyDanmakuOn = true;
          PrefsStore.saveSettings(cfg);
        }
        const localItem: DanmakuItem = {
          id: 'local_s_' + Date.now(),
          progressMs: posMs + 60,
          mode: sendMode,
          fontSize: 25,
          colorHex: danmakuColorHexOf(sendColor),
          content: txt,
          weight: 10,
          isSelf: true
        };
        const nextDm: DanmakuItem[] = this.danmakus.concat([localItem]);
        this.danmakus = nextDm;
        this.dmHitBridge.setItems(nextDm);
        this.dmHitBridge.pushLocal(localItem);
        Toast.ok('弹幕已发送');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  @Builder
  storyDanmakuSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('发一条弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F5F7FA' : '#12151C') : Tokens.fg)
        Blank()
        Text('样式设置')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#59121722' : '#A8FFFFFF') : Tokens.accentSoft)
          .border(this.isStoryDmComposeGlassActive() ? { width: 0.7, color: Tokens.accent } : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            Haptics.tap();
            this.dmComposeOpen = false;
            this.dmSettingsSheetOpen = true;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Text('滚动')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 1
            ? Tokens.accentInk
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F0F3F8' : '#181B22') : Tokens.fg))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 1
            ? Tokens.accent
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#540F141F' : '#85FFFFFF') : Tokens.surface2))
          .border((this.isStoryDmComposeGlassActive() && this.dmSendMode !== 1)
            ? { width: 0.6, color: this.themeDark ? '#38FFFFFF' : '#240F172A' }
            : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.dmSendMode = 1; })
        Text('顶部')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 5
            ? Tokens.accentInk
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F0F3F8' : '#181B22') : Tokens.fg))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 5
            ? Tokens.accent
            : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#540F141F' : '#85FFFFFF') : Tokens.surface2))
          .border((this.isStoryDmComposeGlassActive() && this.dmSendMode !== 5)
            ? { width: 0.6, color: this.themeDark ? '#38FFFFFF' : '#240F172A' }
            : { width: 0, color: Color.Transparent })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.dmSendMode = 5; })
      }
      .width('100%')

      Row({ space: 8 }) {
        ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
          Row()
            .width(22)
            .height(22)
            .borderRadius(11)
            .backgroundColor(clr.hex)
            .border({
              width: this.dmSendColorDec === clr.dec ? 2.2 : (this.isStoryDmComposeGlassActive() ? 0.9 : 0.8),
              color: this.dmSendColorDec === clr.dec
                ? Tokens.accent
                : (this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#70FFFFFF' : '#380F172A') : Tokens.line)
            })
            .onClick(() => {
              Haptics.tick();
              this.dmSendColorDec = clr.dec;
            })
        }, (clr: DanmakuSendColor) => 'sdmc_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0') + '_' + (this.isStoryDmComposeGlassActive() ? 'g1' : 'g0'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      Row({ space: 8 }) {
        TextInput({ text: this.dmDraft, placeholder: '发个友善的弹幕见证当下...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsBody)
          .fontColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#F5F7FA' : '#12151C') : Tokens.fg)
          .placeholderColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#B0BAC9' : '#4B5260') : Tokens.dim2)
          .backgroundColor(this.isStoryDmComposeGlassActive() ? (this.themeDark ? '#660D121C' : '#96FFFFFF') : Tokens.surface2)
          .border(this.isStoryDmComposeGlassActive()
            ? { width: 0.8, color: this.themeDark ? '#42FFFFFF' : '#2B0F172A' }
            : { width: 0, color: Color.Transparent })
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => { this.dmDraft = v; })
          .onSubmit(() => { this.submitStoryDanmaku(); })
        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { this.submitStoryDanmaku(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 24 })
    .backgroundColor(this.isStoryDmComposeGlassActive() ? Color.Transparent : Tokens.bg)
  }

  @Builder
  storyDanmakuSettingsSheet() {
    DanmakuQuickPanel({
      isLive: false,
      isStory: true,
      storyDanmakuOn: this.storyDanmakuOn,
      bottomInset: this.bottomInset,
      onSettingsChanged: () => {
        this.syncDanmakuFromPrefs();
      },
      onStoryToggle: (on: boolean) => {
        this.setStoryDanmakuEnabled(on);
      }
    })
  }

  @Builder
  storyFavSheet() {
    PlayerFavPickSheetView({
      favFolders: this.favFolders,
      selectedIds: this.favSelectedIds,
      initialIds: this.favInitialIds,
      loading: this.favLoading,
      submitting: this.favSubmitting,
      loadError: this.favLoadError,
      loadErrorMsg: this.favLoadErrorMsg,
      listMaxHeight: this.storyFavListMaxHeight(),
      onToggleFolder: (f: FavFolderItem) => {
        this.toggleStoryFavFolder(f);
      },
      onConfirm: () => {
        this.commitStoryFavSelection(true);
      },
      onRetry: () => {
        const mid: number = this.favTargetMid > 0 ? this.favTargetMid : this.resolveCurrentUserMid();
        if (mid > 0 && this.favTargetAid > 0) {
          this.openStoryFavPicker(mid, this.favTargetAid, this.favTargetKey);
        }
      }
    })
  }

  @Builder
  storyActionRail(item: VideoCardItem, inMaterialScope: boolean) {
    Column({ space: this.storyRailItemSpace() }) {
      Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.hand_thumbsup_fill'))
            .fontSize(this.isUltraShortStoryViewport() ? 16 : (this.isCompactStoryViewport() ? 18 : 20))
            .fontColor([this.isLiked(item)
              ? Tokens.accent
              : Mat.storyOrbIcon(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength)])
        }
        .width(this.storyOrbSize())
        .height(this.storyOrbSize())
        .borderRadius(this.storyOrbSize() / 2)
        .backgroundColor(Mat.storyOrbBg(this.hdsOn, inMaterialScope, this.materialQuality))
        .backgroundEffect(Mat.storyOrbEffect(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .border(Mat.storyOrbBorder(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .shadow(Mat.storyOrbShadow(this.hdsOn, inMaterialScope, this.materialQuality))
        .systemMaterial(Mat.storyOrb(this.hdsOn, inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        if (!this.isUltraShortStoryViewport() || item.likeCount > 0) {
          Text(item.likeCount > 0 ? Format.count(item.likeCount) : '点赞')
            .fontSize(this.isCompactStoryViewport() ? 9.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
        }
      }
      .accessibilityText('点赞')
      .onClick(() => { this.toggleLikeCurrent(false); })

      Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.message_fill'))
            .fontSize(this.isUltraShortStoryViewport() ? 15.5 : (this.isCompactStoryViewport() ? 17 : 18.5))
            .fontColor([Mat.storyOrbIcon(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength)])
        }
        .width(this.storyOrbSize())
        .height(this.storyOrbSize())
        .borderRadius(this.storyOrbSize() / 2)
        .backgroundColor(Mat.storyOrbBg(this.hdsOn, inMaterialScope, this.materialQuality))
        .backgroundEffect(Mat.storyOrbEffect(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .border(Mat.storyOrbBorder(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .shadow(Mat.storyOrbShadow(this.hdsOn, inMaterialScope, this.materialQuality))
        .systemMaterial(Mat.storyOrb(this.hdsOn, inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        if (!this.isUltraShortStoryViewport()) {
          Text('评论')
            .fontSize(this.isCompactStoryViewport() ? 9.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
        }
      }
      .accessibilityText('评论')
      .onClick(() => { this.openCommentsCurrent(); })

      Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(this.isUltraShortStoryViewport() ? 16 : (this.isCompactStoryViewport() ? 18 : 20))
            .fontColor([this.isFaved(item)
              ? Tokens.accent
              : Mat.storyOrbIcon(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength)])
        }
        .width(this.storyOrbSize())
        .height(this.storyOrbSize())
        .borderRadius(this.storyOrbSize() / 2)
        .backgroundColor(Mat.storyOrbBg(this.hdsOn, inMaterialScope, this.materialQuality))
        .backgroundEffect(Mat.storyOrbEffect(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .border(Mat.storyOrbBorder(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .shadow(Mat.storyOrbShadow(this.hdsOn, inMaterialScope, this.materialQuality))
        .systemMaterial(Mat.storyOrb(this.hdsOn, inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        if (!this.isUltraShortStoryViewport()) {
          Text('收藏')
            .fontSize(this.isCompactStoryViewport() ? 9.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
        }
      }
      .id('story_fav_btn')
      .accessibilityText('收藏')
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.actionRailTouchActive = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.actionRailTouchActive = false;
        }
      })
      .priorityGesture(
        LongPressGesture({ repeat: false, duration: 300 })
          .onAction(() => {
            this.lastFavLongPressAt = Date.now();
            if (this.longPressBoosting) {
              this.longPressBoosting = false;
              this.longPressLockArmed = false;
              this.longPressUnlockArmed = false;
              this.longPressEnteredFromLocked = false;
              this.longPressDragOffsetY = 0;
              this.playbackSpeed = this.speedBeforeBoost;
              this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
              const ctrl: AvPlayerController | null = this.activeCtrl();
              if (ctrl !== null) {
                ctrl.setLongPressBoostActive(false);
                ctrl.setSpeed(this.speedBeforeBoost);
              }
            }
            Haptics.long();
            void this.openFavCurrent(true);
          })
      )
      .onClick(() => {
        if (Date.now() - this.lastFavLongPressAt < 500) {
          return;
        }
        void this.openFavCurrent(false);
      })

      Column({ space: this.isUltraShortStoryViewport() ? 1.5 : 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(this.isUltraShortStoryViewport() ? 16 : (this.isCompactStoryViewport() ? 17.5 : 19.5))
            .fontColor([Mat.storyOrbIcon(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength)])
        }
        .width(this.storyOrbSize())
        .height(this.storyOrbSize())
        .borderRadius(this.storyOrbSize() / 2)
        .backgroundColor(Mat.storyOrbBg(this.hdsOn, inMaterialScope, this.materialQuality))
        .backgroundEffect(Mat.storyOrbEffect(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .border(Mat.storyOrbBorder(this.hdsOn, inMaterialScope, this.materialQuality, this.glassStrength))
        .shadow(Mat.storyOrbShadow(this.hdsOn, inMaterialScope, this.materialQuality))
        .systemMaterial(Mat.storyOrb(this.hdsOn, inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        if (!this.isUltraShortStoryViewport()) {
          Text('详情')
            .fontSize(this.isCompactStoryViewport() ? 9.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .textShadow({ radius: 6, color: '#B8000000', offsetY: 1 })
        }
      }
      .accessibilityText('详情')
      .onClick(() => { this.openDetailCurrent(); })
    }
    .alignItems(HorizontalAlign.Center)
    .clip(false)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.actionRailTouchActive = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.actionRailTouchActive = false;
      }
    })
  }

  /** 竖屏互动栏原生沉浸光感 TabBar 容器（置于暗色主题作用域内激活 API 26 硬件 ImmersiveMaterial 实时折射映射，确保浅色系统模式下在暗画面上图标依然明亮清晰，亮画面下自动反色） */
  @Builder
  storyCenterPlayOrb(inScope: boolean) {
    if (this.centerPlayBtnMinimal) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(48)
          .fontColor(['#F2FFFFFF'])
          .shadow({ radius: 10, color: '#8C000000', offsetX: 0, offsetY: 2 })
      }
      .width(72)
      .height(72)
      .backgroundColor(Color.Transparent)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
      .onClick(() => {
        this.resumeCurrentPlayback();
      })
    } else {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(38)
          .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#E6FFFFFF')])
      }
      .width(72)
      .height(72)
      .borderRadius(36)
      .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#66000000'))
      .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
      .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 1, color: '#33FFFFFF' }))
      .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
      .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .onClick(() => {
        this.resumeCurrentPlayback();
      })
    }
  }

  @Builder
  storyCenterPlayTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyCenterPlayOrb(true)
      }
      .width('100%')
      .height('100%')
      .padding(12)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storySendDmPillInner(inScope: boolean) {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.message'))
        .fontSize(12)
        .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#E6FFFFFF')])
      Text('发弹幕')
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#E6FFFFFF'))
        .maxLines(1)
    }
    .height(28)
    .padding({ left: 9, right: 10 })
    .borderRadius(14)
    .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#2EFFFFFF'))
    .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#26FFFFFF' }))
    .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      this.dmComposeOpen = true;
    })
  }

  @Builder
  storySendDmPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storySendDmPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storyLockedSpeedPillInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.lock_fill'))
        .fontSize(12)
        .fontColor([Tokens.accent])
      Text('锁定 ' + this.playbackSpeed + 'x · 恢复')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
    }
    .padding({ left: 13, right: 13, top: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#BF000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
    .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
    .onClick(() => {
      Haptics.soft();
      this.resetStorySpeed();
      Toast.info('已恢复 1.0x 原速');
    })
  }

  @Builder
  storyLockedSpeedPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyLockedSpeedPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storyLongPressSpeedInner(inScope: boolean) {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        SymbolGlyph(this.isStorySwipeUnlockActive()
          ? (this.longPressUnlockArmed ? $r('sys.symbol.lock_open') : $r('sys.symbol.lock_fill'))
          : $r('sys.symbol.forward_end_fill'))
          .fontSize(14)
          .fontColor([(this.longPressLockArmed || this.longPressUnlockArmed)
            ? Tokens.accent
            : Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
        Text(this.isStorySwipeUnlockActive()
          ? (this.longPressUnlockArmed
            ? ('松手恢复 ' + this.speedBeforeBoost + 'x')
            : ('已锁定 ' + this.playbackSpeed + 'x'))
          : (this.longPressLockArmed
            ? ('松手锁定 ' + this.playbackSpeed + 'x')
            : (this.playbackSpeed + 'x')))
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
      }
      Row({ space: 8 }) {
        ForEach(STORY_SPEEDS, (sp: number) => {
          Text(sp + 'x')
            .fontSize(11)
            .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.playbackSpeed === sp
              ? Tokens.accent
              : Mat.videoCtrlSubFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF'))
        }, (sp: number) => 'ssp_' + sp)
      }
      Row({ space: 4 }) {
        SymbolGlyph((this.isStorySwipeUnlockActive() && this.storySpeedUnlockModeNow() === 'slide_down')
          ? $r('sys.symbol.chevron_down')
          : $r('sys.symbol.chevron_up'))
          .fontSize(11)
          .fontColor([(this.longPressLockArmed || this.longPressUnlockArmed)
            ? Tokens.accent
            : Mat.videoCtrlSubIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF')])
        Text(this.isStorySwipeUnlockActive()
          ? (this.longPressUnlockArmed
            ? '已触发解锁区'
            : ('左右调速 · ' + (this.storySpeedUnlockModeNow() === 'slide_down' ? '下滑取消锁定' : '上滑取消锁定')))
          : (this.longPressLockArmed ? '已触发锁定区' : '左右调速 · 上滑锁定'))
          .fontSize(10.5)
          .fontColor((this.longPressLockArmed || this.longPressUnlockArmed)
            ? Tokens.accent
            : Mat.videoCtrlSubFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF'))
      }
    }
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.videoCtrlBg(
      this.isStoryControlsImmersiveActive(),
      inScope,
      this.materialQuality,
      (this.longPressLockArmed || this.longPressUnlockArmed) ? '#CC111827' : '#BF000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .border((this.longPressLockArmed || this.longPressUnlockArmed)
      ? { width: 1, color: Tokens.accent }
      : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
    .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), false, inScope, this.themeDark, this.materialQuality))
    .translate({ y: this.longPressDragOffsetY })
    .scale({
      x: (this.longPressLockArmed || this.longPressUnlockArmed) ? 1.03 : 1.0,
      y: (this.longPressLockArmed || this.longPressUnlockArmed) ? 1.03 : 1.0
    })
    .animation({ duration: 150, curve: Curve.EaseOut })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  storyLongPressSpeedTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyLongPressSpeedInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  storyPanSeekHudInner(inScope: boolean) {
    Column({ space: 4 }) {
      if (this.panSeekCancelArmed) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor(['#F87171'])
          Text('松手取消')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FCA5A5')
        }
      } else {
        Text(Format.durationMs(this.seekPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
        if (this.isPanSeeking) {
          Text('上滑取消')
            .fontSize(11)
            .fontColor(Mat.videoCtrlSubFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#B3FFFFFF'))
        }
      }
    }
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.panSeekCancelArmed
      ? '#D92B0F14'
      : Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#C4000000'))
    .backgroundEffect(this.panSeekCancelArmed
      ? undefined
      : Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .border(this.panSeekCancelArmed
      ? { width: 1, color: '#EF4444' }
      : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }))
    .shadow(this.panSeekCancelArmed
      ? undefined
      : Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(this.panSeekCancelArmed
      ? Mat.empty()
      : Mat.videoCtrl(this.isStoryControlsImmersiveActive(), false, inScope, this.themeDark, this.materialQuality))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  storyPanSeekHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyPanSeekHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  storyVrFovHudInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(14)
        .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
      Text('全景视场角 ' + Math.round(this.vrFovDeg) + '°')
        .fontSize(12.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
    }
    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#C4000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
    .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), false, inScope, this.themeDark, this.materialQuality))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  storyVrFovHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyVrFovHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  storyTopBarInner(inScope: boolean) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(19)
            .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#59000000'))
        .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
        .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
        .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
        .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
        .flexShrink(0)
        .onClick(() => {
          if (this.popCommitted) {
            return;
          }
          Haptics.tap();
          const hadPushInFlight: boolean = this.heroPushRunning;
          if (hadPushInFlight) {
            this.finishActiveHeroPushIfAny();
          }
          this.popCommitted = true;
          this.pageActive = false;
          SafeArea.leaveImmersiveBars(this.immersiveBarToken);
          SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
          this.clearPendingNextPrefetch();
          this.triggerPopWithVisualPrep(hadPushInFlight);
        })

        Blank()

        if (this.pureImmersiveMode) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left'))
              .fontSize(12)
              .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
            Text('退出纯净')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
          }
          .height(30)
          .padding({ left: 11, right: 11 })
          .borderRadius(15)
          .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
          .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#4DFFFFFF' }))
          .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.setPureImmersiveMode(false);
          })
        } else {
          if (this.activeSlideIsVr || this.activeSlideVrOn) {
            Text('360°')
              .fontSize(11.5)
              .fontWeight(this.activeSlideVrOn ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.activeSlideVrOn
                ? '#FFFFFF'
                : Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
              .height(30)
              .padding({ left: 10, right: 10 })
              .borderRadius(15)
              .backgroundColor(this.activeSlideVrOn
                ? '#CCFB7299'
                : Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#59000000'))
              .backgroundEffect(this.activeSlideVrOn ? undefined : Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
              .border(this.activeSlideVrOn
                ? { width: 0.5, color: '#E6FB7299' }
                : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }))
              .shadow(this.activeSlideVrOn ? undefined : Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
              .systemMaterial(this.activeSlideVrOn ? Mat.empty() : Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
              .textAlign(TextAlign.Center)
              .flexShrink(0)
              .onClick(() => {
                this.toggleCurrentVrMode();
              })
          }

          // 二合一弹幕开关与样式设置胶囊（置于清晰度控件前方，对齐横屏全屏布局）
          Row({ space: 0 }) {
            Text(this.storyDanmakuOn ? '弹' : '弹关')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.storyDanmakuOn
                ? Tokens.accent
                : Mat.videoCtrlSubFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF'))
              .maxLines(1)
              .padding({ left: 9, right: 6, top: 4, bottom: 4 })
              .onClick(() => {
                this.toggleStoryDanmaku();
              })
              .gesture(
                LongPressGesture({ repeat: false, duration: 350 })
                  .onAction(() => {
                    Haptics.tap();
                    this.dmSettingsSheetOpen = true;
                  })
              )
            Row()
              .width(0.5)
              .height(12)
              .backgroundColor(Mat.videoCtrlDivider(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.gearshape'))
                .fontSize(12.5)
                .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#E6FFFFFF')])
            }
            .width(26)
            .height(30)
            .padding({ right: 2 })
            .accessibilityText('弹幕设置')
            .onClick(() => {
              Haptics.tap();
              this.dmSettingsSheetOpen = true;
            })
          }
          .height(30)
          .borderRadius(15)
          .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#59000000'))
          .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }))
          .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)

          Row({ space: 4 }) {
            Text(this.activeQuality > 0
              ? storyQualityLabel(this.activeQuality)
              : storyQualityLabel(this.resolveStoryQuality()))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
              .maxLines(1)
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(10.5)
              .fontColor([Mat.videoCtrlSubIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#CCFFFFFF')])
          }
          .height(30)
          .padding({ left: 10, right: 8 })
          .borderRadius(15)
          .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#59000000'))
          .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }))
          .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .flexShrink(0)
          .onClick(() => {
            Haptics.tap();
            this.qualitySheetOpen = true;
          })

          // 纯净沉浸图标按钮（默认常驻；开启双指长按切换沉浸且手动勾选隐藏按钮时收起，暂停后仍保留「退出纯净」兜底）
          if (!(this.storyTwoFingerImmersive && this.storyHideImmersiveBtn)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.eye_slash'))
                .fontSize(14)
                .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#E6FFFFFF')])
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#59000000'))
            .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }))
            .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
            .flexShrink(0)
            .accessibilityText('纯净沉浸模式')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.setPureImmersiveMode(true);
            })
          }
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)

      // 360° 全景快捷操控胶囊栏（仅全景模式生效，靠右收拢避免遮挡画面主体与弹幕）
      if (this.activeSlideVrOn && !this.pureImmersiveMode) {
        Row({ space: 6 }) {
          Text(this.vrDragLocked ? '切视频' : '自由拖')
            .fontSize(11)
            .fontWeight(this.vrDragLocked ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.vrDragLocked
              ? '#FFFFFF'
              : Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.vrDragLocked
              ? '#CCFB7299'
              : Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
            .backgroundEffect(this.vrDragLocked ? undefined : Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .border(this.vrDragLocked
              ? { width: 0.5, color: '#E6FB7299' }
              : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
            .shadow(this.vrDragLocked ? undefined : Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .systemMaterial(this.vrDragLocked ? Mat.empty() : Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
            .onClick(() => {
              this.toggleVrDragLock();
            })
          Text(vrProjectionLabel(this.vrProjectionMode))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
            .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
            .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
            .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
            .onClick(() => {
              this.setCurrentVrProjection((this.vrProjectionMode + 1) % 3);
            })
          Row({ space: 4 }) {
            Circle()
              .width(6)
              .height(6)
              .fill(this.vrGyroOn ? Tokens.accent : '#80FFFFFF')
            Text('陀螺仪')
              .fontSize(11)
              .fontColor(this.vrGyroOn
                ? '#FFFFFF'
                : Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
          }
          .padding({ left: 8, right: 9, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.vrGyroOn
            ? '#73FB7299'
            : Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
          .backgroundEffect(this.vrGyroOn ? undefined : Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .border(this.vrGyroOn
            ? { width: 0.5, color: '#99FB7299' }
            : Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(this.vrGyroOn ? undefined : Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(this.vrGyroOn ? Mat.empty() : Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.toggleCurrentVrGyro();
          })
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(11)
              .fontColor([Mat.videoCtrlIcon(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF')])
            Text('回正')
              .fontSize(11)
              .fontColor(Mat.videoCtrlFg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#FFFFFF'))
          }
          .padding({ left: 8, right: 9, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, '#73000000'))
          .backgroundEffect(Mat.videoCtrlEffect(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .border(Mat.videoCtrlBorder(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }))
          .shadow(Mat.videoCtrlShadow(this.isStoryControlsImmersiveActive(), inScope, this.materialQuality))
          .systemMaterial(Mat.videoCtrl(this.isStoryControlsImmersiveActive(), true, inScope, this.themeDark, this.materialQuality))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            this.recenterCurrentVr();
          })
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  storyTopBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column() {
        this.storyTopBarInner(true)
      }
      .width('100%')
      .height('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .justifyContent(FlexAlign.Start)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  storyActionRailTabBar(item: VideoCardItem) {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.storyActionRail(item, true)
      }
      .width('100%')
      .height('100%')
      .padding(12)
      .clip(false)
      .backgroundColor(Color.Transparent)
    }
  }

  @Builder
  storyActionRailHost(item: VideoCardItem, idx: number) {
    if (this.useNativeStoryRailGlass(idx)) {
      WithTheme({ colorMode: ThemeColorMode.DARK }) {
        Tabs({ barPosition: BarPosition.End }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.storyActionRailTabBar(item))
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .barWidth('100%')
        .barHeight('100%')
        .divider(null)
        .width(this.storyRailHostWidth())
        .height(this.storyRailHostHeight())
        .clip(false)
        .backgroundColor(Color.Transparent)
        .transition(SmartGrip.edgeTransition(SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)))
      }
    } else {
      Stack({ alignContent: Alignment.Center }) {
        this.storyActionRail(item, false)
      }
      .width(this.storyRailHostWidth())
      .height(this.storyRailHostHeight())
      .padding(12)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .transition(SmartGrip.edgeTransition(SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)))
    }
  }

  @Builder
  storyCommentSheet() {
    // 主评论层与楼中楼层通过 Stack 分层叠加：主评论层使用 Visibility.Hidden 保持组件树与 List 滚动位置不卸载，
    // 返回主评论区时立即原位恢复，不跳回顶部
    Stack({ alignContent: Alignment.TopStart }) {
      this.storyMainCommentView()
      if (this.subRoot !== null) {
        this.storySubReplyView()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.storyCommentSheetBg())
  }

  @Builder
  storySubReplyView() {
    Column({ space: 0 }) {
      if (this.subRoot !== null) {
        // 楼中楼全部回复视图（支持无限加载、按设置隐藏楼主原消息、点赞、带图/表情回复）
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(16)
              .fontColor([Tokens.fg])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.storyCommentCtrlBg())
          .border(this.storyCommentGlassBorder())
          .onClick(() => {
            Haptics.tick();
            this.closeStorySubReplies();
          })

          Column({ space: 2 }) {
            Text('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname))
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
              .fontSize(11.5)
              .fontColor(this.storyCommentDim2Color())
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (!PrefsStore.settings().subReplyShowRoot) {
            Row({ space: 4 }) {
              SymbolGlyph(this.subRoot.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                .fontSize(14)
                .fontColor([this.subRoot.isLiked ? Tokens.accent : this.storyCommentDimColor()])
              Text(this.subRoot.likeCount > 0 ? Format.count(this.subRoot.likeCount) : '赞楼主')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.subRoot.isLiked ? Tokens.accent : this.storyCommentDimColor())
                .maxLines(1)
            }
            .id('story_sub_header_root_like_btn')
            .accessibilityText(this.subRoot.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
            .height(32)
            .padding({ left: 10, right: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.subRoot.isLiked ? Tokens.accentSoft : this.storyCommentCtrlBg())
            .border(this.subRoot.isLiked ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.toggleStorySubRootLike();
            })
          }

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.commentSheetExpanded
              ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
              : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(14.5)
              .fontColor([this.commentSheetExpanded ? Tokens.accent : this.storyCommentDimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.commentSheetExpanded ? Tokens.accentSoft : this.storyCommentCtrlBg())
          .border(this.commentSheetExpanded ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
          .accessibilityText(this.commentSheetExpanded ? '还原评论区' : '铺满评论区')
          .onClick(() => {
            this.toggleStoryCommentExpanded();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([this.storyCommentDimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.storyCommentCtrlBg())
          .border(this.storyCommentGlassBorder())
          .onClick(() => {
            this.subRoot = null;
            this.subReplyTarget = null;
            this.subEmoteOpen = false;
            this.savedCommentScrollY = 0;
            this.clearCommentScrollRestoreTimer();
            this.commentSheetOpen = false;
          })
        }
        .width('100%')
        .padding({
          left: this.isCompactStoryCommentSheet() ? 14 : 16,
          right: this.isCompactStoryCommentSheet() ? 14 : 16,
          top: this.isCompactStoryCommentSheet() ? 10 : 18,
          bottom: this.isCompactStoryCommentSheet() ? 8 : 10
        })
        .border({ width: { bottom: 0.5 }, color: this.storyCommentDividerColor() })

        if (this.subLoading && this.subReplies.length === 0) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.subReplies.length === 0 && !(PrefsStore.settings().subReplyShowRoot && this.subRoot !== null)) {
          Column() {
            Text('暂无回复，来抢个沙发吧').fontSize(Tokens.fsFoot).fontColor(this.storyCommentDim2Color())
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 12 }) {
            if (PrefsStore.settings().subReplyShowRoot && this.subRoot !== null) {
              ListItem() {
                SubReplyRootBlock({
                  root: this.subRoot,
                  replyCount: Math.max(this.subRoot.replyCount, this.subReplies.length),
                  isUpOwner: this.isStoryUpComment(this.subRoot),
                  isHighlighted: false,
                  horizontalPad: 16,
                  thumbSize: 70,
                  keyPrefix: 'ssubr_',
                  forceGlass: this.hdsOn,
                  canDelete: BiliVideoApi.canDeleteComment(this.subRoot, this.resolveStoryOwnerMid()),
                  enableTimestamps: true,
                  maxTimestampSec: this.storyVideoDurationSec(),
                  onOpenUpSpace: (rc: CommentItem) => {
                    if (rc.mid > 0) {
                      Haptics.tap();
                      this.commentSheetOpen = false;
                      const up: UpSpaceRouteParam = { mid: rc.mid, name: rc.uname, face: rc.avatar };
                      this.stack.pushPathByName('up_space', up);
                    }
                  },
                  onOpenLink: (link: CommentJumpLink) => {
                    void BiliLinkNavigator.open({
                      stack: this.stack,
                      rawUrl: link.url !== '' ? link.url : link.key,
                      titleHint: link.title,
                      isPlayerOrStoryTop: true,
                      onBeforeNavigate: () => {
                        this.commentSheetOpen = false;
                      }
                    });
                  },
                  onJumpTimestamp: (ts: number, label?: string) => {
                    this.jumpStoryTimestamp(ts, label ?? '');
                  },
                  onDelete: (rc: CommentItem) => {
                    this.confirmDeleteStoryMainComment(rc);
                  },
                  onToggleLike: (_rc: CommentItem) => {
                    this.toggleStorySubRootLike();
                  },
                  onReplyRoot: (_rc: CommentItem) => {
                    this.subReplyTarget = null;
                  }
                })
              }
            }
            if (this.subReplies.length === 0 && !this.subLoading) {
              ListItem() {
                Column() {
                  Text('暂无其他回复，在下方直接回复该评论')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.storyCommentDim2Color())
                }
                .width('100%')
                .padding({ top: 28, bottom: 20 })
                .alignItems(HorizontalAlign.Center)
              }
            }

            ForEach(this.subReplies, (sc: CommentItem, sIdx: number) => {
              ListItem() {
                if (this.isAiFolded(sc, 'ssub_' + sc.rpid)) {
                  Row() {
                    AiCommentFoldBar({
                      reason: sc.aiBotReason ?? '',
                      score: sc.aiBotScore ?? 0,
                      isRuleHit: sc.aiBotRuleHit === true,
                      canBlock: sc.mid > 0,
                      compact: true,
                      onExpand: () => { this.unfoldAiComment('ssub_' + sc.rpid); },
                      onBlock: () => { this.blockStoryAiCommentUser(sc); }
                    })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                } else {
                Row({ space: 10 }) {
                  CachedAvatarImage({
                    srcUrl: sc.avatar,
                    avatarSize: 30,
                    onTap: () => {
                      if (sc.mid > 0) {
                        Haptics.tap();
                        this.commentSheetOpen = false;
                        const up: UpSpaceRouteParam = { mid: sc.mid, name: sc.uname, face: sc.avatar };
                        this.stack.pushPathByName('up_space', up);
                      }
                    }
                  })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(sc.mid, sc.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.storyCommentDimColor())
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                        if (this.isStoryUpComment(sc)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (sc.level > 0) {
                          Text('LV' + sc.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (sc.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (AiCommentGuard.shouldShowAiTag(sc, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                          AiCommentTagBadge({
                            reason: sc.aiBotReason ?? '',
                            score: sc.aiBotScore ?? 0,
                            isRuleHit: sc.aiBotRuleHit === true
                          })
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(sc.ctime))
                        .fontSize(10.5)
                        .fontColor(this.storyCommentDim2Color())
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    RichEmoteText({
                      content: sc.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(sc.content) && !this.isCommentExpanded('ssub_' + sc.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0,
                      enableLinks: true,
                      jumpLinks: sc.jumpLinks ?? [],
                      enableTimestamps: true,
                      maxTimestampSec: this.storyVideoDurationSec(),
                      onLinkClick: (link: CommentJumpLink) => {
                        this.lastCommentLinkTapAt = Date.now();
                        void BiliLinkNavigator.open({
                          stack: this.stack,
                          rawUrl: link.url !== '' ? link.url : link.key,
                          titleHint: link.title,
                          isPlayerOrStoryTop: true,
                          onBeforeNavigate: () => {
                            this.commentSheetOpen = false;
                          }
                        });
                      },
                      onTimestampClick: (sec: number, label: string) => {
                        this.jumpStoryTimestamp(sec, label);
                      }
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(sc.content)) {
                      Text(this.isCommentExpanded('ssub_' + sc.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .onClick(() => { this.toggleCommentExpanded('ssub_' + sc.rpid); })
                    }

                    if (Format.extractTimestampSec(sc.content, this.storyVideoDurationSec()) >= 0) {
                      CommentTimestampBar({
                        content: sc.content,
                        maxDurationSec: this.storyVideoDurationSec(),
                        compact: true,
                        onJump: (sec: number, label: string) => {
                          this.jumpStoryTimestamp(sec, label);
                        }
                      })
                    }

                    if (sc.images !== undefined && sc.images.length > 0) {
                      CommentImageStrip({
                        images: sc.images,
                        thumbSize: 70,
                        keyPrefix: 'ssimg_' + sc.rpid
                      })
                    }

                    Row({ space: 4 }) {
                      Row({ space: 4 }) {
                        SymbolGlyph(sc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15)
                          .fontColor([sc.isLiked ? Tokens.accent : this.storyCommentDim2Color()])
                        Text(sc.likeCount > 0 ? Format.count(sc.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(sc.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(sc.isLiked ? Tokens.accent : this.storyCommentDim2Color())
                      }
                      .constraintSize({ minWidth: 50, minHeight: 36 })
                      .padding({ top: 7, bottom: 7, left: 8, right: 12 })
                      .margin({ left: -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => { this.toggleStorySubReplyLike(sc, sIdx); })

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(13.5)
                          .fontColor([this.storyCommentDim2Color()])
                        Text('回复')
                          .fontSize(12)
                          .fontColor(this.storyCommentDim2Color())
                      }
                      .constraintSize({ minWidth: 60, minHeight: 36 })
                      .padding({ top: 7, bottom: 7, left: 10, right: 12 })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.subReplyTarget = sc;
                      })

                      if (sc.location !== '') {
                        Text(sc.location.replace('IP属地：', ''))
                          .fontSize(10.5)
                          .fontColor(this.storyCommentDim2Color())
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                      } else if (BiliVideoApi.canDeleteComment(sc, this.resolveStoryOwnerMid())) {
                        Blank()
                      }

                      if (BiliVideoApi.canDeleteComment(sc, this.resolveStoryOwnerMid())) {
                        Row({ space: 2 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(12.5)
                            .fontColor([this.storyCommentDim2Color()])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(this.storyCommentDim2Color())
                        }
                        .constraintSize({ minHeight: 36 })
                        .padding({ top: 7, bottom: 7, left: 8, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.confirmDeleteStorySubReply(sc);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                .alignItems(VerticalAlign.Top)
                }
              }
            }, (sc: CommentItem) => sc.rpid + '_' + (sc.isLiked ? '1' : '0') + '_' + sc.likeCount + '_' + (this.isCommentExpanded('ssub_' + sc.rpid) ? 'e' : 'c') + '_' + (this.isStoryUpComment(sc) ? 'u' : '') + (sc.upLiked === true ? 'l' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(sc, 'ssub_' + sc.rpid) ? ('af' + (sc.aiBotRuleHit === true ? 'r' : '') + (sc.aiBotScore ?? 0) + (sc.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(sc, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (sc.aiBotRuleHit === true ? 'r' : '') + (sc.aiBotScore ?? 0)) : 'an')))

            ListItem() {
              Row() {
                if (this.subLoadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                } else if (!this.subHasMore) {
                  Text('已显示全部回复').fontSize(11).fontColor(this.storyCommentDim2Color())
                } else {
                  Text('上滑加载更多回复').fontSize(11).fontColor(this.storyCommentDim2Color())
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({
            top: (PrefsStore.settings().subReplyShowRoot && this.subRoot !== null) ? 0 : (this.isCompactStoryCommentSheet() ? 6 : 10),
            bottom: this.isCompactStoryCommentSheet() ? 4 : 6
          })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onReachEnd(() => {
            void this.loadMoreStorySubReplies();
          })
        }

        Column({ space: 6 }) {
          if (this.subReplyTarget !== null) {
            Row({ space: 8 }) {
              Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
                .fontSize(11.5)
                .fontColor(Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text('取消')
                .fontSize(11.5)
                .fontColor(this.storyCommentDim2Color())
                .padding({ left: 4, right: 4, top: 2, bottom: 2 })
                .flexShrink(0)
                .onClick(() => { this.subReplyTarget = null; })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          CommentPicStrip({
            pics: this.subReplyPics,
            uploading: this.subReplyUploading,
            onRemove: (idx: number) => {
              const next: UploadedDynPic[] = this.subReplyPics.slice();
              next.splice(idx, 1);
              this.subReplyPics = next;
            },
            onAddMore: () => { void this.pickStorySubPics(); }
          })
          if (this.subEmoteOpen) {
            EmotePickerBar({
              onPick: (token: string) => {
                this.subReplyDraft = this.subReplyDraft + token;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? Tokens.accent : this.storyCommentDimColor()])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.subReplyPics.length > 0 ? Tokens.accentSoft : this.storyCommentCtrlBg())
            .border(this.subReplyPics.length > 0 ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
            .onClick(() => {
              Haptics.tap();
              void this.pickStorySubPics();
            })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face'))
                .fontSize(17)
                .fontColor([this.subEmoteOpen ? Tokens.accent : this.storyCommentDimColor()])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.subEmoteOpen ? Tokens.accentSoft : this.storyCommentCtrlBg())
            .border(this.subEmoteOpen ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
            .onClick(() => {
              Haptics.tick();
              this.subEmoteOpen = !this.subEmoteOpen;
            })

            TextArea({
              text: this.subReplyDraft,
              placeholder: this.subReplyTarget !== null ? ('回复 @' + this.subReplyTarget.uname + '...') : '回复这条评论...'
            })
              .layoutWeight(1)
              .constraintSize({ minHeight: 38, maxHeight: 108 })
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(this.storyCommentDim2Color())
              .placeholderFont({ size: Tokens.fsBody })
              .backgroundColor(this.storyCommentCtrlBg())
              .border(this.storyCommentGlassBorder())
              .borderRadius(19)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
              .onChange((v: string) => { this.subReplyDraft = v; })
              .onSubmit((enterKey: EnterKeyType) => {
                if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                  this.submitStorySubReply();
                }
              })
            Text('发送')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => { this.submitStorySubReply(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
        }
        .width('100%')
        .padding({
          left: this.isCompactStoryCommentSheet() ? 12 : 14,
          right: this.isCompactStoryCommentSheet() ? 12 : 14,
          top: 6,
          bottom: this.isCompactStoryCommentSheet() ? 10 : 18
        })
        .border({ width: { top: 0.5 }, color: this.storyCommentDividerColor() })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.storyCommentSheetBg())
  }

  @Builder
  storyMainCommentView() {
    Column({ space: 0 }) {
        // 主评论列表（支持无限分页上滑加载、按热度/按时间排序、点赞、内联热评预览与点击进入楼中楼）
        Row({ space: 8 }) {
          Text('评论 ' + (this.commentServerTotal > 0
            ? Format.count(this.commentServerTotal)
            : (this.comments.length > 0 ? String(this.comments.length) : '')))
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)

          Row({ space: 4 }) {
            Text('按热度')
              .fontSize(11.5)
              .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.commentSortMode === 3 ? Tokens.accent : this.storyCommentDim2Color())
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Color.Transparent)
              .onClick(() => { this.switchStoryCommentSort(3); })
            Text('按时间')
              .fontSize(11.5)
              .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.commentSortMode === 2 ? Tokens.accent : this.storyCommentDim2Color())
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.commentSortMode === 2 ? Tokens.accentSoft : Color.Transparent)
              .onClick(() => { this.switchStoryCommentSort(2); })
          }

          Blank()
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.commentSheetExpanded
              ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
              : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(14.5)
              .fontColor([this.commentSheetExpanded ? Tokens.accent : this.storyCommentDimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.commentSheetExpanded ? Tokens.accentSoft : this.storyCommentCtrlBg())
          .border(this.commentSheetExpanded ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
          .accessibilityText(this.commentSheetExpanded ? '还原评论区' : '铺满评论区')
          .onClick(() => {
            this.toggleStoryCommentExpanded();
          })
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([this.storyCommentDimColor()])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(this.storyCommentCtrlBg())
          .border(this.storyCommentGlassBorder())
          .onClick(() => {
            this.commentSheetOpen = false;
          })
        }
        .width('100%')
        .padding({
          left: this.isCompactStoryCommentSheet() ? 14 : 16,
          right: this.isCompactStoryCommentSheet() ? 14 : 16,
          top: this.isCompactStoryCommentSheet() ? 10 : 18,
          bottom: this.isCompactStoryCommentSheet() ? 8 : 10
        })
        .border({ width: { bottom: 0.5 }, color: this.storyCommentDividerColor() })

        if (this.commentOid !== '') {
          DafeiyuCommentBanner({
            oid: this.commentOid,
            commentType: 1,
            inSheet: true,
            compact: true,
            padH: this.isCompactStoryCommentSheet() ? 14 : 16,
            padTop: this.isCompactStoryCommentSheet() ? 4 : 6,
            padBottom: 2,
            onBatchBlock: (mids: number[]) => { this.batchBlockStoryAiMids(mids); },
            onOpenFullSettings: () => {
              this.commentSheetOpen = false;
              this.stack.pushPathByName('settings_dafeiyu', null);
            }
          })
        }

        if (this.commentsLoading) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.comments.length === 0) {
          Column({ space: 10 }) {
            if (this.commentClosed) {
              Text('该视频已关闭评论区').fontSize(Tokens.fsFoot).fontColor(this.storyCommentDim2Color())
            } else if (this.commentLoadError !== '') {
              Text('评论加载失败：' + this.commentLoadError)
                .fontSize(Tokens.fsFoot)
                .fontColor(this.storyCommentDimColor())
                .textAlign(TextAlign.Center)
                .padding({ left: 24, right: 24 })
              Text('重新加载')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  void this.loadStoryComments(true);
                })
            } else if (this.commentFilteredOutCount > 0) {
              Text('当前页 ' + this.commentFilteredOutCount + ' 条评论已被筛选规则隐藏')
                .fontSize(Tokens.fsFoot)
                .fontColor(this.storyCommentDimColor())
                .textAlign(TextAlign.Center)
                .padding({ left: 24, right: 24 })
              Row({ space: 10 }) {
                if (this.commentsHasMore) {
                  Text(this.commentsLoadingMore ? '加载中...' : '加载下一页')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      void this.loadStoryComments(false);
                    })
                }
                Text('调整筛选')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.commentSheetOpen = false;
                    this.stack.pushPathByName('settings_dyn_comment', null);
                  })
              }
            } else {
              Text('暂无评论，来抢个沙发').fontSize(Tokens.fsFoot).fontColor(this.storyCommentDim2Color())
              if (this.commentServerTotal > 0) {
                Text('刷新评论')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.loadStoryComments(true);
                  })
              }
            }
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          List({ space: 14, scroller: this.commentListScroller }) {
            ForEach(this.comments, (c: CommentItem, cIdx: number) => {
              ListItem() {
                if (this.isAiFolded(c, 'sm_' + c.rpid)) {
                  Row() {
                    AiCommentFoldBar({
                      reason: c.aiBotReason ?? '',
                      score: c.aiBotScore ?? 0,
                      isRuleHit: c.aiBotRuleHit === true,
                      canBlock: c.mid > 0,
                      onExpand: () => { this.unfoldAiComment('sm_' + c.rpid); },
                      onBlock: () => { this.blockStoryAiCommentUser(c); }
                    })
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                } else {
                Row({ space: 10 }) {
                  CachedAvatarImage({
                    srcUrl: c.avatar,
                    avatarSize: 32,
                    onTap: () => {
                      if (c.mid > 0) {
                        Haptics.tap();
                        this.commentSheetOpen = false;
                        const up: UpSpaceRouteParam = { mid: c.mid, name: c.uname, face: c.avatar };
                        this.stack.pushPathByName('up_space', up);
                      }
                    }
                  })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(c.mid, c.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.storyCommentDimColor())
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                        if (this.isStoryUpComment(c)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.level > 0) {
                          Text('LV' + c.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.isTop) {
                          Text('置顶')
                            .fontSize(9.5)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                          AiCommentTagBadge({
                            reason: c.aiBotReason ?? '',
                            score: c.aiBotScore ?? 0,
                            isRuleHit: c.aiBotRuleHit === true
                          })
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(c.ctime))
                        .fontSize(10.5)
                        .fontColor(this.storyCommentDim2Color())
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    RichEmoteText({
                      content: c.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded('sm_' + c.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0,
                      enableLinks: true,
                      jumpLinks: c.jumpLinks ?? [],
                      enableTimestamps: true,
                      maxTimestampSec: this.storyVideoDurationSec(),
                      onLinkClick: (link: CommentJumpLink) => {
                        this.lastCommentLinkTapAt = Date.now();
                        void BiliLinkNavigator.open({
                          stack: this.stack,
                          rawUrl: link.url !== '' ? link.url : link.key,
                          titleHint: link.title,
                          isPlayerOrStoryTop: true,
                          onBeforeNavigate: () => {
                            this.commentSheetOpen = false;
                          }
                        });
                      },
                      onTimestampClick: (sec: number, label: string) => {
                        this.jumpStoryTimestamp(sec, label);
                      }
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                      Text(this.isCommentExpanded('sm_' + c.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .onClick(() => { this.toggleCommentExpanded('sm_' + c.rpid); })
                    }

                    if (Format.extractTimestampSec(c.content, this.storyVideoDurationSec()) >= 0) {
                      CommentTimestampBar({
                        content: c.content,
                        maxDurationSec: this.storyVideoDurationSec(),
                        onJump: (sec: number, label: string) => {
                          this.jumpStoryTimestamp(sec, label);
                        }
                      })
                    }

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 72,
                        keyPrefix: 'simg_' + c.rpid
                      })
                    }

                    Row({ space: 14 }) {
                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(13.5)
                          .fontColor([c.isLiked ? Tokens.accent : this.storyCommentDim2Color()])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(11)
                          .fontColor(c.isLiked ? Tokens.accent : this.storyCommentDim2Color())
                      }
                      .padding({ top: 3, bottom: 3, right: 6 })
                      .onClick(() => { this.toggleStoryCommentLike(c, cIdx); })

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(13)
                          .fontColor([this.storyCommentDim2Color()])
                        Text(c.replyCount > 0 ? String(c.replyCount) : '回复')
                          .fontSize(11)
                          .fontColor(this.storyCommentDim2Color())
                      }
                      .padding({ top: 3, bottom: 3, left: 2, right: 6 })
                      .onClick(() => { this.openStorySubReplies(c); })

                      if (c.location !== '') {
                        Text(c.location.replace('IP属地：', ''))
                          .fontSize(10.5)
                          .fontColor(this.storyCommentDim2Color())
                      }

                      if (BiliVideoApi.canDeleteComment(c, this.resolveStoryOwnerMid())) {
                        Blank()
                        Row({ space: 2 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(12)
                            .fontColor([this.storyCommentDim2Color()])
                          Text('删除')
                            .fontSize(11)
                            .fontColor(this.storyCommentDim2Color())
                        }
                        .padding({ top: 3, bottom: 3, left: 6, right: 2 })
                        .alignItems(VerticalAlign.Center)
                        .onClick(() => {
                          this.confirmDeleteStoryMainComment(c);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    // 楼中楼预览卡片（点击直接展开全部楼中楼回复）
                    if (c.subReplies.length > 0 || c.replyCount > 0) {
                      Column({ space: 4 }) {
                        ForEach(c.subReplies.slice(0, 2), (sr: CommentItem) => {
                          if (this.isAiFolded(sr, 'sprv_' + sr.rpid)) {
                            Text(sr.aiBotRuleHit === true
                              ? ('已折叠大肥鱼回复（' + (sr.aiBotReason ?? '命中大肥鱼规则') + '）')
                              : ('已折叠疑似 AI 回复（' + (sr.aiBotReason ?? '疑似AI特征') + ' · ' + Math.round(sr.aiBotScore ?? 0) + '%）'))
                              .fontSize(11.5)
                              .fontColor(this.storyCommentDim2Color())
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .width('100%')
                          } else {
                          Row({ space: 4 }) {
                            if (this.isStoryUpComment(sr)) {
                              Text('UP')
                                .fontSize(8.5)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                .borderRadius(3)
                                .backgroundColor(Tokens.accent)
                                .margin({ top: 1.5 })
                                .flexShrink(0)
                            }
                            Column() {
                              RichEmoteText({
                                content: PrefsStore.formatUpName(sr.mid, sr.uname) + '：' + sr.content,
                                fontSizeVal: 12,
                                fontColorVal: this.storyCommentDimColor(),
                                lineHeightVal: 17,
                                maxLinesVal: 2,
                                enableLinks: true,
                                clickableLinks: false,
                                jumpLinks: sr.jumpLinks ?? []
                              })
                            }
                            .layoutWeight(1)
                            .alignItems(HorizontalAlign.Start)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Top)
                          }
                        }, (sr: CommentItem) => 'sprv_' + sr.rpid + '_' + (this.isStoryUpComment(sr) ? 'u' : '') + '_' + (this.isAiFolded(sr, 'sprv_' + sr.rpid) ? ('af' + (sr.aiBotRuleHit === true ? 'r' : '') + (sr.aiBotScore ?? 0) + (sr.aiBotReason ?? '')) : 'an'))

                        Row({ space: 2 }) {
                          Text(this.hasStoryUpReplied(c)
                            ? (Math.max(c.replyCount, c.subReplies.length) > 1
                              ? ('UP主等人共 ' + Math.max(c.replyCount, c.subReplies.length) + ' 条回复')
                              : 'UP主共 1 条回复')
                            : ('共 ' + Math.max(c.replyCount, c.subReplies.length) + ' 条回复'))
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(11)
                            .fontColor([Tokens.accent])
                        }
                        .padding({ top: 1 })
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .margin({ top: 2 })
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(this.storyCommentCardBg())
                      .border(this.storyCommentGlassBorder())
                      .alignItems(HorizontalAlign.Start)
                      .onClick(() => { this.openStorySubReplies(c); })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                .alignItems(VerticalAlign.Top)
                .onClick(() => {
                  if ((Date.now() - this.lastCommentLinkTapAt) < 280) {
                    return;
                  }
                  this.openStorySubReplies(c);
                })
                }
              }
            }, (c: CommentItem) => c.oid + '_' + c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + (this.isCommentExpanded('sm_' + c.rpid) ? 'e' : 'c') + '_' + (this.isStoryUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (this.hasStoryUpReplied(c) ? 'r' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(c, 'sm_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')))

            ListItem() {
              Row() {
                if (this.commentsLoadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                } else if (!this.commentsHasMore) {
                  Text(!BiliHttp.hasLoginCookie() && this.comments.length <= 5 && this.commentServerTotal > this.comments.length
                    ? '登录后可查看更多评论'
                    : '已加载全部评论')
                    .fontSize(11)
                    .fontColor(this.storyCommentDim2Color())
                } else {
                  Text('上滑或点击加载更多评论')
                    .fontSize(11)
                    .fontColor(this.storyCommentDim2Color())
                    .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                    .onClick(() => {
                      void this.loadStoryComments(false);
                    })
                }
              }
              .width('100%')
              .height(40)
              .justifyContent(FlexAlign.Center)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({
            top: this.isCompactStoryCommentSheet() ? 6 : 10,
            bottom: this.isCompactStoryCommentSheet() ? 4 : 6
          })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onReachEnd(() => {
            void this.loadStoryComments(false);
          })
        }

        Column({ space: 6 }) {
          CommentPicStrip({
            pics: this.commentPics,
            uploading: this.commentUploading,
            onRemove: (idx: number) => {
              const next: UploadedDynPic[] = this.commentPics.slice();
              next.splice(idx, 1);
              this.commentPics = next;
            },
            onAddMore: () => {
              void this.pickStoryCommentPics();
            }
          })
          if (this.commentEmoteOpen) {
            EmotePickerBar({
              onPick: (token: string) => {
                this.commentDraft = this.commentDraft + token;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : this.storyCommentDimColor()])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : this.storyCommentCtrlBg())
            .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
            .onClick(() => {
              Haptics.tap();
              void this.pickStoryCommentPics();
            })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face'))
                .fontSize(17)
                .fontColor([this.commentEmoteOpen ? Tokens.accent : this.storyCommentDimColor()])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.commentEmoteOpen ? Tokens.accentSoft : this.storyCommentCtrlBg())
            .border(this.commentEmoteOpen ? { width: 0, color: Color.Transparent } : this.storyCommentGlassBorder())
            .onClick(() => {
              Haptics.tick();
              this.commentEmoteOpen = !this.commentEmoteOpen;
            })

            TextArea({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
              .layoutWeight(1)
              .constraintSize({ minHeight: 38, maxHeight: 108 })
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(this.storyCommentDim2Color())
              .placeholderFont({ size: Tokens.fsBody })
              .backgroundColor(this.storyCommentCtrlBg())
              .border(this.storyCommentGlassBorder())
              .borderRadius(19)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
              .onChange((v: string) => { this.commentDraft = v; })
              .onSubmit((enterKey: EnterKeyType) => {
                if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                  this.submitStoryComment();
                }
              })
            Text('发送')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => { this.submitStoryComment(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
        }
        .width('100%')
        .padding({
          left: this.isCompactStoryCommentSheet() ? 12 : 14,
          right: this.isCompactStoryCommentSheet() ? 12 : 14,
          top: 6,
          bottom: this.isCompactStoryCommentSheet() ? 10 : 18
        })
        .border({ width: { top: 0.5 }, color: this.storyCommentDividerColor() })
    }
    .width('100%')
    .height('100%')
    .visibility(this.subRoot === null ? Visibility.Visible : Visibility.Hidden)
    .hitTestBehavior(this.subRoot === null ? HitTestMode.Default : HitTestMode.None)
    .enabled(this.subRoot === null)
  }

  @Builder
  storyQualitySheet() {
    Scroll() {
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('竖屏清晰度与全景')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          if (this.storyFeedSourceLabel !== '') {
            Text('推荐源：' + this.storyFeedSourceLabel)
              .fontSize(11)
              .fontColor(Tokens.accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
          }
        }
        .width('100%')
        .padding({ bottom: 4 })
        .alignItems(VerticalAlign.Center)

        // 360° 全景 / VR 手动适配开关（置顶免截断，支持未打标的全景视频手动切换）
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('360° 全景模式')
              .fontSize(Tokens.fsBody)
              .fontWeight(this.activeSlideVrOn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeSlideVrOn ? Tokens.accent : Tokens.fg)
            Text(this.activeSlideVrOn ? '已开启球面全景渲染与视角交互' : '手动开启全景视角适配（VR 视频将自动开启）')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          Text(this.activeSlideVrOn ? '已开启' : '未开启')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.activeSlideVrOn ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.activeSlideVrOn ? Tokens.accent : Tokens.surface)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.activeSlideVrOn ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          this.qualitySheetOpen = false;
          this.toggleCurrentVrMode();
        })

        ForEach(this.storyQualityOptions(), (opt: StoryQualityOption) => {
          Row({ space: 10 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(PrefsStore.settings().storyQuality === opt.qn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(PrefsStore.settings().storyQuality === opt.qn ? Tokens.accent : Tokens.fg)
              .layoutWeight(1)
            if (opt.qn === 0 && this.activeQuality > 0) {
              Text('当前 ' + storyQualityLabel(this.activeQuality))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            } else if (opt.qn === 126 && !SafeArea.isDisplayDolbyVisionSupported()) {
              Text('自动降级')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            }
            if (PrefsStore.settings().storyQuality === opt.qn) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([Tokens.accent])
            }
          }
          .width('100%')
          .height(44)
          .padding({ left: 14, right: 14 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(PrefsStore.settings().storyQuality === opt.qn ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            this.applyStoryQualityChoice(opt.qn);
          })
        }, (opt: StoryQualityOption) => 'sq_' + opt.qn + '_' + (PrefsStore.settings().storyQuality === opt.qn ? '1' : '0') + '_' + this.activeQuality)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 26 })
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(Tokens.bg)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.heroActive) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor('#000000')
            .opacity(this.heroScrimAlpha)
            .hitTestBehavior(HitTestMode.None)
        }

        Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        // 上下滑动翻页舞台（每条独立硬件 Surface + LazyForEach cachedCount(1) 后台 prepared 预加载 + onAnimationStart 预接力）
        if (this.items.length > 0) {
          Swiper(this.swiperCtrl) {
            LazyForEach(this.dataSource, (item: VideoCardItem, idx: number) => {
              Stack({ alignContent: Alignment.BottomStart }) {
                // 单条独立 XComponent 硬件播放舞台（按该条视频真实分辨率自适应，随手指跟手滑动零拉伸；非满高画面适度上移避让底部信息与操作区）
                Stack({ alignContent: Alignment.Center }) {
                  if (!this.heroPopFrozen) {
                    StorySlideSurface({
                      itemId: item.id,
                      slideIndex: idx,
                      renderW: this.slideRenderBox(item, this.slotVisualRev).w,
                      renderH: this.slideRenderBox(item, this.slotVisualRev).h,
                      hdrActive: idx === this.currentIndex && this.isHdrActive,
                      vrActive: this.isSlideVrActive(item.id, this.slotVisualRev),
                      onSurfaceLoaded: (sIdx: number, id: string, sid: string) => {
                        this.handleSlideSurfaceLoaded(sIdx, id, sid);
                      },
                      onNormalSurfaceDetached: (id: string, sid: string) => {
                        this.handleNormalSurfaceDetached(id, sid);
                      },
                      onVrSurfaceLoaded: (sIdx: number, id: string, vSid: string, vrCtrl: VrController) => {
                        this.handleSlideVrSurfaceLoaded(sIdx, id, vSid, vrCtrl);
                      },
                      onVrSurfaceDetached: (id: string, vSid: string) => {
                        this.handleVrSurfaceDetached(id, vSid);
                      },
                      onVrInitFailed: (id: string) => {
                        this.handleSlideVrInitFailed(id);
                      },
                      onSlideDisappeared: (id: string) => {
                        this.handleSlideDisappeared(id);
                      }
                    })
                  }

                  // 该条首帧未出、退场冻结或发生错误时显示清晰封面（与播放舞台同容器等位对齐，出首帧即移除零跳变）
                  if (!this.isSlideFrameVisible(item.id, idx, this.slotVisualRev) || this.heroPopFrozen || (idx === this.currentIndex && this.playError !== '')) {
                    Image(item.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(this.slideCoverFit(item, this.slotVisualRev))
                      .syncLoad(this.heroPopFrozen)
                      .backgroundColor('#000000')
                  }

                  if (this.heroPopFrozen && idx === this.currentIndex && this.heroPopSnap !== null) {
                    Image(this.heroPopSnap)
                      .width(this.slideRenderBox(item, this.slotVisualRev).w)
                      .height(this.slideRenderBox(item, this.slotVisualRev).h)
                      .objectFit(ImageFit.Fill)
                      .syncLoad(true)
                  }
                }
                .width('100%')
                .height('100%')
                .padding({ bottom: this.slideShiftUp(item, this.slotVisualRev) * 2 })
                .backgroundColor('#000000')

                // 竖屏 60Hz 原生弹幕叠加层（置于视频画面之上、手势与暂停/点赞/底部控条之下，确保按键始终位于弹幕上层不遮挡；弹幕列表/进度/倍速经 hitBridge 零拷贝直通）
                if (idx === this.currentIndex && this.storyDanmakuOn && !this.pureImmersiveMode && !this.heroPopFrozen && this.danmakus.length > 0) {
                  DanmakuOverlay({
                    isPlaying: this.isPlaying,
                    pausedForTransition: this.heroActive || this.windowRotating,
                    dmEnabled: this.storyDanmakuOn && !this.isBuffering && this.playError === '',
                    seekRevision: this.danmakuSeekRev,
                    opacityLevel: this.dmOpacity,
                    fontScale: this.dmFontScale,
                    displayArea: this.dmArea,
                    speedScale: this.dmSpeed,
                    lineHeightScale: this.dmLineHeight,
                    strokeStyle: this.dmStrokeStyle,
                    strokeWidth: this.dmStrokeWidth,
                    fontWeightMode: this.dmFontWeight,
                    fontFamily: this.dmFontFamily,
                    topMargin: this.dmTopMargin,
                    densityMode: this.dmDensity,
                    minWeight: this.dmMinWeight,
                    adaptiveSize: this.dmAdaptiveSize,
                    uniformWhite: this.dmUniformWhite,
                    blockScroll: this.dmBlockScroll,
                    blockTop: this.dmBlockTop,
                    blockBottom: true,
                    blockColor: this.dmBlockColor,
                    mergeDup: this.dmMergeDup,
                    mergeScaleOn: this.dmMergeScaleOn,
                    mergeThreshold: this.dmMergeThreshold,
                    mergeRate: this.dmMergeRate,
                    blockedWords: this.dmBlockedWords,
                    blockedHashes: this.dmBlockedHashes,
                    hitBridge: this.dmHitBridge
                  })
                    .width('100%')
                    .height('100%')
                    .padding({ top: this.topInset + 38 })
                    .hitTestBehavior(HitTestMode.None)
                }

                // 全屏竖屏交互热区：单击暂停、双击飘心点赞、单指长按 2x 调速/上滑锁定、横滑调进度(+上滑取消)、双指捏合铺满、可选双指长按切换沉浸
                Row()
                  .width('100%')
                  .height('100%')
                  .backgroundColor('#01000000')
                  .onTouch((ev: TouchEvent) => {
                    this.handleTwoFingerImmersiveTouch(ev);
                    if (ev.touches.length === 0) {
                      return;
                    }
                    const tx: number = ev.touches[0].x;
                    const ty: number = ev.touches[0].y;
                    if (ev.type === TouchType.Down) {
                      this.lastTouchX = tx;
                      this.lastTouchY = ty;
                      this.longPressStartX = tx;
                      this.longPressStartY = ty;
                      this.longPressLockArmed = false;
                    } else if (ev.type === TouchType.Move) {
                      this.lastTouchX = tx;
                      this.lastTouchY = ty;
                      if (this.longPressBoosting) {
                        const dy: number = ty - this.longPressStartY;
                        if (this.isStorySwipeUnlockActive()) {
                          const isDown: boolean = this.storySpeedUnlockModeNow() === 'slide_down';
                          const armed: boolean = isDown ? (dy >= 44) : ((-dy) >= 44);
                          this.longPressDragOffsetY = isDown
                            ? Math.max(0, Math.min(12, dy * 0.2))
                            : Math.min(0, Math.max(-12, dy * 0.2));
                          if (armed !== this.longPressUnlockArmed) {
                            this.longPressUnlockArmed = armed;
                            Haptics.tick();
                          }
                        } else {
                          const armed: boolean = (-dy) >= 44;
                          this.longPressDragOffsetY = Math.min(0, Math.max(-12, dy * 0.2));
                          if (armed !== this.longPressLockArmed) {
                            this.longPressLockArmed = armed;
                            Haptics.tick();
                          }
                        }
                        // 迟滞死区（每档中心 ±36vp 才切档，避免指尖微颤连续反复调用 setSpeed 导致卡顿）
                        const dx: number = tx - this.longPressStartX;
                        let nextIdx: number = this.longPressCurrentIdx;
                        while (nextIdx < STORY_SPEEDS.length - 1 &&
                          dx >= (nextIdx - this.longPressBaseIdx) * 52 + 36) {
                          nextIdx += 1;
                        }
                        while (nextIdx > 0 &&
                          dx <= (nextIdx - this.longPressBaseIdx) * 52 - 36) {
                          nextIdx -= 1;
                        }
                        if (nextIdx !== this.longPressCurrentIdx) {
                          this.longPressCurrentIdx = nextIdx;
                          const nextSp: number = STORY_SPEEDS[nextIdx];
                          if (nextSp !== this.playbackSpeed) {
                            this.playbackSpeed = nextSp;
                            this.dmHitBridge.setPlaybackSpeed(nextSp);
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (ctrl !== null) {
                              ctrl.setSpeed(nextSp);
                            }
                            Haptics.tick();
                          }
                        }
                      }
                    }
                  })
                  .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                    return this.judgeStoryStageGesture(event, current);
                  })
                  .gesture(
                    GestureGroup(GestureMode.Parallel,
                      LongPressGesture({ repeat: false, duration: 320 })
                        .onAction(() => {
                          if (!this.isPlaying || this.playError !== '' || this.actionRailTouchActive || this.shouldBlockSingleFingerForTwoFinger()) {
                            return;
                          }
                          this.clearSingleTapTimer();
                          Haptics.long();
                          const wasLocked: boolean = this.speedLockedBySlide;
                          if (!wasLocked) {
                            this.speedBeforeBoost = this.playbackSpeed;
                          }
                          this.longPressStartX = this.lastTouchX;
                          this.longPressStartY = this.lastTouchY;
                          this.longPressBoosting = true;
                          this.longPressEnteredFromLocked = wasLocked;
                          this.longPressLockArmed = false;
                          this.longPressUnlockArmed = false;
                          this.longPressDragOffsetY = 0;
                          this.clearSpeedLockPillHideTimer();
                          this.speedLockPillVisible = false;
                          this.speedLockedBySlide = false;
                          const startSp: number = wasLocked
                            ? this.playbackSpeed
                            : (this.playbackSpeed > this.speedBeforeBoost ? this.playbackSpeed : 2.0);
                          let bIdx: number = 2;
                          for (let i = 0; i < STORY_SPEEDS.length; i++) {
                            if (STORY_SPEEDS[i] === startSp) {
                              bIdx = i;
                              break;
                            }
                          }
                          this.longPressBaseIdx = bIdx;
                          this.longPressCurrentIdx = bIdx;
                          this.playbackSpeed = startSp;
                          this.dmHitBridge.setPlaybackSpeed(startSp);
                          const ctrl: AvPlayerController | null = this.activeCtrl();
                          if (ctrl !== null) {
                            ctrl.setLongPressBoostActive(true);
                            ctrl.setSpeed(startSp);
                          }
                        })
                        .onActionEnd(() => {
                          if (this.longPressBoosting) {
                            const swipeUnlockMode: boolean = this.isStorySwipeUnlockActive();
                            const unlockNow: boolean = this.longPressUnlockArmed;
                            const lockNow: boolean = this.longPressLockArmed;
                            this.longPressBoosting = false;
                            this.longPressLockArmed = false;
                            this.longPressUnlockArmed = false;
                            this.longPressEnteredFromLocked = false;
                            this.longPressDragOffsetY = 0;
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (ctrl !== null) {
                              ctrl.setLongPressBoostActive(false);
                            }
                            if (swipeUnlockMode) {
                              if (unlockNow) {
                                this.clearSpeedLockPillHideTimer();
                                this.speedLockedBySlide = false;
                                this.speedLockPillVisible = false;
                                this.playbackSpeed = this.speedBeforeBoost;
                                this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                                if (ctrl !== null) {
                                  ctrl.setSpeed(this.speedBeforeBoost);
                                }
                                Haptics.soft();
                                Toast.info('已取消倍速锁定，恢复 ' + this.speedBeforeBoost + 'x');
                              } else {
                                this.speedLockedBySlide = true;
                                this.scheduleSpeedLockPillAutoHide();
                              }
                            } else if (lockNow) {
                              this.speedLockedBySlide = true;
                              this.scheduleSpeedLockPillAutoHide();
                              Haptics.success();
                              Toast.ok('已锁定 ' + this.playbackSpeed + 'x 倍速');
                            } else {
                              this.clearSpeedLockPillHideTimer();
                              this.speedLockedBySlide = false;
                              this.speedLockPillVisible = false;
                              this.playbackSpeed = this.speedBeforeBoost;
                              this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                              if (ctrl !== null) {
                                ctrl.setSpeed(this.speedBeforeBoost);
                              }
                            }
                            const liveMs: number = this.dmHitBridge.getTimeMs();
                            if (liveMs > 0 && !this.isSeeking && !this.isPanSeeking) {
                              this.currentMs = liveMs;
                            }
                          }
                        })
                        .onActionCancel(() => {
                          if (this.longPressBoosting) {
                            const keepLocked: boolean = this.isStorySwipeUnlockActive();
                            this.longPressBoosting = false;
                            this.longPressLockArmed = false;
                            this.longPressUnlockArmed = false;
                            this.longPressEnteredFromLocked = false;
                            this.longPressDragOffsetY = 0;
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (keepLocked) {
                              this.speedLockedBySlide = true;
                              this.speedLockPillVisible = !PrefsStore.settings().speedLockPillAutoHide;
                              if (ctrl !== null) {
                                ctrl.setLongPressBoostActive(false);
                              }
                            } else {
                              this.clearSpeedLockPillHideTimer();
                              this.speedLockedBySlide = false;
                              this.speedLockPillVisible = false;
                              this.playbackSpeed = this.speedBeforeBoost;
                              this.dmHitBridge.setPlaybackSpeed(this.speedBeforeBoost);
                              if (ctrl !== null) {
                                ctrl.setLongPressBoostActive(false);
                                ctrl.setSpeed(this.speedBeforeBoost);
                              }
                            }
                            const liveMs: number = this.dmHitBridge.getTimeMs();
                            if (liveMs > 0 && !this.isSeeking && !this.isPanSeeking) {
                              this.currentMs = liveMs;
                            }
                          }
                        }),
                      PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
                        .onActionStart((e: GestureEvent) => {
                          if (this.longPressBoosting || this.vrPinching || this.shouldBlockSingleFingerForTwoFinger()) {
                            return;
                          }
                          if (this.activeSlideVrOn && idx === this.currentIndex) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.clearSingleTapTimer();
                              this.vrPanning = true;
                              this.vrPanLastX = 0;
                              this.vrPanLastY = 0;
                              slot.vrCtrl.onDragStart();
                              return;
                            }
                          }
                          if (this.durationMs <= 0) {
                            return;
                          }
                          this.clearSingleTapTimer();
                          this.isPanSeeking = true;
                          this.panSeekCancelArmed = false;
                          this.panStartMs = this.currentMs;
                          this.panSeekStartOffsetX = e.offsetX;
                          this.seekPreviewMs = this.currentMs;
                        })
                        .onActionUpdate((e: GestureEvent) => {
                          if (this.vrPanning) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              const dx: number = e.offsetX - this.vrPanLastX;
                              const dy: number = e.offsetY - this.vrPanLastY;
                              this.vrPanLastX = e.offsetX;
                              this.vrPanLastY = e.offsetY;
                              slot.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, false);
                            }
                            return;
                          }
                          if (!this.isPanSeeking || this.durationMs <= 0) {
                            return;
                          }
                          const cancelNow: boolean = e.offsetY <= -48;
                          if (cancelNow !== this.panSeekCancelArmed) {
                            this.panSeekCancelArmed = cancelNow;
                            Haptics.tick();
                          }
                          if (!this.panSeekCancelArmed) {
                            const dx: number = e.offsetX - this.panSeekStartOffsetX;
                            const refW: number = Math.max(520, this.stageW);
                            const spanMs: number = Math.min(this.durationMs, 60000);
                            const absU: number = Math.abs(dx) / refW;
                            const curvedU: number = 0.48 * absU + 0.52 * absU * Math.min(1.0, absU);
                            const deltaMs: number = (dx >= 0 ? 1 : -1) * curvedU * spanMs;
                            this.seekPreviewMs = Math.max(0, Math.min(this.durationMs, this.panStartMs + deltaMs));
                          }
                        })
                        .onActionEnd((e: GestureEvent) => {
                          if (this.vrPanning) {
                            this.vrPanning = false;
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              slot.vrCtrl.onDragEnd(e.velocityX, 0, this.stageW, this.stageH, false);
                            }
                            return;
                          }
                          if (!this.isPanSeeking) {
                            return;
                          }
                          const cancelled: boolean = this.panSeekCancelArmed;
                          this.isPanSeeking = false;
                          this.panSeekCancelArmed = false;
                          if (cancelled) {
                            Toast.info('已取消进度跳转');
                          } else {
                            this.currentMs = this.seekPreviewMs;
                            this.dmHitBridge.setTimeMs(this.seekPreviewMs);
                            this.danmakuSeekRev += 1;
                            if (this.storyDanmakuOn && this.currentCid > 0) {
                              this.ensureStoryDanmakuForMs(this.seekPreviewMs, this.sessionSeq);
                            }
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (ctrl !== null) {
                              ctrl.seekTo(this.seekPreviewMs);
                            }
                          }
                        })
                        .onActionCancel(() => {
                          if (this.vrPanning) {
                            this.vrPanning = false;
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              slot.vrCtrl.onDragCancel();
                            }
                          }
                          this.isPanSeeking = false;
                          this.panSeekCancelArmed = false;
                        }),
                      PinchGesture({ fingers: 2, distance: 12 })
                        .onActionStart(() => {
                          if (this.twoFingerTriggered) {
                            return;
                          }
                          this.storyPinching = true;
                          this.clearTwoFingerHoldTimer();
                          if (this.activeSlideVrOn && idx === this.currentIndex) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.vrPinching = true;
                              this.vrPanning = false;
                              slot.vrCtrl.onPinchStart();
                              this.showVrFovHud(true);
                            }
                          }
                        })
                        .onActionUpdate((e: GestureEvent) => {
                          if (this.twoFingerTriggered) {
                            return;
                          }
                          if (this.vrPinching && this.activeSlideVrOn && idx === this.currentIndex) {
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null && Number.isFinite(e.scale) && e.scale > 0) {
                              this.vrFovDeg = Math.round(slot.vrCtrl.onPinchUpdate(e.scale));
                              this.showVrFovHud(true);
                            }
                          }
                        })
                        .onActionEnd((e: GestureEvent) => {
                          this.storyPinching = false;
                          if (this.twoFingerTriggered) {
                            if (this.vrPinching) {
                              this.vrPinching = false;
                              this.showVrFovHud(false);
                            }
                            return;
                          }
                          if (this.vrPinching) {
                            this.vrPinching = false;
                            this.showVrFovHud(false);
                            return;
                          }
                          const curFilled: boolean = this.storyManualFillOverride
                            ? this.storyFillMode
                            : (this.resolveSlideAspectMode(item, this.slotVisualRev) === 'fill');
                          if (e.scale > 1.15 && !curFilled) {
                            this.storyManualFillOverride = true;
                            this.storyFillMode = true;
                            Haptics.tick();
                            Toast.info('已切换为全屏铺满');
                          } else if (e.scale < 0.88 && curFilled) {
                            this.storyManualFillOverride = true;
                            this.storyFillMode = false;
                            Haptics.tick();
                            Toast.info('已恢复完整画面');
                          }
                        })
                        .onActionCancel(() => {
                          this.storyPinching = false;
                          if (this.vrPinching) {
                            this.vrPinching = false;
                            this.showVrFovHud(false);
                          }
                        })
                    )
                  )
                  .onClick(() => {
                    this.handleStageTap();
                  })

                // 360° 全景「自由拖」锁定层：锁定上下切屏后支持单指全向 360° 水平+俯仰拖曳、双指 FOV 缩放与可选双指长按切换沉浸
                if (idx === this.currentIndex && this.activeSlideVrOn && this.vrDragLocked) {
                  Row()
                    .width('100%')
                    .height('100%')
                    .backgroundColor('#01000000')
                    .onTouch((ev: TouchEvent) => {
                      this.handleTwoFingerImmersiveTouch(ev);
                    })
                    .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                      return this.judgeStoryStageGesture(event, current);
                    })
                    .gesture(
                      GestureGroup(GestureMode.Parallel,
                        PanGesture({ direction: PanDirection.All, distance: 8 })
                          .onActionStart(() => {
                            if (this.vrPinching || this.shouldBlockSingleFingerForTwoFinger()) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.clearSingleTapTimer();
                              this.vrPanning = true;
                              this.vrPanLastX = 0;
                              this.vrPanLastY = 0;
                              slot.vrCtrl.onDragStart();
                            }
                          })
                          .onActionUpdate((e: GestureEvent) => {
                            if (!this.vrPanning || this.vrPinching) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              const dx: number = e.offsetX - this.vrPanLastX;
                              const dy: number = e.offsetY - this.vrPanLastY;
                              this.vrPanLastX = e.offsetX;
                              this.vrPanLastY = e.offsetY;
                              slot.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, true);
                            }
                          })
                          .onActionEnd((e: GestureEvent) => {
                            if (this.vrPanning) {
                              this.vrPanning = false;
                              const slot: StoryPlayerSlot | null = this.activeSlot();
                              if (slot !== null && slot.vrCtrl !== null) {
                                slot.vrCtrl.onDragEnd(e.velocityX, e.velocityY, this.stageW, this.stageH, true);
                              }
                            }
                          })
                          .onActionCancel(() => {
                            if (this.vrPanning) {
                              this.vrPanning = false;
                              const slot: StoryPlayerSlot | null = this.activeSlot();
                              if (slot !== null && slot.vrCtrl !== null) {
                                slot.vrCtrl.onDragCancel();
                              }
                            }
                          }),
                        PinchGesture({ fingers: 2, distance: 12 })
                          .onActionStart(() => {
                            if (this.twoFingerTriggered) {
                              return;
                            }
                            this.storyPinching = true;
                            this.clearTwoFingerHoldTimer();
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (slot !== null && slot.vrCtrl !== null) {
                              this.vrPinching = true;
                              this.vrPanning = false;
                              slot.vrCtrl.onPinchStart();
                              this.showVrFovHud(true);
                            }
                          })
                          .onActionUpdate((e: GestureEvent) => {
                            if (this.twoFingerTriggered) {
                              return;
                            }
                            const slot: StoryPlayerSlot | null = this.activeSlot();
                            if (this.vrPinching && slot !== null && slot.vrCtrl !== null && Number.isFinite(e.scale) && e.scale > 0) {
                              this.vrFovDeg = Math.round(slot.vrCtrl.onPinchUpdate(e.scale));
                              this.showVrFovHud(true);
                            }
                          })
                          .onActionEnd(() => {
                            this.storyPinching = false;
                            this.vrPinching = false;
                            this.showVrFovHud(false);
                          })
                          .onActionCancel(() => {
                            this.storyPinching = false;
                            this.vrPinching = false;
                            this.showVrFovHud(false);
                          })
                      )
                    )
                    .onClick(() => {
                      this.handleStageTap();
                    })
                }

                // 暂停大播放按钮（受「暂停时显示中央暂停图标」开关控制；跟随画面中心挂载并绑定点击，点按 0ms 立即续播）
                if (idx === this.currentIndex && this.centerPlayBtn && !this.isPlaying && !this.isBuffering && this.playError === '') {
                  if (!this.centerPlayBtnMinimal && this.useNativeStoryCtrlGlass()) {
                    WithTheme({ colorMode: ThemeColorMode.DARK }) {
                      Tabs({ barPosition: BarPosition.End }) {
                        TabContent() {
                          Column()
                            .width('100%')
                            .height('100%')
                            .backgroundColor(Color.Transparent)
                            .hitTestBehavior(HitTestMode.None)
                        }
                        .tabBar(this.storyCenterPlayTabBar())
                      }
                      .vertical(false)
                      .scrollable(false)
                      .barOverlap(true)
                      .barBackgroundColor(Color.Transparent)
                      .barBackgroundBlurStyle(BlurStyle.NONE)
                      .barWidth('100%')
                      .barHeight('100%')
                      .divider(null)
                      .width(96)
                      .height(96)
                      .clip(false)
                      .backgroundColor(Color.Transparent)
                      .position({ x: '50%', y: this.slideCenterY(item, this.slotVisualRev) })
                      .markAnchor({ x: 48, y: 48 })
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                  } else {
                    Row() {
                      this.storyCenterPlayOrb(false)
                    }
                    .position({ x: '50%', y: this.slideCenterY(item, this.slotVisualRev) })
                    .markAnchor({ x: 36, y: 36 })
                  }
                }

                // 流加载失败容错面板（跟随画面中心对齐，绝不卡死转圈）
                if (idx === this.currentIndex && this.playError !== '') {
                  Column() {
                    Column({ space: 12 }) {
                      Text(this.playError)
                        .fontSize(Tokens.fsFoot)
                        .fontColor('#FFFFFF')
                      Row({ space: 10 }) {
                        Text('重试')
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accent)
                          .onClick(() => {
                            this.activateSlide(this.currentIndex, true);
                          })
                        if (this.currentIndex + 1 < this.items.length) {
                          Text('下一条')
                            .fontSize(Tokens.fsCaption)
                            .fontColor('#FFFFFF')
                            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor('#66FFFFFF')
                            .onClick(() => {
                              this.swiperCtrl.showNext();
                            })
                        }
                      }
                    }
                    .padding(18)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor('#B8000000')
                  }
                  .width('100%')
                  .height('100%')
                  .padding({ bottom: this.slideShiftUp(item, this.slotVisualRev) * 2 })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                  .hitTestBehavior(HitTestMode.Transparent)
                }

                // 底部渐变信息 + 可拖动进度条 + 精简底栏（发弹幕 / 进度条），与右侧沉浸光感互动栏分层叠放，避免底栏暗渐变遮挡互动按钮实时映射
                if (!this.pureImmersiveMode) {
                Column({ space: this.isUltraShortStoryViewport() ? 4 : 6 }) {
                  Column({ space: 5 }) {
                    if (this.itemMetaRev >= 0 && this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(item)) {
                      ChargeCoverBadge({ compact: false })
                    }
                    if (this.shouldShowStoryNotice(item, this.itemMetaRev)) {
                      StoryAiNoticePill({
                        message: this.slideArgueMsg(item, this.itemMetaRev),
                        isAigc: item.isAigc === true
                      })
                    }
                    Row({ space: 8 }) {
                      Row({ space: 8 }) {
                        if (this.slideOwnerFace(item, this.itemMetaRev) !== '') {
                          Image(this.slideOwnerFace(item, this.itemMetaRev))
                            .width(32)
                            .height(32)
                            .borderRadius(16)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor('#33FFFFFF')
                            .border({ width: 1.5, color: '#CCFFFFFF' })
                            .flexShrink(0)
                            .onError(() => {
                              this.handleAvatarLoadError(item.id, this.slideOwnerFace(item, this.itemMetaRev));
                            })
                        } else if (this.slideOwnerName(item, this.itemMetaRev) !== '') {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.person_fill'))
                              .fontSize(16)
                              .fontColor(['#CCFFFFFF'])
                          }
                          .width(32)
                          .height(32)
                          .borderRadius(16)
                          .backgroundColor('#33FFFFFF')
                          .border({ width: 1.5, color: '#CCFFFFFF' })
                          .flexShrink(0)
                        }
                        if (this.slideOwnerName(item, this.itemMetaRev) !== '') {
                          Text('@' + this.slideOwnerName(item, this.itemMetaRev))
                            .fontSize(Tokens.fsBody)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ minWidth: 0 })
                            .flexShrink(1)
                        }
                      }
                      .alignItems(VerticalAlign.Center)
                      .constraintSize({ minWidth: 0 })
                      .flexShrink(1)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        if (item.ownerMid > 0) {
                          Haptics.tap();
                          const up: UpSpaceRouteParam = {
                            mid: item.ownerMid,
                            name: this.slideOwnerName(item, this.itemMetaRev),
                            face: this.slideOwnerFace(item, this.itemMetaRev)
                          };
                          this.stack.pushPathByName('up_space', up);
                        }
                      })

                      if (this.canFollowSlideOwner(item, this.itemMetaRev)) {
                        Row() {
                          Text(this.isOwnerFollowed(item.ownerMid) ? '已关注' : '+ 关注')
                            .fontSize(this.isUltraShortStoryViewport() ? 11 : 11.5)
                            .maxFontScale(1.18)
                            .maxLines(1)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.isOwnerFollowed(item.ownerMid) ? '#E6FFFFFF' : Tokens.accentInk)
                        }
                        .id(idx === this.currentIndex ? 'story_owner_follow_btn' : ('story_owner_follow_btn_' + item.id))
                        .accessibilityText(this.isOwnerFollowed(item.ownerMid) ? '已关注，点击取消关注' : '关注 UP 主')
                        .height(this.isUltraShortStoryViewport() ? 24 : 26)
                        .padding({ left: 10, right: 10 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.isOwnerFollowed(item.ownerMid) ? '#7A1C1F26' : Tokens.accent)
                        .border({
                          width: 0.6,
                          color: this.isOwnerFollowed(item.ownerMid) ? '#52FFFFFF' : Color.Transparent
                        })
                        .opacity(this.isFollowPending(item.ownerMid) ? 0.65 : 1)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.toggleFollowSlideOwner(item);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    .hitTestBehavior(HitTestMode.Transparent)

                    Text(item.title)
                      .fontSize(this.isUltraShortStoryViewport() ? Tokens.fsFoot : Tokens.fsSub)
                      .fontColor('#F2FFFFFF')
                      .maxLines(this.isUltraShortStoryViewport() ? 1 : 2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .lineHeight(this.isUltraShortStoryViewport() ? 18 : 20)

                    Text((this.slideViewCount(item, this.itemMetaRev) > 0 ? (Format.count(this.slideViewCount(item, this.itemMetaRev)) + '播放 · ') : '') + Format.duration(item.duration))
                      .fontSize(11.5)
                      .fontColor('#B3FFFFFF')
                  }
                  .width('100%')
                  .padding(SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)
                    ? { left: this.storyOrbSize() + 18 }
                    : { right: this.storyOrbSize() + 18 })
                  .alignItems(HorizontalAlign.Start)
                  .hitTestBehavior(HitTestMode.Transparent)

                  // 底部单排控条（参考横屏全屏布局：发弹幕胶囊与进度条同一排，Slider 保持在 Tabs 作用域外杜绝拖动冲突）
                  Row({ space: 6 }) {
                    if (this.useNativeStoryCtrlGlass() && Math.abs(idx - this.currentIndex) <= 1) {
                      WithTheme({ colorMode: ThemeColorMode.DARK }) {
                        Tabs({ barPosition: BarPosition.End }) {
                          TabContent() {
                            Column()
                              .width('100%')
                              .height('100%')
                              .backgroundColor(Color.Transparent)
                              .hitTestBehavior(HitTestMode.None)
                          }
                          .tabBar(this.storySendDmPillTabBar())
                        }
                        .vertical(false)
                        .scrollable(false)
                        .barOverlap(true)
                        .barBackgroundColor(Color.Transparent)
                        .barBackgroundBlurStyle(BlurStyle.NONE)
                        .barWidth('100%')
                        .barHeight('100%')
                        .divider(null)
                        .width(76)
                        .height(38)
                        .margin({ top: -5, bottom: -5 })
                        .clip(false)
                        .flexShrink(0)
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.Transparent)
                      }
                    } else {
                      this.storySendDmPillInner(false)
                    }

                    if (!this.hidePlayerProgressBar && idx === this.currentIndex && this.durationMs > 0) {
                      Text(Format.durationMs((this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs))
                        .fontSize(10.5)
                        .fontColor('#CCFFFFFF')
                        .maxLines(1)
                        .flexShrink(0)
                      Slider({
                        value: (this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs,
                        min: 0,
                        max: Math.max(1000, this.durationMs),
                        style: SliderStyle.OutSet
                      })
                        .layoutWeight(1)
                        .height(28)
                        .trackThickness(2.5)
                        .blockSize({ width: 12, height: 12 })
                        .trackColor('#4DFFFFFF')
                        .selectedColor(Tokens.accent)
                        .blockColor('#FFFFFF')
                        .onChange((val: number, mode: SliderChangeMode) => {
                          if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                            this.isSeeking = true;
                            this.seekPreviewMs = val;
                          } else {
                            this.isSeeking = false;
                            this.currentMs = val;
                            this.dmHitBridge.setTimeMs(val);
                            this.danmakuSeekRev += 1;
                            if (this.storyDanmakuOn && this.currentCid > 0) {
                              this.ensureStoryDanmakuForMs(val, this.sessionSeq);
                            }
                            const ctrl: AvPlayerController | null = this.activeCtrl();
                            if (ctrl !== null) {
                              ctrl.seekTo(val);
                            }
                          }
                        })
                      Text(Format.durationMs(this.durationMs))
                        .fontSize(10.5)
                        .fontColor('#CCFFFFFF')
                        .maxLines(1)
                        .flexShrink(0)
                    } else {
                      Blank()
                    }
                  }
                  .width('100%')
                  .height(32)
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .padding({
                  left: this.isUltraShortStoryViewport() ? 12 : 14,
                  right: this.isUltraShortStoryViewport() ? 10 : 12,
                  top: this.isUltraShortStoryViewport() ? 14 : (this.isCompactStoryViewport() ? 22 : 36),
                  bottom: this.isCompactStoryViewport() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 8)
                })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], ['#CC000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.Transparent)

                // 独立悬浮的竖屏沉浸光感互动栏（点赞 / 评论 / 收藏 / 详情）：
                // 直接以真实尺寸通过 Edges 紧贴右侧（或智感握姿左侧）锚定并保持默认 HitTestMode，避免外层全宽 Transparent 容器把长按收藏事件穿透到下层倍速热区
                Stack({ alignContent: Alignment.Center }) {
                  this.storyActionRailHost(item, idx)
                }
                .position(
                  SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)
                    ? { left: 0, bottom: Math.max(0, this.storyActionRailBottomOffset(item, this.slotVisualRev) - 12) }
                    : { right: 0, bottom: Math.max(0, this.storyActionRailBottomOffset(item, this.slotVisualRev) - 12) }
                )
                .hitTestBehavior(HitTestMode.Default)
                }
              }
              .width('100%')
              .height('100%')
            }, (item: VideoCardItem) => item.id)
          }
          .index(this.initialIndex)
          .vertical(true)
          .loop(false)
          .disableSwipe(this.activeSlideVrOn && this.vrDragLocked)
          .cachedCount(1)
          .curve(Curve.Ease)
          .duration(280)
          .indicator(false)
          .width('100%')
          .height('100%')
          .onAnimationStart((_index: number, targetIndex: number, _extraInfo: SwiperAnimationEvent) => {
            if (targetIndex !== this.currentIndex && targetIndex >= 0 && targetIndex < this.items.length) {
              Haptics.soft();
              this.activateSlide(targetIndex, false);
            }
          })
          .onChange((idx: number) => {
            if (idx !== this.currentIndex && idx >= 0 && idx < this.items.length) {
              Haptics.soft();
              this.activateSlide(idx, false);
            }
          })
          .onAnimationEnd((idx: number, _extraInfo: SwiperAnimationEvent) => {
            if (idx !== this.currentIndex && idx >= 0 && idx < this.items.length) {
              this.activateSlide(idx, false);
            }
          })
        } else {
          LoadingProgress().width(36).height(36).color('#FFFFFF')
        }

        // 双击点赞飘心特效层
        ForEach(this.heartBursts, (hb: StoryHeartBurst) => {
          SymbolGlyph($r('sys.symbol.heart_fill'))
            .fontSize(82)
            .fontColor(['#FB7299'])
            .position({ x: hb.x - 41, y: hb.y - 41 })
            .rotate({ z: 1, angle: hb.angle })
            .scale({ x: hb.flying ? 1.38 : 0.45, y: hb.flying ? 1.38 : 0.45 })
            .translate({ y: hb.flying ? -84 : 0 })
            .opacity(hb.flying ? 0 : 1)
            .animation({ duration: 640, curve: Curve.EaseOut })
            .hitTestBehavior(HitTestMode.None)
        }, (hb: StoryHeartBurst) => 'hb_' + hb.id)

        // 全屏横滑进度 / 上滑取消预览 HUD
        if (this.isPanSeeking || this.isSeeking) {
          Column() {
            if (this.useNativeStoryCtrlGlass() && !this.panSeekCancelArmed) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.storyPanSeekHudTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(214)
                .height(78)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
              }
            } else {
              this.storyPanSeekHudInner(false)
            }
          }
          .translate({ y: -this.currentSlideShiftUp() })
          .hitTestBehavior(HitTestMode.None)
        }

        // 顶部倍速调速/锁速 HUD 浮层（严格居中适配任意屏幕宽度）
        if (this.longPressBoosting) {
          Column() {
            if (this.useNativeStoryCtrlGlass()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.storyLongPressSpeedTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(268)
                .height(94)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
              }
            } else {
              this.storyLongPressSpeedInner(false)
            }
          }
          .width('100%')
          .padding({ top: this.topInset + 44 })
          .alignItems(HorizontalAlign.Center)
          .position({ x: 0, y: 0 })
          .hitTestBehavior(HitTestMode.None)
        } else if (this.isStorySpeedLockedPillShowing()) {
          Column() {
            if (this.useNativeStoryCtrlGlass()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.storyLockedSpeedPillTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(152)
                .height(42)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            } else {
              this.storyLockedSpeedPillInner(false)
            }
          }
          .width('100%')
          .padding({ top: this.topInset + 44 })
          .alignItems(HorizontalAlign.Center)
          .position({ x: 0, y: 0 })
          .transition(Motion.pillFloatTransition())
          .hitTestBehavior(HitTestMode.Transparent)
        }

        if (this.isBuffering && this.playError === '') {
          LoadingProgress()
            .width(34)
            .height(34)
            .color('#FFFFFF')
            .translate({ y: -this.currentSlideShiftUp() })
            .hitTestBehavior(HitTestMode.None)
        }

        // 360° 全景双指缩放视场角 HUD
        if (this.activeSlideVrOn && this.vrFovHudVisible && !this.isPanSeeking && !this.isSeeking) {
          if (this.useNativeStoryCtrlGlass()) {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              Tabs({ barPosition: BarPosition.End }) {
                TabContent() {
                  Column()
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                }
                .tabBar(this.storyVrFovHudTabBar())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width(168)
              .height(42)
              .clip(false)
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
            }
          } else {
            this.storyVrFovHudInner(false)
          }
        }

        // 顶部返回按钮与右上角弹幕设置/清晰度/纯净沉浸控制栏（支持可选沉浸光感，默认原始黑色模糊）
        if (!this.pureImmersiveMode || !this.isPlaying || this.playError !== '') {
          if (this.useNativeStoryCtrlGlass()) {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              Tabs({ barPosition: BarPosition.End }) {
                TabContent() {
                  Column()
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                }
                .tabBar(this.storyTopBarTabBar())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width('100%')
              .height(this.storyTopCtrlHostHeight())
              .clip(false)
              .backgroundColor(Color.Transparent)
              .position({ x: 0, y: Math.max(0, this.topInset - 6) })
              .hitTestBehavior(HitTestMode.Transparent)
            }
          } else {
            Column() {
              this.storyTopBarInner(false)
            }
            .width('100%')
            .padding({ left: 14, right: 14 })
            .position({ x: 0, y: this.topInset + 4 })
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }

        // 独立 0x0 锚点挂载 Story 评论、收藏、清晰度、发弹幕与弹幕样式抽屉
        Row().width(0).height(0)
          .bindSheet($$this.commentSheetOpen, this.storyCommentSheet(), this.storyCommentSheetOpts())
        Row().width(0).height(0)
          .bindSheet($$this.favSheetOpen, this.storyFavSheet(), this.storyFavSheetOpts())
        Row().width(0).height(0)
          .bindSheet($$this.qualitySheetOpen, this.storyQualitySheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.qualitySheetOpen = false;
          }, false, true, true))
        Row().width(0).height(0)
          .bindSheet($$this.dmComposeOpen, this.storyDanmakuSheet(), this.storyDmComposeSheetOpts(() => {
            this.dmComposeOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmSettingsSheetOpen, this.storyDanmakuSettingsSheet(), this.storyToolSheetOpts(() => {
            this.dmSettingsSheetOpen = false;
          }, true))
      }
      .width(this.heroActive ? this.heroWinW : '100%')
      .height(this.heroActive ? this.heroWinH : '100%')
      .scale(this.heroActive
        ? { x: this.heroContentScale, y: this.heroContentScale, centerX: '50%', centerY: '50%' }
        : { x: 1, y: 1 })
      .opacity(this.heroActive ? this.heroContentOpacity : 1)
      .clip(true)
      .backgroundColor('#000000')
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100 && Number.isFinite(h) && h > 100) {
          if (Math.abs(w - this.stageW) >= 1) {
            this.stageW = w;
          }
          if (Math.abs(h - this.stageH) >= 1) {
            this.stageH = h;
          }
          this.stageMeasured = true;
          const nowLand: boolean = w > h;
          if (nowLand !== this.lastAreaLandscape) {
            this.lastAreaLandscape = nowLand;
            if (this.pureImmersiveMode && this.pageActive && !this.appBackgrounded) {
              SafeArea.syncImmersiveBarsNow();
            }
          }
        }
      })

          if (this.heroActive) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_circle_fill'))
                .fontSize(22)
                .fontColor([Tokens.accent])
            }
            .width('100%')
            .height('100%')
            .opacity(this.heroOrbIconOpacity)
            .hitTestBehavior(HitTestMode.None)

            Row()
              .width('100%')
              .height('100%')
              .borderRadius(this.heroRadius)
              .border({
                width: 1,
                color: '#59FFFFFF'
              })
              .opacity(this.heroRimOpacity)
              .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(this.heroActive ? this.heroBoxW : '100%')
        .height(this.heroActive ? this.heroBoxH : '100%')
        .borderRadius(this.heroActive ? this.heroRadius : 0)
        .backgroundColor('#000000')
        .clip(this.heroActive)
        .opacity(this.heroShellOpacity)
        .translate({ x: this.heroTx, y: this.heroTy })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100) {
          this.rootBoxW = w;
        }
        if (Number.isFinite(h) && h > 100) {
          this.rootBoxH = h;
        }
      })
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
    .onReady((ctx: NavDestinationContext) => {
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      this.willDisappearPending = false;
      const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
      if (destId !== '') {
        this.navDestId = destId;
        this.registerHeroHandlers(destId);
      }
    })
    .onWillShow(() => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
    })
    .onWillHide(() => {
      this.willHideNavPending = true;
    })
    .onActive(() => {
      this.willHideNavPending = false;
    })
    .onWillDisappear(() => {
      this.willDisappearPending = true;
    })
    .onShown((_reason?: VisibilityChangeReason) => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.appBackgrounded = false;
      this.pageActive = true;
      if (this.needsRelationResyncOnShow) {
        this.needsRelationResyncOnShow = false;
        const curRelItem: VideoCardItem | null = this.currentItem();
        if (curRelItem !== null && BiliHttp.hasLoginCookie()) {
          this.syncSlideRelation(curRelItem, true);
        }
      }
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      SafeArea.enterDarkSurface(this.darkBarToken);
      SafeArea.enterPlayerOrientationScope(this.storyOrientToken);
      if (this.pureImmersiveMode) {
        SafeArea.enterImmersiveBars(this.immersiveBarToken);
      }
      this.syncKeepScreenOnState(true);
      if (this.isHdrActive) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
      const active: StoryPlayerSlot | null = this.activeSlot();
      const ctrl: AvPlayerController | null = active !== null ? active.ctrl : null;
      if (active !== null && active.vrActive && active.vrCtrl !== null) {
        active.vrCtrl.setPaused(false);
        active.vrCtrl.setGyroEnabled(this.vrGyroOn);
      }
      if (ctrl !== null) {
        const st: string = ctrl.getState();
        this.isPlaying = st === 'playing';
        if (st === 'paused' || st === 'prepared' || st === 'stopped') {
          this.isBuffering = false;
        }
        void ctrl.handleForegroundReturn(active !== null ? this.effectiveSlotSurfaceId(active) : '');
      }
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        if (this.commentSheetOpen) {
          if (this.subRoot !== null) {
            this.closeStorySubReplies();
          } else {
            this.commentSheetOpen = false;
          }
          return true;
        }
        if (this.favSheetOpen) {
          this.favSheetOpen = false;
          this.flushStoryFavSelectionOnDismiss();
          return true;
        }
        if (this.dmComposeOpen) {
          this.dmComposeOpen = false;
          return true;
        }
        if (this.qualitySheetOpen) {
          this.qualitySheetOpen = false;
          return true;
        }
        if (this.dmSettingsSheetOpen) {
          this.dmSettingsSheetOpen = false;
          return true;
        }
        if (this.pureImmersiveMode) {
          this.setPureImmersiveMode(false);
          return true;
        }
        if (this.vrDragLocked) {
          this.vrDragLocked = false;
          Toast.info('已恢复上下滑切换视频');
          return true;
        }
        if (this.popCommitted) {
          return true;
        }
        const hadPushInFlight: boolean = this.heroPushRunning;
        if (hadPushInFlight) {
          this.finishActiveHeroPushIfAny();
        }
        this.popCommitted = true;
        this.pageActive = false;
        SafeArea.leaveImmersiveBars(this.immersiveBarToken);
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        this.clearPendingNextPrefetch();
        if (this.canHeroPopToOrb()) {
          this.triggerPopWithVisualPrep(hadPushInFlight);
          return true;
        }
        this.silenceAllSlots(true);
        if (hadPushInFlight) {
          this.heroDeferredPopTimer = setTimeout(() => {
            this.heroDeferredPopTimer = -1;
            if (!this.pageDisposed) {
              this.stack.pop();
            }
          }, 24);
          return true;
        }
        return false;
      });
    })
    .onHidden((reason?: VisibilityChangeReason) => {
      if (reason !== VisibilityChangeReason.CONTENT_COVER) {
        KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
      }
      const navWillHide: boolean = this.willHideNavPending;
      this.willHideNavPending = false;
      if (reason === VisibilityChangeReason.CONTENT_COVER) {
        return;
      }
      const isNavTransition: boolean = reason === VisibilityChangeReason.TRANSITION;
      const isAppBackground: boolean = reason === VisibilityChangeReason.APP_STATE ||
        (!isNavTransition && AvPlayerController.isAppInBackground()) ||
        (!isNavTransition && !this.willDisappearPending && this.isStillTopDestination()) ||
        (reason === undefined && !navWillHide && !this.willDisappearPending);
      if (isAppBackground) {
        PrefsStore.flushRecentSeenImmediate();
        this.appBackgrounded = true;
        SafeArea.leaveImmersiveBars(this.immersiveBarToken);
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        this.clearSingleTapTimer();
        this.resetTwoFingerImmersiveState();
        this.clearStallWatchdog();
        this.clearPendingNextPrefetch();
        SafeArea.leaveWideGamut(this.wideGamutToken);
        const active: StoryPlayerSlot | null = this.activeSlot();
        this.slots.forEach((slot: StoryPlayerSlot) => {
          if (slot.vrCtrl !== null) {
            slot.vrCtrl.setPaused(true);
          }
          if (active !== null && slot === active) {
            return;
          }
          slot.wantPlay = false;
          slot.ctrl.setAvSessionEnabled(false);
          slot.ctrl.silenceAndPauseNow(false);
          if (slot.loadState === 'playing') {
            slot.loadState = 'paused';
          }
        });
        if (active !== null && AvPlayerController.isActiveOrSessionOwner(active.ctrl)) {
          const bgCfg: AppSettings = PrefsStore.settings();
          if (bgCfg.bgPlay) {
            active.ctrl.prepareForBackgroundPlay();
          } else {
            active.wantPlay = bgCfg.autoResumeOnForeground && active.wantPlay;
            active.ctrl.pauseForBackgroundDisabled();
            if (active.loadState === 'playing') {
              active.loadState = 'paused';
            }
          }
        }
        return;
      }
      PrefsStore.flushRecentSeenImmediate();
      this.needsRelationResyncOnShow = true;
      this.pageActive = false;
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      SafeArea.leavePlayerOrientationScope(this.storyOrientToken);
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      this.clearSingleTapTimer();
      this.resetTwoFingerImmersiveState();
      this.clearStallWatchdog();
      this.clearPendingNextPrefetch();
      SafeArea.leaveWideGamut(this.wideGamutToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      this.silenceAllSlots(false);
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.commentSheetOpen) {
        if (this.subRoot !== null) {
          this.closeStorySubReplies();
        } else {
          this.commentSheetOpen = false;
        }
        return true;
      }
      if (this.favSheetOpen) {
        this.favSheetOpen = false;
        this.flushStoryFavSelectionOnDismiss();
        return true;
      }
      if (this.dmComposeOpen) {
        this.dmComposeOpen = false;
        return true;
      }
      if (this.qualitySheetOpen) {
        this.qualitySheetOpen = false;
        return true;
      }
      if (this.dmSettingsSheetOpen) {
        this.dmSettingsSheetOpen = false;
        return true;
      }
      if (this.pureImmersiveMode) {
        this.setPureImmersiveMode(false);
        return true;
      }
      if (this.vrDragLocked) {
        this.vrDragLocked = false;
        Toast.info('已恢复上下滑切换视频');
        return true;
      }
      if (this.popCommitted) {
        return true;
      }
      const hadPushInFlight: boolean = this.heroPushRunning;
      if (hadPushInFlight) {
        this.finishActiveHeroPushIfAny();
      }
      this.popCommitted = true;
      this.pageActive = false;
      SafeArea.leaveImmersiveBars(this.immersiveBarToken);
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      this.clearPendingNextPrefetch();
      if (this.canHeroPopToOrb()) {
        this.triggerPopWithVisualPrep(hadPushInFlight);
        return true;
      }
      this.silenceAllSlots(true);
      if (hadPushInFlight) {
        this.heroDeferredPopTimer = setTimeout(() => {
          this.heroDeferredPopTimer = -1;
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        }, 24);
        return true;
      }
      return false;
    })
  }
}
