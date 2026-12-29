/**
 * 轻启商店（QuietStart Store）HarmonyOS 应用内更新纯逻辑校验与策略引擎：
 * - 零 HarmonyOS SDK 依赖，可直接由 Node v24 原生单元测试全量覆盖；
 * - 严格对齐轻启开发者手册（https://quietstart.store/developer）：
 *   1. 查询接口：GET https://quietstart.store/api/v1/apps/{app_id}/update-check
 *   2. 完整性与防篡改校验：app_id / bundle_name / current_version_code / channel / uri / version_code / v1 intent 令牌；
 *   3. 安装器拉起与降级规则：优先拉起 com.tonghongxiang.hapstore（EntryAbility），仅在未安装（16000001 / 16000019）时降级跳转 GitHub / Gitee Release 页；
 *   4. 启动静默检查与手动检查协调：支持「忽略此版本」与「启动时自动检查更新」开关。
 */

export const QUIETSTART_BALABALA_APP_ID: number = 446;
export const QUIETSTART_DEFAULT_BUNDLE_NAME: string = 'com.balabala.app';
export const QUIETSTART_STORE_BUNDLE_NAME: string = 'com.tonghongxiang.hapstore';
export const QUIETSTART_STORE_ABILITY_NAME: string = 'EntryAbility';
export const QUIETSTART_UPDATE_PARAM_KEY: string = 'quietstart.update';
export const QUIETSTART_API_BASE: string = 'https://quietstart.store';
export const QUIETSTART_CHANNEL_STABLE: string = 'stable';
export const QUIETSTART_CHANNEL_PREVIEW: string = 'preview';
export const QUIETSTART_MAX_VERSION_CODE: number = 2147483647;
export const AUTO_CHECK_UPDATE_DEFAULT: boolean = true;

const INTENT_TOKEN_RE: RegExp = /^v1:\d+:\d+:[a-f0-9]{32}$/;
const SOURCE_REPO_RE: RegExp = /^(gitee\.com\/)?[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/;

export interface QuietStartUpdateOffer {
  versionCode: number;
  versionName: string;
  notes: string;
  uri: string;
  intent: string;
  sourceRepo: string;
  tag: string;
  publishedAt: string;
}

export type QuietStartCheckStatus = 'has_update' | 'up_to_date' | 'invalid';

export interface QuietStartParsedCheckResult {
  status: QuietStartCheckStatus;
  offer: QuietStartUpdateOffer | null;
  reason: string;
}

export interface QuietStartAutoPromptInput {
  privacyAccepted: boolean;
  autoCheckUpdate: boolean;
  offer: QuietStartUpdateOffer | null;
  ignoredVersionCode: number;
  playerFullscreenActive: boolean;
}

function isPlainObj(val: Object | undefined | null): boolean {
  return val !== undefined && val !== null && typeof val === 'object' && !Array.isArray(val);
}

export function normalizeQuietStartChannel(channel: string): string {
  return channel === QUIETSTART_CHANNEL_PREVIEW ? QUIETSTART_CHANNEL_PREVIEW : QUIETSTART_CHANNEL_STABLE;
}

export function buildQuietStartExpectedUri(appId: number, channel: string): string {
  const ch: string = normalizeQuietStartChannel(channel);
  const previewFlag: string = ch === QUIETSTART_CHANNEL_PREVIEW ? '1' : '0';
  return 'qingqi-installer://app/' + String(Math.floor(appId)) + '?preview=' + previewFlag;
}

export function buildQuietStartUpdateCheckUrl(
  appId: number,
  bundleName: string,
  versionCode: number,
  channel: string = QUIETSTART_CHANNEL_STABLE
): string {
  const ch: string = normalizeQuietStartChannel(channel);
  const cleanId: number = Math.floor(appId);
  const cleanCode: number = Math.floor(versionCode);
  return QUIETSTART_API_BASE + '/api/v1/apps/' + String(cleanId) + '/update-check' +
    '?bundle_name=' + encodeURIComponent(bundleName) +
    '&version_code=' + String(cleanCode) +
    '&channel=' + encodeURIComponent(ch);
}

/**
 * 严格按轻启商店开发者手册规范解析并校验 update-check JSON 响应。
 */
export function parseAndValidateQuietStartResponse(
  rawJson: string,
  expectedAppId: number,
  expectedBundleName: string,
  currentVersionCode: number,
  expectedChannel: string = QUIETSTART_CHANNEL_STABLE
): QuietStartParsedCheckResult {
  if (typeof rawJson !== 'string' || rawJson.trim() === '') {
    return { status: 'invalid', offer: null, reason: 'empty_response' };
  }
  if (!Number.isSafeInteger(expectedAppId) || expectedAppId <= 0 ||
    !Number.isSafeInteger(currentVersionCode) || currentVersionCode <= 0 ||
    expectedBundleName.trim() === '') {
    return { status: 'invalid', offer: null, reason: 'invalid_local_app_info' };
  }

  let parsedObj: Object;
  try {
    parsedObj = JSON.parse(rawJson) as Object;
  } catch (_e) {
    return { status: 'invalid', offer: null, reason: 'malformed_json' };
  }
  if (!isPlainObj(parsedObj)) {
    return { status: 'invalid', offer: null, reason: 'non_object_json' };
  }
  const body: Record<string, Object> = parsedObj as Record<string, Object>;
  if (body['ok'] !== true || !isPlainObj(body['data'])) {
    return { status: 'invalid', offer: null, reason: 'response_not_ok' };
  }

  const ch: string = normalizeQuietStartChannel(expectedChannel);
  const data: Record<string, Object> = body['data'] as Record<string, Object>;
  if (data['app_id'] !== expectedAppId ||
    data['bundle_name'] !== expectedBundleName ||
    data['current_version_code'] !== currentVersionCode ||
    data['channel'] !== ch) {
    return { status: 'invalid', offer: null, reason: 'app_metadata_mismatch' };
  }

  const hasUpdateRaw: Object | undefined = data['has_update'];
  const updateRaw: Object | undefined = data['update'];
  if (hasUpdateRaw === false && (updateRaw === null || updateRaw === undefined)) {
    return { status: 'up_to_date', offer: null, reason: '' };
  }
  if (hasUpdateRaw !== true || !isPlainObj(updateRaw)) {
    return { status: 'invalid', offer: null, reason: 'update_payload_missing' };
  }

  const rawOffer: Record<string, Object> = updateRaw as Record<string, Object>;
  const offerVerCodeRaw: Object | undefined = rawOffer['version_code'];
  if (typeof offerVerCodeRaw !== 'number' ||
    !Number.isSafeInteger(offerVerCodeRaw) ||
    offerVerCodeRaw <= currentVersionCode ||
    offerVerCodeRaw > QUIETSTART_MAX_VERSION_CODE) {
    return { status: 'invalid', offer: null, reason: 'invalid_offer_version_code' };
  }
  const offerVerCode: number = offerVerCodeRaw;

  const expectedUri: string = buildQuietStartExpectedUri(expectedAppId, ch);
  const uriRaw: string = typeof rawOffer['uri'] === 'string' ? (rawOffer['uri'] as string) : '';
  if (uriRaw !== expectedUri) {
    return { status: 'invalid', offer: null, reason: 'offer_uri_mismatch' };
  }

  const intentRaw: string = typeof rawOffer['intent'] === 'string' ? (rawOffer['intent'] as string) : '';
  const requiredPrefix: string = 'v1:' + String(currentVersionCode) + ':' + String(offerVerCode) + ':';
  if (!INTENT_TOKEN_RE.test(intentRaw) || !intentRaw.startsWith(requiredPrefix)) {
    return { status: 'invalid', offer: null, reason: 'offer_intent_mismatch' };
  }

  const rawVerName: string = typeof rawOffer['version_name'] === 'string'
    ? (rawOffer['version_name'] as string).trim()
    : '';
  const cleanVerName: string = (rawVerName !== '' ? rawVerName.replace(/^[vV]/, '') : String(offerVerCode)).slice(0, 40);
  const cleanNotes: string = typeof rawOffer['notes'] === 'string'
    ? (rawOffer['notes'] as string).trim()
    : '';
  const sourceRepo: string = typeof rawOffer['source_repo'] === 'string'
    ? (rawOffer['source_repo'] as string).trim()
    : '';
  const tag: string = typeof rawOffer['tag'] === 'string'
    ? (rawOffer['tag'] as string).trim()
    : '';
  const publishedAt: string = typeof rawOffer['published_at'] === 'string'
    ? (rawOffer['published_at'] as string).trim()
    : '';

  return {
    status: 'has_update',
    offer: {
      versionCode: offerVerCode,
      versionName: cleanVerName,
      notes: cleanNotes,
      uri: uriRaw,
      intent: intentRaw,
      sourceRepo: sourceRepo,
      tag: tag,
      publishedAt: publishedAt
    },
    reason: ''
  };
}

/**
 * 校验并拼接未安装轻启商店时的 GitHub / Gitee Release 降级下载页链接。
 * 路径段存在 `.` / `..` 或格式非法时返回空串，拒绝不可信跳转。
 */
export function resolveQuietStartFallbackReleaseUrl(offer: QuietStartUpdateOffer): string {
  const repo: string = offer.sourceRepo.trim();
  const tag: string = offer.tag.trim();
  if (repo === '' || !SOURCE_REPO_RE.test(repo)) {
    return '';
  }
  const parts: string[] = repo.split('/');
  for (let i = 0; i < parts.length; i++) {
    if (parts[i] === '' || parts[i] === '.' || parts[i] === '..') {
      return '';
    }
  }
  if (tag === '' || tag === '.' || tag === '..') {
    return '';
  }
  const base: string = repo.startsWith('gitee.com/')
    ? ('https://' + repo)
    : ('https://github.com/' + repo);
  return base + '/releases/tag/' + encodeURIComponent(tag);
}

/**
 * 仅在系统返回「未找到目标应用 / Ability」（16000001 / 16000019）时降级打开浏览器发布页；
 * 用户在系统弹窗中主动取消跳转授权时不额外跳浏览器。
 */
export function shouldFallbackToBrowserReleasePage(errorCode: number): boolean {
  return errorCode === 16000001 || errorCode === 16000019;
}

/**
 * 判断启动静默检查拿到新版本后是否自动弹出更新半屏：
 * - 需已同意隐私指引且开启「启动时自动检查更新」；
 * - 若该 versionCode 已被用户点过「忽略此版本」，启动时静默跳过（更高版本发布后自动恢复提醒，手动检查不受忽略影响）；
 * - 横屏全屏观影中不打断。
 */
export function shouldAutoPromptQuietStartOffer(input: QuietStartAutoPromptInput): boolean {
  if (!input.privacyAccepted || !input.autoCheckUpdate || input.playerFullscreenActive) {
    return false;
  }
  if (input.offer === null) {
    return false;
  }
  const ignored: number = Number.isFinite(input.ignoredVersionCode) ? Math.floor(input.ignoredVersionCode) : 0;
  return input.offer.versionCode > ignored;
}

export function formatUpdateCheckRowSubtitle(
  autoCheckUpdate: boolean,
  checking: boolean,
  availableVersionName: string
): string {
  if (checking) {
    return '正在连接轻启商店检查新版本...';
  }
  if (availableVersionName !== '') {
    return '发现新版本 v' + availableVersionName + ' · 点击查看更新内容并前往轻启安装';
  }
  return autoCheckUpdate
    ? '通过轻启商店检查新版本 · 右侧开关控制启动时自动检查'
    : '通过轻启商店检查新版本 · 已关闭启动自动检查（点击仍可手动检查）';
}

export function formatUpdateCheckRowTitle(
  checking: boolean,
  availableVersionName: string
): string {
  if (checking) {
    return '检查更新 · 检查中...';
  }
  if (availableVersionName !== '') {
    return '检查更新 · 发现 v' + availableVersionName;
  }
  return '检查更新';
}

export function formatUpdateCheckRowValue(
  currentVersionName: string,
  checking: boolean,
  availableVersionName: string
): string {
  if (checking) {
    return '检查中...';
  }
  if (availableVersionName !== '') {
    return '新 v' + availableVersionName;
  }
  const cleanCur: string = currentVersionName.trim().replace(/^[vV]/, '');
  return cleanCur !== '' ? ('v' + cleanCur) : '已是最新';
}
