import {
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  normalizeGlassStrength,
  normalizePlayerGlassTier,
  normalizeTopBarMaskStyle
} from './Mat';
import { StorageKeys } from './StorageKeys';
import { Tokens } from './Tokens';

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
  playerGlassTier: PlayerGlassTier;
  accentId: string;
  accentHex: string;
  topBarMaskStyle: TopBarMaskStyle;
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
  playerGlassTier?: PlayerGlassTier;
  accentId?: string;
  accentHex?: string;
  topBarMaskStyle?: TopBarMaskStyle;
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
  const basePlayerGlassTier: PlayerGlassTier = prev !== null ? prev.playerGlassTier : PLAYER_GLASS_TIER_DEFAULT;
  const baseAccentId: string = prev !== null ? prev.accentId : Tokens.accentId;
  const baseAccentHex: string = prev !== null ? prev.accentHex : Tokens.accent;
  const baseMask: TopBarMaskStyle = prev !== null ? prev.topBarMaskStyle : TOP_BAR_MASK_DEFAULT;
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
  const playerGlassTier: PlayerGlassTier = patch.playerGlassTier !== undefined
    ? normalizePlayerGlassTier(patch.playerGlassTier)
    : basePlayerGlassTier;
  const accentId: string = patch.accentId !== undefined && patch.accentId.trim() !== ''
    ? patch.accentId.trim()
    : baseAccentId;
  const accentHex: string = patch.accentHex !== undefined && patch.accentHex.trim() !== ''
    ? patch.accentHex.trim()
    : baseAccentHex;
  const topBarMaskStyle: TopBarMaskStyle = patch.topBarMaskStyle !== undefined
    ? normalizeTopBarMaskStyle(patch.topBarMaskStyle)
    : baseMask;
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
    prev.playerGlassTier !== playerGlassTier ||
    prev.accentId !== accentId ||
    prev.accentHex !== accentHex ||
    prev.topBarMaskStyle !== topBarMaskStyle ||
    prev.themeBg !== themeBg;

  return {
    themeMode: themeMode,
    themeDark: themeDark,
    pureBlackDark: pureBlackDark,
    darkCoverDim: darkCoverDim,
    hdsOn: hdsOn,
    materialQuality: materialQuality,
    dockGlassStrength: dockGlassStrength,
    playerGlassTier: playerGlassTier,
    accentId: accentId,
    accentHex: accentHex,
    topBarMaskStyle: topBarMaskStyle,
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
    a.playerGlassTier === b.playerGlassTier &&
    a.accentId === b.accentId &&
    a.accentHex === b.accentHex &&
    a.topBarMaskStyle === b.topBarMaskStyle &&
    a.themeBg === b.themeBg;
}

let cachedAppearanceSnap: ThemeAppearanceSnapshot | null = null;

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

/**
 * 将外观补丁原子合并至全局单一快照，并同步兼容旧 AppStorage 外观键与 Mat 材质缓存。
 * 返回值表示外观派生快照是否发生实际变化。
 */
export function publishThemeAppearancePatch(patch: ThemeAppearanceInput): boolean {
  const prev: ThemeAppearanceSnapshot | null = cachedAppearanceSnap;
  const next: ThemeAppearanceSnapshot = buildThemeAppearanceSnapshot(prev, patch);
  const changed: boolean = prev === null || next.rev !== prev.rev;
  cachedAppearanceSnap = next;

  AppStorage.setOrCreate(StorageKeys.APPEARANCE_SNAP, next);
  if (changed) {
    if (prev !== null && (
      prev.themeDark !== next.themeDark ||
      prev.pureBlackDark !== next.pureBlackDark ||
      prev.materialQuality !== next.materialQuality ||
      prev.hdsOn !== next.hdsOn ||
      prev.dockGlassStrength !== next.dockGlassStrength ||
      prev.playerGlassTier !== next.playerGlassTier
    )) {
      Mat.invalidate();
    }
    const curRev: number = AppStorage.get<number>(StorageKeys.APPEARANCE_REV) ?? 0;
    AppStorage.setOrCreate(StorageKeys.APPEARANCE_REV, Math.max(curRev + 1, next.rev));
  }
  return changed;
}

export function resetThemeAppearanceCacheForTest(): void {
  cachedAppearanceSnap = null;
}
