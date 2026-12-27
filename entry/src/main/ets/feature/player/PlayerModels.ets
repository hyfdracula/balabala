import { batteryInfo } from '@kit.BasicServicesKit';
import { SegmentOption } from '../../common/SlidingSegment';
import { Tokens } from '../../common/Tokens';
import {
  CommentItem,
  SubtitleCue,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy
} from '../../common/Types';
import { bvToAv } from '../../core/net/Md5';
import { CompactNetworkKind } from '../../core/net/NetUtil';
import { AppSettings } from '../../core/storage/PrefsStore';
import {
  PLAY_LOOP_MODES_ALL,
  PlayerAutoNextCandidate,
  normalizePlayLoopMode,
  playLoopModeHintText
} from './PlayerAutoNextRules';
import { PlayerCommentHistorySnapshot } from './PlayerCommentHistoryCache';
import { findSubtitleCueTextAtSec } from './PlayerSubtitleRules';

export { PlayerAutoNextCandidate, normalizePlayLoopMode, playLoopModeHintText };

export interface CompactBatteryStatus {
  available: boolean;
  soc: number;
  charging: boolean;
}

export const SPEED_LIST: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];
export const LONG_SLIDE_SPEEDS: number[] = [0.5, 1.0, 1.25, 1.5, 2.0, 3.0];
export const ASPECT_MODES: string[] = ['fit', 'fill', 'stretch', '16:9', '4:3', '1:1'];
export const LOOP_MODES: string[] = PLAY_LOOP_MODES_ALL.slice();
export const AUTO_ROTATE_MODES: string[] = ['off', 'system', 'gravity'];
export const PROGRESS_BAR_MODES: string[] = ['always', 'controls_only', 'hidden'];
export const FULLSCREEN_CLOCK_MODES: string[] = ['off', 'controls_only', 'always'];
export const SLEEP_MINUTES: number[] = [0, -1, 15, 30, 60, 120];
export const VIDEO_SCALE_MIN: number = 0.25;
export const VIDEO_SCALE_MAX: number = 4.0;
export const VIDEO_SCALE_SNAP_EPS: number = 0.05;
export const VIDEO_SCALE_PRESETS: number[] = [0.25, 0.5, 0.75, 1.0, 1.5, 2.0, 4.0];
export const MAX_VIDEO_HISTORY_DEPTH: number = 50;

export const AI_SUB_TABS: SegmentOption[] = [
  { id: 'summary', label: 'AI 总结' },
  { id: 'chat', label: 'AI 字幕问答' }
];

export const COMMENT_SORT_TABS: SegmentOption[] = [
  { id: '3', label: '按热度' },
  { id: '2', label: '按时间' }
];

export const EMPTY_COMMENT_ITEM: CommentItem = {
  rpid: '',
  oid: '',
  type: 1,
  mid: 0,
  uname: '',
  avatar: '',
  level: 0,
  content: '',
  likeCount: 0,
  replyCount: 0,
  isLiked: false,
  ctime: 0,
  location: '',
  isTop: false,
  isUpOwner: false,
  subReplies: []
};

export interface PlayerHistoryEntry {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  duration: number;
  viewCount: number;
  danmakuCount: number;
  likeCount: number;
  pubdate: number;
  tname: string;
  resumeMs: number;
  videoWidth: number;
  videoHeight: number;
  is360: boolean;
  isBangumi: boolean;
  seasonId: number;
  epId: number;
  playlistIdx: number;
  activeTab: string;
  dualRightTab?: string;
  introScrollY?: number;
  relatedScrollY?: number;
  wasRootVideo: boolean;
  detailSnapshot: VideoDetailModel | null;
  relatedSnapshot: VideoCardItem[];
  commentSnapshot?: PlayerCommentHistorySnapshot | null;
  portraitStageShrunk?: boolean;
  localFilePath?: string;
  preferOffline?: boolean;
  offlineQualityLabel?: string;
}

export const MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS: number = 6;

/**
 * 捕获当前视频用于压入页内返回栈的有效相关推荐快照：
 * - 优先取当前已上屏的 `currentRelated`；
 * - 若页面尚在转场动画中、最新拉取或还原的推荐列表仍暂存在 `pendingRelated` 且与当前 `(bvid, sessionSeq)` 匹配，
 *   则直接接管该待提交快照，避免快切或连返丢弃相关推荐。
 */
export function resolveEffectiveRelatedSnapshot(
  currentRelated: VideoCardItem[],
  pendingRelated: VideoCardItem[] | null,
  pendingBvid: string,
  pendingSeq: number,
  currentBvid: string,
  currentSeq: number
): VideoCardItem[] {
  if (currentRelated.length > 0) {
    return currentRelated.slice();
  }
  if (pendingRelated !== null &&
    pendingRelated.length > 0 &&
    currentBvid !== '' &&
    pendingBvid === currentBvid &&
    pendingSeq === currentSeq) {
    return pendingRelated.slice();
  }
  return [];
}

/**
 * 捕获当前视频的有效详情快照：
 * - 若并发拉回的完整详情仍暂存在 `pendingDetail`（等待转场结束提交）且属于当前视频会话，优先保存该完整详情，
 *   避免退回上一视频时只留下缺失分P/合集/简介的占位详情。
 */
export function resolveEffectiveDetailSnapshot(
  currentDetail: VideoDetailModel | null,
  pendingDetail: VideoDetailModel | null,
  pendingSeq: number,
  currentBvid: string,
  currentSeq: number,
  isBangumi: boolean
): VideoDetailModel | null {
  if (pendingDetail !== null &&
    pendingSeq === currentSeq &&
    ((currentBvid !== '' && pendingDetail.bvid === currentBvid) || isBangumi)) {
    return pendingDetail;
  }
  if (currentDetail !== null &&
    ((currentBvid !== '' && currentDetail.bvid === currentBvid) || isBangumi)) {
    return currentDetail;
  }
  return null;
}

/**
 * 判断视频详情对象是否为接口返回的完整权威详情（而非 `buildStubDetailForCard` / `buildStubDetailForHistory` 构造的临时占位对象）：
 * - 真实 `/x/web-interface/view` 或番剧详情必然具备分 P 列表（`pages.length > 0`）、简介或投币/分享计数；
 * - 占位详情固定为 `pages=[]`、`desc=''`、`coinCount=0`、`shareCount=0`，严禁将其当成权威详情移交 StoryPage
 *   或写入 `PlayPreloadCache.putReady`，避免把评论/收藏计数锁死在 0。
 */
export function isAuthoritativeVideoDetail(detail: VideoDetailModel | null): boolean {
  if (detail === null) {
    return false;
  }
  return detail.pages.length > 0 ||
    detail.desc !== '' ||
    detail.coinCount > 0 ||
    detail.shareCount > 0;
}

/**
 * 为 PlayerPage -> StoryPage 移交（一键「竖屏刷」与竖屏视频自动跳转）解析最佳可用权威详情：
 * - 依次检查局部刚拉回详情、Hero 期间暂存的 `pendingDetail` 与当前已提交的 `currentDetail`；
 * - 自动过滤临时占位详情（stub），防止把 `replyCount=0 / favoriteCount=0` 当成已验证值透传给 StoryPage。
 */
export function resolveStoryHandoffDetail(
  currentDetail: VideoDetailModel | null,
  pendingDetail: VideoDetailModel | null,
  pendingSeq: number,
  currentBvid: string,
  currentSeq: number,
  localDetail: VideoDetailModel | null = null
): VideoDetailModel | null {
  if (localDetail !== null &&
    (currentBvid === '' || localDetail.bvid === currentBvid) &&
    isAuthoritativeVideoDetail(localDetail)) {
    return localDetail;
  }
  const effective: VideoDetailModel | null = resolveEffectiveDetailSnapshot(
    currentDetail,
    pendingDetail,
    pendingSeq,
    currentBvid,
    currentSeq,
    false
  );
  return isAuthoritativeVideoDetail(effective) ? effective : null;
}

/**
 * 判断同一视频会话内排期次要加载（`clearPendingSecondaryLoads(false)`）时是否必须保留待提交的推荐列表：
 * - 切新视频/退出页面（`clearDeferredDetail === true`）始终清空；
 * - 同会话内（`clearDeferredDetail === false`）若 `pendingRelated` 属于当前 `(bvid, sessionSeq)` 且非空，
 *   严禁误清，防止历史返回或并发预取的相关推荐被清空后触发二次网络重拉。
 */
export function shouldPreservePendingRelatedOnSecondaryClear(
  clearDeferredDetail: boolean,
  pendingRelated: VideoCardItem[] | null,
  pendingBvid: string,
  pendingSeq: number,
  currentBvid: string,
  currentSeq: number
): boolean {
  if (clearDeferredDetail) {
    return false;
  }
  return pendingRelated !== null &&
    pendingRelated.length > 0 &&
    currentBvid !== '' &&
    pendingBvid === currentBvid &&
    pendingSeq === currentSeq;
}

/**
 * 判断次要加载阶段是否应跳过 `/x/web-interface/archive/related` 网络重拉：
 * - 当返回上一视频已还原 `relatedSnapshot`（无论已立即上屏还是尚处于同会话 `pendingRelated` 暂存态）时一律跳过重拉，
 *   彻底保留原推荐列表顺序与条目，避免二次请求、重排卡顿及想看的视频被刷新丢失。
 */
export function shouldSkipRelatedFetchOnSecondaryLoad(
  bvid: string,
  sessionSeq: number,
  restoredRelatedBvid: string,
  currentRelatedLen: number,
  pendingRelated: VideoCardItem[] | null,
  pendingBvid: string,
  pendingSeq: number
): boolean {
  if (bvid === '') {
    return false;
  }
  if (restoredRelatedBvid === bvid && currentRelatedLen > 0) {
    return true;
  }
  if (pendingRelated !== null &&
    pendingRelated.length > 0 &&
    pendingBvid === bvid &&
    pendingSeq === sessionSeq) {
    return true;
  }
  return false;
}

/** 计算返回上一视频时是否可恢复列表滚动位置（仅在快照完整且偏移有效时恢复，裁剪/空快照安全回顶） */
export function resolveHistoryScrollRestoreY(
  savedY: number | undefined,
  hasRestoredSnapshot: boolean
): number {
  if (!hasRestoredSnapshot || savedY === undefined || !Number.isFinite(savedY) || savedY <= 0) {
    return 0;
  }
  return savedY;
}

/**
 * 裁剪页内视频浏览返回栈深层条目的重型详情与相关推荐快照，仅保留栈顶最近 N 条以兼顾瞬时返回与有界旧生代内存：
 * - 较早的历史条目仍完整保留 bvid/aid/cid/标题/封面/播放进度等轻量字段，退回深层历史时按需重拉即可。
 */
export function pruneVideoHistorySnapshots(
  stack: PlayerHistoryEntry[],
  keepHeavyCount: number = MAX_HEAVY_VIDEO_HISTORY_SNAPSHOTS
): number {
  const safeKeep: number = Math.max(0, Math.floor(keepHeavyCount));
  const pruneUntil: number = stack.length - safeKeep;
  if (pruneUntil <= 0) {
    return 0;
  }
  let pruned: number = 0;
  for (let i = 0; i < pruneUntil; i++) {
    const entry: PlayerHistoryEntry = stack[i];
    const hasCommentSnap: boolean = entry.commentSnapshot !== undefined && entry.commentSnapshot !== null;
    if (entry.detailSnapshot !== null || entry.relatedSnapshot.length > 0 || hasCommentSnap) {
      entry.detailSnapshot = null;
      entry.relatedSnapshot = [];
      entry.commentSnapshot = null;
      pruned += 1;
    }
  }
  return pruned;
}

export function buildPlayerPanelTabs(cfg: AppSettings, isBangumi: boolean = false): SegmentOption[] {
  const out: SegmentOption[] = [{ id: 'intro', label: '简介' }];
  const hideComments: boolean = isBangumi ? cfg.hideBangumiComments : cfg.hideVideoComments;
  const order: string[] = cfg.infoPanelTabs;
  for (let i = 0; i < order.length; i++) {
    const id: string = order[i];
    if (id === 'comments') {
      if (!hideComments) {
        out.push({ id: 'comments', label: '评论' });
      }
    } else if (id === 'related') {
      out.push({ id: 'related', label: '推荐' });
    } else if (id === 'ai') {
      if (cfg.aiSummaryOn) {
        out.push({ id: 'ai', label: 'AI 总结' });
      }
    }
  }
  return out;
}

export function formatVideoScale(scale: number): string {
  const clamped: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, scale));
  if (Math.abs(clamped - 1.0) <= 0.005) {
    return '1.0x';
  }
  if (clamped < 1.0) {
    return clamped.toFixed(2) + 'x';
  }
  return clamped.toFixed(1) + 'x';
}

export function aspectLabelOf(mode: string): string {
  if (mode === 'fill') {
    return '裁剪填充';
  }
  if (mode === 'stretch') {
    return '拉伸铺满';
  }
  if (mode === '16:9' || mode === '4:3' || mode === '1:1') {
    return mode;
  }
  return '默认适应';
}

export function loopModeLabel(mode: string): string {
  if (mode === 'single') {
    return '单集循环';
  }
  if (mode === 'list') {
    return '顺序播放';
  }
  if (mode === 'list_loop') {
    return '列表循环';
  }
  if (mode === 'reverse') {
    return '倒序连播';
  }
  if (mode === 'random') {
    return '随机连播';
  }
  return '播完暂停';
}

export function sleepLabelOf(min: number): string {
  if (min === 0) {
    return '不开启';
  }
  if (min === -1) {
    return '播完本集';
  }
  return min + ' 分钟';
}

export function dmDotColor(hex: string): string {
  const clean: string = hex.trim().toUpperCase();
  if (clean === '' || clean === '#FFFFFF' || clean === '#FFFFFFFF') {
    return Tokens.accent;
  }
  return clean;
}

export function findCueTextAtSec(cues: SubtitleCue[], sec: number): string {
  return findSubtitleCueTextAtSec(cues, sec);
}

export function formatSubStamp(sec: number, comma: boolean): string {
  const totalMs: number = Math.max(0, Math.round(sec * 1000));
  const h: number = Math.floor(totalMs / 3600000);
  const m: number = Math.floor((totalMs % 3600000) / 60000);
  const s: number = Math.floor((totalMs % 60000) / 1000);
  const ms: number = totalMs % 1000;
  const p2 = (n: number): string => n < 10 ? ('0' + n) : String(n);
  const p3 = (n: number): string => n < 10 ? ('00' + n) : (n < 100 ? ('0' + n) : String(n));
  return p2(h) + ':' + p2(m) + ':' + p2(s) + (comma ? ',' : '.') + p3(ms);
}

export function pickNextIndex(cur: number, len: number, mode: string): number {
  if (len <= 1 || cur < 0 || cur >= len) {
    return -1;
  }
  if (mode === 'random') {
    let r: number = Math.floor(Math.random() * len);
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

export function isLongCommentText(text: string): boolean {
  if (text.length > 160) {
    return true;
  }
  let nl: number = 0;
  for (let i = 0; i < text.length; i++) {
    if (text.charCodeAt(i) === 10) {
      nl += 1;
      if (nl >= 5) {
        return true;
      }
    }
  }
  return false;
}

export function sampleHighEnergyBars(he: VideoHighEnergy | null, durationSec: number, barCount: number = 72): number[] {
  if (he === null || he.events.length === 0 || barCount <= 1) {
    return [];
  }
  const events: number[] = he.events;
  const len: number = events.length;
  const stepSec: number = Number.isFinite(he.stepSec) && he.stepSec > 0 ? he.stepSec : 0;
  const rawBars: number[] = [];

  const pbpSpanSec: number = stepSec * len;
  const useTimeAxis: boolean = durationSec > 0 && stepSec > 0 && pbpSpanSec >= durationSec * 0.72;

  if (useTimeAxis) {
    const isGaussian: boolean = he.source === 'gaussian';
    for (let b = 0; b < barCount; b++) {
      const tMid: number = (b / (barCount - 1)) * durationSec;
      const tStart: number = Math.max(0, ((b - 0.5) / (barCount - 1)) * durationSec);
      const tEnd: number = Math.min(durationSec, ((b + 0.5) / (barCount - 1)) * durationSec);
      let sampleVal: number = 0;

      if (isGaussian) {
        const u: number = Math.max(0, Math.min(len - 1, (tMid / stepSec) - 0.5));
        const i0: number = Math.floor(u);
        const i1: number = Math.min(len - 1, i0 + 1);
        const frac: number = u - i0;
        const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
        const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
        sampleVal = v0 * (1 - frac) + v1 * frac;
      } else {
        const uMid: number = Math.max(0, Math.min(len - 1, tMid / stepSec));
        const i0: number = Math.floor(uMid);
        const i1: number = Math.min(len - 1, i0 + 1);
        const frac: number = uMid - i0;
        const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
        const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
        const interpVal: number = v0 * (1 - frac) + v1 * frac;

        const iMin: number = Math.max(0, Math.floor(tStart / stepSec));
        const iMax: number = Math.min(len - 1, Math.ceil(tEnd / stepSec));
        let sum: number = 0;
        let cnt: number = 0;
        for (let i = iMin; i <= iMax; i++) {
          const rv: number = Number.isFinite(events[i]) ? Math.max(0, events[i]) : 0;
          sum += rv;
          cnt += 1;
        }
        const avgVal: number = cnt > 0 ? (sum / cnt) : interpVal;
        sampleVal = interpVal * 0.5 + avgVal * 0.5;
      }
      rawBars.push(sampleVal);
    }
  } else {
    for (let b = 0; b < barCount; b++) {
      const u: number = len > 1 ? (b / (barCount - 1)) * (len - 1) : 0;
      const i0: number = Math.floor(u);
      const i1: number = Math.min(len - 1, i0 + 1);
      const frac: number = u - i0;
      const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
      const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
      rawBars.push(v0 * (1 - frac) + v1 * frac);
    }
  }

  let minV: number = rawBars[0];
  let maxV: number = rawBars[0];
  for (let i = 1; i < rawBars.length; i++) {
    if (rawBars[i] < minV) {
      minV = rawBars[i];
    }
    if (rawBars[i] > maxV) {
      maxV = rawBars[i];
    }
  }
  if (maxV <= 0) {
    return [];
  }
  const sorted: number[] = rawBars.slice().sort((a: number, b: number) => a - b);
  const p96Idx: number = Math.min(sorted.length - 1, Math.floor(sorted.length * 0.96));
  const p96: number = sorted[p96Idx];
  const floorV: number = minV * 0.85;
  const ceilV: number = (p96 - floorV) > 1e-6 ? p96 : maxV;
  const spanV: number = ceilV - floorV;

  const shaped: number[] = [];
  for (let i = 0; i < rawBars.length; i++) {
    const linear: number = spanV > 1e-6
      ? Math.max(0, Math.min(1, (rawBars[i] - floorV) / spanV))
      : (rawBars[i] > 0 ? 0.35 : 0);
    shaped.push(Math.pow(linear, 0.72));
  }

  const smoothed: number[] = [];
  for (let i = 0; i < shaped.length; i++) {
    const prev: number = i > 0 ? shaped[i - 1] : shaped[i];
    const curr: number = shaped[i];
    const next: number = i + 1 < shaped.length ? shaped[i + 1] : shaped[i];
    smoothed.push(Math.max(0, Math.min(1, prev * 0.22 + curr * 0.56 + next * 0.22)));
  }
  return smoothed;
}

export function buildStubDetailForCard(item: VideoCardItem, targetBvid: string): VideoDetailModel {
  return {
    bvid: targetBvid,
    aid: item.aid > 0 ? Math.floor(item.aid) : bvToAv(targetBvid),
    cid: item.cid,
    title: item.title,
    desc: '',
    cover: item.cover,
    duration: item.duration,
    pubdate: item.pubdate,
    tname: item.tname,
    tid: item.tid,
    ownerMid: item.ownerMid,
    ownerName: item.ownerName,
    ownerFace: item.ownerFace,
    viewCount: item.viewCount,
    danmakuCount: item.danmakuCount,
    replyCount: item.replyCount !== undefined && Number.isFinite(item.replyCount) && item.replyCount > 0
      ? Math.floor(item.replyCount)
      : 0,
    favoriteCount: item.favoriteCount !== undefined && Number.isFinite(item.favoriteCount) && item.favoriteCount > 0
      ? Math.floor(item.favoriteCount)
      : 0,
    coinCount: 0,
    shareCount: 0,
    likeCount: item.likeCount,
    pages: [],
    width: item.width,
    height: item.height,
    is360: item.is360,
    argueMsg: item.argueMsg,
    argueLink: item.argueLink,
    isAigc: item.isAigc
  };
}

export function buildStubDetailForHistory(entry: PlayerHistoryEntry): VideoDetailModel {
  if (entry.detailSnapshot !== null) {
    return entry.detailSnapshot;
  }
  return {
    bvid: entry.bvid,
    aid: entry.aid,
    cid: entry.cid,
    title: entry.title,
    desc: '',
    cover: entry.cover,
    duration: entry.duration,
    pubdate: entry.pubdate,
    tname: entry.tname,
    ownerMid: entry.ownerMid,
    ownerName: entry.ownerName,
    ownerFace: entry.ownerFace,
    viewCount: entry.viewCount,
    danmakuCount: entry.danmakuCount,
    replyCount: 0,
    favoriteCount: 0,
    coinCount: 0,
    shareCount: 0,
    likeCount: entry.likeCount,
    pages: [],
    width: entry.videoWidth,
    height: entry.videoHeight,
    isBangumi: entry.isBangumi,
    seasonId: entry.seasonId > 0 ? entry.seasonId : undefined,
    is360: entry.is360
  };
}

export function resolveAutoRotateMode(cfg: AppSettings): string {
  if (!cfg.autoRotatePlayer) {
    return 'off';
  }
  return cfg.autoRotateIgnoreSysLock ? 'gravity' : 'system';
}

export function autoRotateModeLabel(mode: string): string {
  if (mode === 'off') {
    return '关闭';
  }
  if (mode === 'gravity') {
    return '重力感应（无视系统锁）';
  }
  return '跟随系统旋转';
}

export function resolveProgressBarMode(cfg: AppSettings): string {
  if (cfg.hidePlayerProgressBar) {
    return 'hidden';
  }
  return cfg.hiddenBottomProgress ? 'always' : 'controls_only';
}

export function progressBarModeLabel(mode: string): string {
  if (mode === 'hidden') {
    return '完全隐藏';
  }
  if (mode === 'controls_only') {
    return '仅控条显示';
  }
  return '常显底条';
}

export function normalizeFullscreenClockMode(mode: string): string {
  if (mode === 'controls_only' || mode === 'always') {
    return mode;
  }
  return 'off';
}

export function fullscreenClockModeLabel(mode: string): string {
  if (mode === 'controls_only') {
    return '仅控条显示';
  }
  if (mode === 'always') {
    return '全屏常驻';
  }
  return '关闭';
}

export function formatNowClockText(): string {
  const d: Date = new Date();
  const hh: number = d.getHours();
  const mm: number = d.getMinutes();
  return (hh < 10 ? ('0' + hh) : String(hh)) + ':' + (mm < 10 ? ('0' + mm) : String(mm));
}

export function fullscreenStatusItemsSummary(showTime: boolean, showBattery: boolean, showNetwork: boolean): string {
  const parts: string[] = [];
  if (showTime) {
    parts.push('时间');
  }
  if (showBattery) {
    parts.push('电量');
  }
  if (showNetwork) {
    parts.push('网络');
  }
  if (parts.length === 0) {
    return '时间';
  }
  return parts.join('+');
}

export function readCompactBatteryStatus(): CompactBatteryStatus {
  if (!canIUse('SystemCapability.PowerManager.BatteryManager.Core')) {
    return { available: false, soc: -1, charging: false };
  }
  try {
    const rawSoc: number = Number(batteryInfo.batterySOC);
    const present: boolean = batteryInfo.isBatteryPresent;
    const validSoc: boolean = Number.isFinite(rawSoc) && rawSoc >= 0 && rawSoc <= 100 && (present || rawSoc > 0);
    if (!validSoc) {
      return { available: false, soc: -1, charging: false };
    }
    const status: batteryInfo.BatteryChargeState = batteryInfo.chargingStatus;
    const charging: boolean = status === batteryInfo.BatteryChargeState.ENABLE;
    return {
      available: true,
      soc: Math.round(rawSoc),
      charging: charging
    };
  } catch (_e) {
    return { available: false, soc: -1, charging: false };
  }
}

export function batterySymbolOf(available: boolean, soc: number, charging: boolean): Resource {
  if (!available) {
    return $r('sys.symbol.battery');
  }
  if (charging) {
    return $r('sys.symbol.battery_bolt');
  }
  if (soc >= 95) {
    return $r('sys.symbol.battery_100percent');
  }
  if (soc >= 85) {
    return $r('sys.symbol.battery_90percent');
  }
  if (soc >= 75) {
    return $r('sys.symbol.battery_80percent');
  }
  if (soc >= 65) {
    return $r('sys.symbol.battery_70percent');
  }
  if (soc >= 55) {
    return $r('sys.symbol.battery_60percent');
  }
  if (soc >= 45) {
    return $r('sys.symbol.battery_50percent');
  }
  if (soc >= 35) {
    return $r('sys.symbol.battery_40percent');
  }
  if (soc >= 25) {
    return $r('sys.symbol.battery_30percent');
  }
  if (soc >= 15) {
    return $r('sys.symbol.battery_20percent');
  }
  if (soc >= 8) {
    return $r('sys.symbol.battery_10percent');
  }
  return $r('sys.symbol.battery_5percent');
}

export function networkSymbolOf(kind: CompactNetworkKind): Resource {
  if (kind === 'wifi') {
    return $r('sys.symbol.wifi');
  }
  if (kind === 'cellular') {
    return $r('sys.symbol.signal');
  }
  if (kind === 'ethernet') {
    return $r('sys.symbol.link');
  }
  if (kind === 'vpn') {
    return $r('sys.symbol.vpn_key');
  }
  if (kind === 'none') {
    return $r('sys.symbol.wifi_slash');
  }
  return $r('sys.symbol.wifi');
}
