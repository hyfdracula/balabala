/**
 * 首页视频封面左右外边距纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认关闭自定义（`HOME_COVER_MARGIN_CUSTOM_DEFAULT = false`），100% 沿用手势/布局原有留白参数，零像素漂移；
 * - 开启后通过 0~32vp 无级滑块（步进 1vp）调节首页信息流封面的左右外边距，取值 0vp 时封面贴近屏幕边缘；
 * - 仅覆盖首页卡片网格的外边距，不改变卡片内圆角、标题区留白、列间距与番剧竖版海报布局。
 */

export const HOME_COVER_MARGIN_CUSTOM_DEFAULT: boolean = false;
export const HOME_COVER_MARGIN_DEFAULT_VP: number = 14;
export const HOME_COVER_MARGIN_MIN_VP: number = 0;
export const HOME_COVER_MARGIN_MAX_VP: number = 32;
export const HOME_COVER_MARGIN_STEP_VP: number = 1;

/** 归一化自定义边距数值，非法值安全回落默认 14vp，并夹紧到 0~32vp。 */
export function normalizeHomeCoverMarginVp(raw: number | undefined | null): number {
  if (raw === undefined || raw === null || !Number.isFinite(raw)) {
    return HOME_COVER_MARGIN_DEFAULT_VP;
  }
  const rounded: number = Math.round(raw);
  if (rounded < HOME_COVER_MARGIN_MIN_VP) {
    return HOME_COVER_MARGIN_MIN_VP;
  }
  if (rounded > HOME_COVER_MARGIN_MAX_VP) {
    return HOME_COVER_MARGIN_MAX_VP;
  }
  return rounded;
}

/**
 * 结算传给布局引擎的外边距覆盖值：
 * - 自定义开关关闭时返回 -1 表示不覆盖，完全沿用现有布局参数；
 * - 开启时返回归一化后的 0~32vp 实际边距。
 */
export function resolveHomeCoverMarginOverride(
  customOn: boolean | undefined | null,
  rawVp: number | undefined | null
): number {
  if (customOn !== true) {
    return -1;
  }
  return normalizeHomeCoverMarginVp(rawVp);
}

/** 设置行右侧简短展示文案。 */
export function homeCoverMarginShortLabel(
  customOn: boolean | undefined | null,
  rawVp: number | undefined | null
): string {
  if (customOn !== true) {
    return '默认';
  }
  return String(normalizeHomeCoverMarginVp(rawVp)) + 'vp';
}

/** 设置行副标题说明。 */
export function homeCoverMarginSubtitle(
  customOn: boolean | undefined | null,
  rawVp: number | undefined | null
): string {
  if (customOn !== true) {
    return '默认沿用现有封面左右留白；开启后可无级调节封面左右外边距，减小留白可让封面更宽';
  }
  return '当前自定义封面左右边距 ' + String(normalizeHomeCoverMarginVp(rawVp)) +
    'vp（0vp 贴边，最大 32vp），仅影响首页信息流视频封面网格';
}

/** 预览栏实时说明文案。 */
export function homeCoverMarginPreviewHint(
  customOn: boolean | undefined | null,
  rawVp: number | undefined | null
): string {
  if (customOn !== true) {
    return '沿用当前默认留白 · 开关关闭';
  }
  const vp: number = normalizeHomeCoverMarginVp(rawVp);
  if (vp === HOME_COVER_MARGIN_MIN_VP) {
    return '0vp · 封面完全贴边';
  }
  if (vp === HOME_COVER_MARGIN_DEFAULT_VP) {
    return String(vp) + 'vp · 与默认留白一致';
  }
  return String(vp) + 'vp · 左右各留 ' + String(vp) + 'vp';
}

/** 切换/滑动提交后的轻提示文案。 */
export function homeCoverMarginToastText(
  customOn: boolean | undefined | null,
  rawVp: number | undefined | null
): string {
  if (customOn !== true) {
    return '已恢复首页封面默认边距';
  }
  return '首页封面左右边距已设为 ' + String(normalizeHomeCoverMarginVp(rawVp)) + 'vp';
}
