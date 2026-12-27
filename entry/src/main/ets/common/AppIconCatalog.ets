/**
 * 应用桌面图标目录与组合解析器（单一真源）：
 * - 基于 HarmonyOS API 26 原生分层图标（app.json5 alternateIcons + bundleManager.setAlternateIcon）；
 * - 完整保留历史图标 ID（'' / 'dark_bala' / 'tv_pink'），并扩展 7 款前景样式 × 10 款背景配色共 70 种原生分层桌面图标（含纯线条单色与白框手绘字标风格）；
 * - 预览直接复用真实分层背景图 + 透明前景图叠加渲染，确保应用内预览与系统桌面呈现严格一致。
 */

export interface IconStyleSpec {
  id: string;
  name: string;
  desc: string;
}

export interface IconBgSpec {
  id: string;
  name: string;
  swatchTop: string;
  swatchBottom: string;
  accentId: string;
  isLightBg: boolean;
}

export interface IconPresetSpec {
  iconName: string;
  styleId: string;
  bgId: string;
  title: string;
  subtitle: string;
  tag: string;
}

export interface ParsedIconCombo {
  styleId: string;
  bgId: string;
}

export interface IconVisualLayers {
  bgRes: Resource;
  fgRes: Resource;
  isLightBg: boolean;
}

export const ICON_STYLES: IconStyleSpec[] = [
  { id: 'play_tv', name: '经典电视', desc: '标志小电视播放标' },
  { id: 'cute_tv', name: '颜文字', desc: '呆萌开心表情电视' },
  { id: 'bala_tv', name: '萌趣 Bala', desc: '双框柔光电视字标' },
  { id: 'bala_word', name: '潮酷字标', desc: '双行几何潮牌排版' },
  { id: 'minimal_play', name: '极简播片', desc: '无天线极简方框标' },
  { id: 'line_mono', name: '纯线单色', desc: '极简空心细线电视' },
  { id: 'bili_box', name: '白框字标', desc: '白框双行手绘字标' }
];

export const ICON_BGS: IconBgSpec[] = [
  { id: 'pink', name: '珊瑚粉', swatchTop: '#FC739B', swatchBottom: '#E84A7F', accentId: 'pink', isLightBg: false },
  { id: 'dark', name: '曜石黑', swatchTop: '#2D3240', swatchBottom: '#101218', accentId: '', isLightBg: false },
  { id: 'white', name: '极简白', swatchTop: '#FFFFFF', swatchBottom: '#E6ECF5', accentId: '', isLightBg: true },
  { id: 'blue', name: '晴空蓝', swatchTop: '#599CFF', swatchBottom: '#2357DE', accentId: 'blue', isLightBg: false },
  { id: 'emerald', name: '翠玉绿', swatchTop: '#30DBA3', swatchBottom: '#058E63', accentId: 'emerald', isLightBg: false },
  { id: 'amber', name: '琥珀金', swatchTop: '#FFC640', swatchBottom: '#DC7004', accentId: 'amber', isLightBg: false },
  { id: 'violet', name: '星云紫', swatchTop: '#AE82FF', swatchBottom: '#6B30E6', accentId: 'violet', isLightBg: false },
  { id: 'crimson', name: '朱砂红', swatchTop: '#FF6E77', swatchBottom: '#D62238', accentId: 'crimson', isLightBg: false },
  { id: 'cyan', name: '青瓷色', swatchTop: '#2EDBF0', swatchBottom: '#068AAE', accentId: 'cyan', isLightBg: false },
  { id: 'slate', name: '石墨灰', swatchTop: '#66768C', swatchBottom: '#2A3342', accentId: 'slate', isLightBg: false }
];

export const CURATED_ICON_PRESETS: IconPresetSpec[] = [
  { iconName: '', styleId: 'play_tv', bgId: 'pink', title: '经典默认', subtitle: '珊瑚粉播放电视', tag: '默认' },
  { iconName: 'dark_bala', styleId: 'bala_word', bgId: 'dark', title: '暗黑 Bala', subtitle: '曜石黑双色字标', tag: '暗夜' },
  { iconName: 'tv_pink', styleId: 'bala_tv', bgId: 'pink', title: '萌粉电视', subtitle: '柔光 Bala 粉框', tag: '人气' },
  { iconName: 'ico_bili_box_pink', styleId: 'bili_box', bgId: 'pink', title: '粉框 Bala', subtitle: '白框双行手绘字标', tag: '新款' },
  { iconName: 'ico_play_tv_white', styleId: 'play_tv', bgId: 'white', title: '极简纯白', subtitle: '珠光白珊瑚粉标', tag: '极简' },
  { iconName: 'ico_play_tv_dark', styleId: 'play_tv', bgId: 'dark', title: '暗夜霓虹', subtitle: '曜石黑霓虹粉标', tag: '深色' },
  { iconName: 'ico_cute_tv_pink', styleId: 'cute_tv', bgId: 'pink', title: '呆萌颜文字', subtitle: '经典开心小电视', tag: '趣味' },
  { iconName: 'ico_play_tv_blue', styleId: 'play_tv', bgId: 'blue', title: '晴空电视', subtitle: '清爽蓝白小电视', tag: '主题' },
  { iconName: 'ico_bala_word_white', styleId: 'bala_word', bgId: 'white', title: '纯白字标', subtitle: '极简浅色双色标', tag: '浅色' },
  { iconName: 'ico_minimal_play_slate', styleId: 'minimal_play', bgId: 'slate', title: '钛灰极简', subtitle: '低调办公播片标', tag: '低调' },
  { iconName: 'ico_line_mono_white', styleId: 'line_mono', bgId: 'white', title: '素白线稿', subtitle: '纯黑细线极简单色', tag: '单色' },
  { iconName: 'ico_line_mono_dark', styleId: 'line_mono', bgId: 'dark', title: '暗夜线稿', subtitle: '曜石黑纯白细线标', tag: '线稿' },
  { iconName: 'ico_line_mono_slate', styleId: 'line_mono', bgId: 'slate', title: '石墨线稿', subtitle: '石墨灰纯白单线标', tag: '素雅' }
];

export class AppIconCatalog {
  static readonly TOTAL_COMBINATIONS: number = ICON_STYLES.length * ICON_BGS.length;

  static isValidStyle(styleId: string): boolean {
    for (let i = 0; i < ICON_STYLES.length; i++) {
      if (ICON_STYLES[i].id === styleId) {
        return true;
      }
    }
    return false;
  }

  static isValidBg(bgId: string): boolean {
    for (let i = 0; i < ICON_BGS.length; i++) {
      if (ICON_BGS[i].id === bgId) {
        return true;
      }
    }
    return false;
  }

  static iconNameOf(styleId: string, bgId: string): string {
    const st: string = AppIconCatalog.isValidStyle(styleId) ? styleId : 'play_tv';
    const bg: string = AppIconCatalog.isValidBg(bgId) ? bgId : 'pink';
    if (st === 'play_tv' && bg === 'pink') {
      return '';
    }
    if (st === 'bala_word' && bg === 'dark') {
      return 'dark_bala';
    }
    if (st === 'bala_tv' && bg === 'pink') {
      return 'tv_pink';
    }
    return 'ico_' + st + '_' + bg;
  }

  static parseIconName(iconName: string): ParsedIconCombo {
    if (iconName === '') {
      return { styleId: 'play_tv', bgId: 'pink' };
    }
    if (iconName === 'dark_bala') {
      return { styleId: 'bala_word', bgId: 'dark' };
    }
    if (iconName === 'tv_pink') {
      return { styleId: 'bala_tv', bgId: 'pink' };
    }
    if (iconName.startsWith('ico_')) {
      const rest: string = iconName.slice(4);
      for (let i = 0; i < ICON_STYLES.length; i++) {
        const prefix: string = ICON_STYLES[i].id + '_';
        if (rest.startsWith(prefix)) {
          const bgCandidate: string = rest.slice(prefix.length);
          if (AppIconCatalog.isValidBg(bgCandidate)) {
            return { styleId: ICON_STYLES[i].id, bgId: bgCandidate };
          }
        }
      }
    }
    return { styleId: 'play_tv', bgId: 'pink' };
  }

  /** 将任意持久化或外部传入的图标 ID 归一化为合法标准名（非法值回落经典默认 ''） */
  static normalizeIconName(iconName: string): string {
    const combo: ParsedIconCombo = AppIconCatalog.parseIconName(iconName);
    return AppIconCatalog.iconNameOf(combo.styleId, combo.bgId);
  }

  /** 解析与 AppScope/resources/base/media/layered_*.json 严格一一对应的分层图标资源名 */
  static layeredResourceNameOf(iconName: string): string {
    const normalized: string = AppIconCatalog.normalizeIconName(iconName);
    if (normalized === '') {
      return 'layered_image';
    }
    return 'layered_' + normalized;
  }

  static styleNameOf(styleId: string): string {
    for (let i = 0; i < ICON_STYLES.length; i++) {
      if (ICON_STYLES[i].id === styleId) {
        return ICON_STYLES[i].name;
      }
    }
    return '经典电视';
  }

  static styleDescOf(styleId: string): string {
    for (let i = 0; i < ICON_STYLES.length; i++) {
      if (ICON_STYLES[i].id === styleId) {
        return ICON_STYLES[i].desc;
      }
    }
    return '标志小电视播放标';
  }

  static bgNameOf(bgId: string): string {
    for (let i = 0; i < ICON_BGS.length; i++) {
      if (ICON_BGS[i].id === bgId) {
        return ICON_BGS[i].name;
      }
    }
    return '珊瑚粉';
  }

  static bgIdForAccent(accentId: string): string {
    for (let i = 0; i < ICON_BGS.length; i++) {
      if (ICON_BGS[i].accentId !== '' && ICON_BGS[i].accentId === accentId) {
        return ICON_BGS[i].id;
      }
    }
    return 'pink';
  }

  static displayNameOf(iconName: string): string {
    for (let i = 0; i < CURATED_ICON_PRESETS.length; i++) {
      if (CURATED_ICON_PRESETS[i].iconName === iconName) {
        return CURATED_ICON_PRESETS[i].title;
      }
    }
    const combo: ParsedIconCombo = AppIconCatalog.parseIconName(iconName);
    return AppIconCatalog.styleNameOf(combo.styleId) + ' · ' + AppIconCatalog.bgNameOf(combo.bgId);
  }

  static shortValueLabelOf(iconName: string): string {
    if (iconName === '') {
      return '经典默认';
    }
    return AppIconCatalog.displayNameOf(iconName);
  }

  private static bgResourceOf(styleId: string, bgId: string): Resource {
    if (styleId === 'bala_word' && bgId === 'dark') {
      return $r('app.media.dark_bala_bg');
    }
    if (styleId === 'bala_tv' && bgId === 'pink') {
      return $r('app.media.tv_pink_bg');
    }
    if (bgId === 'dark') {
      return $r('app.media.ico_bg_dark');
    }
    if (bgId === 'white') {
      return $r('app.media.ico_bg_white');
    }
    if (bgId === 'blue') {
      return $r('app.media.ico_bg_blue');
    }
    if (bgId === 'emerald') {
      return $r('app.media.ico_bg_emerald');
    }
    if (bgId === 'amber') {
      return $r('app.media.ico_bg_amber');
    }
    if (bgId === 'violet') {
      return $r('app.media.ico_bg_violet');
    }
    if (bgId === 'crimson') {
      return $r('app.media.ico_bg_crimson');
    }
    if (bgId === 'cyan') {
      return $r('app.media.ico_bg_cyan');
    }
    if (bgId === 'slate') {
      return $r('app.media.ico_bg_slate');
    }
    return $r('app.media.background');
  }

  private static fgResourceOf(styleId: string, bgId: string): Resource {
    if (styleId === 'play_tv') {
      if (bgId === 'white') {
        return $r('app.media.ico_fg_play_tv_onlight');
      }
      if (bgId === 'dark') {
        return $r('app.media.ico_fg_play_tv_ondark');
      }
      return $r('app.media.foreground');
    }
    if (styleId === 'cute_tv') {
      if (bgId === 'white') {
        return $r('app.media.ico_fg_cute_tv_onlight');
      }
      if (bgId === 'dark') {
        return $r('app.media.ico_fg_cute_tv_ondark');
      }
      return $r('app.media.ico_fg_cute_tv_white');
    }
    if (styleId === 'bala_tv') {
      if (bgId === 'pink') {
        return $r('app.media.tv_pink_fg');
      }
      if (bgId === 'white') {
        return $r('app.media.ico_fg_bala_tv_onlight');
      }
      return $r('app.media.ico_fg_bala_tv_white');
    }
    if (styleId === 'bala_word') {
      if (bgId === 'dark') {
        return $r('app.media.dark_bala_fg');
      }
      if (bgId === 'white') {
        return $r('app.media.ico_fg_bala_word_onlight');
      }
      return $r('app.media.ico_fg_bala_word_white');
    }
    if (styleId === 'line_mono') {
      if (bgId === 'white') {
        return $r('app.media.ico_fg_line_mono_onlight');
      }
      return $r('app.media.ico_fg_line_mono_white');
    }
    if (styleId === 'bili_box') {
      if (bgId === 'white') {
        return $r('app.media.ico_fg_bili_box_onlight');
      }
      return $r('app.media.ico_fg_bili_box_white');
    }
    // minimal_play
    if (bgId === 'white') {
      return $r('app.media.ico_fg_minimal_play_onlight');
    }
    if (bgId === 'dark') {
      return $r('app.media.ico_fg_minimal_play_ondark');
    }
    return $r('app.media.ico_fg_minimal_play_white');
  }

  static visualOf(styleId: string, bgId: string): IconVisualLayers {
    return {
      bgRes: AppIconCatalog.bgResourceOf(styleId, bgId),
      fgRes: AppIconCatalog.fgResourceOf(styleId, bgId),
      isLightBg: bgId === 'white'
    };
  }

  static visualByName(iconName: string): IconVisualLayers {
    const combo: ParsedIconCombo = AppIconCatalog.parseIconName(iconName);
    return AppIconCatalog.visualOf(combo.styleId, combo.bgId);
  }
}
