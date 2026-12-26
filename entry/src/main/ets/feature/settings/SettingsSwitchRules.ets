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
