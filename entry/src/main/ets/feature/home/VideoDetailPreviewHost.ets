import { CommonModifier } from '@kit.ArkUI';
import { AiCardBadge, AiContentLabel } from '../../common/AiContentLabel';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { ClipboardLinkDetector } from '../../common/ClipboardLinkDetector';
import { VideoPubdateCache } from '../../common/CoverPubTimePolicy';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { GlassToastHost } from '../../common/GlassToastHost';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshPlayerRoute, pushFreshStoryRoute } from '../../common/NavRouteHelper';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoDetailModel,
  VideoStaffMember
} from '../../common/Types';
import {
  formatCoCreationHeaderText,
  isPrimaryStaffMember,
  resolveStaffMemberRoleLabel,
  shouldShowCoCreationStaff
} from '../../core/api/BiliStaffHelper';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, WatchLaterActionResult } from '../../core/api/BiliVideoApi';
import {
  formatWatchLaterAccessibility,
  formatWatchLaterActionLabel,
  sharedWatchLaterStore
} from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { applyVideoNotInterested, VideoNotInterestedReason } from './VideoCardView';
import {
  createIntroDescCopyGuardState,
  INTRO_DESC_COPY_ALL_MENU_ID,
  INTRO_DESC_COPY_ALL_MENU_LABEL,
  INTRO_TITLE_LONG_PRESS_DURATION_MS,
  IntroDescCopyGuardState,
  markIntroDescCopied,
  markIntroDescMousePress,
  markIntroDescSelectionChange,
  markIntroDescTouchDown,
  resetIntroDescCopyGuard,
  resolveIntroDescCopyAllText,
  resolveIntroDescCopyAllToast,
  resolveIntroDescPartialCopyToast,
  resolveIntroTitleCopyText,
  resolveIntroTitleCopyToast,
  shouldAllowIntroDescBodyTapExpand,
  shouldBlockIntroListScrollForDescMouseSelection,
  shouldEnableIntroTitleCopy,
  shouldShowPreviewDescToggle
} from '../player/PlayerIntroDescCopyRules';

export interface VideoPreviewRequest {
  item: VideoCardItem;
  hideWatchLater?: boolean;
  showFollowBadge?: boolean;
  onPlay?: (item: VideoCardItem) => void;
  onWatchLater?: (item: VideoCardItem) => void;
  onOpenUp?: (item: VideoCardItem) => void;
  onBlockKeyword?: () => void;
  onBlockUp?: (item: VideoCardItem) => void;
  onNotInterested?: (item: VideoCardItem, reason: VideoNotInterestedReason) => void;
}

const EMPTY_PREVIEW_ITEM: VideoCardItem = {
  id: '',
  bvid: '',
  aid: 0,
  cid: 0,
  title: '',
  cover: '',
  ownerName: '',
  ownerMid: 0,
  ownerFace: '',
  viewCount: 0,
  danmakuCount: 0,
  likeCount: 0,
  duration: 0,
  pubdate: 0,
  tname: '',
  badgeText: '',
  isLive: false,
  roomId: 0,
  progressSec: 0
};

/**
 * 全局视频长按详情大卡片控制器：
 * - 单例宿主挂载于根页面 Index 的 bindContentCover 中，避免列表数百张卡片重复挂载模态层；
 * - 支持任意页面视频封面/卡片长按一键呼出高清封面、完整标题、UP 信息、简介与快捷操作大卡片。
 */
export class VideoDetailPreview {
  private static activeReq: VideoPreviewRequest | null = null;
  private static seq: number = 0;

  static open(req: VideoPreviewRequest): void {
    VideoDetailPreview.activeReq = req;
    VideoDetailPreview.seq += 1;
    AppStorage.setOrCreate('videoPreviewOpenTick', VideoDetailPreview.seq);
  }

  static current(): VideoPreviewRequest | null {
    return VideoDetailPreview.activeReq;
  }

  static clear(): void {
    VideoDetailPreview.activeReq = null;
  }

  static requestClose(): void {
    AppStorage.setOrCreate('videoPreviewCloseTick', Date.now());
  }
}

@Component
export struct VideoDetailPreviewModal {
  @Prop reqSeq: number = 0;
  onDismiss: () => void = () => {};

  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.WATCH_LATER_REV) watchLaterRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.GUEST_RCMD_MODE) guestRcmdMode: boolean = false;

  @State private item: VideoCardItem = EMPTY_PREVIEW_ITEM;
  @State private hideWatchLater: boolean = false;
  @State private showFollowBadge: boolean = false;
  @State private entered: boolean = false;
  @State private closing: boolean = false;
  @State private coverFallback: boolean = false;
  @State private dislikeOpen: boolean = false;
  @State private descExpanded: boolean = false;
  @State private detailDesc: string = '';
  @State private detailLike: number = 0;
  @State private detailCoin: number = 0;
  @State private detailFav: number = 0;
  @State private detailPubdate: number = 0;
  @State private detailTname: string = '';
  @State private detailOwnerFace: string = '';
  @State private detailStaff: VideoStaffMember[] = [];
  @State private detailLoading: boolean = false;
  @State private whitelisted: boolean = false;
  @State private cardMeasuredH: number = 0;

  private activeReq: VideoPreviewRequest | null = null;
  private enterTimer: number = -1;
  private closeTimer: number = -1;
  private fetchSeq: number = 0;
  private readonly cardShellModifier: CommonModifier = new CommonModifier().clip(false).hitTestBehavior(HitTestMode.None);
  private readonly descTextCtrl: TextController = new TextController();
  private readonly descCopyGuard: IntroDescCopyGuardState = createIntroDescCopyGuardState();
  private readonly descMenuOptions: EditMenuOptions = {
    onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
      if (resolveIntroDescCopyAllText(this.detailDesc) === '') {
        return menuItems;
      }
      const copyAllId: TextMenuItemId = TextMenuItemId.of(INTRO_DESC_COPY_ALL_MENU_ID);
      const out: Array<TextMenuItem> = [];
      let inserted: boolean = false;
      for (let i = 0; i < menuItems.length; i++) {
        const item: TextMenuItem = menuItems[i];
        out.push(item);
        if (!inserted && item.id.equals(TextMenuItemId.COPY)) {
          out.push({
            content: INTRO_DESC_COPY_ALL_MENU_LABEL,
            id: copyAllId
          });
          inserted = true;
        }
      }
      if (!inserted) {
        out.push({
          content: INTRO_DESC_COPY_ALL_MENU_LABEL,
          id: copyAllId
        });
      }
      return out;
    },
    onMenuItemClick: (menuItem: TextMenuItem, _range: TextRange): boolean => {
      const copyAllId: TextMenuItemId = TextMenuItemId.of(INTRO_DESC_COPY_ALL_MENU_ID);
      if (menuItem.id.equals(copyAllId)) {
        this.copyPreviewDescAll();
        return true;
      }
      return false;
    }
  };

  aboutToAppear(): void {
    const req: VideoPreviewRequest | null = VideoDetailPreview.current();
    this.activeReq = req;
    if (req !== null) {
      this.item = req.item;
      this.hideWatchLater = req.hideWatchLater === true;
      this.showFollowBadge = req.showFollowBadge === true;
      this.detailLike = req.item.likeCount;
      this.detailPubdate = req.item.isLive
        ? req.item.pubdate
        : VideoPubdateCache.resolve(req.item.pubdate, req.item.aid);
      this.detailTname = req.item.tname;
      this.detailOwnerFace = req.item.ownerFace;
      this.detailStaff = [];
      this.whitelisted = req.item.ownerMid > 0 && PrefsStore.isWhitelistedUp(req.item.ownerMid);
      if (!req.item.isLive && req.item.bvid !== '') {
        this.loadExtraDetail(req.item.bvid);
        if (BiliHttp.hasLoginCookie()) {
          void BiliUserApi.ensureWatchLaterSynced();
        }
      }
    }
    this.entered = false;
    this.closing = false;
    this.cardMeasuredH = 0;
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      this.entered = true;
    }, 16);
  }

  aboutToDisappear(): void {
    this.fetchSeq += 1;
    markIntroDescMousePress(this.descCopyGuard, false);
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.closeTimer >= 0) {
      clearTimeout(this.closeTimer);
      this.closeTimer = -1;
    }
  }

  private loadExtraDetail(bvid: string): void {
    const seq: number = ++this.fetchSeq;
    this.detailLoading = true;
    void BiliVideoApi.fetchDetail(bvid).then((d: VideoDetailModel | null) => {
      if (seq !== this.fetchSeq) {
        return;
      }
      this.detailLoading = false;
      if (d === null) {
        return;
      }
      const cleanDesc: string = d.desc.trim();
      if (cleanDesc !== '' && cleanDesc !== '-') {
        this.detailDesc = cleanDesc;
      }
      if (d.likeCount > 0) {
        this.detailLike = d.likeCount;
      }
      if (d.coinCount > 0) {
        this.detailCoin = d.coinCount;
      }
      if (d.favoriteCount > 0) {
        this.detailFav = d.favoriteCount;
      }
      if (d.pubdate > 0) {
        this.detailPubdate = d.pubdate;
      }
      if (d.tname.trim() !== '') {
        this.detailTname = d.tname.trim();
      }
      if (this.detailOwnerFace === '' && d.ownerFace !== '') {
        this.detailOwnerFace = d.ownerFace;
      }
      if (d.staff !== undefined && d.staff.length >= 2) {
        this.detailStaff = d.staff;
      }
    }).catch(() => {
      if (seq === this.fetchSeq) {
        this.detailLoading = false;
      }
    });
  }

  private clearPreviewDescSelectionVisual(): void {
    try {
      this.descTextCtrl.setTextSelection(-1, -1);
    } catch (_e) {
    }
    try {
      this.descTextCtrl.closeSelectionMenu();
    } catch (_e) {
    }
  }

  private closePreviewDescSelection(): void {
    resetIntroDescCopyGuard(this.descCopyGuard);
    this.clearPreviewDescSelectionVisual();
  }

  private copyPreviewDescAll(): void {
    const fullText: string = resolveIntroDescCopyAllText(this.detailDesc);
    if (fullText === '') {
      return;
    }
    if (Format.copyText(fullText)) {
      Haptics.success();
      Toast.ok(resolveIntroDescCopyAllToast());
    }
    markIntroDescCopied(this.descCopyGuard, Date.now());
    this.clearPreviewDescSelectionVisual();
  }

  private copyPreviewTitle(): void {
    const cleanTitle: string = resolveIntroTitleCopyText(this.item.title);
    if (cleanTitle === '') {
      return;
    }
    this.clearPreviewDescSelectionVisual();
    if (Format.copyText(cleanTitle)) {
      Haptics.success();
      Toast.ok(resolveIntroTitleCopyToast(this.item.isLive));
    }
  }

  private dismissAnimated(afterClose?: () => void): void {
    if (this.closing) {
      return;
    }
    this.closePreviewDescSelection();
    this.closing = true;
    this.entered = false;
    if (this.closeTimer >= 0) {
      clearTimeout(this.closeTimer);
    }
    this.closeTimer = setTimeout(() => {
      this.closeTimer = -1;
      VideoDetailPreview.clear();
      this.onDismiss();
      if (afterClose !== undefined) {
        afterClose();
      }
    }, 170);
  }

  private cardWidthVp(): number {
    const avail: number = this.winWidthVp > 240 ? (this.winWidthVp - 32) : 320;
    return Math.min(avail, 420);
  }

  private cardMaxHeightVp(): number {
    const safeH: number = this.winHeightVp - this.topInset - this.bottomInset - 40;
    return Math.max(360, safeH);
  }

  private resolvedCardShellHeight(): number {
    return this.cardMeasuredH > 120 ? this.cardMeasuredH : Math.min(this.cardMaxHeightVp(), 440);
  }

  private isPreviewGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private cardShellBg(): ResourceColor {
    const glassOn: boolean = this.isPreviewGlassOn();
    if (Mat.useNativeGlass(glassOn, true, this.materialQuality)) {
      return Color.Transparent;
    }
    if (!glassOn) {
      return Tokens.surface;
    }
    return Color.Transparent;
  }

  private cardShellEffect(): BackgroundEffectOptions | undefined {
    const glassOn: boolean = this.isPreviewGlassOn();
    if (Mat.useNativeGlass(glassOn, true, this.materialQuality) || !glassOn) {
      return undefined;
    }
    return Mat.glassEffect(true, true, this.themeDark, this.materialQuality, this.glassStrength);
  }

  private cardInnerSurfaceBg(): ResourceColor {
    if (this.isPreviewGlassOn()) {
      return this.themeDark ? '#24FFFFFF' : '#10000000';
    }
    return Tokens.surface2;
  }

  @Builder
  cardShellBackdrop() {
    Row()
      .width('100%')
      .height('100%')
      .borderRadius(Tokens.rLg)
      .backgroundColor(this.cardShellBg())
      .backgroundEffect(this.cardShellEffect())
      .border(Mat.floatingBorder(this.isPreviewGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isPreviewGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.sheetMaterial(this.isPreviewGlassOn(), this.themeDark, this.materialQuality, false, this.glassStrength))
      .hitTestBehavior(HitTestMode.None)
  }

  private resolvedHdCover(): string {
    if (this.coverFallback || this.item.cover === '') {
      return this.item.cover;
    }
    return Format.bigImgUrl(this.item.cover, 'hd');
  }

  private ownerDisplayName(): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return this.item.ownerName;
    }
    return PrefsStore.formatUpName(this.item.ownerMid, this.item.ownerName);
  }

  private hasNotInterestedHandler(): boolean {
    return this.activeReq !== null && this.activeReq.onNotInterested !== undefined;
  }

  private handlePlayNow(): void {
    Haptics.tap();
    const req: VideoPreviewRequest | null = this.activeReq;
    const target: VideoCardItem = this.item;
    if (!target.isLive && target.bvid !== '') {
      PlayPreloadCache.warmVideo(target.bvid, target.cid);
    }
    this.dismissAnimated(() => {
      HeroTransition.clearPendingPlayerSource();
      HeroTransition.clearPendingStorySource();
      if (req !== null && req.onPlay !== undefined) {
        req.onPlay(target);
        return;
      }
      const p: PlayerRouteParam = {
        bvid: target.bvid,
        aid: target.aid,
        cid: target.cid,
        title: target.title,
        cover: target.cover,
        ownerName: target.ownerName,
        ownerMid: target.ownerMid,
        ownerFace: target.ownerFace,
        viewCount: target.viewCount,
        duration: target.duration,
        isLive: target.isLive,
        roomId: target.roomId,
        videoWidth: target.width,
        videoHeight: target.height,
        argueMsg: target.argueMsg,
        argueLink: target.argueLink,
        isChargeOnly: target.isChargeOnly,
        tname: target.tname !== '' ? target.tname : undefined,
        tid: target.tid !== undefined && target.tid > 0 ? target.tid : undefined,
        trackId: target.trackId !== undefined && target.trackId !== '' ? target.trackId : undefined
      };
      pushFreshPlayerRoute(this.stack, p);
    });
  }

  private isWatchLaterActive(): boolean {
    if (this.watchLaterRev < 0 || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    return sharedWatchLaterStore.isInWatchLater(BiliHttp.authIdentityTag(), this.item.bvid, this.item.aid);
  }

  private handleWatchLater(): void {
    Haptics.tap();
    const req: VideoPreviewRequest | null = this.activeReq;
    const target: VideoCardItem = this.item;
    if (req !== null && req.onWatchLater !== undefined) {
      this.dismissAnimated(() => {
        if (req.onWatchLater !== undefined) {
          req.onWatchLater(target);
        }
      });
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再加入稍后再看');
      return;
    }
    const wasAdded: boolean = this.isWatchLaterActive();
    const task: Promise<WatchLaterActionResult> = wasAdded
      ? BiliVideoApi.removeWatchLaterDetailed(target.bvid, target.aid)
      : BiliVideoApi.addWatchLaterDetailed(target.bvid, target.aid);
    void task.then((res: WatchLaterActionResult) => {
      if (res.ok) {
        if (res.added) {
          Haptics.success();
          Toast.ok('已加入稍后再看');
        } else {
          Haptics.soft();
          Toast.ok('已移出稍后再看');
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err(res.message !== ''
          ? res.message
          : (wasAdded ? '移出稍后再看失败' : '加入稍后再看失败'));
      }
    });
  }

  private handleOpenStory(): void {
    Haptics.tap();
    const target: VideoCardItem = this.item;
    this.dismissAnimated(() => {
      HeroTransition.clearPendingPlayerSource();
      HeroTransition.clearPendingStorySource();
      const sp: StoryRouteParam = { initialItems: [target], startIndex: 0 };
      pushFreshStoryRoute(this.stack, sp);
    });
  }

  private previewShowsFollow(): boolean {
    if (this.followUpRev < -1) {
      return false;
    }
    return FollowedUpLabel.resolveCardFollowState(this.item, {
      authTag: BiliHttp.authIdentityTag(),
      guestRcmdMode: this.guestRcmdMode,
      showRcmdReason: this.showRcmdReason,
      enableFollowBadge: this.showFollowBadge
    });
  }

  private previewSecondaryBadgeText(): string {
    return FollowedUpLabel.resolveCardSecondaryBadgeText(
      this.item,
      this.showRcmdReason,
      ChargeContentLabel.isChargeBadgeText(this.item.badgeText)
    );
  }

  private handleOpenUp(): void {
    if (this.item.ownerMid <= 0) {
      return;
    }
    Haptics.tap();
    const req: VideoPreviewRequest | null = this.activeReq;
    const target: VideoCardItem = this.item;
    this.dismissAnimated(() => {
      if (req !== null && req.onOpenUp !== undefined) {
        req.onOpenUp(target);
        return;
      }
      const up: UpSpaceRouteParam = {
        mid: target.ownerMid,
        name: target.ownerName,
        face: target.ownerFace
      };
      this.stack.pushPathByName('up_space', up);
    });
  }

  private handleOpenStaffMember(member: VideoStaffMember): void {
    if (member.mid <= 0) {
      return;
    }
    Haptics.tap();
    this.dismissAnimated(() => {
      const up: UpSpaceRouteParam = {
        mid: member.mid,
        name: member.name,
        face: member.face
      };
      this.stack.pushPathByName('up_space', up);
    });
  }

  private handleViewBigCover(): void {
    if (this.item.cover === '') {
      return;
    }
    Haptics.tap();
    const coverUrl: string = Format.origImgUrl(this.item.cover);
    const uiCtx = this.getUIContext();
    this.dismissAnimated(() => {
      HeroTransition.openBigImage(uiCtx, coverUrl, '', 12);
    });
  }

  private handleCopyLink(): void {
    const link: string = this.item.isLive && this.item.roomId > 0
      ? ('https://live.bilibili.com/' + String(this.item.roomId))
      : ('https://www.bilibili.com/video/' + this.item.bvid);
    if (Format.copyText(link)) {
      Haptics.success();
      Toast.ok(this.item.isLive ? '已复制直播间链接' : '已复制视频链接');
      this.dismissAnimated();
    }
  }

  private handleToggleWhitelist(): void {
    if (this.item.ownerMid <= 0) {
      return;
    }
    Haptics.tap();
    const added: boolean = PrefsStore.toggleWhitelistUp(this.item.ownerMid, this.item.ownerName);
    this.whitelisted = added;
    Toast.ok(added ? '已加入共享白名单（免受屏蔽词过滤）' : '已移出共享白名单');
  }

  private handleBlockUp(): void {
    if (this.item.ownerMid <= 0) {
      return;
    }
    Haptics.tap();
    const req: VideoPreviewRequest | null = this.activeReq;
    const target: VideoCardItem = this.item;
    this.dismissAnimated(() => {
      if (req !== null && req.onBlockUp !== undefined) {
        req.onBlockUp(target);
        return;
      }
      BlockUserCoordinator.requestBlockUser({
        mid: target.ownerMid,
        uname: target.ownerName,
        reSrc: 14
      });
    });
  }

  private handleNotInterested(reason: VideoNotInterestedReason): void {
    Haptics.soft();
    const req: VideoPreviewRequest | null = this.activeReq;
    const target: VideoCardItem = this.item;
    this.dismissAnimated(() => {
      if (req !== null && req.onNotInterested !== undefined) {
        req.onNotInterested(target, reason);
        return;
      }
      const msg: string = applyVideoNotInterested(target, reason);
      Toast.ok(msg);
    });
  }

  @Builder
  actionPill(sym: Resource, label: string, ink: string, bg: ResourceColor, onTap: () => void) {
    Row({ space: 5 }) {
      SymbolGlyph(sym)
        .fontSize(13.5)
        .fontColor([ink])
      Text(label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(ink)
        .maxLines(1)
    }
    .padding({ left: 11, right: 12, top: 8, bottom: 8 })
    .margin({ right: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(bg)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      onTap();
    })
  }

  @Builder
  dislikeRow(sym: Resource, label: string, ink: string, reason: VideoNotInterestedReason) {
    Row({ space: 8 }) {
      SymbolGlyph(sym)
        .fontSize(14.5)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontWeight(FontWeight.Medium)
        .fontColor(ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 9, bottom: 9 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.cardInnerSurfaceBg())
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      this.handleNotInterested(reason);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 全屏半透明遮罩（点击空白区域收起）
      Row()
        .id('video_detail_preview_backdrop')
        .width('100%')
        .height('100%')
        .backgroundColor((this.hdsOn && this.materialQuality !== 'smooth')
          ? (this.themeDark ? '#8C000000' : '#660F172A')
          : (this.themeDark ? '#B3000000' : '#85000000'))
        .opacity(this.entered ? 1 : 0)
        .animation({ duration: Motion.scaleDuration(170, this.animationSpeed, 65), curve: Curve.EaseOut })
        .onClick(() => {
          Haptics.soft();
          this.dismissAnimated();
        })

      // 居中详情大卡片（底层 Tabs BarPosition.End 挂载原生 sheetMaterial 光感外壳，上层内容容器独立裁剪封面圆角避免截断外阴影）
      Stack({ alignContent: Alignment.TopStart }) {
        Tabs({ barPosition: BarPosition.End, barModifier: this.cardShellModifier }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.cardShellBackdrop())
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
        .height(this.resolvedCardShellHeight())
        .clip(false)
        .expandSafeArea([], [])
        .backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None)

        Column() {
        // 1. 顶部高清 16:9 封面区
        Stack({ alignContent: Alignment.BottomStart }) {
          Image(this.resolvedHdCover())
            .width('100%')
            .aspectRatio(1.77)
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
            .onError(() => {
              if (!this.coverFallback) {
                this.coverFallback = true;
              }
            })

          // 底部渐变护字层
          Row()
            .width('100%')
            .height(48)
            .linearGradient({
              angle: 180,
              colors: [['#00000000', 0.0], ['#B8000000', 1.0]]
            })
            .hitTestBehavior(HitTestMode.None)

          // 封面顶部角标与操作钮（原图 / 关闭）
          Row({ space: 6 }) {
            Row({ space: 5 }) {
              if (ChargeContentLabel.isCardChargeOnly(this.item)) {
                ChargeCoverBadge({ compact: false })
              }
              if (this.detailTname !== '') {
                Text(this.detailTname)
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#8C000000')
                  .maxLines(1)
              }
            }
            .alignItems(VerticalAlign.Center)

            Blank()

            if (this.item.cover !== '') {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.picture_on_square'))
                  .fontSize(12.5)
                  .fontColor(['#F2FFFFFF'])
                Text('原图')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F2FFFFFF')
              }
              .id('video_detail_preview_cover_btn')
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#8C000000')
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                this.handleViewBigCover();
              })
            }

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(13.5)
                .fontColor(['#F2FFFFFF'])
            }
            .id('video_detail_preview_close')
            .accessibilityText('关闭视频详情卡片')
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor('#8C000000')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
            .onClick(() => {
              Haptics.soft();
              this.dismissAnimated();
            })
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 10 })
          .position({ x: 0, y: 0 })
          .alignItems(VerticalAlign.Center)

          // 封面底部数据与时长栏
          Row({ space: 10 }) {
            if (this.item.isLive) {
              Row({ space: 4 }) {
                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor('#FFFFFF')
                Text('直播中')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
            } else {
              if (this.item.viewCount > 0) {
                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.play_circle'))
                    .fontSize(12)
                    .fontColor(['#F2FFFFFF'])
                  Text(Format.count(this.item.viewCount))
                    .fontSize(11.5)
                    .fontColor('#F2FFFFFF')
                }
                .alignItems(VerticalAlign.Center)
              }
              if (this.item.danmakuCount > 0) {
                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.list_bullet_square'))
                    .fontSize(12)
                    .fontColor(['#F2FFFFFF'])
                  Text(Format.count(this.item.danmakuCount))
                    .fontSize(11.5)
                    .fontColor('#F2FFFFFF')
                }
                .alignItems(VerticalAlign.Center)
              }
              if (this.detailLike > 0) {
                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.hand_thumbsup'))
                    .fontSize(12)
                    .fontColor(['#F2FFFFFF'])
                  Text(Format.count(this.detailLike))
                    .fontSize(11.5)
                    .fontColor('#F2FFFFFF')
                }
                .alignItems(VerticalAlign.Center)
              }
            }
            Blank()
            if (!this.item.isLive && this.item.duration > 0) {
              Text(Format.duration(this.item.duration))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(6)
                .backgroundColor('#8C000000')
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, bottom: 9 })
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .onClick(() => {
          this.handlePlayNow();
        })

        // 2. 可滚动详情正文与操作区（保障小屏/横屏/长简介零溢出）
        Scroll() {
          Column({ space: 10 }) {
            // 完整标题（支持长按一键复制完整标题）
            Text(this.item.title)
              .id('video_detail_preview_title_text')
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .lineHeight(22)
              .maxLines(4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
              .parallelGesture(
                LongPressGesture({ repeat: false, duration: INTRO_TITLE_LONG_PRESS_DURATION_MS })
                  .onAction(() => {
                    if (!shouldEnableIntroTitleCopy(this.item.title)) {
                      return;
                    }
                    this.copyPreviewTitle();
                  })
              )

            // UP 主行（含头像、发布时间与进空间入口）
            Row({ space: 8 }) {
              if (this.detailOwnerFace !== '') {
                Image(this.detailOwnerFace)
                  .width(30)
                  .height(30)
                  .borderRadius(15)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.person_fill'))
                    .fontSize(14)
                    .fontColor([Tokens.dim2])
                }
                .width(30)
                .height(30)
                .borderRadius(15)
                .backgroundColor(Tokens.surface2)
              }

              Column({ space: 1 }) {
                Text(this.ownerDisplayName())
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Row({ space: 6 }) {
                  if (this.detailPubdate > 0) {
                    Text(Format.pubDateTime(this.detailPubdate))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                  if (!this.item.isLive && this.item.bvid !== '') {
                    Text(this.item.bvid)
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                  }
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.item.ownerMid > 0) {
                Row({ space: 2 }) {
                  Text('进空间')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(11)
                    .fontColor([Tokens.accent])
                }
                .padding({ left: 9, right: 7, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.handleOpenUp();
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            // 联合投稿共创成员行（长按详情预览同步展示全部参与创作的 UP、官方认证徽标与分工，点击直达对应空间）
            if (shouldShowCoCreationStaff(this.item.isLive, this.item.isBangumi === true, this.detailStaff)) {
              Column({ space: 6 }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.person_2'))
                    .fontSize(12)
                    .fontColor([this.pal.accent])
                  Text(formatCoCreationHeaderText(this.detailStaff.length))
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim2)
                }
                .alignItems(VerticalAlign.Center)

                Scroll() {
                  Row({ space: 6 }) {
                    ForEach(this.detailStaff, (member: VideoStaffMember, idx: number) => {
                      Row({ space: 6 }) {
                        if (member.face !== '') {
                          VerifiedAvatarView({
                            srcUrl: member.face,
                            avatarSize: 24,
                            officialVerify: member.officialType ?? -1
                          })
                        } else {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.person_fill'))
                              .fontSize(12)
                              .fontColor([this.pal.dim2])
                          }
                          .width(24)
                          .height(24)
                          .borderRadius(12)
                          .backgroundColor(this.pal.surface2)
                          .flexShrink(0)
                        }
                        Column({ space: 1 }) {
                          Text(PrefsStore.formatUpName(member.mid, member.name))
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.fg)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: 96 })
                          Text(resolveStaffMemberRoleLabel(member, this.item.ownerMid))
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(isPrimaryStaffMember(member, this.item.ownerMid, idx) ? this.pal.accent : this.pal.dim2)
                            .maxLines(1)
                        }
                        .alignItems(HorizontalAlign.Start)
                      }
                      .id('video_preview_staff_' + String(member.mid))
                      .padding({ left: 7, right: 9, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.cardInnerSurfaceBg())
                      .border({ width: 0.5, color: this.pal.lineSoft })
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.handleOpenStaffMember(member);
                      })
                    }, (member: VideoStaffMember) => 'pv_staff_' + String(member.mid))
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .align(Alignment.Start)
                .scrollBar(BarState.Off)
                .width('100%')
              }
              .id('video_preview_staff_section')
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }

            // 标签与三连数据补充行
            if (AiContentLabel.hasCardAiTag(this.item) || this.detailCoin > 0 || this.detailFav > 0 ||
              this.previewShowsFollow() || this.previewSecondaryBadgeText() !== '') {
              Flex({ wrap: FlexWrap.Wrap }) {
                if (AiContentLabel.hasCardAiTag(this.item)) {
                  Row() {
                    AiCardBadge({
                      label: AiContentLabel.cardAiText(this.item, false),
                      suspected: AiContentLabel.resolveCardAiKind(this.item) === 'ai_suspected',
                      compact: false
                    })
                  }
                  .margin({ right: 6, bottom: 6 })
                }
                if (this.previewShowsFollow()) {
                  Text('已关注')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                    .margin({ right: 6, bottom: 6 })
                    .borderRadius(6)
                    .backgroundColor(Tokens.accentSoft)
                }
                if (this.previewSecondaryBadgeText() !== '') {
                  Text(this.previewSecondaryBadgeText())
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                    .margin({ right: 6, bottom: 6 })
                    .borderRadius(6)
                    .backgroundColor(Tokens.accentSoft)
                }
                if (this.detailCoin > 0) {
                  Text('投币 ' + Format.count(this.detailCoin))
                    .fontSize(11)
                    .fontColor(Tokens.dim)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                    .margin({ right: 6, bottom: 6 })
                    .borderRadius(6)
                    .backgroundColor(this.cardInnerSurfaceBg())
                }
                if (this.detailFav > 0) {
                  Text('收藏 ' + Format.count(this.detailFav))
                    .fontSize(11)
                    .fontColor(Tokens.dim)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                    .margin({ right: 6, bottom: 6 })
                    .borderRadius(6)
                    .backgroundColor(this.cardInnerSurfaceBg())
                }
              }
              .width('100%')
            }

            // 视频简介（异步无感补全，支持长按自由选字与原生菜单一键复制全文，不展示冗余复制按钮）
            if (this.detailDesc !== '') {
              Column({ space: 5 }) {
                Column() {
                  Text(this.detailDesc, { controller: this.descTextCtrl })
                    .id('video_detail_preview_desc_text')
                    .fontSize(12)
                    .fontColor(Tokens.dim)
                    .lineHeight(17.5)
                    .maxLines(this.descExpanded ? 99 : 3)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .copyOption(CopyOptions.LocalDevice)
                    .textSelectable(TextSelectableMode.SELECTABLE_UNFOCUSABLE)
                    .caretColor(this.pal.accent)
                    .selectedBackgroundColor(this.pal.accentGlow)
                    .editMenuOptions(this.descMenuOptions)
                    .draggable(false)
                    .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
                      const active: boolean = selectionStart >= 0 && selectionEnd > selectionStart;
                      markIntroDescSelectionChange(this.descCopyGuard, active, Date.now());
                    })
                    .onCopy((copied: string) => {
                      ClipboardLinkDetector.markSelfCopied();
                      Haptics.soft();
                      this.clearPreviewDescSelectionVisual();
                      markIntroDescCopied(this.descCopyGuard, Date.now());
                      const tip: string = resolveIntroDescPartialCopyToast(copied, this.detailDesc);
                      if (tip !== '') {
                        Toast.ok(tip);
                      }
                    })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    markIntroDescTouchDown(this.descCopyGuard);
                    if (ev.source === SourceType.Mouse) {
                      markIntroDescMousePress(this.descCopyGuard, true);
                    }
                  } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                    if (ev.source === SourceType.Mouse) {
                      markIntroDescMousePress(this.descCopyGuard, false);
                    }
                  }
                })
                .onMouse((ev: MouseEvent) => {
                  if (ev.action === MouseAction.Press) {
                    if (ev.button === MouseButton.Left) {
                      markIntroDescMousePress(this.descCopyGuard, true);
                    }
                  } else if (ev.action === MouseAction.Release || ev.action === MouseAction.CANCEL) {
                    markIntroDescMousePress(this.descCopyGuard, false);
                  }
                })
                .parallelGesture(
                  TapGesture({ count: 1, distanceThreshold: 12 })
                    .onAction(() => {
                      if (shouldShowPreviewDescToggle(this.detailDesc) &&
                        shouldAllowIntroDescBodyTapExpand(this.descCopyGuard, this.descExpanded, Date.now())) {
                        Haptics.tick();
                        this.descExpanded = true;
                      }
                    })
                )

                if (shouldShowPreviewDescToggle(this.detailDesc)) {
                  Text(this.descExpanded ? '收起简介' : '展开简介')
                    .id('video_detail_preview_toggle_desc_btn')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                    .padding({ top: 2, bottom: 2 })
                    .onClick(() => {
                      Haptics.tick();
                      if (this.descExpanded) {
                        this.closePreviewDescSelection();
                      }
                      this.descExpanded = !this.descExpanded;
                    })
                }
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.cardInnerSurfaceBg())
              .alignItems(HorizontalAlign.Start)
            } else if (this.detailLoading) {
              Row({ space: 6 }) {
                LoadingProgress().width(13).height(13).color(Tokens.dim2)
                Text('正在加载视频简介...')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }

            // 主操作区：立即播放 + 稍后再看 / 竖屏连刷
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(14)
                  .fontColor([Tokens.accentInk])
                Text(this.item.isLive ? '进入直播间' : '立即播放')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
              }
              .id('video_detail_preview_play_btn')
              .layoutWeight(1)
              .height(38)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.handlePlayNow();
              })

              if (!this.hideWatchLater && !this.item.isLive && this.item.bvid !== '') {
                Row({ space: 5 }) {
                  SymbolGlyph(this.isWatchLaterActive() ? $r('sys.symbol.clock_fill') : $r('sys.symbol.clock'))
                    .fontSize(14)
                    .fontColor([this.isWatchLaterActive() ? Tokens.accent : Tokens.fg])
                    .symbolEffect(Motion.replaceEffect(), this.isWatchLaterActive() ? 1 : 0)
                  Text(formatWatchLaterActionLabel(this.isWatchLaterActive(), false))
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isWatchLaterActive() ? Tokens.accent : Tokens.fg)
                }
                .id('video_detail_preview_watch_later_btn')
                .accessibilityText(formatWatchLaterAccessibility(this.isWatchLaterActive()))
                .height(38)
                .padding({ left: 14, right: 14 })
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isWatchLaterActive() ? Tokens.accentSoft : this.cardInnerSurfaceBg())
                .border({
                  width: this.isWatchLaterActive() ? 0.5 : 0,
                  color: this.isWatchLaterActive() ? Tokens.accent : '#00000000'
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.handleWatchLater();
                })
              }
            }
            .width('100%')

            Divider()
              .strokeWidth(0.5)
              .color(Tokens.lineSoft)

            // 次级快捷操作胶囊组
            Flex({ wrap: FlexWrap.Wrap }) {
              if (!this.item.isLive && this.item.bvid !== '') {
                this.actionPill($r('sys.symbol.play_circle_fill'), '竖屏连刷', Tokens.fg, this.cardInnerSurfaceBg(), () => {
                  this.handleOpenStory();
                })
                this.actionPill($r('sys.symbol.headphones'), '用听音乐播放', Tokens.fg, this.cardInnerSurfaceBg(), () => {
                  const target: VideoCardItem = this.item;
                  Haptics.tap();
                  this.dismissAnimated(() => {
                    AudioPlayerManager.shared().openVideoCardInMusicPlayer(target, '详情预览卡', 0);
                    Toast.ok('已在「听音乐」中播放');
                  });
                })
                this.actionPill($r('sys.symbol.link'), '复制链接', Tokens.fg, this.cardInnerSurfaceBg(), () => {
                  this.handleCopyLink();
                })
              } else if (this.item.isLive && this.item.roomId > 0) {
                this.actionPill($r('sys.symbol.link'), '复制直播链接', Tokens.fg, this.cardInnerSurfaceBg(), () => {
                  this.handleCopyLink();
                })
              }
              if (this.item.ownerMid > 0) {
                this.actionPill(
                  $r('sys.symbol.star_fill'),
                  this.whitelisted ? '移出白名单' : '加入白名单',
                  Tokens.accent,
                  Tokens.accentSoft,
                  () => {
                    this.handleToggleWhitelist();
                  }
                )
              }
              if (this.hasNotInterestedHandler()) {
                this.actionPill(
                  $r('sys.symbol.hand_thumbsdown'),
                  this.dislikeOpen ? '收起反馈' : '不感兴趣',
                  this.dislikeOpen ? Tokens.accent : Tokens.fg,
                  this.dislikeOpen ? Tokens.accentSoft : this.cardInnerSurfaceBg(),
                  () => {
                    Haptics.tap();
                    this.dislikeOpen = !this.dislikeOpen;
                  }
                )
              }
              if (this.activeReq?.onBlockKeyword !== undefined) {
                Column() {
                  this.actionPill($r('sys.symbol.eye_slash'), '屏蔽关键词', Tokens.fg, this.cardInnerSurfaceBg(), () => {
                    const open = this.activeReq?.onBlockKeyword;
                    this.dismissAnimated(() => open?.());
                  })
                }
                .id('home_preview_block_keyword')
              }
              if (this.item.ownerMid > 0) {
                this.actionPill($r('sys.symbol.eye_slash'), '屏蔽 UP 主', Tokens.err, this.cardInnerSurfaceBg(), () => {
                  this.handleBlockUp();
                })
              }
            }
            .width('100%')

            // 可展开「不感兴趣」精细反馈区
            if (this.dislikeOpen && this.hasNotInterestedHandler()) {
              Column({ space: 6 }) {
                this.dislikeRow(
                  $r('sys.symbol.hand_thumbsdown'),
                  this.item.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
                  Tokens.fg,
                  'content'
                )
                if (!this.item.isLive) {
                  this.dislikeRow($r('sys.symbol.checkmark_circle_fill'), '看过了 / 重复推荐', Tokens.fg, 'watched')
                  if (this.detailTname.trim() !== '' && this.detailTname.trim() !== '竖屏') {
                    this.dislikeRow($r('sys.symbol.funnel'), '减少「' + this.detailTname.trim() + '」推荐', Tokens.fg, 'zone')
                  }
                }
                if (this.item.ownerMid > 0) {
                  this.dislikeRow(
                    $r('sys.symbol.eye_slash'),
                    this.item.isLive ? '不想看该主播' : '不想看该 UP 主',
                    Tokens.err,
                    'up'
                  )
                }
              }
              .width('100%')
              .padding({ top: 2 })
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 14 })
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxHeight: Math.max(220, this.cardMaxHeightVp() - Math.round(this.cardWidthVp() / 1.77)) })
        .scrollBar(BarState.Off)
        .onWillScroll((_xOffset: number, _yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): OffsetResult | void => {
          const isUserScrollSource: boolean = scrollSource === ScrollSource.DRAG ||
            scrollSource === ScrollSource.FLING ||
            scrollSource === ScrollSource.EDGE_EFFECT ||
            scrollSource === ScrollSource.OTHER_USER_INPUT ||
            scrollSource === ScrollSource.SCROLL_BAR ||
            scrollSource === ScrollSource.SCROLL_BAR_FLING;
          if (shouldBlockIntroListScrollForDescMouseSelection(this.descCopyGuard, isUserScrollSource)) {
            return { xOffset: 0, yOffset: 0 };
          }
          return undefined;
        })
        }
        .id('video_detail_preview_card')
        .width('100%')
        .constraintSize({ maxHeight: this.cardMaxHeightVp() })
        .borderRadius(Tokens.rLg)
        .backgroundColor(Color.Transparent)
        .clip(true)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 120 && Math.abs(h - this.cardMeasuredH) >= 1) {
            this.cardMeasuredH = h;
          }
        })
      }
      .width(this.cardWidthVp())
      .constraintSize({ maxHeight: this.cardMaxHeightVp() })
      .clip(false)
      .backgroundColor(Color.Transparent)
      .opacity(this.entered ? 1 : 0)
      .scale({ x: this.entered ? 1 : 0.90, y: this.entered ? 1 : 0.90 })
      .translate({ y: this.entered ? 0 : 14 })
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))

      // bindContentCover 模态层正常由顶层 SubWindow Toast 覆盖；仅当主宿主降级为内联兜底时镜像渲染，避免与主宿主争抢子窗
      Row() {
        GlassToastHost({ inlineFallbackOnly: true })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
  }
}
