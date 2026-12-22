/**
 * 播放页信息区（评论、相关推荐、直播弹幕流及动态/专栏兄弟评论区）展示样式纯逻辑策略
 * （零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认保持 `'card'`（圆角卡片式），严格遵守新旧体验并存原则，零改动既有像素与热区；
 * - 可切换至 `'continuous'`（官方接续式），还原官方 App 无外框、无卡片间隔、以 0.5vp 细分隔线
 *   顺滑衔接的通栏排版，并与四档 `commentCardSpacing`（极紧凑 / 紧凑 / 标准 / 宽松）正交组合。
 */
import {
  CardCommentSpacingMetrics,
  COMMENT_SPACING_COMPACT,
  COMMENT_SPACING_RELAXED,
  COMMENT_SPACING_TIGHT,
  CommentCardSpacingMode,
  PlayerCommentSpacingMetrics,
  normalizeCommentCardSpacing,
  resolveCardCommentSpacing,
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
    desc: '每条评论、相关推荐与直播弹幕以独立圆角卡片分隔呈现，保留原有留白与层次感'
  },
  {
    id: PLAYER_INFO_BOX_CONTINUOUS,
    label: '官方接续式',
    shortLabel: '官方接续式',
    desc: '对齐官方 App 通栏无卡片接续排版，以细分隔线顺滑衔接评论、相关推荐与直播弹幕，一屏更连贯紧凑'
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
    ? '已切换为官方接续式信息区排版'
    : '已恢复圆角卡片式信息区排版';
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
      multiColRowPadV: 0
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
    relatedCoverRadius: 8,
    multiColRowPadH: safePad,
    multiColRowPadV: 5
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
