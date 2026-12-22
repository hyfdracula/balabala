/**
 * 全局设计令牌（Tokens）：
 * - 强类型深浅两套完整 Palette，切换主题时原子赋值，彻底杜绝深浅色遗漏；
 * - 内置 8 套精选主题强调色（默认珊瑚粉 #FB7299），全站即时响应变色。
 */
export interface AccentPreset {
  id: string;
  name: string;
  light: string;
  dark: string;
  strong: string;
  softLight: string;
  softDark: string;
  glowLight: string;
  glowDark: string;
  tintCardLight: string;
  tintCardDark: string;
  tintBorderLight: string;
  tintBorderDark: string;
}

export const ACCENT_PRESETS: AccentPreset[] = [
  {
    id: 'pink',
    name: '珊瑚粉',
    light: '#FB7299',
    dark: '#FF80A6',
    strong: '#E85382',
    softLight: '#1CFB7299',
    softDark: '#26FF80A6',
    glowLight: '#33FB7299',
    glowDark: '#38FF80A6',
    tintCardLight: '#FFF5F7',
    tintCardDark: '#242B1E26',
    tintBorderLight: '#FFE0E8',
    tintBorderDark: '#3DFF80A6'
  },
  {
    id: 'blue',
    name: '晴空蓝',
    light: '#2F6BFF',
    dark: '#5B8CFF',
    strong: '#2355D6',
    softLight: '#1A2F6BFF',
    softDark: '#245B8CFF',
    glowLight: '#332F6BFF',
    glowDark: '#385B8CFF',
    tintCardLight: '#F3F7FF',
    tintCardDark: '#1A2133',
    tintBorderLight: '#D8E5FF',
    tintBorderDark: '#3B5B8CFF'
  },
  {
    id: 'emerald',
    name: '翠玉绿',
    light: '#10B981',
    dark: '#34D399',
    strong: '#059669',
    softLight: '#1A10B981',
    softDark: '#2434D399',
    glowLight: '#3310B981',
    glowDark: '#3834D399',
    tintCardLight: '#F1FDF8',
    tintCardDark: '#162923',
    tintBorderLight: '#CCF5E4',
    tintBorderDark: '#3B34D399'
  },
  {
    id: 'amber',
    name: '琥珀金',
    light: '#F59E0B',
    dark: '#FBBF24',
    strong: '#D97706',
    softLight: '#1AF59E0B',
    softDark: '#24FBBF24',
    glowLight: '#33F59E0B',
    glowDark: '#38FBBF24',
    tintCardLight: '#FFFBEB',
    tintCardDark: '#2B2416',
    tintBorderLight: '#FDE7B0',
    tintBorderDark: '#3BFBBF24'
  },
  {
    id: 'violet',
    name: '紫罗兰',
    light: '#8B5CF6',
    dark: '#A78BFA',
    strong: '#7C3AED',
    softLight: '#1A8B5CF6',
    softDark: '#24A78BFA',
    glowLight: '#338B5CF6',
    glowDark: '#38A78BFA',
    tintCardLight: '#F7F4FF',
    tintCardDark: '#221D33',
    tintBorderLight: '#E4DAFF',
    tintBorderDark: '#3BA78BFA'
  },
  {
    id: 'crimson',
    name: '朱砂红',
    light: '#EF4444',
    dark: '#F87171',
    strong: '#DC2626',
    softLight: '#1AEF4444',
    softDark: '#24F87171',
    glowLight: '#33EF4444',
    glowDark: '#38F87171',
    tintCardLight: '#FFF4F4',
    tintCardDark: '#2D1A1C',
    tintBorderLight: '#FFD9D9',
    tintBorderDark: '#3BF87171'
  },
  {
    id: 'cyan',
    name: '青瓷色',
    light: '#06B6D4',
    dark: '#22D3EE',
    strong: '#0891B2',
    softLight: '#1A06B6D4',
    softDark: '#2422D3EE',
    glowLight: '#3306B6D4',
    glowDark: '#3822D3EE',
    tintCardLight: '#F0FCFE',
    tintCardDark: '#16282E',
    tintBorderLight: '#C9F2FA',
    tintBorderDark: '#3B22D3EE'
  },
  {
    id: 'slate',
    name: '石墨灰',
    light: '#475569',
    dark: '#94A3B8',
    strong: '#334155',
    softLight: '#1A475569',
    softDark: '#2494A3B8',
    glowLight: '#28475569',
    glowDark: '#3394A3B8',
    tintCardLight: '#F4F6F9',
    tintCardDark: '#1D232E',
    tintBorderLight: '#DCE3EC',
    tintBorderDark: '#3B94A3B8'
  }
];

interface Palette {
  bg: string;
  bgEl: string;
  surface: string;
  surface2: string;
  surface3: string;
  line: string;
  lineSoft: string;
  fg: string;
  dim: string;
  dim2: string;
  ok: string;
  warn: string;
  err: string;
  gold: string;
  goldBg: string;
  levelBg: string;
  glassStrong: string;
  glassLine: string;
  pillEdge: string;
  glassBar: string;
  popBg: string;
  popShadow: string;
  scrim: string;
}

const DARK: Palette = {
  bg: '#0B0D12',
  bgEl: '#12151D',
  surface: '#171B24',
  surface2: '#1F2532',
  surface3: '#272E3E',
  line: '#262D3B',
  lineSoft: '#1B202B',
  fg: '#F2F4F8',
  dim: '#A0A9B8',
  dim2: '#858FA3',
  ok: '#3DDC97',
  warn: '#F5B83D',
  err: '#FF5C6C',
  gold: '#F2C14E',
  goldBg: '#2BF2C14E',
  levelBg: '#E67E45',
  glassStrong: '#E6171B24',
  glassLine: '#33FFFFFF',
  pillEdge: '#4DFFFFFF',
  glassBar: '#E6171B24',
  popBg: '#F21B1F28',
  popShadow: '#45000000',
  scrim: '#78000000'
};

const LIGHT: Palette = {
  bg: '#F4F6F9',
  bgEl: '#ECEFF4',
  surface: '#FFFFFF',
  surface2: '#F1F3F7',
  surface3: '#E6E9F0',
  line: '#E4E8F0',
  lineSoft: '#EDF0F5',
  fg: '#18191C',
  dim: '#61666D',
  dim2: '#8D939E',
  ok: '#12B76A',
  warn: '#E59500',
  err: '#E53945',
  gold: '#DFAC38',
  goldBg: '#FFF4D4',
  levelBg: '#E67E45',
  glassStrong: '#EAFFFFFF',
  glassLine: '#BAFFFFFF',
  pillEdge: '#D6FFFFFF',
  glassBar: '#EAFFFFFF',
  popBg: '#F5FFFFFF',
  popShadow: '#1C1C2C4D',
  scrim: '#380F172A'
};

export interface ThemePalette {
  isDark: boolean;
  pureBlackDark: boolean;
  accentId: string;
  bg: string;
  bgEl: string;
  surface: string;
  surface2: string;
  surface3: string;
  line: string;
  lineSoft: string;
  fg: string;
  dim: string;
  dim2: string;
  accent: string;
  accentStrong: string;
  accentInk: string;
  accentSoft: string;
  accentGlow: string;
  accentTintCard: string;
  accentTintBorder: string;
  ok: string;
  warn: string;
  err: string;
  gold: string;
  goldBg: string;
  levelBg: string;
  glassStrong: string;
  glassLine: string;
  pillEdge: string;
  glassBar: string;
  popBg: string;
  popShadow: string;
  scrim: string;
}

export function resolveThemePalette(isDark: boolean, pureBlackDark: boolean, accentId: string): ThemePalette {
  const p: Palette = isDark ? DARK : LIGHT;
  const pure: boolean = isDark && pureBlackDark;
  const preset: AccentPreset = Tokens.presetOf(accentId);
  return {
    isDark: isDark,
    pureBlackDark: pureBlackDark,
    accentId: preset.id,
    bg: pure ? '#000000' : p.bg,
    bgEl: pure ? '#06070A' : p.bgEl,
    surface: pure ? '#0E1016' : p.surface,
    surface2: pure ? '#161A22' : p.surface2,
    surface3: pure ? '#1E2430' : p.surface3,
    line: p.line,
    lineSoft: pure ? '#151922' : p.lineSoft,
    fg: p.fg,
    dim: p.dim,
    dim2: p.dim2,
    accent: isDark ? preset.dark : preset.light,
    accentStrong: preset.strong,
    accentInk: '#FFFFFF',
    accentSoft: isDark ? preset.softDark : preset.softLight,
    accentGlow: isDark ? preset.glowDark : preset.glowLight,
    accentTintCard: isDark ? preset.tintCardDark : preset.tintCardLight,
    accentTintBorder: isDark ? preset.tintBorderDark : preset.tintBorderLight,
    ok: p.ok,
    warn: p.warn,
    err: p.err,
    gold: p.gold,
    goldBg: p.goldBg,
    levelBg: p.levelBg,
    glassStrong: p.glassStrong,
    glassLine: p.glassLine,
    pillEdge: p.pillEdge,
    glassBar: p.glassBar,
    popBg: p.popBg,
    popShadow: p.popShadow,
    scrim: p.scrim
  };
}

export function themePaletteEqual(a: ThemePalette | null, b: ThemePalette | null): boolean {
  if (a === null || b === null) {
    return a === b;
  }
  return a.isDark === b.isDark &&
    a.pureBlackDark === b.pureBlackDark &&
    a.accentId === b.accentId &&
    a.bg === b.bg &&
    a.accent === b.accent;
}

export class Tokens {
  static isDark: boolean = false;
  static pureBlackDark: boolean = false;
  static accentId: string = 'pink';

  static currentPalette(): ThemePalette {
    return resolveThemePalette(Tokens.isDark, Tokens.pureBlackDark, Tokens.accentId);
  }

  // 颜色令牌
  static bg: string = LIGHT.bg;
  static bgEl: string = LIGHT.bgEl;
  static surface: string = LIGHT.surface;
  static surface2: string = LIGHT.surface2;
  static surface3: string = LIGHT.surface3;
  static line: string = LIGHT.line;
  static lineSoft: string = LIGHT.lineSoft;
  static fg: string = LIGHT.fg;
  static dim: string = LIGHT.dim;
  static dim2: string = LIGHT.dim2;

  // 强调色令牌
  static accent: string = ACCENT_PRESETS[0].light;
  static accentStrong: string = ACCENT_PRESETS[0].strong;
  static accentInk: string = '#FFFFFF';
  static accentSoft: string = ACCENT_PRESETS[0].softLight;
  static accentGlow: string = ACCENT_PRESETS[0].glowLight;
  static accentTintCard: string = ACCENT_PRESETS[0].tintCardLight;
  static accentTintBorder: string = ACCENT_PRESETS[0].tintBorderLight;

  static ok: string = LIGHT.ok;
  static warn: string = LIGHT.warn;
  static err: string = LIGHT.err;
  static gold: string = LIGHT.gold;
  static goldBg: string = LIGHT.goldBg;
  static levelBg: string = LIGHT.levelBg;

  static glassStrong: string = LIGHT.glassStrong;
  static glassLine: string = LIGHT.glassLine;
  static pillEdge: string = LIGHT.pillEdge;
  static glassBar: string = LIGHT.glassBar;
  static popBg: string = LIGHT.popBg;
  static popShadow: string = LIGHT.popShadow;
  static scrim: string = LIGHT.scrim;

  // 排版字号（HarmonyOS Sans SC）
  static readonly fsHero: number = 24;
  static readonly fsTitle: number = 19;
  static readonly fsSection: number = 16;
  static readonly fsSub: number = 15;
  static readonly fsBody: number = 14;
  static readonly fsFoot: number = 13;
  static readonly fsCaption: number = 12;
  static readonly fsMicro: number = 10.5;

  // 圆角体系
  static readonly rSm: number = 8;
  static readonly rMd: number = 12;
  static readonly rCard: number = 16;
  static readonly rLg: number = 20;
  static readonly rXl: number = 24;
  static readonly rPill: number = 999;

  // 间距与底栏保留区
  static readonly pagePad: number = 14;
  static readonly dockReserve: number = 94;

  static presetOf(id: string): AccentPreset {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === id) {
        return ACCENT_PRESETS[i];
      }
    }
    return ACCENT_PRESETS[0];
  }

  static applyDark(dark: boolean): void {
    Tokens.isDark = dark;
    const p: Palette = dark ? DARK : LIGHT;
    const pure: boolean = dark && Tokens.pureBlackDark;
    Tokens.bg = pure ? '#000000' : p.bg;
    Tokens.bgEl = pure ? '#06070A' : p.bgEl;
    Tokens.surface = pure ? '#0E1016' : p.surface;
    Tokens.surface2 = pure ? '#161A22' : p.surface2;
    Tokens.surface3 = pure ? '#1E2430' : p.surface3;
    Tokens.line = p.line;
    Tokens.lineSoft = pure ? '#151922' : p.lineSoft;
    Tokens.fg = p.fg;
    Tokens.dim = p.dim;
    Tokens.dim2 = p.dim2;
    Tokens.ok = p.ok;
    Tokens.warn = p.warn;
    Tokens.err = p.err;
    Tokens.gold = p.gold;
    Tokens.goldBg = p.goldBg;
    Tokens.levelBg = p.levelBg;
    Tokens.glassStrong = p.glassStrong;
    Tokens.glassLine = p.glassLine;
    Tokens.pillEdge = p.pillEdge;
    Tokens.glassBar = p.glassBar;
    Tokens.popBg = p.popBg;
    Tokens.popShadow = p.popShadow;
    Tokens.scrim = p.scrim;
    Tokens.applyAccent(Tokens.accentId);
  }

  static applyAccent(accentId: string): void {
    const preset: AccentPreset = Tokens.presetOf(accentId);
    Tokens.accentId = preset.id;
    const dark: boolean = Tokens.isDark;
    Tokens.accent = dark ? preset.dark : preset.light;
    Tokens.accentStrong = preset.strong;
    Tokens.accentSoft = dark ? preset.softDark : preset.softLight;
    Tokens.accentGlow = dark ? preset.glowDark : preset.glowLight;
    Tokens.accentTintCard = dark ? preset.tintCardDark : preset.tintCardLight;
    Tokens.accentTintBorder = dark ? preset.tintBorderDark : preset.tintBorderLight;
  }
}
