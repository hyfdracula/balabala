/**
 * 评论区底部发送按钮与输入区沉浸光感策略（纯逻辑模块，零 HarmonyOS SDK 依赖，可直接被 Node 单测加载）：
 * - 默认关闭（false），100% 保持老用户现有实色主题发送按钮与经典评论发评圆钮行为；
 * - 用户在「高级视觉与光感」或「动态与评论」设置中开启后，在全局沉浸光感启用且「评论区与楼中楼」分区域光感开启时：
 *   1. 全站评论区底部「发送」按钮升级为响应全局光感强度（0%~100%）、材质档位（精美/轻柔）、播放页光感档次（稳态/均衡/极致纯透）、
 *      深浅色及主题强调色的液态玻璃胶囊（待输入晶透态 + 有内容主题流光玻璃态，兼顾光感与 WCAG 可读性）；
 *   2. 同步协调同行输入框与表情/@/图片圆钮玻璃薄纱；
 *   3. 播放页评论区右下/左下悬浮写评论圆钮可脱离「播放页信息区按钮沉浸光感」独立启用原生 Tabs + ImmersiveMaterial 实时折射，
 *      楼中楼悬浮回复圆钮同步响应全局光感强度与通透档次。
 */

import {
  GLASS_STRENGTH_DEFAULT,
  GLASS_STRENGTH_MAX,
  GLASS_STRENGTH_MIN,
  PLAYER_GLASS_TIER_BALANCED,
  PLAYER_GLASS_TIER_CRYSTAL,
  PlayerGlassTier,
  normalizePlayerGlassTier
} from './GlassPolicy';
import { resolveRegionGlassActive } from './GlassRegionPolicy';

export const COMMENT_SEND_IMMERSIVE_DEFAULT: boolean = false;

export interface CommentSendButtonVisualSpec {
  useGlass: boolean;
  bgColor: string;
  textColor: string;
  blurRadius: number;
  blurSaturation: number;
  blurBrightness: number;
  blurTintColor: string;
  borderWidth: number;
  borderColor: string;
  shadowRadius: number;
  shadowColor: string;
  shadowOffsetY: number;
}

export interface CommentComposerFieldSpec {
  useGlass: boolean;
  bgColor: string;
  borderWidth: number;
  borderColor: string;
}

export interface SubReplyFabGlassSpec {
  enhanced: boolean;
  blurRadius: number;
  blurSaturation: number;
  blurBrightness: number;
  blurTintColor: string;
  borderWidth: number;
  borderColor: string;
  shadowRadius: number;
  shadowColor: string;
  shadowOffsetY: number;
}

export function normalizeCommentSendImmersive(raw: boolean | undefined | null): boolean {
  return raw === true;
}

/**
 * 解析评论区发送按钮沉浸光感最终生效态：
 * 需同时满足全局沉浸光感开启（hdsOn && materialQuality !== 'smooth'）、
 * 「评论区与楼中楼」分区域光感开启，以及用户主动开启 `commentSendImmersive` 开关。
 */
export function resolveCommentSendGlassActive(
  hdsOn: boolean,
  materialQuality: string,
  glassCommentOn: boolean,
  commentSendImmersive: boolean
): boolean {
  if (!normalizeCommentSendImmersive(commentSendImmersive)) {
    return false;
  }
  return resolveRegionGlassActive(hdsOn, materialQuality, glassCommentOn);
}

/** 常驻栏跟随评论区域，编辑器另需开启发送光感。 */
export function resolveCommentTriggerBarGlassActive(
  hdsOn: boolean,
  materialQuality: string,
  glassCommentOn: boolean
): boolean {
  return resolveRegionGlassActive(hdsOn, materialQuality, glassCommentOn);
}

export function resolveCommentTriggerBarFieldSpec(
  hdsOn: boolean,
  materialQuality: string,
  glassCommentOn: boolean,
  themeDark: boolean,
  glassStrength: number,
  surface2Hex: string
): CommentComposerFieldSpec {
  const active: boolean = resolveCommentTriggerBarGlassActive(hdsOn, materialQuality, glassCommentOn);
  return resolveCommentComposerFieldSpec(active, themeDark, glassStrength, surface2Hex);
}

/**
 * 判定播放页底部右下/左下角悬浮圆钮是否启用原生 `Tabs(BarPosition.End)` + `ImmersiveMaterial`：
 * - `fabOrbKind === 'compose'`（评论页发评论圆钮）：需评论分区域光感开启，且「播放页信息区按钮沉浸光感」或
 *   「评论区发送按钮沉浸光感」任一开启；
 * - 其余形态（如简介页智感握姿「直达评论区」圆钮 `quick`）：沿用 `playerPanelImmersive` 原策略，不扩大影响面。
 */
export function resolvePlayerCommentFabNativeImmersive(
  hdsOn: boolean,
  materialQuality: string,
  glassCommentOn: boolean,
  playerPanelImmersive: boolean,
  commentSendImmersive: boolean,
  fabOrbKind: string
): boolean {
  if (!hdsOn || materialQuality === 'smooth') {
    return false;
  }
  if (fabOrbKind === 'compose') {
    if (!glassCommentOn) {
      return false;
    }
    return playerPanelImmersive === true || commentSendImmersive === true;
  }
  return playerPanelImmersive === true;
}

function clampStrength(raw: number): number {
  if (!Number.isFinite(raw)) {
    return GLASS_STRENGTH_DEFAULT;
  }
  return Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, Math.round(raw)));
}

function formatArgbHex(alpha: number, rgb6: string): string {
  const clamped: number = Math.max(0, Math.min(255, Math.round(alpha)));
  const aa: string = clamped.toString(16).toUpperCase().padStart(2, '0');
  return '#' + aa + rgb6;
}

export function extractHexRgb6(hex: string | undefined, fallbackRgb6: string = 'FB7299'): string {
  if (typeof hex !== 'string') {
    return fallbackRgb6;
  }
  const clean: string = hex.trim().replace('#', '').toUpperCase();
  if (/^[0-9A-F]{6}$/.test(clean)) {
    return clean;
  }
  if (/^[0-9A-F]{8}$/.test(clean)) {
    return clean.substring(2);
  }
  return fallbackRgb6;
}

/**
 * 计算评论区底部「发送」按钮的完整视觉规格：
 * - `glassActive === false`：100% 保持原实色主题色胶囊（零视觉变化）；
 * - `glassActive === true` & `hasContent === false`（待输入态）：晶透轻薄液态玻璃底 + 清晰高光边 + 主题色文字；
 * - `glassActive === true` & `hasContent === true`（就绪态）：主题色半透流光液态玻璃 + 镜面高光边 + 柔和发光投影 + 高对比白字。
 */
export function resolveCommentSendButtonVisualSpec(
  glassActive: boolean,
  themeDark: boolean,
  materialQuality: string,
  glassStrength: number,
  playerGlassTier: string,
  hasContent: boolean,
  accentHex: string,
  accentInkHex: string
): CommentSendButtonVisualSpec {
  const safeAccent: string = accentHex !== '' ? accentHex : (themeDark ? '#FF80A6' : '#FB7299');
  const safeInk: string = accentInkHex !== '' ? accentInkHex : '#FFFFFF';
  if (!glassActive) {
    return {
      useGlass: false,
      bgColor: safeAccent,
      textColor: safeInk,
      blurRadius: 0,
      blurSaturation: 1.0,
      blurBrightness: 1.0,
      blurTintColor: '#00000000',
      borderWidth: 0,
      borderColor: '#00000000',
      shadowRadius: 0,
      shadowColor: '#00000000',
      shadowOffsetY: 0
    };
  }

  const s: number = clampStrength(glassStrength);
  const t: number = s / 100;
  const isSoft: boolean = materialQuality === 'soft';
  const tier: PlayerGlassTier = normalizePlayerGlassTier(playerGlassTier);
  const accentRgb: string = extractHexRgb6(safeAccent, themeDark ? 'FF80A6' : 'FB7299');

  let blurRadius: number;
  if (tier === PLAYER_GLASS_TIER_CRYSTAL) {
    blurRadius = Math.round((isSoft ? 22 : 26) - t * 10);
  } else if (tier === PLAYER_GLASS_TIER_BALANCED) {
    blurRadius = Math.round((isSoft ? 24 : 28) - t * 9);
  } else {
    blurRadius = Math.round((isSoft ? 26 : 30) - t * 8);
  }
  const blurSaturation: number = Number(((isSoft ? 1.08 : 1.16) + t * (isSoft ? 0.24 : 0.44)).toFixed(2));
  const blurBrightness: number = themeDark
    ? Number((1.05 + t * 0.04).toFixed(2))
    : Number((1.01 + t * 0.02).toFixed(2));

  if (!hasContent) {
    let tintAlpha: number;
    let tintRgb: string;
    if (themeDark) {
      tintRgb = tier === PLAYER_GLASS_TIER_CRYSTAL ? '141C2A' : (tier === PLAYER_GLASS_TIER_BALANCED ? '182030' : '1C2434');
      const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x6E : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x7E : 0x90);
      const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x2E : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x42 : 0x56);
      tintAlpha = Math.min(0xB4, Math.round(hi - t * (hi - lo) + (isSoft ? 0x0E : 0)));
    } else {
      tintRgb = 'FFFFFF';
      const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xC6 : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xD4 : 0xE0);
      const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x70 : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x8C : 0xA8);
      tintAlpha = Math.min(0xEE, Math.round(hi - t * (hi - lo) + (isSoft ? 0x0C : 0)));
    }
    const borderColor: string = themeDark
      ? formatArgbHex(0x42 + t * (0x78 - 0x42), 'FFFFFF')
      : formatArgbHex(0x4A + t * (0x66 - 0x4A), accentRgb);
    return {
      useGlass: true,
      bgColor: '#00000000',
      textColor: safeAccent,
      blurRadius: blurRadius,
      blurSaturation: blurSaturation,
      blurBrightness: blurBrightness,
      blurTintColor: formatArgbHex(tintAlpha, tintRgb),
      borderWidth: 0.9,
      borderColor: borderColor,
      shadowRadius: 12,
      shadowColor: themeDark ? '#4D000000' : '#1F1C2C4D',
      shadowOffsetY: 3
    };
  }

  let readyAlpha: number;
  if (themeDark) {
    const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xDC : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xE2 : 0xE8);
    const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xA2 : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xB2 : 0xC2);
    readyAlpha = Math.min(0xF0, Math.round(hi - t * (hi - lo) + (isSoft ? 0x0A : 0)));
  } else {
    const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xE2 : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xE8 : 0xEE);
    const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xAE : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xBC : 0xCA);
    readyAlpha = Math.min(0xF4, Math.round(hi - t * (hi - lo) + (isSoft ? 0x08 : 0)));
  }
  const readyBorder: string = themeDark
    ? formatArgbHex(0x66 + t * (0x99 - 0x66), 'FFFFFF')
    : '#88FFFFFF';
  return {
    useGlass: true,
    bgColor: '#00000000',
    textColor: safeInk,
    blurRadius: blurRadius,
    blurSaturation: blurSaturation,
    blurBrightness: blurBrightness,
    blurTintColor: formatArgbHex(readyAlpha, accentRgb),
    borderWidth: 0.95,
    borderColor: readyBorder,
    shadowRadius: 14,
    shadowColor: formatArgbHex(themeDark ? 0x59 : 0x47, accentRgb),
    shadowOffsetY: 4
  };
}

/**
 * 计算与沉浸光感「发送」按钮同行的输入栏控件（输入框、表情/@/图片圆钮）的玻璃薄纱样式：
 * - 未开启时严格回退原有实色 `surface2Hex` 与无边框；
 * - 开启后提供与 `StoryCommentSheet` 一致的半透玻璃薄纱与细高光边，消除一排实底按钮夹着玻璃发送键的割裂感。
 */
export function resolveCommentComposerFieldSpec(
  glassActive: boolean,
  themeDark: boolean,
  glassStrength: number,
  surface2Hex: string
): CommentComposerFieldSpec {
  if (!glassActive) {
    return {
      useGlass: false,
      bgColor: surface2Hex,
      borderWidth: 0,
      borderColor: '#00000000'
    };
  }
  const t: number = clampStrength(glassStrength) / 100;
  if (themeDark) {
    const alpha: number = Math.round(0x36 - t * (0x36 - 0x1F));
    return {
      useGlass: true,
      bgColor: formatArgbHex(alpha, 'FFFFFF'),
      borderWidth: 0.6,
      borderColor: formatArgbHex(0x22 + t * (0x3A - 0x22), 'FFFFFF')
    };
  }
  const alpha: number = Math.round(0xCC - t * (0xCC - 0x94));
  return {
    useGlass: true,
    bgColor: formatArgbHex(alpha, 'FFFFFF'),
    borderWidth: 0.6,
    borderColor: '#260F172A'
  };
}

/**
 * 计算楼中楼悬浮回复圆钮（`SubReplyFloatingFab`）在开启「评论区发送按钮沉浸光感」后的动态玻璃规格：
 * - 关闭开关时返回 `enhanced: false`，100% 沿用现有保守磨砂底衬；
 * - 开启开关后随全局光感强度（0%~100%）与播放页光感档次（稳态/均衡/极致纯透）动态通透，解决高光感下厚底不透的问题。
 */
export function resolveSubReplyFabGlassSpec(
  commentSendImmersive: boolean,
  fabGlassOn: boolean,
  themeDark: boolean,
  materialQuality: string,
  glassStrength: number,
  playerGlassTier: string
): SubReplyFabGlassSpec {
  if (!commentSendImmersive || !fabGlassOn) {
    return {
      enhanced: false,
      blurRadius: 0,
      blurSaturation: 1.0,
      blurBrightness: 1.0,
      blurTintColor: '#00000000',
      borderWidth: 0,
      borderColor: '#00000000',
      shadowRadius: 18,
      shadowColor: themeDark ? '#66000000' : '#261C2C4D',
      shadowOffsetY: 5
    };
  }
  const s: number = clampStrength(glassStrength);
  const t: number = s / 100;
  const isSoft: boolean = materialQuality === 'soft';
  const tier: PlayerGlassTier = normalizePlayerGlassTier(playerGlassTier);
  const radius: number = Math.round((isSoft ? 22 : 28) - t * (tier === PLAYER_GLASS_TIER_CRYSTAL ? 11 : 8));
  const saturation: number = Number(((isSoft ? 1.08 : 1.16) + t * (isSoft ? 0.24 : 0.44)).toFixed(2));
  const brightness: number = themeDark ? 1.07 : 1.03;

  let alpha: number;
  let rgb: string;
  if (themeDark) {
    rgb = tier === PLAYER_GLASS_TIER_CRYSTAL ? '162030' : '1E2638';
    const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x8A : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x9C : 0xAE);
    const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x38 : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x52 : 0x70);
    alpha = Math.min(0xCC, Math.round(hi - t * (hi - lo) + (isSoft ? 0x10 : 0)));
  } else {
    rgb = 'FFFFFF';
    const hi: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0xCC : (tier === PLAYER_GLASS_TIER_BALANCED ? 0xD8 : 0xE2);
    const lo: number = tier === PLAYER_GLASS_TIER_CRYSTAL ? 0x6E : (tier === PLAYER_GLASS_TIER_BALANCED ? 0x8E : 0xAE);
    alpha = Math.min(0xEE, Math.round(hi - t * (hi - lo) + (isSoft ? 0x0E : 0)));
  }
  const rimColor: string = themeDark
    ? formatArgbHex(0x4A + t * (0x7E - 0x4A), 'FFFFFF')
    : formatArgbHex(0xA6 + t * (0xE6 - 0xA6), 'FFFFFF');
  return {
    enhanced: true,
    blurRadius: radius,
    blurSaturation: saturation,
    blurBrightness: brightness,
    blurTintColor: formatArgbHex(alpha, rgb),
    borderWidth: 1.0,
    borderColor: rimColor,
    shadowRadius: 20,
    shadowColor: themeDark ? '#59000000' : '#241C2C4D',
    shadowOffsetY: 5
  };
}

export function commentSendImmersiveSubtitle(globalGlassActive: boolean, glassCommentOn: boolean): string {
  if (!globalGlassActive) {
    return '当前为经典实色 / 流畅档，切回「沉浸光感」且非流畅档后生效（默认关闭）';
  }
  if (!glassCommentOn) {
    return '当前在分区域光感中已关闭「评论区与楼中楼」，重新开启该区域后生效（默认关闭）';
  }
  return '为视频、竖屏连刷、动态、专栏与消息评论区底部发送按钮、输入栏及播放页右下发评论圆钮适配液态玻璃质感（默认关闭）';
}

export function commentSendImmersiveToast(
  nextOn: boolean,
  globalGlassActive: boolean,
  glassCommentOn: boolean
): string {
  if (!nextOn) {
    return '已恢复评论区经典实色发送按钮';
  }
  if (!globalGlassActive) {
    return '已开启评论区发送按钮沉浸光感（需切回沉浸光感皮肤且非流畅档生效）';
  }
  if (!glassCommentOn) {
    return '已开启评论区发送按钮沉浸光感（需在分区域控制中开启评论区光感后生效）';
  }
  return '已开启评论区发送按钮沉浸光感（强度与全局光感统一）';
}
