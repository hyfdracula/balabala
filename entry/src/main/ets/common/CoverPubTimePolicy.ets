/**
 * 视频封面发布时间角标纯逻辑决策引擎与共享 UI 徽章（零 HarmonyOS SDK 运行期依赖）：
 * - 默认关闭（`SHOW_COVER_PUB_TIME_DEFAULT = false`），严格保持既有卡片样式与行为；
 * - 开启后在视频封面右上角以深色半透胶囊清晰呈现发布时间（如「2天前」「11-24」「2025-11-24」），
 *   彻底解决多列模式不展示发布时间以及双列/大封面模式下长 UP 主昵称挤掉尾部时间的问题；
 * - 统一处理直播过滤、非发布时间语境屏蔽（如观看历史 `view_at` / 稍后再看 `add_at` / 收藏时间 `fav_time`）、
 *   紧凑封面尺寸适配、卡片底部重复时间去重以及 App 推荐流时间戳兜底解析。
 */

export const SHOW_COVER_PUB_TIME_DEFAULT: boolean = false;

export interface CoverPubTimeOptions {
  enabled: boolean;
  pubdate: number;
  isLive: boolean;
  allowCoverPubTime?: boolean;
  coverWidthVp?: number;
  compactGrid?: boolean;
  isCompactCover?: boolean;
  nowMs?: number;
}

export interface CoverPubTimePlan {
  showOnCover: boolean;
  text: string;
  compact: boolean;
  hideBottomDuplicate: boolean;
}

const EMPTY_COVER_PUB_TIME_PLAN: CoverPubTimePlan = {
  showOnCover: false,
  text: '',
  compact: false,
  hideBottomDuplicate: false
};

const MIN_VALID_UNIX_SEC: number = 946684800; // 2000-01-01 00:00:00 UTC

function padTwo(n: number): string {
  return n < 10 ? ('0' + String(n)) : String(n);
}

function parsePositiveUnixSec(raw: Object | undefined | null): number {
  if (raw === undefined || raw === null) {
    return 0;
  }
  let num: number = 0;
  if (typeof raw === 'number') {
    num = raw;
  } else if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed === '') {
      return 0;
    }
    num = Number(trimmed);
  } else {
    return 0;
  }
  if (!Number.isFinite(num) || num <= 0) {
    return 0;
  }
  const sec: number = num > 1000000000000 ? Math.floor(num / 1000) : Math.floor(num);
  return sec >= MIN_VALID_UNIX_SEC ? sec : 0;
}

/**
 * 格式化视频封面发布时间文案（与 Format.relativeTime 口径一致，并支持单测注入当前时间）：
 * - 60 秒内：「刚刚」（兼容轻微本地时钟偏移）
 * - 1 小时内：「N分钟前」
 * - 24 小时内：「N小时前」
 * - 7 天内：「N天前」
 * - 同年：「MM-DD」
 * - 跨年：「YYYY-MM-DD」
 */
export function formatCoverPubTimeText(unixSec: number, nowMs: number = Date.now()): string {
  if (!Number.isFinite(unixSec) || unixSec <= 0) {
    return '';
  }
  const safeNowMs: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : Date.now();
  const cleanSec: number = unixSec > 1000000000000 ? Math.floor(unixSec / 1000) : Math.floor(unixSec);
  if (cleanSec <= 0) {
    return '';
  }
  const nowSec: number = Math.floor(safeNowMs / 1000);
  const diff: number = nowSec - cleanSec;
  if (diff < 60) {
    return '刚刚';
  }
  if (diff < 3600) {
    return String(Math.floor(diff / 60)) + '分钟前';
  }
  if (diff < 86400) {
    return String(Math.floor(diff / 3600)) + '小时前';
  }
  if (diff < 86400 * 7) {
    return String(Math.floor(diff / 86400)) + '天前';
  }
  const d: Date = new Date(cleanSec * 1000);
  const now: Date = new Date(safeNowMs);
  const mon: string = padTwo(d.getMonth() + 1);
  const day: string = padTwo(d.getDate());
  if (d.getFullYear() === now.getFullYear()) {
    return mon + '-' + day;
  }
  return String(d.getFullYear()) + '-' + mon + '-' + day;
}

/**
 * 统一决策单张视频卡片的封面发布时间角标显示方案与底部重复文案抑制策略。
 */
export function resolveCoverPubTimePlan(opts: CoverPubTimeOptions): CoverPubTimePlan {
  if (!opts.enabled || opts.isLive || opts.allowCoverPubTime === false) {
    return EMPTY_COVER_PUB_TIME_PLAN;
  }
  const text: string = formatCoverPubTimeText(opts.pubdate, opts.nowMs);
  if (text === '') {
    return EMPTY_COVER_PUB_TIME_PLAN;
  }
  const widthCompact: boolean = opts.coverWidthVp !== undefined &&
    Number.isFinite(opts.coverWidthVp) &&
    opts.coverWidthVp > 0 &&
    opts.coverWidthVp < 156;
  const compact: boolean = opts.compactGrid === true || opts.isCompactCover === true || widthCompact;
  return {
    showOnCover: true,
    text: text,
    compact: compact,
    hideBottomDuplicate: true
  };
}

/**
 * 从 B 站 App 推荐流卡片对象（`/x/v2/feed/index`）防御性提取发布时间戳（秒）：
 * 依次尝试 `obj.pubdate` / `obj.ctime` / `args.pubdate` / `args.ctime` / `player_args.pubdate` / `player_args.ctime`，
 * 若接口未返回有效时间戳则回落 `0`（绝不伪造时间）。
 */
export function extractAppFeedPubdate(
  obj: Record<string, Object> | null,
  args: Record<string, Object> | null,
  playerArgs: Record<string, Object> | null
): number {
  const candidates: Array<Object | undefined | null> = [
    obj !== null ? obj['pubdate'] : undefined,
    obj !== null ? obj['ctime'] : undefined,
    args !== null ? args['pubdate'] : undefined,
    args !== null ? args['ctime'] : undefined,
    playerArgs !== null ? playerArgs['pubdate'] : undefined,
    playerArgs !== null ? playerArgs['ctime'] : undefined
  ];
  for (let i = 0; i < candidates.length; i++) {
    const sec: number = parsePositiveUnixSec(candidates[i]);
    if (sec > 0) {
      return sec;
    }
  }
  return 0;
}

/**
 * 视频封面右上角发布时间半透徽章：
 * - 封面顶部无底部渐变暗幕托底，采用 `#A6000000` 高对比暗底 + 极细微白边（`#2EFFFFFF`），
 *   与右下角叠加于底部渐变之上的时长胶囊视觉权重一致，无论纯白/亮黄字幕封面还是 AMOLED 纯黑封面均清晰可读；
 * - 全程 `HitTestMode.None` 透传手势，不影响封面点击与长按预览；`flexShrink(0)` 防止窄屏被左侧角标挤压截断。
 */
@Component
export struct CoverPubTimeBadge {
  @Prop text: string = '';
  @Prop compact: boolean = false;
  @Prop largeHero: boolean = false;

  build() {
    Text(this.text)
      .fontSize(this.largeHero ? 10 : (this.compact ? 8.5 : 9.5))
      .maxFontScale(this.compact ? 1.1 : 1.15)
      .fontWeight(FontWeight.Medium)
      .fontColor('#FAFFFFFF')
      .maxLines(1)
      .padding(this.largeHero
        ? { left: 7, right: 7, top: 2.5, bottom: 2.5 }
        : (this.compact
          ? { left: 4, right: 4, top: 1.5, bottom: 1.5 }
          : { left: 5, right: 5, top: 1.5, bottom: 1.5 }))
      .borderRadius(this.largeHero ? 6 : (this.compact ? 4 : 5))
      .backgroundColor('#A6000000')
      .border({ width: 0.5, color: '#2EFFFFFF' })
      .flexShrink(0)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityText('发布时间 ' + this.text)
  }
}
