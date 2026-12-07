import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';

function formatNvaErr(e: Object): string {
  if (e === null || e === undefined) {
    return 'unknown';
  }
  const be: BusinessError = e as BusinessError;
  const code: string = be.code !== undefined ? String(be.code) : '';
  const msg: string = be.message !== undefined ? String(be.message) : '';
  if (code !== '' || msg !== '') {
    return (code !== '' ? ('code=' + code + ' ') : '') + msg;
  }
  return String(e);
}

function isNvaOkResponse(resp: string): boolean {
  const trimmed: string = resp.trim();
  if (trimmed === '') {
    return false;
  }
  return /^(?:NVA|RTSP|HTTP)\/[\d.]+\s+200\b/i.test(trimmed) || trimmed.indexOf('"code":0') >= 0;
}

function isNvaErrorResponse(resp: string): boolean {
  return /^(?:NVA|RTSP|HTTP)\/[\d.]+\s+[45]\d\d\b/i.test(resp.trim());
}

export interface BiliNvaMediaPayload {
  aid: number;
  cid: number;
  bvid: string;
  title: string;
  epId: number;
  seasonId: number;
  qn: number;
  danmaku: boolean;
  startSec: number;
}

export interface BiliNvaResult {
  ok: boolean;
  message: string;
}

/**
 * B 站电视端「云视听小电视」（哔哩必连 / NVA/1.0 TCP 9958）协议客户端：
 * - 实现 NVA/1.0 SETUP /projection 握手与 JSON 控制帧推送（aid / cid / qn / 弹幕开关 / 进度同步）；
 * - 完整记录交互诊断日志；若 TV 端固件未开启哔哩必连或握手失败，由 CastManager 自动无感回退标准 DLNA + 局域网防 403 代理。
 */
export class BiliNvaCastClient {
  private tcp: socket.TCPSocket | null = null;
  private connected: boolean = false;
  private host: string = '';
  private port: number = 9958;
  private cseq: number = 1;
  private sessionId: string = '';

  isConnected(): boolean {
    return this.connected && this.tcp !== null;
  }

  private async connectAndExchange(
    host: string,
    port: number,
    payloadText: string,
    timeoutMs: number,
    onLog: (msg: string) => void
  ): Promise<string> {
    if (this.tcp === null || !this.connected || this.host !== host || this.port !== port) {
      await this.disconnect();
      const client: socket.TCPSocket = socket.constructTCPSocketInstance();
      await client.connect({
        address: { address: host, port: port, family: 1 },
        timeout: Math.min(1200, timeoutMs)
      });
      this.tcp = client;
      this.host = host;
      this.port = port;
      this.connected = true;
      onLog('NVA TCP 已连接: ' + host + ':' + port);
    }

    const sock: socket.TCPSocket = this.tcp;
    const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
    return await new Promise<string>((resolve) => {
      let done: boolean = false;
      let acc: string = '';
      const timer: number = setTimeout(() => {
        if (!done) {
          done = true;
          try {
            sock.off('message');
          } catch (_e) {
          }
          resolve(acc);
        }
      }, timeoutMs);

      sock.on('message', (info: socket.SocketMessageInfo) => {
        try {
          acc += dec.decodeToString(new Uint8Array(info.message));
        } catch (_de) {
        }
        if (!done && (acc.indexOf('\r\n\r\n') >= 0 || acc.indexOf('}') >= 0 || acc.length >= 64)) {
          done = true;
          clearTimeout(timer);
          try {
            sock.off('message');
          } catch (_e) {
          }
          resolve(acc);
        }
      });

      void sock.send({ data: payloadText }).catch((err: Object) => {
        onLog('NVA 发送失败: ' + formatNvaErr(err));
        if (!done) {
          done = true;
          clearTimeout(timer);
          try {
            sock.off('message');
          } catch (_e) {
          }
          resolve('');
        }
      });
    });
  }

  /** 向云视听小电视发起 NVA/1.0 哔哩必连会话握手并推送视频 */
  async playVideo(
    host: string,
    port: number,
    media: BiliNvaMediaPayload,
    onLog: (msg: string) => void
  ): Promise<BiliNvaResult> {
    if (host === '' || media.aid <= 0) {
      return { ok: false, message: '缺少目标电视 IP 或视频 aid' };
    }
    const effectivePort: number = port > 0 ? port : 9958;
    try {
      const setupReq: string =
        'SETUP /projection NVA/1.0\r\n' +
        'CSeq: ' + String(this.cseq++) + '\r\n' +
        'Client-Name: BalaBala\r\n' +
        'Content-Length: 0\r\n\r\n';
      onLog('NVA -> SETUP /projection (' + host + ':' + effectivePort + ')');
      const setupResp: string = await this.connectAndExchange(host, effectivePort, setupReq, 1500, onLog);
      onLog('NVA <- ' + (setupResp !== '' ? setupResp.substring(0, 140).replace(/\r\n/g, ' | ') : '<无应答>'));
      if (setupResp === '' || isNvaErrorResponse(setupResp)) {
        await this.disconnect();
        return { ok: false, message: setupResp === '' ? '电视端未响应 NVA 9958 端口' : '电视端不支持 NVA 握手（将自动回退 DLNA）' };
      }
      const sessMatch: RegExpExecArray | null = /Session:\s*([^\r\n]+)/i.exec(setupResp);
      this.sessionId = sessMatch !== null ? sessMatch[1].trim() : 'balabala_nva_1';

      const playBodyObj: Record<string, Object> = {};
      playBodyObj['action'] = 'Play';
      playBodyObj['aid'] = media.aid;
      playBodyObj['cid'] = media.cid;
      playBodyObj['bvid'] = media.bvid;
      playBodyObj['title'] = media.title;
      playBodyObj['qn'] = media.qn;
      playBodyObj['danmaku'] = media.danmaku ? 1 : 0;
      playBodyObj['playPos'] = Math.max(0, Math.floor(media.startSec * 1000));
      if (media.epId > 0) {
        playBodyObj['epId'] = media.epId;
      }
      if (media.seasonId > 0) {
        playBodyObj['seasonId'] = media.seasonId;
      }
      const jsonBody: string = JSON.stringify(playBodyObj);
      const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
      const bodyLen: number = enc.encodeInto(jsonBody).byteLength;

      const playReq: string =
        'POST /projection/play NVA/1.0\r\n' +
        'CSeq: ' + String(this.cseq++) + '\r\n' +
        'Session: ' + this.sessionId + '\r\n' +
        'Content-Type: application/json\r\n' +
        'Content-Length: ' + String(bodyLen) + '\r\n\r\n' +
        jsonBody;
      onLog('NVA -> POST /projection/play aid=' + media.aid + ' cid=' + media.cid);
      const playResp: string = await this.connectAndExchange(host, effectivePort, playReq, 2500, onLog);
      onLog('NVA <- ' + (playResp !== '' ? playResp.substring(0, 140).replace(/\r\n/g, ' | ') : '<无应答>'));
      if (isNvaOkResponse(playResp)) {
        return { ok: true, message: '已通过哔哩必连推送至云视听小电视' };
      }
      await this.disconnect();
      return { ok: false, message: '小电视协议未确认（将自动回退 DLNA）' };
    } catch (e) {
      onLog('NVA 握手异常: ' + formatNvaErr(e));
      await this.disconnect();
      return { ok: false, message: 'NVA 连接失败: ' + formatNvaErr(e) };
    }
  }

  async sendControl(action: string, extra?: Record<string, Object>, onLog?: (msg: string) => void): Promise<boolean> {
    if (!this.isConnected()) {
      return false;
    }
    const obj: Record<string, Object> = {};
    obj['action'] = action;
    if (extra !== undefined) {
      const ks: string[] = Object.keys(extra);
      for (let i = 0; i < ks.length; i++) {
        obj[ks[i]] = extra[ks[i]];
      }
    }
    const body: string = JSON.stringify(obj);
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const len: number = enc.encodeInto(body).byteLength;
    const req: string =
      'POST /projection/control NVA/1.0\r\n' +
      'CSeq: ' + String(this.cseq++) + '\r\n' +
      'Session: ' + this.sessionId + '\r\n' +
      'Content-Type: application/json\r\n' +
      'Content-Length: ' + String(len) + '\r\n\r\n' +
      body;
    const logger = (m: string): void => {
      if (onLog !== undefined) {
        onLog(m);
      }
    };
    const resp: string = await this.connectAndExchange(this.host, this.port, req, 2000, logger);
    logger('NVA control(' + action + ') <- ' + (resp !== '' ? resp.substring(0, 80).replace(/\r\n/g, ' | ') : '<空>'));
    return resp !== '';
  }

  async disconnect(): Promise<void> {
    this.connected = false;
    if (this.tcp !== null) {
      const s: socket.TCPSocket = this.tcp;
      this.tcp = null;
      try {
        s.off('message');
        await s.close();
      } catch (_e) {
      }
    }
  }
}
