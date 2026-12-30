import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { formatHttpCatchError } from './BiliHttp';
import {
  DEFAULT_WEBDAV_FILE_NAME,
  WebDavPathResolution,
  isWebDavMkcolDirectOkStatus,
  isWebDavPropfindOkStatus,
  resolveWebDavPath,
  shouldProbeExistsAfterMkcolStatus
} from './WebDavPathHelper';

export interface WebDavResult {
  ok: boolean;
  statusCode: number;
  message: string;
  body: string;
}

/**
 * 纯原生 HarmonyOS RemoteCommunicationKit (rcp) WebDAV 云同步客户端（对齐 PiliNara）：
 * - 支持 Basic Auth 认证（UTF-8 Base64 编码）
 * - 支持服务器地址 + 多级远程目录（先 PROPFIND 判存，缺失再逐级 MKCOL）+ 文件名解析与校验
 * - 支持 PROPFIND 连通测试、MKCOL 逐级目录准备、PUT 上传备份 JSON、GET 拉取远端备份 JSON
 * - 兼容坚果云（dav.jianguoyun.com）、Nextcloud、Alist / OpenList、InfiniCloud 等标准 WebDAV 服务
 */
export class WebDavClient {
  private static session: rcp.Session | null = null;

  private static ensureSession(): rcp.Session {
    if (WebDavClient.session === null) {
      WebDavClient.session = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: false,
            timeout: {
              connectMs: 12000,
              transferMs: 25000
            }
          }
        }
      });
    }
    return WebDavClient.session;
  }

  private static encodeBase64Utf8(input: string): string {
    const encoder: util.TextEncoder = new util.TextEncoder();
    const bytes: Uint8Array = encoder.encodeInto(input);
    const helper: util.Base64Helper = new util.Base64Helper();
    return helper.encodeToStringSync(bytes);
  }

  private static buildAuthHeader(user: string, pass: string): string {
    return 'Basic ' + WebDavClient.encodeBase64Utf8(user + ':' + pass);
  }

  private static async probeDirectoryStatus(dirUrl: string, user: string, pass: string): Promise<number> {
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'depth': '0'
      };
      const req: rcp.Request = new rcp.Request(dirUrl, 'PROPFIND', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      return res.statusCode;
    } catch (_e) {
      return 0;
    }
  }

  private static async ensureDirectoryChain(
    mkcolUrls: string[],
    user: string,
    pass: string
  ): Promise<WebDavResult> {
    if (mkcolUrls.length === 0) {
      return { ok: true, statusCode: 200, message: 'OK', body: '' };
    }
    let lastStatus: number = 201;
    for (let i = 0; i < mkcolUrls.length; i++) {
      const targetDir: string = mkcolUrls[i];
      try {
        const headers: rcp.RequestHeaders = {
          'authorization': WebDavClient.buildAuthHeader(user, pass)
        };
        const req: rcp.Request = new rcp.Request(targetDir, 'MKCOL', headers);
        const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
        const code: number = res.statusCode;
        if (isWebDavMkcolDirectOkStatus(code)) {
          lastStatus = code;
          continue;
        }
        // 部分 WebDAV 服务端（如 Alist 虚拟挂载点、只读父目录或重定向规范化）返回 301/302/403/409/500 时，
        // 补测 PROPFIND 确认该级目录是否已存在，避免阻塞后续子目录创建。
        if (shouldProbeExistsAfterMkcolStatus(code)) {
          const probeCode: number = await WebDavClient.probeDirectoryStatus(targetDir, user, pass);
          if (isWebDavPropfindOkStatus(probeCode)) {
            lastStatus = probeCode;
            continue;
          }
        }
        // 极少数服务端不接受 MKCOL 带尾随斜杠（返回 301/302/400），去掉尾斜杠重试一次
        if ((code === 301 || code === 302 || code === 400) && targetDir.endsWith('/') && targetDir.length > 1) {
          const noSlashUrl: string = targetDir.substring(0, targetDir.length - 1);
          const retryReq: rcp.Request = new rcp.Request(noSlashUrl, 'MKCOL', headers);
          const retryRes: rcp.Response = await WebDavClient.ensureSession().fetch(retryReq);
          if (isWebDavMkcolDirectOkStatus(retryRes.statusCode)) {
            lastStatus = retryRes.statusCode;
            continue;
          }
        }
        return { ok: false, statusCode: code, message: 'HTTP ' + code, body: '' };
      } catch (e) {
        return { ok: false, statusCode: 0, message: formatHttpCatchError(e as Object), body: '' };
      }
    }
    return { ok: true, statusCode: lastStatus, message: 'OK', body: '' };
  }

  static async testConnection(
    baseUrl: string,
    user: string,
    pass: string,
    remoteDir: string = ''
  ): Promise<WebDavResult> {
    const resolved: WebDavPathResolution = resolveWebDavPath(baseUrl, remoteDir, DEFAULT_WEBDAV_FILE_NAME);
    if (!resolved.ok) {
      return { ok: false, statusCode: 0, message: resolved.message, body: '' };
    }
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'depth': '0'
      };
      const req: rcp.Request = new rcp.Request(resolved.dirUrl, 'PROPFIND', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (isWebDavPropfindOkStatus(res.statusCode)) {
        if (resolved.isJianguoyunRootRisk) {
          return {
            ok: false,
            statusCode: res.statusCode,
            message: '根地址已连通，但坚果云不允许直接在 /dav/ 根目录保存文件，请填写「远程目录」（如 BalaBala）',
            body: ''
          };
        }
        return { ok: true, statusCode: res.statusCode, message: '连接成功（HTTP ' + res.statusCode + '）', body: '' };
      }
      if (res.statusCode === 404) {
        if (resolved.missingJianguoyunDavPrefix) {
          return {
            ok: false,
            statusCode: 404,
            message: '远端目录不存在（404）：坚果云地址需包含 /dav/ 前缀（如 https://dav.jianguoyun.com/dav/）',
            body: ''
          };
        }
        const mkRes: WebDavResult = await WebDavClient.ensureDirectoryChain(resolved.mkcolUrls, user, pass);
        if (mkRes.ok) {
          return { ok: true, statusCode: mkRes.statusCode, message: '连接成功并已自动创建远端目录', body: '' };
        }
        if (mkRes.statusCode === 401 || mkRes.statusCode === 403) {
          return {
            ok: false,
            statusCode: mkRes.statusCode,
            message: '远端目录不存在且创建被拒（' + mkRes.statusCode + '），请检查账号权限或远程目录配置',
            body: ''
          };
        }
        return {
          ok: false,
          statusCode: 404,
          message: '远端目录不存在（404），自动创建失败（' + mkRes.message + '），请检查服务地址与远程目录',
          body: ''
        };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证失败（' + res.statusCode + '），请检查账号与应用密码', body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '服务器返回 HTTP ' + res.statusCode, body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '连接异常：' + formatHttpCatchError(e as Object), body: '' };
    }
  }

  static async uploadBackup(
    baseUrl: string,
    user: string,
    pass: string,
    fileName: string,
    jsonContent: string,
    remoteDir: string = ''
  ): Promise<WebDavResult> {
    const resolved: WebDavPathResolution = resolveWebDavPath(baseUrl, remoteDir, fileName);
    if (!resolved.ok) {
      return { ok: false, statusCode: 0, message: resolved.message, body: '' };
    }
    if (resolved.isJianguoyunRootRisk) {
      return {
        ok: false,
        statusCode: 0,
        message: '坚果云不支持直接在 /dav/ 根目录上传文件，请先填写「远程目录」（如 BalaBala）',
        body: ''
      };
    }
    // 先探测目标目录是否已存在，已存在直接跳过 MKCOL（降低坚果云频率消耗并规避 Alist 挂载根 403/409）
    const probeCode: number = await WebDavClient.probeDirectoryStatus(resolved.dirUrl, user, pass);
    if (probeCode === 401) {
      return { ok: false, statusCode: 401, message: '认证失败（401），请检查账号与应用密码', body: '' };
    }
    if (!isWebDavPropfindOkStatus(probeCode)) {
      const mkRes: WebDavResult = await WebDavClient.ensureDirectoryChain(resolved.mkcolUrls, user, pass);
      if (!mkRes.ok && mkRes.statusCode === 401) {
        return { ok: false, statusCode: 401, message: '认证失败（401），请检查账号与应用密码', body: '' };
      }
    }
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'content-type': 'application/json; charset=utf-8'
      };
      const req: rcp.Request = new rcp.Request(resolved.fileUrl, 'PUT', headers, jsonContent);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return { ok: true, statusCode: res.statusCode, message: '云端备份上传成功', body: '' };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证或目录写入权限不足（' + res.statusCode + '），请检查应用密码与远程目录', body: '' };
      }
      if (res.statusCode === 404 || res.statusCode === 409) {
        const extraHint: string = resolved.missingJianguoyunDavPrefix
          ? '（坚果云地址需包含 /dav/ 前缀）'
          : '（请确认服务地址与远程目录有效）';
        return { ok: false, statusCode: res.statusCode, message: '远端目录不存在或无法写入（HTTP ' + res.statusCode + '）' + extraHint, body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '上传失败（HTTP ' + res.statusCode + '）', body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '上传异常：' + formatHttpCatchError(e as Object), body: '' };
    }
  }

  static async downloadBackup(
    baseUrl: string,
    user: string,
    pass: string,
    fileName: string,
    remoteDir: string = ''
  ): Promise<WebDavResult> {
    const resolved: WebDavPathResolution = resolveWebDavPath(baseUrl, remoteDir, fileName);
    if (!resolved.ok) {
      return { ok: false, statusCode: 0, message: resolved.message, body: '' };
    }
    if (resolved.isJianguoyunRootRisk) {
      return {
        ok: false,
        statusCode: 0,
        message: '坚果云不支持在 /dav/ 根目录读写文件，请先填写「远程目录」（如 BalaBala）',
        body: ''
      };
    }
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'accept': 'application/json, text/plain, */*'
      };
      const req: rcp.Request = new rcp.Request(resolved.fileUrl, 'GET', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const txt: string = res.toString() ?? '';
        if (txt.trim() === '') {
          return { ok: false, statusCode: res.statusCode, message: '云端备份文件为空', body: '' };
        }
        return { ok: true, statusCode: res.statusCode, message: '已拉取云端备份', body: txt };
      }
      if (res.statusCode === 404) {
        const extraHint: string = resolved.missingJianguoyunDavPrefix
          ? '（坚果云地址需包含 /dav/ 前缀）'
          : '，请确认远程目录与文件名是否正确或先执行上传';
        return { ok: false, statusCode: 404, message: '未找到云端备份文件（404）' + extraHint, body: '' };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证失败（' + res.statusCode + '），请检查账号与应用密码', body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '拉取失败（HTTP ' + res.statusCode + '）', body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '拉取异常：' + formatHttpCatchError(e as Object), body: '' };
    }
  }
}
