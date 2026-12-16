/**
 * 播放页详情区「视频合集 / 番剧正片 / 系列」卡片呈现样式与交互纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认 `playerSeasonShowPreview = true` 保持既有展开预览卡片样式，严格遵守新旧体验并存原则；
 * - 关闭后切换为官方精简单行横条，不挂载内层横向预览 List，消除简介页中部左滑进入评论区时的手势竞争；
 * - 统一收敛角标文案、标题回退、集数进度、右侧槽位分支与整行点击路由，确保手机、折叠双栏与平板分栏一致。
 */

export type PlayerSeasonCardMode = 'preview' | 'compact';

export type PlayerSeasonCompactTrailing = 'all' | 'progress' | 'subscribe' | 'count';

export type PlayerSeasonCompactAction = 'open_picker' | 'open_full_list' | 'none';

export interface PlayerSeasonCompactViewModel {
  badge: string;
  title: string;
  progressText: string;
  trailing: PlayerSeasonCompactTrailing;
  rowAction: PlayerSeasonCompactAction;
  showInlineSubscribe: boolean;
  accessibilityLabel: string;
}

/** 根据配置项解析详情页合集卡片呈现模式 */
export function resolvePlayerSeasonCardMode(showPreview: boolean): PlayerSeasonCardMode {
  return showPreview ? 'preview' : 'compact';
}

/** 仅当开启详情页合集视频预览且存在剧集时才构建内层横向预览列表数据 */
export function shouldBuildSeasonCarouselItems(showPreview: boolean, episodeCount: number): boolean {
  if (!showPreview) {
    return false;
  }
  return Number.isFinite(episodeCount) && Math.floor(episodeCount) > 0;
}

/** 规范化合集角标文本（未显式指定时按番剧/UGC 合集兜底） */
export function resolvePlayerSeasonBadgeText(seasonBadgeText: string, isBangumi: boolean): string {
  const trimmed: string = seasonBadgeText.trim();
  if (trimmed !== '') {
    return trimmed;
  }
  return isBangumi ? '正片' : '合集';
}

/** 规范化合集标题文本（空标题时给出语义兜底） */
export function resolvePlayerSeasonDisplayTitle(seasonTitle: string, isBangumi: boolean): string {
  const trimmed: string = seasonTitle.trim();
  if (trimmed !== '') {
    return trimmed;
  }
  return isBangumi ? '番剧正片' : '视频合集';
}

/** 格式化当前集数进度文案（例如 `189/190`），自动钳制越界下标 */
export function formatPlayerSeasonProgressText(currentIdx: number, totalCount: number): string {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 0) {
    return '';
  }
  const safeIdx: number = Number.isFinite(currentIdx)
    ? Math.max(0, Math.min(safeTotal - 1, Math.floor(currentIdx)))
    : 0;
  return String(safeIdx + 1) + '/' + String(safeTotal);
}

/** 计算精简横条右侧槽位形态（兼顾合集、番剧、系列与单集可订阅 UGC 合集） */
export function resolvePlayerSeasonCompactTrailing(
  episodeCount: number,
  seasonCanOpenAll: boolean,
  seasonCanSubscribe: boolean
): PlayerSeasonCompactTrailing {
  const safeTotal: number = Number.isFinite(episodeCount) && episodeCount > 0 ? Math.floor(episodeCount) : 0;
  if (seasonCanOpenAll) {
    return 'all';
  }
  if (safeTotal > 1) {
    return 'progress';
  }
  if (seasonCanSubscribe) {
    return 'subscribe';
  }
  return 'count';
}

/** 计算点击精简横条主体时的路由行为（多集开选集浮层，单集系列开全列表，单集可订阅合集由右侧按钮独占点击） */
export function resolvePlayerSeasonCompactRowAction(
  episodeCount: number,
  seasonCanOpenAll: boolean,
  _seasonCanSubscribe: boolean
): PlayerSeasonCompactAction {
  const safeTotal: number = Number.isFinite(episodeCount) && episodeCount > 0 ? Math.floor(episodeCount) : 0;
  if (safeTotal > 1) {
    return 'open_picker';
  }
  if (seasonCanOpenAll) {
    return 'open_full_list';
  }
  return 'none';
}

/** 组装详情页精简合集横条的完整视图模型与无障碍朗读文案 */
export function buildPlayerSeasonCompactViewModel(
  seasonBadgeText: string,
  seasonTitle: string,
  isBangumi: boolean,
  episodeCount: number,
  currentSeasonEpIdx: number,
  seasonCanOpenAll: boolean,
  seasonCanSubscribe: boolean
): PlayerSeasonCompactViewModel {
  const badge: string = resolvePlayerSeasonBadgeText(seasonBadgeText, isBangumi);
  const title: string = resolvePlayerSeasonDisplayTitle(seasonTitle, isBangumi);
  const safeTotal: number = Number.isFinite(episodeCount) && episodeCount > 0 ? Math.floor(episodeCount) : 0;
  const progressText: string = safeTotal > 1
    ? formatPlayerSeasonProgressText(currentSeasonEpIdx, safeTotal)
    : (safeTotal === 1 ? '共 1 集' : '');
  const trailing: PlayerSeasonCompactTrailing = resolvePlayerSeasonCompactTrailing(
    safeTotal,
    seasonCanOpenAll,
    seasonCanSubscribe
  );
  const rowAction: PlayerSeasonCompactAction = resolvePlayerSeasonCompactRowAction(
    safeTotal,
    seasonCanOpenAll,
    seasonCanSubscribe
  );
  const showInlineSubscribe: boolean = trailing === 'subscribe';

  let a11y: string = badge + ' ' + title;
  if (progressText !== '') {
    a11y += '，' + (safeTotal > 1 ? ('当前第 ' + progressText + ' 集') : progressText);
  }
  if (rowAction === 'open_picker') {
    a11y += '，点击展开选集列表';
  } else if (rowAction === 'open_full_list') {
    a11y += '，点击查看全部列表';
  }

  return {
    badge: badge,
    title: title,
    progressText: progressText,
    trailing: trailing,
    rowAction: rowAction,
    showInlineSubscribe: showInlineSubscribe,
    accessibilityLabel: a11y
  };
}

/** 选集浮层内快捷切换按钮文案（显式标明当前开关态，杜绝语义歧义） */
export function formatPlayerSeasonPreviewToggleLabel(showPreview: boolean): string {
  return showPreview ? '简介预览：开' : '简介预览：关';
}
