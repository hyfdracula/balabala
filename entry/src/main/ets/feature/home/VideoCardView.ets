import {
  resolveFeedColumns,
  resolveHomeLargeMaxWidth,
  resolveListColumns
} from '../../common/Adaptive';
import { AiCardBadge, AiContentLabel } from '../../common/AiContentLabel';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { ENTER_ANIM_GLOW, Motion, MOTION_CLASSIC, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliFeedApi } from '../../core/api/BiliFeedApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoDetailPreview } from './VideoDetailPreviewHost';

/** 视频信息流卡片负反馈原因 */
export type VideoNotInterestedReason = 'content' | 'watched' | 'zone' | 'up';

/** 统一执行「不感兴趣」负反馈持久化、缓存剔除与云端静默上报，返回轻提示文案 */
export function applyVideoNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): string {
  PrefsStore.addDislikedVideo(item);
  const key: string = PrefsStore.videoFeedbackKey(item);
  if (reason === 'up' && item.ownerMid > 0) {
    PrefsStore.addLocalBlockedUp(item.ownerMid, item.ownerName);
    HomeRcmdCache.removeByOwnerMid(item.ownerMid);
    void BiliFeedApi.submitFeedDislike(item, 4);
    return item.isLive
      ? ('已屏蔽主播「' + item.ownerName + '」，不再推荐其直播')
      : ('已屏蔽 UP 主「' + item.ownerName + '」，不再推荐其内容');
  }
  if (reason === 'zone' && !item.isLive && item.tname.trim() !== '') {
    const zone: string = item.tname.trim();
    PrefsStore.addBlockedZone(zone);
    HomeRcmdCache.removeByZone(zone);
    HomeRcmdCache.removeByVideoKey(key);
    void BiliFeedApi.submitFeedDislike(item, 3);
    return '已减少「' + zone + '」类推荐（可在首页筛选管理）';
  }
  HomeRcmdCache.removeByVideoKey(key);
  if (reason === 'watched') {
    void BiliFeedApi.submitFeedDislike(item, 13);
    return '已隐藏，将减少重复推荐';
  }
  void BiliFeedApi.submitFeedDislike(item, 1);
  return item.isLive ? '已隐藏该直播，将减少此类推荐' : '已标记不感兴趣，将减少此类推荐';
}

/** 负反馈操作后同步过滤当前页面内存列表（精准移除当前项，按需联动移除同分区或同 UP 主内容） */
export function filterListAfterNotInterested(
  list: VideoCardItem[],
  target: VideoCardItem,
  reason: VideoNotInterestedReason
): VideoCardItem[] {
  const targetKey: string = PrefsStore.videoFeedbackKey(target);
  const targetZone: string = target.tname.trim().toLowerCase();
  return list.filter((v: VideoCardItem) => {
    if (v.id === target.id) {
      return false;
    }
    if (targetKey !== '' && PrefsStore.videoFeedbackKey(v) === targetKey) {
      return false;
    }
    if (reason === 'up' && target.ownerMid > 0 && v.ownerMid === target.ownerMid) {
      return false;
    }
    if (reason === 'zone' && !v.isLive && targetZone !== '' && v.tname.trim().toLowerCase().indexOf(targetZone) >= 0) {
      return false;
    }
    return true;
  });
}

/** 统一判断视频卡片是否为原生竖屏视频（供全站视频卡片竖屏/Story角标提示与直进Story共用） */
export function isPortraitVideoCard(item: VideoCardItem): boolean {
  if (item.isLive) {
    return false;
  }
  if (item.width !== undefined && item.height !== undefined && item.width > 0 && item.height > item.width * 1.05) {
    return true;
  }
  return item.badgeText === '竖屏';
}

const COVER_MEMORY_READY: Set<string> = new Set<string>();
const MAX_COVER_MEMORY_READY: number = 420;

function markCoverDecodedReady(src: string): void {
  if (src === '') {
    return;
  }
  if (COVER_MEMORY_READY.size >= MAX_COVER_MEMORY_READY && !COVER_MEMORY_READY.has(src)) {
    const first: IteratorResult<string> = COVER_MEMORY_READY.values().next();
    if (!first.done && first.value !== undefined) {
      COVER_MEMORY_READY.delete(first.value);
    }
  }
  COVER_MEMORY_READY.add(src);
}

/** 主页一镜到底布局切换使用的确定性卡片几何矩形 */
export interface CardRect {
  x: number;
  y: number;
  w: number;
  h: number;
  coverH: number;
  infoH: number;
  cols: number;
  gapY: number;
}

/**
 * 主页四态布局（长条 / 双列卡 / 三列卡 / 大封面）统一几何计算器：
 * 确保所有卡片在任意布局间切换时拥有精确可插值的目标坐标与尺寸，
 * 配合单树常驻组件实现零重建、零闪烁、全卡片 120Hz 一镜到底平滑飞行。
 */
export class HomeLayoutCalc {
  static colsFor(layout: string, winWidthVp: number): number {
    if (layout === 'large') {
      return 1;
    }
    if (layout === 'list') {
      return resolveListColumns(winWidthVp);
    }
    const pref: number = layout === 'grid3' ? 3 : 2;
    return resolveFeedColumns(winWidthVp, pref);
  }

  static rectOf(
    index: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0
  ): CardRect {
    const safeIdx: number = index < 0 ? 0 : index;
    const width: number = feedWidthVp > 160 ? feedWidthVp : 340;
    const fsMul: number = Number.isFinite(fontScale) && fontScale > 1.0 ? Math.min(1.75, fontScale) : 1.0;

    if (layout === 'list') {
      const cols: number = resolveListColumns(winWidthVp);
      const gapX: number = 10;
      const gapY: number = 10;
      const infoH: number = Math.round(92 * (1 + (fsMul - 1) * 0.82));
      const cardH: number = infoH + 20;
      const cardW: number = cols > 1 ? (width - gapX * (cols - 1)) / cols : width;
      const col: number = safeIdx % cols;
      const row: number = Math.floor(safeIdx / cols);
      return {
        x: col * (cardW + gapX),
        y: row * (cardH + gapY),
        w: cardW,
        h: cardH,
        coverH: 92,
        infoH: infoH,
        cols: cols,
        gapY: gapY
      };
    }

    if (layout === 'large') {
      const cap: number = resolveHomeLargeMaxWidth(winWidthVp);
      const cardW: number = cap > 0 ? Math.min(width, cap) : width;
      const x: number = Math.max(0, Math.round((width - cardW) / 2));
      const coverH: number = Math.round(cardW / 1.77);
      const infoH: number = Math.round(84 * (1 + (fsMul - 1) * 0.85));
      const cardH: number = coverH + infoH;
      const gapY: number = 12;
      return {
        x: x,
        y: safeIdx * (cardH + gapY),
        w: cardW,
        h: cardH,
        coverH: coverH,
        infoH: infoH,
        cols: 1,
        gapY: gapY
      };
    }

    const isGrid3: boolean = layout === 'grid3';
    const cols: number = HomeLayoutCalc.colsFor(layout, winWidthVp);
    const gapX: number = isGrid3 ? 7 : 10;
    const gapY: number = isGrid3 ? 8 : 11;
    const cardW: number = (width - gapX * (cols - 1)) / cols;
    const coverH: number = Math.round(cardW / (isGrid3 ? 1.55 : 1.72));
    const baseInfoH: number = isGrid3 ? 62 : 78;
    const infoH: number = Math.round(baseInfoH * (1 + (fsMul - 1) * 0.94));
    const cardH: number = coverH + infoH;
    const col: number = safeIdx % cols;
    const row: number = Math.floor(safeIdx / cols);
    return {
      x: col * (cardW + gapX),
      y: row * (cardH + gapY),
      w: cardW,
      h: cardH,
      coverH: coverH,
      infoH: infoH,
      cols: cols,
      gapY: gapY
    };
  }

  static totalHeight(
    count: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0
  ): number {
    if (count <= 0) {
      return 0;
    }
    const last: CardRect = HomeLayoutCalc.rectOf(count - 1, layout, feedWidthVp, winWidthVp, fontScale);
    return last.y + last.h;
  }

  /** 根据当前滚动位置反推可视区首张锚点卡片下标，保证切列时视线不丢失 */
  static anchorIndexAt(
    scrollY: number,
    count: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0
  ): number {
    if (count <= 1 || scrollY <= 24) {
      return 0;
    }
    const probe: CardRect = HomeLayoutCalc.rectOf(0, layout, feedWidthVp, winWidthVp, fontScale);
    const rowStep: number = probe.h + probe.gapY;
    if (rowStep <= 0) {
      return 0;
    }
    const row: number = Math.max(0, Math.floor((scrollY + 20) / rowStep));
    const idx: number = row * probe.cols;
    return idx >= count ? count - 1 : idx;
  }
}

/**
 * 全站统一的视频封面右上角三点操作钮（供动态视频卡、动态详情、我的稍后再看预览等直接挂载）：
 * - 半透深色圆钮 + 白色竖三点图标，视觉统一且零遮挡封面主体；
 * - 点击弹出统一液态玻璃菜单：加入稍后再看 / 竖屏沉浸连刷 / 复制视频链接 / UP 主空间 / 白名单 / 屏蔽 UP 主。
 */
@Component
export struct VideoCoverMoreButton {
  @Prop item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop hideWatchLater: boolean = false;
  @Prop compact: boolean = false;
  @Prop inlineTone: boolean = false;
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;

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
      PrefsStore.addLocalBlockedUp(this.item.ownerMid, this.item.ownerName);
      Toast.ok('已加入本地无限黑名单：「' + this.item.ownerName + '」');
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

  @Builder
  menuRow(sym: Resource, label: string, ink: string, action: () => void, showChevron: boolean = false) {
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

  @Builder
  popupContent() {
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

        this.menuRow(
          $r('sys.symbol.hand_thumbsdown'),
          this.item.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
          Tokens.fg,
          () => {
            this.triggerNotInterested('content');
          }
        )
        if (!this.item.isLive) {
          this.menuRow($r('sys.symbol.checkmark_circle_fill'), '看过了 / 重复推荐', Tokens.fg, () => {
            this.triggerNotInterested('watched');
          })
          if (this.item.tname.trim() !== '') {
            this.menuRow(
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
          this.menuRow(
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
          this.menuRow($r('sys.symbol.clock'), '加入稍后再看', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerWatchLater();
          })
        }
        if (!this.item.isLive && this.item.bvid !== '') {
          this.menuRow($r('sys.symbol.play_circle_fill'), '竖屏沉浸连刷', Tokens.fg, () => {
            this.menuOpen = false;
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            this.stack.pushPathByName('story', sp);
          })
          this.menuRow($r('sys.symbol.link'), '复制视频链接', Tokens.fg, () => {
            this.menuOpen = false;
            if (Format.copyText('https://www.bilibili.com/video/' + this.item.bvid)) {
              Haptics.success();
              Toast.ok('已复制视频链接');
            }
          })
        }
        if (this.item.ownerMid > 0) {
          this.menuRow($r('sys.symbol.person'), '进入 UP 主空间', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerOpenUp();
          })
          this.menuRow(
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
          this.menuRow($r('sys.symbol.hand_thumbsdown'), '不感兴趣', Tokens.fg, () => {
            this.dislikeMenuOpen = true;
          }, true)
        }
        if (this.item.ownerMid > 0) {
          this.menuRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
            this.menuOpen = false;
            this.triggerBlockUp();
          })
        }
      }
    }
    .width(196)
    .padding(6)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
        .fontSize(this.compact ? 12 : 14)
        .fontColor([this.inlineTone ? Tokens.dim2 : '#F2FFFFFF'])
    }
    .width(this.inlineTone ? (this.compact ? 22 : 24) : (this.compact ? 24 : 28))
    .height(this.inlineTone ? (this.compact ? 20 : 22) : (this.compact ? 24 : 28))
    .borderRadius(this.inlineTone ? Tokens.rSm : (this.compact ? 12 : 14))
    .backgroundColor(this.inlineTone ? Color.Transparent : '#73000000')
    .flexShrink(0)
    .accessibilityText('更多操作')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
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
          this.popupContent();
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
        Motion.popupMenuTransition(this.motionMode, true)
      )
    )
  }
}

/**
 * 主页专用单树一镜到底变形视频卡：
 * - 外壳、封面、头像、标题与作者行全程保持同一棵 ArkUI 组件树，绝不在切列时卸载重建；
 * - 通过 @Consume 实时响应主页布局模式（list / grid2 / grid3 / large），
 *   每张卡片以统一物理弹簧（灵动档带空间错峰波浪、经典档同步丝滑）优雅飞行并形变至目标位置。
 */
@Component
export struct MorphVideoCard {
  @Prop @Watch('onItemChange') item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop hideWatchLater: boolean = false;
  lookupIndex: (id: string) => number = () => 0;
  lookupDistanceVp: (id: string, fallback: number) => number = (_id: string, fb: number) => fb;
  lookupAppendOrder: (id: string) => number = () => -1;
  onReportArea: (id: string, index: number, area: Area) => void = () => {};
  onOpen: (item: VideoCardItem, geoId: string) => void = () => {};
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @Consume('homeLayoutMode') layoutMode: string;
  @Consume('homeFeedWidth') feedWidthVp: number;
  @Consume('homeWinWidth') feedWinWidthVp: number;
  @Consume('homeMorphActive') morphActive: boolean;
  @Consume('homeMorphArmed') morphArmed: boolean;
  @Consume('homeMorphAnchor') morphAnchorIdx: number;
  @Consume('homeListEntered') listEntered: boolean;
  @Consume('homeBloomSession') bloomSession: number;
  @Consume('homeBloomActive') bloomActive: boolean;
  @Consume('homeIndexMapRev') indexMapRev: number;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('aiNoticeRev') aiNoticeRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;
  @State private failedLocalCoverUrl: string = '';
  @State private failedLocalFaceUrl: string = '';
  @State private latchedCoverSrc: string = '';
  @State private latchedFaceSrc: string = '';
  @State private coverVisible: boolean = true;
  @State private appendRevealed: boolean = true;
  @State private appendOrder: number = -1;
  private boundCoverRemote: string = '';
  private boundFaceRemote: string = '';
  private coverRevealTimer: number = -1;
  private coverFallbackTimer: number = -1;
  private appendRevealTimer: number = -1;
  private appendClearTimer: number = -1;
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchWarmed: boolean = false;
  private lastLongPressAt: number = 0;
  private readonly heroCoverId: string = HeroTransition.allocId('mvc');

  aboutToAppear(): void {
    this.syncLatchedMedia(true);
    const order: number = this.lookupAppendOrder(this.item.id);
    if (order >= 0 && order < 8 && Motion.isItemEnterAnimEnabled(this.itemEnterAnim) && !Motion.isEnterSuppressed()) {
      this.appendOrder = order;
      this.appendRevealed = false;
      this.appendRevealTimer = setTimeout(() => {
        this.appendRevealTimer = -1;
        this.appendRevealed = true;
      }, 24);
      this.appendClearTimer = setTimeout(() => {
        this.appendClearTimer = -1;
        this.appendOrder = -1;
      }, 950);
    }
  }

  aboutToDisappear(): void {
    if (this.appendRevealTimer >= 0) {
      clearTimeout(this.appendRevealTimer);
      this.appendRevealTimer = -1;
    }
    if (this.appendClearTimer >= 0) {
      clearTimeout(this.appendClearTimer);
      this.appendClearTimer = -1;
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
    this.syncLatchedMedia(false);
  }

  /**
   * 锁存卡片当前生命周期内的封面与头像解析源：
   * 绝不在后台封面缓存落盘后把已渲染的 https:// 封面中途翻转为 file://，彻底杜绝重载闪烁；
   * 已落地本地封面或已命中内存解码缓存时首帧即满不透明直出，仅对首次远程未命中图柔和淡入。
   */
  private syncLatchedMedia(initial: boolean): void {
    const remoteCover: string = this.item.cover;
    if (remoteCover !== this.boundCoverRemote || (initial && this.latchedCoverSrc === '')) {
      this.clearCoverTimers();
      this.boundCoverRemote = remoteCover;
      const resolved: string = (remoteCover === '' || this.failedLocalCoverUrl === remoteCover)
        ? remoteCover
        : HomeRcmdCache.resolveCover(remoteCover);
      this.latchedCoverSrc = resolved;
      const readyNow: boolean = resolved === '' || resolved.startsWith('file://') || COVER_MEMORY_READY.has(resolved);
      this.coverVisible = readyNow;
    }
    const remoteFace: string = this.item.ownerFace;
    if (remoteFace !== this.boundFaceRemote || (initial && this.latchedFaceSrc === '')) {
      this.boundFaceRemote = remoteFace;
      this.latchedFaceSrc = (remoteFace === '' || this.failedLocalFaceUrl === remoteFace)
        ? remoteFace
        : HomeRcmdCache.resolveCover(remoteFace);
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
    const src: string = this.resolvedCoverSrc();
    return src.startsWith('file://') && this.currentIndex() < 8 && this.appendOrder < 0 && !HomeRcmdCache.isUserScrolling();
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
    if (ChargeContentLabel.isChargeBadgeText(this.item.badgeText)) {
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

  private portraitTagText(): string {
    if (this.storyAutoVertical && (this.layoutMode === 'large' || this.layoutMode === 'list')) {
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

  private currentRect(): CardRect {
    return HomeLayoutCalc.rectOf(this.currentIndex(), this.layoutMode, this.feedWidthVp, this.feedWinWidthVp, this.effectiveFontScale);
  }

  private listCoverW(): number {
    return this.currentRect().w < 340 ? 124 : 148;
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
    if (!this.morphArmed) {
      return null;
    }
    return Motion.layoutMorphAnim(this.visibleRank(), this.motionMode);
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
      return this.appendOrder * 84;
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
      PrefsStore.addLocalBlockedUp(this.item.ownerMid, this.item.ownerName);
      Toast.ok('已加入本地无限黑名单：「' + this.item.ownerName + '」');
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

  private showListStatsRow(): boolean {
    return this.layoutMode === 'list' && !this.item.isLive &&
      (this.item.viewCount > 0 || this.item.danmakuCount > 0);
  }

  @Builder
  cardBottomMoreBtn() {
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
        Motion.popupMenuTransition(this.motionMode, true)
      )
    )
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
          if (this.item.tname.trim() !== '') {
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
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            this.stack.pushPathByName('story', sp);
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
        if (this.item.ownerMid > 0) {
          this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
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
      // 单树常驻卡片主体（承载视觉样式、空间绽放与点击轻弹）
      Stack({ alignContent: Alignment.TopStart }) {
        // 1. 常驻封面容器（在左侧 148x92 缩略图与顶部全宽封面之间无缝飞移形变）
        Stack({ alignContent: Alignment.BottomStart }) {
          Image(this.resolvedCoverSrc())
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .syncLoad(this.shouldSyncLoadCover())
            .opacity(this.coverVisible ? 1 : 0)
            .animation(this.coverVisible ? Motion.fadeOpts(150) : null)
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
            .height(this.layoutMode === 'grid3' ? 26 : 36)
            .linearGradient({
              angle: 180,
              colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
            })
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
                if (this.item.viewCount > 0 || this.showCoverDanmaku()) {
                  Row({ space: this.layoutMode === 'large' ? 10 : (this.isCompactCoverOverlay() ? 5 : 7) }) {
                    if (this.item.viewCount > 0) {
                      Row({ space: this.isCompactCoverOverlay() ? 2 : 2.5 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(this.isCompactCoverOverlay() ? 10 : 11)
                          .maxFontScale(1.15)
                          .fontColor(['#F2FFFFFF'])
                        Text(Format.count(this.item.viewCount))
                          .fontSize(this.isCompactCoverOverlay() ? 9.5 : 10.5)
                          .maxFontScale(1.15)
                          .fontColor('#F2FFFFFF')
                          .maxLines(1)
                      }
                      .alignItems(VerticalAlign.Center)
                      .flexShrink(0)
                    }
                    if (this.showCoverDanmaku()) {
                      Row({ space: this.isCompactCoverOverlay() ? 2 : 2.5 }) {
                        SymbolGlyph($r('sys.symbol.list_bullet_square'))
                          .fontSize(this.isCompactCoverOverlay() ? 10 : 11)
                          .maxFontScale(1.15)
                          .fontColor(['#F2FFFFFF'])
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
                  .opacity(this.layoutMode === 'grid3' ? 0 : 1)
                  .animation(Motion.fadeOpts())
                }
              }
              .layoutWeight(1)
              .margin({ right: 4 })
              .alignItems(VerticalAlign.Center)
              .clip(true)
            }
            if (!this.item.isLive && this.item.duration > 0) {
              Text(Format.duration(this.item.duration))
                .fontSize(this.layoutMode === 'grid3' ? 9.5 : (this.isCompactCoverOverlay() ? 9.5 : 10.5))
                .maxFontScale(1.15)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .padding({
                  left: this.isCompactCoverOverlay() ? 4 : 5,
                  right: this.isCompactCoverOverlay() ? 4 : 5,
                  top: 1.5,
                  bottom: 1.5
                })
                .borderRadius(5)
                .backgroundColor('#80000000')
                .flexShrink(0)
            }
          }
          .width('100%')
          .padding({ left: 6, right: 6, bottom: 5 })
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)

          if (this.isChargeCard() || this.showBadgeChip()) {
            Row({ space: 4 }) {
              if (this.isChargeCard()) {
                ChargeCoverBadge({
                  compact: this.layoutMode === 'grid3' || this.isCompactCoverOverlay()
                })
              }
              if (this.showBadgeChip() && this.layoutMode !== 'grid3' &&
                !(this.isChargeCard() && this.isCompactCoverOverlay())) {
                Text(this.item.badgeText)
                  .fontSize(9.5)
                  .maxFontScale(1.18)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
                  .backgroundColor('#CCFB7299')
                  .maxLines(1)
              }
            }
            .alignItems(VerticalAlign.Center)
            .position({
              x: this.layoutMode === 'grid3' ? 4 : 6,
              y: this.layoutMode === 'grid3' ? 4 : 6
            })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .id(this.heroCoverId)
        .position({
          x: this.layoutMode === 'list' ? 10 : 0,
          y: this.layoutMode === 'list' ? 10 : 0
        })
        .width(this.layoutMode === 'list' ? this.listCoverW() : this.currentRect().w)
        .height(this.layoutMode === 'list' ? 92 : this.currentRect().coverH)
        .borderRadius(this.layoutMode === 'grid3' ? Tokens.rSm : Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .clip(true)
        .animation(this.morphAnim())

        // 2. 常驻文案与操作区（随布局在封面下方与封面右侧之间优雅滑行贴位）
        Row() {
          // 大封面专属 UP 主圆形头像（平滑展开/收起，零跳变）
          if (this.item.ownerFace !== '') {
            Image(this.resolvedOwnerFaceSrc())
              .width(this.layoutMode === 'large' ? 34 : 0)
              .height(this.layoutMode === 'large' ? 34 : 0)
              .borderRadius(17)
              .margin({ right: this.layoutMode === 'large' ? 10 : 0 })
              .opacity(this.layoutMode === 'large' ? 1 : 0)
              .objectFit(ImageFit.Cover)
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
                    + (!this.item.isLive && this.item.pubdate > 0 ? (' · ' + Format.relativeTime(this.item.pubdate)) : ''))
                  : (this.layoutMode === 'grid2' && !this.item.isLive && this.item.pubdate > 0
                    ? (this.ownerDisplayName() + ' · ' + Format.relativeTime(this.item.pubdate))
                    : this.ownerDisplayName())
              )
                .fontSize(this.layoutMode === 'grid3' ? 10.5 : Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              if (this.layoutMode === 'list' && !this.item.isLive && this.item.viewCount <= 0 && this.item.danmakuCount <= 0 && this.item.pubdate > 0) {
                Text(Format.relativeTime(this.item.pubdate))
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
                if (this.item.pubdate > 0) {
                  Text(Format.relativeTime(this.item.pubdate))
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
          x: this.layoutMode === 'list' ? (this.listCoverW() + 20) : 0,
          y: this.layoutMode === 'list' ? 10 : this.currentRect().coverH
        })
        .width(this.layoutMode === 'list' ? Math.max(100, this.currentRect().w - this.listCoverW() - 26) : this.currentRect().w)
        .height(this.currentRect().infoH)
        .padding(
          this.layoutMode === 'list'
            ? { left: 0, right: 0, top: 0, bottom: 0 }
            : (this.layoutMode === 'large'
              ? { left: 12, right: 6, top: 10, bottom: 8 }
              : (this.layoutMode === 'grid3'
                ? { left: 6, right: 2, top: 6, bottom: 5 }
                : { left: 9, right: 4, top: 8, bottom: 6 }))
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
              ? Motion.itemEnterGlowSweepAnim(this.enterAnimDistVp(), this.motionMode)
              : null)
            .linearGradient({
              angle: 90,
              colors: this.themeDark
                ? [['#00FFFFFF', 0.0], ['#4DFFFFFF', 0.24], ['#CCFFFFFF', 0.48], [Tokens.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                : [['#00FFFFFF', 0.0], [Tokens.accentSoft, 0.22], ['#E6FFFFFF', 0.48], [Tokens.accentTintBorder, 0.72], ['#00FFFFFF', 1.0]]
            })
            .opacity(this.isCardRevealed() ? 0 : 0.96)
            .animation(this.isAnimatingEnter()
              ? Motion.itemEnterGlowFadeAnim(this.enterAnimDistVp(), this.motionMode)
              : null)
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height('100%')
      .borderRadius(this.layoutMode === 'large' ? Tokens.rLg : (this.layoutMode === 'grid3' ? Tokens.rMd : Tokens.rCard))
      .backgroundColor(this.morphActive ? Tokens.surface : Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.isCardRevealed() ? 1 : 0)
      .animation(this.isAnimatingEnter()
        ? Motion.itemEnterOpacityAnim(this.enterAnimDistVp(), this.motionMode, this.itemEnterAnim)
        : null)
      .scale({
        x: this.isCardRevealed() ? 1 : this.enterStartScale(),
        y: this.isCardRevealed() ? 1 : this.enterStartScale()
      })
      .translate({ y: this.isCardRevealed() ? 0 : this.enterStartLift() })
      .animation(this.isAnimatingEnter()
        ? Motion.itemEnterTransformAnim(this.enterAnimDistVp(), this.motionMode, this.itemEnterAnim)
        : null)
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
        this.captureCoverForPlayer(this.layoutMode === 'grid3' ? Tokens.rSm : Tokens.rMd);
        this.onOpen(this.item, this.geoKey());
      })
    }
    .position({ x: this.currentRect().x, y: this.currentRect().y })
    .width(this.currentRect().w)
    .height(this.currentRect().h)
    .zIndex(this.morphActive ? Math.max(1, 80 - this.currentIndex()) : 0)
    .animation(this.morphAnim())
  }
}

/**
 * 通用自适应视频卡片组件（供搜索页、播放页相关推荐、UP 主空间、历史/收藏/稍后再看列表使用）：
 * - 统一采用轻量 clickEffect（避免与手动 scale 叠加造成双重过缩）；
 * - 支持封面 geometryTransition 一镜到底打开播放器。
 */
@Component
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
  @Prop entered: boolean = true;
  @Prop distanceVp: number = 0;
  @Prop enableBloom: boolean = false;
  @Prop hideWatchLater: boolean = false;
  onOpen: (item: VideoCardItem, geoId: string) => void = () => {};
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('showRcmdReason') showRcmdReason: boolean = true;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('aiNoticeRev') aiNoticeRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;
  @State private failedLocalCoverUrl: string = '';
  @State private failedLocalFaceUrl: string = '';
  @State private latchedCoverSrc: string = '';
  @State private latchedFaceSrc: string = '';
  private boundCoverRemote: string = '';
  private boundFaceRemote: string = '';
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchWarmed: boolean = false;
  private lastLongPressAt: number = 0;
  private readonly heroCoverId: string = HeroTransition.allocId('mvc');

  aboutToAppear(): void {
    this.syncLatchedMedia(true);
  }

  private onItemChange(): void {
    this.syncLatchedMedia(false);
  }

  private syncLatchedMedia(initial: boolean): void {
    const remoteCover: string = this.item.cover;
    if (remoteCover !== this.boundCoverRemote || (initial && this.latchedCoverSrc === '')) {
      this.boundCoverRemote = remoteCover;
      this.latchedCoverSrc = (remoteCover === '' || this.failedLocalCoverUrl === remoteCover)
        ? remoteCover
        : HomeRcmdCache.resolveCover(remoteCover);
    }
    const remoteFace: string = this.item.ownerFace;
    if (remoteFace !== this.boundFaceRemote || (initial && this.latchedFaceSrc === '')) {
      this.boundFaceRemote = remoteFace;
      this.latchedFaceSrc = (remoteFace === '' || this.failedLocalFaceUrl === remoteFace)
        ? remoteFace
        : HomeRcmdCache.resolveCover(remoteFace);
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
    if (ChargeContentLabel.isChargeBadgeText(this.item.badgeText)) {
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
    if (this.storyAutoVertical && !compact) {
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

  private showCoverDanmaku(): boolean {
    if (this.item.isLive || this.item.danmakuCount <= 0) {
      return false;
    }
    return this.largeCover || this.columns === 2;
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
      if (this.item.pubdate > 0) {
        parts.push(Format.relativeTime(this.item.pubdate));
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
      PrefsStore.addLocalBlockedUp(this.item.ownerMid, this.item.ownerName);
      Toast.ok('已加入本地无限黑名单：「' + this.item.ownerName + '」');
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
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
        .fontSize(compact ? 11.5 : 13.5)
        .maxFontScale(1.15)
        .fontColor([Tokens.dim2])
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
        Motion.popupMenuTransition(this.motionMode, true)
      )
    )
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
          if (this.item.tname.trim() !== '') {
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
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            this.stack.pushPathByName('story', sp);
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
        if (this.item.ownerMid > 0) {
          this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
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

  @Builder
  coverBox(radius: number, aspect: number) {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(this.resolvedCoverSrc())
        .id(this.heroCoverId)
        .width('100%')
        .aspectRatio(aspect)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Tokens.surface2)
        .borderRadius(radius)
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
              ? Motion.itemEnterGlowSweepAnim(this.distanceVp, this.motionMode)
              : null)
            .linearGradient({
              angle: 90,
              colors: this.themeDark
                ? [['#00FFFFFF', 0.0], ['#4DFFFFFF', 0.24], ['#CCFFFFFF', 0.48], [Tokens.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                : [['#00FFFFFF', 0.0], [Tokens.accentSoft, 0.22], ['#E6FFFFFF', 0.48], [Tokens.accentTintBorder, 0.72], ['#00FFFFFF', 1.0]]
            })
            .opacity(this.entered ? 0 : 0.96)
            .animation(this.entered
              ? Motion.itemEnterGlowFadeAnim(this.distanceVp, this.motionMode)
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
        .height(this.columns >= 3 ? 28 : 38)
        .borderRadius({ bottomLeft: radius, bottomRight: radius })
        .linearGradient({
          angle: 180,
          colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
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
            .backgroundColor(Tokens.accent)
          }
          Blank()
        } else {
          Row({ space: this.largeCover ? 10 : (this.isCompactListCoverOverlay() ? 4 : 7) }) {
            if (this.columns < 3 && this.item.viewCount > 0) {
              Row({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.play_circle'))
                  .fontSize(this.isCompactListCoverOverlay() ? 10 : 11)
                  .maxFontScale(this.isCompactListCoverOverlay() ? 1.1 : 1.15)
                  .fontColor(['#F2FFFFFF'])
                  .flexShrink(0)
                Text(Format.count(this.item.viewCount))
                  .fontSize(this.isCompactListCoverOverlay() ? 9.5 : 10.5)
                  .maxFontScale(this.isCompactListCoverOverlay() ? 1.1 : 1.15)
                  .fontColor('#F2FFFFFF')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ minWidth: 0 })
                  .flexShrink(1)
              }
              .alignItems(VerticalAlign.Center)
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            }
            if (this.showCoverDanmaku()) {
              Row({ space: 2.5 }) {
                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                  .fontSize(11)
                  .maxFontScale(1.15)
                  .fontColor(['#F2FFFFFF'])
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
          .margin({ right: 4 })
          .alignItems(VerticalAlign.Center)
          .clip(true)
        }
        if (!this.item.isLive && this.item.duration > 0) {
          Text(Format.duration(this.item.duration))
            .fontSize((this.columns >= 3 || this.isCompactListCoverOverlay()) ? 9.5 : 10.5)
            .maxFontScale(this.isCompactListCoverOverlay() ? 1.1 : 1.15)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .padding({ left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor('#80000000')
            .flexShrink(0)
        }
      }
      .width('100%')
      .padding({ left: 6, right: 6, bottom: 5 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.None)

      if (this.isChargeCard() || (this.showBadgeChip() && this.columns < 3)) {
        Row({ space: 4 }) {
          if (this.isChargeCard()) {
            ChargeCoverBadge({
              compact: this.columns >= 3 || this.compactList || this.narrowList ||
                (this.columns === 1 && this.showBadgeChip())
            })
          }
          if (this.showBadgeChip() && this.columns < 3 &&
            !(this.isChargeCard() && (this.compactList || this.narrowList))) {
            Text(this.item.badgeText)
              .fontSize(9.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(6)
              .backgroundColor('#CCFB7299')
              .maxLines(1)
          }
        }
        .alignItems(VerticalAlign.Center)
        .position({
          x: (this.columns >= 3 || this.compactList) ? 4 : 6,
          y: (this.columns >= 3 || this.compactList) ? 4 : 6
        })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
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

  build() {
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
              .backgroundColor(Tokens.surface2)
              .onError(() => {
                this.handleFaceLoadError();
              })
          }
          Column({ space: 4 }) {
            Text(this.item.title)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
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
                  .fontColor(Tokens.accent)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(4)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
              }
              Text(
                this.ownerDisplayName()
                  + (this.item.viewCount > 0 ? (' · ' + Format.count(this.item.viewCount) + '播放') : '')
                  + (!this.item.isLive && this.item.danmakuCount > 0 ? (' · ' + Format.count(this.item.danmakuCount) + '弹幕') : '')
                  + (!this.item.isLive && this.item.pubdate > 0 ? (' · ' + Format.relativeTime(this.item.pubdate)) : '')
              )
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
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
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.shouldUseBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterOpacityAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
      .scale({
        x: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1,
        y: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1
      })
      .translate({ y: this.shouldUseBloom() && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterTransformAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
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
          this.coverBox(Tokens.rMd, 1.6)
        }
        .width(this.listCoverW())
        .flexShrink(0)

        Column({ space: this.compactList ? 4 : 5 }) {
          Text(this.item.title)
            .fontSize(this.compactList ? 13 : (this.narrowList ? 13.5 : Tokens.fsBody))
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(2)
            .lineHeight(this.compactList ? 17.5 : (this.narrowList ? 18.5 : 19.5))
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Column({ space: this.compactList ? 2 : 3 }) {
            Text(this.ownerDisplayName())
              .fontSize(this.compactList ? 11 : (this.narrowList ? 11.5 : Tokens.fsCaption))
              .fontColor(Tokens.dim2)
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
                      .backgroundColor(Tokens.accent)
                    Text('直播中')
                      .fontSize(9.5)
                      .maxFontScale(1.15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  }
                  .padding({ left: 5, right: 6, top: 1.5, bottom: 1.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                } else {
                  Text(this.item.liveStatus === 2 ? '轮播中' : '未开播')
                    .fontSize(9.5)
                    .maxFontScale(1.15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.item.liveStatus === 2 ? Tokens.warn : Tokens.dim2)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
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
                  .fontColor(Tokens.accent)
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(4)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
              }
              if (this.listMetaText() !== '') {
                Text(this.listMetaText())
                  .fontSize(this.compactList || this.narrowList ? 10.5 : 11)
                  .fontColor(Tokens.dim2)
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
      .padding(this.compactList ? 8 : (this.narrowList ? 9 : 10))
      .borderRadius(Tokens.rCard)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.shouldUseBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterOpacityAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
      .scale({
        x: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1,
        y: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1
      })
      .translate({ y: this.shouldUseBloom() && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterTransformAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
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
    } else {
      Column() {
        this.coverBox(this.columns >= 3 ? Tokens.rSm : Tokens.rMd, this.columns >= 3 ? 1.55 : 1.72)

        Column({ space: this.columns >= 3 ? 4 : 5 }) {
          Text(this.item.title)
            .fontSize(this.columns >= 3 ? 12 : 13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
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
                .fontColor(Tokens.accent)
                .padding({
                  left: this.columns >= 3 ? 4 : 5,
                  right: this.columns >= 3 ? 4 : 5,
                  top: 1,
                  bottom: 1
                })
                .borderRadius(4)
                .backgroundColor(Tokens.accentSoft)
                .flexShrink(0)
            }
            Text(this.ownerDisplayName())
              .fontSize(this.columns >= 3 ? 10.5 : 11.5)
              .fontColor(Tokens.dim2)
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
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.shouldUseBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterOpacityAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
      .scale({
        x: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1,
        y: this.shouldUseBloom() && !this.entered ? this.enterStartScale() : 1
      })
      .translate({ y: this.shouldUseBloom() && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.shouldUseBloom() && this.entered
        ? Motion.itemEnterTransformAnim(this.distanceVp, this.motionMode, this.itemEnterAnim)
        : null)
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
}
