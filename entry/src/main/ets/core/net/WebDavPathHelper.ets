/**
 * WebDAV 服务器地址 / 远程目录 / 备份文件名纯逻辑解析与校验引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一处理服务器根地址 + 远程目录（支持多级路径、中文/空格安全分段编码、前导/尾随斜杠与反斜杠规范化）+ 文件名拼接；
 * - 生成按层级递增的 MKCOL 目录创建链，彻底解决多级远程目录单次 MKCOL 返回 409 / 404 的问题；
 * - 精准识别坚果云根目录 /dav/ 直写风险、缺少 /dav/ 前缀、服务地址与远程目录重复同名段等常见 404 诱因；
 * - 完整兼容旧版仅填 webDavUrl 且 webDavRemoteDir 为空的配置，以及云端旧版备份恢复时的目录保真规则。
 */

export const DEFAULT_WEBDAV_REMOTE_DIR: string = 'BalaBala';
export const DEFAULT_WEBDAV_FILE_NAME: string = 'balabala_backup.json';

export type WebDavValidationLevel = 'none' | 'info' | 'warn' | 'error';

export interface WebDavPathResolution {
  ok: boolean;
  isEmptyUrl: boolean;
  level: WebDavValidationLevel;
  message: string;
  normalizedBaseUrl: string;
  normalizedRemoteDir: string;
  normalizedFileName: string;
  dirUrl: string;
  fileUrl: string;
  displayDirUrl: string;
  displayFileUrl: string;
  mkcolUrls: string[];
  isJianguoyunHost: boolean;
  isJianguoyunRootRisk: boolean;
  missingJianguoyunDavPrefix: boolean;
  hasDuplicateDirSegment: boolean;
}

export interface WebDavRestoredConfig {
  webDavUrl: string;
  webDavRemoteDir: string;
}

interface ParsedBaseUrl {
  ok: boolean;
  isEmpty: boolean;
  error: string;
  scheme: string;
  authority: string;
  hostLower: string;
  segments: string[];
}

interface ParsedRemoteDir {
  ok: boolean;
  error: string;
  normalized: string;
  segments: string[];
  replacedBackslash: boolean;
}

interface ParsedFileName {
  ok: boolean;
  error: string;
  normalized: string;
}

const ILLEGAL_SEGMENT_CHARS: RegExp = /[\x00-\x1f\x7f?#:*"<>|]/;
const CONTROL_OR_SPACE_CHARS: RegExp = /[\x00-\x1f\x7f\s]/;

export function isJianguoyunWebDavHost(hostLower: string): boolean {
  const clean: string = hostLower.trim().toLowerCase();
  if (clean === 'dav.jianguoyun.com') {
    return true;
  }
  return clean.startsWith('dav.jianguoyun.com:');
}

export function isWebDavPropfindOkStatus(code: number): boolean {
  return code === 200 || code === 207 || code === 204;
}

export function isWebDavMkcolDirectOkStatus(code: number): boolean {
  return code === 201 || code === 200 || code === 204 || code === 405;
}

/**
 * 部分 WebDAV 服务端（如 Alist/OpenList 虚拟存储挂载点、只读父目录或斜杠重定向规范化）
 * 对已存在父目录执行 MKCOL 时会返回 301/302/403/409/500，此时应补测 PROPFIND 确认目录是否已存在。
 */
export function shouldProbeExistsAfterMkcolStatus(code: number): boolean {
  return code === 301 || code === 302 || code === 403 || code === 409 || code === 500;
}

export function decodePathSegmentSafely(seg: string): string {
  if (seg.indexOf('%') < 0) {
    return seg;
  }
  try {
    return decodeURIComponent(seg);
  } catch (_e) {
    return seg;
  }
}

export function encodePathSegmentSafely(seg: string): string {
  const decoded: string = decodePathSegmentSafely(seg);
  return encodeURIComponent(decoded);
}

function isMountRootSegment(seg: string): boolean {
  const lower: string = seg.toLowerCase();
  return lower === 'dav' || lower === 'webdav';
}

function isLocalWebDavHttpHost(hostRaw: string): boolean {
  const host: string = hostRaw.trim().toLowerCase();
  if (host === 'localhost' || host === '127.0.0.1' || host === '[::1]') {
    return true;
  }
  return /^10\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(host) ||
    /^192\.168\.\d{1,3}\.\d{1,3}$/.test(host) ||
    /^172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3}$/.test(host);
}

function extractWebDavCandidateHost(rest: string): string {
  const endIdx: number = rest.indexOf('/');
  const authority: string = endIdx >= 0 ? rest.substring(0, endIdx) : rest;
  if (authority.indexOf('@') >= 0 || authority.indexOf('\\') >= 0) {
    return '';
  }
  if (authority.startsWith('[')) {
    const closeIdx: number = authority.indexOf(']');
    return closeIdx > 1 ? authority.substring(0, closeIdx + 1).toLowerCase() : '';
  }
  const colonIdx: number = authority.indexOf(':');
  return (colonIdx >= 0 ? authority.substring(0, colonIdx) : authority).toLowerCase();
}

function parseBaseUrl(rawUrl: string): ParsedBaseUrl {
  const clean: string = rawUrl.trim();
  if (clean === '') {
    return {
      ok: false,
      isEmpty: true,
      error: '请先填写 WebDAV 服务地址',
      scheme: '',
      authority: '',
      hostLower: '',
      segments: []
    };
  }
  const lower: string = clean.toLowerCase();
  let scheme: string = '';
  let rest: string = '';
  if (lower.startsWith('https://')) {
    scheme = 'https://';
    rest = clean.substring(8);
  } else if (lower.startsWith('http://')) {
    scheme = 'http://';
    rest = clean.substring(7);
    const httpHost: string = extractWebDavCandidateHost(rest);
    if (!isLocalWebDavHttpHost(httpHost)) {
      return {
        ok: false,
        isEmpty: false,
        error: '公网 WebDAV 服务需使用 https:// 加密连接（仅本机/局域网地址允许 http://）',
        scheme: '',
        authority: '',
        hostLower: '',
        segments: []
      };
    }
  } else {
    return {
      ok: false,
      isEmpty: false,
      error: '服务地址需以 http:// 或 https:// 开头',
      scheme: '',
      authority: '',
      hostLower: '',
      segments: []
    };
  }

  if (rest.indexOf('?') >= 0 || rest.indexOf('#') >= 0) {
    return {
      ok: false,
      isEmpty: false,
      error: '服务地址不支持包含查询参数（?）或锚点（#）',
      scheme: '',
      authority: '',
      hostLower: '',
      segments: []
    };
  }
  if (rest.indexOf('\\') >= 0) {
    return {
      ok: false,
      isEmpty: false,
      error: '服务地址包含反斜杠 \\，请改用正斜杠 /',
      scheme: '',
      authority: '',
      hostLower: '',
      segments: []
    };
  }

  const slashIdx: number = rest.indexOf('/');
  const authority: string = slashIdx >= 0 ? rest.substring(0, slashIdx) : rest;
  const rawPath: string = slashIdx >= 0 ? rest.substring(slashIdx + 1) : '';
  if (authority === '' || CONTROL_OR_SPACE_CHARS.test(authority)) {
    return {
      ok: false,
      isEmpty: false,
      error: '服务地址格式无效，请检查主机名与端口',
      scheme: '',
      authority: '',
      hostLower: '',
      segments: []
    };
  }

  const rawParts: string[] = rawPath === '' ? [] : rawPath.split('/');
  const segments: string[] = [];
  for (let i = 0; i < rawParts.length; i++) {
    const part: string = rawParts[i];
    if (part === '') {
      continue;
    }
    if (part === '..' || part === '.') {
      return {
        ok: false,
        isEmpty: false,
        error: '服务地址路径不能包含「.」或「..」',
        scheme: '',
        authority: '',
        hostLower: '',
        segments: []
      };
    }
    const decoded: string = decodePathSegmentSafely(part);
    if (decoded.trim() === '' || ILLEGAL_SEGMENT_CHARS.test(decoded)) {
      return {
        ok: false,
        isEmpty: false,
        error: '服务地址路径包含非法字符，请检查后重试',
        scheme: '',
        authority: '',
        hostLower: '',
        segments: []
      };
    }
    segments.push(part);
  }

  return {
    ok: true,
    isEmpty: false,
    error: '',
    scheme: scheme,
    authority: authority,
    hostLower: authority.toLowerCase(),
    segments: segments
  };
}

function parseRemoteDir(rawDir: string): ParsedRemoteDir {
  const trimmed: string = rawDir.trim();
  if (trimmed === '') {
    return {
      ok: true,
      error: '',
      normalized: '',
      segments: [],
      replacedBackslash: false
    };
  }
  const lower: string = trimmed.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return {
      ok: false,
      error: '远程目录请填写相对目录路径（如 BalaBala），勿重复粘贴完整网址',
      normalized: '',
      segments: [],
      replacedBackslash: false
    };
  }
  if (ILLEGAL_SEGMENT_CHARS.test(trimmed)) {
    return {
      ok: false,
      error: '远程目录包含非法字符（? # : * " < > |），请修改',
      normalized: '',
      segments: [],
      replacedBackslash: false
    };
  }
  const replacedBackslash: boolean = trimmed.indexOf('\\') >= 0;
  const slashNorm: string = replacedBackslash ? trimmed.replace(/\\/g, '/') : trimmed;
  const rawParts: string[] = slashNorm.split('/');
  const segments: string[] = [];
  for (let i = 0; i < rawParts.length; i++) {
    const part: string = rawParts[i];
    if (part === '') {
      continue;
    }
    if (part === '..') {
      return {
        ok: false,
        error: '远程目录不能包含上级路径「..」',
        normalized: '',
        segments: [],
        replacedBackslash: replacedBackslash
      };
    }
    if (part === '.') {
      return {
        ok: false,
        error: '远程目录不能包含「.」路径段，请填写标准目录名',
        normalized: '',
        segments: [],
        replacedBackslash: replacedBackslash
      };
    }
    if (part.trim() === '') {
      return {
        ok: false,
        error: '远程目录包含空白路径段，请检查斜杠前后多余空格',
        normalized: '',
        segments: [],
        replacedBackslash: replacedBackslash
      };
    }
    segments.push(part.trim());
  }
  return {
    ok: true,
    error: '',
    normalized: segments.join('/'),
    segments: segments,
    replacedBackslash: replacedBackslash
  };
}

function parseFileName(rawFileName: string): ParsedFileName {
  const trimmed: string = rawFileName.trim();
  if (trimmed === '') {
    return {
      ok: true,
      error: '',
      normalized: DEFAULT_WEBDAV_FILE_NAME
    };
  }
  if (trimmed.indexOf('/') >= 0 || trimmed.indexOf('\\') >= 0) {
    return {
      ok: false,
      error: '文件名不能包含路径分隔符（/ 或 \\），子目录请填在「远程目录」中',
      normalized: ''
    };
  }
  if (trimmed === '.' || trimmed === '..') {
    return {
      ok: false,
      error: '文件名无效，请填写具体备份文件名（如 balabala_backup.json）',
      normalized: ''
    };
  }
  if (ILLEGAL_SEGMENT_CHARS.test(trimmed)) {
    return {
      ok: false,
      error: '文件名包含非法字符（? # : * " < > |），请修改',
      normalized: ''
    };
  }
  return {
    ok: true,
    error: '',
    normalized: trimmed
  };
}

function makeErrorResolution(
  message: string,
  isEmptyUrl: boolean = false
): WebDavPathResolution {
  return {
    ok: false,
    isEmptyUrl: isEmptyUrl,
    level: isEmptyUrl ? 'none' : 'error',
    message: message,
    normalizedBaseUrl: '',
    normalizedRemoteDir: '',
    normalizedFileName: DEFAULT_WEBDAV_FILE_NAME,
    dirUrl: '',
    fileUrl: '',
    displayDirUrl: '',
    displayFileUrl: '',
    mkcolUrls: [],
    isJianguoyunHost: false,
    isJianguoyunRootRisk: false,
    missingJianguoyunDavPrefix: false,
    hasDuplicateDirSegment: false
  };
}

function buildMkcolChain(
  origin: string,
  encodedBaseSegments: string[],
  encodedRemoteSegments: string[]
): string[] {
  const allSegments: string[] = encodedBaseSegments.concat(encodedRemoteSegments);
  if (allSegments.length === 0) {
    return [];
  }
  const hasMountPrefix: boolean = encodedBaseSegments.length > 0 && isMountRootSegment(encodedBaseSegments[0]);
  const urls: string[] = [];

  if (encodedRemoteSegments.length > 0) {
    const startIdx: number = hasMountPrefix ? 1 : encodedBaseSegments.length;
    for (let i = startIdx; i < allSegments.length; i++) {
      urls.push(origin + '/' + allSegments.slice(0, i + 1).join('/') + '/');
    }
    return urls;
  }

  // 远程目录留空（兼容旧版把完整目录直接写在服务地址中）
  if (hasMountPrefix) {
    if (encodedBaseSegments.length <= 1) {
      return [];
    }
    for (let i = 1; i < encodedBaseSegments.length; i++) {
      urls.push(origin + '/' + encodedBaseSegments.slice(0, i + 1).join('/') + '/');
    }
    return urls;
  }

  urls.push(origin + '/' + encodedBaseSegments.join('/') + '/');
  return urls;
}

export function resolveWebDavPath(
  rawBaseUrl: string,
  rawRemoteDir: string = '',
  rawFileName: string = DEFAULT_WEBDAV_FILE_NAME
): WebDavPathResolution {
  const base: ParsedBaseUrl = parseBaseUrl(rawBaseUrl);
  const remote: ParsedRemoteDir = parseRemoteDir(rawRemoteDir);
  const fn: ParsedFileName = parseFileName(rawFileName);
  if (!base.ok) {
    if (base.isEmpty) {
      if (!remote.ok) {
        return makeErrorResolution(remote.error, false);
      }
      if (!fn.ok) {
        return makeErrorResolution(fn.error, false);
      }
      return makeErrorResolution(base.error, true);
    }
    return makeErrorResolution(base.error, false);
  }
  if (!remote.ok) {
    return makeErrorResolution(remote.error, false);
  }
  if (!fn.ok) {
    return makeErrorResolution(fn.error, false);
  }

  const encodedBase: string[] = [];
  const decodedBase: string[] = [];
  for (let i = 0; i < base.segments.length; i++) {
    encodedBase.push(encodePathSegmentSafely(base.segments[i]));
    decodedBase.push(decodePathSegmentSafely(base.segments[i]));
  }

  const encodedRemote: string[] = [];
  const decodedRemote: string[] = [];
  for (let i = 0; i < remote.segments.length; i++) {
    encodedRemote.push(encodePathSegmentSafely(remote.segments[i]));
    decodedRemote.push(decodePathSegmentSafely(remote.segments[i]));
  }

  const allEncoded: string[] = encodedBase.concat(encodedRemote);
  const allDecoded: string[] = decodedBase.concat(decodedRemote);
  const origin: string = base.scheme + base.authority;

  const normalizedBaseUrl: string = origin + '/' + (encodedBase.length > 0 ? (encodedBase.join('/') + '/') : '');
  const dirUrl: string = origin + '/' + (allEncoded.length > 0 ? (allEncoded.join('/') + '/') : '');
  const displayDirUrl: string = origin + '/' + (allDecoded.length > 0 ? (allDecoded.join('/') + '/') : '');
  const encodedFile: string = encodePathSegmentSafely(fn.normalized);
  const decodedFile: string = decodePathSegmentSafely(fn.normalized);
  const fileUrl: string = dirUrl + encodedFile;
  const displayFileUrl: string = displayDirUrl + decodedFile;

  const mkcolUrls: string[] = buildMkcolChain(origin, encodedBase, encodedRemote);
  const jgyHost: boolean = isJianguoyunWebDavHost(base.hostLower);
  const missingJgyDav: boolean = jgyHost && (allDecoded.length === 0 || allDecoded[0].toLowerCase() !== 'dav');
  const jgyRootRisk: boolean = jgyHost && allDecoded.length === 1 && allDecoded[0].toLowerCase() === 'dav';
  const duplicateSeg: boolean = decodedBase.length > 0 &&
    decodedRemote.length > 0 &&
    decodedBase[decodedBase.length - 1].toLowerCase() === decodedRemote[0].toLowerCase();
  const remoteLooksLikeJson: boolean = decodedRemote.length > 0 &&
    decodedRemote[decodedRemote.length - 1].toLowerCase().endsWith('.json');

  let level: WebDavValidationLevel = 'none';
  let message: string = '';

  if (missingJgyDav) {
    level = 'warn';
    message = '坚果云 WebDAV 地址通常需以 /dav/ 开头（如 https://dav.jianguoyun.com/dav/），缺少 /dav/ 会导致 404';
  } else if (jgyRootRisk) {
    level = 'warn';
    message = '坚果云不支持直接在 /dav/ 根目录保存文件，请在「远程目录」填写子目录（如 BalaBala），否则同步会报 403/404';
  } else if (duplicateSeg) {
    level = 'warn';
    message = '服务地址末尾已包含同名目录「' + decodedRemote[0] + '」，将拼接为多层嵌套路径；如非刻意嵌套，请留空远程目录或仅填服务器根地址';
  } else if (remoteLooksLikeJson) {
    level = 'warn';
    message = '远程目录用于填写文件夹路径，备份文件名请在下方「文件名」中填写';
  } else if (remote.replacedBackslash) {
    level = 'info';
    message = '已自动将远程目录中的反斜杠 \\ 规范化为 /';
  }

  return {
    ok: true,
    isEmptyUrl: false,
    level: level,
    message: message,
    normalizedBaseUrl: normalizedBaseUrl,
    normalizedRemoteDir: remote.normalized,
    normalizedFileName: fn.normalized,
    dirUrl: dirUrl,
    fileUrl: fileUrl,
    displayDirUrl: displayDirUrl,
    displayFileUrl: displayFileUrl,
    mkcolUrls: mkcolUrls,
    isJianguoyunHost: jgyHost,
    isJianguoyunRootRisk: jgyRootRisk,
    missingJianguoyunDavPrefix: missingJgyDav,
    hasDuplicateDirSegment: duplicateSeg
  };
}

/**
 * 为缺少 /dav/ 前缀的坚果云地址补全标准 /dav/ 挂载路径。
 */
export function fixJianguoyunDavPrefix(rawBaseUrl: string): string {
  const base: ParsedBaseUrl = parseBaseUrl(rawBaseUrl);
  if (!base.ok || !isJianguoyunWebDavHost(base.hostLower)) {
    return rawBaseUrl;
  }
  if (base.segments.length > 0 && base.segments[0].toLowerCase() === 'dav') {
    return rawBaseUrl;
  }
  const encoded: string[] = ['dav'];
  for (let i = 0; i < base.segments.length; i++) {
    encoded.push(encodePathSegmentSafely(base.segments[i]));
  }
  return base.scheme + base.authority + '/' + encoded.join('/') + '/';
}

/**
 * 恢复云端或离线备份后保留本机 WebDAV 路径配置：
 * - 若备份未配置 webDavUrl，保留本机 webDavUrl 与 webDavRemoteDir；
 * - 若旧版备份仅将完整目录写在 webDavUrl（webDavRemoteDir 为空），且与本机拆分的 (savedUrl + savedRemoteDir) 指向同一远端目录，
 *   保留本机拆分写法，避免恢复后「远程目录」被意外清空；
 * - 若备份与本机指向同一服务地址且备份未带 webDavRemoteDir，保留本机 webDavRemoteDir；
 * - 若备份指向全新不同的完整地址且 webDavRemoteDir 为空，不盲目拼接旧 savedRemoteDir 防止双重嵌套。
 */
export function mergeRestoredWebDavConfig(
  restoredUrl: string,
  restoredRemoteDir: string,
  savedUrl: string,
  savedRemoteDir: string,
  savedFileName: string = DEFAULT_WEBDAV_FILE_NAME
): WebDavRestoredConfig {
  const rUrl: string = restoredUrl.trim();
  const rDir: string = restoredRemoteDir.trim();
  const sUrl: string = savedUrl.trim();
  const sDir: string = savedRemoteDir.trim();

  if (rUrl === '' && sUrl !== '') {
    return {
      webDavUrl: savedUrl,
      webDavRemoteDir: rDir !== '' ? restoredRemoteDir : savedRemoteDir
    };
  }
  if (rDir === '' && sDir !== '' && sUrl !== '' && rUrl !== '') {
    const restoredResolved: WebDavPathResolution = resolveWebDavPath(rUrl, '', savedFileName);
    const savedResolved: WebDavPathResolution = resolveWebDavPath(sUrl, sDir, savedFileName);
    if (restoredResolved.ok && savedResolved.ok) {
      if (restoredResolved.dirUrl === savedResolved.dirUrl) {
        return {
          webDavUrl: savedUrl,
          webDavRemoteDir: savedRemoteDir
        };
      }
      if (restoredResolved.normalizedBaseUrl === savedResolved.normalizedBaseUrl) {
        return {
          webDavUrl: restoredUrl,
          webDavRemoteDir: savedRemoteDir
        };
      }
    }
  }
  return {
    webDavUrl: restoredUrl,
    webDavRemoteDir: restoredRemoteDir
  };
}
