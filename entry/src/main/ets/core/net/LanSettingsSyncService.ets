import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { connection, socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { DiagLog } from '../../common/DiagLog';
import { LanStreamProxy } from '../cast/LanStreamProxy';
import { formatHttpCatchError } from './BiliHttp';
import {
  LAN_SYNC_DISCOVERY_PORT,
  LAN_SYNC_MAX_PAYLOAD_BYTES,
  LAN_SYNC_SESSION_TTL_MS,
  LanSyncHttpRequest,
  LanSyncPeer,
  LanSyncServerDecision,
  LanSyncSessionGuardState,
  LanSyncSessionMeta,
  LanSyncUdpParseResult,
  buildLanSyncUri,
  computeSubnetBroadcastIpv4,
  encodeLanAnnounceBeacon,
  encodeLanDiscoverProbe,
  evaluateLanSyncHttpRequest,
  extractErrorMessageFromJsonBody,
  generateSessionIdFromRandomBytes,
  generateSixDigitCodeFromRandomBytes,
  isValidLanSyncIpv4,
  isValidLanSyncPort,
  mergeDiscoveredLanPeers,
  normalizeLanSyncCode,
  parseLanSyncHttpHead,
  parseLanUdpMessage,
  sanitizeLanDeviceName
} from './LanSettingsSyncProtocol';

export interface LanSyncHostStartResult {
  ok: boolean;
  meta: LanSyncSessionMeta | null;
  syncUri: string;
  errorMsg: string;
}

export interface LanSyncHostCallbacks {
  onClientPulled?: (pullCount: number, remoteIp: string) => void;
  onLockedOut?: () => void;
  onExpired?: () => void;
}

export interface LanSyncPullResult {
  ok: boolean;
  statusCode: number;
  payloadJson: string;
  errorMsg: string;
}

const SEND_CHUNK_BYTES: number = 65536;
const CONN_IDLE_TIMEOUT_MS: number = 6000;
const BEACON_INTERVAL_MS: number = 2500;

function generateSecureRandomBytes(len: number): Uint8Array | null {
  try {
    const rand: cryptoFramework.Random = cryptoFramework.createRandom();
    const blob: cryptoFramework.DataBlob = rand.generateRandomSync(len);
    if (blob !== undefined && blob.data !== undefined && blob.data.length >= len) {
      return blob.data;
    }
  } catch (_e) {
  }
  return null;
}

function resolveCurrentDeviceName(): string {
  try {
    const mkt: string = typeof deviceInfo.marketName === 'string' ? deviceInfo.marketName.trim() : '';
    if (mkt !== '') {
      return sanitizeLanDeviceName(mkt);
    }
    const model: string = typeof deviceInfo.productModel === 'string' ? deviceInfo.productModel.trim() : '';
    if (model !== '') {
      return sanitizeLanDeviceName(model);
    }
  } catch (_e) {
  }
  return 'BalaBala 设备';
}

function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => { resolve(); }, ms);
  });
}

function formatSockErr(e: Object): string {
  const be: BusinessError = e as BusinessError;
  if (be !== null && be !== undefined) {
    const code: string = be.code !== undefined ? String(be.code) : '';
    const msg: string = typeof be.message === 'string' ? be.message.trim() : '';
    if (code !== '' || msg !== '') {
      return (code !== '' ? ('code=' + code + ' ') : '') + msg;
    }
  }
  return formatHttpCatchError(e);
}

/**
 * 鸿蒙原生局域网多设备设置同步服务：
 * - 发送端：按需启动临时本地 TCP HTTP 服务端（0.0.0.0:ephemeral）+ 可选 UDP 局域网发现应答器，
 *   持有活跃连接防 GC 提前回收，受 5 分钟自动过期与 5 次错码锁定保护，退出页面或停止分享立即释放全部端口与定时器；
 * - 接收端：支持同 Wi-Fi UDP 自动发现 + rcp（强制 no-proxy 绕过系统代理）直连拉取 balabala_backup_v1 JSON。
 */
export class LanSettingsSyncService {
  private static hostServer: socket.TCPSocketServer | null = null;
  private static hostUdp: socket.UDPSocket | null = null;
  private static hostActiveConns: Set<socket.TCPSocketConnection> = new Set<socket.TCPSocketConnection>();
  private static hostPayloadJson: string = '';
  private static hostMeta: LanSyncSessionMeta | null = null;
  private static hostState: LanSyncSessionGuardState | null = null;
  private static hostCallbacks: LanSyncHostCallbacks | null = null;
  private static hostBeaconTimer: number = -1;
  private static hostExpiryTimer: number = -1;
  private static hostGeneration: number = 0;

  private static pullSession: rcp.Session | null = null;

  private static getPullSession(): rcp.Session {
    if (LanSettingsSyncService.pullSession === null) {
      LanSettingsSyncService.pullSession = rcp.createSession({
        requestConfiguration: {
          proxy: 'no-proxy',
          transfer: {
            autoRedirect: false,
            timeout: {
              connectMs: 4000,
              transferMs: 8000,
              inactivityMs: 6000
            }
          }
        }
      });
    }
    return LanSettingsSyncService.pullSession;
  }

  static currentSessionMeta(): LanSyncSessionMeta | null {
    return LanSettingsSyncService.hostMeta;
  }

  static isHosting(): boolean {
    return LanSettingsSyncService.hostServer !== null && LanSettingsSyncService.hostMeta !== null;
  }

  private static async sendChunked(conn: socket.TCPSocketConnection, bytes: Uint8Array): Promise<void> {
    let off: number = 0;
    const total: number = bytes.byteLength;
    while (off < total) {
      const end: number = Math.min(off + SEND_CHUNK_BYTES, total);
      const slice: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset + off, bytes.byteOffset + end);
      await conn.send({ data: slice });
      off = end;
    }
  }

  private static async sendHttpDecision(conn: socket.TCPSocketConnection, decision: LanSyncServerDecision): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const bodyBytes: Uint8Array = decision.body !== '' ? enc.encodeInto(decision.body) : new Uint8Array(0);
    const hdr: string =
      'HTTP/1.1 ' + String(decision.statusCode) + ' ' + decision.statusText + '\r\n' +
      'Content-Type: ' + decision.contentType + '\r\n' +
      'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n' +
      'Cache-Control: no-store\r\n' +
      'Connection: close\r\n\r\n';
    await LanSettingsSyncService.sendChunked(conn, enc.encodeInto(hdr));
    if (bodyBytes.byteLength > 0) {
      await LanSettingsSyncService.sendChunked(conn, bodyBytes);
    }
  }

  private static sendBeaconBroadcastNow(): void {
    const udp: socket.UDPSocket | null = LanSettingsSyncService.hostUdp;
    const meta: LanSyncSessionMeta | null = LanSettingsSyncService.hostMeta;
    if (udp === null || meta === null) {
      return;
    }
    const payload: string = encodeLanAnnounceBeacon(meta);
    const targets: string[] = ['255.255.255.255'];
    const subBcast: string = computeSubnetBroadcastIpv4(meta.ip);
    if (subBcast !== '' && targets.indexOf(subBcast) < 0) {
      targets.push(subBcast);
    }
    for (let i = 0; i < targets.length; i++) {
      try {
        void udp.send({
          data: payload,
          address: { address: targets[i], port: LAN_SYNC_DISCOVERY_PORT, family: 1 }
        }).catch(() => {});
      } catch (_se) {
      }
    }
  }

  private static async startDiscoveryResponder(gen: number): Promise<void> {
    const udp: socket.UDPSocket = socket.constructUDPSocketInstance();
    try {
      await udp.bind({ address: '0.0.0.0', port: LAN_SYNC_DISCOVERY_PORT, family: 1 });
    } catch (_bindFixedErr) {
      // 端口已被占用或受系统限制时回退为临时端口（仍可主动广播 announce，不影响 TCP 与扫码）
      try {
        await udp.bind({ address: '0.0.0.0', port: 0, family: 1 });
      } catch (_bindAnyErr) {
        try {
          await udp.close();
        } catch (_ce) {
        }
        return;
      }
    }
    if (gen !== LanSettingsSyncService.hostGeneration) {
      try {
        await udp.close();
      } catch (_ce2) {
      }
      return;
    }
    const lanNet: connection.NetHandle | null = LanStreamProxy.resolveLanNetHandle();
    if (lanNet !== null) {
      try {
        await lanNet.bindSocket(udp);
      } catch (_ne) {
      }
    }
    try {
      await udp.setExtraOptions({ broadcast: true, reuseAddress: true });
    } catch (_oe) {
    }
    const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
    udp.on('error', () => {});
    udp.on('message', (info: socket.SocketMessageInfo) => {
      if (gen !== LanSettingsSyncService.hostGeneration) {
        return;
      }
      const meta: LanSyncSessionMeta | null = LanSettingsSyncService.hostMeta;
      if (meta === null) {
        return;
      }
      let text: string = '';
      try {
        text = dec.decodeToString(new Uint8Array(info.message));
      } catch (_de) {
        return;
      }
      const senderIp: string = info.remoteInfo !== undefined ? info.remoteInfo.address : '';
      const senderPort: number = info.remoteInfo !== undefined ? info.remoteInfo.port : 0;
      const parsed: LanSyncUdpParseResult = parseLanUdpMessage(text, senderIp, Date.now());
      if (parsed.valid && parsed.type === 'discover' && senderIp !== '' && senderPort > 0) {
        const announce: string = encodeLanAnnounceBeacon(meta);
        try {
          void udp.send({
            data: announce,
            address: { address: senderIp, port: senderPort, family: 1 }
          }).catch(() => {});
        } catch (_re) {
        }
      }
    });

    LanSettingsSyncService.hostUdp = udp;
    LanSettingsSyncService.sendBeaconBroadcastNow();
    LanSettingsSyncService.hostBeaconTimer = setInterval(() => {
      if (gen !== LanSettingsSyncService.hostGeneration) {
        return;
      }
      LanSettingsSyncService.sendBeaconBroadcastNow();
    }, BEACON_INTERVAL_MS);
  }

  /** 启动本机局域网同步分享服务端（临时端口 + 6 位配对码 + 5 分钟有效期） */
  static async startHosting(
    payloadJson: string,
    hasEncryptedSecrets: boolean,
    settingCount: number,
    callbacks: LanSyncHostCallbacks = {}
  ): Promise<LanSyncHostStartResult> {
    await LanSettingsSyncService.stopHosting();
    const gen: number = ++LanSettingsSyncService.hostGeneration;

    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    if (!isValidLanSyncIpv4(lanIp)) {
      return {
        ok: false,
        meta: null,
        syncUri: '',
        errorMsg: '未检测到 Wi-Fi 或以太网局域网连接，请连接到同一局域网后重试'
      };
    }

    const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
    let listenPort: number = 0;
    try {
      await srv.listen({ address: '0.0.0.0', port: 0, family: 1 });
      const addr: socket.NetAddress = await srv.getLocalAddress();
      listenPort = addr.port !== undefined ? addr.port : 0;
    } catch (e) {
      try {
        await srv.close();
      } catch (_ce) {
      }
      const errMsg: string = '启动局域网分享服务失败：' + formatSockErr(e as Object);
      DiagLog.record('LANSYNC', errMsg);
      return { ok: false, meta: null, syncUri: '', errorMsg: errMsg };
    }

    if (gen !== LanSettingsSyncService.hostGeneration || !isValidLanSyncPort(listenPort)) {
      try {
        await srv.close();
      } catch (_ce2) {
      }
      return { ok: false, meta: null, syncUri: '', errorMsg: '获取本地监听端口失败，请重试' };
    }

    const codeRand: Uint8Array | null = generateSecureRandomBytes(4);
    const sidRand: Uint8Array | null = generateSecureRandomBytes(10);
    if (codeRand === null || sidRand === null) {
      try {
        await srv.close();
      } catch (_ceRand) {
      }
      return { ok: false, meta: null, syncUri: '', errorMsg: '系统安全随机源不可用，无法启动局域网同步' };
    }
    const nowMs: number = Date.now();
    const code: string = generateSixDigitCodeFromRandomBytes(codeRand);
    const sessionId: string = generateSessionIdFromRandomBytes(sidRand);
    const devName: string = resolveCurrentDeviceName();
    const meta: LanSyncSessionMeta = {
      sessionId: sessionId,
      deviceName: devName,
      ip: lanIp,
      port: listenPort,
      code: code,
      hasEncryptedSecrets: hasEncryptedSecrets,
      settingCount: settingCount,
      createdAt: nowMs,
      expiresAt: nowMs + LAN_SYNC_SESSION_TTL_MS
    };
    const state: LanSyncSessionGuardState = {
      code: code,
      expiresAt: meta.expiresAt,
      failedAttempts: 0,
      pullCount: 0,
      locked: false
    };

    LanSettingsSyncService.hostServer = srv;
    LanSettingsSyncService.hostPayloadJson = payloadJson;
    LanSettingsSyncService.hostMeta = meta;
    LanSettingsSyncService.hostState = state;
    LanSettingsSyncService.hostCallbacks = callbacks;

    srv.on('error', () => {
      if (gen === LanSettingsSyncService.hostGeneration) {
        void LanSettingsSyncService.stopHosting();
      }
    });

    srv.on('connect', (conn: socket.TCPSocketConnection) => {
      if (gen !== LanSettingsSyncService.hostGeneration) {
        try {
          void conn.close().catch(() => {});
        } catch (_ce) {
        }
        return;
      }
      // 强引用活跃连接防 ArkTS GC 误回收导致收不到 on('message')
      LanSettingsSyncService.hostActiveConns.add(conn);
      let dead: boolean = false;
      let handled: boolean = false;
      let reqBuf: string = '';
      const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
      let remoteIp: string = '';
      try {
        void conn.getRemoteAddress().then((ra: socket.NetAddress) => {
          if (ra !== undefined && typeof ra.address === 'string') {
            remoteIp = ra.address;
          }
        }).catch(() => {});
      } catch (_re) {
      }

      let idleTimer: number = setTimeout(() => {
        idleTimer = -1;
        if (!dead) {
          closeConn();
        }
      }, CONN_IDLE_TIMEOUT_MS);

      const closeConn = (): void => {
        if (dead) {
          return;
        }
        dead = true;
        if (idleTimer >= 0) {
          clearTimeout(idleTimer);
          idleTimer = -1;
        }
        LanSettingsSyncService.hostActiveConns.delete(conn);
        try {
          conn.off('message');
          conn.off('close');
          conn.off('error');
        } catch (_oe) {
        }
        try {
          void conn.close().catch(() => {});
        } catch (_ce) {
        }
      };

      conn.on('close', () => { closeConn(); });
      conn.on('error', () => { closeConn(); });
      conn.on('message', (info: socket.SocketMessageInfo) => {
        if (dead || handled) {
          return;
        }
        try {
          reqBuf += dec.decodeToString(new Uint8Array(info.message));
        } catch (_de) {
          return;
        }
        const sepCrlf: number = reqBuf.indexOf('\r\n\r\n');
        const sepLf: number = sepCrlf < 0 ? reqBuf.indexOf('\n\n') : -1;
        const sep: number = sepCrlf >= 0 ? sepCrlf : sepLf;
        if (sep >= 0) {
          handled = true;
          const head: string = reqBuf.substring(0, sep);
          reqBuf = '';
          const parsedReq: LanSyncHttpRequest = parseLanSyncHttpHead(head);
          const curState: LanSyncSessionGuardState | null = LanSettingsSyncService.hostState;
          const curMeta: LanSyncSessionMeta | null = LanSettingsSyncService.hostMeta;
          if (curState === null || curMeta === null || gen !== LanSettingsSyncService.hostGeneration) {
            closeConn();
            return;
          }
          const wasLocked: boolean = curState.locked;
          const decision: LanSyncServerDecision = evaluateLanSyncHttpRequest(
            parsedReq,
            curState,
            curMeta,
            LanSettingsSyncService.hostPayloadJson,
            Date.now()
          );
          void LanSettingsSyncService.sendHttpDecision(conn, decision).catch(() => {}).finally(() => {
            closeConn();
            if (gen !== LanSettingsSyncService.hostGeneration) {
              return;
            }
            const cbs: LanSyncHostCallbacks | null = LanSettingsSyncService.hostCallbacks;
            if (decision.accepted && cbs !== null && cbs.onClientPulled !== undefined) {
              cbs.onClientPulled(curState.pullCount, remoteIp);
            } else if (!wasLocked && decision.lockedOut && cbs !== null && cbs.onLockedOut !== undefined) {
              cbs.onLockedOut();
            } else if (decision.expired) {
              void LanSettingsSyncService.stopHosting();
              if (cbs !== null && cbs.onExpired !== undefined) {
                cbs.onExpired();
              }
            }
          });
        } else if (reqBuf.length > 16384) {
          handled = true;
          closeConn();
        }
      });
    });

    LanSettingsSyncService.hostExpiryTimer = setTimeout(() => {
      if (gen !== LanSettingsSyncService.hostGeneration) {
        return;
      }
      const cbs: LanSyncHostCallbacks | null = LanSettingsSyncService.hostCallbacks;
      void LanSettingsSyncService.stopHosting();
      if (cbs !== null && cbs.onExpired !== undefined) {
        cbs.onExpired();
      }
    }, LAN_SYNC_SESSION_TTL_MS + 300);

    // 异步开启 UDP 自动发现应答（失败不影响 TCP 分享与二维码）
    void LanSettingsSyncService.startDiscoveryResponder(gen);

    const syncUri: string = buildLanSyncUri(meta.ip, meta.port, meta.code, meta.deviceName, meta.hasEncryptedSecrets);
    DiagLog.record('LANSYNC', 'host started port=' + String(meta.port));
    return { ok: true, meta: meta, syncUri: syncUri, errorMsg: '' };
  }

  /** 刷新配对码与 5 分钟有效期（保持当前监听端口不变，同时解除错误锁定） */
  static refreshHostPairingCode(): LanSyncHostStartResult {
    const meta: LanSyncSessionMeta | null = LanSettingsSyncService.hostMeta;
    const state: LanSyncSessionGuardState | null = LanSettingsSyncService.hostState;
    if (meta === null || state === null || LanSettingsSyncService.hostServer === null) {
      return { ok: false, meta: null, syncUri: '', errorMsg: '当前未开启局域网分享' };
    }
    const codeRand: Uint8Array | null = generateSecureRandomBytes(4);
    if (codeRand === null) {
      return { ok: false, meta: null, syncUri: '', errorMsg: '系统安全随机源不可用，无法刷新配对码' };
    }
    const gen: number = LanSettingsSyncService.hostGeneration;
    const nowMs: number = Date.now();
    const newCode: string = generateSixDigitCodeFromRandomBytes(codeRand);
    meta.code = newCode;
    meta.expiresAt = nowMs + LAN_SYNC_SESSION_TTL_MS;
    state.code = newCode;
    state.expiresAt = meta.expiresAt;
    state.failedAttempts = 0;
    state.locked = false;

    if (LanSettingsSyncService.hostExpiryTimer >= 0) {
      clearTimeout(LanSettingsSyncService.hostExpiryTimer);
    }
    LanSettingsSyncService.hostExpiryTimer = setTimeout(() => {
      if (gen !== LanSettingsSyncService.hostGeneration) {
        return;
      }
      const cbs: LanSyncHostCallbacks | null = LanSettingsSyncService.hostCallbacks;
      void LanSettingsSyncService.stopHosting();
      if (cbs !== null && cbs.onExpired !== undefined) {
        cbs.onExpired();
      }
    }, LAN_SYNC_SESSION_TTL_MS + 300);

    LanSettingsSyncService.sendBeaconBroadcastNow();
    const syncUri: string = buildLanSyncUri(meta.ip, meta.port, meta.code, meta.deviceName, meta.hasEncryptedSecrets);
    return { ok: true, meta: meta, syncUri: syncUri, errorMsg: '' };
  }

  /** 立即关闭局域网分享服务端、UDP 信标与所有活跃连接，清空内存中的配置副本 */
  static async stopHosting(): Promise<void> {
    LanSettingsSyncService.hostGeneration += 1;
    if (LanSettingsSyncService.hostBeaconTimer >= 0) {
      clearInterval(LanSettingsSyncService.hostBeaconTimer);
      LanSettingsSyncService.hostBeaconTimer = -1;
    }
    if (LanSettingsSyncService.hostExpiryTimer >= 0) {
      clearTimeout(LanSettingsSyncService.hostExpiryTimer);
      LanSettingsSyncService.hostExpiryTimer = -1;
    }
    const udp: socket.UDPSocket | null = LanSettingsSyncService.hostUdp;
    LanSettingsSyncService.hostUdp = null;
    if (udp !== null) {
      try {
        udp.off('message');
        udp.off('error');
        await udp.close();
      } catch (_ue) {
      }
    }
    const conns: socket.TCPSocketConnection[] = Array.from(LanSettingsSyncService.hostActiveConns);
    LanSettingsSyncService.hostActiveConns.clear();
    for (let i = 0; i < conns.length; i++) {
      try {
        conns[i].off('message');
        conns[i].off('close');
        conns[i].off('error');
        void conns[i].close().catch(() => {});
      } catch (_ce) {
      }
    }
    const srv: socket.TCPSocketServer | null = LanSettingsSyncService.hostServer;
    LanSettingsSyncService.hostServer = null;
    LanSettingsSyncService.hostPayloadJson = '';
    LanSettingsSyncService.hostMeta = null;
    LanSettingsSyncService.hostState = null;
    LanSettingsSyncService.hostCallbacks = null;
    if (srv !== null) {
      try {
        srv.off('connect');
        srv.off('error');
        await srv.close();
      } catch (_se) {
      }
    }
  }

  /** 扫描同一 Wi-Fi 下正在分享设置的 BalaBala 设备（UDP 广播主动探测 + 被动监听） */
  static async discoverPeers(
    timeoutMs: number = 2400,
    onPeersUpdated?: (peers: LanSyncPeer[]) => void
  ): Promise<LanSyncPeer[]> {
    const localId: string = LanSettingsSyncService.hostMeta !== null ? LanSettingsSyncService.hostMeta.sessionId : '';
    let peers: LanSyncPeer[] = [];
    const probeUdp: socket.UDPSocket = socket.constructUDPSocketInstance();
    let listenUdp: socket.UDPSocket | null = null;
    const dec: util.TextDecoder = util.TextDecoder.create('utf-8');

    const handleMsg = (info: socket.SocketMessageInfo): void => {
      let text: string = '';
      try {
        text = dec.decodeToString(new Uint8Array(info.message));
      } catch (_de) {
        return;
      }
      const senderIp: string = info.remoteInfo !== undefined ? info.remoteInfo.address : '';
      const parsed: LanSyncUdpParseResult = parseLanUdpMessage(text, senderIp, Date.now());
      if (parsed.valid && parsed.type === 'announce' && parsed.peer !== null) {
        peers = mergeDiscoveredLanPeers(peers, parsed.peer, localId, Date.now());
        if (onPeersUpdated !== undefined) {
          onPeersUpdated(peers);
        }
      }
    };

    try {
      const lanIp: string = LanStreamProxy.resolveLanIpv4();
      const lanNet: connection.NetHandle | null = LanStreamProxy.resolveLanNetHandle();
      let boundProbe: boolean = false;
      if (isValidLanSyncIpv4(lanIp)) {
        try {
          await probeUdp.bind({ address: lanIp, port: 0, family: 1 });
          boundProbe = true;
        } catch (_be) {
        }
      }
      if (!boundProbe) {
        await probeUdp.bind({ address: '0.0.0.0', port: 0, family: 1 });
      }
      if (lanNet !== null) {
        try {
          await lanNet.bindSocket(probeUdp);
        } catch (_ne) {
        }
      }
      try {
        await probeUdp.setExtraOptions({ broadcast: true, reuseAddress: true });
      } catch (_oe) {
      }
      probeUdp.on('error', () => {});
      probeUdp.on('message', (info: socket.SocketMessageInfo) => { handleMsg(info); });

      // 同时尝试监听 45678 捕获发送端周期广播（端口被占用时静默跳过）
      try {
        const lu: socket.UDPSocket = socket.constructUDPSocketInstance();
        await lu.bind({ address: '0.0.0.0', port: LAN_SYNC_DISCOVERY_PORT, family: 1 });
        try {
          await lu.setExtraOptions({ broadcast: true, reuseAddress: true });
        } catch (_loe) {
        }
        lu.on('error', () => {});
        lu.on('message', (info: socket.SocketMessageInfo) => { handleMsg(info); });
        listenUdp = lu;
      } catch (_le) {
      }

      const probeText: string = encodeLanDiscoverProbe();
      const targets: string[] = ['255.255.255.255'];
      const subBcast: string = computeSubnetBroadcastIpv4(lanIp);
      if (subBcast !== '' && targets.indexOf(subBcast) < 0) {
        targets.push(subBcast);
      }

      const sendBurst = async (): Promise<void> => {
        for (let i = 0; i < targets.length; i++) {
          try {
            await probeUdp.send({
              data: probeText,
              address: { address: targets[i], port: LAN_SYNC_DISCOVERY_PORT, family: 1 }
            });
          } catch (_se) {
          }
        }
      };

      await sendBurst();
      await delayMs(650);
      await sendBurst();
      await delayMs(Math.max(800, timeoutMs - 650));
    } catch (_e) {
    } finally {
      try {
        probeUdp.off('message');
        probeUdp.off('error');
        await probeUdp.close();
      } catch (_ce) {
      }
      if (listenUdp !== null) {
        try {
          listenUdp.off('message');
          listenUdp.off('error');
          await listenUdp.close();
        } catch (_lce) {
        }
      }
    }

    return mergeDiscoveredLanPeers(peers, null, localId, Date.now());
  }

  /** 通过局域网 HTTP 直连（强制 no-proxy）向发送端拉取配置 JSON */
  static async pullConfigFromPeer(host: string, port: number, rawCode: string): Promise<LanSyncPullResult> {
    const cleanHost: string = host.trim();
    const cleanCode: string = normalizeLanSyncCode(rawCode);
    if (!isValidLanSyncIpv4(cleanHost)) {
      return { ok: false, statusCode: 0, payloadJson: '', errorMsg: '仅支持局域网 IPv4 地址' };
    }
    if (!isValidLanSyncPort(port)) {
      return { ok: false, statusCode: 0, payloadJson: '', errorMsg: '端口号无效' };
    }
    if (cleanCode === '') {
      return { ok: false, statusCode: 0, payloadJson: '', errorMsg: '请输入 6 位数字配对码' };
    }

    const url: string = 'http://' + cleanHost + ':' + String(port) + '/sync/pull';
    const headers: rcp.RequestHeaders = {
      'accept': 'application/json',
      'x-sync-code': cleanCode,
      'connection': 'close'
    };

    try {
      const req: rcp.Request = new rcp.Request(url, 'GET', headers);
      const resp: rcp.Response = await LanSettingsSyncService.getPullSession().fetch(req);
      const status: number = resp.statusCode;
      const body: string = resp.toString() ?? '';
      if (body.length > LAN_SYNC_MAX_PAYLOAD_BYTES) {
        return {
          ok: false,
          statusCode: status,
          payloadJson: '',
          errorMsg: '对端返回数据超过 5MB 安全限制，已拒绝接收'
        };
      }
      if (status === 200) {
        if (body.trim() === '') {
          return { ok: false, statusCode: status, payloadJson: '', errorMsg: '发送端返回的配置内容为空' };
        }
        return { ok: true, statusCode: 200, payloadJson: body, errorMsg: '' };
      }
      if (status === 403) {
        return {
          ok: false,
          statusCode: 403,
          payloadJson: '',
          errorMsg: extractErrorMessageFromJsonBody(body, '配对码错误，请核对发送端 6 位配对码')
        };
      }
      if (status === 410) {
        return {
          ok: false,
          statusCode: 410,
          payloadJson: '',
          errorMsg: extractErrorMessageFromJsonBody(body, '发送端分享已过期，请在发送端重新开启')
        };
      }
      if (status === 429) {
        return {
          ok: false,
          statusCode: 429,
          payloadJson: '',
          errorMsg: extractErrorMessageFromJsonBody(body, '错误次数过多已被锁定，请在发送端刷新配对码')
        };
      }
      return {
        ok: false,
        statusCode: status,
        payloadJson: '',
        errorMsg: extractErrorMessageFromJsonBody(body, '拉取失败（HTTP ' + String(status) + '）')
      };
    } catch (e) {
      const detail: string = formatHttpCatchError(e as Object);
      DiagLog.record('LANSYNC', 'pull fail: ' + detail);
      return {
        ok: false,
        statusCode: 0,
        payloadJson: '',
        errorMsg: '无法连接到发送端，请确认两台设备在同一 Wi-Fi 下且发送端停留在同步页面（' + detail + '）'
      };
    }
  }
}
