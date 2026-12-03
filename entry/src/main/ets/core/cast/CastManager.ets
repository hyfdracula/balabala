import { avSession } from '@kit.AVSessionKit';
import { BiliVideoApi } from '../api/BiliVideoApi';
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

/**
 * 统一电视投屏调度引擎：
 * 1. 华为系统投播（Cast+ / 智慧屏 / 系统 DLNA）通过 AVSession + AVCastController 注入本机局域网防 403 代理流；
 * 2. 局域网 UPnP/DLNA 电视自动 SSDP 发现 + 本机防 403 Range 代理直推 + 完整遥控（播放/暂停/进度/音量）；
 * 3. B 站电视端「云视听小电视」自动识别（/bilibili/NirvanaControl），优先走 NVA/1.0 哔哩必连推 aid/cid/弹幕，
 *    若握手失败则自动回退 DLNA + 防 403 代理，绝不让用户卡死。
 */
export class CastManager {
  private static inst: CastManager | null = null;
  private devices: CastDevice[] = [];
  private activeDevice: CastDevice | null = null;
  private systemCastCtrl: avSession.AVCastController | null = null;
  private nvaClient: BiliNvaCastClient = new BiliNvaCastClient();
  private scanning: boolean = false;
  private protocol: string = 'none';
  private playing: boolean = false;
  private positionSec: number = 0;
  private durationSec: number = 0;
  private volume: number = 50;
  private danmakuOn: boolean = true;
  private statusText: string = '';
  private logs: string[] = [];
  private listeners: Array<(snap: CastStateSnapshot) => void> = [];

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
    if (this.logs.length > 80) {
      this.logs.splice(0, this.logs.length - 80);
    }
  }

  getDiagnosticLogs(): string {
    return this.logs.join('\n');
  }

  snapshot(): CastStateSnapshot {
    return {
      scanning: this.scanning,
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

  async scanDevices(): Promise<void> {
    if (this.scanning) {
      return;
    }
    this.scanning = true;
    this.statusText = '正在搜索同一 Wi-Fi 下的电视设备...';
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    this.addLog('开始扫描局域网投屏设备，本机 IP=' + (lanIp !== '' ? lanIp : '<未连接Wi-Fi>'));
    this.emit();

    const foundMap: Map<string, CastDevice> = new Map<string, CastDevice>();
    await DlnaCastClient.discoverDevices(
      2600,
      (dev: CastDevice) => {
        if (!foundMap.has(dev.id)) {
          foundMap.set(dev.id, dev);
          const list: CastDevice[] = [];
          foundMap.forEach((d: CastDevice) => { list.push(d); });
          // 云视听小电视置顶显示
          list.sort((a: CastDevice, b: CastDevice) => (b.isBiliTv ? 1 : 0) - (a.isBiliTv ? 1 : 0));
          this.devices = list;
          this.emit();
        }
      },
      (m: string) => { this.addLog(m); }
    );

    this.scanning = false;
    this.statusText = this.devices.length > 0
      ? ('已发现 ' + this.devices.length + ' 台设备')
      : '未发现局域网设备，可确认同一 Wi-Fi 或手动输入电视 IP';
    this.emit();
  }

  /** 路由隔离或未收到组播时，允许直接填写电视 IP 添加设备（支持小电视 9958 直连与常见 DLNA 端口） */
  async addManualDevice(rawIp: string): Promise<boolean> {
    const ip: string = rawIp.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '');
    if (ip === '') {
      return false;
    }
    this.addLog('手动探测电视 IP: ' + ip);
    // 尝试常见 UPnP 描述路径（含云视听小电视常用端口）
    const probes: string[] = [
      'http://' + ip + ':9958/description.xml',
      'http://' + ip + ':49152/description.xml',
      'http://' + ip + ':8200/rootDesc.xml',
      'http://' + ip + ':38400/description.xml',
      'http://' + ip + ':1800/description.xml'
    ];
    for (let i = 0; i < probes.length; i++) {
      const dev: CastDevice | null = await DlnaCastClient.fetchDeviceDescription(
        probes[i],
        '',
        (m: string) => { this.addLog(m); }
      );
      if (dev !== null) {
        this.mergeDevice(dev);
        return true;
      }
    }
    // 即使未查到 XML，也创建一个「云视听小电视 (手动 IP)」条目供直接尝试 NVA 9958 投屏
    const manualDev: CastDevice = {
      id: 'manual_' + ip,
      name: '电视 (' + ip + ')',
      host: ip,
      location: '',
      modelName: '手动添加 · 优先尝试云视听小电视',
      avTransportUrl: '',
      renderingControlUrl: '',
      isBiliTv: true,
      nvaPort: 9958,
      serverHeader: ''
    };
    this.mergeDevice(manualDev);
    return true;
  }

  private mergeDevice(dev: CastDevice): void {
    const next: CastDevice[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < this.devices.length; i++) {
      if (this.devices[i].host === dev.host && this.devices[i].id === dev.id) {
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

  private async resolveProxyUrl(req: CastMediaRequest): Promise<string> {
    let rawUrl: string = req.fallbackDirectUrl;
    if (req.isLive && req.roomId > 0) {
      if (rawUrl === '') {
        rawUrl = await BiliVideoApi.fetchLivePlayUrl(req.roomId, 150, true);
      }
      if (rawUrl === '') {
        return '';
      }
      return await LanStreamProxy.shared().publishMediaUrl(rawUrl, [], rawUrl.indexOf('.m3u8') >= 0);
    }
    // 标准 DLNA 电视不兼容双轨 DASH，优先拉取单流 MP4 直链再经本机局域网代理加 Referer 防 403
    if (rawUrl === '' && req.bvid !== '' && req.cid > 0) {
      rawUrl = await BiliVideoApi.fetchDirectMp4Url(req.bvid, req.cid, Math.min(req.qn, 80));
    }
    if (rawUrl === '') {
      return '';
    }
    const proxyUrl: string = await LanStreamProxy.shared().publishMediaUrl(rawUrl, [], false);
    this.addLog('已生成局域网防 403 代理流: ' + (proxyUrl !== '' ? proxyUrl : '<无局域网IP>'));
    return proxyUrl !== '' ? proxyUrl : rawUrl;
  }

  /** 向选定设备发起投屏（云视听小电视优先 NVA 哔哩必连 -> 自动回退 DLNA + 防 403 代理） */
  async castToDevice(dev: CastDevice, req: CastMediaRequest): Promise<boolean> {
    this.statusText = '正在连接 ' + dev.name + '...';
    this.durationSec = req.durationSec;
    this.positionSec = req.startSec;
    this.danmakuOn = req.danmaku;
    this.emit();

    // 1. 若检测到云视听小电视且非直播，优先尝试 NVA/1.0 哔哩必连协议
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
        this.emit();
        return true;
      }
      this.addLog('哔哩必连未就绪: ' + nvaRes.message);
    }

    // 2. 标准 DLNA + 本机防 403 Range 代理推送
    if (dev.avTransportUrl !== '') {
      const proxyUrl: string = await this.resolveProxyUrl(req);
      if (proxyUrl === '') {
        this.statusText = '未能获取可投屏视频流（请确认已连接 Wi-Fi）';
        this.emit();
        return false;
      }
      const ok: boolean = await DlnaCastClient.setMediaUriAndPlay(
        dev,
        proxyUrl,
        req.title,
        (m: string) => { this.addLog(m); }
      );
      if (ok) {
        this.activeDevice = dev;
        this.protocol = 'dlna';
        this.playing = true;
        this.statusText = '正在投屏（DLNA · 局域网防 403 代理）';
        if (req.startSec > 5 && !req.isLive) {
          void DlnaCastClient.seek(dev, req.startSec, (m: string) => { this.addLog(m); });
        }
        this.emit();
        return true;
      }
    }

    this.statusText = '连接「' + dev.name + '」失败，可复制诊断日志排查';
    this.emit();
    return false;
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
    const devs = device.devices;
    const isRemote: boolean = devs !== undefined && devs.length > 0 &&
      devs[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE;
    if (state === avSession.ConnectionState.STATE_CONNECTED && isRemote) {
      const remoteName: string = devs[0].deviceName !== '' ? devs[0].deviceName : '系统投播设备';
      this.addLog('华为系统 Cast+ 已连接远端设备: ' + remoteName);
      try {
        const ctrl: avSession.AVCastController = await session.getAVCastController();
        this.systemCastCtrl = ctrl;
        const proxyUrl: string = await this.resolveProxyUrl(req);
        if (proxyUrl === '') {
          this.statusText = '系统投播：未获取到流地址';
          this.emit();
          return;
        }
        const item: avSession.AVQueueItem = {
          itemId: 1,
          description: {
            assetId: req.bvid !== '' ? req.bvid : String(req.aid),
            title: req.title,
            mediaUri: proxyUrl,
            mediaType: 'VIDEO',
            mediaImage: req.cover,
            duration: Math.max(0, req.durationSec * 1000),
            startPosition: Math.max(0, req.startSec * 1000)
          }
        };
        await ctrl.prepare(item);
        await ctrl.start(item);
        this.activeDevice = {
          id: 'sys_cast',
          name: remoteName,
          host: '',
          location: '',
          modelName: '华为 Cast+ / 系统投播',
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
        this.statusText = '正在投屏（华为 Cast+）';
        this.emit();
      } catch (e) {
        this.addLog('系统 AVCastController 推流失败: ' + String(e));
        this.statusText = '系统投播推流失败';
        this.emit();
      }
    } else if (state === avSession.ConnectionState.STATE_DISCONNECTED && this.protocol === 'system') {
      this.systemCastCtrl = null;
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
      } catch (_e) {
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
      } catch (_e) {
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
      } catch (_e) {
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
    if (this.protocol === 'nva') {
      await this.nvaClient.sendControl('Stop', undefined, (m: string) => { this.addLog(m); });
      await this.nvaClient.disconnect();
    } else if (this.protocol === 'dlna' && this.activeDevice !== null) {
      await DlnaCastClient.stop(this.activeDevice, (m: string) => { this.addLog(m); });
    } else if (this.protocol === 'system' && this.systemCastCtrl !== null) {
      try {
        await this.systemCastCtrl.sendControlCommand({ command: 'stop' });
      } catch (_e) {
      }
      this.systemCastCtrl = null;
    }
    this.activeDevice = null;
    this.protocol = 'none';
    this.playing = false;
    this.statusText = '已结束投屏';
    this.emit();
  }
}
