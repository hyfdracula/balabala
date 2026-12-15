/**
 * 评论区信息框上下左右间距与密度策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 默认严格保持 `standard`（与改动前完全一致的像素级留白、圆角与热区）；
 * - 提供 4 档可调预设：`tight`（极紧凑）/ `compact`（紧凑）/ `standard`（标准·默认）/ `relaxed`（宽松）；
 * - 统一驱动全站 10 端评论列表与楼中楼面板：
 *   1. 视频/番剧播放页主评论卡片（`PlayerCommentTab.ets`）；
 *   2. 动态详情与专栏详情主评论卡片（`DynamicDetailPage.ets`、`ArticleDetailPage.ets`）；
 *   3. Story 竖屏连刷主评论、动态页内联评论抽屉与 5 端楼中楼/对话链回复行（`StoryCommentSheet.ets`、
 *      `DynamicTabPage.ets`、`PlayerSubReplySheet.ets`、`DynamicDetailPage.ets`、`ArticleDetailPage.ets`、`MessagesPage.ets`）；
 *   4. 外层楼中楼摘要预览卡片（`SubReplyPreviewCard.ets`）、楼主原评论块（`SubReplyRootBlock.ets`）与楼中楼排序栏（`SubReplySortBar.ets`）。
 */

export type CommentCardSpacingMode = 'tight' | 'compact' | 'standard' | 'relaxed';

export const COMMENT_SPACING_TIGHT: CommentCardSpacingMode = 'tight';
export const COMMENT_SPACING_COMPACT: CommentCardSpacingMode = 'compact';
export const COMMENT_SPACING_STANDARD: CommentCardSpacingMode = 'standard';
export const COMMENT_SPACING_RELAXED: CommentCardSpacingMode = 'relaxed';
export const COMMENT_SPACING_DEFAULT: CommentCardSpacingMode = COMMENT_SPACING_STANDARD;

export interface CommentSpacingOptionSpec {
  id: CommentCardSpacingMode;
  label: string;
  shortLabel: string;
  desc: string;
}

export const COMMENT_SPACING_OPTIONS: CommentSpacingOptionSpec[] = [
  {
    id: COMMENT_SPACING_TIGHT,
    label: '极紧凑',
    shortLabel: '极紧凑',
    desc: '大幅收窄评论框上下左右留白与条目间距，最大化同屏评论密度，保留安全触控热区'
  },
  {
    id: COMMENT_SPACING_COMPACT,
    label: '紧凑',
    shortLabel: '紧凑',
    desc: '适度收窄评论信息框内外边距与卡片间隔，同屏展示更多评论且排布清晰'
  },
  {
    id: COMMENT_SPACING_STANDARD,
    label: '标准（默认）',
    shortLabel: '标准',
    desc: '保持原有默认评论卡片留白与间距，新旧体验完全兼容'
  },
  {
    id: COMMENT_SPACING_RELAXED,
    label: '宽松',
    shortLabel: '宽松',
    desc: '适度增加上下左右留白与卡片间隔，长评阅读更舒展（适合平板与大屏）'
  }
];

/** 播放页主评论区卡片与列表布局指标 */
export interface PlayerCommentSpacingMetrics {
  listPadH: number;
  listPadTop: number;
  listSpace: number;
  cardPadH: number;
  cardPadTop: number;
  cardPadBottom: number;
  cardRadius: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  actionMinHeight: number;
  actionPadV: number;
}

/** 动态 / 专栏卡片式主评论列表布局指标（与正文卡片外边缘保持齐平，仅调节卡片间距与内边距） */
export interface CardCommentSpacingMetrics {
  listSpace: number;
  cardPadH: number;
  cardPadTop: number;
  cardPadBottom: number;
  cardRadius: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  actionPadTop: number;
}

/** 扁平流式评论行布局指标（Story 主评论 / 动态页内联评论抽屉 / 各端楼中楼 / 对话链） */
export interface FlatCommentSpacingMetrics {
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
}

/** 外层楼中楼摘要预览卡片（SubReplyPreviewCard）布局指标 */
export interface SubReplyPreviewSpacingMetrics {
  boxPadH: number;
  boxPadV: number;
  itemGap: number;
  topMargin: number;
  entryPadLeft: number;
  entryPadRight: number;
  entryPadV: number;
}

/** 楼中楼楼主原评论区块（SubReplyRootBlock）布局指标 */
export interface SubReplyRootSpacingMetrics {
  padH: number;
  rootPadTop: number;
  rootPadBottom: number;
  rowGap: number;
  avatarSize: number;
  contentGap: number;
  dividerHeight: number;
  sectionPadTop: number;
  sectionPadBottom: number;
  actionMinHeight: number;
  actionPadV: number;
  deleteMinHeight: number;
  deletePadV: number;
}

/** 将存储或外部传入的评论间距档位归一化至合法枚举，缺省或非法值回退 `standard`。 */
export function normalizeCommentCardSpacing(raw: string | undefined | null): CommentCardSpacingMode {
  if (raw === COMMENT_SPACING_TIGHT) {
    return COMMENT_SPACING_TIGHT;
  }
  if (raw === COMMENT_SPACING_COMPACT) {
    return COMMENT_SPACING_COMPACT;
  }
  if (raw === COMMENT_SPACING_RELAXED) {
    return COMMENT_SPACING_RELAXED;
  }
  return COMMENT_SPACING_STANDARD;
}

/** 设置行右侧展示的简短当前档位文案。 */
export function commentCardSpacingLabel(raw: string | undefined | null): string {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(raw);
  for (let i = 0; i < COMMENT_SPACING_OPTIONS.length; i++) {
    if (COMMENT_SPACING_OPTIONS[i].id === mode) {
      return COMMENT_SPACING_OPTIONS[i].shortLabel;
    }
  }
  return '标准';
}

/** 设置页与半模态提示用的完整档位标题。 */
export function commentCardSpacingFullLabel(raw: string | undefined | null): string {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(raw);
  for (let i = 0; i < COMMENT_SPACING_OPTIONS.length; i++) {
    if (COMMENT_SPACING_OPTIONS[i].id === mode) {
      return COMMENT_SPACING_OPTIONS[i].label;
    }
  }
  return '标准（默认）';
}

/**
 * 结算播放页主评论区的完整内外边距与热区指标：
 * - `standard` 模式严格还原原有硬编码像素值（含 `isCompactSplit` 与 `isCompactLayout` 分支）；
 * - 极紧凑/紧凑模式同步收窄外侧留白与卡片四向内边距，并保持 `actionMinHeight >= 30vp` 安全触控底线。
 */
export function resolvePlayerCommentSpacing(
  rawMode: string | undefined | null,
  isCompactSplit: boolean,
  isCompactLayout: boolean,
  basePagePad: number = 14
): PlayerCommentSpacingMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawMode);
  const safePagePad: number = Number.isFinite(basePagePad) && basePagePad > 0 ? basePagePad : 14;

  if (mode === COMMENT_SPACING_TIGHT) {
    return {
      listPadH: isCompactSplit ? 5 : 6,
      listPadTop: isCompactLayout ? 3 : 4,
      listSpace: isCompactLayout ? 4 : 5,
      cardPadH: isCompactLayout ? 6 : 7,
      cardPadTop: isCompactLayout ? 6 : 7,
      cardPadBottom: isCompactLayout ? 5 : 6,
      cardRadius: 12,
      rowGap: isCompactLayout ? 6 : 7,
      avatarSize: isCompactLayout ? 28 : 30,
      contentGap: isCompactLayout ? 2.5 : 3,
      actionMinHeight: 30,
      actionPadV: 4
    };
  }

  if (mode === COMMENT_SPACING_COMPACT) {
    return {
      listPadH: isCompactSplit ? 7 : 10,
      listPadTop: isCompactLayout ? 4 : 6,
      listSpace: isCompactLayout ? 5 : 7,
      cardPadH: isCompactLayout ? 8 : 9,
      cardPadTop: isCompactLayout ? 7 : 9,
      cardPadBottom: isCompactLayout ? 6 : 8,
      cardRadius: 14,
      rowGap: isCompactLayout ? 7 : 8,
      avatarSize: isCompactLayout ? 29 : 32,
      contentGap: isCompactLayout ? 3 : 4,
      actionMinHeight: 32,
      actionPadV: 5
    };
  }

  if (mode === COMMENT_SPACING_RELAXED) {
    return {
      listPadH: isCompactSplit ? 12 : (safePagePad + 2),
      listPadTop: isCompactLayout ? 6 : 10,
      listSpace: isCompactLayout ? 9 : 13,
      cardPadH: isCompactLayout ? 12 : 15,
      cardPadTop: isCompactLayout ? 11 : 15,
      cardPadBottom: isCompactLayout ? 10 : 15,
      cardRadius: 18,
      rowGap: isCompactLayout ? 9 : 12,
      avatarSize: isCompactLayout ? 32 : 36,
      contentGap: isCompactLayout ? 5 : 7,
      actionMinHeight: isCompactLayout ? 36 : 38,
      actionPadV: isCompactLayout ? 7 : 8
    };
  }

  // standard（默认）：100% 保持原硬编码值
  return {
    listPadH: isCompactSplit ? 10 : safePagePad,
    listPadTop: isCompactLayout ? 4 : 8,
    listSpace: isCompactLayout ? 7 : 10,
    cardPadH: isCompactLayout ? 10 : 12,
    cardPadTop: isCompactLayout ? 9 : 12,
    cardPadBottom: isCompactLayout ? 8 : 12,
    cardRadius: 16,
    rowGap: isCompactLayout ? 8 : 10,
    avatarSize: isCompactLayout ? 30 : 34,
    contentGap: isCompactLayout ? 4 : 5,
    actionMinHeight: 36,
    actionPadV: 7
  };
}

/**
 * 结算动态详情 / 专栏详情卡片式主评论区的布局指标：
 * - `standard` 精确还原调用方原始 `baseCardPad`（动态 12 / 专栏 10）、`baseListSpace`（10）、`baseAvatarSize`（34 / 32）。
 */
export function resolveCardCommentSpacing(
  rawMode: string | undefined | null,
  baseCardPad: number = 12,
  baseListSpace: number = 10,
  baseAvatarSize: number = 34,
  baseContentGap: number = 4
): CardCommentSpacingMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawMode);
  const safePad: number = Number.isFinite(baseCardPad) && baseCardPad > 0 ? baseCardPad : 12;
  const safeSpace: number = Number.isFinite(baseListSpace) && baseListSpace >= 0 ? baseListSpace : 10;
  const safeAvatar: number = Number.isFinite(baseAvatarSize) && baseAvatarSize >= 24 ? baseAvatarSize : 34;
  const safeGap: number = Number.isFinite(baseContentGap) && baseContentGap >= 0 ? baseContentGap : 4;

  if (mode === COMMENT_SPACING_TIGHT) {
    const padH: number = Math.max(6, safePad - 5);
    return {
      listSpace: Math.max(5, safeSpace - 5),
      cardPadH: padH,
      cardPadTop: Math.max(6, safePad - 5),
      cardPadBottom: Math.max(5, safePad - 6),
      cardRadius: 12,
      rowGap: 7,
      avatarSize: Math.max(28, safeAvatar - 4),
      contentGap: Math.max(2.5, safeGap - 1.5),
      actionPadTop: 1
    };
  }

  if (mode === COMMENT_SPACING_COMPACT) {
    const padH: number = Math.max(8, safePad - 3);
    return {
      listSpace: Math.max(7, safeSpace - 3),
      cardPadH: padH,
      cardPadTop: Math.max(8, safePad - 3),
      cardPadBottom: Math.max(7, safePad - 4),
      cardRadius: 14,
      rowGap: 8,
      avatarSize: Math.max(30, safeAvatar - 2),
      contentGap: Math.max(3, safeGap - 1),
      actionPadTop: 2
    };
  }

  if (mode === COMMENT_SPACING_RELAXED) {
    return {
      listSpace: safeSpace + 3,
      cardPadH: safePad + 3,
      cardPadTop: safePad + 3,
      cardPadBottom: safePad + 3,
      cardRadius: 18,
      rowGap: 12,
      avatarSize: safeAvatar + 2,
      contentGap: safeGap + 2,
      actionPadTop: 6
    };
  }

  return {
    listSpace: safeSpace,
    cardPadH: safePad,
    cardPadTop: safePad,
    cardPadBottom: safePad,
    cardRadius: 16,
    rowGap: 10,
    avatarSize: safeAvatar,
    contentGap: safeGap,
    actionPadTop: 4
  };
}

/**
 * 结算扁平列表评论行（Story 主评论 / 动态页内联评论抽屉 / 各端楼中楼 / 对话链）的布局指标：
 * - `standard` 严格保留传入基线值，保证零漂移；
 * - 极紧凑/紧凑档同步收窄左右外边距、条目间距与上下内边距，并守住 `>= 30vp` 触控热区底线。
 */
export function resolveFlatCommentSpacing(
  rawMode: string | undefined | null,
  basePadH: number,
  baseListSpace: number,
  basePadTop: number,
  basePadBottom: number,
  baseAvatarSize: number,
  baseActionMinH: number = 38,
  baseActionPadV: number = 8
): FlatCommentSpacingMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawMode);
  const safePadH: number = Number.isFinite(basePadH) && basePadH >= 0 ? basePadH : 16;
  const safeSpace: number = Number.isFinite(baseListSpace) && baseListSpace >= 0 ? baseListSpace : 10;
  const safeTop: number = Number.isFinite(basePadTop) && basePadTop >= 0 ? basePadTop : 4;
  const safeBottom: number = Number.isFinite(basePadBottom) && basePadBottom >= 0 ? basePadBottom : 4;
  const safeAvatar: number = Number.isFinite(baseAvatarSize) && baseAvatarSize >= 24 ? baseAvatarSize : 32;
  const safeActMinH: number = Number.isFinite(baseActionMinH) && baseActionMinH >= 28 ? baseActionMinH : 38;
  const safeActPadV: number = Number.isFinite(baseActionPadV) && baseActionPadV >= 2 ? baseActionPadV : 8;

  if (mode === COMMENT_SPACING_TIGHT) {
    const actMinH: number = Math.max(30, safeActMinH - 8);
    return {
      listSpace: Math.max(4, Math.round(safeSpace * 0.45)),
      padH: Math.max(10, safePadH - 6),
      padTop: Math.max(1, Math.floor(safeTop * 0.5)),
      padBottom: Math.max(1, Math.floor(safeBottom * 0.5)),
      rowGap: 7,
      avatarSize: Math.max(26, safeAvatar - 4),
      contentGap: 2.5,
      actionMinHeight: actMinH,
      actionPadV: Math.max(4, safeActPadV - 4),
      secondaryActionMinHeight: Math.max(30, actMinH),
      secondaryActionPadV: Math.max(4, safeActPadV - 4)
    };
  }

  if (mode === COMMENT_SPACING_COMPACT) {
    const actMinH: number = Math.max(32, safeActMinH - 4);
    return {
      listSpace: Math.max(6, Math.round(safeSpace * 0.72)),
      padH: Math.max(12, safePadH - 4),
      padTop: Math.max(1.5, Math.round(safeTop * 0.7)),
      padBottom: Math.max(1.5, Math.round(safeBottom * 0.7)),
      rowGap: 8,
      avatarSize: Math.max(28, safeAvatar - 2),
      contentGap: 3,
      actionMinHeight: actMinH,
      actionPadV: Math.max(5, safeActPadV - 2),
      secondaryActionMinHeight: Math.max(32, actMinH - 2),
      secondaryActionPadV: Math.max(5, safeActPadV - 2)
    };
  }

  if (mode === COMMENT_SPACING_RELAXED) {
    return {
      listSpace: safeSpace + 4,
      padH: safePadH + 4,
      padTop: safeTop + 2,
      padBottom: safeBottom + 2,
      rowGap: 12,
      avatarSize: safeAvatar + 2,
      contentGap: 6,
      actionMinHeight: safeActMinH + 2,
      actionPadV: safeActPadV + 1,
      secondaryActionMinHeight: Math.max(36, safeActMinH),
      secondaryActionPadV: safeActPadV
    };
  }

  return {
    listSpace: safeSpace,
    padH: safePadH,
    padTop: safeTop,
    padBottom: safeBottom,
    rowGap: 10,
    avatarSize: safeAvatar,
    contentGap: 4,
    actionMinHeight: safeActMinH,
    actionPadV: safeActPadV,
    secondaryActionMinHeight: Math.min(36, safeActMinH),
    secondaryActionPadV: Math.min(7, safeActPadV)
  };
}

/** 结算外层楼中楼摘要预览卡片（SubReplyPreviewCard）的内边距与子项间距。 */
export function resolveSubReplyPreviewSpacing(
  rawMode: string | undefined | null,
  compactProp: boolean
): SubReplyPreviewSpacingMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawMode);

  if (mode === COMMENT_SPACING_TIGHT) {
    return {
      boxPadH: compactProp ? 6 : 7,
      boxPadV: compactProp ? 4 : 5,
      itemGap: compactProp ? 2.5 : 3,
      topMargin: 1,
      entryPadLeft: 7,
      entryPadRight: 6,
      entryPadV: 3.5
    };
  }

  if (mode === COMMENT_SPACING_COMPACT) {
    return {
      boxPadH: compactProp ? 7 : 8,
      boxPadV: compactProp ? 5 : 6,
      itemGap: compactProp ? 3 : 4,
      topMargin: 1.5,
      entryPadLeft: 8,
      entryPadRight: 7,
      entryPadV: 4
    };
  }

  if (mode === COMMENT_SPACING_RELAXED) {
    return {
      boxPadH: compactProp ? 10 : 12,
      boxPadV: compactProp ? 8 : 10,
      itemGap: compactProp ? 5 : 6,
      topMargin: 3,
      entryPadLeft: 11,
      entryPadRight: 10,
      entryPadV: 6
    };
  }

  return {
    boxPadH: compactProp ? 9 : 10,
    boxPadV: compactProp ? 7 : 8,
    itemGap: compactProp ? 4 : 5,
    topMargin: 2,
    entryPadLeft: 9,
    entryPadRight: 8,
    entryPadV: 5
  };
}

/** 结算楼中楼顶部「楼主原评论 + 隔断槽 + 分组标题栏」的布局指标。 */
export function resolveSubReplyRootSpacing(
  rawMode: string | undefined | null,
  baseHorizontalPad: number = 16
): SubReplyRootSpacingMetrics {
  const mode: CommentCardSpacingMode = normalizeCommentCardSpacing(rawMode);
  const safePadH: number = Number.isFinite(baseHorizontalPad) && baseHorizontalPad >= 8 ? baseHorizontalPad : 16;

  if (mode === COMMENT_SPACING_TIGHT) {
    return {
      padH: Math.max(10, safePadH - 6),
      rootPadTop: 8,
      rootPadBottom: 9,
      rowGap: 7,
      avatarSize: 30,
      contentGap: 3,
      dividerHeight: 5,
      sectionPadTop: 7,
      sectionPadBottom: 6,
      actionMinHeight: 30,
      actionPadV: 4,
      deleteMinHeight: 30,
      deletePadV: 4
    };
  }

  if (mode === COMMENT_SPACING_COMPACT) {
    return {
      padH: Math.max(12, safePadH - 4),
      rootPadTop: 10,
      rootPadBottom: 11,
      rowGap: 8,
      avatarSize: 32,
      contentGap: 4,
      dividerHeight: 6,
      sectionPadTop: 9,
      sectionPadBottom: 7,
      actionMinHeight: 34,
      actionPadV: 6,
      deleteMinHeight: 32,
      deletePadV: 5
    };
  }

  if (mode === COMMENT_SPACING_RELAXED) {
    return {
      padH: safePadH + 4,
      rootPadTop: 15,
      rootPadBottom: 17,
      rowGap: 12,
      avatarSize: 36,
      contentGap: 7,
      dividerHeight: 10,
      sectionPadTop: 13,
      sectionPadBottom: 11,
      actionMinHeight: 40,
      actionPadV: 9,
      deleteMinHeight: 38,
      deletePadV: 8
    };
  }

  return {
    padH: safePadH,
    rootPadTop: 12,
    rootPadBottom: 14,
    rowGap: 10,
    avatarSize: 34,
    contentGap: 5,
    dividerHeight: 8,
    sectionPadTop: 11,
    sectionPadBottom: 9,
    actionMinHeight: 38,
    actionPadV: 8,
    deleteMinHeight: 36,
    deletePadV: 7
  };
}
