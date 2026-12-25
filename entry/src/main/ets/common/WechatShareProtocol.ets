import { ShareCardCopyModel } from './ShareCardRules';

/**
 * 微信开放平台 HarmonyOS OpenSDK 原生分享协议纯逻辑引擎（零第三方 ohpm 依赖 / 零 HarmonyOS SDK 运行时依赖）：
 * - 完整对齐腾讯 `@tencent/wechat_open_sdk`（v1.0.14–1.0.23）鸿蒙分享线协议：
 *   1. 网页链接卡片（`WXWebpageObject`, `type = 5`）：携带视频标题（<= 512 字节）、UP 主描述（<= 1024 字节）、
 *      B 站直达链接（<= 10KB）与 Base64 编码的 1:1 封面缩略图（<= 64KB，推荐 <= 28KB 兼顾三端显示），
 *      经 `openLink('wxopensdk://open_sdk_request_link', ...)` 或 `startAbility` 拉起微信发给好友/朋友圈；
 *   2. 封面海报直发（`WXImageObject`, `type = 2`）：经 `startAbility` + `FLAG_AUTH_READ_URI_PERMISSION` 直发 760x740 封面二维码海报；
 *   3. 回调解析（`wxopensdk_response` + `ohos.aafwk.param.callerBundleName` 白名单校验）：严格仅消费 `__type__ === 2` 的分享回执，
 *      并对 `errCode = -4 / -3 / -2 / -1` 输出清晰诊断提示（含「第三方应用信息校验失败」的 Bundle ID / AppIdentifier 自查指引）。
 * - 开源仓库严格不预置真实微信开放平台 AppID，支持发版构建时写入内置槽位或由开发者/自构建用户在设置页录入自有已审核移动应用 AppID。
 */

export const WECHAT_OPEN_SDK_LINK: string = 'wxopensdk://open_sdk_request_link';
export const WECHAT_PROBE_LINK: string = 'weixin://';
export const WECHAT_BUNDLE_NAME: string = 'com.tencent.wechat';
export const WECHAT_ENTRY_ABILITY: string = 'EntryAbility';
export const WECHAT_CALLBACK_ACTION: string = 'wxentity.action.open';

export const WECHAT_BUNDLE_CANDIDATES: string[] = [
  'com.tencent.wechat',
  'com.tencent.wechat.debug',
  'com.tencent.wechat.red',
  'com.tencent.wechat.purple',
  'com.tencent.wechat.blue',
  'com.tencent.wechat.yellow'
];

export const WECHAT_WANT_CALLER_BUNDLE_KEY: string = 'ohos.aafwk.param.callerBundleName';
export const WECHAT_WANT_REQUEST_KEY: string = 'wxopensdk_request';
export const WECHAT_WANT_RESPONSE_KEY: string = 'wxopensdk_response';
export const WECHAT_WANT_APPID_KEY: string = 'wxopensdk_appid';
export const WECHAT_WANT_FROM_KEY: string = 'from';
export const WECHAT_WANT_FROM_VALUE: string = '_wechat_open_sdk';
export const WECHAT_WANT_LINK_FEATURE_KEY: string = 'linkFeature';
export const WECHAT_WANT_LINK_FEATURE_VALUE: string = 'Pay';

export const WECHAT_CMD_SEND_MESSAGE: number = 2;
export const WECHAT_MEDIA_TYPE_IMAGE: number = 2;
export const WECHAT_MEDIA_TYPE_URL: number = 5;

export const WECHAT_SCENE_SESSION_NUM: number = 0;
export const WECHAT_SCENE_TIMELINE_NUM: number = 1;

export const WECHAT_ERR_OK: number = 0;
export const WECHAT_ERR_COMM: number = -1;
export const WECHAT_ERR_USER_CANCEL: number = -2;
export const WECHAT_ERR_SENT_FAILED: number = -3;
export const WECHAT_ERR_AUTH_DENIED: number = -4;
export const WECHAT_ERR_UNSUPPORTED: number = -5;
export const WECHAT_ERR_BAN: number = -6;

export const WECHAT_TITLE_MAX_BYTES: number = 512;
export const WECHAT_DESC_MAX_BYTES: number = 1024;
export const WECHAT_URL_MAX_BYTES: number = 10240;
export const WECHAT_THUMB_MAX_BYTES: number = 65536;

export type WechatShareStyle = 'webpage_card' | 'poster_image';
export type WechatShareScene = 'session' | 'timeline';
export type WechatConfigSource = 'user' | 'builtin' | 'none';
export type WechatConfigMissingReason = 'ok' | 'missing_app_id' | 'invalid_app_id';

export const WECHAT_SHARE_STYLE_WEBPAGE_CARD: WechatShareStyle = 'webpage_card';
export const WECHAT_SHARE_STYLE_POSTER_IMAGE: WechatShareStyle = 'poster_image';
export const WECHAT_SHARE_STYLE_DEFAULT: WechatShareStyle = WECHAT_SHARE_STYLE_WEBPAGE_CARD;

export const WECHAT_SHARE_SCENE_SESSION: WechatShareScene = 'session';
export const WECHAT_SHARE_SCENE_TIMELINE: WechatShareScene = 'timeline';
export const WECHAT_SHARE_SCENE_DEFAULT: WechatShareScene = WECHAT_SHARE_SCENE_SESSION;

/**
 * 开源版默认留空（严禁在公开仓库硬编码真实微信开放平台移动应用 AppID）；
 * 具备企业主体资质的发版维护者在 open.weixin.qq.com 完成鸿蒙应用（Bundle ID + AppIdentifier）审核后，
 * 可在此填入正式移动应用 AppID（形如 wx1234567890abcdef）以默认开启原生微信链接卡片。
 */
export const BUILTIN_WECHAT_OPEN_APP_ID: string = '';

export interface ResolvedWechatShareConfig {
  configured: boolean;
  source: WechatConfigSource;
  appId: string;
  style: WechatShareStyle;
  scene: WechatShareScene;
  missingReason: WechatConfigMissingReason;
}

export interface WechatShareParamsBuildResult {
  ok: boolean;
  params: Record<string, Object>;
  titleText: string;
  descText: string;
  titleByteLen: number;
  descByteLen: number;
  thumbByteLen: number;
  hasThumb: boolean;
  reason: string;
}

export interface WechatShareCallbackResult {
  matched: boolean;
  errCode: number;
  errStr: string;
  transaction: string;
  userHint: string;
}

export function normalizeWechatShareStyle(raw?: string): WechatShareStyle {
  if (raw === WECHAT_SHARE_STYLE_POSTER_IMAGE) {
    return WECHAT_SHARE_STYLE_POSTER_IMAGE;
  }
  return WECHAT_SHARE_STYLE_WEBPAGE_CARD;
}

export function normalizeWechatShareScene(raw?: string): WechatShareScene {
  if (raw === WECHAT_SHARE_SCENE_TIMELINE) {
    return WECHAT_SHARE_SCENE_TIMELINE;
  }
  return WECHAT_SHARE_SCENE_SESSION;
}

export function wechatShareSceneCode(scene: WechatShareScene): number {
  return scene === WECHAT_SHARE_SCENE_TIMELINE ? WECHAT_SCENE_TIMELINE_NUM : WECHAT_SCENE_SESSION_NUM;
}

export function wechatShareStyleLabel(style: string): string {
  return normalizeWechatShareStyle(style) === WECHAT_SHARE_STYLE_POSTER_IMAGE
    ? '微信直发海报'
    : '微信链接卡片';
}

export function wechatShareStyleSummary(style: string): string {
  if (normalizeWechatShareStyle(style) === WECHAT_SHARE_STYLE_POSTER_IMAGE) {
    return '经微信 OpenSDK 直发 760x740 高清视频封面与可扫码直达二维码海报';
  }
  return '经微信 OpenSDK 发送带 1:1 封面缩略图、标题、UP 主摘要与直达链接的原生网页卡片';
}

export function wechatShareSceneLabel(scene: string): string {
  return normalizeWechatShareScene(scene) === WECHAT_SHARE_SCENE_TIMELINE ? '朋友圈' : '好友会话';
}

/** 校验微信开放平台移动应用 AppID（标准格式为 wx + 16 位十六进制字符，总长 18 位），合法返回规范化小写串，否则返回空串 */
export function validateWechatOpenAppId(raw: string): string {
  const clean: string = raw.trim();
  if (!/^[wW][xX][0-9a-fA-F]{16}$/.test(clean)) {
    return '';
  }
  return clean.toLowerCase();
}

export function maskWechatAppId(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '未配置';
  }
  if (clean.length <= 8) {
    return clean.substring(0, 4) + '****';
  }
  return clean.substring(0, 6) + '****' + clean.substring(clean.length - 4);
}

/**
 * 解析当前生效的微信开放平台配置：
 * - 优先读取用户在设置页保存的移动应用 AppID；
 * - 其次回落到发版内置 AppID（开源基线为空）；
 * - 缺失或格式不符时返回明确诊断原因，不盲目发起必然报错的无效拉起。
 */
export function resolveEffectiveWechatShareConfig(
  userAppId: string,
  rawStyle?: string,
  rawScene?: string,
  builtinAppId: string = BUILTIN_WECHAT_OPEN_APP_ID
): ResolvedWechatShareConfig {
  const style: WechatShareStyle = normalizeWechatShareStyle(rawStyle);
  const scene: WechatShareScene = normalizeWechatShareScene(rawScene);
  const uRaw: string = userAppId.trim();
  const uValid: string = validateWechatOpenAppId(uRaw);
  if (uValid !== '') {
    return {
      configured: true,
      source: 'user',
      appId: uValid,
      style: style,
      scene: scene,
      missingReason: 'ok'
    };
  }
  const bValid: string = validateWechatOpenAppId(builtinAppId);
  if (uRaw === '' && bValid !== '') {
    return {
      configured: true,
      source: 'builtin',
      appId: bValid,
      style: style,
      scene: scene,
      missingReason: 'ok'
    };
  }
  return {
    configured: false,
    source: 'none',
    appId: uRaw,
    style: style,
    scene: scene,
    missingReason: uRaw === '' ? 'missing_app_id' : 'invalid_app_id'
  };
}

export function formatWechatConfigMissingHint(reason: WechatConfigMissingReason): string {
  if (reason === 'invalid_app_id') {
    return '微信开放平台移动应用 AppID 格式应为 wx 开头的 18 位十六进制编号';
  }
  return '需先配置企业主体微信开放平台移动应用 AppID（未配置时请使用「封面图卡」）';
}

export function formatWechatSettingsStatusText(cfg: ResolvedWechatShareConfig): string {
  if (!cfg.configured) {
    return '待配置 AppID';
  }
  return '已配置 \u00B7 ' + wechatShareStyleLabel(cfg.style);
}

/** 按 UTF-8 字节上限安全截断字符串（保护代理对不被截断，严格遵守微信 512B 标题 / 1KB 描述约束） */
export function clampUtf8ByByteLimit(raw: string, maxBytes: number): string {
  const clean: string = raw.replace(/[\r\n\t]+/g, ' ').trim();
  if (clean === '' || maxBytes <= 0) {
    return '';
  }
  const fullBytes: Uint8Array = encodeUtf8BytesPure(clean);
  if (fullBytes.length <= maxBytes) {
    return clean;
  }
  const ellipsisBytes: number = maxBytes >= 6 ? 3 : 0;
  const budget: number = Math.max(1, maxBytes - ellipsisBytes);
  let out: string = '';
  let used: number = 0;
  for (let i = 0; i < clean.length; i++) {
    let cp: number = clean.charCodeAt(i);
    let step: number = 1;
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < clean.length) {
      const low: number = clean.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        cp = ((cp - 0xd800) << 10) + (low - 0xdc00) + 0x10000;
        step = 2;
      }
    }
    const charBytes: number = cp <= 0x7f ? 1 : (cp <= 0x7ff ? 2 : (cp <= 0xffff ? 3 : 4));
    if (used + charBytes > budget) {
      break;
    }
    out += step === 2 ? clean.substring(i, i + 2) : clean.charAt(i);
    used += charBytes;
    if (step === 2) {
      i++;
    }
  }
  const trimmed: string = out.trimEnd();
  return ellipsisBytes > 0 ? (trimmed + '...') : trimmed;
}

/**
 * 构造微信 OpenSDK `SendMessageToWXReq` + `WXWebpageObject`（`TYPE_URL = 5`）Want 参数：
 * - 字段命名与结构 100% 对齐 `@tencent/wechat_open_sdk` `WXApiImpl.makeParameters` + `SendMessageToWXReq.serializeTo`；
 * - 封面缩略图自动校验 `<= 64KB` 后进行 Base64 编码写入 `wx_media_message_thumb_data`。
 */
export function buildWechatWebpageShareWantParams(
  appId: string,
  copy: ShareCardCopyModel,
  thumbBytes: Uint8Array | undefined,
  scene: WechatShareScene = WECHAT_SHARE_SCENE_SESSION,
  transaction: string = '',
  callbackAbility: string = WECHAT_ENTRY_ABILITY
): WechatShareParamsBuildResult {
  const validAppId: string = validateWechatOpenAppId(appId);
  if (validAppId === '') {
    return {
      ok: false,
      params: {},
      titleText: '',
      descText: '',
      titleByteLen: 0,
      descByteLen: 0,
      thumbByteLen: 0,
      hasThumb: false,
      reason: 'invalid_app_id'
    };
  }
  const cleanUrl: string = copy.cleanUrl.trim();
  const urlBytes: number = encodeUtf8BytesPure(cleanUrl).length;
  if (cleanUrl === '' || urlBytes > WECHAT_URL_MAX_BYTES) {
    return {
      ok: false,
      params: {},
      titleText: '',
      descText: '',
      titleByteLen: 0,
      descByteLen: 0,
      thumbByteLen: 0,
      hasThumb: false,
      reason: 'invalid_url'
    };
  }

  const titleText: string = clampUtf8ByByteLimit(
    copy.cleanTitle !== '' ? copy.cleanTitle : '哔哩哔哩视频',
    WECHAT_TITLE_MAX_BYTES
  );
  const descText: string = clampUtf8ByByteLimit(
    copy.description !== '' ? copy.description : copy.ownerLine,
    WECHAT_DESC_MAX_BYTES
  );

  const mediaObjectDict: Record<string, Object> = {};
  mediaObjectDict['wx_webpage_url'] = cleanUrl;
  mediaObjectDict['wx_webpage_issecretmsg'] = false;

  const messageDict: Record<string, Object> = {};
  messageDict['wx_media_message_title'] = titleText;
  messageDict['wx_media_message_description'] = descText;
  messageDict['wx_media_message_media_object_type'] = WECHAT_MEDIA_TYPE_URL;
  messageDict['wx_media_message_media_object'] = mediaObjectDict as Object;

  let thumbLen: number = 0;
  let hasThumb: boolean = false;
  if (thumbBytes !== undefined && thumbBytes.byteLength > 0 && thumbBytes.byteLength <= WECHAT_THUMB_MAX_BYTES) {
    messageDict['wx_media_message_thumb_data'] = encodeBase64Bytes(thumbBytes);
    thumbLen = thumbBytes.byteLength;
    hasThumb = true;
  }

  const reqDict: Record<string, Object> = {};
  reqDict['__type__'] = WECHAT_CMD_SEND_MESSAGE;
  if (transaction.trim() !== '') {
    reqDict['transaction'] = transaction.trim();
  }
  reqDict['callbackAbility'] = callbackAbility.trim() !== '' ? callbackAbility.trim() : WECHAT_ENTRY_ABILITY;
  reqDict['scene'] = wechatShareSceneCode(scene);
  reqDict['message'] = messageDict as Object;

  const params: Record<string, Object> = {};
  params[WECHAT_WANT_REQUEST_KEY] = reqDict as Object;
  params[WECHAT_WANT_APPID_KEY] = validAppId;
  params[WECHAT_WANT_FROM_KEY] = WECHAT_WANT_FROM_VALUE;
  params[WECHAT_WANT_LINK_FEATURE_KEY] = WECHAT_WANT_LINK_FEATURE_VALUE;

  return {
    ok: true,
    params: params,
    titleText: titleText,
    descText: descText,
    titleByteLen: encodeUtf8BytesPure(titleText).length,
    descByteLen: encodeUtf8BytesPure(descText).length,
    thumbByteLen: thumbLen,
    hasThumb: hasThumb,
    reason: 'ok'
  };
}

/**
 * 构造微信 OpenSDK `SendMessageToWXReq` + `WXImageObject`（`TYPE_IMAGE = 2`）Want 参数：
 * 配合 `startAbility` + `action: 'ohos.want.action.sendData'` + `uri` + `FLAG_AUTH_READ_URI_PERMISSION` 直发离屏封面二维码海报。
 */
export function buildWechatImageShareWantParams(
  appId: string,
  copy: ShareCardCopyModel,
  posterFileUri: string,
  thumbBytes: Uint8Array | undefined,
  scene: WechatShareScene = WECHAT_SHARE_SCENE_SESSION,
  transaction: string = '',
  callbackAbility: string = WECHAT_ENTRY_ABILITY
): WechatShareParamsBuildResult {
  const validAppId: string = validateWechatOpenAppId(appId);
  const cleanUri: string = posterFileUri.trim();
  if (validAppId === '' || cleanUri === '') {
    return {
      ok: false,
      params: {},
      titleText: '',
      descText: '',
      titleByteLen: 0,
      descByteLen: 0,
      thumbByteLen: 0,
      hasThumb: false,
      reason: validAppId === '' ? 'invalid_app_id' : 'invalid_uri'
    };
  }

  const titleText: string = clampUtf8ByByteLimit(
    copy.cleanTitle !== '' ? copy.cleanTitle : '哔哩哔哩视频',
    WECHAT_TITLE_MAX_BYTES
  );
  const descText: string = clampUtf8ByByteLimit(
    copy.description !== '' ? copy.description : copy.ownerLine,
    WECHAT_DESC_MAX_BYTES
  );

  const mediaObjectDict: Record<string, Object> = {};
  mediaObjectDict['uri'] = cleanUri;

  const messageDict: Record<string, Object> = {};
  messageDict['wx_media_message_title'] = titleText;
  messageDict['wx_media_message_description'] = descText;
  messageDict['wx_media_message_media_object_type'] = WECHAT_MEDIA_TYPE_IMAGE;
  messageDict['wx_media_message_media_object'] = mediaObjectDict as Object;

  let thumbLen: number = 0;
  let hasThumb: boolean = false;
  if (thumbBytes !== undefined && thumbBytes.byteLength > 0 && thumbBytes.byteLength <= WECHAT_THUMB_MAX_BYTES) {
    messageDict['wx_media_message_thumb_data'] = encodeBase64Bytes(thumbBytes);
    thumbLen = thumbBytes.byteLength;
    hasThumb = true;
  }

  const reqDict: Record<string, Object> = {};
  reqDict['__type__'] = WECHAT_CMD_SEND_MESSAGE;
  if (transaction.trim() !== '') {
    reqDict['transaction'] = transaction.trim();
  }
  reqDict['callbackAbility'] = callbackAbility.trim() !== '' ? callbackAbility.trim() : WECHAT_ENTRY_ABILITY;
  reqDict['scene'] = wechatShareSceneCode(scene);
  reqDict['message'] = messageDict as Object;

  const params: Record<string, Object> = {};
  params[WECHAT_WANT_REQUEST_KEY] = reqDict as Object;
  params[WECHAT_WANT_APPID_KEY] = validAppId;
  params[WECHAT_WANT_FROM_KEY] = WECHAT_WANT_FROM_VALUE;
  params[WECHAT_WANT_LINK_FEATURE_KEY] = WECHAT_WANT_LINK_FEATURE_VALUE;

  return {
    ok: true,
    params: params,
    titleText: titleText,
    descText: descText,
    titleByteLen: encodeUtf8BytesPure(titleText).length,
    descByteLen: encodeUtf8BytesPure(descText).length,
    thumbByteLen: thumbLen,
    hasThumb: hasThumb,
    reason: 'ok'
  };
}

export function isWechatCallerBundle(bundleName: string): boolean {
  const clean: string = bundleName.trim();
  if (clean === '') {
    return false;
  }
  for (let i = 0; i < WECHAT_BUNDLE_CANDIDATES.length; i++) {
    if (WECHAT_BUNDLE_CANDIDATES[i] === clean) {
      return true;
    }
  }
  return false;
}

export function formatWechatShareErrorHint(errCode: number, errStr: string): string {
  const cleanMsg: string = errStr.trim();
  if (errCode === WECHAT_ERR_OK) {
    return '已发送分享卡片到微信';
  }
  if (errCode === WECHAT_ERR_USER_CANCEL) {
    return '已取消微信分享';
  }
  if (errCode === WECHAT_ERR_AUTH_DENIED || errCode === WECHAT_ERR_BAN) {
    return '微信应用信息校验未通过，请核对开放平台 AppID、Bundle ID 与 AppIdentifier 是否一致';
  }
  if (errCode === WECHAT_ERR_UNSUPPORTED) {
    return '当前微信版本暂不支持此分享格式，请改用「封面图卡」分享';
  }
  if (errCode === WECHAT_ERR_SENT_FAILED) {
    return cleanMsg !== '' ? ('微信发送失败：' + cleanMsg) : '微信发送失败，请稍后重试或改用「封面图卡」';
  }
  if (cleanMsg !== '') {
    return '微信分享失败：' + cleanMsg + '（' + String(errCode) + '）';
  }
  return '微信分享未完成（错误码 ' + String(errCode) + '），请检查微信开放平台配置或改用「封面图卡」';
}

/**
 * 解析微信 OpenSDK 返回的 `wxopensdk_response`：
 * - 从 `EntryAbility` 入口解析时（`requireCallerCheck = true`）校验 `ohos.aafwk.param.callerBundleName` 白名单；
 * - 严格要求 `wxopensdk_response.__type__ === 2`（SendMessageToWXResp），避免误吞非微信回跳 Want。
 */
export function parseWechatShareCallback(
  parameters: Record<string, Object> | undefined,
  requireCallerCheck: boolean = true
): WechatShareCallbackResult | null {
  if (parameters === undefined) {
    return null;
  }
  if (requireCallerCheck) {
    const callerRaw: Object | undefined = parameters[WECHAT_WANT_CALLER_BUNDLE_KEY];
    const callerBundle: string = typeof callerRaw === 'string' ? callerRaw : '';
    if (!isWechatCallerBundle(callerBundle)) {
      return null;
    }
  }
  const respRaw: Object | undefined = parameters[WECHAT_WANT_RESPONSE_KEY];
  if (respRaw === undefined || respRaw === null || typeof respRaw !== 'object') {
    return null;
  }
  const respObj: Record<string, Object> = respRaw as Record<string, Object>;
  const typeRaw: Object | undefined = respObj['__type__'];
  const cmdType: number = typeof typeRaw === 'number' && Number.isFinite(typeRaw) ? Math.floor(typeRaw) : -1;
  if (cmdType !== WECHAT_CMD_SEND_MESSAGE) {
    return null;
  }
  const codeRaw: Object | undefined = respObj['errCode'];
  const errCode: number = typeof codeRaw === 'number' && Number.isFinite(codeRaw)
    ? Math.floor(codeRaw)
    : WECHAT_ERR_COMM;
  const msgRaw: Object | undefined = respObj['errStr'];
  const errStr: string = typeof msgRaw === 'string' ? msgRaw : '';
  const txRaw: Object | undefined = respObj['transaction'];
  const transaction: string = typeof txRaw === 'string' ? txRaw : '';

  return {
    matched: true,
    errCode: errCode,
    errStr: errStr,
    transaction: transaction,
    userHint: formatWechatShareErrorHint(errCode, errStr)
  };
}

// ===================== 纯 ArkTS UTF-8 / Base64 编码工具（零运行时依赖） =====================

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

const WECHAT_BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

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
    out += WECHAT_BASE64_CHARS.charAt((triple >>> 18) & 0x3f);
    out += WECHAT_BASE64_CHARS.charAt((triple >>> 12) & 0x3f);
    out += has1 ? WECHAT_BASE64_CHARS.charAt((triple >>> 6) & 0x3f) : '=';
    out += has2 ? WECHAT_BASE64_CHARS.charAt(triple & 0x3f) : '=';
  }
  return out;
}
