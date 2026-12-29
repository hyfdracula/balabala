import { connection } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { data, radio } from '@kit.TelephonyKit';
import { AppCtx } from '../../common/AppCtx';
import { PrefsStore } from '../storage/PrefsStore';

export type CompactNetworkKind = 'wifi' | 'cellular' | 'ethernet' | 'vpn' | 'bluetooth' | 'other' | 'none';

export interface CompactNetworkStatus {
  kind: CompactNetworkKind;
  label: string;
  connected: boolean;
}

export interface CdnNodeSpec {
  id: string;
  label: string;
  host: string;
  desc: string;
}

export interface CdnSpeedResult {
  nodeId: string;
  ok: boolean;
  rttMs: number;
  kbps: number;
  statusText: string;
}

export interface OperatorWallInfo {
  ok: boolean;
  operator: string;
  operatorLabel: string;
  isFreeFlowCarrier: boolean;
  regionText: string;
}

export const CDN_PRESET_NODES: CdnNodeSpec[] = [
  { id: 'auto', label: '自动智能调度', host: '', desc: '规避限速 PCDN/MCDN，优先国内官方 UPOS 节点' },
  { id: 'tf_hw', label: '免流华为云 (upos-tf-all-hw)', host: 'upos-tf-all-hw.bilivideo.com', desc: 'B 站官方免流专用华为云节点，定向流量卡推荐' },
  { id: 'tf_tx', label: '免流腾讯云 (upos-tf-all-tx)', host: 'upos-tf-all-tx.bilivideo.com', desc: 'B 站官方免流专用腾讯云节点，定向流量卡推荐' },
  { id: 'ali', label: '阿里云 (mirrorali)', host: 'upos-sz-mirrorali.bilivideo.com', desc: '阿里云华南加速节点，高峰期稳定' },
  { id: 'tx', label: '腾讯云 (mirrorcos)', host: 'upos-sz-mirrorcos.bilivideo.com', desc: '腾讯云 COS 节点，覆盖均衡' },
  { id: 'hw', label: '华为云 (mirrorhw)', host: 'upos-sz-mirrorhw.bilivideo.com', desc: '华为云加速节点，电信联通友好' },
  { id: 'bd', label: '百度云 (mirrorbd)', host: 'upos-sz-mirrorbd.bilivideo.com', desc: '百度云节点，北方宽带友好' },
  { id: 'akamai', label: '海外 Akamai', host: 'upos-hz-mirrorakam.akamaized.net', desc: '海外/跨境线路首选节点（不走国内免流）' },
  { id: 'mcdn', label: 'MCDN 原始节点', host: '', desc: '保留 B 站原始返回线路（常含 PCDN，易限速且多数套餐不免流）' },
  { id: 'custom', label: '自定义 CDN 域名', host: '', desc: '填写任意自选 upos / 镜像 CDN 主机名' }
];

/**
 * 网络环境识别、CDN 线路调度、节点测速与本地缓存空间统计工具（对齐 PiliNara cdn_node_store）。
 */
export class NetUtil {
  private static badHostUntil: Map<string, number> = new Map<string, number>();
  private static readonly BAD_HOST_TTL_MS: number = 180 * 1000;
  private static slowHostUntil: Map<string, number> = new Map<string, number>();
  private static readonly SLOW_HOST_TTL_MS: number = 120 * 1000;
  private static readonly DIRECT_TRAFFIC_TF_HOSTS: string[] = [
    'upos-tf-all-hw.bilivideo.com',
    'upos-tf-all-tx.bilivideo.com'
  ];
  private static readonly DIRECT_TRAFFIC_PROXY_HOST: string = 'proxy-tf-all-ws.bilivideo.com';
  private static readonly DOMESTIC_CLOUD_MIRROR_HOSTS: string[] = [
    'upos-sz-mirrorcos.bilivideo.com',
    'upos-sz-mirrorhw.bilivideo.com',
    'upos-sz-mirrorbd.bilivideo.com',
    'upos-sz-mirrorali.bilivideo.com'
  ];
  private static lastFastHost: string = '';
  private static lastFastHostAt: number = 0;
  private static readonly FAST_HOST_TTL_MS: number = 10 * 60 * 1000;
  private static cacheClearHooks: Array<() => void> = [];

  static registerCacheClearHook(hook: () => void): void {
    if (NetUtil.cacheClearHooks.indexOf(hook) < 0) {
      NetUtil.cacheClearHooks.push(hook);
    }
  }

  static extractHost(url: string): string {
    const m = url.match(/^https?:\/\/([^\/]+)/i);
    return m !== null && m.length > 1 ? m[1].toLowerCase() : '';
  }

  /** 将发生超时/403/5xx 的慢节点短期降权（5 分钟），避免后续视频反复命中坏节点 */
  static reportHostFailure(url: string): void {
    const host: string = NetUtil.extractHost(url);
    if (host === '' || host.startsWith('127.0.0.1')) {
      return;
    }
    NetUtil.badHostUntil.set(host, Date.now() + NetUtil.BAD_HOST_TTL_MS);
    if (NetUtil.lastFastHost === host) {
      NetUtil.lastFastHost = '';
      NetUtil.lastFastHostAt = 0;
    }
  }

  /** 将实测吞吐持续过低（不足以流畅播放 1080P）的限速节点短期软降权（90 秒），优先切换其他健康镜像且不阻断弱网兜底 */
  static reportHostSlow(url: string): void {
    const host: string = NetUtil.extractHost(url);
    if (host === '' || host.startsWith('127.0.0.1')) {
      return;
    }
    NetUtil.slowHostUntil.set(host, Date.now() + NetUtil.SLOW_HOST_TTL_MS);
    if (NetUtil.lastFastHost === host) {
      NetUtil.lastFastHost = '';
      NetUtil.lastFastHostAt = 0;
    }
  }

  /** 记录近期稳定秒开的国内 CDN 节点；仅在实测吞吐达标（updateFastAffinity=true）时才提升为热节点，防止限速节点被锁死 10 分钟 */
  static reportHostSuccess(url: string, updateFastAffinity: boolean = true): void {
    const host: string = NetUtil.extractHost(url);
    if (host === '' || host.startsWith('127.0.0.1')) {
      return;
    }
    NetUtil.badHostUntil.delete(host);
    if (updateFastAffinity) {
      NetUtil.slowHostUntil.delete(host);
      if (!NetUtil.isPcdnOrSlowHost(url) && !NetUtil.isOverseasOrSlowMirror(url)) {
        NetUtil.lastFastHost = host;
        NetUtil.lastFastHostAt = Date.now();
      }
    }
  }

  static isHostSlow(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    const until: number | undefined = NetUtil.slowHostUntil.get(host);
    if (until === undefined) {
      return false;
    }
    if (Date.now() >= until) {
      NetUtil.slowHostUntil.delete(host);
      return false;
    }
    return true;
  }

  static getPreferredFastHost(): string {
    if (NetUtil.lastFastHost === '') {
      return '';
    }
    if ((Date.now() - NetUtil.lastFastHostAt) > NetUtil.FAST_HOST_TTL_MS) {
      NetUtil.lastFastHost = '';
      NetUtil.lastFastHostAt = 0;
      return '';
    }
    return NetUtil.lastFastHost;
  }

  static isHostBlacklisted(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    const until: number | undefined = NetUtil.badHostUntil.get(host);
    if (until === undefined) {
      return false;
    }
    if (Date.now() >= until) {
      NetUtil.badHostUntil.delete(host);
      return false;
    }
    return true;
  }

  private static hasMcdnQuery(url: string): boolean {
    const low: string = url.toLowerCase();
    return low.indexOf('os=mcdn') >= 0 && /[?&]os=mcdn(?:&|$)/.test(low);
  }

  private static isPcdnOrSlowHost(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    if (host.indexOf('mcdn.bilivideo') >= 0 || host.indexOf('.mcdn.') >= 0 ||
      host.indexOf('pcdn') >= 0 || host.indexOf('szbdyd.com') >= 0 ||
      host.indexOf('mountaintoys.cn') >= 0 || host.indexOf('smtcdns.net') >= 0 ||
      host.indexOf('ppio.') >= 0 || host.indexOf('302ppio') >= 0) {
      return true;
    }
    // HTTP 302 跳转型 PCDN 调度域（如 upos-sz-302*.bilivideo.com）
    if (/^upos-[a-z0-9]+-302/i.test(host)) {
      return true;
    }
    // 裸 IPv4 / IPv6、xy...xy 家宽 PCDN、以及 bilivideo.cn 家宽/非标准端口节点（官方国内 upos 均为 .bilivideo.com）
    if (/^(?:\d+\.\d+\.\d+\.\d+|\[)/i.test(host)) {
      return true;
    }
    if (/^xy\d+x\d+/i.test(host)) {
      return true;
    }
    if (/\.bilivideo\.cn(?::\d+)?$/i.test(host) && host.indexOf('upos-') < 0) {
      return true;
    }
    return false;
  }

  /** 对外暴露统一 PCDN / 裸 IP / 非官方边缘主机判定（供点播、直播与定向免流复用） */
  static isPcdnUrl(url: string): boolean {
    return NetUtil.isPcdnOrSlowHost(url);
  }

  /** 是否为 B 站官方定向免流专用域名（upos-tf-*.bilivideo.com / proxy-tf-*.bilivideo.com） */
  static isFreeFlowTfHost(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '' || host.indexOf(':') >= 0) {
      return false;
    }
    return /^(?:upos|proxy)-tf-[a-z0-9-]+\.bilivideo\.com$/i.test(host);
  }

  /** 是否为国内三大运营商 B 站定向流量白名单内的官方域名（严格 *.bilivideo.com、标准端口、非 PCDN/海外） */
  static isDirectTrafficWhitelistHost(url: string): boolean {
    if (NetUtil.isPcdnOrSlowHost(url)) {
      return false;
    }
    const host: string = NetUtil.extractHost(url);
    if (host === '' || host.indexOf(':') >= 0 || !host.endsWith('.bilivideo.com')) {
      return false;
    }
    if (host.indexOf('mirroraliov') >= 0 || host.indexOf('mirrorcosov') >= 0 ||
      host.indexOf('mirrorhwov') >= 0 || host.indexOf('mirrorbdov') >= 0 ||
      host.indexOf('mirrorcf') >= 0 || host.indexOf('bstar') >= 0 ||
      host.startsWith('cn-hk-') || host.indexOf('ov-gotcha') >= 0 || host.indexOf('-ov.') >= 0) {
      return false;
    }
    return true;
  }

  private static isOverseasOrSlowMirror(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    if (host.indexOf('akamaized.net') >= 0 || host.indexOf('mirrorakam') >= 0 ||
      host.indexOf('bstar') >= 0 || host.startsWith('cn-hk-') ||
      host.indexOf('ov-gotcha') >= 0 || host.indexOf('-ov.') >= 0) {
      return true;
    }
    // B 站海外镜像节点（mirroraliov / mirrorcosov / mirrorhwov / mirrorbdov / mirrorcf）与跨境 estg 节点
    if (host.indexOf('mirroraliov') >= 0 || host.indexOf('mirrorcosov') >= 0 ||
      host.indexOf('mirrorhwov') >= 0 || host.indexOf('mirrorbdov') >= 0 ||
      host.indexOf('mirrorcf') >= 0 || host.indexOf('-estg') >= 0) {
      return true;
    }
    return false;
  }

  private static isOfficialUposHost(url: string): boolean {
    if (NetUtil.isPcdnOrSlowHost(url) || NetUtil.isOverseasOrSlowMirror(url) || NetUtil.isBcacheHost(url)) {
      return false;
    }
    const host: string = NetUtil.extractHost(url);
    if (NetUtil.isFreeFlowTfHost(url)) {
      return true;
    }
    if (NetUtil.hasMcdnQuery(url) && NetUtil.DOMESTIC_CLOUD_MIRROR_HOSTS.indexOf(host) < 0) {
      return false;
    }
    return host.indexOf('upos-') >= 0 || host.indexOf('mirror') >= 0;
  }

  private static isBcacheHost(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    // B 站 ISP 边缘 bcache 节点域名通常为 cn-<省市>-<运营商>-<编号>.bilivideo.com
    return host.indexOf('bcache') >= 0 || /^cn-[a-z0-9-]+\.bilivideo\.com(?::\d+)?$/i.test(host);
  }

  private static ensureHttpsUrl(url: string): string {
    if (url.startsWith('http://')) {
      return 'https://' + url.substring(7);
    }
    return url;
  }

  private static rewriteHostHttps(url: string, targetHost: string): string {
    return url.replace(/^https?:\/\/[^\/]+/i, 'https://' + targetHost);
  }

  private static isMcdnV1ResourceUrl(url: string): boolean {
    return /^https?:\/\/(?:(?:\d{1,3}\.){3}\d{1,3}|[^\/]+\.mcdn\.bilivideo\.(?:com|cn|net))(?::\d{1,5})?\/v\d+\/resource/i.test(url);
  }

  private static buildProxyTfUrl(rawUrl: string): string {
    return 'https://' + NetUtil.DIRECT_TRAFFIC_PROXY_HOST + '/?url=' + encodeURIComponent(rawUrl);
  }

  private static extractSzbdydSourceUrl(url: string): string {
    const low: string = url.toLowerCase();
    if (low.indexOf('szbdyd.com') < 0) {
      return '';
    }
    const m = url.match(/[?&]xy_usource=([^&]+)/i);
    if (m === null || m.length < 2 || m[1] === '') {
      return '';
    }
    try {
      const srcHost: string = decodeURIComponent(m[1]).trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '');
      if (srcHost !== '' && NetUtil.isDirectTrafficWhitelistHost('https://' + srcHost + '/')) {
        return NetUtil.rewriteHostHttps(url, srcHost);
      }
    } catch (_e) {
    }
    return '';
  }

  /** 从原始候选中挑选最安全的可改写 /upgcxcode/ 模板链接（严格排除 Akamai 独立签名与 MCDN /v1/resource/ 路径，优先标准 os=upos，其次带 upsig 的链接） */
  private static pickRewritableUpgcxSource(candidates: string[]): string {
    const isAkamaiSigned = (u: string): boolean => {
      const low: string = u.toLowerCase();
      return low.indexOf('akamaized.net') >= 0 || low.indexOf('hdnts=') >= 0;
    };
    const isRewritableUpgcxPath = (low: string): boolean => {
      return low.indexOf('/upgcxcode/') >= 0 && low.indexOf('/v1/resource/') < 0;
    };
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (!isAkamaiSigned(candidates[i]) && isRewritableUpgcxPath(lowC) &&
        (lowC.indexOf('os=upos') >= 0 || NetUtil.isOfficialUposHost(candidates[i]))) {
        return candidates[i];
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (!isAkamaiSigned(candidates[i]) && isRewritableUpgcxPath(lowC) && lowC.indexOf('upsig=') >= 0 &&
        !NetUtil.isPcdnOrSlowHost(candidates[i])) {
        return candidates[i];
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (!isAkamaiSigned(candidates[i]) && isRewritableUpgcxPath(lowC) && lowC.indexOf('upsig=') >= 0) {
        return candidates[i];
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (!isAkamaiSigned(candidates[i]) && isRewritableUpgcxPath(lowC)) {
        return candidates[i];
      }
    }
    return '';
  }

  /** 生成按健康度与近期热节点亲和排序的 B 站官方免流专用节点（upos-tf-all-hw / upos-tf-all-tx） */
  private static appendHealthyDirectTrafficTfMirrors(ordered: string[], sourceUrl: string, fastHost: string): void {
    if (sourceUrl === '') {
      return;
    }
    const tfHosts: string[] = NetUtil.DIRECT_TRAFFIC_TF_HOSTS.slice();
    if (fastHost !== '' && NetUtil.isFreeFlowTfHost('https://' + fastHost + '/')) {
      const pos: number = tfHosts.indexOf(fastHost);
      if (pos > 0) {
        tfHosts.splice(pos, 1);
        tfHosts.unshift(fastHost);
      } else if (pos < 0) {
        tfHosts.unshift(fastHost);
      }
    }
    for (let i = 0; i < tfHosts.length; i++) {
      const rewritten: string = NetUtil.rewriteHostHttps(sourceUrl, tfHosts[i]);
      if (!NetUtil.isHostBlacklisted(rewritten) && !NetUtil.isHostSlow(rewritten)) {
        NetUtil.pushUniqueUrl(ordered, rewritten);
      }
    }
  }

  /** 生成按健康度与近期热节点亲和排序的国内官方云镜像候选，供自动调度与指定云故障转移复用 */
  private static appendHealthyDomesticMirrors(ordered: string[], sourceUrl: string, fastHost: string): void {
    if (sourceUrl === '') {
      return;
    }
    const rescueHosts: string[] = NetUtil.DOMESTIC_CLOUD_MIRROR_HOSTS.slice();
    if (fastHost !== '' && !NetUtil.isPcdnOrSlowHost('https://' + fastHost + '/') &&
      !NetUtil.isOverseasOrSlowMirror('https://' + fastHost + '/') &&
      !NetUtil.isBcacheHost('https://' + fastHost + '/') &&
      (fastHost.indexOf('upos-') >= 0 || fastHost.indexOf('mirror') >= 0)) {
      const pos: number = rescueHosts.indexOf(fastHost);
      if (pos > 0) {
        rescueHosts.splice(pos, 1);
        rescueHosts.unshift(fastHost);
      } else if (pos < 0) {
        rescueHosts.unshift(fastHost);
      }
    }
    for (let r = 0; r < rescueHosts.length; r++) {
      const rewritten: string = sourceUrl.replace(/https?:\/\/[^\/]+/, 'https://' + rescueHosts[r]);
      if (!NetUtil.isHostBlacklisted(rewritten) && !NetUtil.isHostSlow(rewritten)) {
        NetUtil.pushUniqueUrl(ordered, rewritten);
      }
    }
  }

  private static pushUniqueUrl(list: string[], url: string): void {
    if (url !== '' && list.indexOf(url) < 0) {
      list.push(url);
    }
  }

  /** 是否处于移动蜂窝数据网络（非 Wi-Fi） */
  static isCellular(): boolean {
    try {
      const net: connection.NetHandle = connection.getDefaultNetSync();
      if (net.netId === 0) {
        return false;
      }
      const cap: connection.NetCapabilities = connection.getNetCapabilitiesSync(net);
      const types: connection.NetBearType[] = cap.bearerTypes;
      let hasWifi: boolean = false;
      let hasCell: boolean = false;
      for (let i = 0; i < types.length; i++) {
        if (types[i] === connection.NetBearType.BEARER_WIFI ||
          types[i] === connection.NetBearType.BEARER_ETHERNET) {
          hasWifi = true;
        } else if (types[i] === connection.NetBearType.BEARER_CELLULAR) {
          hasCell = true;
        }
      }
      return hasCell && !hasWifi;
    } catch (_e) {
      return false;
    }
  }

  static isWifi(): boolean {
    return !NetUtil.isCellular();
  }

  /** 是否检测到系统 VPN / 代理通道（开启 VPN 时运营商网关无法识别 B 站域名 SNI，定向免流会失效） */
  static isVpnActive(): boolean {
    try {
      const defNet: connection.NetHandle = connection.getDefaultNetSync();
      if (defNet.netId !== 0) {
        const cap: connection.NetCapabilities = connection.getNetCapabilitiesSync(defNet);
        const types: connection.NetBearType[] = cap.bearerTypes;
        for (let i = 0; i < types.length; i++) {
          if (types[i] === connection.NetBearType.BEARER_VPN) {
            return true;
          }
        }
      }
      const allNets: connection.NetHandle[] = connection.getAllNetsSync();
      for (let n = 0; n < allNets.length; n++) {
        if (allNets[n].netId === 0 || allNets[n].netId === defNet.netId) {
          continue;
        }
        try {
          const cap2: connection.NetCapabilities = connection.getNetCapabilitiesSync(allNets[n]);
          const types2: connection.NetBearType[] = cap2.bearerTypes;
          for (let j = 0; j < types2.length; j++) {
            if (types2[j] === connection.NetBearType.BEARER_VPN) {
              return true;
            }
          }
        } catch (_e2) {
        }
      }
      return false;
    } catch (_e) {
      return false;
    }
  }

  /** 当前默认网络类型可读描述（供定向流量检测与状态提示使用） */
  static getNetworkKindLabel(): string {
    try {
      const net: connection.NetHandle = connection.getDefaultNetSync();
      if (net.netId === 0) {
        return '未联网';
      }
      const cap: connection.NetCapabilities = connection.getNetCapabilitiesSync(net);
      const types: connection.NetBearType[] = cap.bearerTypes;
      let hasWifi: boolean = false;
      let hasEth: boolean = false;
      let hasCell: boolean = false;
      let hasVpn: boolean = false;
      for (let i = 0; i < types.length; i++) {
        if (types[i] === connection.NetBearType.BEARER_WIFI) {
          hasWifi = true;
        } else if (types[i] === connection.NetBearType.BEARER_ETHERNET) {
          hasEth = true;
        } else if (types[i] === connection.NetBearType.BEARER_CELLULAR) {
          hasCell = true;
        } else if (types[i] === connection.NetBearType.BEARER_VPN) {
          hasVpn = true;
        }
      }
      if (hasVpn) {
        return hasCell ? '移动数据 + VPN' : (hasWifi ? 'Wi-Fi + VPN' : 'VPN / 代理');
      }
      if (hasWifi) {
        return 'Wi-Fi';
      }
      if (hasEth) {
        return '有线网络';
      }
      if (hasCell) {
        return '移动数据';
      }
      return '其他网络';
    } catch (_e) {
      return '未知网络';
    }
  }

  /** 解析蜂窝移动网络制式简称（5G / 4G / 3G / 2G，识别失败或无蜂窝能力时回退「移动数据」） */
  private static resolveCellularGenerationLabel(): string {
    if (!canIUse('SystemCapability.Telephony.CoreService')) {
      return '移动数据';
    }
    let slotId: number = 0;
    try {
      if (canIUse('SystemCapability.Telephony.CellularData')) {
        const defSlot: number = data.getDefaultCellularDataSlotIdSync();
        if (defSlot >= 0) {
          slotId = defSlot;
        }
      }
    } catch (_se) {
    }
    let fallbackSigLabel: string = '';
    try {
      const sigs: Array<radio.SignalInformation> = radio.getSignalInformationSync(slotId);
      for (let i = 0; i < sigs.length; i++) {
        const st: radio.NetworkType = sigs[i].signalType;
        if (st === radio.NetworkType.NETWORK_TYPE_NR) {
          return '5G';
        }
        if (st === radio.NetworkType.NETWORK_TYPE_LTE) {
          fallbackSigLabel = '4G';
        } else if ((st === radio.NetworkType.NETWORK_TYPE_WCDMA || st === radio.NetworkType.NETWORK_TYPE_TDSCDMA) &&
          fallbackSigLabel === '') {
          fallbackSigLabel = '3G';
        } else if ((st === radio.NetworkType.NETWORK_TYPE_GSM || st === radio.NetworkType.NETWORK_TYPE_CDMA) &&
          fallbackSigLabel === '') {
          fallbackSigLabel = '2G';
        }
      }
    } catch (_sge) {
    }
    try {
      const tech: radio.NetworkRadioTech = radio.getRadioTechSync(slotId);
      const rat: radio.RadioTechnology = tech.psRadioTech !== radio.RadioTechnology.RADIO_TECHNOLOGY_UNKNOWN
        ? tech.psRadioTech
        : tech.csRadioTech;
      if (rat === radio.RadioTechnology.RADIO_TECHNOLOGY_NR) {
        return '5G';
      }
      if (rat === radio.RadioTechnology.RADIO_TECHNOLOGY_LTE ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_LTE_CA) {
        return '4G';
      }
      if (rat === radio.RadioTechnology.RADIO_TECHNOLOGY_WCDMA ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_HSPA ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_HSPAP ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_TD_SCDMA ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_EVDO ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_EHRPD) {
        return '3G';
      }
      if (rat === radio.RadioTechnology.RADIO_TECHNOLOGY_GSM ||
        rat === radio.RadioTechnology.RADIO_TECHNOLOGY_1XRTT) {
        return '2G';
      }
    } catch (_te) {
    }
    return fallbackSigLabel !== '' ? fallbackSigLabel : '移动数据';
  }

  /** 全屏状态胶囊用的精简网络状态（Wi-Fi / 5G / 4G / 移动数据 / 有线 / VPN / 无网络） */
  static getCompactNetworkStatus(): CompactNetworkStatus {
    try {
      const net: connection.NetHandle = connection.getDefaultNetSync();
      if (net.netId === 0) {
        return { kind: 'none', label: '无网络', connected: false };
      }
      const cap: connection.NetCapabilities = connection.getNetCapabilitiesSync(net);
      const types: connection.NetBearType[] = cap.bearerTypes;
      let hasWifi: boolean = false;
      let hasEth: boolean = false;
      let hasCell: boolean = false;
      let hasBt: boolean = false;
      let hasVpn: boolean = false;
      for (let i = 0; i < types.length; i++) {
        if (types[i] === connection.NetBearType.BEARER_WIFI) {
          hasWifi = true;
        } else if (types[i] === connection.NetBearType.BEARER_ETHERNET) {
          hasEth = true;
        } else if (types[i] === connection.NetBearType.BEARER_CELLULAR) {
          hasCell = true;
        } else if (types[i] === connection.NetBearType.BEARER_BLUETOOTH) {
          hasBt = true;
        } else if (types[i] === connection.NetBearType.BEARER_VPN) {
          hasVpn = true;
        }
      }
      if (hasWifi) {
        return { kind: 'wifi', label: 'Wi-Fi', connected: true };
      }
      if (hasEth) {
        return { kind: 'ethernet', label: '有线', connected: true };
      }
      if (hasCell) {
        return { kind: 'cellular', label: NetUtil.resolveCellularGenerationLabel(), connected: true };
      }
      if (hasBt) {
        return { kind: 'bluetooth', label: '蓝牙网', connected: true };
      }
      if (hasVpn) {
        return { kind: 'vpn', label: 'VPN', connected: true };
      }
      return { kind: 'other', label: '已联网', connected: true };
    } catch (_e) {
      return { kind: 'none', label: '无网络', connected: false };
    }
  }

  /**
   * 构造按质量与健康度降序排列的完整 CDN 候选列表（[首选, 备用1, 备用2, ...]）：
   * - 移动数据且开启「B站定向流量支持」时：严格拦截 PCDN / MCDN / 裸 IP / 海外 Akamai，
   *   优先 B 站官方免流专域（upos-tf-all-hw / upos-tf-all-tx）与国内官方 UPOS 节点（*.bilivideo.com），
   *   对 /v1/resource 特殊 MCDN 链自动包裹官方免流代理域（proxy-tf-all-ws.bilivideo.com），保留原链作最终兜底；
   * - auto 模式严格规避 PCDN / MCDN / 裸 IP / 非标准端口家宽节点 / 海外 Akamai 与近期失活节点，
   *   优先官方 upos 镜像，若全部候选均为慢速 PCDN 且路径为 /upgcxcode/，安全补充官方 upos 镜像并保留原链作最终兜底。
   */
  static buildOrderedCdnUrls(
    baseUrl: string,
    backupUrls: string[],
    cdnNode: string,
    directTraffic: boolean,
    customHostOverride?: string
  ): string[] {
    if (baseUrl === '') {
      return [];
    }
    const candidates: string[] = [baseUrl];
    for (let i = 0; i < backupUrls.length; i++) {
      NetUtil.pushUniqueUrl(candidates, backupUrls[i]);
    }
    const ordered: string[] = [];
    const fastHost: string = NetUtil.getPreferredFastHost();
    const upgcxSource: string = NetUtil.pickRewritableUpgcxSource(candidates);

    // B 站定向流量模式（仅蜂窝移动数据生效）：优先官方免流专域 (*.bilivideo.com) 并严格拦截 PCDN/海外节点
    if (directTraffic && NetUtil.isCellular()) {
      const domesticHostMap: Record<string, string> = {
        'tf_hw': 'upos-tf-all-hw.bilivideo.com',
        'tf_tx': 'upos-tf-all-tx.bilivideo.com',
        'ali': 'upos-sz-mirrorali.bilivideo.com',
        'tx': 'upos-sz-mirrorcos.bilivideo.com',
        'hw': 'upos-sz-mirrorhw.bilivideo.com',
        'bd': 'upos-sz-mirrorbd.bilivideo.com'
      };
      // 若用户显式指定了国内白名单官方云节点或合规自定义 *.bilivideo.com 域名，将其放在免流序列首位
      if (cdnNode === 'custom') {
        const rawCustom: string = customHostOverride !== undefined && customHostOverride.trim() !== ''
          ? customHostOverride
          : PrefsStore.settings().customCdnHost;
        const customHost: string = rawCustom.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '');
        if (customHost !== '' && upgcxSource !== '' &&
          NetUtil.isDirectTrafficWhitelistHost('https://' + customHost + '/')) {
          const rwCustom: string = NetUtil.rewriteHostHttps(upgcxSource, customHost);
          if (!NetUtil.isHostBlacklisted(rwCustom)) {
            NetUtil.pushUniqueUrl(ordered, rwCustom);
          }
        }
      } else {
        const chosenDomestic: string | undefined = domesticHostMap[cdnNode];
        if (chosenDomestic !== undefined && upgcxSource !== '') {
          const rwChosen: string = NetUtil.rewriteHostHttps(upgcxSource, chosenDomestic);
          if (!NetUtil.isHostBlacklisted(rwChosen)) {
            NetUtil.pushUniqueUrl(ordered, rwChosen);
          }
        }
      }

      // Tier 0: 原始候选中自带的健康官方 -tf- 免流域
      for (let i = 0; i < candidates.length; i++) {
        const u: string = NetUtil.ensureHttpsUrl(candidates[i]);
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) && NetUtil.isFreeFlowTfHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      // Tier 1: 官方免流专用节点（upos-tf-all-hw / upos-tf-all-tx）
      NetUtil.appendHealthyDirectTrafficTfMirrors(ordered, upgcxSource, fastHost);
      // Tier 2: 健康国内官方 UPOS 商业镜像（*.bilivideo.com）
      for (let i = 0; i < candidates.length; i++) {
        const u: string = NetUtil.ensureHttpsUrl(candidates[i]);
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) &&
          NetUtil.isOfficialUposHost(u) && NetUtil.isDirectTrafficWhitelistHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      NetUtil.appendHealthyDomesticMirrors(ordered, upgcxSource, fastHost);
      // Tier 3: 健康国内 B 站自建白名单域（cn-*.bilivideo.com / estg）与旧 szbdyd 回源白名单域
      for (let i = 0; i < candidates.length; i++) {
        const u: string = NetUtil.ensureHttpsUrl(candidates[i]);
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) && NetUtil.isDirectTrafficWhitelistHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        } else {
          const szSrc: string = NetUtil.extractSzbdydSourceUrl(candidates[i]);
          if (szSrc !== '' && !NetUtil.isHostBlacklisted(szSrc)) {
            NetUtil.pushUniqueUrl(ordered, szSrc);
          }
        }
      }
      // Tier 4: 若为仅含 /v1/resource 的不可换域 MCDN / 裸 IP 链，走官方免流代理域 proxy-tf-all-ws.bilivideo.com
      if (!NetUtil.isHostBlacklisted('https://' + NetUtil.DIRECT_TRAFFIC_PROXY_HOST + '/')) {
        for (let i = 0; i < candidates.length; i++) {
          if (NetUtil.isMcdnV1ResourceUrl(candidates[i])) {
            NetUtil.pushUniqueUrl(ordered, NetUtil.buildProxyTfUrl(candidates[i]));
          }
        }
      }
      // Tier 5: 补齐未黑名单的慢速白名单节点（仍优先留在 *.bilivideo.com 内）
      if (upgcxSource !== '') {
        for (let i = 0; i < NetUtil.DIRECT_TRAFFIC_TF_HOSTS.length; i++) {
          const rw: string = NetUtil.rewriteHostHttps(upgcxSource, NetUtil.DIRECT_TRAFFIC_TF_HOSTS[i]);
          if (!NetUtil.isHostBlacklisted(rw)) {
            NetUtil.pushUniqueUrl(ordered, rw);
          }
        }
      }
      for (let i = 0; i < candidates.length; i++) {
        const u: string = NetUtil.ensureHttpsUrl(candidates[i]);
        if (!NetUtil.isHostBlacklisted(u) && NetUtil.isDirectTrafficWhitelistHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      // Tier 6: 保留原始候选作最终不断链兜底
      for (let i = 0; i < candidates.length; i++) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
      return ordered;
    }

    // 自定义 CDN 域名（对齐 PiliNara 自定义节点）
    if (cdnNode === 'custom') {
      const rawCustom: string = customHostOverride !== undefined && customHostOverride.trim() !== ''
        ? customHostOverride
        : PrefsStore.settings().customCdnHost;
      const customHost: string = rawCustom.trim()
        .replace(/^https?:\/\//i, '')
        .replace(/\/.*$/, '');
      if (customHost !== '') {
        const tpl: string = upgcxSource !== '' ? upgcxSource : baseUrl;
        NetUtil.pushUniqueUrl(ordered, NetUtil.rewriteHostHttps(tpl, customHost));
      }
      for (let i = 0; i < candidates.length; i++) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
      return ordered;
    }

    if (cdnNode === 'mcdn') {
      for (let i = 0; i < candidates.length; i++) {
        if (candidates[i].indexOf('mcdn.bilivideo') >= 0) {
          NetUtil.pushUniqueUrl(ordered, candidates[i]);
        }
      }
      for (let i = 0; i < candidates.length; i++) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
      return ordered;
    }

    if (cdnNode === 'auto') {
      // Tier 0: 若已有近期健康热连接节点且位于本次签名候选中，优先同域复用 HTTP/2 TLS 连接（免去冷握手）
      if (fastHost !== '') {
        for (let i = 0; i < candidates.length; i++) {
          const u: string = candidates[i];
          if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) && NetUtil.extractHost(u) === fastHost) {
            NetUtil.pushUniqueUrl(ordered, u);
          }
        }
      }
      // Tier 1: 健康官方国内 upos / mirror 节点（无 PCDN/MCDN/bcache 限速，排除海外/跨境 *ov/-estg 及近期实测限速节点）
      for (let i = 0; i < candidates.length; i++) {
        const u: string = candidates[i];
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) && NetUtil.isOfficialUposHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      // Tier 1.5: 补充健康国内官方云镜像（腾讯/华为/百度/阿里），排在限速 bcache、家宽 MCDN/PCDN 与海外节点之前，
      // 彻底解决默认「自动」线路被下发全 MCDN/bcache/海外节点或在主节点抖动后退回慢节点导致播放卡加载的问题
      NetUtil.appendHealthyDomesticMirrors(ordered, upgcxSource, fastHost);
      // Tier 2: 健康标准直连 CDN（非 PCDN、非 bcache、非海外镜像、非近期限速）
      for (let i = 0; i < candidates.length; i++) {
        const u: string = candidates[i];
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) && !NetUtil.isPcdnOrSlowHost(u) &&
          !NetUtil.isOverseasOrSlowMirror(u) && !NetUtil.isBcacheHost(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      // Tier 3: 健康 bcache 边缘节点（优于家宽 PCDN/MCDN 与跨境海外节点）
      for (let i = 0; i < candidates.length; i++) {
        const u: string = candidates[i];
        if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) &&
          !NetUtil.isPcdnOrSlowHost(u) && !NetUtil.isOverseasOrSlowMirror(u)) {
          NetUtil.pushUniqueUrl(ordered, u);
        }
      }
      // Tier 4: 保留未黑名单的原始签名候选（兼容海外网络及特殊签名链接）
      for (let i = 0; i < candidates.length; i++) {
        if (!NetUtil.isHostBlacklisted(candidates[i])) {
          NetUtil.pushUniqueUrl(ordered, candidates[i]);
        }
      }
      // Tier 5: 补齐全部原始签名候选作为最终兜底，确保永不断链
      for (let i = 0; i < candidates.length; i++) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
      return ordered;
    }

    const tokenMap: Record<string, string[]> = {
      'tf_hw': ['upos-tf-all-hw'],
      'tf_tx': ['upos-tf-all-tx'],
      'ali': ['mirrorali', 'upos-sz-mirrorali', 'ali'],
      'tx': ['mirrorcos', 'upos-sz-mirrorcos', 'tx'],
      'hw': ['mirrorhw', 'upos-sz-mirrorhw', 'hw'],
      'bd': ['mirrorbd', 'upos-sz-mirrorbd', 'bd'],
      'akamai': ['akamaized', 'mirrorakam']
    };
    const tokens: string[] | undefined = tokenMap[cdnNode];
    if (tokens !== undefined) {
      for (let i = 0; i < candidates.length; i++) {
        const lower: string = candidates[i].toLowerCase();
        for (let j = 0; j < tokens.length; j++) {
          if (lower.indexOf(tokens[j]) >= 0) {
            NetUtil.pushUniqueUrl(ordered, candidates[i]);
            break;
          }
        }
      }
      const hostMap: Record<string, string> = {
        'tf_hw': 'upos-tf-all-hw.bilivideo.com',
        'tf_tx': 'upos-tf-all-tx.bilivideo.com',
        'ali': 'upos-sz-mirrorali.bilivideo.com',
        'tx': 'upos-sz-mirrorcos.bilivideo.com',
        'hw': 'upos-sz-mirrorhw.bilivideo.com',
        'bd': 'upos-sz-mirrorbd.bilivideo.com',
        'akamai': 'upos-hz-mirrorakam.akamaized.net'
      };
      const targetHost: string | undefined = hostMap[cdnNode];
      if (ordered.length === 0 && targetHost !== undefined) {
        if (cdnNode === 'akamai') {
          // Akamai 仅接受自身 hdnts 签名，避免盲目替换普通 upos 导致 403
          for (let i = 0; i < candidates.length; i++) {
            if (candidates[i].toLowerCase().indexOf('akamaized.net') >= 0) {
              NetUtil.pushUniqueUrl(ordered, candidates[i]);
            }
          }
        } else {
          const srcForRewrite: string = upgcxSource !== '' ? upgcxSource : baseUrl;
          NetUtil.pushUniqueUrl(ordered, NetUtil.rewriteHostHttps(srcForRewrite, targetHost));
        }
      }
      // 若用户指定的单个云节点偶发抖动或超时，按健康度顺位追加其他国内官方云镜像作容灾备链，优于直接退回 MCDN/PCDN
      if (cdnNode !== 'akamai') {
        if (cdnNode === 'tf_hw' || cdnNode === 'tf_tx') {
          NetUtil.appendHealthyDirectTrafficTfMirrors(ordered, upgcxSource, fastHost);
        }
        NetUtil.appendHealthyDomesticMirrors(ordered, upgcxSource, fastHost);
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      if (!NetUtil.isHostBlacklisted(candidates[i]) && !NetUtil.isPcdnOrSlowHost(candidates[i])) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      NetUtil.pushUniqueUrl(ordered, candidates[i]);
    }
    return ordered;
  }

  /**
   * 为 BTR 多节点并发分片调度扩展健康 CDN 节点池：
   * - 蜂窝定向流量模式下严格锁定在健康国内官方白名单节点（upos-tf-* 与国内官方 upos *.bilivideo.com），绝不把 PCDN/海外兜底链混入并发轮转池；
   * - 非免流 auto 模式下，若健康独立域名不足 4 个且存在标准 /upgcxcode/ 模板，
   *   安全补充官方国内 upos 镜像节点供并发分片轮转分发，并保留全部原链作为最终兜底。
   */
  static expandBtrCdnUrls(urls: string[]): string[] {
    if (urls.length === 0) {
      return [];
    }
    const cfg = PrefsStore.settings();
    const directCell: boolean = cfg.biliDirectTraffic && NetUtil.isCellular();
    const out: string[] = [];
    const seenHosts: Set<string> = new Set<string>();
    const uposSource: string = NetUtil.pickRewritableUpgcxSource(urls);

    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (u === '') {
        continue;
      }
      const host: string = NetUtil.extractHost(u);
      const allowed: boolean = directCell
        ? NetUtil.isDirectTrafficWhitelistHost(u)
        : (!NetUtil.isPcdnOrSlowHost(u) && !NetUtil.isOverseasOrSlowMirror(u));
      if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) &&
        allowed && host !== '' && !seenHosts.has(host)) {
        seenHosts.add(host);
        NetUtil.pushUniqueUrl(out, u);
      }
    }

    if (directCell && uposSource !== '' && out.length < 3) {
      const tfAndDomestic: string[] = NetUtil.DIRECT_TRAFFIC_TF_HOSTS.concat(NetUtil.DOMESTIC_CLOUD_MIRROR_HOSTS);
      for (let i = 0; i < tfAndDomestic.length && out.length < 3; i++) {
        const mh: string = tfAndDomestic[i];
        if (seenHosts.has(mh)) {
          continue;
        }
        const rewritten: string = NetUtil.rewriteHostHttps(uposSource, mh);
        if (!NetUtil.isHostBlacklisted(rewritten) && !NetUtil.isHostSlow(rewritten)) {
          seenHosts.add(mh);
          NetUtil.pushUniqueUrl(out, rewritten);
        }
      }
    }

    const allowMirrorExpand: boolean = !directCell && cfg.cdnNode === 'auto' && uposSource !== '';
    if (allowMirrorExpand && out.length < 4) {
      const mirrors: string[] = [
        'upos-sz-mirrorcos.bilivideo.com',
        'upos-sz-mirrorhw.bilivideo.com',
        'upos-sz-mirrorali.bilivideo.com',
        'upos-sz-mirrorbd.bilivideo.com'
      ];
      const fastHost: string = NetUtil.getPreferredFastHost();
      if (fastHost !== '' && (fastHost.indexOf('upos-') >= 0 || fastHost.indexOf('mirror') >= 0)) {
        const fi: number = mirrors.indexOf(fastHost);
        if (fi > 0) {
          mirrors.splice(fi, 1);
          mirrors.unshift(fastHost);
        } else if (fi < 0) {
          mirrors.unshift(fastHost);
        }
      }
      for (let i = 0; i < mirrors.length && out.length < 4; i++) {
        const mh: string = mirrors[i];
        if (seenHosts.has(mh)) {
          continue;
        }
        const rewritten: string = NetUtil.rewriteHostHttps(uposSource, mh);
        if (!NetUtil.isHostBlacklisted(rewritten) && !NetUtil.isHostSlow(rewritten)) {
          seenHosts.add(mh);
          NetUtil.pushUniqueUrl(out, rewritten);
        }
      }
    }

    // 蜂窝定向流量模式下若已有健康白名单节点，严禁将尾部的 PCDN/海外兜底链混入并发轮转池
    if (!directCell || out.length === 0) {
      for (let i = 0; i < urls.length && out.length < 8; i++) {
        NetUtil.pushUniqueUrl(out, urls[i]);
      }
    }
    return out;
  }

  /**
   * 按用户选择的播放线路（auto / mcdn / ali / tx / hw / bd / akamai / custom）与 B 站定向流量设置，
   * 在 baseUrl 与 backupUrls 中智能挑选或重写最佳 CDN 节点。
   */
  static pickCdnUrl(
    baseUrl: string,
    backupUrls: string[],
    cdnNode: string,
    directTraffic: boolean,
    customHostOverride?: string
  ): string {
    const ordered: string[] = NetUtil.buildOrderedCdnUrls(baseUrl, backupUrls, cdnNode, directTraffic, customHostOverride);
    return ordered.length > 0 ? ordered[0] : baseUrl;
  }

  /**
   * 实测单个 CDN 节点延迟与吞吐速度（对齐 PiliNara CDN 测速弹窗）：
   * 若提供真实视频流 URL，则替换 host 后拉取前 256KB 分片测真实下载速率；否则对该节点执行 TLS+HTTP 握手测 TTFB。
   */
  static async testCdnNode(nodeId: string, host: string, sampleStreamUrl: string = ''): Promise<CdnSpeedResult> {
    const cleanHost: string = host.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '');
    if (cleanHost === '') {
      return { nodeId: nodeId, ok: true, rttMs: 0, kbps: 0, statusText: '动态调度' };
    }
    const targetUrl: string = sampleStreamUrl !== ''
      ? sampleStreamUrl.replace(/https?:\/\/[^\/]+/, 'https://' + cleanHost)
      : ('https://' + cleanHost + '/');
    let sess: rcp.Session | null = null;
    const t0: number = Date.now();
    try {
      sess = rcp.createSession({
        requestConfiguration: {
          transfer: {
            timeout: { connectMs: 4500, transferMs: 6500 }
          }
        }
      });
      const headers: rcp.RequestHeaders = {
        'referer': 'https://www.bilibili.com/',
        'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
      };
      if (sampleStreamUrl !== '') {
        headers['range'] = 'bytes=0-262143';
      }
      const req: rcp.Request = new rcp.Request(targetUrl, sampleStreamUrl !== '' ? 'GET' : 'HEAD', headers);
      const res: rcp.Response = await sess.fetch(req);
      const dtMs: number = Math.max(1, Date.now() - t0);
      const bytes: number = res.body !== undefined ? res.body.byteLength : 0;
      const kbps: number = bytes > 0 ? Math.round((bytes / 1024) / (dtMs / 1000)) : 0;
      // HEAD 请求返回 200/403/404/959（B 站 upos CDN 根路径 WAF 响应）均说明 TCP+TLS 链路畅通
      const reachable: boolean = sampleStreamUrl !== ''
        ? (res.statusCode >= 200 && res.statusCode < 300)
        : ((res.statusCode > 0 && res.statusCode < 500) || res.statusCode === 959);
      if (!reachable) {
        return { nodeId: nodeId, ok: false, rttMs: dtMs, kbps: 0, statusText: 'HTTP ' + res.statusCode };
      }
      const label: string = kbps > 0
        ? (dtMs + ' ms · ' + (kbps >= 1024 ? ((kbps / 1024).toFixed(1) + ' MB/s') : (kbps + ' KB/s')))
        : (dtMs + ' ms');
      return { nodeId: nodeId, ok: true, rttMs: dtMs, kbps: kbps, statusText: label };
    } catch (_e) {
      return { nodeId: nodeId, ok: false, rttMs: 9999, kbps: 0, statusText: '超时/不可达' };
    } finally {
      if (sess !== null) {
        try {
          sess.close();
        } catch (_e) {
        }
      }
    }
  }

  private static async fetchProbeJson(sess: rcp.Session, url: string): Promise<Record<string, Object> | null> {
    try {
      const req: rcp.Request = new rcp.Request(url, 'GET', {
        'referer': 'https://www.bilibili.com/',
        'user-agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
      });
      const res: rcp.Response = await sess.fetch(req);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        return null;
      }
      const txt: string | null = res.toString();
      if (txt === null || txt.trim() === '') {
        return null;
      }
      const parsed: Object = JSON.parse(txt) as Object;
      if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) {
        return null;
      }
      return parsed as Record<string, Object>;
    } catch (_e) {
      return null;
    }
  }

  private static readJsonStr(obj: Record<string, Object> | null, key: string): string {
    if (obj === null) {
      return '';
    }
    const v: Object | undefined = obj[key];
    return typeof v === 'string' ? v.trim() : '';
  }

  private static readJsonObj(obj: Record<string, Object> | null, key: string): Record<string, Object> | null {
    if (obj === null) {
      return null;
    }
    const v: Object | undefined = obj[key];
    if (typeof v !== 'object' || v === null || Array.isArray(v)) {
      return null;
    }
    return v as Record<string, Object>;
  }

  /**
   * 实时探测 B 站官方运营商免流网关（/x/wall/operator/ip/info）与出口归属（/x/resource/ip）：
   * - 在国内三大运营商蜂窝免流卡直连出口下，B 站服务端会返回 unicom / mobile / telecom；
   * - 宽带 Wi-Fi、VPN 代理或海外出口会返回 unknown，便于用户直观排查未走定向流量的原因。
   */
  static async probeOperatorWallInfo(): Promise<OperatorWallInfo> {
    let sess: rcp.Session | null = null;
    try {
      sess = rcp.createSession({
        requestConfiguration: {
          transfer: {
            timeout: { connectMs: 4000, transferMs: 5000 }
          }
        }
      });
      const resPair: Array<Record<string, Object> | null> = await Promise.all([
        NetUtil.fetchProbeJson(sess, 'https://app.bilibili.com/x/wall/operator/ip/info'),
        NetUtil.fetchProbeJson(sess, 'https://app.bilibili.com/x/resource/ip')
      ]);
      const wallRoot: Record<string, Object> | null = resPair[0];
      const ipRoot: Record<string, Object> | null = resPair[1];
      const wallData: Record<string, Object> | null = NetUtil.readJsonObj(wallRoot, 'data');
      const ipData: Record<string, Object> | null = NetUtil.readJsonObj(ipRoot, 'data');

      const opRaw: string = NetUtil.readJsonStr(wallData, 'operator').toLowerCase();
      let isFreeFlowCarrier: boolean = false;
      let operatorLabel: string = '非免流网段';
      if (opRaw === 'unicom' || opRaw === 'cu' || opRaw === 'chinaunicom') {
        isFreeFlowCarrier = true;
        operatorLabel = '中国联通免流网段';
      } else if (opRaw === 'mobile' || opRaw === 'cm' || opRaw === 'chinamobile') {
        isFreeFlowCarrier = true;
        operatorLabel = '中国移动免流网段';
      } else if (opRaw === 'telecom' || opRaw === 'ct' || opRaw === 'chinatelecom') {
        isFreeFlowCarrier = true;
        operatorLabel = '中国电信免流网段';
      } else if (wallData === null) {
        operatorLabel = '未连通检测服务';
      }

      const country: string = NetUtil.readJsonStr(ipData, 'country');
      const province: string = NetUtil.readJsonStr(ipData, 'province');
      const city: string = NetUtil.readJsonStr(ipData, 'city');
      const isp: string = NetUtil.readJsonStr(ipData, 'isp');
      const parts: string[] = [];
      if (country !== '') {
        parts.push(country);
      }
      if (country === '中国') {
        const loc: string = province !== '' && city !== '' && province !== city
          ? (province + city)
          : (province !== '' ? province : city);
        if (loc !== '') {
          parts.push(loc);
        }
      } else {
        const foreignLoc: string = city !== '' ? city : province;
        if (foreignLoc !== '' && foreignLoc !== country) {
          parts.push(foreignLoc);
        }
      }
      if (isp !== '') {
        parts.push(isp);
      }
      const regionText: string = parts.join(' · ');
      const ok: boolean = wallData !== null || ipData !== null;
      return {
        ok: ok,
        operator: opRaw,
        operatorLabel: ok ? operatorLabel : '检测失败',
        isFreeFlowCarrier: isFreeFlowCarrier,
        regionText: regionText
      };
    } catch (_e) {
      return {
        ok: false,
        operator: '',
        operatorLabel: '检测失败',
        isFreeFlowCarrier: false,
        regionText: ''
      };
    } finally {
      if (sess !== null) {
        try {
          sess.close();
        } catch (_e) {
        }
      }
    }
  }

  private static calcDirBytes(dirPath: string): number {
    let total: number = 0;
    try {
      const entries: string[] = fileIo.listFileSync(dirPath);
      for (let i = 0; i < entries.length; i++) {
        const full: string = dirPath + '/' + entries[i];
        try {
          const st: fileIo.Stat = fileIo.statSync(full);
          if (st.isDirectory()) {
            total += NetUtil.calcDirBytes(full);
          } else {
            total += st.size;
          }
        } catch (_e) {
        }
      }
    } catch (_e) {
    }
    return total;
  }

  private static clearDirContents(dirPath: string): void {
    try {
      const entries: string[] = fileIo.listFileSync(dirPath);
      for (let i = 0; i < entries.length; i++) {
        const full: string = dirPath + '/' + entries[i];
        try {
          const st: fileIo.Stat = fileIo.statSync(full);
          if (st.isDirectory()) {
            NetUtil.clearDirContents(full);
            fileIo.rmdirSync(full);
          } else {
            fileIo.unlinkSync(full);
          }
        } catch (_e) {
        }
      }
    } catch (_e) {
    }
  }

  private static cacheSizeVal: number = -1;
  private static cacheSizeMeasuredAt: number = 0;
  private static cacheSizeInFlight: Promise<number> | null = null;
  private static readonly CACHE_MEASURE_TTL_MS: number = 15000;

  private static async calcDirBytesAsync(dirPath: string): Promise<number> {
    let total: number = 0;
    try {
      const entries: string[] = await fileIo.listFile(dirPath);
      for (let i = 0; i < entries.length; i++) {
        const full: string = dirPath + '/' + entries[i];
        try {
          const st: fileIo.Stat = await fileIo.stat(full);
          if (st.isDirectory()) {
            total += await NetUtil.calcDirBytesAsync(full);
          } else {
            total += st.size;
          }
        } catch (_e) {
        }
      }
    } catch (_e) {
    }
    return total;
  }

  /** 计算应用缓存目录真实体积（字节，同步旧接口保留兼容） */
  static measureCacheBytes(): number {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return 0;
    }
    const cacheDir: string = ctx.cacheDir;
    const total: number = NetUtil.calcDirBytes(cacheDir);
    NetUtil.cacheSizeVal = total;
    NetUtil.cacheSizeMeasuredAt = Date.now();
    return total;
  }

  /** 读取最近一次已缓存的缓存体积（-1 表示尚未统计），供 UI 首帧零阻塞即时展示 */
  static peekCachedCacheBytes(): number {
    return NetUtil.cacheSizeVal;
  }

  /** 异步非阻塞计算应用缓存目录体积（15s 内存缓存 + 并发合并，彻底消除进入设置页主线程同步磁盘遍历卡顿） */
  static measureCacheBytesAsync(forceRefresh: boolean = false): Promise<number> {
    const now: number = Date.now();
    if (!forceRefresh && NetUtil.cacheSizeVal >= 0 && (now - NetUtil.cacheSizeMeasuredAt) < NetUtil.CACHE_MEASURE_TTL_MS) {
      return Promise.resolve(NetUtil.cacheSizeVal);
    }
    if (!forceRefresh && NetUtil.cacheSizeInFlight !== null) {
      return NetUtil.cacheSizeInFlight;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return Promise.resolve(0);
    }
    const cacheDir: string = ctx.cacheDir;
    const task: Promise<number> = NetUtil.calcDirBytesAsync(cacheDir).then((total: number) => {
      NetUtil.cacheSizeVal = total;
      NetUtil.cacheSizeMeasuredAt = Date.now();
      if (NetUtil.cacheSizeInFlight === task) {
        NetUtil.cacheSizeInFlight = null;
      }
      return total;
    }).catch(() => {
      if (NetUtil.cacheSizeInFlight === task) {
        NetUtil.cacheSizeInFlight = null;
      }
      return NetUtil.cacheSizeVal >= 0 ? NetUtil.cacheSizeVal : 0;
    });
    NetUtil.cacheSizeInFlight = task;
    return task;
  }

  /** 清理应用缓存目录与首页冷启动临时快照 */
  static clearAppCache(): void {
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null) {
      NetUtil.clearDirContents(ctx.cacheDir);
    }
    NetUtil.cacheSizeVal = -1;
    NetUtil.cacheSizeMeasuredAt = 0;
    NetUtil.cacheSizeInFlight = null;
    PrefsStore.saveHomeSnapshot([]);
    for (let i = 0; i < NetUtil.cacheClearHooks.length; i++) {
      try {
        NetUtil.cacheClearHooks[i]();
      } catch (_e) {
      }
    }
  }
}
