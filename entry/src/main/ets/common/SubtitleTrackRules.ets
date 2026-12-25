import { SubtitleTrackMeta } from './Types';

/**
 * 字幕轨道 URL 规范化、AI 生成来源识别、解析与展示文案纯逻辑规则模块（零 HarmonyOS SDK 依赖，可直接由 Node 单测执行）：
 * - 统一规范化 B 站官方 / AI 外挂字幕链接（补齐 `//` 并升级 `http://*.hdslb.com` / `http://*.bilibili.com` 为 `https://`）；
 * - 统一解析 B 站 `/x/player/wbi/v2` 返回的 `type`（0=人工CC / 1=AI）、`ai_type`（0=语音识别 / 1=AI翻译）、
 *   `ai_status`（0=无 / 1=Exposure / 2=Assist）、`lan`（如 `ai-zh`）与 `subtitle_url`（`aisubtitle.hdslb.com`），
 *   防止仅因 B 站新版接口将 `lan_doc` 简化为「中文」而丢失 AI 标识；
 * - 统一收口全站字幕选轨优先级（人工 CC > AI 字幕）与各端 UI / Toast / 无障碍文案，杜绝人工 CC 与 AI 字幕混淆。
 */

const RE_STANDALONE_AI_TOKEN: RegExp = /(?:^|[^a-zA-Z])ai(?:$|[^a-zA-Z])/i;

function readSubtitleStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function readSubtitleInt(v: Object | undefined | null, fallback: number): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  if (typeof v === 'string') {
    const clean: string = v.trim();
    if (clean !== '') {
      const n: number = Number(clean);
      if (Number.isFinite(n)) {
        return Math.floor(n);
      }
    }
  }
  return fallback;
}

/**
 * 规范化 B 站官方 / AI 外挂字幕下载链接（#600 x #602 统一收口）：
 * - 补齐协议相对链接 `//...` 为 `https://...`；
 * - 将 `http://*.hdslb.com` / `http://*.bilibili.com` 升级为 `https://`，降低弱网或代理下明文被拦概率。
 */
export function normalizeSubtitleUrl(rawUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed === '') {
    return '';
  }
  if (trimmed.startsWith('//')) {
    return 'https:' + trimmed;
  }
  const low: string = trimmed.toLowerCase();
  if (low.startsWith('http://')) {
    const rest: string = trimmed.substring(7);
    const slashIdx: number = rest.indexOf('/');
    const host: string = (slashIdx >= 0 ? rest.substring(0, slashIdx) : rest).toLowerCase();
    if (host.endsWith('.hdslb.com') || host === 'hdslb.com' ||
      host.endsWith('.bilibili.com') || host === 'bilibili.com') {
      return 'https://' + rest;
    }
  }
  return trimmed;
}

/**
 * 判断单条字幕轨是否属于 AI 生成（包含 B 站官方 AI 识别/翻译字幕与本机 AI 语音转写轨）：
 * - 显式 `isAi === true` 直接命中；
 * - 官方结构化字段：`subtitleType === 1`（SubtitleType.AI）、`aiType > 0`（AI 翻译等）、`aiStatus > 0`（Exposure/Assist）；
 * - 本地语音转写虚拟轨：`id === 'asr_local'` / `id === '__asr_local__'` / `lan === 'asr_local'` / `url === '__asr__'`；
 * - 语言代码前缀：`ai` / `ai-*` / `ai_*`（如 `ai-zh`、`ai-en`）；
 * - 官方 AI 字幕 CDN 地址：`aisubtitle.hdslb.com` 或 `/bfs/ai_subtitle/`；
 * - 文案兜底：含「自动生成」「自动翻译」「机器翻译」「机翻」「自动」或独立英文词 `AI`（避免误伤 `Thai` / `Taiwan`）。
 * - 离线缓存字幕（`__offline_cached__`）因未知原始来源，默认不误标 AI。
 */
export function isAiGeneratedSubtitleTrack(track: SubtitleTrackMeta | null | undefined): boolean {
  if (track === null || track === undefined) {
    return false;
  }
  if (track.isAi === true) {
    return true;
  }
  const id: string = (track.id || '').trim().toLowerCase();
  const lan: string = (track.lan || '').trim().toLowerCase();
  const url: string = (track.url || '').trim().toLowerCase();
  const doc: string = (track.lanDoc || '').trim();

  if (id === 'asr_local' || id === '__asr_local__' || lan === 'asr_local' || url === '__asr__') {
    return true;
  }
  if (track.subtitleType !== undefined && Number.isFinite(track.subtitleType) && Math.floor(track.subtitleType) === 1) {
    return true;
  }
  if (track.aiType !== undefined && Number.isFinite(track.aiType) && Math.floor(track.aiType) > 0) {
    return true;
  }
  if (track.aiStatus !== undefined && Number.isFinite(track.aiStatus) && Math.floor(track.aiStatus) > 0) {
    return true;
  }
  if (lan === 'ai' || lan.startsWith('ai-') || lan.startsWith('ai_')) {
    return true;
  }
  if (url.indexOf('aisubtitle.hdslb.com') >= 0 || url.indexOf('/bfs/ai_subtitle/') >= 0) {
    return true;
  }
  if (
    doc.indexOf('自动生成') >= 0 ||
    doc.indexOf('自动翻译') >= 0 ||
    doc.indexOf('机器翻译') >= 0 ||
    doc.indexOf('机翻') >= 0 ||
    doc.indexOf('自动') >= 0
  ) {
    return true;
  }
  return RE_STANDALONE_AI_TOKEN.test(doc);
}

/**
 * 解析 B 站 `/x/player/wbi/v2` `data.subtitle.subtitles[]` 单条原始对象为强类型 `SubtitleTrackMeta`：
 * - 完整保留 `type`、`ai_type`、`ai_status` 并实时结算 `isAi`；
 * - 经 `normalizeSubtitleUrl` 规范化 `//` 及 B 站/hdslb `http://` 链接，无有效地址时返回 `null`。
 */
export function parseBiliSubtitleTrackMeta(raw: Record<string, Object> | null): SubtitleTrackMeta | null {
  if (raw === null) {
    return null;
  }
  const url: string = normalizeSubtitleUrl(readSubtitleStr(raw['subtitle_url']));
  if (url === '') {
    return null;
  }
  const lan: string = readSubtitleStr(raw['lan']).trim();
  const rawDoc: string = readSubtitleStr(raw['lan_doc']).trim();
  const lanDoc: string = rawDoc !== '' ? rawDoc : lan;
  const idStr: string = readSubtitleStr(raw['id_str']).trim();
  const idVal: string = idStr !== '' ? idStr : readSubtitleStr(raw['id']).trim();
  const subtitleType: number = readSubtitleInt(raw['type'], 0);
  const aiType: number = readSubtitleInt(raw['ai_type'], 0);
  const aiStatus: number = readSubtitleInt(raw['ai_status'], 0);

  const meta: SubtitleTrackMeta = {
    id: idVal,
    lan: lan,
    lanDoc: lanDoc,
    url: url,
    subtitleType: subtitleType,
    aiType: aiType,
    aiStatus: aiStatus
  };
  meta.isAi = isAiGeneratedSubtitleTrack(meta);
  return meta;
}

/** 返回字幕轨基础展示名称（优先 `lanDoc`，空时回退 `lan`）。 */
export function subtitleTrackDisplayBaseLabel(track: SubtitleTrackMeta | null | undefined): string {
  if (track === null || track === undefined) {
    return '';
  }
  const doc: string = (track.lanDoc || '').trim();
  if (doc !== '') {
    return doc;
  }
  return (track.lan || '').trim();
}

/** 返回字幕轨 AI 标识角标文案（AI 字幕返回 `'AI'`，人工 CC 返回空串）。 */
export function subtitleTrackAiBadgeText(track: SubtitleTrackMeta | null | undefined): string {
  return isAiGeneratedSubtitleTrack(track) ? 'AI' : '';
}

/**
 * 格式化纯文本上下文（Toast 提示、Story 更多状态行等无独立图标场景）中的字幕轨名称：
 * - 人工 CC 保持原样（如「中文（简体）」「English」）；
 * - AI 字幕若原名未包含独立 `AI` 字样，则补齐清晰的「AI」后缀/融合括注，如：
 *   - 「中文」 -> 「中文（AI）」
 *   - 「中文（自动生成）」 -> 「中文（AI · 自动生成）」
 *   - 「语音转写（已缓存）」 -> 「语音转写（AI · 已缓存）」
 *   - 「中文（AI）」 -> 「中文（AI）」（幂等，不重复追加）
 */
export function formatSubtitleTrackPlainLabel(track: SubtitleTrackMeta | null | undefined): string {
  const base: string = subtitleTrackDisplayBaseLabel(track);
  if (base === '' || !isAiGeneratedSubtitleTrack(track)) {
    return base;
  }
  if (RE_STANDALONE_AI_TOKEN.test(base)) {
    return base;
  }
  const cnOpenIdx: number = base.lastIndexOf('（');
  if (cnOpenIdx >= 0 && base.endsWith('）') && cnOpenIdx < base.length - 2) {
    const head: string = base.slice(0, cnOpenIdx);
    const inside: string = base.slice(cnOpenIdx + 1, base.length - 1).trim();
    return head + '（AI · ' + inside + '）';
  }
  const asciiOpenIdx: number = base.lastIndexOf('(');
  if (asciiOpenIdx >= 0 && base.endsWith(')') && asciiOpenIdx < base.length - 2) {
    const head: string = base.slice(0, asciiOpenIdx);
    const inside: string = base.slice(asciiOpenIdx + 1, base.length - 1).trim();
    return head + '(AI · ' + inside + ')';
  }
  return base + '（AI）';
}

/** 生成字幕轨无障碍读屏文案（显式播报 AI 生成来源与选中状态）。 */
export function subtitleTrackA11yLabel(
  track: SubtitleTrackMeta | null | undefined,
  rolePrefix: string = '',
  selected: boolean = false
): string {
  const base: string = subtitleTrackDisplayBaseLabel(track);
  if (base === '') {
    return '';
  }
  const parts: string[] = [];
  parts.push(rolePrefix !== '' ? (rolePrefix + base) : base);
  if (isAiGeneratedSubtitleTrack(track)) {
    parts.push('AI 生成字幕');
  }
  if (selected) {
    parts.push('已选中');
  }
  return parts.join('，');
}
