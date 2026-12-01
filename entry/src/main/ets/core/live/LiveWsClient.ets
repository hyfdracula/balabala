import { util } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import { Format } from '../../common/Format';
import { LiveDanmakuMsg, LiveSuperChatMsg } from '../../common/Types';
import { BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

export interface LiveWsCallbacks {
  onDanmaku: (msg: LiveDanmakuMsg) => void;
  onSuperChat: (sc: LiveSuperChatMsg) => void;
  onPopularity: (pop: number) => void;
  onStatus?: (connected: boolean, info: string) => void;
}

interface LiveAuthBody {
  uid: number;
  roomid: number;
  protover: number;
  buvid: string;
  platform: string;
  type: number;
  key: string;
}

/**
 * 哔哩哔哩直播间实时 WebSocket 客户端（对齐 PiliNara 直播协议栈）：
 * - 拉取 `/xlive/web-room/v1/index/getDanmuInfo` 获取弹幕服务器 host_list 与鉴权 token；
 * - 标准 16 字节大端头封包（op=7 进房鉴权、op=2 30秒心跳、op=3 人气值、op=5 业务消息）；
 * - 使用鸿蒙原生 `@kit.BasicServicesKit` `zlib.createZipSync().uncompress()` 解压 proto=2 压缩包体；
 * - 实时解析 `DANMU_MSG`（含粉丝牌与颜色）、`SUPER_CHAT_MESSAGE`（醒目留言 SC）与在线人气。
 */
export class LiveWsClient {
  private ws: webSocket.WebSocket | null = null;
  private hbTimer: number = -1;
  private closed: boolean = false;
  private cb: LiveWsCallbacks;
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private encoder: util.TextEncoder = new util.TextEncoder();
  private seqCounter: number = 0;

  constructor(cb: LiveWsCallbacks) {
    this.cb = cb;
  }

  async connect(roomId: number): Promise<void> {
    this.disconnect();
    this.closed = false;
    if (roomId <= 0) {
      return;
    }
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/index/getDanmuInfo',
      { 'id': String(roomId), 'type': '0' }
    );
    let token: string = '';
    let wssUrl: string = 'wss://broadcastlv.chat.bilibili.com:443/sub';
    if (res.ok && res.raw !== null) {
      const d: Record<string, Object> | null = asObj(res.raw['data']);
      if (d !== null) {
        token = asStr(d['token']);
        const hosts = d['host_list'];
        if (Array.isArray(hosts) && hosts.length > 0) {
          const first: Record<string, Object> | null = asObj(hosts[0] as Object);
          if (first !== null) {
            const h: string = asStr(first['host']);
            const port: number = asNum(first['wss_port'], 443);
            if (h !== '') {
              wssUrl = 'wss://' + h + ':' + String(port) + '/sub';
            }
          }
        }
      }
    }
    if (this.closed) {
      return;
    }

    try {
      const sock: webSocket.WebSocket = webSocket.createWebSocket();
      this.ws = sock;

      sock.on('open', () => {
        if (this.closed) {
          return;
        }
        const authBody: LiveAuthBody = {
          uid: BiliHttp.cookieMid(),
          roomid: roomId,
          protover: 2,
          buvid: BiliHttp.buvid3(),
          platform: 'web',
          type: 2,
          key: token
        };
        const authBuf: ArrayBuffer = this.encodePacket(7, JSON.stringify(authBody));
        void sock.send(authBuf);
        this.startHeartbeat();
        if (this.cb.onStatus !== undefined) {
          this.cb.onStatus(true, '直播弹幕已连接');
        }
      });

      sock.on('message', (_err: Object, val: string | ArrayBuffer) => {
        if (this.closed) {
          return;
        }
        if (val instanceof ArrayBuffer) {
          void this.handleBinaryBuffer(val);
        }
      });

      sock.on('close', () => {
        this.stopHeartbeat();
        if (!this.closed && this.cb.onStatus !== undefined) {
          this.cb.onStatus(false, '弹幕连接已断开');
        }
      });

      sock.on('error', () => {
        this.stopHeartbeat();
        if (!this.closed && this.cb.onStatus !== undefined) {
          this.cb.onStatus(false, '弹幕连接异常');
        }
      });

      await sock.connect(wssUrl, {
        header: {
          'Origin': 'https://live.bilibili.com',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
        }
      });
    } catch (_e) {
      if (this.cb.onStatus !== undefined) {
        this.cb.onStatus(false, '弹幕连接失败');
      }
    }
  }

  disconnect(): void {
    this.closed = true;
    this.stopHeartbeat();
    if (this.ws !== null) {
      const cur: webSocket.WebSocket = this.ws;
      this.ws = null;
      try {
        void cur.close();
      } catch (_e) {
      }
    }
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.hbTimer = setInterval(() => {
      if (this.closed || this.ws === null) {
        this.stopHeartbeat();
        return;
      }
      try {
        const hb: ArrayBuffer = this.encodePacket(2, '[object Object]');
        void this.ws.send(hb);
      } catch (_e) {
      }
    }, 30000);
  }

  private stopHeartbeat(): void {
    if (this.hbTimer >= 0) {
      clearInterval(this.hbTimer);
      this.hbTimer = -1;
    }
  }

  private encodePacket(op: number, bodyText: string): ArrayBuffer {
    const bodyBytes: Uint8Array = this.encoder.encodeInto(bodyText);
    const totalLen: number = 16 + bodyBytes.byteLength;
    const buf: ArrayBuffer = new ArrayBuffer(totalLen);
    const view: DataView = new DataView(buf);
    view.setUint32(0, totalLen, false);
    view.setUint16(4, 16, false);
    view.setUint16(6, 1, false);
    view.setUint32(8, op, false);
    view.setUint32(12, 1, false);
    const outBytes: Uint8Array = new Uint8Array(buf);
    outBytes.set(bodyBytes, 16);
    return buf;
  }

  private async handleBinaryBuffer(buf: ArrayBuffer): Promise<void> {
    const bytes: Uint8Array = new Uint8Array(buf);
    const view: DataView = new DataView(buf);
    let offset: number = 0;
    while (offset + 16 <= bytes.byteLength) {
      const packetLen: number = view.getUint32(offset, false);
      const headerLen: number = view.getUint16(offset + 4, false);
      const protoVer: number = view.getUint16(offset + 6, false);
      const op: number = view.getUint32(offset + 8, false);
      if (packetLen < 16 || offset + packetLen > bytes.byteLength) {
        break;
      }
      const bodyStart: number = offset + headerLen;
      const bodyEnd: number = offset + packetLen;
      if (op === 3 && bodyEnd - bodyStart >= 4) {
        const pop: number = view.getUint32(bodyStart, false);
        this.cb.onPopularity(pop);
      } else if (op === 5 && bodyEnd > bodyStart) {
        if (protoVer === 0) {
          const slice: Uint8Array = bytes.slice(bodyStart, bodyEnd);
          this.parseCommandJson(this.decoder.decodeToString(slice));
        } else if (protoVer === 2) {
          const compressed: ArrayBuffer = buf.slice(bodyStart, bodyEnd);
          const inflated: ArrayBuffer | null = await this.zlibInflate(compressed);
          if (inflated !== null) {
            await this.handleBinaryBuffer(inflated);
          }
        }
      }
      offset += packetLen;
    }
  }

  private async zlibInflate(src: ArrayBuffer): Promise<ArrayBuffer | null> {
    const zipInst: zlib.Zip = zlib.createZipSync();
    const capacities: number[] = [Math.max(32768, src.byteLength * 10), 262144, 1048576];
    for (let i = 0; i < capacities.length; i++) {
      try {
        const dest: ArrayBuffer = new ArrayBuffer(capacities[i]);
        const info: zlib.ZipOutputInfo = await zipInst.uncompress(dest, src, src.byteLength);
        if (info.destLen > 0) {
          return dest.slice(0, info.destLen);
        }
      } catch (_e) {
      }
    }
    return null;
  }

  private parseCommandJson(rawText: string): void {
    if (rawText === '') {
      return;
    }
    try {
      const obj: Record<string, Object> = JSON.parse(rawText) as Record<string, Object>;
      const cmd: string = asStr(obj['cmd']);
      if (cmd.startsWith('DANMU_MSG')) {
        const infoRaw: Object | undefined = obj['info'];
        if (!Array.isArray(infoRaw) || (infoRaw as Object[]).length < 4) {
          return;
        }
        const info: Object[] = infoRaw as Object[];
        const content: string = asStr(info[1]);
        if (content === '') {
          return;
        }
        let colorHex: string = '#FFFFFF';
        const metaRaw: Object = info[0];
        if (Array.isArray(metaRaw) && (metaRaw as Object[]).length >= 4) {
          const metaArr: Object[] = metaRaw as Object[];
          const decColor: number = asNum(metaArr[3], 16777215);
          if (decColor > 0) {
            const hex: string = decColor.toString(16);
            colorHex = '#' + ('000000' + hex).slice(-6).toUpperCase();
          }
        }
        let uid: number = 0;
        let uname: string = '观众';
        const userRaw: Object = info[2];
        if (Array.isArray(userRaw) && (userRaw as Object[]).length >= 2) {
          const userArr: Object[] = userRaw as Object[];
          uid = asNum(userArr[0]);
          uname = asStr(userArr[1]);
        }
        let medalLevel: number = 0;
        let medalName: string = '';
        const medalRaw: Object = info[3];
        if (Array.isArray(medalRaw) && (medalRaw as Object[]).length >= 2) {
          const medalArr: Object[] = medalRaw as Object[];
          medalLevel = asNum(medalArr[0]);
          medalName = asStr(medalArr[1]);
        }
        this.seqCounter += 1;
        this.cb.onDanmaku({
          id: 'ldm_' + Date.now() + '_' + this.seqCounter,
          uname: uname,
          uid: uid,
          content: content,
          colorHex: colorHex,
          medalName: medalName,
          medalLevel: medalLevel,
          timeSec: Math.floor(Date.now() / 1000)
        });
      } else if (cmd === 'SUPER_CHAT_MESSAGE' || cmd === 'SUPER_CHAT_MESSAGE_JPN') {
        const d: Record<string, Object> | null = asObj(obj['data']);
        if (d === null) {
          return;
        }
        const userInfo: Record<string, Object> | null = asObj(d['user_info']);
        const msg: string = asStr(d['message']);
        if (msg === '') {
          return;
        }
        this.seqCounter += 1;
        this.cb.onSuperChat({
          id: 'sc_' + asStr(d['id'] ?? this.seqCounter),
          uname: userInfo !== null ? asStr(userInfo['uname']) : '老板',
          uid: asNum(d['uid']),
          face: userInfo !== null ? Format.imgUrl(asStr(userInfo['face']), 100) : '',
          price: asNum(d['price'], 30),
          message: msg,
          bgColor: asStr(d['background_price_color'] ?? d['background_bottom_color'] ?? '#2A60B2'),
          timeSec: asNum(d['start_time'], Math.floor(Date.now() / 1000))
        });
      }
    } catch (_e) {
    }
  }
}
