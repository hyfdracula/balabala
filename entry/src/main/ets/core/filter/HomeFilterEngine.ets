import { VideoCardItem } from '../../common/Types';
import { HomeFilterConfig, HomeFilterProfile } from '../storage/PrefsStore';

export const COMMON_BILI_ZONES: string[] = [
  '科技', '数码', '游戏', '知识', '动画', '番剧', '音乐', '鬼畜',
  '美食', '生活', '影视', '娱乐', '汽车', '运动', '时尚', '舞蹈', '动物圈', '资讯'
];

/**
 * 首页强力内容筛选引擎：
 * 支持质量档位预设（淘沙/严选/轻度）、最少播放数、赞率下限、时长区间、发布时间窗、
 * UP 黑白名单、标题关键词黑白名单、分区黑白名单、严格模式以及命名筛选方案切换。
 */
export class HomeFilterEngine {
  static createDefaultFilter(): HomeFilterConfig {
    return {
      enabled: false,
      strictMode: false,
      presetTier: 'off',
      minViews: 0,
      minLikeRatePct: 0,
      minDurationSec: 0,
      maxDurationSec: 0,
      maxPubAgeDays: 0,
      blockedUps: [],
      onlyUps: [],
      blockedKeywords: [],
      onlyKeywords: [],
      blockedZones: [],
      onlyZones: [],
      activeProfileId: '',
      savedProfiles: []
    };
  }

  static applyTierPreset(cfg: HomeFilterConfig, tier: string): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    next.presetTier = tier;
    if (tier === 'off') {
      next.minViews = 0;
      next.minLikeRatePct = 0;
    } else if (tier === 'light') {
      next.minViews = 500;
      next.minLikeRatePct = 1;
    } else if (tier === 'sift') {
      // 淘沙档位：≥1000 播放且 ≥2% 赞率
      next.minViews = 1000;
      next.minLikeRatePct = 2;
    } else if (tier === 'strict') {
      // 严选档位：≥1万 播放且 ≥4% 赞率
      next.minViews = 10000;
      next.minLikeRatePct = 4;
    }
    return next;
  }

  static tierLabel(tier: string): string {
    if (tier === 'light') {
      return '轻度';
    }
    if (tier === 'sift') {
      return '淘沙';
    }
    if (tier === 'strict') {
      return '严选';
    }
    if (tier === 'custom') {
      return '自定义';
    }
    return '不限';
  }

  static cloneConfig(src: HomeFilterConfig): HomeFilterConfig {
    return {
      enabled: src.enabled,
      strictMode: src.strictMode,
      presetTier: src.presetTier,
      minViews: src.minViews,
      minLikeRatePct: src.minLikeRatePct,
      minDurationSec: src.minDurationSec,
      maxDurationSec: src.maxDurationSec,
      maxPubAgeDays: src.maxPubAgeDays,
      blockedUps: src.blockedUps.slice(),
      onlyUps: src.onlyUps.slice(),
      blockedKeywords: src.blockedKeywords.slice(),
      onlyKeywords: src.onlyKeywords.slice(),
      blockedZones: src.blockedZones.slice(),
      onlyZones: src.onlyZones.slice(),
      activeProfileId: src.activeProfileId,
      savedProfiles: src.savedProfiles.slice()
    };
  }

  static applyProfile(cfg: HomeFilterConfig, prof: HomeFilterProfile): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    next.enabled = true;
    next.activeProfileId = prof.id;
    next.strictMode = prof.strictMode;
    next.presetTier = prof.presetTier;
    next.minViews = prof.minViews;
    next.minLikeRatePct = prof.minLikeRatePct;
    next.minDurationSec = prof.minDurationSec;
    next.maxDurationSec = prof.maxDurationSec;
    next.maxPubAgeDays = prof.maxPubAgeDays;
    next.onlyUps = prof.onlyUps.slice();
    next.blockedKeywords = prof.blockedKeywords.slice();
    next.onlyKeywords = prof.onlyKeywords.slice();
    next.blockedZones = prof.blockedZones.slice();
    next.onlyZones = prof.onlyZones.slice();
    return next;
  }

  /**
   * 过滤首页视频列表；始终遵守全局屏蔽 UP 列表（即便总开关关闭，手动屏蔽的 UP 也不会出现）。
   */
  static filterVideos(
    items: VideoCardItem[],
    cfg: HomeFilterConfig,
    legacyBlockedMids: number[],
    legacyBlockedKws: string[]
  ): VideoCardItem[] {
    const nowSec: number = Math.floor(Date.now() / 1000);
    const blockedMidSet: Set<number> = new Set<number>(legacyBlockedMids);
    const blockedUpNames: string[] = [];
    for (let i = 0; i < cfg.blockedUps.length; i++) {
      if (cfg.blockedUps[i].mid > 0) {
        blockedMidSet.add(cfg.blockedUps[i].mid);
      }
      if (cfg.blockedUps[i].name !== '') {
        blockedUpNames.push(cfg.blockedUps[i].name.toLowerCase());
      }
    }

    const blockedKws: string[] = [];
    for (let i = 0; i < legacyBlockedKws.length; i++) {
      const k: string = legacyBlockedKws[i].trim().toLowerCase();
      if (k !== '') {
        blockedKws.push(k);
      }
    }
    for (let i = 0; i < cfg.blockedKeywords.length; i++) {
      const k: string = cfg.blockedKeywords[i].trim().toLowerCase();
      if (k !== '' && blockedKws.indexOf(k) < 0) {
        blockedKws.push(k);
      }
    }

    const out: VideoCardItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: VideoCardItem = items[i];
      if (item.isLive) {
        out.push(item);
        continue;
      }

      // 1. 始终生效的屏蔽 UP / 屏蔽词黑名单
      if (item.ownerMid > 0 && blockedMidSet.has(item.ownerMid)) {
        continue;
      }
      const ownerLower: string = item.ownerName.toLowerCase();
      let hitBlockedUp: boolean = false;
      for (let j = 0; j < blockedUpNames.length; j++) {
        if (ownerLower.indexOf(blockedUpNames[j]) >= 0) {
          hitBlockedUp = true;
          break;
        }
      }
      if (hitBlockedUp) {
        continue;
      }

      const titleLower: string = item.title.toLowerCase();
      let hitBlockedKw: boolean = false;
      for (let j = 0; j < blockedKws.length; j++) {
        if (titleLower.indexOf(blockedKws[j]) >= 0) {
          hitBlockedKw = true;
          break;
        }
      }
      if (hitBlockedKw) {
        continue;
      }

      if (!cfg.enabled) {
        out.push(item);
        continue;
      }

      // 2. 最少播放数
      if (cfg.minViews > 0) {
        if (item.viewCount > 0 && item.viewCount < cfg.minViews) {
          continue;
        }
        if (cfg.strictMode && item.viewCount <= 0) {
          continue;
        }
      }

      // 3. 赞率下限（like / view * 100）
      if (cfg.minLikeRatePct > 0) {
        if (item.viewCount > 0 && item.likeCount > 0) {
          const ratePct: number = (item.likeCount / item.viewCount) * 100;
          if (ratePct < cfg.minLikeRatePct) {
            continue;
          }
        } else if (cfg.strictMode) {
          continue;
        }
      }

      // 4. 时长区间
      if (cfg.minDurationSec > 0 && item.duration > 0 && item.duration < cfg.minDurationSec) {
        continue;
      }
      if (cfg.maxDurationSec > 0 && item.duration > 0 && item.duration > cfg.maxDurationSec) {
        continue;
      }

      // 5. 发布时间窗（天）
      if (cfg.maxPubAgeDays > 0 && item.pubdate > 0) {
        const ageSec: number = nowSec - item.pubdate;
        if (ageSec > cfg.maxPubAgeDays * 86400) {
          continue;
        }
      }

      // 6. 仅看 UP 白名单
      if (cfg.onlyUps.length > 0) {
        let matchedUp: boolean = false;
        for (let j = 0; j < cfg.onlyUps.length; j++) {
          const target: string = cfg.onlyUps[j].trim().toLowerCase();
          if (target !== '' && (ownerLower.indexOf(target) >= 0 || String(item.ownerMid) === target)) {
            matchedUp = true;
            break;
          }
        }
        if (!matchedUp) {
          continue;
        }
      }

      // 7. 仅看标题关键词
      if (cfg.onlyKeywords.length > 0) {
        let matchedKw: boolean = false;
        for (let j = 0; j < cfg.onlyKeywords.length; j++) {
          const target: string = cfg.onlyKeywords[j].trim().toLowerCase();
          if (target !== '' && titleLower.indexOf(target) >= 0) {
            matchedKw = true;
            break;
          }
        }
        if (!matchedKw) {
          continue;
        }
      }

      // 8. 屏蔽分区 & 仅看分区
      const zoneLower: string = item.tname.toLowerCase();
      if (cfg.blockedZones.length > 0 && zoneLower !== '') {
        let hitZone: boolean = false;
        for (let j = 0; j < cfg.blockedZones.length; j++) {
          if (zoneLower.indexOf(cfg.blockedZones[j].toLowerCase()) >= 0) {
            hitZone = true;
            break;
          }
        }
        if (hitZone) {
          continue;
        }
      }
      if (cfg.onlyZones.length > 0) {
        if (zoneLower === '') {
          if (cfg.strictMode) {
            continue;
          }
        } else {
          let okZone: boolean = false;
          for (let j = 0; j < cfg.onlyZones.length; j++) {
            if (zoneLower.indexOf(cfg.onlyZones[j].toLowerCase()) >= 0) {
              okZone = true;
              break;
            }
          }
          if (!okZone) {
            continue;
          }
        }
      }

      out.push(item);
    }
    return out;
  }
}
