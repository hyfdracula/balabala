/**
 * 首页视频卡片封面比例纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认保持 `'default'`（双列 1.72 / 三列 1.55 / 大封面 1.77 / 长条固定 92vp），严格遵守新旧体验并存原则，零像素漂移；
 * - 支持用户自由切换：
 *   - `'16:9'`：固定标准 16:9 宽屏比例（1.7778），16:9 视频封面全布局（双列 / 三列 / 大封面 / 长条）无左右裁切；
 *   - `'16:10'`：固定 16:10 经典比例（1.60），兼顾传统 16:10 封面与 16:9 封面观感；
 *   - `'4:3'`：固定 4:3 高画幅比例（1.3333），对齐官方移动端首页高封面比例，纵向展示更饱满。
 * - 仅作用于首页视频流卡片（推荐 / 热门 / 排行 / 直播 / 官方分区），自动避开番剧影视竖版海报（0.74）。
 */

export type HomeCoverAspectRatio = 'default' | '16:9' | '16:10' | '4:3';

export const HOME_COVER_ASPECT_DEFAULT: HomeCoverAspectRatio = 'default';
export const HOME_COVER_ASPECT_16_9: HomeCoverAspectRatio = '16:9';
export const HOME_COVER_ASPECT_16_10: HomeCoverAspectRatio = '16:10';
export const HOME_COVER_ASPECT_4_3: HomeCoverAspectRatio = '4:3';

export const HOME_LIST_COVER_WIDTH_REGULAR_VP: number = 148;
export const HOME_LIST_COVER_WIDTH_NARROW_VP: number = 124;
export const HOME_LIST_COVER_HEIGHT_DEFAULT_VP: number = 92;

export interface HomeCoverAspectOption {
  id: HomeCoverAspectRatio;
  domId: string;
  label: string;
  shortLabel: string;
  desc: string;
  badgeText: string;
}

export const HOME_COVER_ASPECT_OPTIONS: HomeCoverAspectOption[] = [
  {
    id: HOME_COVER_ASPECT_DEFAULT,
    domId: 'default',
    label: '默认（自适应列数）',
    shortLabel: '默认',
    desc: '保持原有比例（双列 1.72 / 三列 1.55 / 大封面 16:9 / 长条 1.61），兼顾一屏信息密度',
    badgeText: '自适应'
  },
  {
    id: HOME_COVER_ASPECT_16_9,
    domId: '16_9',
    label: '16:9 宽屏（标准无裁切）',
    shortLabel: '16:9',
    desc: '双列、三列、长条与大封面统一固定为 16:9 宽屏比例，标准 16:9 视频封面完整呈现不裁切',
    badgeText: '16:9'
  },
  {
    id: HOME_COVER_ASPECT_16_10,
    domId: '16_10',
    label: '16:10 经典比例',
    shortLabel: '16:10',
    desc: '统一固定为 16:10 均衡画幅，适配传统 16:10 封面并减轻 16:9 封面边缘裁切',
    badgeText: '16:10'
  },
  {
    id: HOME_COVER_ASPECT_4_3,
    domId: '4_3',
    label: '4:3 官方高画幅',
    shortLabel: '4:3',
    desc: '对齐官方移动端 4:3 高封面视觉，纵向画面更舒展；部分 16:9 封面会居中裁切左右边缘',
    badgeText: '4:3'
  }
];

/** 归一化首页封面比例配置枚举，兼容旧备份或全角冒号写法，非法值安全回落默认 `'default'`。 */
export function normalizeHomeCoverAspectRatio(raw: string | undefined | null): HomeCoverAspectRatio {
  if (raw === undefined || raw === null) {
    return HOME_COVER_ASPECT_DEFAULT;
  }
  const clean: string = raw.trim().replace('：', ':').toLowerCase();
  if (clean === '16:9' || clean === '16_9') {
    return HOME_COVER_ASPECT_16_9;
  }
  if (clean === '16:10' || clean === '16_10') {
    return HOME_COVER_ASPECT_16_10;
  }
  if (clean === '4:3' || clean === '4_3') {
    return HOME_COVER_ASPECT_4_3;
  }
  return HOME_COVER_ASPECT_DEFAULT;
}

/** 是否启用了非默认的固定首页封面比例。 */
export function isCustomHomeCoverAspectRatio(raw: string | undefined | null): boolean {
  return normalizeHomeCoverAspectRatio(raw) !== HOME_COVER_ASPECT_DEFAULT;
}

/** 生成纯字母数字下划线锚点后缀（供稳定组件 `.id(...)` 使用）。 */
export function homeCoverAspectDomId(raw: string | undefined | null): string {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  if (mode === HOME_COVER_ASPECT_16_9) {
    return '16_9';
  }
  if (mode === HOME_COVER_ASPECT_16_10) {
    return '16_10';
  }
  if (mode === HOME_COVER_ASPECT_4_3) {
    return '4_3';
  }
  return 'default';
}

/** 设置行右侧与胶囊展示用简短标签。 */
export function homeCoverAspectShortLabel(raw: string | undefined | null): string {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  if (mode === HOME_COVER_ASPECT_16_9) {
    return '16:9';
  }
  if (mode === HOME_COVER_ASPECT_16_10) {
    return '16:10';
  }
  if (mode === HOME_COVER_ASPECT_4_3) {
    return '4:3';
  }
  return '默认';
}

/** 完整档位名称。 */
export function homeCoverAspectFullLabel(raw: string | undefined | null): string {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  for (let i = 0; i < HOME_COVER_ASPECT_OPTIONS.length; i++) {
    if (HOME_COVER_ASPECT_OPTIONS[i].id === mode) {
      return HOME_COVER_ASPECT_OPTIONS[i].label;
    }
  }
  return HOME_COVER_ASPECT_OPTIONS[0].label;
}

/** 预览栏实时比例说明文案。 */
export function homeCoverAspectPreviewHint(raw: string | undefined | null): string {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  if (mode === HOME_COVER_ASPECT_16_9) {
    return '固定 16:9（1.78）· 标准宽屏不裁切';
  }
  if (mode === HOME_COVER_ASPECT_16_10) {
    return '固定 16:10（1.60）· 经典均衡比例';
  }
  if (mode === HOME_COVER_ASPECT_4_3) {
    return '固定 4:3（1.33）· 官方纵向高画幅';
  }
  return '默认自适应 · 双列 1.72 / 三列 1.55';
}

/** 切换档位后的轻提示文案。 */
export function homeCoverAspectToastText(raw: string | undefined | null): string {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  if (mode === HOME_COVER_ASPECT_16_9) {
    return '首页封面已设为 16:9 宽屏比例（标准 16:9 封面不裁切）';
  }
  if (mode === HOME_COVER_ASPECT_16_10) {
    return '首页封面已设为 16:10 经典比例';
  }
  if (mode === HOME_COVER_ASPECT_4_3) {
    return '首页封面已设为 4:3 官方高画幅比例';
  }
  return '首页封面比例已恢复默认（自适应列数）';
}

/** 统一计算长条布局下的左侧缩略图宽度（供 HomeLayoutCalc 与 MorphVideoCard 共享单一真相源）。 */
export function resolveHomeListCoverWidth(cardWidthVp: number): number {
  const safeW: number = Number.isFinite(cardWidthVp) && cardWidthVp > 0 ? cardWidthVp : 340;
  return safeW < 340 ? HOME_LIST_COVER_WIDTH_NARROW_VP : HOME_LIST_COVER_WIDTH_REGULAR_VP;
}

/** 解析指定布局模式与比例档位下的实际宽高比数值（width / height）。 */
export function resolveHomeCoverAspectNumber(
  raw: string | undefined | null,
  layoutMode: string
): number {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(raw);
  if (mode === HOME_COVER_ASPECT_16_9) {
    return 16 / 9;
  }
  if (mode === HOME_COVER_ASPECT_16_10) {
    return 16 / 10;
  }
  if (mode === HOME_COVER_ASPECT_4_3) {
    return 4 / 3;
  }
  if (layoutMode === 'large') {
    return 1.77;
  }
  if (layoutMode === 'grid3') {
    return 1.55;
  }
  if (layoutMode === 'list') {
    return HOME_LIST_COVER_WIDTH_REGULAR_VP / HOME_LIST_COVER_HEIGHT_DEFAULT_VP;
  }
  return 1.72;
}

/**
 * 统一结算首页卡片在四态布局（list / grid2 / grid3 / large）下的确定性封面高度（vp）：
 * - `'default'` 100% 保持原值（list=92、grid2=round(w/1.72)、grid3=round(w/1.55)、large=round(w/1.77)）；
 * - 固定比例档位下按精确比例换算：
 *   - `list` 保持稳定左侧缩略图宽度（148vp / 窄屏 124vp）避免挤压右侧标题，高度随比例缩放（16:9=83/70、16:10=93/78、4:3=111/93）；
 *   - `grid2` / `grid3` / `large` 严格按 `round(cardWidthVp / ratio)` 结算。
 */
export function resolveHomeCoverHeight(
  cardWidthVp: number,
  layoutMode: string,
  rawAspect: string | undefined | null
): number {
  const mode: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(rawAspect);
  const safeW: number = Number.isFinite(cardWidthVp) && cardWidthVp > 40 ? cardWidthVp : 160;
  if (layoutMode === 'list') {
    if (mode === HOME_COVER_ASPECT_DEFAULT) {
      return HOME_LIST_COVER_HEIGHT_DEFAULT_VP;
    }
    const listW: number = resolveHomeListCoverWidth(safeW);
    return Math.max(56, Math.round(listW / resolveHomeCoverAspectNumber(mode, 'list')));
  }
  return Math.max(48, Math.round(safeW / resolveHomeCoverAspectNumber(mode, layoutMode)));
}

/** 计算长条布局封面在信息区内的垂直居中补齐偏移（封面低于文字区时垂直居中，避免顶偏空档）。 */
export function resolveHomeListCoverTopOffset(infoH: number, coverH: number): number {
  if (!Number.isFinite(infoH) || !Number.isFinite(coverH) || infoH <= coverH) {
    return 0;
  }
  return Math.round((infoH - coverH) / 2);
}
