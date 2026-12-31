/**
 * 首页沉浸封面大横幅轮播内容选择策略（纯逻辑，无 HarmonyOS SDK 依赖，可直接运行 Node 单测）：
 * - 旧行为仅固定取推荐列表前 3/5 条，遇到冷启快照长期复用或推荐头部稳定时会多日反复同几条；
 * - 按兴趣随机轮播从个性推荐池（推荐顺序本身即 B 站个性化兴趣排序）按权重抽样：
 *   1. 推荐位次越靠前兴趣权重越高；
 *   2. 已关注 UP 与有观看进度的条目获得额外兴趣加权；
 *   3. 重排时优先避开当前正在展示的封面，候选充足时本轮不再重复；
 *   4. 返回顺序再做一次确定性洗牌，保证每次进入/刷新首屏概率分布一致且长期不重复固定同几条。
 */

export const HERO_RANDOM_POOL_LIMIT: number = 16;
export const HERO_RANDOM_FOLLOWED_WEIGHT_BONUS: number = 1.6;
export const HERO_RANDOM_PROGRESS_WEIGHT_BONUS: number = 1.15;
export const HERO_RANDOM_AVOID_WEIGHT_FACTOR: number = 0.15;

export interface HeroCarouselCandidate {
  key: string;
  isFollowed: boolean;
  progressSec: number;
}

/** 解析首页沉浸封面轮播卡位数量（与既有推荐流去重切片规则保持一致） */
export function resolveHeroCarouselCount(
  isRcmdTab: boolean,
  immersiveCoverOn: boolean,
  totalItems: number
): number {
  if (!isRcmdTab || !immersiveCoverOn || !Number.isFinite(totalItems) || totalItems < 4) {
    return 0;
  }
  return totalItems >= 7 ? 5 : 3;
}

/** 计算单个候选条目的兴趣随机权重（推荐位次 + 关注/观看进度加权 + 当前展示避让降权） */
export function heroRandomCandidateWeight(
  index: number,
  poolSize: number,
  candidate: HeroCarouselCandidate,
  avoidCurrent: boolean = false
): number {
  if (!Number.isFinite(index) || !Number.isFinite(poolSize) || poolSize <= 0) {
    return 0;
  }
  const safeIndex: number = Math.floor(index);
  const safePool: number = Math.floor(poolSize);
  if (safeIndex < 0 || safeIndex >= safePool) {
    return 0;
  }
  let weight: number = Math.max(1, safePool - safeIndex);
  if (candidate.isFollowed === true) {
    weight *= HERO_RANDOM_FOLLOWED_WEIGHT_BONUS;
  }
  if (Number.isFinite(candidate.progressSec) && candidate.progressSec > 0) {
    weight *= HERO_RANDOM_PROGRESS_WEIGHT_BONUS;
  }
  if (avoidCurrent) {
    weight *= HERO_RANDOM_AVOID_WEIGHT_FACTOR;
  }
  return weight;
}

function nextHeroRandomState(raw: number): number {
  let x: number = Number.isFinite(raw) ? (Math.floor(raw) >>> 0) : 1;
  if (x === 0) {
    x = 2463534242;
  }
  x ^= (x << 13) >>> 0;
  x ^= x >>> 17;
  x ^= (x << 5) >>> 0;
  return x >>> 0;
}

/**
 * 从候选池按兴趣权重无放回随机抽取 count 个原始下标：
 * - 候选池最多取前 HERO_RANDOM_POOL_LIMIT 条个性推荐；
 * - avoidKeys 为当前正在展示的封面键，若剩余非避让候选足够凑满 count 则本轮完全避开；
 * - 抽中后再按同一 RNG 洗牌返回顺序，结果只依赖 seed，便于纯逻辑回归验证。
 */
export function pickHeroInterestRandomIndices(
  candidates: HeroCarouselCandidate[],
  count: number,
  seed: number,
  avoidKeys: string[] = []
): number[] {
  const poolSize: number = Math.min(candidates.length, HERO_RANDOM_POOL_LIMIT);
  if (poolSize <= 0 || !Number.isFinite(count) || count <= 0) {
    return [];
  }
  const target: number = Math.min(Math.floor(count), poolSize);
  const avoidSet: Set<string> = new Set<string>();
  for (let i = 0; i < avoidKeys.length; i++) {
    const key: string = avoidKeys[i];
    if (typeof key === 'string' && key !== '') {
      avoidSet.add(key);
    }
  }
  const used: boolean[] = new Array<boolean>(poolSize);
  let nonAvoidCount: number = 0;
  for (let i = 0; i < poolSize; i++) {
    used[i] = false;
    if (!avoidSet.has(candidates[i].key)) {
      nonAvoidCount += 1;
    }
  }
  const blockAvoid: boolean = nonAvoidCount >= target;
  const picked: number[] = [];
  let state: number = Number.isFinite(seed) ? (Math.floor(seed) >>> 0) : 1;
  if (state === 0) {
    state = 2463534242;
  }

  for (let pick = 0; pick < target; pick++) {
    const weights: number[] = new Array<number>(poolSize);
    let total: number = 0;
    for (let i = 0; i < poolSize; i++) {
      weights[i] = 0;
      if (used[i]) {
        continue;
      }
      const isAvoid: boolean = avoidSet.has(candidates[i].key);
      if (blockAvoid && isAvoid) {
        continue;
      }
      const w: number = heroRandomCandidateWeight(i, poolSize, candidates[i], isAvoid && !blockAvoid);
      weights[i] = w;
      total += w;
    }
    if (!(total > 0)) {
      break;
    }
    state = nextHeroRandomState(state);
    let remain: number = (state / 4294967296) * total;
    let chosen: number = -1;
    for (let i = 0; i < poolSize; i++) {
      if (weights[i] <= 0) {
        continue;
      }
      remain -= weights[i];
      if (remain <= 0) {
        chosen = i;
        break;
      }
    }
    if (chosen < 0) {
      for (let i = poolSize - 1; i >= 0; i--) {
        if (weights[i] > 0) {
          chosen = i;
          break;
        }
      }
    }
    if (chosen < 0) {
      break;
    }
    used[chosen] = true;
    picked.push(chosen);
  }

  for (let i = picked.length - 1; i > 0; i--) {
    state = nextHeroRandomState(state);
    const j: number = state % (i + 1);
    const tmp: number = picked[i];
    picked[i] = picked[j];
    picked[j] = tmp;
  }
  return picked;
}

/**
 * 计算随机抽取封面后的网格隔断下标：
 * 原逻辑假设封面固定占前 heroCount 条，直接 rawTopCount - heroCount；
 * 随机模式下封面可能来自新旧任意位置，需要只扣除落在新推荐前缀内的封面条数，剩余新鲜卡片仍连续排在网格顶部。
 */
export function resolveHeroSelectedDividerIndex(
  dividerEnabled: boolean,
  rawTopCount: number,
  heroTopCount: number,
  heroCount: number,
  totalItemsCount: number
): number {
  if (!dividerEnabled || !Number.isFinite(rawTopCount) || rawTopCount <= 0 ||
    !Number.isFinite(totalItemsCount) || totalItemsCount <= 1) {
    return 0;
  }
  const total: number = Math.floor(totalItemsCount);
  const safeRawTop: number = Math.min(total, Math.max(0, Math.floor(rawTopCount)));
  const safeHeroN: number = Number.isFinite(heroCount)
    ? Math.max(0, Math.min(total, Math.floor(heroCount)))
    : 0;
  const safeHeroTop: number = Number.isFinite(heroTopCount)
    ? Math.max(0, Math.min(safeRawTop, Math.floor(heroTopCount)))
    : 0;
  const gridLen: number = total - safeHeroN;
  if (gridLen <= 0) {
    return 0;
  }
  const gridSplit: number = safeRawTop - safeHeroTop;
  if (gridSplit <= 0 || gridSplit >= gridLen) {
    return 0;
  }
  return gridSplit;
}
