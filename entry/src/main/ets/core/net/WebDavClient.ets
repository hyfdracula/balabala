import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';

export interface WebDavResult {
  ok: boolean;
  statusCode: number;
  message: string;
  body: string;
}

/**
 * 纯原生 HarmonyOS RemoteCommunicationKit (rcp) WebDAV 云同步客户端（对齐 PiliNara）：
 * - 支持 Basic Auth 认证（UTF-8 Base64 编码）
 * - 支持 PROPFIND 连通测试、MKCOL 目录准备、PUT 上传备份 JSON、GET 拉取远端备份 JSON
 * - 兼容坚果云（dav.jianguoyun.com）、Nextcloud、Alist、InfiniCloud 等标准 WebDAV 服务
 */
export class WebDavClient {
  private static session: rcp.Session | null = null;

  private static ensureSession(): rcp.Session {
    if (WebDavClient.session === null) {
      WebDavClient.session = rcp.createSession({
        requestConfiguration: {
          transfer: {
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

  private static normalizeDirUrl(rawUrl: string): string {
    const clean: string = rawUrl.trim();
    if (clean === '') {
      return '';
    }
    return clean.endsWith('/') ? clean : (clean + '/');
  }

  private static buildFileUrl(baseUrl: string, fileName: string): string {
    const dir: string = WebDavClient.normalizeDirUrl(baseUrl);
    const fn: string = fileName.trim() !== '' ? fileName.trim() : 'balabala_backup.json';
    const cleanName: string = fn.startsWith('/') ? fn.substring(1) : fn;
    return dir + cleanName;
  }

  static async testConnection(baseUrl: string, user: string, pass: string): Promise<WebDavResult> {
    const dir: string = WebDavClient.normalizeDirUrl(baseUrl);
    if (dir === '' || (!dir.startsWith('http://') && !dir.startsWith('https://'))) {
      return { ok: false, statusCode: 0, message: '请输入有效的 http(s):// WebDAV 地址', body: '' };
    }
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'depth': '0'
      };
      const req: rcp.Request = new rcp.Request(dir, 'PROPFIND', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (res.statusCode === 200 || res.statusCode === 207 || res.statusCode === 204) {
        return { ok: true, statusCode: res.statusCode, message: '连接成功（HTTP ' + res.statusCode + '）', body: '' };
      }
      if (res.statusCode === 404) {
        // 尝试自动创建目标目录
        const mkRes: WebDavResult = await WebDavClient.ensureDirectory(dir, user, pass);
        if (mkRes.ok) {
          return { ok: true, statusCode: mkRes.statusCode, message: '连接成功并已创建远端目录', body: '' };
        }
        return { ok: false, statusCode: 404, message: '远端目录不存在（404），请确认父目录已创建', body: '' };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证失败（' + res.statusCode + '），请检查账号与应用密码', body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '服务器返回 HTTP ' + res.statusCode, body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '连接异常：' + String(e), body: '' };
    }
  }

  private static async ensureDirectory(dirUrl: string, user: string, pass: string): Promise<WebDavResult> {
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass)
      };
      const req: rcp.Request = new rcp.Request(dirUrl, 'MKCOL', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      const ok: boolean = res.statusCode === 201 || res.statusCode === 200 || res.statusCode === 204 || res.statusCode === 405;
      return { ok: ok, statusCode: res.statusCode, message: ok ? 'OK' : ('HTTP ' + res.statusCode), body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: String(e), body: '' };
    }
  }

  static async uploadBackup(
    baseUrl: string,
    user: string,
    pass: string,
    fileName: string,
    jsonContent: string
  ): Promise<WebDavResult> {
    const dir: string = WebDavClient.normalizeDirUrl(baseUrl);
    if (dir === '' || (!dir.startsWith('http://') && !dir.startsWith('https://'))) {
      return { ok: false, statusCode: 0, message: '请先填写 WebDAV 服务器地址', body: '' };
    }
    const targetUrl: string = WebDavClient.buildFileUrl(dir, fileName);
    // 尝试确保目录存在（忽略已存在返回 405）
    await WebDavClient.ensureDirectory(dir, user, pass);
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'content-type': 'application/json; charset=utf-8'
      };
      const req: rcp.Request = new rcp.Request(targetUrl, 'PUT', headers, jsonContent);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return { ok: true, statusCode: res.statusCode, message: '云端备份上传成功', body: '' };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证失败（' + res.statusCode + '），请检查应用密码', body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '上传失败（HTTP ' + res.statusCode + '）', body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '上传异常：' + String(e), body: '' };
    }
  }

  static async downloadBackup(
    baseUrl: string,
    user: string,
    pass: string,
    fileName: string
  ): Promise<WebDavResult> {
    const dir: string = WebDavClient.normalizeDirUrl(baseUrl);
    if (dir === '' || (!dir.startsWith('http://') && !dir.startsWith('https://'))) {
      return { ok: false, statusCode: 0, message: '请先填写 WebDAV 服务器地址', body: '' };
    }
    const targetUrl: string = WebDavClient.buildFileUrl(dir, fileName);
    try {
      const headers: rcp.RequestHeaders = {
        'authorization': WebDavClient.buildAuthHeader(user, pass),
        'accept': 'application/json, text/plain, */*'
      };
      const req: rcp.Request = new rcp.Request(targetUrl, 'GET', headers);
      const res: rcp.Response = await WebDavClient.ensureSession().fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        const txt: string = res.toString() ?? '';
        if (txt.trim() === '') {
          return { ok: false, statusCode: res.statusCode, message: '云端备份文件为空', body: '' };
        }
        return { ok: true, statusCode: res.statusCode, message: '已拉取云端备份', body: txt };
      }
      if (res.statusCode === 404) {
        return { ok: false, statusCode: 404, message: '云端尚未找到备份文件，请先上传', body: '' };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { ok: false, statusCode: res.statusCode, message: '认证失败（' + res.statusCode + '）', body: '' };
      }
      return { ok: false, statusCode: res.statusCode, message: '拉取失败（HTTP ' + res.statusCode + '）', body: '' };
    } catch (e) {
      return { ok: false, statusCode: 0, message: '拉取异常：' + String(e), body: '' };
    }
  }
}
