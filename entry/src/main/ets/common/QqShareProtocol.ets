import {
  ShareCardCopyModel,
  ShareCoverSource,
  resolveShareCoverSource
} from './ShareCardRules';

/**
 * QQ 互联 HarmonyOS OpenAPI Ark 分享协议纯逻辑与签名引擎（零第三方 ohpm 依赖 / 零 HarmonyOS SDK 运行时依赖）：
 * - 完整对齐腾讯 QQ 互联 HarmonyOS SDK v1.0.4 分享线协议：
 *   1. `shareType = 2`, `msg_style = 0`（Ark 图文分享卡片，封面 + 标题 + 摘要 + 小尾巴 + 点击直达 B 站链接，经 App Linking `https://qm.qq.com/share` 传 `qqShareReqParams` 唤起 QQ 选人卡片）；
 *   2. `shareType = 2`, `msg_style = 6`（QQ 大图消息直发，经 `startAbility` + `FLAG_AUTH_READ_URI_PERMISSION` + `PARAMS_STREAM` 发送离屏高清二维码封面图卡）；
 *   3. `POSTconnect.qq.com/share?appid=<appId>&nonce=<nonce>&ts=<ts>&<shareJson>` 规范串 + RFC 2104 HMAC-SHA1 + Base64 签名（与 QQ 互联官方文档 `?p=6240` 测试向量逐字节一致）；
 *   4. `qqopenapi://<appId>/share` 回调解析与常见错误码（如 `901310` 签名不匹配）诊断。
 * - 开源仓库不预置任何真实 AppID/AppKey 凭据，支持开发者发版时在内置配置槽填入官方凭据或由用户在设置页按需配置自有 QQ 互联凭据。
 */

export const QQ_OPEN_SDK_VER: string = '1.0.4';
export const QQ_OPEN_SHARE_TYPE_CHAT: number = 2;
export const QQ_MSG_STYLE_ARK_CARD: number = 0;
export const QQ_MSG_STYLE_BIG_IMAGE: number = 6;
export const QQ_MSG_STYLE_ARK_JSON: number = 8;

export const QQ_OPEN_SHARE_LINK: string = 'https://qm.qq.com/share';
export const QQ_OPEN_PROBE_LINK: string = 'qqopenapi://qm.qq.com/auth';
export const QQ_PACKAGE_CANDIDATES: string[] = ['com.tencent.mqq', 'com.tencent.hqq'];

export const QQ_SHARE_STYLE_ARK_CARD: QqShareStyle = 'ark_card';
export const QQ_SHARE_STYLE_BIG_IMAGE: QqShareStyle = 'big_image';
export const QQ_SHARE_STYLE_DEFAULT: QqShareStyle = QQ_SHARE_STYLE_ARK_CARD;

export const QQ_RESULT_SUCCESS: number = 1;
export const QQ_RESULT_CANCEL: number = 2;
export const QQ_RESULT_ERROR: number = 3;

export type QqShareStyle = 'ark_card' | 'big_image';
export type QqConfigSource = 'user' | 'builtin' | 'none';
export type QqConfigMissingReason =
  | 'ok'
  | 'missing_both'
  | 'missing_app_id'
  | 'invalid_app_id'
  | 'missing_app_key';

/**
 * 开源版默认留空（严禁在公开仓库硬编码真实密钥）；
 * 开发者完成 QQ 互联（connect.qq.com）鸿蒙应用注册并在 module.json5 补齐对应 host 回调后，可在此填入官方发版凭据。
 */
export const BUILTIN_QQ_CONNECT_APP_ID: string = '';
export const BUILTIN_QQ_CONNECT_APP_KEY: string = '';

const MAX_UINT32: number = 4294967295;
const QQ_ARK_TITLE_MAX_LEN: number = 80;
const QQ_ARK_SUMMARY_MAX_LEN: number = 120;
const QQ_ARK_BRIEF_MAX_LEN: number = 72;

export interface ResolvedQqShareConfig {
  configured: boolean;
  source: QqConfigSource;
  appId: number;
  appIdText: string;
  appKey: string;
  style: QqShareStyle;
  missingReason: QqConfigMissingReason;
}

export interface QqArkCardJsonObject {
  msg_style: number;
  title: string;
  summary: string;
  brief: string;
  url: string;
  picture_url: string;
}

export interface QqBigImageJsonObject {
  msg_style: number;
  share_uris: string[];
}

export interface QqArkShareJsonBuildResult {
  shareJson: string;
  pictureUrl: string;
  hasNetworkCover: boolean;
}

export interface QqShareDataPayload {
  shareJson: string;
  timestamp: number;
  nonce: number;
  shareJsonSign: string;
}

export interface QqShareReqParamsPayload {
  sdkVer: string;
  appId: number;
  userOpenId: string;
  shareType: number;
  shareData: QqShareDataPayload;
}

export interface QqShareCallbackResult {
  matched: boolean;
  resultType: number;
  code: number;
  message: string;
  detail: string;
  userHint: string;
}

export function normalizeQqShareStyle(raw?: string): QqShareStyle {
  if (raw === QQ_SHARE_STYLE_BIG_IMAGE) {
    return QQ_SHARE_STYLE_BIG_IMAGE;
  }
  return QQ_SHARE_STYLE_ARK_CARD;
}

export function qqShareStyleLabel(style: string): string {
  return normalizeQqShareStyle(style) === QQ_SHARE_STYLE_BIG_IMAGE ? 'QQ 大图海报' : 'Ark 图文卡片';
}

export function qqShareStyleSummary(style: string): string {
  if (normalizeQqShareStyle(style) === QQ_SHARE_STYLE_BIG_IMAGE) {
    return '离屏渲染 760x740 高清封面与扫码二维码，经 QQ 互联大图通道直发好友或群聊';
  }
  return '调用 QQ 互联 Ark 图文卡片通道（封面图 + 标题 + UP主 + 点击直达 B 站视频链接）';
}

/** 校验 QQ 互联纯数字 AppID（必须为正 uint32 整数，通常 6~10 位数字），非法返回 0 */
export function validateQqConnectAppId(raw: string): number {
  const clean: string = raw.trim();
  if (clean === '' || !/^\d{1,10}$/.test(clean)) {
    return 0;
  }
  const num: number = Number(clean);
  if (!Number.isSafeInteger(num) || num <= 0 || num > MAX_UINT32) {
    return 0;
  }
  return num;
}

export function maskQqSecret(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '未配置';
  }
  if (clean.length <= 6) {
    return clean.substring(0, 2) + '****';
  }
  return clean.substring(0, 3) + '****' + clean.substring(clean.length - 3);
}

/**
 * 解析当前生效的 QQ 互联配置：
 * - 优先使用用户在设置页保存的 AppID + AppKey（方便自构建或独立开发者调试）；
 * - 其次回落到发版内置官方凭据（开源基线为空）；
 * - 任一缺失或格式错误时返回精准诊断原因，绝不盲目发起必然报 901310 的无效请求。
 */
export function resolveEffectiveQqShareConfig(
  userAppId: string,
  userAppKey: string,
  rawStyle?: string,
  builtinAppId: string = BUILTIN_QQ_CONNECT_APP_ID,
  builtinAppKey: string = BUILTIN_QQ_CONNECT_APP_KEY
): ResolvedQqShareConfig {
  const style: QqShareStyle = normalizeQqShareStyle(rawStyle);
  const uIdRaw: string = userAppId.trim();
  const uKey: string = userAppKey.trim();
  const uIdNum: number = validateQqConnectAppId(uIdRaw);

  if (uIdNum > 0 && uKey !== '') {
    return {
      configured: true,
      source: 'user',
      appId: uIdNum,
      appIdText: String(uIdNum),
      appKey: uKey,
      style: style,
      missingReason: 'ok'
    };
  }

  const bIdRaw: string = builtinAppId.trim();
  const bKey: string = builtinAppKey.trim();
  const bIdNum: number = validateQqConnectAppId(bIdRaw);

  if (uIdRaw === '' && uKey === '' && bIdNum > 0 && bKey !== '') {
    return {
      configured: true,
      source: 'builtin',
      appId: bIdNum,
      appIdText: String(bIdNum),
      appKey: bKey,
      style: style,
      missingReason: 'ok'
    };
  }

  let reason: QqConfigMissingReason = 'missing_both';
  if (uIdRaw === '' && uKey === '') {
    reason = 'missing_both';
  } else if (uIdRaw === '') {
    reason = 'missing_app_id';
  } else if (uIdNum <= 0) {
    reason = 'invalid_app_id';
  } else {
    reason = 'missing_app_key';
  }

  return {
    configured: false,
    source: 'none',
    appId: uIdNum,
    appIdText: uIdNum > 0 ? String(uIdNum) : uIdRaw,
    appKey: '',
    style: style,
    missingReason: reason
  };
}

export function formatQqConfigMissingHint(reason: QqConfigMissingReason): string {
  if (reason === 'invalid_app_id') {
    return 'QQ 互联 AppID 须为纯数字编号（例如 102012345）';
  }
  if (reason === 'missing_app_id') {
    return '尚未填写 QQ 互联 AppID';
  }
  if (reason === 'missing_app_key') {
    return '尚未填写 QQ 互联 AppKey（用于计算 Ark 分享签名）';
  }
  return '需先在设置中配置 QQ 互联 AppID 与 AppKey';
}

export function formatQqSettingsStatusText(cfg: ResolvedQqShareConfig): string {
  if (!cfg.configured) {
    return '待配置 AppKey';
  }
  return '已配置 \u00B7 ' + qqShareStyleLabel(cfg.style);
}

// ===================== 纯 ArkTS UTF-8 / SHA-1 / HMAC-SHA1 / Base64 =====================

export function encodeUtf8BytesPure(text: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        cp = ((cp - 0xd800) << 10) + (low - 0xdc00) + 0x10000;
        i++;
      }
    }
    if (cp <= 0x7f) {
      out.push(cp);
    } else if (cp <= 0x7ff) {
      out.push(0xc0 | (cp >> 6));
      out.push(0x80 | (cp & 0x3f));
    } else if (cp <= 0xffff) {
      out.push(0xe0 | (cp >> 12));
      out.push(0x80 | ((cp >> 6) & 0x3f));
      out.push(0x80 | (cp & 0x3f));
    } else {
      out.push(0xf0 | (cp >> 18));
      out.push(0x80 | ((cp >> 12) & 0x3f));
      out.push(0x80 | ((cp >> 6) & 0x3f));
      out.push(0x80 | (cp & 0x3f));
    }
  }
  const bytes: Uint8Array = new Uint8Array(out.length);
  for (let i = 0; i < out.length; i++) {
    bytes[i] = out[i];
  }
  return bytes;
}

function rotl32(val: number, shift: number): number {
  return ((val << shift) | (val >>> (32 - shift))) >>> 0;
}

/** FIPS 180-4 SHA-1（零外部依赖，直接服务 RFC 2104 HMAC-SHA1） */
export function sha1DigestBytes(msg: Uint8Array): Uint8Array {
  const len: number = msg.length;
  const totalLen: number = (((len + 9 + 63) >> 6) << 6);
  const padded: Uint8Array = new Uint8Array(totalLen);
  padded.set(msg, 0);
  padded[len] = 0x80;

  // 64-bit big-endian bit length
  const bitLenHi: number = Math.floor((len * 8) / 4294967296) >>> 0;
  const bitLenLo: number = ((len * 8) >>> 0);
  padded[totalLen - 8] = (bitLenHi >>> 24) & 0xff;
  padded[totalLen - 7] = (bitLenHi >>> 16) & 0xff;
  padded[totalLen - 6] = (bitLenHi >>> 8) & 0xff;
  padded[totalLen - 5] = bitLenHi & 0xff;
  padded[totalLen - 4] = (bitLenLo >>> 24) & 0xff;
  padded[totalLen - 3] = (bitLenLo >>> 16) & 0xff;
  padded[totalLen - 2] = (bitLenLo >>> 8) & 0xff;
  padded[totalLen - 1] = bitLenLo & 0xff;

  let h0: number = 0x67452301;
  let h1: number = 0xefcdab89;
  let h2: number = 0x98badcfe;
  let h3: number = 0x10325476;
  let h4: number = 0xc3d2e1f0;

  const w: Uint32Array = new Uint32Array(80);
  for (let offset = 0; offset < totalLen; offset += 64) {
    for (let i = 0; i < 16; i++) {
      const p: number = offset + i * 4;
      w[i] = (
        ((padded[p] << 24) |
        (padded[p + 1] << 16) |
        (padded[p + 2] << 8) |
        padded[p + 3]) >>> 0
      );
    }
    for (let i = 16; i < 80; i++) {
      w[i] = rotl32((w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]) >>> 0, 1);
    }

    let a: number = h0;
    let b: number = h1;
    let c: number = h2;
    let d: number = h3;
    let e: number = h4;

    for (let i = 0; i < 80; i++) {
      let f: number = 0;
      let k: number = 0;
      if (i < 20) {
        f = ((b & c) | ((~b) & d)) >>> 0;
        k = 0x5a827999;
      } else if (i < 40) {
        f = (b ^ c ^ d) >>> 0;
        k = 0x6ed9eba1;
      } else if (i < 60) {
        f = ((b & c) | (b & d) | (c & d)) >>> 0;
        k = 0x8f1bbcdc;
      } else {
        f = (b ^ c ^ d) >>> 0;
        k = 0xca62c1d6;
      }
      const temp: number = (rotl32(a, 5) + f + e + k + w[i]) >>> 0;
      e = d;
      d = c;
      c = rotl32(b, 30);
      b = a;
      a = temp;
    }

    h0 = (h0 + a) >>> 0;
    h1 = (h1 + b) >>> 0;
    h2 = (h2 + c) >>> 0;
    h3 = (h3 + d) >>> 0;
    h4 = (h4 + e) >>> 0;
  }

  const out: Uint8Array = new Uint8Array(20);
  const words: number[] = [h0, h1, h2, h3, h4];
  for (let i = 0; i < 5; i++) {
    const v: number = words[i];
    out[i * 4] = (v >>> 24) & 0xff;
    out[i * 4 + 1] = (v >>> 16) & 0xff;
    out[i * 4 + 2] = (v >>> 8) & 0xff;
    out[i * 4 + 3] = v & 0xff;
  }
  return out;
}

/** RFC 2104 HMAC-SHA1（支持任意长度密钥，超过 64 字节先做 SHA-1 压缩） */
export function hmacSha1Bytes(keyBytes: Uint8Array, messageBytes: Uint8Array): Uint8Array {
  const blockSize: number = 64;
  const keyBlock: Uint8Array = new Uint8Array(blockSize);
  if (keyBytes.length > blockSize) {
    keyBlock.set(sha1DigestBytes(keyBytes), 0);
  } else {
    keyBlock.set(keyBytes, 0);
  }

  const innerInput: Uint8Array = new Uint8Array(blockSize + messageBytes.length);
  const outerPad: Uint8Array = new Uint8Array(blockSize + 20);
  for (let i = 0; i < blockSize; i++) {
    innerInput[i] = keyBlock[i] ^ 0x36;
    outerPad[i] = keyBlock[i] ^ 0x5c;
  }
  innerInput.set(messageBytes, blockSize);
  const innerHash: Uint8Array = sha1DigestBytes(innerInput);
  outerPad.set(innerHash, blockSize);
  return sha1DigestBytes(outerPad);
}

const BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export function encodeBase64Bytes(bytes: Uint8Array): string {
  let out: string = '';
  const len: number = bytes.length;
  for (let i = 0; i < len; i += 3) {
    const b0: number = bytes[i];
    const has1: boolean = i + 1 < len;
    const has2: boolean = i + 2 < len;
    const b1: number = has1 ? bytes[i + 1] : 0;
    const b2: number = has2 ? bytes[i + 2] : 0;
    const triple: number = (b0 << 16) | (b1 << 8) | b2;
    out += BASE64_CHARS.charAt((triple >>> 18) & 0x3f);
    out += BASE64_CHARS.charAt((triple >>> 12) & 0x3f);
    out += has1 ? BASE64_CHARS.charAt((triple >>> 6) & 0x3f) : '=';
    out += has2 ? BASE64_CHARS.charAt(triple & 0x3f) : '=';
  }
  return out;
}

/**
 * 构造 QQ 互联官方 `/share` 签名原文（严格字典序 `appid` -> `nonce` -> `ts`，无 `https://` 前缀与多余空格）：
 * `POSTconnect.qq.com/share?appid=<appId>&nonce=<nonce>&ts=<timestampSec>&<shareJson>`
 */
export function buildQqShareSignCanonical(
  appId: number,
  nonce: number,
  timestampSec: number,
  shareJson: string
): string {
  const safeAppId: number = Math.max(0, Math.floor(appId));
  const safeNonce: number = Math.max(0, Math.floor(nonce));
  const safeTs: number = Math.max(0, Math.floor(timestampSec));
  return 'POSTconnect.qq.com/share?appid=' + String(safeAppId) +
    '&nonce=' + String(safeNonce) +
    '&ts=' + String(safeTs) +
    '&' + shareJson;
}

/** 计算 QQ 互联 `shareJsonSign`（Base64(HMAC-SHA1(appKey, canonical))） */
export function signQqSharePayload(
  appId: number,
  appKey: string,
  nonce: number,
  timestampSec: number,
  shareJson: string
): string {
  const canonical: string = buildQqShareSignCanonical(appId, nonce, timestampSec, shareJson);
  const digest: Uint8Array = hmacSha1Bytes(encodeUtf8BytesPure(appKey), encodeUtf8BytesPure(canonical));
  return encodeBase64Bytes(digest);
}

// ===================== Ark 业务载荷与回调解析 =====================

function clampQqText(raw: string, maxLen: number): string {
  const clean: string = raw.replace(/[\r\n\t]+/g, ' ').trim();
  if (clean.length <= maxLen) {
    return clean;
  }
  return clean.substring(0, Math.max(1, maxLen - 3)).trimEnd() + '...';
}

/**
 * 解析适合 QQ Ark `picture_url` 的标准网络封面地址：
 * - `msg_style = 0` 仅支持公网 HTTP/HTTPS 图片链接（`file://` 无法被 QQ 服务端拉取）；
 * - 对 B 站 BFS 图床自动剥离 `@960w.webp` 等后缀并选用标准 JPEG 缩略图 `@640w_400h_1c.jpg`，提高 QQ 客户端封面加载成功率。
 */
export function resolveQqArkPictureUrl(rawCoverUrl: string): string {
  const src: ShareCoverSource = resolveShareCoverSource(rawCoverUrl);
  if (src.kind !== 'network' || src.candidates.length === 0) {
    return '';
  }
  return src.candidates[0];
}

/** 构造 QQ 互联 Ark 图文卡片 `shareJson`（`msg_style = 0`） */
export function buildQqArkCardShareJson(
  copy: ShareCardCopyModel,
  rawCoverUrl: string
): QqArkShareJsonBuildResult {
  const picUrl: string = resolveQqArkPictureUrl(rawCoverUrl);
  const title: string = clampQqText(copy.cleanTitle !== '' ? copy.cleanTitle : '哔哩哔哩视频', QQ_ARK_TITLE_MAX_LEN);
  const summary: string = clampQqText(
    copy.description !== '' ? copy.description : copy.ownerLine,
    QQ_ARK_SUMMARY_MAX_LEN
  );
  const brief: string = clampQqText('[BalaBala] ' + title, QQ_ARK_BRIEF_MAX_LEN);
  const payloadObj: QqArkCardJsonObject = {
    msg_style: QQ_MSG_STYLE_ARK_CARD,
    title: title,
    summary: summary,
    brief: brief,
    url: copy.cleanUrl,
    picture_url: picUrl
  };
  return {
    shareJson: JSON.stringify(payloadObj),
    pictureUrl: picUrl,
    hasNetworkCover: picUrl !== ''
  };
}

/** 构造 QQ 互联大图消息 `shareJson`（`msg_style = 6`，传入 `fileUri.getUriFromPath` 生成的临时可读 URI） */
export function buildQqBigImageShareJson(posterFileUri: string): string {
  const cleanUri: string = posterFileUri.trim();
  const payloadObj: QqBigImageJsonObject = {
    msg_style: QQ_MSG_STYLE_BIG_IMAGE,
    share_uris: cleanUri !== '' ? [cleanUri] : []
  };
  return JSON.stringify(payloadObj);
}

/** 构造 QQ OpenAPI `qqShareReqParams` 完整请求对象（与 `@tencent/qq-open-sdk@1.0.4` 字段逐一对齐） */
export function buildQqShareReqParams(
  appId: number,
  appKey: string,
  shareJson: string,
  timestampSec: number,
  nonce: number,
  shareType: number = QQ_OPEN_SHARE_TYPE_CHAT,
  userOpenId: string = ''
): QqShareReqParamsPayload {
  const safeTs: number = Math.max(1, Math.floor(timestampSec));
  const safeNonce: number = Math.max(1, Math.floor(nonce));
  const sign: string = signQqSharePayload(appId, appKey, safeNonce, safeTs, shareJson);
  return {
    sdkVer: QQ_OPEN_SDK_VER,
    appId: Math.floor(appId),
    userOpenId: userOpenId,
    shareType: shareType,
    shareData: {
      shareJson: shareJson,
      timestamp: safeTs,
      nonce: safeNonce,
      shareJsonSign: sign
    }
  };
}

export function formatQqShareErrorHint(code: number, rawMessage: string): string {
  const cleanMsg: string = rawMessage.trim();
  if (code === 901310) {
    return 'QQ 分享签名校验失败（901310），请核对 QQ 互联 AppID 与 AppKey 及本机系统时间';
  }
  if (cleanMsg !== '' && code !== 0) {
    return 'QQ 分享失败：' + cleanMsg + '（' + String(code) + '）';
  }
  if (cleanMsg !== '') {
    return 'QQ 分享失败：' + cleanMsg;
  }
  if (code !== 0) {
    return 'QQ 分享失败（错误码 ' + String(code) + '）';
  }
  return 'QQ 分享失败，请检查 QQ 互联配置或改用封面图卡分享';
}

/** 判断传入 Want 是否为 QQ 互联分享回调（`qqopenapi://<appId>/share` 或 `https://<appId>/share`） */
export function isQqShareCallbackUri(uri: string, expectedAppId: number = 0): boolean {
  const clean: string = uri.trim();
  if (clean === '') {
    return false;
  }
  if (expectedAppId > 0) {
    const idStr: string = String(Math.floor(expectedAppId));
    return clean.startsWith('qqopenapi://' + idStr + '/share') ||
      clean.startsWith('https://' + idStr + '/share');
  }
  return /^qqopenapi:\/\/\d+\/share(?:[/?#]|$)/.test(clean);
}

/** 解析 QQ 互联回跳 `qqShareRsp` 参数，输出标准结果与用户可读提示 */
export function parseQqShareCallback(
  uri: string,
  rspObj: Record<string, Object> | undefined,
  expectedAppId: number = 0
): QqShareCallbackResult | null {
  if (!isQqShareCallbackUri(uri, expectedAppId)) {
    return null;
  }
  if (rspObj === undefined) {
    return {
      matched: true,
      resultType: QQ_RESULT_ERROR,
      code: -1,
      message: '',
      detail: '',
      userHint: 'QQ 分享回调缺少结果参数'
    };
  }
  const resultTypeRaw: Object | undefined = rspObj['resultType'];
  const resultType: number = typeof resultTypeRaw === 'number' && Number.isFinite(resultTypeRaw)
    ? Math.floor(resultTypeRaw)
    : QQ_RESULT_ERROR;
  const codeRaw: Object | undefined = rspObj['code'];
  const code: number = typeof codeRaw === 'number' && Number.isFinite(codeRaw)
    ? Math.floor(codeRaw)
    : 0;
  const msgRaw: Object | undefined = rspObj['message'];
  const message: string = typeof msgRaw === 'string' ? msgRaw : '';
  const detailRaw: Object | undefined = rspObj['detail'];
  const detail: string = typeof detailRaw === 'string' ? detailRaw : '';

  let userHint: string = '';
  if (resultType === QQ_RESULT_SUCCESS) {
    userHint = '已发送 Ark 分享卡片到 QQ';
  } else if (resultType === QQ_RESULT_CANCEL) {
    userHint = message.trim() !== '' ? message.trim() : '已取消 QQ 分享';
  } else {
    userHint = formatQqShareErrorHint(code, message);
  }
  return {
    matched: true,
    resultType: resultType,
    code: code,
    message: message,
    detail: detail,
    userHint: userHint
  };
}
