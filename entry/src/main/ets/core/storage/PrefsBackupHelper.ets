import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import {
  AudioQueueSnapshot,
  AudioTrackItem,
  LocalAudioPlaylist
} from '../../common/Types';
import { AppSettings, HomeFilterConfig } from './PrefsStore';

const BACKUP_SECRETS_AAD: string = 'balabala_api_keys_v1';
const BACKUP_SECRETS_PBKDF2_ITER: number = 60000;

export interface EncryptedBackupSecrets {
  v: number;
  alg: string;
  iter: number;
  salt: string;
  iv: string;
  tag: string;
  ct: string;
}

export interface BackupSecretsPayload {
  aiApiKey: string;
  asrApiKey: string;
}

export interface BackupInspectResult {
  valid: boolean;
  hasEncryptedSecrets: boolean;
  hasPlainSecrets: boolean;
  hasSettings: boolean;
}

export interface BackupDecryptResult {
  ok: boolean;
  errorMsg: string;
  secrets: BackupSecretsPayload | null;
}

function encodeUtf8Bytes(text: string): Uint8Array {
  const enc: util.TextEncoder = new util.TextEncoder();
  return enc.encodeInto(text);
}

function decodeUtf8Bytes(bytes: Uint8Array): string {
  const dec: util.TextDecoder = util.TextDecoder.create('utf-8', { ignoreBOM: true });
  return dec.decodeToString(bytes);
}

function bytesToBase64(bytes: Uint8Array): string {
  const b64: util.Base64Helper = new util.Base64Helper();
  return b64.encodeToStringSync(bytes);
}

function base64ToBytes(raw: string): Uint8Array {
  const b64: util.Base64Helper = new util.Base64Helper();
  return b64.decodeSync(raw);
}

export function maskApiKeyPreview(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '未配置';
  }
  if (clean.length <= 8) {
    return clean.substring(0, 2) + '****';
  }
  return clean.substring(0, 4) + '****' + clean.substring(clean.length - 4);
}

export function hasAnyConfiguredApiKey(cfg: AppSettings): boolean {
  return cfg.aiApiKey.trim() !== '' || cfg.asrApiKey.trim() !== '';
}

export async function encryptBackupSecrets(
  secrets: BackupSecretsPayload,
  passphrase: string
): Promise<EncryptedBackupSecrets> {
  const pwd: string = passphrase;
  if (pwd.length < 4) {
    throw new Error('加密口令至少需要 4 位字符');
  }
  const rand: cryptoFramework.Random = cryptoFramework.createRandom();
  const saltBlob: cryptoFramework.DataBlob = rand.generateRandomSync(16);
  const ivBlob: cryptoFramework.DataBlob = rand.generateRandomSync(12);
  const kdfSpec: cryptoFramework.PBKDF2Spec = {
    algName: 'PBKDF2',
    password: encodeUtf8Bytes(pwd),
    salt: saltBlob.data,
    iterations: BACKUP_SECRETS_PBKDF2_ITER,
    keySize: 32
  };
  const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
  const derived: cryptoFramework.DataBlob = await kdf.generateSecret(kdfSpec);
  const keyGen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
  const symKey: cryptoFramework.SymKey = await keyGen.convertKey(derived);

  const gcmParams: cryptoFramework.GcmParamsSpec = {
    algName: 'GcmParamsSpec',
    iv: ivBlob,
    aad: { data: encodeUtf8Bytes(BACKUP_SECRETS_AAD) },
    authTag: { data: new Uint8Array(16) }
  };
  const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM');
  await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, symKey, gcmParams);
  const plainJson: string = JSON.stringify({
    aiApiKey: secrets.aiApiKey.trim(),
    asrApiKey: secrets.asrApiKey.trim()
  });
  const plainBlob: cryptoFramework.DataBlob = { data: encodeUtf8Bytes(plainJson) };
  const encOut: cryptoFramework.DataBlob = await cipher.update(plainBlob);
  const tagOut: cryptoFramework.DataBlob = await cipher.doFinal(null);
  return {
    v: 1,
    alg: 'PBKDF2-SHA256+AES-256-GCM',
    iter: BACKUP_SECRETS_PBKDF2_ITER,
    salt: bytesToBase64(saltBlob.data),
    iv: bytesToBase64(ivBlob.data),
    tag: bytesToBase64(tagOut.data),
    ct: bytesToBase64(encOut.data)
  };
}

export async function decryptBackupSecrets(
  enc: EncryptedBackupSecrets,
  passphrase: string
): Promise<BackupDecryptResult> {
  if (passphrase === '') {
    return { ok: false, errorMsg: '请输入备份加密口令', secrets: null };
  }
  try {
    const saltBytes: Uint8Array = base64ToBytes(enc.salt);
    const ivBytes: Uint8Array = base64ToBytes(enc.iv);
    const tagBytes: Uint8Array = base64ToBytes(enc.tag);
    const ctBytes: Uint8Array = base64ToBytes(enc.ct);
    if (saltBytes.length < 8 || ivBytes.length !== 12 || tagBytes.length !== 16 || ctBytes.length === 0) {
      return { ok: false, errorMsg: '加密密钥数据格式损坏，无法解密', secrets: null };
    }
    const iter: number = Number.isFinite(enc.iter)
      ? Math.max(1000, Math.min(500000, Math.floor(enc.iter)))
      : BACKUP_SECRETS_PBKDF2_ITER;
    const kdfSpec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: encodeUtf8Bytes(passphrase),
      salt: saltBytes,
      iterations: iter,
      keySize: 32
    };
    const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
    const derived: cryptoFramework.DataBlob = await kdf.generateSecret(kdfSpec);
    const keyGen: cryptoFramework.SymKeyGenerator = cryptoFramework.createSymKeyGenerator('AES256');
    const symKey: cryptoFramework.SymKey = await keyGen.convertKey(derived);

    const gcmParams: cryptoFramework.GcmParamsSpec = {
      algName: 'GcmParamsSpec',
      iv: { data: ivBytes },
      aad: { data: encodeUtf8Bytes(BACKUP_SECRETS_AAD) },
      authTag: { data: tagBytes }
    };
    const decoder: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM');
    await decoder.init(cryptoFramework.CryptoMode.DECRYPT_MODE, symKey, gcmParams);
    const plainOut: cryptoFramework.DataBlob = await decoder.update({ data: ctBytes });
    await decoder.doFinal(null);
    const jsonText: string = decodeUtf8Bytes(plainOut.data);
    const obj = JSON.parse(jsonText) as Record<string, Object>;
    if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
      return { ok: false, errorMsg: '解密后的密钥内容格式无效', secrets: null };
    }
    const aiKey: string = typeof obj['aiApiKey'] === 'string' ? (obj['aiApiKey'] as string).trim() : '';
    const asrKey: string = typeof obj['asrApiKey'] === 'string' ? (obj['asrApiKey'] as string).trim() : '';
    return {
      ok: true,
      errorMsg: '',
      secrets: { aiApiKey: aiKey, asrApiKey: asrKey }
    };
  } catch (_e) {
    return { ok: false, errorMsg: '口令错误或密文已损坏，请检查口令后重试', secrets: null };
  }
}

export function extractEncryptedSecretsFromObject(obj: Record<string, Object>): EncryptedBackupSecrets | null {
  const raw: Object | undefined = obj['encryptedSecrets'];
  if (raw === undefined || raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const rec = raw as Record<string, Object>;
  const salt: string = typeof rec['salt'] === 'string' ? (rec['salt'] as string) : '';
  const iv: string = typeof rec['iv'] === 'string' ? (rec['iv'] as string) : '';
  const tag: string = typeof rec['tag'] === 'string' ? (rec['tag'] as string) : '';
  const ct: string = typeof rec['ct'] === 'string' ? (rec['ct'] as string) : '';
  if (salt === '' || iv === '' || tag === '' || ct === '') {
    return null;
  }
  return {
    v: typeof rec['v'] === 'number' ? (rec['v'] as number) : 1,
    alg: typeof rec['alg'] === 'string' ? (rec['alg'] as string) : 'PBKDF2-SHA256+AES-256-GCM',
    iter: typeof rec['iter'] === 'number' ? (rec['iter'] as number) : BACKUP_SECRETS_PBKDF2_ITER,
    salt: salt,
    iv: iv,
    tag: tag,
    ct: ct
  };
}

export function inspectCloudBackupJson(raw: string): BackupInspectResult {
  const clean: string = raw.trim();
  if (clean === '') {
    return { valid: false, hasEncryptedSecrets: false, hasPlainSecrets: false, hasSettings: false };
  }
  try {
    const obj = JSON.parse(clean) as Record<string, Object>;
    if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
      return { valid: false, hasEncryptedSecrets: false, hasPlainSecrets: false, hasSettings: false };
    }
    const enc: EncryptedBackupSecrets | null = extractEncryptedSecretsFromObject(obj);
    const settingsObj: Record<string, Object> = (obj['settings'] !== undefined && typeof obj['settings'] === 'object' && !Array.isArray(obj['settings']))
      ? (obj['settings'] as Record<string, Object>)
      : obj;
    const aiPlain: string = typeof settingsObj['aiApiKey'] === 'string' ? (settingsObj['aiApiKey'] as string).trim() : '';
    const asrPlain: string = typeof settingsObj['asrApiKey'] === 'string' ? (settingsObj['asrApiKey'] as string).trim() : '';
    return {
      valid: true,
      hasEncryptedSecrets: enc !== null,
      hasPlainSecrets: aiPlain !== '' || asrPlain !== '',
      hasSettings: obj['settings'] !== undefined || Object.keys(obj).length > 0
    };
  } catch (_e) {
    return { valid: false, hasEncryptedSecrets: false, hasPlainSecrets: false, hasSettings: false };
  }
}

export function buildCloudBackupBundleJson(
  src: AppSettings,
  includeSecrets: boolean,
  blockedMids: number[],
  blockedKeywords: string[],
  encryptedSecrets: EncryptedBackupSecrets | null = null
): string {
  const cloned = JSON.parse(JSON.stringify(src)) as AppSettings;
  // WebDAV 应用密码始终不随备份明文流出；启用加密密钥时亦严格清空明文字段，仅写入 AES-256-GCM 密文块
  cloned.webDavPass = '';
  if (!includeSecrets || encryptedSecrets !== null) {
    cloned.aiApiKey = '';
    cloned.asrApiKey = '';
  }
  const bundle: Record<string, Object> = {};
  bundle['schema'] = 'balabala_backup_v1';
  bundle['exportedAt'] = Date.now();
  bundle['settings'] = cloned as Object;
  bundle['blockedMids'] = blockedMids as Object;
  bundle['blockedKeywords'] = blockedKeywords as Object;
  if (encryptedSecrets !== null) {
    bundle['encryptedSecrets'] = encryptedSecrets as Object;
  }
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
  bundle['blockSoftAdDyn'] = cfg.blockSoftAdDyn as Object;
  bundle['blockChargeDyn'] = cfg.blockChargeDyn as Object;
  bundle['blockDynVideo'] = cfg.blockDynVideo as Object;
  bundle['blockDynLive'] = cfg.blockDynLive as Object;
  bundle['blockGoodsComment'] = cfg.blockGoodsComment as Object;
  bundle['blockSoftAdComment'] = cfg.blockSoftAdComment as Object;
  bundle['aiCommentFilterMode'] = cfg.aiCommentFilterMode as Object;
  bundle['aiCommentEngine'] = cfg.aiCommentEngine as Object;
  bundle['aiCommentThreshold'] = cfg.aiCommentThreshold as Object;
  bundle['aiCommentAvatarScan'] = cfg.aiCommentAvatarScan as Object;
  bundle['dafeiyuTier'] = cfg.dafeiyuTier as Object;
  bundle['dafeiyuSubMode'] = cfg.dafeiyuSubMode as Object;
  bundle['dafeiyuWords'] = cfg.dafeiyuWords as Object;
  bundle['dafeiyuNames'] = cfg.dafeiyuNames as Object;
  bundle['dafeiyuShowCount'] = cfg.dafeiyuShowCount as Object;
  bundle['accountBlockSyncMode'] = cfg.accountBlockSyncMode as Object;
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
    if (typeof obj['blockSoftAdDyn'] === 'boolean') {
      cfg.blockSoftAdDyn = obj['blockSoftAdDyn'] as boolean;
    }
    if (typeof obj['blockChargeDyn'] === 'boolean') {
      cfg.blockChargeDyn = obj['blockChargeDyn'] as boolean;
    }
    if (typeof obj['blockDynVideo'] === 'boolean') {
      cfg.blockDynVideo = obj['blockDynVideo'] as boolean;
    }
    if (typeof obj['blockDynLive'] === 'boolean') {
      cfg.blockDynLive = obj['blockDynLive'] as boolean;
    }
    if (typeof obj['blockGoodsComment'] === 'boolean') {
      cfg.blockGoodsComment = obj['blockGoodsComment'] as boolean;
    }
    if (typeof obj['blockSoftAdComment'] === 'boolean') {
      cfg.blockSoftAdComment = obj['blockSoftAdComment'] as boolean;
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
    if (typeof obj['accountBlockSyncMode'] === 'string') {
      cfg.accountBlockSyncMode = (obj['accountBlockSyncMode'] as string) === 'ask' ? 'ask' : 'local_only';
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
