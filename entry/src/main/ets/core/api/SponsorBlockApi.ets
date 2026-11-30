import { SponsorSegment, SponsorServerStatus } from '../../common/Types';
import { BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';

const SPONSOR_BASE: string = 'https://www.bsbsb.top/api/skipSegments';
const SPONSOR_STATUS_URL: string = 'https://bsbsb.top/api/status';

export interface SponsorCategoryMeta {
  id: string;
  label: string;
  color: string;
  defaultAction: string; // 'auto' | 'manual' | 'bar' | 'off'
}

export const SPONSOR_CATEGORIES: SponsorCategoryMeta[] = [
  { id: 'sponsor', label: '赞助/恰饭', color: '#10B981', defaultAction: 'auto' },
  { id: 'selfpromo', label: '无偿/自我推广', color: '#F59E0B', defaultAction: 'manual' },
  { id: 'interaction', label: '三连/互动提醒', color: '#EC4899', defaultAction: 'manual' },
  { id: 'intro', label: '过场/开场动画', color: '#06B6D4', defaultAction: 'manual' },
  { id: 'outro', label: '鸣谢/结束画面', color: '#3B82F6', defaultAction: 'manual' },
  { id: 'preview', label: '回顾/概要', color: '#0EA5E9', defaultAction: 'bar' },
  { id: 'music_offtopic', label: '音乐:非音乐部分', color: '#F97316', defaultAction: 'auto' },
  { id: 'filler', label: '填充内容/前黑/后黑', color: '#8B5CF6', defaultAction: 'auto' },
  { id: 'tangents', label: '离题闲聊/玩笑', color: '#A855F7', defaultAction: 'off' }
];

export function defaultSponsorActions(): Record<string, string> {
  const m: Record<string, string> = {};
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    m[SPONSOR_CATEGORIES[i].id] = SPONSOR_CATEGORIES[i].defaultAction;
  }
  return m;
}

export function sponsorActionLabel(action: string): string {
  if (action === 'auto') {
    return '自动跳过';
  }
  if (action === 'manual') {
    return '手动跳过';
  }
  if (action === 'bar') {
    return '进度条展示';
  }
  return '不启用';
}

function categoryLabel(cat: string): string {
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    if (SPONSOR_CATEGORIES[i].id === cat) {
      return SPONSOR_CATEGORIES[i].label;
    }
  }
  if (cat === 'exclusive_access' || cat === 'poi_highlight') {
    return '高能/精彩时刻';
  }
  return '空降片段';
}

function categoryColor(cat: string): string {
  for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
    if (SPONSOR_CATEGORIES[i].id === cat) {
      return SPONSOR_CATEGORIES[i].color;
    }
  }
  return '#8B5CF6';
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

/**
 * 小电视空降助手（bsbsb.top）客户端：
 * - 完整支持 9 大类别独立策略（自动跳过 / 手动跳过 / 进度条展示 / 不启用）；
 * - 实时探测 bsbsb.top 节点健康状态、延迟、数据库与 Redis 指标。
 */
export class SponsorBlockApi {
  static async fetchSegments(bvid: string, cid: number, actions?: Record<string, string>): Promise<SponsorSegment[]> {
    if (bvid === '') {
      return [];
    }
    const cats: string[] = [];
    for (let i = 0; i < SPONSOR_CATEGORIES.length; i++) {
      const id: string = SPONSOR_CATEGORIES[i].id;
      const act: string = actions !== undefined && actions[id] !== undefined
        ? actions[id]
        : SPONSOR_CATEGORIES[i].defaultAction;
      if (act !== 'off') {
        cats.push(id === 'tangents' ? 'filler' : id);
      }
    }
    if (cats.length === 0) {
      return [];
    }
    const url: string = SPONSOR_BASE + '?videoID=' + encodeURIComponent(bvid) +
      (cid > 0 ? '&cid=' + encodeURIComponent(String(cid)) : '') +
      '&categories=' + encodeURIComponent(JSON.stringify(cats));
    const res: HttpBytesResult = await BiliHttp.getBytes(url, {
      'origin': 'BalaBala',
      'x-ext-version': '1.0.0'
    });
    if (!res.ok || res.data === null || res.statusCode !== 200) {
      return [];
    }
    try {
      const bytes: Uint8Array = new Uint8Array(res.data);
      let text: string = '';
      for (let i = 0; i < bytes.length; i++) {
        text += String.fromCharCode(bytes[i]);
      }
      const parsed = JSON.parse(text) as Object[];
      if (!Array.isArray(parsed)) {
        return [];
      }
      const out: SponsorSegment[] = [];
      for (let i = 0; i < parsed.length; i++) {
        const obj = parsed[i] as Record<string, Object>;
        const seg = obj['segment'] as number[] | undefined;
        const actionType: string = String(obj['actionType'] ?? 'skip');
        if ((actionType !== 'skip' && actionType !== 'mute') || !Array.isArray(seg) || seg.length < 2) {
          continue;
        }
        const startSec: number = Number(seg[0]);
        const endSec: number = Number(seg[1]);
        const cat: string = String(obj['category'] ?? 'sponsor');
        if (actions !== undefined && actions[cat] === 'off') {
          continue;
        }
        if (Number.isFinite(startSec) && Number.isFinite(endSec) && endSec > startSec + 0.5) {
          out.push({
            uuid: String(obj['UUID'] ?? ('sb_' + i)),
            startSec: startSec,
            endSec: endSec,
            category: cat,
            label: categoryLabel(cat),
            color: categoryColor(cat),
            skipped: false
          });
        }
      }
      out.sort((a: SponsorSegment, b: SponsorSegment) => a.startSec - b.startSec);
      return out;
    } catch (_e) {
      return [];
    }
  }

  /** 实时检测 bsbsb.top 主站延迟与服务健康指标 */
  static async fetchServerStatus(): Promise<SponsorServerStatus> {
    const t0: number = Date.now();
    const res: HttpJsonResult = await BiliHttp.getJson(SPONSOR_STATUS_URL);
    const rtt: number = Date.now() - t0;
    if (res.raw === null) {
      return {
        ok: false,
        hostname: 'bsbsb.top',
        role: 'primary',
        rttMs: rtt,
        processTimeMs: 0,
        redisTimeMs: 0,
        dbAvgReadMs: 0,
        connections: 0,
        loadAvg: '--',
        uptimeHours: 0,
        checkedAt: Date.now(),
        errorMsg: res.message !== '' ? res.message : '无法连接到空降助手服务器'
      };
    }
    const raw: Record<string, Object> = res.raw;
    const pg: Record<string, Object> | null = asObj(raw['postgresStats']);
    const loadArr = raw['loadavg'];
    let loadStr: string = '--';
    if (Array.isArray(loadArr) && loadArr.length > 0) {
      loadStr = Number(loadArr[0] ?? 0).toFixed(2);
    }
    return {
      ok: true,
      hostname: String(raw['hostname'] ?? 'bsbsb.top'),
      role: String(raw['role'] ?? 'primary'),
      rttMs: rtt,
      processTimeMs: Math.round(Number(raw['processTime'] ?? 0)),
      redisTimeMs: Math.round(Number(raw['redisProcessTime'] ?? 0)),
      dbAvgReadMs: pg !== null ? Math.round(Number(pg['avgReadTime'] ?? 0) * 10) / 10 : 0,
      connections: Math.round(Number(raw['connections'] ?? 0)),
      loadAvg: loadStr,
      uptimeHours: Math.round(Number(raw['uptime'] ?? 0) / 3600),
      checkedAt: Date.now(),
      errorMsg: ''
    };
  }
}
