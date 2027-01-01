/**
 * 全站卡片与信息区（首页推荐、动态流、我的页、全部设置页、播放页简介/三连/选集/分段/章节/合集/评论/相关推荐、
 * 搜索结果、直播弹幕流及历史/收藏/UP空间等兄弟列表页）展示样式纯逻辑策略
 * （零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认保持 `'card'`（圆角卡片式），严格遵守新旧体验并存原则，零改动既有像素与热区；
 * - 可切换至 `'continuous'`（官方接续式），全局统一还原官方 App 方形紧凑通栏排版：
 *   - 播放页简介区移除三连互动栏与合集卡片外框，选集/分段/章节/合集剧集切为利落 4vp 方角细描边；
 *   - 动态流、我的页、全部设置页、评论、相关推荐、搜索、历史/稍后再看/收藏夹/关注粉丝与 UP 空间单列列表采用无外框通栏 + 0.5vp 细分隔线顺滑接续；
 *   - 首页与动态多列网格（双列/三列）与收藏夹网格切为官方紧凑微圆角方形卡（6vp/4vp 利落方角 + 紧贴缝隙 + 零阴影）。
 */
import {
  CardCommentSpacingMetrics,
  COMMENT_SPACING_COMPACT,
  COMMENT_SPACING_RELAXED,
  COMMENT_SPACING_TIGHT,
  CommentCardSpacingMode,
  FlatCommentSpacingMetrics,
  PlayerCommentSpacingMetrics,
  normalizeCommentCardSpacing,
  resolveCardCommentSpacing,
  resolveFlatCommentSpacing,
  resolvePlayerCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';

export type PlayerInfoBoxStyle = 'card' | 'continuous';

export const PLAYER_INFO_BOX_CARD: PlayerInfoBoxStyle = 'card';
export const PLAYER_INFO_BOX_CONTINUOUS: PlayerInfoBoxStyle = 'continuous';
export const PLAYER_INFO_BOX_STYLE_DEFAULT: PlayerInfoBoxStyle = PLAYER_INFO_BOX_CARD;

export interface PlayerInfoBoxStyleOption {
  id: PlayerInfoBoxStyle;
  label: string;
  shortLabel: string;
  desc: string;
}

export const PLAYER_INFO_BOX_STYLE_OPTIONS: PlayerInfoBoxStyleOption[] = [
  {
    id: PLAYER_INFO_BOX_CARD,
    label: '圆角卡片式（默认）',
    shortLabel: '圆角卡片式',
    desc: '首页、动态、我的、设置、播放页简介/评论/推荐及个人中心列表以独立圆角卡片分隔呈现，保留原有留白与层次感'
  },
  {
    id: PLAYER_INFO_BOX_CONTINUOUS,
    label: '官方接续式',
    shortLabel: '官方接续式',
    desc: '全局统一对齐官方 App 方形接续风格：动态、我的、设置、播放页简介（三连/选集/分段/章节/合集）、评论与楼中楼、AI 总结、推荐与搜索切为通栏细线与紧凑方角'
  }
];

/** 播放页主评论区最终排版规格（融合展示样式 + 四档间距策略） */
export interface PlayerCommentBoxLayout {
  continuous: boolean;
  listPadH: number;
  listPadTop: number;
  listSpace: number;
  itemPadH: number;
  itemPadTop: number;
  itemPadBottom: number;
  itemRadius: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  sortBarPadH: number;
  sortBarBottomDivider: boolean;
  foldBarOuterPadH: number;
  foldBarOuterPadV: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  actionMinHeight: number;
  actionPadV: number;
}

/** 播放页简介区相关推荐与独立推荐页排版规格 */
export interface PlayerIntroRelatedLayout {
  continuous: boolean;
  listSpace: number;
  listOuterPadH: number;
  headerInnerPadH: number;
  headerBottomPad: number;
  showIntroBottomDivider: boolean;
  relatedRowFlat: boolean;
  relatedRowPadH: number;
  relatedRowPadV: number;
  relatedCoverRadius: number;
  multiColRowPadH: number;
  multiColRowPadV: number;
  multiColItemPadH: number;
}

/** 首页推荐 / 热门 / 排行 / 直播视频卡片与画布几何排版规格 */
export interface HomeFeedCardBoxLayout {
  continuous: boolean;
  outerPadH: number;
  gapX: number;
  gapY: number;
  cardRadius: number;
  coverTopRadius: number;
  coverBottomRadius: number;
  listPadH: number;
  listPadV: number;
  listTextGap: number;
  listRightPad: number;
  gridInfoPadH: number;
  gridInfoPadRight: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  showShadow: boolean;
  usesSurfaceBg: boolean;
  bangumiCoverRadius: number;
  heroBannerRadius: number;
}

/** 通用单列 / 多列视频列表页（搜索结果等）排版规格 */
export interface VideoListBoxLayout {
  continuous: boolean;
  listSpace: number;
  laneGutter: number;
  outerPadH: number;
  flatContinuous: boolean;
  flatPadH: number;
  flatPadV: number;
  headerPadH: number;
}

/** 直播间下半区弹幕聊天流排版规格 */
export interface LiveChatBoxLayout {
  continuous: boolean;
  listSpace: number;
  listPadH: number;
  listPadTop: number;
  rowPadH: number;
  rowPadV: number;
  rowRadius: number;
  showCardBg: boolean;
  showBottomDivider: boolean;
}

/** 动态详情 / 专栏详情兄弟主评论列表排版规格 */
export interface SiblingCommentBoxLayout {
  continuous: boolean;
  listSpace: number;
  itemPadH: number;
  itemPadTop: number;
  itemPadBottom: number;
  itemRadius: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  foldBarPadV: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  actionPadTop: number;
}

/** 归一化播放页信息区样式枚举，非法或缺失值回退默认 `'card'`。 */
export function normalizePlayerInfoBoxStyle(raw: string | undefined | null): PlayerInfoBoxStyle {
  if (raw === PLAYER_INFO_BOX_CONTINUOUS) {
    return PLAYER_INFO_BOX_CONTINUOUS;
  }
  return PLAYER_INFO_BOX_CARD;
}

/** 是否启用官方接续式信息区排版。 */
export function isContinuousPlayerInfoBox(raw: string | undefined | null): boolean {
  return normalizePlayerInfoBoxStyle(raw) === PLAYER_INFO_BOX_CONTINUOUS;
}

/** 设置行右侧简短状态文案。 */
export function playerInfoBoxStyleShortLabel(raw: string | undefined | null): string {
  return isContinuousPlayerInfoBox(raw) ? '官方接续式' : '圆角卡片式';
}

/** 面板与提示用完整样式标题。 */
export function playerInfoBoxStyleFullLabel(raw: string | undefined | null): string {
  return isContinuousPlayerInfoBox(raw) ? '官方接续式' : '圆角卡片式（默认）';
}

/** 切换样式后的轻提示文案。 */
export function playerInfoBoxStyleToastText(raw: string | undefined | null): string {
  return isContinuousPlayerInfoBox(raw)
    ? '已切换为全局官方接续式排版（首页、动态、我的、设置与播放页同步生效）'
    : '已恢复圆角卡片式排版';
}

/** 外层楼中楼摘要预览块样式规格（统一覆盖播放页、Story、动态详情与专栏详情四端） */
export interface SubReplyPreviewBoxStyle {
  continuous: boolean;
  /** 含预览子回复条目时的浅色容器圆角（card: 10 / 玻璃 12；continuous: 4 利落方角） */
  boxRadius: number;
  /** 单行「共 N 条回复」入口圆角（card: 8；continuous: 4） */
  entryRadius: number;
  /** 单行入口（非 UP 回复高亮时）是否去圆角卡片底框化为干净内联文字行 */
  entryFlatLink: boolean;
}

/**
 * 结算外层评论列表内嵌楼中楼摘要块（SubReplyPreviewCard）样式规格（#717）：
 * - `'card'` 模式 100% 保持原 10vp（Story 玻璃 12vp）圆角卡片与 8vp 单行胶囊入口；
 * - `'continuous'` 模式统一收紧为官方 4vp 利落方角摘要块（含 Story 玻璃态），无预览条时去卡片底框转为清爽内联入口。
 */
export function resolveSubReplyPreviewStyle(
  rawStyle: string | undefined | null,
  forceGlass: boolean
): SubReplyPreviewBoxStyle {
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      boxRadius: forceGlass ? 12 : 10,
      entryRadius: 8,
      entryFlatLink: false
    };
  }
  return {
    continuous: true,
    boxRadius: 4,
    entryRadius: 4,
    entryFlatLink: true
  };
}

/** 外层楼中楼摘要块圆角（兼容旧调用方，直接委托 `resolveSubReplyPreviewStyle`）。 */
export function resolveSubReplyPreviewRadius(
  rawStyle: string | undefined | null,
  forceGlass: boolean
): number {
  return resolveSubReplyPreviewStyle(rawStyle, forceGlass).boxRadius;
}

/** 评论内嵌配图缩略图圆角（card: 8vp；continuous: 4vp 利落方角）。 */
export function resolveCommentThumbRadius(rawStyle: string | undefined | null): number {
  return isContinuousPlayerInfoBox(rawStyle) ? 4 : 8;
}

/** 评论排序 / 筛选 / 轻操作芯片圆角（card: 999 胶囊；continuous: 4vp 利落方角）。 */
export function resolveCommentChipRadius(rawStyle: string | undefined | null): number {
  return isContinuousPlayerInfoBox(rawStyle) ? 4 : 999;
}

/** 楼中楼抽屉 / 对话链 / 评论浮层（播放页、Story、动态、专栏、消息）统一接续式排版规格 */
export interface SubReplySheetBoxLayout {
  continuous: boolean;
  listSpace: number;
  padH: number;
  padTop: number;
  padBottom: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  actionMinHeight: number;
  actionPadV: number;
  secondaryActionMinHeight: number;
  secondaryActionPadV: number;
  showBottomDivider: boolean;
  chipRadius: number;
  bannerRadius: number;
  bannerFullBleed: boolean;
  popupComposerTopRadius: number;
  imageThumbRadius: number;
}

/**
 * 结算楼中楼抽屉、查看对话链与评论浮层的统一排版规格（#717）：
 * - `'card'` 模式 100% 透传 `resolveFlatCommentSpacing` 原始数值，零漂移；
 * - `'continuous'` 模式清零 `listSpace` 并为每条回复/对话附加通栏 0.5vp 底部分隔线，
 *   左右内边距与主评论区严格对齐，排序/赞楼主/查看对话/折叠条与弹出回复栏同步切为官方紧凑方角。
 */
export function resolveSubReplySheetBoxLayout(
  rawStyle: string | undefined | null,
  rawSpacing: string | undefined | null,
  basePadH: number,
  baseListSpace: number,
  basePadTop: number,
  basePadBottom: number,
  baseAvatarSize: number,
  baseActionMinH: number = 38,
  baseActionPadV: number = 8
): SubReplySheetBoxLayout {
  const base: FlatCommentSpacingMetrics = resolveFlatCommentSpacing(
    rawSpacing,
    basePadH,
    baseListSpace,
    basePadTop,
    basePadBottom,
    baseAvatarSize,
    baseActionMinH,
    baseActionPadV
  );
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listSpace: base.listSpace,
      padH: base.padH,
      padTop: base.padTop,
      padBottom: base.padBottom,
      rowGap: base.rowGap,
      avatarSize: base.avatarSize,
      contentGap: base.contentGap,
      actionMinHeight: base.actionMinHeight,
      actionPadV: base.actionPadV,
      secondaryActionMinHeight: base.secondaryActionMinHeight,
      secondaryActionPadV: base.secondaryActionPadV,
      showBottomDivider: false,
      chipRadius: 999,
      bannerRadius: 12,
      bannerFullBleed: false,
      popupComposerTopRadius: 20,
      imageThumbRadius: 8
    };
  }

  const spMode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawSpacing);
  const safeBasePadH: number = Number.isFinite(basePadH) && basePadH >= 10 ? basePadH : 14;
  const stdPadH: number = Math.min(Math.max(12, safeBasePadH), 14);
  let padH: number = stdPadH;
  let padTop: number = 10;
  let padBottom: number = 8;
  if (spMode === COMMENT_SPACING_TIGHT) {
    padH = 10;
    padTop = 6;
    padBottom = 5;
  } else if (spMode === COMMENT_SPACING_COMPACT) {
    padH = 12;
    padTop = 8;
    padBottom = 6;
  } else if (spMode === COMMENT_SPACING_RELAXED) {
    padH = Math.max(stdPadH + 2, 16);
    padTop = 13;
    padBottom = 11;
  }

  return {
    continuous: true,
    listSpace: 0,
    padH: padH,
    padTop: padTop,
    padBottom: padBottom,
    rowGap: base.rowGap,
    avatarSize: base.avatarSize,
    contentGap: base.contentGap,
    actionMinHeight: base.actionMinHeight,
    actionPadV: base.actionPadV,
    secondaryActionMinHeight: base.secondaryActionMinHeight,
    secondaryActionPadV: base.secondaryActionPadV,
    showBottomDivider: true,
    chipRadius: 4,
    bannerRadius: 4,
    bannerFullBleed: true,
    popupComposerTopRadius: 8,
    imageThumbRadius: 4
  };
}

/** 楼中楼卡片模式下沉浸光感玻璃卡片布局（仅非接续式且评论区光感生效时启用） */
export interface SubReplyGlassCardLayout {
  enabled: boolean;
  listPadH: number;
  rowPadH: number;
  radius: number;
}

/**
 * 结算楼中楼沉浸光感卡片布局：
 * - 官方接续式（continuous）或评论区光感关闭时保持原扁平通栏行（零额外改动）；
 * - 圆角卡片式且评论区沉浸光感生效时，将每条回复包成与主评论区一致的圆角玻璃卡片：
 *   列表外侧留白 + 卡片内边距之和与表头/排序栏的水平内边距对齐，圆角复用主评论区卡片档位。
 */
export function resolveSubReplyGlassCardLayout(
  rawStyle: string | undefined | null,
  rawSpacing: string | undefined | null,
  glassActive: boolean,
  basePadH: number = 18
): SubReplyGlassCardLayout {
  const safePadH: number = Number.isFinite(basePadH) && basePadH >= 8 ? basePadH : 18;
  if (!glassActive || isContinuousPlayerInfoBox(rawStyle)) {
    return { enabled: false, listPadH: 0, rowPadH: safePadH, radius: 0 };
  }
  const listPadH: number = Math.min(10, Math.max(6, safePadH - 8));
  const rowPadH: number = Math.max(8, safePadH - listPadH);
  const radius: number = resolvePlayerCommentSpacing(rawSpacing, false, false, 14).cardRadius;
  return { enabled: true, listPadH: listPadH, rowPadH: rowPadH, radius: radius };
}

/** 结算楼中楼顶栏、排序栏与楼主原评块在官方接续式下的对齐水平内边距。 */
export function resolveSubReplyHeaderPadH(
  rawStyle: string | undefined | null,
  rawSpacing: string | undefined | null,
  baseHorizontalPad: number = 16
): number {
  return resolveSubReplySheetBoxLayout(
    rawStyle,
    rawSpacing,
    baseHorizontalPad,
    8,
    6,
    4,
    32
  ).padH;
}

/** 播放页主信息面板默认顶部圆角常量（vp）：0vp 平直边界，与直播间页及短视频全宽贴边评论抽屉统一（#751 x #803） */
export const PLAYER_INFO_PANEL_TOP_RADIUS_VP: number = 0;

/** 楼中楼半模态宿主外框圆角与拖拽条规格 */
export interface SubReplySheetChromePolicy {
  continuous: boolean;
  overrideRadius: boolean;
  topRadiusVp: number;
  showDragBar: boolean;
  suppressSideBorder: boolean;
  headerPadTop: number;
}

/**
 * 判断短视频（Story）评论抽屉当前是否处于全宽贴边态（需与长视频播放页/直播间统一采用 0vp 直角顶边）：
 * - 常规直板机、阔折叠/小折叠竖屏（`viewportW < 600vp`）及宽屏/平板铺满态（`expandedFull === true`，宽度铺满整屏）：
 *   评论抽屉横向贴齐屏幕左右边缘并直接承接上方视频舞台，返回 `true`；
 * - 折叠屏大内屏 / 平板半开限宽悬浮态（`viewportW >= 600vp && !expandedFull`，`opts.width <= 600vp` 居中悬浮）：
 *   两侧悬空于背景之上，返回 `false` 保留克制圆角浮层观感。
 */
export function resolveStoryCommentSheetFullWidthDocked(
  viewportWidthVp: number,
  expandedFull: boolean,
  wideBreakpointVp: number = 600
): boolean {
  if (expandedFull) {
    return true;
  }
  const safeW: number = Number.isFinite(viewportWidthVp) && viewportWidthVp > 0 ? viewportWidthVp : 390;
  const safeBp: number = Number.isFinite(wideBreakpointVp) && wideBreakpointVp > 0 ? wideBreakpointVp : 600;
  return safeW < safeBp;
}

/**
 * 结算楼中楼/评论半模态宿主外框策略（#717 x #751 x #803）：
 * - 宽屏侧栏抽屉（`isSideSheet`）：保持无圆角与隐藏拖拽条；
 * - 视频下方全宽贴合评论/楼中楼抽屉（`isBelowVideoFlush`，覆盖长视频播放页竖屏 16:9 下方楼中楼与 Story 短视频全宽贴边评论抽屉）：
 *   无论默认「圆角卡片式」或「官方接续式」，均与 `#751` 长视频主信息面板 / 直播间统一为 `0vp` 直角顶边 + 隐藏拖拽条 + 去左右边框，
 *   彻底消除「长视频直角边 vs 短视频/楼中楼大圆角」割裂；
 * - 非视频下方贴合的通用底部弹窗（动态详情 / 专栏详情 / 动态页内联评论 / 消息 / 宽屏限宽悬浮弹窗）：
 *   `'card'` 保留系统柔和圆角与拖拽条，`'continuous'` 收紧为 `8vp` 利落微圆角顶边。
 */
// 半屏卡片独立悬浮。仅展开态或官方接续式与视频齐边。
export function shouldFlushStoryCommentSheet(
  style: string | undefined | null, fullWidth: boolean, expanded: boolean
): boolean {
  return fullWidth && (expanded || isContinuousPlayerInfoBox(style));
}

export function resolveSubReplySheetChrome(
  rawStyle: string | undefined | null,
  isBelowVideoFlush: boolean,
  isSideSheet: boolean
): SubReplySheetChromePolicy {
  const continuous: boolean = isContinuousPlayerInfoBox(rawStyle);
  if (isSideSheet) {
    return {
      continuous: continuous,
      overrideRadius: false,
      topRadiusVp: 0,
      showDragBar: false,
      suppressSideBorder: false,
      headerPadTop: 16
    };
  }
  if (isBelowVideoFlush) {
    return {
      continuous: continuous,
      overrideRadius: true,
      topRadiusVp: PLAYER_INFO_PANEL_TOP_RADIUS_VP,
      showDragBar: false,
      suppressSideBorder: true,
      headerPadTop: 12
    };
  }
  if (!continuous) {
    return {
      continuous: false,
      overrideRadius: false,
      topRadiusVp: 24,
      showDragBar: true,
      suppressSideBorder: false,
      headerPadTop: 20
    };
  }
  return {
    continuous: true,
    overrideRadius: true,
    topRadiusVp: 8,
    showDragBar: true,
    suppressSideBorder: false,
    headerPadTop: 16
  };
}

/** 播放页 AI 总结 Tab（总结卡片 / 大纲章节 / 字幕时间节点）布局规格 */
export interface PlayerAiTabBoxLayout {
  continuous: boolean;
  outerPadH: number;
  sectionSpace: number;
  sectionPadH: number;
  sectionPadV: number;
  cardRadius: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  chipRadius: number;
  timeBadgeRadius: number;
}

/**
 * 结算播放页 AI 总结 Tab 布局规格（#717）：
 * - `'card'` 模式 100% 保持原 16vp 圆角独立卡片与 12vp 分区间隔；
 * - `'continuous'` 模式切为通栏 0 圆角分区 + 0.5vp 底部分隔线 + 4vp 时间标签与操作按钮，与同页简介/评论 Tab 彻底统一。
 */
export function resolvePlayerAiTabBoxLayout(
  rawStyle: string | undefined | null,
  basePagePad: number = 14
): PlayerAiTabBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      outerPadH: safePad,
      sectionSpace: 12,
      sectionPadH: 14,
      sectionPadV: 14,
      cardRadius: 16,
      showCardChrome: true,
      showBottomDivider: false,
      chipRadius: 999,
      timeBadgeRadius: 8
    };
  }
  return {
    continuous: true,
    outerPadH: 0,
    sectionSpace: 0,
    sectionPadH: safePad,
    sectionPadV: 13,
    cardRadius: 0,
    showCardChrome: false,
    showBottomDivider: true,
    chipRadius: 4,
    timeBadgeRadius: 4
  };
}

/**
 * 播放页信息面板容器是否采用亮面连续表面底色（pal.surface）：
 * - 仅在「官方接续式 + 浅色主题」返回 true，使浅色播放页信息区呈官方一致的通透纯白连续底色；
 * - 深色模式（含 AMOLED 纯黑）与默认圆角卡片模式保持 pal.bg，守住纯黑省电与旧卡片对比度。
 */
export function resolvePlayerPanelUsesSurfaceBg(
  rawStyle: string | undefined | null,
  themeDark: boolean
): boolean {
  return isContinuousPlayerInfoBox(rawStyle) && !themeDark;
}

/** 播放页主信息面板（视频下方简介 / 评论 / 推荐 / AI / 离线列表区）外框顶边形态策略 */
export interface PlayerInfoPanelShellChrome {
  /** 面板顶部圆角（vp）：关闭顶部圆角开关时为 0vp 平直边界，开启后在非宽屏/非收起态为 14vp 顶部圆角（#751 x #774） */
  topRadiusVp: number;
  /** 外层宿主是否需要黑色凹角垫底（仅顶角存在圆角切角且未处于纯 GPU 拖拽合成态时需 #000000 补角） */
  useBlackCornerBackdrop: boolean;
}

/** 播放页主信息面板开启顶部圆角开关时的圆角半径（vp），与历史版本视觉 1:1 对齐（#774） */
export const PLAYER_INFO_PANEL_TOP_RADIUS_ROUNDED_VP: number = 14;

/** 播放页信息面板顶部圆角开关默认值（默认关闭，保持 #751 平直边界与直播页一致；开启恢复 14vp 顶部圆角） */
export const PLAYER_PANEL_TOP_ROUNDED_DEFAULT: boolean = false;

/** 归一化「视频详情页信息面板顶部圆角」开关值，缺失或异常值回退默认 false。 */
export function normalizePlayerPanelTopRounded(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_PANEL_TOP_ROUNDED_DEFAULT;
}

/** 生成设置页「详情页信息面板顶部圆角」开关说明文案（简版 / 完整版）。 */
export function formatPlayerPanelTopRoundedSubtitle(simple: boolean): string {
  return simple
    ? '开启后在视频与下方简介/发弹幕面板交界两侧恢复 14vp 顶部圆角（默认关闭，保持与直播页一致的平直交界）'
    : '开启后在非宽屏分栏的普通视频详情页中，于「简介 / 发弹幕」所在信息面板顶边左右两角恢复 14vp 倒圆角衔接黑色视频区（默认关闭，保持与直播页一致的平直交界；全屏、大屏左右分栏与视频收起态自动保持直角）';
}

/** 生成播放工具箱内「信息面板顶部圆角」快捷胶囊状态文案。 */
export function formatPlayerPanelTopRoundedStatusLabel(enabled: boolean): string {
  return enabled ? '已开启（14vp）' : '已关闭（平直）';
}

/** 生成切换「详情页信息面板顶部圆角」后的轻提示文案。 */
export function formatPlayerPanelTopRoundedToast(enabled: boolean): string {
  return enabled
    ? '已开启视频详情页信息面板顶部圆角'
    : '已关闭顶部圆角，恢复平直交界';
}

/**
 * 结算视频播放页下方主信息面板外框顶边圆角与外层垫底策略（#751 x #774）：
 * - 开关关闭（默认 `PLAYER_PANEL_TOP_ROUNDED_DEFAULT = false`）时，与直播间页（LivePlayerPage）统一为 0vp 平直边界
 *   并取消外层 `#000000` 凹角垫底，零重绘开销；
 * - 开关开启（`topRoundedOn = true`）时，在垂直堆叠于黑色视频舞台下方的详情页信息面板（兼容圆角卡片式与官方接续式、
 *   竖屏放大与横屏进 Story 拉手、无拉手番剧/离线与折叠屏下方双栏）恢复 14vp 顶部左右倒圆角：
 *   - 平板/三折叠/PC 左右分栏（`isWideSplit = true`）贴顶状态栏，强制保持 0vp 直角防顶栏露黑角；
 *   - 视频完全收起成 48vp 紧凑深色顶栏的静置态（`videoCollapsedSettled = true`）保持 0vp 直角贴合细分隔线；
 *   - 纯 GPU 拖拽合成态（`stageGpuCompositing = true`，竖屏放大或评论区收起拖拽/惯性过渡）保持 14vp 圆角但外层宿主透明，
 *     避免 translate 滑过 `zIndex: 1` 视频舞台时遮挡画面；静置非合成态由外层 `#000000` 凹角垫底无缝衔接视频区。
 */
export function resolvePlayerInfoPanelShellChrome(
  _rawStyle: string | undefined | null,
  _hasTopHandle: boolean,
  stageGpuCompositing: boolean,
  topRoundedOn: boolean = PLAYER_PANEL_TOP_ROUNDED_DEFAULT,
  isWideSplit: boolean = false,
  videoCollapsedSettled: boolean = false
): PlayerInfoPanelShellChrome {
  if (!normalizePlayerPanelTopRounded(topRoundedOn) || isWideSplit || videoCollapsedSettled) {
    return {
      topRadiusVp: PLAYER_INFO_PANEL_TOP_RADIUS_VP,
      useBlackCornerBackdrop: false
    };
  }
  return {
    topRadiusVp: PLAYER_INFO_PANEL_TOP_RADIUS_ROUNDED_VP,
    useBlackCornerBackdrop: !stageGpuCompositing
  };
}

/**
 * 结算播放页主评论区最终布局指标（正交叠加展示样式 + 四档间距密度）：
 * - `'card'` 模式 100% 透传 `resolvePlayerCommentSpacing` 原始数值，零漂移；
 * - `'continuous'` 模式清零列表外侧边距与卡片间距，切换为通栏 0 圆角 + 0.5vp 底部分隔线，
 *   并按 `tight / compact / standard / relaxed` 保持单调递增的内边距与安全触控热区（>= 30vp）。
 */
export function resolvePlayerCommentBoxLayout(
  rawStyle: string | undefined | null,
  rawSpacing: string | undefined | null,
  isCompactSplit: boolean,
  isCompactLayout: boolean,
  basePagePad: number = 14
): PlayerCommentBoxLayout {
  const base: PlayerCommentSpacingMetrics = resolvePlayerCommentSpacing(
    rawSpacing,
    isCompactSplit,
    isCompactLayout,
    basePagePad
  );
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listPadH: base.listPadH,
      listPadTop: base.listPadTop,
      listSpace: base.listSpace,
      itemPadH: base.cardPadH,
      itemPadTop: base.cardPadTop,
      itemPadBottom: base.cardPadBottom,
      itemRadius: base.cardRadius,
      showCardChrome: true,
      showBottomDivider: false,
      sortBarPadH: base.listPadH,
      sortBarBottomDivider: false,
      foldBarOuterPadH: 0,
      foldBarOuterPadV: 0,
      rowGap: base.rowGap,
      avatarSize: base.avatarSize,
      contentGap: base.contentGap,
      actionMinHeight: base.actionMinHeight,
      actionPadV: base.actionPadV
    };
  }

  const spMode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawSpacing);
  const safePagePad: number = Number.isFinite(basePagePad) && basePagePad > 0 ? basePagePad : 14;
  let itemPadH: number = isCompactSplit ? 10 : safePagePad;
  let itemPadTop: number = isCompactLayout ? 9 : 12;
  let itemPadBottom: number = isCompactLayout ? 8 : 11;
  if (spMode === COMMENT_SPACING_TIGHT) {
    itemPadH = isCompactSplit ? 8 : 10;
    itemPadTop = isCompactLayout ? 6 : 7;
    itemPadBottom = isCompactLayout ? 5 : 6;
  } else if (spMode === COMMENT_SPACING_COMPACT) {
    itemPadH = isCompactSplit ? 9 : 12;
    itemPadTop = isCompactLayout ? 7 : 9;
    itemPadBottom = isCompactLayout ? 6 : 8;
  } else if (spMode === COMMENT_SPACING_RELAXED) {
    itemPadH = isCompactSplit ? 12 : (safePagePad + 2);
    itemPadTop = isCompactLayout ? 11 : 15;
    itemPadBottom = isCompactLayout ? 10 : 14;
  }

  return {
    continuous: true,
    listPadH: 0,
    listPadTop: 0,
    listSpace: 0,
    itemPadH: itemPadH,
    itemPadTop: itemPadTop,
    itemPadBottom: itemPadBottom,
    itemRadius: 0,
    showCardChrome: false,
    showBottomDivider: true,
    sortBarPadH: itemPadH,
    sortBarBottomDivider: true,
    foldBarOuterPadH: itemPadH,
    foldBarOuterPadV: spMode === COMMENT_SPACING_TIGHT ? 4 : 6,
    rowGap: base.rowGap,
    avatarSize: base.avatarSize,
    contentGap: base.contentGap,
    actionMinHeight: base.actionMinHeight,
    actionPadV: base.actionPadV
  };
}

/**
 * 结算播放页简介区相关推荐与独立推荐页布局指标：
 * - `'card'` 模式保持原 `space: 10` + 列表外边距 + 独立圆角视频卡片；
 * - `'continuous'` 模式切为通栏零间距列表：简介头部保留内缩并附全宽 0.5vp 底线，单列相关推荐改为通栏无框接续行，
 *   大屏多列相关推荐网格自动保留行内外安全边距防贴边碰撞。
 */
export function resolvePlayerIntroRelatedLayout(
  rawStyle: string | undefined | null,
  isCompactSplit: boolean,
  baseHorizontalPad: number = 14
): PlayerIntroRelatedLayout {
  const safePad: number = Number.isFinite(baseHorizontalPad) && baseHorizontalPad >= 8 ? baseHorizontalPad : 14;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listSpace: 10,
      listOuterPadH: safePad,
      headerInnerPadH: 0,
      headerBottomPad: 0,
      showIntroBottomDivider: false,
      relatedRowFlat: false,
      relatedRowPadH: 0,
      relatedRowPadV: 0,
      relatedCoverRadius: 12,
      multiColRowPadH: 0,
      multiColRowPadV: 0,
      multiColItemPadH: 0
    };
  }
  return {
    continuous: true,
    listSpace: 0,
    listOuterPadH: 0,
    headerInnerPadH: safePad,
    headerBottomPad: 8,
    showIntroBottomDivider: true,
    relatedRowFlat: true,
    relatedRowPadH: safePad,
    relatedRowPadV: isCompactSplit ? 8 : 10,
    relatedCoverRadius: 6,
    multiColRowPadH: safePad,
    multiColRowPadV: 0,
    multiColItemPadH: 4
  };
}

/**
 * 结算首页推荐 / 热门 / 排行 / 直播的卡片壳体与网格外边距规格：
 * - `'card'` 模式 100% 透传原有圆角气泡卡片与边距参数，零像素漂移；
 * - `'continuous'` 模式对齐官方 App 方形接续视觉：
 *   - `list` 单列与 `large` 手机态采用通栏零边距 + 0vp 直角 + 0.5vp 底部分隔线无缝接续；
 *   - `grid2` / `grid3` 采用官方 6vp/5vp 紧贴缝隙、6vp/4vp 方形微圆角与封面底沿 0vp 直边无缝衔接标题区。
 */
export function resolveHomeFeedCardBoxLayout(
  rawStyle: string | undefined | null,
  layoutMode: string,
  winWidthVp: number,
  basePagePad: number = 14,
  listCols: number = 1,
  outerPadOverrideVp: number = -1
): HomeFeedCardBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const safeWinW: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  const isWide: boolean = safeWinW >= 600;
  const isList: boolean = layoutMode === 'list';
  const isLarge: boolean = layoutMode === 'large';
  const isGrid3: boolean = layoutMode === 'grid3';
  const multiColList: boolean = isList && listCols > 1;
  const hasOuterPadOverride: boolean = outerPadOverrideVp !== undefined &&
    outerPadOverrideVp !== null && Number.isFinite(outerPadOverrideVp) && outerPadOverrideVp >= 0;
  const overridePadH: number = hasOuterPadOverride ? Math.min(64, outerPadOverrideVp) : -1;

  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      outerPadH: hasOuterPadOverride ? overridePadH : safePad,
      gapX: isLarge ? 0 : (isGrid3 ? 7 : 10),
      gapY: isList ? 10 : (isLarge ? 12 : (isGrid3 ? 8 : 11)),
      cardRadius: isLarge ? 20 : (isGrid3 ? 12 : 16),
      coverTopRadius: isGrid3 ? 8 : 12,
      coverBottomRadius: isGrid3 ? 8 : 12,
      listPadH: 10,
      listPadV: 10,
      listTextGap: 10,
      listRightPad: 6,
      gridInfoPadH: isLarge ? 12 : (isGrid3 ? 6 : 9),
      gridInfoPadRight: isLarge ? 6 : (isGrid3 ? 2 : 4),
      showCardChrome: true,
      showBottomDivider: false,
      showShadow: true,
      usesSurfaceBg: false,
      bangumiCoverRadius: 12,
      heroBannerRadius: 20
    };
  }

  if (isList) {
    return {
      continuous: true,
      outerPadH: hasOuterPadOverride ? overridePadH : (multiColList ? Math.max(8, safePad - 4) : 0),
      gapX: multiColList ? 12 : 0,
      gapY: 0,
      cardRadius: 0,
      coverTopRadius: 6,
      coverBottomRadius: 6,
      listPadH: multiColList ? 4 : safePad,
      listPadV: 10,
      listTextGap: 10,
      listRightPad: multiColList ? 4 : safePad,
      gridInfoPadH: 8,
      gridInfoPadRight: 4,
      showCardChrome: false,
      showBottomDivider: true,
      showShadow: false,
      usesSurfaceBg: true,
      bangumiCoverRadius: 6,
      heroBannerRadius: 6
    };
  }

  if (isLarge) {
    return {
      continuous: true,
      outerPadH: hasOuterPadOverride ? overridePadH : (isWide ? safePad : 0),
      gapX: 0,
      gapY: 0,
      cardRadius: 0,
      coverTopRadius: 0,
      coverBottomRadius: 0,
      listPadH: safePad,
      listPadV: 10,
      listTextGap: 10,
      listRightPad: safePad,
      gridInfoPadH: 12,
      gridInfoPadRight: 6,
      showCardChrome: false,
      showBottomDivider: true,
      showShadow: false,
      usesSurfaceBg: true,
      bangumiCoverRadius: 6,
      heroBannerRadius: 6
    };
  }

  if (isGrid3) {
    return {
      continuous: true,
      outerPadH: hasOuterPadOverride ? overridePadH : (isWide ? 10 : 5),
      gapX: 5,
      gapY: 5,
      cardRadius: 4,
      coverTopRadius: 4,
      coverBottomRadius: 0,
      listPadH: safePad,
      listPadV: 10,
      listTextGap: 10,
      listRightPad: safePad,
      gridInfoPadH: 5,
      gridInfoPadRight: 2,
      showCardChrome: true,
      showBottomDivider: false,
      showShadow: false,
      usesSurfaceBg: false,
      bangumiCoverRadius: 6,
      heroBannerRadius: 6
    };
  }

  return {
    continuous: true,
    outerPadH: hasOuterPadOverride ? overridePadH : (isWide ? 10 : 6),
    gapX: 6,
    gapY: 6,
    cardRadius: 6,
    coverTopRadius: 6,
    coverBottomRadius: 0,
    listPadH: safePad,
    listPadV: 10,
    listTextGap: 10,
    listRightPad: safePad,
    gridInfoPadH: 8,
    gridInfoPadRight: 4,
    showCardChrome: true,
    showBottomDivider: false,
    showShadow: false,
    usesSurfaceBg: false,
    bangumiCoverRadius: 6,
    heroBannerRadius: 6
  };
}

/** 快捷查询首页画布左右外边距（供 HomeTabPage / HomeFeedCanvas 同步几何宽度）。 */
export function resolveHomeFeedOuterPadH(
  rawStyle: string | undefined | null,
  layoutMode: string,
  winWidthVp: number,
  basePagePad: number = 14,
  listCols: number = 1,
  outerPadOverrideVp: number = -1
): number {
  return resolveHomeFeedCardBoxLayout(
    rawStyle,
    layoutMode,
    winWidthVp,
    basePagePad,
    listCols,
    outerPadOverrideVp
  ).outerPadH;
}

/**
 * 结算通用单列/多列视频列表页（如搜索结果视频与直播流）的接续式布局规格：
 * - `'card'` 模式保持 `space: 10` 与页边距卡片；
 * - `'continuous'` 模式切为无间隔通栏 `0.5vp` 细线接续，多列宽屏保留安全列缝与外边距。
 */
export function resolveVideoListBoxLayout(
  rawStyle: string | undefined | null,
  lanes: number,
  basePagePad: number = 14
): VideoListBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const safeLanes: number = Number.isFinite(lanes) && lanes > 1 ? Math.floor(lanes) : 1;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listSpace: 10,
      laneGutter: 10,
      outerPadH: safePad,
      flatContinuous: false,
      flatPadH: 0,
      flatPadV: 0,
      headerPadH: 0
    };
  }
  if (safeLanes > 1) {
    return {
      continuous: true,
      listSpace: 0,
      laneGutter: 12,
      outerPadH: Math.max(8, safePad - 4),
      flatContinuous: true,
      flatPadH: 4,
      flatPadV: 10,
      headerPadH: 0
    };
  }
  return {
    continuous: true,
    listSpace: 0,
    laneGutter: 0,
    outerPadH: 0,
    flatContinuous: true,
    flatPadH: safePad,
    flatPadV: 10,
    headerPadH: safePad
  };
}

/**
 * 结算直播间实时弹幕聊天流布局指标：
 * - `'card'` 模式保留原圆角微卡片与 6vp 条目间隔；
 * - `'continuous'` 模式切为通栏零间隔接续流与轻细底线（选中某条弹幕仍高亮 accentSoft）。
 */
export function resolveLiveChatBoxLayout(
  rawStyle: string | undefined | null,
  isCompactSplit: boolean,
  basePagePad: number = 14,
  baseRowPadH: number = 9,
  baseRowPadV: number = 6
): LiveChatBoxLayout {
  const safePagePad: number = Number.isFinite(basePagePad) && basePagePad > 0 ? basePagePad : 14;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listSpace: 6,
      listPadH: safePagePad,
      listPadTop: 6,
      rowPadH: baseRowPadH,
      rowPadV: baseRowPadV,
      rowRadius: 8,
      showCardBg: true,
      showBottomDivider: false
    };
  }
  return {
    continuous: true,
    listSpace: 0,
    listPadH: 0,
    listPadTop: 0,
    rowPadH: isCompactSplit ? 10 : safePagePad,
    rowPadV: Math.max(6, baseRowPadV + 1),
    rowRadius: 0,
    showCardBg: false,
    showBottomDivider: true
  };
}

/**
 * 结算动态详情与专栏详情兄弟主评论区布局指标：
 * - `'card'` 模式 100% 保留 `resolveCardCommentSpacing` 卡片圆角、间距与边框；
 * - `'continuous'` 模式切为零间距、0 圆角、透明融入底色 + 0.5vp 底部分隔线的官方接续流。
 */
export function resolveSiblingCommentBoxLayout(
  rawStyle: string | undefined | null,
  rawSpacing: string | undefined | null,
  baseCardPad: number = 12,
  baseListSpace: number = 10,
  baseAvatarSize: number = 34,
  baseContentGap: number = 4
): SiblingCommentBoxLayout {
  const base: CardCommentSpacingMetrics = resolveCardCommentSpacing(
    rawSpacing,
    baseCardPad,
    baseListSpace,
    baseAvatarSize,
    baseContentGap
  );
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      listSpace: base.listSpace,
      itemPadH: base.cardPadH,
      itemPadTop: base.cardPadTop,
      itemPadBottom: base.cardPadBottom,
      itemRadius: base.cardRadius,
      showCardChrome: true,
      showBottomDivider: false,
      foldBarPadV: 0,
      rowGap: base.rowGap,
      avatarSize: base.avatarSize,
      contentGap: base.contentGap,
      actionPadTop: base.actionPadTop
    };
  }
  return {
    continuous: true,
    listSpace: 0,
    itemPadH: 2,
    itemPadTop: base.cardPadTop,
    itemPadBottom: base.cardPadBottom,
    itemRadius: 0,
    showCardChrome: false,
    showBottomDivider: true,
    foldBarPadV: 6,
    rowGap: base.rowGap,
    avatarSize: base.avatarSize,
    contentGap: base.contentGap,
    actionPadTop: base.actionPadTop
  };
}

/** 播放页简介区内部区块（三连互动栏 / 选集 / 视频分段 / 视频章节 / 合集 / BGM / 联合投稿 / 标签）样式规格 */
export interface PlayerIntroSectionStyle {
  continuous: boolean;
  /** 三连互动栏是否去除圆角卡片底框 */
  actionBarFlat: boolean;
  actionBarRadius: number;
  actionBarTileRadius: number;
  actionBarBottomDivider: boolean;
  /** 选集 / 分段 / 章节 / 合集等区块是否使用底部分隔细线衔接 */
  sectionBottomDivider: boolean;
  /** 分 P 选集、视频分段与纯文字章节项圆角与透明描边模式 */
  chipRadius: number;
  chipTransparentBg: boolean;
  chipBorderWidth: number;
  chipActiveBorderWidth: number;
  /** 缩略图视频章节卡片规格 */
  chapterCardRadius: number;
  chapterCoverRadius: number;
  chapterCardPad: number;
  /** 合集/番剧外层大卡片与精简横条是否去框扁平化 */
  seasonCardFlat: boolean;
  seasonCardRadius: number;
  seasonCompactRadius: number;
  seasonCardPad: number;
  seasonEpRadius: number;
  seasonEpTextRadius: number;
  /** 发现视频音乐条与联合投稿创作者条规格 */
  bgmBarFlat: boolean;
  bgmBarRadius: number;
  bgmCoverRadius: number;
  staffCardRadius: number;
  staffCardTransparentBg: boolean;
  /** UP 主合集·系列标签与视频标签圆角 */
  tagPillRadius: number;
  collectionPillRadius: number;
}

/**
 * 结算播放页简介区子模块展示规格（#606）：
 * - `'card'` 模式 100% 透传原有圆角卡片底框与胶囊圆角；
 * - `'continuous'` 模式去除三连栏、合集与 BGM 的圆角卡片底框，并将选集/分段/章节/合集剧集切为官方 4vp 利落方角细描边。
 */
export function resolvePlayerIntroSectionStyle(
  rawStyle: string | undefined | null
): PlayerIntroSectionStyle {
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      actionBarFlat: false,
      actionBarRadius: 16,
      actionBarTileRadius: 12,
      actionBarBottomDivider: false,
      sectionBottomDivider: false,
      chipRadius: 12,
      chipTransparentBg: false,
      chipBorderWidth: 0,
      chipActiveBorderWidth: 1,
      chapterCardRadius: 12,
      chapterCoverRadius: 8,
      chapterCardPad: 6,
      seasonCardFlat: false,
      seasonCardRadius: 16,
      seasonCompactRadius: 12,
      seasonCardPad: 12,
      seasonEpRadius: 12,
      seasonEpTextRadius: 8,
      bgmBarFlat: false,
      bgmBarRadius: 12,
      bgmCoverRadius: 8,
      staffCardRadius: 12,
      staffCardTransparentBg: false,
      tagPillRadius: 999,
      collectionPillRadius: 999
    };
  }
  return {
    continuous: true,
    actionBarFlat: true,
    actionBarRadius: 0,
    actionBarTileRadius: 6,
    actionBarBottomDivider: true,
    sectionBottomDivider: true,
    chipRadius: 4,
    chipTransparentBg: true,
    chipBorderWidth: 0.75,
    chipActiveBorderWidth: 1,
    chapterCardRadius: 4,
    chapterCoverRadius: 4,
    chapterCardPad: 4,
    seasonCardFlat: true,
    seasonCardRadius: 0,
    seasonCompactRadius: 0,
    seasonCardPad: 0,
    seasonEpRadius: 4,
    seasonEpTextRadius: 4,
    bgmBarFlat: true,
    bgmBarRadius: 0,
    bgmCoverRadius: 4,
    staffCardRadius: 4,
    staffCardTransparentBg: true,
    tagPillRadius: 4,
    collectionPillRadius: 4
  };
}

/** 动态流（主动态页、动态卡片、直播横条与骨架屏）布局规格 */
export interface DynamicFeedBoxLayout {
  continuous: boolean;
  outerPadH: number;
  colGap: number;
  rowGap: number;
  cardRadius: number;
  mediaRadius: number;
  repostRadius: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  showShadow: boolean;
  usesSurfaceBg: boolean;
  liveBannerFlat: boolean;
  liveStripCardRadius: number;
}

/**
 * 结算动态流画布与动态卡片布局规格（#606）：
 * - `'card'` 模式保持既有页边距、瀑布流间距与圆角卡片阴影；
 * - `'continuous'` 模式：
 *   - 单列 `large` / `list` 在手机屏采用全宽通栏 0 圆角 + 0.5vp 底部分隔线顺滑接续（大屏 `large` 保留居中限宽）；
 *   - 多列 `list` 保持安全列缝与零纵向间隔细线接续；
 *   - 多列 `grid2` / `grid3` 切为 6vp/4vp 紧凑方角卡片、缩紧缝隙并关闭阴影。
 */
export function resolveDynamicFeedBoxLayout(
  rawStyle: string | undefined | null,
  layoutMode: string,
  winWidthVp: number,
  basePagePad: number = 14,
  cols: number = 1,
  cardWidthVp: number = 362
): DynamicFeedBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const safeWinW: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  const safeCols: number = Number.isFinite(cols) && cols > 1 ? Math.floor(cols) : 1;
  const safeCardW: number = Number.isFinite(cardWidthVp) && cardWidthVp > 0 ? cardWidthVp : 362;
  const isDense: boolean = layoutMode !== 'large' && layoutMode !== 'list' && safeCardW < 155;
  const isLarge: boolean = layoutMode === 'large';
  const isList: boolean = layoutMode === 'list';
  const isGrid3: boolean = layoutMode === 'grid3';
  const isWide: boolean = safeWinW >= 600;
  const isLargeCapped: boolean = isLarge && safeWinW >= 680;

  if (!isContinuousPlayerInfoBox(rawStyle)) {
    const colGap: number = isGrid3 ? (safeCardW < 155 ? 6 : 8) : (layoutMode === 'grid2' ? (safeCardW < 220 ? 8 : 10) : 10);
    const rowGap: number = isGrid3 ? (safeCardW < 155 ? 6 : 8) : (isList ? 8 : (layoutMode === 'grid2' ? (safeCardW < 220 ? 8 : 10) : 10));
    return {
      continuous: false,
      outerPadH: safePad,
      colGap: colGap,
      rowGap: rowGap,
      cardRadius: isDense ? 12 : 16,
      mediaRadius: 12,
      repostRadius: isDense ? 8 : 12,
      showCardChrome: true,
      showBottomDivider: false,
      showShadow: true,
      usesSurfaceBg: false,
      liveBannerFlat: false,
      liveStripCardRadius: 12
    };
  }

  if (isLarge) {
    return {
      continuous: true,
      outerPadH: isLargeCapped ? safePad : 0,
      colGap: 0,
      rowGap: 0,
      cardRadius: 0,
      mediaRadius: 6,
      repostRadius: 4,
      showCardChrome: false,
      showBottomDivider: true,
      showShadow: false,
      usesSurfaceBg: true,
      liveBannerFlat: !isLargeCapped,
      liveStripCardRadius: 6
    };
  }

  if (isList) {
    const multiColList: boolean = safeCols > 1;
    return {
      continuous: true,
      outerPadH: multiColList ? Math.max(8, safePad - 4) : 0,
      colGap: multiColList ? 12 : 0,
      rowGap: 0,
      cardRadius: 0,
      mediaRadius: 6,
      repostRadius: 4,
      showCardChrome: false,
      showBottomDivider: true,
      showShadow: false,
      usesSurfaceBg: true,
      liveBannerFlat: !multiColList,
      liveStripCardRadius: 6
    };
  }

  if (isGrid3) {
    return {
      continuous: true,
      outerPadH: isWide ? 10 : 5,
      colGap: 5,
      rowGap: 5,
      cardRadius: 4,
      mediaRadius: 4,
      repostRadius: 4,
      showCardChrome: true,
      showBottomDivider: false,
      showShadow: false,
      usesSurfaceBg: false,
      liveBannerFlat: false,
      liveStripCardRadius: 6
    };
  }

  return {
    continuous: true,
    outerPadH: isWide ? 10 : 6,
    colGap: 6,
    rowGap: 6,
    cardRadius: 6,
    mediaRadius: 4,
    repostRadius: 4,
    showCardChrome: true,
    showBottomDivider: false,
    showShadow: false,
    usesSurfaceBg: false,
    liveBannerFlat: false,
    liveStripCardRadius: 6
  };
}

/** 全站设置页（设置主页与全部 20 个二级设置页）分组容器布局规格 */
export interface SettingsBoxLayout {
  continuous: boolean;
  outerPadH: number;
  groupRadius: number;
  innerCardRadius: number;
  fullBleedHairline: boolean;
  groupTitlePadLeft: number;
  groupTitlePadRight: number;
  footnotePadH: number;
  showShadow: boolean;
  groupGap: number;
}

/**
 * 结算设置页与全部设置子页分组容器规格（#606）：
 * - `'card'` 模式保持 `Tokens.rLg` (18vp) 圆角分组卡片、页边距与投影；
 * - `'continuous'` 模式在手机态切为全宽通栏 0 圆角分组带 + 上下 0.5vp 细线 + 零阴影（平板居中限宽态收紧为 6vp 利落方角 + 四边 0.5vp 细线）。
 */
export function resolveSettingsBoxLayout(
  rawStyle: string | undefined | null,
  winWidthVp: number,
  basePagePad: number = 14,
  readingMaxWidth: number = 0
): SettingsBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const constrained: boolean = Number.isFinite(readingMaxWidth) && readingMaxWidth > 0 && winWidthVp > readingMaxWidth + 24;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      outerPadH: safePad,
      groupRadius: 18,
      innerCardRadius: 16,
      fullBleedHairline: false,
      groupTitlePadLeft: 6,
      groupTitlePadRight: 0,
      footnotePadH: 6,
      showShadow: true,
      groupGap: 9
    };
  }
  if (constrained) {
    return {
      continuous: true,
      outerPadH: safePad,
      groupRadius: 6,
      innerCardRadius: 6,
      fullBleedHairline: false,
      groupTitlePadLeft: 6,
      groupTitlePadRight: 0,
      footnotePadH: 6,
      showShadow: false,
      groupGap: 8
    };
  }
  return {
    continuous: true,
    outerPadH: 0,
    groupRadius: 0,
    innerCardRadius: 6,
    fullBleedHairline: true,
    groupTitlePadLeft: safePad,
    groupTitlePadRight: safePad,
    footnotePadH: safePad,
    showShadow: false,
    groupGap: 8
  };
}

/** 「我的」页（抬头资料、快捷入口与内容模块）全局接续式布局规格 */
export interface MinePageBoxLayout {
  continuous: boolean;
  outerPadH: number;
  sectionSpace: number;
  usesSurfaceBg: boolean;
  profileFlat: boolean;
  profileRadius: number;
  profilePadH: number;
  profilePadV: number;
  shortcutGridFlat: boolean;
  shortcutTileRadius: number;
  shortcutRowGap: number;
  shortcutColGap: number;
  showShadow: boolean;
  sectionHeaderPadH: number;
  sectionBottomDivider: boolean;
  scrollEdgePadH: number;
  coverRadius: number;
  folderTabRadius: number;
  emptyCardFlat: boolean;
  emptyCardRadius: number;
  textCardFlat: boolean;
  textCardRadius: number;
}

/**
 * 结算「我的」页全局布局规格（#606）：
 * - `'card'` 模式 100% 保持原圆角抬头卡、Bento 悬浮圆角卡片与模块大圆角封面；
 * - `'continuous'` 模式统一为官方连续表层：通栏抬头 + 细线无卡快捷格 + 0.5vp 模块分隔线 + 6vp 方角封面。
 */
export function resolveMinePageBoxLayout(
  rawStyle: string | undefined | null,
  winWidthVp: number,
  basePagePad: number = 14,
  isWideBento: boolean = false
): MinePageBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const safeWinW: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  const isWideMax: boolean = safeWinW >= 1080;

  if (!isContinuousPlayerInfoBox(rawStyle)) {
    const gap: number = isWideBento ? 10 : 9;
    return {
      continuous: false,
      outerPadH: safePad,
      sectionSpace: 12,
      usesSurfaceBg: false,
      profileFlat: false,
      profileRadius: 18,
      profilePadH: 14,
      profilePadV: 12,
      shortcutGridFlat: false,
      shortcutTileRadius: 16,
      shortcutRowGap: gap,
      shortcutColGap: gap,
      showShadow: true,
      sectionHeaderPadH: 0,
      sectionBottomDivider: false,
      scrollEdgePadH: 0,
      coverRadius: 12,
      folderTabRadius: 8,
      emptyCardFlat: false,
      emptyCardRadius: 16,
      textCardFlat: false,
      textCardRadius: 16
    };
  }

  return {
    continuous: true,
    outerPadH: isWideMax ? safePad : 0,
    sectionSpace: 0,
    usesSurfaceBg: true,
    profileFlat: true,
    profileRadius: 0,
    profilePadH: isWideMax ? 0 : safePad,
    profilePadV: 14,
    shortcutGridFlat: true,
    shortcutTileRadius: 0,
    shortcutRowGap: 0,
    shortcutColGap: 0,
    showShadow: false,
    sectionHeaderPadH: isWideMax ? 0 : safePad,
    sectionBottomDivider: true,
    scrollEdgePadH: isWideMax ? 0 : safePad,
    coverRadius: 6,
    folderTabRadius: 4,
    emptyCardFlat: true,
    emptyCardRadius: 0,
    textCardFlat: true,
    textCardRadius: 6
  };
}

/** 通用多列紧凑卡片网格（如收藏夹网格）与详情正文卡布局规格 */
export interface CompactGridCardBoxLayout {
  continuous: boolean;
  outerPadH: number;
  gutter: number;
  listSpace: number;
  cardRadius: number;
  coverRadius: number;
  showShadow: boolean;
}

export function resolveCompactGridCardBoxLayout(
  rawStyle: string | undefined | null,
  winWidthVp: number,
  basePagePad: number = 14
): CompactGridCardBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const safeWinW: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      outerPadH: safePad,
      gutter: 10,
      listSpace: 10,
      cardRadius: 16,
      coverRadius: 12,
      showShadow: true
    };
  }
  return {
    continuous: true,
    outerPadH: safeWinW >= 600 ? 10 : 6,
    gutter: 6,
    listSpace: 6,
    cardRadius: 6,
    coverRadius: 4,
    showShadow: false
  };
}

/** 动态详情 / 专栏详情正文主卡与外层容器布局规格 */
export interface DetailBodyBoxLayout {
  continuous: boolean;
  outerPadH: number;
  bodyPadH: number;
  bodyRadius: number;
  mediaRadius: number;
  repostRadius: number;
  showCardChrome: boolean;
  showBottomDivider: boolean;
  usesSurfaceBg: boolean;
}

export function resolveDetailBodyBoxLayout(
  rawStyle: string | undefined | null,
  winWidthVp: number,
  basePagePad: number = 14,
  readingMaxWidth: number = 0
): DetailBodyBoxLayout {
  const safePad: number = Number.isFinite(basePagePad) && basePagePad >= 8 ? basePagePad : 14;
  const constrained: boolean = Number.isFinite(readingMaxWidth) && readingMaxWidth > 0 && winWidthVp > readingMaxWidth + 24;
  if (!isContinuousPlayerInfoBox(rawStyle)) {
    return {
      continuous: false,
      outerPadH: safePad,
      bodyPadH: 16,
      bodyRadius: 16,
      mediaRadius: 12,
      repostRadius: 12,
      showCardChrome: true,
      showBottomDivider: false,
      usesSurfaceBg: false
    };
  }
  return {
    continuous: true,
    outerPadH: constrained ? safePad : 0,
    bodyPadH: safePad,
    bodyRadius: 0,
    mediaRadius: 6,
    repostRadius: 4,
    showCardChrome: false,
    showBottomDivider: true,
    usesSurfaceBg: true
  };
}
