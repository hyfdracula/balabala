import { connection, socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import {
  appendNirvanaUriMarker,
  BILI_NIRVANA_LEGACY_URN_V3,
  BILI_NIRVANA_URN_V3,
  NirvanaPlayInfo,
  ParsedUpnpDevice,
  parseNirvanaPlayInfoContent,
  parseUpnpDeviceDescriptionXml,
  stripNirvanaUriMarker
} from './BiliCastProtocol';
import { LanStreamProxy } from './LanStreamProxy';

export interface CastDevice {
  id: string;
  udn?: string;
  name: string;
  host: string;
  location: string;
  modelName: string;
  avTransportUrl: string;
  renderingControlUrl: string;
  avTransportServiceType?: string;
  renderingControlServiceType?: string;
  nirvanaControlUrl?: string;
  nirvanaServiceType?: string;
  ottVersion?: number;
  hasNirvanaService?: boolean;
  isMacastNva?: boolean;
  supportsNvaTcp?: boolean;
  isBiliTv: boolean;
  nvaPort: number;
  serverHeader: string;
}

export interface DlnaSetMediaResult {
  ok: boolean;
  usedNirvana: boolean;
}

export interface DlnaPositionInfo {
  trackDurationSec: number;
  relTimeSec: number;
}

const DEFAULT_AVT_URN: string = 'urn:schemas-upnp-org:service:AVTransport:1';
const DEFAULT_RC_URN: string = 'urn:schemas-upnp-org:service:RenderingControl:1';

function formatBizErr(e: Object): string {
  if (e === null || e === undefined) {
    return 'unknown';
  }
  const be: BusinessError = e as BusinessError;
  const code: string = be.code !== undefined ? String(be.code) : '';
  const msg: string = be.message !== undefined ? String(be.message) : '';
  if (code !== '' || msg !== '') {
    return (code !== '' ? ('code=' + code + ' ') : '') + msg;
  }
  try {
    const js: string = JSON.stringify(e);
    if (js !== undefined && js !== '{}' && js !== '') {
      return js;
    }
  } catch (_je) {
  }
  return String(e);
}

function xmlEscape(s: string): string {
  return s.replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function xmlUnescape(s: string): string {
  return s.replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'");
}

/** 清理控制字符与非 BMP 表情符号，避免老旧电视 DLNA XML 解析器报 500/402 */
function sanitizeDlnaTitle(raw: string): string {
  let out: string = '';
  for (let i = 0; i < raw.length; i++) {
    const code: number = raw.charCodeAt(i);
    if (code < 0x20 || (code >= 0xD800 && code <= 0xDFFF)) {
      continue;
    }
    out += raw.charAt(i);
    if (out.length >= 64) {
      break;
    }
  }
  const clean: string = out.trim();
  return clean !== '' ? clean : 'BalaBala 视频';
}

function extractXmlTag(xml: string, tag: string): string {
  const re: RegExp = new RegExp('<(?:[\\w-]+:)?' + tag + '(?:\\s[^>]*)?>([\\s\\S]*?)<\\/(?:[\\w-]+:)?' + tag + '>', 'i');
  const m: RegExpExecArray | null = re.exec(xml);
  return m !== null && m.length > 1 ? xmlUnescape(m[1].trim()) : '';
}

function formatHms(totalSec: number): string {
  const safe: number = Math.max(0, Math.floor(totalSec));
  const h: number = Math.floor(safe / 3600);
  const m: number = Math.floor((safe % 3600) / 60);
  const s: number = safe % 60;
  const p2 = (n: number): string => n < 10 ? ('0' + n) : String(n);
  return p2(h) + ':' + p2(m) + ':' + p2(s);
}

function parseHms(raw: string): number {
  const clean: string = raw.trim();
  const parts: string[] = clean.split(':');
  if (parts.length !== 3) {
    return 0;
  }
  const h: number = Number(parts[0]);
  const m: number = Number(parts[1]);
  const s: number = Number(parts[2]);
  if (!Number.isFinite(h) || !Number.isFinite(m) || !Number.isFinite(s)) {
    return 0;
  }
  return Math.max(0, Math.floor(h * 3600 + m * 60 + s));
}

function delayMs(ms: number): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => { resolve(); }, ms);
  });
}

/**
 * 纯 ArkTS UPnP / DLNA 设备发现（SSDP M-SEARCH）与 AVTransport SOAP 遥控客户端：
 * - 显式绑定 Wi-Fi 局域网接口发送多轮 SSDP 探测，规避双网/VPN 组播发偏，且 LAN HTTP 直连强制 no-proxy；
 * - 完整遵循 UPnP URLBase 与相对路径解析、动态匹配 AVTransport/RenderingControl 服务版本；
 * - SOAP 请求使用标准大小写头与空 Expect 防 417，支持 DIDL-Lite 降级重试与自动启播状态识别。
 */
export class DlnaCastClient {
  private static httpSess: rcp.Session | null = null;
  private static probeSess: rcp.Session | null = null;

  private static getHttp(): rcp.Session {
    if (DlnaCastClient.httpSess === null) {
      DlnaCastClient.httpSess = rcp.createSession({
        requestConfiguration: {
          proxy: 'no-proxy',
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 3500, transferMs: 6000 }
          }
        }
      });
    }
    return DlnaCastClient.httpSess;
  }

  private static getProbeHttp(): rcp.Session {
    if (DlnaCastClient.probeSess === null) {
      DlnaCastClient.probeSess = rcp.createSession({
        requestConfiguration: {
          proxy: 'no-proxy',
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 1200, transferMs: 2200 }
          }
        }
      });
    }
    return DlnaCastClient.probeSess;
  }

  private static avtUrn(dev: CastDevice): string {
    return dev.avTransportServiceType !== undefined && dev.avTransportServiceType !== ''
      ? dev.avTransportServiceType
      : DEFAULT_AVT_URN;
  }

  private static rcUrn(dev: CastDevice): string {
    return dev.renderingControlServiceType !== undefined && dev.renderingControlServiceType !== ''
      ? dev.renderingControlServiceType
      : DEFAULT_RC_URN;
  }

  private static nirvanaUrn(dev: CastDevice): string {
    return dev.nirvanaServiceType !== undefined && dev.nirvanaServiceType !== ''
      ? dev.nirvanaServiceType
      : BILI_NIRVANA_URN_V3;
  }

  /** 发送 SSDP M-SEARCH 扫描局域网全部 DLNA 与云视听小电视设备 */
  static async discoverDevices(
    timeoutMs: number,
    onFound: (dev: CastDevice) => void,
    onLog: (msg: string) => void
  ): Promise<CastDevice[]> {
    const foundByLoc: Map<string, CastDevice> = new Map<string, CastDevice>();
    const pendingLocs: Set<string> = new Set<string>();
    const pendingTasks: Promise<void>[] = [];
    const results: CastDevice[] = [];
    const udp: socket.UDPSocket = socket.constructUDPSocketInstance();
    let fallbackUdp: socket.UDPSocket | null = null;
    let mcast: socket.MulticastSocket | null = null;
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

    const handlePacket = (buf: ArrayBuffer): void => {
      let text: string = '';
      try {
        text = decoder.decodeToString(new Uint8Array(buf));
      } catch (_e) {
        return;
      }
      const lines: string[] = text.split(/\r?\n/);
      let loc: string = '';
      let srv: string = '';
      let st: string = '';
      for (let i = 0; i < lines.length; i++) {
        const ln: string = lines[i];
        const col: number = ln.indexOf(':');
        if (col <= 0) {
          continue;
        }
        const k: string = ln.substring(0, col).trim().toLowerCase();
        const v: string = ln.substring(col + 1).trim();
        if (k === 'location') {
          loc = v;
        } else if (k === 'server') {
          srv = v;
        } else if (k === 'st' || k === 'nt') {
          st = v;
        }
      }
      if (loc === '' || pendingLocs.has(loc) || foundByLoc.has(loc)) {
        return;
      }
      pendingLocs.add(loc);
      onLog('SSDP 发现响应: ' + loc + (st !== '' ? (' [' + st + ']') : ''));
      const task: Promise<void> = DlnaCastClient.fetchDeviceDescription(loc, srv, onLog, false)
        .then((dev: CastDevice | null) => {
          if (dev !== null && !foundByLoc.has(loc)) {
            foundByLoc.set(loc, dev);
            results.push(dev);
            onFound(dev);
          }
        })
        .catch(() => {});
      pendingTasks.push(task);
    };

    try {
      const lanIp: string = LanStreamProxy.resolveLanIpv4();
      const lanNet: connection.NetHandle | null = LanStreamProxy.resolveLanNetHandle();
      let bound: boolean = false;
      if (lanIp !== '') {
        try {
          await udp.bind({ address: lanIp, port: 0, family: 1 });
          bound = true;
          onLog('SSDP UDP 已绑定局域网网卡: ' + lanIp);
        } catch (be) {
          onLog('SSDP 绑定局域网 IP 回退 0.0.0.0: ' + formatBizErr(be));
        }
      }
      if (!bound) {
        await udp.bind({ address: '0.0.0.0', port: 0, family: 1 });
      }
      if (lanNet !== null) {
        try {
          await lanNet.bindSocket(udp);
        } catch (ne) {
          onLog('SSDP bindSocket 跳过: ' + formatBizErr(ne));
        }
      }
      try {
        await udp.setExtraOptions({ broadcast: true, reuseAddress: true });
      } catch (_oe) {
      }
      udp.on('error', (err: BusinessError) => {
        onLog('SSDP UDP 错误: ' + formatBizErr(err));
      });
      udp.on('message', (info: socket.SocketMessageInfo) => {
        handlePacket(info.message);
      });

      const targets: string[] = [
        BILI_NIRVANA_URN_V3,
        BILI_NIRVANA_LEGACY_URN_V3,
        'urn:schemas-upnp-org:service:AVTransport:1',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'urn:schemas-upnp-org:device:MediaRenderer:2',
        'upnp:rootdevice',
        'ssdp:all'
      ];
      const buildMSearch = (st: string): string =>
        'M-SEARCH * HTTP/1.1\r\n' +
        'HOST: 239.255.255.250:1900\r\n' +
        'MAN: "ssdp:discover"\r\n' +
        'MX: 2\r\n' +
        'ST: ' + st + '\r\n' +
        'USER-AGENT: HarmonyOS/5.0 UPnP/1.1 BalaBala/1.0\r\n\r\n';

      const sendBurstOn = async (sock: socket.UDPSocket, tag: string): Promise<number> => {
        let sentCount: number = 0;
        for (let t = 0; t < targets.length; t++) {
          try {
            await sock.send({
              data: buildMSearch(targets[t]),
              address: { address: '239.255.255.250', port: 1900, family: 1 }
            });
            sentCount++;
          } catch (se) {
            onLog('SSDP 发送异常 (' + tag + ' ' + targets[t] + '): ' + formatBizErr(se));
          }
        }
        return sentCount;
      };

      // 并行开启多播套接字监听 239.255.255.250:1900（捕获设备主动广播的 SSDP NOTIFY，并设 TTL=4 穿透多跳 Mesh 路由）
      try {
        const ms: socket.MulticastSocket = socket.constructMulticastSocketInstance();
        mcast = ms;
        await ms.addMembership({ address: '239.255.255.250', port: 1900, family: 1 });
        try {
          await ms.setMulticastTTL(4);
          await ms.setLoopbackMode(false);
        } catch (_ttlErr) {
        }
        ms.on('message', (info: socket.SocketMessageInfo) => {
          handlePacket(info.message);
        });
      } catch (_mErr) {
        if (mcast !== null) {
          try {
            await mcast.close();
          } catch (_mce) {
          }
          mcast = null;
        }
      }

      const totalWait: number = Math.max(1800, timeoutMs);
      let firstSent: number = await sendBurstOn(udp, 'primary');
      // 若绑定特定局域网 IP 后发送组播受系统路由策略拦截，立即回退 0.0.0.0 套接字补发
      if (firstSent === 0 && bound) {
        try {
          const fb: socket.UDPSocket = socket.constructUDPSocketInstance();
          fallbackUdp = fb;
          await fb.bind({ address: '0.0.0.0', port: 0, family: 1 });
          try {
            await fb.setExtraOptions({ broadcast: true, reuseAddress: true });
          } catch (_foe) {
          }
          fb.on('message', (info: socket.SocketMessageInfo) => {
            handlePacket(info.message);
          });
          firstSent = await sendBurstOn(fb, 'fallback');
        } catch (fe) {
          onLog('SSDP 0.0.0.0 回退失败: ' + formatBizErr(fe));
        }
      }
      if (mcast !== null) {
        try {
          await mcast.send({
            data: buildMSearch(BILI_NIRVANA_URN_V3),
            address: { address: '239.255.255.250', port: 1900, family: 1 }
          });
          await mcast.send({
            data: buildMSearch('urn:schemas-upnp-org:service:AVTransport:1'),
            address: { address: '239.255.255.250', port: 1900, family: 1 }
          });
        } catch (_mse) {
        }
      }
      await delayMs(450);
      if (fallbackUdp !== null) {
        await sendBurstOn(fallbackUdp, 'fallback-2');
      } else {
        await sendBurstOn(udp, 'primary-2');
      }
      await delayMs(Math.max(800, totalWait - 450));
    } catch (e) {
      onLog('SSDP 扫描异常: ' + formatBizErr(e));
    } finally {
      try {
        udp.off('message');
        udp.off('error');
        await udp.close();
      } catch (_ce) {
      }
      if (fallbackUdp !== null) {
        try {
          fallbackUdp.off('message');
          await fallbackUdp.close();
        } catch (_fce) {
        }
      }
      if (mcast !== null) {
        try {
          mcast.off('message');
          await mcast.dropMembership({ address: '239.255.255.250', port: 1900, family: 1 });
        } catch (_dme) {
        }
        try {
          await mcast.close();
        } catch (_mce2) {
        }
      }
    }

    if (pendingTasks.length > 0) {
      await Promise.race([
        Promise.all(pendingTasks).then(() => {}),
        delayMs(1500)
      ]);
    }
    return results;
  }

  /** 拉取并解析 UPnP 设备描述 XML，识别 AVTransport / RenderingControl / 云视听小电视 NirvanaControl */
  static async fetchDeviceDescription(
    location: string,
    serverHeader: string,
    onLog: (msg: string) => void,
    fastProbe: boolean = false
  ): Promise<CastDevice | null> {
    try {
      const req: rcp.Request = new rcp.Request(location, 'GET', { 'Accept': '*/*', 'Connection': 'close' });
      const sess: rcp.Session = fastProbe ? DlnaCastClient.getProbeHttp() : DlnaCastClient.getHttp();
      const resp: rcp.Response = await sess.fetch(req);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        if (!fastProbe) {
          onLog('拉取设备 XML 返回 HTTP ' + String(resp.statusCode) + ' (' + location + ')');
        }
        return null;
      }
      const xml: string = resp.toString() ?? '';
      if (xml === '') {
        return null;
      }
      const parsed: ParsedUpnpDevice | null = parseUpnpDeviceDescriptionXml(xml, location, serverHeader);
      if (parsed === null) {
        return null;
      }
      const tag: string = parsed.hasNirvanaService
        ? (' [云视听小电视·Nirvana ott=' + String(parsed.ottVersion) + ' port=' + String(parsed.nvaPort) + ']')
        : (parsed.isBiliTv ? ' [云视听小电视]' : ' [DLNA]');
      onLog('解析设备成功: ' + parsed.name + ' (' + parsed.host + ')' + tag +
        (parsed.avTransportUrl !== '' ? (' AVT=' + parsed.avTransportUrl) : '') +
        (parsed.nirvanaControlUrl !== '' ? (' NVA_SOAP=' + parsed.nirvanaControlUrl) : ''));
      return {
        id: parsed.id,
        udn: parsed.udn,
        name: parsed.name,
        host: parsed.host,
        location: parsed.location,
        modelName: parsed.modelName,
        avTransportUrl: parsed.avTransportUrl,
        renderingControlUrl: parsed.renderingControlUrl,
        avTransportServiceType: parsed.avTransportServiceType,
        renderingControlServiceType: parsed.renderingControlServiceType,
        nirvanaControlUrl: parsed.nirvanaControlUrl,
        nirvanaServiceType: parsed.nirvanaServiceType,
        ottVersion: parsed.ottVersion,
        hasNirvanaService: parsed.hasNirvanaService,
        isMacastNva: parsed.isMacastNva,
        supportsNvaTcp: parsed.supportsNvaTcp,
        isBiliTv: parsed.isBiliTv,
        nvaPort: parsed.nvaPort,
        serverHeader: parsed.serverHeader
      };
    } catch (e) {
      if (!fastProbe) {
        onLog('拉取设备 XML 失败 (' + location + '): ' + formatBizErr(e));
      }
      return null;
    }
  }

  private static async sendSoap(
    controlUrl: string,
    serviceUrn: string,
    action: string,
    bodyInnerXml: string,
    onLog: (msg: string) => void
  ): Promise<string> {
    if (controlUrl === '') {
      return '';
    }
    const envelope: string =
      '<?xml version="1.0" encoding="utf-8"?>' +
      '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">' +
      '<s:Body><u:' + action + ' xmlns:u="' + serviceUrn + '">' + bodyInnerXml + '</u:' + action + '></s:Body>' +
      '</s:Envelope>';
    try {
      const req: rcp.Request = new rcp.Request(
        controlUrl,
        'POST',
        {
          'Content-Type': 'text/xml; charset="utf-8"',
          'SOAPAction': '"' + serviceUrn + '#' + action + '"',
          'Accept-Encoding': 'identity',
          'Connection': 'close',
          'Expect': ''
        },
        envelope
      );
      const resp: rcp.Response = await DlnaCastClient.getHttp().fetch(req);
      const txt: string = resp.toString() ?? '';
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        onLog('DLNA ' + action + ' -> HTTP ' + String(resp.statusCode));
        return txt !== '' ? txt : 'OK';
      }
      const errCode: string = extractXmlTag(txt, 'errorCode');
      const errDesc: string = extractXmlTag(txt, 'errorDescription');
      onLog('DLNA ' + action + ' -> HTTP ' + String(resp.statusCode) +
        (errCode !== '' ? (' UPnP=' + errCode + ' ' + errDesc) : ''));
      return '';
    } catch (e) {
      onLog('DLNA ' + action + ' 异常: ' + formatBizErr(e));
      return '';
    }
  }

  static async getTransportState(dev: CastDevice, onLog: (msg: string) => void): Promise<string> {
    const xml: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'GetTransportInfo',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    if (xml === '') {
      return '';
    }
    return extractXmlTag(xml, 'CurrentTransportState').toUpperCase();
  }

  static async setMediaUriAndPlay(
    dev: CastDevice,
    mediaUrl: string,
    title: string,
    onLog: (msg: string) => void,
    isHls: boolean = false,
    durationSec: number = 0,
    sizeBytes: number = 0
  ): Promise<boolean> {
    const res: DlnaSetMediaResult = await DlnaCastClient.setMediaUriAndPlayEx(
      dev,
      mediaUrl,
      title,
      onLog,
      isHls,
      durationSec,
      sizeBytes,
      ''
    );
    return res.ok;
  }

  /**
   * 投送媒体并启播（支持普通 DLNA 与云视听小电视官方 NirvanaControl 扩展）：
   * - 当传入 nirvanaLongDescription 时，在 CurrentURI 与 DIDL <res> 附加空 _nva_ext_= 并在 DIDL 写入
   *   加密的 <upnp:longDescription>（含 aid/cid/roomId、弹幕初始开关 io、起播位置 sk/seekTs、mv=6240000）；
   * - 若接收端拒绝扩展元数据，自动优雅降级为纯净 DLNA 并返回 usedNirvana=false，供上层如实展示通道状态。
   */
  static async setMediaUriAndPlayEx(
    dev: CastDevice,
    mediaUrl: string,
    title: string,
    onLog: (msg: string) => void,
    isHls: boolean = false,
    durationSec: number = 0,
    sizeBytes: number = 0,
    nirvanaLongDescription: string = ''
  ): Promise<DlnaSetMediaResult> {
    const urn: string = DlnaCastClient.avtUrn(dev);
    const safeTitle: string = xmlEscape(sanitizeDlnaTitle(title));
    const plainUrl: string = stripNirvanaUriMarker(mediaUrl);
    const useNirvanaFirst: boolean = nirvanaLongDescription !== '';
    const nirvanaUrl: string = useNirvanaFirst ? appendNirvanaUriMarker(plainUrl) : plainUrl;
    const pathNoQuery: string = plainUrl.split('?')[0].toLowerCase();
    const isFlv: boolean = !isHls && pathNoQuery.endsWith('.flv');
    const durAttr: string = durationSec > 0 ? (' duration="' + formatHms(durationSec) + '"') : '';
    const sizeAttr: string = sizeBytes > 0 ? (' size="' + String(Math.floor(sizeBytes)) + '"') : '';
    const fullProtoInfo: string = isHls
      ? 'http-get:*:application/vnd.apple.mpegurl:*'
      : (isFlv
        ? 'http-get:*:video/x-flv:*'
        : 'http-get:*:video/mp4:DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000');
    const simpleProtoInfo: string = isHls
      ? 'http-get:*:*:*'
      : (isFlv ? 'http-get:*:video/x-flv:*' : 'http-get:*:video/mp4:*');

    const buildDidl = (targetUrl: string, protoInfo: string, withExtraAttrs: boolean, longDesc: string): string => {
      const escapedUrl: string = xmlEscape(targetUrl);
      const longDescXml: string = longDesc !== ''
        ? ('<upnp:longDescription>' + xmlEscape(longDesc) + '</upnp:longDescription>')
        : '';
      return (
        '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" ' +
        'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">' +
        '<item id="0" parentID="-1" restricted="1">' +
        '<dc:title>' + safeTitle + '</dc:title>' +
        longDescXml +
        '<upnp:class>object.item.videoItem</upnp:class>' +
        '<res protocolInfo="' + protoInfo + '"' + (withExtraAttrs ? (durAttr + sizeAttr) : '') + '>' + escapedUrl + '</res>' +
        '</item></DIDL-Lite>'
      );
    };

    const trySetUri = async (targetUrl: string, metaXml: string): Promise<boolean> => {
      const body: string =
        '<InstanceID>0</InstanceID>' +
        '<CurrentURI>' + xmlEscape(targetUrl) + '</CurrentURI>' +
        '<CurrentURIMetaData>' + (metaXml !== '' ? xmlEscape(metaXml) : '') + '</CurrentURIMetaData>';
      const res: string = await DlnaCastClient.sendSoap(dev.avTransportUrl, urn, 'SetAVTransportURI', body, onLog);
      return res !== '';
    };

    let setOk: boolean = false;
    let usedNirvana: boolean = false;

    if (useNirvanaFirst) {
      onLog('NirvanaControl -> SetAVTransportURI (带 _nva_ext_= 与加密 longDescription)');
      setOk = await trySetUri(nirvanaUrl, buildDidl(nirvanaUrl, simpleProtoInfo, false, nirvanaLongDescription));
      if (!setOk) {
        onLog('Nirvana SetAVTransportURI 首次失败，Stop 后携扩展元数据重试');
        await DlnaCastClient.stop(dev, onLog);
        await delayMs(120);
        setOk = await trySetUri(nirvanaUrl, buildDidl(nirvanaUrl, fullProtoInfo, true, nirvanaLongDescription));
      }
      if (setOk) {
        usedNirvana = true;
      } else {
        onLog('电视拒绝 Nirvana 扩展元数据，自动降级标准 DLNA 重试');
      }
    }

    if (!setOk) {
      setOk = await trySetUri(plainUrl, buildDidl(plainUrl, fullProtoInfo, true, ''));
      if (!setOk) {
        onLog('SetAVTransportURI 首次失败，尝试 Stop 后以精简元数据重试');
        await DlnaCastClient.stop(dev, onLog);
        await delayMs(120);
        setOk = await trySetUri(plainUrl, buildDidl(plainUrl, simpleProtoInfo, false, ''));
      }
      if (!setOk) {
        onLog('SetAVTransportURI 尝试空元数据兜底');
        setOk = await trySetUri(plainUrl, '');
      }
    }

    if (!setOk) {
      return { ok: false, usedNirvana: false };
    }

    const playRes: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      urn,
      'Play',
      '<InstanceID>0</InstanceID><Speed>1</Speed>',
      onLog
    );
    if (playRes !== '') {
      return { ok: true, usedNirvana: usedNirvana };
    }
    await delayMs(350);
    const state1: string = await DlnaCastClient.getTransportState(dev, onLog);
    if (state1 === 'PLAYING' || state1 === 'TRANSITIONING') {
      onLog('电视已自动进入播放状态: ' + state1);
      return { ok: true, usedNirvana: usedNirvana };
    }
    const retryPlay: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      urn,
      'Play',
      '<InstanceID>0</InstanceID><Speed>1</Speed>',
      onLog
    );
    if (retryPlay !== '') {
      return { ok: true, usedNirvana: usedNirvana };
    }
    const state2: string = await DlnaCastClient.getTransportState(dev, onLog);
    const finalOk: boolean = state2 === 'PLAYING' || state2 === 'TRANSITIONING';
    return { ok: finalOk, usedNirvana: finalOk && usedNirvana };
  }

  /** 向云视听小电视 NirvanaControl 服务下发弹幕开关（SetDanmakuSwitch） */
  static async setNirvanaDanmakuSwitch(
    dev: CastDevice,
    enabled: boolean,
    onLog: (msg: string) => void
  ): Promise<boolean> {
    const ctrlUrl: string = dev.nirvanaControlUrl ?? '';
    if (ctrlUrl === '') {
      return false;
    }
    const res: string = await DlnaCastClient.sendSoap(
      ctrlUrl,
      DlnaCastClient.nirvanaUrn(dev),
      'SetDanmakuSwitch',
      '<DesiredSwitch>' + (enabled ? '1' : '0') + '</DesiredSwitch>',
      onLog
    );
    return res !== '';
  }

  /** 向云视听小电视 NirvanaControl 服务查询实时播放状态、进度、时长与弹幕开关（GetPlayInfo） */
  static async getNirvanaPlayInfo(
    dev: CastDevice,
    onLog: (msg: string) => void
  ): Promise<NirvanaPlayInfo | null> {
    const ctrlUrl: string = dev.nirvanaControlUrl ?? '';
    if (ctrlUrl === '') {
      return null;
    }
    const xml: string = await DlnaCastClient.sendSoap(
      ctrlUrl,
      DlnaCastClient.nirvanaUrn(dev),
      'GetPlayInfo',
      '<Params></Params>',
      onLog
    );
    if (xml === '') {
      return null;
    }
    const content: string = extractXmlTag(xml, 'Content');
    if (content === '') {
      return null;
    }
    return parseNirvanaPlayInfoContent(content);
  }

  static async play(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'Play',
      '<InstanceID>0</InstanceID><Speed>1</Speed>',
      onLog
    );
    return r !== '';
  }

  static async pause(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'Pause',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    return r !== '';
  }

  static async stop(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'Stop',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    return r !== '';
  }

  static async seek(dev: CastDevice, targetSec: number, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'Seek',
      '<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>' + formatHms(targetSec) + '</Target>',
      onLog
    );
    return r !== '';
  }

  static async getPositionInfo(dev: CastDevice, onLog: (msg: string) => void): Promise<DlnaPositionInfo | null> {
    const xml: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      DlnaCastClient.avtUrn(dev),
      'GetPositionInfo',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    if (xml === '') {
      return null;
    }
    return {
      trackDurationSec: parseHms(extractXmlTag(xml, 'TrackDuration')),
      relTimeSec: parseHms(extractXmlTag(xml, 'RelTime'))
    };
  }

  static async setVolume(dev: CastDevice, vol0to100: number, onLog: (msg: string) => void): Promise<boolean> {
    if (dev.renderingControlUrl === '') {
      return false;
    }
    const clamped: number = Math.max(0, Math.min(100, Math.round(vol0to100)));
    const r: string = await DlnaCastClient.sendSoap(
      dev.renderingControlUrl,
      DlnaCastClient.rcUrn(dev),
      'SetVolume',
      '<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>' + String(clamped) + '</DesiredVolume>',
      onLog
    );
    return r !== '';
  }
}
