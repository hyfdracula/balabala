import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';

function xmlEscape(s: string): string {
  return s.replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

/**
 * 将 B 站 playurl 返回的音视频分离 DASH 轨道合成为标准 W3C MPEG-DASH .mpd XML，
 * 供鸿蒙原生 AVPlayer（HiStreamer）直接硬解 1080P/4K/60 帧音画同步流。
 */
export function buildBiliDashMpd(
  bundle: PlayStreamBundle,
  selectedVideo: VideoStreamTrack,
  selectedAudio: VideoStreamTrack | null,
  videoBaseUrlOverride: string = '',
  audioBaseUrlOverride: string = ''
): string {
  const durSec: number = Math.max(1, bundle.durationMs / 1000);
  const vMime: string = selectedVideo.mimeType !== '' ? selectedVideo.mimeType : 'video/mp4';
  const vCodecs: string = selectedVideo.codecs !== '' ? selectedVideo.codecs : 'avc1.640028';
  const vFps: string = selectedVideo.frameRate !== '' ? selectedVideo.frameRate : '30';
  const vW: number = selectedVideo.width > 0 ? selectedVideo.width : 1920;
  const vH: number = selectedVideo.height > 0 ? selectedVideo.height : 1080;
  const vBase: string = videoBaseUrlOverride !== '' ? videoBaseUrlOverride : selectedVideo.baseUrl;

  let mpd: string = '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" ' +
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT2.0S" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true">\n' +
    '      <Representation id="v_' + selectedVideo.id + '" bandwidth="' + selectedVideo.bandwidth + '" ' +
    'width="' + vW + '" height="' + vH + '" frameRate="' + xmlEscape(vFps) + '" ' +
    'codecs="' + xmlEscape(vCodecs) + '">\n' +
    '        <BaseURL>' + xmlEscape(vBase) + '</BaseURL>\n';
  if (selectedVideo.indexRange !== '') {
    mpd += '        <SegmentBase indexRange="' + xmlEscape(selectedVideo.indexRange) + '">\n';
    if (selectedVideo.initRange !== '') {
      mpd += '          <Initialization range="' + xmlEscape(selectedVideo.initRange) + '"/>\n';
    }
    mpd += '        </SegmentBase>\n';
  }
  mpd += '      </Representation>\n    </AdaptationSet>\n';

  if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
    const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
    const aCodecs: string = selectedAudio.codecs !== '' ? selectedAudio.codecs : 'mp4a.40.2';
    const aBase: string = audioBaseUrlOverride !== '' ? audioBaseUrlOverride : selectedAudio.baseUrl;
    mpd += '    <AdaptationSet mimeType="' + xmlEscape(aMime) + '" contentType="audio" segmentAlignment="true">\n' +
      '      <Representation id="a_' + selectedAudio.id + '" bandwidth="' + selectedAudio.bandwidth + '" ' +
      'codecs="' + xmlEscape(aCodecs) + '">\n' +
      '        <BaseURL>' + xmlEscape(aBase) + '</BaseURL>\n';
    if (selectedAudio.indexRange !== '') {
      mpd += '        <SegmentBase indexRange="' + xmlEscape(selectedAudio.indexRange) + '">\n';
      if (selectedAudio.initRange !== '') {
        mpd += '          <Initialization range="' + xmlEscape(selectedAudio.initRange) + '"/>\n';
      }
      mpd += '        </SegmentBase>\n';
    }
    mpd += '      </Representation>\n    </AdaptationSet>\n';
  }

  mpd += '  </Period>\n</MPD>';
  return mpd;
}

interface DashProxySession {
  mpdXml: string;
  videoUrl: string;
  audioUrl: string;
}

const MAX_PROXY_CHUNK: number = 1572864; // 1.5 MB 单次上游 Range 上限，防止整片拉取超时
const MAX_DIRECT_RANGE: number = 2097152; // 2 MB 明确有界 Range 直接透传
const TCP_SEND_SLICE: number = 65536; // 64 KB 分片回写回环 Socket

/**
 * 本机回环 MPD + DASH Range 反代服务器（127.0.0.1 临时端口）：
 * - 解决鸿蒙 HiStreamer DashMediaDownloader 跨源请求 <BaseURL> 时不透传 Referer 导致 B 站 CDN 返回 403 的核心问题；
 * - .mpd 清单直接内存返回（< 1ms），音视频 .m4s 分片通过本机 HTTP Range 经 BiliHttp (rcp 连接池，自动携带 Referer/UA/Cookie) 透传；
 * - 彻底消除 403 重试导致的 9-10 秒起播卡顿，让 1080P/4K/60帧 DASH 与竖屏 Story 秒开无错。
 */
export class LocalMpdServer {
  private static instance: LocalMpdServer | null = null;
  private server: socket.TCPSocketServer | null = null;
  private port: number = 0;
  private sessions: Map<number, DashProxySession> = new Map<number, DashProxySession>();
  private sessionOrder: number[] = [];
  private seq: number = 0;
  private started: boolean = false;

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  async publishDashSession(
    bundle: PlayStreamBundle,
    selectedVideo: VideoStreamTrack,
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const vProxy: string = prefix + '/seg/' + String(sid) + '/v.m4s';
    const aProxy: string = (selectedAudio !== null && selectedAudio.baseUrl !== '')
      ? (prefix + '/seg/' + String(sid) + '/a.m4s')
      : '';
    const mpdXml: string = buildBiliDashMpd(bundle, selectedVideo, selectedAudio, vProxy, aProxy);
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoUrl: selectedVideo.baseUrl,
      audioUrl: selectedAudio !== null ? selectedAudio.baseUrl : ''
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  async publishMpd(mpdXml: string): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    this.registerSession(sid, { mpdXml: mpdXml, videoUrl: '', audioUrl: '' });
    return 'http://127.0.0.1:' + String(this.port) + '/stream_' + String(sid) + '.mpd';
  }

  private registerSession(sid: number, sess: DashProxySession): void {
    this.sessions.set(sid, sess);
    this.sessionOrder.push(sid);
    while (this.sessionOrder.length > 6) {
      const oldId: number | undefined = this.sessionOrder.shift();
      if (oldId !== undefined) {
        this.sessions.delete(oldId);
      }
    }
  }

  private clampRangeHeader(rawRange: string): string {
    const trimmed: string = rawRange.trim();
    if (trimmed === '') {
      return 'bytes=0-' + String(MAX_PROXY_CHUNK - 1);
    }
    const low: string = trimmed.toLowerCase();
    if (!low.startsWith('bytes=')) {
      return trimmed;
    }
    const spec: string = trimmed.substring(6).trim();
    const dash: number = spec.indexOf('-');
    if (dash < 0) {
      return trimmed;
    }
    const startStr: string = spec.substring(0, dash).trim();
    const endStr: string = spec.substring(dash + 1).trim();
    const startNum: number = Number(startStr);
    if (!Number.isFinite(startNum) || startNum < 0) {
      return trimmed;
    }
    if (endStr === '') {
      return 'bytes=' + String(startNum) + '-' + String(startNum + MAX_PROXY_CHUNK - 1);
    }
    const endNum: number = Number(endStr);
    if (!Number.isFinite(endNum) || endNum < startNum) {
      return 'bytes=' + String(startNum) + '-' + String(startNum + MAX_PROXY_CHUNK - 1);
    }
    if (endNum - startNum + 1 > MAX_DIRECT_RANGE) {
      return 'bytes=' + String(startNum) + '-' + String(startNum + MAX_DIRECT_RANGE - 1);
    }
    return 'bytes=' + String(startNum) + '-' + String(endNum);
  }

  private async sendBytesChunked(conn: socket.TCPSocketConnection, data: Uint8Array): Promise<void> {
    let off: number = 0;
    const total: number = data.byteLength;
    while (off < total) {
      const end: number = Math.min(off + TCP_SEND_SLICE, total);
      const sliceBuf: ArrayBuffer = data.buffer.slice(data.byteOffset + off, data.byteOffset + end);
      await conn.send({ data: sliceBuf });
      off = end;
    }
  }

  private async sendSimpleText(
    conn: socket.TCPSocketConnection,
    statusLine: string,
    contentType: string,
    bodyText: string
  ): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const bodyBytes: Uint8Array = enc.encodeInto(bodyText);
    const headerStr: string =
      'HTTP/1.1 ' + statusLine + '\r\n' +
      'Content-Type: ' + contentType + '\r\n' +
      'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      'Connection: close\r\n\r\n';
    const hdrBytes: Uint8Array = enc.encodeInto(headerStr);
    await this.sendBytesChunked(conn, hdrBytes);
    if (bodyBytes.byteLength > 0) {
      await this.sendBytesChunked(conn, bodyBytes);
    }
  }

  private async handleHttpRequest(conn: socket.TCPSocketConnection, reqText: string): Promise<void> {
    try {
      const lines: string[] = reqText.split('\r\n');
      if (lines.length === 0) {
        return;
      }
      const reqParts: string[] = lines[0].trim().split(' ');
      if (reqParts.length < 2) {
        return;
      }
      const method: string = reqParts[0].toUpperCase();
      let path: string = reqParts[1];
      const qIdx: number = path.indexOf('?');
      if (qIdx >= 0) {
        path = path.substring(0, qIdx);
      }

      let rangeHdr: string = '';
      for (let i = 1; i < lines.length; i++) {
        const ln: string = lines[i];
        const col: number = ln.indexOf(':');
        if (col > 0) {
          const hk: string = ln.substring(0, col).trim().toLowerCase();
          if (hk === 'range') {
            rangeHdr = ln.substring(col + 1).trim();
            break;
          }
        }
      }

      // 1) MPD 清单请求：/stream_<sid>.mpd
      if (path.startsWith('/stream_') && path.endsWith('.mpd')) {
        const idStr: string = path.substring(8, path.length - 4);
        const sid: number = Number(idStr);
        let sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
        if (sess === undefined && this.sessionOrder.length > 0) {
          sess = this.sessions.get(this.sessionOrder[this.sessionOrder.length - 1]);
        }
        if (sess !== undefined && sess.mpdXml !== '') {
          await this.sendSimpleText(conn, '200 OK', 'application/dash+xml; charset=utf-8', sess.mpdXml);
        } else {
          await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'MPD not found');
        }
        return;
      }

      // 2) DASH 音视频分片代理请求：/seg/<sid>/v.m4s 或 /seg/<sid>/a.m4s
      if (path.startsWith('/seg/')) {
        const segParts: string[] = path.substring(5).split('/');
        if (segParts.length >= 2) {
          const sid: number = Number(segParts[0]);
          const kind: string = segParts[1];
          const sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
          const targetUrl: string = sess !== undefined
            ? (kind === 'a.m4s' ? sess.audioUrl : sess.videoUrl)
            : '';
          if (targetUrl === '') {
            await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Stream expired');
            return;
          }

          const isHead: boolean = method === 'HEAD';
          const extra: Record<string, string> = {};
          if (!isHead) {
            extra['range'] = this.clampRangeHeader(rangeHdr);
          } else if (rangeHdr !== '') {
            extra['range'] = this.clampRangeHeader(rangeHdr);
          }
          let upstream: HttpBytesResult = await BiliHttp.getBytes(targetUrl, extra, isHead ? 'HEAD' : 'GET');
          // 兜底：若部分 B 站 CDN 节点拒收 HEAD，改用 1 字节 Range GET 探测总长度
          if (isHead && !upstream.ok) {
            upstream = await BiliHttp.getBytes(targetUrl, { 'range': 'bytes=0-0' }, 'GET');
            if (upstream.ok) {
              const cr: string = upstream.headers['content-range'] ?? '';
              const sl: number = cr.indexOf('/');
              if (sl > 0) {
                upstream.headers['content-length'] = cr.substring(sl + 1).trim();
              }
              upstream.statusCode = 200;
            }
          }
          if (!upstream.ok) {
            const st: number = upstream.statusCode > 0 ? upstream.statusCode : 502;
            await this.sendSimpleText(conn, String(st) + ' Upstream Error', 'text/plain', '');
            return;
          }

          const bodyBytes: Uint8Array = (!isHead && upstream.data !== null)
            ? new Uint8Array(upstream.data)
            : new Uint8Array(0);
          const contentRange: string = upstream.headers['content-range'] ?? '';
          const upstreamLen: string = upstream.headers['content-length'] ?? '';
          const contentType: string = upstream.headers['content-type'] ?? (kind === 'a.m4s' ? 'audio/mp4' : 'video/mp4');

          // 若客户端未请求 Range 且整文件已一次性返回，回 200 OK；否则保持 206 Partial Content
          let statusLine: string = upstream.statusCode === 206 ? '206 Partial Content' : '200 OK';
          if (rangeHdr === '' && !isHead && contentRange !== '') {
            const slash: number = contentRange.indexOf('/');
            if (slash > 0) {
              const totalNum: number = Number(contentRange.substring(slash + 1).trim());
              if (Number.isFinite(totalNum) && totalNum > 0 && bodyBytes.byteLength >= totalNum) {
                statusLine = '200 OK';
              }
            }
          }

          let hdr: string =
            'HTTP/1.1 ' + statusLine + '\r\n' +
            'Content-Type: ' + contentType + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Access-Control-Allow-Origin: *\r\n';
          if (statusLine.startsWith('206') && contentRange !== '') {
            hdr += 'Content-Range: ' + contentRange + '\r\n';
          }
          if (isHead && upstreamLen !== '') {
            hdr += 'Content-Length: ' + upstreamLen + '\r\n';
          } else {
            hdr += 'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n';
          }
          hdr += 'Connection: close\r\n\r\n';

          const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
          await this.sendBytesChunked(conn, enc.encodeInto(hdr));
          if (!isHead && bodyBytes.byteLength > 0) {
            await this.sendBytesChunked(conn, bodyBytes);
          }
          return;
        }
      }

      await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Not Found');
    } catch (_e) {
    } finally {
      try {
        await conn.close();
      } catch (_ce) {
      }
    }
  }

  private async ensureStarted(): Promise<void> {
    if (this.started && this.port > 0) {
      return;
    }
    try {
      const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      await srv.listen({ address: '127.0.0.1', port: 0, family: 1 });
      const addr: socket.NetAddress = await srv.getLocalAddress();
      this.server = srv;
      this.port = addr.port !== undefined ? addr.port : 0;
      this.started = this.port > 0;

      srv.on('connect', (conn: socket.TCPSocketConnection) => {
        let responded: boolean = false;
        let reqBuf: string = '';
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        conn.on('message', (info: socket.SocketMessageInfo) => {
          if (responded) {
            return;
          }
          try {
            reqBuf += decoder.decodeToString(new Uint8Array(info.message));
          } catch (_de) {
            return;
          }
          if (reqBuf.indexOf('\r\n\r\n') >= 0 || reqBuf.length > 8192) {
            responded = true;
            void this.handleHttpRequest(conn, reqBuf);
          }
        });
      });
    } catch (_e) {
      this.started = false;
      this.port = 0;
    }
  }
}
