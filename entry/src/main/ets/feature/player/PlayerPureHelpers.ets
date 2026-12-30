import { fileIo } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroRectVp } from '../../common/HeroTransition';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import {
  AccountProfile,
  CommentItem,
  DanmakuItem,
  PlayerRouteParam,
  PlayStreamBundle,
  SubtitleCue,
  VideoDetailModel,
  VideoStreamTrack,
  VideoViewPoint
} from '../../common/Types';
import { AsrAudioSourceCandidate, isSpecialAsrAudioTrack } from '../../core/api/AsrAudioPolicy';
import { cloneCommentWithReplyDelta } from '../../core/comment/CommentThreadHelpers';
import { BiliHttp } from '../../core/net/BiliHttp';
import { NetUtil } from '../../core/net/NetUtil';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { ASPECT_MODES, formatSubStamp, formatVideoScale } from './PlayerModels';
import { playerResolveSlideSeekSpanMs } from './PlayerGestureEngine';
import { DOLBY_VISION_MODE_UNLOCK_ALL } from '../../core/player/DolbyVisionPolicy';
import { computeVideoRenderBox, VideoRenderBox } from '../../core/player/PlaybackTransport';
import { resolveFullscreenDesiredQuality } from './PlayerQualitySwitchRules';

export const IDLE_SHEET_OPTS: SheetOptions = {
  preferType: SheetType.BOTTOM,
  dragBar: false,
  showClose: false
};

export interface FlyerTransform {
  scaleX: number;
  scaleY: number;
  tx: number;
  ty: number;
  radius: number;
  fit: ImageFit;
}

export interface PlayerHeroStageRectInput {
  winW: number;
  winH: number;
  topInset: number;
  isWideSplit: boolean;
  splitStageW: number;
  portraitStageH: number;
}

/**
 * 计算卡片一镜到底飞入/飞出 PlayerPage 时封面在窗口坐标系下的目标矩形（单位：vp）：
 * - 宽屏左右分栏（PC / 2in1 / 平板 / 三折叠）：严格对齐居中 16:9 播放框（含超宽短窗横向收束），
 *   与首帧前封面占位及实播 XComponent 画面坐标保持完全一致；
 * - 竖屏堆叠布局：紧贴状态栏黑衬下方完整顶部舞台。
 */
export function playerComputeHeroStageRect(input: PlayerHeroStageRectInput): HeroRectVp {
  const safeW: number = input.winW > 100 ? input.winW : 390;
  const safeH: number = input.winH > 100 ? input.winH : 844;
  if (input.isWideSplit) {
    const splitW: number = input.splitStageW > 100 ? Math.min(safeW, input.splitStageW) : Math.round(safeW * 0.675);
    const fitBox: VideoRenderBox = computeVideoRenderBox(splitW, safeH, 16, 9, 'fit');
    return {
      left: Math.round((splitW - fitBox.w) * 0.5),
      top: Math.round((safeH - fitBox.h) * 0.5),
      width: fitBox.w,
      height: fitBox.h
    };
  }
  const stageH: number = input.portraitStageH > 60 ? input.portraitStageH : Math.round(safeW * 9 / 16);
  return {
    left: 0,
    top: input.topInset,
    width: safeW,
    height: stageH
  };
}

export interface StageCoverLayoutInput {
  stageW: number;
  stageH: number;
  isFullscreen: boolean;
  isWideSplit: boolean;
  isPortraitSplit: boolean;
  isPortraitStageExpanded: boolean;
  /** 竖屏半屏拖拽/弹簧纯 GPU 合成期间同步维持 Contain，杜绝合成期整高 Cover 放大、提交瞬间硬切 Contain（#778） */
  isPortraitExpandCompositing?: boolean;
  heroPopTargetPip: boolean;
  isBangumi: boolean;
  hasHeroSource: boolean;
  heroSrcWidth: number;
  heroSrcHeight: number;
}

export interface StageCoverLayout {
  useBoxSize: boolean;
  width: number;
  height: number;
  fit: ImageFit;
}

/**
 * 计算播放舞台首帧前封面占位的尺寸约束与填充方式（全形态单一真源）：
 * - PC / 2in1 / 平板 / 三折叠横屏左右分栏：左侧舞台为全高近方容器，严禁对整高容器返回 ImageFit.Cover
 *   （否则一镜到底期间与落定首帧会在背景渲染全高放大预览图，随后切换 Contain 或出首帧时闪黑）；
 *   有卡片一镜到底来源时锚定至与 heroFly 及 16:9 视频画面一致的居中 16:9 框内实现零跳变交接，
 *   无一镜到底来源时退回全舞台 ImageFit.Contain 完整居中显示；
 * - 全屏 / 竖屏分栏 / 竖屏下拉放大 / 缩回小窗：一律使用全舞台 ImageFit.Contain；
 * - 直板/折叠竖屏常规顶部舞台：仅当舞台本身接近 16:9（[1.35, 2.08]）且来源为非番剧横向卡片时启用 Cover。
 */
export function playerResolveStageCoverLayout(input: StageCoverLayoutInput): StageCoverLayout {
  const safeW: number = input.stageW > 100 ? input.stageW : 390;
  const safeH: number = input.stageH > 60 ? input.stageH : 220;
  if (input.heroPopTargetPip || input.isPortraitSplit || input.isPortraitStageExpanded || input.isPortraitExpandCompositing === true) {
    return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Contain };
  }
  if (input.isFullscreen) {
    return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Contain };
  }
  if (input.isWideSplit) {
    if (input.hasHeroSource) {
      const fitBox: VideoRenderBox = computeVideoRenderBox(safeW, safeH, 16, 9, 'fit');
      const isLandscapeCard: boolean = !input.isBangumi && input.heroSrcWidth > input.heroSrcHeight * 1.08;
      return {
        useBoxSize: true,
        width: fitBox.w,
        height: fitBox.h,
        fit: isLandscapeCard ? ImageFit.Cover : ImageFit.Contain
      };
    }
    return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Contain };
  }
  if (!input.isBangumi && (!input.hasHeroSource || input.heroSrcWidth > input.heroSrcHeight * 1.08)) {
    const stageAspect: number = safeW / safeH;
    if (stageAspect >= 1.35 && stageAspect <= 2.08) {
      if (input.hasHeroSource && input.heroSrcWidth > 0 && input.heroSrcHeight > 0) {
        const srcAspect: number = input.heroSrcWidth / input.heroSrcHeight;
        const ratioDiff: number = Math.max(srcAspect / stageAspect, stageAspect / srcAspect);
        if (ratioDiff > 1.65) {
          return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Contain };
        }
      }
      return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Cover };
    }
  }
  return { useBoxSize: false, width: safeW, height: safeH, fit: ImageFit.Contain };
}

/**
 * 直播间首帧前房间封面填充策略（与点播舞台封面共守宽屏分栏/全屏禁止整高 Cover 铁律）：
 * - PC / 2in1 / 平板 / 三折叠横屏左右分栏及全屏态一律使用 ImageFit.Contain，杜绝全高放大封面在首帧就绪瞬间闪黑跳变；
 * - 非全屏竖向堆叠常规 16:9 舞台（宽高比 [1.35, 2.08]）保留 ImageFit.Cover，超宽或近方自适应舞台退回 ImageFit.Contain。
 */
export function playerResolveLiveStageCoverFit(
  stageW: number,
  stageH: number,
  isFullscreen: boolean,
  isWideSplit: boolean
): ImageFit {
  if (isFullscreen || isWideSplit) {
    return ImageFit.Contain;
  }
  const safeW: number = stageW > 100 ? stageW : 390;
  const safeH: number = stageH > 60 ? stageH : 220;
  const aspect: number = safeW / safeH;
  if (aspect >= 1.35 && aspect <= 2.08) {
    return ImageFit.Cover;
  }
  return ImageFit.Contain;
}

/** 独立共享封面飞行层（一镜到底进退场或推荐视频飞升）在途时隐藏舞台底层静态封面，保持挂载预解码且杜绝背景双影错位 */
export function playerShouldHideStageCoverForFlyer(heroFlyActive: boolean, switchFlyActive: boolean): boolean {
  return heroFlyActive || switchFlyActive;
}

export function playerComputeFlyerTransform(
  srcRect: HeroRectVp,
  srcRadiusVp: number,
  dstRect: HeroRectVp,
  forceContain: boolean = false
): FlyerTransform {
  const dstW: number = Math.max(1, dstRect.width);
  const dstH: number = Math.max(1, dstRect.height);
  const rawSx: number = srcRect.width / dstW;
  const rawSy: number = srcRect.height / dstH;
  const srcAspect: number = srcRect.width / Math.max(1, srcRect.height);
  const dstAspect: number = dstW / dstH;
  const ratioDiff: number = Math.max(srcAspect / Math.max(0.05, dstAspect), dstAspect / Math.max(0.05, srcAspect));
  if (!forceContain && ratioDiff <= 1.48) {
    const sx: number = Math.max(0.08, Math.min(1.8, rawSx));
    const sy: number = Math.max(0.08, Math.min(1.8, rawSy));
    const minS: number = Math.max(0.12, Math.min(sx, sy));
    return {
      scaleX: sx,
      scaleY: sy,
      tx: srcRect.left,
      ty: srcRect.top,
      radius: Math.min(56, Math.max(0, srcRadiusVp / minS)),
      fit: ImageFit.Cover
    };
  }
  const uScale: number = Math.max(0.08, Math.min(1.8, Math.min(rawSx, rawSy)));
  return {
    scaleX: uScale,
    scaleY: uScale,
    tx: srcRect.left + (srcRect.width - dstW * uScale) * 0.5,
    ty: srcRect.top + (srcRect.height - dstH * uScale) * 0.5,
    radius: Math.min(56, Math.max(0, srcRadiusVp / Math.max(0.12, uScale))),
    fit: ImageFit.Contain
  };
}

export function playerScalePresetLabel(preset: number): string {
  if (Math.abs(preset - 0.5) < 0.005) {
    return '0.5x';
  }
  return formatVideoScale(preset);
}

export function playerComputeSlideSeekDeltaMs(
  offsetX: number,
  seekPanStartOffsetX: number,
  durationMs: number,
  stageW: number,
  rangeCfg: string
): number {
  if (durationMs <= 0) {
    return 0;
  }
  const dx: number = offsetX - seekPanStartOffsetX;
  if (dx === 0) {
    return 0;
  }
  const refW: number = Math.max(520, stageW);
  const spanMs: number = playerResolveSlideSeekSpanMs(durationMs, rangeCfg);
  const absU: number = Math.abs(dx) / refW;
  const curvedU: number = 0.48 * absU + 0.52 * absU * Math.min(1.0, absU);
  return (dx >= 0 ? 1 : -1) * curvedU * spanMs;
}

export function playerResolveDefaultAspectMode(isPortrait: boolean): string {
  const cfg: AppSettings = PrefsStore.settings();
  const raw: string = isPortrait ? cfg.portraitAspectRatio : cfg.landscapeAspectRatio;
  return ASPECT_MODES.indexOf(raw) >= 0 ? raw : 'fit';
}

export function playerExportSubtitles(
  subtitleCues: SubtitleCue[],
  currentBvid: string,
  currentCid: number,
  fmt: 'srt' | 'vtt'
): void {
  if (subtitleCues.length === 0) {
    Toast.info('当前视频暂无已加载的字幕可导出');
    return;
  }
  const lines: string[] = [];
  if (fmt === 'vtt') {
    lines.push('WEBVTT');
    lines.push('');
  }
  for (let i = 0; i < subtitleCues.length; i++) {
    const c: SubtitleCue = subtitleCues[i];
    if (fmt === 'srt') {
      lines.push(String(i + 1));
    }
    lines.push(formatSubStamp(c.fromSec, fmt === 'srt') + ' --> ' + formatSubStamp(c.toSec, fmt === 'srt'));
    lines.push(c.content);
    lines.push('');
  }
  const text: string = lines.join('\n');
  const ctx = AppCtx.abilityOrNull();
  if (ctx !== null) {
    try {
      const dir: string = ctx.filesDir + '/subtitles';
      try {
        fileIo.mkdirSync(dir);
      } catch (_e) {
      }
      const path: string = dir + '/' + currentBvid + '_' + currentCid + '.' + fmt;
      const fd = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, text);
      fileIo.closeSync(fd.fd);
    } catch (_e) {
    }
  }
  Format.copyText(text);
  Haptics.success();
  Toast.ok('已保存并复制 ' + fmt.toUpperCase() + ' 字幕（共 ' + subtitleCues.length + ' 条）');
}

export function playerChapterIndexAtMs(viewPoints: VideoViewPoint[], ms: number): number {
  if (viewPoints.length === 0) {
    return -1;
  }
  const sec: number = Math.max(0, ms / 1000);
  let fallbackIdx: number = -1;
  for (let i = 0; i < viewPoints.length; i++) {
    const vp: VideoViewPoint = viewPoints[i];
    if (sec >= vp.fromSec && (vp.toSec > vp.fromSec ? sec < vp.toSec : sec <= vp.toSec)) {
      return i;
    }
    if (sec >= vp.fromSec) {
      fallbackIdx = i;
    }
  }
  if (fallbackIdx >= 0) {
    return fallbackIdx;
  }
  return sec < viewPoints[0].fromSec ? -1 : (viewPoints.length - 1);
}

export function playerBuildSponsorConfigSig(cfg: AppSettings): string {
  if (!cfg.sponsorBlockOn) {
    return 'off';
  }
  return cfg.sponsorBlockServer + '|' + JSON.stringify(cfg.sponsorActions);
}

export function playerMergeDanmakuItems(existing: DanmakuItem[], incoming: DanmakuItem[]): DanmakuItem[] {
  if (incoming.length === 0) {
    return existing;
  }
  if (existing.length === 0) {
    const copy: DanmakuItem[] = incoming.slice();
    copy.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
    return copy;
  }
  const seen: Set<string> = new Set<string>();
  const merged: DanmakuItem[] = [];
  for (let i = 0; i < existing.length; i++) {
    const it: DanmakuItem = existing[i];
    if (it.id !== '') {
      seen.add(it.id);
    }
    merged.push(it);
  }
  for (let i = 0; i < incoming.length; i++) {
    const it: DanmakuItem = incoming[i];
    if (it.id !== '' && seen.has(it.id)) {
      continue;
    }
    if (it.id !== '') {
      seen.add(it.id);
    }
    merged.push(it);
  }
  merged.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
  return merged;
}

export function playerResolveFullscreenTargetQuality(rawQn: number, cfg: AppSettings): number {
  return resolveFullscreenDesiredQuality(
    rawQn,
    cfg.hdrPlayEnabled,
    SafeArea.isDisplayDolbyVisionSupported(),
    SafeArea.isDisplayHdrSupported(),
    NetUtil.isCellular(),
    cfg.smoothPriority,
    cfg.dolbyVisionMode === DOLBY_VISION_MODE_UNLOCK_ALL
  );
}

export function playerResolveCurrentUserMid(): number {
  const cookieMid: number = BiliHttp.cookieMid();
  if (cookieMid > 0) {
    return cookieMid;
  }
  const cached: AccountProfile | null = PrefsStore.loadCachedProfile();
  if (cached !== null && cached.isLogin && cached.mid > 0) {
    return cached.mid;
  }
  return 0;
}

export function playerCloneCommentWithVote(
  cur: CommentItem,
  nextLike: boolean,
  nextDislike: boolean,
  nextLikeCount: number
): CommentItem {
  return {
    rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
    avatar: cur.avatar, level: cur.level, content: cur.content,
    likeCount: nextLikeCount,
    replyCount: cur.replyCount, isLiked: nextLike, isDisliked: nextDislike, ctime: cur.ctime,
    location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
    subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images, jumpLinks: cur.jumpLinks,
    upLiked: cur.upLiked, upReplied: cur.upReplied,
    isCharged: cur.isCharged, chargedDesc: cur.chargedDesc,
    sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
    aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit,
    rootRpid: cur.rootRpid, parentRpid: cur.parentRpid, dialogRpid: cur.dialogRpid
  };
}

export function playerCloneCommentWithReplyDelta(
  cur: CommentItem,
  delta: number,
  removeSubRpid: string = '',
  markUpReplied: boolean = false,
  appendSubPreview?: CommentItem | null
): CommentItem {
  if (appendSubPreview !== undefined && appendSubPreview !== null) {
    return cloneCommentWithReplyDelta(cur, delta, removeSubRpid, markUpReplied, appendSubPreview);
  }
  return cloneCommentWithReplyDelta(cur, delta, removeSubRpid, markUpReplied);
}

function estimateAsrTrackSortBitrate(tr: VideoStreamTrack): number {
  if (tr.bandwidth > 0) {
    return tr.bandwidth;
  }
  if (tr.id === 30216) {
    return 64000;
  }
  if (tr.id === 30232) {
    return 132000;
  }
  if (tr.id === 30280) {
    return 192000;
  }
  if (tr.id === 30250) {
    return 384000;
  }
  if (tr.id === 30251) {
    return 960000;
  }
  return 99999999;
}

export function playerPickAsrAudioCandidates(stream: PlayStreamBundle | null): AsrAudioSourceCandidate[] {
  if (stream === null) {
    return [];
  }
  const candidates: AsrAudioSourceCandidate[] = [];
  const seenUrls: string[] = [];
  const appendTrack = (tr: VideoStreamTrack): void => {
    const bw: number = tr.bandwidth > 0 ? tr.bandwidth : (tr.id === 30216 ? 64000 : (tr.id === 30232 ? 132000 : (tr.id === 30280 ? 192000 : 0)));
    if (tr.baseUrl !== '' && seenUrls.indexOf(tr.baseUrl) < 0) {
      seenUrls.push(tr.baseUrl);
      candidates.push({ url: tr.baseUrl, trackId: tr.id, bandwidthBps: bw, codecs: tr.codecs });
    }
    for (let j = 0; j < tr.backupUrls.length; j++) {
      const bu: string = tr.backupUrls[j];
      if (bu !== '' && seenUrls.indexOf(bu) < 0) {
        seenUrls.push(bu);
        candidates.push({ url: bu, trackId: tr.id, bandwidthBps: bw, codecs: tr.codecs });
      }
    }
  };
  if (stream.dashAudios.length > 0) {
    const standardTracks: VideoStreamTrack[] = [];
    const fallbackTracks: VideoStreamTrack[] = [];
    for (let i = 0; i < stream.dashAudios.length; i++) {
      const tr: VideoStreamTrack = stream.dashAudios[i];
      if (!isSpecialAsrAudioTrack(tr.id, tr.codecs)) {
        standardTracks.push(tr);
      } else {
        fallbackTracks.push(tr);
      }
    }
    const sortByLowest = (a: VideoStreamTrack, b: VideoStreamTrack): number => {
      const ba: number = estimateAsrTrackSortBitrate(a);
      const bb: number = estimateAsrTrackSortBitrate(b);
      if (ba !== bb) {
        return ba - bb;
      }
      return a.id - b.id;
    };
    standardTracks.sort(sortByLowest);
    fallbackTracks.sort(sortByLowest);
    for (let i = 0; i < standardTracks.length; i++) {
      appendTrack(standardTracks[i]);
    }
    for (let i = 0; i < fallbackTracks.length; i++) {
      appendTrack(fallbackTracks[i]);
    }
  }
  if (candidates.length === 0 && stream.durlFallbackUrl !== '') {
    candidates.push({
      url: stream.durlFallbackUrl,
      trackId: 0,
      bandwidthBps: 0,
      codecs: 'mp4_durl'
    });
  }
  return candidates;
}

export function playerPickAsrAudioUrls(stream: PlayStreamBundle | null): string[] {
  const candidates: AsrAudioSourceCandidate[] = playerPickAsrAudioCandidates(stream);
  const urls: string[] = [];
  for (let i = 0; i < candidates.length; i++) {
    urls.push(candidates[i].url);
  }
  return urls;
}

export interface CommentTimestampJumpPlan {
  valid: boolean;
  clampedSec: number;
  targetMs: number;
  shouldExpandCollapsed: boolean;
  shouldShowControls: boolean;
  shouldBypassNetworkHold: boolean;
  shouldSeekCast: boolean;
  shouldResumePlayback: boolean;
  toastText: string;
}

/**
 * 纯逻辑计算评论/AI/章节时间节点空降执行计划：
 * - 统一处理直播禁跳、负值/NaN 防护、总时长夹紧、折叠展开、控制栏呼出、
 *   投屏转发、省流/流量待确认直启，以及暂停/完播/就绪态空降后自动续播（避免鸿蒙 AVPlayer 暂停态 seek 画面停在旧帧）。
 */
export function playerPlanCommentTimestampJump(
  ts: number,
  label: string,
  isLive: boolean,
  durationMs: number,
  videoCollapsed: boolean,
  screenLocked: boolean,
  hasNetworkHold: boolean,
  castActive: boolean,
  playerState: string,
  toastPrefix: string = '已空降至 '
): CommentTimestampJumpPlan {
  if (isLive || !Number.isFinite(ts) || ts < 0) {
    return {
      valid: false,
      clampedSec: 0,
      targetMs: 0,
      shouldExpandCollapsed: false,
      shouldShowControls: false,
      shouldBypassNetworkHold: false,
      shouldSeekCast: false,
      shouldResumePlayback: false,
      toastText: ''
    };
  }
  const safeSec: number = Math.max(0, Math.floor(ts));
  const maxSec: number = durationMs > 0 ? Math.floor(durationMs / 1000) : 0;
  const clampedSec: number = maxSec > 0 ? Math.min(safeSec, maxSec) : safeSec;
  const cleanLabel: string = label.trim();
  const suffix: string = cleanLabel !== '' ? (' · ' + cleanLabel) : '';
  const shouldResume: boolean = !hasNetworkHold && !castActive &&
    (playerState === 'paused' || playerState === 'completed' || playerState === 'prepared');
  const prefix: string = toastPrefix !== '' ? toastPrefix : '已空降至 ';
  return {
    valid: true,
    clampedSec: clampedSec,
    targetMs: clampedSec * 1000,
    shouldExpandCollapsed: videoCollapsed,
    shouldShowControls: !screenLocked,
    shouldBypassNetworkHold: hasNetworkHold && !castActive,
    shouldSeekCast: castActive,
    shouldResumePlayback: shouldResume,
    toastText: prefix + Format.duration(clampedSec) + suffix
  };
}

export interface PlayerOwnerProfileSnapshot {
  mid: number;
  name: string;
  face: string;
}

/**
 * 统一解析当前播放视频的 UP 主资料（供简介头栏展示与点击进个人主页共享）：
 * - 详情已匹配当前视频且 ownerMid 有效时优先采用详情字段，缺失的昵称/头像自动回退至同视频路由入参；
 * - 详情未返回或详情未携带有效 ownerMid 时，安全回退至同视频路由入参，避免首屏或弱网阶段点击 UP 主头像/ID 静默失效。
 */
export function resolvePlayerOwnerProfile(
  currentAid: number,
  currentBvid: string,
  detail: VideoDetailModel | null,
  param: PlayerRouteParam
): PlayerOwnerProfileSnapshot {
  const sameVideo = (aid: number, bvid: string): boolean => {
    if (currentBvid !== '' && bvid !== '') {
      return bvid === currentBvid;
    }
    if (currentAid > 0 && aid > 0) {
      return aid === currentAid;
    }
    return true;
  };
  const detailMatches: boolean = detail !== null && sameVideo(detail.aid, detail.bvid);
  const paramMatches: boolean = sameVideo(param.aid, param.bvid);

  let mid: number = 0;
  if (detailMatches && detail !== null && detail.ownerMid > 0) {
    mid = Math.floor(detail.ownerMid);
  } else if (paramMatches && param.ownerMid > 0) {
    mid = Math.floor(param.ownerMid);
  } else if (detail !== null && detail.ownerMid > 0) {
    mid = Math.floor(detail.ownerMid);
  }

  let name: string = '';
  if (detailMatches && detail !== null && detail.ownerName !== '') {
    name = detail.ownerName;
  } else if (paramMatches && param.ownerName !== '') {
    name = param.ownerName;
  } else if (detail !== null && detail.ownerName !== '') {
    name = detail.ownerName;
  }

  let face: string = '';
  if (detailMatches && detail !== null && detail.ownerFace !== '') {
    face = detail.ownerFace;
  } else if (paramMatches && param.ownerFace !== '') {
    face = param.ownerFace;
  } else if (detail !== null && detail.ownerFace !== '') {
    face = detail.ownerFace;
  }

  return { mid: mid, name: name, face: face };
}

export interface PlayerSessionIdentity {
  kind: 'video' | 'bangumi';
  bvid: string;
  cid: number;
  epId: number;
}

export interface PlayerSessionSpeedPolicyInput {
  adoptingLive: boolean;
  isContentSwitch: boolean;
  speedResetPerVideo: boolean;
  currentSpeed: number;
  speedLockedBySlide: boolean;
}

export interface PlayerSessionSpeedPolicyOutcome {
  shouldResetSpeed: boolean;
  shouldClearSpeedLock: boolean;
  nextSpeed: number;
}

/**
 * 判定本次加载会话是否属于「切换视频 / 分 P / 合集选集 / 番剧剧集 / 外部播单」：
 * - prev 为 null（首次进入播放页）一律返回 false，确保不误杀用户配置的默认播放倍速（defaultPlaybackSpeed）；
 * - 同视频重试/网络确认放行/首播 cid 尚未补全时返回 false，避免异常重试意外重置倍速；
 * - bvid、cid（双侧有效且不等）、epId（双侧有效且不等）或点播/番剧类型变化时返回 true。
 */
export function isPlayerSessionContentSwitch(
  prev: PlayerSessionIdentity | null,
  next: PlayerSessionIdentity
): boolean {
  if (prev === null) {
    return false;
  }
  if (prev.kind !== next.kind) {
    return true;
  }
  if (next.kind === 'bangumi') {
    if (prev.epId > 0 && next.epId > 0 && prev.epId !== next.epId) {
      return true;
    }
    if (prev.bvid !== '' && next.bvid !== '' && prev.bvid !== next.bvid) {
      return true;
    }
    if (prev.cid > 0 && next.cid > 0 && prev.cid !== next.cid) {
      return true;
    }
    return false;
  }
  if (prev.bvid !== '' && next.bvid !== '' && prev.bvid !== next.bvid) {
    return true;
  }
  if (prev.cid > 0 && next.cid > 0 && prev.cid !== next.cid) {
    return true;
  }
  return false;
}

/**
 * 统一决策切换视频/分 P/选集/番剧剧集/播单时的倍速与倍速锁定状态动作：
 * - 应用内小窗无缝接管（adoptingLive）或非切换重载（首播/重试）一律保持当前倍速；
 * - 真正切集且开启「切换视频重置倍速为 1.0x」（speedResetPerVideo=true）时，
 *   同步清除倍速锁定态并将倍速复位为 1.0x（确保 UI、弹幕、底层 AVPlayer 三端严格一致）；
 * - 真正切集且关闭「切换视频重置倍速为 1.0x」（speedResetPerVideo=false）时，
 *   完整保留当前倍速与锁定态（与 StoryPage 行为一致），避免出现“界面与实际脱节”或锁态无故丢失。
 */
export function resolvePlayerSessionSpeedPolicy(
  input: PlayerSessionSpeedPolicyInput
): PlayerSessionSpeedPolicyOutcome {
  const safeSpeed: number = Number.isFinite(input.currentSpeed) && input.currentSpeed > 0
    ? input.currentSpeed
    : 1.0;
  if (input.adoptingLive || !input.isContentSwitch) {
    return {
      shouldResetSpeed: false,
      shouldClearSpeedLock: false,
      nextSpeed: safeSpeed
    };
  }
  if (input.speedResetPerVideo) {
    const needReset: boolean = Math.abs(safeSpeed - 1.0) > 0.01;
    return {
      shouldResetSpeed: needReset,
      shouldClearSpeedLock: needReset || input.speedLockedBySlide,
      nextSpeed: 1.0
    };
  }
  return {
    shouldResetSpeed: false,
    shouldClearSpeedLock: false,
    nextSpeed: safeSpeed
  };
}
