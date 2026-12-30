import { resolveDynamicColumns, resolvePagePad } from '../../common/Adaptive';
import { AiCardBadge, AiContentLabel, ContentNoticeKind } from '../../common/AiContentLabel';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import {
  CoverViewCountBadge,
  CoverViewCountPlan,
  resolveCoverViewCountPlan,
  SHOW_COVER_VIEW_COUNT_DEFAULT
} from '../../common/CoverViewCountPolicy';
import { hasLotteryJumpLink } from '../../common/DynamicLotteryJumpHelper';
import { hasViewPictureJumpLink } from '../../common/DynamicRichPictureHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { RichEmoteText } from '../../common/RichEmoteText';
import { resolveDynamicMediaSourceSize } from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { TouchPrewarmGuard } from '../../common/TouchPrewarmGuard';
import { Tokens } from '../../common/Tokens';
import { CommentJumpLink, DynamicFeedItem, DynamicQaJumpInfo, DynamicReserveInfo, VideoCardItem } from '../../common/Types';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCardView';
import { VideoDetailPreview } from '../home/VideoDetailPreviewHost';
import {
  DynamicFeedBoxLayout,
  PLAYER_INFO_BOX_STYLE_DEFAULT,
  resolveDynamicFeedBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { DynamicUpowerQaCard } from './DynamicQaCard';
import { DynamicReserveCard } from './DynamicReserveCard';
import { DynamicStatStore } from './DynamicStatStore';

const EMPTY_JUMP_LINKS: CommentJumpLink[] = [];

export interface DynBucketEntry {
  item: DynamicFeedItem;
  index: number;
}

export interface DynMasonryLayout {
  buckets: DynBucketEntry[][];
  maxColHeight: number;
}

/**
 * 动态流多态布局几何与瀑布流均衡分配器：
 * - 支持 list（紧凑长条）/ grid2（双列卡）/ grid3（三列卡）/ large（大卡片）四态切换；
 * - 多列模式下采用确定性最矮列贪心瀑布流，追加加载下一页时历史卡片列位恒定零跳动；
 * - 平板大屏下 large 模式自动居中限宽 640vp，避免单卡横向拉伸过大。
 */
export class DynamicLayoutCalc {
  static colGap(
    effectiveLayout: string,
    cardWidthVp: number,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    winWidthVp: number = 390,
    cols: number = 1
  ): number {
    return resolveDynamicFeedBoxLayout(
      infoBoxStyle,
      effectiveLayout,
      winWidthVp,
      resolvePagePad(winWidthVp),
      cols,
      cardWidthVp
    ).colGap;
  }

  static rowGap(
    effectiveLayout: string,
    cardWidthVp: number,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    winWidthVp: number = 390,
    cols: number = 1
  ): number {
    return resolveDynamicFeedBoxLayout(
      infoBoxStyle,
      effectiveLayout,
      winWidthVp,
      resolvePagePad(winWidthVp),
      cols,
      cardWidthVp
    ).rowGap;
  }

  /** 大卡片模式在大屏上居中限宽，避免 16:9 封面拉爆占满整屏 */
  static largeReadingMaxWidth(winWidthVp: number): number {
    if (winWidthVp >= 1200) {
      return 680;
    }
    if (winWidthVp >= 680) {
      return 640;
    }
    return 0;
  }

  static effectiveFeedWidth(
    winWidthVp: number,
    effectiveLayout: string,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    cols: number = 1
  ): number {
    const outerPad: number = resolveDynamicFeedBoxLayout(
      infoBoxStyle,
      effectiveLayout,
      winWidthVp,
      resolvePagePad(winWidthVp),
      cols,
      362
    ).outerPadH;
    const raw: number = Math.max(240, winWidthVp - outerPad * 2);
    if (effectiveLayout === 'large') {
      const cap: number = DynamicLayoutCalc.largeReadingMaxWidth(winWidthVp);
      return cap > 0 ? Math.min(raw, cap) : raw;
    }
    return raw;
  }

  static cardWidthOf(
    feedWidthVp: number,
    cols: number,
    effectiveLayout: string,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    winWidthVp: number = 390
  ): number {
    const safeCols: number = cols < 1 ? 1 : cols;
    const approxGap: number = effectiveLayout === 'grid3' ? 7 : 10;
    const approxW: number = (feedWidthVp - approxGap * (safeCols - 1)) / safeCols;
    const gap: number = DynamicLayoutCalc.colGap(effectiveLayout, approxW, infoBoxStyle, winWidthVp, safeCols);
    return Math.max(92, (feedWidthVp - gap * (safeCols - 1)) / safeCols);
  }

  static estimateCardHeight(item: DynamicFeedItem, effectiveLayout: string, cardW: number): number {
    const innerW: number = Math.max(80, cardW - 22);

    if (effectiveLayout === 'list') {
      const resInfo = item.reserve !== undefined ? item.reserve : item.origReserve;
      const resH: number = resInfo !== undefined ? (resInfo.desc3 !== '' ? 78 : 60) : 0;
      const qaH: number = (item.upowerQa !== undefined || (item.origItem !== undefined && item.origItem.upowerQa !== undefined)) ? 48 : 0;
      const origImgsLen: number = item.origItem !== undefined ? item.origItem.images.length : 0;
      const hasPgcL: boolean = item.videoBvid === '' && ((item.pgcEpId ?? 0) > 0 || (item.pgcSeasonId ?? 0) > 0);
      const hasOrigPgcL: boolean = item.origVideoBvid === '' && item.origItem !== undefined &&
        ((item.origItem.pgcEpId ?? 0) > 0 || (item.origItem.pgcSeasonId ?? 0) > 0);
      const hasOrigLive: boolean = item.origVideoBvid === '' && item.origItem !== undefined && (item.origItem.liveRoomId ?? 0) > 0;
      const hasThumb: boolean = (item.videoBvid !== '' && item.videoCover !== '')
        || hasPgcL
        || ((item.liveRoomId ?? 0) > 0)
        || item.images.length > 0
        || (item.origVideoBvid !== '' && item.origVideoCover !== '')
        || hasOrigPgcL
        || hasOrigLive
        || origImgsLen > 0;
      if (hasThumb) {
        return 146 + resH + qaH;
      }
      const charsPerLine: number = Math.max(12, Math.floor(innerW / 14));
      const textLines: number = item.text !== '' ? Math.min(3, Math.max(1, Math.ceil(item.text.length / charsPerLine))) : 0;
      const origH: number = (item.origAuthorName !== '' || item.origText !== '') ? 54 : 0;
      return 66 + textLines * 19 + origH + resH + qaH;
    }

    if (effectiveLayout === 'large') {
      let h: number = 104;
      if (item.text !== '') {
        const charsPerLine: number = Math.max(14, Math.floor(innerW / 14.5));
        h += Math.min(6, Math.max(1, Math.ceil(item.text.length / charsPerLine))) * 21 + 10;
      }
      if (item.videoBvid !== '' && item.videoCover !== '') {
        h += Math.round(innerW / 1.77) + 52;
      } else if ((item.pgcEpId ?? 0) > 0 || (item.pgcSeasonId ?? 0) > 0) {
        h += Math.round(innerW / 1.77) + 52;
      }
      if ((item.liveRoomId ?? 0) > 0) {
        h += Math.round(innerW / 1.77) + (item.liveTitle !== undefined && item.liveTitle !== '' ? 46 : 12);
      }
      if (item.images.length === 1) {
        h += Math.min(240, Math.round(innerW * 0.68)) + 10;
      } else if (item.images.length > 1) {
        const imgCols: number = (item.images.length === 2 || item.images.length === 4) ? 2 : 3;
        const rows: number = Math.ceil(item.images.length / imgCols);
        const cell: number = (innerW - 6 * (imgCols - 1)) / imgCols;
        h += Math.round(rows * cell + (rows - 1) * 6) + 10;
      }
      if (item.reserve !== undefined) {
        h += item.reserve.desc3 !== '' ? 88 : 68;
      }
      if (item.upowerQa !== undefined) {
        h += 62;
      }
      const origImgsLenL: number = item.origItem !== undefined ? item.origItem.images.length : 0;
      const hasOrigPgcL: boolean = item.origVideoBvid === '' && item.origItem !== undefined &&
        ((item.origItem.pgcEpId ?? 0) > 0 || (item.origItem.pgcSeasonId ?? 0) > 0);
      const hasOrigLiveL: boolean = item.origVideoBvid === '' && item.origItem !== undefined && (item.origItem.liveRoomId ?? 0) > 0;
      if (item.origAuthorName !== '' || item.origVideoTitle !== '' || item.origText !== '' ||
        item.origReserve !== undefined || origImgsLenL > 0 || hasOrigLiveL || hasOrigPgcL) {
        h += (item.origVideoCover !== '' || hasOrigPgcL) ? 112 : 76;
        if (item.origVideoCover === '' && !hasOrigPgcL && hasOrigLiveL) {
          h += 68;
        } else if (item.origVideoCover === '' && !hasOrigPgcL && origImgsLenL === 1) {
          const origInnerW: number = Math.max(80, innerW - 20);
          h += Math.min(210, Math.round(origInnerW * 0.64)) + 8;
        } else if (item.origVideoCover === '' && !hasOrigPgcL && origImgsLenL > 1) {
          const origInnerW: number = Math.max(80, innerW - 20);
          const imgCols: number = (origImgsLenL === 2 || origImgsLenL === 4) ? 2 : 3;
          const rows: number = Math.ceil(origImgsLenL / imgCols);
          const cell: number = (origInnerW - 5 * (imgCols - 1)) / imgCols;
          h += Math.round(rows * cell + (rows - 1) * 5) + 8;
        }
        if (item.origReserve !== undefined) {
          h += item.origReserve.desc3 !== '' ? 82 : 64;
        }
      }
      return h;
    }

    // grid2 / grid3 瀑布流卡片高度估算
    const isDense: boolean = cardW < 155;
    const isCompact: boolean = cardW < 240;
    const contentW: number = Math.max(74, cardW - (isDense ? 14 : (isCompact ? 20 : 24)));
    let h: number = isDense ? 66 : (isCompact ? 80 : 94);

    if (item.text !== '') {
      const charW: number = isDense ? 11.8 : (isCompact ? 13 : 14);
      const maxL: number = isDense ? 2 : (isCompact ? 3 : 4);
      const lh: number = isDense ? 16 : (isCompact ? 18 : 19.5);
      const charsPerLine: number = Math.max(7, Math.floor(contentW / charW));
      h += Math.min(maxL, Math.max(1, Math.ceil(item.text.length / charsPerLine))) * lh + 8;
    }
    if (item.videoBvid !== '' && item.videoCover !== '') {
      h += Math.round(contentW / 1.77) + (isDense ? 38 : (isCompact ? 42 : 48));
    } else if ((item.pgcEpId ?? 0) > 0 || (item.pgcSeasonId ?? 0) > 0) {
      h += Math.round(contentW / 1.77) + (isDense ? 38 : (isCompact ? 42 : 48));
    }
    if ((item.liveRoomId ?? 0) > 0) {
      h += Math.round(contentW / 1.77) + ((item.liveTitle !== undefined && item.liveTitle !== '') ? (isDense ? 34 : 42) : 10);
    }
    if (item.images.length === 1) {
      h += isDense
        ? Math.round(contentW / 1.25) + 6
        : Math.min(isCompact ? 156 : 204, Math.round(contentW * 0.78)) + 8;
    } else if (item.images.length > 1) {
      if (isDense) {
        h += Math.round(contentW / 1.25) + 6;
      } else if (isCompact) {
        const shown: number = Math.min(4, item.images.length);
        const rows: number = Math.ceil(shown / 2);
        const cell: number = (contentW - 4) / 2;
        h += Math.round(rows * cell + (rows - 1) * 4) + 8;
      } else {
        const imgCols: number = (item.images.length === 2 || item.images.length === 4) ? 2 : 3;
        const rows: number = Math.ceil(item.images.length / imgCols);
        const cell: number = (contentW - 6 * (imgCols - 1)) / imgCols;
        h += Math.round(rows * cell + (rows - 1) * 6) + 8;
      }
    }
    if (item.reserve !== undefined) {
      if (isDense) {
        h += item.reserve.desc3 !== '' ? 94 : 78;
      } else if (isCompact) {
        h += item.reserve.desc3 !== '' ? 104 : 84;
      } else {
        h += item.reserve.desc3 !== '' ? 84 : 66;
      }
    }
    if (item.upowerQa !== undefined) {
      h += isDense ? 40 : (isCompact ? 48 : 58);
    }
    const origImgsLenG: number = item.origItem !== undefined ? item.origItem.images.length : 0;
    const hasOrigPgcG: boolean = item.origVideoBvid === '' && item.origItem !== undefined &&
      ((item.origItem.pgcEpId ?? 0) > 0 || (item.origItem.pgcSeasonId ?? 0) > 0);
    const hasOrigLiveG: boolean = item.origVideoBvid === '' && item.origItem !== undefined && (item.origItem.liveRoomId ?? 0) > 0;
    if (item.origAuthorName !== '' || item.origVideoTitle !== '' || item.origText !== '' ||
      item.origReserve !== undefined || origImgsLenG > 0 || hasOrigLiveG || hasOrigPgcG) {
      const origContentW: number = Math.max(60, contentW - (isDense ? 12 : (isCompact ? 16 : 20)));
      if (item.origVideoCover !== '' || hasOrigPgcG) {
        h += isCompact ? (Math.round(origContentW / 1.77) + 56) : 96;
      } else if (hasOrigLiveG) {
        h += isCompact ? (Math.round(origContentW / 1.77) + 52) : 90;
      } else {
        h += isDense ? 46 : 64;
        if (origImgsLenG === 1) {
          h += isDense
            ? Math.round(origContentW / 1.25) + 6
            : Math.min(isCompact ? 132 : 176, Math.round(origContentW * 0.72)) + 6;
        } else if (origImgsLenG > 1) {
          if (isDense) {
            h += Math.round(origContentW / 1.25) + 6;
          } else if (isCompact) {
            const shown: number = Math.min(4, origImgsLenG);
            const rows: number = Math.ceil(shown / 2);
            const cell: number = (origContentW - 4) / 2;
            h += Math.round(rows * cell + (rows - 1) * 4) + 6;
          } else {
            const imgCols: number = (origImgsLenG === 2 || origImgsLenG === 4) ? 2 : 3;
            const rows: number = Math.ceil(origImgsLenG / imgCols);
            const cell: number = (origContentW - 5 * (imgCols - 1)) / imgCols;
            h += Math.round(rows * cell + (rows - 1) * 5) + 6;
          }
        }
      }
      if (item.origReserve !== undefined) {
        h += isCompact ? (item.origReserve.desc3 !== '' ? 96 : 78) : (item.origReserve.desc3 !== '' ? 80 : 62);
      }
    }
    return h;
  }

  static distribute(
    items: DynamicFeedItem[],
    cols: number,
    effectiveLayout: string,
    cardW: number,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    winWidthVp: number = 390
  ): DynMasonryLayout {
    const safeCols: number = cols < 1 ? 1 : (cols > 5 ? 5 : cols);
    const buckets: DynBucketEntry[][] = [];
    const heights: number[] = [];
    const rGap: number = DynamicLayoutCalc.rowGap(effectiveLayout, cardW, infoBoxStyle, winWidthVp, safeCols);
    for (let c = 0; c < safeCols; c++) {
      buckets.push([]);
      heights.push(0);
    }
    for (let i = 0; i < items.length; i++) {
      let targetCol: number = 0;
      if (safeCols === 1) {
        targetCol = 0;
      } else if (i < safeCols) {
        targetCol = i;
      } else {
        let minH: number = heights[0];
        for (let c = 1; c < safeCols; c++) {
          if (heights[c] < minH) {
            minH = heights[c];
            targetCol = c;
          }
        }
      }
      buckets[targetCol].push({ item: items[i], index: i });
      heights[targetCol] += DynamicLayoutCalc.estimateCardHeight(items[i], effectiveLayout, cardW) + rGap;
    }
    let maxH: number = 0;
    for (let c = 0; c < safeCols; c++) {
      if (heights[c] > maxH) {
        maxH = heights[c];
      }
    }
    return { buckets: buckets, maxColHeight: maxH };
  }
}

/**
 * 动态页多态自适应卡片组件：
 * - 通过 @Consume 实时响应 dynLayoutMode / dynCardWidthVp / dynItemRev，点赞等状态更新原位生效零重载图片；
 * - 自动适配「大卡片」「紧凑长条」「双列卡」「三列卡」四种布局，以及手机与平板各档卡片宽度；
 * - 禁用组件复用池：卡片正文由多参数 @Builder 渲染，若跨 UP 主切换复用节点会导致参数缓存冻结并残留旧内容，改为由 LazyForEach 按 item.id 独立挂载。
 */
@Component({ freezeWhenInactive: true })
export struct DynamicFeedCard {
  @Prop itemId: string = '';
  @Prop seedItem: DynamicFeedItem = {
    id: '', type: '', authorMid: 0, authorName: '', authorFace: '',
    pubTime: '', pubAction: '', text: '', images: [],
    videoBvid: '', videoAid: 0, videoTitle: '', videoCover: '',
    videoDurationText: '', videoPlayText: '',
    likeCount: 0, commentCount: 0, forwardCount: 0, isLiked: false,
    commentOid: '', commentType: 0,
    origAuthorName: '', origText: '', origVideoBvid: '', origVideoTitle: '', origVideoCover: ''
  };
  lookupItem: (id: string) => DynamicFeedItem | null = () => null;
  lookupIndex: (id: string) => number = () => 0;
  onOpenDetail: (item: DynamicFeedItem, focusComment: boolean) => void = () => {};
  onOpenAuthor: (item: DynamicFeedItem) => void = () => {};
  onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void = () => {};
  onOpenBangumi: (seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string) => void = () => {};
  onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void = () => {};
  onOpenImage: (url: string, geoId: string) => void = () => {};
  onOpenLink: (link: CommentJumpLink) => void = () => {};
  onToggleLike: (item: DynamicFeedItem, idx: number) => void = () => {};
  onOpenRepost: (item: DynamicFeedItem) => void = () => {};
  onDelete: (item: DynamicFeedItem) => void = () => {};
  isSwipeClickBlocked: () => boolean = () => false;

  @Consume('dynLayoutMode') layoutMode: string;
  @Consume('dynCardWidthVp') cardWidthVp: number;
  @Consume('dynItemRev') dynItemRev: number;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('aiNoticeRev') aiNoticeRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink(StorageKeys.SHOW_COVER_VIEW_COUNT) showCoverViewCount: boolean = SHOW_COVER_VIEW_COUNT_DEFAULT;
  @StorageLink(StorageKeys.DYN_STAT_REV) @Watch('onDynStatRevChange') dynStatRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private likeAnimArmed: boolean = false;
  @State private localStatRev: number = 0;
  private lastStatSig: string = '';
  private cachedBoxStyle: string = '';
  private cachedBoxLayoutMode: string = '';
  private cachedBoxWinW: number = -1;
  private cachedBoxCardW: number = -1;
  private cachedBoxVal: DynamicFeedBoxLayout | undefined = undefined;
  private cachedCurItemId: string = '';
  private cachedCurSeed: DynamicFeedItem | undefined = undefined;
  private cachedCurDynRev: number = -1;
  private cachedCurStatRev: number = -1;
  private cachedCurItem: DynamicFeedItem | undefined = undefined;
  private cachedCoverPlanEnabled: boolean = false;
  private cachedCoverPlanRaw: string = '';
  private cachedCoverPlanDense: boolean = false;
  private cachedCoverPlanCompact: boolean = false;
  private cachedCoverPlanW: number = -1;
  private cachedCoverPlanVal: CoverViewCountPlan | undefined = undefined;

  aboutToAppear(): void {
    this.lastStatSig = DynamicStatStore.statSignature(this.itemId);
  }

  private onDynStatRevChange(): void {
    const nextSig: string = DynamicStatStore.statSignature(this.itemId);
    if (nextSig !== this.lastStatSig) {
      this.lastStatSig = nextSig;
      this.localStatRev += 1;
    }
  }

  private cardBoxLayout(): DynamicFeedBoxLayout {
    const style: string = this.playerInfoBoxStyle;
    const mode: string = this.layoutMode;
    const winW: number = this.winWidthVp;
    const cardW: number = this.cardWidthVp;
    if (
      this.cachedBoxVal !== undefined &&
      this.cachedBoxStyle === style &&
      this.cachedBoxLayoutMode === mode &&
      this.cachedBoxWinW === winW &&
      this.cachedBoxCardW === cardW
    ) {
      return this.cachedBoxVal;
    }
    const next: DynamicFeedBoxLayout = resolveDynamicFeedBoxLayout(
      style,
      mode,
      winW,
      resolvePagePad(winW),
      resolveDynamicColumns(winW, mode),
      cardW
    );
    this.cachedBoxStyle = style;
    this.cachedBoxLayoutMode = mode;
    this.cachedBoxWinW = winW;
    this.cachedBoxCardW = cardW;
    this.cachedBoxVal = next;
    return next;
  }

  private mediaCornerRadius(dense: boolean): number {
    const box: DynamicFeedBoxLayout = this.cardBoxLayout();
    return box.continuous ? box.mediaRadius : (dense ? Tokens.rSm : Tokens.rMd);
  }

  private cardShellBg(): ResourceColor {
    const box: DynamicFeedBoxLayout = this.cardBoxLayout();
    if (!box.continuous) {
      return Mat.cardBg(this.hdsOn);
    }
    if (!box.showCardChrome) {
      return !this.themeDark ? Tokens.surface : Color.Transparent;
    }
    return Tokens.surface;
  }

  private cardShellBorder(): BorderOptions {
    const box: DynamicFeedBoxLayout = this.cardBoxLayout();
    if (!box.continuous) {
      return Mat.cardBorder(this.hdsOn);
    }
    if (!box.showCardChrome) {
      return { width: { bottom: 0.5 }, color: Tokens.lineSoft };
    }
    return (this.themeDark && this.pureBlackDark)
      ? { width: 0.5, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent };
  }

  private readonly heroPrefix: string = HeroTransition.allocId('dyn');
  private readonly touchPrewarm: TouchPrewarmGuard = new TouchPrewarmGuard();
  private lastVideoLongPressAt: number = 0;
  private lastImageLongPressAt: number = 0;
  private lastInlineLinkTapAt: number = 0;

  aboutToDisappear(): void {
    this.touchPrewarm.clear();
  }

  private handleMediaTouch(ev: TouchEvent, bvid: string, pgcSid: number = 0, pgcEp: number = 0): void {
    this.touchPrewarm.handleMediaTouch(ev, bvid, 0, undefined, pgcSid, pgcEp, this.isSwipeClickBlocked());
  }

  private hasPgc(item: DynamicFeedItem): boolean {
    return (item.pgcEpId ?? 0) > 0 || (item.pgcSeasonId ?? 0) > 0;
  }

  private hasOrigPgc(item: DynamicFeedItem): boolean {
    return item.origVideoBvid === '' && item.origItem !== undefined && this.hasPgc(item.origItem);
  }

  private isPgcAuthorTarget(item: DynamicFeedItem): boolean {
    return item.isPgcAuthor === true && this.hasPgc(item);
  }

  private pgcCoverUrl(item: DynamicFeedItem): string {
    if (item.pgcCover !== undefined && item.pgcCover !== '') {
      return item.pgcCover;
    }
    if (item.images.length > 0 && item.images[0] !== '') {
      return item.images[0];
    }
    return item.authorFace;
  }

  private pgcDisplayTitle(item: DynamicFeedItem): string {
    if (item.pgcTitle !== undefined && item.pgcTitle !== '') {
      return item.pgcTitle;
    }
    if (item.text !== '') {
      return item.text;
    }
    return item.authorName !== '' ? item.authorName : '追剧更新';
  }

  private pgcBadgeLabel(item: DynamicFeedItem): string {
    return (item.pgcBadge !== undefined && item.pgcBadge !== '') ? item.pgcBadge : '追剧';
  }

  private openPgcCard(target: DynamicFeedItem, heroNodeId: string, radiusVp: number): void {
    if (this.isSwipeClickBlocked() || !this.hasPgc(target)) {
      return;
    }
    const sid: number = target.pgcSeasonId ?? 0;
    const ep: number = target.pgcEpId ?? 0;
    Haptics.tap();
    if (heroNodeId !== '') {
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        heroNodeId,
        radiusVp,
        HeroTransition.playerMatchKey('', 0, sid, ep)
      );
    } else {
      HeroTransition.clearPendingPlayerSource();
    }
    this.onOpenBangumi(
      sid,
      ep,
      this.pgcDisplayTitle(target),
      this.pgcCoverUrl(target),
      this.pgcBadgeLabel(target),
      target.authorName,
      target.authorFace
    );
  }

  private openBigImageWithGuard(url: string, heroId: string, radiusVp: number, fromLongPress: boolean): void {
    if (this.isSwipeClickBlocked() || url === '') {
      return;
    }
    const now: number = Date.now();
    this.lastInlineLinkTapAt = now;
    if (fromLongPress) {
      this.lastImageLongPressAt = now;
    }
    Haptics.tap();
    HeroTransition.openBigImage(this.getUIContext(), url, heroId, radiusVp);
  }

  private openGalleryWithGuard(imgs: string[], idx: number, heroIds: string[], radiusVp: number, fromLongPress: boolean): void {
    if (this.isSwipeClickBlocked() || imgs.length === 0) {
      return;
    }
    const now: number = Date.now();
    this.lastInlineLinkTapAt = now;
    if (fromLongPress) {
      this.lastImageLongPressAt = now;
    }
    Haptics.tap();
    HeroTransition.openBigImageGallery(this.getUIContext(), imgs, idx, heroIds, radiusVp);
  }

  private triggerInlineLink(link: CommentJumpLink): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    this.lastInlineLinkTapAt = Date.now();
    this.onOpenLink(link);
  }

  private triggerQaJump(qa: DynamicQaJumpInfo): void {
    if (this.isSwipeClickBlocked() || qa.url === '') {
      return;
    }
    this.lastInlineLinkTapAt = Date.now();
    this.onOpenLink({
      key: qa.url,
      title: qa.title !== '' ? qa.title : '充电专属问答',
      url: qa.url,
      kind: 'upower_qa'
    });
  }

  private curItem(): DynamicFeedItem {
    const rev: number = this.dynItemRev;
    const statRev: number = this.localStatRev;
    const id: string = this.itemId;
    const seed: DynamicFeedItem = this.seedItem;
    if (
      this.cachedCurItem !== undefined &&
      this.cachedCurItemId === id &&
      this.cachedCurSeed === seed &&
      this.cachedCurDynRev === rev &&
      this.cachedCurStatRev === statRev
    ) {
      return this.cachedCurItem;
    }
    let base: DynamicFeedItem = seed;
    if (rev >= 0 && id !== '') {
      const latest: DynamicFeedItem | null = this.lookupItem(id);
      if (latest !== null) {
        base = latest;
      }
    }
    const resolved: DynamicFeedItem = statRev >= 0 ? DynamicStatStore.applyToItem(base) : base;
    this.cachedCurItemId = id;
    this.cachedCurSeed = seed;
    this.cachedCurDynRev = rev;
    this.cachedCurStatRev = statRev;
    this.cachedCurItem = resolved;
    return resolved;
  }

  private curIndex(): number {
    const _rev: number = this.dynItemRev;
    if (_rev >= 0 && this.itemId !== '') {
      return this.lookupIndex(this.itemId);
    }
    return 0;
  }

  private curListPubTime(): string {
    const pt: string = this.curItem().pubTime;
    return pt !== '' ? ('· ' + pt) : '';
  }

  private curVerticalPubTime(compact: boolean): string {
    const cur: DynamicFeedItem = this.curItem();
    if (!compact && cur.pubTime !== '' && cur.pubAction !== '') {
      return cur.pubTime + ' · ' + cur.pubAction;
    }
    return cur.pubTime !== '' ? cur.pubTime : cur.pubAction;
  }

  private curLiveOnline(): boolean {
    return (this.curItem().liveStatus ?? 1) === 1;
  }

  private curOrigLiveOnline(): boolean {
    const orig: DynamicFeedItem | undefined = this.curItem().origItem;
    return ((orig !== undefined ? orig.liveStatus : undefined) ?? 1) === 1;
  }

  private curReserveInfo(fallback: DynamicReserveInfo): DynamicReserveInfo {
    const cur: DynamicReserveInfo | undefined = this.curItem().reserve;
    return cur !== undefined ? cur : fallback;
  }

  private curOrigReserveInfo(fallback: DynamicReserveInfo): DynamicReserveInfo {
    const cur: DynamicReserveInfo | undefined = this.curItem().origReserve;
    return cur !== undefined ? cur : fallback;
  }

  private actionDense(listCompact: boolean): boolean {
    return listCompact ? false : this.isDenseCard();
  }

  private actionCompact(listCompact: boolean): boolean {
    return listCompact ? true : this.isCompactCard();
  }

  private authorDisplayName(item: DynamicFeedItem): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return item.authorName;
    }
    return PrefsStore.formatUpName(item.authorMid, item.authorName);
  }

  private canOpenOrigDetail(item: DynamicFeedItem): boolean {
    return item.origItem !== undefined && item.origItem.id !== '' && item.origItem.id !== '0' && item.origItem.type !== 'DYNAMIC_TYPE_NONE';
  }

  private canOpenOrigAuthor(item: DynamicFeedItem): boolean {
    return item.origItem !== undefined && (item.origItem.authorMid > 0 || this.isPgcAuthorTarget(item.origItem));
  }

  private origAuthorDisplayName(item: DynamicFeedItem): string {
    const _rev: number = this.upRemarkRev;
    if (_rev >= 0 && item.origItem !== undefined && item.origItem.authorMid > 0) {
      const name: string = item.origItem.authorName !== '' ? item.origItem.authorName : item.origAuthorName;
      return PrefsStore.formatUpName(item.origItem.authorMid, name);
    }
    return item.origAuthorName;
  }

  private openOrigAuthorOrDetail(item: DynamicFeedItem): void {
    if (item.origItem !== undefined && this.isPgcAuthorTarget(item.origItem)) {
      this.openPgcCard(item.origItem, '', Tokens.rSm);
      return;
    }
    if (item.origItem !== undefined && item.origItem.authorMid > 0) {
      this.onOpenAuthor(item.origItem);
      return;
    }
    this.openOrigDetailOrSelf(item);
  }

  private openOrigDetailOrSelf(item: DynamicFeedItem): void {
    if ((Date.now() - this.lastInlineLinkTapAt) < 280 || (Date.now() - this.lastImageLongPressAt) < 600) {
      return;
    }
    if (this.canOpenOrigDetail(item) && item.origItem !== undefined) {
      this.onOpenDetail(item.origItem, false);
      return;
    }
    this.onOpenDetail(item, false);
  }

  private isChargeDyn(item: DynamicFeedItem): boolean {
    if (this.chargeVideoRev < 0) {
      return false;
    }
    return ChargeContentLabel.isDynamicChargeOnly(item);
  }

  private isOrigChargeDyn(item: DynamicFeedItem): boolean {
    if (this.chargeVideoRev < 0) {
      return false;
    }
    return ChargeContentLabel.isOrigDynamicChargeOnly(item);
  }

  private toVideoCard(item: DynamicFeedItem): VideoCardItem {
    return {
      id: 'dyn_' + item.id + '_' + item.videoBvid,
      bvid: item.videoBvid,
      aid: item.videoAid,
      cid: 0,
      title: item.videoTitle,
      cover: item.videoCover,
      ownerName: item.authorName,
      ownerMid: item.authorMid,
      ownerFace: item.authorFace,
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 0,
      pubdate: 0,
      tname: '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0,
      isChargeOnly: this.isChargeDyn(item) ? true : undefined
    };
  }

  private gridImageCols(total: number): number {
    return (total === 2 || total === 4) ? 2 : 3;
  }

  private gridFlatIndex(total: number, rIdx: number, cIdx: number): number {
    return rIdx * this.gridImageCols(total) + cIdx;
  }

  private buildImageNodeIds(count: number, suffix: string): string[] {
    const ids: string[] = [];
    for (let i = 0; i < count; i++) {
      ids.push(this.heroPrefix + suffix + String(i));
    }
    return ids;
  }

  private chunkImages(imgs: string[]): string[][] {
    const cols: number = this.gridImageCols(imgs.length);
    const rows: string[][] = [];
    for (let i = 0; i < imgs.length; i += cols) {
      rows.push(imgs.slice(i, i + cols));
    }
    return rows;
  }

  private chunkCompactImages(imgs: string[]): string[][] {
    const capped: string[] = imgs.slice(0, 4);
    const rows: string[][] = [];
    for (let i = 0; i < capped.length; i += 2) {
      rows.push(capped.slice(i, i + 2));
    }
    return rows;
  }

  private isDenseCard(): boolean {
    return this.layoutMode !== 'large' && this.layoutMode !== 'list' && this.cardWidthVp < 155;
  }

  private isCompactCard(): boolean {
    return this.layoutMode !== 'large' && this.layoutMode !== 'list' && this.cardWidthVp < 240;
  }

  private dynAiKind(item: DynamicFeedItem): ContentNoticeKind {
    if (!this.showAiContentLabel || this.aiNoticeRev < 0) {
      return 'none';
    }
    const direct: ContentNoticeKind = AiContentLabel.classify(item.contentNotice, item.isAigc === true);
    if (direct === 'ai_declared' || direct === 'ai_suspected') {
      return direct;
    }
    if (item.videoBvid !== '') {
      const cached = AiContentLabel.getCachedVideoNotice(item.videoBvid);
      if (cached !== null) {
        const ck: ContentNoticeKind = AiContentLabel.classify(cached.msg, false);
        if (ck === 'ai_declared' || ck === 'ai_suspected') {
          return ck;
        }
      }
    }
    return 'none';
  }

  private typeTag(item: DynamicFeedItem): string {
    if (item.videoBvid !== '' && item.videoCover !== '') {
      return '视频';
    }
    if (this.hasPgc(item)) {
      return this.pgcBadgeLabel(item);
    }
    if ((item.liveRoomId ?? 0) > 0) {
      return '直播';
    }
    if (item.type === 'DYNAMIC_TYPE_ARTICLE') {
      return '专栏';
    }
    if (item.origAuthorName !== '' || item.origVideoTitle !== '' || item.origReserve !== undefined || this.hasOrigPgc(item)) {
      return '转发';
    }
    if (item.reserve !== undefined) {
      return item.reserve.desc3 !== '' ? '预约抽奖' : '预约';
    }
    if (item.upowerQa !== undefined) {
      return '问答';
    }
    if (item.images.length > 0) {
      return '图文';
    }
    return '';
  }

  private origImagesOf(item: DynamicFeedItem): string[] {
    if (item.origItem !== undefined && item.origItem.images.length > 0) {
      return item.origItem.images;
    }
    return [];
  }

  private hasOrigLive(item: DynamicFeedItem): boolean {
    return item.origVideoBvid === '' && item.origItem !== undefined && (item.origItem.liveRoomId ?? 0) > 0;
  }

  private listThumbUrl(item: DynamicFeedItem, kind: string): string {
    if (kind === 'video') {
      return item.videoCover;
    }
    if (kind === 'pgc') {
      return this.pgcCoverUrl(item);
    }
    if (kind === 'live') {
      return (item.liveCover !== undefined && item.liveCover !== '') ? item.liveCover : item.authorFace;
    }
    if (kind === 'image') {
      return item.images.length > 0 ? item.images[0] : '';
    }
    if (kind === 'orig_video') {
      return item.origVideoCover;
    }
    if (kind === 'orig_pgc' && item.origItem !== undefined) {
      return this.pgcCoverUrl(item.origItem);
    }
    if (kind === 'orig_live' && item.origItem !== undefined) {
      return (item.origItem.liveCover !== undefined && item.origItem.liveCover !== '')
        ? item.origItem.liveCover
        : item.origItem.authorFace;
    }
    if (kind === 'orig_image') {
      const oImgs: string[] = this.origImagesOf(item);
      return oImgs.length > 0 ? oImgs[0] : '';
    }
    return '';
  }

  private listMediaKind(item: DynamicFeedItem): string {
    if (item.videoBvid !== '' && item.videoCover !== '') {
      return 'video';
    }
    if (this.hasPgc(item)) {
      return 'pgc';
    }
    if ((item.liveRoomId ?? 0) > 0) {
      return 'live';
    }
    if (item.images.length > 0) {
      return 'image';
    }
    if (item.origVideoBvid !== '' && item.origVideoCover !== '') {
      return 'orig_video';
    }
    if (this.hasOrigPgc(item)) {
      return 'orig_pgc';
    }
    if (this.hasOrigLive(item)) {
      return 'orig_live';
    }
    if (this.origImagesOf(item).length > 0) {
      return 'orig_image';
    }
    return 'none';
  }

  private listPrimaryTitle(item: DynamicFeedItem, kind: string): string {
    if (kind === 'video') {
      return item.videoTitle !== '' ? item.videoTitle : item.text;
    }
    if (kind === 'pgc') {
      return this.pgcDisplayTitle(item);
    }
    if (kind === 'live') {
      return (item.liveTitle !== undefined && item.liveTitle !== '')
        ? item.liveTitle
        : (item.text !== '' ? item.text : (item.authorName + ' 的直播间'));
    }
    if (kind === 'orig_video') {
      return item.text !== '' ? item.text : item.origVideoTitle;
    }
    if (kind === 'orig_pgc') {
      if (item.text !== '') {
        return item.text;
      }
      return item.origItem !== undefined ? this.pgcDisplayTitle(item.origItem) : item.origAuthorName;
    }
    if (kind === 'orig_live') {
      if (item.text !== '') {
        return item.text;
      }
      return (item.origItem !== undefined && item.origItem.liveTitle !== undefined && item.origItem.liveTitle !== '')
        ? item.origItem.liveTitle
        : (item.origAuthorName !== '' ? (item.origAuthorName + ' 的直播间') : '转发直播');
    }
    if (kind === 'orig_image') {
      return item.text !== '' ? item.text : item.origText;
    }
    if (item.videoTitle !== '' && item.type === 'DYNAMIC_TYPE_ARTICLE') {
      return item.videoTitle;
    }
    return item.text;
  }

  private shouldUseRichListPrimaryTitle(item: DynamicFeedItem, kind: string): boolean {
    if (item.text === '' || item.type === 'DYNAMIC_TYPE_ARTICLE') {
      return false;
    }
    return kind === 'image' ||
      kind === 'orig_image' ||
      kind === 'orig_video' ||
      kind === 'orig_pgc' ||
      kind === 'orig_live';
  }

  private hasVideoStat(raw: string | undefined): boolean {
    if (raw === undefined) {
      return false;
    }
    const s: string = raw.trim();
    return s !== '' && s !== '-' && s !== '0';
  }

  private dynCoverViewCountPlan(
    rawPlayText: string | undefined,
    dense: boolean,
    compact: boolean,
    coverW: number
  ): CoverViewCountPlan {
    const enabled: boolean = this.showCoverViewCount;
    const rawKey: string = rawPlayText ?? '';
    if (
      this.cachedCoverPlanVal !== undefined &&
      this.cachedCoverPlanEnabled === enabled &&
      this.cachedCoverPlanRaw === rawKey &&
      this.cachedCoverPlanDense === dense &&
      this.cachedCoverPlanCompact === compact &&
      this.cachedCoverPlanW === coverW
    ) {
      return this.cachedCoverPlanVal;
    }
    const next: CoverViewCountPlan = resolveCoverViewCountPlan({
      enabled: enabled,
      rawText: rawPlayText,
      isLive: false,
      coverWidthVp: coverW,
      compactGrid: dense,
      isCompactCover: compact || dense
    });
    this.cachedCoverPlanEnabled = enabled;
    this.cachedCoverPlanRaw = rawKey;
    this.cachedCoverPlanDense = dense;
    this.cachedCoverPlanCompact = compact;
    this.cachedCoverPlanW = coverW;
    this.cachedCoverPlanVal = next;
    return next;
  }

  private listSecondaryLine(item: DynamicFeedItem, kind: string): string {
    if (kind === 'video') {
      if (item.text !== '' && item.text !== item.videoTitle) {
        return item.text;
      }
      const parts: string[] = [];
      if (this.hasVideoStat(item.videoPlayText)) {
        const playTxt: string = item.videoPlayText.trim();
        parts.push((playTxt.indexOf('播放') >= 0 || playTxt.indexOf('观看') >= 0) ? playTxt : (playTxt + '播放'));
      }
      if (this.hasVideoStat(item.videoDanmakuText)) {
        const dmTxt: string = (item.videoDanmakuText ?? '').trim();
        parts.push(dmTxt.indexOf('弹幕') >= 0 ? dmTxt : (dmTxt + '弹幕'));
      }
      return parts.join(' · ');
    }
    if (kind === 'pgc') {
      if (item.text !== '' && item.text !== this.pgcDisplayTitle(item)) {
        return item.text;
      }
      const parts: string[] = [];
      if (this.hasVideoStat(item.videoPlayText)) {
        const playTxt: string = item.videoPlayText.trim();
        parts.push((playTxt.indexOf('播放') >= 0 || playTxt.indexOf('观看') >= 0) ? playTxt : (playTxt + '播放'));
      }
      if (this.hasVideoStat(item.videoDanmakuText)) {
        const dmTxt: string = (item.videoDanmakuText ?? '').trim();
        parts.push(dmTxt.indexOf('弹幕') >= 0 ? dmTxt : (dmTxt + '弹幕'));
      }
      return parts.length > 0 ? parts.join(' · ') : '点击进入影片页';
    }
    if (kind === 'live') {
      return item.liveArea ?? '';
    }
    if (kind === 'orig_video') {
      const prefix: string = item.origAuthorName !== '' ? ('@' + item.origAuthorName + ' · ') : '';
      return prefix + item.origVideoTitle;
    }
    if (kind === 'orig_pgc' && item.origItem !== undefined) {
      const prefix: string = item.origAuthorName !== '' ? ('@' + item.origAuthorName + ' · ') : '';
      return prefix + this.pgcDisplayTitle(item.origItem);
    }
    if (kind === 'orig_live') {
      const prefix: string = item.origAuthorName !== '' ? ('@' + item.origAuthorName + ' · ') : '';
      const lTitle: string = (item.origItem !== undefined && item.origItem.liveTitle !== undefined && item.origItem.liveTitle !== '')
        ? item.origItem.liveTitle
        : '直播间';
      return prefix + lTitle;
    }
    if (kind === 'orig_image') {
      if (item.text === '') {
        return item.origAuthorName !== '' ? ('@' + item.origAuthorName) : '';
      }
      return (item.origAuthorName !== '' ? ('@' + item.origAuthorName + '：') : '') + item.origText;
    }
    if (item.origAuthorName !== '' || item.origText !== '') {
      return (item.origAuthorName !== '' ? ('@' + item.origAuthorName + '：') : '') + item.origText;
    }
    return '';
  }

  @Builder
  actionBar(listCompact: boolean) {
    Row() {
      Row({ space: this.actionDense(listCompact) ? 3 : 5 }) {
        SymbolGlyph(this.curItem().isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
          .fontSize(this.actionDense(listCompact) ? 13 : (this.actionCompact(listCompact) ? 14 : 16))
          .fontColor([this.curItem().isLiked ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent) : Tokens.dim2])
          .symbolEffect(Motion.replaceEffect(), this.curItem().isLiked ? 1 : 0)
        Text(Format.count(this.curItem().likeCount))
          .fontSize(this.actionDense(listCompact) ? 10 : (this.actionCompact(listCompact) ? 11 : Tokens.fsCaption))
          .fontColor(this.curItem().isLiked ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent) : Tokens.dim2)
          .contentTransition(this.likeAnimArmed ? Motion.numTransitionIfPos(this.curItem().likeCount) : undefined)
      }
      .padding({
        right: this.actionDense(listCompact) ? 10 : (this.actionCompact(listCompact) ? 14 : 20),
        top: this.actionDense(listCompact) ? 6 : 8,
        bottom: this.actionDense(listCompact) ? 6 : 8
      })
      .constraintSize({ minHeight: this.actionDense(listCompact) ? 28 : 34 })
      .alignItems(VerticalAlign.Center)
      .accessibilityText(this.curItem().isLiked ? '取消点赞' : '点赞')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.likeAnimArmed = true;
        this.onToggleLike(this.curItem(), this.curIndex());
      })

      Row({ space: this.actionDense(listCompact) ? 3 : 5 }) {
        SymbolGlyph($r('sys.symbol.message'))
          .fontSize(this.actionDense(listCompact) ? 13 : (this.actionCompact(listCompact) ? 14 : 16))
          .fontColor([Tokens.dim2])
        Text(Format.count(this.curItem().commentCount))
          .fontSize(this.actionDense(listCompact) ? 10 : (this.actionCompact(listCompact) ? 11 : Tokens.fsCaption))
          .fontColor(Tokens.dim2)
      }
      .padding({
        left: this.actionDense(listCompact) ? 2 : 4,
        right: this.actionDense(listCompact) ? 6 : (this.actionCompact(listCompact) ? 14 : 20),
        top: this.actionDense(listCompact) ? 6 : 8,
        bottom: this.actionDense(listCompact) ? 6 : 8
      })
      .constraintSize({ minHeight: this.actionDense(listCompact) ? 28 : 34 })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.onOpenDetail(this.curItem(), true);
      })

      if (!this.actionDense(listCompact)) {
        Row({ space: this.actionCompact(listCompact) ? 3 : 5 }) {
          SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
            .fontSize(this.actionCompact(listCompact) ? 13.5 : 15)
            .fontColor([Tokens.dim2])
          Text(Format.count(this.curItem().forwardCount))
            .fontSize(this.actionCompact(listCompact) ? 11 : Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .padding({ left: 4, right: this.actionCompact(listCompact) ? 10 : 16, top: 8, bottom: 8 })
        .constraintSize({ minHeight: 34 })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onOpenRepost(this.curItem());
        })
      }

      Blank()

      if (!this.actionDense(listCompact) && this.curItem().authorMid > 0 && this.curItem().authorMid === BiliHttp.cookieMid()) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(this.actionCompact(listCompact) ? 13 : 14)
            .fontColor([Tokens.dim2])
          if (!this.actionCompact(listCompact)) {
            Text('删除')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
          }
        }
        .padding({ left: 6, right: 4, top: 8, bottom: 8 })
        .constraintSize({ minHeight: 34 })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onDelete(this.curItem());
        })
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  /** 紧凑长条布局（list）：横向缩略图 + 右侧标题摘要 + 精简互动栏，单列/平板多列高效率扫读 */
  @Builder
  listCardContent(item: DynamicFeedItem) {
    Column({ space: 8 }) {
      // 紧凑作者头
      Row({ space: 7 }) {
        VerifiedAvatarView({
          srcUrl: item.authorFace,
          avatarSize: 22,
          officialVerify: item.authorOfficialVerify ?? -1
        })
        Text(this.authorDisplayName(item))
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '52%' })
        if (this.curListPubTime() !== '') {
          Text(this.curListPubTime())
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          Blank()
        }
        if (this.isChargeDyn(item) && this.listMediaKind(item) !== 'video' && this.listMediaKind(item) !== 'orig_video') {
          ChargeInlineBadge({ compact: true })
        }
        if (this.dynAiKind(item) !== 'none') {
          AiCardBadge({
            label: this.dynAiKind(item) === 'ai_suspected' ? '疑似AI' : '含AI',
            suspected: this.dynAiKind(item) === 'ai_suspected',
            compact: false
          })
        }
        if (this.typeTag(item) !== '') {
          Text(this.typeTag(item))
            .fontSize(9.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.listMediaKind(item) === 'live' ? Tokens.accentInk : Tokens.accent)
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.listMediaKind(item) === 'live' ? Tokens.accent : Tokens.accentSoft)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.isPgcAuthorTarget(item)) {
          this.openPgcCard(item, '', Tokens.rSm);
        } else if (item.authorMid > 0) {
          this.onOpenAuthor(item);
        }
      })

      if (this.listMediaKind(item) !== 'none') {
        Row({ space: 10 }) {
          // 左侧 124x74 紧凑封面
          Stack({ alignContent: Alignment.TopStart }) {
            Image(this.listThumbUrl(item, this.listMediaKind(item)))
              .id(this.heroPrefix + '_lm')
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize('list_thumb'))
              .backgroundColor(Tokens.surface2)

            if (this.themeDark && this.darkCoverDim &&
              (this.listMediaKind(item) === 'video' || this.listMediaKind(item) === 'pgc' ||
                this.listMediaKind(item) === 'live' || this.listMediaKind(item) === 'orig_video' ||
                this.listMediaKind(item) === 'orig_pgc' || this.listMediaKind(item) === 'orig_live')) {
              Row()
                .width('100%')
                .height('100%')
                .backgroundColor('#38000000')
                .hitTestBehavior(HitTestMode.None)
            }

            if ((this.listMediaKind(item) === 'video' || this.listMediaKind(item) === 'pgc') &&
              this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).showOnCover) {
              Row()
                .width('100%')
                .height(28)
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], ['#AD000000', 1.0]]
                })
                .position({ left: 0, bottom: 0 })
                .hitTestBehavior(HitTestMode.None)
            }

            Column() {
              Row() {
                if (this.listMediaKind(item) === 'live') {
                  Text(this.curLiveOnline() ? '直播中' : '未开播')
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.curLiveOnline() ? Tokens.accent : '#99000000')
                } else if (this.listMediaKind(item) === 'orig_live' && item.origItem !== undefined) {
                  Text(this.curOrigLiveOnline() ? '直播中' : '未开播')
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.curOrigLiveOnline() ? Tokens.accent : '#99000000')
                } else if (this.listMediaKind(item) === 'pgc') {
                  Text(this.pgcBadgeLabel(item))
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                } else if (this.listMediaKind(item) === 'orig_pgc' && item.origItem !== undefined) {
                  Text(this.pgcBadgeLabel(item.origItem))
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                } else if (
                  (this.listMediaKind(item) === 'video' && this.isChargeDyn(item)) ||
                  (this.listMediaKind(item) === 'orig_video' && this.isOrigChargeDyn(item))
                ) {
                  ChargeCoverBadge({ compact: true })
                }
                Blank()
              }
              .width('100%')
              .hitTestBehavior(HitTestMode.Transparent)

              Blank()

              Row() {
                if ((this.listMediaKind(item) === 'video' || this.listMediaKind(item) === 'pgc') &&
                  this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).showOnCover) {
                  Row() {
                    CoverViewCountBadge({
                      text: this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).text,
                      iconSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).iconSize,
                      fontSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).fontSize,
                      maxFontScale: this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).maxFontScale,
                      gap: this.dynCoverViewCountPlan(this.curItem().videoPlayText, false, true, 124).gap
                    })
                  }
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })
                  .margin({ right: 3 })
                  .alignItems(VerticalAlign.Center)
                  .clip(true)
                } else {
                  Blank()
                }
                if (this.listMediaKind(item) === 'video' && item.videoDurationText !== '') {
                  Text(item.videoDurationText)
                    .fontSize(9)
                    .maxFontScale(1.08)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(4)
                    .backgroundColor('#99000000')
                    .flexShrink(0)
                } else if (this.listMediaKind(item) === 'image' && item.images.length > 1) {
                  Text(item.images.length + '图')
                    .fontSize(9.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor('#99000000')
                    .flexShrink(0)
                } else if (this.listMediaKind(item) === 'orig_image' && this.origImagesOf(item).length > 1) {
                  Text(this.origImagesOf(item).length + '图')
                    .fontSize(9.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor('#99000000')
                    .flexShrink(0)
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .height('100%')
            .padding(5)
            .hitTestBehavior(HitTestMode.Transparent)
          }
          .width(124)
          .height(74)
          .borderRadius(Tokens.rSm)
          .clip(true)
          .onTouch((ev: TouchEvent) => {
            const kind: string = this.listMediaKind(item);
            const bvid: string = kind === 'video'
              ? item.videoBvid
              : (kind === 'orig_video' ? item.origVideoBvid : '');
            if (bvid !== '') {
              this.handleMediaTouch(ev, bvid);
            } else if (kind === 'pgc' || (kind === 'orig_pgc' && item.origItem !== undefined)) {
              const target: DynamicFeedItem = kind === 'pgc' ? item : item.origItem!;
              this.handleMediaTouch(ev, '', target.pgcSeasonId ?? 0, target.pgcEpId ?? 0);
            }
          })
          .gesture(
            LongPressGesture({ repeat: false, duration: 420 })
              .onAction(() => {
                if (this.listMediaKind(item) !== 'video' || item.videoBvid === '') {
                  return;
                }
                this.lastVideoLongPressAt = Date.now();
                Haptics.tap();
                VideoDetailPreview.open({
                  item: this.toVideoCard(item),
                  onPlay: () => {
                    this.onOpenVideo(
                      item.videoBvid, item.videoAid, item.videoTitle, item.videoCover,
                      item.authorName, item.authorMid, item.authorFace
                    );
                  }
                });
              })
          )
          .onClick(() => {
            if (this.isSwipeClickBlocked() || (Date.now() - this.lastVideoLongPressAt) < 600) {
              return;
            }
            const kind: string = this.listMediaKind(item);
            if (kind === 'video') {
              Haptics.tap();
              HeroTransition.captureForPlayer(
                this.getUIContext(),
                this.heroPrefix + '_lm',
                Tokens.rSm,
                HeroTransition.playerMatchKey(item.videoBvid)
              );
              this.onOpenVideo(
                item.videoBvid, item.videoAid, item.videoTitle, item.videoCover,
                item.authorName, item.authorMid, item.authorFace
              );
            } else if (kind === 'pgc') {
              this.openPgcCard(item, this.heroPrefix + '_lm', Tokens.rSm);
            } else if (kind === 'live') {
              HeroTransition.captureForPlayer(
                this.getUIContext(),
                this.heroPrefix + '_lm',
                Tokens.rSm,
                HeroTransition.playerMatchKey('', item.liveRoomId ?? 0)
              );
              this.onOpenLive(
                item.liveRoomId ?? 0, item.liveTitle ?? '', item.liveCover ?? '',
                item.authorName, item.authorMid, item.authorFace
              );
            } else if (kind === 'image' && item.images.length > 0) {
              Haptics.tap();
              HeroTransition.openBigImageGallery(
                this.getUIContext(),
                item.images,
                0,
                [this.heroPrefix + '_lm'],
                Tokens.rSm
              );
            } else if (kind === 'orig_video') {
              Haptics.tap();
              HeroTransition.captureForPlayer(
                this.getUIContext(),
                this.heroPrefix + '_lm',
                Tokens.rSm,
                HeroTransition.playerMatchKey(item.origVideoBvid)
              );
              this.onOpenVideo(
                item.origVideoBvid,
                item.origItem !== undefined ? item.origItem.videoAid : 0,
                item.origVideoTitle,
                item.origVideoCover,
                item.origAuthorName,
                item.origItem !== undefined ? item.origItem.authorMid : 0,
                item.origItem !== undefined ? item.origItem.authorFace : ''
              );
            } else if (kind === 'orig_pgc' && item.origItem !== undefined) {
              this.openPgcCard(item.origItem, this.heroPrefix + '_lm', Tokens.rSm);
            } else if (kind === 'orig_live' && item.origItem !== undefined) {
              Haptics.tap();
              HeroTransition.captureForPlayer(
                this.getUIContext(),
                this.heroPrefix + '_lm',
                Tokens.rSm,
                HeroTransition.playerMatchKey('', item.origItem.liveRoomId ?? 0)
              );
              this.onOpenLive(
                item.origItem.liveRoomId ?? 0,
                item.origItem.liveTitle ?? '',
                item.origItem.liveCover ?? '',
                item.origItem.authorName !== '' ? item.origItem.authorName : item.origAuthorName,
                item.origItem.authorMid,
                item.origItem.authorFace
              );
            } else if (kind === 'orig_image') {
              const oImgs: string[] = this.origImagesOf(item);
              if (oImgs.length > 0) {
                Haptics.tap();
                HeroTransition.openBigImageGallery(
                  this.getUIContext(),
                  oImgs,
                  0,
                  [this.heroPrefix + '_lm'],
                  Tokens.rSm
                );
              }
            }
          })

          // 右侧标题与副文案
          Column({ space: 4 }) {
            if (this.shouldUseRichListPrimaryTitle(item, this.listMediaKind(item))) {
              RichEmoteText({
                content: item.text,
                fontSizeVal: 13.5,
                fontColorVal: Tokens.fg,
                lineHeightVal: 18.5,
                maxLinesVal: this.listMediaKind(item) === 'image' ? 3 : 2,
                enableLinks: true,
                jumpLinks: item.jumpLinks ?? EMPTY_JUMP_LINKS,
                onLinkClick: (link: CommentJumpLink) => {
                  this.triggerInlineLink(link);
                }
              })
            } else if (this.listMediaKind(item) === 'orig_image' && item.text === '' && item.origText !== '' &&
              (hasViewPictureJumpLink(item.origItem !== undefined ? item.origItem.jumpLinks : undefined) ||
                hasLotteryJumpLink(item.origItem !== undefined ? item.origItem.jumpLinks : undefined))) {
              RichEmoteText({
                content: item.origText,
                fontSizeVal: 13.5,
                fontColorVal: Tokens.fg,
                lineHeightVal: 18.5,
                maxLinesVal: 2,
                enableLinks: true,
                jumpLinks: item.origItem !== undefined ? (item.origItem.jumpLinks ?? EMPTY_JUMP_LINKS) : EMPTY_JUMP_LINKS,
                onLinkClick: (link: CommentJumpLink) => {
                  this.triggerInlineLink(link);
                }
              })
            } else if (this.listPrimaryTitle(item, this.listMediaKind(item)) !== '') {
              Text(this.listPrimaryTitle(item, this.listMediaKind(item)))
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .lineHeight(18.5)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }

            if (this.listSecondaryLine(this.curItem(), this.listMediaKind(item)) !== '' || this.listMediaKind(item) === 'video') {
              Row({ space: 4 }) {
                if (((this.listMediaKind(item) === 'video' && item.text !== item.videoTitle) ||
                  (this.listMediaKind(item) === 'pgc' && item.text !== this.pgcDisplayTitle(item))) &&
                  item.text !== '' && (hasViewPictureJumpLink(item.jumpLinks) || hasLotteryJumpLink(item.jumpLinks))) {
                  Column() {
                    RichEmoteText({
                      content: item.text,
                      fontSizeVal: 11.5,
                      fontColorVal: Tokens.dim,
                      lineHeightVal: 16,
                      maxLinesVal: 1,
                      enableLinks: true,
                      jumpLinks: item.jumpLinks ?? EMPTY_JUMP_LINKS,
                      onLinkClick: (link: CommentJumpLink) => {
                        this.triggerInlineLink(link);
                      }
                    })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                } else if (this.listMediaKind(item) === 'orig_image' && item.text !== '' && item.origText !== '' &&
                  (hasViewPictureJumpLink(item.origItem !== undefined ? item.origItem.jumpLinks : undefined) ||
                    hasLotteryJumpLink(item.origItem !== undefined ? item.origItem.jumpLinks : undefined))) {
                  Column() {
                    RichEmoteText({
                      prefixText: item.origAuthorName !== '' ? ('@' + item.origAuthorName + '：') : '',
                      content: item.origText,
                      fontSizeVal: 11.5,
                      fontColorVal: Tokens.dim,
                      lineHeightVal: 16,
                      maxLinesVal: 1,
                      enableLinks: true,
                      jumpLinks: item.origItem !== undefined ? (item.origItem.jumpLinks ?? EMPTY_JUMP_LINKS) : EMPTY_JUMP_LINKS,
                      onLinkClick: (link: CommentJumpLink) => {
                        this.triggerInlineLink(link);
                      }
                    })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                } else if (this.listSecondaryLine(this.curItem(), this.listMediaKind(item)) !== '') {
                  Text(this.listSecondaryLine(this.curItem(), this.listMediaKind(item)))
                    .fontSize(11.5)
                    .fontColor(Tokens.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                } else {
                  Blank()
                }
                if (this.listMediaKind(item) === 'video') {
                  VideoCoverMoreButton({
                    item: this.toVideoCard(item),
                    compact: true,
                    inlineTone: true
                  })
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          .justifyContent(FlexAlign.Start)
          .constraintSize({ minHeight: 74 })
          .onClick(() => {
            if (this.listMediaKind(item) === 'pgc') {
              this.openPgcCard(item, this.heroPrefix + '_lm', Tokens.rSm);
            } else {
              if ((Date.now() - this.lastInlineLinkTapAt) < 280) {
                return;
              }
              this.onOpenDetail(this.curItem(), false);
            }
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        if (item.text !== '') {
          RichEmoteText({
            content: item.text,
            fontSizeVal: 13.5,
            fontColorVal: Tokens.fg,
            lineHeightVal: 19,
            maxLinesVal: 3,
            enableLinks: true,
            jumpLinks: item.jumpLinks ?? EMPTY_JUMP_LINKS,
            onLinkClick: (link: CommentJumpLink) => {
              this.triggerInlineLink(link);
            }
          })
        }
        if (item.origAuthorName !== '' || item.origText !== '' || item.origReserve !== undefined || item.origItem !== undefined) {
          Column({ space: 5 }) {
            if (item.origAuthorName !== '' || this.canOpenOrigDetail(item)) {
              Row({ space: 4 }) {
                if (item.origAuthorName !== '') {
                  Text('@' + this.origAuthorDisplayName(item))
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: '72%' })
                    .padding({ top: 1, bottom: 1, right: 6 })
                    .clickEffect(this.canOpenOrigAuthor(item) ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
                    .onClick(() => {
                      this.openOrigAuthorOrDetail(item);
                    })
                }
                Blank()
                if (this.canOpenOrigDetail(item)) {
                  Row({ space: 1 }) {
                    Text('原动态')
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(10)
                      .fontColor([Tokens.dim2])
                  }
                }
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            if (item.origText !== '') {
              RichEmoteText({
                content: item.origText,
                fontSizeVal: 12,
                fontColorVal: Tokens.dim,
                lineHeightVal: 17,
                maxLinesVal: 2,
                enableLinks: true,
                jumpLinks: item.origItem !== undefined ? (item.origItem.jumpLinks ?? EMPTY_JUMP_LINKS) : EMPTY_JUMP_LINKS,
                onLinkClick: (link: CommentJumpLink) => {
                  this.triggerInlineLink(link);
                }
              })
            }
            if (item.origReserve !== undefined) {
              DynamicReserveCard({
                reserve: this.curOrigReserveInfo(item.origReserve),
                compact: true,
                stacked: this.cardWidthVp < 255,
                inRepost: true,
                authorName: item.origAuthorName !== '' ? item.origAuthorName : item.authorName,
                authorMid: item.origReserve.upMid > 0
                  ? item.origReserve.upMid
                  : (item.origItem !== undefined ? item.origItem.authorMid : 0),
                authorFace: item.origItem !== undefined ? item.origItem.authorFace : '',
                onOpenVideo: this.onOpenVideo,
                onOpenLive: this.onOpenLive,
                onOpenLink: (link: CommentJumpLink) => {
                  this.triggerInlineLink(link);
                }
              })
            }
            if (item.origItem !== undefined && item.origItem.upowerQa !== undefined) {
              DynamicUpowerQaCard({
                qa: item.origItem.upowerQa,
                compact: true,
                inRepost: true,
                authorName: item.origAuthorName !== '' ? item.origAuthorName : item.authorName,
                onOpen: (qa: DynamicQaJumpInfo) => {
                  this.triggerQaJump(qa);
                }
              })
            }
          }
          .width('100%')
          .padding(8)
          .borderRadius(Tokens.rSm)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)
          .clickEffect(this.canOpenOrigDetail(item) ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
          .onClick(() => {
            this.openOrigDetailOrSelf(item);
          })
        }
      }

      if (item.reserve !== undefined) {
        DynamicReserveCard({
          reserve: this.curReserveInfo(item.reserve),
          compact: true,
          stacked: this.cardWidthVp < 240,
          authorName: item.authorName,
          authorMid: item.authorMid,
          authorFace: item.authorFace,
          onOpenVideo: this.onOpenVideo,
          onOpenLive: this.onOpenLive,
          onOpenLink: (link: CommentJumpLink) => {
            this.triggerInlineLink(link);
          }
        })
      } else if (item.origReserve !== undefined && this.listMediaKind(item) !== 'none') {
        DynamicReserveCard({
          reserve: this.curOrigReserveInfo(item.origReserve),
          compact: true,
          stacked: this.cardWidthVp < 240,
          authorName: item.origAuthorName !== '' ? item.origAuthorName : item.authorName,
          authorMid: item.origReserve.upMid,
          authorFace: '',
          onOpenVideo: this.onOpenVideo,
          onOpenLive: this.onOpenLive,
          onOpenLink: (link: CommentJumpLink) => {
            this.triggerInlineLink(link);
          }
        })
      }

      if (item.upowerQa !== undefined) {
        DynamicUpowerQaCard({
          qa: item.upowerQa,
          compact: true,
          authorName: item.authorName,
          onOpen: (qa: DynamicQaJumpInfo) => {
            this.triggerQaJump(qa);
          }
        })
      }

      this.actionBar(true)
    }
    .width('100%')
    .padding(11)
  }

  /** 完整卡片 / 瀑布流多列卡片（large / grid2 / grid3 统一宽度自适应渲染） */
  @Builder
  verticalCardContent(item: DynamicFeedItem, dense: boolean, compact: boolean, isLarge: boolean) {
    Column({ space: dense ? 6 : (compact ? 8 : 10) }) {
      // 作者行
      Row({ space: dense ? 6 : (compact ? 8 : 10) }) {
        VerifiedAvatarView({
          srcUrl: item.authorFace,
          avatarSize: dense ? 22 : (compact ? 28 : (isLarge ? 38 : 32)),
          officialVerify: item.authorOfficialVerify ?? -1
        })
        Column({ space: dense ? 0 : 2 }) {
          Text(this.authorDisplayName(item))
            .fontSize(dense ? 11.5 : (compact ? 12.5 : (isLarge ? Tokens.fsBody : 13.5)))
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (!dense) {
            Text(this.curVerticalPubTime(compact))
              .fontSize(compact ? 10.5 : 11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.isChargeDyn(item) && !(item.videoBvid !== '' && item.videoCover !== '')) {
          ChargeInlineBadge({ compact: dense })
        }
        if (this.dynAiKind(item) !== 'none') {
          AiCardBadge({
            label: dense ? 'AI' : (this.dynAiKind(item) === 'ai_suspected' ? '疑似AI' : '含AI'),
            suspected: this.dynAiKind(item) === 'ai_suspected',
            compact: dense
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.isPgcAuthorTarget(item)) {
          this.openPgcCard(item, '', dense ? Tokens.rSm : Tokens.rMd);
        } else if (item.authorMid > 0) {
          this.onOpenAuthor(item);
        }
      })

      // 专栏无视频封面时的独立标题兜底
      if (item.type === 'DYNAMIC_TYPE_ARTICLE' && item.videoBvid === '' && item.videoTitle !== '') {
        Text(item.videoTitle)
          .fontSize(dense ? 12 : (compact ? 13 : Tokens.fsBody))
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (item.text !== '') {
        RichEmoteText({
          content: item.text,
          fontSizeVal: dense ? 11.5 : (compact ? 12.5 : (isLarge ? Tokens.fsBody : 13.5)),
          fontColorVal: Tokens.fg,
          lineHeightVal: dense ? 16 : (compact ? 18 : (isLarge ? 21 : 19.5)),
          maxLinesVal: dense ? 2 : (compact ? 3 : (isLarge ? 6 : 4)),
          enableLinks: true,
          jumpLinks: item.jumpLinks ?? EMPTY_JUMP_LINKS,
          onLinkClick: (link: CommentJumpLink) => {
            this.triggerInlineLink(link);
          }
        })
      }

      // 视频动态卡片
      if (item.videoBvid !== '' && item.videoCover !== '') {
        Column({ space: dense ? 4 : 6 }) {
          Stack({ alignContent: Alignment.BottomStart }) {
            Image(item.videoCover)
              .id(this.heroPrefix + '_v')
              .width('100%')
              .aspectRatio(1.77)
              .borderRadius(this.mediaCornerRadius(dense))
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize(isLarge ? 'video_large' : 'video_cover'))
              .backgroundColor(Tokens.surface2)

            if (this.themeDark && this.darkCoverDim) {
              Row()
                .width('100%')
                .aspectRatio(1.77)
                .borderRadius(this.mediaCornerRadius(dense))
                .backgroundColor('#38000000')
                .hitTestBehavior(HitTestMode.None)
            }

            if (this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).showOnCover ||
              (!dense && this.hasVideoStat(this.curItem().videoDanmakuText))) {
              Row()
                .width('100%')
                .height(dense ? 28 : 34)
                .borderRadius({
                  bottomLeft: this.mediaCornerRadius(dense),
                  bottomRight: this.mediaCornerRadius(dense)
                })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], [dense ? '#AD000000' : '#9E000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.None)
            }

            Column() {
              Row() {
                if (this.isChargeDyn(item)) {
                  ChargeCoverBadge({ compact: dense || compact })
                }
                Blank()
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .hitTestBehavior(HitTestMode.Transparent)

              Blank()

              if (item.videoDurationText !== '' ||
                this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).showOnCover ||
                (!dense && this.hasVideoStat(this.curItem().videoDanmakuText))) {
                Row() {
                  Row({ space: isLarge ? 10 : 7 }) {
                    if (this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).showOnCover) {
                      CoverViewCountBadge({
                        text: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).text,
                        iconSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).iconSize,
                        fontSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).fontSize,
                        maxFontScale: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).maxFontScale,
                        gap: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).gap
                      })
                    }
                    if (!dense && this.hasVideoStat(this.curItem().videoDanmakuText)) {
                      Row({ space: 2.5 }) {
                        SymbolGlyph($r('sys.symbol.list_bullet_square'))
                          .fontSize(compact ? 10 : 11)
                          .maxFontScale(1.15)
                          .fontColor(['#F2FFFFFF'])
                          .flexShrink(0)
                        Text(this.curItem().videoDanmakuText ?? '')
                          .fontSize(compact ? 9.5 : 10.5)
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
                  .margin({ right: dense ? 3 : 4 })
                  .alignItems(VerticalAlign.Center)
                  .clip(true)

                  if (item.videoDurationText !== '') {
                    Text(item.videoDurationText)
                      .fontSize(dense ? 9 : 10.5)
                      .maxFontScale(dense ? 1.08 : 1.15)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .padding({ left: dense ? 3.5 : 6, right: dense ? 3.5 : 6, top: dense ? 1 : 1.5, bottom: dense ? 1 : 1.5 })
                      .borderRadius(dense ? 4 : 6)
                      .backgroundColor('#99000000')
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                .hitTestBehavior(HitTestMode.None)
              }
            }
            .width('100%')
            .aspectRatio(1.77)
            .padding(dense ? 4 : (compact ? 6 : 8))
            .hitTestBehavior(HitTestMode.Transparent)
          }
          .width('100%')

          Row({ space: 6 }) {
            Text(item.videoTitle)
              .fontSize(dense ? 11.5 : (compact ? 12.5 : (isLarge ? Tokens.fsBody : 13.5)))
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .lineHeight(dense ? 15.5 : (compact ? 17.5 : 19))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            VideoCoverMoreButton({
              item: this.toVideoCard(item),
              compact: !isLarge,
              inlineTone: true
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Bottom)
        }
        .width('100%')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onTouch((ev: TouchEvent) => {
          this.handleMediaTouch(ev, item.videoBvid);
        })
        .gesture(
          LongPressGesture({ repeat: false, duration: 420 })
            .onAction(() => {
              if (item.videoBvid === '') {
                return;
              }
              this.lastVideoLongPressAt = Date.now();
              Haptics.tap();
              VideoDetailPreview.open({
                item: this.toVideoCard(item),
                onPlay: () => {
                  this.onOpenVideo(
                    item.videoBvid, item.videoAid, item.videoTitle, item.videoCover,
                    item.authorName, item.authorMid, item.authorFace
                  );
                }
              });
            })
        )
        .onClick(() => {
          if ((Date.now() - this.lastVideoLongPressAt) < 600) {
            return;
          }
          Haptics.tap();
          HeroTransition.captureForPlayer(
            this.getUIContext(),
            this.heroPrefix + '_v',
            dense ? Tokens.rSm : Tokens.rMd,
            HeroTransition.playerMatchKey(item.videoBvid)
          );
          this.onOpenVideo(
            item.videoBvid, item.videoAid, item.videoTitle, item.videoCover,
            item.authorName, item.authorMid, item.authorFace
          );
        })
      }

      // 追番 / 追剧 PGC 影片卡片
      if (item.videoBvid === '' && this.hasPgc(item)) {
        Column({ space: dense ? 4 : 6 }) {
          Stack({ alignContent: Alignment.BottomStart }) {
            Image(this.pgcCoverUrl(item))
              .id(this.heroPrefix + '_pgc')
              .width('100%')
              .aspectRatio(1.77)
              .borderRadius(this.mediaCornerRadius(dense))
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize(isLarge ? 'video_large' : 'video_cover'))
              .backgroundColor(Tokens.surface2)

            if (this.themeDark && this.darkCoverDim) {
              Row()
                .width('100%')
                .aspectRatio(1.77)
                .borderRadius(this.mediaCornerRadius(dense))
                .backgroundColor('#38000000')
                .hitTestBehavior(HitTestMode.None)
            }

            if (!dense || this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).showOnCover) {
              Row()
                .width('100%')
                .height(dense ? 28 : 34)
                .borderRadius({
                  bottomLeft: this.mediaCornerRadius(dense),
                  bottomRight: this.mediaCornerRadius(dense)
                })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], [dense ? '#AD000000' : '#9E000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.None)
            }

            Column() {
              Row() {
                Text(this.pgcBadgeLabel(item))
                  .fontSize(dense ? 9 : 10.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: dense ? 5 : 7, right: dense ? 5 : 7, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                Blank()
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .hitTestBehavior(HitTestMode.None)

              Blank()

              Row() {
                Row({ space: isLarge ? 10 : 7 }) {
                  if (this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).showOnCover) {
                    CoverViewCountBadge({
                      text: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).text,
                      iconSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).iconSize,
                      fontSize: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).fontSize,
                      maxFontScale: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).maxFontScale,
                      gap: this.dynCoverViewCountPlan(this.curItem().videoPlayText, dense, compact, this.cardWidthVp).gap
                    })
                  }
                  if (!dense && this.hasVideoStat(this.curItem().videoDanmakuText)) {
                    Row({ space: 2.5 }) {
                      SymbolGlyph($r('sys.symbol.list_bullet_square'))
                        .fontSize(compact ? 10 : 11)
                        .maxFontScale(1.15)
                        .fontColor(['#F2FFFFFF'])
                        .flexShrink(0)
                      Text(this.curItem().videoDanmakuText ?? '')
                        .fontSize(compact ? 9.5 : 10.5)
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
                .margin({ right: dense ? 3 : 4 })
                .alignItems(VerticalAlign.Center)
                .clip(true)

                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(dense ? 8.5 : 10)
                    .fontColor(['#FFFFFF'])
                  if (!dense) {
                    Text('观看')
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                  }
                }
                .padding({ left: dense ? 5 : 7, right: dense ? 5 : 7, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#99000000')
                .flexShrink(0)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .aspectRatio(1.77)
            .padding(dense ? 4 : (compact ? 6 : 8))
            .hitTestBehavior(HitTestMode.Transparent)
          }
          .width('100%')

          Text(this.pgcDisplayTitle(item))
            .fontSize(dense ? 11.5 : (compact ? 12.5 : (isLarge ? Tokens.fsBody : 13.5)))
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .lineHeight(dense ? 15.5 : (compact ? 17.5 : 19))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .width('100%')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onTouch((ev: TouchEvent) => {
          this.handleMediaTouch(ev, '', item.pgcSeasonId ?? 0, item.pgcEpId ?? 0);
        })
        .onClick(() => {
          this.openPgcCard(item, this.heroPrefix + '_pgc', dense ? Tokens.rSm : Tokens.rMd);
        })
      }

      // 直播开播动态卡片
      if ((item.liveRoomId ?? 0) > 0) {
        Column({ space: dense ? 4 : 6 }) {
          Stack({ alignContent: Alignment.TopStart }) {
            Image((item.liveCover !== undefined && item.liveCover !== '') ? item.liveCover : item.authorFace)
              .id(this.heroPrefix + '_live')
              .width('100%')
              .aspectRatio(1.77)
              .borderRadius(this.mediaCornerRadius(dense))
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize(isLarge ? 'video_large' : 'video_cover'))
              .backgroundColor(Tokens.surface2)

            if (this.themeDark && this.darkCoverDim) {
              Row()
                .width('100%')
                .aspectRatio(1.77)
                .borderRadius(this.mediaCornerRadius(dense))
                .backgroundColor('#38000000')
                .hitTestBehavior(HitTestMode.None)
            }

            Row({ space: 5 }) {
              Text(this.curLiveOnline() ? '直播中' : '未开播')
                .fontSize(dense ? 9 : 10.5)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: dense ? 5 : 7, right: dense ? 5 : 7, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.curLiveOnline() ? Tokens.accent : '#99000000')
              if (!dense && item.liveArea !== undefined && item.liveArea !== '') {
                Text(item.liveArea)
                  .fontSize(10)
                  .fontColor('#FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#88000000')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
            }
            .padding(dense ? 5 : 8)
          }
          .width('100%')

          if (item.liveTitle !== undefined && item.liveTitle !== '') {
            Text(item.liveTitle)
              .fontSize(dense ? 11.5 : (compact ? 12.5 : (isLarge ? Tokens.fsBody : 13.5)))
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .width('100%')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          HeroTransition.captureForPlayer(
            this.getUIContext(),
            this.heroPrefix + '_live',
            dense ? Tokens.rSm : Tokens.rMd,
            HeroTransition.playerMatchKey('', item.liveRoomId ?? 0)
          );
          this.onOpenLive(
            item.liveRoomId ?? 0,
            item.liveTitle ?? '',
            item.liveCover ?? '',
            item.authorName,
            item.authorMid,
            item.authorFace
          );
        })
      }

      // 图文图片网格（按卡片宽度智能切换：极窄卡单封+张数角标 / 紧凑卡 2x2+余数 / 宽卡完整九宫格）
      if (item.images.length === 1) {
        if (dense) {
          Image(item.images[0])
            .id(this.heroPrefix + '_i0')
            .width('100%')
            .aspectRatio(1.25)
            .borderRadius(Tokens.rSm)
            .objectFit(ImageFit.Cover)
            .autoResize(true)
            .sourceSize(resolveDynamicMediaSourceSize('single_dense'))
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              if (this.isSwipeClickBlocked()) {
                return;
              }
              Haptics.tap();
              HeroTransition.openBigImage(this.getUIContext(), item.images[0], this.heroPrefix + '_i0', Tokens.rSm);
            })
        } else if (isLarge) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Image(item.images[0])
              .id(this.heroPrefix + '_i0')
              .width('100%')
              .constraintSize({ maxHeight: 240 })
              .borderRadius(this.mediaCornerRadius(false))
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize('single_large'))
              .backgroundColor(Tokens.surface2)
              .gesture(
                LongPressGesture({ repeat: false, duration: 400 })
                  .onAction(() => {
                    this.openBigImageWithGuard(item.images[0], this.heroPrefix + '_i0', this.mediaCornerRadius(false), true);
                  })
              )
              .onClick(() => {
                if (this.isSwipeClickBlocked() || (Date.now() - this.lastImageLongPressAt) < 600) {
                  return;
                }
                this.onOpenDetail(item, false);
              })

            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                .fontSize(10.5)
                .fontColor(['#FFFFFF'])
              Text('大图')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#99000000')
            .margin({ right: 8, bottom: 8 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.openBigImageWithGuard(item.images[0], this.heroPrefix + '_i0', this.mediaCornerRadius(false), false);
            })
          }
          .width('100%')
        } else {
          Image(item.images[0])
            .id(this.heroPrefix + '_i0')
            .width('100%')
            .constraintSize({ maxHeight: compact ? 156 : 204 })
            .borderRadius(this.mediaCornerRadius(false))
            .objectFit(ImageFit.Cover)
            .autoResize(true)
            .sourceSize(resolveDynamicMediaSourceSize('single_card'))
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              if (this.isSwipeClickBlocked()) {
                return;
              }
              Haptics.tap();
              HeroTransition.openBigImage(this.getUIContext(), item.images[0], this.heroPrefix + '_i0', this.mediaCornerRadius(false));
            })
        }
      } else if (item.images.length > 1) {
        if (dense) {
          Stack({ alignContent: Alignment.BottomEnd }) {
            Image(item.images[0])
              .id(this.heroPrefix + '_i0')
              .width('100%')
              .aspectRatio(1.25)
              .borderRadius(Tokens.rSm)
              .objectFit(ImageFit.Cover)
              .autoResize(true)
              .sourceSize(resolveDynamicMediaSourceSize('single_dense'))
              .backgroundColor(Tokens.surface2)
            Text(item.images.length + '图')
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(5)
              .backgroundColor('#99000000')
              .margin({ right: 5, bottom: 5 })
          }
          .width('100%')
          .onClick(() => {
            if (this.isSwipeClickBlocked()) {
              return;
            }
            Haptics.tap();
            HeroTransition.openBigImageGallery(
              this.getUIContext(),
              item.images,
              0,
              [this.heroPrefix + '_i0'],
              Tokens.rSm
            );
          })
        } else if (compact) {
          Column({ space: 4 }) {
            ForEach(this.chunkCompactImages(item.images), (rowImgs: string[], rIdx: number) => {
              Row({ space: 4 }) {
                ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                  Stack({ alignContent: Alignment.Center }) {
                    Image(imgUrl)
                      .id(this.heroPrefix + '_ic_' + (rIdx * 2 + cIdx))
                      .width('100%')
                      .aspectRatio(1)
                      .borderRadius(Tokens.rSm)
                      .objectFit(ImageFit.Cover)
                      .autoResize(true)
                      .sourceSize(resolveDynamicMediaSourceSize('compact_cell'))
                      .backgroundColor(Tokens.surface2)
                    if (item.images.length > 4 && rIdx === 1 && cIdx === 1) {
                      Stack({ alignContent: Alignment.Center }) {
                        Text('+' + (item.images.length - 4))
                          .fontSize(14)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                      }
                      .width('100%')
                      .aspectRatio(1)
                      .borderRadius(Tokens.rSm)
                      .backgroundColor('#80000000')
                    }
                  }
                  .layoutWeight(1)
                  .onClick(() => {
                    if (this.isSwipeClickBlocked()) {
                      return;
                    }
                    if (item.images.length > 4 && rIdx === 1 && cIdx === 1) {
                      this.onOpenDetail(item, false);
                    } else {
                      Haptics.tap();
                      HeroTransition.openBigImageGallery(
                        this.getUIContext(),
                        item.images,
                        rIdx * 2 + cIdx,
                        this.buildImageNodeIds(item.images.length > 4 ? 3 : item.images.length, '_ic_'),
                        Tokens.rSm
                      );
                    }
                  })
                }, (_imgUrl: string, cIdx: number) => item.id + '_cr' + rIdx + '_c' + cIdx)
                if (rowImgs.length < 2) {
                  Blank().layoutWeight(2 - rowImgs.length)
                }
              }
              .width('100%')
            }, (_row: string[], rIdx: number) => item.id + '_crow_' + rIdx)
          }
          .width('100%')
        } else if (isLarge) {
          Column({ space: 6 }) {
            ForEach(this.chunkImages(item.images), (rowImgs: string[], rIdx: number) => {
              Row({ space: 6 }) {
                ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    Image(imgUrl)
                      .id(this.heroPrefix + '_ig_' + this.gridFlatIndex(item.images.length, rIdx, cIdx))
                      .width('100%')
                      .aspectRatio(1)
                      .borderRadius(Tokens.rSm)
                      .objectFit(ImageFit.Cover)
                      .autoResize(true)
                      .sourceSize(resolveDynamicMediaSourceSize('grid_cell'))
                      .backgroundColor(Tokens.surface2)
                      .gesture(
                        LongPressGesture({ repeat: false, duration: 400 })
                          .onAction(() => {
                            this.openGalleryWithGuard(
                              item.images,
                              this.gridFlatIndex(item.images.length, rIdx, cIdx),
                              this.buildImageNodeIds(item.images.length, '_ig_'),
                              Tokens.rSm,
                              true
                            );
                          })
                      )
                      .onClick(() => {
                        if (this.isSwipeClickBlocked() || (Date.now() - this.lastImageLongPressAt) < 600) {
                          return;
                        }
                        this.onOpenDetail(item, false);
                      })

                    if (this.gridFlatIndex(item.images.length, rIdx, cIdx) === item.images.length - 1) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                          .fontSize(10)
                          .fontColor(['#FFFFFF'])
                        Text('大图')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                      }
                      .padding({ left: 7, right: 7, top: 3.5, bottom: 3.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#99000000')
                      .margin({ right: 6, bottom: 6 })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.openGalleryWithGuard(
                          item.images,
                          0,
                          this.buildImageNodeIds(item.images.length, '_ig_'),
                          Tokens.rSm,
                          false
                        );
                      })
                    }
                  }
                  .layoutWeight(1)
                }, (_imgUrl: string, cIdx: number) => item.id + '_lr' + rIdx + '_c' + cIdx)
                if (rowImgs.length < this.gridImageCols(item.images.length)) {
                  Blank().layoutWeight(this.gridImageCols(item.images.length) - rowImgs.length)
                }
              }
              .width('100%')
            }, (_row: string[], rIdx: number) => item.id + '_lrow_' + rIdx)
          }
          .width('100%')
        } else {
          Column({ space: 6 }) {
            ForEach(this.chunkImages(item.images), (rowImgs: string[], rIdx: number) => {
              Row({ space: 6 }) {
                ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                  Image(imgUrl)
                    .id(this.heroPrefix + '_ig_' + this.gridFlatIndex(item.images.length, rIdx, cIdx))
                    .layoutWeight(1)
                    .aspectRatio(1)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('grid_cell'))
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      if (this.isSwipeClickBlocked()) {
                        return;
                      }
                      Haptics.tap();
                      HeroTransition.openBigImageGallery(
                        this.getUIContext(),
                        item.images,
                        this.gridFlatIndex(item.images.length, rIdx, cIdx),
                        this.buildImageNodeIds(item.images.length, '_ig_'),
                        Tokens.rSm
                      );
                    })
                }, (_imgUrl: string, cIdx: number) => item.id + '_r' + rIdx + '_c' + cIdx)
                if (rowImgs.length < this.gridImageCols(item.images.length)) {
                  Blank().layoutWeight(this.gridImageCols(item.images.length) - rowImgs.length)
                }
              }
              .width('100%')
            }, (_row: string[], rIdx: number) => item.id + '_row_' + rIdx)
          }
          .width('100%')
        }
      }

      // 预约 / 预约抽奖活动卡片
      if (item.reserve !== undefined) {
        DynamicReserveCard({
          reserve: this.curReserveInfo(item.reserve),
          compact: compact,
          dense: dense,
          stacked: dense || this.cardWidthVp < 235,
          authorName: item.authorName,
          authorMid: item.authorMid,
          authorFace: item.authorFace,
          onOpenVideo: this.onOpenVideo,
          onOpenLive: this.onOpenLive,
          onOpenLink: (link: CommentJumpLink) => {
            this.triggerInlineLink(link);
          }
        })
      }

      // 充电专属问答快捷跳转卡片
      if (item.upowerQa !== undefined) {
        DynamicUpowerQaCard({
          qa: item.upowerQa,
          compact: compact,
          dense: dense,
          authorName: item.authorName,
          onOpen: (qa: DynamicQaJumpInfo) => {
            this.triggerQaJump(qa);
          }
        })
      }

      // 转发原动态（支持点击引用发布者进主页、点击引用卡片直达原动态详情）
      if (item.origAuthorName !== '' || item.origVideoTitle !== '' || item.origText !== '' ||
        item.origReserve !== undefined || item.origItem !== undefined) {
        Column({ space: dense ? 4 : 6 }) {
          if (item.origAuthorName !== '' || this.canOpenOrigDetail(item)) {
            Row({ space: 4 }) {
              if (item.origAuthorName !== '') {
                Text('@' + this.origAuthorDisplayName(item))
                  .fontSize(dense ? 10 : (compact ? 11 : Tokens.fsCaption))
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: dense ? '100%' : '74%' })
                  .padding({ top: 1, bottom: 1, right: dense ? 2 : 6 })
                  .clickEffect(this.canOpenOrigAuthor(item) ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
                  .onClick(() => {
                    this.openOrigAuthorOrDetail(item);
                  })
              }
              Blank()
              if (!dense && this.canOpenOrigDetail(item)) {
                Row({ space: 1 }) {
                  if (!compact) {
                    Text('原动态')
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                  }
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(10)
                    .fontColor([Tokens.dim2])
                }
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          if (item.origText !== '') {
            RichEmoteText({
              content: item.origText,
              fontSizeVal: dense ? 10.5 : (compact ? 11.5 : Tokens.fsFoot),
              fontColorVal: Tokens.dim,
              lineHeightVal: dense ? 15 : (compact ? 16.5 : 18.5),
              maxLinesVal: dense ? 2 : 3,
              enableLinks: true,
              jumpLinks: item.origItem !== undefined ? (item.origItem.jumpLinks ?? EMPTY_JUMP_LINKS) : EMPTY_JUMP_LINKS,
              onLinkClick: (link: CommentJumpLink) => {
                this.triggerInlineLink(link);
              }
            })
          }
          if (item.origVideoBvid !== '' && item.origVideoCover !== '') {
            if (compact) {
              Column({ space: 4 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image(item.origVideoCover)
                    .id(this.heroPrefix + '_ov')
                    .width('100%')
                    .aspectRatio(1.77)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('video_cover'))
                    .backgroundColor(Tokens.surface3)
                  if (this.isOrigChargeDyn(item)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ x: 4, y: 4 })
                  }
                }
                .width('100%')
                Text(item.origVideoTitle)
                  .fontSize(dense ? 10.5 : 11.5)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .width('100%')
              .onTouch((ev: TouchEvent) => {
                this.handleMediaTouch(ev, item.origVideoBvid);
              })
              .onClick(() => {
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  this.heroPrefix + '_ov',
                  Tokens.rSm,
                  HeroTransition.playerMatchKey(item.origVideoBvid)
                );
                this.onOpenVideo(
                  item.origVideoBvid,
                  item.origItem !== undefined ? item.origItem.videoAid : 0,
                  item.origVideoTitle,
                  item.origVideoCover,
                  item.origAuthorName,
                  item.origItem !== undefined ? item.origItem.authorMid : 0,
                  item.origItem !== undefined ? item.origItem.authorFace : ''
                );
              })
            } else {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image(item.origVideoCover)
                    .id(this.heroPrefix + '_ov')
                    .width(isLarge ? 104 : 88)
                    .height(isLarge ? 62 : 52)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('list_thumb'))
                  if (this.isOrigChargeDyn(item)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ x: 3, y: 3 })
                  }
                }
                .flexShrink(0)
                Text(item.origVideoTitle)
                  .fontSize(isLarge ? Tokens.fsFoot : 12.5)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .onTouch((ev: TouchEvent) => {
                this.handleMediaTouch(ev, item.origVideoBvid);
              })
              .onClick(() => {
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  this.heroPrefix + '_ov',
                  Tokens.rSm,
                  HeroTransition.playerMatchKey(item.origVideoBvid)
                );
                this.onOpenVideo(
                  item.origVideoBvid,
                  item.origItem !== undefined ? item.origItem.videoAid : 0,
                  item.origVideoTitle,
                  item.origVideoCover,
                  item.origAuthorName,
                  item.origItem !== undefined ? item.origItem.authorMid : 0,
                  item.origItem !== undefined ? item.origItem.authorFace : ''
                );
              })
            }
          } else if (this.hasOrigPgc(item) && item.origItem !== undefined) {
            if (compact) {
              Column({ space: 4 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image(this.pgcCoverUrl(item.origItem))
                    .id(this.heroPrefix + '_opgc')
                    .width('100%')
                    .aspectRatio(1.77)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('video_cover'))
                    .backgroundColor(Tokens.surface3)
                  Text(this.pgcBadgeLabel(item.origItem))
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .margin(5)
                }
                .width('100%')
                Text(this.pgcDisplayTitle(item.origItem))
                  .fontSize(dense ? 10.5 : 11.5)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .width('100%')
              .onClick(() => {
                if (item.origItem !== undefined) {
                  this.openPgcCard(item.origItem, this.heroPrefix + '_opgc', Tokens.rSm);
                }
              })
            } else {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image(this.pgcCoverUrl(item.origItem))
                    .id(this.heroPrefix + '_opgc')
                    .width(isLarge ? 104 : 88)
                    .height(isLarge ? 62 : 52)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('list_thumb'))
                    .backgroundColor(Tokens.surface3)
                  Text(this.pgcBadgeLabel(item.origItem))
                    .fontSize(8.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .margin(3)
                }
                .flexShrink(0)
                Text(this.pgcDisplayTitle(item.origItem))
                  .fontSize(isLarge ? Tokens.fsFoot : 12.5)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .onClick(() => {
                if (item.origItem !== undefined) {
                  this.openPgcCard(item.origItem, this.heroPrefix + '_opgc', Tokens.rSm);
                }
              })
            }
          } else if (this.hasOrigLive(item) && item.origItem !== undefined) {
            if (compact) {
              Column({ space: 4 }) {
                Stack({ alignContent: Alignment.TopStart }) {
                  Image((item.origItem.liveCover !== undefined && item.origItem.liveCover !== '')
                    ? item.origItem.liveCover
                    : item.origItem.authorFace)
                    .id(this.heroPrefix + '_ol')
                    .width('100%')
                    .aspectRatio(1.77)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .sourceSize(resolveDynamicMediaSourceSize('video_cover'))
                    .backgroundColor(Tokens.surface3)
                  Text(this.curOrigLiveOnline() ? '直播中' : '未开播')
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.curOrigLiveOnline() ? Tokens.accent : '#99000000')
                    .margin(5)
                }
                .width('100%')
                Text((item.origItem.liveTitle !== undefined && item.origItem.liveTitle !== '')
                  ? item.origItem.liveTitle
                  : (item.origAuthorName + ' 的直播间'))
                  .fontSize(dense ? 10.5 : 11.5)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .width('100%')
              .onClick(() => {
                if (this.isSwipeClickBlocked() || item.origItem === undefined) {
                  return;
                }
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  this.heroPrefix + '_ol',
                  Tokens.rSm,
                  HeroTransition.playerMatchKey('', item.origItem.liveRoomId ?? 0)
                );
                this.onOpenLive(
                  item.origItem.liveRoomId ?? 0,
                  item.origItem.liveTitle ?? '',
                  item.origItem.liveCover ?? '',
                  item.origItem.authorName !== '' ? item.origItem.authorName : item.origAuthorName,
                  item.origItem.authorMid,
                  item.origItem.authorFace
                );
              })
            } else {
              Row({ space: 10 }) {
                Image((item.origItem.liveCover !== undefined && item.origItem.liveCover !== '')
                  ? item.origItem.liveCover
                  : item.origItem.authorFace)
                  .id(this.heroPrefix + '_ol')
                  .width(isLarge ? 104 : 88)
                  .height(isLarge ? 62 : 52)
                  .borderRadius(Tokens.rSm)
                  .objectFit(ImageFit.Cover)
                  .autoResize(true)
                  .sourceSize(resolveDynamicMediaSourceSize('list_thumb'))
                  .backgroundColor(Tokens.surface3)
                Column({ space: 4 }) {
                  Text(this.curOrigLiveOnline() ? '直播中' : '未开播')
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.curOrigLiveOnline() ? Tokens.accent : '#99000000')
                  Text((item.origItem.liveTitle !== undefined && item.origItem.liveTitle !== '')
                    ? item.origItem.liveTitle
                    : (item.origAuthorName + ' 的直播间'))
                    .fontSize(isLarge ? Tokens.fsFoot : 12.5)
                    .fontColor(Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .onClick(() => {
                if (this.isSwipeClickBlocked() || item.origItem === undefined) {
                  return;
                }
                Haptics.tap();
                HeroTransition.captureForPlayer(
                  this.getUIContext(),
                  this.heroPrefix + '_ol',
                  Tokens.rSm,
                  HeroTransition.playerMatchKey('', item.origItem.liveRoomId ?? 0)
                );
                this.onOpenLive(
                  item.origItem.liveRoomId ?? 0,
                  item.origItem.liveTitle ?? '',
                  item.origItem.liveCover ?? '',
                  item.origItem.authorName !== '' ? item.origItem.authorName : item.origAuthorName,
                  item.origItem.authorMid,
                  item.origItem.authorFace
                );
              })
            }
          } else if (this.origImagesOf(item).length === 1) {
            if (dense) {
              Image(this.origImagesOf(item)[0])
                .id(this.heroPrefix + '_oi0')
                .width('100%')
                .aspectRatio(1.25)
                .borderRadius(Tokens.rSm)
                .objectFit(ImageFit.Cover)
                .autoResize(true)
                .sourceSize(resolveDynamicMediaSourceSize('single_dense'))
                .backgroundColor(Tokens.surface3)
                .onClick(() => {
                  if (this.isSwipeClickBlocked()) {
                    return;
                  }
                  const oImgs: string[] = this.origImagesOf(item);
                  if (oImgs.length > 0) {
                    Haptics.tap();
                    HeroTransition.openBigImage(this.getUIContext(), oImgs[0], this.heroPrefix + '_oi0', Tokens.rSm);
                  }
                })
            } else if (isLarge) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Image(this.origImagesOf(item)[0])
                  .id(this.heroPrefix + '_oi0')
                  .width('100%')
                  .constraintSize({ maxHeight: 210 })
                  .borderRadius(Tokens.rSm)
                  .objectFit(ImageFit.Cover)
                  .autoResize(true)
                  .sourceSize(resolveDynamicMediaSourceSize('single_large'))
                  .backgroundColor(Tokens.surface3)
                  .gesture(
                    LongPressGesture({ repeat: false, duration: 400 })
                      .onAction(() => {
                        const oImgs: string[] = this.origImagesOf(item);
                        if (oImgs.length > 0) {
                          this.openBigImageWithGuard(oImgs[0], this.heroPrefix + '_oi0', Tokens.rSm, true);
                        }
                      })
                  )
                  .onClick(() => {
                    if (this.isSwipeClickBlocked() || (Date.now() - this.lastImageLongPressAt) < 600) {
                      return;
                    }
                    this.openOrigDetailOrSelf(item);
                  })

                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                    .fontSize(10)
                    .fontColor(['#FFFFFF'])
                  Text('大图')
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                }
                .padding({ left: 7, right: 7, top: 3.5, bottom: 3.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#99000000')
                .margin({ right: 6, bottom: 6 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const oImgs: string[] = this.origImagesOf(item);
                  if (oImgs.length > 0) {
                    this.openBigImageWithGuard(oImgs[0], this.heroPrefix + '_oi0', Tokens.rSm, false);
                  }
                })
              }
              .width('100%')
            } else {
              Image(this.origImagesOf(item)[0])
                .id(this.heroPrefix + '_oi0')
                .width('100%')
                .constraintSize({ maxHeight: compact ? 132 : 176 })
                .borderRadius(Tokens.rSm)
                .objectFit(ImageFit.Cover)
                .autoResize(true)
                .sourceSize(resolveDynamicMediaSourceSize('single_card'))
                .backgroundColor(Tokens.surface3)
                .onClick(() => {
                  if (this.isSwipeClickBlocked()) {
                    return;
                  }
                  const oImgs: string[] = this.origImagesOf(item);
                  if (oImgs.length > 0) {
                    Haptics.tap();
                    HeroTransition.openBigImage(this.getUIContext(), oImgs[0], this.heroPrefix + '_oi0', Tokens.rSm);
                  }
                })
            }
          } else if (this.origImagesOf(item).length > 1) {
            if (dense) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                Image(this.origImagesOf(item)[0])
                  .id(this.heroPrefix + '_oi0')
                  .width('100%')
                  .aspectRatio(1.25)
                  .borderRadius(Tokens.rSm)
                  .objectFit(ImageFit.Cover)
                  .autoResize(true)
                  .sourceSize(resolveDynamicMediaSourceSize('single_dense'))
                  .backgroundColor(Tokens.surface3)
                Text(this.origImagesOf(item).length + '图')
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                  .borderRadius(5)
                  .backgroundColor('#99000000')
                  .margin({ right: 5, bottom: 5 })
              }
              .width('100%')
              .onClick(() => {
                if (this.isSwipeClickBlocked()) {
                  return;
                }
                const oImgs: string[] = this.origImagesOf(item);
                if (oImgs.length > 0) {
                  Haptics.tap();
                  HeroTransition.openBigImageGallery(
                    this.getUIContext(),
                    oImgs,
                    0,
                    [this.heroPrefix + '_oi0'],
                    Tokens.rSm
                  );
                }
              })
            } else if (compact) {
              Column({ space: 4 }) {
                ForEach(this.chunkCompactImages(this.origImagesOf(item)), (rowImgs: string[], rIdx: number) => {
                  Row({ space: 4 }) {
                    ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                      Stack({ alignContent: Alignment.Center }) {
                        Image(imgUrl)
                          .id(this.heroPrefix + '_oic_' + (rIdx * 2 + cIdx))
                          .width('100%')
                          .aspectRatio(1)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .autoResize(true)
                          .sourceSize(resolveDynamicMediaSourceSize('compact_cell'))
                          .backgroundColor(Tokens.surface3)
                        if (this.origImagesOf(item).length > 4 && rIdx === 1 && cIdx === 1) {
                          Stack({ alignContent: Alignment.Center }) {
                            Text('+' + (this.origImagesOf(item).length - 4))
                              .fontSize(13)
                              .fontWeight(FontWeight.Bold)
                              .fontColor('#FFFFFF')
                          }
                          .width('100%')
                          .aspectRatio(1)
                          .borderRadius(Tokens.rSm)
                          .backgroundColor('#80000000')
                        }
                      }
                      .layoutWeight(1)
                      .onClick(() => {
                        if (this.isSwipeClickBlocked()) {
                          return;
                        }
                        const oImgs: string[] = this.origImagesOf(item);
                        if (oImgs.length > 4 && rIdx === 1 && cIdx === 1) {
                          this.openOrigDetailOrSelf(item);
                        } else if (oImgs.length > 0) {
                          Haptics.tap();
                          HeroTransition.openBigImageGallery(
                            this.getUIContext(),
                            oImgs,
                            rIdx * 2 + cIdx,
                            this.buildImageNodeIds(oImgs.length > 4 ? 3 : oImgs.length, '_oic_'),
                            Tokens.rSm
                          );
                        }
                      })
                    }, (imgUrl: string, cIdx: number) => item.id + '_ocr' + rIdx + '_c' + cIdx + '_' + imgUrl)
                    if (rowImgs.length < 2) {
                      Blank().layoutWeight(2 - rowImgs.length)
                    }
                  }
                  .width('100%')
                }, (_row: string[], rIdx: number) => item.id + '_ocrow_' + rIdx + '_' + this.origImagesOf(item).length)
              }
              .width('100%')
            } else if (isLarge) {
              Column({ space: 5 }) {
                ForEach(this.chunkImages(this.origImagesOf(item)), (rowImgs: string[], rIdx: number) => {
                  Row({ space: 5 }) {
                    ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                      Stack({ alignContent: Alignment.BottomEnd }) {
                        Image(imgUrl)
                          .id(this.heroPrefix + '_oig_' + this.gridFlatIndex(this.origImagesOf(item).length, rIdx, cIdx))
                          .width('100%')
                          .aspectRatio(1)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .autoResize(true)
                          .sourceSize(resolveDynamicMediaSourceSize('grid_cell'))
                          .backgroundColor(Tokens.surface3)
                          .gesture(
                            LongPressGesture({ repeat: false, duration: 400 })
                              .onAction(() => {
                                const oImgs: string[] = this.origImagesOf(item);
                                if (oImgs.length > 0) {
                                  this.openGalleryWithGuard(
                                    oImgs,
                                    this.gridFlatIndex(oImgs.length, rIdx, cIdx),
                                    this.buildImageNodeIds(oImgs.length, '_oig_'),
                                    Tokens.rSm,
                                    true
                                  );
                                }
                              })
                          )
                          .onClick(() => {
                            if (this.isSwipeClickBlocked() || (Date.now() - this.lastImageLongPressAt) < 600) {
                              return;
                            }
                            this.openOrigDetailOrSelf(item);
                          })

                        if (this.gridFlatIndex(this.origImagesOf(item).length, rIdx, cIdx) === this.origImagesOf(item).length - 1) {
                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                              .fontSize(9.5)
                              .fontColor(['#FFFFFF'])
                            Text('大图')
                              .fontSize(9)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#FFFFFF')
                          }
                          .padding({ left: 6, right: 6, top: 3, bottom: 3 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor('#99000000')
                          .margin({ right: 5, bottom: 5 })
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            const oImgs: string[] = this.origImagesOf(item);
                            if (oImgs.length > 0) {
                              this.openGalleryWithGuard(
                                oImgs,
                                0,
                                this.buildImageNodeIds(oImgs.length, '_oig_'),
                                Tokens.rSm,
                                false
                              );
                            }
                          })
                        }
                      }
                      .layoutWeight(1)
                    }, (imgUrl: string, cIdx: number) => item.id + '_olr' + rIdx + '_c' + cIdx + '_' + imgUrl)
                    if (rowImgs.length < this.gridImageCols(this.origImagesOf(item).length)) {
                      Blank().layoutWeight(this.gridImageCols(this.origImagesOf(item).length) - rowImgs.length)
                    }
                  }
                  .width('100%')
                }, (_row: string[], rIdx: number) => item.id + '_olrow_' + rIdx + '_' + this.origImagesOf(item).length)
              }
              .width('100%')
            } else {
              Column({ space: 5 }) {
                ForEach(this.chunkImages(this.origImagesOf(item)), (rowImgs: string[], rIdx: number) => {
                  Row({ space: 5 }) {
                    ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                      Image(imgUrl)
                        .id(this.heroPrefix + '_oig_' + this.gridFlatIndex(this.origImagesOf(item).length, rIdx, cIdx))
                        .layoutWeight(1)
                        .aspectRatio(1)
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                        .autoResize(true)
                        .sourceSize(resolveDynamicMediaSourceSize('grid_cell'))
                        .backgroundColor(Tokens.surface3)
                        .onClick(() => {
                          if (this.isSwipeClickBlocked()) {
                            return;
                          }
                          const oImgs: string[] = this.origImagesOf(item);
                          if (oImgs.length > 0) {
                            Haptics.tap();
                            HeroTransition.openBigImageGallery(
                              this.getUIContext(),
                              oImgs,
                              this.gridFlatIndex(oImgs.length, rIdx, cIdx),
                              this.buildImageNodeIds(oImgs.length, '_oig_'),
                              Tokens.rSm
                            );
                          }
                        })
                    }, (imgUrl: string, cIdx: number) => item.id + '_or' + rIdx + '_c' + cIdx + '_' + imgUrl)
                    if (rowImgs.length < this.gridImageCols(this.origImagesOf(item).length)) {
                      Blank().layoutWeight(this.gridImageCols(this.origImagesOf(item).length) - rowImgs.length)
                    }
                  }
                  .width('100%')
                }, (_row: string[], rIdx: number) => item.id + '_orow_' + rIdx + '_' + this.origImagesOf(item).length)
              }
              .width('100%')
            }
          }
          if (item.origReserve !== undefined) {
            DynamicReserveCard({
              reserve: this.curOrigReserveInfo(item.origReserve),
              compact: compact,
              dense: dense,
              stacked: dense || this.cardWidthVp < 255,
              inRepost: true,
              authorName: item.origAuthorName !== '' ? item.origAuthorName : item.authorName,
              authorMid: item.origReserve.upMid > 0
                ? item.origReserve.upMid
                : (item.origItem !== undefined ? item.origItem.authorMid : 0),
              authorFace: item.origItem !== undefined ? item.origItem.authorFace : '',
              onOpenVideo: this.onOpenVideo,
              onOpenLive: this.onOpenLive,
              onOpenLink: (link: CommentJumpLink) => {
                this.triggerInlineLink(link);
              }
            })
          }
          if (item.origItem !== undefined && item.origItem.upowerQa !== undefined) {
            DynamicUpowerQaCard({
              qa: item.origItem.upowerQa,
              compact: compact,
              dense: dense,
              inRepost: true,
              authorName: item.origAuthorName !== '' ? item.origAuthorName : item.authorName,
              onOpen: (qa: DynamicQaJumpInfo) => {
                this.triggerQaJump(qa);
              }
            })
          }
        }
        .width('100%')
        .padding(dense ? 6 : (compact ? 8 : 10))
        .borderRadius(this.cardBoxLayout().repostRadius)
        .backgroundColor(Tokens.surface2)
        .alignItems(HorizontalAlign.Start)
        .clickEffect(this.canOpenOrigDetail(item) ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
        .onClick(() => {
          this.openOrigDetailOrSelf(item);
        })
      }

      // 底部互动栏
      this.actionBar(false)
    }
    .width('100%')
    .padding(dense ? 7 : (compact ? 10 : (isLarge ? 14 : 12)))
  }

  build() {
    Column() {
      if (this.layoutMode === 'list') {
        this.listCardContent(this.curItem())
      } else if (this.layoutMode === 'large') {
        this.verticalCardContent(
          this.curItem(),
          false,
          false,
          true
        )
      } else if (this.layoutMode === 'grid3') {
        this.verticalCardContent(
          this.curItem(),
          this.isDenseCard(),
          this.isCompactCard(),
          false
        )
      } else {
        this.verticalCardContent(
          this.curItem(),
          this.isDenseCard(),
          this.isCompactCard(),
          false
        )
      }
    }
    .width('100%')
    .borderRadius(this.cardBoxLayout().cardRadius)
    .backgroundColor(this.cardShellBg())
    .border(this.cardShellBorder())
    .shadow(this.cardBoxLayout().showShadow ? Mat.feedCardShadow(this.hdsOn) : undefined)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.cardBoxLayout().continuous ? 0.99 : (this.layoutMode === 'large' ? 0.985 : 0.975) })
    .onClick(() => {
      if ((Date.now() - this.lastInlineLinkTapAt) < 280 || (Date.now() - this.lastImageLongPressAt) < 600) {
        return;
      }
      this.onOpenDetail(this.curItem(), false);
    })
  }
}
