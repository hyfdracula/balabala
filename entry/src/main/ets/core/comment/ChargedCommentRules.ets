import { CommentItem } from '../../common/Types';

/**
 * B 站评论区「充电评论」识别、文案规范化与视觉配色纯规则模块（零 HarmonyOS SDK 依赖，支持 Node 单测直验）：
 * - 统一覆盖 B 站三类权威来源：
 *   1. 客户端 gRPC `ReplyControl` field 31（`charged_desc`，实测返回 `'充电评论'`）；
 *   2. Web/App `reply_control.charged_desc` 或 `card_label[].text_content` 含 `'充电'` 文案；
 *   3. Web REST 评论条目 `attr` 64 位属性掩码第 32 位（`0x100000000` / `4294967296`，实测所有通过「充电评论」发出的评论该位恒为 1，
 *      且 Web REST `/x/v2/reply/wbi/main` 与 `/x/v2/reply/reply` 不下发 `charged_desc` / 充电 `card_label`，必须走 64 位安全位检）。
 * - 严禁使用 JS/ArkTS 32 位位运算（`attr >> 32` 会按模 32 回绕到 bit 0 导致严重误判），统一使用 `BigInt` 安全移位。
 */

export const CHARGED_COMMENT_ATTR_BIT: number = 32;
export const CHARGED_COMMENT_ATTR_MIN_VAL: number = 4294967296; // 2^32
export const DEFAULT_CHARGED_COMMENT_LABEL: string = '充电评论';
export const COMPACT_CHARGED_COMMENT_LABEL: string = '充电';

/**
 * 64 位安全检测 B 站评论 `attr` 属性掩码是否置位第 32 位（充电评论标志位）。
 * 兼容 `number`、`bigint` 与纯十进制数字字符串，规避 JS/ArkTS 32 位位运算回绕缺陷。
 */
export function hasChargedReplyAttrBit(rawAttr: Object | undefined | null): boolean {
  if (rawAttr === undefined || rawAttr === null) {
    return false;
  }
  if (typeof rawAttr === 'bigint') {
    return rawAttr > 0n && ((rawAttr >> 32n) & 1n) === 1n;
  }
  if (typeof rawAttr === 'number') {
    if (!Number.isFinite(rawAttr) || rawAttr < CHARGED_COMMENT_ATTR_MIN_VAL) {
      return false;
    }
    try {
      const bi: bigint = BigInt(Math.trunc(rawAttr));
      return ((bi >> 32n) & 1n) === 1n;
    } catch (_e) {
      return Math.floor(rawAttr / CHARGED_COMMENT_ATTR_MIN_VAL) % 2 === 1;
    }
  }
  if (typeof rawAttr === 'string') {
    const clean: string = rawAttr.trim();
    if (clean === '' || !/^\d+$/.test(clean)) {
      return false;
    }
    try {
      const bi: bigint = BigInt(clean);
      return ((bi >> 32n) & 1n) === 1n;
    } catch (_e) {
      return false;
    }
  }
  return false;
}

/**
 * 综合 `reply_control.charged_desc`、`card_label` 文本列表与 REST `attr` bit 32 判定是否为充电评论，
 * 命中时返回规范化后的服务端描述文案（缺省 `'充电评论'`），未命中返回空字符串 `''`。
 */
export function extractChargedCommentDesc(
  rawAttr: Object | undefined | null,
  rawChargedDesc: string | undefined | null,
  cardLabelTexts?: string[]
): string {
  const cleanDesc: string = (rawChargedDesc ?? '').trim();
  if (cleanDesc !== '') {
    return cleanDesc;
  }
  if (cardLabelTexts !== undefined) {
    for (let i = 0; i < cardLabelTexts.length; i++) {
      const txt: string = (cardLabelTexts[i] ?? '').trim();
      if (txt !== '' && txt.indexOf('充电') >= 0) {
        return txt;
      }
    }
  }
  if (hasChargedReplyAttrBit(rawAttr)) {
    return DEFAULT_CHARGED_COMMENT_LABEL;
  }
  return '';
}

/** 判断单条评论是否为充电评论。 */
export function isChargedComment(c: CommentItem | null | undefined): boolean {
  if (c === null || c === undefined) {
    return false;
  }
  if (c.isCharged === true) {
    return true;
  }
  return (c.chargedDesc ?? '').trim() !== '';
}

/** 解析充电评论徽标展示文案（标准态优先展示简短服务端文案如「充电评论」，超长回退默认；紧凑态统一「充电」防挤压）。 */
export function resolveChargedCommentBadgeText(
  c: CommentItem | null | undefined,
  compact: boolean = false
): string {
  if (!isChargedComment(c)) {
    return '';
  }
  if (compact) {
    return COMPACT_CHARGED_COMMENT_LABEL;
  }
  const desc: string = c !== null && c !== undefined ? (c.chargedDesc ?? '').trim() : '';
  if (desc !== '' && desc.length <= 6) {
    return desc;
  }
  return DEFAULT_CHARGED_COMMENT_LABEL;
}

/** 解析点击充电评论徽标时的轻提示说明文案。 */
export function resolveChargedCommentToastText(c: CommentItem | null | undefined): string {
  if (!isChargedComment(c)) {
    return '';
  }
  const desc: string = c !== null && c !== undefined ? (c.chargedDesc ?? '').trim() : '';
  if (desc !== '' && desc !== DEFAULT_CHARGED_COMMENT_LABEL) {
    return '该评论为充电评论（' + desc + '）';
  }
  return '该评论由观众通过充电评论发布';
}

/** 为列表 ForEach / LazyForEach 键生成稳定的充电评论状态签名。 */
export function buildChargedCommentStateSig(c: CommentItem | null | undefined): string {
  if (!isChargedComment(c)) {
    return '';
  }
  return 'chg:' + resolveChargedCommentBadgeText(c, false);
}

/** 充电评论徽标背景色（高辨识暖电橙系，与主题粉红 UP/置顶/UP赞过 以及黄琥珀疑似AI 标签明确区分，兼顾深浅色与 HDS 玻璃底）。 */
export function chargedCommentBadgeBg(dark: boolean, forceGlass: boolean = false): string {
  if (forceGlass) {
    return dark ? '#38FF9436' : '#26E86A00';
  }
  return dark ? '#2EFF9436' : '#1CE86A00';
}

/** 充电评论徽标细描边色。 */
export function chargedCommentBadgeBorder(dark: boolean, forceGlass: boolean = false): string {
  if (forceGlass) {
    return dark ? '#5CFF9E47' : '#47E86A00';
  }
  return dark ? '#4DFF9436' : '#3BE86A00';
}

/** 充电评论徽标图标与文字前景色（满足浅/深/纯黑与玻璃态 AA+ 对比度）。 */
export function chargedCommentBadgeInk(dark: boolean, forceGlass: boolean = false): string {
  if (forceGlass) {
    return dark ? '#FFB56B' : '#B84700';
  }
  return dark ? '#FFAA55' : '#C95100';
}
