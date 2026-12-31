/**
 * 播放页 / 预览卡 / 直播间 / 专栏视频标题与简介长按复制及自由选字纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 标题区：支持 420ms 长按一键复制完整视频/直播/专栏标题（`INTRO_TITLE_LONG_PRESS_DURATION_MS`），即使折叠截断仍复制全文，
 *   并通过 `titleLongPressActive` + 真实抬手/取消落锚冷却（`INTRO_TITLE_LONG_PRESS_TAP_COOLDOWN_MS`）彻底杜绝鸿蒙 API 26
 *   长按松手穿透触发头部 `.onClick()` 误展开/误折叠简介；
 * - 简介区：统一管理简介区系统原生自由选字（部分文字单独复制）与原生扩展菜单「复制全文」文案及 ID，
 *   不额外展示冗余的「复制简介」按钮与「长按正文可自由选字」提示文案；
 * - 管理 `IntroDescCopyGuardState` 防穿透守卫状态机：
 *   1. 折叠态轻点简介正文仍可平滑展开（遵守新旧体验并存原则）；
 *   2. 展开态轻点简介正文不误折叠，支持双击选词、拖选手柄及点击外链，折叠由标题/箭头头部区（预览卡为超长简介切换文案）明确触发；
 *   3. 激活选区或刚取消选区/刚完成复制/刚点外链/长按标题复制的冷却窗口内，阻断任何展开/收起误触；
 *   4. 仅在选区真正从激活变化（`active === true` 或 `true -> false`）时落冷却锚点，避免 ArkUI 偶发 `false -> false` 空回调误伤折叠态单击展开。
 */

export const INTRO_TITLE_LONG_PRESS_DURATION_MS: number = 420;
export const INTRO_TITLE_LONG_PRESS_TAP_COOLDOWN_MS: number = 450;
export const INTRO_DESC_COPY_ALL_MENU_ID: string = 'balabala_intro_desc_copy_all';
export const INTRO_DESC_COPY_ALL_MENU_LABEL: string = '复制全文';
export const INTRO_DESC_COLLAPSED_MAX_LINES: number = 2;
export const INTRO_DESC_EXPANDED_MAX_LINES: number = 0;
export const INTRO_DESC_LINK_TAP_COOLDOWN_MS: number = 280;
export const INTRO_DESC_SELECTION_TAP_COOLDOWN_MS: number = 420;
export const PREVIEW_DESC_TOGGLE_MIN_LENGTH: number = 72;

export interface IntroDescCopyGuardState {
  textSelecting: boolean;
  selectingOnTouchDown: boolean;
  descMousePressing: boolean;
  lastLinkTapAt: number;
  lastSelectionGuardAt: number;
  titleLongPressActive: boolean;
  lastTitleLongPressGuardAt: number;
}

export function createIntroDescCopyGuardState(): IntroDescCopyGuardState {
  return {
    textSelecting: false,
    selectingOnTouchDown: false,
    descMousePressing: false,
    lastLinkTapAt: 0,
    lastSelectionGuardAt: 0,
    titleLongPressActive: false,
    lastTitleLongPressGuardAt: 0
  };
}

/** 解析长按视频/直播/专栏标题应写入剪贴板的完整标题文本（拒绝纯空白，修剪首尾空白并保留内部空格与符号） */
export function resolveIntroTitleCopyText(rawTitle: string): string {
  const clean: string = rawTitle.trim();
  return clean !== '' ? clean : '';
}

/** 当前视频/直播/专栏标题是否可触发长按复制（首帧即支持 `param.title`，无需等待详情接口返回） */
export function shouldEnableIntroTitleCopy(rawTitle: string): boolean {
  return resolveIntroTitleCopyText(rawTitle) !== '';
}

/** 长按标题复制成功轻提示文案（区分点播/番剧与直播间） */
export function resolveIntroTitleCopyToast(isLive: boolean = false): string {
  return isLive ? '已复制直播间标题' : '已复制视频标题';
}

/** 长按专栏标题复制成功轻提示文案 */
export function resolveArticleTitleCopyToast(): string {
  return '已复制专栏标题';
}

/** 标题头部区收到 `TouchType.Down` 时复位上一轮可能残留的长按活跃态，开始新一轮触摸周期 */
export function markIntroTitleTouchDown(state: IntroDescCopyGuardState): void {
  state.titleLongPressActive = false;
}

/** 记录标题长按复制触发（按住期间持续阻断头部点击，避免松手误触展开/收起简介） */
export function markIntroTitleLongPressStart(state: IntroDescCopyGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.titleLongPressActive = true;
  if (ts > 0) {
    state.lastTitleLongPressGuardAt = ts;
  }
}

/** 记录标题长按被手势系统取消（兜底清除活跃态并刷新冷却锚点） */
export function markIntroTitleLongPressCancel(state: IntroDescCopyGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.titleLongPressActive = false;
  if (ts > 0) {
    state.lastTitleLongPressGuardAt = ts;
  }
}

/**
 * 标题头部区收到 `TouchType.Up` / `TouchType.Cancel` 时结算本轮长按态：
 * 鸿蒙 API 26 下 `LongPressGesture({ repeat: false })` 在达到 420ms 时紧随 `onAction` 结束识别，
 * 若继续按住超过冷却窗口（如 1.5s）后松手会穿透触发父容器 `.onClick()`；
 * 仅在真实抬手/取消时落锚刷新 `lastTitleLongPressGuardAt`，确保任意按住时长松手均 100% 拦截误触，且普通轻点零干扰。
 */
export function markIntroTitleTouchFinish(state: IntroDescCopyGuardState, nowMs: number): void {
  if (!state.titleLongPressActive) {
    return;
  }
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.titleLongPressActive = false;
  if (ts > 0) {
    state.lastTitleLongPressGuardAt = ts;
  }
}

/** 简介正文行上限：折叠态保持 2 行紧凑展示，展开态返回 0（交由 RichEmoteText 展示完整全文，消除旧 30 行硬截断） */
export function resolveIntroDescMaxLines(descExpanded: boolean): number {
  return descExpanded ? INTRO_DESC_EXPANDED_MAX_LINES : INTRO_DESC_COLLAPSED_MAX_LINES;
}

/** 当前视频/番剧简介是否存在可复制的有效正文 */
export function shouldEnableIntroDescCopy(hasDetail: boolean, desc: string): boolean {
  return hasDetail && desc.trim() !== '';
}

/** 预览卡简介是否需要展示「展开简介 / 收起简介」切换入口（短单行简介零额外操作行） */
export function shouldShowPreviewDescToggle(desc: string): boolean {
  const clean: string = desc.trim();
  if (clean === '') {
    return false;
  }
  return clean.length > PREVIEW_DESC_TOGGLE_MIN_LENGTH || clean.indexOf('\n') >= 0;
}

/** 解析原生扩展菜单「复制全文」应写入剪贴板的完整原始简介文本（保留内部换行与格式，拒绝纯空白） */
export function resolveIntroDescCopyAllText(rawDesc: string): string {
  if (rawDesc.trim() === '') {
    return '';
  }
  return rawDesc;
}

/** 整段简介复制成功轻提示文案 */
export function resolveIntroDescCopyAllToast(): string {
  return '已复制全部简介';
}

/** 系统原生自由选字复制后的提示文案（区分选中部分片段与全选整段） */
export function resolveIntroDescPartialCopyToast(copied: string, fullDesc: string): string {
  const cleanCopied: string = copied.trim();
  if (cleanCopied === '') {
    return '';
  }
  const cleanFull: string = fullDesc.trim();
  if (cleanFull !== '' && cleanCopied === cleanFull) {
    return '已复制全部简介';
  }
  return '已复制选中内容';
}

/** 记录手指按下瞬间是否处于选字激活态，用于防止点击正文取消选区时同帧误触展开/收起 */
export function markIntroDescTouchDown(state: IntroDescCopyGuardState): void {
  state.selectingOnTouchDown = state.textSelecting;
}

/**
 * 记录鼠标在简介正文上的按住/松开状态：
 * 用于鼠标左键拖选文字期间阻断简介 List 的拖动滚动（滚轮/滚动条不受影响），
 * 避免桌面/2in1 场景下系统把鼠标左键拖动同时分发给 Text 选字与 List 滚动。
 */
export function markIntroDescMousePress(state: IntroDescCopyGuardState, pressing: boolean): void {
  state.descMousePressing = pressing;
}

/**
 * 简介正文处于鼠标左键按住状态时，是否阻断简介 List 的用户滚动：
 * - 仅阻断鼠标拖选期间由用户输入触发的滚动（拖动/惯性/滚轮/滚动条），
 *   放行程序化滚动（SCROLLER/SCROLLER_ANIMATION）与松手后的后续正常滚动；
 * - 松手后（含取消/失焦兜底）立即放行，不依赖选区是否仍然保留。
 */
export function shouldBlockIntroListScrollForDescMouseSelection(
  state: IntroDescCopyGuardState,
  isUserScrollSource: boolean
): boolean {
  return state.descMousePressing && isUserScrollSource;
}

/** 记录点击简介内可跳转链接，短时阻断外层展开/收起切换 */
export function markIntroDescLinkTap(state: IntroDescCopyGuardState, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  if (ts > 0) {
    state.lastLinkTapAt = ts;
  }
}

/**
 * 记录简介正文选区状态变更：
 * 仅当进入选区（`active === true`）或刚退出真实选区（`wasActive === true && !active`）时刷新冷却锚点，
 * 过滤无选区单击偶发的 `false -> false` 回调，防止误阻断折叠态轻点展开。
 */
export function markIntroDescSelectionChange(
  state: IntroDescCopyGuardState,
  active: boolean,
  nowMs: number
): boolean {
  const wasActive: boolean = state.textSelecting;
  state.textSelecting = active;
  if (!active && !wasActive) {
    return false;
  }
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  if (ts > 0) {
    state.lastSelectionGuardAt = ts;
  }
  return wasActive !== active;
}

/** 记录完成部分复制或整段复制后收尾状态 */
export function markIntroDescCopied(state: IntroDescCopyGuardState, nowMs: number): void {
  state.textSelecting = false;
  state.selectingOnTouchDown = false;
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  if (ts > 0) {
    state.lastSelectionGuardAt = ts;
  }
}

/** 切视频 / 切页签 / 进全屏 / 销毁时清空全部瞬态选字与标题长按守卫 */
export function resetIntroDescCopyGuard(state: IntroDescCopyGuardState): void {
  state.textSelecting = false;
  state.selectingOnTouchDown = false;
  state.descMousePressing = false;
  state.lastLinkTapAt = 0;
  state.lastSelectionGuardAt = 0;
  state.titleLongPressActive = false;
  state.lastTitleLongPressGuardAt = 0;
}

function isWithinCooldown(anchorMs: number, nowMs: number, cooldownMs: number): boolean {
  if (anchorMs <= 0 || !Number.isFinite(nowMs) || !Number.isFinite(cooldownMs) || cooldownMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - anchorMs;
  return elapsed >= 0 && elapsed < cooldownMs;
}

/**
 * 点击标题/统计/折叠箭头头部区时是否允许切换简介展开态：
 * - 若当前处于选字态、刚取消选区/点链接、或刚触发标题长按复制，先拦截本次点击，避免误触展开或折叠简介。
 */
export function shouldAllowIntroHeaderTapToggle(
  state: IntroDescCopyGuardState,
  nowMs: number,
  selectionCooldownMs: number = INTRO_DESC_SELECTION_TAP_COOLDOWN_MS,
  linkCooldownMs: number = INTRO_DESC_LINK_TAP_COOLDOWN_MS,
  titleLongPressCooldownMs: number = INTRO_TITLE_LONG_PRESS_TAP_COOLDOWN_MS
): boolean {
  if (state.textSelecting || state.titleLongPressActive) {
    return false;
  }
  if (isWithinCooldown(state.lastTitleLongPressGuardAt, nowMs, titleLongPressCooldownMs)) {
    return false;
  }
  if (isWithinCooldown(state.lastLinkTapAt, nowMs, linkCooldownMs)) {
    return false;
  }
  if (isWithinCooldown(state.lastSelectionGuardAt, nowMs, selectionCooldownMs)) {
    return false;
  }
  return true;
}

/**
 * 在简介正文区域发生单击（`parallelGesture(TapGesture)`）时是否允许触发展开：
 * - 已展开时返回 `false`，避免阅读/双击选词/点链接边缘时误折叠；
 * - 折叠态在非选区、非取消选区瞬间、非点击外链冷却期内返回 `true`，完整保留原有轻点展开体验。
 */
export function shouldAllowIntroDescBodyTapExpand(
  state: IntroDescCopyGuardState,
  descExpanded: boolean,
  nowMs: number,
  selectionCooldownMs: number = INTRO_DESC_SELECTION_TAP_COOLDOWN_MS,
  linkCooldownMs: number = INTRO_DESC_LINK_TAP_COOLDOWN_MS
): boolean {
  if (descExpanded) {
    return false;
  }
  if (state.textSelecting || state.selectingOnTouchDown) {
    return false;
  }
  if (isWithinCooldown(state.lastLinkTapAt, nowMs, linkCooldownMs)) {
    return false;
  }
  if (isWithinCooldown(state.lastSelectionGuardAt, nowMs, selectionCooldownMs)) {
    return false;
  }
  return true;
}
