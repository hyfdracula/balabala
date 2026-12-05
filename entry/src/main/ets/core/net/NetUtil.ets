import { connection } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { AppCtx } from '../../common/AppCtx';
import { PrefsStore } from '../storage/PrefsStore';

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

export const CDN_PRESET_NODES: CdnNodeSpec[] = [
  { id: 'auto', label: '自动智能调度', host: '', desc: '规避限速 MCDN，优先原生地理最优 CDN' },
  { id: 'ali', label: '阿里云 (mirrorali)', host: 'upos-sz-mirrorali.bilivideo.com', desc: '阿里云华南加速节点，高峰期稳定' },
  { id: 'tx', label: '腾讯云 (mirrorcos)', host: 'upos-sz-mirrorcos.bilivideo.com', desc: '腾讯云 COS 节点，覆盖均衡' },
  { id: 'hw', label: '华为云 (mirrorhw)', host: 'upos-sz-mirrorhw.bilivideo.com', desc: '华为云加速节点，电信联通友好' },
  { id: 'bd', label: '百度云 (mirrorbd)', host: 'upos-sz-mirrorbd.bilivideo.com', desc: '百度云节点，北方宽带友好' },
  { id: 'akamai', label: '海外 Akamai', host: 'upos-hz-mirrorakam.akamaized.net', desc: '海外/跨境线路首选节点' },
  { id: 'mcdn', label: 'MCDN 运营商节点', host: '', desc: '保留 B 站默认运营商节点（免流卡可用）' },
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

  private static isPcdnOrSlowHost(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    if (host.indexOf('mcdn.bilivideo') >= 0 || host.indexOf('.mcdn.') >= 0 ||
      host.indexOf('pcdn') >= 0 || host.indexOf('szbdyd.com') >= 0) {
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

  private static isOverseasOrSlowMirror(url: string): boolean {
    const host: string = NetUtil.extractHost(url);
    if (host === '') {
      return false;
    }
    if (host.indexOf('akamaized.net') >= 0 || host.indexOf('mirrorakam') >= 0) {
      return true;
    }
    // B 站海外镜像节点（mirroraliov / mirrorcosov / mirrorhwov / mirrorbdov）与跨境 estg 节点
    if (host.indexOf('mirroraliov') >= 0 || host.indexOf('mirrorcosov') >= 0 ||
      host.indexOf('mirrorhwov') >= 0 || host.indexOf('mirrorbdov') >= 0 ||
      host.indexOf('-estg') >= 0) {
      return true;
    }
    return false;
  }

  private static isOfficialUposHost(url: string): boolean {
    if (NetUtil.isPcdnOrSlowHost(url) || NetUtil.isOverseasOrSlowMirror(url) || NetUtil.isBcacheHost(url)) {
      return false;
    }
    const host: string = NetUtil.extractHost(url);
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

  /** 从原始候选中挑选最安全的可改写 /upgcxcode/ 模板链接（优先标准 os=upos，其次带 upsig 的 playurlv3 链接） */
  private static pickRewritableUpgcxSource(candidates: string[]): string {
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (lowC.indexOf('/upgcxcode/') >= 0 &&
        (lowC.indexOf('os=upos') >= 0 || NetUtil.isOfficialUposHost(candidates[i]))) {
        return candidates[i];
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (lowC.indexOf('/upgcxcode/') >= 0 && lowC.indexOf('upsig=') >= 0 &&
        !NetUtil.isPcdnOrSlowHost(candidates[i])) {
        return candidates[i];
      }
    }
    for (let i = 0; i < candidates.length; i++) {
      const lowC: string = candidates[i].toLowerCase();
      if (lowC.indexOf('/upgcxcode/') >= 0 && lowC.indexOf('upsig=') >= 0) {
        return candidates[i];
      }
    }
    return '';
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

  /**
   * 构造按质量与健康度降序排列的完整 CDN 候选列表（[首选, 备用1, 备用2, ...]）：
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

    // 自定义 CDN 域名（对齐 PiliNara 自定义节点）
    if (cdnNode === 'custom') {
      const rawCustom: string = customHostOverride !== undefined && customHostOverride.trim() !== ''
        ? customHostOverride
        : PrefsStore.settings().customCdnHost;
      const customHost: string = rawCustom.trim()
        .replace(/^https?:\/\//i, '')
        .replace(/\/.*$/, '');
      if (customHost !== '') {
        NetUtil.pushUniqueUrl(ordered, baseUrl.replace(/https?:\/\/[^\/]+/, 'https://' + customHost));
      }
      for (let i = 0; i < candidates.length; i++) {
        NetUtil.pushUniqueUrl(ordered, candidates[i]);
      }
      return ordered;
    }

    if (cdnNode === 'mcdn' || (directTraffic && cdnNode === 'auto' && NetUtil.isCellular())) {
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
      const fastHost: string = NetUtil.getPreferredFastHost();
      const upgcxSource: string = NetUtil.pickRewritableUpgcxSource(candidates);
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
        'ali': 'upos-sz-mirrorali.bilivideo.com',
        'tx': 'upos-sz-mirrorcos.bilivideo.com',
        'hw': 'upos-sz-mirrorhw.bilivideo.com',
        'bd': 'upos-sz-mirrorbd.bilivideo.com',
        'akamai': 'upos-hz-mirrorakam.akamaized.net'
      };
      const targetHost: string | undefined = hostMap[cdnNode];
      if (ordered.length === 0 && targetHost !== undefined) {
        const tpl: string = NetUtil.pickRewritableUpgcxSource(candidates);
        const srcForRewrite: string = tpl !== '' ? tpl : baseUrl;
        NetUtil.pushUniqueUrl(ordered, srcForRewrite.replace(/https?:\/\/[^\/]+/, 'https://' + targetHost));
      }
      // 若用户指定的单个云节点偶发抖动或超时，按健康度顺位追加其他国内官方云镜像作容灾备链，优于直接退回 MCDN/PCDN
      if (cdnNode !== 'akamai') {
        const backupTpl: string = NetUtil.pickRewritableUpgcxSource(candidates);
        NetUtil.appendHealthyDomesticMirrors(ordered, backupTpl, NetUtil.getPreferredFastHost());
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
   * - 优先保留原始候选中不同域名的健康官方/直连节点；
   * - 在 auto 且非免流模式下，若健康独立域名不足 4 个且存在标准 os=upos /upgcxcode/ 模板，
   *   安全补充官方国内 upos 镜像节点供并发分片轮转分发，并保留全部原链作为最终兜底。
   */
  static expandBtrCdnUrls(urls: string[]): string[] {
    if (urls.length === 0) {
      return [];
    }
    const cfg = PrefsStore.settings();
    const out: string[] = [];
    const seenHosts: Set<string> = new Set<string>();
    let uposSource: string = '';

    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (u === '') {
        continue;
      }
      const low: string = u.toLowerCase();
      if (uposSource === '' && low.indexOf('/upgcxcode/') >= 0 &&
        (low.indexOf('os=upos') >= 0 || NetUtil.isOfficialUposHost(u))) {
        uposSource = u;
      }
      const host: string = NetUtil.extractHost(u);
      if (!NetUtil.isHostBlacklisted(u) && !NetUtil.isHostSlow(u) &&
        !NetUtil.isPcdnOrSlowHost(u) && !NetUtil.isOverseasOrSlowMirror(u) &&
        host !== '' && !seenHosts.has(host)) {
        seenHosts.add(host);
        NetUtil.pushUniqueUrl(out, u);
      }
    }

    const allowMirrorExpand: boolean = cfg.cdnNode === 'auto' &&
      !(cfg.biliDirectTraffic && NetUtil.isCellular()) &&
      uposSource !== '';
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
        const rewritten: string = uposSource.replace(/https?:\/\/[^\/]+/, 'https://' + mh);
        if (!NetUtil.isHostBlacklisted(rewritten) && !NetUtil.isHostSlow(rewritten)) {
          seenHosts.add(mh);
          NetUtil.pushUniqueUrl(out, rewritten);
        }
      }
    }

    for (let i = 0; i < urls.length && out.length < 8; i++) {
      NetUtil.pushUniqueUrl(out, urls[i]);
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

  /** 计算应用缓存目录真实体积（字节） */
  static measureCacheBytes(): number {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return 0;
    }
    const cacheDir: string = ctx.cacheDir;
    return NetUtil.calcDirBytes(cacheDir);
  }

  /** 清理应用缓存目录与首页冷启动临时快照 */
  static clearAppCache(): void {
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null) {
      NetUtil.clearDirContents(ctx.cacheDir);
    }
    PrefsStore.saveHomeSnapshot([]);
    for (let i = 0; i < NetUtil.cacheClearHooks.length; i++) {
      try {
        NetUtil.cacheClearHooks[i]();
      } catch (_e) {
      }
    }
  }
}
