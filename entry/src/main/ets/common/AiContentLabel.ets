import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette, Tokens } from './Tokens';
import { VideoCardItem } from './Types';
import {
  isContinuousPlayerInfoBox,
  PLAYER_INFO_BOX_STYLE_DEFAULT
} from '../feature/player/PlayerInfoBoxStylePolicy';

export type ContentNoticeKind = 'none' | 'ai_declared' | 'ai_suspected' | 'notice';

export interface ContentNoticeInfo {
  msg: string;
  link: string;
}

const MAX_NOTICE_CACHE: number = 300;
const RE_AI_NOTICE: RegExp =
  /(?:^|[^a-zA-Z])ai(?:$|[^a-zA-Z])|人工智能|aigc|深度合成|智能生成|智能合成|算法生成|模型生成/i;
const RE_AI_SUSPECTED: RegExp = /疑似|谨慎甄别|请甄别|可能含|可能使用|可能由/i;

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

/**
 * 全站 AI 内容辨识标签工具集：
 * - 统一解析 B 站官方视频 `argue_info` / 竖屏 `argue_msg` / 动态 `basic.aigc` & `module_dispute`；
 * - 精准区分「作者声明含 AI 生成」「平台识别疑似 AI 合成」「常规官方内容提示（如虚构演绎）」，杜绝将 AI 科普教程误标为 AI 生成；
 * - 维护轻量级内存 LRU 缓存（上限 300 条），使已浏览/预热的 AI 视频在卡片与推荐流中同步展示辨识角标。
 */
export class AiContentLabel {
  private static videoNoticeCache: Map<string, ContentNoticeInfo> = new Map<string, ContentNoticeInfo>();
  private static noticeRevSeq: number = 1;

  static extractFromVideoRaw(raw: Record<string, Object> | null): ContentNoticeInfo {
    if (raw === null) {
      return { msg: '', link: '' };
    }
    const argue: Record<string, Object> | null = asObj(raw['argue_info']);
    let msg: string = argue !== null ? asStr(argue['argue_msg']).trim() : '';
    let link: string = argue !== null ? asStr(argue['argue_link']).trim() : '';
    if (msg === '') {
      msg = asStr(raw['argue_msg']).trim();
    }
    if (link === '') {
      link = asStr(raw['argue_link']).trim();
    }
    const isAigcFlag: boolean =
      raw['aigc'] === true ||
      raw['is_aigc'] === true ||
      raw['aigc'] === 1 ||
      raw['is_aigc'] === 1;
    if (msg === '' && isAigcFlag) {
      msg = '含AI生成内容';
    }
    return { msg: msg, link: link };
  }

  static extractFromDynamicDispute(
    disputeObj: Record<string, Object> | null,
    isAigc: boolean = false
  ): ContentNoticeInfo {
    let msg: string = '';
    let link: string = '';
    if (disputeObj !== null) {
      const title: string = asStr(disputeObj['title']).trim();
      const desc: string = asStr(disputeObj['desc']).trim();
      link = asStr(disputeObj['jump_url']).trim();
      if (title !== '' && desc !== '' && title !== desc) {
        msg = title.indexOf(desc) >= 0 ? title : (desc.indexOf(title) >= 0 ? desc : (title + ' · ' + desc));
      } else {
        msg = title !== '' ? title : desc;
      }
    }
    if (msg === '' && isAigc) {
      msg = '含AI生成内容';
    }
    return { msg: msg, link: link };
  }

  static isAiNotice(msg: string | undefined): boolean {
    if (msg === undefined) {
      return false;
    }
    const s: string = msg.trim();
    if (s === '') {
      return false;
    }
    return RE_AI_NOTICE.test(s);
  }

  static isSuspectedAiNotice(msg: string | undefined): boolean {
    if (!AiContentLabel.isAiNotice(msg)) {
      return false;
    }
    return RE_AI_SUSPECTED.test((msg ?? '').trim());
  }

  static classify(msg: string | undefined, isAigc: boolean = false): ContentNoticeKind {
    const clean: string = (msg ?? '').trim();
    if (clean === '') {
      return isAigc ? 'ai_declared' : 'none';
    }
    if (AiContentLabel.isAiNotice(clean)) {
      return RE_AI_SUSPECTED.test(clean) ? 'ai_suspected' : 'ai_declared';
    }
    if (isAigc) {
      return 'ai_declared';
    }
    return 'notice';
  }

  static effectiveMessage(msg: string | undefined, isAigc: boolean = false): string {
    const clean: string = (msg ?? '').trim();
    if (clean !== '') {
      return clean;
    }
    return isAigc ? '含AI生成内容' : '';
  }

  static shortPillText(msg: string | undefined, isAigc: boolean = false, compact: boolean = false): string {
    const kind: ContentNoticeKind = AiContentLabel.classify(msg, isAigc);
    if (kind === 'ai_suspected') {
      return compact ? 'AI' : '疑似AI';
    }
    if (kind === 'ai_declared') {
      return compact ? 'AI' : '含AI';
    }
    return '';
  }

  static storyPillText(msg: string | undefined, isAigc: boolean = false): string {
    const clean: string = AiContentLabel.effectiveMessage(msg, isAigc);
    if (clean === '') {
      return '';
    }
    const kind: ContentNoticeKind = AiContentLabel.classify(clean, isAigc);
    if (kind === 'ai_suspected') {
      return clean.length > 18 ? '疑似AI生成内容，请谨慎甄别' : clean;
    }
    return clean;
  }

  static rememberVideoNotice(bvid: string, msg: string, link: string = ''): void {
    const key: string = bvid.trim();
    const cleanMsg: string = msg.trim();
    if (key === '' || cleanMsg === '') {
      return;
    }
    const prev: ContentNoticeInfo | undefined = AiContentLabel.videoNoticeCache.get(key);
    const nextLink: string = link.trim();
    if (prev !== undefined && prev.msg === cleanMsg && prev.link === nextLink) {
      return;
    }
    AiContentLabel.videoNoticeCache.delete(key);
    AiContentLabel.videoNoticeCache.set(key, { msg: cleanMsg, link: nextLink });
    while (AiContentLabel.videoNoticeCache.size > MAX_NOTICE_CACHE) {
      const first: IteratorResult<string> = AiContentLabel.videoNoticeCache.keys().next();
      if (first.done) {
        break;
      }
      AiContentLabel.videoNoticeCache.delete(first.value);
    }
    AiContentLabel.noticeRevSeq += 1;
    AppStorage.setOrCreate('aiNoticeRev', AiContentLabel.noticeRevSeq);
  }

  static getCachedVideoNotice(bvid: string): ContentNoticeInfo | null {
    const key: string = bvid.trim();
    if (key === '') {
      return null;
    }
    return AiContentLabel.videoNoticeCache.get(key) ?? null;
  }

  static resolveCardAiKind(item: VideoCardItem): ContentNoticeKind {
    if (item.isLive) {
      return 'none';
    }
    const directKind: ContentNoticeKind = AiContentLabel.classify(item.argueMsg, item.isAigc === true);
    if (directKind === 'ai_declared' || directKind === 'ai_suspected') {
      return directKind;
    }
    if (item.bvid !== '') {
      const cached: ContentNoticeInfo | null = AiContentLabel.getCachedVideoNotice(item.bvid);
      if (cached !== null) {
        const cachedKind: ContentNoticeKind = AiContentLabel.classify(cached.msg, false);
        if (cachedKind === 'ai_declared' || cachedKind === 'ai_suspected') {
          return cachedKind;
        }
      }
    }
    return 'none';
  }

  static hasCardAiTag(item: VideoCardItem): boolean {
    return AiContentLabel.resolveCardAiKind(item) !== 'none';
  }

  static cardAiText(item: VideoCardItem, compact: boolean = false): string {
    const kind: ContentNoticeKind = AiContentLabel.resolveCardAiKind(item);
    if (kind === 'ai_suspected') {
      return compact ? 'AI' : '疑似AI';
    }
    if (kind === 'ai_declared') {
      return compact ? 'AI' : '含AI';
    }
    return '';
  }

  // ===================== 语义调色（自动适配浅色 / 深色 / AMOLED 纯黑与全部主题强调色） =====================

  static surfaceBg(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#1D243B' : '#EEF2FF';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#2B2214' : '#FFF7E6';
    }
    return pal !== undefined ? pal.surface2 : Tokens.surface2;
  }

  static surfaceBorder(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#364675' : '#D3DEFF';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#54401C' : '#FDE0AA';
    }
    return pal !== undefined ? pal.lineSoft : Tokens.lineSoft;
  }

  static badgeBg(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#5B67F5' : '#4F46E5';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#F59E0B' : '#D97706';
    }
    return pal !== undefined ? pal.surface3 : Tokens.surface3;
  }

  static badgeInk(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return '#FFFFFF';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#18191C' : '#FFFFFF';
    }
    return pal !== undefined ? pal.dim : Tokens.dim;
  }

  static textInk(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#CBD5FF' : '#3730A3';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#FDE68A' : '#92400E';
    }
    return pal !== undefined ? pal.dim : Tokens.dim;
  }

  static softPillBg(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#2A3459' : '#E7ECFF';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#3B2E16' : '#FEF0D4';
    }
    return pal !== undefined ? pal.surface2 : Tokens.surface2;
  }

  static softPillInk(kind: ContentNoticeKind, dark: boolean, pal?: ThemePalette): string {
    if (kind === 'ai_declared') {
      return dark ? '#A5B4FC' : '#4338CA';
    }
    if (kind === 'ai_suspected') {
      return dark ? '#FBBF24' : '#B45309';
    }
    return pal !== undefined ? pal.dim : Tokens.dim;
  }
}

/**
 * 视频播放页简介 / 动态详情 / 专栏阅读页专用「官方 AI 内容辨识与提示条」：
 * - 对「含AI生成内容」「该内容疑似使用AI技术合成」采用专属冷靛蓝 / 暖琥珀视觉体系与高辨识胶囊前缀；
 * - 对其他 B 站官方提示（如「含虚构演绎内容」「个人观点，仅供参考」）采用低干扰中性信息条；
 * - 自动响应「显示 AI 内容辨识标签」开关、深浅色与纯黑模式。
 */
@Component
export struct AiContentNoticeBanner {
  @Prop message: string = '';
  @Prop link: string = '';
  @Prop isAigc: boolean = false;
  @Prop compact: boolean = false;
  onOpenLink: (url: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT;

  private resolvedMsg(): string {
    return AiContentLabel.effectiveMessage(this.message, this.isAigc);
  }

  private kind(): ContentNoticeKind {
    return AiContentLabel.classify(this.message, this.isAigc);
  }

  private shouldRender(): boolean {
    const k: ContentNoticeKind = this.kind();
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return this.resolvedMsg() !== '';
  }

  private badgeLabel(k: ContentNoticeKind): string {
    if (k === 'ai_suspected') {
      return '疑似 AI';
    }
    if (k === 'ai_declared') {
      return 'AI 标识';
    }
    return '提示';
  }

  build() {
    if (this.shouldRender()) {
      Row({ space: 7 }) {
        Row({ space: 3 }) {
          SymbolGlyph(
            (this.kind() === 'ai_declared' || this.kind() === 'ai_suspected')
              ? $r('sys.symbol.wand_and_stars')
              : $r('sys.symbol.info_circle')
          )
            .fontSize(this.compact ? 10 : 10.5)
            .fontColor([AiContentLabel.badgeInk(this.kind(), this.themeDark, this.pal)])
          Text(this.badgeLabel(this.kind()))
            .fontSize(this.compact ? 9.5 : 10)
            .fontWeight(FontWeight.Bold)
            .fontColor(AiContentLabel.badgeInk(this.kind(), this.themeDark, this.pal))
            .maxLines(1)
        }
        .padding({ left: 6, right: 6, top: 2.5, bottom: 2.5 })
        .borderRadius(isContinuousPlayerInfoBox(this.playerInfoBoxStyle) ? 4 : Tokens.rPill)
        .backgroundColor(AiContentLabel.badgeBg(this.kind(), this.themeDark, this.pal))
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)

        Text(this.resolvedMsg())
          .fontSize(this.compact ? 11.5 : 12)
          .fontWeight(
            (this.kind() === 'ai_declared' || this.kind() === 'ai_suspected')
              ? FontWeight.Medium
              : FontWeight.Normal
          )
          .fontColor(AiContentLabel.textInk(this.kind(), this.themeDark, this.pal))
          .lineHeight(this.compact ? 16 : 17)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.link.trim() !== '') {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([AiContentLabel.textInk(this.kind(), this.themeDark, this.pal)])
            .flexShrink(0)
        }
      }
      .width('100%')
      .padding({
        left: this.compact ? 8 : 10,
        right: this.compact ? 8 : 10,
        top: this.compact ? 6 : 7,
        bottom: this.compact ? 6 : 7
      })
      .borderRadius(isContinuousPlayerInfoBox(this.playerInfoBoxStyle) ? 6 : Tokens.rMd)
      .backgroundColor(AiContentLabel.surfaceBg(this.kind(), this.themeDark, this.pal))
      .border({ width: 0.6, color: AiContentLabel.surfaceBorder(this.kind(), this.themeDark, this.pal) })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
      .onClick(() => {
        Haptics.tick();
        const url: string = this.link.trim();
        if (url !== '') {
          this.onOpenLink(url);
        } else {
          Toast.info(this.resolvedMsg());
        }
      })
    }
  }
}

/**
 * 竖屏连刷 Story 深色画面浮层专用「AI 内容辨识胶囊」：
 * 半透明高对比暗底 + 微发光描边，确保在任意亮暗视频画面上均清晰可读且不遮挡视线。
 */
@Component
export struct StoryAiNoticePill {
  @Prop message: string = '';
  @Prop isAigc: boolean = false;

  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;

  private kind(): ContentNoticeKind {
    return AiContentLabel.classify(this.message, this.isAigc);
  }

  private shouldRender(): boolean {
    const k: ContentNoticeKind = this.kind();
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.storyPillText(this.message, this.isAigc) !== '';
  }

  build() {
    if (this.shouldRender()) {
      Row({ space: 4 }) {
        SymbolGlyph(
          (this.kind() === 'ai_declared' || this.kind() === 'ai_suspected')
            ? $r('sys.symbol.wand_and_stars')
            : $r('sys.symbol.info_circle')
        )
          .fontSize(11)
          .fontColor([
            this.kind() === 'ai_suspected'
              ? '#FDE68A'
              : (this.kind() === 'ai_declared' ? '#C7D2FE' : '#E6FFFFFF')
          ])
          .flexShrink(0)
        Text(AiContentLabel.storyPillText(this.message, this.isAigc))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(
            this.kind() === 'ai_suspected'
              ? '#FEF3C7'
              : (this.kind() === 'ai_declared' ? '#E0E7FF' : '#F2FFFFFF')
          )
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 230 })
      }
      .padding({ left: 8, right: 9, top: 3.5, bottom: 3.5 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(
        this.kind() === 'ai_suspected'
          ? '#A63A2808'
          : (this.kind() === 'ai_declared' ? '#A61E2448' : '#8C000000')
      )
      .border({
        width: 0.6,
        color: this.kind() === 'ai_suspected'
          ? '#66FBBF24'
          : (this.kind() === 'ai_declared' ? '#66818CF8' : '#33FFFFFF')
      })
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        Haptics.tick();
        Toast.info(AiContentLabel.effectiveMessage(this.message, this.isAigc));
      })
    }
  }
}

/**
 * 信息流视频卡片 / 动态卡片紧凑型「含AI / 疑似AI」小标签胶囊（与「竖屏」「图文」胶囊同尺度，零布局抖动）。
 */
@Component
export struct AiCardBadge {
  @Prop label: string = '含AI';
  @Prop suspected: boolean = false;
  @Prop compact: boolean = false;

  @StorageLink('themeDark') themeDark: boolean = false;

  private kind(): ContentNoticeKind {
    return this.suspected ? 'ai_suspected' : 'ai_declared';
  }

  build() {
    Row({ space: 2 }) {
      if (!this.compact) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(9)
          .fontColor([AiContentLabel.softPillInk(this.kind(), this.themeDark)])
      }
      Text(this.label !== '' ? this.label : (this.compact ? 'AI' : '含AI'))
        .fontSize(this.compact ? 9 : 9.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(AiContentLabel.softPillInk(this.kind(), this.themeDark))
        .maxLines(1)
    }
    .padding({
      left: this.compact ? 4 : 5,
      right: this.compact ? 4 : 5,
      top: 1,
      bottom: 1
    })
    .borderRadius(4)
    .backgroundColor(AiContentLabel.softPillBg(this.kind(), this.themeDark))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }
}

/**
 * 评论区作者栏「疑似AI」辨识小标签：
 * - 在「仅标 AI 标签」模式或展开已折叠的 AI/大肥鱼评论后，紧邻 LV/置顶/UP赞过 标签展示；
 * - 点击弹出本次识别依据与置信度轻提示，帮助用户快速甄别 AI 拟态或刷评评论。
 */
@Component
export struct AiCommentTagBadge {
  @Prop reason: string = '';
  @Prop score: number = 0;
  @Prop isRuleHit: boolean = false;

  @StorageLink('themeDark') themeDark: boolean = false;

  private badgeText(): string {
    return this.isRuleHit ? '疑似AI' : '疑似AI';
  }

  private detailToast(): string {
    const r: string = this.reason.trim() !== ''
      ? this.reason.trim()
      : (this.isRuleHit ? '命中大肥鱼规则' : '综合疑似 AI 评论特征');
    if (this.isRuleHit) {
      return 'AI 辨识标签：' + r;
    }
    const pct: number = Math.max(0, Math.min(100, Math.round(this.score)));
    return 'AI 辨识标签：' + r + (pct > 0 ? ('（置信度 ' + pct + '%）') : '');
  }

  build() {
    Row({ space: 2 }) {
      SymbolGlyph($r('sys.symbol.wand_and_stars'))
        .fontSize(9)
        .fontColor([AiContentLabel.softPillInk('ai_suspected', this.themeDark)])
      Text(this.badgeText())
        .fontSize(9.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(AiContentLabel.softPillInk('ai_suspected', this.themeDark))
        .maxLines(1)
    }
    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
    .borderRadius(4)
    .backgroundColor(AiContentLabel.softPillBg('ai_suspected', this.themeDark))
    .border({ width: 0.5, color: AiContentLabel.surfaceBorder('ai_suspected', this.themeDark) })
    .margin({ left: 5 })
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tick();
      Toast.info(this.detailToast());
    })
  }
}
