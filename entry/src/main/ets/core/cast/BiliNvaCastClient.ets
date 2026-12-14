import { socket } from '@kit.NetworkKit';
import { BusinessError } from '@kit.BasicServicesKit';
import {
  BiliProjectionPayloadInput,
  buildNvaContentParams,
  buildNvaHandshakeRequest,
  buildNvaPlayUrlPayload,
  encodeNvaCommandFrame,
  encodeNvaReplyFrame,
  generateNvaClientUuid,
  generateNvaSessionId,
  normalizeNvaDeviceUuid,
  NVA_DEFAULT_PORT,
  NVA_LEGACY_PROJECTION_PATH,
  NVA_PROJECTION_PATH,
  NvaFrameStreamParser,
  NvaHandshakeParseResult,
  NvaParsedFrame,
  parseNirvanaPlayInfoContent,
  parseNvaHandshakeResponse
} from './BiliCastProtocol';

function formatNvaErr(e: Object): string {
  if (e === null || e === undefined) {
    return 'unknown';
  }
  const be: BusinessError = e as BusinessError;
  if (be.code !== undefined) {
    return 'code=' + String(be.code) + (be.message !== undefined ? (' ' + be.message) : '');
  }
  return String(e);
}

function uint8ToArrayBuffer(bytes: Uint8Array): ArrayBuffer {
  return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
}

function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => { resolve(); }, ms);
  });
}

function isNvaCommandRejected(params: Record<string, Object> | null): boolean {
  if (params === null) {
    return false;
  }
  if (params['success'] === false) {
    return true;
  }
  if (params['error'] !== undefined && params['error'] !== null && String(params['error']) !== '') {
    return true;
  }
  const codeVal: Object | undefined = params['code'];
  if (codeVal !== undefined && codeVal !== null && codeVal !== 0 && String(codeVal) !== '0') {
    return true;
  }
  return false;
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
  speed?: number;
}

export interface BiliNvaResult {
  ok: boolean;
  message: string;
}

export interface BiliNvaOneShotResult {
  ok: boolean;
  sentWrite: boolean;
  message: string;
}

export interface NvaPushEvent {
  kind: 'progress' | 'playState' | 'danmaku' | 'volume' | 'disconnected';
  positionSec?: number;
  durationSec?: number;
  playState?: number;
  danmakuOn?: boolean;
  volume?: number;
}

interface PendingReplyWaiter {
  resolve: (frame: NvaParsedFrame | null) => void;
  timer: number;
}

/**
 * B 站电视端「云视听小电视」（哔哩必连 / NVA/1.0 二进制 TCP 协议）客户端：
 * 1. 完整实现标准 NVA/1.0 SETUP /projection（及 /nva/projection）握手头（Session / NvaVersion: 1 / Keep-Alive / UUID / Host）；
 * 2. 握手后切换为二进制帧长连接（0xE0 指令 / 0xC0 回复 / 0xE4 心跳），自动解析电视上行 OnProgress / OnPlayState /
 *    OnDanmakuSwitch 并回传 0xC0 ACK；
 * 3. 支持两种运行模式：
 *    - 长连接播控模式（playVideo）：用于 Macast NVA / 手动 IP / 官方 SOAP 不可用时的 PlayUrl/Play + SwitchDanmaku + 实时遥控；
 *    - 短连接核对播控模式（sendOneShotControl）：用于云视听小电视 1.8.9/1.9.0+ 在 NirvanaControl SOAP 起播后的 Seek/Pause/Resume，
 *      先校验设备 UUID 与当前播放 cid，规避 1.8.9 AVTransport Seek 被静默忽略的问题，且发出写指令后绝不盲目重发。
 */
export class BiliNvaCastClient {
  private tcp: socket.TCPSocket | null = null;
  private connected: boolean = false;
  private handshakeDone: boolean = false;
  private host: string = '';
  private port: number = NVA_DEFAULT_PORT;
  private clientUuid: string = generateNvaClientUuid();
  private sessionId: string = '';
  private serverUuid: string = '';
  private counter: number = 0;
  private localVolume: number = 50;
  private parser: NvaFrameStreamParser = new NvaFrameStreamParser();
  private pendingReplies: Map<number, PendingReplyWaiter> = new Map<number, PendingReplyWaiter>();
  private eventCb: ((ev: NvaPushEvent) => void) | null = null;
  private logCb: ((msg: string) => void) | null = null;

  isConnected(): boolean {
    return this.connected && this.handshakeDone && this.tcp !== null;
  }

  setReportedVolume(vol: number): void {
    this.localVolume = Math.max(0, Math.min(100, Math.round(vol)));
  }

  private log(msg: string): void {
    if (this.logCb !== null) {
      this.logCb(msg);
    }
  }

  private nextCounter(): number {
    this.counter += 1;
    return this.counter;
  }

  private clearPendingReplies(): void {
    this.pendingReplies.forEach((w: PendingReplyWaiter) => {
      clearTimeout(w.timer);
      w.resolve(null);
    });
    this.pendingReplies.clear();
  }

  private handleIncomingFrames(bytes: Uint8Array): void {
    const frames: NvaParsedFrame[] = this.parser.push(bytes);
    for (let i = 0; i < frames.length; i++) {
      const f: NvaParsedFrame = frames[i];
      if (f.kind === 'ping') {
        continue;
      }
      if (f.kind === 'reply') {
        const waiter: PendingReplyWaiter | undefined = this.pendingReplies.get(f.counter);
        if (waiter !== undefined) {
          this.pendingReplies.delete(f.counter);
          clearTimeout(waiter.timer);
          waiter.resolve(f);
        }
        continue;
      }
      if (f.kind === 'command') {
        this.handleServerCommand(f);
      }
    }
  }

  private handleServerCommand(f: NvaParsedFrame): void {
    if (f.method === 'GetVolume') {
      const volObj: Record<string, Object> = {};
      volObj['volume'] = this.localVolume;
      void this.sendRawFrame(encodeNvaReplyFrame(f.counter, volObj));
      return;
    }
    // 电视上行指令均需立即回复 0xC0 空 ACK 保持长连接活跃
    void this.sendRawFrame(encodeNvaReplyFrame(f.counter, null));
    const p: Record<string, Object> | null = f.params;
    if (f.method === 'OnProgress' && p !== null) {
      const pos: number = Number(p['position'] ?? 0);
      const dur: number = Number(p['duration'] ?? 0);
      if (this.eventCb !== null) {
        this.eventCb({
          kind: 'progress',
          positionSec: Number.isFinite(pos) && pos >= 0 ? Math.floor(pos) : 0,
          durationSec: Number.isFinite(dur) && dur > 0 ? Math.floor(dur) : 0
        });
      }
    } else if (f.method === 'OnPlayState' && p !== null) {
      const st: number = Number(p['playState'] ?? 0);
      if (this.eventCb !== null && Number.isFinite(st)) {
        this.eventCb({ kind: 'playState', playState: Math.floor(st) });
      }
    } else if (f.method === 'OnDanmakuSwitch' && p !== null) {
      const rawOpen: Object | undefined = p['open'];
      if (rawOpen !== undefined && this.eventCb !== null) {
        const isOpen: boolean = rawOpen === true || String(rawOpen).toLowerCase() === 'true' || String(rawOpen) === '1';
        this.eventCb({ kind: 'danmaku', danmakuOn: isOpen });
      }
    } else if (f.method === 'SetVolume' && p !== null) {
      const v: number = Number(p['volume'] ?? -1);
      if (Number.isFinite(v) && v >= 0 && v <= 100) {
        this.localVolume = Math.round(v);
        if (this.eventCb !== null) {
          this.eventCb({ kind: 'volume', volume: this.localVolume });
        }
      }
    }
  }

  private async sendRawFrame(bytes: Uint8Array): Promise<boolean> {
    if (this.tcp === null || !this.connected) {
      return false;
    }
    try {
      await this.tcp.send({ data: uint8ToArrayBuffer(bytes) });
      return true;
    } catch (e) {
      this.log('NVA 帧发送失败: ' + formatNvaErr(e));
      return false;
    }
  }

  private async connectWithPath(
    host: string,
    port: number,
    path: string,
    timeoutMs: number,
    expectedReceiverUdn: string,
    onLog: (msg: string) => void
  ): Promise<boolean> {
    await this.disconnect();
    this.logCb = onLog;
    const sock: socket.TCPSocket = socket.constructTCPSocketInstance();
    const sessId: string = generateNvaSessionId();
    const reqText: string = buildNvaHandshakeRequest('SETUP', path, host, port, sessId, this.clientUuid);
    onLog('NVA -> SETUP ' + path + ' (' + host + ':' + String(port) + ')');

    try {
      await sock.connect({
        address: { address: host, port: port, family: 1 },
        timeout: Math.min(2000, timeoutMs)
      });
    } catch (ce) {
      onLog('NVA TCP 连接失败 (' + host + ':' + String(port) + '): ' + formatNvaErr(ce));
      try {
        await sock.close();
      } catch (_e) {
      }
      return false;
    }

    this.tcp = sock;
    this.host = host;
    this.port = port;
    this.sessionId = sessId;
    this.counter = 0;
    this.parser.reset();
    this.connected = true;
    this.handshakeDone = false;

    const handshakeOk: boolean = await new Promise<boolean>((resolve) => {
      let settled: boolean = false;
      let hsBuf: Uint8Array = new Uint8Array(0);
      const finish = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        clearTimeout(timer);
        resolve(ok);
      };
      const timer: number = setTimeout(() => {
        onLog('NVA 握手超时 (' + path + ')');
        finish(false);
      }, timeoutMs);

      sock.on('close', () => {
        if (!settled) {
          finish(false);
        } else if (this.tcp === sock) {
          this.connected = false;
          this.handshakeDone = false;
          this.clearPendingReplies();
          if (this.eventCb !== null) {
            this.eventCb({ kind: 'disconnected' });
          }
        }
      });

      sock.on('error', (err: BusinessError) => {
        onLog('NVA Socket 异常: ' + formatNvaErr(err));
        if (!settled) {
          finish(false);
        }
      });

      sock.on('message', (info: socket.SocketMessageInfo) => {
        const chunk: Uint8Array = new Uint8Array(info.message);
        if (this.handshakeDone) {
          this.handleIncomingFrames(chunk);
          return;
        }
        const merged: Uint8Array = new Uint8Array(hsBuf.length + chunk.length);
        merged.set(hsBuf, 0);
        merged.set(chunk, hsBuf.length);
        hsBuf = merged;
        if (hsBuf.length > 8192) {
          finish(false);
          return;
        }
        const parsed: NvaHandshakeParseResult = parseNvaHandshakeResponse(hsBuf);
        if (!parsed.complete) {
          return;
        }
        onLog('NVA <- ' + parsed.statusLine + (parsed.uuid !== '' ? (' uuid=' + parsed.uuid.substring(0, 12)) : ''));
        if (!parsed.ok) {
          finish(false);
          return;
        }
        if (parsed.session !== '' && parsed.session !== sessId) {
          onLog('NVA 握手 Session 不匹配');
          finish(false);
          return;
        }
        if (expectedReceiverUdn !== '' && parsed.uuid !== '') {
          const expNorm: string = normalizeNvaDeviceUuid(expectedReceiverUdn);
          const gotNorm: string = normalizeNvaDeviceUuid(parsed.uuid);
          if (expNorm !== '' && gotNorm !== '' && expNorm !== gotNorm) {
            onLog('NVA 设备 UUID 不一致，中止握手');
            finish(false);
            return;
          }
        }
        this.serverUuid = parsed.uuid;
        this.handshakeDone = true;
        finish(true);
        if (parsed.remaining.length > 0) {
          this.handleIncomingFrames(parsed.remaining);
        }
      });

      void sock.send({ data: reqText }).catch((se: Object) => {
        onLog('NVA 握手写入失败: ' + formatNvaErr(se));
        finish(false);
      });
    });

    if (!handshakeOk) {
      await this.disconnect();
      return false;
    }
    return true;
  }

  /** 发送二进制 0xE0 指令并等待对应 counter 的 0xC0 回复帧 */
  async sendCommand(
    method: string,
    params?: Record<string, Object> | null,
    onLog?: (msg: string) => void,
    timeoutMs: number = 2200
  ): Promise<NvaParsedFrame | null> {
    if (onLog !== undefined) {
      this.logCb = onLog;
    }
    if (!this.isConnected()) {
      return null;
    }
    const seq: number = this.nextCounter();
    const frame: Uint8Array = encodeNvaCommandFrame(seq, method, params ?? null);
    return await new Promise<NvaParsedFrame | null>((resolve) => {
      const timer: number = setTimeout(() => {
        if (this.pendingReplies.has(seq)) {
          this.pendingReplies.delete(seq);
          resolve(null);
        }
      }, timeoutMs);
      this.pendingReplies.set(seq, { resolve: resolve, timer: timer });
      void this.sendRawFrame(frame).then((sent: boolean) => {
        if (!sent && this.pendingReplies.has(seq)) {
          this.pendingReplies.delete(seq);
          clearTimeout(timer);
          resolve(null);
        }
      });
    });
  }

  /**
   * 通过 NVA/1.0 二进制协议起播视频（兼容云视听小电视与 Macast NVA）：
   * - 优先发送 PlayUrl（携带本地防 403 代理地址 + nva_ext 元数据），避免 TV 自取流报「错误码: null」；
   * - 若无可用代理流则尝试 Play（由接收端自行拉流），并立即同步 SwitchDanmaku 弹幕开关。
   */
  async playVideo(
    host: string,
    port: number,
    media: BiliNvaMediaPayload,
    mediaUrl: string,
    expectedReceiverUdn: string,
    onLog: (msg: string) => void,
    onEvent?: (ev: NvaPushEvent) => void
  ): Promise<BiliNvaResult> {
    if (host === '' || (media.aid <= 0 && media.epId <= 0) || media.cid <= 0) {
      return { ok: false, message: '缺少目标电视 IP 或视频身份参数' };
    }
    const effectivePort: number = port > 0 ? Math.floor(port) : NVA_DEFAULT_PORT;
    this.eventCb = onEvent ?? null;

    let okConnect: boolean = await this.connectWithPath(
      host,
      effectivePort,
      NVA_LEGACY_PROJECTION_PATH,
      2200,
      expectedReceiverUdn,
      onLog
    );
    if (!okConnect) {
      okConnect = await this.connectWithPath(
        host,
        effectivePort,
        NVA_PROJECTION_PATH,
        2200,
        expectedReceiverUdn,
        onLog
      );
    }
    if (!okConnect) {
      return { ok: false, message: '电视端未响应 NVA 哔哩必连握手（' + host + ':' + String(effectivePort) + '）' };
    }

    const projInput: BiliProjectionPayloadInput = {
      aid: media.aid,
      cid: media.cid,
      epId: media.epId,
      seasonId: media.seasonId,
      roomId: 0,
      isLive: false,
      startSec: media.startSec,
      qn: media.qn,
      danmaku: media.danmaku,
      speed: media.speed !== undefined && media.speed > 0 ? media.speed : 1.0
    };

    try {
      // 查询初始音量并先发 Stop 清理 TV 残留会话，防止卡在「缓冲中 0 网速」
      const volReply: NvaParsedFrame | null = await this.sendCommand('GetVolume', null, onLog, 1200);
      if (volReply !== null && volReply.params !== null && volReply.params['volume'] !== undefined) {
        const v: number = Number(volReply.params['volume']);
        if (Number.isFinite(v) && v >= 0 && v <= 100) {
          this.localVolume = Math.round(v);
        }
      }
      await this.sendCommand('Stop', null, onLog, 1000);
      await delayMs(260);

      let playReply: NvaParsedFrame | null = null;
      if (mediaUrl !== '') {
        const playUrlParams: Record<string, Object> = buildNvaPlayUrlPayload(mediaUrl, media.title, projInput);
        onLog('NVA -> PlayUrl aid=' + String(media.aid) + ' cid=' + String(media.cid));
        playReply = await this.sendCommand('PlayUrl', playUrlParams, onLog, 2800);
      } else {
        const playParams: Record<string, Object> = buildNvaContentParams(projInput);
        onLog('NVA -> Play aid=' + String(media.aid) + ' cid=' + String(media.cid));
        playReply = await this.sendCommand('Play', playParams, onLog, 2800);
      }
      if (playReply === null || isNvaCommandRejected(playReply.params)) {
        onLog('NVA 起播未获确认，断开会话');
        await this.disconnect();
        return { ok: false, message: '电视端未确认 NVA 播放指令' };
      }

      const dmParams: Record<string, Object> = {};
      dmParams['open'] = media.danmaku ? 'true' : 'false';
      await this.sendCommand('SwitchDanmaku', dmParams, onLog, 1200);
      onLog('NVA 起播与弹幕开关已确认 (danmaku=' + String(media.danmaku) + ')');
      return { ok: true, message: '已通过哔哩必连推送至云视听小电视' };
    } catch (e) {
      onLog('NVA 推流异常: ' + formatNvaErr(e));
      await this.disconnect();
      return { ok: false, message: 'NVA 推流失败: ' + formatNvaErr(e) };
    }
  }

  /**
   * 兼容老接口名，发送长连接控制指令（Seek / Pause / Resume / SetVolume / SwitchDanmaku / Stop）
   */
  async sendControl(action: string, extra?: Record<string, Object>, onLog?: (msg: string) => void): Promise<boolean> {
    if (!this.isConnected()) {
      return false;
    }
    const reply: NvaParsedFrame | null = await this.sendCommand(action, extra ?? null, onLog, 2000);
    if (onLog !== undefined) {
      onLog('NVA control(' + action + ') <- ' + (reply !== null ? (reply.rawJson !== '' ? reply.rawJson.substring(0, 80) : 'ACK') : '<超时>'));
    }
    return reply !== null && !isNvaCommandRejected(reply.params);
  }

  /**
   * 短连接 NVA/1.0 核对播控（供云视听小电视 1.8.9/1.9.0+ 在 NirvanaControl SOAP 起播后执行 Seek/Pause/Resume/SwitchDanmaku）：
   * - 连接 SETUP /nva/projection NVA/1.0（回退 /projection），核对 UUID 与 GetPlayInfo 当前 cid 一致后再写指令；
   * - 若在发出写指令前握手/核对失败则返回 sentWrite=false，允许上层安全回退标准 AVTransport；
   * - 一旦发出写指令后立即返回 sentWrite=true，禁止上层重复发送写命令。
   */
  static async sendOneShotControl(
    host: string,
    port: number,
    expectedReceiverUdn: string,
    expectedCid: number,
    command: string,
    params: Record<string, Object> | null,
    onLog: (msg: string) => void
  ): Promise<BiliNvaOneShotResult> {
    if (host === '' || expectedCid <= 0) {
      return { ok: false, sentWrite: false, message: '缺少 NVA 控制参数' };
    }
    const effectivePort: number = port > 0 ? Math.floor(port) : NVA_DEFAULT_PORT;
    const tempClient: BiliNvaCastClient = new BiliNvaCastClient();
    try {
      let connected: boolean = await tempClient.connectWithPath(
        host,
        effectivePort,
        NVA_PROJECTION_PATH,
        1800,
        expectedReceiverUdn,
        onLog
      );
      if (!connected) {
        connected = await tempClient.connectWithPath(
          host,
          effectivePort,
          NVA_LEGACY_PROJECTION_PATH,
          1800,
          expectedReceiverUdn,
          onLog
        );
      }
      if (!connected) {
        return { ok: false, sentWrite: false, message: 'NVA 短连接握手未接受' };
      }

      const infoReply: NvaParsedFrame | null = await tempClient.sendCommand('GetPlayInfo', null, onLog, 1800);
      if (infoReply === null || infoReply.rawJson === '') {
        return { ok: false, sentWrite: false, message: 'NVA GetPlayInfo 无响应' };
      }
      const parsedInfo = parseNirvanaPlayInfoContent(infoReply.rawJson);
      if (parsedInfo === null || parsedInfo.cid <= 0) {
        return { ok: false, sentWrite: false, message: 'NVA GetPlayInfo 缺少 cid' };
      }
      if (parsedInfo.cid !== expectedCid) {
        onLog('NVA 核对到电视正在播放其他内容 (cid=' + String(parsedInfo.cid) + ' != ' + String(expectedCid) + ')，放弃本次控制');
        return { ok: false, sentWrite: true, message: '电视正在播放其他内容，本次操作已取消' };
      }

      const cmdReply: NvaParsedFrame | null = await tempClient.sendCommand(command, params, onLog, 2200);
      if (cmdReply === null || isNvaCommandRejected(cmdReply.params)) {
        onLog('NVA 短连接指令 ' + command + ' 未获确认');
        return { ok: false, sentWrite: true, message: '电视未确认播放控制指令' };
      }
      onLog('NVA 短连接指令 ' + command + ' 已确认');
      return { ok: true, sentWrite: true, message: 'OK' };
    } finally {
      await tempClient.disconnect();
    }
  }

  async disconnect(): Promise<void> {
    this.connected = false;
    this.handshakeDone = false;
    this.clearPendingReplies();
    this.parser.reset();
    if (this.tcp !== null) {
      const s: socket.TCPSocket = this.tcp;
      this.tcp = null;
      try {
        s.off('message');
      } catch (_e1) {
      }
      try {
        s.off('close');
      } catch (_e2) {
      }
      try {
        s.off('error');
      } catch (_e3) {
      }
      try {
        await s.close();
      } catch (_e4) {
      }
    }
  }
}
