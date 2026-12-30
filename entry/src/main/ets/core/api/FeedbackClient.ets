import { bundleManager } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { connection, http } from '@kit.NetworkKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';

/** 共享反馈后端域名（Cloudflare Worker + D1 + R2，与 B 站网络层彻底隔离）。 */
export const FEEDBACK_BASE: string = 'https://feedback.juo.de5.net';
export const FEEDBACK_APP_SLUG: string = 'balabala';

export interface FeedbackKindOption {
  id: string;
  label: string;
  desc: string;
}

export const FEEDBACK_KIND_OPTIONS: FeedbackKindOption[] = [
  { id: 'bug', label: '问题反馈', desc: '播放异常、闪退或功能失效' },
  { id: 'feature', label: '功能建议', desc: '希望新增的能力或体验改进' },
  { id: 'ux', label: '体验问题', desc: '界面排版、动效或交互细节' },
  { id: 'other', label: '其他', desc: '使用咨询与其他说明' }
];

export interface FeedbackReply {
  author?: string;
  from?: string;
  text: string;
  at: number;
}

export interface FeedbackFile {
  name: string;
  kind: string;
  size: number;
  at: number;
}

export interface FeedbackTicket {
  id: string;
  app?: string;
  kind: string;
  title: string;
  body: string;
  status: string;
  app_version: string;
  env: string;
  contact: string;
  notify: boolean;
  created_at: number;
  updated_at: number;
  replies: FeedbackReply[];
  files: FeedbackFile[];
}

export interface NewFeedbackTicket {
  kind: string;
  body: string;
  env: string;
  contact: string;
}

export interface FeedbackUploadSpec {
  kind: string;
  label: string;
  limit: number;
  count: number;
  mime: string;
}

export const UPLOAD_SCREENSHOT: FeedbackUploadSpec = {
  kind: 'screenshot',
  label: '截图',
  limit: 10 * 1024 * 1024,
  count: 3,
  mime: 'image/png'
};

export const UPLOAD_VIDEO: FeedbackUploadSpec = {
  kind: 'video',
  label: '录屏',
  limit: 30 * 1024 * 1024,
  count: 1,
  mime: 'video/mp4'
};

export const UPLOAD_LOG: FeedbackUploadSpec = {
  kind: 'log',
  label: '运行日志',
  limit: 20 * 1024 * 1024,
  count: 1,
  mime: 'text/plain; charset=utf-8'
};

const FB_STORE: string = 'balabala_fb';
const KEY_INSTALL: string = 'install_id';
const KEY_CONTACT: string = 'contact';
const KEY_AUTO_LOG: string = 'auto_attach_log';

interface FailBody {
  code?: string;
  message?: string;
}

interface SubmitResp {
  ok?: boolean;
  id?: string;
}

interface MineResp {
  ok?: boolean;
  tickets?: FeedbackTicket[];
}

interface DetailResp {
  ok?: boolean;
  ticket?: FeedbackTicket;
}

function pad2(n: number): string {
  return n < 10 ? '0' + String(n) : String(n);
}

function fbStore(): preferences.Preferences | null {
  try {
    const opts: preferences.Options = { name: FB_STORE };
    return preferences.getPreferencesSync(AppCtx.ability(), opts);
  } catch (_e) {
    return null;
  }
}

function generateRandomHex32(): string {
  try {
    const rawBytes: Uint8Array = cryptoFramework.createRandom().generateRandomSync(16).data;
    let hex: string = '';
    for (let i = 0; i < rawBytes.length; i++) {
      const h: string = rawBytes[i].toString(16);
      hex += h.length === 1 ? '0' + h : h;
    }
    if (hex.length === 32) {
      return hex;
    }
  } catch (_e) {
  }
  const chars: string = '0123456789abcdef';
  let fallback: string = '';
  for (let i = 0; i < 32; i++) {
    fallback += chars.charAt(Math.floor(Math.random() * 16));
  }
  return fallback;
}

function guessMimeByName(name: string, fallback: string): string {
  const low: string = name.toLowerCase();
  if (low.endsWith('.jpg') || low.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  if (low.endsWith('.png')) {
    return 'image/png';
  }
  if (low.endsWith('.webp')) {
    return 'image/webp';
  }
  if (low.endsWith('.gif')) {
    return 'image/gif';
  }
  if (low.endsWith('.mp4') || low.endsWith('.m4v')) {
    return 'video/mp4';
  }
  if (low.endsWith('.mov')) {
    return 'video/quicktime';
  }
  if (low.endsWith('.txt') || low.endsWith('.log') || low.endsWith('.json')) {
    return 'text/plain; charset=utf-8';
  }
  return fallback;
}

function detectNetworkType(): string {
  try {
    const bearers: number[] = [];
    const addCaps = (caps?: connection.NetCapabilities): void => {
      if (caps === undefined || caps.bearerTypes === undefined) {
        return;
      }
      for (let i = 0; i < caps.bearerTypes.length; i++) {
        const b: number = caps.bearerTypes[i];
        if (bearers.indexOf(b) < 0) {
          bearers.push(b);
        }
      }
    };
    try {
      const all: connection.NetHandle[] = connection.getAllNetsSync();
      if (all !== undefined) {
        for (let i = 0; i < all.length; i++) {
          const h: connection.NetHandle = all[i];
          if (h !== undefined && h.netId !== 0) {
            try {
              addCaps(connection.getNetCapabilitiesSync(h));
            } catch (_e) {
            }
          }
        }
      }
    } catch (_e) {
    }
    try {
      const defNet: connection.NetHandle | undefined = connection.getDefaultNetSync();
      if (defNet !== undefined && defNet.netId !== 0) {
        addCaps(connection.getNetCapabilitiesSync(defNet));
      }
    } catch (_e) {
    }
    if (bearers.length === 0) {
      return 'offline';
    }
    const hasWifi: boolean = bearers.indexOf(connection.NetBearType.BEARER_WIFI) >= 0;
    const hasCell: boolean = bearers.indexOf(connection.NetBearType.BEARER_CELLULAR) >= 0;
    const hasEth: boolean = bearers.indexOf(connection.NetBearType.BEARER_ETHERNET) >= 0;
    const hasVpn: boolean = bearers.indexOf(connection.NetBearType.BEARER_VPN) >= 0;
    if (hasWifi && hasCell) {
      return 'wifi+cellular';
    }
    if (hasWifi) {
      return 'wifi';
    }
    if (hasEth) {
      return 'ethernet';
    }
    if (hasCell) {
      return 'cellular';
    }
    if (hasVpn) {
      return 'vpn';
    }
    return 'other';
  } catch (_e) {
    return 'unknown';
  }
}

function formatHttpFail(code: number, body: string): string {
  let msg: string = '';
  if (body.startsWith('{')) {
    try {
      const j: FailBody = JSON.parse(body) as FailBody;
      msg = j.message !== undefined ? j.message : '';
    } catch (_e) {
      msg = '';
    }
  }
  if (code === 429) {
    return '今天提交次数过多，请明天再试。';
  }
  if (code === 413) {
    return msg !== '' ? '文件太大：' + msg : '文件太大。';
  }
  if (msg !== '') {
    return msg;
  }
  return '请求失败（HTTP ' + String(code) + '）。';
}

/**
 * BalaBala 独立应用内反馈客户端：
 * - 仅使用本地随机 32 位 hex 匿名 installId 隔离本机工单，绝不携带 B 站 Cookie/UID/账号凭据；
 * - 提交时自动声明 app='balabala'，直连共享反馈服务 https://feedback.juo.de5.net。
 */
export class FeedbackClient {
  private static cachedInstallId: string = '';

  /** 本机匿名安装 ID（32 位 hex，仅用于查询本机提过的 BalaBala 工单）。 */
  static installId(): string {
    if (FeedbackClient.cachedInstallId.length === 32) {
      return FeedbackClient.cachedInstallId;
    }
    const p: preferences.Preferences | null = fbStore();
    if (p !== null) {
      try {
        const saved: string = p.getSync(KEY_INSTALL, '') as string;
        if (saved.length === 32) {
          FeedbackClient.cachedInstallId = saved;
          return saved;
        }
      } catch (_e) {
      }
    }
    const hex: string = generateRandomHex32();
    FeedbackClient.cachedInstallId = hex;
    if (p !== null) {
      try {
        p.putSync(KEY_INSTALL, hex);
        p.flushSync();
      } catch (_e) {
      }
    }
    return hex;
  }

  static contactPref(): string {
    try {
      const p: preferences.Preferences | null = fbStore();
      return p !== null ? (p.getSync(KEY_CONTACT, '') as string) : '';
    } catch (_e) {
      return '';
    }
  }

  static setContactPref(val: string): void {
    try {
      const p: preferences.Preferences | null = fbStore();
      if (p !== null) {
        p.putSync(KEY_CONTACT, val);
        p.flushSync();
      }
    } catch (_e) {
    }
  }

  static autoLogPref(): boolean {
    try {
      const p: preferences.Preferences | null = fbStore();
      return p !== null ? (p.getSync(KEY_AUTO_LOG, false) as boolean) : false;
    } catch (_e) {
      return false;
    }
  }

  static setAutoLogPref(on: boolean): void {
    try {
      const p: preferences.Preferences | null = fbStore();
      if (p !== null) {
        p.putSync(KEY_AUTO_LOG, on);
        p.flushSync();
      }
    } catch (_e) {
    }
  }

  static appVersion(): string {
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      return info.versionName;
    } catch (_e) {
      return '';
    }
  }

  static envLine(): string {
    let verCode: string = '';
    try {
      const info: bundleManager.BundleInfo =
        bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      verCode = String(info.versionCode);
    } catch (_e) {
      verCode = '';
    }
    const ver: string = FeedbackClient.appVersion();
    const sys: string = deviceInfo.osFullName !== undefined ? deviceInfo.osFullName : '';
    const api: string = String(deviceInfo.sdkApiVersion);
    const model: string = deviceInfo.marketName !== undefined && deviceInfo.marketName !== ''
      ? deviceInfo.marketName : deviceInfo.productModel;
    const head: string = verCode !== '' ? ver + ' (' + verCode + ')' : ver;
    return head + ' · ' + sys + ' (API ' + api + ') - ' + model + ' · ' + detectNetworkType();
  }

  static statusText(s: string): string {
    if (s === 'open') {
      return '待处理';
    }
    if (s === 'doing') {
      return '处理中';
    }
    if (s === 'done') {
      return '已完成';
    }
    if (s === 'wontfix') {
      return '不修了';
    }
    return s;
  }

  static kindText(k: string): string {
    for (let i = 0; i < FEEDBACK_KIND_OPTIONS.length; i++) {
      if (FEEDBACK_KIND_OPTIONS[i].id === k) {
        return FEEDBACK_KIND_OPTIONS[i].label;
      }
    }
    return k;
  }

  static isDevReply(r: FeedbackReply): boolean {
    const a: string = (r.author ?? r.from ?? '').toLowerCase();
    return a === 'dev' || a === 'admin';
  }

  static stampText(ms: number): string {
    if (!Number.isFinite(ms) || ms <= 0) {
      return '';
    }
    const d: Date = new Date(ms);
    return pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' +
      pad2(d.getHours()) + ':' + pad2(d.getMinutes());
  }

  static formatTicketCopy(t: FeedbackTicket): string {
    const lines: string[] = [];
    lines.push('【' + t.id + '】' + FeedbackClient.statusText(t.status));
    lines.push(t.title);
    lines.push('');
    lines.push(t.body);
    lines.push('');
    lines.push('运行环境：' + (t.env !== '' ? t.env : '（未采集）'));
    if (t.contact !== '') {
      lines.push('联系方式：' + t.contact);
    }
    lines.push('提交时间：' + FeedbackClient.stampText(t.created_at));
    if (t.files !== undefined && t.files.length > 0) {
      const parts: string[] = [];
      for (let i = 0; i < t.files.length; i++) {
        parts.push(t.files[i].name + ' (' + Format.bytes(t.files[i].size) + ')');
      }
      lines.push('附件：' + parts.join('、'));
    }
    if (t.replies !== undefined && t.replies.length > 0) {
      lines.push('');
      lines.push('— 处理记录 —');
      for (let i = 0; i < t.replies.length; i++) {
        const r: FeedbackReply = t.replies[i];
        const who: string = FeedbackClient.isDevReply(r) ? '开发者' : '我';
        lines.push(FeedbackClient.stampText(r.at) + ' ' + who + '：' + r.text);
      }
    }
    return lines.join('\n');
  }

  private static async send(
    method: http.RequestMethod,
    path: string,
    body: string,
    extra: Record<string, string>,
    bin?: ArrayBuffer,
    readTimeoutMs: number = 25000
  ): Promise<string> {
    const install: string = FeedbackClient.installId();
    const req: http.HttpRequest = http.createHttp();
    const header: Record<string, string> = {
      'x-install': install,
      'x-app': FEEDBACK_APP_SLUG
    };
    const keys: string[] = Object.keys(extra);
    for (let i = 0; i < keys.length; i++) {
      header[keys[i]] = extra[keys[i]];
    }
    try {
      const res: http.HttpResponse = await req.request(FEEDBACK_BASE + path, {
        method: method,
        header: header,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 10000,
        readTimeout: readTimeoutMs,
        extraData: bin !== undefined ? bin : (body !== '' ? body : undefined)
      });
      const text: string = typeof res.result === 'string' ? res.result as string : '';
      if (res.responseCode < 200 || res.responseCode >= 300) {
        DiagLog.record('FB', method + ' ' + path + ' -> HTTP ' + String(res.responseCode));
        throw new Error(formatHttpFail(res.responseCode, text));
      }
      return text;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      if (err !== undefined && err.message !== undefined && err.message !== '') {
        throw new Error(err.message);
      }
      throw new Error('连不上反馈服务，请检查网络后重试。');
    } finally {
      req.destroy();
    }
  }

  static async submitTicket(t: NewFeedbackTicket): Promise<string> {
    const payload: string = JSON.stringify({
      app: FEEDBACK_APP_SLUG,
      kind: t.kind,
      body: t.body,
      env: t.env,
      contact: t.contact,
      notify: false,
      appVersion: FeedbackClient.appVersion()
    });
    const text: string = await FeedbackClient.send(
      http.RequestMethod.POST,
      '/v1/tickets',
      payload,
      { 'content-type': 'application/json; charset=utf-8' }
    );
    const parsed: SubmitResp = JSON.parse(text) as SubmitResp;
    const id: string = parsed.id !== undefined ? parsed.id : '';
    if (id === '') {
      throw new Error('服务器未返回工单号');
    }
    DiagLog.record('FB', 'submitted ticket ' + id + ' kind=' + t.kind);
    return id;
  }

  static async listMyTickets(): Promise<FeedbackTicket[]> {
    const text: string = await FeedbackClient.send(
      http.RequestMethod.GET,
      '/v1/mine?app=' + FEEDBACK_APP_SLUG,
      '',
      {}
    );
    const parsed: MineResp = JSON.parse(text) as MineResp;
    return parsed.tickets !== undefined ? parsed.tickets : [];
  }

  static async getTicketDetail(id: string): Promise<FeedbackTicket> {
    const text: string = await FeedbackClient.send(
      http.RequestMethod.GET,
      '/v1/tickets/' + encodeURIComponent(id),
      '',
      {}
    );
    const parsed: DetailResp = JSON.parse(text) as DetailResp;
    if (parsed.ticket === undefined) {
      throw new Error('未找到该工单');
    }
    return parsed.ticket;
  }

  static async uploadFile(id: string, spec: FeedbackUploadSpec, uri: string, name: string): Promise<void> {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    } catch (e) {
      const pe: BusinessError = e as BusinessError;
      throw new Error(spec.label + '无法读取：' + (pe !== undefined && pe.message !== undefined ? pe.message : '未知原因'));
    }
    try {
      const st: fileIo.Stat = fileIo.statSync(file.fd);
      if (st.size <= 0) {
        throw new Error(spec.label + '是空文件。');
      }
      if (st.size > spec.limit) {
        throw new Error(spec.label + '不能超过 ' + Format.bytes(spec.limit) + '。');
      }
      const out: Uint8Array = new Uint8Array(st.size);
      const chunkSize: number = Math.min(st.size, 1024 * 1024);
      const chunkBuf: ArrayBuffer = new ArrayBuffer(chunkSize);
      const chunkView: Uint8Array = new Uint8Array(chunkBuf);
      let totalRead: number = 0;
      while (totalRead < st.size) {
        const remain: number = st.size - totalRead;
        const n: number = fileIo.readSync(file.fd, chunkBuf, {
          offset: totalRead,
          length: Math.min(chunkSize, remain)
        });
        if (n <= 0) {
          break;
        }
        out.set(chunkView.subarray(0, n), totalRead);
        totalRead += n;
      }
      if (totalRead <= 0) {
        throw new Error(spec.label + '读取失败。');
      }
      const mime: string = guessMimeByName(name, spec.mime);
      const timeoutMs: number = spec.kind === 'video' ? 90000 : 45000;
      await FeedbackClient.send(
        http.RequestMethod.POST,
        '/v1/tickets/' + encodeURIComponent(id) + '/files?kind=' + spec.kind,
        '',
        { 'content-type': mime, 'x-name': encodeURIComponent(name) },
        out.buffer.slice(0, totalRead),
        timeoutMs
      );
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file);
        } catch (_e) {
        }
      }
    }
  }

  static async uploadText(id: string, spec: FeedbackUploadSpec, content: string, name: string): Promise<void> {
    let data: Uint8Array = new Uint8Array(0);
    try {
      const enc: util.TextEncoder = new util.TextEncoder();
      const encoded: Uint8Array | undefined = enc.encodeInto(content);
      if (encoded !== undefined) {
        data = encoded;
      }
    } catch (_e) {
      throw new Error('日志编码失败');
    }
    if (data.byteLength <= 0) {
      return;
    }
    const buf: ArrayBuffer = data.buffer.slice(data.byteOffset, data.byteOffset + data.byteLength);
    await FeedbackClient.send(
      http.RequestMethod.POST,
      '/v1/tickets/' + encodeURIComponent(id) + '/files?kind=' + spec.kind,
      '',
      { 'content-type': spec.mime, 'x-name': encodeURIComponent(name) },
      buf
    );
  }
}
