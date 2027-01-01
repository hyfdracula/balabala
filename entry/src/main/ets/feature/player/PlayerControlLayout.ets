/**
 * 播放界面各控件空间位置与栏位分配模型（零鸿蒙 SDK 依赖，可直接在 Node 单测验证）：
 * - 解决横屏全屏顶部控制栏因强制预留系统状态栏高度而整体偏低的问题（#400），同时默认保持原有 #344 避让行为不回归；
 * - 开放顶栏距顶/左右边距、竖屏全屏顶栏偏移、底栏距底/左右边距/双行顺序、锁屏键方位与高度、
 *   全屏状态胶囊位置、常驻浮标四角、同时在看位置、空降跳过胶囊位置，以及核心控制按钮顶/底/收纳自由分配；
 * - 内置 4 套场景预设与全字段安全归一化，确保任意异常输入或旧版配置平滑迁移。
 */

import { PLAYER_HIDDEN_BAR_TOP_CTRL_PAD_VP } from './PlayerStatusBarPolicy';

export type ControlSlotPlacement = 'auto' | 'top' | 'bottom' | 'hidden';
export type ControlChromeStyle = 'pill' | 'minimal';
export type DanmakuCountPlacement = 'auto' | 'top' | 'hidden';
export type LockBtnSideMode = 'auto' | 'left' | 'right' | 'both';
export type BottomRowOrderMode = 'progress_top' | 'actions_top';
export type FsStatusPosMode =
  'auto' | 'top_inline' | 'top_inline_left' | 'top_second_right' | 'top_second_left' | 'bottom_right' | 'bottom_left';
export type FsClockFloatCorner = 'top_right' | 'top_left' | 'bottom_right' | 'bottom_left';
export type FsStatusQuickSide = 'top_right' | 'top_left' | 'custom';
export type OnlinePillPosMode = 'auto' | 'top_inline' | 'top_second_left' | 'top_second_right' | 'hidden';
export type HorizontalSide = 'left' | 'right';
export type PlayerLayoutPresetId = 'default' | 'minimal' | 'compact_top' | 'one_hand' | 'classic_top' | 'custom';

export interface PlayerControlLayoutConfig {
  /** 播放页功能按键与文字大小缩放百分比（65..125，默认 100） */
  controlScalePct: number;
  /** 全屏播放页独立按键大小缩放百分比（-1 表示跟随播放页全局缩放，65..125 为全屏/竖屏连刷/直播全屏独立缩放） */
  fsControlScalePct: number;
  /** 播放页功能按键外观样式：pill（默认圆钮/胶囊底框）| minimal（极简无底框） */
  controlChromeStyle: ControlChromeStyle;
  /** 横屏全屏顶栏距顶（-1 表示自动避让系统状态栏，4..72 为自定义 vp） */
  fsTopBarPadVp: number;
  /** 竖屏全屏顶栏相对状态栏的微调偏移（-16..32 vp，0 表示保持默认） */
  portraitFsTopOffsetVp: number;
  /** 横屏全屏顶栏左右边缘内边距（6..64 vp，默认 22） */
  fsTopSidePadVp: number;
  /** 横屏全屏底栏距底边距（4..64 vp，默认 14；竖屏全屏/宽屏分栏按相对差值偏移） */
  fsBottomPadVp: number;
  /** 全屏底栏左右边缘内边距（-1 表示自动避让屏幕底部圆角，6..64 为自定义 vp） */
  fsBottomSidePadVp: number;
  /** 双行底栏上下顺序：进度条在上（默认）或操作按钮在上 */
  fsBottomRowOrder: BottomRowOrderMode;
  /** 锁屏按钮侧边方位：auto（沿用旧开关）| left | right | both */
  lockBtnSide: LockBtnSideMode;
  /** 锁屏按钮纵向百分比位置（18..78，默认 43） */
  lockBtnPosY: number;
  /** 锁屏按钮距屏幕左右边缘距离（6..56 vp，默认 18） */
  lockBtnEdgePadVp: number;
  /** 唤出控条时全屏时间/网络/电量胶囊位置 */
  fsStatusPos: FsStatusPosMode;
  /** 全屏常驻（隐藏控条时）状态浮标所在角落 */
  fsClockFloatPos: FsClockFloatCorner;
  /** 全屏常驻状态浮标距顶/底边距离（-1 表示默认 10vp，4..64 为自定义 vp） */
  fsClockFloatEdgeVp: number;
  /** 全屏/宽屏下「同时在看」人数胶囊位置 */
  onlinePillPos: OnlinePillPosMode;
  /** 空降助手跳过胶囊所在左右侧 */
  sponsorPillSide: HorizontalSide;
  /** 空降助手跳过胶囊全屏纵向百分比位置（20..82，默认 72） */
  sponsorPillPosY: number;
  /** 弹幕开关与样式设置按钮栏位（auto | top | bottom | hidden） */
  danmakuCtrlPos: ControlSlotPlacement;
  /** 清晰度按钮栏位（auto | top | bottom | hidden） */
  qualityBtnPos: ControlSlotPlacement;
  /** 倍速按钮栏位（auto | top | bottom | hidden） */
  speedBtnPos: ControlSlotPlacement;
  /** AI 字幕按钮栏位（auto | top | bottom | hidden） */
  subtitleBtnPos: ControlSlotPlacement;
  /** 画面比例按钮栏位（auto | top | bottom | hidden） */
  aspectBtnPos: ControlSlotPlacement;
  /** 投屏按钮栏位（auto | top | bottom | hidden；投屏连接中仍常显提醒） */
  castBtnPos: ControlSlotPlacement;
  /** 无弹幕视频截图按钮栏位（auto | top | bottom | hidden） */
  screenshotBtnPos: ControlSlotPlacement;
  /** 顶栏弹幕数入口（auto | top | hidden） */
  danmakuCountPos: DanmakuCountPlacement;
}

export const CTRL_SCALE_PCT_DEFAULT: number = 100;
export const CTRL_SCALE_PCT_MIN: number = 65;
export const CTRL_SCALE_PCT_MAX: number = 125;
export const FS_CTRL_SCALE_FOLLOW: number = -1;
export const CTRL_SCALE_QUICK_STEPS: number[] = [75, 85, 100, 115];
export const FS_TOP_PAD_AUTO: number = -1;
export const FS_TOP_PAD_MIN: number = 4;
export const FS_TOP_PAD_MAX: number = 72;
export const PORTRAIT_FS_TOP_OFFSET_MIN: number = -16;
export const PORTRAIT_FS_TOP_OFFSET_MAX: number = 32;
export const FS_SIDE_PAD_DEFAULT: number = 22;
export const FS_SIDE_PAD_MIN: number = 6;
export const FS_SIDE_PAD_MAX: number = 64;
export const FS_BOTTOM_PAD_DEFAULT: number = 14;
export const FS_BOTTOM_PAD_MIN: number = 4;
export const FS_BOTTOM_PAD_MAX: number = 64;
export const FS_BOTTOM_SIDE_AUTO: number = -1;
export const LOCK_POS_Y_DEFAULT: number = 43;
export const LOCK_POS_Y_MIN: number = 18;
export const LOCK_POS_Y_MAX: number = 78;
export const LOCK_EDGE_PAD_DEFAULT: number = 18;
export const LOCK_EDGE_PAD_MIN: number = 6;
export const LOCK_EDGE_PAD_MAX: number = 56;
export const FLOAT_CLOCK_EDGE_AUTO: number = -1;
export const FLOAT_CLOCK_EDGE_MIN: number = 4;
export const FLOAT_CLOCK_EDGE_MAX: number = 64;
export const SPONSOR_POS_Y_DEFAULT: number = 72;
export const SPONSOR_POS_Y_MIN: number = 20;
export const SPONSOR_POS_Y_MAX: number = 82;

export function defaultPlayerControlLayout(): PlayerControlLayoutConfig {
  return {
    controlScalePct: CTRL_SCALE_PCT_DEFAULT,
    fsControlScalePct: FS_CTRL_SCALE_FOLLOW,
    controlChromeStyle: 'pill',
    fsTopBarPadVp: FS_TOP_PAD_AUTO,
    portraitFsTopOffsetVp: 0,
    fsTopSidePadVp: FS_SIDE_PAD_DEFAULT,
    fsBottomPadVp: FS_BOTTOM_PAD_DEFAULT,
    fsBottomSidePadVp: FS_BOTTOM_SIDE_AUTO,
    fsBottomRowOrder: 'progress_top',
    lockBtnSide: 'auto',
    lockBtnPosY: LOCK_POS_Y_DEFAULT,
    lockBtnEdgePadVp: LOCK_EDGE_PAD_DEFAULT,
    fsStatusPos: 'auto',
    fsClockFloatPos: 'top_right',
    fsClockFloatEdgeVp: FLOAT_CLOCK_EDGE_AUTO,
    onlinePillPos: 'auto',
    sponsorPillSide: 'left',
    sponsorPillPosY: SPONSOR_POS_Y_DEFAULT,
    danmakuCtrlPos: 'auto',
    qualityBtnPos: 'auto',
    speedBtnPos: 'auto',
    subtitleBtnPos: 'auto',
    aspectBtnPos: 'auto',
    castBtnPos: 'auto',
    screenshotBtnPos: 'auto',
    danmakuCountPos: 'auto'
  };
}

export function clonePlayerControlLayout(src: PlayerControlLayoutConfig): PlayerControlLayoutConfig {
  return {
    controlScalePct: src.controlScalePct,
    fsControlScalePct: src.fsControlScalePct,
    controlChromeStyle: src.controlChromeStyle,
    fsTopBarPadVp: src.fsTopBarPadVp,
    portraitFsTopOffsetVp: src.portraitFsTopOffsetVp,
    fsTopSidePadVp: src.fsTopSidePadVp,
    fsBottomPadVp: src.fsBottomPadVp,
    fsBottomSidePadVp: src.fsBottomSidePadVp,
    fsBottomRowOrder: src.fsBottomRowOrder,
    lockBtnSide: src.lockBtnSide,
    lockBtnPosY: src.lockBtnPosY,
    lockBtnEdgePadVp: src.lockBtnEdgePadVp,
    fsStatusPos: src.fsStatusPos,
    fsClockFloatPos: src.fsClockFloatPos,
    fsClockFloatEdgeVp: src.fsClockFloatEdgeVp,
    onlinePillPos: src.onlinePillPos,
    sponsorPillSide: src.sponsorPillSide,
    sponsorPillPosY: src.sponsorPillPosY,
    danmakuCtrlPos: src.danmakuCtrlPos,
    qualityBtnPos: src.qualityBtnPos,
    speedBtnPos: src.speedBtnPos,
    subtitleBtnPos: src.subtitleBtnPos,
    aspectBtnPos: src.aspectBtnPos,
    castBtnPos: src.castBtnPos,
    screenshotBtnPos: src.screenshotBtnPos,
    danmakuCountPos: src.danmakuCountPos
  };
}

function clampInt(val: number, min: number, max: number, fallback: number): number {
  if (!Number.isFinite(val)) {
    return fallback;
  }
  const r: number = Math.round(val);
  if (r < min) {
    return min;
  }
  if (r > max) {
    return max;
  }
  return r;
}

function clampAutoOrInt(val: number, min: number, max: number, fallback: number): number {
  if (!Number.isFinite(val)) {
    return fallback;
  }
  const r: number = Math.round(val);
  if (r < 0) {
    return -1;
  }
  if (r < min) {
    return min;
  }
  if (r > max) {
    return max;
  }
  return r;
}

export function normalizeControlScalePct(raw: number): number {
  return clampInt(raw, CTRL_SCALE_PCT_MIN, CTRL_SCALE_PCT_MAX, CTRL_SCALE_PCT_DEFAULT);
}

export function normalizeFsControlScalePct(raw: number): number {
  return clampAutoOrInt(raw, CTRL_SCALE_PCT_MIN, CTRL_SCALE_PCT_MAX, FS_CTRL_SCALE_FOLLOW);
}

/** 解析当前播放面（半屏/分栏 vs 全屏/Story/直播全屏）最终生效的按键缩放百分比。 */
export function resolveEffectiveControlScalePct(
  layout: PlayerControlLayoutConfig,
  isFullscreenSurface: boolean
): number {
  if (isFullscreenSurface && layout.fsControlScalePct >= 0) {
    return normalizeControlScalePct(layout.fsControlScalePct);
  }
  return normalizeControlScalePct(layout.controlScalePct);
}

export function normalizeControlChromeStyle(raw: string | undefined): ControlChromeStyle {
  return raw === 'minimal' ? 'minimal' : 'pill';
}

function normalizeSlot(raw: string | undefined): ControlSlotPlacement {
  if (raw === 'top' || raw === 'bottom' || raw === 'hidden') {
    return raw;
  }
  return 'auto';
}

function normalizeDanmakuCountPos(raw: string | undefined): DanmakuCountPlacement {
  if (raw === 'top' || raw === 'hidden') {
    return raw;
  }
  return 'auto';
}

function normalizeLockSide(raw: string | undefined): LockBtnSideMode {
  if (raw === 'left' || raw === 'right' || raw === 'both') {
    return raw;
  }
  return 'auto';
}

function normalizeBottomOrder(raw: string | undefined): BottomRowOrderMode {
  return raw === 'actions_top' ? 'actions_top' : 'progress_top';
}

function normalizeFsStatusPos(raw: string | undefined): FsStatusPosMode {
  if (raw === 'top_inline' || raw === 'top_inline_left' || raw === 'top_second_right' ||
    raw === 'top_second_left' || raw === 'bottom_right' || raw === 'bottom_left') {
    return raw;
  }
  return 'auto';
}

function normalizeFloatCorner(raw: string | undefined): FsClockFloatCorner {
  if (raw === 'top_left' || raw === 'bottom_right' || raw === 'bottom_left') {
    return raw;
  }
  return 'top_right';
}

function normalizeOnlinePos(raw: string | undefined): OnlinePillPosMode {
  if (raw === 'top_inline' || raw === 'top_second_left' || raw === 'top_second_right' || raw === 'hidden') {
    return raw;
  }
  return 'auto';
}

function normalizeHorizontalSide(raw: string | undefined): HorizontalSide {
  return raw === 'right' ? 'right' : 'left';
}

export function normalizePlayerControlLayout(raw: Object | null | undefined): PlayerControlLayoutConfig {
  const def: PlayerControlLayoutConfig = defaultPlayerControlLayout();
  if (raw === undefined || raw === null || typeof raw !== 'object') {
    return def;
  }
  const r: Record<string, Object> = raw as Record<string, Object>;
  const readNum = (k: string, fb: number): number => {
    const v: Object | undefined = r[k];
    if (typeof v === 'number' && Number.isFinite(v)) {
      return v;
    }
    return fb;
  };
  const readStr = (k: string): string | undefined => {
    const v: Object | undefined = r[k];
    return typeof v === 'string' ? v : undefined;
  };
  return {
    controlScalePct: normalizeControlScalePct(readNum('controlScalePct', def.controlScalePct)),
    fsControlScalePct: normalizeFsControlScalePct(readNum('fsControlScalePct', def.fsControlScalePct)),
    controlChromeStyle: normalizeControlChromeStyle(readStr('controlChromeStyle')),
    fsTopBarPadVp: clampAutoOrInt(readNum('fsTopBarPadVp', def.fsTopBarPadVp), FS_TOP_PAD_MIN, FS_TOP_PAD_MAX, def.fsTopBarPadVp),
    portraitFsTopOffsetVp: clampInt(readNum('portraitFsTopOffsetVp', def.portraitFsTopOffsetVp), PORTRAIT_FS_TOP_OFFSET_MIN, PORTRAIT_FS_TOP_OFFSET_MAX, def.portraitFsTopOffsetVp),
    fsTopSidePadVp: clampInt(readNum('fsTopSidePadVp', def.fsTopSidePadVp), FS_SIDE_PAD_MIN, FS_SIDE_PAD_MAX, def.fsTopSidePadVp),
    fsBottomPadVp: clampInt(readNum('fsBottomPadVp', def.fsBottomPadVp), FS_BOTTOM_PAD_MIN, FS_BOTTOM_PAD_MAX, def.fsBottomPadVp),
    fsBottomSidePadVp: clampAutoOrInt(readNum('fsBottomSidePadVp', def.fsBottomSidePadVp), FS_SIDE_PAD_MIN, FS_SIDE_PAD_MAX, def.fsBottomSidePadVp),
    fsBottomRowOrder: normalizeBottomOrder(readStr('fsBottomRowOrder')),
    lockBtnSide: normalizeLockSide(readStr('lockBtnSide')),
    lockBtnPosY: clampInt(readNum('lockBtnPosY', def.lockBtnPosY), LOCK_POS_Y_MIN, LOCK_POS_Y_MAX, def.lockBtnPosY),
    lockBtnEdgePadVp: clampInt(readNum('lockBtnEdgePadVp', def.lockBtnEdgePadVp), LOCK_EDGE_PAD_MIN, LOCK_EDGE_PAD_MAX, def.lockBtnEdgePadVp),
    fsStatusPos: normalizeFsStatusPos(readStr('fsStatusPos')),
    fsClockFloatPos: normalizeFloatCorner(readStr('fsClockFloatPos')),
    fsClockFloatEdgeVp: clampAutoOrInt(readNum('fsClockFloatEdgeVp', def.fsClockFloatEdgeVp), FLOAT_CLOCK_EDGE_MIN, FLOAT_CLOCK_EDGE_MAX, def.fsClockFloatEdgeVp),
    onlinePillPos: normalizeOnlinePos(readStr('onlinePillPos')),
    sponsorPillSide: normalizeHorizontalSide(readStr('sponsorPillSide')),
    sponsorPillPosY: clampInt(readNum('sponsorPillPosY', def.sponsorPillPosY), SPONSOR_POS_Y_MIN, SPONSOR_POS_Y_MAX, def.sponsorPillPosY),
    danmakuCtrlPos: normalizeSlot(readStr('danmakuCtrlPos')),
    qualityBtnPos: normalizeSlot(readStr('qualityBtnPos')),
    speedBtnPos: normalizeSlot(readStr('speedBtnPos')),
    subtitleBtnPos: normalizeSlot(readStr('subtitleBtnPos')),
    aspectBtnPos: normalizeSlot(readStr('aspectBtnPos')),
    castBtnPos: normalizeSlot(readStr('castBtnPos')),
    screenshotBtnPos: normalizeSlot(readStr('screenshotBtnPos')),
    danmakuCountPos: normalizeDanmakuCountPos(readStr('danmakuCountPos'))
  };
}

export interface PlayerLayoutPresetSpec {
  id: PlayerLayoutPresetId;
  title: string;
  desc: string;
  controlBarStyle: string; // 'clean' | 'classic'
  layout: PlayerControlLayoutConfig;
}

export function buildPlayerLayoutPreset(id: PlayerLayoutPresetId): PlayerLayoutPresetSpec {
  if (id === 'minimal') {
    const l: PlayerControlLayoutConfig = defaultPlayerControlLayout();
    l.controlScalePct = 80;
    l.controlChromeStyle = 'minimal';
    l.fsTopBarPadVp = 8;
    l.portraitFsTopOffsetVp = -4;
    l.fsTopSidePadVp = 14;
    l.fsBottomPadVp = 6;
    l.fsBottomSidePadVp = 14;
    l.lockBtnEdgePadVp = 12;
    l.fsStatusPos = 'top_inline';
    l.onlinePillPos = 'hidden';
    l.fsClockFloatEdgeVp = 6;
    l.subtitleBtnPos = 'hidden';
    l.aspectBtnPos = 'hidden';
    l.castBtnPos = 'hidden';
    l.screenshotBtnPos = 'hidden';
    l.danmakuCountPos = 'hidden';
    return {
      id: 'minimal',
      title: '极简播放',
      desc: '无底框轻量按键 80% 缩放，顶底贴边并收纳在看人数/字幕等次要项，最大化观影画面',
      controlBarStyle: 'clean',
      layout: l
    };
  }
  if (id === 'compact_top') {
    const l: PlayerControlLayoutConfig = defaultPlayerControlLayout();
    l.fsTopBarPadVp = 10;
    l.fsTopSidePadVp = 16;
    l.fsBottomPadVp = 8;
    l.fsBottomSidePadVp = 16;
    l.lockBtnEdgePadVp = 14;
    l.fsStatusPos = 'top_inline';
    l.onlinePillPos = 'top_inline';
    l.fsClockFloatEdgeVp = 8;
    return {
      id: 'compact_top',
      title: '贴顶紧凑',
      desc: '横屏顶栏整体上移贴近顶边，状态与在看人数单行收拢，释放最大中心画面',
      controlBarStyle: 'clean',
      layout: l
    };
  }
  if (id === 'one_hand') {
    const l: PlayerControlLayoutConfig = defaultPlayerControlLayout();
    l.fsTopBarPadVp = 14;
    l.fsTopSidePadVp = 18;
    l.fsBottomPadVp = 16;
    l.fsBottomSidePadVp = 18;
    l.fsBottomRowOrder = 'actions_top';
    l.lockBtnSide = 'both';
    l.lockBtnPosY = 54;
    l.lockBtnEdgePadVp = 16;
    l.fsStatusPos = 'top_inline';
    l.onlinePillPos = 'top_inline';
    l.sponsorPillSide = 'right';
    l.sponsorPillPosY = 66;
    l.danmakuCtrlPos = 'bottom';
    l.qualityBtnPos = 'bottom';
    l.speedBtnPos = 'bottom';
    l.subtitleBtnPos = 'bottom';
    l.screenshotBtnPos = 'bottom';
    return {
      id: 'one_hand',
      title: '单手低位',
      desc: '核心控件聚拢底栏、锁屏与跳过下移至拇指区，进度条贴近底边单手直触',
      controlBarStyle: 'clean',
      layout: l
    };
  }
  if (id === 'classic_top') {
    const l: PlayerControlLayoutConfig = defaultPlayerControlLayout();
    l.fsTopBarPadVp = 10;
    l.fsTopSidePadVp = 16;
    l.fsBottomPadVp = 10;
    l.fsBottomSidePadVp = 16;
    l.fsStatusPos = 'top_inline';
    l.onlinePillPos = 'top_inline';
    return {
      id: 'classic_top',
      title: '经典贴顶',
      desc: '保留经典全功能顶栏并整体上移至 10vp，底栏单行简洁贴底',
      controlBarStyle: 'classic',
      layout: l
    };
  }
  return {
    id: 'default',
    title: '默认均衡',
    desc: '横屏顶栏自动避让系统状态栏防误触，简洁顶栏与底栏双行均衡排布',
    controlBarStyle: 'clean',
    layout: defaultPlayerControlLayout()
  };
}

export function playerLayoutsEqual(a: PlayerControlLayoutConfig, b: PlayerControlLayoutConfig): boolean {
  return a.controlScalePct === b.controlScalePct &&
    a.fsControlScalePct === b.fsControlScalePct &&
    a.controlChromeStyle === b.controlChromeStyle &&
    a.fsTopBarPadVp === b.fsTopBarPadVp &&
    a.portraitFsTopOffsetVp === b.portraitFsTopOffsetVp &&
    a.fsTopSidePadVp === b.fsTopSidePadVp &&
    a.fsBottomPadVp === b.fsBottomPadVp &&
    a.fsBottomSidePadVp === b.fsBottomSidePadVp &&
    a.fsBottomRowOrder === b.fsBottomRowOrder &&
    a.lockBtnSide === b.lockBtnSide &&
    a.lockBtnPosY === b.lockBtnPosY &&
    a.lockBtnEdgePadVp === b.lockBtnEdgePadVp &&
    a.fsStatusPos === b.fsStatusPos &&
    a.fsClockFloatPos === b.fsClockFloatPos &&
    a.fsClockFloatEdgeVp === b.fsClockFloatEdgeVp &&
    a.onlinePillPos === b.onlinePillPos &&
    a.sponsorPillSide === b.sponsorPillSide &&
    a.sponsorPillPosY === b.sponsorPillPosY &&
    a.danmakuCtrlPos === b.danmakuCtrlPos &&
    a.qualityBtnPos === b.qualityBtnPos &&
    a.speedBtnPos === b.speedBtnPos &&
    a.subtitleBtnPos === b.subtitleBtnPos &&
    a.aspectBtnPos === b.aspectBtnPos &&
    a.castBtnPos === b.castBtnPos &&
    a.screenshotBtnPos === b.screenshotBtnPos &&
    a.danmakuCountPos === b.danmakuCountPos;
}

export function detectPlayerLayoutPreset(
  layout: PlayerControlLayoutConfig,
  controlBarStyle: string
): PlayerLayoutPresetId {
  const styleNorm: string = controlBarStyle === 'classic' ? 'classic' : 'clean';
  const ids: PlayerLayoutPresetId[] = ['default', 'minimal', 'compact_top', 'one_hand', 'classic_top'];
  for (let i = 0; i < ids.length; i++) {
    const spec: PlayerLayoutPresetSpec = buildPlayerLayoutPreset(ids[i]);
    if (spec.controlBarStyle === styleNorm && playerLayoutsEqual(layout, spec.layout)) {
      return ids[i];
    }
  }
  return 'custom';
}

export function isPlayerControlLayoutDefault(layout: PlayerControlLayoutConfig): boolean {
  return playerLayoutsEqual(layout, defaultPlayerControlLayout());
}

export function playerLayoutSummaryText(layout: PlayerControlLayoutConfig, controlBarStyle: string): string {
  const preset: PlayerLayoutPresetId = detectPlayerLayoutPreset(layout, controlBarStyle);
  if (preset === 'minimal') {
    return '极简播放 · ' + layout.controlScalePct + '%';
  }
  if (preset === 'compact_top') {
    return '贴顶紧凑 · 顶 ' + layout.fsTopBarPadVp + 'vp';
  }
  if (preset === 'one_hand') {
    return '单手低位 · 锁 ' + layout.lockBtnPosY + '%';
  }
  if (preset === 'classic_top') {
    return '经典贴顶 · 顶 ' + layout.fsTopBarPadVp + 'vp';
  }
  if (preset === 'default') {
    return controlBarStyle === 'classic' ? '经典默认' : '默认均衡';
  }
  const parts: string[] = [];
  if (layout.controlScalePct !== CTRL_SCALE_PCT_DEFAULT) {
    parts.push('按键 ' + layout.controlScalePct + '%');
  }
  if (layout.fsControlScalePct >= 0) {
    parts.push('全屏 ' + layout.fsControlScalePct + '%');
  }
  if (layout.controlChromeStyle === 'minimal') {
    parts.push('无底框');
  }
  if (layout.fsTopBarPadVp >= 0) {
    parts.push('顶 ' + layout.fsTopBarPadVp + 'vp');
  }
  if (layout.fsBottomPadVp !== FS_BOTTOM_PAD_DEFAULT) {
    parts.push('底 ' + layout.fsBottomPadVp + 'vp');
  }
  if (layout.lockBtnPosY !== LOCK_POS_Y_DEFAULT) {
    parts.push('锁 ' + layout.lockBtnPosY + '%');
  }
  if (parts.length === 0) {
    return '已自定义';
  }
  return '自定义 · ' + parts.slice(0, 2).join(' / ');
}

// ===================== 运行期空间与栏位解析纯函数 =====================

export interface LockButtonVisibility {
  showLeft: boolean;
  showRight: boolean;
}

export function resolveLockButtonVisibility(
  showFullscreenLockBtn: boolean,
  legacyRightLock: boolean,
  side: LockBtnSideMode,
  screenLocked: boolean = false
): LockButtonVisibility {
  if (!showFullscreenLockBtn && !screenLocked) {
    return { showLeft: false, showRight: false };
  }
  if (side === 'left') {
    return { showLeft: true, showRight: false };
  }
  if (side === 'right') {
    return { showLeft: false, showRight: true };
  }
  if (side === 'both') {
    return { showLeft: true, showRight: true };
  }
  return { showLeft: true, showRight: legacyRightLock };
}

export function resolveFsTopSidePad(isLandscapeFs: boolean, layout: PlayerControlLayoutConfig): number {
  if (!isLandscapeFs) {
    return 10;
  }
  return clampInt(layout.fsTopSidePadVp, FS_SIDE_PAD_MIN, FS_SIDE_PAD_MAX, FS_SIDE_PAD_DEFAULT);
}

export function resolveFsBottomPad(
  isPortraitFsOrWideSplit: boolean,
  isLandscapeFs: boolean,
  bottomInset: number,
  layout: PlayerControlLayoutConfig
): number {
  const customBot: number = clampInt(layout.fsBottomPadVp, FS_BOTTOM_PAD_MIN, FS_BOTTOM_PAD_MAX, FS_BOTTOM_PAD_DEFAULT);
  if (isPortraitFsOrWideSplit) {
    const delta: number = customBot - FS_BOTTOM_PAD_DEFAULT;
    return Math.max(4, bottomInset + 10 + delta);
  }
  if (isLandscapeFs) {
    return customBot;
  }
  return 8;
}

export function resolveFsBottomSidePad(
  isFullscreen: boolean,
  isLandscapeFs: boolean,
  multiWindow: boolean,
  cornerNeedVp: number,
  layout: PlayerControlLayoutConfig
): number {
  const basePad: number = isLandscapeFs ? FS_SIDE_PAD_DEFAULT : 10;
  if (!isFullscreen || multiWindow) {
    return basePad;
  }
  if (layout.fsBottomSidePadVp >= 0) {
    const customSide: number = clampInt(layout.fsBottomSidePadVp, FS_SIDE_PAD_MIN, FS_SIDE_PAD_MAX, FS_SIDE_PAD_DEFAULT);
    return isLandscapeFs ? customSide : Math.min(customSide, 32);
  }
  return Math.max(basePad, cornerNeedVp);
}

export function resolveLiveFsTopPad(
  isFullscreen: boolean,
  isLandscapeFs: boolean,
  topInset: number,
  layout: PlayerControlLayoutConfig,
  isWideSplit: boolean = false,
  hideStatusBar: boolean = false
): number {
  const safeTopInset: number = Number.isFinite(topInset) && topInset > 0 ? Math.ceil(topInset) : 0;
  if (!isFullscreen) {
    if (hideStatusBar) {
      return PLAYER_HIDDEN_BAR_TOP_CTRL_PAD_VP;
    }
    return isWideSplit ? Math.max(6, safeTopInset + 6) : 6;
  }
  if (isLandscapeFs) {
    return layout.fsTopBarPadVp >= 0
      ? clampInt(layout.fsTopBarPadVp, FS_TOP_PAD_MIN, FS_TOP_PAD_MAX, 14)
      : 14;
  }
  const offset: number = clampInt(
    layout.portraitFsTopOffsetVp,
    PORTRAIT_FS_TOP_OFFSET_MIN,
    PORTRAIT_FS_TOP_OFFSET_MAX,
    0
  );
  return Math.max(4, safeTopInset + 6 + offset);
}

export interface FsStatusResolvedPlacement {
  topInline: boolean;
  topInlineLeft: boolean;
  topSecondRight: boolean;
  topSecondLeft: boolean;
  bottomRight: boolean;
  bottomLeft: boolean;
}

export function resolveFsStatusPlacement(
  showStatusInControls: boolean,
  autoInlineInTopBar: boolean,
  layout: PlayerControlLayoutConfig
): FsStatusResolvedPlacement {
  if (!showStatusInControls) {
    return {
      topInline: false,
      topInlineLeft: false,
      topSecondRight: false,
      topSecondLeft: false,
      bottomRight: false,
      bottomLeft: false
    };
  }
  if (layout.fsStatusPos === 'top_inline') {
    return { topInline: true, topInlineLeft: false, topSecondRight: false, topSecondLeft: false, bottomRight: false, bottomLeft: false };
  }
  if (layout.fsStatusPos === 'top_inline_left') {
    return {
      topInline: false,
      topInlineLeft: autoInlineInTopBar,
      topSecondRight: false,
      topSecondLeft: !autoInlineInTopBar,
      bottomRight: false,
      bottomLeft: false
    };
  }
  if (layout.fsStatusPos === 'top_second_right') {
    return { topInline: false, topInlineLeft: false, topSecondRight: true, topSecondLeft: false, bottomRight: false, bottomLeft: false };
  }
  if (layout.fsStatusPos === 'top_second_left') {
    return { topInline: false, topInlineLeft: false, topSecondRight: false, topSecondLeft: true, bottomRight: false, bottomLeft: false };
  }
  if (layout.fsStatusPos === 'bottom_right') {
    return { topInline: false, topInlineLeft: false, topSecondRight: false, topSecondLeft: false, bottomRight: true, bottomLeft: false };
  }
  if (layout.fsStatusPos === 'bottom_left') {
    return { topInline: false, topInlineLeft: false, topSecondRight: false, topSecondLeft: false, bottomRight: false, bottomLeft: true };
  }
  return {
    topInline: autoInlineInTopBar,
    topInlineLeft: false,
    topSecondRight: !autoInlineInTopBar,
    topSecondLeft: false,
    bottomRight: false,
    bottomLeft: false
  };
}

/** 读取当前布局配置在简化「右上角 / 左上角 / 自定义」视角下的快捷方位。 */
export function resolveFsStatusQuickSide(layout: PlayerControlLayoutConfig): FsStatusQuickSide {
  const isRightControls: boolean = layout.fsStatusPos === 'auto' ||
    layout.fsStatusPos === 'top_inline' ||
    layout.fsStatusPos === 'top_second_right';
  const isLeftControls: boolean = layout.fsStatusPos === 'top_inline_left' ||
    layout.fsStatusPos === 'top_second_left';
  if (isRightControls && layout.fsClockFloatPos === 'top_right') {
    return 'top_right';
  }
  if (isLeftControls && layout.fsClockFloatPos === 'top_left') {
    return 'top_left';
  }
  return 'custom';
}

/** 快捷方位简短文案（供设置项摘要与状态弹窗复用）。 */
export function fsStatusQuickSideShortLabel(side: FsStatusQuickSide): string {
  if (side === 'top_left') {
    return '左上角';
  }
  if (side === 'custom') {
    return '自定义';
  }
  return '右上角';
}

/** 原子应用「右上角（默认） / 左上角」快捷方位，同时联动控条态与常驻浮标角落。 */
export function applyFsStatusQuickSide(
  layout: PlayerControlLayoutConfig,
  side: 'top_right' | 'top_left'
): PlayerControlLayoutConfig {
  const next: PlayerControlLayoutConfig = clonePlayerControlLayout(layout);
  if (side === 'top_left') {
    next.fsStatusPos = 'top_inline_left';
    next.fsClockFloatPos = 'top_left';
  } else {
    next.fsStatusPos = 'auto';
    next.fsClockFloatPos = 'top_right';
  }
  return next;
}

export interface OnlinePillResolvedPlacement {
  topInline: boolean;
  topSecondLeft: boolean;
  topSecondRight: boolean;
}

export function resolveOnlinePillPlacement(
  shouldShowOnline: boolean,
  isFullscreenOrWideSplit: boolean,
  pickedDanmakuOpen: boolean,
  autoInlineInTopBar: boolean,
  layout: PlayerControlLayoutConfig
): OnlinePillResolvedPlacement {
  if (!shouldShowOnline) {
    return { topInline: false, topSecondLeft: false, topSecondRight: false };
  }
  if (!isFullscreenOrWideSplit) {
    return {
      topInline: autoInlineInTopBar,
      topSecondLeft: !autoInlineInTopBar && !pickedDanmakuOpen,
      topSecondRight: false
    };
  }
  if (layout.onlinePillPos === 'hidden') {
    return { topInline: false, topSecondLeft: false, topSecondRight: false };
  }
  if (layout.onlinePillPos === 'top_inline') {
    return { topInline: true, topSecondLeft: false, topSecondRight: false };
  }
  if (layout.onlinePillPos === 'top_second_left') {
    return { topInline: false, topSecondLeft: !pickedDanmakuOpen, topSecondRight: false };
  }
  if (layout.onlinePillPos === 'top_second_right') {
    return { topInline: false, topSecondLeft: false, topSecondRight: !pickedDanmakuOpen };
  }
  return {
    topInline: autoInlineInTopBar,
    topSecondLeft: !autoInlineInTopBar && !pickedDanmakuOpen,
    topSecondRight: false
  };
}

export interface PlayerControlSlotContext {
  isFullscreen: boolean;
  isWideSplit: boolean;
  isLive: boolean;
  stageW: number;
  isCleanStyle: boolean;
  hasDanmaku: boolean;
  canSwitchEpisode: boolean;
  subtitleEnabled: boolean;
  subtitleInTopDefault: boolean;
  vrModeActive: boolean;
  isCasting: boolean;
  audioOnlyMode?: boolean;
  portraitTopCrowded?: boolean;
}

export interface ResolvedPlayerControlSlots {
  topDanmakuCount: boolean;
  topDanmakuCtrl: boolean;
  topQuality: boolean;
  topSpeed: boolean;
  topSubtitle: boolean;
  topAspect: boolean;
  topCast: boolean;
  topScreenshot: boolean;
  bottomMergedDanmaku: boolean;
  bottomSendDmOnly: boolean;
  bottomQuality: boolean;
  bottomSpeed: boolean;
  bottomSubtitle: boolean;
  bottomAspect: boolean;
  bottomCast: boolean;
  bottomScreenshot: boolean;
  useTwoRowBottomBar: boolean;
}

export function resolvePlayerControlSlots(
  layout: PlayerControlLayoutConfig,
  ctx: PlayerControlSlotContext
): ResolvedPlayerControlSlots {
  const fsOrSplit: boolean = ctx.isFullscreen || ctx.isWideSplit;
  const wideFsPills: boolean = ctx.isFullscreen && ctx.stageW >= 520;
  const cleanTitleBar: boolean = ctx.isCleanStyle && fsOrSplit;

  // 竖屏半屏保持紧凑主骨架，同时响应 AI 字幕按钮的顶/底/收纳栏位与窄屏自动防溢出下沉（#360）
  if (!fsOrSplit) {
    const allowHalfSub: boolean = !ctx.isLive && ctx.subtitleEnabled && ctx.subtitleInTopDefault;
    let halfTopSub: boolean = false;
    let halfBottomSub: boolean = false;
    if (allowHalfSub) {
      if (layout.subtitleBtnPos === 'hidden') {
        halfTopSub = false;
        halfBottomSub = false;
      } else if (layout.subtitleBtnPos === 'bottom') {
        halfBottomSub = true;
      } else if (layout.subtitleBtnPos === 'top') {
        halfTopSub = true;
      } else if (ctx.portraitTopCrowded === true) {
        halfBottomSub = true;
      } else {
        halfTopSub = true;
      }
    }
    const allowHalfShot: boolean = ctx.audioOnlyMode !== true;
    let halfTopShot: boolean = false;
    let halfBottomShot: boolean = false;
    if (allowHalfShot) {
      if (layout.screenshotBtnPos === 'hidden') {
        halfTopShot = false;
        halfBottomShot = false;
      } else if (layout.screenshotBtnPos === 'bottom') {
        halfBottomShot = !ctx.isLive;
      } else if (layout.screenshotBtnPos === 'top') {
        halfTopShot = true;
      } else {
        halfTopShot = true;
      }
    }
    return {
      topDanmakuCount: false,
      topDanmakuCtrl: true,
      topQuality: true,
      topSpeed: true,
      topSubtitle: halfTopSub,
      topAspect: false,
      topCast: !ctx.isCleanStyle || ctx.isCasting,
      topScreenshot: halfTopShot,
      bottomMergedDanmaku: false,
      bottomSendDmOnly: false,
      bottomQuality: false,
      bottomSpeed: false,
      bottomSubtitle: halfBottomSub,
      bottomAspect: false,
      bottomCast: false,
      bottomScreenshot: halfBottomShot,
      useTwoRowBottomBar: ctx.canSwitchEpisode || halfBottomSub || halfBottomShot
    };
  }

  // 1. 弹幕数入口
  let topDanmakuCount: boolean = false;
  if (!ctx.isLive && ctx.hasDanmaku) {
    if (layout.danmakuCountPos === 'top') {
      topDanmakuCount = ctx.stageW >= 460;
    } else if (layout.danmakuCountPos === 'hidden') {
      topDanmakuCount = false;
    } else {
      topDanmakuCount = !ctx.isCleanStyle && wideFsPills;
    }
  }

  // 2. 弹幕开关与设置
  let topDanmakuCtrl: boolean = false;
  let bottomMergedDanmaku: boolean = false;
  let bottomSendDmOnly: boolean = false;
  if (layout.danmakuCtrlPos === 'top') {
    topDanmakuCtrl = true;
    bottomSendDmOnly = ctx.isFullscreen;
  } else if (layout.danmakuCtrlPos === 'bottom') {
    bottomMergedDanmaku = true;
  } else if (layout.danmakuCtrlPos === 'hidden') {
    topDanmakuCtrl = false;
    bottomSendDmOnly = ctx.isFullscreen;
  } else {
    topDanmakuCtrl = !cleanTitleBar;
    bottomMergedDanmaku = cleanTitleBar;
    bottomSendDmOnly = !cleanTitleBar && ctx.isFullscreen;
  }

  // 3. 清晰度
  let topQuality: boolean = false;
  let bottomQuality: boolean = false;
  if (layout.qualityBtnPos === 'top') {
    topQuality = true;
  } else if (layout.qualityBtnPos === 'bottom') {
    bottomQuality = !ctx.isLive;
  } else if (layout.qualityBtnPos === 'hidden') {
    topQuality = false;
    bottomQuality = false;
  } else {
    topQuality = !cleanTitleBar;
    bottomQuality = cleanTitleBar && !ctx.isLive && (ctx.stageW >= 460 || !ctx.canSwitchEpisode);
  }

  // 4. 播放倍速
  let topSpeed: boolean = false;
  let bottomSpeed: boolean = false;
  if (layout.speedBtnPos === 'top') {
    topSpeed = !ctx.isLive;
  } else if (layout.speedBtnPos === 'bottom') {
    bottomSpeed = !ctx.isLive;
  } else if (layout.speedBtnPos === 'hidden') {
    topSpeed = false;
    bottomSpeed = false;
  } else {
    topSpeed = !cleanTitleBar;
    bottomSpeed = cleanTitleBar && !ctx.isLive;
  }

  // 5. AI 字幕
  let topSubtitle: boolean = false;
  let bottomSubtitle: boolean = false;
  if (ctx.subtitleEnabled) {
    if (layout.subtitleBtnPos === 'top') {
      topSubtitle = true;
    } else if (layout.subtitleBtnPos === 'bottom') {
      bottomSubtitle = !ctx.isLive;
    } else if (layout.subtitleBtnPos === 'hidden') {
      topSubtitle = false;
      bottomSubtitle = false;
    } else {
      topSubtitle = ctx.subtitleInTopDefault;
      bottomSubtitle = cleanTitleBar && !ctx.isLive;
    }
  }

  // 6. 画面比例
  let topAspect: boolean = false;
  let bottomAspect: boolean = false;
  if (!ctx.vrModeActive) {
    if (layout.aspectBtnPos === 'top') {
      topAspect = ctx.stageW >= 440;
    } else if (layout.aspectBtnPos === 'bottom') {
      bottomAspect = !ctx.isLive;
    } else if (layout.aspectBtnPos === 'hidden') {
      topAspect = false;
      bottomAspect = false;
    } else {
      topAspect = !cleanTitleBar && wideFsPills;
    }
  }

  // 7. 投屏按钮（正在投屏时始终显示提醒）
  let topCast: boolean = false;
  let bottomCast: boolean = false;
  if (layout.castBtnPos === 'top') {
    topCast = true;
  } else if (layout.castBtnPos === 'bottom') {
    bottomCast = !ctx.isLive;
    if (ctx.isLive && ctx.isCasting) {
      topCast = true;
    }
  } else if (layout.castBtnPos === 'hidden') {
    topCast = ctx.isCasting;
  } else {
    topCast = !ctx.isCleanStyle || ctx.isCasting;
  }

  // 8. 无弹幕视频帧截图按钮（纯音频态自动隐藏；默认置顶栏「更多」左侧不挤压底栏，支持自定义移至底栏或收纳）
  let topScreenshot: boolean = false;
  let bottomScreenshot: boolean = false;
  if (ctx.audioOnlyMode !== true) {
    if (layout.screenshotBtnPos === 'top') {
      topScreenshot = true;
    } else if (layout.screenshotBtnPos === 'bottom') {
      bottomScreenshot = !ctx.isLive;
      if (ctx.isLive) {
        topScreenshot = true;
      }
    } else if (layout.screenshotBtnPos === 'hidden') {
      topScreenshot = false;
      bottomScreenshot = false;
    } else {
      topScreenshot = cleanTitleBar || ctx.stageW >= 440;
    }
  }

  const hasBottomExtra: boolean = bottomMergedDanmaku || bottomQuality || bottomSpeed ||
    bottomSubtitle || bottomAspect || bottomCast || bottomScreenshot;
  const useTwoRowBottomBar: boolean = ctx.canSwitchEpisode ||
    (ctx.isCleanStyle && fsOrSplit && !ctx.isLive) ||
    hasBottomExtra;

  return {
    topDanmakuCount: topDanmakuCount,
    topDanmakuCtrl: topDanmakuCtrl,
    topQuality: topQuality,
    topSpeed: topSpeed,
    topSubtitle: topSubtitle,
    topAspect: topAspect,
    topCast: topCast,
    topScreenshot: topScreenshot,
    bottomMergedDanmaku: bottomMergedDanmaku,
    bottomSendDmOnly: bottomSendDmOnly,
    bottomQuality: bottomQuality,
    bottomSpeed: bottomSpeed,
    bottomSubtitle: bottomSubtitle,
    bottomAspect: bottomAspect,
    bottomCast: bottomCast,
    bottomScreenshot: bottomScreenshot,
    useTwoRowBottomBar: useTwoRowBottomBar
  };
}

export function resolveFsClockFloatEdgePad(
  isLandscapeFs: boolean,
  layout: PlayerControlLayoutConfig
): number {
  if (layout.fsClockFloatEdgeVp >= 0) {
    return clampInt(layout.fsClockFloatEdgeVp, FLOAT_CLOCK_EDGE_MIN, FLOAT_CLOCK_EDGE_MAX, 10);
  }
  return isLandscapeFs ? 10 : 6;
}

// ===================== 按键缩放与极简无底框统一尺寸解析 =====================

export function scaleControlDim(base: number, scale: number, minVal: number, maxVal: number): number {
  if (!Number.isFinite(scale) || Math.abs(scale - 1) < 0.001) {
    return base;
  }
  const v: number = Math.round(base * scale * 2) / 2;
  if (v < minVal) {
    return minVal;
  }
  if (v > maxVal) {
    return maxVal;
  }
  return v;
}

export function controlScaleQuickLabel(pct: number): string {
  if (pct <= 75) {
    return '小号 ' + pct + '%';
  }
  if (pct <= 85) {
    return '紧凑 ' + pct + '%';
  }
  if (pct === 100) {
    return '标准 100%';
  }
  return '大号 ' + pct + '%';
}

export interface PlayerControlMetricsInput {
  isFullscreen: boolean;
  isWideFullscreenBar: boolean;
  stageW: number;
  controlScalePct: number;
  controlChromeStyle: ControlChromeStyle;
}

export interface PlayerControlMetrics {
  scale: number;
  minimalChrome: boolean;
  topRowSpace: number;
  topBackSize: number;
  topBackIcon: number;
  topHomeSize: number;
  topHomeIcon: number;
  topActionSize: number;
  topActionIcon: number;
  topMoreIcon: number;
  topTitleFont: number;
  topPillFont: number;
  topPillPadH: number;
  topPillPadV: number;
  topGearSize: number;
  topGearIcon: number;
  topDanmakuCountFont: number;
  topDanmakuCountPadH: number;
  topDanmakuCountPadV: number;
  onlineDotSize: number;
  onlineFont: number;
  onlinePadH: number;
  onlinePadV: number;
  onlineMaxWidth: number;
  centerPlayOrbSize: number;
  centerPlayOrbIcon: number;
  centerPlayMinimalIcon: number;
  lockOrbSize: number;
  lockOrbIcon: number;
  botTimeFont: number;
  botPlaySize: number;
  botPlayIcon: number;
  botEpBtnSize: number;
  botEpIcon: number;
  botFsSize: number;
  botFsIcon: number;
  botPillFont: number;
  botPillIcon: number;
  botPillPadH: number;
  botPillPadV: number;
  sliderTrackThickness: number;
  sliderBlockSize: number;
  chapterFont: number;
  chapterIcon: number;
  chapterPadH: number;
  chapterPadV: number;
  chapterNavSize: number;
  dmDividerH: number;
  vrPillFont: number;
  vrPillPadH: number;
  vrPillPadV: number;
  vrDotSize: number;
  zoomResetIcon: number;
  zoomResetFont: number;
  zoomResetPadH: number;
  zoomResetPadV: number;
  zoomResetTabsW: number;
  zoomResetTabsH: number;
  sponsorFont: number;
  sponsorIcon: number;
  sponsorPadH: number;
  sponsorPadV: number;
  fsClockFloatTranslateH: number;
}

/**
 * 统一解析播放页全部控制按键、图标、文字、滑轨与胶囊的逻辑尺寸：
 * - `controlScalePct === 100` 且 `controlChromeStyle === 'pill'` 时，所有维度与历史默认值逐像素完全一致；
 * - 缩小（65%..95%）或启用 `minimal` 无底框极简外观时，同步收紧按钮占位、内边距与行高，解决阔折叠/小屏占屏及进度条偏高问题；
 * - 放大（105%..125%）时按比例放大并施加安全上限，适配大屏平板或偏好大触控目标的用户。
 */
export function resolvePlayerControlMetrics(input: PlayerControlMetricsInput): PlayerControlMetrics {
  const scale: number = normalizeControlScalePct(input.controlScalePct) / 100;
  const minimal: boolean = normalizeControlChromeStyle(input.controlChromeStyle) === 'minimal';
  const fs: boolean = input.isFullscreen;
  const wide: boolean = input.isWideFullscreenBar;
  const narrowHalf: boolean = !fs && input.stageW < 360;
  const compactHalf: boolean = !fs && input.stageW < 420;

  const btnFactor: number = scale * (minimal ? 0.86 : 1.0);
  const padHFactor: number = scale * (minimal ? 0.72 : 1.0);
  const padVFactor: number = scale * (minimal ? 0.62 : 1.0);
  const spaceFactor: number = scale * (minimal ? 0.85 : 1.0);

  const baseTopSpace: number = wide ? 10 : (fs ? 6 : (narrowHalf ? 3 : (compactHalf ? 4 : 6)));
  const baseTopBack: number = wide ? 42 : (fs ? 36 : 32);
  const baseTopBackIcon: number = wide ? 23 : (fs ? 21 : 19);
  const baseTopHome: number = wide ? 40 : (fs ? 35 : 32);
  const baseTopHomeIcon: number = wide ? 19 : (fs ? 17 : 16);
  const baseTopAction: number = narrowHalf ? 28 : (wide ? 40 : (fs ? 35 : 30));
  const baseTopActionIcon: number = wide ? 20 : (fs ? 17 : (narrowHalf ? 14 : 15));
  const baseTopMoreIcon: number = wide ? 21 : (fs ? 18 : (narrowHalf ? 15 : 16));
  const baseTopTitleFont: number = wide ? 16 : (fs ? 14.5 : 13);
  const baseTopPillFont: number = wide ? 14 : (fs ? 13 : 11);
  const baseTopPillPadH: number = narrowHalf ? 5.5 : (wide ? 11 : (fs ? 9 : 7));
  const baseTopPillPadV: number = wide ? 7 : (fs ? 5.5 : 4);
  const baseTopGearSize: number = wide ? 34 : (fs ? 28 : 24);
  const baseTopGearIcon: number = wide ? 16 : (fs ? 14 : 12.5);
  const baseOnlineDot: number = wide ? 6 : 5;
  const baseOnlineFont: number = wide ? 13 : (fs ? 12 : 10.5);
  const baseOnlinePadH: number = wide ? 10 : 7;
  const baseOnlinePadV: number = wide ? 5 : 3;
  const baseOnlineMaxW: number = wide ? 152 : 112;
  const baseBotTimeFont: number = wide ? 14 : (fs ? 13 : 11);
  const baseBotPlaySize: number = wide ? 44 : (fs ? 40 : 32);
  const baseBotPlayIcon: number = wide ? 25 : (fs ? 23 : 19);
  const baseBotEpSize: number = wide ? 40 : (fs ? 36 : 30);
  const baseBotEpIcon: number = wide ? 20 : (fs ? 18 : 16);
  const baseBotFsSize: number = wide ? 44 : (fs ? 42 : 40);
  const baseBotFsIcon: number = wide ? 23 : (fs ? 21 : 18);
  const baseBotPillFont: number = wide ? 14 : (fs ? 13 : 11);
  const baseBotPillIcon: number = wide ? 16 : (fs ? 14.5 : 12);
  const baseBotPillPadH: number = wide ? 13 : (fs ? 10 : 8);
  const baseBotPillPadV: number = wide ? 7.5 : (fs ? 6.5 : 5);

  return {
    scale: scale,
    minimalChrome: minimal,
    topRowSpace: scaleControlDim(baseTopSpace, spaceFactor, 2, 14),
    topBackSize: scaleControlDim(baseTopBack, btnFactor, 24, 52),
    topBackIcon: scaleControlDim(baseTopBackIcon, scale, 14, 28),
    topHomeSize: scaleControlDim(baseTopHome, btnFactor, 24, 50),
    topHomeIcon: scaleControlDim(baseTopHomeIcon, scale, 12, 24),
    topActionSize: scaleControlDim(baseTopAction, btnFactor, 22, 50),
    topActionIcon: scaleControlDim(baseTopActionIcon, scale, 12, 25),
    topMoreIcon: scaleControlDim(baseTopMoreIcon, scale, 13, 26),
    topTitleFont: scaleControlDim(baseTopTitleFont, scale, 11, 20),
    topPillFont: scaleControlDim(baseTopPillFont, scale, 9.5, 17.5),
    topPillPadH: scaleControlDim(baseTopPillPadH, padHFactor, 3.5, 15),
    topPillPadV: scaleControlDim(baseTopPillPadV, padVFactor, 2.5, 10),
    topGearSize: scaleControlDim(baseTopGearSize, btnFactor, 19, 44),
    topGearIcon: scaleControlDim(baseTopGearIcon, scale, 10.5, 20),
    topDanmakuCountFont: scaleControlDim(13, scale, 10, 16.5),
    topDanmakuCountPadH: scaleControlDim(10, padHFactor, 4, 14),
    topDanmakuCountPadV: scaleControlDim(5, padVFactor, 2.5, 8),
    onlineDotSize: scaleControlDim(baseOnlineDot, scale, 4, 7.5),
    onlineFont: scaleControlDim(baseOnlineFont, scale, 9, 16.5),
    onlinePadH: scaleControlDim(baseOnlinePadH, padHFactor, 3.5, 14),
    onlinePadV: scaleControlDim(baseOnlinePadV, padVFactor, 2, 8),
    onlineMaxWidth: scaleControlDim(baseOnlineMaxW, scale, 88, 190),
    centerPlayOrbSize: scaleControlDim(62, scale, 40, 78),
    centerPlayOrbIcon: scaleControlDim(30, scale, 20, 38),
    centerPlayMinimalIcon: scaleControlDim(42, scale, 28, 54),
    lockOrbSize: scaleControlDim(46, btnFactor, 30, 58),
    lockOrbIcon: scaleControlDim(22, scale, 15, 28),
    botTimeFont: scaleControlDim(baseBotTimeFont, scale, 9.5, 17.5),
    botPlaySize: scaleControlDim(baseBotPlaySize, btnFactor, 24, 54),
    botPlayIcon: scaleControlDim(baseBotPlayIcon, scale, 15, 31),
    botEpBtnSize: scaleControlDim(baseBotEpSize, btnFactor, 22, 50),
    botEpIcon: scaleControlDim(baseBotEpIcon, scale, 13, 25),
    botFsSize: scaleControlDim(baseBotFsSize, btnFactor, 26, 54),
    botFsIcon: scaleControlDim(baseBotFsIcon, scale, 14, 29),
    botPillFont: scaleControlDim(baseBotPillFont, scale, 9.5, 17.5),
    botPillIcon: scaleControlDim(baseBotPillIcon, scale, 10.5, 20),
    botPillPadH: scaleControlDim(baseBotPillPadH, padHFactor, 4, 17),
    botPillPadV: scaleControlDim(baseBotPillPadV, padVFactor, 2.5, 11),
    sliderTrackThickness: scaleControlDim(fs ? 4 : 3, scale, 2.5, 5.5),
    sliderBlockSize: scaleControlDim(fs ? 16 : 12, scale, 10, 20),
    chapterFont: scaleControlDim(11, scale, 9, 14),
    chapterIcon: scaleControlDim(11.5, scale, 9.5, 15),
    chapterPadH: scaleControlDim(9, padHFactor, 4, 12),
    chapterPadV: scaleControlDim(4, padVFactor, 2, 6),
    chapterNavSize: scaleControlDim(24, btnFactor, 18, 30),
    dmDividerH: scaleControlDim(wide ? 15 : 12, scale, 9, 20),
    vrPillFont: scaleControlDim(fs ? 13.5 : 11, scale, 9.5, 17),
    vrPillPadH: scaleControlDim(fs ? 12 : 9, padHFactor, 5, 16),
    vrPillPadV: scaleControlDim(fs ? 6 : 4, padVFactor, 2.5, 9),
    vrDotSize: scaleControlDim(fs ? 7 : 6, scale, 5, 9.5),
    zoomResetIcon: scaleControlDim(12, scale, 9.5, 16),
    zoomResetFont: scaleControlDim(11.5, scale, 9, 15.5),
    zoomResetPadH: scaleControlDim(11, padHFactor, 5, 15),
    zoomResetPadV: scaleControlDim(6, padVFactor, 3, 9),
    zoomResetTabsW: scaleControlDim(136, scale, 104, 174),
    zoomResetTabsH: scaleControlDim(40, scale, 30, 52),
    sponsorFont: scaleControlDim(12, scale, 9.5, 15.5),
    sponsorIcon: scaleControlDim(13, scale, 10, 17),
    sponsorPadH: scaleControlDim(14, padHFactor, 7, 18),
    sponsorPadV: scaleControlDim(8, padVFactor, 4, 11),
    fsClockFloatTranslateH: scaleControlDim(26, scale, 20, 34)
  };
}

export interface LiveControlMetrics {
  scale: number;
  minimalChrome: boolean;
  btnSize: number;
  refreshSize: number;
  backIcon: number;
  playIcon: number;
  moreIcon: number;
  fsIcon: number;
  lockIcon: number;
  refreshIcon: number;
  lockOrbSize: number;
  lockOrbIcon: number;
  titleFont: number;
  pillFont: number;
  liveBadgeFont: number;
  pillPadH: number;
  pillPadV: number;
  dmGearSize: number;
  dmGearIcon: number;
  dmInputHeight: number;
  dmDividerH: number;
  anchorAvatarSize: number;
  liveDotSize: number;
  chevronIcon: number;
  zoomResetIcon: number;
  zoomResetFont: number;
  zoomResetPadH: number;
  zoomResetPadV: number;
  topRowSpace: number;
  botRowSpace: number;
}

/** 直播间播放页（兄弟页面）同步消费播放页按键大小（支持全屏独立大小）与极简无底框配置。 */
export function resolveLiveControlMetrics(
  layout: PlayerControlLayoutConfig,
  isFullscreen: boolean = false
): LiveControlMetrics {
  const scale: number = resolveEffectiveControlScalePct(layout, isFullscreen) / 100;
  const minimal: boolean = normalizeControlChromeStyle(layout.controlChromeStyle) === 'minimal';
  const btnFactor: number = scale * (minimal ? 0.88 : 1.0);
  const padHFactor: number = scale * (minimal ? 0.72 : 1.0);
  const padVFactor: number = scale * (minimal ? 0.65 : 1.0);
  return {
    scale: scale,
    minimalChrome: minimal,
    btnSize: scaleControlDim(34, btnFactor, 24, 44),
    refreshSize: scaleControlDim(32, btnFactor, 22, 42),
    backIcon: scaleControlDim(20, scale, 14, 25),
    playIcon: scaleControlDim(18, scale, 13, 23),
    moreIcon: scaleControlDim(17, scale, 12.5, 22),
    fsIcon: scaleControlDim(17, scale, 12.5, 22),
    lockIcon: scaleControlDim(16, scale, 12, 21),
    refreshIcon: scaleControlDim(16, scale, 12, 21),
    lockOrbSize: scaleControlDim(40, btnFactor, 28, 52),
    lockOrbIcon: scaleControlDim(18, scale, 13, 24),
    titleFont: scaleControlDim(14, scale, 11, 18),
    pillFont: scaleControlDim(12, scale, 9.5, 15.5),
    liveBadgeFont: scaleControlDim(11.5, scale, 9.5, 15),
    pillPadH: scaleControlDim(9, padHFactor, 4, 13),
    pillPadV: scaleControlDim(5, padVFactor, 2.5, 8),
    dmGearSize: scaleControlDim(26, btnFactor, 20, 34),
    dmGearIcon: scaleControlDim(13, scale, 10, 17),
    dmInputHeight: scaleControlDim(32, scale, 24, 40),
    dmDividerH: scaleControlDim(12, scale, 9, 16),
    anchorAvatarSize: scaleControlDim(18, scale, 14, 24),
    liveDotSize: scaleControlDim(6, scale, 4.5, 8),
    chevronIcon: scaleControlDim(11, scale, 8.5, 14),
    zoomResetIcon: scaleControlDim(12, scale, 9.5, 15.5),
    zoomResetFont: scaleControlDim(11.5, scale, 9, 15),
    zoomResetPadH: scaleControlDim(11, padHFactor, 5, 15),
    zoomResetPadV: scaleControlDim(6, padVFactor, 3, 9),
    topRowSpace: scaleControlDim(8, scale * (minimal ? 0.85 : 1), 4, 12),
    botRowSpace: scaleControlDim(10, scale * (minimal ? 0.85 : 1), 5, 14)
  };
}

const STORY_RAIL_ACTIONS: number = 6;
const STORY_RAIL_MARGIN: number = 10;

export interface StoryControlMetricsInput {
  ultraShortViewport: boolean;
  compactViewport: boolean;
  stageW: number;
  /** 顶栏下方至底栏下沿的可用高度，已扣除安全区和底部间距。 */
  railAreaHeight?: number;
  railSlots?: number;
  railLabels?: number;
  controlScalePct: number;
  controlChromeStyle: ControlChromeStyle;
}

export interface StoryControlMetrics {
  scale: number;
  minimalChrome: boolean;
  topRowSpace: number;
  topBackSize: number;
  topBackIcon: number;
  topPillHeight: number;
  topPillFont: number;
  topDmFont: number;
  topDmPadLeft: number;
  topDmPadRight: number;
  topDmGearWidth: number;
  topDmGearIcon: number;
  topDmDividerH: number;
  topQualityPadLeft: number;
  topQualityPadRight: number;
  topChevronIcon: number;
  topSubPadH: number;
  topActionSize: number;
  topActionIcon: number;
  topMoreIcon: number;
  topVrPadH: number;
  topVrPadV: number;
  topVrFont: number;
  topVrDotSize: number;
  orbSize: number;
  orbLikeIcon: number;
  orbMsgIcon: number;
  orbDetailIcon: number;
  orbLabelFont: number;
  railItemSpace: number;
  showRailLabels: boolean;
  centerPlaySize: number;
  centerPlayOrbIcon: number;
  centerPlayMinimalIcon: number;
  sendDmHeight: number;
  sendDmIcon: number;
  sendDmFont: number;
  sendDmPadLeft: number;
  sendDmPadRight: number;
  sendDmTabsW: number;
  sendDmTabsH: number;
  botRowHeight: number;
  botTimeFont: number;
  sliderTrackThickness: number;
  sliderBlockSize: number;
  lockOrbSize: number;
  lockOrbIcon: number;
}

/**
 * Story 竖屏全屏连刷控制按键与互动栏统一尺寸解析：
 * - `controlScalePct === 100` 且 `controlChromeStyle === 'pill'` 时，所有维度与历史 Story 视觉逐像素一致；
 * - 同步响应播放页按键缩放（及全屏独立缩放）与无底框极简外观，彻底打通竖屏全屏播放按键尺寸自定义。
 */
export function resolveStoryControlMetrics(input: StoryControlMetricsInput): StoryControlMetrics {
  const scale: number = normalizeControlScalePct(input.controlScalePct) / 100;
  const minimal: boolean = normalizeControlChromeStyle(input.controlChromeStyle) === 'minimal';
  const ultra: boolean = input.ultraShortViewport;
  const compact: boolean = input.compactViewport;
  const narrowW: boolean = Number.isFinite(input.stageW) && input.stageW > 0 && input.stageW < 360;

  const btnFactor: number = scale * (minimal ? 0.88 : 1.0);
  const padHFactor: number = scale * (minimal ? 0.75 : 1.0);
  const padVFactor: number = scale * (minimal ? 0.72 : 1.0);
  const spaceFactor: number = scale * (minimal ? 0.85 : 1.0);

  // Story 顶栏在窄屏直板（360~390vp）大档放大时按可用宽度自适应封顶，防止最右侧「更多」按钮被裁切出屏
  const usableTopW: number = (Number.isFinite(input.stageW) && input.stageW > 120) ? (input.stageW - 28) : 390;
  const maxTopScale: number = Math.max(0.85, Math.min(scale, usableTopW / 318));
  const topScale: number = scale > 1.0 ? Math.min(scale, maxTopScale) : scale;
  const topBtnFactor: number = topScale * (minimal ? 0.88 : 1.0);
  const topPadHFactor: number = topScale * (minimal ? 0.75 : 1.0);
  const topSpaceFactor: number = (scale > 1.0 && usableTopW < 380)
    ? Math.min(0.75, topScale)
    : topScale * (minimal ? 0.85 : 1.0);

  const baseOrbSize: number = ultra ? 32 : (compact ? 36 : 40);
  const baseOrbLikeIcon: number = ultra ? 16 : (compact ? 18 : 20);
  const baseOrbMsgIcon: number = ultra ? 15.5 : (compact ? 17 : 18.5);
  const baseOrbDetailIcon: number = ultra ? 16 : (compact ? 17.5 : 19.5);
  const baseOrbLabelFont: number = compact ? 9.5 : 11;
  const baseRailSpace: number = ultra ? 5 : (compact ? 7 : 10);
  const baseTopSubPadH: number = narrowW ? 7 : 9;

  const sendDmHeight: number = scaleControlDim(28, btnFactor, 22, 36);
  const botRowHeight: number = Math.max(28, sendDmHeight + 4);
  const railHeight: number = input.railAreaHeight === undefined ? Infinity : input.railAreaHeight - botRowHeight;
  let orbSize: number = scaleControlDim(baseOrbSize, btnFactor, 24, 50);
  let orbLabelFont: number = scaleControlDim(baseOrbLabelFont, scale, 8, 14);
  let railItemSpace: number = scaleControlDim(baseRailSpace, spaceFactor, 3, 13);
  let showRailLabels: boolean = true;
  const slots: number = input.railSlots ?? STORY_RAIL_ACTIONS;
  const labels: number = input.railLabels ?? (ultra ? STORY_RAIL_ACTIONS - 2 : STORY_RAIL_ACTIONS);
  // 只收紧互动栏，保持顶栏、底栏和锁屏按钮的用户缩放。极矮分屏优先保留六个可点图标。
  if (storyScaledRailEstimatedHeight(0, ultra, orbSize, orbLabelFont, railItemSpace, true, slots, labels) > railHeight) {
    railItemSpace = 3;
    orbLabelFont = 8;
    // 估算预留的安全余量不足时仍可保留文字，由宿主做最后的小幅缩放。
    showRailLabels = storyScaledRailEstimatedHeight(0, ultra, 24, orbLabelFont, railItemSpace, true, slots, labels) <=
      railHeight + STORY_RAIL_MARGIN;
    const overhead: number = storyScaledRailEstimatedHeight(0, ultra, 0, orbLabelFont, railItemSpace, showRailLabels, slots, labels);
    orbSize = Math.max(24, Math.min(orbSize, Math.floor((railHeight - overhead) / Math.max(1, slots))));
  }
  const iconScale: number = Math.min(scale, orbSize / (baseOrbSize * (minimal ? 0.88 : 1)));
  return {
    scale: scale,
    minimalChrome: minimal,
    topRowSpace: scaleControlDim(6, topSpaceFactor, 3, 9),
    topBackSize: scaleControlDim(34, topBtnFactor, 24, 44),
    topBackIcon: scaleControlDim(19, topScale, 13.5, 24),
    topPillHeight: scaleControlDim(30, topBtnFactor, 22, 38),
    topPillFont: scaleControlDim(11.5, topScale, 9, 14.5),
    topDmFont: scaleControlDim(11, topScale, 9, 14),
    topDmPadLeft: scaleControlDim(9, topPadHFactor, 4.5, 12),
    topDmPadRight: scaleControlDim(6, topPadHFactor, 3.5, 9),
    topDmGearWidth: scaleControlDim(26, topBtnFactor, 19, 34),
    topDmGearIcon: scaleControlDim(12.5, topScale, 9.5, 16),
    topDmDividerH: scaleControlDim(12, topScale, 9, 16),
    topQualityPadLeft: scaleControlDim(10, topPadHFactor, 5, 13),
    topQualityPadRight: scaleControlDim(8, topPadHFactor, 4, 11),
    topChevronIcon: scaleControlDim(10.5, topScale, 8, 13.5),
    topSubPadH: scaleControlDim(baseTopSubPadH, topPadHFactor, 4, 12),
    topActionSize: scaleControlDim(30, topBtnFactor, 22, 38),
    topActionIcon: scaleControlDim(14, topScale, 10.5, 18),
    topMoreIcon: scaleControlDim(15, topScale, 11, 19),
    topVrPadH: scaleControlDim(9, topPadHFactor, 5, 12),
    topVrPadV: scaleControlDim(4, padVFactor, 2, 6),
    topVrFont: scaleControlDim(11, topScale, 9, 14),
    topVrDotSize: scaleControlDim(6, topScale, 4.5, 8),
    orbSize: orbSize,
    orbLikeIcon: scaleControlDim(baseOrbLikeIcon, iconScale, 12, 25),
    orbMsgIcon: scaleControlDim(baseOrbMsgIcon, iconScale, 11.5, 23.5),
    orbDetailIcon: scaleControlDim(baseOrbDetailIcon, iconScale, 12, 24.5),
    orbLabelFont: orbLabelFont,
    railItemSpace: railItemSpace,
    showRailLabels: showRailLabels,
    centerPlaySize: scaleControlDim(72, scale, 48, 90),
    centerPlayOrbIcon: scaleControlDim(38, scale, 25, 48),
    centerPlayMinimalIcon: scaleControlDim(48, scale, 32, 60),
    sendDmHeight: sendDmHeight,
    sendDmIcon: scaleControlDim(12, scale, 9.5, 15.5),
    sendDmFont: scaleControlDim(11, scale, 9, 14),
    sendDmPadLeft: scaleControlDim(9, padHFactor, 4.5, 12),
    sendDmPadRight: scaleControlDim(10, padHFactor, 5, 13),
    sendDmTabsW: scaleControlDim(76, scale, 58, 98),
    sendDmTabsH: Math.max(32, sendDmHeight + 10),
    botRowHeight: botRowHeight,
    botTimeFont: scaleControlDim(10.5, scale, 8.5, 13.5),
    sliderTrackThickness: scaleControlDim(2.5, scale, 2, 4),
    sliderBlockSize: scaleControlDim(12, scale, 9, 16),
    lockOrbSize: scaleControlDim(46, btnFactor, 32, 58),
    lockOrbIcon: scaleControlDim(22, scale, 15, 28)
  };
}

/** 计算 Story 缩放后顶栏 Tabs 宿主高度，防止大档缩放（115%~125%）顶栏被裁切。 */
export function storyScaledTopBarHostHeight(
  baseHostH: number,
  topBackSize: number,
  topPillHeight: number,
  scale: number,
  hasOnlineSecondRow: boolean,
  hasVrRow: boolean
): number {
  const row1Need: number = Math.max(topBackSize, topPillHeight) + 24;
  const onlineNeed: number = hasOnlineSecondRow ? Math.ceil(28 * Math.max(1, scale)) : 0;
  const vrNeed: number = hasVrRow ? Math.ceil(36 * Math.max(1, scale)) : 0;
  return Math.max(baseHostH, Math.ceil(row1Need + onlineNeed + vrNeed));
}

/** 计算 Story 缩放后右侧互动栏估算高度，保证 65%~125% 全档位零裁切且不与底栏重叠。 */
export function storyScaledRailEstimatedHeight(
  baseEstimatedH: number,
  ultraShortViewport: boolean,
  orbSize: number,
  orbLabelFont: number,
  railItemSpace: number,
  showLabels: boolean = true,
  slots: number = STORY_RAIL_ACTIONS,
  labelSlots: number = -1
): number {
  if (slots <= 0) { return 0; }
  const labelH: number = Math.ceil(orbLabelFont * 1.45);
  const gapInItem: number = ultraShortViewport ? 1.5 : 2.5;
  // 分享和详情在超矮屏仅显示图标。更矮的窗口交给宿主按剩余高度等比缩放。
  const availableLabels: number = labelSlots < 0 ? (ultraShortViewport ? Math.max(0, slots - 2) : slots) : labelSlots;
  const labels: number = showLabels ? Math.min(slots, availableLabels) : 0;
  const est: number = orbSize * slots + (gapInItem + labelH) * labels +
    railItemSpace * (slots - 1) + STORY_RAIL_MARGIN;
  const legacyFloor: number = showLabels && labelSlots < 0 ? Math.round(baseEstimatedH * 0.72) : 0;
  return Math.max(legacyFloor, Math.ceil(est));
}
