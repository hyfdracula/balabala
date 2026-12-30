import { matchAnyPattern } from '../filter/HomeFilterEngine';
import { AppSettings } from '../storage/PrefsStore';
import { resolveEffectiveDanmakuFontScale } from './DanmakuFontScaleRules';

/**
 * 播放页与竖屏连刷 Story 共享的弹幕样式/屏蔽/合并配置快照：
 * - 将原散落在 `PlayerPage.ets`（30 个 `@State`）与 `StoryPage.ets`（23 个 `@State`）的弹幕配置彻底统一；
 * - 通过整包替换 `@State dmPrefs` 保证 ArkUI V1 100% 触发子组件 `@Prop` 刷新，消除双端配置漏同步与拷贝分叉。
 */
export interface DanmakuPrefsSnapshot {
  opacity: number;
  fontScale: number;
  storyFontScale: number;
  area: number;
  speed: number;
  lineHeight: number;
  strokeStyle: string;
  strokeWidth: number;
  fontWeight: string;
  fontFamily: string;
  topMargin: number;
  avoidTopControls: boolean;
  density: string;
  minWeight: number;
  adaptiveSize: boolean;
  uniformWhite: boolean;
  bottomAvoidSub: boolean;
  liveShowUser: boolean;
  liveArea: number;
  liveChatFontSize: number;
  liveShowMedal: boolean;
  liveShowScBanner: boolean;
  blockScroll: boolean;
  blockTop: boolean;
  blockBottom: boolean;
  blockColor: boolean;
  mergeDup: boolean;
  mergeScaleOn: boolean;
  mergeThreshold: number;
  mergeRate: number;
  blockedWords: string[];
  blockedHashes: string[];
}

export function danmakuPrefsFromSettings(cfg: AppSettings): DanmakuPrefsSnapshot {
  return {
    opacity: cfg.danmakuOpacity,
    fontScale: cfg.danmakuFontScale,
    storyFontScale: cfg.storyDanmakuFontScale,
    area: cfg.danmakuArea,
    speed: cfg.danmakuSpeed,
    lineHeight: cfg.danmakuLineHeight,
    strokeStyle: cfg.danmakuStrokeStyle,
    strokeWidth: cfg.danmakuStrokeWidth,
    fontWeight: cfg.danmakuFontWeight,
    fontFamily: cfg.danmakuFontFamily,
    topMargin: cfg.danmakuTopMargin,
    avoidTopControls: cfg.danmakuAvoidTopControls,
    density: cfg.danmakuDensity,
    minWeight: cfg.danmakuMinWeight,
    adaptiveSize: cfg.danmakuAdaptiveSize,
    uniformWhite: cfg.danmakuUniformWhite,
    bottomAvoidSub: cfg.danmakuBottomAvoidSub,
    liveShowUser: cfg.danmakuLiveShowUser,
    liveArea: cfg.danmakuLiveArea,
    liveChatFontSize: cfg.danmakuLiveChatFontSize,
    liveShowMedal: cfg.danmakuLiveShowMedal,
    liveShowScBanner: cfg.danmakuLiveShowScBanner,
    blockScroll: cfg.danmakuBlockScroll,
    blockTop: cfg.danmakuBlockTop,
    blockBottom: cfg.danmakuBlockBottom,
    blockColor: cfg.danmakuBlockColor,
    mergeDup: cfg.danmakuMergeDup,
    mergeScaleOn: cfg.danmakuMergeScaleOn,
    mergeThreshold: cfg.danmakuMergeThreshold,
    mergeRate: cfg.danmakuMergeRate,
    blockedWords: cfg.danmakuBlockedWords.slice(),
    blockedHashes: cfg.danmakuBlockedHashes.slice()
  };
}

export function danmakuPrefsEqual(a: DanmakuPrefsSnapshot, b: DanmakuPrefsSnapshot): boolean {
  if (a === b) {
    return true;
  }
  if (a.opacity !== b.opacity ||
    a.fontScale !== b.fontScale ||
    a.storyFontScale !== b.storyFontScale ||
    a.area !== b.area ||
    a.speed !== b.speed ||
    a.lineHeight !== b.lineHeight ||
    a.strokeStyle !== b.strokeStyle ||
    a.strokeWidth !== b.strokeWidth ||
    a.fontWeight !== b.fontWeight ||
    a.fontFamily !== b.fontFamily ||
    a.topMargin !== b.topMargin ||
    a.avoidTopControls !== b.avoidTopControls ||
    a.density !== b.density ||
    a.minWeight !== b.minWeight ||
    a.adaptiveSize !== b.adaptiveSize ||
    a.uniformWhite !== b.uniformWhite ||
    a.bottomAvoidSub !== b.bottomAvoidSub ||
    a.liveShowUser !== b.liveShowUser ||
    a.liveArea !== b.liveArea ||
    a.liveChatFontSize !== b.liveChatFontSize ||
    a.liveShowMedal !== b.liveShowMedal ||
    a.liveShowScBanner !== b.liveShowScBanner ||
    a.blockScroll !== b.blockScroll ||
    a.blockTop !== b.blockTop ||
    a.blockBottom !== b.blockBottom ||
    a.blockColor !== b.blockColor ||
    a.mergeDup !== b.mergeDup ||
    a.mergeScaleOn !== b.mergeScaleOn ||
    a.mergeThreshold !== b.mergeThreshold ||
    a.mergeRate !== b.mergeRate ||
    a.blockedWords.length !== b.blockedWords.length ||
    a.blockedHashes.length !== b.blockedHashes.length) {
    return false;
  }
  for (let i = 0; i < a.blockedWords.length; i++) {
    if (a.blockedWords[i] !== b.blockedWords[i]) {
      return false;
    }
  }
  for (let i = 0; i < a.blockedHashes.length; i++) {
    if (a.blockedHashes[i] !== b.blockedHashes[i]) {
      return false;
    }
  }
  return true;
}

export function danmakuClonePrefs(
  base: DanmakuPrefsSnapshot,
  nextWords?: string[],
  nextHashes?: string[]
): DanmakuPrefsSnapshot {
  return {
    opacity: base.opacity,
    fontScale: base.fontScale,
    storyFontScale: base.storyFontScale,
    area: base.area,
    speed: base.speed,
    lineHeight: base.lineHeight,
    strokeStyle: base.strokeStyle,
    strokeWidth: base.strokeWidth,
    fontWeight: base.fontWeight,
    fontFamily: base.fontFamily,
    topMargin: base.topMargin,
    avoidTopControls: base.avoidTopControls,
    density: base.density,
    minWeight: base.minWeight,
    adaptiveSize: base.adaptiveSize,
    uniformWhite: base.uniformWhite,
    bottomAvoidSub: base.bottomAvoidSub,
    liveShowUser: base.liveShowUser,
    liveArea: base.liveArea,
    liveChatFontSize: base.liveChatFontSize,
    liveShowMedal: base.liveShowMedal,
    liveShowScBanner: base.liveShowScBanner,
    blockScroll: base.blockScroll,
    blockTop: base.blockTop,
    blockBottom: base.blockBottom,
    blockColor: base.blockColor,
    mergeDup: base.mergeDup,
    mergeScaleOn: base.mergeScaleOn,
    mergeThreshold: base.mergeThreshold,
    mergeRate: base.mergeRate,
    blockedWords: nextWords !== undefined ? nextWords : base.blockedWords.slice(),
    blockedHashes: nextHashes !== undefined ? nextHashes : base.blockedHashes.slice()
  };
}

export function danmakuWritePrefsToSettings(
  cfg: AppSettings,
  danmakuOn: boolean,
  snap: DanmakuPrefsSnapshot
): void {
  cfg.danmakuOn = danmakuOn;
  cfg.danmakuOpacity = snap.opacity;
  cfg.danmakuFontScale = snap.fontScale;
  cfg.storyDanmakuFontScale = snap.storyFontScale;
  cfg.danmakuArea = snap.area;
  cfg.danmakuAvoidTopControls = snap.avoidTopControls;
  cfg.danmakuSpeed = snap.speed;
  cfg.danmakuLineHeight = snap.lineHeight;
  cfg.danmakuBlockScroll = snap.blockScroll;
  cfg.danmakuBlockTop = snap.blockTop;
  cfg.danmakuBlockBottom = snap.blockBottom;
  cfg.danmakuBlockColor = snap.blockColor;
  cfg.danmakuMergeDup = snap.mergeDup;
  cfg.danmakuMergeScaleOn = snap.mergeScaleOn;
  cfg.danmakuMergeThreshold = snap.mergeThreshold;
  cfg.danmakuMergeRate = snap.mergeRate;
  cfg.danmakuBlockedWords = snap.blockedWords.slice();
  cfg.danmakuBlockedHashes = snap.blockedHashes.slice();
}

export function danmakuEffectiveArea(snap: DanmakuPrefsSnapshot, isLive: boolean): number {
  if (isLive && snap.liveArea > 0) {
    return snap.liveArea;
  }
  return snap.area;
}

export function danmakuEffectiveFontScale(snap: DanmakuPrefsSnapshot, isStory: boolean): number {
  return resolveEffectiveDanmakuFontScale(snap.fontScale, snap.storyFontScale, isStory);
}

/** 追加一条弹幕屏蔽词（自动去首尾空白与去重），无变化时返回 null。 */
export function danmakuWithBlockedWord(
  snap: DanmakuPrefsSnapshot,
  rawWord: string
): DanmakuPrefsSnapshot | null {
  const kw: string = rawWord.trim();
  if (kw === '' || snap.blockedWords.indexOf(kw) >= 0) {
    return null;
  }
  const next: string[] = snap.blockedWords.slice();
  next.push(kw);
  return danmakuClonePrefs(snap, next, undefined);
}

/** 追加一条弹幕发送者哈希屏蔽（自动去重），无变化时返回 null。 */
export function danmakuWithBlockedHash(
  snap: DanmakuPrefsSnapshot,
  rawHash: string
): DanmakuPrefsSnapshot | null {
  const h: string = rawHash.trim();
  if (h === '' || snap.blockedHashes.indexOf(h) >= 0) {
    return null;
  }
  const next: string[] = snap.blockedHashes.slice();
  next.push(h);
  return danmakuClonePrefs(snap, undefined, next);
}

/** 判断直播弹幕是否应被本地屏蔽（本人发送的弹幕始终豁免）。 */
export function danmakuIsLiveMessageBlocked(
  snap: DanmakuPrefsSnapshot,
  isSelf: boolean,
  uid: number,
  content: string
): boolean {
  if (isSelf) {
    return false;
  }
  if (snap.blockedHashes.length > 0 && uid > 0) {
    if (snap.blockedHashes.indexOf('live_' + uid) >= 0) {
      return true;
    }
  }
  if (snap.blockedWords.length > 0 && matchAnyPattern(content, snap.blockedWords)) {
    return true;
  }
  return false;
}
