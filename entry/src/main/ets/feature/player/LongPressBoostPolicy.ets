/**
 * 触屏/键盘/Story 共享的长按倍速配置归一化纯逻辑：
 * - 合法区间 (0.5, 8.0] 内按用户配置生效，避免各视频舞台各自维护一份魔法区间导致行为漂移；
 * - 非法、非有限值统一回退 2.0x 安全默认。
 */

export const LONG_PRESS_BOOST_DEFAULT_SPEED: number = 2.0;

export function normalizeLongPressBoostSpeed(configuredSpeed: number): number {
  if (Number.isFinite(configuredSpeed) && configuredSpeed > 0.5 && configuredSpeed <= 8.0) {
    return configuredSpeed;
  }
  return LONG_PRESS_BOOST_DEFAULT_SPEED;
}
