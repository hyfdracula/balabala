import { CommentItem } from '../../common/Types';
import { AppSettings } from '../storage/PrefsStore';

export const DAFEIYU_MAX_WORDS: number = 1000;
export const DAFEIYU_MAX_NAMES: number = 1000;
export const DAFEIYU_MAX_ENTRY_LEN: number = 24;

export interface DafeiyuMatchResult {
  hit: boolean;
  reason: string;
}

export interface DafeiyuValidateResult {
  ok: boolean;
  word: string;
  msg: string;
}

// 正则元字符转义（必须在简繁字符类展开之前执行，避免展开出来的 [] 被转义）
const RE_ESC: RegExp = /[.*+?^${}()|[\]\\/-]/g;

// 预编译核心判定正则（零循环动态构造，简繁通吃：鱼/魚、鲸/鯨）
const RE_NAME: RegExp = /肥[鱼魚]/i;
const RE_BRAND: RegExp =
  /大肥[鱼魚]|肥[鱼魚]|[鲸鯨][鱼魚]|大肥[鲸鯨]|[鲸鯨][鱼魚]娘|本[鲸鯨]|本[鱼魚]|本肥[鱼魚]|主人/i;
const RE_CHAR: RegExp = /[鱼魚]|[鲸鯨]/;

// B 站楼中楼自动拼接的引用前缀：「回复 @xxx :」，判 @ 之前必须先剥离
const RE_QUOTE: RegExp = /^回复\s*@[\s\S]{0,40}?\s*[:：]\s*/;

// 真实 @ 提及：排除邮箱（12345@qq.com）与裸 @
const RE_AT: RegExp = /(?:^|[^\w.+-])@[\w\u4e00-\u9fa5\u3040-\u30ff\uac00-\ud7af-]/;

// 杀戮档：全角冒号/分号 + 直角引号 + 破折号/双连字符
const RE_KILLP: RegExp = /[：；「」]|[\u2014\u2015\u2500]|--/;

/**
 * 打击大肥鱼 Pro 确定性规则筛选引擎（对标 bilibili-dafeiyu-blocker）：
 * - 四档屏蔽强度：小杯（cup）/ 标准（standard）/ 杀戮（kill）/ 只屏蔽 @（atonly）；
 * - 三档楼中楼策略：只处理楼中楼（only）/ 整楼处理（whole）/ 不管楼中楼（none）；
 * - 简繁通吃（鱼↔魚、鲸↔鯨，不做全文转换，不误伤正常繁体评论）；
 * - 支持自定义屏蔽词（查正文）与自定义屏蔽用户名（查昵称），合并正则三态缓存，零热路径开销。
 */
export class DafeiyuRuleEngine {
  private static cachedWordsKey: string = '';
  private static cachedWordsRe: RegExp | null = null;
  private static cachedNamesKey: string = '';
  private static cachedNamesRe: RegExp | null = null;

  static normalizeEngine(raw: string): string {
    if (raw === 'dafeiyu' || raw === 'both' || raw === 'smart') {
      return raw;
    }
    return 'smart';
  }

  static normalizeTier(raw: string): string {
    if (raw === 'cup' || raw === 'standard' || raw === 'kill' || raw === 'atonly') {
      return raw;
    }
    return 'standard';
  }

  static normalizeSubMode(raw: string): string {
    if (raw === 'only' || raw === 'whole' || raw === 'none') {
      return raw;
    }
    return 'only';
  }

  static usesSmartEngine(engine: string): boolean {
    const e: string = DafeiyuRuleEngine.normalizeEngine(engine);
    return e === 'smart' || e === 'both';
  }

  static usesDafeiyuEngine(engine: string): boolean {
    const e: string = DafeiyuRuleEngine.normalizeEngine(engine);
    return e === 'dafeiyu' || e === 'both';
  }

  static engineLabel(engine: string): string {
    const e: string = DafeiyuRuleEngine.normalizeEngine(engine);
    if (e === 'dafeiyu') {
      return '大肥鱼规则 Pro';
    }
    if (e === 'both') {
      return '双引擎联合';
    }
    return '智能综合评分';
  }

  static tierLabel(tier: string): string {
    const t: string = DafeiyuRuleEngine.normalizeTier(tier);
    if (t === 'cup') {
      return '小杯';
    }
    if (t === 'kill') {
      return '杀戮';
    }
    if (t === 'atonly') {
      return '只屏蔽 @';
    }
    return '标准';
  }

  static tierDesc(tier: string): string {
    const t: string = DafeiyuRuleEngine.normalizeTier(tier);
    if (t === 'cup') {
      return '账号名含肥鱼，或正文含大肥鱼/肥鱼/鲸鱼/本鲸/本鱼/主人（简繁通吃）';
    }
    if (t === 'kill') {
      return '标准 + 单字鱼/鲸 + 全角：；/破折号——/直角引号「」（强力清理，可能误伤正常评论）';
    }
    if (t === 'atonly') {
      return '仅拦截正文真实 @某人（自定义屏蔽词、自定义用户名与内置肥鱼名仍生效）';
    }
    return '小杯 + 所有正文真实 @某人（自动忽略「回复 @xxx :」与邮箱地址）';
  }

  static subModeLabel(sub: string): string {
    const s: string = DafeiyuRuleEngine.normalizeSubMode(sub);
    if (s === 'whole') {
      return '整楼处理';
    }
    if (s === 'none') {
      return '不管楼中楼';
    }
    return '只处理楼中楼';
  }

  static subModeDesc(sub: string): string {
    const s: string = DafeiyuRuleEngine.normalizeSubMode(sub);
    if (s === 'whole') {
      return '主楼或楼中楼任意命中即整楼折叠/隐藏，彻底避免空楼';
    }
    if (s === 'none') {
      return '仅检测一级主楼，楼中楼回复原样保留';
    }
    return '主楼命中整楼处理；仅楼中楼命中时只处理该条楼中楼并修正回复数';
  }

  static shortStatusLabel(cfg: AppSettings): string {
    if (cfg.aiCommentFilterMode === 'off') {
      return '已关闭';
    }
    const modeTag: string = cfg.aiCommentFilterMode === 'hide'
      ? '隐藏'
      : (cfg.aiCommentFilterMode === 'tag' ? '标标签' : '折叠');
    const e: string = DafeiyuRuleEngine.normalizeEngine(cfg.aiCommentEngine);
    if (e === 'dafeiyu') {
      return '规则·' + DafeiyuRuleEngine.tierLabel(cfg.dafeiyuTier) + ' · ' + modeTag;
    }
    if (e === 'both') {
      return '双引擎·' + DafeiyuRuleEngine.tierLabel(cfg.dafeiyuTier) + ' · ' + modeTag;
    }
    return '智能评分 · ' + modeTag;
  }

  static compactTag(cfg: AppSettings): string {
    if (cfg.aiCommentFilterMode === 'off') {
      return '净化关';
    }
    const e: string = DafeiyuRuleEngine.normalizeEngine(cfg.aiCommentEngine);
    if (e === 'dafeiyu') {
      return '规则·' + DafeiyuRuleEngine.tierLabel(cfg.dafeiyuTier);
    }
    if (e === 'both') {
      return '双引擎·' + DafeiyuRuleEngine.tierLabel(cfg.dafeiyuTier);
    }
    return '智能评分';
  }

  /** 将「鱼/魚」「鲸/鯨」双向展开为简繁字符类，必须在元字符转义后调用 */
  static expandS2T(escaped: string): string {
    let out: string = '';
    for (let i = 0; i < escaped.length; i++) {
      const ch: string = escaped.charAt(i);
      if (ch === '鱼' || ch === '魚') {
        out += '[鱼魚]';
      } else if (ch === '鲸' || ch === '鯨') {
        out += '[鲸鯨]';
      } else {
        out += ch;
      }
    }
    return out;
  }

  static escapeRe(raw: string): string {
    return raw.replace(RE_ESC, '\\$&');
  }

  static buildWordsRe(list: string[]): RegExp | null {
    if (list.length === 0) {
      return null;
    }
    const parts: string[] = [];
    for (let i = 0; i < list.length; i++) {
      const w: string = list[i].trim();
      if (w !== '') {
        parts.push(DafeiyuRuleEngine.expandS2T(DafeiyuRuleEngine.escapeRe(w)));
      }
    }
    if (parts.length === 0) {
      return null;
    }
    try {
      return new RegExp(parts.join('|'), 'i');
    } catch (_e) {
      // 异常时退回不展开的纯转义版本
      const plain: string[] = [];
      for (let i = 0; i < list.length; i++) {
        const w: string = list[i].trim();
        if (w !== '') {
          plain.push(DafeiyuRuleEngine.escapeRe(w));
        }
      }
      if (plain.length === 0) {
        return null;
      }
      try {
        return new RegExp(plain.join('|'), 'i');
      } catch (_e2) {
        return null;
      }
    }
  }

  /** 清洗并去重词表（去空白、截断 24 字、大小写不敏感去重、限制上限） */
  static cleanList(raw: string[], cap: number = DAFEIYU_MAX_WORDS): string[] {
    const out: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < raw.length && out.length < cap; i++) {
      const cleaned: string = raw[i].trim().replace(/\s+/g, ' ').slice(0, DAFEIYU_MAX_ENTRY_LEN);
      if (cleaned === '') {
        continue;
      }
      const low: string = cleaned.toLowerCase();
      if (seen.has(low)) {
        continue;
      }
      seen.add(low);
      out.push(cleaned);
    }
    return out;
  }

  static validateEntry(raw: string, existing: string[], cap: number, unit: string): DafeiyuValidateResult {
    const w: string = raw.trim().replace(/\s+/g, ' ');
    if (w === '') {
      return { ok: false, word: '', msg: unit + '不能为空' };
    }
    if (w.length > DAFEIYU_MAX_ENTRY_LEN) {
      return { ok: false, word: '', msg: '单个' + unit + '最多 ' + DAFEIYU_MAX_ENTRY_LEN + ' 个字' };
    }
    if (existing.length >= cap) {
      return { ok: false, word: '', msg: '最多添加 ' + cap + ' 个' + unit };
    }
    const low: string = w.toLowerCase();
    for (let i = 0; i < existing.length; i++) {
      if (existing[i].toLowerCase() === low) {
        return { ok: false, word: '', msg: '该' + unit + '已存在' };
      }
    }
    return { ok: true, word: w, msg: '' };
  }

  /** 剥掉 B 站楼中楼自动拼接的「回复 @xxx :」前缀 */
  static stripQuotePrefix(full: string): string {
    if (full.length >= 2 && full.charCodeAt(0) === 0x56DE && full.charCodeAt(1) === 0x590D) {
      const m: RegExpExecArray | null = RE_QUOTE.exec(full);
      if (m !== null) {
        return full.slice(m[0].length);
      }
    }
    return full;
  }

  /** 快速路径判真实 @某人（忽略邮箱等裸 @） */
  static hasAtMention(body: string): boolean {
    return body.indexOf('@') >= 0 && RE_AT.test(body);
  }

  private static normalizeFishChars(s: string): string {
    return s.toLowerCase().replace(/魚/g, '鱼').replace(/鯨/g, '鲸');
  }

  private static fallbackMatchList(text: string, list: string[]): boolean {
    if (text === '' || list.length === 0) {
      return false;
    }
    const hay: string = DafeiyuRuleEngine.normalizeFishChars(text);
    for (let i = 0; i < list.length; i++) {
      const needle: string = DafeiyuRuleEngine.normalizeFishChars(list[i].trim());
      if (needle !== '' && hay.indexOf(needle) >= 0) {
        return true;
      }
    }
    return false;
  }

  private static getCustomWordsRe(words: string[]): RegExp | null {
    if (words.length === 0) {
      return null;
    }
    const key: string = words.join('\u0001');
    if (key !== DafeiyuRuleEngine.cachedWordsKey) {
      DafeiyuRuleEngine.cachedWordsKey = key;
      DafeiyuRuleEngine.cachedWordsRe = DafeiyuRuleEngine.buildWordsRe(words);
    }
    return DafeiyuRuleEngine.cachedWordsRe;
  }

  private static getCustomNamesRe(names: string[]): RegExp | null {
    if (names.length === 0) {
      return null;
    }
    const key: string = names.join('\u0001');
    if (key !== DafeiyuRuleEngine.cachedNamesKey) {
      DafeiyuRuleEngine.cachedNamesKey = key;
      DafeiyuRuleEngine.cachedNamesRe = DafeiyuRuleEngine.buildWordsRe(names);
    }
    return DafeiyuRuleEngine.cachedNamesRe;
  }

  /**
   * 大肥鱼规则唯一判定入口（优先级严格对齐 bilibili-dafeiyu-blocker）：
   * 0. 自定义屏蔽用户名 / 内置账号名含「肥鱼」（简繁通吃，全档位生效）
   * 1. 自定义屏蔽词（简繁鱼/鲸通吃，全档位生效）
   * 2. 「只屏蔽 @」档：仅看剥离引用前缀后的真实 @某人
   * 3. 品牌词（大肥鱼/肥鱼/鲸鱼/大肥鲸/鲸鱼娘/本鲸/本鱼/本肥鱼/主人，简繁通吃）
   * 4. 「小杯」档到此为止
   * 5. 正文真实 @某人
   * 6. 「标准」档到此为止
   * 7. 杀戮单字（鱼/魚/鲸/鯨）
   * 8. 杀戮标点（：；「」——--）
   */
  static match(comment: CommentItem, cfg: AppSettings): DafeiyuMatchResult {
    const uname: string = comment.uname !== undefined ? comment.uname.trim() : '';
    if (uname !== '') {
      if (cfg.dafeiyuNames.length > 0) {
        const nameRe: RegExp | null = DafeiyuRuleEngine.getCustomNamesRe(cfg.dafeiyuNames);
        if (nameRe !== null ? nameRe.test(uname) : DafeiyuRuleEngine.fallbackMatchList(uname, cfg.dafeiyuNames)) {
          return { hit: true, reason: '自定义屏蔽用户名' };
        }
      }
      if (RE_NAME.test(uname)) {
        return { hit: true, reason: '账号名含肥鱼' };
      }
    }

    const full: string = comment.content !== undefined ? comment.content : '';
    if (full !== '' && cfg.dafeiyuWords.length > 0) {
      const wordRe: RegExp | null = DafeiyuRuleEngine.getCustomWordsRe(cfg.dafeiyuWords);
      if (wordRe !== null ? wordRe.test(full) : DafeiyuRuleEngine.fallbackMatchList(full, cfg.dafeiyuWords)) {
        return { hit: true, reason: '自定义大肥鱼词' };
      }
    }

    const tier: string = DafeiyuRuleEngine.normalizeTier(cfg.dafeiyuTier);
    const body: string = DafeiyuRuleEngine.stripQuotePrefix(full);

    if (tier === 'atonly') {
      if (DafeiyuRuleEngine.hasAtMention(body)) {
        return { hit: true, reason: '只屏蔽@命中' };
      }
      return { hit: false, reason: '' };
    }

    if (full !== '' && RE_BRAND.test(full)) {
      return { hit: true, reason: '命中大肥鱼关键词' };
    }
    if (tier === 'cup') {
      return { hit: false, reason: '' };
    }

    if (DafeiyuRuleEngine.hasAtMention(body)) {
      return { hit: true, reason: '正文含@提及' };
    }
    if (tier === 'standard') {
      return { hit: false, reason: '' };
    }

    // 杀戮档
    if (full !== '' && RE_CHAR.test(full)) {
      return { hit: true, reason: '杀戮档·单字鱼/鲸' };
    }
    if (full !== '' && RE_KILLP.test(full)) {
      return { hit: true, reason: '杀戮档·AI标点' };
    }
    return { hit: false, reason: '' };
  }
}
