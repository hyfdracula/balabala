/**
 * 视频封面播放量决策引擎、多源计数解析与共享 UI 徽章（零 HarmonyOS SDK 运行期依赖）：
 * - 默认开启（`SHOW_COVER_VIEW_COUNT_DEFAULT = true`），覆盖双列、三列、长条、大封面、动态、
 *   播放页合集选集封面与稍后再看预览封面，彻底解决三列/紧凑网格下封面左下角播放量缺失问题；
 * - 同步提供设置开关 `showCoverViewCount`，允许偏好极简封面的用户一键隐藏全站封面播放量；
 * - 统一处理直播过滤、紧凑尺寸三档排版（`normal` / `compact` / `micro`）、中文后缀计数解析
 *   （如「356观看」「1.8万观看」「1,234次播放」）、Web/App 推荐流多字段兜底以及播放页首帧播放量回退。
 */

export const SHOW_COVER_VIEW_COUNT_DEFAULT: boolean = true;

export type CoverViewCountTier = 'normal' | 'compact' | 'micro';

export interface CoverViewCountOptions {
  enabled: boolean;
  viewCount?: number;
  rawText?: string;
  isLive: boolean;
  coverWidthVp?: number;
  compactGrid?: boolean;
  isCompactCover?: boolean;
}

export interface CoverViewCountPlan {
  showOnCover: boolean;
  text: string;
  tier: CoverViewCountTier;
  iconSize: number;
  fontSize: number;
  maxFontScale: number;
  gap: number;
  a11yText: string;
}

const EMPTY_COVER_VIEW_COUNT_PLAN: CoverViewCountPlan = {
  showOnCover: false,
  text: '',
  tier: 'normal',
  iconSize: 11,
  fontSize: 10.5,
  maxFontScale: 1.15,
  gap: 2.5,
  a11yText: ''
};

/**
 * 格式化数值播放量文案（与 `Format.count` 口径完全一致；`<= 0` 或非有限数返回空串避免误显「0」）。
 */
export function formatCoverViewCount(count: number): string {
  if (!Number.isFinite(count) || count <= 0) {
    return '';
  }
  if (count >= 100000000) {
    return (count / 100000000).toFixed(1) + '亿';
  }
  if (count >= 10000) {
    return (count / 10000).toFixed(1) + '万';
  }
  return String(Math.floor(count));
}

/**
 * 规范化预格式化播放量文案（供动态流 `videoPlayText` 等字符串来源复用）：
 * - 剔除冗余中文尾缀（「次观看」「观看」「次播放」「播放」），与播放图标组合呈现更紧凑清晰；
 * - 空串、「-」、「0」「0播放」「0观看」统一归空隐藏。
 */
export function normalizeCoverViewCountText(raw: string | undefined): string {
  if (raw === undefined) {
    return '';
  }
  let s: string = raw.trim();
  if (s === '' || s === '-') {
    return '';
  }
  s = s.replace(/(?:次观看|次播放|观看|播放)$/g, '').trim();
  if (s === '' || s === '-' || s === '0' || s === '0.0' || s === '0万' || s === '0.0万') {
    return '';
  }
  if (/^0+(?:\.0+)?$/.test(s)) {
    return '';
  }
  return s;
}

/**
 * 解析 B 站接口返回的播放量/互动计数（支持纯数字、千分位逗号、万/亿单位以及带中文后缀的小于 1 万文案，
 * 如 `356观看`、`890播放`、`1,234次播放`、`1.8万观看`、`2.5亿`）。
 */
export function parseFeedCountText(v: Object | undefined | null): number {
  if (typeof v === 'number') {
    return Number.isFinite(v) && v > 0 ? Math.floor(v) : 0;
  }
  if (typeof v !== 'string') {
    return 0;
  }
  const s: string = v.trim().replace(/,/g, '');
  if (s === '' || s === '-') {
    return 0;
  }
  if (s.indexOf('亿') >= 0) {
    const n: number = Number(s.replace(/亿.*/g, '').trim());
    return Number.isFinite(n) && n > 0 ? Math.round(n * 100000000) : 0;
  }
  if (s.indexOf('万') >= 0) {
    const n: number = Number(s.replace(/万.*/g, '').trim());
    return Number.isFinite(n) && n > 0 ? Math.round(n * 10000) : 0;
  }
  const direct: number = Number(s);
  if (Number.isFinite(direct) && direct > 0) {
    return Math.floor(direct);
  }
  const cleaned: string = s.replace(/(?:次观看|次播放|观看|播放|弹幕|点赞|赞|人|次)$/g, '').trim();
  if (cleaned === '') {
    return 0;
  }
  const n: number = Number(cleaned);
  return Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
}

/**
 * 从标准稿件对象（Web 推荐 / 热门 / 排行 / 搜索 / 相关推荐）提取播放量：
 * 优先取 `stat.view`，当 `stat` 存在但 `stat.view` 缺省或为 0 时自动回退 `raw.play` / `raw.view`。
 */
export function extractStandardFeedViewCount(
  stat: Record<string, Object> | null,
  raw: Record<string, Object> | null
): number {
  const candidates: Array<Object | undefined | null> = [
    stat !== null ? stat['view'] : undefined,
    stat !== null ? stat['play'] : undefined,
    raw !== null ? raw['play'] : undefined,
    raw !== null ? raw['view'] : undefined
  ];
  for (let i = 0; i < candidates.length; i++) {
    const n: number = parseFeedCountText(candidates[i]);
    if (n > 0) {
      return n;
    }
  }
  return 0;
}

function isNonPlayLeftSlotDesc(desc: string): boolean {
  if (desc === '') {
    return false;
  }
  if (desc.indexOf('观看') >= 0 || desc.indexOf('播放') >= 0) {
    return false;
  }
  return desc.indexOf('弹幕') >= 0 ||
    desc.indexOf('点赞') >= 0 ||
    desc.indexOf('评论') >= 0 ||
    desc.indexOf('追番') >= 0 ||
    desc.indexOf('在线') >= 0;
}

/**
 * 从 B 站 App 推荐流卡片对象（`/x/v2/feed/index`）防御性提取播放量：
 * - 优先解析 `cover_left_text_1`（当 `cover_left_1_content_description` 明确标识为弹幕/点赞/评论等非播放字段时跳过）；
 * - 若 `cover_left_text_1` 缺失或非播放字段，依次回退 `stat.view` / `player_args.view` / `obj.play` / `obj.view` / 描述文本。
 */
export function extractAppFeedViewCount(
  obj: Record<string, Object> | null,
  appStat: Record<string, Object> | null,
  playerArgs: Record<string, Object> | null
): number {
  const desc1Raw: Object | undefined | null = obj !== null ? obj['cover_left_1_content_description'] : undefined;
  const desc1: string = typeof desc1Raw === 'string' ? desc1Raw.trim() : '';
  const skipLeft1: boolean = isNonPlayLeftSlotDesc(desc1);
  if (!skipLeft1 && obj !== null) {
    const left1: number = parseFeedCountText(obj['cover_left_text_1']);
    if (left1 > 0) {
      return left1;
    }
  }
  const fallbacks: Array<Object | undefined | null> = [
    appStat !== null ? appStat['view'] : undefined,
    appStat !== null ? appStat['play'] : undefined,
    playerArgs !== null ? playerArgs['view'] : undefined,
    playerArgs !== null ? playerArgs['play'] : undefined,
    obj !== null ? obj['play'] : undefined,
    obj !== null ? obj['view'] : undefined,
    (!skipLeft1 && desc1 !== '') ? desc1 : undefined
  ];
  for (let i = 0; i < fallbacks.length; i++) {
    const n: number = parseFeedCountText(fallbacks[i]);
    if (n > 0) {
      return n;
    }
  }
  return 0;
}

/**
 * 解析播放页简介区即时展示播放量：
 * 详情接口返回后优先采用最新权威 `detailViewCount`；详情尚未返回或离线/弱网失败时回退入口卡片传入的 `paramViewCount`，
 * 避免进入播放页瞬间播放量空白或闪烁。
 */
export function resolvePlayerIntroViewCount(
  detailViewCount: number | undefined,
  paramViewCount: number | undefined
): number {
  if (detailViewCount !== undefined && Number.isFinite(detailViewCount) && detailViewCount > 0) {
    return Math.floor(detailViewCount);
  }
  if (paramViewCount !== undefined && Number.isFinite(paramViewCount) && paramViewCount > 0) {
    return Math.floor(paramViewCount);
  }
  return 0;
}

/**
 * 统一决策单张视频封面左下角播放量徽章的可见性、展示文案与三档紧凑排版尺寸：
 * - `micro`（三列窄卡 / 宽度 < 120vp）：字号 9vp、图标 9.5vp、最大字体倍率 1.08，确保 326vp~440vp 三列封面与右下角时长零碰撞；
 * - `compact`（紧凑列表缩略图 / 宽屏三列 / 宽度 < 156vp）：字号 9.5vp、图标 10vp、最大字体倍率 1.12；
 * - `normal`（常规双列 / 大封面 / 宽列表）：字号 10.5vp、图标 11vp、最大字体倍率 1.15。
 */
export function resolveCoverViewCountPlan(opts: CoverViewCountOptions): CoverViewCountPlan {
  if (!opts.enabled || opts.isLive) {
    return EMPTY_COVER_VIEW_COUNT_PLAN;
  }
  let text: string = '';
  if (opts.viewCount !== undefined && Number.isFinite(opts.viewCount) && opts.viewCount > 0) {
    text = formatCoverViewCount(opts.viewCount);
  } else if (opts.rawText !== undefined) {
    text = normalizeCoverViewCountText(opts.rawText);
  }
  if (text === '') {
    return EMPTY_COVER_VIEW_COUNT_PLAN;
  }

  const hasValidW: boolean = opts.coverWidthVp !== undefined &&
    Number.isFinite(opts.coverWidthVp) &&
    opts.coverWidthVp > 0;
  const widthMicro: boolean = hasValidW && (opts.coverWidthVp as number) < 120;
  const widthCompact: boolean = hasValidW && (opts.coverWidthVp as number) < 156;
  const grid3Micro: boolean = opts.compactGrid === true && (!hasValidW || (opts.coverWidthVp as number) < 142);

  let tier: CoverViewCountTier = 'normal';
  if (grid3Micro || widthMicro) {
    tier = 'micro';
  } else if (opts.compactGrid === true || opts.isCompactCover === true || widthCompact) {
    tier = 'compact';
  }

  if (tier === 'micro') {
    return {
      showOnCover: true,
      text: text,
      tier: 'micro',
      iconSize: 9.5,
      fontSize: 9,
      maxFontScale: 1.08,
      gap: 1.5,
      a11yText: '播放量 ' + text
    };
  }
  if (tier === 'compact') {
    return {
      showOnCover: true,
      text: text,
      tier: 'compact',
      iconSize: 10,
      fontSize: 9.5,
      maxFontScale: 1.12,
      gap: 2,
      a11yText: '播放量 ' + text
    };
  }
  return {
    showOnCover: true,
    text: text,
    tier: 'normal',
    iconSize: 11,
    fontSize: 10.5,
    maxFontScale: 1.15,
    gap: 2.5,
    a11yText: '播放量 ' + text
  };
}

/**
 * 视频封面左下角共享播放量徽章：
 * - 图标固定不收缩（`flexShrink(0)`），数字自动限宽并省略号兜底（`constraintSize({ minWidth: 0 })` + `flexShrink(1)`），
 *   即使在 326vp 折叠外屏三列或超大系统字号下也绝不挤压右下角时长胶囊；
 * - 叠加微距柔和暗阴影配合封面底部暗渐变，在纯白/亮黄字幕封面上依然高对比可读；
 * - 全程 `HitTestMode.None` 透传点击与长按预览手势。
 */
@Reusable
@Component
export struct CoverViewCountBadge {
  @Prop text: string = '';
  @Prop iconSize: number = 11;
  @Prop fontSize: number = 10.5;
  @Prop maxFontScale: number = 1.15;
  @Prop gap: number = 2.5;

  aboutToReuse(params: Record<string, Object>): void {
    const nextText: string | undefined = params['text'] as string | undefined;
    if (nextText !== undefined) {
      this.text = nextText;
    }
    const nextIconSize: number | undefined = params['iconSize'] as number | undefined;
    if (nextIconSize !== undefined) {
      this.iconSize = nextIconSize;
    }
    const nextFontSize: number | undefined = params['fontSize'] as number | undefined;
    if (nextFontSize !== undefined) {
      this.fontSize = nextFontSize;
    }
    const nextMaxFontScale: number | undefined = params['maxFontScale'] as number | undefined;
    if (nextMaxFontScale !== undefined) {
      this.maxFontScale = nextMaxFontScale;
    }
    const nextGap: number | undefined = params['gap'] as number | undefined;
    if (nextGap !== undefined) {
      this.gap = nextGap;
    }
  }

  build() {
    Row({ space: this.gap }) {
      SymbolGlyph($r('sys.symbol.play_circle'))
        .fontSize(this.iconSize)
        .maxFontScale(this.maxFontScale)
        .fontColor(['#FAFFFFFF'])
        .flexShrink(0)
      Text(this.text)
        .fontSize(this.fontSize)
        .maxFontScale(this.maxFontScale)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FAFFFFFF')
        .textShadow({ radius: 2, color: '#99000000', offsetX: 0, offsetY: 0.5 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 0 })
        .flexShrink(1)
    }
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minWidth: 0 })
    .flexShrink(1)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityText('播放量 ' + this.text)
  }
}
