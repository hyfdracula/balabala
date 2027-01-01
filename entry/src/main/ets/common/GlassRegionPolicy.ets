/**
 * 全局沉浸光感分区域独立开关策略（纯逻辑模块，零 HarmonyOS SDK 依赖，可直接被 Node 单测加载）：
 * - 在保留全局「沉浸光感 / 经典实色」总开关与「全局沉浸光感强度」的前提下，
 *   将原本强绑定全局 hdsOn 的 5 个核心沉浸光感区域解耦为可独立开关的细粒度区域；
 * - 所有区域默认开启（true），100% 保持老用户既有默认视觉体验；
 * - 当全局关闭沉浸光感（hdsOn === false 或 materialQuality === 'smooth'）时，所有区域自动回退实色，同时保留各区域用户偏好记忆。
 */

export type GlassRegion = 'dock' | 'topBar' | 'comment' | 'sheet' | 'storyRail';

export const GLASS_REGION_DOCK: GlassRegion = 'dock';
export const GLASS_REGION_TOP_BAR: GlassRegion = 'topBar';
export const GLASS_REGION_COMMENT: GlassRegion = 'comment';
export const GLASS_REGION_SHEET: GlassRegion = 'sheet';
export const GLASS_REGION_STORY_RAIL: GlassRegion = 'storyRail';

export const GLASS_DOCK_ON_DEFAULT: boolean = true;
export const GLASS_TOP_BAR_ON_DEFAULT: boolean = true;
export const GLASS_COMMENT_ON_DEFAULT: boolean = true;
export const GLASS_SHEET_ON_DEFAULT: boolean = true;
export const GLASS_STORY_RAIL_ON_DEFAULT: boolean = true;

export const GLASS_REGION_COUNT: number = 5;

export function useCommentTouchLight(region: GlassRegion, native: boolean, enabled: boolean): boolean {
  return region === GLASS_REGION_COMMENT && native && enabled === true;
}

export interface GlassRegionFlags {
  glassDockOn: boolean;
  glassTopBarOn: boolean;
  glassCommentOn: boolean;
  glassSheetOn: boolean;
  glassStoryRailOn: boolean;
}

export interface GlassRegionMeta {
  id: GlassRegion;
  title: string;
  shortLabel: string;
  desc: string;
  toggleId: string;
}

export const GLASS_REGION_OPTIONS: GlassRegionMeta[] = [
  {
    id: GLASS_REGION_DOCK,
    title: '底部导航栏与侧边栏',
    shortLabel: '底栏',
    desc: '底部悬浮主导航胶囊、搜索/竖屏快捷圆钮、平板可收起侧边栏与迷你音频悬浮条',
    toggleId: 'glass_region_toggle_dock'
  },
  {
    id: GLASS_REGION_TOP_BAR,
    title: '顶部悬浮栏与标题胶囊',
    shortLabel: '顶栏',
    desc: '全站顶部返回/功能圆钮、悬浮标题胶囊、频道分段胶囊及各二级页搜索/筛选顶栏',
    toggleId: 'glass_region_toggle_top_bar'
  },
  {
    id: GLASS_REGION_COMMENT,
    title: '评论区与楼中楼',
    shortLabel: '评论楼中楼',
    desc: '播放页、竖屏连刷、动态、专栏与消息中的评论/楼中楼半模态抽屉、悬浮回复钮与弹出回复栏（触摸光圈可在高级视觉与光感中单独开启）',
    toggleId: 'glass_region_toggle_comment'
  },
  {
    id: GLASS_REGION_SHEET,
    title: '半模态弹窗、菜单与轻提示',
    shortLabel: '弹窗轻提示',
    desc: '设置与播放工具半模态、下拉与卡片弹窗菜单、悬浮轻提示条、长按视频详情浮卡及全屏悬浮面板',
    toggleId: 'glass_region_toggle_sheet'
  },
  {
    id: GLASS_REGION_STORY_RAIL,
    title: '竖屏连刷圆钮与大图浮层',
    shortLabel: '连刷与大图',
    desc: '竖屏连刷右侧点赞/收藏/评论互动圆钮，以及全屏查看大图顶部与底部悬浮操作胶囊',
    toggleId: 'glass_region_toggle_story_rail'
  }
];

export function defaultGlassRegionFlags(): GlassRegionFlags {
  return {
    glassDockOn: GLASS_DOCK_ON_DEFAULT,
    glassTopBarOn: GLASS_TOP_BAR_ON_DEFAULT,
    glassCommentOn: GLASS_COMMENT_ON_DEFAULT,
    glassSheetOn: GLASS_SHEET_ON_DEFAULT,
    glassStoryRailOn: GLASS_STORY_RAIL_ON_DEFAULT
  };
}

export function normalizeGlassRegionFlag(raw: boolean | undefined, fallback: boolean = true): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return fallback;
}

/**
 * 计算某个区域最终是否启用沉浸光感：
 * 需同时满足全局沉浸光感开启（hdsOn && materialQuality !== 'smooth'）且该区域独立开关为开启状态。
 */
export function resolveRegionGlassActive(
  hdsOn: boolean,
  materialQuality: string,
  regionOn: boolean
): boolean {
  if (!hdsOn || materialQuality === 'smooth') {
    return false;
  }
  return regionOn === true;
}

export function isGlassRegionEnabledInFlags(flags: GlassRegionFlags, region: GlassRegion): boolean {
  if (region === GLASS_REGION_DOCK) {
    return flags.glassDockOn;
  }
  if (region === GLASS_REGION_TOP_BAR) {
    return flags.glassTopBarOn;
  }
  if (region === GLASS_REGION_COMMENT) {
    return flags.glassCommentOn;
  }
  if (region === GLASS_REGION_SHEET) {
    return flags.glassSheetOn;
  }
  return flags.glassStoryRailOn;
}

export function countEnabledGlassRegions(flags: GlassRegionFlags): number {
  let n: number = 0;
  if (flags.glassDockOn) {
    n += 1;
  }
  if (flags.glassTopBarOn) {
    n += 1;
  }
  if (flags.glassCommentOn) {
    n += 1;
  }
  if (flags.glassSheetOn) {
    n += 1;
  }
  if (flags.glassStoryRailOn) {
    n += 1;
  }
  return n;
}

export function countDisabledGlassRegions(flags: GlassRegionFlags): number {
  return GLASS_REGION_COUNT - countEnabledGlassRegions(flags);
}

export function glassRegionMeta(region: GlassRegion): GlassRegionMeta {
  for (let i = 0; i < GLASS_REGION_OPTIONS.length; i++) {
    if (GLASS_REGION_OPTIONS[i].id === region) {
      return GLASS_REGION_OPTIONS[i];
    }
  }
  return GLASS_REGION_OPTIONS[0];
}

export function glassRegionsSignature(flags: GlassRegionFlags): string {
  return (flags.glassDockOn ? '1' : '0') +
    (flags.glassTopBarOn ? '1' : '0') +
    (flags.glassCommentOn ? '1' : '0') +
    (flags.glassSheetOn ? '1' : '0') +
    (flags.glassStoryRailOn ? '1' : '0');
}

export function summarizeGlassRegionsValue(flags: GlassRegionFlags, globalGlassActive: boolean): string {
  if (!globalGlassActive) {
    return '实色模式未启用';
  }
  const enabled: number = countEnabledGlassRegions(flags);
  if (enabled === GLASS_REGION_COUNT) {
    return '全部开启';
  }
  if (enabled === 0) {
    return '全部关闭';
  }
  return '已开 ' + String(enabled) + '/' + String(GLASS_REGION_COUNT);
}

export function summarizeGlassRegionsSubtitle(flags: GlassRegionFlags, globalGlassActive: boolean): string {
  if (!globalGlassActive) {
    return '当前为经典实色 / 流畅档，切回「沉浸光感」且非流畅档后各区域开关即时生效';
  }
  const disabledLabels: string[] = [];
  for (let i = 0; i < GLASS_REGION_OPTIONS.length; i++) {
    const opt: GlassRegionMeta = GLASS_REGION_OPTIONS[i];
    if (!isGlassRegionEnabledInFlags(flags, opt.id)) {
      disabledLabels.push(opt.shortLabel);
    }
  }
  if (disabledLabels.length === 0) {
    return '底部导航栏、顶部悬浮栏、评论楼中楼、半模态弹窗与竖屏连刷圆钮均可按区域单独关闭';
  }
  if (disabledLabels.length === GLASS_REGION_COUNT) {
    return '全部 5 个核心区域光感均已单独关闭，可随时点此按区域重新开启';
  }
  return '已单独关闭：' + disabledLabels.join('、') + '（其余区域保持沉浸光感）';
}

export function glassRegionToggleToast(
  region: GlassRegion,
  nextOn: boolean,
  globalGlassActive: boolean
): string {
  const meta: GlassRegionMeta = glassRegionMeta(region);
  if (!nextOn) {
    return '已关闭「' + meta.title + '」沉浸光感';
  }
  if (!globalGlassActive) {
    return '已开启「' + meta.title + '」光感（需切回沉浸光感皮肤生效）';
  }
  return '已开启「' + meta.title + '」沉浸光感';
}
