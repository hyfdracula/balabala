/**
 * 评论区长按复制与自由选字策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 默认保持 `whole`（长按评论整条快速复制），100% 兼容原有视频播放页交互习惯，并将该能力统一扩展至全站 6 端评论与楼中楼/对话链；
 * - 提供 `select`（自由选字复制 · 漫游风格）：启用 ArkUI 原生 `CopyOptions.LocalDevice` 选字手柄与系统浮窗（复制/全选/翻译/搜索），
 *   同时在手势仲裁层拦截卡片整条长按，避免两套长按手势冲突；
 * - 提供 `off`（关闭）：彻底关闭评论长按复制与选字菜单，避免阅读长评时拇指悬停误触；
 * - 统一提供 `CommentTapGuardState` 点击防穿透状态机，彻底修复长按松手或取消选字瞬间误触卡片打开楼中楼的问题。
 */

export type CommentCopyMode = 'whole' | 'select' | 'off';

export const COMMENT_COPY_WHOLE: CommentCopyMode = 'whole';
export const COMMENT_COPY_SELECT: CommentCopyMode = 'select';
export const COMMENT_COPY_OFF: CommentCopyMode = 'off';
export const COMMENT_COPY_DEFAULT: CommentCopyMode = COMMENT_COPY_WHOLE;

export type CommentCopyToastScope = 'main' | 'sub' | 'dialog' | 'root';

export const COMMENT_LONG_PRESS_DURATION_MS: number = 420;
export const COMMENT_TAP_GUARD_COOLDOWN_MS: number = 450;

export interface CommentCopyOptionSpec {
  id: CommentCopyMode;
  label: string;
  shortLabel: string;
  desc: string;
}

export const COMMENT_COPY_OPTIONS: CommentCopyOptionSpec[] = [
  {
    id: COMMENT_COPY_WHOLE,
    label: '整条快速复制（默认）',
    shortLabel: '整条复制',
    desc: '长按评论卡片直接复制整条评论正文，覆及视频、竖屏连刷、动态、专栏与消息楼中楼'
  },
  {
    id: COMMENT_COPY_SELECT,
    label: '自由选字复制（漫游风格）',
    shortLabel: '自由选字',
    desc: '开启系统原生选字手柄与菜单，长按正文可自由拖选片段、全选、翻译或搜索'
  },
  {
    id: COMMENT_COPY_OFF,
    label: '关闭',
    shortLabel: '关闭',
    desc: '关闭评论区长按复制与文本选择菜单，避免阅读评论时误触'
  }
];

/** 卡片长按复制 / 自由选字防点击穿透状态机（防止松手或收起选区时误打开楼中楼） */
export interface CommentTapGuardState {
  longPressActive: boolean;
  textSelecting: boolean;
  lastGuardAt: number;
}

export function createCommentTapGuardState(): CommentTapGuardState {
  return {
    longPressActive: false,
    textSelecting: false,
    lastGuardAt: 0
  };
}

/** 归一化持久化或外部传入的评论复制模式，缺省或非法值回退 `whole`。 */
export function normalizeCommentCopyMode(raw: string | undefined | null): CommentCopyMode {
  if (raw === COMMENT_COPY_SELECT) {
    return COMMENT_COPY_SELECT;
  }
  if (raw === COMMENT_COPY_OFF) {
    return COMMENT_COPY_OFF;
  }
  return COMMENT_COPY_WHOLE;
}

/** 当前模式是否启用外层卡片 420ms 长按整条复制手势。 */
export function shouldEnableWholeCommentLongPress(raw: string | undefined | null): boolean {
  return normalizeCommentCopyMode(raw) === COMMENT_COPY_WHOLE;
}

/** 当前模式是否启用正文 `RichEmoteText` 原生自由选字复制（`CopyOptions.LocalDevice`）。 */
export function shouldEnableCommentTextSelection(raw: string | undefined | null): boolean {
  return normalizeCommentCopyMode(raw) === COMMENT_COPY_SELECT;
}

/** 设置行右侧展示的简短状态标签。 */
export function commentCopyModeShortLabel(raw: string | undefined | null): string {
  const mode: CommentCopyMode = normalizeCommentCopyMode(raw);
  for (let i = 0; i < COMMENT_COPY_OPTIONS.length; i++) {
    if (COMMENT_COPY_OPTIONS[i].id === mode) {
      return COMMENT_COPY_OPTIONS[i].shortLabel;
    }
  }
  return '整条复制';
}

/** 设置页与弹窗标题用的完整模式文案。 */
export function commentCopyModeLabel(raw: string | undefined | null): string {
  const mode: CommentCopyMode = normalizeCommentCopyMode(raw);
  for (let i = 0; i < COMMENT_COPY_OPTIONS.length; i++) {
    if (COMMENT_COPY_OPTIONS[i].id === mode) {
      return COMMENT_COPY_OPTIONS[i].label;
    }
  }
  return '整条快速复制（默认）';
}

/** 设置行副标题：随当前档位动态说明交互差异。 */
export function commentCopyModeSubtitle(raw: string | undefined | null): string {
  const mode: CommentCopyMode = normalizeCommentCopyMode(raw);
  if (mode === COMMENT_COPY_SELECT) {
    return '当前：长按评论正文自由选字复制（漫游风格，支持部分拖选、全选与翻译）';
  }
  if (mode === COMMENT_COPY_OFF) {
    return '当前：已关闭评论长按复制与选字菜单，阅读时不再触发长按复制';
  }
  return '当前：长按评论直接复制整条文本，可切换自由选字复制（漫游风格）或关闭';
}

/** 切换评论复制模式时的即时轻提示文案。 */
export function commentCopyModeToastFeedback(raw: string | undefined | null): string {
  const mode: CommentCopyMode = normalizeCommentCopyMode(raw);
  if (mode === COMMENT_COPY_SELECT) {
    return '已切换为自由选字复制';
  }
  if (mode === COMMENT_COPY_OFF) {
    return '已关闭评论长按复制';
  }
  return '已切换为长按整条快速复制';
}

/** 各评论场景复制成功提示文案。 */
export function resolveCommentCopyToastText(scope: CommentCopyToastScope): string {
  if (scope === 'sub') {
    return '已复制回复内容';
  }
  if (scope === 'dialog') {
    return '已复制对话内容';
  }
  if (scope === 'root') {
    return '已复制楼主评论';
  }
  return '已复制评论内容';
}

/** 卡片收到 TouchType.Down 时复位上一轮可能残留的 longPressActive，开始新一轮触摸周期。 */
export function markCommentCardTouchDown(state: CommentTapGuardState): void {
  state.longPressActive = false;
}

/**
 * 卡片收到 TouchType.Up / TouchType.Cancel 时结算本轮长按态：
 * 鸿蒙 API 26 下 `LongPressGesture({ repeat: false })` 在达到 duration 时紧随 `onAction` 结束识别，
 * 若提前在 `onActionEnd` 清除 `longPressActive`，按住超过冷却窗口（如 1.5s）后松手会穿透触发 `.onClick()`；
 * 改为仅在真实抬手/取消时落锚刷新 `lastGuardAt`，确保任意时长按住松手都 100% 拦截随后到达的点击事件。
 */
export function markCommentCardTouchFinish(state: CommentTapGuardState, nowMs: number): void {
  if (!state.longPressActive) {
    return;
  }
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.longPressActive = false;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 记录卡片长按复制触发（按住期间持续阻断点击，避免松手误进楼中楼）。 */
export function markCommentLongPressStart(state: CommentTapGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.longPressActive = true;
  state.lastGuardAt = ts;
}

/** 记录卡片长按取消（非正常结束兜底清除活跃态并刷新冷却锚点）。 */
export function markCommentLongPressEnd(state: CommentTapGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.longPressActive = false;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 记录正文自由选字激活/取消状态（选区激活或刚取消时短时阻断卡片单击进楼中楼）。 */
export function markCommentTextSelectionChange(
  state: CommentTapGuardState,
  active: boolean,
  nowMs: number
): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.textSelecting = active;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 记录自由选字菜单内点击「复制」完成事件。 */
export function markCommentTextCopied(state: CommentTapGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.textSelecting = false;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 页面重置/切视频/关闭抽屉时清空瞬态长按与选字守卫，防止跨对象残留卡死单击。 */
export function resetCommentTapGuard(state: CommentTapGuardState): void {
  state.longPressActive = false;
  state.textSelecting = false;
  state.lastGuardAt = 0;
}

/** 判断本次评论卡片单击是否应被长按复制/自由选字守卫拦截。 */
export function shouldBlockCommentCardTap(
  state: CommentTapGuardState,
  nowMs: number,
  cooldownMs: number = COMMENT_TAP_GUARD_COOLDOWN_MS
): boolean {
  if (state.longPressActive || state.textSelecting) {
    return true;
  }
  if (state.lastGuardAt <= 0 || !Number.isFinite(nowMs)) {
    return false;
  }
  const safeCooldown: number = Number.isFinite(cooldownMs) && cooldownMs > 0
    ? cooldownMs
    : COMMENT_TAP_GUARD_COOLDOWN_MS;
  const elapsed: number = nowMs - state.lastGuardAt;
  return elapsed >= 0 && elapsed < safeCooldown;
}

/**
 * 可选字文本在鼠标左键按住拖选期间共享的滚动守卫状态：
 * 鼠标按住文本时由文本组件登记 ownerId，所属 List/Scroll 在 onWillScroll 中统一查询；
 * 松手/取消/组件卸载时释放 ownerId，避免系统把鼠标拖选同时分发给文本选字与祖先纵向滚动。
 */
export interface MouseTextSelectionPressState {
  activeOwnerId: number;
  nextOwnerId: number;
}

export function createMouseTextSelectionPressState(): MouseTextSelectionPressState {
  return {
    activeOwnerId: 0,
    nextOwnerId: 0
  };
}

export function allocateMouseTextSelectionOwnerId(state: MouseTextSelectionPressState): number {
  state.nextOwnerId += 1;
  if (state.nextOwnerId <= 0 || state.nextOwnerId > 2147483647) {
    state.nextOwnerId = 1;
  }
  return state.nextOwnerId;
}

export function markMouseTextSelectionPress(
  state: MouseTextSelectionPressState,
  ownerId: number,
  pressing: boolean
): void {
  if (ownerId <= 0) {
    return;
  }
  if (pressing) {
    state.activeOwnerId = ownerId;
    return;
  }
  if (state.activeOwnerId === ownerId) {
    state.activeOwnerId = 0;
  }
}

export function isMouseTextSelectionPressing(state: MouseTextSelectionPressState): boolean {
  return state.activeOwnerId > 0;
}

export function shouldBlockScrollForMouseTextSelection(
  state: MouseTextSelectionPressState,
  isUserScrollSource: boolean
): boolean {
  return state.activeOwnerId > 0 && isUserScrollSource;
}

const APP_MOUSE_TEXT_SELECTION_PRESS_STATE: MouseTextSelectionPressState =
  createMouseTextSelectionPressState();

/** 为每个可选字文本实例分配唯一 ownerId，供全局滚动守卫精确释放 */
export function allocateAppMouseTextSelectionOwnerId(): number {
  return allocateMouseTextSelectionOwnerId(APP_MOUSE_TEXT_SELECTION_PRESS_STATE);
}

/** 登记鼠标左键按住可选字文本（供各页面滚动容器统一拦截 onWillScroll） */
export function markAppMouseTextSelectionPress(ownerId: number, pressing: boolean): void {
  markMouseTextSelectionPress(APP_MOUSE_TEXT_SELECTION_PRESS_STATE, ownerId, pressing);
}

/** 全局可选字文本鼠标按住期间是否应阻断用户驱动的滚动（程序化滚动始终放行） */
export function shouldBlockScrollForAppMouseTextSelection(isUserScrollSource: boolean): boolean {
  return shouldBlockScrollForMouseTextSelection(APP_MOUSE_TEXT_SELECTION_PRESS_STATE, isUserScrollSource);
}
