import { socket } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';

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
  selectedAudio: VideoStreamTrack | null
): string {
  const durSec: number = Math.max(1, bundle.durationMs / 1000);
  const vMime: string = selectedVideo.mimeType !== '' ? selectedVideo.mimeType : 'video/mp4';
  const vCodecs: string = selectedVideo.codecs !== '' ? selectedVideo.codecs : 'avc1.640028';
  const vFps: string = selectedVideo.frameRate !== '' ? selectedVideo.frameRate : '30';
  const vW: number = selectedVideo.width > 0 ? selectedVideo.width : 1920;
  const vH: number = selectedVideo.height > 0 ? selectedVideo.height : 1080;

  let mpd: string = '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" ' +
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT2.0S" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true">\n' +
    '      <Representation id="v_' + selectedVideo.id + '" bandwidth="' + selectedVideo.bandwidth + '" ' +
    'width="' + vW + '" height="' + vH + '" frameRate="' + xmlEscape(vFps) + '" ' +
    'codecs="' + xmlEscape(vCodecs) + '">\n' +
    '        <BaseURL>' + xmlEscape(selectedVideo.baseUrl) + '</BaseURL>\n';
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
    mpd += '    <AdaptationSet mimeType="' + xmlEscape(aMime) + '" contentType="audio" segmentAlignment="true">\n' +
      '      <Representation id="a_' + selectedAudio.id + '" bandwidth="' + selectedAudio.bandwidth + '" ' +
      'codecs="' + xmlEscape(aCodecs) + '">\n' +
      '        <BaseURL>' + xmlEscape(selectedAudio.baseUrl) + '</BaseURL>\n';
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

/**
 * 极轻量本机回环 MPD 清单服务器（127.0.0.1 临时端口）：
 * 仅响应 .mpd 清单 XML（< 1ms），随后 AVPlayer 原生 C++ HiStreamer 直接携 Referer/UA/Cookie
 * 拉取 B 站 CDN 的音视频 .m4s 流，彻底避免 ArkTS 跨线程拷贝与 NAPI 回调兼容问题。
 */
export class LocalMpdServer {
  private static instance: LocalMpdServer | null = null;
  private server: socket.TCPSocketServer | null = null;
  private port: number = 0;
  private currentMpd: string = '';
  private seq: number = 0;
  private started: boolean = false;

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  async publishMpd(mpdXml: string): Promise<string> {
    this.currentMpd = mpdXml;
    this.seq += 1;
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    return 'http://127.0.0.1:' + String(this.port) + '/stream_' + String(this.seq) + '.mpd';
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
        conn.on('message', () => {
          if (responded) {
            return;
          }
          responded = true;
          const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
          const bodyBytes: Uint8Array = enc.encodeInto(this.currentMpd);
          const headerStr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Content-Type: application/dash+xml; charset=utf-8\r\n' +
            'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n' +
            'Access-Control-Allow-Origin: *\r\n' +
            'Connection: close\r\n\r\n';
          const hdrBytes: Uint8Array = enc.encodeInto(headerStr);
          const full: Uint8Array = new Uint8Array(hdrBytes.byteLength + bodyBytes.byteLength);
          full.set(hdrBytes, 0);
          full.set(bodyBytes, hdrBytes.byteLength);
          conn.send({ data: full.buffer }).then(() => {
            void conn.close();
          }).catch(() => {
            void conn.close();
          });
        });
      });
    } catch (_e) {
      this.started = false;
      this.port = 0;
    }
  }
}
