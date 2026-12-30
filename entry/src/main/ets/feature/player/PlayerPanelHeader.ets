import { Haptics } from '../../common/Haptics';
import {
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  TopBarMaskStyle,
  normalizeTopBarMaskStyle
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AI_SUB_TABS, COMMENT_SORT_TABS } from './PlayerModels';

/** 单栏沉浸评论区顶栏滑动隐显纯状态机常量与规则（零 UI 依赖，供单测直接验证） */
export const COMMENT_HEADER_TOP_RESET_VP: number = 16;
export const COMMENT_HEADER_HIDE_FROM_TOP_VP: number = 40;
export const COMMENT_HEADER_HIDE_ACCUM_VP: number = 24;
export const COMMENT_HEADER_SHOW_ACCUM_VP: number = 16;
export const COMMENT_HEADER_TOGGLE_COOLDOWN_MS: number = 220;

/** 播放页信息区顶栏隐藏后保留的顶部边缘柔化过渡带高度常量 */
export const PLAYER_PANEL_HIDDEN_EDGE_MASK_PORTRAIT_VP: number = 40;
export const PLAYER_PANEL_HIDDEN_EDGE_MASK_WIDE_EXTRA_VP: number = 36;

export interface PlayerPanelTopMaskSpec {
  visible: boolean;
  maskHeightVp: number;
  topInset: number;
  doubleRow: boolean;
  edgeOnly: boolean;
}

/**
 * 解析播放页信息区顶部模糊/渐变遮罩几何与模式（覆盖全场景：竖屏播放展开态/收起视频态、平板宽屏分栏、折叠屏双栏、全部 6 种遮罩样式）：
 * - topBarMaskStyle === 'none' 时不渲染遮罩；
 * - 悬浮顶栏可见时覆盖顶栏胶囊区（单行/双行）及羽化尾带；
 * - 评论区下滑隐藏悬浮顶栏时保持遮罩可见（严禁 opacity 归零），改为收缩至贴近视频底边/状态栏的柔和边缘过渡带（edgeOnly=true），
 *   避免评论图文硬撞视频底边或穿透宽屏状态栏。
 */
export function resolvePlayerPanelTopMaskSpec(
  topBarMaskStyle: string | undefined,
  headerHeightVp: number,
  headerHidden: boolean,
  wideSplit: boolean,
  topInsetVp: number,
  hasSecondRow: boolean
): PlayerPanelTopMaskSpec {
  const style: TopBarMaskStyle = normalizeTopBarMaskStyle(topBarMaskStyle);
  const safeTopInset: number = wideSplit ? Math.max(0, Math.round(topInsetVp)) : 0;
  if (style === 'none') {
    return {
      visible: false,
      maskHeightVp: 0,
      topInset: safeTopInset,
      doubleRow: false,
      edgeOnly: false
    };
  }
  if (headerHidden) {
    return {
      visible: true,
      maskHeightVp: wideSplit
        ? (safeTopInset + PLAYER_PANEL_HIDDEN_EDGE_MASK_WIDE_EXTRA_VP)
        : PLAYER_PANEL_HIDDEN_EDGE_MASK_PORTRAIT_VP,
      topInset: safeTopInset,
      doubleRow: false,
      edgeOnly: true
    };
  }
  const safeHeaderH: number = Math.max(36, Math.round(headerHeightVp));
  return {
    visible: true,
    maskHeightVp: safeHeaderH + 2,
    topInset: safeTopInset,
    doubleRow: hasSecondRow,
    edgeOnly: false
  };
}

export interface CommentHeaderScrollState {
  hidden: boolean;
  downAccum: number;
  upAccum: number;
  lastToggleAt: number;
}

export function createCommentHeaderScrollState(): CommentHeaderScrollState {
  return {
    hidden: false,
    downAccum: 0,
    upAccum: 0,
    lastToggleAt: 0
  };
}

export function clearCommentHeaderScrollAccum(state: CommentHeaderScrollState): void {
  state.downAccum = 0;
  state.upAccum = 0;
}

/** 复位顶栏隐藏状态（切页签、切视频、重载评论、回顶触顶时立即恢复可见）。返回是否发生可见性变更。 */
export function resetCommentHeaderScrollState(state: CommentHeaderScrollState): boolean {
  state.downAccum = 0;
  state.upAccum = 0;
  state.lastToggleAt = 0;
  if (state.hidden) {
    state.hidden = false;
    return true;
  }
  return false;
}

/**
 * 推进单栏沉浸评论区顶栏滑动隐显状态机：
 * - 回顶区（fromTop <= 16vp）无视冷却立即恢复可见；
 * - 隐藏/呼出切换后进入 220ms 防抖冷却并清空累计位移，防止触底弹簧回弹或指尖微抖打断液态玻璃过渡动画。
 * 返回 true 表示 hidden 状态发生翻转。
 */
export function stepCommentHeaderScroll(
  state: CommentHeaderScrollState,
  fromTop: number,
  scrollOffset: number,
  nowMs: number
): boolean {
  if (!Number.isFinite(fromTop) || !Number.isFinite(scrollOffset)) {
    return false;
  }
  if (fromTop <= COMMENT_HEADER_TOP_RESET_VP) {
    return resetCommentHeaderScrollState(state);
  }
  if (Math.abs(scrollOffset) <= 0.5) {
    return false;
  }
  const cooledDown: boolean = state.lastToggleAt <= 0 ||
    nowMs < state.lastToggleAt ||
    (nowMs - state.lastToggleAt) >= COMMENT_HEADER_TOGGLE_COOLDOWN_MS;
  if (scrollOffset > 0.5) {
    state.upAccum = 0;
    state.downAccum += scrollOffset;
    if (!state.hidden && cooledDown && fromTop > COMMENT_HEADER_HIDE_FROM_TOP_VP && state.downAccum >= COMMENT_HEADER_HIDE_ACCUM_VP) {
      state.hidden = true;
      state.downAccum = 0;
      state.upAccum = 0;
      state.lastToggleAt = nowMs;
      return true;
    }
    return false;
  }
  state.downAccum = 0;
  state.upAccum += -scrollOffset;
  if (state.hidden && cooledDown && state.upAccum >= COMMENT_HEADER_SHOW_ACCUM_VP) {
    state.hidden = false;
    state.downAccum = 0;
    state.upAccum = 0;
    state.lastToggleAt = nowMs;
    return true;
  }
  return false;
}

/** 面板头部第二行显示哪一组操作：评论排序栏 / AI 子页签 / 无。 */
export type PanelHeaderSecondRow = 'comments' | 'ai' | 'none';

/** 悬浮沉浸光感顶栏的分栏模式：单栏('none') / 下方双栏左简介('left') / 下方双栏右评论AI('right') / 整行双栏('both') */
export type PanelHeaderDualPane = 'none' | 'left' | 'right' | 'both';

/**
 * 计算播放页信息区悬浮顶栏（Tabs 材质宿主）精确高度（vp）：
 * - 严格满足 `headerHeight <= contentTopPad`（零幽灵遮挡区），避免 API 26 原生 Tabs TabBar 拦截首行 UP 主头像/ID 或首条评论点击；
 * - 折叠屏/大屏下方双栏左栏（简介）固定单行高度，与右栏（评论/AI 双行）完全解耦，彻底消除右栏第二行撑高整宽 Tabs 覆盖左栏 UP 主行的问题。
 */
export function resolvePlayerPanelHeaderHeightVp(
  headerTopPadVp: number,
  effTab: string,
  scrollableCommentSortBar: boolean,
  dualPane: PanelHeaderDualPane = 'none'
): number {
  const safeTop: number = Number.isFinite(headerTopPadVp) && headerTopPadVp > 0 ? headerTopPadVp : 0;
  if (dualPane === 'left') {
    return safeTop + 46;
  }
  if (effTab === 'comments') {
    return scrollableCommentSortBar ? (safeTop + 44) : (safeTop + 88);
  }
  if (effTab === 'ai') {
    return safeTop + 88;
  }
  return safeTop + 46;
}

/**
 * 计算播放页信息区各页签内容顶部安全留白（vp）：
 * - 非沉浸态保持紧凑基础内边距（评论 8vp，其余 10vp）；
 * - 沉浸态严格 >= 对应列悬浮顶栏 Tabs 高度，确保首行 UP 主信息条、排序栏与首条评论完整落于可点击热区。
 */
export function resolvePlayerPanelContentTopPadVp(
  immersive: boolean,
  headerTopPadVp: number,
  tabId: string,
  scrollableCommentSortBar: boolean
): number {
  if (!immersive) {
    return tabId === 'comments' ? 8 : 10;
  }
  const safeTop: number = Number.isFinite(headerTopPadVp) && headerTopPadVp > 0 ? headerTopPadVp : 0;
  if (tabId === 'comments') {
    return scrollableCommentSortBar ? (safeTop + 46) : (safeTop + 92);
  }
  if (tabId === 'ai') {
    return safeTop + 92;
  }
  return safeTop + 50;
}

/**
 * 计算悬浮头部第二行：
 * - 评论页仅在排序栏吸顶时显示（随列表滚动时由评论列表首项承载，避免重复两套排序栏）；
 * - 双栏模式下以右栏当前页签为准。
 */
export function panelHeaderSecondRow(
  dualColumn: boolean,
  dualRightTab: string,
  activeTab: string,
  scrollableCommentSortBar: boolean
): PanelHeaderSecondRow {
  const tab: string = dualColumn ? dualRightTab : activeTab;
  if (tab === 'comments' && !scrollableCommentSortBar) {
    return 'comments';
  }
  if (tab === 'ai') {
    return 'ai';
  }
  return 'none';
}

/** 评论排序分段的 id 映射为接口排序模式（'2' 按时间，其余按热度 3）。 */
export function panelHeaderSortModeOf(id: string): number {
  return id === '2' ? 2 : 3;
}

/** 悬浮光感胶囊：统一材质 / 阴影 / 描边 / 点击反馈，消除头部 9 处重复样式链。 */
@Component
struct PanelGlassChip {
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = 0;
  @Prop chipId: string = '';
  @Prop chipW: number = -1;
  @Prop chipH: number = 36;
  @Prop padH: number = 0;
  @Prop a11y: string = '';
  @Prop visualOpacity: number = 1;
  @Prop visualScale: number = 1;
  @Prop interactionDisabled: boolean = false;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  onTap: () => void = () => {};
  @BuilderParam content: () => void;

  build() {
    Row() {
      this.content()
    }
    .id(this.chipId)
    .width(this.chipW > 0 ? this.chipW : undefined)
    .height(this.chipH)
    .padding({ left: this.padH, right: this.padH })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .opacity(this.visualOpacity)
    .scale({ x: this.visualScale, y: this.visualScale, centerX: '50%', centerY: '50%' })
    .hitTestBehavior(this.interactionDisabled ? HitTestMode.None : HitTestMode.Default)
    .enabled(!this.interactionDisabled)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.a11y)
    .onClick(() => {
      if (this.interactionDisabled) {
        return;
      }
      this.onTap();
    })
  }
}

/**
 * 播放页信息区悬浮沉浸光感顶栏（挂载于局部 Navigation.title 作用域内）：
 * - 第一行：单栏为完整分页胶囊；下方双栏时左 48%「简介」胶囊、右 52%「评论/AI」胶囊 + 下载/发弹幕；
 * - 第二行：评论排序 + 收起视频/记笔记（吸顶时），或 AI 子页签 + 重新总结；
 * - 透明留白区域全透传触摸，下方内容区无缝穿透顶栏滚动。
 */
@Component
export struct PlayerPanelFloatingHeader {
  // 材质与主题
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = 0;
  @Prop topBarGlassMask: boolean = false;
  @Prop @Watch('onHiddenChange') hidden: boolean = false;
  // 布局
  @Prop dualColumn: boolean = false;
  @Prop dualPane: PanelHeaderDualPane = 'none';
  @Prop dualLeftWidth: number = 0;
  @Prop compactDualLeft: boolean = false;
  @Prop wideSplit: boolean = false;
  @Prop topInset: number = 0;
  @Prop headerTopPad: number = 0;
  @Prop isLive: boolean = false;
  // 第一行
  @Prop panelTabs: SegmentOption[] = [];
  @Prop activeTab: string = '';
  @Prop scrollPanelTabs: boolean = false;
  @Prop compactPanelTabs: boolean = false;
  @Prop collapseSingleDanmakuLabel: boolean = false;
  @Prop dualRightTabs: SegmentOption[] = [];
  @Prop dualRightTab: string = '';
  @Prop scrollDualRightTabs: boolean = false;
  @Prop compactDualRightTabs: boolean = false;
  @Prop showDualRightDanmakuLabel: boolean = true;
  @Prop showRelatedHint: boolean = false;
  @Prop caching: boolean = false;
  // 第二行
  @Prop secondRow: string = 'none';
  @Prop commentSortMode: number = 3;
  @Prop canToggleCollapse: boolean = false;
  @Prop collapsedActive: boolean = false;
  @Prop compactActionLabels: boolean = false;
  @Prop compactPanelHeight: boolean = false;
  @Prop aiSubMode: string = 'summary';
  @Prop showResummarize: boolean = false;

  onIntroTap: () => void = () => {};
  onSelectPanelTab: (id: string) => void = () => {};
  onSelectDualRightTab: (id: string) => void = () => {};
  onDownload: () => void = () => {};
  onSendDanmaku: () => void = () => {};
  onSelectSort: (mode: number) => void = () => {};
  onToggleCollapse: () => void = () => {};
  onNote: () => void = () => {};
  onWriteComment: () => void = () => {};
  onSelectAiSub: (id: string) => void = () => {};
  onResummarize: () => void = () => {};

  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @State private capsuleOpacity: number = 1;
  @State private capsuleScale: number = 1;

  aboutToAppear(): void {
    this.capsuleOpacity = this.hidden ? 0 : 1;
    this.capsuleScale = this.hidden ? 0.96 : 1;
  }

  private onHiddenChange(): void {
    const nextOpacity: number = this.hidden ? 0 : 1;
    const nextScale: number = this.hidden ? 0.96 : 1;
    if (this.windowRotating) {
      this.capsuleOpacity = nextOpacity;
      this.capsuleScale = nextScale;
      return;
    }
    try {
      this.getUIContext().animateTo({
        duration: Motion.scaleDuration(this.hidden ? 150 : 180, this.animationSpeed, 55),
        curve: Motion.std
      }, () => {
        this.capsuleOpacity = nextOpacity;
        this.capsuleScale = nextScale;
      });
      return;
    } catch (_e) {
    }
    this.capsuleOpacity = nextOpacity;
    this.capsuleScale = nextScale;
  }

  private fg(): ResourceColor {
    return Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
  }

  private icon(): ResourceColor {
    return Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
  }

  /** 无参响应式判定（消除多参 @Builder 按值传递在折叠展开/分栏比例变化时的标签冻结风险） */
  private showDanmakuLabelNow(): boolean {
    return (this.dualColumn || this.dualPane === 'right')
      ? this.showDualRightDanmakuLabel
      : !this.collapseSingleDanmakuLabel;
  }

  /** 是否在当前头部实例中保留整行双栏左栏占位（仅旧整行模式需要，拆分左右独立 Tabs 宿主后左右各管各列） */
  private usesInlineDualLeftSpacer(): boolean {
    return this.dualColumn && this.dualPane !== 'left' && this.dualPane !== 'right';
  }

  private resolvedPadLeft(): number {
    if (this.dualPane === 'left') {
      return this.compactDualLeft ? 10 : Tokens.pagePad;
    }
    if (this.dualPane === 'right') {
      return 10;
    }
    return (this.wideSplit && this.compactPanelTabs) ? 10 : Tokens.pagePad;
  }

  private resolvedPadRight(): number {
    if (this.dualPane === 'left') {
      return 8;
    }
    return (this.wideSplit && this.compactPanelTabs) ? 10 : Tokens.pagePad;
  }

  /** 悬浮双栏顶栏左侧内容宽度：扣除左侧 pagePad，使右侧页签起点与下方 0.5vp 接缝像素对齐 */
  private dualLeftInnerWidth(): number {
    return Math.max(120, Math.round(this.dualLeftWidth - Tokens.pagePad));
  }

  @Builder
  private downloadAndDanmakuChips() {
    Row({ space: 6 }) {
      PanelGlassChip({
        hdsOn: this.hdsOn,
        themeDark: this.themeDark,
        materialQuality: this.materialQuality,
        glassStrength: this.glassStrength,
        chipId: 'player_panel_download_chip',
        chipW: 36,
        a11y: '下载缓存',
        visualOpacity: this.capsuleOpacity,
        visualScale: this.capsuleScale,
        interactionDisabled: this.hidden,
        onTap: () => {
          this.onDownload();
        }
      }) {
        if (this.caching) {
          LoadingProgress().width(15).height(15).color(this.pal.accent)
        } else {
          SymbolGlyph($r('sys.symbol.arrow_down_circle'))
            .fontSize(17)
            .maxFontScale(1.15)
            .fontColor([this.icon()])
        }
      }

      PanelGlassChip({
        hdsOn: this.hdsOn,
        themeDark: this.themeDark,
        materialQuality: this.materialQuality,
        glassStrength: this.glassStrength,
        chipId: 'player_panel_danmaku_chip',
        chipW: this.showDanmakuLabelNow() ? -1 : 36,
        padH: this.showDanmakuLabelNow() ? 11 : 0,
        a11y: '发送弹幕',
        visualOpacity: this.capsuleOpacity,
        visualScale: this.capsuleScale,
        interactionDisabled: this.hidden,
        onTap: () => {
          Haptics.tap();
          this.onSendDanmaku();
        }
      }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.message'))
            .fontSize(14)
            .maxFontScale(1.15)
            .fontColor([this.icon()])
          if (this.showDanmakuLabelNow()) {
            Text('发弹幕')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private dualLeftIntroChip() {
    PanelGlassChip({
      hdsOn: this.hdsOn,
      themeDark: this.themeDark,
      materialQuality: this.materialQuality,
      glassStrength: this.glassStrength,
      chipId: 'player_panel_intro_chip',
      padH: 12,
      a11y: '回到简介顶部',
      visualOpacity: this.capsuleOpacity,
      visualScale: this.capsuleScale,
      interactionDisabled: this.hidden,
      onTap: () => {
        Haptics.tick();
        this.onIntroTap();
      }
    }) {
      Row({ space: 5 }) {
        Row()
          .width(3)
          .height(12)
          .borderRadius(1.5)
          .backgroundColor(this.pal.accent)
        Text('简介')
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.fg())
          .maxLines(1)
        if (this.showRelatedHint) {
          Text('· 推荐')
            .fontSize(11)
            .maxFontScale(1.15)
            .fontColor(this.pal.dim2)
            .maxLines(1)
        }
      }
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  private firstRowDualLeftOnly() {
    Row() {
      this.dualLeftIntroChip()
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private firstRowDualRightOnly() {
    Row({ space: 6 }) {
      Row() {
        SlidingSegment({
          options: this.dualRightTabs,
          selected: this.dualRightTab,
          compact: true,
          floatingGlass: true,
          stableGlass: true,
          glassOpacity: this.capsuleOpacity,
          glassScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          inMaterialScope: true,
          scrollable: this.scrollDualRightTabs,
          sizePreset: this.compactDualRightTabs ? 'compact' : '',
          onSelect: (id: string) => {
            this.onSelectDualRightTab(id);
          }
        })
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .hitTestBehavior(HitTestMode.Transparent)

      this.downloadAndDanmakuChips()
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private firstRowDual() {
    Row() {
      Row() {
        this.dualLeftIntroChip()
      }
      .width(this.dualLeftWidth > 0 ? this.dualLeftInnerWidth() : undefined)
      .layoutWeight(this.dualLeftWidth > 0 ? 0 : 48)
      .flexShrink(0)
      .padding({ right: 8 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)

      Row({ space: 6 }) {
        Row() {
          SlidingSegment({
            options: this.dualRightTabs,
            selected: this.dualRightTab,
            compact: true,
            floatingGlass: true,
            stableGlass: true,
            glassOpacity: this.capsuleOpacity,
            glassScale: this.capsuleScale,
            interactionDisabled: this.hidden,
            inMaterialScope: true,
            scrollable: this.scrollDualRightTabs,
            sizePreset: this.compactDualRightTabs ? 'compact' : '',
            onSelect: (id: string) => {
              this.onSelectDualRightTab(id);
            }
          })
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .hitTestBehavior(HitTestMode.Transparent)

        this.downloadAndDanmakuChips()
      }
      .layoutWeight(this.dualLeftWidth > 0 ? 1 : 52)
      .constraintSize({ minWidth: 0 })
      .padding({ left: 10 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private firstRowSingle() {
    Row({ space: 6 }) {
      Row() {
        SlidingSegment({
          options: this.panelTabs,
          selected: this.activeTab,
          compact: true,
          floatingGlass: true,
          stableGlass: true,
          glassOpacity: this.capsuleOpacity,
          glassScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          inMaterialScope: true,
          scrollable: this.scrollPanelTabs,
          sizePreset: this.compactPanelTabs ? 'compact' : '',
          onSelect: (id: string) => {
            this.onSelectPanelTab(id);
          }
        })
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .hitTestBehavior(HitTestMode.Transparent)

      if (!this.isLive) {
        this.downloadAndDanmakuChips()
      }
    }
    .width('100%')
    .padding({ right: this.wideSplit ? this.titleBtnRightReserveVp : 0 })
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private commentActionChips() {
    Row({ space: 6 }) {
      if (this.canToggleCollapse) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_toggle_video_btn',
          chipW: this.compactActionLabels ? 33 : -1,
          chipH: 33,
          padH: this.compactActionLabels ? 0 : 10,
          a11y: this.collapsedActive ? '展开视频窗口' : '收起视频增大评论区',
          visualOpacity: this.capsuleOpacity,
          visualScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          onTap: () => {
            Haptics.tap();
            this.onToggleCollapse();
          }
        }) {
          Row({ space: 4 }) {
            SymbolGlyph(this.collapsedActive ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
              .fontSize(13)
              .maxFontScale(1.15)
              .fontColor([this.collapsedActive ? this.pal.accent : this.icon()])
            if (!this.compactActionLabels) {
              Text(this.collapsedActive ? '展开视频' : '收起视频')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.collapsedActive ? this.pal.accent : this.fg())
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }

      if (!this.isLive) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_note_chip',
          chipW: this.compactActionLabels ? 33 : -1,
          chipH: 33,
          padH: this.compactActionLabels ? 0 : 10,
          a11y: '记笔记',
          visualOpacity: this.capsuleOpacity,
          visualScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          onTap: () => {
            Haptics.tap();
            this.onNote();
          }
        }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(13.5)
              .maxFontScale(1.15)
              .fontColor([this.icon()])
            if (!this.compactActionLabels) {
              Text('记笔记')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.fg())
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }

      if (this.compactPanelHeight) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_write_comment_chip',
          chipH: 33,
          padH: 10,
          a11y: '写评论',
          visualOpacity: this.capsuleOpacity,
          visualScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          onTap: () => {
            Haptics.tap();
            this.onWriteComment();
          }
        }) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.icon()])
            Text('写评论')
              .fontSize(11.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private secondRowComments() {
    Row() {
      if (this.usesInlineDualLeftSpacer()) {
        Row()
          .width(this.dualLeftWidth > 0 ? this.dualLeftInnerWidth() : undefined)
          .layoutWeight(this.dualLeftWidth > 0 ? 0 : 48)
          .height(1)
          .flexShrink(0)
          .hitTestBehavior(HitTestMode.None)
      }
      Row({ space: 8 }) {
        SlidingSegment({
          options: COMMENT_SORT_TABS,
          selected: String(this.commentSortMode),
          compact: true,
          floatingGlass: true,
          stableGlass: true,
          glassOpacity: this.capsuleOpacity,
          glassScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          inMaterialScope: true,
          sizePreset: 'compact',
          onSelect: (id: string) => {
            const mode: number = panelHeaderSortModeOf(id);
            if (this.commentSortMode !== mode) {
              this.onSelectSort(mode);
            }
          }
        })

        Blank()
          .hitTestBehavior(HitTestMode.None)

        if (!this.isLive || this.compactPanelHeight) {
          this.commentActionChips()
        }
      }
      .layoutWeight(this.usesInlineDualLeftSpacer() ? (this.dualLeftWidth > 0 ? 1 : 52) : 1)
      .constraintSize({ minWidth: 0 })
      .padding(this.usesInlineDualLeftSpacer() ? { left: 10 } : 0)
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private secondRowAi() {
    Row() {
      if (this.usesInlineDualLeftSpacer()) {
        Row()
          .width(this.dualLeftWidth > 0 ? this.dualLeftInnerWidth() : undefined)
          .layoutWeight(this.dualLeftWidth > 0 ? 0 : 48)
          .height(1)
          .flexShrink(0)
          .hitTestBehavior(HitTestMode.None)
      }
      Row({ space: 8 }) {
        SlidingSegment({
          options: AI_SUB_TABS,
          selected: this.aiSubMode,
          compact: true,
          floatingGlass: true,
          stableGlass: true,
          glassOpacity: this.capsuleOpacity,
          glassScale: this.capsuleScale,
          interactionDisabled: this.hidden,
          inMaterialScope: true,
          sizePreset: 'compact',
          onSelect: (id: string) => {
            this.onSelectAiSub(id);
          }
        })

        Blank()
          .hitTestBehavior(HitTestMode.None)

        if (this.showResummarize) {
          PanelGlassChip({
            hdsOn: this.hdsOn,
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            glassStrength: this.glassStrength,
            chipId: 'player_panel_resummarize_chip',
            chipH: 33,
            padH: 12,
            a11y: '重新总结',
            visualOpacity: this.capsuleOpacity,
            visualScale: this.capsuleScale,
            interactionDisabled: this.hidden,
            onTap: () => {
              Haptics.tap();
              this.onResummarize();
            }
          }) {
            Text('重新总结')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
        }
      }
      .layoutWeight(this.usesInlineDualLeftSpacer() ? (this.dualLeftWidth > 0 ? 1 : 52) : 1)
      .constraintSize({ minWidth: 0 })
      .padding(this.usesInlineDualLeftSpacer() ? { left: 10 } : 0)
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.wideSplit && !this.themeDark && !this.topBarGlassMask) {
        Row()
          .width('100%')
          .height(this.topInset)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [['#1A000000', 0.0], ['#00000000', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        if (this.dualPane === 'left') {
          this.firstRowDualLeftOnly()
        } else if (this.dualPane === 'right') {
          this.firstRowDualRightOnly()
        } else if (this.dualColumn) {
          this.firstRowDual()
        } else {
          this.firstRowSingle()
        }

        if (this.dualPane !== 'left') {
          if (this.secondRow === 'comments') {
            this.secondRowComments()
          } else if (this.secondRow === 'ai') {
            this.secondRowAi()
          }
        }
      }
      .width('100%')
      .padding({
        left: this.resolvedPadLeft(),
        right: this.resolvedPadRight(),
        top: this.headerTopPad,
        bottom: 6
      })
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(this.hidden ? HitTestMode.None : HitTestMode.Transparent)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(this.hidden ? HitTestMode.None : HitTestMode.Transparent)
  }
}

/** 下方双栏顶栏（非沉浸模式）：左简介与推荐标题胶囊，右评论/AI 切换与缓存/发弹幕（实时对齐可调分栏宽度）。 */
@Component
export struct PlayerDualBottomHeader {
  @Prop dualLeftWidth: number = 0;
  @Prop showRelatedHint: boolean = false;
  @Prop compactDualLeft: boolean = false;
  @Prop compactDualRight: boolean = false;
  @Prop tightHeight: boolean = false;
  @Prop dualRightTabs: SegmentOption[] = [];
  @Prop dualRightTab: string = '';
  @Prop scrollDualRightTabs: boolean = false;
  @Prop compactDualRightTabs: boolean = false;
  @Prop showDanmakuLabel: boolean = true;
  @Prop caching: boolean = false;

  onIntroTap: () => void = () => {};
  onSelectDualRightTab: (id: string) => void = () => {};
  onDownload: () => void = () => {};
  onSendDanmaku: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row() {
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Row()
            .width(3)
            .height(12)
            .borderRadius(1.5)
            .backgroundColor(this.pal.accent)
          Text('简介')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
          if (this.showRelatedHint) {
            Text('· 相关推荐')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .maxLines(1)
          }
        }
        .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.onIntroTap();
        })
      }
      .width(this.dualLeftWidth > 0 ? this.dualLeftWidth : undefined)
      .layoutWeight(this.dualLeftWidth > 0 ? 0 : 48)
      .flexShrink(0)
      .padding({
        left: this.compactDualLeft ? 10 : Tokens.pagePad,
        right: 8,
        top: this.tightHeight ? 6 : 10,
        bottom: this.tightHeight ? 5 : 8
      })
      .alignItems(VerticalAlign.Center)

      Row()
        .width(0.5)
        .height(22)
        .backgroundColor(this.pal.lineSoft)

      Row({ space: 6 }) {
        Row() {
          SlidingSegment({
            options: this.dualRightTabs,
            selected: this.dualRightTab,
            compact: true,
            scrollable: this.scrollDualRightTabs,
            sizePreset: this.compactDualRightTabs ? 'compact' : '',
            onSelect: (id: string) => {
              this.onSelectDualRightTab(id);
            }
          })
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })

        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.caching) {
              LoadingProgress().width(14).height(14).color(this.pal.accent)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(15)
                .fontColor([this.pal.accent])
            }
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(this.pal.accentSoft)
          .accessibilityText('离线缓存')
          .onClick(() => {
            this.onDownload();
          })

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(14)
              .fontColor([this.pal.accent])
            if (this.showDanmakuLabel) {
              Text('发弹幕')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxLines(1)
            }
          }
          .width(this.showDanmakuLabel ? undefined : 28)
          .height(this.showDanmakuLabel ? undefined : 28)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding(this.showDanmakuLabel
            ? { left: 10, right: 10, top: 6, bottom: 6 }
            : { left: 0, right: 0, top: 0, bottom: 0 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .accessibilityText('发送弹幕')
          .onClick(() => {
            Haptics.tap();
            this.onSendDanmaku();
          })
        }
        .flexShrink(0)
      }
      .layoutWeight(this.dualLeftWidth > 0 ? 1 : 52)
      .constraintSize({ minWidth: 0 })
      .padding({
        left: this.compactDualRight ? 10 : Tokens.pagePad,
        right: this.compactDualRight ? 10 : Tokens.pagePad,
        top: this.tightHeight ? 6 : 10,
        bottom: this.tightHeight ? 5 : 8
      })
      .alignItems(VerticalAlign.Center)
    }
    .id('player_dual_bottom_header')
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })
  }
}
