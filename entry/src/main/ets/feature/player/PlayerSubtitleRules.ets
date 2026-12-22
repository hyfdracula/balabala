/**
 * 播放控件 AI / CC 字幕按钮纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 统一收口按钮显示范围（全部画面 / 全屏宽屏 / 仅可用时 / 隐藏）与默认策略（默认全部画面含竖屏半屏，#360）；
 * - 统一收口按钮点击动作（单击一键开关+长按面板 vs 单击打开面板+长按一键开关）与轨道选择回溯；
 * - 统一收口竖屏半屏窄屏顶栏溢出估算与紧凑文案策略，避免挤压或挤出「更多」按钮。
 */

import { SubtitleTrackMeta } from '../../common/Types';

export type SubtitleCtrlBtnMode = 'all' | 'fullscreen' | 'has_sub' | 'off';
export type SubtitleCtrlBtnTapMode = 'toggle' | 'menu';
export type SubtitleBtnActionKind = 'none' | 'turn_off' | 'turn_on' | 'trigger_asr' | 'open_menu' | 'asr_busy';

export interface SubtitleBtnActionResult {
  kind: SubtitleBtnActionKind;
  trackIdx: number;
}

export const SUBTITLE_CTRL_BTN_MODES: string[] = ['all', 'fullscreen', 'has_sub', 'off'];
export const SUBTITLE_CTRL_BTN_TAP_MODES: string[] = ['toggle', 'menu'];

export function normalizeSubtitleBtnMode(mode: string): SubtitleCtrlBtnMode {
  if (mode === 'fullscreen' || mode === 'has_sub' || mode === 'off') {
    return mode;
  }
  return 'all';
}

export function subtitleCtrlBtnModeLabel(mode: string): string {
  const m: SubtitleCtrlBtnMode = normalizeSubtitleBtnMode(mode);
  if (m === 'fullscreen') {
    return '仅全屏与宽屏显示';
  }
  if (m === 'has_sub') {
    return '仅含字幕 / 可转写视频显示';
  }
  if (m === 'off') {
    return '隐藏控件按钮';
  }
  return '全部画面显示（含竖屏半屏，默认）';
}

export function subtitleCtrlBtnModeShortLabel(mode: string): string {
  const m: SubtitleCtrlBtnMode = normalizeSubtitleBtnMode(mode);
  if (m === 'fullscreen') {
    return '全屏/宽屏';
  }
  if (m === 'has_sub') {
    return '仅可用时';
  }
  if (m === 'off') {
    return '隐藏';
  }
  return '全部画面';
}

export function normalizeSubtitleBtnTapMode(mode: string): SubtitleCtrlBtnTapMode {
  return mode === 'menu' ? 'menu' : 'toggle';
}

export function subtitleCtrlBtnTapModeLabel(mode: string): string {
  const m: SubtitleCtrlBtnTapMode = normalizeSubtitleBtnTapMode(mode);
  if (m === 'menu') {
    return '单击打开字幕面板（长按一键开关）';
  }
  return '单击一键开关（长按选轨与样式，默认）';
}

export function subtitleCtrlBtnTapModeShortLabel(mode: string): string {
  const m: SubtitleCtrlBtnTapMode = normalizeSubtitleBtnTapMode(mode);
  return m === 'menu' ? '打开面板' : '一键开关';
}

export function playerShouldShowSubtitleCtrlBtn(
  isLive: boolean,
  audioOnly: boolean,
  mode: string,
  hasSubOrAsr: boolean
): boolean {
  if (isLive || audioOnly) {
    return false;
  }
  const m: SubtitleCtrlBtnMode = normalizeSubtitleBtnMode(mode);
  if (m === 'off') {
    return false;
  }
  if (m === 'has_sub') {
    return hasSubOrAsr;
  }
  return true;
}

export function playerShouldShowSubtitlePillInTopBar(
  isCleanTitleBar: boolean,
  isFullscreen: boolean,
  isWideSplit: boolean,
  mode: string,
  enabled: boolean
): boolean {
  if (isCleanTitleBar || !enabled) {
    return false;
  }
  const m: SubtitleCtrlBtnMode = normalizeSubtitleBtnMode(mode);
  if (m === 'all' || m === 'has_sub') {
    return true;
  }
  return isFullscreen || isWideSplit;
}

/**
 * 估算竖屏半屏顶栏是否因额外胶囊（主页/竖屏刷/360°/经典投屏）导致宽度溢出：
 * 溢出时在 subtitleBtnPos === 'auto' 下自动将 AI 字幕胶囊下沉至底栏第二行，杜绝挤出右上角「更多」按钮。
 */
export function playerShouldOverflowPortraitTopSubtitle(
  stageW: number,
  hasHomeBtn: boolean,
  hasPortraitStoryPill: boolean,
  hasVrPill: boolean,
  hasCastBtn: boolean,
  hasAudioBtn: boolean = false,
  hasScreenshotBtn: boolean = false
): boolean {
  const w: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 390;
  const usableW: number = Math.max(0, w - 20);
  const gap: number = w < 360 ? 3 : (w < 420 ? 4 : 6);
  let itemCount: number = 6; // 返回 + 弹幕双区 + 清晰度 + 倍速 + 字幕 + 更多
  let estW: number = 32 + 52 + (w < 360 ? 59 : 62) + (w < 360 ? 33 : 36) + (w < 360 ? 33 : 36) + (w < 360 ? 28 : 30);
  if (hasHomeBtn) {
    itemCount += 1;
    estW += 32;
  }
  if (hasPortraitStoryPill) {
    itemCount += 1;
    estW += 50;
  }
  if (hasVrPill) {
    itemCount += 1;
    estW += 38;
  }
  if (hasCastBtn) {
    itemCount += 1;
    estW += (w < 360 ? 28 : 30);
  }
  if (hasAudioBtn) {
    itemCount += 1;
    estW += (w < 360 ? 28 : 30);
  }
  if (hasScreenshotBtn) {
    itemCount += 1;
    estW += (w < 360 ? 28 : 30);
  }
  const totalNeed: number = estW + (itemCount - 1) * gap;
  return totalNeed > (usableW - 4);
}

export function playerSubtitleCtrlBtnLabel(
  asrLoading: boolean,
  inTopBar: boolean,
  stageW: number,
  compactTopBar: boolean = false
): string {
  if (asrLoading) {
    return '转写中';
  }
  if (inTopBar) {
    if (compactTopBar || stageW < 410) {
      return '字幕';
    }
    return 'AI字幕';
  }
  return stageW >= 540 ? 'AI字幕' : '字幕';
}

export function playerPickChineseTrackIndex(tracks: SubtitleTrackMeta[]): number {
  let aiFallback: number = -1;
  for (let i = 0; i < tracks.length; i++) {
    const lan: string = (tracks[i].lan || '').toLowerCase();
    const doc: string = tracks[i].lanDoc || '';
    const isZh: boolean = lan === 'zh-cn' || lan === 'zh-hans' || lan === 'zh-hant' ||
      lan === 'zh-tw' || lan === 'zh-hk' || lan.indexOf('zh') >= 0 || doc.indexOf('中文') >= 0;
    if (!isZh) {
      continue;
    }
    if (lan.indexOf('ai-') >= 0 || doc.indexOf('自动') >= 0) {
      if (aiFallback < 0) {
        aiFallback = i;
      }
    } else {
      return i;
    }
  }
  return aiFallback;
}

export function playerPickPreferredSubtitleTrack(
  tracks: SubtitleTrackMeta[],
  subtitlePref: string,
  lastManualIdx: number
): number {
  if (tracks.length === 0) {
    return -1;
  }
  if (lastManualIdx >= 0 && lastManualIdx < tracks.length) {
    return lastManualIdx;
  }
  if (subtitlePref === 'first') {
    return 0;
  }
  const zhIdx: number = playerPickChineseTrackIndex(tracks);
  return zhIdx >= 0 ? zhIdx : 0;
}

/**
 * 仲裁播放控件 AI 字幕按钮的单击 / 长按动作：
 * - tapMode === 'toggle'（默认）：单击直接一键开/关字幕（无官方轨时安全打开面板供触发语音转写，防误触扣费），长按打开选轨与样式面板；
 * - tapMode === 'menu'（原样式）：单击打开选轨与样式面板，长按一键开/关或触发语音转写。
 */
export function playerResolveSubtitleBtnAction(
  trigger: 'tap' | 'long_press',
  tapMode: string,
  isLive: boolean,
  audioOnly: boolean,
  asrLoading: boolean,
  subtitleOn: boolean,
  activeSubIdx: number,
  tracks: SubtitleTrackMeta[],
  subtitlePref: string,
  lastManualIdx: number,
  asrConfigured: boolean
): SubtitleBtnActionResult {
  if (isLive || audioOnly) {
    return { kind: 'none', trackIdx: -1 };
  }
  const normTap: SubtitleCtrlBtnTapMode = normalizeSubtitleBtnTapMode(tapMode);
  const wantDirectToggle: boolean = (trigger === 'tap' && normTap === 'toggle') ||
    (trigger === 'long_press' && normTap === 'menu');
  if (!wantDirectToggle) {
    return { kind: 'open_menu', trackIdx: -1 };
  }
  if (asrLoading) {
    return { kind: 'asr_busy', trackIdx: -1 };
  }
  if (subtitleOn && activeSubIdx >= 0 && activeSubIdx < tracks.length) {
    return { kind: 'turn_off', trackIdx: -1 };
  }
  if (tracks.length > 0) {
    return {
      kind: 'turn_on',
      trackIdx: playerPickPreferredSubtitleTrack(tracks, subtitlePref, lastManualIdx)
    };
  }
  if (trigger === 'long_press' && asrConfigured) {
    return { kind: 'trigger_asr', trackIdx: -1 };
  }
  return { kind: 'open_menu', trackIdx: -1 };
}

export interface SubtitleSelectionPersistenceResult {
  nextGlobalSubtitleOn: boolean;
  shouldPersist: boolean;
}

/**
 * 决策播放页 / Story 页手动切换或关闭字幕轨后是否同步持久化对应全局开关偏好（#452 / #455 共享）：
 * - 用户显式关闭字幕（`idx < 0`）：同步持久化全局开关为 `false`，切视频/连刷/连播/重启后均不再自动开启；
 * - 用户显式选择有效官方轨或有效缓存 ASR 轨：同步持久化全局开关为 `true`，后续视频沿用户上次选择（若全局偏好为 `manual` 仍仅手动挂载）；
 * - 越界索引或本地 ASR 缓存缺失导致提前中止时，保持原有全局开关不变，避免误写状态。
 */
export function playerResolveSubtitleGlobalPersistence(
  idx: number,
  trackCount: number,
  isAsrTrack: boolean,
  asrHasCues: boolean,
  currentGlobalSubtitleOn: boolean
): SubtitleSelectionPersistenceResult {
  if (idx < 0) {
    return {
      nextGlobalSubtitleOn: false,
      shouldPersist: currentGlobalSubtitleOn !== false
    };
  }
  if (idx >= trackCount) {
    return {
      nextGlobalSubtitleOn: currentGlobalSubtitleOn,
      shouldPersist: false
    };
  }
  if (isAsrTrack && !asrHasCues) {
    return {
      nextGlobalSubtitleOn: currentGlobalSubtitleOn,
      shouldPersist: false
    };
  }
  return {
    nextGlobalSubtitleOn: true,
    shouldPersist: currentGlobalSubtitleOn !== true
  };
}

export interface SubtitleExternalSyncResult {
  subOnChanged: boolean;
  subPrefChanged: boolean;
  nextSubtitleOn: boolean;
  nextLastGlobalSubtitleOn: boolean;
  nextLastSubtitlePref: string;
  nextUserPickedManually: boolean;
  shouldClearCurrent: boolean;
  shouldAutoApply: boolean;
}

/**
 * 结算全局 `playbackRev` 触发时播放页 / Story 页字幕状态的增量同步（#452 / #455 共享）：
 * - 当当前页自身刚写入全局开关并预先对齐 `lastGlobalSubtitleOn` 时，`subOnChanged === false`，
 *   避免误触发自动选轨覆盖用户手动挑选的指定轨道；
 * - 当外部页面（设置页 / 字幕抽屉开关 / 另一播放实例）变更全局开关时，立即同步本页开关并复位 `userPickedManually`，
 *   与 `resolvePipSubtitleRestore` 状态机契约保持一致。
 */
export function playerResolveSubtitleExternalSync(
  lastGlobalSubtitleOn: boolean,
  lastSubtitlePref: string,
  curSubtitleOn: boolean,
  activeSubIdx: number,
  userPickedManually: boolean,
  hasOfficialTracks: boolean,
  cfgSubtitleOn: boolean,
  cfgSubtitlePref: string
): SubtitleExternalSyncResult {
  const subOnChanged: boolean = lastGlobalSubtitleOn !== cfgSubtitleOn;
  const subPrefChanged: boolean = lastSubtitlePref !== cfgSubtitlePref;
  if (subOnChanged) {
    return {
      subOnChanged: true,
      subPrefChanged: subPrefChanged,
      nextSubtitleOn: cfgSubtitleOn,
      nextLastGlobalSubtitleOn: cfgSubtitleOn,
      nextLastSubtitlePref: cfgSubtitlePref,
      nextUserPickedManually: false,
      shouldClearCurrent: !cfgSubtitleOn,
      shouldAutoApply: cfgSubtitleOn && hasOfficialTracks && activeSubIdx < 0
    };
  }
  return {
    subOnChanged: false,
    subPrefChanged: subPrefChanged,
    nextSubtitleOn: curSubtitleOn,
    nextLastGlobalSubtitleOn: lastGlobalSubtitleOn,
    nextLastSubtitlePref: cfgSubtitlePref,
    nextUserPickedManually: userPickedManually,
    shouldClearCurrent: false,
    shouldAutoApply: subPrefChanged && !userPickedManually && curSubtitleOn && hasOfficialTracks
  };
}
