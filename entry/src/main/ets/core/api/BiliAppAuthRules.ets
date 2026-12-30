/**
 * B 站 App 端 OAuth2 凭据（access_key / refresh_token）生命周期与容错纯逻辑规则：
 * - 零 HarmonyOS SDK 导入，可在运行期与 Node 单元测试中保持 100% 一致；
 * - 严格区分 `oauth2/info` 的明确鉴权拒绝（-101/-2/-663/mid_mismatch）与瞬态风控/限流/网络波动（412/429/-352/-799/5xx），
 *   彻底杜绝 30 分钟复检或下游业务接口单次抖动误删本地 180 天有效 App `access_key`；
 * - 统一解析 `/x/passport-login/oauth2/refresh_token` 续期载荷、多账号 App 凭据继承合并及转发弹窗错误提示策略。
 */

export type AppKeyVerifyStatus = 'valid' | 'rejected' | 'network_err';

export const APP_KEY_PROACTIVE_REFRESH_THRESHOLD_SEC: number = 7 * 24 * 3600;
export const COOKIE_CONFIRM_REJECT_COOLDOWN_MS: number = 15 * 60 * 1000;

export interface OAuth2InfoEval {
  status: AppKeyVerifyStatus;
  mid: number;
  expiresInSec: number;
  needsRefresh: boolean;
  reason: string;
}

export interface OAuth2RefreshParsed {
  ok: boolean;
  accessToken: string;
  refreshToken: string;
  mid: number;
  expiresInSec: number;
  cookies: Record<string, string>;
  hasCookies: boolean;
  reason: string;
}

export interface AppCredentialSnapshot {
  appAccessKey: string;
  appAccessKeyIssuer: string;
  appRefreshToken: string;
}

function readRecord(val: Object | undefined | null): Record<string, Object> | null {
  if (val !== undefined && val !== null && typeof val === 'object' && !Array.isArray(val)) {
    return val as Record<string, Object>;
  }
  return null;
}

function readCleanStr(val: Object | undefined | null): string {
  if (typeof val === 'string') {
    return val.trim();
  }
  return '';
}

function readIntNum(val: Object | undefined | null): number {
  const n: number = typeof val === 'number' ? val : Number(val ?? 0);
  if (!Number.isFinite(n)) {
    return 0;
  }
  return Math.floor(n);
}

/**
 * 精准裁决 `/x/passport-login/oauth2/info` 校验响应：
 * - 仅在服务端明确返回鉴权失效码（-101/-2/-663）或 `code=0` 但 `mid` 归零/错号时判定 `rejected`；
 * - 超时、5xx、HTTP 412/429/403、非 JSON 网关页及 -352/-412/-799/-504/-500/-1 一律归类 `network_err`，严禁误删本地有效凭据。
 */
export function classifyOAuth2InfoResponse(
  statusCode: number,
  ok: boolean,
  code: number,
  raw: Record<string, Object> | null,
  expectedMid: number
): OAuth2InfoEval {
  const cleanExpected: number = Number.isFinite(expectedMid) && expectedMid > 0 ? Math.floor(expectedMid) : 0;
  if (cleanExpected <= 0) {
    return { status: 'rejected', mid: 0, expiresInSec: 0, needsRefresh: false, reason: 'invalid_expected_mid' };
  }
  if (statusCode === 0 || statusCode >= 500 || statusCode === 412 || statusCode === 429 || statusCode === 403) {
    return {
      status: 'network_err',
      mid: 0,
      expiresInSec: 0,
      needsRefresh: false,
      reason: 'http_' + String(statusCode)
    };
  }
  if (raw === null) {
    return { status: 'network_err', mid: 0, expiresInSec: 0, needsRefresh: false, reason: 'non_json' };
  }
  if (!ok) {
    if (code === -101 || code === -2 || code === -663) {
      return {
        status: 'rejected',
        mid: 0,
        expiresInSec: 0,
        needsRefresh: false,
        reason: 'auth_code_' + String(code)
      };
    }
    return {
      status: 'network_err',
      mid: 0,
      expiresInSec: 0,
      needsRefresh: false,
      reason: 'transient_code_' + String(code)
    };
  }
  const data: Record<string, Object> | null = readRecord(raw['data']);
  if (data === null) {
    return { status: 'network_err', mid: 0, expiresInSec: 0, needsRefresh: false, reason: 'empty_data' };
  }
  const midVal: number = readIntNum(data['mid']);
  const expVal: number = Math.max(0, readIntNum(data['expires_in']));
  const refreshRaw: Object | undefined = data['refresh'];
  const serverRefresh: boolean = refreshRaw === true || refreshRaw === 1 || refreshRaw === 'true';
  if (midVal === cleanExpected) {
    const expiringSoon: boolean = expVal > 0 && expVal < APP_KEY_PROACTIVE_REFRESH_THRESHOLD_SEC;
    return {
      status: 'valid',
      mid: midVal,
      expiresInSec: expVal,
      needsRefresh: serverRefresh || expiringSoon,
      reason: 'ok'
    };
  }
  return {
    status: 'rejected',
    mid: midVal,
    expiresInSec: expVal,
    needsRefresh: false,
    reason: 'mid_mismatch_' + String(midVal)
  };
}

/**
 * 判定在 `oauth2/info` 校验后是否应保留当前磁盘缓存的 `access_key`：
 * 仅在明确 `rejected` 时才允许淘汰，`valid` 与 `network_err` 均须保留。
 */
export function shouldPreserveCachedAppKey(verifyStatus: AppKeyVerifyStatus): boolean {
  return verifyStatus !== 'rejected';
}

/**
 * 解析 `POST /x/passport-login/oauth2/refresh_token` 返回的新令牌与联动 Cookie：
 * 兼容嵌套 `data.token_info` 与顶层 `data` 两种响应形态，并严格校验 `status === 0` 与 `mid` 一致性。
 */
export function parseOAuth2RefreshResponse(
  raw: Record<string, Object> | null,
  expectedMid: number
): OAuth2RefreshParsed {
  const emptyCookies: Record<string, string> = {};
  if (raw === null) {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: 0,
      expiresInSec: 0,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'empty_raw'
    };
  }
  const codeNum: number = readIntNum(raw['code']);
  if (codeNum !== 0) {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: 0,
      expiresInSec: 0,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'code_' + String(codeNum)
    };
  }
  const data: Record<string, Object> | null = readRecord(raw['data']);
  if (data === null) {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: 0,
      expiresInSec: 0,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'empty_data'
    };
  }
  if (data['status'] !== undefined && readIntNum(data['status']) !== 0) {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: 0,
      expiresInSec: 0,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'status_' + String(readIntNum(data['status']))
    };
  }
  const tokInfo: Record<string, Object> | null = readRecord(data['token_info']);
  const accessToken: string = tokInfo !== null && readCleanStr(tokInfo['access_token']) !== ''
    ? readCleanStr(tokInfo['access_token'])
    : readCleanStr(data['access_token']);
  const refreshToken: string = tokInfo !== null && readCleanStr(tokInfo['refresh_token']) !== ''
    ? readCleanStr(tokInfo['refresh_token'])
    : readCleanStr(data['refresh_token']);
  const midVal: number = tokInfo !== null && readIntNum(tokInfo['mid']) > 0
    ? readIntNum(tokInfo['mid'])
    : readIntNum(data['mid']);
  const expiresInSec: number = Math.max(
    0,
    tokInfo !== null && readIntNum(tokInfo['expires_in']) > 0
      ? readIntNum(tokInfo['expires_in'])
      : readIntNum(data['expires_in'])
  );
  if (accessToken === '') {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: midVal,
      expiresInSec: expiresInSec,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'missing_access_token'
    };
  }
  const cleanExpected: number = Number.isFinite(expectedMid) && expectedMid > 0 ? Math.floor(expectedMid) : 0;
  if (cleanExpected > 0 && midVal > 0 && midVal !== cleanExpected) {
    return {
      ok: false,
      accessToken: '',
      refreshToken: '',
      mid: midVal,
      expiresInSec: expiresInSec,
      cookies: emptyCookies,
      hasCookies: false,
      reason: 'mid_mismatch_' + String(midVal)
    };
  }
  const cookies: Record<string, string> = {};
  let hasCookies: boolean = false;
  const cookieInfo: Record<string, Object> | null = readRecord(data['cookie_info']);
  const rawList: Object | undefined = cookieInfo !== null ? cookieInfo['cookies'] : undefined;
  if (Array.isArray(rawList)) {
    const arr: Object[] = rawList as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item: Record<string, Object> | null = readRecord(arr[i]);
      if (item === null) {
        continue;
      }
      const cname: string = readCleanStr(item['name']);
      const cval: string = readCleanStr(item['value']);
      if (cname !== '' && cval !== '') {
        cookies[cname] = cval;
        hasCookies = true;
      }
    }
  }
  return {
    ok: true,
    accessToken: accessToken,
    refreshToken: refreshToken,
    mid: midVal > 0 ? midVal : cleanExpected,
    expiresInSec: expiresInSec,
    cookies: cookies,
    hasCookies: hasCookies,
    reason: 'ok'
  };
}

/** `h5/qrcode/confirm` 成功后立即 `poll` 若偶发命中 86039/86090 同步延迟，允许短间隔重试一次 */
export function shouldRetryTvPollCode(code: number): boolean {
  return code === 86039 || code === 86090;
}

/**
 * 判定针对当前 Web 会话是否应跳过对已明确返回 `-101` 的 `h5/qrcode/confirm` 重复试探：
 * - B 站服务端已收紧 `/x/passport-tv-login/h5/qrcode/confirm` 对纯 Web Cookie 的支持（返回 -101）；
 * - 同一 `authTag`（同一登录会话）在 15 分钟冷却期内，后台被动调用直接短路避免无效请求；
 * - 切换账号/重新登录导致 `authTag` 变化、或用户主动发起私信发送等显式强制场景均立即解除节流。
 */
export function shouldThrottleCookieConfirm(
  lastRejectedAt: number,
  lastRejectedTag: string,
  currentTag: string,
  nowMs: number,
  forceUserAction: boolean
): boolean {
  if (forceUserAction || lastRejectedAt <= 0 || lastRejectedTag === '' || currentTag === '') {
    return false;
  }
  if (lastRejectedTag !== currentTag) {
    return false;
  }
  return (nowMs - lastRejectedAt) < COOKIE_CONFIRM_REJECT_COOLDOWN_MS;
}

/** 合并保存账号记录时的 App 凭据字段：优先采用最新传入值，缺失时无损继承当前磁盘或历史记录中的同账号凭据 */
export function mergeSavedAccountAppCredentials(
  incomingKey: string | undefined,
  incomingIssuer: string | undefined,
  incomingRefresh: string | undefined,
  storeKey: string,
  storeIssuer: string,
  storeRefresh: string,
  prevKey: string | undefined,
  prevIssuer: string | undefined,
  prevRefresh: string | undefined
): AppCredentialSnapshot {
  const pick = (a: string | undefined, b: string, c: string | undefined): string => {
    const sA: string = a !== undefined ? a.trim() : '';
    if (sA !== '') {
      return sA;
    }
    const sB: string = b.trim();
    if (sB !== '') {
      return sB;
    }
    return c !== undefined ? c.trim() : '';
  };
  const key: string = pick(incomingKey, storeKey, prevKey);
  const issuer: string = key !== '' ? pick(incomingIssuer, storeIssuer, prevIssuer) : '';
  const refresh: string = pick(incomingRefresh, storeRefresh, prevRefresh);
  return {
    appAccessKey: key,
    appAccessKeyIssuer: issuer,
    appRefreshToken: refresh
  };
}

/**
 * 判定私信发送/转发失败是否因当前登录态缺少有效 App 凭据所致（用于转发弹窗内联展示「去 App 授权」直达按钮）。
 */
export function isShareErrorAppAuthMissing(via: string, code: number): boolean {
  if (via === 'grpc_no_ak') {
    return true;
  }
  return via === 'grpc' && (code === -101 || code === -663 || code === 16);
}

/**
 * 判定转发弹窗报错时是否还需要额外弹出全局红色 Toast：
 * 弹窗处于打开态时其内部已直显 `player_share_whisper_error_tip` 红色横幅，禁止叠加同类 Toast 导致双红条重影；
 * 仅在异步回调抵达时弹窗已被用户关闭的情况下补弹 Toast 提示。
 */
export function shouldSurfaceShareToastError(shareSheetOpen: boolean): boolean {
  return !shareSheetOpen;
}

/**
 * 解析登录页初始二维码模式：
 * 默认严格保持标准 Web 扫码（`web`，对齐 #259 防风控策略），仅在业务入口显式传入 `preferQrMode === 'app'`
 * （如私信视频卡片缺少 App 凭据时点击「去 App 授权」）时直达 App 授权扫码模式。
 */
export function resolveLoginInitialQrMode(preferQrMode: string | undefined): 'web' | 'app' {
  return preferQrMode !== undefined && preferQrMode.trim().toLowerCase() === 'app' ? 'app' : 'web';
}
