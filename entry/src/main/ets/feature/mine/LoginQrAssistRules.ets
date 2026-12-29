import { resolveRuntimeBundleName } from '../../common/StartupResiliencePolicy';

/** B 站官方 Web / TV 扫码登录二维码默认有效期（秒） */
export const QR_LOGIN_TTL_SEC: number = 180;

/** 导出至相册的登录二维码画布边长（像素）与四周静区宽度（像素） */
export const QR_LOGIN_EXPORT_SIZE_PX: number = 720;
export const QR_LOGIN_EXPORT_QUIET_PX: number = 56;

/** 拉起外部客户端后关联自回环检测的有效时间窗（毫秒） */
export const QR_EXT_OPEN_CORRELATION_WINDOW_MS: number = 15000;

export type QrExternalOpenStatus =
  'external_opened' | 'self_redirect' | 'user_canceled' | 'unavailable';

export interface QrExternalOpenOutcome {
  status: QrExternalOpenStatus;
  targetBundle: string;
  detail: string;
}

export interface QrRenderBox {
  cellPx: number;
  drawnPx: number;
  offsetPx: number;
}

export interface QrPollGuardInput {
  pageDisposed: boolean;
  loginMode: string;
  qrKey: string;
  expired: boolean;
  pollInFlight: boolean;
}

function safeDecodeComponent(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

/**
 * 严格校验 B 站官方扫码授权 HTTPS 链接：
 * - 仅放行 https://passport.bilibili.com/... 与 https://account.bilibili.com/...；
 * - 拒绝空白控制符、userinfo（@）、非 443 端口、伪造后缀域名与 URL fragment（#）。
 */
export function isSafeBiliQrAuthUrl(rawUrl: string): boolean {
  const clean: string = rawUrl.trim();
  if (clean === '' || clean.length > 2048 || /[\s\u0000-\u001F\u007F]/.test(clean)) {
    return false;
  }
  if (clean.indexOf('#') >= 0) {
    return false;
  }
  const low: string = clean.toLowerCase();
  if (!low.startsWith('https://')) {
    return false;
  }
  const rest: string = clean.substring(8);
  const slashIdx: number = rest.indexOf('/');
  if (slashIdx <= 0) {
    return false;
  }
  const qIdx: number = rest.indexOf('?');
  if (qIdx >= 0 && qIdx < slashIdx) {
    return false;
  }
  const authority: string = rest.substring(0, slashIdx);
  if (authority.indexOf('@') >= 0) {
    return false;
  }
  let host: string = authority.toLowerCase();
  const colonIdx: number = host.indexOf(':');
  if (colonIdx >= 0) {
    const portStr: string = host.substring(colonIdx + 1);
    if (portStr !== '443') {
      return false;
    }
    host = host.substring(0, colonIdx);
  }
  if (host !== 'passport.bilibili.com' && host !== 'account.bilibili.com') {
    return false;
  }
  const pathPart: string = rest.substring(slashIdx);
  return pathPart.length > 1;
}

/**
 * 判定链接是否为 B 站扫码登录授权端点（区分于普通网页或视频链接）：
 * - Web 扫码：account.bilibili.com/h5/account-h5/auth/scan-web 或 passport.bilibili.com/h5-app/passport/login/scan；
 * - App/TV 扫码：passport.bilibili.com/x/passport-tv-login/h5/qrcode/auth；
 * - 兼容未来同域名下携带 qrcode_key= 或 auth_code= 的扫码授权路径。
 */
export function isBiliQrAuthEndpointUrl(rawUrl: string): boolean {
  if (!isSafeBiliQrAuthUrl(rawUrl)) {
    return false;
  }
  const low: string = rawUrl.trim().toLowerCase();
  const pathStart: number = low.indexOf('/', 8);
  if (pathStart < 0) {
    return false;
  }
  const pathAndQuery: string = low.substring(pathStart);
  const qIdx: number = pathAndQuery.indexOf('?');
  const pathOnly: string = qIdx >= 0 ? pathAndQuery.substring(0, qIdx) : pathAndQuery;
  const queryOnly: string = qIdx >= 0 ? pathAndQuery.substring(qIdx + 1) : '';
  if (
    pathOnly.startsWith('/h5/account-h5/auth/scan-web') ||
    pathOnly.startsWith('/h5-app/passport/login/scan') ||
    pathOnly.startsWith('/x/passport-tv-login/h5/qrcode/auth')
  ) {
    return true;
  }
  return /(?:^|&)(?:qrcode_key|auth_code)=[0-9a-z_-]+/i.test(queryOnly);
}

/**
 * 构造供哔哩哔哩官方客户端及其他支持 bilibili:// 的应用打开扫码授权页的深链（与 PiliPlus 一致）：
 * `bilibili://browser?url=<encodeURIComponent(qrUrl)>`
 */
export function buildBiliExternalOpenUri(qrUrl: string): string {
  const clean: string = qrUrl.trim();
  if (!isSafeBiliQrAuthUrl(clean)) {
    return '';
  }
  return 'bilibili://browser?url=' + encodeURIComponent(clean);
}

/**
 * 从入站 `bilibili://browser?url=...` 或 `bilibili://browser/?url=...` 深链中提取扫码登录授权链接；
 * 仅在解包后确认属于官方扫码授权端点时返回非空 URL，绝不误拦正常视频/直播/专栏/动态跳链。
 */
export function extractQrAuthUrlFromBrowserScheme(rawUri: string): string {
  const clean: string = rawUri.trim();
  if (clean === '') {
    return '';
  }
  const low: string = clean.toLowerCase();
  if (!low.startsWith('bilibili://browser?') && !low.startsWith('bilibili://browser/?')) {
    return '';
  }
  const qIdx: number = clean.indexOf('?');
  if (qIdx < 0 || qIdx + 1 >= clean.length) {
    return '';
  }
  const hashIdx: number = clean.indexOf('#', qIdx + 1);
  const queryStr: string = hashIdx >= 0 ? clean.substring(qIdx + 1, hashIdx) : clean.substring(qIdx + 1);
  const parts: string[] = queryStr.split('&');
  for (let i = 0; i < parts.length; i++) {
    const seg: string = parts[i];
    const eq: number = seg.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const key: string = seg.substring(0, eq).trim().toLowerCase();
    if (key !== 'url') {
      continue;
    }
    const rawVal: string = seg.substring(eq + 1);
    const once: string = safeDecodeComponent(rawVal).trim();
    if (isBiliQrAuthEndpointUrl(once)) {
      return once;
    }
    const twice: string = safeDecodeComponent(once).trim();
    if (twice !== once && isBiliQrAuthEndpointUrl(twice)) {
      return twice;
    }
    return '';
  }
  return '';
}

/** 判定 openLink 实际命中的目标包名是否为本应用自身（支持侧载重签名包名） */
export function isSelfBundleMatch(
  targetBundle: string | undefined | null,
  runtimeBundle: string | undefined | null
): boolean {
  const cleanTarget: string = typeof targetBundle === 'string' ? targetBundle.trim().toLowerCase() : '';
  if (cleanTarget === '') {
    return false;
  }
  const cleanSelf: string = resolveRuntimeBundleName(runtimeBundle).toLowerCase();
  return cleanTarget === cleanSelf;
}

/** 根据 openLink CompletionHandler.onRequestSuccess 的目标包名判定是否自回环 */
export function classifyExternalOpenSuccess(
  targetBundle: string | undefined | null,
  runtimeBundle: string | undefined | null
): QrExternalOpenStatus {
  if (isSelfBundleMatch(targetBundle, runtimeBundle)) {
    return 'self_redirect';
  }
  return 'external_opened';
}

/** 根据 openLink CompletionHandler.onRequestFailure 文案区分「用户主动取消」与「无可用客户端/拉起失败」 */
export function classifyExternalOpenFailureMessage(rawMessage: string | undefined | null): QrExternalOpenStatus {
  const low: string = typeof rawMessage === 'string' ? rawMessage.trim().toLowerCase() : '';
  if (
    low.indexOf('user closed') >= 0 ||
    low.indexOf('user refused') >= 0 ||
    low.indexOf('cancel') >= 0
  ) {
    return 'user_canceled';
  }
  return 'unavailable';
}

/** 判定是否应触发自回环兜底提示（防重复弹窗与过期事件误触发） */
export function shouldTriggerQrSelfRedirectFallback(
  pendingOpenAtMs: number,
  nowMs: number,
  alreadyHandled: boolean
): boolean {
  if (alreadyHandled || !Number.isFinite(pendingOpenAtMs) || !Number.isFinite(nowMs) || pendingOpenAtMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - pendingOpenAtMs;
  return elapsed >= 0 && elapsed <= QR_EXT_OPEN_CORRELATION_WINDOW_MS;
}

/** 基于墙钟截止时间戳计算剩余有效秒数（退后台恢复后绝不漂移） */
export function computeQrRemainingSec(expireAtMs: number, nowMs: number): number {
  if (!Number.isFinite(expireAtMs) || !Number.isFinite(nowMs) || expireAtMs <= nowMs) {
    return 0;
  }
  const sec: number = Math.ceil((expireAtMs - nowMs) / 1000);
  return Math.max(0, Math.min(QR_LOGIN_TTL_SEC, sec));
}

/** 格式化二维码剩余有效期文案 */
export function formatQrCountdownLabel(remainSec: number): string {
  const safe: number = Number.isFinite(remainSec) ? Math.max(0, Math.floor(remainSec)) : 0;
  if (safe <= 0) {
    return '二维码已过期，请刷新';
  }
  return '剩余有效时间：' + String(safe) + ' 秒';
}

/** 统一校验是否允许执行一次扫码状态轮询（定时器与回前台即时补偿共用） */
export function shouldPollQrNow(input: QrPollGuardInput): boolean {
  return !input.pageDisposed &&
    input.loginMode === 'qr' &&
    input.qrKey.trim() !== '' &&
    !input.expired &&
    !input.pollInFlight;
}

/** 判定当前是否应禁用「保存至相册 / 其他应用打开 / 复制授权链接」等依赖有效二维码的操作 */
export function shouldBlockQrAction(qrUrl: string, expired: boolean, busy: boolean): boolean {
  return busy || expired || !isSafeBiliQrAuthUrl(qrUrl);
}

/** 判定二维码下方授权链接复制条是否可见 */
export function shouldShowQrCopyUrlBar(qrUrl: string, expired: boolean): boolean {
  return !expired && isSafeBiliQrAuthUrl(qrUrl);
}

/** 计算离屏导出二维码的整数像素格宽与居中静区偏移，确保任意扫描器一扫即中 */
export function computeQrRenderBox(
  matrixSize: number,
  canvasSizePx: number = QR_LOGIN_EXPORT_SIZE_PX,
  quietPx: number = QR_LOGIN_EXPORT_QUIET_PX
): QrRenderBox {
  const safeMatrix: number = Math.max(1, Math.floor(matrixSize));
  const safeCanvas: number = Math.max(safeMatrix, Math.floor(canvasSizePx));
  const safeQuiet: number = Math.max(0, Math.floor(quietPx));
  const avail: number = Math.max(safeMatrix, safeCanvas - safeQuiet * 2);
  const cellPx: number = Math.max(1, Math.floor(avail / safeMatrix));
  const drawnPx: number = cellPx * safeMatrix;
  const offsetPx: number = Math.max(0, Math.floor((safeCanvas - drawnPx) * 0.5));
  return {
    cellPx: cellPx,
    drawnPx: drawnPx,
    offsetPx: offsetPx
  };
}

/** 构造登录二维码导出相册的文件标题（纯 ASCII 安全字符，不含非法路径符号） */
export function buildQrExportFileName(mode: string, qrKey: string, nowMs: number): string {
  const modeTag: string = mode === 'app' ? 'app' : 'web';
  const stripped: string = qrKey.startsWith('app:') ? qrKey.substring(4) : qrKey;
  const cleanKey: string = stripped.replace(/[^0-9A-Za-z]/g, '');
  const keyTail: string = cleanKey.length > 8
    ? cleanKey.substring(cleanKey.length - 8)
    : (cleanKey !== '' ? cleanKey : 'qr');
  const ts: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : 0;
  return 'BalaBala_QR_' + modeTag + '_' + keyTail + '_' + String(ts);
}
