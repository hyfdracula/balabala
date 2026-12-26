/**
 * 竖屏视频（Story）卡片进场封面展开过渡策略纯逻辑模块（零 HarmonyOS SDK / PrefsStore 依赖，支持 Node 单测直跑）：
 * - 默认保持既有卡片进 Story 一镜到底展开过渡（遵守新旧体验并存原则，不破坏 #381 既有交互）；
 * - 关闭后点击竖屏视频卡片直接跳过封面拉伸放大过渡动画，首帧即挂载视频 Surface 并立即起播，
 *   同时保持普通横屏视频进 PlayerPage、底部 Story 圆钮、搜索圆钮与大图查看器的一镜到底不受影响。
 */

/** 设置开关「竖屏视频封面展开过渡」默认值（默认开启，关闭即点击直接起播） */
export const STORY_CARD_HERO_TRANSITION_DEFAULT: boolean = true;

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

/** 设置页与 Story 更多面板统一状态副标题 */
export function storyCardHeroStatusSubtitle(
  globalLongTakeOn: boolean,
  storyCardHeroOn: boolean
): string {
  if (!globalLongTakeOn) {
    return '全局「一镜到底转场」已关闭，当前点击竖屏视频已跳过封面过渡直接起播';
  }
  if (storyCardHeroOn) {
    return '点击视频卡片进入竖屏页时播放封面展开过渡；关闭后去掉封面拉伸放大步骤，点击直接进入并立即起播';
  }
  return '已关闭封面展开过渡，点击竖屏视频卡片将跳过封面拉伸放大动画直接开始播放';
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
