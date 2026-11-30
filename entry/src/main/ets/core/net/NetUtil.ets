import { connection } from '@kit.NetworkKit';
import { fileIo } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { PrefsStore } from '../storage/PrefsStore';

/**
 * 网络环境识别、CDN 线路调度与本地缓存空间统计工具。
 */
export class NetUtil {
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
   * 按用户选择的播放线路（auto / mcdn / ali / tx / hw / bd）与 B 站定向流量设置，
   * 在 baseUrl 与 backupUrls 中智能挑选或重写最佳 CDN 节点。
   */
  static pickCdnUrl(
    baseUrl: string,
    backupUrls: string[],
    cdnNode: string,
    directTraffic: boolean
  ): string {
    if (baseUrl === '') {
      return '';
    }
    const candidates: string[] = [baseUrl];
    for (let i = 0; i < backupUrls.length; i++) {
      if (backupUrls[i] !== '' && candidates.indexOf(backupUrls[i]) < 0) {
        candidates.push(backupUrls[i]);
      }
    }

    // 仅在移动蜂窝数据下开启定向流量支持（或显式选 MCDN）时才优先使用 mcdn 节点，
    // 避免 Wi-Fi 环境下误走 mcdn 触发 B 站 CDN 403 鉴权失败与 10 秒重试卡顿！
    if (cdnNode === 'mcdn' || (directTraffic && cdnNode === 'auto' && NetUtil.isCellular())) {
      for (let i = 0; i < candidates.length; i++) {
        if (candidates[i].indexOf('mcdn.bilivideo') >= 0) {
          return candidates[i];
        }
      }
      return baseUrl;
    }

    if (cdnNode === 'auto') {
      // 自动模式在 Wi-Fi 下主动绕过易返回 403 或限速的 mcdn / pcdn 节点，优先稳定 upos 镜像
      for (let i = 0; i < candidates.length; i++) {
        const low: string = candidates[i].toLowerCase();
        if (low.indexOf('mcdn.bilivideo') < 0 && low.indexOf('szbdyd.com') < 0 && low.indexOf('bilivideo.com') >= 0) {
          return candidates[i];
        }
      }
      for (let i = 0; i < candidates.length; i++) {
        if (candidates[i].indexOf('mcdn.bilivideo') < 0) {
          return candidates[i];
        }
      }
      return baseUrl;
    }

    // 定向匹配阿里云(ali) / 腾讯云(tx) / 华为云(hw) / 百度云(bd)
    const tokenMap: Record<string, string[]> = {
      'ali': ['mirrorali', 'upos-sz-mirrorali', 'ali'],
      'tx': ['mirrorcos', 'upos-sz-mirrorcos', 'tx'],
      'hw': ['mirrorhw', 'upos-sz-mirrorhw', 'hw'],
      'bd': ['mirrorbd', 'upos-sz-mirrorbd', 'bd']
    };
    const tokens: string[] | undefined = tokenMap[cdnNode];
    if (tokens !== undefined) {
      for (let i = 0; i < candidates.length; i++) {
        const lower: string = candidates[i].toLowerCase();
        for (let j = 0; j < tokens.length; j++) {
          if (lower.indexOf(tokens[j]) >= 0) {
            return candidates[i];
          }
        }
      }
      // 候选列表中未直接命中时，对标准 upos 节点进行安全主机替换
      const hostMap: Record<string, string> = {
        'ali': 'upos-sz-mirrorali.bilivideo.com',
        'tx': 'upos-sz-mirrorcos.bilivideo.com',
        'hw': 'upos-sz-mirrorhw.bilivideo.com',
        'bd': 'upos-sz-mirrorbd.bilivideo.com'
      };
      const targetHost: string | undefined = hostMap[cdnNode];
      if (targetHost !== undefined && baseUrl.indexOf('upos-') >= 0) {
        return baseUrl.replace(/https?:\/\/[^\/]+/, 'https://' + targetHost);
      }
    }
    return baseUrl;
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
  }
}
