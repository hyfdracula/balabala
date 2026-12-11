import {
  AudioQueueSnapshot,
  AudioTrackItem,
  LocalAudioPlaylist
} from '../../common/Types';
import { AppSettings, HomeFilterConfig } from './PrefsStore';

export function buildCloudBackupBundleJson(
  src: AppSettings,
  includeSecrets: boolean,
  blockedMids: number[],
  blockedKeywords: string[]
): string {
  const cloned = JSON.parse(JSON.stringify(src)) as AppSettings;
  if (!includeSecrets) {
    cloned.aiApiKey = '';
    cloned.asrApiKey = '';
    cloned.webDavPass = '';
  }
  const bundle: Record<string, Object> = {};
  bundle['schema'] = 'balabala_backup_v1';
  bundle['exportedAt'] = Date.now();
  bundle['settings'] = cloned as Object;
  bundle['blockedMids'] = blockedMids as Object;
  bundle['blockedKeywords'] = blockedKeywords as Object;
  return JSON.stringify(bundle, null, 2);
}

export function buildFilterRulesBundleJson(cfg: AppSettings, blockedMids: number[]): string {
  const bundle: Record<string, Object> = {};
  bundle['schema'] = 'balabala_filter_rules_v1';
  bundle['homeFilter'] = cfg.homeFilter as Object;
  bundle['dynBlockedKeywords'] = cfg.dynBlockedKeywords as Object;
  bundle['replyBlockedKeywords'] = cfg.replyBlockedKeywords as Object;
  bundle['replyMinLevel'] = cfg.replyMinLevel as Object;
  bundle['blockGoodsDyn'] = cfg.blockGoodsDyn as Object;
  bundle['blockChargeDyn'] = cfg.blockChargeDyn as Object;
  bundle['blockDynVideo'] = cfg.blockDynVideo as Object;
  bundle['blockGoodsComment'] = cfg.blockGoodsComment as Object;
  bundle['aiCommentFilterMode'] = cfg.aiCommentFilterMode as Object;
  bundle['aiCommentEngine'] = cfg.aiCommentEngine as Object;
  bundle['aiCommentThreshold'] = cfg.aiCommentThreshold as Object;
  bundle['aiCommentAvatarScan'] = cfg.aiCommentAvatarScan as Object;
  bundle['dafeiyuTier'] = cfg.dafeiyuTier as Object;
  bundle['dafeiyuSubMode'] = cfg.dafeiyuSubMode as Object;
  bundle['dafeiyuWords'] = cfg.dafeiyuWords as Object;
  bundle['dafeiyuNames'] = cfg.dafeiyuNames as Object;
  bundle['dafeiyuShowCount'] = cfg.dafeiyuShowCount as Object;
  bundle['danmakuBlockedWords'] = cfg.danmakuBlockedWords as Object;
  bundle['blockedMids'] = blockedMids as Object;
  bundle['upRemarks'] = cfg.upRemarks as Object;
  return JSON.stringify(bundle, null, 2);
}

export interface ParsedFilterRulesResult {
  ok: boolean;
  blockedMids: number[] | null;
}

export function applyImportedFilterRulesToSettings(raw: string, cfg: AppSettings): ParsedFilterRulesResult {
  const clean: string = raw.trim();
  if (clean === '') {
    return { ok: false, blockedMids: null };
  }
  try {
    const obj = JSON.parse(clean) as Record<string, Object>;
    if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
      return { ok: false, blockedMids: null };
    }
    if (obj['homeFilter'] !== undefined && typeof obj['homeFilter'] === 'object') {
      const hf = obj['homeFilter'] as HomeFilterConfig;
      if (Array.isArray(hf.blockedKeywords)) {
        cfg.homeFilter.blockedKeywords = hf.blockedKeywords;
      }
      if (Array.isArray(hf.onlyKeywords)) {
        cfg.homeFilter.onlyKeywords = hf.onlyKeywords;
      }
      if (Array.isArray(hf.blockedUps)) {
        cfg.homeFilter.blockedUps = hf.blockedUps;
      }
      if (Array.isArray(hf.whitelistUps)) {
        cfg.homeFilter.whitelistUps = hf.whitelistUps;
      }
      if (Array.isArray(hf.blockedZones)) {
        cfg.homeFilter.blockedZones = hf.blockedZones;
      }
      if (Array.isArray(hf.onlyZones)) {
        cfg.homeFilter.onlyZones = hf.onlyZones;
      }
      if (typeof hf.enabled === 'boolean') {
        cfg.homeFilter.enabled = hf.enabled;
      }
    }
    if (Array.isArray(obj['dynBlockedKeywords'])) {
      cfg.dynBlockedKeywords = obj['dynBlockedKeywords'] as string[];
    }
    if (Array.isArray(obj['replyBlockedKeywords'])) {
      cfg.replyBlockedKeywords = obj['replyBlockedKeywords'] as string[];
    }
    if (typeof obj['replyMinLevel'] === 'number') {
      cfg.replyMinLevel = Math.max(0, Math.min(6, Math.floor(obj['replyMinLevel'] as number)));
    }
    if (typeof obj['blockGoodsDyn'] === 'boolean') {
      cfg.blockGoodsDyn = obj['blockGoodsDyn'] as boolean;
    }
    if (typeof obj['blockChargeDyn'] === 'boolean') {
      cfg.blockChargeDyn = obj['blockChargeDyn'] as boolean;
    }
    if (typeof obj['blockDynVideo'] === 'boolean') {
      cfg.blockDynVideo = obj['blockDynVideo'] as boolean;
    }
    if (typeof obj['blockGoodsComment'] === 'boolean') {
      cfg.blockGoodsComment = obj['blockGoodsComment'] as boolean;
    }
    if (typeof obj['aiCommentFilterMode'] === 'string') {
      const aiMode: string = obj['aiCommentFilterMode'] as string;
      if (aiMode === 'off' || aiMode === 'fold' || aiMode === 'hide' || aiMode === 'tag') {
        cfg.aiCommentFilterMode = aiMode;
      }
    }
    if (typeof obj['aiCommentEngine'] === 'string') {
      const aiEng: string = obj['aiCommentEngine'] as string;
      if (aiEng === 'smart' || aiEng === 'dafeiyu' || aiEng === 'both') {
        cfg.aiCommentEngine = aiEng;
      }
    }
    if (typeof obj['aiCommentThreshold'] === 'number' && Number.isFinite(obj['aiCommentThreshold'] as number)) {
      cfg.aiCommentThreshold = Math.max(20, Math.min(95, Math.round(obj['aiCommentThreshold'] as number)));
    }
    if (typeof obj['aiCommentAvatarScan'] === 'boolean') {
      cfg.aiCommentAvatarScan = obj['aiCommentAvatarScan'] as boolean;
    }
    if (typeof obj['dafeiyuTier'] === 'string') {
      const dt: string = obj['dafeiyuTier'] as string;
      if (dt === 'cup' || dt === 'standard' || dt === 'kill' || dt === 'atonly') {
        cfg.dafeiyuTier = dt;
      }
    }
    if (typeof obj['dafeiyuSubMode'] === 'string') {
      const ds: string = obj['dafeiyuSubMode'] as string;
      if (ds === 'only' || ds === 'whole' || ds === 'none') {
        cfg.dafeiyuSubMode = ds;
      }
    }
    if (Array.isArray(obj['dafeiyuWords'])) {
      const rawW = obj['dafeiyuWords'] as Object[];
      const cleanW: string[] = [];
      const seenW: Set<string> = new Set<string>();
      for (let i = 0; i < rawW.length && cleanW.length < 1000; i++) {
        const w: string = String(rawW[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
        const lw: string = w.toLowerCase();
        if (w !== '' && !seenW.has(lw)) {
          seenW.add(lw);
          cleanW.push(w);
        }
      }
      cfg.dafeiyuWords = cleanW;
    }
    if (Array.isArray(obj['dafeiyuNames'])) {
      const rawN = obj['dafeiyuNames'] as Object[];
      const cleanN: string[] = [];
      const seenN: Set<string> = new Set<string>();
      for (let i = 0; i < rawN.length && cleanN.length < 1000; i++) {
        const n: string = String(rawN[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
        const ln: string = n.toLowerCase();
        if (n !== '' && !seenN.has(ln)) {
          seenN.add(ln);
          cleanN.push(n);
        }
      }
      cfg.dafeiyuNames = cleanN;
    }
    if (typeof obj['dafeiyuShowCount'] === 'boolean') {
      cfg.dafeiyuShowCount = obj['dafeiyuShowCount'] as boolean;
    }
    if (Array.isArray(obj['danmakuBlockedWords'])) {
      cfg.danmakuBlockedWords = obj['danmakuBlockedWords'] as string[];
    }
    const nextBlockedMids: number[] | null = Array.isArray(obj['blockedMids'])
      ? (obj['blockedMids'] as number[])
      : null;
    if (obj['upRemarks'] !== undefined && typeof obj['upRemarks'] === 'object' && !Array.isArray(obj['upRemarks'])) {
      const rm = obj['upRemarks'] as Record<string, string>;
      const ks: string[] = Object.keys(rm);
      for (let i = 0; i < ks.length; i++) {
        if (typeof rm[ks[i]] === 'string' && rm[ks[i]].trim() !== '') {
          cfg.upRemarks[ks[i]] = rm[ks[i]].trim();
        }
      }
    }
    return { ok: true, blockedMids: nextBlockedMids };
  } catch (_e) {
    return { ok: false, blockedMids: null };
  }
}

export function parseLocalAudioPlaylistsJson(raw: string): LocalAudioPlaylist[] {
  if (raw === '') {
    return [];
  }
  try {
    const arr = JSON.parse(raw) as LocalAudioPlaylist[];
    if (!Array.isArray(arr)) {
      return [];
    }
    const out: LocalAudioPlaylist[] = [];
    for (let i = 0; i < arr.length; i++) {
      const pl: LocalAudioPlaylist = arr[i];
      if (pl !== null && typeof pl === 'object' && typeof pl.id === 'string' && pl.id !== '') {
        out.push({
          id: pl.id,
          name: typeof pl.name === 'string' && pl.name.trim() !== '' ? pl.name.trim() : '我的歌单',
          cover: typeof pl.cover === 'string' ? pl.cover : '',
          createdAt: typeof pl.createdAt === 'number' ? pl.createdAt : 0,
          updatedAt: typeof pl.updatedAt === 'number' ? pl.updatedAt : 0,
          tracks: Array.isArray(pl.tracks) ? pl.tracks : []
        });
      }
    }
    return out;
  } catch (_e) {
    return [];
  }
}

export function parseAudioQueueSnapshotJson(raw: string): AudioQueueSnapshot | null {
  if (raw === '') {
    return null;
  }
  try {
    const snap = JSON.parse(raw) as AudioQueueSnapshot;
    if (snap === null || typeof snap !== 'object' || !Array.isArray(snap.queue) || snap.queue.length === 0) {
      return null;
    }
    return {
      queue: snap.queue,
      index: typeof snap.index === 'number' ? Math.max(0, Math.min(snap.queue.length - 1, Math.floor(snap.index))) : 0,
      positionMs: typeof snap.positionMs === 'number' && snap.positionMs > 0 ? Math.floor(snap.positionMs) : 0,
      loopMode: (snap.loopMode === 'single' || snap.loopMode === 'random' || snap.loopMode === 'list') ? snap.loopMode : 'list',
      speed: typeof snap.speed === 'number' && snap.speed >= 0.5 && snap.speed <= 2.0 ? snap.speed : 1.0
    };
  } catch (_e) {
    return null;
  }
}

export function serializeAudioQueueSnapshot(snap: AudioQueueSnapshot): string {
  const cappedQueue: AudioTrackItem[] = snap.queue.length > 100 ? snap.queue.slice(0, 100) : snap.queue;
  const clampedIdx: number = Math.max(0, Math.min(cappedQueue.length - 1, snap.index));
  const cleanSnap: AudioQueueSnapshot = {
    queue: cappedQueue,
    index: clampedIdx,
    positionMs: Math.max(0, Math.floor(snap.positionMs)),
    loopMode: snap.loopMode,
    speed: snap.speed
  };
  return JSON.stringify(cleanSnap);
}
