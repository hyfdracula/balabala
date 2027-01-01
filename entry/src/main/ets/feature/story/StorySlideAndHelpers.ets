import {
  AccountProfile,
  CommentItem,
  DanmakuItem,
  VideoCardItem
} from '../../common/Types';
import { BiliFeedApi } from '../../core/api/BiliFeedApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { NetUtil } from '../../core/net/NetUtil';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { storyNextPreloadMode } from '../../core/player/DashStreamCachePolicy';
import { AvPlayerHandoffPayload } from '../../core/player/PlayerInstanceHandoff';
import { ColorSurfaceView } from '../../core/player/ColorSurfaceView';
import { applyOpaqueVideoSurfaceConfig, ColorSurfaceKind, VideoColorController } from '../../core/player/VideoColorController';
import { VrController } from '../../core/player/VrController';
import { VrSurfaceView } from '../../core/player/VrSurfaceView';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { AV_BG_PLAY_POLICY_DEFAULT } from '../player/PlayerAudioModeRules';

export const STORY_SPEEDS: number[] = [1.0, 1.5, 2.0, 3.0];
export const STORY_TWO_FINGER_HOLD_MS: number = 450;
export const STORY_TWO_FINGER_MAX_MOVE_VP: number = 18;
export const STORY_TWO_FINGER_MAX_PINCH_DELTA_VP: number = 12;
export const STORY_TWO_FINGER_SUPPRESS_MS: number = 320;

export function storyQualityLabel(qn: number): string {
  if (qn >= 127) {
    return '8K';
  }
  if (qn === 126) {
    return '杜比';
  }
  if (qn === 125) {
    return 'HDR';
  }
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return '自动';
}

export interface StoryQualityOption {
  qn: number;
  label: string;
}

export interface StoryHeartBurst {
  id: number;
  x: number;
  y: number;
  angle: number;
  flying: boolean;
}

export interface StoryPlayerSlot {
  itemId: string;
  idx: number;
  surfaceId: string;
  ctrl: AvPlayerController;
  loadSeq: number;
  loadState: string; // 'idle' | 'loading' | 'prepared' | 'playing' | 'paused' | 'error'
  wantPlay: boolean;
  firstFrameReady: boolean;
  preparedReady: boolean;
  isHdr: boolean;
  bvid: string;
  cid: number;
  videoW: number;
  videoH: number;
  durationMs: number;
  currentMs: number;
  currentQuality: number;
  acceptQualities: number[];
  errorMsg: string;
  is360: boolean;
  is360Checked: boolean;
  vrActive: boolean;
  vrUserDisabled: boolean;
  vrVideoSurfaceId: string;
  vrCtrl: VrController | null;
  colorSurfaceKind: ColorSurfaceKind;
  colorVideoSurfaceId: string;
  colorCtrl: VideoColorController | null;
  colorVpeFailed: boolean;
}

/** LazyForEach 专用数据源：增量 append 仅发 onDataAdd，绝不打断正在播放的当前滑块 XComponent */
export class StoryFeedDataSource implements IDataSource {
  private listeners: DataChangeListener[] = [];
  private list: VideoCardItem[] = [];

  totalCount(): number {
    return this.list.length;
  }

  getData(index: number): VideoCardItem {
    return this.list[index];
  }

  setInitial(items: VideoCardItem[]): void {
    this.list = items.slice();
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  appendItems(added: VideoCardItem[]): void {
    if (added.length === 0) {
      return;
    }
    const startIdx: number = this.list.length;
    for (let i = 0; i < added.length; i++) {
      this.list.push(added[i]);
    }
    for (let i = 0; i < this.listeners.length; i++) {
      for (let j = 0; j < added.length; j++) {
        this.listeners[i].onDataAdd(startIdx + j);
      }
    }
  }

  /** 按严格降序删除指定下标（仅用于剔除 currentIndex 之后的后续缓冲条，不偏移当前滑块索引、不打断播放） */
  removeAtIndicesDesc(indicesDesc: number[]): void {
    if (indicesDesc.length === 0) {
      return;
    }
    for (let k = 0; k < indicesDesc.length; k++) {
      const idx: number = indicesDesc[k];
      if (idx < 0 || idx >= this.list.length) {
        continue;
      }
      this.list.splice(idx, 1);
      for (let i = 0; i < this.listeners.length; i++) {
        this.listeners[i].onDataDelete(idx);
      }
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }
}

/** 单条 Story 视频独立硬件 Surface：配合 Swiper LazyForEach + cachedCount(1) 实现下一条后台 prepared 预加载与 360° 全景零拷贝热切换 */
@Component
export struct StorySlideSurface {
  itemId: string = '';
  slideIndex: number = 0;
  @Prop renderW: number = 390;
  @Prop renderH: number = 844;
  @Prop hdrActive: boolean = false;
  @Prop hdrBrightnessVal: number = 0.0;
  @Prop hdrTypeVal: HdrType = HdrType.DEFAULT;
  @Prop colorSurfaceKind: ColorSurfaceKind = 'direct';
  @Prop vrActive: boolean = false;
  onSurfaceLoaded: (idx: number, itemId: string, surfaceId: string) => void = () => {};
  onNormalSurfaceDetached: (itemId: string, surfaceId: string) => void = () => {};
  onColorSurfaceLoaded: (idx: number, itemId: string, videoSurfaceId: string, kind: 'vpe', colorCtrl: VideoColorController) => void = () => {};
  onColorSurfaceDetached: (itemId: string, videoSurfaceId: string) => void = () => {};
  onColorInitFailed: (itemId: string, kind: 'vpe') => void = () => {};
  onVrSurfaceLoaded: (idx: number, itemId: string, videoSurfaceId: string, vrCtrl: VrController) => void = () => {};
  onVrSurfaceDetached: (itemId: string, videoSurfaceId: string) => void = () => {};
  onVrInitFailed: (itemId: string) => void = () => {};
  onSlideDisappeared: (itemId: string) => void = () => {};
  private xCtrl: XComponentController = new XComponentController();
  private slideVrCtrl: VrController = new VrController();
  private slideColorCtrl: VideoColorController = new VideoColorController();
  private lastNormalSid: string = '';
  private disappearedNotified: boolean = false;

  aboutToDisappear(): void {
    this.slideVrCtrl.detach();
    this.slideColorCtrl.setOnRuntimeError(null);
    this.slideColorCtrl.detach();
    if (!this.disappearedNotified) {
      this.disappearedNotified = true;
      this.onSlideDisappeared(this.itemId);
    }
  }

  build() {
    if (this.vrActive) {
      VrSurfaceView({
        surfaceKey: 'story_vr_' + this.itemId,
        vrCtrl: this.slideVrCtrl,
        hdrActive: this.hdrActive,
        onVideoSurfaceReady: (vSid: string, _dSid: string) => {
          this.disappearedNotified = false;
          this.onVrSurfaceLoaded(this.slideIndex, this.itemId, vSid, this.slideVrCtrl);
        },
        onVideoSurfaceDestroyed: (vSid: string) => {
          this.onVrSurfaceDetached(this.itemId, vSid);
        },
        onVrInitFailed: () => {
          this.onVrInitFailed(this.itemId);
        }
      })
        .width('100%')
        .height('100%')
    } else if (this.colorSurfaceKind === 'vpe') {
      ColorSurfaceView({
        surfaceKey: 'story_vpe_' + this.itemId, colorCtrl: this.slideColorCtrl, surfaceKind: 'vpe',
        hdrBrightnessVal: this.hdrBrightnessVal, hdrTypeVal: this.hdrTypeVal,
        onVideoSurfaceReady: (vSid: string, _dSid: string, kind: 'vpe') => {
          this.disappearedNotified = false;
          this.onColorSurfaceLoaded(this.slideIndex, this.itemId, vSid, kind, this.slideColorCtrl);
        },
        onVideoSurfaceDestroyed: (vSid: string) => { this.onColorSurfaceDetached(this.itemId, vSid); },
        onColorInitFailed: (kind: 'vpe') => { this.onColorInitFailed(this.itemId, kind); }
      }).width(this.renderW).height(this.renderH)
    } else {
      XComponent({
        id: 'story_xc_' + this.itemId,
        type: XComponentType.SURFACE,
        controller: this.xCtrl
      })
        .width(this.renderW)
        .height(this.renderH)
        .backgroundColor('#000000')
        .hdrBrightness(this.hdrBrightnessVal, this.hdrTypeVal)
        .onLoad(() => {
          applyOpaqueVideoSurfaceConfig(this.xCtrl);
          this.disappearedNotified = false;
          const sid: string = this.xCtrl.getXComponentSurfaceId();
          this.lastNormalSid = sid;
          this.onSurfaceLoaded(this.slideIndex, this.itemId, sid);
        })
        .onDestroy(() => {
          const oldSid: string = this.lastNormalSid;
          this.lastNormalSid = '';
          this.onNormalSurfaceDetached(this.itemId, oldSid);
        })
    }
  }
}


export function storyTouchPointX(t: TouchObject): number {
  return Number.isFinite(t.x) ? t.x : t.windowX;
}

export function storyTouchPointY(t: TouchObject): number {
  return Number.isFinite(t.y) ? t.y : t.windowY;
}

export function storyCollectActiveTouches(ev: TouchEvent): TouchObject[] {
  const out: TouchObject[] = [];
  if (ev.type === TouchType.Cancel || ev.touches === undefined || ev.touches.length === 0) {
    return out;
  }
  if (ev.type === TouchType.Up) {
    const liftedIds: Set<number> = new Set<number>();
    if (ev.changedTouches !== undefined) {
      for (let i = 0; i < ev.changedTouches.length; i++) {
        liftedIds.add(ev.changedTouches[i].id);
      }
    }
    for (let i = 0; i < ev.touches.length; i++) {
      const t: TouchObject = ev.touches[i];
      if (t.type !== TouchType.Up && t.type !== TouchType.Cancel && !liftedIds.has(t.id)) {
        out.push(t);
      }
    }
    return out;
  }
  for (let i = 0; i < ev.touches.length; i++) {
    const t: TouchObject = ev.touches[i];
    if (t.type !== TouchType.Up && t.type !== TouchType.Cancel) {
      out.push(t);
    }
  }
  return out;
}

export function storyNextPreloadPolicy(): 'skip' | 'address' | 'prepare' {
  const cfg: AppSettings = PrefsStore.settings();
  return storyNextPreloadMode({
    isCellular: NetUtil.isCellular(),
    dataSaverReadMode: cfg.dataSaverReadMode,
    cellularWarn: cfg.cellularWarn
  });
}

export function storyResolveItemBvid(item: VideoCardItem): string {
  if (item.bvid !== '') {
    return item.bvid;
  }
  return item.aid > 0 ? avToBv(item.aid) : '';
}

export function storyEffectiveSlotSurfaceId(slot: StoryPlayerSlot): string {
  if (slot.vrActive && slot.vrVideoSurfaceId !== '') {
    return slot.vrVideoSurfaceId;
  }
  if (slot.colorSurfaceKind !== 'direct' && slot.colorVideoSurfaceId !== '') {
    return slot.colorVideoSurfaceId;
  }
  return slot.surfaceId;
}

export function storyMarkItemSeen(item: VideoCardItem | null): void {
  if (item === null) {
    return;
  }
  const key: string = BiliFeedApi.canonicalVideoKey(item);
  if (key === '') {
    return;
  }
  const persist: boolean = !PrefsStore.settings().incognitoMode;
  const identity: string = BiliHttp.authIdentityTag();
  PrefsStore.markVideoWatched(identity, key, persist);
}

export function storyMergeDanmakus(existing: DanmakuItem[], incoming: DanmakuItem[]): DanmakuItem[] {
  if (incoming.length === 0) {
    return existing;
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

export function storySpeedUnlockModeNow(): string {
  const mode: string = PrefsStore.settings().speedLockUnlockMode;
  return (mode === 'slide_up' || mode === 'slide_down') ? mode : 'long_press';
}

export function storySyncSlotIndices(items: VideoCardItem[], slots: Map<string, StoryPlayerSlot>): void {
  const idxById: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < items.length; i++) {
    idxById.set(items[i].id, i);
  }
  slots.forEach((slot: StoryPlayerSlot) => {
    const mapped: number | undefined = idxById.get(slot.itemId);
    if (mapped !== undefined) {
      slot.idx = mapped;
    }
  });
}

export function storyResolveCurrentUserMid(): number {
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

export function storyIsLongCommentText(content: string): boolean {
  if (content.length >= 160) {
    return true;
  }
  let breaks: number = 0;
  for (let i = 0; i < content.length; i++) {
    if (content.charAt(i) === '\n') {
      breaks += 1;
      if (breaks >= 5) {
        return true;
      }
    }
  }
  return false;
}

export function storyCloneCommentWithLike(cur: CommentItem, nextLike: boolean): CommentItem {
  const delta: number = (cur.isLiked === nextLike) ? 0 : (nextLike ? 1 : -1);
  return {
    rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
    avatar: cur.avatar, level: cur.level, content: cur.content,
    likeCount: Math.max(0, cur.likeCount + delta),
    replyCount: cur.replyCount, isLiked: nextLike, isDisliked: nextLike ? false : cur.isDisliked, ctime: cur.ctime,
    location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
    subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images, jumpLinks: cur.jumpLinks,
    upLiked: cur.upLiked, upReplied: cur.upReplied,
    isCharged: cur.isCharged, chargedDesc: cur.chargedDesc,
    sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
    aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit,
    rootRpid: cur.rootRpid, parentRpid: cur.parentRpid, dialogRpid: cur.dialogRpid
  };
}

export interface StoryAdoptedSlotState {
  playingNow: boolean;
  firstFrameReady: boolean;
  nativeSt: string;
  livePos: number;
  liveDur: number;
  vw: number;
  vh: number;
  liveQn: number;
  liveSpeed: number;
}

/** 将 PlayerPage 归还的活跃 AvPlayerController 原位回绑到当前 Story 槽位并安全释放临时空壳控制器。 */
export function storyApplyReturnedHandoffToSlot(
  slot: StoryPlayerSlot,
  payload: AvPlayerHandoffPayload,
  liveHdr: boolean
): StoryAdoptedSlotState {
  const adoptedCtrl: AvPlayerController = payload.ctrl;
  const oldShell: AvPlayerController = slot.ctrl;
  slot.ctrl = adoptedCtrl;
  if (oldShell !== adoptedCtrl && !oldShell.isDisposed()) {
    oldShell.setAvSessionEnabled(false);
    oldShell.silenceAndPauseNow(true);
    void oldShell.release();
  }
  const nativeSt: string = adoptedCtrl.getState();
  const playingNow: boolean = nativeSt === 'playing';
  const livePos: number = adoptedCtrl.getCurrentPosMs() > 0 ? adoptedCtrl.getCurrentPosMs() : payload.posMs;
  const liveDur: number = adoptedCtrl.getCurrentDurationMs() > 0 ? adoptedCtrl.getCurrentDurationMs() : payload.durationMs;
  const vw: number = adoptedCtrl.getVideoWidth() > 0 ? adoptedCtrl.getVideoWidth() : payload.videoW;
  const vh: number = adoptedCtrl.getVideoHeight() > 0 ? adoptedCtrl.getVideoHeight() : payload.videoH;
  const liveQn: number = adoptedCtrl.getActiveQualityId() > 0 ? adoptedCtrl.getActiveQualityId() : payload.qualityId;
  const liveSpeed: number = adoptedCtrl.getCurrentSpeed();
  slot.wantPlay = playingNow;
  slot.loadState = playingNow ? 'playing' : 'paused';
  slot.preparedReady = true;
  slot.firstFrameReady = adoptedCtrl.isFirstFrameEmitted() || playingNow || nativeSt === 'paused';
  slot.errorMsg = '';
  slot.loadSeq += 1;
  slot.currentMs = livePos;
  if (liveDur > 0) {
    slot.durationMs = liveDur;
  }
  if (vw > 0 && vh > 0) {
    slot.videoW = vw;
    slot.videoH = vh;
  }
  if (liveQn > 0 && liveQn < 30000) {
    slot.currentQuality = liveQn;
  }
  if (payload.acceptQualities.length > 0) {
    slot.acceptQualities = payload.acceptQualities.slice();
  }
  slot.isHdr = liveHdr;
  adoptedCtrl.setBackgroundPlayPolicy(AV_BG_PLAY_POLICY_DEFAULT);
  adoptedCtrl.setLooping(false);
  adoptedCtrl.setCompactBufferMode(true);
  adoptedCtrl.setAvSessionEnabled(true);
  return {
    playingNow: playingNow,
    firstFrameReady: slot.firstFrameReady,
    nativeSt: nativeSt,
    livePos: livePos,
    liveDur: liveDur,
    vw: vw,
    vh: vh,
    liveQn: liveQn,
    liveSpeed: liveSpeed
  };
}
