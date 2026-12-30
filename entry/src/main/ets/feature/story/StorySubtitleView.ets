/**
 * Story 竖屏连刷 CC / AI 字幕独立状态模型、控制器与 UI 组件模块：
 * - 通过 `@Observed StorySubtitleModel` + `@ObjectLink` 将高频字幕刷新与轨道加载从 `StoryPage.ets` 彻底物理隔离；
 * - 与 `PlayerPage` 共享 `PlayerSubtitleRules.ets` 的 `playerResolveSubtitleGlobalPersistence` 与
 *   `playerResolveSubtitleExternalSync` 纯逻辑状态机，确保无论从顶栏胶囊还是字幕面板关闭/选轨都一致持久化记忆 `storySubtitleOn`；
 * - 全量共享 `PlayerSubtitleSheetView`（含选轨 / 双语副字幕 / AI 语音转写 / SRT·VTT 导出 / 位置与样式实时预览）及 `PrefsStore` 全局字幕样式。
 */

import { Haptics } from '../../common/Haptics';
import { formatSubtitleTrackPlainLabel } from '../../common/SubtitleTrackRules';
import { Toast } from '../../common/Toast';
import { SubtitleCue, SubtitleTrackMeta } from '../../common/Types';
import { AiClientApi, ASR_LOCAL_TRACK_ID, AsrCachedSubtitleRecord } from '../../core/api/AiClientApi';
import { BiliVideoApi, PlayerV2Meta, SubtitleCueRefreshFetchResult } from '../../core/api/BiliVideoApi';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { findCueTextAtSec } from '../player/PlayerModels';
import { playerExportSubtitles } from '../player/PlayerPureHelpers';
import {
  SubtitleBtnActionResult,
  SubtitleExternalSyncResult,
  SubtitleLoadFeedback,
  SubtitleSelectionPersistenceResult,
  mergeRefreshedOfficialSubtitleTracks,
  playerResolveSubtitleExternalSync,
  playerResolveSubtitleGlobalPersistence,
  playerResolveSubtitleLoadFeedback
} from '../player/PlayerSubtitleRules';
import {
  PlayerSubtitleCtrlPill,
  PlayerSubtitleSheetView,
  playerEnsureAsrTrackEntry,
  playerExecuteAsrSubtitleFlow,
  subtitleFontWeightOf,
  subtitleHexWithAlpha,
  subtitleHorizAlignOf,
  subtitleTextAlignOf,
  subtitleTextShadowOf
} from '../player/PlayerSubtitleSheet';
import {
  StorySubtitleCache,
  StorySubtitleMetaEntry,
  StorySubtitlePlacement,
  storyComputeSubtitlePlacement,
  storyResolveSubtitleBtnAction,
  storySubtitleStatusText,
  storyTopSubtitlePillLabel
} from './StorySubtitleRules';

@Observed
export class StorySubtitleModel {
  subtitleOn: boolean = true;
  tracks: SubtitleTrackMeta[] = [];
  activeSubIdx: number = -1;
  secondarySubIdx: number = -1;
  hasCues: boolean = false;
  activeText: string = '';
  activeSecondaryText: string = '';
  asrLoading: boolean = false;
  asrHint: string = '';
  asrError: string = '';
  metaLoadedKey: string = '';
}

export class StorySubtitleController {
  readonly model: StorySubtitleModel;
  private cache: StorySubtitleCache = new StorySubtitleCache(24, 16);
  private primaryCues: SubtitleCue[] = [];
  private secondaryCues: SubtitleCue[] = [];
  private asrCues: SubtitleCue[] = [];
  private asrEstimatedTs: boolean = false;
  private activeBvid: string = '';
  private activeCid: number = 0;
  private activeDurationMs: number = 0;
  private activeFallbackDurSec: number = 0;
  private lastManualIdx: number = -1;
  private userPickedManually: boolean = false;
  private lastPrefsStorySubtitleOn: boolean = true;
  private lastSubtitlePref: string = 'zh';
  private sessionToken: number = 0;
  private primaryLoadSeq: number = 0;
  private inFlightMetaKey: string = '';
  private disposed: boolean = false;

  constructor(model: StorySubtitleModel) {
    this.model = model;
  }

  initFromPrefs(): void {
    this.disposed = false;
    const cfg: AppSettings = PrefsStore.settings();
    this.lastPrefsStorySubtitleOn = cfg.storySubtitleOn;
    this.lastSubtitlePref = cfg.subtitlePref;
    this.model.subtitleOn = cfg.storySubtitleOn;
  }

  dispose(): void {
    this.disposed = true;
    this.sessionToken += 1;
    this.inFlightMetaKey = '';
    this.primaryCues = [];
    this.secondaryCues = [];
    this.asrCues = [];
    this.cache.clear();
    this.model.tracks = [];
    this.model.activeSubIdx = -1;
    this.model.secondarySubIdx = -1;
    this.model.hasCues = false;
    this.model.activeText = '';
    this.model.activeSecondaryText = '';
    this.model.asrLoading = false;
    this.model.asrHint = '';
    this.model.asrError = '';
    this.model.metaLoadedKey = '';
  }

  resetForSlide(bvid: string, cid: number, durationMs: number, fallbackDurSec: number): void {
    this.sessionToken += 1;
    this.inFlightMetaKey = '';
    this.activeBvid = bvid;
    this.activeCid = cid;
    this.activeDurationMs = durationMs;
    this.activeFallbackDurSec = fallbackDurSec;
    this.primaryCues = [];
    this.secondaryCues = [];
    this.asrCues = [];
    this.asrEstimatedTs = false;
    this.lastManualIdx = -1;
    this.userPickedManually = false;
    const cfg: AppSettings = PrefsStore.settings();
    this.lastPrefsStorySubtitleOn = cfg.storySubtitleOn;
    this.lastSubtitlePref = cfg.subtitlePref;
    this.model.subtitleOn = cfg.storySubtitleOn;
    this.model.tracks = [];
    this.model.activeSubIdx = -1;
    this.model.secondarySubIdx = -1;
    this.model.hasCues = false;
    this.model.activeText = '';
    this.model.activeSecondaryText = '';
    this.model.asrLoading = false;
    this.model.asrHint = '';
    this.model.asrError = '';
    this.model.metaLoadedKey = '';
  }

  updateDurationMs(durMs: number): void {
    if (durMs > 0) {
      this.activeDurationMs = durMs;
    }
  }

  hasSubtitleOrAsrAvailable(): boolean {
    return this.model.tracks.length > 0 || this.model.hasCues || AiClientApi.hasAsrConfig(PrefsStore.settings());
  }

  isBtnActive(): boolean {
    return this.model.asrLoading ||
      (this.model.subtitleOn && this.model.activeSubIdx >= 0 && this.model.activeSubIdx < this.model.tracks.length);
  }

  statusText(): string {
    return storySubtitleStatusText(
      this.model.asrLoading,
      this.model.asrHint,
      this.model.subtitleOn,
      this.model.activeSubIdx,
      this.model.tracks,
      PrefsStore.settings().storySubtitleOn
    );
  }

  private officialTracksOf(tracks: SubtitleTrackMeta[]): SubtitleTrackMeta[] {
    const out: SubtitleTrackMeta[] = [];
    for (let i = 0; i < tracks.length; i++) {
      if (tracks[i].id !== ASR_LOCAL_TRACK_ID && tracks[i].url !== '__asr__') {
        out.push(tracks[i]);
      }
    }
    return out;
  }

  private clearActiveSelectionOnly(): void {
    this.primaryLoadSeq += 1;
    this.primaryCues = [];
    this.secondaryCues = [];
    this.model.activeSubIdx = -1;
    this.model.secondarySubIdx = -1;
    this.model.hasCues = false;
    if (this.model.activeText !== '') {
      this.model.activeText = '';
    }
    if (this.model.activeSecondaryText !== '') {
      this.model.activeSecondaryText = '';
    }
  }

  loadMetaForActive(
    bvid: string,
    cid: number,
    getCurrentMs: () => number,
    onDetected360?: () => void
  ): void {
    if (this.disposed || bvid === '' || cid <= 0) {
      return;
    }
    const metaKey: string = bvid + '_' + String(cid);
    if (this.model.metaLoadedKey === metaKey || this.inFlightMetaKey === metaKey) {
      return;
    }
    this.activeBvid = bvid;
    this.activeCid = cid;
    const reqToken: number = this.sessionToken;

    const cachedMeta: StorySubtitleMetaEntry | null = this.cache.getMeta(metaKey);
    if (cachedMeta !== null) {
      this.applyLoadedMeta(bvid, cid, metaKey, cachedMeta, reqToken, getCurrentMs, onDetected360);
      return;
    }

    this.inFlightMetaKey = metaKey;
    void BiliVideoApi.fetchPlayerV2Meta(bvid, cid).then((meta: PlayerV2Meta) => {
      if (this.inFlightMetaKey === metaKey) {
        this.inFlightMetaKey = '';
      }
      if (this.disposed || reqToken !== this.sessionToken || cid !== this.activeCid || bvid !== this.activeBvid) {
        return;
      }
      const entry: StorySubtitleMetaEntry = {
        tracks: meta.subtitles.slice(),
        is360: meta.is360 === true
      };
      this.cache.setMeta(metaKey, entry);
      this.applyLoadedMeta(bvid, cid, metaKey, entry, reqToken, getCurrentMs, onDetected360);
    });
  }

  private applyLoadedMeta(
    bvid: string,
    cid: number,
    metaKey: string,
    entry: StorySubtitleMetaEntry,
    reqToken: number,
    getCurrentMs: () => number,
    onDetected360?: () => void
  ): void {
    if (this.disposed || reqToken !== this.sessionToken || cid !== this.activeCid || bvid !== this.activeBvid) {
      return;
    }
    const officialTracks: SubtitleTrackMeta[] = entry.tracks.slice();
    const mergedTracks: SubtitleTrackMeta[] = officialTracks.slice();
    const cachedAsr: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(bvid, cid);
    if (cachedAsr !== null && cachedAsr.cues.length > 0) {
      this.asrCues = cachedAsr.cues;
      this.asrEstimatedTs = cachedAsr.estimatedTimestamps;
      mergedTracks.push({
        id: ASR_LOCAL_TRACK_ID,
        lan: 'asr_local',
        lanDoc: '语音转写（已缓存）',
        url: '',
        isAi: true
      });
    }
    this.model.tracks = mergedTracks;
    this.model.metaLoadedKey = metaKey;
    if (entry.is360 && onDetected360 !== undefined) {
      onDetected360();
    }
    if (!this.userPickedManually && this.model.subtitleOn && this.model.activeSubIdx < 0) {
      this.applyAutoPreference(officialTracks, cid, reqToken, getCurrentMs);
    }
  }

  private updateRefreshedMetaCache(bvid: string, cid: number, freshTracks: SubtitleTrackMeta[]): void {
    const key: string = bvid + '_' + String(cid);
    const prev: StorySubtitleMetaEntry | null = this.cache.getMeta(key);
    this.cache.setMeta(key, {
      tracks: freshTracks,
      is360: prev !== null ? prev.is360 : false
    });
  }

  private applyAutoPreference(
    officialTracks: SubtitleTrackMeta[],
    cid: number,
    reqToken: number,
    getCurrentMs: () => number
  ): void {
    const subPref: string = PrefsStore.settings().subtitlePref;
    const pickIdx: number = (this.model.subtitleOn && subPref !== 'manual')
      ? BiliVideoApi.pickAutoSubtitleIndex(officialTracks, subPref)
      : -1;
    if (pickIdx < 0 || pickIdx >= officialTracks.length) {
      this.clearActiveSelectionOnly();
      return;
    }
    const reqLoadSeq: number = ++this.primaryLoadSeq;
    this.model.activeSubIdx = pickIdx;
    const pickedTrack: SubtitleTrackMeta = officialTracks[pickIdx];
    const url: string = pickedTrack.url;
    const cachedCues: SubtitleCue[] | null = this.cache.getCues(url);
    if (cachedCues !== null) {
      this.primaryCues = cachedCues;
      this.model.hasCues = cachedCues.length > 0;
      this.syncAtMs(getCurrentMs());
      return;
    }
    const reqBvid: string = this.activeBvid;
    void BiliVideoApi.fetchSubtitleCuesWithRefresh(reqBvid, cid, pickedTrack).then((fetched: SubtitleCueRefreshFetchResult) => {
      if (fetched.res.cues.length > 0) {
        this.cache.setCues(fetched.usedUrl, fetched.res.cues);
      }
      if (this.disposed || reqToken !== this.sessionToken || reqLoadSeq !== this.primaryLoadSeq || cid !== this.activeCid || this.model.activeSubIdx !== pickIdx) {
        return;
      }
      if (fetched.refreshedOfficialTracks !== null) {
        this.model.tracks = mergeRefreshedOfficialSubtitleTracks(this.model.tracks, fetched.refreshedOfficialTracks);
        this.updateRefreshedMetaCache(reqBvid, cid, fetched.refreshedOfficialTracks);
      }
      if (!fetched.res.ok || fetched.res.cues.length === 0) {
        this.clearActiveSelectionOnly();
        return;
      }
      this.primaryCues = fetched.res.cues;
      this.model.hasCues = true;
      this.syncAtMs(getCurrentMs());
    });
  }

  onPlaybackPrefsChanged(getCurrentMs: () => number): void {
    if (this.disposed) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const official: SubtitleTrackMeta[] = this.officialTracksOf(this.model.tracks);
    const sync: SubtitleExternalSyncResult = playerResolveSubtitleExternalSync(
      this.lastPrefsStorySubtitleOn,
      this.lastSubtitlePref,
      this.model.subtitleOn,
      this.model.activeSubIdx,
      this.userPickedManually,
      official.length > 0,
      cfg.storySubtitleOn,
      cfg.subtitlePref
    );
    this.lastPrefsStorySubtitleOn = sync.nextLastGlobalSubtitleOn;
    this.lastSubtitlePref = sync.nextLastSubtitlePref;
    this.userPickedManually = sync.nextUserPickedManually;
    if (sync.subOnChanged) {
      this.model.subtitleOn = sync.nextSubtitleOn;
      if (sync.shouldClearCurrent) {
        this.clearActiveSelectionOnly();
      }
    }
    if (sync.shouldAutoApply) {
      this.applyAutoPreference(official, this.activeCid, this.sessionToken, getCurrentMs);
    }
  }

  syncAtMs(ms: number): void {
    if (!this.model.subtitleOn || this.model.activeSubIdx < 0) {
      if (this.model.activeText !== '') {
        this.model.activeText = '';
      }
      if (this.model.activeSecondaryText !== '') {
        this.model.activeSecondaryText = '';
      }
      return;
    }
    const sec: number = (Number.isFinite(ms) && ms > 0 ? ms : 0) / 1000;
    const primary: string = findCueTextAtSec(this.primaryCues, sec);
    if (primary !== this.model.activeText) {
      this.model.activeText = primary;
    }
    const secondary: string = findCueTextAtSec(this.secondaryCues, sec);
    if (secondary !== this.model.activeSecondaryText) {
      this.model.activeSecondaryText = secondary;
    }
  }

  private persistStorySubtitlePref(on: boolean): void {
    this.lastPrefsStorySubtitleOn = on;
    PrefsStore.setStorySubtitleOn(on);
  }

  async selectPrimaryTrack(
    idx: number,
    getCurrentMs: () => number,
    hintLongPressMenu: boolean = false
  ): Promise<void> {
    this.userPickedManually = true;
    const hintSuffix: string = hintLongPressMenu ? ' · 长按选轨与样式' : '';
    const curStorySubOn: boolean = PrefsStore.settings().storySubtitleOn;
    if (idx < 0 || idx >= this.model.tracks.length) {
      if (this.model.activeSubIdx >= 0 && this.model.activeSubIdx < this.model.tracks.length) {
        this.lastManualIdx = this.model.activeSubIdx;
      }
      this.model.subtitleOn = false;
      this.clearActiveSelectionOnly();
      const closePersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.model.tracks.length,
        false,
        false,
        curStorySubOn
      );
      if (closePersist.shouldPersist) {
        this.persistStorySubtitlePref(closePersist.nextGlobalSubtitleOn);
      }
      Toast.playerInfo('已关闭 Story 字幕' + hintSuffix);
      return;
    }
    const reqToken: number = this.sessionToken;
    const reqCid: number = this.activeCid;
    const track: SubtitleTrackMeta = this.model.tracks[idx];
    const isAsrTrack: boolean = track.id === ASR_LOCAL_TRACK_ID || track.url === '__asr__';
    if (isAsrTrack) {
      let cues: SubtitleCue[] = this.asrCues;
      if (cues.length === 0) {
        const cached: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(this.activeBvid, reqCid);
        if (cached !== null && cached.cues.length > 0) {
          cues = cached.cues;
          this.asrCues = cues;
          this.asrEstimatedTs = cached.estimatedTimestamps;
        }
      }
      if (cues.length === 0) {
        Toast.info('本地转写缓存不可用，请重新发起语音转写');
        return;
      }
      this.model.subtitleOn = true;
      this.model.activeSubIdx = idx;
      this.lastManualIdx = idx;
      if (this.model.secondarySubIdx === idx) {
        this.model.secondarySubIdx = -1;
        this.secondaryCues = [];
        this.model.activeSecondaryText = '';
      }
      const asrPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.model.tracks.length,
        true,
        true,
        curStorySubOn
      );
      if (asrPersist.shouldPersist) {
        this.persistStorySubtitlePref(asrPersist.nextGlobalSubtitleOn);
      }
      this.primaryCues = cues;
      this.model.hasCues = cues.length > 0;
      this.syncAtMs(getCurrentMs());
      if (this.asrEstimatedTs) {
        Toast.playerOk('Story 字幕：' + formatSubtitleTrackPlainLabel(track) + '（时间轴按语速估算）');
      } else {
        Toast.playerOk('Story 字幕：' + formatSubtitleTrackPlainLabel(track) + hintSuffix);
      }
      return;
    }
    const prevSubtitleOn: boolean = this.model.subtitleOn;
    const reqBvid: string = this.activeBvid;
    const reqLoadSeq: number = ++this.primaryLoadSeq;
    const trackLabel: string = formatSubtitleTrackPlainLabel(track);
    this.model.subtitleOn = true;
    this.model.activeSubIdx = idx;
    this.lastManualIdx = idx;
    this.primaryCues = [];
    this.model.hasCues = false;
    this.model.activeText = '';
    if (this.model.secondarySubIdx === idx) {
      this.model.secondarySubIdx = -1;
      this.secondaryCues = [];
      this.model.activeSecondaryText = '';
    }
    const cachedCues: SubtitleCue[] | null = this.cache.getCues(track.url);
    if (cachedCues !== null) {
      const openPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
        idx,
        this.model.tracks.length,
        false,
        false,
        PrefsStore.settings().storySubtitleOn
      );
      if (openPersist.shouldPersist) {
        this.persistStorySubtitlePref(openPersist.nextGlobalSubtitleOn);
      }
      this.primaryCues = cachedCues;
      this.model.hasCues = cachedCues.length > 0;
      this.syncAtMs(getCurrentMs());
      const cachedFb: SubtitleLoadFeedback = playerResolveSubtitleLoadFeedback(
        'Story 字幕',
        trackLabel,
        true,
        cachedCues.length,
        this.model.activeText !== '',
        hintSuffix
      );
      Toast.playerOk(cachedFb.message);
      return;
    }
    const fetched: SubtitleCueRefreshFetchResult = await BiliVideoApi.fetchSubtitleCuesWithRefresh(reqBvid, reqCid, track);
    const cues: SubtitleCue[] = fetched.res.cues;
    if (cues.length > 0) {
      this.cache.setCues(fetched.usedUrl, cues);
    }
    if (this.disposed || reqToken !== this.sessionToken || reqLoadSeq !== this.primaryLoadSeq || reqCid !== this.activeCid || this.model.activeSubIdx !== idx) {
      return;
    }
    if (fetched.refreshedOfficialTracks !== null) {
      this.model.tracks = mergeRefreshedOfficialSubtitleTracks(this.model.tracks, fetched.refreshedOfficialTracks);
      this.updateRefreshedMetaCache(reqBvid, reqCid, fetched.refreshedOfficialTracks);
    }
    this.primaryCues = cues;
    this.model.hasCues = cues.length > 0;
    this.syncAtMs(getCurrentMs());
    const fb: SubtitleLoadFeedback = playerResolveSubtitleLoadFeedback(
      'Story 字幕',
      trackLabel,
      fetched.res.ok,
      cues.length,
      this.model.activeText !== '',
      hintSuffix
    );
    if (fb.shouldRevertSelection) {
      this.model.subtitleOn = prevSubtitleOn;
      this.clearActiveSelectionOnly();
      if (fb.toastKind === 'err') {
        Toast.err(fb.message);
      } else {
        Toast.playerInfo(fb.message);
      }
      return;
    }
    const openPersist: SubtitleSelectionPersistenceResult = playerResolveSubtitleGlobalPersistence(
      idx,
      this.model.tracks.length,
      false,
      false,
      PrefsStore.settings().storySubtitleOn
    );
    if (openPersist.shouldPersist) {
      this.persistStorySubtitlePref(openPersist.nextGlobalSubtitleOn);
    }
    Toast.playerOk(fb.message);
  }

  async selectSecondaryTrack(idx: number, getCurrentMs: () => number): Promise<void> {
    if (idx < 0 || idx >= this.model.tracks.length || idx === this.model.activeSubIdx) {
      this.model.secondarySubIdx = -1;
      this.secondaryCues = [];
      this.model.activeSecondaryText = '';
      Toast.playerInfo('已关闭副字幕');
      return;
    }
    const reqToken: number = this.sessionToken;
    const reqCid: number = this.activeCid;
    const reqBvid: string = this.activeBvid;
    const track: SubtitleTrackMeta = this.model.tracks[idx];
    const trackLabel: string = formatSubtitleTrackPlainLabel(track);
    if (track.id === ASR_LOCAL_TRACK_ID || track.url === '__asr__') {
      let cues: SubtitleCue[] = this.asrCues;
      if (cues.length === 0) {
        const cached: AsrCachedSubtitleRecord | null = AiClientApi.loadAsrSubtitleCache(this.activeBvid, reqCid);
        if (cached !== null && cached.cues.length > 0) {
          cues = cached.cues;
          this.asrCues = cues;
          this.asrEstimatedTs = cached.estimatedTimestamps;
        }
      }
      if (cues.length === 0) {
        Toast.info('本地转写缓存不可用，请重新发起语音转写');
        return;
      }
      this.model.subtitleOn = true;
      this.model.secondarySubIdx = idx;
      this.persistStorySubtitlePref(true);
      this.secondaryCues = cues;
      this.syncAtMs(getCurrentMs());
      Toast.playerOk('双语副字幕：' + trackLabel);
      return;
    }
    this.model.subtitleOn = true;
    this.model.secondarySubIdx = idx;
    this.secondaryCues = [];
    this.model.activeSecondaryText = '';
    const cachedCues: SubtitleCue[] | null = this.cache.getCues(track.url);
    if (cachedCues !== null) {
      this.persistStorySubtitlePref(true);
      this.secondaryCues = cachedCues;
      this.syncAtMs(getCurrentMs());
      const cachedFb: SubtitleLoadFeedback = playerResolveSubtitleLoadFeedback(
        '双语副字幕',
        trackLabel,
        true,
        cachedCues.length,
        this.model.activeSecondaryText !== ''
      );
      Toast.playerOk(cachedFb.message);
      return;
    }
    const fetched: SubtitleCueRefreshFetchResult = await BiliVideoApi.fetchSubtitleCuesWithRefresh(reqBvid, reqCid, track);
    const cues: SubtitleCue[] = fetched.res.cues;
    if (cues.length > 0) {
      this.cache.setCues(fetched.usedUrl, cues);
    }
    if (this.disposed || reqToken !== this.sessionToken || reqCid !== this.activeCid || this.model.secondarySubIdx !== idx) {
      return;
    }
    if (fetched.refreshedOfficialTracks !== null) {
      this.model.tracks = mergeRefreshedOfficialSubtitleTracks(this.model.tracks, fetched.refreshedOfficialTracks);
      this.updateRefreshedMetaCache(reqBvid, reqCid, fetched.refreshedOfficialTracks);
    }
    this.secondaryCues = cues;
    this.syncAtMs(getCurrentMs());
    const fb: SubtitleLoadFeedback = playerResolveSubtitleLoadFeedback(
      '双语副字幕',
      trackLabel,
      fetched.res.ok,
      cues.length,
      this.model.activeSecondaryText !== ''
    );
    if (fb.shouldRevertSelection) {
      this.model.secondarySubIdx = -1;
      this.secondaryCues = [];
      this.model.activeSecondaryText = '';
      if (fb.toastKind === 'err') {
        Toast.err(fb.message);
      } else {
        Toast.playerInfo(fb.message);
      }
      return;
    }
    this.persistStorySubtitlePref(true);
    Toast.playerOk(fb.message);
  }

  handleTopBarTrigger(
    trigger: 'tap' | 'long_press',
    getCurrentMs: () => number,
    onOpenSheet: () => void,
    onOpenAsrSettings: () => void
  ): void {
    const cfg: AppSettings = PrefsStore.settings();
    const act: SubtitleBtnActionResult = storyResolveSubtitleBtnAction(
      trigger,
      cfg.playerSubtitleBtnTapMode,
      this.model.asrLoading,
      this.model.subtitleOn,
      this.model.activeSubIdx,
      this.model.tracks,
      cfg.subtitlePref,
      this.lastManualIdx,
      AiClientApi.hasAsrConfig(cfg)
    );
    if (act.kind === 'none') {
      return;
    }
    if (act.kind === 'asr_busy') {
      Toast.info(this.model.asrHint !== '' ? this.model.asrHint : '正在语音转写中，请稍候...');
      return;
    }
    if (act.kind === 'turn_off') {
      Haptics.toggle(false);
      void this.selectPrimaryTrack(-1, getCurrentMs, trigger === 'tap');
      return;
    }
    if (act.kind === 'turn_on' && act.trackIdx >= 0) {
      Haptics.toggle(true);
      void this.selectPrimaryTrack(act.trackIdx, getCurrentMs, trigger === 'tap');
      return;
    }
    if (act.kind === 'trigger_asr') {
      Haptics.tap();
      void this.triggerAsr(getCurrentMs, onOpenAsrSettings);
      return;
    }
    Haptics.tap();
    onOpenSheet();
  }

  async triggerAsr(getCurrentMs: () => number, onOpenAsrSettings: () => void): Promise<void> {
    const reqToken: number = this.sessionToken;
    const reqCid: number = this.activeCid;
    const reqBvid: string = this.activeBvid;
    await playerExecuteAsrSubtitleFlow({
      isLive: false,
      bvid: reqBvid,
      cid: reqCid,
      epId: 0,
      isBangumi: false,
      streamBundle: null,
      durationMs: this.activeDurationMs,
      fallbackDurationSec: this.activeFallbackDurSec,
      asrLoading: this.model.asrLoading,
      asrHint: this.model.asrHint,
      cachedAsrCues: this.asrCues,
      aiContextSource: '',
      aiContextCues: [],
      isStale: () => this.disposed || reqToken !== this.sessionToken || reqCid !== this.activeCid,
      onOpenSettings: () => {
        onOpenAsrSettings();
      },
      onLoadingChange: (loading: boolean, hint: string) => {
        this.model.asrLoading = loading;
        this.model.asrHint = hint;
      },
      onError: (err: string) => {
        this.model.asrError = err;
      },
      onMountCues: (cues: SubtitleCue[]) => {
        this.asrCues = cues;
        const ensured = playerEnsureAsrTrackEntry(this.model.tracks);
        this.model.tracks = ensured.tracks;
        this.userPickedManually = true;
        this.model.subtitleOn = true;
        this.model.activeSubIdx = ensured.index;
        this.lastManualIdx = ensured.index;
        this.primaryCues = cues;
        this.model.hasCues = cues.length > 0;
        this.syncAtMs(getCurrentMs());
        Haptics.success();
        Toast.ok('已生成 AI 语音转写字幕');
      }
    });
  }

  exportSubtitles(fmt: 'srt' | 'vtt'): void {
    playerExportSubtitles(this.primaryCues, this.activeBvid, this.activeCid, fmt);
  }
}

/**
 * Story 顶栏 AI / CC 字幕快捷胶囊（通过 @ObjectLink 局部刷新，不触发 StoryPage 整树重排）。
 */
@Component
export struct StoryTopSubtitlePill {
  @ObjectLink subModel: StorySubtitleModel;
  @Prop stageW: number = 390;
  @Prop immersive: boolean = false;
  @Prop inScope: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop pillFontSize: number = 11;
  @Prop pillPadH: number = 9;
  @Prop pillHeight: number = 30;
  @Prop minimalChrome: boolean = false;

  @StorageLink('playbackRev') playbackRev: number = 0;

  onTap: () => void = () => {};
  onLongTap: () => void = () => {};
  onTouchActive: (active: boolean) => void = () => {};

  private isActive(): boolean {
    return this.subModel.asrLoading ||
      (this.subModel.subtitleOn && this.subModel.activeSubIdx >= 0 && this.subModel.activeSubIdx < this.subModel.tracks.length);
  }

  private isAvailable(): boolean {
    return this.playbackRev >= 0 && (
      this.subModel.tracks.length > 0 ||
      this.subModel.hasCues ||
      AiClientApi.hasAsrConfig(PrefsStore.settings())
    );
  }

  build() {
    PlayerSubtitleCtrlPill({
      btnId: 'story_subtitle_btn',
      label: storyTopSubtitlePillLabel(this.subModel.asrLoading, this.stageW),
      active: this.isActive(),
      available: this.isAvailable(),
      boldInactive: false,
      fontSize: this.pillFontSize,
      padH: this.pillPadH,
      padV: 0,
      pillHeight: this.pillHeight,
      immersive: this.immersive,
      inScope: this.inScope,
      themeDark: this.themeDark,
      materialQuality: this.materialQuality,
      minimalChrome: this.minimalChrome,
      onTap: () => {
        this.onTap();
      },
      onLongTap: () => {
        this.onLongTap();
      },
      onTouchActive: (active: boolean) => {
        this.onTouchActive(active);
      }
    })
  }
}

/**
 * Story 竖屏连刷实时 CC / AI 双语字幕叠加层：
 * - 经 @ObjectLink subModel 局部刷新字幕句段，经 @StorageLink('playbackRev') 实时联动全局样式；
 * - 全程 HitTestMode.None 零触控拦截，多端几何经 storyComputeSubtitlePlacement 自动避让底部信息与互动栏。
 */
@Component
export struct StorySubtitleOverlay {
  @ObjectLink subModel: StorySubtitleModel;
  @Prop stageW: number = 390;
  @Prop stageH: number = 844;
  @Prop renderW: number = 390;
  @Prop renderH: number = 693;
  @Prop shiftUpVp: number = 0;
  @Prop topInset: number = 40;
  @Prop bottomInset: number = 20;
  @Prop aspectMode: string = 'fit';
  @Prop vrActive: boolean = false;
  @Prop pureImmersiveMode: boolean = false;
  @Prop compactViewport: boolean = false;
  @Prop ultraShortViewport: boolean = false;
  @Prop hasBottomNotice: boolean = false;
  @Prop actionRailBottomVp: number = 100;
  @Prop actionRailHeightVp: number = 264;
  @Prop actionRailWidthVp: number = 58;
  @Prop actionRailLeftSide: boolean = false;
  @Prop pureProgressBarReserveVp: number = 0;
  @Prop overlayOpacity: number = 1.0;

  @StorageLink('playbackRev') @Watch('onSettingsRev') playbackRev: number = 0;
  @State private cfg: AppSettings = PrefsStore.settings();

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
  }

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private placement(): StorySubtitlePlacement {
    return storyComputeSubtitlePlacement({
      stageW: this.stageW,
      stageH: this.stageH,
      renderW: this.renderW,
      renderH: this.renderH,
      shiftUpVp: this.shiftUpVp,
      topInset: this.topInset,
      bottomInset: this.bottomInset,
      aspectMode: this.aspectMode,
      vrActive: this.vrActive,
      pureImmersiveMode: this.pureImmersiveMode,
      compactViewport: this.compactViewport,
      ultraShortViewport: this.ultraShortViewport,
      hasBottomNotice: this.hasBottomNotice,
      actionRailBottomVp: this.actionRailBottomVp,
      actionRailHeightVp: this.actionRailHeightVp,
      actionRailWidthVp: this.actionRailWidthVp,
      actionRailLeftSide: this.actionRailLeftSide,
      subtitleBottomOffset: this.cfg.subtitleBottomOffset,
      subtitleBottomOffsetFs: this.cfg.subtitleBottomOffsetFs,
      pureProgressBarReserveVp: this.pureProgressBarReserveVp
    });
  }

  build() {
    if (
      this.subModel.subtitleOn &&
      this.subModel.activeSubIdx >= 0 &&
      (this.subModel.activeText !== '' || this.subModel.activeSecondaryText !== '')
    ) {
      Column({ space: this.cfg.subtitleSpacing }) {
        Blank()
        if (this.subModel.activeText !== '') {
          Text(this.subModel.activeText)
            .fontSize(Math.max(11, this.cfg.subtitleFontSize + this.placement().fontBoostVp))
            .fontWeight(subtitleFontWeightOf(this.cfg.subtitleFontWeight))
            .fontColor(this.cfg.subtitleTextColor)
            .textAlign(subtitleTextAlignOf(this.cfg.subtitleHorizontalAlign))
            .textShadow(subtitleTextShadowOf(this.cfg.subtitleStrokeStyle))
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding(this.cfg.subtitleBgOpacity > 0.01
              ? { left: 10, right: 10, top: 4, bottom: 4 }
              : { left: 4, right: 4, top: 2, bottom: 2 })
            .borderRadius(this.cfg.subtitleBgRadius)
            .backgroundColor(subtitleHexWithAlpha(this.cfg.subtitleBgColor, this.cfg.subtitleBgOpacity))
            .constraintSize({ maxWidth: this.cfg.subtitleMaxWidthPct + '%' })
        }
        if (this.subModel.activeSecondaryText !== '') {
          Text(this.subModel.activeSecondaryText)
            .fontSize(Math.max(10, this.cfg.secondarySubFontSize + (this.placement().fontBoostVp > 0 ? 1 : 0)))
            .fontWeight(FontWeight.Normal)
            .fontColor(this.cfg.subtitleTextColor)
            .opacity(this.cfg.secondarySubOpacity)
            .textAlign(subtitleTextAlignOf(this.cfg.subtitleHorizontalAlign))
            .textShadow(subtitleTextShadowOf(this.cfg.subtitleStrokeStyle))
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding(this.cfg.subtitleBgOpacity > 0.01
              ? { left: 9, right: 9, top: 3, bottom: 3 }
              : { left: 4, right: 4, top: 1.5, bottom: 1.5 })
            .borderRadius(this.cfg.subtitleBgRadius)
            .backgroundColor(subtitleHexWithAlpha(this.cfg.subtitleBgColor, Math.max(0, this.cfg.subtitleBgOpacity * 0.85)))
            .constraintSize({ maxWidth: Math.max(46, this.cfg.subtitleMaxWidthPct - 2) + '%' })
        }
      }
      .id('story_subtitle_overlay')
      .width('100%')
      .height('100%')
      .padding({
        left: this.placement().leftPadVp,
        right: this.placement().rightPadVp,
        bottom: this.placement().bottomPadVp
      })
      .alignItems(subtitleHorizAlignOf(this.cfg.subtitleHorizontalAlign))
      .opacity(this.overlayOpacity * this.cfg.subtitleOpacity)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}

/**
 * Story 专属 CC / AI 字幕设置抽屉宿主（独立封装 bindSheet，避免 StoryPage 新增 @Builder 触发膨胀门禁）。
 */
@Component
export struct StorySubtitleSheetHost {
  @Link open: boolean;
  @ObjectLink subModel: StorySubtitleModel;
  @Prop bottomInset: number = 20;

  buildSheetOpts: () => SheetOptions = () => ({});
  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onGenerateAsrSubtitle: () => void = () => {};
  onOpenAsrSettings: () => void = () => {};
  onExportSubtitles: (fmt: 'srt' | 'vtt') => void = () => {};

  @Builder
  private sheetBody() {
    PlayerSubtitleSheetView({
      initialTab: 'tracks',
      isStory: true,
      subtitleTracks: this.subModel.tracks,
      hasSubtitleCues: this.subModel.hasCues,
      subtitleOn: this.subModel.subtitleOn,
      activeSubIdx: this.subModel.activeSubIdx,
      secondarySubIdx: this.subModel.secondarySubIdx,
      asrLoading: this.subModel.asrLoading,
      asrHint: this.subModel.asrHint,
      asrError: this.subModel.asrError,
      bottomInset: this.bottomInset,
      onSelectSubtitleTrack: this.onSelectSubtitleTrack,
      onSelectSecondarySubtitleTrack: this.onSelectSecondarySubtitleTrack,
      onGenerateAsrSubtitle: this.onGenerateAsrSubtitle,
      onOpenAsrSettings: this.onOpenAsrSettings,
      onExportSubtitles: this.onExportSubtitles
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts())
  }
}
