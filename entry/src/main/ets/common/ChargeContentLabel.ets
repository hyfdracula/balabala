import { Haptics } from './Haptics';
import { Toast } from './Toast';
import { DynamicFeedItem, VideoCardItem, VideoSeasonEpisode } from './Types';

const MAX_CHARGE_CACHE: number = 500;

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (v === undefined || v === null) {
    return fallback;
  }
  const n: number = Number(v);
  return Number.isFinite(n) ? n : fallback;
}

/**
 * 全站「充电专属」视频/动态统一识别、缓存与视觉徽章工具集：
 * - 统一兼容 B 站 Web/App 各接口差异字段：
 *   - `is_upower_exclusive`（详情 / 推荐 / 热门 / 榜单）
 *   - `is_charging_arc` / `elec_arc_type`（Web WBI UP 空间投稿列表）
 *   - `badges[]` / `badge` / `badge_style` / `rcmd_reason`（App 空间游标 / App 推荐 / 动态 / 历史）
 *   - `charging_pay`（相关推荐 `/x/web-interface/archive/related` 返回 `{ level: N }`）
 *   - `ugc_season` 剧集 `attribute & 8`（合集剧集列表充电专属位掩码）
 *   - `is_charge_video`（搜索与历史兼容字段）
 * - 维护轻量级内存 LRU 缓存（上限 500 条），使搜索/历史/收藏/稍后再看等服务端不回传充电标记的列表，
 *   在浏览 UP 空间、详情、合集或相关推荐后自动同步点亮「充电专属」角标；
 *   同时在权威接口确认已转免时即时清除过期缓存。
 */
export class ChargeContentLabel {
  private static chargeCache: Map<string, boolean> = new Map<string, boolean>();
  private static chargeRevSeq: number = 1;

  static isChargeBadgeText(raw: string | undefined): boolean {
    if (raw === undefined) {
      return false;
    }
    const s: string = raw.trim();
    if (s === '') {
      return false;
    }
    return s.indexOf('充电专属') >= 0 || s.indexOf('充电抢先') >= 0 || s === '充电';
  }

  static detectFromRaw(raw: Record<string, Object> | null): boolean {
    if (raw === null) {
      return false;
    }
    if (raw['is_upower_exclusive'] === true || asNum(raw['is_upower_exclusive']) === 1) {
      return true;
    }
    if (raw['is_charging_arc'] === true || asNum(raw['is_charging_arc']) === 1) {
      return true;
    }
    if (raw['is_charge_video'] === true || asNum(raw['is_charge_video']) === 1) {
      return true;
    }
    if (asNum(raw['elec_arc_type']) > 0) {
      return true;
    }

    const cpRaw: Object | undefined = raw['charging_pay'];
    if (cpRaw === true || asNum(cpRaw) === 1) {
      return true;
    }
    const cpObj: Record<string, Object> | null = asObj(cpRaw);
    if (cpObj !== null) {
      if (asNum(cpObj['level']) > 0 || cpObj['is_charge'] === true || asNum(cpObj['is_charge']) === 1) {
        return true;
      }
    }

    const rightsObj: Record<string, Object> | null = asObj(raw['rights']);
    if (rightsObj !== null && (rightsObj['is_upower_exclusive'] === true || asNum(rightsObj['is_upower_exclusive']) === 1)) {
      return true;
    }

    const rawBadges: Object | undefined = raw['badges'];
    if (Array.isArray(rawBadges)) {
      for (let i = 0; i < rawBadges.length; i++) {
        const bItem: Record<string, Object> | null = asObj(rawBadges[i] as Object);
        if (bItem !== null && ChargeContentLabel.isChargeBadgeText(asStr(bItem['text']))) {
          return true;
        }
        if (typeof rawBadges[i] === 'string' && ChargeContentLabel.isChargeBadgeText(rawBadges[i] as string)) {
          return true;
        }
      }
    }

    const rawBadge: Object | undefined = raw['badge'];
    if (typeof rawBadge === 'string' && ChargeContentLabel.isChargeBadgeText(rawBadge)) {
      return true;
    }
    const badgeObj: Record<string, Object> | null = asObj(rawBadge);
    if (badgeObj !== null && ChargeContentLabel.isChargeBadgeText(asStr(badgeObj['text']))) {
      return true;
    }

    const badgeStyle: Record<string, Object> | null = asObj(raw['badge_style']);
    if (badgeStyle !== null && ChargeContentLabel.isChargeBadgeText(asStr(badgeStyle['text']))) {
      return true;
    }

    const rcmdReason: Record<string, Object> | null = asObj(raw['rcmd_reason']);
    if (rcmdReason !== null && ChargeContentLabel.isChargeBadgeText(asStr(rcmdReason['content']))) {
      return true;
    }

    const rcmdStyle: Record<string, Object> | null = asObj(raw['rcmd_reason_style']);
    if (rcmdStyle !== null && ChargeContentLabel.isChargeBadgeText(asStr(rcmdStyle['text']))) {
      return true;
    }

    return false;
  }

  /** 判断 ugc_season 合集单集是否为充电专属（B 站官方剧集 attribute 第 3 位 0x8） */
  static isSeasonEpisodeCharge(ep: Record<string, Object> | null): boolean {
    if (ep === null) {
      return false;
    }
    const attr: number = Math.floor(asNum(ep['attribute'], 0));
    if (attr > 0 && (attr & 8) !== 0) {
      return true;
    }
    if (ChargeContentLabel.detectFromRaw(ep)) {
      return true;
    }
    const arc: Record<string, Object> | null = asObj(ep['arc']);
    if (arc !== null && ChargeContentLabel.detectFromRaw(arc)) {
      return true;
    }
    return false;
  }

  /** 仅记录正向充电专属命中（用于部分不回传字段的接口，避免误清已缓存标记） */
  static rememberVideoCharge(bvid: string, isCharge: boolean): void {
    if (!isCharge) {
      return;
    }
    ChargeContentLabel.writeCache(bvid, true);
  }

  /** 用于权威接口（详情 / UP 空间列表 / 含 attribute 的合集）同步真实充电状态，支持转免后清除 */
  static rememberDefinitiveVideoCharge(bvid: string, isCharge: boolean): void {
    const key: string = bvid.trim();
    if (key === '') {
      return;
    }
    if (isCharge) {
      ChargeContentLabel.writeCache(key, true);
    } else if (ChargeContentLabel.chargeCache.get(key) === true) {
      ChargeContentLabel.chargeCache.delete(key);
      ChargeContentLabel.bumpRev();
    }
  }

  private static writeCache(rawBvid: string, value: boolean): void {
    const key: string = rawBvid.trim();
    if (key === '') {
      return;
    }
    const prev: boolean | undefined = ChargeContentLabel.chargeCache.get(key);
    if (prev === value) {
      return;
    }
    ChargeContentLabel.chargeCache.delete(key);
    ChargeContentLabel.chargeCache.set(key, value);
    while (ChargeContentLabel.chargeCache.size > MAX_CHARGE_CACHE) {
      const first: IteratorResult<string> = ChargeContentLabel.chargeCache.keys().next();
      if (first.done) {
        break;
      }
      ChargeContentLabel.chargeCache.delete(first.value);
    }
    ChargeContentLabel.bumpRev();
  }

  private static bumpRev(): void {
    ChargeContentLabel.chargeRevSeq += 1;
    AppStorage.setOrCreate('chargeVideoRev', ChargeContentLabel.chargeRevSeq);
  }

  static getCachedVideoCharge(bvid: string): boolean {
    const key: string = bvid.trim();
    if (key === '') {
      return false;
    }
    return ChargeContentLabel.chargeCache.get(key) === true;
  }

  static isCardChargeOnly(item: VideoCardItem): boolean {
    if (item.isLive) {
      return false;
    }
    if (item.isChargeOnly === true) {
      return true;
    }
    if (ChargeContentLabel.isChargeBadgeText(item.badgeText)) {
      return true;
    }
    if (item.bvid !== '' && ChargeContentLabel.getCachedVideoCharge(item.bvid)) {
      return true;
    }
    return false;
  }

  static isEpisodeChargeOnly(ep: VideoSeasonEpisode): boolean {
    if (ep.isChargeOnly === true) {
      return true;
    }
    if (ChargeContentLabel.isChargeBadgeText(ep.badge)) {
      return true;
    }
    if (ep.bvid !== '' && ChargeContentLabel.getCachedVideoCharge(ep.bvid)) {
      return true;
    }
    return false;
  }

  static isDynamicChargeOnly(item: DynamicFeedItem): boolean {
    if (item.isChargeOnly === true) {
      return true;
    }
    if (item.videoBvid !== '' && ChargeContentLabel.getCachedVideoCharge(item.videoBvid)) {
      return true;
    }
    return false;
  }

  static isOrigDynamicChargeOnly(item: DynamicFeedItem): boolean {
    if (item.origItem !== undefined && item.origItem.isChargeOnly === true) {
      return true;
    }
    if (item.origVideoBvid !== '' && ChargeContentLabel.getCachedVideoCharge(item.origVideoBvid)) {
      return true;
    }
    return false;
  }

  static coverBg(dark: boolean): string {
    return dark ? '#E6CC375C' : '#EDE33B62';
  }

  static inlineBg(dark: boolean): string {
    return dark ? '#2EFF6B8E' : '#1CE33B62';
  }

  static inlineInk(dark: boolean): string {
    return dark ? '#FF85A2' : '#D12C54';
  }
}

/**
 * 封面浮层「充电专属」高对比徽章：
 * - 用于全站视频卡片、UP 空间投稿、合集剧集缩略图、动态视频封面、我的预览卡与推荐头图；
 * - 采用独立高对比玫红底 + 白色粗体文案（标准态配闪电图标，紧凑态精简占位），在明暗封面与全套主题色下均一眼可辨。
 */
@Component
export struct ChargeCoverBadge {
  @Prop compact: boolean = false;
  @Prop label: string = '充电专属';

  @StorageLink('themeDark') themeDark: boolean = false;

  build() {
    Row({ space: this.compact ? 1.5 : 2.5 }) {
      if (!this.compact) {
        SymbolGlyph($r('sys.symbol.bolt_fill'))
          .fontSize(9.5)
          .maxFontScale(1.12)
          .fontColor(['#FFFFFF'])
      }
      Text(this.label !== '' ? this.label : '充电专属')
        .fontSize(this.compact ? 8.5 : 9.5)
        .maxFontScale(1.12)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .maxLines(1)
    }
    .padding({
      left: this.compact ? 4 : 5.5,
      right: this.compact ? 4 : 5.5,
      top: this.compact ? 1.5 : 2,
      bottom: this.compact ? 1.5 : 2
    })
    .borderRadius(this.compact ? 4 : 5.5)
    .backgroundColor(ChargeContentLabel.coverBg(this.themeDark))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 表面内联「充电专属」语义胶囊：
 * - 用于播放页简介信息区、无封面合集文本项与非视频型充电动态作者栏；
 * - 可选开启点击轻提示（如播放页说明试看/充电解锁状态）。
 */
@Component
export struct ChargeInlineBadge {
  @Prop compact: boolean = false;
  @Prop label: string = '充电专属';
  @Prop toastHint: string = '';

  @StorageLink('themeDark') themeDark: boolean = false;

  build() {
    Row({ space: 2 }) {
      SymbolGlyph($r('sys.symbol.bolt_fill'))
        .fontSize(this.compact ? 8.5 : 9.5)
        .maxFontScale(1.15)
        .fontColor([ChargeContentLabel.inlineInk(this.themeDark)])
      Text(this.label !== '' ? this.label : '充电专属')
        .fontSize(this.compact ? 9 : 10)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Bold)
        .fontColor(ChargeContentLabel.inlineInk(this.themeDark))
        .maxLines(1)
    }
    .padding({
      left: this.compact ? 4.5 : 6,
      right: this.compact ? 4.5 : 6.5,
      top: this.compact ? 1.5 : 2,
      bottom: this.compact ? 1.5 : 2
    })
    .borderRadius(this.compact ? 4 : 5)
    .backgroundColor(ChargeContentLabel.inlineBg(this.themeDark))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .onClick(() => {
      if (this.toastHint !== '') {
        Haptics.tick();
        Toast.info(this.toastHint);
      }
    })
  }
}
