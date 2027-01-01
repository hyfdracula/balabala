import { normalizeAppearanceThemeMode } from '../../common/ThemeAppearance';

/**
 * 统一设置开关 `SettingsSwitch` 的 `Toggle.onChange` 幂等与防反选决策（纯逻辑，零 UI 依赖）。
 */
export interface SettingsSwitchChangeDecision {
  shouldDispatch: boolean;
  nextLocalIsOn: boolean;
}

/**
 * 评估一次来自原生 `Toggle.onChange(incomingVal)` 的回调：
 * - 禁用态或回调值与当前已知状态一致时静默忽略，防止外部属性重渲染触发反馈环；
 * - 有效用户切换时返回 `shouldDispatch = true` 与 `nextLocalIsOn = incomingVal`，
 *   要求宿主开关在调用 `onChanged(val)` 之前立即将本地 `@Prop isOn` 同步为 `nextLocalIsOn`，
 *   避免 `onChanged` 内同步触发全局主题/外观重渲染时因父级 `@Prop` 跨帧下发延迟，
 *   导致原生 `Toggle` 被旧 `isOn` 覆盖回弹并派发反向 `onChange`（#646）。
 */
export function evaluateSettingsSwitchChange(
  incomingVal: boolean,
  currentIsOn: boolean,
  disabled: boolean
): SettingsSwitchChangeDecision {
  if (disabled || incomingVal === currentIsOn) {
    return {
      shouldDispatch: false,
      nextLocalIsOn: currentIsOn
    };
  }
  return {
    shouldDispatch: true,
    nextLocalIsOn: incomingVal
  };
}

export interface PureBlackDarkToggleDecision {
  pureBlackDark: boolean;
  nextThemeMode: string;
  requestThemeSwitch: boolean;
}

/** 只在用户主动开启时联动。加载、导入和重置保留跟随系统与纯黑偏好的独立语义。 */
export function evaluatePureBlackDarkToggle(
  enable: boolean,
  currentThemeMode: string,
  effectiveDark: boolean
): PureBlackDarkToggleDecision {
  const mode: string = normalizeAppearanceThemeMode(currentThemeMode);
  const switchToDark: boolean = enable && !effectiveDark && mode !== 'light';
  return {
    pureBlackDark: enable,
    nextThemeMode: switchToDark ? 'dark' : mode,
    requestThemeSwitch: switchToDark
  };
}

export function pureBlackDarkToggleSubtitle(mode: string, effectiveDark: boolean, enabled: boolean): string {
  const current: string = normalizeAppearanceThemeMode(mode);
  if (current === 'light') {
    return '当前固定为浅色主题，切至「深色」或「跟随系统」后可用';
  }
  if (current === 'auto' && !effectiveDark) {
    return enabled
      ? '当前跟随系统使用浅色，关闭后再开启可立即切换为纯黑深色'
      : '开启后将立即切换为纯黑深色，背景为 #000000';
  }
  return '深色模式下采用 #000000 纯黑背景，护眼且更省电';
}
