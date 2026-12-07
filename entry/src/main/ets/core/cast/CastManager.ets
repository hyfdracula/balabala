import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Format } from '../../common/Format';
import { BiliVideoApi, CastStreamMeta } from '../api/BiliVideoApi';
import { BILI_REFERER } from '../net/BiliHttp';
import { BiliNvaCastClient, BiliNvaResult } from './BiliNvaCastClient';
import { CastDevice, DlnaCastClient, DlnaPositionInfo } from './DlnaCastClient';
import { LanStreamProxy } from './LanStreamProxy';

export interface CastMediaRequest {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  durationSec: number;
  startSec: number;
  qn: number;
  danmaku: boolean;
  isLive: boolean;
  roomId: number;
  epId: number;
  seasonId: number;
  fallbackDirectUrl: string;
}

export interface CastStateSnapshot {
  scanning: boolean;
  connectingDeviceId: string;
  devices: CastDevice[];
  activeDeviceName: string;
  protocol: string; // 'none' | 'nva' | 'dlna' | 'system'
  playing: boolean;
  positionSec: number;
  durationSec: number;
  volume: number;
  danmakuOn: boolean;
  statusText: string;
  lanIp: string;
}

interface ResolvedCastStream {
  proxyUrl: string;
  isHls: boolean;
  sizeBytes: number;
  errorMsg: string;
}

function formatCastErr(e: Object): string {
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

/**
 * 统一电视投屏调度引擎：
 * 1. 华为系统投播（Cast+ / 智慧屏 / 系统 DLNA）通过 AVSession + AVCastController 注入本机局域网防 403 代理流，
 *    并完整监听远端播放状态与错误回调、规范释放 stopCasting；
 * 2. 局域网 UPnP/DLNA 电视自动 SSDP 发现 + 本机防 403 有界 Range 代理直推 + 完整遥控（播放/暂停/进度/音量）；
 * 3. B 站电视端「云视听小电视」自动识别（/bilibili/NirvanaControl），优先走 NVA/1.0 哔哩必连推 aid/cid/弹幕，
 *    若握手失败则自动回退 DLNA + 防 403 代理，绝不让用户卡死。
 */
export class CastManager {
  private static inst: CastManager | null = null;
  private devices: CastDevice[] = [];
  private activeDevice: CastDevice | null = null;
  private systemSession: avSession.AVSession | null = null;
  private systemCastCtrl: avSession.AVCastController | null = null;
  private nvaClient: BiliNvaCastClient = new BiliNvaCastClient();
  private scanning: boolean = false;
  private connectingDeviceId: string = '';
  private protocol: string = 'none';
  private playing: boolean = false;
  private positionSec: number = 0;
  private durationSec: number = 0;
  private volume: number = 50;
  private danmakuOn: boolean = true;
  private statusText: string = '';
  private logs: string[] = [];
  private listeners: Array<(snap: CastStateSnapshot) => void> = [];
  private dlnaPollTimer: number = -1;
  private castItemSeq: number = 0;

  static shared(): CastManager {
    if (CastManager.inst === null) {
      CastManager.inst = new CastManager();
    }
    return CastManager.inst;
  }

  private addLog(msg: string): void {
    const now: Date = new Date();
    const p2 = (n: number): string => n < 10 ? ('0' + n) : String(n);
    const stamp: string = p2(now.getHours()) + ':' + p2(now.getMinutes()) + ':' + p2(now.getSeconds());
    this.logs.push('[' + stamp + '] ' + msg);
    if (this.logs.length > 100) {
      this.logs.splice(0, this.logs.length - 100);
    }
  }

  getDiagnosticLogs(): string {
    return this.logs.join('\n');
  }

  isActive(): boolean {
    return this.protocol !== 'none';
  }

  snapshot(): CastStateSnapshot {
    return {
      scanning: this.scanning,
      connectingDeviceId: this.connectingDeviceId,
      devices: this.devices.slice(),
      activeDeviceName: this.activeDevice !== null ? this.activeDevice.name : '',
      protocol: this.protocol,
      playing: this.playing,
      positionSec: this.positionSec,
      durationSec: this.durationSec,
      volume: this.volume,
      danmakuOn: this.danmakuOn,
      statusText: this.statusText,
      lanIp: LanStreamProxy.resolveLanIpv4()
    };
  }

  subscribe(fn: (snap: CastStateSnapshot) => void): () => void {
    this.listeners.push(fn);
    fn(this.snapshot());
    return () => {
      this.listeners = this.listeners.filter((l: (s: CastStateSnapshot) => void) => l !== fn);
    };
  }

  private emit(): void {
    const snap: CastStateSnapshot = this.snapshot();
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i](snap);
    }
  }

  private stopDlnaPositionPoll(): void {
    if (this.dlnaPollTimer !== -1) {
      clearInterval(this.dlnaPollTimer);
      this.dlnaPollTimer = -1;
    }
  }

  private startDlnaPositionPoll(): void {
    this.stopDlnaPositionPoll();
    this.dlnaPollTimer = setInterval(() => {
      if (this.protocol !== 'dlna' || this.activeDevice === null) {
        this.stopDlnaPositionPoll();
        return;
      }
      if (this.playing) {
        void this.refreshPosition();
      }
    }, 2500);
  }

  private async releaseSystemCastController(): Promise<void> {
    if (this.systemCastCtrl !== null) {
      const ctrl: avSession.AVCastController = this.systemCastCtrl;
      this.systemCastCtrl = null;
      try {
        ctrl.off('playbackStateChange');
      } catch (_e1) {
      }
      try {
        ctrl.off('seekDone');
      } catch (_e2) {
      }
      try {
        ctrl.off('endOfStream');
      } catch (_e3) {
      }
      try {
        ctrl.off('error');
      } catch (_e4) {
      }
      try {
        ctrl.off('castControlGenericError');
      } catch (_e5) {
      }
      try {
        ctrl.off('castControlIoError');
      } catch (_e6) {
      }
      try {
        ctrl.off('castControlParsingError');
      } catch (_e7) {
      }
      try {
        ctrl.off('castControlDecodingError');
      } catch (_e8) {
      }
      try {
        await ctrl.release();
      } catch (_er) {
      }
    }
  }

  private bindSystemCastListeners(ctrl: avSession.AVCastController): void {
    const onErr = (tag: string, err: BusinessError): void => {
      const detail: string = formatCastErr(err);
      this.addLog('系统投播 ' + tag + ': ' + detail);
      if (this.protocol === 'system') {
        this.playing = false;
        const codeTag: string = err.code !== undefined ? (' (' + String(err.code) + ')') : '';
        this.statusText = '系统投播播放异常' + codeTag + '，可切换下方局域网 DLNA 重试';
        this.emit();
      }
    };
    try {
      ctrl.on('playbackStateChange', 'all', (st: avSession.AVPlaybackState) => {
        if (this.protocol !== 'system') {
          return;
        }
        let changed: boolean = false;
        if (st.state !== undefined) {
          const isPlay: boolean = st.state === avSession.PlaybackState.PLAYBACK_STATE_PLAY ||
            st.state === avSession.PlaybackState.PLAYBACK_STATE_BUFFERING;
          if (this.playing !== isPlay) {
            this.playing = isPlay;
            changed = true;
          }
          if (st.state === avSession.PlaybackState.PLAYBACK_STATE_PLAY &&
            this.statusText !== '正在投屏（华为系统投播）') {
            this.statusText = '正在投屏（华为系统投播）';
            changed = true;
          } else if (st.state === avSession.PlaybackState.PLAYBACK_STATE_ERROR) {
            this.statusText = '系统投播播放失败，请检查 Wi-Fi 或切换局域网 DLNA';
            changed = true;
          }
        }
        if (st.position !== undefined && st.position.elapsedTime !== undefined && st.position.elapsedTime >= 0) {
          const posSec: number = Math.floor(st.position.elapsedTime / 1000);
          if (posSec !== this.positionSec) {
            this.positionSec = posSec;
            changed = true;
          }
        }
        if (st.volume !== undefined && st.volume >= 0) {
          const vol: number = Math.max(0, Math.min(100, Math.round(st.volume)));
          if (vol !== this.volume) {
            this.volume = vol;
            changed = true;
          }
        }
        if (st.extras !== undefined && st.extras['duration'] !== undefined) {
          const durMs: number = Number(st.extras['duration']);
          if (Number.isFinite(durMs) && durMs > 0) {
            const durSec: number = Math.floor(durMs / 1000);
            if (durSec !== this.durationSec) {
              this.durationSec = durSec;
              changed = true;
            }
          }
        }
        if (changed) {
          this.emit();
        }
      });
    } catch (_pe) {
    }
    try {
      ctrl.on('seekDone', (positionMs: number) => {
        if (this.protocol === 'system' && Number.isFinite(positionMs) && positionMs >= 0) {
          this.positionSec = Math.floor(positionMs / 1000);
          this.emit();
        }
      });
    } catch (_se) {
    }
    try {
      ctrl.on('endOfStream', () => {
        if (this.protocol === 'system') {
          this.playing = false;
          this.statusText = '远端视频已播放完毕';
          this.emit();
        }
      });
    } catch (_ee) {
    }
    try {
      ctrl.on('error', (err: BusinessError) => { onErr('error', err); });
    } catch (_e1) {
    }
    try {
      ctrl.on('castControlGenericError', (err: BusinessError) => { onErr('genericError', err); });
    } catch (_e2) {
    }
    try {
      ctrl.on('castControlIoError', (err: BusinessError) => { onErr('ioError', err); });
    } catch (_e3) {
    }
    try {
      ctrl.on('castControlParsingError', (err: BusinessError) => { onErr('parsingError', err); });
    } catch (_e4) {
    }
    try {
      ctrl.on('castControlDecodingError', (err: BusinessError) => { onErr('decodingError', err); });
    } catch (_e5) {
    }
  }

  async scanDevices(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    if (lanIp === '') {
      this.statusText = '未检测到 Wi-Fi 局域网，请确认手机已连接 Wi-Fi';
    } else {
      this.statusText = '正在搜索同一 Wi-Fi 下的电视设备...';
    }
    this.addLog('开始扫描局域网投屏设备，本机 Wi-Fi IP=' + (lanIp !== '' ? lanIp : '<未连接Wi-Fi>'));
    this.emit();

    const foundMap: Map<string, CastDevice> = new Map<string, CastDevice>();
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id.startsWith('manual_')) {
        foundMap.set(this.devices[i].id, this.devices[i]);
      }
    }

    await DlnaCastClient.discoverDevices(
      2800,
      (dev: CastDevice) => {
        if (!foundMap.has(dev.id)) {
          foundMap.set(dev.id, dev);
          const list: CastDevice[] = [];
          foundMap.forEach((d: CastDevice) => { list.push(d); });
          list.sort((a: CastDevice, b: CastDevice) => (b.isBiliTv ? 1 : 0) - (a.isBiliTv ? 1 : 0));
          this.devices = list;
          this.emit();
        }
      },
      (m: string) => { this.addLog(m); }
    );

    this.scanning = false;
    if (this.protocol === 'none') {
      this.statusText = this.devices.length > 0
        ? ('已发现 ' + this.devices.length + ' 台设备')
        : (lanIp === ''
          ? '未检测到 Wi-Fi 连接，请连接与电视同一 Wi-Fi 后重试'
          : '未发现局域网设备，可确认同一 Wi-Fi 或手动输入电视 IP');
    }
    this.emit();
  }

  /** 路由隔离或未收到组播时，允许直接填写电视 IP（支持 ip、ip:port 或完整 XML 地址）并发快速探测 */
  async addManualDevice(rawInput: string): Promise<boolean> {
    const trimmed: string = rawInput.trim();
    if (trimmed === '') {
      return false;
    }
    this.addLog('手动探测电视地址: ' + trimmed);

    if (/^https?:\/\/[^\/]+\/.+/i.test(trimmed)) {
      const directDev: CastDevice | null = await DlnaCastClient.fetchDeviceDescription(
        trimmed,
        '',
        (m: string) => { this.addLog(m); },
        false
      );
      if (directDev !== null) {
        this.mergeDevice(directDev);
        this.statusText = '已探测到设备: ' + directDev.name;
        this.emit();
        return true;
      }
    }

    const hostPort: string = trimmed.replace(/^https?:\/\//i, '').replace(/\/.*$/, '');
    if (hostPort === '') {
      return false;
    }
    const colonIdx: number = hostPort.lastIndexOf(':');
    const ip: string = colonIdx > 0 ? hostPort.substring(0, colonIdx) : hostPort;
    const customPort: string = colonIdx > 0 ? hostPort.substring(colonIdx + 1) : '';
    if (ip === '') {
      return false;
    }

    const probes: string[] = [];
    if (customPort !== '' && /^\d+$/.test(customPort)) {
      probes.push('http://' + ip + ':' + customPort + '/description.xml');
      probes.push('http://' + ip + ':' + customPort + '/rootDesc.xml');
      probes.push('http://' + ip + ':' + customPort + '/dlna/renderdevice.xml');
      probes.push('http://' + ip + ':' + customPort + '/MediaRenderer.xml');
      probes.push('http://' + ip + ':' + customPort + '/dmr.xml');
      probes.push('http://' + ip + ':' + customPort + '/');
    }
    const defaults: string[] = [
      'http://' + ip + ':9958/description.xml',
      'http://' + ip + ':49152/description.xml',
      'http://' + ip + ':49152/dlna/renderdevice.xml',
      'http://' + ip + ':49153/description.xml',
      'http://' + ip + ':38400/description.xml',
      'http://' + ip + ':1536/description.xml',
      'http://' + ip + ':56789/description.xml',
      'http://' + ip + ':25826/description.xml',
      'http://' + ip + ':8200/rootDesc.xml',
      'http://' + ip + ':52323/dmr.xml',
      'http://' + ip + ':1800/description.xml'
    ];
    for (let i = 0; i < defaults.length; i++) {
      if (probes.indexOf(defaults[i]) < 0) {
        probes.push(defaults[i]);
      }
    }

    const probeResults: Array<CastDevice | null> = await Promise.all(
      probes.map((u: string) => DlnaCastClient.fetchDeviceDescription(u, '', (m: string) => { this.addLog(m); }, true))
    );
    for (let i = 0; i < probeResults.length; i++) {
      const dev: CastDevice | null = probeResults[i];
      if (dev !== null) {
        this.mergeDevice(dev);
        this.statusText = '已探测到设备: ' + dev.name;
        this.emit();
        return true;
      }
    }

    const manualPortNum: number = customPort !== '' && Number.isFinite(Number(customPort)) && Number(customPort) > 0
      ? Math.floor(Number(customPort))
      : 9958;
    const manualDev: CastDevice = {
      id: 'manual_' + ip,
      name: '电视 (' + ip + ')',
      host: ip,
      location: '',
      modelName: '手动添加 · 尝试云视听小电视直连',
      avTransportUrl: '',
      renderingControlUrl: '',
      isBiliTv: true,
      nvaPort: manualPortNum,
      serverHeader: ''
    };
    this.mergeDevice(manualDev);
    this.statusText = '未探测到标准 DLNA XML，已添加手动 IP 尝试小电视直连';
    this.emit();
    return true;
  }

  private mergeDevice(dev: CastDevice): void {
    const next: CastDevice[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].id === dev.id || (this.devices[i].host === dev.host && this.devices[i].avTransportUrl === dev.avTransportUrl)) {
        next.push(dev);
        replaced = true;
      } else {
        next.push(this.devices[i]);
      }
    }
    if (!replaced) {
      next.unshift(dev);
    }
    this.devices = next;
    this.emit();
  }

  private async resolveProxyUrl(req: CastMediaRequest): Promise<ResolvedCastStream> {
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    if (lanIp === '') {
      this.addLog('解析代理流失败：未检测到 Wi-Fi 局域网 IP');
      return {
        proxyUrl: '',
        isHls: false,
        sizeBytes: 0,
        errorMsg: '未检测到 Wi-Fi 局域网，请确认手机与电视在同一 Wi-Fi'
      };
    }

    if (req.isLive && req.roomId > 0) {
      const liveUrls: string[] = await BiliVideoApi.fetchLiveCastUrls(req.roomId, 150, true);
      if (liveUrls.length === 0 && req.fallbackDirectUrl !== '') {
        liveUrls.push(req.fallbackDirectUrl);
      }
      if (liveUrls.length === 0) {
        this.addLog('直播投屏：未能获取到可用直播流地址 roomId=' + String(req.roomId));
        return { proxyUrl: '', isHls: false, sizeBytes: 0, errorMsg: '未能获取直播流地址，请确认直播间已开播' };
      }
      const primary: string = liveUrls[0];
      const backups: string[] = liveUrls.slice(1);
      const isHls: boolean = primary.toLowerCase().indexOf('.m3u8') >= 0;
      const liveReferer: string = 'https://live.bilibili.com/' + String(req.roomId);
      const proxyUrl: string = await LanStreamProxy.shared().publishMediaUrl(
        primary,
        backups,
        isHls,
        liveReferer,
        'https://live.bilibili.com',
        true
      );
      if (proxyUrl === '') {
        const proxyErr: string = LanStreamProxy.shared().getLastError();
        this.addLog('直播代理流生成失败: ' + proxyErr);
        return { proxyUrl: '', isHls: isHls, sizeBytes: 0, errorMsg: proxyErr !== '' ? proxyErr : '本机投屏代理启动失败' };
      }
      this.addLog('已生成直播局域网代理流 (' + (isHls ? 'HLS' : 'FLV') + ', 备链=' + String(backups.length) + '): ' + proxyUrl);
      return { proxyUrl: proxyUrl, isHls: isHls, sizeBytes: 0, errorMsg: '' };
    }

    const vodMeta: CastStreamMeta = await BiliVideoApi.fetchCastPlayStream(
      req.bvid,
      req.cid,
      Math.min(Math.max(16, req.qn), 80),
      req.epId
    );
    const vodUrls: string[] = vodMeta.urls.slice();
    if (req.fallbackDirectUrl !== '' && vodUrls.indexOf(req.fallbackDirectUrl) < 0) {
      vodUrls.push(req.fallbackDirectUrl);
    }
    if (vodUrls.length === 0) {
      this.addLog('点播投屏：未能获取单流 MP4 地址 bvid=' + req.bvid + ' cid=' + String(req.cid) + ' epId=' + String(req.epId));
      return { proxyUrl: '', isHls: false, sizeBytes: 0, errorMsg: '未能获取可投屏视频流（部分大会员/版权视频需先登录）' };
    }
    const primary: string = vodUrls[0];
    const backups: string[] = vodUrls.slice(1);
    const proxyUrl: string = await LanStreamProxy.shared().publishMediaUrl(
      primary,
      backups,
      false,
      BILI_REFERER,
      '',
      false
    );
    if (proxyUrl === '') {
      const proxyErr: string = LanStreamProxy.shared().getLastError();
      this.addLog('点播代理流生成失败: ' + proxyErr);
      return { proxyUrl: '', isHls: false, sizeBytes: 0, errorMsg: proxyErr !== '' ? proxyErr : '本机投屏代理启动失败' };
    }
    this.addLog('已生成局域网防 403 代理流 (size=' + String(vodMeta.sizeBytes) + ', 备链=' + String(backups.length) + '): ' + proxyUrl);
    return { proxyUrl: proxyUrl, isHls: false, sizeBytes: vodMeta.sizeBytes, errorMsg: '' };
  }

  /** 向选定设备发起投屏（云视听小电视优先 NVA 哔哩必连 -> 自动回退 DLNA + 防 403 代理） */
  async castToDevice(dev: CastDevice, req: CastMediaRequest): Promise<boolean> {
    if (this.connectingDeviceId !== '') {
      return false;
    }
    this.connectingDeviceId = dev.id;
    this.statusText = '正在连接 ' + dev.name + '...';
    this.durationSec = req.durationSec;
    this.positionSec = req.startSec;
    this.danmakuOn = req.danmaku;
    this.emit();

    try {
      this.stopDlnaPositionPoll();

      if (dev.isBiliTv && !req.isLive && req.aid > 0) {
        const nvaRes: BiliNvaResult = await this.nvaClient.playVideo(
          dev.host,
          dev.nvaPort,
          {
            aid: req.aid,
            cid: req.cid,
            bvid: req.bvid,
            title: req.title,
            epId: req.epId,
            seasonId: req.seasonId,
            qn: req.qn,
            danmaku: req.danmaku,
            startSec: req.startSec
          },
          (m: string) => { this.addLog(m); }
        );
        if (nvaRes.ok) {
          this.activeDevice = dev;
          this.protocol = 'nva';
          this.playing = true;
          this.statusText = '正在投屏（云视听小电视 · 哔哩必连）';
          return true;
        }
        this.addLog('哔哩必连未就绪: ' + nvaRes.message);
      }

      if (dev.avTransportUrl !== '') {
        this.statusText = '正在获取视频流并启动局域网代理...';
        this.emit();
        const stream: ResolvedCastStream = await this.resolveProxyUrl(req);
        if (stream.proxyUrl === '') {
          this.statusText = stream.errorMsg !== '' ? stream.errorMsg : '未能获取可投屏视频流';
          return false;
        }
        this.statusText = '正在向 ' + dev.name + ' 发送播放指令...';
        this.emit();
        const ok: boolean = await DlnaCastClient.setMediaUriAndPlay(
          dev,
          stream.proxyUrl,
          req.title,
          (m: string) => { this.addLog(m); },
          stream.isHls,
          req.isLive ? 0 : req.durationSec,
          stream.sizeBytes
        );
        if (ok) {
          this.activeDevice = dev;
          this.protocol = 'dlna';
          this.playing = true;
          this.statusText = '正在投屏（DLNA · 局域网防 403 代理）';
          this.startDlnaPositionPoll();
          if (req.startSec > 5 && !req.isLive) {
            const targetDev: CastDevice = dev;
            const targetStart: number = req.startSec;
            setTimeout(() => {
              if (this.protocol === 'dlna' && this.activeDevice === targetDev) {
                void DlnaCastClient.seek(targetDev, targetStart, (m: string) => { this.addLog(m); });
              }
            }, 650);
          }
          return true;
        }
        this.statusText = '电视拒绝或未能启动播放，请确认电视处于同一 Wi-Fi 且支持 DLNA';
        return false;
      }

      this.statusText = '未检测到「' + dev.name + '」的 DLNA 服务，请先在电视端打开投屏接收应用';
      return false;
    } finally {
      this.connectingDeviceId = '';
      this.emit();
    }
  }

  /** 响应华为系统 AVCastPicker 选中的 Cast+ / 系统 DLNA 远端设备，自动推送防 403 局域网代理流 */
  async handleSystemOutputDeviceChange(
    session: avSession.AVSession | null,
    state: avSession.ConnectionState,
    device: avSession.OutputDeviceInfo,
    req: CastMediaRequest
  ): Promise<void> {
    if (session === null) {
      return;
    }
    this.systemSession = session;
    const devs = device.devices;
    const hasDev: boolean = devs !== undefined && devs.length > 0;
    const isRemote: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE;
    const isLocal: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_LOCAL;

    if (state === avSession.ConnectionState.STATE_CONNECTED && isRemote) {
      const remoteName: string = devs[0].deviceName !== '' ? devs[0].deviceName : '系统投播设备';
      const protoMask: number = devs[0].supportedProtocols !== undefined ? Number(devs[0].supportedProtocols) : 0;
      this.addLog('华为系统投播已连接远端设备: ' + remoteName + ' protocols=' + String(protoMask));
      this.statusText = '正在向「' + remoteName + '」推送视频流...';
      this.emit();
      try {
        await this.releaseSystemCastController();
        this.stopDlnaPositionPoll();
        const ctrl: avSession.AVCastController = await session.getAVCastController();
        this.systemCastCtrl = ctrl;
        this.bindSystemCastListeners(ctrl);

        const stream: ResolvedCastStream = await this.resolveProxyUrl(req);
        if (stream.proxyUrl === '') {
          this.statusText = '系统投播：' + (stream.errorMsg !== '' ? stream.errorMsg : '未获取到流地址');
          this.emit();
          return;
        }

        const baseAssetId: string = req.bvid !== ''
          ? req.bvid
          : (req.aid > 0 ? String(req.aid) : (req.roomId > 0 ? ('live_' + String(req.roomId)) : 'balabala_cast'));
        const seqTok: number = ++this.castItemSeq;
        const safeTitle: string = req.title !== '' ? req.title : 'BalaBala 视频';
        const cleanCover: string = Format.origImgUrl(req.cover);
        const durMs: number = req.isLive ? 0 : Math.max(0, Math.floor(req.durationSec * 1000));
        const rawStartMs: number = req.isLive ? 0 : Math.max(0, Math.floor(req.startSec * 1000));
        // 严格防 6611002（加载位置超过投播视频总进度）：未知时长或临近片尾时归零起播
        const safeStartMs: number = (durMs > 5000 && rawStartMs > 0 && rawStartMs < durMs - 3000) ? rawStartMs : 0;
        const buildItem = (withCover: boolean, idSuffix: string, itemSeq: number): avSession.AVQueueItem => {
          const desc: avSession.AVMediaDescription = {
            assetId: baseAssetId + '_' + String(itemSeq) + idSuffix,
            title: safeTitle,
            subtitle: req.isLive ? '直播' : '视频',
            appName: 'BalaBala',
            mediaUri: stream.proxyUrl,
            mediaType: 'VIDEO',
            duration: durMs,
            startPosition: safeStartMs
          };
          if (stream.sizeBytes > 0) {
            desc.mediaSize = stream.sizeBytes;
          }
          if (withCover && cleanCover !== '' && /^https?:\/\//i.test(cleanCover)) {
            desc.mediaImage = cleanCover;
            desc.albumCoverUri = cleanCover;
          }
          return { itemId: itemSeq, description: desc };
        };

        let item: avSession.AVQueueItem = buildItem(true, '', seqTok);
        this.addLog('系统 AVCastController prepare/start: ' + stream.proxyUrl + ' durMs=' + String(durMs) + ' startMs=' + String(safeStartMs));
        try {
          await ctrl.prepare(item);
          await ctrl.start(item);
        } catch (prepErr) {
          // 部分远端设备拉取 B 站防盗链封面图失败导致 prepare 异常，降级移除封面重试一次
          if (cleanCover !== '') {
            this.addLog('系统投播含封面 prepare 失败，去封面重试: ' + formatCastErr(prepErr));
            item = buildItem(false, '_nc', ++this.castItemSeq);
            await ctrl.prepare(item);
            await ctrl.start(item);
          } else {
            throw prepErr as Error;
          }
        }
        this.activeDevice = {
          id: 'sys_cast',
          name: remoteName,
          host: '',
          location: '',
          modelName: '华为系统投播 (Cast+ / DLNA)',
          avTransportUrl: '',
          renderingControlUrl: '',
          isBiliTv: false,
          nvaPort: 0,
          serverHeader: ''
        };
        this.protocol = 'system';
        this.playing = true;
        this.durationSec = req.durationSec;
        this.positionSec = req.startSec;
        this.statusText = '正在投屏（华为系统投播）';
        this.emit();
      } catch (e) {
        const detail: string = formatCastErr(e);
        this.addLog('系统 AVCastController 推流失败: ' + detail);
        this.statusText = '系统投播启动失败（' + detail + '）';
        this.emit();
      }
    } else if ((state === avSession.ConnectionState.STATE_DISCONNECTED || isLocal) && this.protocol === 'system') {
      this.addLog('华为系统投播已断开或切回本机');
      await this.releaseSystemCastController();
      this.activeDevice = null;
      this.protocol = 'none';
      this.playing = false;
      this.statusText = '已断开系统投播';
      this.emit();
    }
  }

  async togglePlayPause(): Promise<void> {
    if (this.protocol === 'none') {
      return;
    }
    const nextPlay: boolean = !this.playing;
    if (this.protocol === 'nva') {
      await this.nvaClient.sendControl(nextPlay ? 'Resume' : 'Pause', undefined, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'dlna' && this.activeDevice !== null) {
      if (nextPlay) {
        await DlnaCastClient.play(this.activeDevice, (m: string) => { this.addLog(m); });
      } else {
        await DlnaCastClient.pause(this.activeDevice, (m: string) => { this.addLog(m); });
      }
    } else if (this.protocol === 'system' && this.systemCastCtrl !== null) {
      try {
        await this.systemCastCtrl.sendControlCommand({
          command: nextPlay ? 'play' : 'pause'
        });
      } catch (e) {
        this.addLog('系统投播 play/pause 异常: ' + formatCastErr(e));
      }
    }
    this.playing = nextPlay;
    this.emit();
  }

  async seekToSec(sec: number): Promise<void> {
    const safe: number = Math.max(0, Math.floor(sec));
    this.positionSec = safe;
    this.emit();
    if (this.protocol === 'nva') {
      await this.nvaClient.sendControl('Seek', { 'playPos': safe * 1000 }, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'dlna' && this.activeDevice !== null) {
      await DlnaCastClient.seek(this.activeDevice, safe, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'system' && this.systemCastCtrl !== null) {
      try {
        await this.systemCastCtrl.sendControlCommand({ command: 'seek', parameter: safe * 1000 });
      } catch (e) {
        this.addLog('系统投播 seek 异常: ' + formatCastErr(e));
      }
    }
  }

  async adjustVolume(delta: number): Promise<void> {
    const nextVol: number = Math.max(0, Math.min(100, this.volume + delta));
    this.volume = nextVol;
    this.emit();
    if (this.protocol === 'dlna' && this.activeDevice !== null) {
      await DlnaCastClient.setVolume(this.activeDevice, nextVol, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'nva') {
      await this.nvaClient.sendControl('Volume', { 'volume': nextVol }, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'system' && this.systemCastCtrl !== null) {
      try {
        await this.systemCastCtrl.sendControlCommand({ command: 'setVolume', parameter: nextVol });
      } catch (e) {
        this.addLog('系统投播 setVolume 异常: ' + formatCastErr(e));
      }
    }
  }

  async toggleTvDanmaku(): Promise<void> {
    if (this.protocol !== 'nva') {
      return;
    }
    this.danmakuOn = !this.danmakuOn;
    this.emit();
    await this.nvaClient.sendControl('Danmaku', { 'danmaku': this.danmakuOn ? 1 : 0 }, (m: string) => { this.addLog(m); });
  }

  async refreshPosition(): Promise<void> {
    if (this.protocol === 'dlna' && this.activeDevice !== null) {
      const info: DlnaPositionInfo | null = await DlnaCastClient.getPositionInfo(
        this.activeDevice,
        (m: string) => { this.addLog(m); }
      );
      if (info !== null) {
        if (info.trackDurationSec > 0) {
          this.durationSec = info.trackDurationSec;
        }
        this.positionSec = info.relTimeSec;
        this.emit();
      }
    }
  }

  async stopCasting(): Promise<void> {
    this.stopDlnaPositionPoll();
    if (this.protocol === 'nva') {
      await this.nvaClient.sendControl('Stop', undefined, (m: string) => { this.addLog(m); });
      await this.nvaClient.disconnect();
    } else if (this.protocol === 'dlna' && this.activeDevice !== null) {
      await DlnaCastClient.stop(this.activeDevice, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'system') {
      if (this.systemCastCtrl !== null) {
        try {
          await this.systemCastCtrl.sendControlCommand({ command: 'stop' });
        } catch (_e) {
        }
        await this.releaseSystemCastController();
      }
      if (this.systemSession !== null) {
        try {
          await this.systemSession.stopCasting();
        } catch (_se) {
        }
      }
    }
    this.activeDevice = null;
    this.protocol = 'none';
    this.playing = false;
    this.statusText = '已结束投屏';
    this.emit();
  }
}
