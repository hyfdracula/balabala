import { socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';

export interface CastDevice {
  id: string;
  name: string;
  host: string;
  location: string;
  modelName: string;
  avTransportUrl: string;
  renderingControlUrl: string;
  isBiliTv: boolean;
  nvaPort: number;
  serverHeader: string;
}

export interface DlnaPositionInfo {
  trackDurationSec: number;
  relTimeSec: number;
}

function xmlEscape(s: string): string {
  return s.replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function extractXmlTag(xml: string, tag: string): string {
  const re: RegExp = new RegExp('<' + tag + '[^>]*>([\\s\\S]*?)<\\/' + tag + '>', 'i');
  const m: RegExpExecArray | null = re.exec(xml);
  return m !== null && m.length > 1 ? m[1].trim() : '';
}

function resolveControlUrl(location: string, controlPath: string): string {
  if (controlPath === '') {
    return '';
  }
  if (controlPath.startsWith('http://') || controlPath.startsWith('https://')) {
    return controlPath;
  }
  const m: RegExpExecArray | null = /^(https?:\/\/[^\/]+)/i.exec(location);
  const origin: string = m !== null ? m[1] : '';
  if (origin === '') {
    return '';
  }
  if (controlPath.startsWith('/')) {
    return origin + controlPath;
  }
  return origin + '/' + controlPath;
}

function extractHostFromUrl(url: string): string {
  const m: RegExpExecArray | null = /^https?:\/\/([^:\/]+)/i.exec(url);
  return m !== null ? m[1] : '';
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

/**
 * 纯 ArkTS UPnP / DLNA 设备发现（SSDP M-SEARCH）与 AVTransport SOAP 遥控客户端：
 * - 自动发现同局域网全部 DLNA 电视 / 盒子 / 投影仪，并识别「云视听小电视」（/bilibili/NirvanaControl）；
 * - 零第三方原生库依赖，支持 SetAVTransportURI / Play / Pause / Seek / Stop / SetVolume / GetPositionInfo。
 */
export class DlnaCastClient {
  private static httpSess: rcp.Session | null = null;

  private static getHttp(): rcp.Session {
    if (DlnaCastClient.httpSess === null) {
      DlnaCastClient.httpSess = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 4000, transferMs: 6000 }
          }
        }
      });
    }
    return DlnaCastClient.httpSess;
  }

  /** 发送 SSDP M-SEARCH 扫描局域网全部 DLNA 与云视听小电视设备 */
  static async discoverDevices(
    timeoutMs: number,
    onFound: (dev: CastDevice) => void,
    onLog: (msg: string) => void
  ): Promise<CastDevice[]> {
    const foundByLoc: Map<string, CastDevice> = new Map<string, CastDevice>();
    const pendingLocs: Set<string> = new Set<string>();
    const results: CastDevice[] = [];
    const udp: socket.UDPSocket = socket.constructUDPSocketInstance();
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
      void DlnaCastClient.fetchDeviceDescription(loc, srv, onLog).then((dev: CastDevice | null) => {
        if (dev !== null && !foundByLoc.has(loc)) {
          foundByLoc.set(loc, dev);
          results.push(dev);
          onFound(dev);
        }
      });
    };

    try {
      await udp.bind({ address: '0.0.0.0', port: 0, family: 1 });
      udp.on('message', (info: socket.SocketMessageInfo) => {
        handlePacket(info.message);
      });
      const targets: string[] = [
        'urn:schemas-upnp-org:service:AVTransport:1',
        'urn:schemas-upnp-org:device:MediaRenderer:1',
        'ssdp:all'
      ];
      for (let t = 0; t < targets.length; t++) {
        const packet: string =
          'M-SEARCH * HTTP/1.1\r\n' +
          'HOST: 239.255.255.250:1900\r\n' +
          'MAN: "ssdp:discover"\r\n' +
          'MX: 2\r\n' +
          'ST: ' + targets[t] + '\r\n\r\n';
        try {
          await udp.send({
            data: packet,
            address: { address: '239.255.255.250', port: 1900, family: 1 }
          });
        } catch (se) {
          onLog('SSDP 发送异常 (' + targets[t] + '): ' + String(se));
        }
      }
      await new Promise<void>((resolve) => {
        setTimeout(() => { resolve(); }, Math.max(1200, timeoutMs));
      });
    } catch (e) {
      onLog('SSDP 扫描异常: ' + String(e));
    } finally {
      try {
        udp.off('message');
        await udp.close();
      } catch (_ce) {
      }
    }
    return results;
  }

  /** 拉取并解析 UPnP 设备描述 XML，识别 AVTransport / RenderingControl / 云视听小电视 NirvanaControl */
  static async fetchDeviceDescription(
    location: string,
    serverHeader: string,
    onLog: (msg: string) => void
  ): Promise<CastDevice | null> {
    try {
      const req: rcp.Request = new rcp.Request(location, 'GET', { 'accept': '*/*' });
      const resp: rcp.Response = await DlnaCastClient.getHttp().fetch(req);
      const xml: string = resp.toString() ?? '';
      if (xml === '') {
        return null;
      }
      const friendlyName: string = extractXmlTag(xml, 'friendlyName');
      const modelName: string = extractXmlTag(xml, 'modelName');
      const udn: string = extractXmlTag(xml, 'UDN');
      const host: string = extractHostFromUrl(location);
      const lowXml: string = xml.toLowerCase();
      const lowSrv: string = serverHeader.toLowerCase();

      // 解析所有 <service> 块找出 AVTransport / RenderingControl / NirvanaControl
      let avTransportUrl: string = '';
      let renderingUrl: string = '';
      let isBiliTv: boolean =
        lowXml.indexOf('nirvanacontrol') >= 0 ||
        lowXml.indexOf('bilibili') >= 0 ||
        lowXml.indexOf('云视听') >= 0 ||
        lowXml.indexOf('小电视') >= 0 ||
        lowSrv.indexOf('bilibili') >= 0 ||
        lowSrv.indexOf('nirvana') >= 0;

      const svcRe: RegExp = /<service[^>]*>([\s\S]*?)<\/service>/gi;
      let sm: RegExpExecArray | null = svcRe.exec(xml);
      while (sm !== null) {
        const block: string = sm[1];
        const sType: string = extractXmlTag(block, 'serviceType');
        const ctrl: string = extractXmlTag(block, 'controlURL');
        const lowType: string = sType.toLowerCase();
        const lowCtrl: string = ctrl.toLowerCase();
        if (lowType.indexOf('avtransport') >= 0 && avTransportUrl === '') {
          avTransportUrl = resolveControlUrl(location, ctrl);
        } else if (lowType.indexOf('renderingcontrol') >= 0 && renderingUrl === '') {
          renderingUrl = resolveControlUrl(location, ctrl);
        }
        if (lowCtrl.indexOf('nirvanacontrol') >= 0 || lowType.indexOf('nirvana') >= 0) {
          isBiliTv = true;
        }
        sm = svcRe.exec(xml);
      }

      if (avTransportUrl === '' && !isBiliTv) {
        return null;
      }
      const displayName: string = friendlyName !== '' ? friendlyName : (modelName !== '' ? modelName : host);
      onLog('解析设备成功: ' + displayName + ' (' + host + ')' + (isBiliTv ? ' [云视听小电视]' : ' [DLNA]'));
      return {
        id: udn !== '' ? udn : location,
        name: displayName,
        host: host,
        location: location,
        modelName: modelName,
        avTransportUrl: avTransportUrl,
        renderingControlUrl: renderingUrl,
        isBiliTv: isBiliTv,
        nvaPort: 9958,
        serverHeader: serverHeader
      };
    } catch (e) {
      onLog('拉取设备 XML 失败 (' + location + '): ' + String(e));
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
          'content-type': 'text/xml; charset="utf-8"',
          'soapaction': '"' + serviceUrn + '#' + action + '"'
        },
        envelope
      );
      const resp: rcp.Response = await DlnaCastClient.getHttp().fetch(req);
      const txt: string = resp.toString() ?? '';
      onLog('DLNA ' + action + ' -> HTTP ' + resp.statusCode);
      return resp.statusCode >= 200 && resp.statusCode < 300 ? (txt !== '' ? txt : 'OK') : '';
    } catch (e) {
      onLog('DLNA ' + action + ' 异常: ' + String(e));
      return '';
    }
  }

  static async setMediaUriAndPlay(
    dev: CastDevice,
    mediaUrl: string,
    title: string,
    onLog: (msg: string) => void
  ): Promise<boolean> {
    const safeTitle: string = xmlEscape(title !== '' ? title : 'BalaBala 视频');
    const safeUrl: string = xmlEscape(mediaUrl);
    const didl: string =
      '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" ' +
      'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">' +
      '<item id="0" parentID="-1" restricted="1">' +
      '<dc:title>' + safeTitle + '</dc:title>' +
      '<upnp:class>object.item.videoItem</upnp:class>' +
      '<res protocolInfo="http-get:*:video/mp4:*">' + safeUrl + '</res>' +
      '</item></DIDL-Lite>';
    const body: string =
      '<InstanceID>0</InstanceID>' +
      '<CurrentURI>' + safeUrl + '</CurrentURI>' +
      '<CurrentURIMetaData>' + xmlEscape(didl) + '</CurrentURIMetaData>';
    const setRes: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'SetAVTransportURI',
      body,
      onLog
    );
    if (setRes === '') {
      return false;
    }
    const playRes: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'Play',
      '<InstanceID>0</InstanceID><Speed>1</Speed>',
      onLog
    );
    return playRes !== '';
  }

  static async play(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'Play',
      '<InstanceID>0</InstanceID><Speed>1</Speed>',
      onLog
    );
    return r !== '';
  }

  static async pause(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'Pause',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    return r !== '';
  }

  static async stop(dev: CastDevice, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'Stop',
      '<InstanceID>0</InstanceID>',
      onLog
    );
    return r !== '';
  }

  static async seek(dev: CastDevice, targetSec: number, onLog: (msg: string) => void): Promise<boolean> {
    const r: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
      'Seek',
      '<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>' + formatHms(targetSec) + '</Target>',
      onLog
    );
    return r !== '';
  }

  static async getPositionInfo(dev: CastDevice, onLog: (msg: string) => void): Promise<DlnaPositionInfo | null> {
    const xml: string = await DlnaCastClient.sendSoap(
      dev.avTransportUrl,
      'urn:schemas-upnp-org:service:AVTransport:1',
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
      'urn:schemas-upnp-org:service:RenderingControl:1',
      'SetVolume',
      '<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>' + String(clamped) + '</DesiredVolume>',
      onLog
    );
    return r !== '';
  }
}
