/**
 * 竖屏视频（Story）卡片进场封面展开过渡策略纯逻辑模块（零 HarmonyOS SDK / PrefsStore 依赖，支持 Node 单测直跑）：
 * - 默认关闭（`false`）：点击竖屏视频卡片直接跳过封面拉伸放大过渡动画，首帧即挂载视频 Surface 并立即起播，
 *   同时保持普通横屏视频进 PlayerPage、底部 Story 圆钮、搜索圆钮与大图查看器的一镜到底不受影响；
 * - 兼容新旧体验并存：保留设置与 Story 更多面板的显式开关供用户按需重新开启，
 *   并通过一次性迁移键将 v1.8.12/v1.8.13 遗留的默认 `true` 温和迁至新默认 `false`（此后永久尊重用户手动切换）；
 * - 同步收口 Story 首帧前封面占位填充模式，避免在 `fill` / `stretch` 画面比例下把 16:10 横向卡片封面拉伸或放大裁切。
 */

/** 设置开关「竖屏视频封面展开过渡」默认值（默认关闭，点击竖屏视频卡片直接进入并立即起播） */
export const STORY_CARD_HERO_TRANSITION_DEFAULT: boolean = false;

/** 一次性升级迁移标记：将 v1.8.12/v1.8.13 历史默认开启（true）温和迁至新默认关闭（false），之后永久尊重用户手动切换 */
export const STORY_CARD_HERO_MIGRATION_KEY: string = 'migrated_story_card_hero_off_v1';

export interface StoryCardHeroMigrationResult {
  nextValue: boolean;
  needPersist: boolean;
}

/** 判定当前从视频卡片进入/退出 Story 页时是否启用卡片封面一镜到底过渡 */
export function storyShouldUseCardHeroTransition(
  globalLongTakeOn: boolean,
  storyCardHeroOn: boolean
): boolean {
  return globalLongTakeOn && storyCardHeroOn;
}

/** 规范化读取设置中的布尔值（缺失或非布尔类型时回落默认值） */
export function normalizeStoryCardHeroTransition(raw: Object | boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return STORY_CARD_HERO_TRANSITION_DEFAULT;
}

/**
 * 旧版本升级一次性迁移决策：
 * - `isOverride === true`（备份导入 / 预览 JSON）或已迁移过时，原样保留 `currentValue`，绝不覆盖用户手动切换；
 * - 首次从历史默认开启版本升级上来时，一次性迁移为默认关闭（`false`）并落盘写入迁移标记，确保 #681/#730 直接生效。
 */
export function resolveStoryCardHeroMigration(
  currentValue: boolean,
  isOverride: boolean,
  alreadyMigrated: boolean
): StoryCardHeroMigrationResult {
  if (isOverride || alreadyMigrated) {
    return { nextValue: currentValue, needPersist: false };
  }
  return { nextValue: STORY_CARD_HERO_TRANSITION_DEFAULT, needPersist: true };
}

/**
 * 计算 Story 首帧前静态封面占位的安全填充模式：
 * - `stretch` 严禁对封面使用 `ImageFit.Fill` 非等比拉伸，一律退回 `ImageFit.Contain`；
 * - `fill` 在卡片入口首条（B 站信息流卡片封面普遍为 16:10 横图）或竖屏视频于竖向舞台播放时退回 `ImageFit.Contain`，
 *   杜绝横图封面被整高放大 300% 裁切后再硬切真视频；其余比例接近场景保留 `ImageFit.Cover`；
 * - 其余画面比例模式（`fit` / `16:9` / `4:3` / `1:1`）统一返回 `ImageFit.Contain`。
 */
export function storyResolveSlideCoverFit(
  aspectMode: string,
  stageW: number,
  stageH: number,
  isPortraitVideo: boolean,
  isCardEntrySeed: boolean
): ImageFit {
  if (aspectMode === 'stretch') {
    return ImageFit.Contain;
  }
  if (aspectMode === 'fill') {
    const safeW: number = Number.isFinite(stageW) && stageW > 1 ? stageW : 390;
    const safeH: number = Number.isFinite(stageH) && stageH > 1 ? stageH : 844;
    if (isCardEntrySeed || (isPortraitVideo && safeH > safeW * 1.15)) {
      return ImageFit.Contain;
    }
    return ImageFit.Cover;
  }
  return ImageFit.Contain;
}

/** 设置页与 Story 更多面板统一状态副标题 */
export function storyCardHeroStatusSubtitle(
  globalLongTakeOn: boolean,
  storyCardHeroOn: boolean
): string {
  if (!globalLongTakeOn) {
    return '全局「一镜到底转场」已关闭，当前点击竖屏视频已跳过封面过渡直接起播';
  }
  if (storyCardHeroOn) {
    return '已开启：点击视频卡片进入竖屏页时播放封面展开过渡；关闭后去掉封面拉伸放大步骤，点击直接进入并立即起播';
  }
  return '已关闭封面展开过渡（默认），点击竖屏视频卡片将跳过封面拉伸放大动画直接开始播放';
}

/** Story 更多面板右侧胶囊状态文案 */
export function storyCardHeroMorePillText(
  globalLongTakeOn: boolean,
  storyCardHeroOn: boolean
): string {
  if (!globalLongTakeOn) {
    return '总开关已关';
  }
  return storyCardHeroOn ? '已开启' : '直接起播';
}

/** 切换「竖屏视频封面展开过渡」开关后的轻提示文案 */
export function storyCardHeroToggleToast(
  globalLongTakeOn: boolean,
  nextOn: boolean
): string {
  if (!nextOn) {
    return '已关闭竖屏封面展开过渡，后续点击竖屏视频将直接开始播放';
  }
  if (!globalLongTakeOn) {
    return '已开启竖屏封面展开过渡（需同时开启「一镜到底转场」后生效）';
  }
  return '已开启竖屏视频封面展开过渡';
}
