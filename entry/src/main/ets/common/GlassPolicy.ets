/**
 * 全局沉浸光感强度常量与悬浮玻璃对比度策略（纯函数，无任何 UI / SDK 依赖，可直接被 Node 单测加载）。
 * `Mat.ets` 统一 re-export 本文件全部常量与函数，业务侧继续从 `Mat` 引用即可。
 */

export const GLASS_STRENGTH_MIN: number = 0;
export const GLASS_STRENGTH_MAX: number = 100;
export const GLASS_STRENGTH_DEFAULT: number = 80;
/** 全局沉浸光感开启系统自动随底色变深反色的强度阈值（≥60% 启用自动反色，<60% 采用固定高对比磨砂） */
export const GLASS_INVERT_THRESHOLD: number = 60;

/**
 * 全局悬浮顶栏与底栏沉浸光感反色过渡模式（#780）：
 * - 'smooth'      : 柔顺防跳变（默认推荐）：关闭 OHOS RenderService `HeteroColorPicker` 的离散二值 `colorInvert` 黑白翻转，
 *                   保留原生 `ImmersiveMaterial` 硬件折射、边缘高光、按压弹性形变与点光源，配合柔焦扩散与连续浅白/烟熏薄纱，
 *                   使黑白视频封面与浅色卡片划过顶栏和底栏时以 120Hz 物理折射连续渐变，消除黑白突变、多胶囊异步闪跳与额外采样开销；
 * - 'auto_invert' : 原生自动反色（旧版兼容）：保留浅色主题且光感强度 >= 60% 时启用系统 `colorInvert` 自动翻转文字与图标极性的原行为。
 */
export type FloatingGlassInvertMode = 'smooth' | 'auto_invert';

export const FLOATING_GLASS_INVERT_SMOOTH: FloatingGlassInvertMode = 'smooth';
export const FLOATING_GLASS_INVERT_AUTO: FloatingGlassInvertMode = 'auto_invert';
export const FLOATING_GLASS_INVERT_DEFAULT: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_SMOOTH;

export interface FloatingGlassInvertModeMeta {
  id: FloatingGlassInvertMode;
  label: string;
  shortLabel: string;
  badge: string;
  desc: string;
}

export const FLOATING_GLASS_INVERT_OPTIONS: FloatingGlassInvertModeMeta[] = [
  {
    id: FLOATING_GLASS_INVERT_SMOOTH,
    label: '柔顺防跳变',
    shortLabel: '柔顺防跳变',
    badge: '默认推荐',
    desc: '关闭系统二值黑白反色，保留原生液态玻璃折射与按压流光，黑白背景划过顶栏与底栏时平滑连续渐变并减少背景采样开销'
  },
  {
    id: FLOATING_GLASS_INVERT_AUTO,
    label: '原生自动反色',
    shortLabel: '原生反色',
    badge: '旧版动态反色',
    desc: '保留原版浅色模式 >= 60% 强度下的系统自动反色，文字图标随背景明暗动态黑白翻转（黑白交界处可能出现阶跃切换）'
  }
];

export function normalizeFloatingGlassInvertMode(raw: string | undefined): FloatingGlassInvertMode {
  if (raw !== undefined && raw.trim().toLowerCase() === FLOATING_GLASS_INVERT_AUTO) {
    return FLOATING_GLASS_INVERT_AUTO;
  }
  return FLOATING_GLASS_INVERT_DEFAULT;
}

export function floatingGlassInvertModeMeta(raw: string | undefined): FloatingGlassInvertModeMeta {
  const id: FloatingGlassInvertMode = normalizeFloatingGlassInvertMode(raw);
  for (let i = 0; i < FLOATING_GLASS_INVERT_OPTIONS.length; i++) {
    if (FLOATING_GLASS_INVERT_OPTIONS[i].id === id) {
      return FLOATING_GLASS_INVERT_OPTIONS[i];
    }
  }
  return FLOATING_GLASS_INVERT_OPTIONS[0];
}

export function floatingGlassInvertModeLabel(raw: string | undefined): string {
  return floatingGlassInvertModeMeta(raw).label;
}

export function floatingGlassInvertModeShortLabel(raw: string | undefined): string {
  return floatingGlassInvertModeMeta(raw).shortLabel;
}

/**
 * 结合用户选择的全局悬浮光感反色模式判定是否启用原生 `colorInvert`：
 * - `'smooth'`（默认）：始终关闭二值自动反色，杜绝黑白背景划过时的突兀跳变与 `HeteroColorPicker` 采样开销；
 * - `'auto_invert'`：委托 `floatingGlassInvertAllowed`，仅浅色主题且强度 >= 60%、非低算力档启用原生反色。
 */
export function floatingGlassModeInvertAllowed(
  dark: boolean,
  strength: number,
  lowCompute: boolean,
  mode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT
): boolean {
  if (normalizeFloatingGlassInvertMode(mode) === FLOATING_GLASS_INVERT_SMOOTH) {
    return false;
  }
  return floatingGlassInvertAllowed(dark, strength, lowCompute);
}

/**
 * 柔顺防跳变模式（`colorInvert = false`）下高强度（60%~100%）悬浮玻璃赋色透明度（0..255）：
 * - 深色主题沿用 `darkFloatingGlassTintAlpha`（0x6E..0x46 烟熏暗底，亮封面上浅色前景始终清晰）；
 * - 浅色主题在 60% 精准衔接低强度磨砂（0x64），随强度提升连续减薄至 80%（0x52）与 100%（0x40），
 *   消除 60% 边界阶跃，同时在纯黑视频封面划过时仍保证深色前景清晰可读与 120Hz 连续明暗过渡。
 */
export function smoothFloatingGlassTintAlpha(dark: boolean, strength: number, isSoft: boolean): number {
  if (dark) {
    return darkFloatingGlassTintAlpha(strength, isSoft);
  }
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, safe));
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  const base: number = 0x40 + frac * (0x64 - 0x40);
  return Math.round(Math.min(0x78, base + (isSoft ? 0x0C : 0)));
}

/**
 * 判定全局悬浮玻璃在 75%~89% 强度区间是否优先采用 `ImmersiveStyle.THIN` 柔焦扩散：
 * - `'smooth'` 模式下 75%~89%（含默认 80%）优先 `THIN`，黑白交界划过胶囊时光学模糊与明暗混合更柔和，>=90% 非轻柔档仍进入 `ULTRA_THIN`；
 * - `'auto_invert'` 保持既有 `isSoft && strength < 90` 判定不变。
 */
export function floatingGlassUsesThinDiffusion(
  isSoft: boolean,
  strength: number,
  mode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT
): boolean {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  if (safe >= 90) {
    return false;
  }
  if (normalizeFloatingGlassInvertMode(mode) === FLOATING_GLASS_INVERT_SMOOTH) {
    return true;
  }
  return isSoft;
}

/**
 * 播放页光感通透与反色档次（覆盖播放画面控制按钮、竖屏连刷互动圆钮与播放页信息区悬浮胶囊）：
 * - 'stable'   : 稳态高对比（默认，保持 #382 / #416 现有策略：视频舞台关闭反色并保留烟熏暗底，信息区锁定极性防滚动闪跳）
 * - 'balanced' : 均衡通透反色（恢复浅色信息区胶囊原生自动反色并减轻薄纱，视频与连刷按钮改用轻透薄纱，兼顾通透与亮画面可读性）
 * - 'crystal'  : 极致纯透反色（高光感强度下移除赋色薄纱，还原零赋色纯原生超薄液态玻璃折射，浅色信息区实时自动反色，视频按钮保持高对比浅色前景防黑边隐身）
 */
export type PlayerGlassTier = 'stable' | 'balanced' | 'crystal';

export const PLAYER_GLASS_TIER_STABLE: PlayerGlassTier = 'stable';
export const PLAYER_GLASS_TIER_BALANCED: PlayerGlassTier = 'balanced';
export const PLAYER_GLASS_TIER_CRYSTAL: PlayerGlassTier = 'crystal';
export const PLAYER_GLASS_TIER_DEFAULT: PlayerGlassTier = PLAYER_GLASS_TIER_STABLE;

export interface PlayerGlassTierMeta {
  id: PlayerGlassTier;
  label: string;
  shortLabel: string;
  badge: string;
  desc: string;
}

export const PLAYER_GLASS_TIER_OPTIONS: PlayerGlassTierMeta[] = [
  {
    id: PLAYER_GLASS_TIER_STABLE,
    label: '稳态高对比',
    shortLabel: '稳态高对比',
    badge: '默认推荐',
    desc: '保持现有高对比稳态方案：播放画面按钮与手势浮层保留烟熏暗底防白屏发白，信息区胶囊锁定极性防滚动闪跳'
  },
  {
    id: PLAYER_GLASS_TIER_BALANCED,
    label: '均衡通透反色',
    shortLabel: '均衡通透',
    badge: '通透 + 浅色反色',
    desc: '恢复浅色信息区胶囊原生自动反色并减轻底纱，视频与连刷按钮改用轻透薄纱，兼顾通透光感与亮画面可读性'
  },
  {
    id: PLAYER_GLASS_TIER_CRYSTAL,
    label: '极致纯透反色',
    shortLabel: '极致纯透',
    badge: '零赋色折射',
    desc: '高光感强度下移除赋色薄纱，还原纯原生超薄液态玻璃折射，浅色信息区实时自动反色，视频按钮保持清晰浅色前景'
  }
];

export function normalizePlayerGlassTier(raw: string | undefined): PlayerGlassTier {
  if (raw === PLAYER_GLASS_TIER_BALANCED) {
    return PLAYER_GLASS_TIER_BALANCED;
  }
  if (raw === PLAYER_GLASS_TIER_CRYSTAL) {
    return PLAYER_GLASS_TIER_CRYSTAL;
  }
  return PLAYER_GLASS_TIER_DEFAULT;
}

export function playerGlassTierMeta(raw: string | undefined): PlayerGlassTierMeta {
  const id: PlayerGlassTier = normalizePlayerGlassTier(raw);
  for (let i = 0; i < PLAYER_GLASS_TIER_OPTIONS.length; i++) {
    if (PLAYER_GLASS_TIER_OPTIONS[i].id === id) {
      return PLAYER_GLASS_TIER_OPTIONS[i];
    }
  }
  return PLAYER_GLASS_TIER_OPTIONS[0];
}

export function playerGlassTierLabel(raw: string | undefined): string {
  return playerGlassTierMeta(raw).label;
}

export function playerGlassTierShortLabel(raw: string | undefined): string {
  return playerGlassTierMeta(raw).shortLabel;
}

/** 播放页信息区悬浮胶囊是否锁定稳态极性（仅默认 'stable' 档关闭反色并保留白纱/暗纱防闪跳）。 */
export function playerPanelGlassUsesStablePolarity(tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT): boolean {
  return normalizePlayerGlassTier(tier) === PLAYER_GLASS_TIER_STABLE;
}

/**
 * 播放页信息区悬浮光感胶囊（PlayerPanelHeader / 右下发布圆钮）是否允许原生随底色自动反色：
 * - 'stable'（默认）：沿用 #416 锁定策略返回 false，杜绝隐藏再呼出或贴近黑边时的黑白闪跳；
 * - 'balanced' / 'crystal'：与全局悬浮胶囊对齐，浅色主题且强度 >= 60%、非低算力档时恢复原生自动反色。
 */
export function playerPanelGlassInvertAllowed(
  dark: boolean,
  strength: number,
  lowCompute: boolean,
  tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT
): boolean {
  if (playerPanelGlassUsesStablePolarity(tier)) {
    return false;
  }
  return floatingGlassInvertAllowed(dark, strength, lowCompute);
}

/**
 * 播放页信息区高强度悬浮玻璃赋色透明度（0..255，返回 -1 表示零赋色 `materialColor = undefined` 纯原生折射）：
 * - 'stable'（默认）：沿用 `stableFloatingGlassTintAlpha`；
 * - 'balanced'：浅色主题轻薄白纱（0x10..0x34），深色主题轻柔暗纱（0x32..0x5A）；
 * - 'crystal'：浅色主题 >=80%（轻柔档 >=90%）零赋色纯原生液态玻璃折射，深色主题保持极轻暗纱（0x20..0x44）。
 */
export function playerPanelGlassTintAlpha(
  dark: boolean,
  strength: number,
  isSoft: boolean,
  tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT
): number {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, safe));
  const resolved: PlayerGlassTier = normalizePlayerGlassTier(tier);
  if (resolved === PLAYER_GLASS_TIER_STABLE) {
    return Math.round(stableFloatingGlassTintAlpha(dark, s, isSoft));
  }
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  if (resolved === PLAYER_GLASS_TIER_BALANCED) {
    if (dark) {
      const base: number = 0x32 + frac * (0x5A - 0x32);
      return Math.round(Math.min(0x6E, base + (isSoft ? 0x0E : 0)));
    }
    const base: number = 0x10 + frac * (0x34 - 0x10);
    return Math.round(Math.min(0x46, base + (isSoft ? 0x0C : 0)));
  }
  if (dark) {
    const base: number = 0x20 + frac * (0x44 - 0x20);
    return Math.round(Math.min(0x58, base + (isSoft ? 0x0C : 0)));
  }
  const zeroFloor: number = isSoft ? 90 : 80;
  if (s >= zeroFloor) {
    return -1;
  }
  const cFrac: number = (zeroFloor - s) / (zeroFloor - GLASS_INVERT_THRESHOLD);
  const base: number = 0x06 + cFrac * (0x1C - 0x06);
  return Math.round(Math.min(0x2A, base + (isSoft ? 0x08 : 0)));
}

/**
 * 悬浮胶囊 / 标题胶囊 / 底部导航胶囊（页面内容之上，而非视频舞台之上）是否允许原生随底色自动反色：
 * - 深色主题下页面底色本身为深色，系统反色会把前景压成中灰，导致暗底灰字对比度过低，因此深色主题一律关闭反色、改用固定高对比浅色前景；
 * - 浅色主题且强度 >= 60%（默认 80%）、非低算力档时保留原生反色。
 * 视频舞台浮层（Story 圆钮 / 播放控制）始终压在视频画面上，不走本策略。
 */
export function floatingGlassInvertAllowed(dark: boolean, strength: number, lowCompute: boolean): boolean {
  if (dark || lowCompute) {
    return false;
  }
  return strength >= GLASS_INVERT_THRESHOLD;
}

/** 深色主题关闭反色后的高强度悬浮玻璃赋色透明度（保证浅色前景压在亮封面上仍可读，强度越高越通透） */
export function darkFloatingGlassTintAlpha(strength: number, isSoft: boolean): number {
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, strength));
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  const base: number = 0x46 + frac * (0x6E - 0x46);
  return Math.min(0x80, base + (isSoft ? 0x10 : 0));
}

/**
 * 稳定极性悬浮玻璃赋色透明度（关闭原生 colorInvert，用于紧邻黑色视频舞台或高频隐藏/呼出的信息区顶栏与角标）：
 * - 深色主题沿用 darkFloatingGlassTintAlpha；
 * - 浅色主题在 60%~100% 强度间提供轻柔递增通透的白色薄纱，既保留原生 ULTRA_THIN/THIN 折射与高光，
 *   又杜绝隐藏再呼出或邻近黑边采样时的「一下黑一下白」反色闪跳。
 */
export function stableFloatingGlassTintAlpha(dark: boolean, strength: number, isSoft: boolean): number {
  if (dark) {
    return darkFloatingGlassTintAlpha(strength, isSoft);
  }
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, strength));
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  const base: number = 0x26 + frac * (0x54 - 0x26);
  return Math.min(0x6E, base + (isSoft ? 0x0E : 0));
}

/**
 * 视频舞台悬浮控件 / HUD 浮层（PlayerPage / StoryPage / InAppPip / 全屏大图）是否启用原生 colorInvert：
 * - 默认 `'stable'`（稳态高对比）：保持 #382 策略关闭反色，避免白底视频/亮度音量轨道发白；
 * - `'balanced'` / `'crystal'`（用户主动切换通透反色档位）：
 *   - 交互式播放按钮与 Story 互动圆钮（`isHud = false`）在高/中算力且光感强度 >= 60% 时启用原生 `colorInvert`，
 *     并在 `WithTheme(DARK)` 视频舞台配合 `$r('sys.color.font_on_primary')` 防黑边隐身；
 *   - 亮度/音量/倍速/进度等非交互读数 HUD（`isHud = true`）因 `Row` 进度条不支持反色，仍保持关闭反色与高对比可读底衬。
 */
export function videoStageGlassInvertAllowed(
  strength: number,
  lowCompute: boolean,
  tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT,
  isHud: boolean = false
): boolean {
  const resolved: PlayerGlassTier = normalizePlayerGlassTier(tier);
  if (resolved === PLAYER_GLASS_TIER_STABLE || lowCompute || isHud) {
    return false;
  }
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  return safe >= GLASS_INVERT_THRESHOLD;
}

/**
 * 视频舞台原生沉浸光感暗底赋色透明度（0..255，返回 -1 表示零赋色 `materialColor = undefined` 纯原生折射）：
 * - `'stable'`（默认，沿用 #382）：HUD 100% 保留 >= 0x96（WCAG AA >= 4.5:1），按钮 100% 保留 >= 0x76（>= 3.0:1）；
 * - `'balanced'`（均衡通透反色）：按钮高强度降至 0x26..0x4C（轻暗纱），HUD 降至 0x6A..0x8E；
 * - `'crystal'`（极致纯透反色）：按钮 >= 90%（轻柔档 >= 95%）零赋色（-1）纯原生折射，60..89% 极轻 0x08..0x26，HUD 降至 0x48..0x6E。
 */
export function videoStageGlassTintAlpha(
  strength: number,
  isSoft: boolean,
  lowCompute: boolean,
  isHud: boolean = false,
  tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT
): number {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, safe));
  const t: number = s / GLASS_STRENGTH_MAX;
  const resolved: PlayerGlassTier = normalizePlayerGlassTier(tier);

  if (resolved === PLAYER_GLASS_TIER_STABLE) {
    if (lowCompute) {
      return isHud
        ? Math.round(0xDC - t * (0xDC - 0xB8))
        : Math.round(0xCC - t * (0xCC - 0x9E));
    }
    if (s >= GLASS_INVERT_THRESHOLD) {
      const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
      if (isHud) {
        const base: number = 0x96 + frac * (0xB8 - 0x96);
        return Math.round(Math.min(0xC8, base + (isSoft ? 0x0C : 0)));
      }
      const base: number = 0x76 + frac * (0x98 - 0x76);
      return Math.round(Math.min(0xAE, base + (isSoft ? 0x10 : 0)));
    }
    const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
    if (isHud) {
      const base: number = 0xB8 + frac * (0xD8 - 0xB8);
      return Math.round(Math.min(0xE4, base + (isSoft ? 0x0A : 0)));
    }
    const base: number = 0x98 + frac * (0xC8 - 0x98);
    return Math.round(Math.min(0xD6, base + (isSoft ? 0x0C : 0)));
  }

  if (resolved === PLAYER_GLASS_TIER_BALANCED) {
    if (lowCompute) {
      return isHud
        ? Math.round(0xCC - t * (0xCC - 0x9E))
        : Math.round(0xBA - t * (0xBA - 0x88));
    }
    if (s >= GLASS_INVERT_THRESHOLD) {
      const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
      if (isHud) {
        const base: number = 0x6A + frac * (0x8E - 0x6A);
        return Math.round(Math.min(0x9E, base + (isSoft ? 0x0A : 0)));
      }
      const base: number = 0x26 + frac * (0x4C - 0x26);
      return Math.round(Math.min(0x5E, base + (isSoft ? 0x0C : 0)));
    }
    const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
    if (isHud) {
      const base: number = 0x8E + frac * (0xC8 - 0x8E);
      return Math.round(Math.min(0xD6, base + (isSoft ? 0x0A : 0)));
    }
    const base: number = 0x4C + frac * (0xB4 - 0x4C);
    return Math.round(Math.min(0xC4, base + (isSoft ? 0x0C : 0)));
  }

  // PLAYER_GLASS_TIER_CRYSTAL
  if (lowCompute) {
    return isHud
      ? Math.round(0xBC - t * (0xBC - 0x8C))
      : Math.round(0xA8 - t * (0xA8 - 0x76));
  }
  if (s >= GLASS_INVERT_THRESHOLD) {
    if (isHud) {
      const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
      const base: number = 0x48 + frac * (0x6E - 0x48);
      return Math.round(Math.min(0x7E, base + (isSoft ? 0x0A : 0)));
    }
    const zeroFloor: number = isSoft ? 95 : 90;
    if (s >= zeroFloor) {
      return -1;
    }
    const frac: number = (zeroFloor - s) / (zeroFloor - GLASS_INVERT_THRESHOLD);
    const base: number = 0x08 + frac * (0x26 - 0x08);
    return Math.round(Math.min(0x36, base + (isSoft ? 0x0A : 0)));
  }
  const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
  if (isHud) {
    const base: number = 0x6E + frac * (0xB8 - 0x6E);
    return Math.round(Math.min(0xC6, base + (isSoft ? 0x0A : 0)));
  }
  const base: number = 0x26 + frac * (0xA4 - 0x26);
  return Math.round(Math.min(0xB4, base + (isSoft ? 0x0C : 0)));
}

export interface VideoSymbolShadowSpec {
  radius: number;
  color: string;
  offsetX: number;
  offsetY: number;
}

/**
 * 视频舞台极简无底圈符号（如「中央播放按钮仅保留三角」）的字形轮廓阴影参数（单位：vp）：
 * - ArkUI 通用 `.shadow(...)` 依据组件矩形边界盒与 `borderRadius` 投影，直接挂在无底圈 `SymbolGlyph` 上会在图标四周画出尖角方形黑边；
 * - 必须改走 API 20+ `SymbolGlyph.symbolShadow(...)` 沿三角字形轮廓投影，且按 SDK 约定仅使用 `radius` / `color` / `offsetX` / `offsetY`（单位 vp）。
 */
export function videoMinimalSymbolShadowSpec(): VideoSymbolShadowSpec {
  const spec: VideoSymbolShadowSpec = {
    radius: 5,
    color: '#80000000',
    offsetX: 0,
    offsetY: 1.5
  };
  return spec;
}

/**
 * 视频舞台非原生 Rosen 实时模糊回退（`Mat.videoCtrlEffect` / `Mat.storyOrbEffect`）暗底透明度（0..255）：
 * - `'stable'`（默认）：沿用 #382 高对比下限（HUD >= 0xA0，按钮 >= 0x78）；
 * - `'balanced'`：中度提透（HUD >= 0x7C，按钮 >= 0x4C）；
 * - `'crystal'`：还原高通透回退（HUD >= 0x5A，按钮 >= 0x29）。
 */
export function videoStageBlurTintAlpha(
  strength: number,
  isSoft: boolean,
  isHud: boolean = false,
  tier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT
): number {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, safe));
  const t: number = s / GLASS_STRENGTH_MAX;
  const resolved: PlayerGlassTier = normalizePlayerGlassTier(tier);
  if (resolved === PLAYER_GLASS_TIER_STABLE) {
    if (isHud) {
      const base: number = 0xCE - t * (0xCE - 0xA0);
      return Math.round(Math.min(0xDC, base + (isSoft ? 0x0C : 0)));
    }
    const base: number = 0xC2 - t * (0xC2 - 0x78);
    return Math.round(Math.min(0xD4, base + (isSoft ? 0x10 : 0)));
  }
  if (resolved === PLAYER_GLASS_TIER_BALANCED) {
    if (isHud) {
      const base: number = 0xC4 - t * (0xC4 - 0x7C);
      return Math.round(Math.min(0xD2, base + (isSoft ? 0x0A : 0)));
    }
    const base: number = 0xB4 - t * (0xB4 - 0x4C);
    return Math.round(Math.min(0xC6, base + (isSoft ? 0x0E : 0)));
  }
  if (isHud) {
    const base: number = 0xBA - t * (0xBA - 0x5A);
    return Math.round(Math.min(0xC8, base + (isSoft ? 0x0A : 0)));
  }
  const base: number = 0xA6 - t * (0xA6 - 0x29);
  return Math.round(Math.min(0xBA, base + (isSoft ? 0x0E : 0)));
}

/**
 * API 26 `uiMaterial.ImmersiveMaterial` 的 `lightEffect`（手指触摸/按压点光源流光光圈反馈）启用策略：
 * - `lightEffect` 并非静态边缘高光；传入非空 `LightEffectOptions` 对象时，即便 `interactive = false`
 *   也会在所有算力档位上响应手指触摸并绘制圆形光圈；
 * - 仅允许对可点按悬浮交互控件（`interactive = true`：底栏 Dock、顶栏悬浮圆钮/分段胶囊、Story 互动圆钮、播放控制按钮）开启；
 * - 所有非交互大容器与读数浮层（`interactive = false`：半模态 `bindSheet` 含 Story 评论区 / 动态评论抽屉 / 发弹幕 / 设置弹窗、
 *   气泡 `bindPopup`、底部操作条 `bar`、浮层 `overlay`、不可点击标题胶囊 `titlePill`、播放手势 HUD）
 *   一律禁用并在材质构造时显式传入 `lightEffect: null`，彻底消除按压/滑动评论区时的干扰光圈，同时完整保留原生液态玻璃折射与磨砂质感。
 */
export function immersiveMaterialLightEffectAllowed(interactive: boolean): boolean {
  return interactive;
}

/**
 * 解析传入 `uiMaterial.ImmersiveOptions.lightEffect` 的最终颜色：
 * - 返回 `null` 时调用方必须显式赋值 `opts.lightEffect = null`（按 SDK 约定显式禁用，而非留 `undefined` 跟随组件默认行为）；
 * - 返回非空颜色字符串时按 `{ color }` 启用交互式光感反馈。
 */
export function resolveImmersiveLightEffectColor(
  interactive: boolean,
  rawLightColor: string | undefined
): string | null {
  if (!immersiveMaterialLightEffectAllowed(interactive)) {
    return null;
  }
  if (rawLightColor === undefined || rawLightColor.trim() === '') {
    return null;
  }
  return rawLightColor;
}
