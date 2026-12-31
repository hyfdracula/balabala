/**
 * UP 主个人空间头像点击/长按交互与链接归一化纯逻辑规则（零 HarmonyOS SDK 依赖，供 UpSpacePage 与 Node 回归单测共用）。
 *
 * 交互契约：
 * 1. 非直播态（常规个人空间）：点击头像直接调起全站高清大图查看器（支持一镜到底圆形展开、缩放、清晰度切换、保存与分享）；
 * 2. 直播态（头像带粉圈与「直播中」徽标）：单点保留既有「进入直播间」习惯（新旧体验并存），长按仍可查看高清头像；
 * 3. 兼容鸿蒙 API 26 `LongPressGesture({ repeat: false })` 达时长即结束识别特性：仅在真实抬手/取消时落锚刷新冷却时间戳，
 *    避免长按超过冷却窗口后松手穿透触发 `.onClick()` 误跳直播间。
 */

export const UP_SPACE_AVATAR_SIZE_VP: number = 56;
export const UP_SPACE_AVATAR_RADIUS_VP: number = 28;
export const UP_SPACE_AVATAR_LONG_PRESS_MS: number = 420;
export const UP_SPACE_AVATAR_LONG_PRESS_TAP_COOLDOWN_MS: number = 450;

export type UpSpaceAvatarAction = 'open_live' | 'open_big_image' | 'none';

export interface UpSpaceAvatarLongPressGuard {
  active: boolean;
  lastGuardAt: number;
}

export interface UpSpaceAvatarTapInput {
  liveStatus?: number | null;
  liveRoomId?: number | null;
  infoFace?: string | null;
  paramFace?: string | null;
  longPressActive: boolean;
  lastLongPressGuardAt: number;
  nowMs: number;
}

export function createUpSpaceAvatarLongPressGuard(): UpSpaceAvatarLongPressGuard {
  return {
    active: false,
    lastGuardAt: 0
  };
}

/** 判断空间资料当前是否处于可直达直播间的开播状态 */
export function isUpSpaceLiveActive(
  liveStatus: number | undefined | null,
  liveRoomId: number | undefined | null
): boolean {
  return liveStatus === 1 &&
    liveRoomId !== undefined &&
    liveRoomId !== null &&
    Number.isFinite(liveRoomId) &&
    liveRoomId > 0;
}

/** 归一化空间头像链接：去除首尾空白并将 // 或 http:// 升级为 https://，保留已有缩略后缀供 Hero 零闪首帧复用 */
export function normalizeUpSpaceAvatarUrl(raw: string | undefined | null): string {
  if (raw === undefined || raw === null) {
    return '';
  }
  let u: string = raw.trim();
  if (u === '') {
    return '';
  }
  if (u.startsWith('//')) {
    u = 'https:' + u;
  } else if (u.startsWith('http://')) {
    u = 'https://' + u.substring(7);
  }
  return u;
}

/** 优先取空间接口已返回的头像，接口尚未回包时回退路由入参头像 */
export function resolveUpSpaceAvatarUrl(
  infoFace: string | undefined | null,
  paramFace: string | undefined | null
): string {
  const primary: string = normalizeUpSpaceAvatarUrl(infoFace);
  if (primary !== '') {
    return primary;
  }
  return normalizeUpSpaceAvatarUrl(paramFace);
}

/** 记录头像长按触发：置活跃标志并写入起始拦截时间戳 */
export function markUpSpaceAvatarLongPressStart(state: UpSpaceAvatarLongPressGuard, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.active = true;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 记录头像长按被系统手势取消：退出活跃态并刷新短冷却锚点 */
export function markUpSpaceAvatarLongPressCancel(state: UpSpaceAvatarLongPressGuard, nowMs: number): void {
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.active = false;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 头像容器收到 TouchType.Up / Cancel 时结算长按态，确保按住任意时长松手均不会穿透触发 onClick */
export function markUpSpaceAvatarTouchFinish(state: UpSpaceAvatarLongPressGuard, nowMs: number): void {
  if (!state.active) {
    return;
  }
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : 0;
  state.active = false;
  if (ts > 0) {
    state.lastGuardAt = ts;
  }
}

/** 判定当前 onClick 是否应被长按防穿透保护拦截 */
export function shouldSuppressUpSpaceAvatarTap(
  longPressActive: boolean,
  lastLongPressGuardAt: number,
  nowMs: number
): boolean {
  if (longPressActive) {
    return true;
  }
  if (!Number.isFinite(lastLongPressGuardAt) || lastLongPressGuardAt <= 0) {
    return false;
  }
  const safeNow: number = Number.isFinite(nowMs) ? nowMs : 0;
  const elapsed: number = safeNow - lastLongPressGuardAt;
  return elapsed >= 0 && elapsed < UP_SPACE_AVATAR_LONG_PRESS_TAP_COOLDOWN_MS;
}

/** 裁决空间头像点击行为 */
export function resolveUpSpaceAvatarTapAction(input: UpSpaceAvatarTapInput): UpSpaceAvatarAction {
  if (shouldSuppressUpSpaceAvatarTap(input.longPressActive, input.lastLongPressGuardAt, input.nowMs)) {
    return 'none';
  }
  if (isUpSpaceLiveActive(input.liveStatus, input.liveRoomId)) {
    return 'open_live';
  }
  if (resolveUpSpaceAvatarUrl(input.infoFace, input.paramFace) !== '') {
    return 'open_big_image';
  }
  return 'none';
}

/** 裁决空间头像长按行为（无论是否开播，只要有有效头像均可直达高清大图） */
export function resolveUpSpaceAvatarLongPressAction(
  infoFace: string | undefined | null,
  paramFace: string | undefined | null
): UpSpaceAvatarAction {
  return resolveUpSpaceAvatarUrl(infoFace, paramFace) !== '' ? 'open_big_image' : 'none';
}

/** 解析空间头像无障碍朗读文案 */
export function resolveUpSpaceAvatarAccessibilityText(
  liveStatus: number | undefined | null,
  liveRoomId: number | undefined | null,
  hasFace: boolean
): string {
  if (isUpSpaceLiveActive(liveStatus, liveRoomId)) {
    return hasFace ? '进入直播间，长按查看高清头像' : '进入直播间';
  }
  return hasFace ? '查看高清头像' : '用户头像';
}
