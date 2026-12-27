import { avToBv, bvToAv } from '../core/net/Md5';
import {
  normalizePlayLoopMode,
  resolveListBoundaryStopToast,
  shouldWrapLoopNavigation
} from '../feature/player/PlayerAutoNextRules';
import {
  InAppPipPayload,
  VideoCardItem,
  VideoDetailModel,
  VideoPagePart,
  VideoSeasonEpisode
} from './Types';

export type PipControlLayoutMode = 'live' | 'minimal' | 'singleRow' | 'twoRow';
export type PipControlsPresetId = 'minimal' | 'seek_only' | 'episode_only' | 'all' | 'custom';
export type PipQueueKind = 'playlist' | 'parts' | 'season' | 'related' | 'none';
export type PipAutoCompleteAction = 'stop' | 'replay' | 'switch';

export interface InAppPipControlLayout {
  mode: PipControlLayoutMode;
  sideButtonPairs: number; // 0 (minimal/live) | 1 (3 buttons) | 2 (5 buttons)
  topBarH: number;
  topBtnSize: number;
  topIconSize: number;
  titleFontSize: number;
  playBtnSize: number;
  playIconSize: number;
  sideBtnSize: number;
  sideIconSize: number;
  btnGap: number;
  rowGap: number;
  transportHostH: number;
  showFooter: boolean;
  footerFontSize: number;
}

export interface PipQueueStatus {
  kind: PipQueueKind;
  hasPrev: boolean;
  hasNext: boolean;
  currentIndex: number;
  totalCount: number;
  indexLabel: string;
  displayTitle: string;
}

export interface PipSwitchResult {
  switched: boolean;
  nextPayload: InAppPipPayload | null;
  toastText: string;
  needsDetailHydrate: boolean;
}

export interface PipAutoCompleteDecision {
  action: PipAutoCompleteAction;
  nextPayload: InAppPipPayload | null;
  toastText: string;
  needsDetailHydrate: boolean;
}

/**
 * 将用户设置的快进/快退秒数映射为与系统 AVSession / HarmonyOS SymbolGlyph (10/15/30) 对齐的步长秒数。
 */
export function resolvePipSeekStepSec(doubleTapSeekSec: number): number {
  if (!Number.isFinite(doubleTapSeekSec)) {
    return 10;
  }
  if (doubleTapSeekSec >= 30) {
    return 30;
  }
  if (doubleTapSeekSec >= 15) {
    return 15;
  }
  return 10;
}

/**
 * 格式化设置页「小窗播控按钮」摘要文案。
 */
export function formatPipControlsSummary(
  showSeekBtns: boolean,
  showEpisodeBtns: boolean,
  showTimeInfo: boolean
): string {
  if (!showSeekBtns && !showEpisodeBtns && !showTimeInfo) {
    return '仅播放暂停';
  }
  if (showSeekBtns && showEpisodeBtns && showTimeInfo) {
    return '全部显示';
  }
  const parts: string[] = [];
  if (showSeekBtns) {
    parts.push('快进快退');
  }
  if (showEpisodeBtns) {
    parts.push('上下集');
  }
  if (showTimeInfo) {
    parts.push('时间');
  }
  if (parts.length === 1) {
    return '仅' + parts[0];
  }
  return parts.join(' · ');
}

/**
 * 判定当前小窗播控显示组合匹配的快捷预设 ID。
 */
export function resolvePipControlsPresetId(
  showSeekBtns: boolean,
  showEpisodeBtns: boolean,
  showTimeInfo: boolean
): PipControlsPresetId {
  if (!showSeekBtns && !showEpisodeBtns && !showTimeInfo) {
    return 'minimal';
  }
  if (showSeekBtns && showEpisodeBtns && showTimeInfo) {
    return 'all';
  }
  if (showSeekBtns && !showEpisodeBtns && showTimeInfo) {
    return 'seek_only';
  }
  if (!showSeekBtns && showEpisodeBtns && showTimeInfo) {
    return 'episode_only';
  }
  return 'custom';
}

/**
 * 计算应用内小窗相对快进/快退的目标毫秒位置，严格钳制在 [0, durationMs] 区间内。
 */
export function computePipSeekTargetMs(currentMs: number, durationMs: number, deltaMs: number): number {
  const safeCur: number = Number.isFinite(currentMs) && currentMs > 0 ? Math.floor(currentMs) : 0;
  const safeDelta: number = Number.isFinite(deltaMs) ? Math.floor(deltaMs) : 0;
  const raw: number = safeCur + safeDelta;
  if (Number.isFinite(durationMs) && durationMs > 0) {
    return Math.max(0, Math.min(Math.floor(durationMs), raw));
  }
  return Math.max(0, raw);
}

/**
 * 格式化小窗内快进/快退累加反馈文案，例如 '+10s' / '-20s'。
 */
export function formatPipSeekDeltaLabel(accumulatedDeltaSec: number): string {
  const sec: number = Number.isFinite(accumulatedDeltaSec) ? Math.round(accumulatedDeltaSec) : 0;
  if (sec === 0) {
    return '';
  }
  return sec > 0 ? ('+' + String(sec) + 's') : (String(sec) + 's');
}

/**
 * 根据应用内小窗实际卡片宽高（vp）、直播/点播形态与用户播控显示偏好，计算零溢出、热区均衡的自适应控件排布参数：
 * - 直播形态仅保留中央播放/暂停与顶栏刷新/展开/关闭，不显示快进快退、上下集与底部时间；
 * - 用户关闭全部扩展按钮时回退至极简模式（minimal），仅居中播放/暂停键，保持原版经典体验；
 * - 仅开启 1 组扩展按钮（仅快进快退 或 仅上下集，共 3 键）时全比例采用宽松居中单排；
 * - 同时开启 2 组扩展按钮（共 5 键）时，横屏/方形/放大卡片（w >= 164vp）用对称单排，窄竖屏（w < 164vp）自动折为 3+2 双排。
 */
export function computePipControlLayout(
  cardW: number,
  cardH: number,
  isLive: boolean,
  showSeekBtns: boolean = true,
  showEpisodeBtns: boolean = true,
  showTimeInfo: boolean = true
): InAppPipControlLayout {
  const safeW: number = Number.isFinite(cardW) && cardW > 0 ? cardW : 196;
  const safeH: number = Number.isFinite(cardH) && cardH > 0 ? cardH : 110;

  if (isLive) {
    const largeLive: boolean = safeW >= 220 && safeH >= 120;
    return {
      mode: 'live',
      sideButtonPairs: 0,
      topBarH: 34,
      topBtnSize: 22,
      topIconSize: 12,
      titleFontSize: 10,
      playBtnSize: largeLive ? 36 : 34,
      playIconSize: 18,
      sideBtnSize: 0,
      sideIconSize: 0,
      btnGap: 0,
      rowGap: 0,
      transportHostH: 46,
      showFooter: false,
      footerFontSize: 9
    };
  }

  const pairs: number = (showSeekBtns ? 1 : 0) + (showEpisodeBtns ? 1 : 0);
  const canShowFooterWide: boolean = showTimeInfo && safeH >= 104;
  const canShowFooterTall: boolean = showTimeInfo && safeH >= 156;

  // 0 组扩展按钮：极简居中单键（还原原版体验）
  if (pairs === 0) {
    const largeCard: boolean = safeW >= 220 && safeH >= 120;
    return {
      mode: 'minimal',
      sideButtonPairs: 0,
      topBarH: largeCard ? 34 : 30,
      topBtnSize: largeCard ? 24 : 22,
      topIconSize: largeCard ? 13 : 12,
      titleFontSize: largeCard ? 11 : 10,
      playBtnSize: largeCard ? 36 : 34,
      playIconSize: 18,
      sideBtnSize: 0,
      sideIconSize: 0,
      btnGap: 0,
      rowGap: 0,
      transportHostH: 46,
      showFooter: safeW >= 164 ? canShowFooterWide : canShowFooterTall,
      footerFontSize: largeCard ? 10 : 9
    };
  }

  // 1 组扩展按钮（仅快进快退 或 仅上下集，共 3 键）：全尺寸居中单排，热区更从容
  if (pairs === 1) {
    if (safeW >= 232 && safeH >= 122) {
      return {
        mode: 'singleRow',
        sideButtonPairs: 1,
        topBarH: 34,
        topBtnSize: 24,
        topIconSize: 13,
        titleFontSize: 11,
        playBtnSize: 36,
        playIconSize: 18,
        sideBtnSize: 30,
        sideIconSize: 15,
        btnGap: 14,
        rowGap: 0,
        transportHostH: 44,
        showFooter: showTimeInfo,
        footerFontSize: 10
      };
    }
    if (safeW >= 180) {
      return {
        mode: 'singleRow',
        sideButtonPairs: 1,
        topBarH: 30,
        topBtnSize: 22,
        topIconSize: 12,
        titleFontSize: 10,
        playBtnSize: 34,
        playIconSize: 17,
        sideBtnSize: 26,
        sideIconSize: 14,
        btnGap: 10,
        rowGap: 0,
        transportHostH: 42,
        showFooter: canShowFooterWide,
        footerFontSize: 9
      };
    }
    if (safeW >= 126) {
      return {
        mode: 'singleRow',
        sideButtonPairs: 1,
        topBarH: 30,
        topBtnSize: 22,
        topIconSize: 12,
        titleFontSize: 10,
        playBtnSize: 32,
        playIconSize: 16,
        sideBtnSize: 26,
        sideIconSize: 13,
        btnGap: 8,
        rowGap: 0,
        transportHostH: 40,
        showFooter: safeW >= 164 ? canShowFooterWide : canShowFooterTall,
        footerFontSize: 9
      };
    }
    return {
      mode: 'singleRow',
      sideButtonPairs: 1,
      topBarH: 28,
      topBtnSize: 20,
      topIconSize: 11,
      titleFontSize: 9,
      playBtnSize: 30,
      playIconSize: 15,
      sideBtnSize: 24,
      sideIconSize: 12,
      btnGap: 6,
      rowGap: 0,
      transportHostH: 38,
      showFooter: canShowFooterTall,
      footerFontSize: 9
    };
  }

  // 2 组扩展按钮（快进快退 + 上下集，共 5 键）
  if (safeW >= 164) {
    if (safeW >= 232 && safeH >= 122) {
      return {
        mode: 'singleRow',
        sideButtonPairs: 2,
        topBarH: 34,
        topBtnSize: 24,
        topIconSize: 13,
        titleFontSize: 11,
        playBtnSize: 36,
        playIconSize: 18,
        sideBtnSize: 28,
        sideIconSize: 14,
        btnGap: 9,
        rowGap: 0,
        transportHostH: 44,
        showFooter: showTimeInfo,
        footerFontSize: 10
      };
    }
    if (safeW >= 190) {
      return {
        mode: 'singleRow',
        sideButtonPairs: 2,
        topBarH: 30,
        topBtnSize: 22,
        topIconSize: 12,
        titleFontSize: 10,
        playBtnSize: 32,
        playIconSize: 16,
        sideBtnSize: 24,
        sideIconSize: 13,
        btnGap: 6,
        rowGap: 0,
        transportHostH: 38,
        showFooter: canShowFooterWide,
        footerFontSize: 9
      };
    }
    return {
      mode: 'singleRow',
      sideButtonPairs: 2,
      topBarH: 28,
      topBtnSize: 20,
      topIconSize: 11,
      titleFontSize: 10,
      playBtnSize: 28,
      playIconSize: 15,
      sideBtnSize: 22,
      sideIconSize: 12,
      btnGap: 4,
      rowGap: 0,
      transportHostH: 34,
      showFooter: canShowFooterWide,
      footerFontSize: 9
    };
  }

  // 窄竖屏小窗（9:16 等，cardW < 164vp）5 键自动折为 3+2 双排
  if (safeW >= 126) {
    return {
      mode: 'twoRow',
      sideButtonPairs: 2,
      topBarH: 30,
      topBtnSize: 22,
      topIconSize: 12,
      titleFontSize: 10,
      playBtnSize: 32,
      playIconSize: 16,
      sideBtnSize: 26,
      sideIconSize: 13,
      btnGap: 8,
      rowGap: 8,
      transportHostH: 74,
      showFooter: canShowFooterTall,
      footerFontSize: 9
    };
  }
  return {
    mode: 'twoRow',
    sideButtonPairs: 2,
    topBarH: 28,
    topBtnSize: 20,
    topIconSize: 11,
    titleFontSize: 9,
    playBtnSize: 30,
    playIconSize: 15,
    sideBtnSize: 24,
    sideIconSize: 12,
    btnGap: 6,
    rowGap: 7,
    transportHostH: 68,
    showFooter: canShowFooterTall,
    footerFontSize: 9
  };
}

function normalizeBvid(bvid: string, aid: number): string {
  if (bvid !== '') {
    return bvid;
  }
  if (aid > 0) {
    return avToBv(Math.floor(aid));
  }
  return '';
}

function resolveAid(bvid: string, aid: number): number {
  if (aid > 0) {
    return Math.floor(aid);
  }
  if (bvid !== '') {
    return bvToAv(bvid);
  }
  return 0;
}

function payloadToCardSnapshot(p: InAppPipPayload): VideoCardItem {
  const bv: string = normalizeBvid(p.bvid, p.aid);
  const aid: number = resolveAid(bv, p.aid);
  return {
    id: 'pip_hist_' + bv + '_' + String(p.cid),
    bvid: bv,
    aid: aid,
    cid: p.cid,
    title: p.title,
    cover: p.cover,
    ownerName: p.ownerName,
    ownerMid: p.ownerMid,
    ownerFace: p.ownerFace,
    viewCount: 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: p.duration,
    pubdate: 0,
    tname: '',
    badgeText: '',
    isLive: false,
    roomId: 0,
    progressSec: Math.max(0, Math.floor(p.startMs / 1000)),
    width: p.videoWidth,
    height: p.videoHeight
  };
}

function findPlaylistIndex(p: InAppPipPayload): number {
  const list: VideoCardItem[] | undefined = p.playlist;
  if (list === undefined || list.length <= 1) {
    return -1;
  }
  const curBv: string = normalizeBvid(p.bvid, p.aid);
  const rawIdx: number = p.playlistIndex !== undefined ? p.playlistIndex : -1;
  if (rawIdx >= 0 && rawIdx < list.length) {
    const it: VideoCardItem = list[rawIdx];
    const itBv: string = normalizeBvid(it.bvid, it.aid);
    if ((curBv === '' || itBv === curBv) && (p.cid <= 0 || it.cid <= 0 || it.cid === p.cid)) {
      return rawIdx;
    }
  }
  if (curBv !== '') {
    if (p.cid > 0) {
      for (let i = 0; i < list.length; i++) {
        const itBv: string = normalizeBvid(list[i].bvid, list[i].aid);
        if (itBv === curBv && list[i].cid === p.cid) {
          return i;
        }
      }
    }
    for (let i = 0; i < list.length; i++) {
      const itBv: string = normalizeBvid(list[i].bvid, list[i].aid);
      if (itBv === curBv) {
        return i;
      }
    }
  }
  return rawIdx >= 0 && rawIdx < list.length ? rawIdx : 0;
}

function findPartIndex(p: InAppPipPayload): number {
  const pages: VideoPagePart[] | undefined = p.pages;
  if (p.isBangumi === true || pages === undefined || pages.length <= 1) {
    return -1;
  }
  for (let i = 0; i < pages.length; i++) {
    if (pages[i].cid === p.cid) {
      return i;
    }
  }
  return 0;
}

function findSeasonEpisodeIndex(p: InAppPipPayload): number {
  const eps: VideoSeasonEpisode[] | undefined = p.seasonEpisodes;
  if (eps === undefined || eps.length <= 1) {
    return -1;
  }
  const curEpId: number = p.epId ?? 0;
  if (curEpId > 0) {
    for (let i = 0; i < eps.length; i++) {
      if ((eps[i].epId ?? 0) === curEpId) {
        return i;
      }
    }
  }
  const curBv: string = normalizeBvid(p.bvid, p.aid);
  if (curBv !== '') {
    for (let i = 0; i < eps.length; i++) {
      const epBv: string = normalizeBvid(eps[i].bvid, eps[i].aid);
      if (epBv === curBv && (eps[i].cid <= 0 || p.cid <= 0 || eps[i].cid === p.cid)) {
        return i;
      }
    }
  }
  if (p.cid > 0) {
    for (let i = 0; i < eps.length; i++) {
      if (eps[i].cid === p.cid) {
        return i;
      }
    }
  }
  return 0;
}

function findNextRelatedIndex(p: InAppPipPayload): number {
  const rel: VideoCardItem[] | undefined = p.related;
  if (rel === undefined || rel.length === 0) {
    return -1;
  }
  const curBv: string = normalizeBvid(p.bvid, p.aid);
  for (let i = 0; i < rel.length; i++) {
    const bv: string = normalizeBvid(rel[i].bvid, rel[i].aid);
    if (bv !== '' && bv !== curBv) {
      return i;
    }
  }
  return -1;
}

function clonePayloadBase(p: InAppPipPayload): InAppPipPayload {
  return {
    bvid: p.bvid,
    aid: p.aid,
    cid: p.cid,
    title: p.title,
    cover: p.cover,
    ownerName: p.ownerName,
    ownerMid: p.ownerMid,
    ownerFace: p.ownerFace,
    duration: p.duration,
    startMs: p.startMs,
    quality: p.quality,
    isLive: p.isLive,
    roomId: p.roomId,
    isBangumi: p.isBangumi,
    seasonId: p.seasonId,
    epId: p.epId,
    videoWidth: p.videoWidth,
    videoHeight: p.videoHeight,
    is360: p.is360,
    pages: p.pages !== undefined ? p.pages.slice() : undefined,
    seasonEpisodes: p.seasonEpisodes !== undefined ? p.seasonEpisodes.slice() : undefined,
    seasonTitle: p.seasonTitle,
    playlist: p.playlist !== undefined ? p.playlist.slice() : undefined,
    playlistIndex: p.playlistIndex,
    playlistTitle: p.playlistTitle,
    playlistKind: p.playlistKind,
    related: p.related !== undefined ? p.related.slice() : undefined,
    history: p.history !== undefined ? p.history.slice() : undefined,
    playLoopMode: p.playLoopMode,
    localFilePath: p.localFilePath,
    preferOffline: p.preferOffline,
    offlineQualityLabel: p.offlineQualityLabel
  };
}

/**
 * 解析当前小窗媒体所处的连播队列层级、上下集可用态、角标文案与标题展示。
 * 优先级严格对齐 PlayerPage：外部播放列表 > 分 P > 合集/系列/番剧 > 单视频相关推荐/历史。
 */
export function resolvePipQueueStatus(p: InAppPipPayload | undefined): PipQueueStatus {
  if (p === undefined) {
    return {
      kind: 'none',
      hasPrev: false,
      hasNext: false,
      currentIndex: -1,
      totalCount: 0,
      indexLabel: '',
      displayTitle: ''
    };
  }
  if (p.isLive === true) {
    return {
      kind: 'none',
      hasPrev: false,
      hasNext: false,
      currentIndex: -1,
      totalCount: 0,
      indexLabel: '',
      displayTitle: p.title !== '' ? p.title : '直播小窗'
    };
  }

  const wrapLoop: boolean = shouldWrapLoopNavigation(p.playLoopMode);

  // 1. 外部播放队列（稍后再看 / 收藏夹 / 离线文件夹）
  if (p.playlist !== undefined && p.playlist.length > 1) {
    const idx: number = findPlaylistIndex(p);
    return {
      kind: 'playlist',
      hasPrev: idx > 0 || (idx >= 0 && wrapLoop),
      hasNext: (idx >= 0 && idx + 1 < p.playlist.length) || (idx >= 0 && wrapLoop),
      currentIndex: idx,
      totalCount: p.playlist.length,
      indexLabel: String(idx + 1) + '/' + String(p.playlist.length),
      displayTitle: p.title
    };
  }

  const hasSeasonEpsForStatus: boolean = p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1;
  const seasonIdxForStatus: number = hasSeasonEpsForStatus ? findSeasonEpisodeIndex(p) : -1;
  const inActiveSeasonForStatus: boolean = hasSeasonEpsForStatus && seasonIdxForStatus >= 0 &&
    p.seasonEpisodes !== undefined && seasonIdxForStatus < p.seasonEpisodes.length;

  // 2. 分 P 选集
  if (p.isBangumi !== true && p.pages !== undefined && p.pages.length > 1) {
    const idx: number = findPartIndex(p);
    const pt: VideoPagePart = p.pages[idx >= 0 ? idx : 0];
    const pNum: number = pt.page > 0 ? pt.page : (idx + 1);
    const pPrefix: string = 'P' + String(pNum);
    const title: string = pt.part !== '' && pt.part !== p.title
      ? (pPrefix + ' ' + pt.part + ' · ' + p.title)
      : (pPrefix + ' · ' + p.title);
    const canPrevSeason: boolean = inActiveSeasonForStatus && (seasonIdxForStatus > 0 || wrapLoop);
    const canNextSeason: boolean = inActiveSeasonForStatus && p.seasonEpisodes !== undefined &&
      (seasonIdxForStatus + 1 < p.seasonEpisodes.length || wrapLoop);
    return {
      kind: 'parts',
      hasPrev: idx > 0 || (idx >= 0 && (canPrevSeason || (!inActiveSeasonForStatus && wrapLoop))),
      hasNext: (idx >= 0 && idx + 1 < p.pages.length) || (idx >= 0 && (canNextSeason || (!inActiveSeasonForStatus && wrapLoop))),
      currentIndex: idx,
      totalCount: p.pages.length,
      indexLabel: pPrefix + '/' + String(p.pages.length),
      displayTitle: title
    };
  }

  // 3. 合集 / 系列 / 番剧正片
  if (p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1) {
    const idx: number = seasonIdxForStatus;
    return {
      kind: 'season',
      hasPrev: idx > 0 || (idx >= 0 && wrapLoop),
      hasNext: (idx >= 0 && idx + 1 < p.seasonEpisodes.length) || (idx >= 0 && wrapLoop),
      currentIndex: idx,
      totalCount: p.seasonEpisodes.length,
      indexLabel: String(idx + 1) + '/' + String(p.seasonEpisodes.length),
      displayTitle: p.title
    };
  }

  // 4. 普通单视频：相关推荐 + 小窗历史回退
  const hasPrevHist: boolean = p.history !== undefined && p.history.length > 0;
  const hasNextRel: boolean = findNextRelatedIndex(p) >= 0;
  return {
    kind: (hasPrevHist || hasNextRel) ? 'related' : 'none',
    hasPrev: hasPrevHist,
    hasNext: hasNextRel,
    currentIndex: -1,
    totalCount: 0,
    indexLabel: '',
    displayTitle: p.title
  };
}

/**
 * 在小窗内按方向（direction = -1 上一集 / +1 下一集）推进队列，返回新 payload 与提示文案。
 */
export function resolvePipEpisodeSwitch(
  p: InAppPipPayload | undefined,
  direction: number
): PipSwitchResult {
  if (p === undefined || p.isLive === true || direction === 0) {
    return { switched: false, nextPayload: null, toastText: '', needsDetailHydrate: false };
  }
  const step: number = direction > 0 ? 1 : -1;
  const wrapLoop: boolean = shouldWrapLoopNavigation(p.playLoopMode);

  // 1. 外部播放队列
  if (p.playlist !== undefined && p.playlist.length > 1) {
    const curIdx: number = findPlaylistIndex(p);
    let nextIdx: number = curIdx + step;
    if ((nextIdx < 0 || nextIdx >= p.playlist.length) && curIdx >= 0 && wrapLoop) {
      nextIdx = step > 0 ? 0 : (p.playlist.length - 1);
    }
    if (nextIdx < 0 || nextIdx >= p.playlist.length) {
      return {
        switched: false,
        nextPayload: null,
        toastText: step < 0 ? '已经是列表第 1 项了' : '已经是列表最后一项了',
        needsDetailHydrate: false
      };
    }
    const item: VideoCardItem = p.playlist[nextIdx];
    const nextBv: string = normalizeBvid(item.bvid, item.aid);
    const nextAid: number = resolveAid(nextBv, item.aid);
    const next: InAppPipPayload = {
      bvid: nextBv,
      aid: nextAid,
      cid: item.cid,
      title: item.title,
      cover: item.cover,
      ownerName: item.ownerName,
      ownerMid: item.ownerMid,
      ownerFace: item.ownerFace,
      duration: item.duration,
      startMs: 0,
      quality: p.quality,
      isLive: false,
      roomId: 0,
      isBangumi: false,
      seasonId: 0,
      epId: item.epId ?? 0,
      videoWidth: item.width,
      videoHeight: item.height,
      is360: false,
      playlist: p.playlist.slice(),
      playlistIndex: nextIdx,
      playlistTitle: p.playlistTitle,
      playlistKind: p.playlistKind,
      playLoopMode: p.playLoopMode,
      localFilePath: item.localFilePath,
      preferOffline: item.preferOffline === true ? true : p.preferOffline,
      offlineQualityLabel: item.offlineQualityLabel
    };
    return {
      switched: true,
      nextPayload: next,
      toastText: (step > 0 ? '下一项：' : '上一项：') + item.title,
      needsDetailHydrate: item.cid <= 0
    };
  }

  const hasSeasonEpsForStep: boolean = p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1;
  const curSeasonIdxForStep: number = hasSeasonEpsForStep ? findSeasonEpisodeIndex(p) : -1;
  const inActiveSeasonForStep: boolean = hasSeasonEpsForStep && curSeasonIdxForStep >= 0 &&
    p.seasonEpisodes !== undefined && curSeasonIdxForStep < p.seasonEpisodes.length;

  // 2. 分 P 选集
  if (p.isBangumi !== true && p.pages !== undefined && p.pages.length > 1) {
    const curIdx: number = findPartIndex(p);
    let nextIdx: number = curIdx + step;
    if ((nextIdx < 0 || nextIdx >= p.pages.length) && curIdx >= 0 && !inActiveSeasonForStep && wrapLoop) {
      nextIdx = step > 0 ? 0 : (p.pages.length - 1);
    }
    if (nextIdx >= 0 && nextIdx < p.pages.length) {
      const pt: VideoPagePart = p.pages[nextIdx];
      const next: InAppPipPayload = clonePayloadBase(p);
      next.cid = pt.cid;
      next.duration = pt.duration > 0 ? pt.duration : p.duration;
      next.startMs = 0;
      next.localFilePath = undefined;
      const pNum: number = pt.page > 0 ? pt.page : (nextIdx + 1);
      return {
        switched: true,
        nextPayload: next,
        toastText: (step > 0 ? '下一P：P' : '上一P：P') + String(pNum) + (pt.part !== '' ? (' ' + pt.part) : ''),
        needsDetailHydrate: false
      };
    }
    if (!inActiveSeasonForStep) {
      return {
        switched: false,
        nextPayload: null,
        toastText: step < 0 ? '已经是第 1 P 了' : '已经是最后一 P 了',
        needsDetailHydrate: false
      };
    }
  }

  // 3. 合集 / 系列 / 番剧正片
  if (p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1) {
    const curIdx: number = curSeasonIdxForStep;
    let nextIdx: number = curIdx + step;
    if ((nextIdx < 0 || nextIdx >= p.seasonEpisodes.length) && curIdx >= 0 && wrapLoop) {
      nextIdx = step > 0 ? 0 : (p.seasonEpisodes.length - 1);
    }
    if (nextIdx < 0 || nextIdx >= p.seasonEpisodes.length) {
      return {
        switched: false,
        nextPayload: null,
        toastText: step < 0 ? '已经是第 1 集了' : '已经是最后一集了',
        needsDetailHydrate: false
      };
    }
    const ep: VideoSeasonEpisode = p.seasonEpisodes[nextIdx];
    const nextBv: string = normalizeBvid(ep.bvid, ep.aid);
    const nextAid: number = resolveAid(nextBv, ep.aid);
    const next: InAppPipPayload = {
      bvid: nextBv,
      aid: nextAid,
      cid: ep.cid,
      title: ep.title !== '' ? ep.title : p.title,
      cover: ep.cover !== '' ? ep.cover : p.cover,
      ownerName: p.ownerName,
      ownerMid: p.ownerMid,
      ownerFace: p.ownerFace,
      duration: ep.duration > 0 ? ep.duration : p.duration,
      startMs: 0,
      quality: p.quality,
      isLive: false,
      roomId: 0,
      isBangumi: p.isBangumi,
      seasonId: p.seasonId,
      epId: ep.epId !== undefined ? ep.epId : 0,
      videoWidth: p.videoWidth,
      videoHeight: p.videoHeight,
      is360: false,
      seasonEpisodes: p.seasonEpisodes.slice(),
      seasonTitle: p.seasonTitle,
      playLoopMode: p.playLoopMode
    };
    return {
      switched: true,
      nextPayload: next,
      toastText: (step > 0 ? '下一集：' : '上一集：') + next.title,
      needsDetailHydrate: ep.cid <= 0
    };
  }

  // 4. 普通单视频：下一条走相关推荐，上一条走历史回退
  if (step > 0) {
    const relIdx: number = findNextRelatedIndex(p);
    if (relIdx < 0 || p.related === undefined) {
      return {
        switched: false,
        nextPayload: null,
        toastText: '暂无下一集可切换',
        needsDetailHydrate: false
      };
    }
    const item: VideoCardItem = p.related[relIdx];
    const nextBv: string = normalizeBvid(item.bvid, item.aid);
    const nextAid: number = resolveAid(nextBv, item.aid);
    const nextHist: VideoCardItem[] = p.history !== undefined ? p.history.slice() : [];
    const curBv: string = normalizeBvid(p.bvid, p.aid);
    if (curBv !== '') {
      nextHist.push(payloadToCardSnapshot(p));
      if (nextHist.length > 20) {
        nextHist.shift();
      }
    }
    const nextRel: VideoCardItem[] = [];
    for (let i = 0; i < p.related.length; i++) {
      if (i !== relIdx) {
        nextRel.push(p.related[i]);
      }
    }
    const next: InAppPipPayload = {
      bvid: nextBv,
      aid: nextAid,
      cid: item.cid,
      title: item.title,
      cover: item.cover,
      ownerName: item.ownerName,
      ownerMid: item.ownerMid,
      ownerFace: item.ownerFace,
      duration: item.duration,
      startMs: 0,
      quality: p.quality,
      isLive: false,
      roomId: 0,
      isBangumi: false,
      seasonId: 0,
      epId: 0,
      videoWidth: item.width,
      videoHeight: item.height,
      is360: false,
      related: nextRel,
      history: nextHist,
      playLoopMode: p.playLoopMode
    };
    return {
      switched: true,
      nextPayload: next,
      toastText: '下一个视频：' + item.title,
      needsDetailHydrate: true
    };
  }

  // step < 0: 历史回退
  if (p.history !== undefined && p.history.length > 0) {
    const nextHist: VideoCardItem[] = p.history.slice();
    const prevItem: VideoCardItem | undefined = nextHist.pop();
    if (prevItem !== undefined) {
      const nextBv: string = normalizeBvid(prevItem.bvid, prevItem.aid);
      const nextAid: number = resolveAid(nextBv, prevItem.aid);
      const nextRel: VideoCardItem[] = p.related !== undefined ? p.related.slice() : [];
      const curBv: string = normalizeBvid(p.bvid, p.aid);
      if (curBv !== '') {
        let alreadyInRel: boolean = false;
        for (let i = 0; i < nextRel.length; i++) {
          if (normalizeBvid(nextRel[i].bvid, nextRel[i].aid) === curBv) {
            alreadyInRel = true;
            break;
          }
        }
        if (!alreadyInRel) {
          nextRel.unshift(payloadToCardSnapshot(p));
        }
      }
      const next: InAppPipPayload = {
        bvid: nextBv,
        aid: nextAid,
        cid: prevItem.cid,
        title: prevItem.title,
        cover: prevItem.cover,
        ownerName: prevItem.ownerName,
        ownerMid: prevItem.ownerMid,
        ownerFace: prevItem.ownerFace,
        duration: prevItem.duration,
        startMs: 0,
        quality: p.quality,
        isLive: false,
        roomId: 0,
        isBangumi: false,
        seasonId: 0,
        epId: 0,
        videoWidth: prevItem.width,
        videoHeight: prevItem.height,
        is360: false,
        related: nextRel,
        history: nextHist,
        playLoopMode: p.playLoopMode
      };
      return {
        switched: true,
        nextPayload: next,
        toastText: '返回上一视频：' + prevItem.title,
        needsDetailHydrate: prevItem.cid <= 0
      };
    }
  }

  return {
    switched: false,
    nextPayload: null,
    toastText: '已经是第一个视频了',
    needsDetailHydrate: false
  };
}

function pickAutoIndex(cur: number, len: number, mode: string, randomUnit?: number): number {
  if (len <= 1 || cur < 0 || cur >= len) {
    return -1;
  }
  if (mode === 'random') {
    const u: number = randomUnit !== undefined && Number.isFinite(randomUnit)
      ? Math.max(0, Math.min(0.999999, randomUnit))
      : Math.random();
    let r: number = Math.floor(u * len);
    if (r === cur) {
      r = (cur + 1) % len;
    }
    return r;
  }
  if (mode === 'list_loop') {
    return (cur + 1) % len;
  }
  const step: number = mode === 'reverse' ? -1 : 1;
  const next: number = cur + step;
  return next >= 0 && next < len ? next : -1;
}

/**
 * 小窗视频自然播完时的连播决策（与 PlayerPage.onCompleted 行为保持严格一致）：
 * - 外部队列 / 分 P / 合集在自身边界内收敛：顺序播放（list）与倒序连播（reverse）播完边界即停，绝不穿透至无关推荐；
 * - 列表循环（list_loop）在最后一项/最后一 P/最后一集播完后自动回绕至第 1 项循环播放；
 * - 仅非合集 / 非分 P / 非外部队列的普通单视频按 autoPlayNext 决定是否连播相关推荐。
 */
export function resolvePipAutoComplete(
  p: InAppPipPayload | undefined,
  autoPlayNext: boolean,
  randomUnit?: number
): PipAutoCompleteDecision {
  if (p === undefined || p.isLive === true) {
    return { action: 'stop', nextPayload: null, toastText: '', needsDetailHydrate: false };
  }
  const mode: string = normalizePlayLoopMode(p.playLoopMode);
  if (mode === 'single') {
    return { action: 'replay', nextPayload: null, toastText: '', needsDetailHydrate: false };
  }
  if (mode === 'pause') {
    return { action: 'stop', nextPayload: null, toastText: '', needsDetailHydrate: false };
  }

  // 1. 外部播放队列
  if (p.playlist !== undefined && p.playlist.length > 1) {
    const curIdx: number = findPlaylistIndex(p);
    if (curIdx >= 0 && curIdx < p.playlist.length) {
      const nextIdx: number = pickAutoIndex(curIdx, p.playlist.length, mode, randomUnit);
      if (nextIdx >= 0) {
        const item: VideoCardItem = p.playlist[nextIdx];
        const nextBv: string = normalizeBvid(item.bvid, item.aid);
        const nextAid: number = resolveAid(nextBv, item.aid);
        const next: InAppPipPayload = {
          bvid: nextBv,
          aid: nextAid,
          cid: item.cid,
          title: item.title,
          cover: item.cover,
          ownerName: item.ownerName,
          ownerMid: item.ownerMid,
          ownerFace: item.ownerFace,
          duration: item.duration,
          startMs: 0,
          quality: p.quality,
          isLive: false,
          roomId: 0,
          isBangumi: false,
          seasonId: 0,
          epId: 0,
          videoWidth: item.width,
          videoHeight: item.height,
          is360: false,
          playlist: p.playlist.slice(),
          playlistIndex: nextIdx,
          playlistTitle: p.playlistTitle,
          playlistKind: p.playlistKind,
          playLoopMode: mode
        };
        const prefix: string = mode === 'random'
          ? '随机连播'
          : (mode === 'list_loop' && nextIdx === 0 ? '列表循环：回到' : '自动连播');
        return {
          action: 'switch',
          nextPayload: next,
          toastText: prefix + '列表第 ' + String(nextIdx + 1) + ' 项',
          needsDetailHydrate: item.cid <= 0
        };
      }
      return {
        action: 'stop',
        nextPayload: null,
        toastText: resolveListBoundaryStopToast(mode, true, false, false, false),
        needsDetailHydrate: false
      };
    }
  }

  const hasSeasonEps: boolean = p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1;
  const curSeasonIdx: number = hasSeasonEps ? findSeasonEpisodeIndex(p) : -1;
  const inActiveSeason: boolean = hasSeasonEps && curSeasonIdx >= 0 && p.seasonEpisodes !== undefined && curSeasonIdx < p.seasonEpisodes.length;

  // 2. 分 P
  if (p.isBangumi !== true && p.pages !== undefined && p.pages.length > 1) {
    const curIdx: number = findPartIndex(p);
    if (curIdx >= 0 && curIdx < p.pages.length) {
      if (inActiveSeason && mode === 'list_loop' && p.seasonEpisodes !== undefined) {
        if (curIdx + 1 < p.pages.length) {
          const ptNext: VideoPagePart = p.pages[curIdx + 1];
          const nextP: InAppPipPayload = clonePayloadBase(p);
          nextP.cid = ptNext.cid;
          nextP.duration = ptNext.duration > 0 ? ptNext.duration : p.duration;
          nextP.startMs = 0;
          const pNumNext: number = ptNext.page > 0 ? ptNext.page : (curIdx + 2);
          return {
            action: 'switch',
            nextPayload: nextP,
            toastText: '自动连播 P' + String(pNumNext),
            needsDetailHydrate: false
          };
        }
        const wrapEpIdx: number = (curSeasonIdx + 1) % p.seasonEpisodes.length;
        const wrapEp: VideoSeasonEpisode = p.seasonEpisodes[wrapEpIdx];
        const wrapBv: string = normalizeBvid(wrapEp.bvid, wrapEp.aid);
        const wrapAid: number = resolveAid(wrapBv, wrapEp.aid);
        const nextSeasonPayload: InAppPipPayload = {
          bvid: wrapBv,
          aid: wrapAid,
          cid: wrapEp.cid,
          title: wrapEp.title !== '' ? wrapEp.title : p.title,
          cover: wrapEp.cover !== '' ? wrapEp.cover : p.cover,
          ownerName: p.ownerName,
          ownerMid: p.ownerMid,
          ownerFace: p.ownerFace,
          duration: wrapEp.duration > 0 ? wrapEp.duration : p.duration,
          startMs: 0,
          quality: p.quality,
          isLive: false,
          roomId: 0,
          isBangumi: p.isBangumi,
          seasonId: p.seasonId,
          epId: wrapEp.epId !== undefined ? wrapEp.epId : 0,
          videoWidth: p.videoWidth,
          videoHeight: p.videoHeight,
          is360: false,
          seasonEpisodes: p.seasonEpisodes.slice(),
          seasonTitle: p.seasonTitle,
          playLoopMode: mode
        };
        return {
          action: 'switch',
          nextPayload: nextSeasonPayload,
          toastText: (wrapEpIdx === 0 ? '列表循环：' : '自动连播：') + nextSeasonPayload.title,
          needsDetailHydrate: wrapEp.cid <= 0
        };
      }
      const nextIdx: number = pickAutoIndex(curIdx, p.pages.length, mode, randomUnit);
      if (nextIdx >= 0) {
        const pt: VideoPagePart = p.pages[nextIdx];
        const next: InAppPipPayload = clonePayloadBase(p);
        next.cid = pt.cid;
        next.duration = pt.duration > 0 ? pt.duration : p.duration;
        next.startMs = 0;
        const pNum: number = pt.page > 0 ? pt.page : (nextIdx + 1);
        const prefix: string = mode === 'random'
          ? '随机连播'
          : (mode === 'list_loop' && nextIdx === 0 ? '列表循环：回到' : '自动连播');
        return {
          action: 'switch',
          nextPayload: next,
          toastText: prefix + ' P' + String(pNum),
          needsDetailHydrate: false
        };
      }
      if (!inActiveSeason) {
        return {
          action: 'stop',
          nextPayload: null,
          toastText: resolveListBoundaryStopToast(mode, false, true, false, false),
          needsDetailHydrate: false
        };
      }
    }
  }

  // 3. 合集 / 番剧
  if (inActiveSeason && p.seasonEpisodes !== undefined) {
    const nextIdx: number = pickAutoIndex(curSeasonIdx, p.seasonEpisodes.length, mode, randomUnit);
    if (nextIdx >= 0) {
      const ep: VideoSeasonEpisode = p.seasonEpisodes[nextIdx];
      const nextBv: string = normalizeBvid(ep.bvid, ep.aid);
      const nextAid: number = resolveAid(nextBv, ep.aid);
      const next: InAppPipPayload = {
        bvid: nextBv,
        aid: nextAid,
        cid: ep.cid,
        title: ep.title !== '' ? ep.title : p.title,
        cover: ep.cover !== '' ? ep.cover : p.cover,
        ownerName: p.ownerName,
        ownerMid: p.ownerMid,
        ownerFace: p.ownerFace,
        duration: ep.duration > 0 ? ep.duration : p.duration,
        startMs: 0,
        quality: p.quality,
        isLive: false,
        roomId: 0,
        isBangumi: p.isBangumi,
        seasonId: p.seasonId,
        epId: ep.epId !== undefined ? ep.epId : 0,
        videoWidth: p.videoWidth,
        videoHeight: p.videoHeight,
        is360: false,
        seasonEpisodes: p.seasonEpisodes.slice(),
        seasonTitle: p.seasonTitle,
        playLoopMode: mode
      };
      const prefix: string = mode === 'random'
        ? '随机连播：'
        : (mode === 'list_loop' && nextIdx === 0 ? '列表循环：' : '自动连播：');
      return {
        action: 'switch',
        nextPayload: next,
        toastText: prefix + next.title,
        needsDetailHydrate: ep.cid <= 0
      };
    }
    return {
      action: 'stop',
      nextPayload: null,
      toastText: resolveListBoundaryStopToast(mode, false, false, true, p.isBangumi === true),
      needsDetailHydrate: false
    };
  }

  // 4. 非合集单视频相关推荐自动连播
  if (autoPlayNext) {
    const relRes: PipSwitchResult = resolvePipEpisodeSwitch(p, 1);
    if (relRes.switched && relRes.nextPayload !== null) {
      return {
        action: 'switch',
        nextPayload: relRes.nextPayload,
        toastText: '自动连播：' + relRes.nextPayload.title,
        needsDetailHydrate: relRes.needsDetailHydrate
      };
    }
  }

  return { action: 'stop', nextPayload: null, toastText: '', needsDetailHydrate: false };
}

/**
 * 将异步拉取到的 VideoDetailModel 回填至小窗 payload（补齐 cid、时长、封面、分P/合集元数据），
 * 同时严守外部播放列表与合集上下文优先级，不覆盖已有队列。
 */
export function mergeDetailIntoPipPayload(p: InAppPipPayload, detail: VideoDetailModel): InAppPipPayload {
  const next: InAppPipPayload = clonePayloadBase(p);
  if (detail.bvid !== '') {
    next.bvid = detail.bvid;
  }
  if (detail.aid > 0) {
    next.aid = detail.aid;
  }
  if (next.cid <= 0 && detail.cid > 0) {
    next.cid = detail.cid;
  }
  if (next.title === '' && detail.title !== '') {
    next.title = detail.title;
  }
  if (next.cover === '' && detail.cover !== '') {
    next.cover = detail.cover;
  }
  if (next.ownerName === '' && detail.ownerName !== '') {
    next.ownerName = detail.ownerName;
  }
  if (next.ownerMid <= 0 && detail.ownerMid > 0) {
    next.ownerMid = detail.ownerMid;
  }
  if (next.ownerFace === '' && detail.ownerFace !== '') {
    next.ownerFace = detail.ownerFace;
  }
  if (detail.duration > 0 && next.duration <= 0) {
    next.duration = detail.duration;
  }
  if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
    next.videoWidth = detail.width;
    next.videoHeight = detail.height;
  }
  if (detail.isBangumi === true) {
    next.isBangumi = true;
    if ((next.seasonId ?? 0) <= 0 && (detail.seasonId ?? 0) > 0) {
      next.seasonId = detail.seasonId;
    }
    if ((next.epId ?? 0) <= 0 && (detail.epId ?? 0) > 0) {
      next.epId = detail.epId;
    }
  }
  const hasExternalPlaylist: boolean = next.playlist !== undefined && next.playlist.length > 1;
  const hasSeasonEps: boolean = next.seasonEpisodes !== undefined && next.seasonEpisodes.length > 1;
  if (!hasExternalPlaylist && !hasSeasonEps) {
    if (detail.isBangumi !== true && detail.pages.length > 1 && (next.pages === undefined || next.pages.length <= 1)) {
      next.pages = detail.pages.slice();
    }
    if (detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 1) {
      next.seasonEpisodes = detail.seasonEpisodes.slice();
      next.seasonTitle = detail.seasonTitle;
    }
  }
  return next;
}

/**
 * 为展开回完整播放页计算当前分 P 的 1-based pageIndex（非分 P 视频返回 undefined）。
 */
export function resolvePipExpandPageIndex(p: InAppPipPayload): number | undefined {
  if (p.isBangumi === true || p.pages === undefined || p.pages.length <= 1) {
    return undefined;
  }
  const idx: number = findPartIndex(p);
  if (idx < 0 || idx >= p.pages.length) {
    return undefined;
  }
  const pt: VideoPagePart = p.pages[idx];
  return pt.page > 0 ? pt.page : (idx + 1);
}

export interface PipKeepScreenOnInput {
  keepScreenOnEnabled?: boolean;
  hasPayload: boolean;
  appBackgrounded: boolean;
  systemPipActive: boolean;
  expanding: boolean;
  isPlaying: boolean;
  isBuffering: boolean;
}

/**
 * 应用内悬浮小窗屏幕常亮策略：
 * - 跟随「播放时保持屏幕常亮」全局开关，仅在前台小窗播放或缓冲时申请常亮；
 * - 暂停、关闭、展开回主播放页、接管进系统画中画或应用退后台时立刻释放，杜绝异常常亮耗电。
 */
export function pipShouldKeepScreenOn(input: PipKeepScreenOnInput): boolean {
  if (input.keepScreenOnEnabled === false || !input.hasPayload || input.appBackgrounded ||
    input.systemPipActive || input.expanding) {
    return false;
  }
  return input.isPlaying || input.isBuffering;
}

export type PipCloseReason = 'manual_close' | 'expand_to_player' | 'external_close';
export type PipCloseAction = 'animate_fade_out' | 'instant_unmount';

/**
 * 判定应用内小窗关闭动效策略：
 * - 展开还原回完整播放页（expand_to_player）或外部路由强制收拢（external_close）时返回 'instant_unmount'，
 *   配合 `TransitionEffect.IDENTITY` 退出即刻卸载旧 XComponent 与双 Tabs 玻璃层，
 *   杜绝 120ms 退场缩放动画与目标播放页 120Hz 推入动画双层叠加合成及中段 Surface 销毁掉帧；
 * - 仅在用户主动点关闭键（manual_close）且未开启减弱动效时播放 120ms 柔和淡出缩放。
 */
export function resolvePipCloseAction(reason: PipCloseReason, reduceMotion: boolean): PipCloseAction {
  if (reason === 'manual_close' && !reduceMotion) {
    return 'animate_fade_out';
  }
  return 'instant_unmount';
}

/**
 * 判定小窗无缝展开移交至完整播放页时，是否对屏幕常亮/广色域引用计数令牌启用短暂交接宽限期，
 * 使目标播放页先登记自身令牌后再释放小窗令牌，消除 `false -> true` 窗口属性往返 Binder IPC 抖动。
 */
export function shouldUsePipExpandTokenGrace(seamlessAdopted: boolean, wasActive: boolean): boolean {
  return seamlessAdopted && wasActive;
}
