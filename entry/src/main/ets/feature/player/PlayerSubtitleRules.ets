/**
 * 播放控件 AI / CC 字幕按钮纯逻辑规则模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 统一收口按钮显示范围（全部画面 / 全屏宽屏 / 仅可用时 / 隐藏）与默认策略（默认全部画面含竖屏半屏，#360）；
 * - 统一收口按钮点击动作（单击一键开关+长按面板 vs 单击打开面板+长按一键开关）与轨道选择回溯；
 * - 统一收口竖屏半屏窄屏顶栏溢出估算与紧凑文案策略，避免挤压或挤出「更多」按钮。
 */

import { isAiGeneratedSubtitleTrack, normalizeSubtitleUrl } from '../../common/SubtitleTrackRules';
import { SubtitleCue, SubtitleTrackMeta } from '../../common/Types';

export { normalizeSubtitleUrl } from '../../common/SubtitleTrackRules';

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
    if (isAiGeneratedSubtitleTrack(tracks[i])) {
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

/**
 * 清洗并按起始时间单调递增归一化字幕时间轴（#600）：
 * - 过滤非有限时间戳与空白文本；
 * - 钳制负起始时间与倒置结束时间（`toSec < fromSec`）；
 * - 若接口返回的 `body` 存在乱序条目，按 `(fromSec, toSec)` 稳定排序，避免二分查找漏句。
 */
export function normalizeSubtitleCues(rawCues: SubtitleCue[]): SubtitleCue[] {
  if (rawCues.length === 0) {
    return [];
  }
  const out: SubtitleCue[] = [];
  let sorted: boolean = true;
  let prevFrom: number = -1;
  for (let i = 0; i < rawCues.length; i++) {
    const item: SubtitleCue = rawCues[i];
    if (!Number.isFinite(item.fromSec) || !Number.isFinite(item.toSec)) {
      continue;
    }
    const text: string = item.content.trim();
    if (text === '') {
      continue;
    }
    const fromSec: number = item.fromSec >= 0 ? item.fromSec : 0;
    const toSec: number = item.toSec >= fromSec ? item.toSec : fromSec;
    if (out.length > 0 && fromSec < prevFrom) {
      sorted = false;
    }
    prevFrom = fromSec;
    out.push({
      fromSec: fromSec,
      toSec: toSec,
      content: text
    });
  }
  if (!sorted && out.length > 1) {
    out.sort((a: SubtitleCue, b: SubtitleCue) => {
      if (a.fromSec !== b.fromSec) {
        return a.fromSec - b.fromSec;
      }
      return a.toSec - b.toSec;
    });
  }
  return out;
}

/**
 * 在按 `fromSec` 单调排序的时间轴中查找当前时刻生效的字幕文本（#600）：
 * - 先二分定位最后一个 `fromSec <= sec` 的位置，再向前回看有限重叠窗口（32 条），
 *   彻底修复长短区间重叠（如 `[10, 20]` 与 `[11, 13]` 在 `15s`）时朴素二分直接丢句的缺陷；
 * - 多条同屏字幕按时间顺序去重拼接，单条时零额外分配直接返回原字符串。
 */
export function findSubtitleCueTextAtSec(cues: SubtitleCue[], sec: number): string {
  if (cues.length === 0 || !Number.isFinite(sec)) {
    return '';
  }
  let lo: number = 0;
  let hi: number = cues.length - 1;
  let upper: number = -1;
  while (lo <= hi) {
    const mid: number = (lo + hi) >>> 1;
    if (cues[mid].fromSec <= sec) {
      upper = mid;
      lo = mid + 1;
    } else {
      hi = mid - 1;
    }
  }
  if (upper < 0) {
    return '';
  }
  const scanStart: number = upper > 32 ? (upper - 32) : 0;
  let firstMatch: string = '';
  let multi: string[] | null = null;
  for (let i = scanStart; i <= upper; i++) {
    const cue: SubtitleCue = cues[i];
    if (cue.fromSec <= sec && sec <= cue.toSec && cue.content !== '') {
      if (firstMatch === '') {
        firstMatch = cue.content;
      } else if (cue.content !== firstMatch) {
        if (multi === null) {
          multi = [firstMatch, cue.content];
        } else if (multi.indexOf(cue.content) < 0) {
          multi.push(cue.content);
        }
      }
    }
  }
  if (multi !== null) {
    return multi.join('\n');
  }
  return firstMatch;
}

/** 在刷新后的官方字幕轨列表中精确匹配目标轨道（用于签名过期刷新重拉，优先级：id > lan > lanDoc）。 */
export function findMatchingSubtitleTrack(
  freshTracks: SubtitleTrackMeta[],
  target: SubtitleTrackMeta
): SubtitleTrackMeta | null {
  const tid: string = target.id.trim();
  if (tid !== '') {
    for (let i = 0; i < freshTracks.length; i++) {
      if (freshTracks[i].id.trim() === tid) {
        return freshTracks[i];
      }
    }
  }
  const tLan: string = target.lan.trim().toLowerCase();
  if (tLan !== '') {
    for (let i = 0; i < freshTracks.length; i++) {
      if (freshTracks[i].lan.trim().toLowerCase() === tLan) {
        return freshTracks[i];
      }
    }
  }
  const tDoc: string = target.lanDoc.trim();
  if (tDoc !== '') {
    for (let i = 0; i < freshTracks.length; i++) {
      if (freshTracks[i].lanDoc.trim() === tDoc) {
        return freshTracks[i];
      }
    }
  }
  return null;
}

/**
 * 原地刷新现有字幕轨列表中官方轨的新鲜签名 URL（#600 x #602 统一融合）：
 * - 保留原索引顺序与末尾 ASR / 离线缓存虚拟轨，防止选中下标漂移；
 * - 同步继承并刷新 `subtitleType` / `aiType` / `aiStatus` / `isAi` 结构化元数据，避免签名刷新后丢失 AI 标识。
 */
export function mergeRefreshedOfficialSubtitleTracks(
  currentTracks: SubtitleTrackMeta[],
  freshOfficial: SubtitleTrackMeta[]
): SubtitleTrackMeta[] {
  if (currentTracks.length === 0 || freshOfficial.length === 0) {
    return currentTracks.slice();
  }
  const next: SubtitleTrackMeta[] = [];
  for (let i = 0; i < currentTracks.length; i++) {
    const cur: SubtitleTrackMeta = currentTracks[i];
    const isVirtual: boolean = cur.id === '__asr_local__' || cur.id === 'asr_local' || cur.url === '__asr__' ||
      cur.id === '__offline_cached__' || cur.url === '__offline_cached__';
    if (isVirtual) {
      next.push(cur);
      continue;
    }
    const matched: SubtitleTrackMeta | null = findMatchingSubtitleTrack(freshOfficial, cur);
    if (matched !== null && matched.url !== '') {
      const mergedMeta: SubtitleTrackMeta = {
        id: matched.id !== '' ? matched.id : cur.id,
        lan: matched.lan !== '' ? matched.lan : cur.lan,
        lanDoc: cur.lanDoc !== '' ? cur.lanDoc : matched.lanDoc,
        url: normalizeSubtitleUrl(matched.url),
        subtitleType: matched.subtitleType !== undefined ? matched.subtitleType : cur.subtitleType,
        aiType: matched.aiType !== undefined ? matched.aiType : cur.aiType,
        aiStatus: matched.aiStatus !== undefined ? matched.aiStatus : cur.aiStatus
      };
      mergedMeta.isAi = matched.isAi !== undefined ? matched.isAi : isAiGeneratedSubtitleTrack(mergedMeta);
      next.push(mergedMeta);
    } else {
      next.push(cur);
    }
  }
  return next;
}

/** 返回官方字幕轨来源精简角标（委托 isAiGeneratedSubtitleTrack 精确区分官方 AI / 官方 CC，虚拟轨返回空串）。 */
export function subtitleTrackOriginTag(track: SubtitleTrackMeta): string {
  if (track.id === '__asr_local__' || track.id === 'asr_local' || track.lan === 'asr_local' ||
    track.url === '__asr__' || track.id === '__offline_cached__' || track.url === '__offline_cached__') {
    return '';
  }
  return isAiGeneratedSubtitleTrack(track) ? '官方AI' : '官方CC';
}

/** 纯文本来源标签辅助（对官方轨追加来源标识；富 UI 面板统一使用 SubtitleAiBadge 徽章组件）。 */
export function subtitleTrackChipLabel(track: SubtitleTrackMeta): string {
  const tag: string = subtitleTrackOriginTag(track);
  if (tag === '' || track.lanDoc.indexOf('官方') >= 0) {
    return track.lanDoc;
  }
  return track.lanDoc + ' · ' + tag;
}

export type SubtitleLoadOutcomeKind = 'ok_visible' | 'ok_silent_now' | 'empty_track' | 'fetch_failed';

export interface SubtitleLoadFeedback {
  kind: SubtitleLoadOutcomeKind;
  toastKind: 'ok' | 'info' | 'err';
  message: string;
  shouldRevertSelection: boolean;
}

/**
 * 仲裁手动选择官方字幕轨加载完成后的真实用户反馈与回滚决策（#600）：
 * - 拉取失败（签名过期刷新后仍失败 / 断网）时严禁弹成功绿标，回滚选中态并提示重试；
 * - 官方轨道 JSON `body` 为空时明确告知暂无有效字幕并建议改用语音转写；
 * - 拉取成功且当前播放时间正好处于片头/静默/纯音乐段时，提示已加载但当前时段暂无对白，避免误判为字幕不显示。
 */
export function playerResolveSubtitleLoadFeedback(
  prefix: string,
  lanDoc: string,
  fetchOk: boolean,
  cueCount: number,
  hasActiveTextNow: boolean,
  hintSuffix: string = ''
): SubtitleLoadFeedback {
  if (!fetchOk) {
    return {
      kind: 'fetch_failed',
      toastKind: 'err',
      message: '字幕加载失败，请检查网络或重试',
      shouldRevertSelection: true
    };
  }
  if (cueCount <= 0) {
    return {
      kind: 'empty_track',
      toastKind: 'info',
      message: '「' + lanDoc + '」暂无有效字幕内容，可尝试语音转写',
      shouldRevertSelection: true
    };
  }
  if (!hasActiveTextNow) {
    return {
      kind: 'ok_silent_now',
      toastKind: 'ok',
      message: prefix + '：' + lanDoc + '（当前时段暂无对白）' + hintSuffix,
      shouldRevertSelection: false
    };
  }
  return {
    kind: 'ok_visible',
    toastKind: 'ok',
    message: prefix + '：' + lanDoc + hintSuffix,
    shouldRevertSelection: false
  };
}
