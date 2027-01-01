import { videoCoinAmount, videoCoinLimit } from '../player/VideoCoinRules';
import { Format } from '../../common/Format';
import { VideoCardItem, VideoDetailModel } from '../../common/Types';

/**
 * Story 竖屏连刷右侧操作栏计数（点赞 / 评论 / 投币 / 收藏）纯逻辑规则集合：
 * - 统一规范化、数据源优先级仲裁、回退文案格式化、本地交互增减与详情回填保护；
 * - 零 SDK / ArkUI 依赖，由 `tests/regression.test.mts` 锁定全部边界条件。
 */

export interface StoryDetailCountMerge {
  shouldUpdate: boolean;
  nextValue: number;
  visualChanged: boolean;
}

/** 规范化任意计数值（undefined / NaN / 负数统一归 0，正数向下取整）。 */
export function storyNormalizeCount(n: number | undefined): number {
  if (n === undefined || !Number.isFinite(n) || n <= 0) {
    return 0;
  }
  return Math.floor(n);
}

/**
 * 选取某条 Story 视频当前应展示的操作栏计数值：
 * - 当存在评论区权威结果或用户本地操作（hasAuthoritative = true）且已记录 resolved 值时，
 *   严格以 resolved 为准（例如关评归 0 或取消最后 1 个赞/收藏归 0 时绝不回退旧卡片值）；
 * - 否则优先取已回填的正数 resolved，再回退卡片初始值 itemValue。
 */
export function storyResolveActionCount(
  resolved: number | undefined,
  itemValue: number | undefined,
  hasAuthoritative: boolean = false
): number {
  if (hasAuthoritative && resolved !== undefined) {
    return storyNormalizeCount(resolved);
  }
  const safeResolved: number = storyNormalizeCount(resolved);
  if (safeResolved > 0) {
    return safeResolved;
  }
  if (resolved !== undefined && itemValue === undefined) {
    return 0;
  }
  return storyNormalizeCount(itemValue);
}

/**
 * 格式化操作栏按钮下方文案：
 * - 数量 > 0 时按全站统一规则展示（如 `356`、`1.2万`、`1.1亿`）；
 * - 加载中、获取失败、评论关闭或数量为 0 时平滑回退汉字标签（`'点赞'` / `'评论'` / `'收藏'`），
 *   不展示 `--` 或生硬的 `0` 避免视觉闪烁。
 */
export function storyFormatActionLabel(count: number, fallbackLabel: string): string {
  const safe: number = storyNormalizeCount(count);
  return safe > 0 ? Format.count(safe) : fallbackLabel;
}

/** 构造操作栏按钮无障碍朗读文案（有计数时附带数量，无计数时回退动作名）。 */
export function storyBuildActionAccessibility(actionLabel: string, count: number): string {
  const safe: number = storyNormalizeCount(count);
  return safe > 0 ? (actionLabel + ' ' + Format.count(safe)) : actionLabel;
}

/** 对计数执行乐观增减，严格夹紧下限为 0。 */
export function storyAdjustActionCount(currentCount: number, delta: number): number {
  const base: number = storyNormalizeCount(currentCount);
  const step: number = Number.isFinite(delta) ? Math.trunc(delta) : 0;
  return Math.max(0, base + step);
}

/** 计算点赞操作后的计数增量（幂等码 `alreadySynced` 或状态未翻转时不重复加减）。 */
export function storyLikeCountDelta(wasLiked: boolean, nowLiked: boolean, alreadySynced: boolean = false): number {
  if (alreadySynced || wasLiked === nowLiked) {
    return 0;
  }
  return nowLiked ? 1 : -1;
}

/**
 * 计算收藏操作后的视频收藏人数增量：
 * - B 站视频收藏数按用户去重，仅在「未收藏 -> 已收藏」时 +1，「已收藏 -> 全部移出」时 -1；
 * - 在多个收藏夹之间增删但仍处于已收藏状态时返回 0。
 */
export function storyFavCountDelta(wasFaved: boolean, nowFaved: boolean): number {
  if (!wasFaved && nowFaved) {
    return 1;
  }
  if (wasFaved && !nowFaved) {
    return -1;
  }
  return 0;
}

/**
 * 仲裁异步 `fetchDetail` 返回的统计值是否应合并到本地计数表：
 * - 若该条已被评论区权威接口或用户本地赞/收藏操作锁定（lockedByLocalOrAuth = true），拒绝晚到旧详情覆盖；
 * - 若已有正数而详情异常返回 0，不降级清零；
 * - 返回 `visualChanged` 指示界面展示值是否真正改变，避免无意义的整栏重绘。
 */
export function storyMergeDetailCount(
  detailValue: number,
  itemValue: number | undefined,
  currentResolved: number | undefined,
  lockedByLocalOrAuth: boolean
): StoryDetailCountMerge {
  const prevDisplay: number = storyResolveActionCount(currentResolved, itemValue, lockedByLocalOrAuth);
  if (lockedByLocalOrAuth || !Number.isFinite(detailValue) || detailValue < 0) {
    return { shouldUpdate: false, nextValue: prevDisplay, visualChanged: false };
  }
  const nextVal: number = Math.floor(detailValue);
  if (nextVal === 0 && prevDisplay > 0) {
    return { shouldUpdate: false, nextValue: prevDisplay, visualChanged: false };
  }
  if (currentResolved !== undefined && currentResolved === nextVal) {
    return { shouldUpdate: false, nextValue: nextVal, visualChanged: false };
  }
  return {
    shouldUpdate: true,
    nextValue: nextVal,
    visualChanged: nextVal !== prevDisplay
  };
}

/**
 * 从评论区首屏拉取结果中解析可回写给操作栏的权威评论总数：
 * - 返回 `-1` 表示本次拉取失败或总数缺失且无法确认，宿主应保留已有计数不被覆盖；
 * - 评论区关闭返回 `0`（操作栏回退 `'评论'`，与点播播放页 `PlayerWatchRules` 契约一致）；
 * - 优先使用服务端 `serverTotal`，缺失时若有已加载评论则回退 `loadedCount`（与抽屉标题一致），
 *   仅在确认 `rawCount === 0` 时返回 `0`。
 */
export function storyResolveCommentSheetTotal(
  ok: boolean,
  closed: boolean,
  serverTotal: number,
  loadedCount: number,
  rawCount: number
): number {
  if (!ok) {
    return -1;
  }
  if (closed) {
    return 0;
  }
  const safeServer: number = storyNormalizeCount(serverTotal);
  if (safeServer > 0) {
    return safeServer;
  }
  const safeLoaded: number = storyNormalizeCount(loadedCount);
  if (safeLoaded > 0) {
    return safeLoaded;
  }
  const safeRaw: number = storyNormalizeCount(rawCount);
  if (safeRaw === 0) {
    return 0;
  }
  return -1;
}

/**
 * 判断超矮屏（小窗 / 分屏 / 折叠屏外屏 / 阔折叠矮态，`stageH <= 380vp`）下某项互动按钮下方是否应展示文字/计数：
 * - 非超矮屏始终显示（有计数显示计数，否则回退中文标签）；
 * - 超矮屏下点赞、评论、收藏三项统一遵循「有正计数即显示计数、无计数时隐藏文字节省高度」，
 *   彻底修复此前仅点赞保留计数而评论与收藏计数被直接隐藏的不对称缺陷。
 */
export function storyShouldShowActionCountLabel(ultraShortViewport: boolean, count: number): boolean {
  if (!ultraShortViewport) {
    return true;
  }
  return storyNormalizeCount(count) > 0;
}

/**
 * 计算 Story 右侧互动栏估算高度（vp）：
 * - 互动栏包含点赞 / 评论 / 投币 / 收藏 / 分享 / 详情 6 项（分享与详情在超矮屏无文字行，其余最多 4 行计数）；
 * - 确保超矮屏显示点赞/评论/投币/收藏四项计数及大字体下不裁切。
 */
export function storyRailEstimatedHeightVp(ultraShortViewport: boolean, compactViewport: boolean): number {
  if (ultraShortViewport) {
    return 237;
  }
  if (compactViewport) {
    return 301;
  }
  return 343;
}

/** 计算 Story 互动栏宿主宽度（vp），配合水平 6vp 内边距在保持圆钮视觉锚位不变前提下为多位数计数预留宽裕空间。 */
export function storyRailHostWidthVp(orbSize: number): number {
  const safeOrb: number = Number.isFinite(orbSize) && orbSize > 0 ? Math.round(orbSize) : 40;
  return Math.max(58, safeOrb + 24);
}

/**
 * 裁定 Story 右侧互动栏（点赞 / 评论 / 投币 / 收藏 / 分享 / 详情）是否启用原生沉浸光感 Tabs 宿主作用域：
 * - 仅由全局光感样式设置、分区域独立开关与设备原生光感能力决定，严禁掺入当前滑块索引、
 *   单条视频 HDR / 全彩 VPE 运行期回退状态；
 * - 避免切条或 VPE 失败回退时 Tabs <-> Stack 宿主子树被反复销毁重建并重播过渡/入场动效；
 * - 单条视频进入 HDR / VPE 直通期时仍由渲染期 `isStoryRailGlassActive()` 实时关闭材质并
 *   回退高对比实色底衬，不依赖切换宿主结构实现模糊旁路。
 */
export function storyRailNativeGlassScope(minimalChrome: boolean, nativeGlass: boolean): boolean {
  return !minimalChrome && nativeGlass;
}

/** 判断 Story 首条卡片是否需要立即并发预热/补齐详情元数据（含评论与收藏计数）。 */
export function storyShouldPreloadFirstSlideMeta(item: VideoCardItem, needsActionMeta: boolean): boolean {
  return item.ownerFace === '' ||
    item.viewCount <= 0 ||
    item.ownerMid <= 0 ||
    item.ownerName === '' ||
    needsActionMeta;
}

/**
 * 判断某条 Story 卡片是否仍缺少或未核实评论数/收藏数元数据：
 * - 一旦已完成权威详情回填（detailMetaLoaded === true），即便真实评论/收藏数为 0 也不再重复请求；
 * - 详情尚未核实前，不仅 `undefined`，列表/占位接口返回的 `0`（如未填字段占位 0 或 PlayerPage 占位详情）
 *   在未获得权威结果前同样触发一次去重详情校验，避免评论/收藏长期停留在占位 0 而无法显示真实数量。
 */
export function storyHasPendingActionMeta(
  item: VideoCardItem,
  hasResolvedReply: boolean,
  hasResolvedFavorite: boolean,
  detailMetaLoaded: boolean
): boolean {
  if (detailMetaLoaded) {
    return false;
  }
  const missingReply: boolean = storyNormalizeCount(item.replyCount) <= 0 && !hasResolvedReply;
  const missingFav: boolean = storyNormalizeCount(item.favoriteCount) <= 0 && !hasResolvedFavorite;
  return missingReply || missingFav;
}

/** 单个视频的投币状态。总数来自详情，个人已投数来自关系接口，同一账号的投币不可撤回。 */
export class StoryCoinState {
  total: number = 0;
  mine: number = 0;
  limit: number = 0;
  private pending: number = 0;

  applyDetail(total: number, copyright: number | undefined): boolean {
    const previous: number = this.total;
    this.limit = videoCoinLimit(copyright);
    this.total = Math.max(previous, storyNormalizeCount(total));
    return this.total !== previous;
  }

  syncMine(count: number): boolean {
    const next: number = Math.min(2, storyNormalizeCount(count));
    if (this.pending > 0 || next <= this.mine) {
      return false;
    }
    this.mine = next;
    return true;
  }

  isPending(): boolean {
    return this.pending > 0;
  }

  begin(requested: number): number {
    if (this.pending > 0 || this.mine >= this.limit) {
      return 0;
    }
    this.pending = videoCoinAmount(requested, this.limit, this.mine);
    return this.pending;
  }

  finish(ok: boolean, code: number): void {
    if (this.pending === 0) {
      return;
    }
    if (ok) {
      this.mine += this.pending;
      this.total += this.pending;
    } else if (code === 34005) {
      this.mine = this.limit;
    }
    this.pending = 0;
  }
}

/**
 * Story 互动栏计数状态仓库（零 SDK / ArkUI 依赖）：
 * - 统一托管单次 Story 会话内点赞/评论/收藏计数的异步详情回填、评论区权威总数同步与本地交互增减；
 * - 宿主 `StoryPage` 仅需在返回 `true` 时调用 `bumpItemMetaRev()` 触发局部文本重绘。
 */
export class StoryActionCountStore {
  private coins: Map<string, StoryCoinState> = new Map<string, StoryCoinState>();
  private likes: Map<string, number> = new Map<string, number>();
  private replies: Map<string, number> = new Map<string, number>();
  private favorites: Map<string, number> = new Map<string, number>();
  private authoritativeReplyIds: Set<string> = new Set<string>();
  private localLikeAdjustedIds: Set<string> = new Set<string>();
  private localFavAdjustedIds: Set<string> = new Set<string>();
  private detailMetaLoadedIds: Set<string> = new Set<string>();

  coinsFor(bvid: string): StoryCoinState {
    let state: StoryCoinState | undefined = this.coins.get(bvid);
    if (state === undefined) {
      state = new StoryCoinState();
      this.coins.set(bvid, state);
    }
    return state;
  }

  resetCoins(): void {
    this.coins.clear();
  }

  getLikeCount(item: VideoCardItem): number {
    return storyResolveActionCount(
      this.likes.get(item.id),
      item.likeCount,
      this.localLikeAdjustedIds.has(item.id)
    );
  }

  getReplyCount(item: VideoCardItem): number {
    return storyResolveActionCount(
      this.replies.get(item.id),
      item.replyCount,
      this.authoritativeReplyIds.has(item.id)
    );
  }

  getFavoriteCount(item: VideoCardItem): number {
    return storyResolveActionCount(
      this.favorites.get(item.id),
      item.favoriteCount,
      this.localFavAdjustedIds.has(item.id)
    );
  }

  needsDetailMeta(item: VideoCardItem): boolean {
    return storyHasPendingActionMeta(
      item,
      this.replies.has(item.id),
      this.favorites.has(item.id),
      this.detailMetaLoadedIds.has(item.id)
    );
  }

  /** 将 `fetchDetail` 返回的统计值安全合并到对应卡片，返回展示计数是否发生视觉变更。 */
  applyDetail(item: VideoCardItem, detail: VideoDetailModel): boolean {
    this.detailMetaLoadedIds.add(item.id);
    let visualChanged: boolean = false;
    const likeMerge: StoryDetailCountMerge = storyMergeDetailCount(
      detail.likeCount,
      item.likeCount,
      this.likes.get(item.id),
      this.localLikeAdjustedIds.has(item.id)
    );
    if (likeMerge.shouldUpdate) {
      this.likes.set(item.id, likeMerge.nextValue);
      item.likeCount = likeMerge.nextValue;
      if (likeMerge.visualChanged) {
        visualChanged = true;
      }
    }
    const replyMerge: StoryDetailCountMerge = storyMergeDetailCount(
      detail.replyCount,
      item.replyCount,
      this.replies.get(item.id),
      this.authoritativeReplyIds.has(item.id)
    );
    if (replyMerge.shouldUpdate) {
      this.replies.set(item.id, replyMerge.nextValue);
      item.replyCount = replyMerge.nextValue;
      if (replyMerge.visualChanged) {
        visualChanged = true;
      }
    }
    const favMerge: StoryDetailCountMerge = storyMergeDetailCount(
      detail.favoriteCount,
      item.favoriteCount,
      this.favorites.get(item.id),
      this.localFavAdjustedIds.has(item.id)
    );
    if (favMerge.shouldUpdate) {
      this.favorites.set(item.id, favMerge.nextValue);
      item.favoriteCount = favMerge.nextValue;
      if (favMerge.visualChanged) {
        visualChanged = true;
      }
    }
    return visualChanged;
  }

  /** 本地赞/取消赞成功后同步点赞计数，返回是否发生变更。 */
  applyLocalLikeDelta(item: VideoCardItem, delta: number): boolean {
    if (delta === 0) {
      return false;
    }
    const prev: number = this.getLikeCount(item);
    const next: number = storyAdjustActionCount(prev, delta);
    this.likes.set(item.id, next);
    this.localLikeAdjustedIds.add(item.id);
    item.likeCount = next;
    return next !== prev;
  }

  /** 本地收藏状态翻转后按 key/aid 匹配目标卡片并同步收藏计数，返回是否发生变更。 */
  applyLocalFavDelta(items: VideoCardItem[], key: string, aid: number, delta: number): boolean {
    if (delta === 0) {
      return false;
    }
    let changed: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const it: VideoCardItem = items[i];
      const itKey: string = it.bvid !== '' ? it.bvid : String(it.aid);
      if ((key !== '' && itKey === key) || (aid > 0 && it.aid === aid)) {
        const prev: number = this.getFavoriteCount(it);
        const next: number = storyAdjustActionCount(prev, delta);
        this.favorites.set(it.id, next);
        this.localFavAdjustedIds.add(it.id);
        it.favoriteCount = next;
        if (next !== prev) {
          changed = true;
        }
      }
    }
    return changed;
  }

  /** 接收评论区权威总数（含关评归 0 与发评/删评变更），按 oid 精确匹配防止跨视频串台。 */
  applyCommentServerTotal(
    items: VideoCardItem[],
    oid: string,
    total: number,
    closed: boolean,
    resolveOid: (item: VideoCardItem) => string
  ): boolean {
    if (oid === '') {
      return false;
    }
    const safeTotal: number = closed ? 0 : storyNormalizeCount(total);
    let changed: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const it: VideoCardItem = items[i];
      const matched: boolean = resolveOid(it) === oid || (it.bvid !== '' && it.bvid === oid);
      if (!matched) {
        continue;
      }
      const prev: number = this.getReplyCount(it);
      this.replies.set(it.id, safeTotal);
      this.authoritativeReplyIds.add(it.id);
      it.replyCount = safeTotal;
      if (safeTotal !== prev) {
        changed = true;
      }
    }
    return changed;
  }
}

/** 优先用掉底部抬升余量，仍放不下时按可用高度等比缩放互动栏，保留全部计数。 */
export function storyRailFitScale(stageH: number, topInset: number, bottom: number, railH: number): number {
  if (!Number.isFinite(stageH) || stageH <= 100 || !Number.isFinite(railH) || railH <= 0) {
    return 1;
  }
  const top: number = Math.max(0, Number.isFinite(topInset) ? topInset : 0) + 56;
  const available: number = stageH - top - bottom;
  return available > 0 ? Math.min(1, available / railH) : 1;
}
