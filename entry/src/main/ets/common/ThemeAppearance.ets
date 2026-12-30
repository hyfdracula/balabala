import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  normalizeFloatingGlassInvertMode,
  normalizeGlassStrength,
  normalizePlayerGlassTier,
  normalizeTopBarMaskStyle
} from './Mat';
import {
  defaultGlassRegionFlags,
  glassRegionsSignature
} from './GlassRegionPolicy';
import {
  BOTTOM_BAR_MASK_DEFAULT,
  BottomBarMaskStyle,
  normalizeBottomBarMaskStyle
} from './SafeAreaReservePolicy';
import { StorageKeys } from './StorageKeys';
import { ThemePalette, Tokens, resolveThemePalette, themePaletteEqual } from './Tokens';

/**
 * 全局主题与外观派生状态单一事实源（原子快照）：
 * 将原本散落在 Theme.ets 与 PrefsStore.ets 的 themeDark / pureBlackDark / darkCoverDim /
 * hdsOn / materialQuality / dockGlassStrength / accentId / accentHex / topBarMaskStyle / themeBg
 * 统一在同一派生入口计算并同步发布，杜绝多键并发更新时深浅色/纯黑/材质/玻璃强度漂移。
 */
export interface ThemeAppearanceSnapshot {
  themeMode: string;
  themeDark: boolean;
  pureBlackDark: boolean;
  darkCoverDim: boolean;
  hdsOn: boolean;
  materialQuality: string;
  dockGlassStrength: number;
  floatingGlassInvertMode: FloatingGlassInvertMode;
  playerGlassTier: PlayerGlassTier;
  glassRegionsSig: string;
  accentId: string;
  accentHex: string;
  topBarMaskStyle: TopBarMaskStyle;
  bottomBarMaskStyle: BottomBarMaskStyle;
  themeBg: string;
  rev: number;
}

export interface ThemeAppearanceInput {
  themeMode?: string;
  themeDark?: boolean;
  pureBlackDark?: boolean;
  darkCoverDim?: boolean;
  materialQuality?: string;
  dockGlassStrength?: number;
  floatingGlassInvertMode?: FloatingGlassInvertMode;
  playerGlassTier?: PlayerGlassTier;
  glassRegionsSig?: string;
  accentId?: string;
  accentHex?: string;
  topBarMaskStyle?: TopBarMaskStyle;
  bottomBarMaskStyle?: BottomBarMaskStyle;
  themeBg?: string;
}

export function normalizeAppearanceThemeMode(raw: string): string {
  if (raw === 'dark' || raw === 'light' || raw === 'auto') {
    return raw;
  }
  return 'auto';
}

export function normalizeAppearanceMaterialQuality(raw: string): string {
  if (raw === 'exquisite' || raw === 'soft' || raw === 'smooth') {
    return raw;
  }
  return 'exquisite';
}

export function resolveAppearanceThemeBg(themeDark: boolean, pureBlackDark: boolean): string {
  if (!themeDark) {
    return '#F4F6F9';
  }
  return pureBlackDark ? '#000000' : '#0B0D12';
}

export function buildThemeAppearanceSnapshot(
  prev: ThemeAppearanceSnapshot | null,
  patch: ThemeAppearanceInput
): ThemeAppearanceSnapshot {
  const baseMode: string = prev !== null ? prev.themeMode : 'auto';
  const baseDark: boolean = prev !== null ? prev.themeDark : Tokens.isDark;
  const basePureBlack: boolean = prev !== null ? prev.pureBlackDark : Tokens.pureBlackDark;
  const baseDarkCoverDim: boolean = prev !== null ? prev.darkCoverDim : true;
  const baseQuality: string = prev !== null ? prev.materialQuality : 'exquisite';
  const baseGlass: number = prev !== null ? prev.dockGlassStrength : GLASS_STRENGTH_DEFAULT;
  const baseFloatingGlassInvertMode: FloatingGlassInvertMode = prev !== null
    ? prev.floatingGlassInvertMode
    : FLOATING_GLASS_INVERT_DEFAULT;
  const basePlayerGlassTier: PlayerGlassTier = prev !== null ? prev.playerGlassTier : PLAYER_GLASS_TIER_DEFAULT;
  const baseGlassRegionsSig: string = prev !== null
    ? prev.glassRegionsSig
    : glassRegionsSignature(defaultGlassRegionFlags());
  const baseAccentId: string = prev !== null ? prev.accentId : Tokens.accentId;
  const baseAccentHex: string = prev !== null ? prev.accentHex : Tokens.accent;
  const baseMask: TopBarMaskStyle = prev !== null ? prev.topBarMaskStyle : TOP_BAR_MASK_DEFAULT;
  const baseBottomMask: BottomBarMaskStyle = prev !== null ? prev.bottomBarMaskStyle : BOTTOM_BAR_MASK_DEFAULT;
  const baseRev: number = prev !== null ? prev.rev : 0;

  const themeMode: string = patch.themeMode !== undefined
    ? normalizeAppearanceThemeMode(patch.themeMode)
    : baseMode;
  const themeDark: boolean = patch.themeDark !== undefined ? patch.themeDark : baseDark;
  const pureBlackDark: boolean = patch.pureBlackDark !== undefined ? patch.pureBlackDark : basePureBlack;
  const darkCoverDim: boolean = patch.darkCoverDim !== undefined ? patch.darkCoverDim : baseDarkCoverDim;
  const materialQuality: string = patch.materialQuality !== undefined
    ? normalizeAppearanceMaterialQuality(patch.materialQuality)
    : baseQuality;
  const hdsOn: boolean = materialQuality !== 'smooth';
  const dockGlassStrength: number = patch.dockGlassStrength !== undefined
    ? normalizeGlassStrength(patch.dockGlassStrength)
    : baseGlass;
  const floatingGlassInvertMode: FloatingGlassInvertMode = patch.floatingGlassInvertMode !== undefined
    ? normalizeFloatingGlassInvertMode(patch.floatingGlassInvertMode)
    : baseFloatingGlassInvertMode;
  const playerGlassTier: PlayerGlassTier = patch.playerGlassTier !== undefined
    ? normalizePlayerGlassTier(patch.playerGlassTier)
    : basePlayerGlassTier;
  const glassRegionsSig: string = patch.glassRegionsSig !== undefined && patch.glassRegionsSig.trim() !== ''
    ? patch.glassRegionsSig.trim()
    : baseGlassRegionsSig;
  const accentId: string = patch.accentId !== undefined && patch.accentId.trim() !== ''
    ? patch.accentId.trim()
    : baseAccentId;
  const accentHex: string = patch.accentHex !== undefined && patch.accentHex.trim() !== ''
    ? patch.accentHex.trim()
    : baseAccentHex;
  const topBarMaskStyle: TopBarMaskStyle = patch.topBarMaskStyle !== undefined
    ? normalizeTopBarMaskStyle(patch.topBarMaskStyle)
    : baseMask;
  const bottomBarMaskStyle: BottomBarMaskStyle = patch.bottomBarMaskStyle !== undefined
    ? normalizeBottomBarMaskStyle(patch.bottomBarMaskStyle)
    : baseBottomMask;
  const themeBg: string = patch.themeBg !== undefined && patch.themeBg.trim() !== ''
    ? patch.themeBg.trim()
    : resolveAppearanceThemeBg(themeDark, pureBlackDark);

  const changed: boolean = prev === null ||
    prev.themeMode !== themeMode ||
    prev.themeDark !== themeDark ||
    prev.pureBlackDark !== pureBlackDark ||
    prev.darkCoverDim !== darkCoverDim ||
    prev.hdsOn !== hdsOn ||
    prev.materialQuality !== materialQuality ||
    prev.dockGlassStrength !== dockGlassStrength ||
    prev.floatingGlassInvertMode !== floatingGlassInvertMode ||
    prev.playerGlassTier !== playerGlassTier ||
    prev.glassRegionsSig !== glassRegionsSig ||
    prev.accentId !== accentId ||
    prev.accentHex !== accentHex ||
    prev.topBarMaskStyle !== topBarMaskStyle ||
    prev.bottomBarMaskStyle !== bottomBarMaskStyle ||
    prev.themeBg !== themeBg;

  return {
    themeMode: themeMode,
    themeDark: themeDark,
    pureBlackDark: pureBlackDark,
    darkCoverDim: darkCoverDim,
    hdsOn: hdsOn,
    materialQuality: materialQuality,
    dockGlassStrength: dockGlassStrength,
    floatingGlassInvertMode: floatingGlassInvertMode,
    playerGlassTier: playerGlassTier,
    glassRegionsSig: glassRegionsSig,
    accentId: accentId,
    accentHex: accentHex,
    topBarMaskStyle: topBarMaskStyle,
    bottomBarMaskStyle: bottomBarMaskStyle,
    themeBg: themeBg,
    rev: changed ? (baseRev + 1) : baseRev
  };
}

export function themeAppearanceEqual(a: ThemeAppearanceSnapshot | null, b: ThemeAppearanceSnapshot | null): boolean {
  if (a === null || b === null) {
    return a === b;
  }
  return a.themeMode === b.themeMode &&
    a.themeDark === b.themeDark &&
    a.pureBlackDark === b.pureBlackDark &&
    a.darkCoverDim === b.darkCoverDim &&
    a.hdsOn === b.hdsOn &&
    a.materialQuality === b.materialQuality &&
    a.dockGlassStrength === b.dockGlassStrength &&
    a.floatingGlassInvertMode === b.floatingGlassInvertMode &&
    a.playerGlassTier === b.playerGlassTier &&
    a.glassRegionsSig === b.glassRegionsSig &&
    a.accentId === b.accentId &&
    a.accentHex === b.accentHex &&
    a.topBarMaskStyle === b.topBarMaskStyle &&
    a.bottomBarMaskStyle === b.bottomBarMaskStyle &&
    a.themeBg === b.themeBg;
}

let cachedAppearanceSnap: ThemeAppearanceSnapshot | null = null;
let cachedThemePalette: ThemePalette | null = null;

export function currentThemeAppearanceSnapshot(): ThemeAppearanceSnapshot {
  if (cachedAppearanceSnap !== null) {
    return cachedAppearanceSnap;
  }
  const stored: ThemeAppearanceSnapshot | undefined =
    AppStorage.get<ThemeAppearanceSnapshot>(StorageKeys.APPEARANCE_SNAP);
  if (stored !== undefined) {
    cachedAppearanceSnap = stored;
    return stored;
  }
  return buildThemeAppearanceSnapshot(null, {});
}

export function currentThemePalette(): ThemePalette {
  if (cachedThemePalette !== null) {
    return cachedThemePalette;
  }
  const stored: ThemePalette | undefined =
    AppStorage.get<ThemePalette>(StorageKeys.THEME_PALETTE);
  if (stored !== undefined) {
    cachedThemePalette = stored;
    return stored;
  }
  return Tokens.currentPalette();
}

/**
 * 将外观补丁原子合并至全局单一快照，并同步兼容旧 AppStorage 外观键、响应式 ThemePalette 与 Mat 材质缓存。
 * 返回值表示外观派生快照是否发生实际变化。
 */
export function publishThemeAppearancePatch(patch: ThemeAppearanceInput): boolean {
  const prev: ThemeAppearanceSnapshot | null = cachedAppearanceSnap;
  const next: ThemeAppearanceSnapshot = buildThemeAppearanceSnapshot(prev, patch);
  const changed: boolean = prev === null || next.rev !== prev.rev;
  cachedAppearanceSnap = next;

  AppStorage.setOrCreate(StorageKeys.APPEARANCE_SNAP, next);
  const nextPalette: ThemePalette = resolveThemePalette(next.themeDark, next.pureBlackDark, next.accentId);
  const storedPalette: ThemePalette | undefined = AppStorage.get<ThemePalette>(StorageKeys.THEME_PALETTE);
  if (cachedThemePalette === null || !themePaletteEqual(cachedThemePalette, nextPalette) || storedPalette === undefined) {
    cachedThemePalette = nextPalette;
    AppStorage.setOrCreate(StorageKeys.THEME_PALETTE, nextPalette);
  }
  const storedAccentColor: string | undefined = AppStorage.get<string>(StorageKeys.ACCENT_COLOR);
  if (storedAccentColor !== nextPalette.accent) {
    AppStorage.setOrCreate(StorageKeys.ACCENT_COLOR, nextPalette.accent);
  }
  if (changed) {
    if (prev !== null && (
      prev.themeDark !== next.themeDark ||
      prev.pureBlackDark !== next.pureBlackDark ||
      prev.materialQuality !== next.materialQuality ||
      prev.hdsOn !== next.hdsOn ||
      prev.dockGlassStrength !== next.dockGlassStrength ||
      prev.floatingGlassInvertMode !== next.floatingGlassInvertMode ||
      prev.playerGlassTier !== next.playerGlassTier ||
      prev.glassRegionsSig !== next.glassRegionsSig
    )) {
      Mat.invalidate();
    }
    const curRev: number = AppStorage.get<number>(StorageKeys.APPEARANCE_REV) ?? 0;
    AppStorage.setOrCreate(StorageKeys.APPEARANCE_REV, Math.max(curRev + 1, next.rev));
  }
  return changed;
}

export type ThemeSwitchAction = 'noop_apply' | 'skip_inflight' | 'apply_immediate' | 'dissolve';

/**
 * 主题切换调度决策（纯函数）：
 * - 当目标明暗与当前一致时直接走无幕布同步（若存在反向在途切换则会取消）；
 * - 前台同目标切换在途时直接去重跳过，避免 onConfigurationUpdate / onPageShow / onForeground 连环触发反复取消 t1 与重复截屏卡顿；
 * - 应用处于后台时立即无幕布应用，避免在后台阻塞 getComponentSnapshot 并在回前台后滞留旧主题残影幕布；
 * - 应用在前台切换新明暗时执行单次 GPU 快照平滑溶解。
 */
export function decideThemeSwitchAction(
  prevDark: boolean,
  nextDark: boolean,
  inBackground: boolean,
  pendingSwap: boolean,
  pendingTargetMode: string,
  pendingTargetDark: boolean,
  nextMode: string
): ThemeSwitchAction {
  const normNextMode: string = normalizeAppearanceThemeMode(nextMode);
  const normPendingMode: string = normalizeAppearanceThemeMode(pendingTargetMode);
  if (nextDark === prevDark) {
    return 'noop_apply';
  }
  if (inBackground) {
    return 'apply_immediate';
  }
  if (pendingSwap && pendingTargetDark === nextDark && normPendingMode === normNextMode) {
    return 'skip_inflight';
  }
  return 'dissolve';
}

export function isThemePaletteSynced(
  stored: ThemePalette | null | undefined,
  dark: boolean,
  pureBlackDark: boolean,
  accentId: string
): boolean {
  if (stored === null || stored === undefined) {
    return false;
  }
  const expected: ThemePalette = resolveThemePalette(dark, pureBlackDark, accentId);
  return themePaletteEqual(stored, expected);
}

/**
 * 判断被中断的前台主题溶解切换是否仍欠一次延后的 themeRev 刷新：
 * 若 t1 已执行 applyTheme(..., deferRevBump=true) 但 t2 尚未触发就被 noop_apply / apply_immediate 取消，
 * 且立即补跑 applyTheme(..., false) 命中幂等早退（返回 false），则必须补发 bumpThemeRevNow()，
 * 避免 ShellPage 及下属页签失去重建通知而滞留旧主题底色。
 */
export function shouldFlushDeferredThemeRev(
  deferredRevPending: boolean,
  immediateApplyChanged: boolean
): boolean {
  return deferredRevPending && !immediateApplyChanged;
}

export function resetThemeAppearanceCacheForTest(): void {
  cachedAppearanceSnap = null;
  cachedThemePalette = null;
}
