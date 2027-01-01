import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';
import {
  AudioQueueSnapshot,
  AudioTrackItem,
  AudioUpSourceContinuation,
  ListenUpSourceItem,
  LocalAudioPlaylist
} from '../../common/Types';
import {
  normalizeAudioUpSourceContinuation,
  normalizeListenUpSources
} from '../../feature/listen/ListenUpSourceRules';
import {
  AUDIO_QUEUE_SNAPSHOT_MAX_ITEMS,
  AudioQueueWindowSlice,
  sliceAudioQueueWindow
} from '../player/AudioResumeRules';
import { normalizeAudioLoopMode } from '../player/AudioLoopModeRules';
import { normalizeDynLotteryFilterMode } from '../filter/DynamicLotteryRules';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile
} from './PrefsStore';
import {
  mergeBlockedEntryMetadata,
  normalizeBlockedAtMs,
  normalizeLocalBlacklistSort,
  sanitizeBlockedUpNote
} from '../filter/LocalBlacklistHelper';
import {
  normalizeHomeFilterProfile,
  normalizeHomeFilterProfiles,
  resolveValidActiveProfileId
} from '../filter/HomeFilterProfileRules';

const BACKUP_SECRETS_AAD: string = 'balabala_api_keys_v1';
const BACKUP_SECRETS_PBKDF2_ITER: number = 60000;

export const BACKUP_SCHEMA_V1: string = 'balabala_backup_v1';
export const BACKUP_SCHEMA_VERSION: number = 1;
export const FILTER_RULES_SCHEMA_V1: string = 'balabala_filter_rules_v1';
export const FILTER_RULES_SCHEMA_VERSION: number = 1;

export type BackupImportStrategy = 'merge' | 'overwrite';
export type BackupPayloadKind = 'full_bundle' | 'legacy_settings' | 'filter_rules' | 'invalid';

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
  kind: BackupPayloadKind;
  schema: string;
  schemaVersion: number;
  isNewerSchema: boolean;
  exportedAt: number;
  recognizedSettingCount: number;
  unknownSettingCount: number;
  blockedMidCount: number;
  blockedKeywordCount: number;
  upRemarkCount: number;
  hasEncryptedSecrets: boolean;
  hasPlainSecrets: boolean;
  hasSettings: boolean;
  errorMsg: string;
  warningMsg: string;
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

const FILTER_RULE_KEYS: string[] = [
  'homeFilter', 'dynBlockedKeywords', 'replyBlockedKeywords', 'replyMinLevel',
  'blockGoodsDyn', 'blockSoftAdDyn', 'blockChargeDyn', 'blockDynVideo', 'blockDynLive', 'dynLotteryFilterMode',
  'blockGoodsComment', 'blockSoftAdComment',
  'aiCommentFilterMode', 'aiCommentEngine', 'aiCommentThreshold', 'aiCommentAvatarScan',
  'dafeiyuTier', 'dafeiyuSubMode', 'dafeiyuWords', 'dafeiyuNames', 'dafeiyuShowCount',
  'accountBlockSyncMode', 'localBlacklistSort', 'danmakuBlockedWords', 'blockedMids', 'upRemarks'
];

const FALLBACK_KNOWN_SETTING_KEYS: string[] = [
  'themeMode', 'pureBlackDark', 'accentId', 'fontScale', 'uiScale', 'pcUiScale', 'pcImmersiveTitleBar', 'hdsOn', 'materialQuality',
  'dockGlassStrength', 'floatingGlassInvertMode', 'playerGlassTier', 'glassDockOn', 'glassTopBarOn', 'glassCommentOn', 'commentTouchLight', 'glassSheetOn', 'glassStoryRailOn', 'commentSendImmersive', 'topBarMaskStyle', 'bottomBarMaskStyle', 'motionMode', 'animationSpeed', 'homeLayout', 'homeColumns', 'topBarWidth',
  'dockWidth', 'dockLayout', 'dockAutoHide', 'dockAlwaysShow', 'dockActiveBg', 'dockBottomOffsetVp', 'dockFollowSystemScale', 'dockFollowSystemHeight', 'dockDynamicBadgeMode', 'tabletNavMode', 'dockCustomOn', 'wifiQuality', 'cellularQuality',
  'hdrPlayEnabled', 'dolbyVisionMode', 'preferVideoCodec', 'playerEngine', 'cdnNode', 'gesturePreset', 'doubleTapAction',
  'brightnessHaptics', 'seekHaptics', 'appIcon', 'launchSplashIconMode', 'launchSplashCoverChoreo',
  'homeBgMode', 'homeBgLocalPath', 'homeBgRandomPath', 'homeBgColor', 'homeBgOpacity', 'homeBgDim', 'homeBgPosX', 'homeBgPosY',
  'longPressSpeed', 'longPressHideControls', 'longPressHudScalePct', 'longPressHudShowSpeeds', 'longPressHudShowHint', 'longPressHudAutoHideMode', 'longPressHudAutoHideMs', 'sponsorBlockOn', 'sponsorShowBarSegments', 'sponsorSkipFadeOn', 'homeFilter', 'dynLayout', 'dynSwipeMode', 'dynDetailTopBarAutoHide', 'blockDynLive', 'dynLotteryFilterMode',
  'blockSoftAdDyn', 'blockSoftAdComment', 'localBlacklistSort', 'commentCardSpacing', 'commentCopyMode', 'mainCommentInputMode', 'commentWordSearch', 'subReplyInputMode', 'subReplyShowRoot', 'aiSummaryOn', 'danmakuOn',
  'danmakuOpacity', 'danmakuFontScale', 'storyDanmakuFontScale', 'danmakuAvoidTopControls', 'storyDanmakuOn', 'storyPureShowDanmaku', 'subtitleOn', 'storySubtitleOn', 'webDavUrl', 'webDavRemoteDir', 'webDavAutoSync', 'webDavPullOnStartup',
  'fullscreenAutoRotate',
  'simpleSettingsMode', 'exitConfirmMode', 'upRemarks', 'playerLayout', 'playerActionBar', 'playerPanelLayoutMode',
  'mineModules', 'searchLandingOrder', 'listenPlaylistOrder', 'homeTabs', 'homeZonePinned', 'liveAreaOrder', 'audioOnlyMode', 'autoBgListenOnLeave', 'liveBgPlay', 'liveAutoPlayOnEnter', 'liveAutoBgListenOnLeave', 'playerSubRoutePlayMode', 'audioMiniRightMode', 'audioMiniRightYRatio', 'audioMiniExpandAnimOn', 'verticalLandscapeFsBtn', 'playerFsOrientSwitchBtn', 'landscapeFsSwipeDownPortrait', 'playerSwipeDownStory', 'playerLandscapeStoryBtn', 'pinchFullscreenMode',
  'playerSeasonShowPreview', 'playerInfoBoxStyle', 'playerPanelTopRounded', 'homeCoverAspectRatio', 'homeCoverMarginEnabled', 'homeCoverMarginVp', 'immersiveCoverOn', 'immersiveCoverAutoPlay', 'immersiveCoverInterestRandom', 'showVideoBgmEntry', 'playerIntroWrapChips', 'playerIntroCollapseChips', 'playerIntroCollapseChapters', 'showVideoTags', 'portraitVideoPullExpand', 'portraitVideoDefaultExpand', 'playerCommentSwipeCollapse', 'playerCommentSwipeFreeDock', 'playerHideStatusBar', 'largeScreenDirectFullscreen', 'lockNonPlayerPortrait', 'playerNonFsFillAdaptive', 'playerLandscapeFsFillKeepFit', 'keepScreenOn', 'playerToastHintsOn', 'showControlsOnAutoPlay', 'playerShowCover', 'storyCompleteMode', 'autoPlayNext', 'portraitFsNoAutoNextRelated', 'playLoopMode', 'pauseAutoNextOnComments', 'storySideVerticalGesture', 'storyRailLayout', 'storyTapMode', 'storyTwoFingerImmersive', 'storyHideImmersiveBtn', 'storyCardHeroTransition', 'showCoverViewCount', 'showCoverPubTime', 'defaultCacheQuality', 'bgOfflineDownload', 'autoSaveCacheToGallery', 'imageSaveLocation', 'offlinePlayExpandList', 'carAutoLargeScreen', 'openBiliLinks', 'clipboardLinkPrompt', 'clipboardLinkPromptScope',
  'wechatShareAppId', 'wechatShareStyle', 'wechatShareScene', 'widgetDataSource', 'liveAudioBoostMode', 'volumeSlideSensitivity', 'seekPreviewStyle', 'slideSeekStepSec',
  'tapCurrentTabRefresh', 'autoCheckUpdate'
];

function emptyInspectResult(errorMsg: string): BackupInspectResult {
  return {
    valid: false,
    kind: 'invalid',
    schema: '',
    schemaVersion: 0,
    isNewerSchema: false,
    exportedAt: 0,
    recognizedSettingCount: 0,
    unknownSettingCount: 0,
    blockedMidCount: 0,
    blockedKeywordCount: 0,
    upRemarkCount: 0,
    hasEncryptedSecrets: false,
    hasPlainSecrets: false,
    hasSettings: false,
    errorMsg: errorMsg,
    warningMsg: ''
  };
}

function isPlainRecord(v: Object | undefined | null): boolean {
  return v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v);
}

function pad2(n: number): string {
  return n < 10 ? ('0' + String(n)) : String(n);
}

export function buildBackupExportFileName(
  kind: 'full' | 'rules',
  encryptedSecrets: boolean = false,
  nowMs: number = Date.now()
): string {
  const safeTs: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : Date.now();
  const d: Date = new Date(safeTs);
  const stamp: string = String(d.getFullYear()) +
    pad2(d.getMonth() + 1) +
    pad2(d.getDate()) + '_' +
    pad2(d.getHours()) +
    pad2(d.getMinutes()) +
    pad2(d.getSeconds());
  if (kind === 'rules') {
    return 'balabala_filter_rules_' + stamp + '.json';
  }
  return (encryptedSecrets ? 'balabala_settings_enc_' : 'balabala_settings_') + stamp + '.json';
}

export function formatBackupExportTimeLabel(tsMs: number): string {
  if (!Number.isFinite(tsMs) || tsMs <= 0) {
    return '';
  }
  const d: Date = new Date(tsMs);
  if (Number.isNaN(d.getTime())) {
    return '';
  }
  return String(d.getFullYear()) + '-' +
    pad2(d.getMonth() + 1) + '-' +
    pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' +
    pad2(d.getMinutes());
}

export function sanitizeBackupFontPath(rawPath: string): string {
  const clean: string = rawPath.trim();
  if (clean === '') {
    return '';
  }
  const normalized: string = clean.replace(/\\/g, '/');
  const slashIdx: number = normalized.lastIndexOf('/');
  const base: string = slashIdx >= 0 ? normalized.substring(slashIdx + 1).trim() : normalized;
  if (base === '' || base === '.' || base === '..') {
    return '';
  }
  return base;
}

function parseSchemaVersion(schema: string, explicitVer: Object | undefined): number {
  if (typeof explicitVer === 'number' && Number.isFinite(explicitVer) && explicitVer >= 1) {
    return Math.floor(explicitVer);
  }
  const m: RegExpMatchArray | null = schema.match(/_v(\d+)$/i);
  if (m !== null && m.length > 1) {
    const parsed: number = Number(m[1]);
    if (Number.isFinite(parsed) && parsed >= 1) {
      return Math.floor(parsed);
    }
  }
  return schema !== '' ? 1 : 0;
}

function countUpRemarksInObj(rawRemarks: Object | undefined): number {
  if (!isPlainRecord(rawRemarks)) {
    return 0;
  }
  const rec = rawRemarks as Record<string, Object>;
  const ks: string[] = Object.keys(rec);
  let count: number = 0;
  for (let i = 0; i < ks.length; i++) {
    const v: Object | undefined = rec[ks[i]];
    if (typeof v === 'string' && (v as string).trim() !== '') {
      count += 1;
    }
  }
  return count;
}

export function inspectCloudBackupJson(raw: string, knownSettingKeys?: string[]): BackupInspectResult {
  const clean: string = raw.trim();
  if (clean === '') {
    return emptyInspectResult('备份内容为空');
  }
  try {
    const parsedUnknown: Object = JSON.parse(clean) as Object;
    if (!isPlainRecord(parsedUnknown)) {
      return emptyInspectResult('JSON 顶层必须是对象，请确认选择了有效的 BalaBala 配置文件');
    }
    const obj = parsedUnknown as Record<string, Object>;
    const schema: string = typeof obj['schema'] === 'string' ? (obj['schema'] as string).trim() : '';
    const exportedAt: number = (typeof obj['exportedAt'] === 'number' && Number.isFinite(obj['exportedAt'] as number))
      ? Math.floor(obj['exportedAt'] as number)
      : 0;
    const schemaVersion: number = parseSchemaVersion(schema, obj['schemaVersion']);

    // 明确识别独立屏蔽规则包，避免误当作全量配置导入导致其他设置被重置
    if (schema.startsWith('balabala_filter_rules_v')) {
      let matchedFilterKeys: number = 0;
      for (let i = 0; i < FILTER_RULE_KEYS.length; i++) {
        if (obj[FILTER_RULE_KEYS[i]] !== undefined) {
          matchedFilterKeys += 1;
        }
      }
      const blockedMidCount: number = Array.isArray(obj['blockedMids']) ? (obj['blockedMids'] as Object[]).length : 0;
      const upRemarkCount: number = countUpRemarksInObj(obj['upRemarks']);
      const isNewer: boolean = schemaVersion > FILTER_RULES_SCHEMA_VERSION;
      return {
        valid: matchedFilterKeys > 0,
        kind: 'filter_rules',
        schema: schema,
        schemaVersion: schemaVersion,
        isNewerSchema: isNewer,
        exportedAt: exportedAt,
        recognizedSettingCount: matchedFilterKeys,
        unknownSettingCount: 0,
        blockedMidCount: blockedMidCount,
        blockedKeywordCount: 0,
        upRemarkCount: upRemarkCount,
        hasEncryptedSecrets: false,
        hasPlainSecrets: false,
        hasSettings: false,
        errorMsg: matchedFilterKeys > 0 ? '' : '屏蔽规则文件内容为空或损坏',
        warningMsg: isNewer ? ('该规则包由更新版本导出（v' + String(schemaVersion) + '），将兼容导入当前支持的规则项') : ''
      };
    }

    // 若带有 schema 字段但不是 BalaBala 配置备份格式，直接拦截
    if (schema !== '' && !schema.startsWith('balabala_backup_v')) {
      return emptyInspectResult('不支持的配置文件格式（schema: ' + schema + '），请确认选择的是 BalaBala 备份文件');
    }

    const hasSettingsProp: boolean = obj['settings'] !== undefined;
    if (hasSettingsProp && !isPlainRecord(obj['settings'])) {
      return emptyInspectResult('备份文件中的 settings 字段格式无效，已中止导入以保护本机配置');
    }

    const isFullBundle: boolean = schema.startsWith('balabala_backup_v') || hasSettingsProp;
    if (schema.startsWith('balabala_backup_v') && !hasSettingsProp) {
      return emptyInspectResult('备份文件缺少 settings 配置体，已中止导入');
    }

    const settingsObj: Record<string, Object> = hasSettingsProp
      ? (obj['settings'] as Record<string, Object>)
      : obj;

    const keyWhitelist: string[] = (knownSettingKeys !== undefined && knownSettingKeys.length > 0)
      ? knownSettingKeys
      : FALLBACK_KNOWN_SETTING_KEYS;
    const knownSet: Set<string> = new Set<string>(keyWhitelist);
    const settingKeys: string[] = Object.keys(settingsObj);
    let recognizedCount: number = 0;
    let unknownCount: number = 0;
    for (let i = 0; i < settingKeys.length; i++) {
      const k: string = settingKeys[i];
      if (knownSet.has(k)) {
        recognizedCount += 1;
      } else {
        unknownCount += 1;
      }
    }

    if (recognizedCount === 0) {
      return emptyInspectResult('未识别到有效的 BalaBala 配置项，请确认选择了正确的备份 JSON 文件');
    }

    const enc: EncryptedBackupSecrets | null = extractEncryptedSecretsFromObject(obj);
    const aiPlain: string = typeof settingsObj['aiApiKey'] === 'string' ? (settingsObj['aiApiKey'] as string).trim() : '';
    const asrPlain: string = typeof settingsObj['asrApiKey'] === 'string' ? (settingsObj['asrApiKey'] as string).trim() : '';
    const blockedMidCount: number = Array.isArray(obj['blockedMids']) ? (obj['blockedMids'] as Object[]).length : 0;
    const blockedKeywordCount: number = Array.isArray(obj['blockedKeywords']) ? (obj['blockedKeywords'] as Object[]).length : 0;
    const upRemarkCount: number = countUpRemarksInObj(settingsObj['upRemarks']);
    const isNewerSchema: boolean = isFullBundle && schemaVersion > BACKUP_SCHEMA_VERSION;
    let warningMsg: string = '';
    if (isNewerSchema) {
      warningMsg = '该备份由更新版本导出（v' + String(schemaVersion) + '），将兼容导入当前版本支持的配置项并忽略未识别字段';
    } else if (unknownCount > 0 && isFullBundle) {
      warningMsg = '包含 ' + String(unknownCount) + ' 项当前版本未识别字段，导入时将自动安全跳过';
    }

    return {
      valid: true,
      kind: isFullBundle ? 'full_bundle' : 'legacy_settings',
      schema: schema !== '' ? schema : 'legacy_settings',
      schemaVersion: schemaVersion,
      isNewerSchema: isNewerSchema,
      exportedAt: exportedAt,
      recognizedSettingCount: recognizedCount,
      unknownSettingCount: unknownCount,
      blockedMidCount: blockedMidCount,
      blockedKeywordCount: blockedKeywordCount,
      upRemarkCount: upRemarkCount,
      hasEncryptedSecrets: enc !== null,
      hasPlainSecrets: aiPlain !== '' || asrPlain !== '',
      hasSettings: true,
      errorMsg: '',
      warningMsg: warningMsg
    };
  } catch (_e) {
    return emptyInspectResult('JSON 语法格式无效，请检查文件内容是否完整');
  }
}

// 无时间戳的旧文件和更新版本的格式仍可手动检查导入，不参与静默覆盖。
export function isNewerWebDavBackup(info: BackupInspectResult, lastSyncAt: number): boolean {
  return info.valid && info.kind === 'full_bundle' && info.schema === BACKUP_SCHEMA_V1 &&
    info.schemaVersion === BACKUP_SCHEMA_VERSION && info.exportedAt > Math.max(0, lastSyncAt);
}

export function keepLocalWebDavSettings(prev: AppSettings, next: AppSettings, startup: boolean): void {
  // 所有导入入口均须在首次落盘前保留本机选择，避免变更监听短暂开启上传。
  next.webDavAutoSync = prev.webDavAutoSync;
  next.webDavPullOnStartup = prev.webDavPullOnStartup;
  if (startup || prev.webDavPullOnStartup || prev.webDavAutoSync) {
    next.webDavUrl = prev.webDavUrl;
    next.webDavRemoteDir = prev.webDavRemoteDir;
    next.webDavUser = prev.webDavUser;
    next.webDavPass = prev.webDavPass;
    next.webDavFileName = prev.webDavFileName;
    next.webDavBackupApiKeys = prev.webDavBackupApiKeys;
    next.webDavLastSyncAt = prev.webDavLastSyncAt;
  }
  if (!startup) {
    return;
  }
  // 不把本机密钥、私人 ID 带到备份指定的其他服务，也不接收备份里的明文密钥。
  next.aiApiKey = prev.aiApiKey;
  next.aiBaseUrl = prev.aiBaseUrl;
  next.aiProvider = prev.aiProvider;
  next.asrApiKey = prev.asrApiKey;
  next.asrBaseUrl = prev.asrBaseUrl;
  next.asrProvider = prev.asrProvider;
  next.sponsorUserId = prev.sponsorUserId;
  next.sponsorBlockServer = prev.sponsorBlockServer;
  next.appIcon = prev.appIcon;
}

export function inspectFilterRulesJson(raw: string): BackupInspectResult {
  const clean: string = raw.trim();
  if (clean === '') {
    return emptyInspectResult('规则内容为空');
  }
  try {
    const parsedUnknown: Object = JSON.parse(clean) as Object;
    if (!isPlainRecord(parsedUnknown)) {
      return emptyInspectResult('JSON 顶层必须是对象');
    }
    const obj = parsedUnknown as Record<string, Object>;
    const schema: string = typeof obj['schema'] === 'string' ? (obj['schema'] as string).trim() : '';
    const exportedAt: number = (typeof obj['exportedAt'] === 'number' && Number.isFinite(obj['exportedAt'] as number))
      ? Math.floor(obj['exportedAt'] as number)
      : 0;
    const schemaVersion: number = parseSchemaVersion(schema, obj['schemaVersion']);

    // 支持直接导入 balabala_filter_rules_v1，也兼容从 balabala_backup_v1 提取屏蔽规则子集
    const sourceObj: Record<string, Object> = (schema.startsWith('balabala_backup_v') && isPlainRecord(obj['settings']))
      ? (obj['settings'] as Record<string, Object>)
      : obj;

    let matched: number = 0;
    for (let i = 0; i < FILTER_RULE_KEYS.length; i++) {
      const k: string = FILTER_RULE_KEYS[i];
      if (sourceObj[k] !== undefined || (k === 'blockedMids' && obj['blockedMids'] !== undefined)) {
        matched += 1;
      }
    }
    if (matched === 0) {
      return emptyInspectResult('未识别到有效的屏蔽与过滤规则字段');
    }
    const blockedMidCount: number = Array.isArray(obj['blockedMids'])
      ? (obj['blockedMids'] as Object[]).length
      : (Array.isArray(sourceObj['blockedMids']) ? (sourceObj['blockedMids'] as Object[]).length : 0);
    const upRemarkCount: number = countUpRemarksInObj(sourceObj['upRemarks']);
    const isNewer: boolean = schema.startsWith('balabala_filter_rules_v') && schemaVersion > FILTER_RULES_SCHEMA_VERSION;
    let warn: string = '';
    if (schema.startsWith('balabala_backup_v')) {
      warn = '识别为全量配置备份，将仅提取其中的屏蔽规则、黑名单与 UP 备注导入';
    } else if (isNewer) {
      warn = '该规则包由更新版本导出（v' + String(schemaVersion) + '），将兼容导入当前支持的规则项';
    }
    return {
      valid: true,
      kind: 'filter_rules',
      schema: schema !== '' ? schema : FILTER_RULES_SCHEMA_V1,
      schemaVersion: schemaVersion,
      isNewerSchema: isNewer,
      exportedAt: exportedAt,
      recognizedSettingCount: matched,
      unknownSettingCount: 0,
      blockedMidCount: blockedMidCount,
      blockedKeywordCount: 0,
      upRemarkCount: upRemarkCount,
      hasEncryptedSecrets: false,
      hasPlainSecrets: false,
      hasSettings: false,
      errorMsg: '',
      warningMsg: warn
    };
  } catch (_e) {
    return emptyInspectResult('JSON 语法格式无效，请检查内容');
  }
}

export function buildCloudBackupBundleJson(
  src: AppSettings,
  includeSecrets: boolean,
  blockedMids: number[],
  blockedKeywords: string[],
  encryptedSecrets: EncryptedBackupSecrets | null = null,
  listenUpSources?: ListenUpSourceItem[]
): string {
  const cloned = JSON.parse(JSON.stringify(src)) as AppSettings;
  // WebDAV 应用密码始终不随备份明文流出；启用加密密钥时亦严格清空明文字段，仅写入 AES-256-GCM 密文块
  cloned.webDavPass = '';
  cloned.danmakuCustomFontPath = sanitizeBackupFontPath(cloned.danmakuCustomFontPath);
  if (!includeSecrets || encryptedSecrets !== null) {
    cloned.aiApiKey = '';
    cloned.asrApiKey = '';
  }
  const bundle: Record<string, Object> = {};
  bundle['schema'] = BACKUP_SCHEMA_V1;
  bundle['schemaVersion'] = BACKUP_SCHEMA_VERSION;
  bundle['app'] = 'BalaBala';
  bundle['exportedAt'] = Date.now();
  bundle['settings'] = cloned as Object;
  bundle['blockedMids'] = blockedMids as Object;
  bundle['blockedKeywords'] = blockedKeywords as Object;
  if (listenUpSources !== undefined) {
    bundle['listenUpSources'] = normalizeListenUpSources(listenUpSources as Object) as Object;
  }
  if (encryptedSecrets !== null) {
    bundle['encryptedSecrets'] = encryptedSecrets as Object;
  }
  return JSON.stringify(bundle, null, 2);
}

export function buildFilterRulesBundleJson(cfg: AppSettings, blockedMids: number[]): string {
  const bundle: Record<string, Object> = {};
  bundle['schema'] = FILTER_RULES_SCHEMA_V1;
  bundle['schemaVersion'] = FILTER_RULES_SCHEMA_VERSION;
  bundle['app'] = 'BalaBala';
  bundle['exportedAt'] = Date.now();
  bundle['homeFilter'] = cfg.homeFilter as Object;
  bundle['dynBlockedKeywords'] = cfg.dynBlockedKeywords as Object;
  bundle['replyBlockedKeywords'] = cfg.replyBlockedKeywords as Object;
  bundle['replyMinLevel'] = cfg.replyMinLevel as Object;
  bundle['blockGoodsDyn'] = cfg.blockGoodsDyn as Object;
  bundle['blockSoftAdDyn'] = cfg.blockSoftAdDyn as Object;
  bundle['blockChargeDyn'] = cfg.blockChargeDyn as Object;
  bundle['blockDynVideo'] = cfg.blockDynVideo as Object;
  bundle['blockDynLive'] = cfg.blockDynLive as Object;
  bundle['dynLotteryFilterMode'] = normalizeDynLotteryFilterMode(cfg.dynLotteryFilterMode) as Object;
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
  bundle['localBlacklistSort'] = cfg.localBlacklistSort as Object;
  bundle['danmakuBlockedWords'] = cfg.danmakuBlockedWords as Object;
  bundle['blockedMids'] = blockedMids as Object;
  bundle['upRemarks'] = cfg.upRemarks as Object;
  return JSON.stringify(bundle, null, 2);
}

export function mergeBackupNumberLists(
  current: number[],
  imported: Object[],
  strategy: BackupImportStrategy
): number[] {
  const out: number[] = [];
  const seen: Set<number> = new Set<number>();
  if (strategy === 'merge') {
    for (let i = 0; i < current.length; i++) {
      const n: number = Math.floor(current[i]);
      if (Number.isFinite(n) && n > 0 && !seen.has(n)) {
        seen.add(n);
        out.push(n);
      }
    }
  }
  for (let i = 0; i < imported.length; i++) {
    const raw: Object = imported[i];
    const n: number = typeof raw === 'number' ? Math.floor(raw as number) : Math.floor(Number(raw));
    if (Number.isFinite(n) && n > 0 && !seen.has(n)) {
      seen.add(n);
      out.push(n);
    }
  }
  return out;
}

export function mergeBackupStringLists(
  current: string[],
  imported: Object[],
  strategy: BackupImportStrategy,
  caseInsensitive: boolean = false,
  maxItems: number = 2000,
  maxItemLen: number = 0
): string[] {
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  const pushOne = (rawVal: Object): void => {
    if (out.length >= maxItems) {
      return;
    }
    let s: string = String(rawVal ?? '').trim();
    if (maxItemLen > 0) {
      s = s.replace(/\s+/g, ' ').slice(0, maxItemLen);
    }
    if (s === '') {
      return;
    }
    const key: string = caseInsensitive ? s.toLowerCase() : s;
    if (!seen.has(key)) {
      seen.add(key);
      out.push(s);
    }
  };
  if (strategy === 'merge') {
    for (let i = 0; i < current.length; i++) {
      pushOne(current[i]);
    }
  }
  for (let i = 0; i < imported.length; i++) {
    pushOne(imported[i]);
  }
  return out;
}

export function mergeBackupUpEntries(
  current: BlockedUpEntry[],
  imported: Object[],
  strategy: BackupImportStrategy
): BlockedUpEntry[] {
  const out: BlockedUpEntry[] = [];
  const indexByKey: Map<string, number> = new Map<string, number>();
  const parseOne = (rawVal: Object): BlockedUpEntry | null => {
    if (!isPlainRecord(rawVal)) {
      return null;
    }
    const rec = rawVal as Record<string, Object>;
    const midNum: number = typeof rec['mid'] === 'number' && Number.isFinite(rec['mid'] as number)
      ? Math.floor(rec['mid'] as number)
      : 0;
    const nameStr: string = typeof rec['name'] === 'string' ? (rec['name'] as string).trim() : '';
    if (midNum <= 0 && nameStr === '') {
      return null;
    }
    const rawTimeObj: Object | undefined = rec['blockedAt'] !== undefined ? rec['blockedAt'] : rec['addedAt'];
    const blockedAtMs: number = typeof rawTimeObj === 'number' ? normalizeBlockedAtMs(rawTimeObj as number) : 0;
    const noteStr: string = typeof rec['note'] === 'string' ? sanitizeBlockedUpNote(rec['note'] as string) : '';
    const entry: BlockedUpEntry = { mid: midNum > 0 ? midNum : 0, name: nameStr };
    if (blockedAtMs > 0) {
      entry.blockedAt = blockedAtMs;
    }
    if (noteStr !== '') {
      entry.note = noteStr;
    }
    return entry;
  };
  const pushOne = (rawVal: Object): void => {
    const parsed: BlockedUpEntry | null = parseOne(rawVal);
    if (parsed === null) {
      return;
    }
    const key: string = parsed.mid > 0 ? ('m:' + String(parsed.mid)) : ('n:' + parsed.name.toLowerCase());
    const existingIdx: number | undefined = indexByKey.get(key);
    if (existingIdx === undefined) {
      indexByKey.set(key, out.length);
      out.push(parsed);
    } else {
      const merged = mergeBlockedEntryMetadata(out[existingIdx], parsed);
      const nextEntry: BlockedUpEntry = { mid: merged.mid, name: merged.name };
      if (merged.blockedAt !== undefined && merged.blockedAt > 0) {
        nextEntry.blockedAt = merged.blockedAt;
      }
      if (merged.note !== undefined && merged.note !== '') {
        nextEntry.note = merged.note;
      }
      out[existingIdx] = nextEntry;
    }
  };
  if (strategy === 'merge') {
    for (let i = 0; i < current.length; i++) {
      pushOne(current[i] as Object);
    }
  }
  for (let i = 0; i < imported.length; i++) {
    pushOne(imported[i]);
  }
  return out;
}

function mergeBackupHomeFilterProfiles(
  current: HomeFilterProfile[],
  imported: Object[],
  strategy: BackupImportStrategy
): HomeFilterProfile[] {
  const byId: Map<string, HomeFilterProfile> = new Map<string, HomeFilterProfile>();
  const order: string[] = [];
  if (strategy === 'merge') {
    for (let i = 0; i < current.length; i++) {
      const normCur: HomeFilterProfile | null = normalizeHomeFilterProfile(current[i] as Object);
      if (normCur !== null) {
        if (!byId.has(normCur.id)) {
          order.push(normCur.id);
        }
        byId.set(normCur.id, normCur);
      }
    }
  }
  for (let i = 0; i < imported.length; i++) {
    const normImp: HomeFilterProfile | null = normalizeHomeFilterProfile(imported[i]);
    if (normImp !== null) {
      if (!byId.has(normImp.id)) {
        order.push(normImp.id);
      }
      byId.set(normImp.id, normImp);
    }
  }
  const out: HomeFilterProfile[] = [];
  for (let i = 0; i < order.length; i++) {
    const item: HomeFilterProfile | undefined = byId.get(order[i]);
    if (item !== undefined) {
      out.push(item);
    }
  }
  return out;
}

function mergeStringRecord(
  current: Record<string, string>,
  importedObj: Record<string, Object>,
  strategy: BackupImportStrategy
): Record<string, string> {
  const out: Record<string, string> = {};
  if (strategy === 'merge') {
    const cks: string[] = Object.keys(current);
    for (let i = 0; i < cks.length; i++) {
      const k: string = cks[i];
      const v: string = current[k];
      if (typeof v === 'string' && v.trim() !== '') {
        out[k] = v.trim();
      }
    }
  }
  const iks: string[] = Object.keys(importedObj);
  for (let i = 0; i < iks.length; i++) {
    const k: string = iks[i];
    const v: Object | undefined = importedObj[k];
    if (typeof v === 'string' && (v as string).trim() !== '') {
      out[k] = (v as string).trim();
    }
  }
  return out;
}

function mergeHomeFilterPayload(
  current: HomeFilterConfig,
  importedObj: Record<string, Object>
): Record<string, Object> {
  const merged = JSON.parse(JSON.stringify(current)) as Record<string, Object>;
  const ks: string[] = Object.keys(importedObj);
  for (let i = 0; i < ks.length; i++) {
    const k: string = ks[i];
    const val: Object | undefined = importedObj[k];
    if (val === undefined) {
      continue;
    }
    if (k === 'blockedUps' && Array.isArray(val)) {
      merged['blockedUps'] = mergeBackupUpEntries(current.blockedUps, val as Object[], 'merge') as Object;
    } else if (k === 'whitelistUps' && Array.isArray(val)) {
      merged['whitelistUps'] = mergeBackupUpEntries(current.whitelistUps, val as Object[], 'merge') as Object;
    } else if (k === 'onlyUps' && Array.isArray(val)) {
      merged['onlyUps'] = mergeBackupStringLists(current.onlyUps, val as Object[], 'merge') as Object;
    } else if (k === 'blockedKeywords' && Array.isArray(val)) {
      merged['blockedKeywords'] = mergeBackupStringLists(current.blockedKeywords, val as Object[], 'merge') as Object;
    } else if (k === 'onlyKeywords' && Array.isArray(val)) {
      merged['onlyKeywords'] = mergeBackupStringLists(current.onlyKeywords, val as Object[], 'merge') as Object;
    } else if (k === 'blockedTags' && Array.isArray(val)) {
      merged['blockedTags'] = mergeBackupStringLists(current.blockedTags, val as Object[], 'merge') as Object;
    } else if (k === 'onlyTags' && Array.isArray(val)) {
      merged['onlyTags'] = mergeBackupStringLists(current.onlyTags, val as Object[], 'merge') as Object;
    } else if (k === 'blockedZones' && Array.isArray(val)) {
      merged['blockedZones'] = mergeBackupStringLists(current.blockedZones, val as Object[], 'merge') as Object;
    } else if (k === 'onlyZones' && Array.isArray(val)) {
      merged['onlyZones'] = mergeBackupStringLists(current.onlyZones, val as Object[], 'merge') as Object;
    } else if (k === 'savedProfiles' && Array.isArray(val)) {
      merged['savedProfiles'] = mergeBackupHomeFilterProfiles(current.savedProfiles, val as Object[], 'merge') as Object;
    } else {
      merged[k] = val;
    }
  }
  const finalProfiles: HomeFilterProfile[] = normalizeHomeFilterProfiles(merged['savedProfiles']);
  merged['savedProfiles'] = finalProfiles as Object;
  merged['activeProfileId'] = resolveValidActiveProfileId(merged['activeProfileId'], finalProfiles) as Object;
  return merged;
}

/**
 * 将导入的原始设置 JSON 对象与本机当前 AppSettings 按策略合并：
 * - overwrite：完全以导入对象为准（未提供字段由后续 loadSettingsFromDisk 回落默认值）；
 * - merge：以本机当前设置为基底，仅覆写导入中显式提供的字段，且对屏蔽词、黑白名单、UP 备注、
 *   首页筛选方案与空降策略执行无损去重并集，避免版本差异或部分备份冲掉本机既有设置。
 */
export function mergeBackupSettingsJsonPayload(
  current: AppSettings,
  importedObj: Record<string, Object>,
  strategy: BackupImportStrategy
): Record<string, Object> {
  if (strategy === 'overwrite') {
    const copy = JSON.parse(JSON.stringify(importedObj)) as Record<string, Object>;
    if (isPlainRecord(copy['homeFilter'])) {
      const hfRec = copy['homeFilter'] as Record<string, Object>;
      if (hfRec['savedProfiles'] !== undefined || hfRec['activeProfileId'] !== undefined) {
        const cleanProfiles: HomeFilterProfile[] = normalizeHomeFilterProfiles(hfRec['savedProfiles']);
        if (hfRec['savedProfiles'] !== undefined) {
          hfRec['savedProfiles'] = cleanProfiles as Object;
        }
        if (hfRec['activeProfileId'] !== undefined) {
          hfRec['activeProfileId'] = resolveValidActiveProfileId(hfRec['activeProfileId'], cleanProfiles) as Object;
        }
      }
    }
    return copy;
  }
  const merged = JSON.parse(JSON.stringify(current)) as Record<string, Object>;
  const ks: string[] = Object.keys(importedObj);
  for (let i = 0; i < ks.length; i++) {
    const k: string = ks[i];
    const val: Object | undefined = importedObj[k];
    if (val === undefined) {
      continue;
    }
    if (k === 'homeFilter' && isPlainRecord(val)) {
      merged['homeFilter'] = mergeHomeFilterPayload(current.homeFilter, val as Record<string, Object>) as Object;
    } else if (k === 'dynBlockedKeywords' && Array.isArray(val)) {
      merged['dynBlockedKeywords'] = mergeBackupStringLists(current.dynBlockedKeywords, val as Object[], 'merge') as Object;
    } else if (k === 'replyBlockedKeywords' && Array.isArray(val)) {
      merged['replyBlockedKeywords'] = mergeBackupStringLists(current.replyBlockedKeywords, val as Object[], 'merge') as Object;
    } else if (k === 'danmakuBlockedWords' && Array.isArray(val)) {
      merged['danmakuBlockedWords'] = mergeBackupStringLists(current.danmakuBlockedWords, val as Object[], 'merge') as Object;
    } else if (k === 'danmakuBlockedHashes' && Array.isArray(val)) {
      merged['danmakuBlockedHashes'] = mergeBackupStringLists(current.danmakuBlockedHashes, val as Object[], 'merge') as Object;
    } else if (k === 'dafeiyuWords' && Array.isArray(val)) {
      merged['dafeiyuWords'] = mergeBackupStringLists(current.dafeiyuWords, val as Object[], 'merge', true, 1000, 24) as Object;
    } else if (k === 'dafeiyuNames' && Array.isArray(val)) {
      merged['dafeiyuNames'] = mergeBackupStringLists(current.dafeiyuNames, val as Object[], 'merge', true, 1000, 24) as Object;
    } else if (k === 'upRemarks' && isPlainRecord(val)) {
      merged['upRemarks'] = mergeStringRecord(current.upRemarks, val as Record<string, Object>, 'merge') as Object;
    } else if (k === 'sponsorActions' && isPlainRecord(val)) {
      merged['sponsorActions'] = mergeStringRecord(current.sponsorActions, val as Record<string, Object>, 'merge') as Object;
    } else {
      merged[k] = val;
    }
  }

  // 处理旧版单字段到新版枚举字段的耦合同步，防止本机旧派生键反压导入值
  if (typeof importedObj['playerBottomDualColumn'] === 'boolean' && importedObj['playerPanelLayoutMode'] === undefined) {
    merged['playerPanelLayoutMode'] = (importedObj['playerBottomDualColumn'] as boolean) ? 'bottom_dual' : 'auto';
  }
  if (typeof importedObj['exitConfirmDialog'] === 'boolean' && importedObj['exitConfirmMode'] === undefined) {
    merged['exitConfirmMode'] = (importedObj['exitConfirmDialog'] as boolean) ? 'dialog' : 'direct';
  }
  if (typeof importedObj['dynSwipeDirectSwitch'] === 'boolean' && importedObj['dynSwipeMode'] === undefined) {
    merged['dynSwipeMode'] = (importedObj['dynSwipeDirectSwitch'] as boolean) ? 'direct' : 'damped';
  }
  if (typeof importedObj['useAppRcmd'] === 'boolean' && importedObj['rcmdSourceMode'] === undefined) {
    merged['rcmdSourceMode'] = (importedObj['useAppRcmd'] as boolean) ? 'app' : 'web';
  }
  if (typeof importedObj['speedLockPillAutoHide'] === 'boolean' && importedObj['speedLockHintMode'] === undefined) {
    merged['speedLockHintMode'] = (importedObj['speedLockPillAutoHide'] as boolean) ? 'pill_auto_hide' : 'pill_keep';
  }
  if (typeof importedObj['autoStoryForPortraitVideo'] === 'boolean' && importedObj['storyAutoVertical'] === undefined) {
    merged['storyAutoVertical'] = importedObj['autoStoryForPortraitVideo'] as boolean;
  }
  if (typeof importedObj['topBarGlassMask'] === 'boolean' && importedObj['topBarMaskStyle'] === undefined) {
    merged['topBarMaskStyle'] = (importedObj['topBarGlassMask'] as boolean) ? 'feathered' : 'none';
  }
  if (typeof importedObj['motionMode'] === 'string' && importedObj['reduceMotion'] === undefined) {
    merged['reduceMotion'] = (importedObj['motionMode'] as string) === 'classic';
  }
  if (typeof importedObj['materialQuality'] === 'string' && importedObj['hdsOn'] === undefined) {
    merged['hdsOn'] = (importedObj['materialQuality'] as string) !== 'smooth';
  }
  if (typeof importedObj['wifiQuality'] === 'number' && importedObj['defaultQuality'] === undefined) {
    merged['defaultQuality'] = importedObj['wifiQuality'] as number;
  }
  if (typeof importedObj['dockAutoHide'] === 'boolean' && importedObj['dockAlwaysShow'] === undefined) {
    merged['dockAlwaysShow'] = !(importedObj['dockAutoHide'] as boolean);
  }
  return merged;
}

export interface ParsedFilterRulesResult {
  ok: boolean;
  blockedMids: number[] | null;
}

export function applyImportedFilterRulesToSettings(
  raw: string,
  cfg: AppSettings,
  strategy: BackupImportStrategy = 'merge'
): ParsedFilterRulesResult {
  const clean: string = raw.trim();
  if (clean === '') {
    return { ok: false, blockedMids: null };
  }
  try {
    const parsedUnknown: Object = JSON.parse(clean) as Object;
    if (!isPlainRecord(parsedUnknown)) {
      return { ok: false, blockedMids: null };
    }
    const rootObj = parsedUnknown as Record<string, Object>;
    const schema: string = typeof rootObj['schema'] === 'string' ? (rootObj['schema'] as string).trim() : '';
    const obj: Record<string, Object> = (schema.startsWith('balabala_backup_v') && isPlainRecord(rootObj['settings']))
      ? (rootObj['settings'] as Record<string, Object>)
      : rootObj;

    let touchedAny: boolean = false;
    if (isPlainRecord(obj['homeFilter'])) {
      const hf = obj['homeFilter'] as Record<string, Object>;
      if (Array.isArray(hf['blockedKeywords'])) {
        cfg.homeFilter.blockedKeywords = mergeBackupStringLists(cfg.homeFilter.blockedKeywords, hf['blockedKeywords'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['onlyKeywords'])) {
        cfg.homeFilter.onlyKeywords = mergeBackupStringLists(cfg.homeFilter.onlyKeywords, hf['onlyKeywords'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['blockedTags'])) {
        cfg.homeFilter.blockedTags = mergeBackupStringLists(cfg.homeFilter.blockedTags, hf['blockedTags'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['onlyTags'])) {
        cfg.homeFilter.onlyTags = mergeBackupStringLists(cfg.homeFilter.onlyTags, hf['onlyTags'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['blockedUps'])) {
        cfg.homeFilter.blockedUps = mergeBackupUpEntries(cfg.homeFilter.blockedUps, hf['blockedUps'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['whitelistUps'])) {
        cfg.homeFilter.whitelistUps = mergeBackupUpEntries(cfg.homeFilter.whitelistUps, hf['whitelistUps'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['onlyUps'])) {
        cfg.homeFilter.onlyUps = mergeBackupStringLists(cfg.homeFilter.onlyUps, hf['onlyUps'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['blockedZones'])) {
        cfg.homeFilter.blockedZones = mergeBackupStringLists(cfg.homeFilter.blockedZones, hf['blockedZones'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['onlyZones'])) {
        cfg.homeFilter.onlyZones = mergeBackupStringLists(cfg.homeFilter.onlyZones, hf['onlyZones'] as Object[], strategy);
        touchedAny = true;
      }
      if (Array.isArray(hf['savedProfiles'])) {
        cfg.homeFilter.savedProfiles = mergeBackupHomeFilterProfiles(cfg.homeFilter.savedProfiles, hf['savedProfiles'] as Object[], strategy);
        touchedAny = true;
      }
      if (typeof hf['activeProfileId'] === 'string') {
        cfg.homeFilter.activeProfileId = resolveValidActiveProfileId(hf['activeProfileId'], cfg.homeFilter.savedProfiles);
        touchedAny = true;
      } else {
        cfg.homeFilter.activeProfileId = resolveValidActiveProfileId(cfg.homeFilter.activeProfileId as Object, cfg.homeFilter.savedProfiles);
      }
      if (typeof hf['enabled'] === 'boolean') {
        cfg.homeFilter.enabled = hf['enabled'] as boolean;
        touchedAny = true;
      }
    }
    if (Array.isArray(obj['dynBlockedKeywords'])) {
      cfg.dynBlockedKeywords = mergeBackupStringLists(cfg.dynBlockedKeywords, obj['dynBlockedKeywords'] as Object[], strategy);
      touchedAny = true;
    }
    if (Array.isArray(obj['replyBlockedKeywords'])) {
      cfg.replyBlockedKeywords = mergeBackupStringLists(cfg.replyBlockedKeywords, obj['replyBlockedKeywords'] as Object[], strategy);
      touchedAny = true;
    }
    if (typeof obj['replyMinLevel'] === 'number' && Number.isFinite(obj['replyMinLevel'] as number)) {
      cfg.replyMinLevel = Math.max(0, Math.min(6, Math.floor(obj['replyMinLevel'] as number)));
      touchedAny = true;
    }
    if (typeof obj['blockGoodsDyn'] === 'boolean') {
      cfg.blockGoodsDyn = obj['blockGoodsDyn'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['blockSoftAdDyn'] === 'boolean') {
      cfg.blockSoftAdDyn = obj['blockSoftAdDyn'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['blockChargeDyn'] === 'boolean') {
      cfg.blockChargeDyn = obj['blockChargeDyn'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['blockDynVideo'] === 'boolean') {
      cfg.blockDynVideo = obj['blockDynVideo'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['blockDynLive'] === 'boolean') {
      cfg.blockDynLive = obj['blockDynLive'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['dynLotteryFilterMode'] === 'string') {
      cfg.dynLotteryFilterMode = normalizeDynLotteryFilterMode(obj['dynLotteryFilterMode'] as string);
      touchedAny = true;
    } else if (typeof obj['blockLotteryDyn'] === 'boolean') {
      cfg.dynLotteryFilterMode = normalizeDynLotteryFilterMode(obj['blockLotteryDyn'] as boolean);
      touchedAny = true;
    }
    if (typeof obj['blockGoodsComment'] === 'boolean') {
      cfg.blockGoodsComment = obj['blockGoodsComment'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['blockSoftAdComment'] === 'boolean') {
      cfg.blockSoftAdComment = obj['blockSoftAdComment'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['aiCommentFilterMode'] === 'string') {
      const aiMode: string = obj['aiCommentFilterMode'] as string;
      if (aiMode === 'off' || aiMode === 'fold' || aiMode === 'hide' || aiMode === 'tag') {
        cfg.aiCommentFilterMode = aiMode;
        touchedAny = true;
      }
    }
    if (typeof obj['aiCommentEngine'] === 'string') {
      const aiEng: string = obj['aiCommentEngine'] as string;
      if (aiEng === 'smart' || aiEng === 'dafeiyu' || aiEng === 'both') {
        cfg.aiCommentEngine = aiEng;
        touchedAny = true;
      }
    }
    if (typeof obj['aiCommentThreshold'] === 'number' && Number.isFinite(obj['aiCommentThreshold'] as number)) {
      cfg.aiCommentThreshold = Math.max(20, Math.min(95, Math.round(obj['aiCommentThreshold'] as number)));
      touchedAny = true;
    }
    if (typeof obj['aiCommentAvatarScan'] === 'boolean') {
      cfg.aiCommentAvatarScan = obj['aiCommentAvatarScan'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['dafeiyuTier'] === 'string') {
      const dt: string = obj['dafeiyuTier'] as string;
      if (dt === 'cup' || dt === 'standard' || dt === 'kill' || dt === 'atonly') {
        cfg.dafeiyuTier = dt;
        touchedAny = true;
      }
    }
    if (typeof obj['dafeiyuSubMode'] === 'string') {
      const ds: string = obj['dafeiyuSubMode'] as string;
      if (ds === 'only' || ds === 'whole' || ds === 'none') {
        cfg.dafeiyuSubMode = ds;
        touchedAny = true;
      }
    }
    if (Array.isArray(obj['dafeiyuWords'])) {
      cfg.dafeiyuWords = mergeBackupStringLists(cfg.dafeiyuWords, obj['dafeiyuWords'] as Object[], strategy, true, 1000, 24);
      touchedAny = true;
    }
    if (Array.isArray(obj['dafeiyuNames'])) {
      cfg.dafeiyuNames = mergeBackupStringLists(cfg.dafeiyuNames, obj['dafeiyuNames'] as Object[], strategy, true, 1000, 24);
      touchedAny = true;
    }
    if (typeof obj['dafeiyuShowCount'] === 'boolean') {
      cfg.dafeiyuShowCount = obj['dafeiyuShowCount'] as boolean;
      touchedAny = true;
    }
    if (typeof obj['accountBlockSyncMode'] === 'string') {
      cfg.accountBlockSyncMode = (obj['accountBlockSyncMode'] as string) === 'ask' ? 'ask' : 'local_only';
      touchedAny = true;
    }
    if (typeof obj['localBlacklistSort'] === 'string') {
      cfg.localBlacklistSort = normalizeLocalBlacklistSort(obj['localBlacklistSort'] as string);
      touchedAny = true;
    }
    if (Array.isArray(obj['danmakuBlockedWords'])) {
      cfg.danmakuBlockedWords = mergeBackupStringLists(cfg.danmakuBlockedWords, obj['danmakuBlockedWords'] as Object[], strategy);
      touchedAny = true;
    }
    const rawBlockedMids: Object | undefined = Array.isArray(rootObj['blockedMids'])
      ? rootObj['blockedMids']
      : obj['blockedMids'];
    let nextBlockedMids: number[] | null = null;
    if (Array.isArray(rawBlockedMids)) {
      nextBlockedMids = mergeBackupNumberLists([], rawBlockedMids as Object[], 'overwrite');
      touchedAny = true;
    }
    if (isPlainRecord(obj['upRemarks'])) {
      cfg.upRemarks = mergeStringRecord(cfg.upRemarks, obj['upRemarks'] as Record<string, Object>, strategy);
      touchedAny = true;
    }
    if (!touchedAny) {
      return { ok: false, blockedMids: null };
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
    const parsedDurMs: number = (typeof snap.durationMs === 'number' && Number.isFinite(snap.durationMs) && snap.durationMs > 0)
      ? Math.floor(snap.durationMs)
      : 0;
    const parsedCont: AudioUpSourceContinuation | null = normalizeAudioUpSourceContinuation(
      snap.upSourceContinuation as Object | undefined
    );
    return {
      queue: snap.queue,
      index: typeof snap.index === 'number' ? Math.max(0, Math.min(snap.queue.length - 1, Math.floor(snap.index))) : 0,
      positionMs: typeof snap.positionMs === 'number' && snap.positionMs > 0 ? Math.floor(snap.positionMs) : 0,
      loopMode: normalizeAudioLoopMode(snap.loopMode),
      speed: typeof snap.speed === 'number' && snap.speed >= 0.5 && snap.speed <= 2.0 ? snap.speed : 1.0,
      videoReturnMode: snap.videoReturnMode === true ? true : undefined,
      durationMs: parsedDurMs > 0 ? parsedDurMs : undefined,
      upSourceContinuation: parsedCont !== null ? parsedCont : undefined
    };
  } catch (_e) {
    return null;
  }
}

export function serializeAudioQueueSnapshot(snap: AudioQueueSnapshot): string {
  const win: AudioQueueWindowSlice = sliceAudioQueueWindow(snap.queue, snap.index, AUDIO_QUEUE_SNAPSHOT_MAX_ITEMS);
  const cleanDurMs: number = (snap.durationMs !== undefined && Number.isFinite(snap.durationMs) && snap.durationMs > 0)
    ? Math.floor(snap.durationMs)
    : 0;
  const cleanCont: AudioUpSourceContinuation | null = normalizeAudioUpSourceContinuation(
    snap.upSourceContinuation as Object | undefined
  );
  const cleanSnap: AudioQueueSnapshot = {
    queue: win.queue,
    index: win.index,
    positionMs: Math.max(0, Math.floor(snap.positionMs)),
    loopMode: normalizeAudioLoopMode(snap.loopMode),
    speed: snap.speed,
    videoReturnMode: snap.videoReturnMode === true ? true : undefined,
    durationMs: cleanDurMs > 0 ? cleanDurMs : undefined,
    upSourceContinuation: cleanCont !== null ? cleanCont : undefined
  };
  return JSON.stringify(cleanSnap);
}
