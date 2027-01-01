import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  DAFEIYU_MAX_ENTRY_LEN,
  DAFEIYU_MAX_NAMES,
  DAFEIYU_MAX_WORDS,
  DafeiyuRuleEngine,
  DafeiyuValidateResult
} from '../../core/filter/DafeiyuRuleEngine';
import { AppSettings, PrefsStore, defaultAppSettings } from '../../core/storage/PrefsStore';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';
import {
  UnifiedRuleRowItem,
  buildUnifiedRuleRows,
  filterUnifiedRuleRows,
  formatListCountLabel,
  resolveListSheetMaxHeightVp,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView
} from './UpListWidgets';

const DFY_MODE_OPTS: PickOption[] = [
  { id: 'fold', label: '折叠疑似（推荐）', desc: '将命中评论折叠为单行灰条，点开后附带「疑似AI」辨识标签' },
  { id: 'tag', label: '仅标 AI 标签', desc: '不折叠也不隐藏，在疑似 AI 评论作者旁展示「疑似AI」辨识标签' },
  { id: 'hide', label: '直接隐藏', desc: '命中后直接从评论区移除（置顶/UP主/白名单自动豁免）' },
  { id: 'off', label: '关闭', desc: '关闭全部大肥鱼与 AI 评论净化' }
];

const DFY_ENGINE_OPTS: PickOption[] = [
  {
    id: 'smart',
    label: '智能综合评分（原有系统）',
    desc: '离线多维加权打分（昵称/签名/AI话术/前科）+ 灰区头像鲸鱼蓝采样，低误伤'
  },
  {
    id: 'dafeiyu',
    label: '大肥鱼规则 Pro（新增筛选系统）',
    desc: '对标 bilibili-dafeiyu-blocker 四档规则（小杯/标准/杀戮/只屏蔽@），简繁通吃直杀'
  },
  {
    id: 'both',
    label: '双引擎联合（智能 + 规则）',
    desc: '同时启用两套筛选系统，任意一方命中即按当前方式折叠或隐藏'
  }
];

const DFY_TIER_OPTS: PickOption[] = [
  {
    id: 'cup',
    label: '小杯（低误伤）',
    desc: '账号名含「肥鱼」，或正文含 大肥鱼 / 肥鱼 / 鲸鱼 / 大肥鲸 / 鲸鱼娘 / 本鲸 / 本鱼 / 本肥鱼 / 主人（简繁通吃）'
  },
  {
    id: 'standard',
    label: '标准（默认推荐）',
    desc: '小杯全部规则 + 所有正文真实 @某人（自动剥离「回复 @xxx :」与邮箱裸 @）'
  },
  {
    id: 'kill',
    label: '杀戮（强力清理）',
    desc: '标准全部规则 + 单字「鱼/鲸」+ 全角「：；」+ 破折号「——/--」+ 直角引号「」'
  },
  {
    id: 'atonly',
    label: '只屏蔽 @',
    desc: '仅按正文真实 @某人 拦截（自定义屏蔽词、自定义用户名与内置「肥鱼」账号名仍生效）'
  }
];

const DFY_SUB_OPTS: PickOption[] = [
  {
    id: 'only',
    label: '只处理楼中楼（默认）',
    desc: '主楼命中整楼处理；主楼未命中时仅处理命中的楼中楼，并同步修正回复计数'
  },
  {
    id: 'whole',
    label: '整楼处理',
    desc: '主楼或任意楼中楼命中即整楼折叠/隐藏（避免点开空楼；置顶/豁免主楼仍保留）'
  },
  {
    id: 'none',
    label: '不管楼中楼',
    desc: '大肥鱼规则仅检测一级主楼，楼中楼回复原样保留'
  }
];

const DFY_SMART_TH_OPTS: PickOption[] = [
  { id: '68', label: '宽松（68 分）', desc: '仅拦截明显大肥鱼/自曝 AI 评论，极低误伤' },
  { id: '55', label: '均衡（55 分·默认）', desc: '兼顾识别率与真人防误伤，推荐默认档位' },
  { id: '42', label: '严格（42 分）', desc: '更积极拦截疑似 AI 总结腔与低等级刷评' }
];

function findPickLabel(opts: PickOption[], id: string, fallback: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return fallback;
}

/**
 * 打击大肥鱼 Pro 独立筛选系统设置页：
 * - 支持在「智能综合评分」「大肥鱼规则 Pro」「双引擎联合」之间自由切换；
 * - 完整提供四档屏蔽强度（小杯 / 标准 / 杀戮 / 只屏蔽 @）、三档楼中楼策略、简繁通吃自定义屏蔽词与自定义屏蔽用户名；
 * - 支持评论区顶部净化统计条开关、各项豁免控制与一键恢复默认。
 */
@Component
export struct SettingsDafeiyuPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_dafeiyu');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetOpen: boolean = false;
  @State private sheetKind: string = ''; // 'mode' | 'tier' | 'sub' | 'th' | 'words' | 'names'
  @State private draftText: string = '';
  @State private searchOpen: boolean = false;
  @State private searchQuery: string = '';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private engineIcon(id: string): Resource {
    if (id === 'smart') {
      return $r('sys.symbol.AI_lightbulb_max');
    }
    if (id === 'dafeiyu') {
      return $r('sys.symbol.funnel');
    }
    return $r('sys.symbol.checkmark_shield');
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private enabledExemptCount(): number {
    let n: number = 0;
    if (this.cfg.exemptTopComment) { n += 1; }
    if (this.cfg.exemptUpOwnerComment) { n += 1; }
    if (this.cfg.exemptUpLikedComment) { n += 1; }
    if (this.cfg.exemptUpRepliedComment) { n += 1; }
    return n;
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.draftText = '';
    this.searchOpen = false;
    this.searchQuery = '';
    this.sheetOpen = true;
  }

  private currentEntries(): string[] {
    return this.sheetKind === 'names' ? this.cfg.dafeiyuNames : this.cfg.dafeiyuWords;
  }

  private currentRuleRowsAll(): UnifiedRuleRowItem[] {
    return buildUnifiedRuleRows(
      this.currentEntries(),
      this.sheetKind === 'names' ? 'dafeiyu_name' : 'dafeiyu_word'
    );
  }

  private currentRuleRowsFiltered(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.currentRuleRowsAll(), this.searchQuery);
  }

  private addCustomEntry(): void {
    const isName: boolean = this.sheetKind === 'names';
    const existing: string[] = isName ? this.cfg.dafeiyuNames : this.cfg.dafeiyuWords;
    const cap: number = isName ? DAFEIYU_MAX_NAMES : DAFEIYU_MAX_WORDS;
    const unit: string = isName ? '用户名' : '屏蔽词';
    const check: DafeiyuValidateResult = DafeiyuRuleEngine.validateEntry(this.draftText, existing, cap, unit);
    if (!check.ok) {
      Toast.info(check.msg);
      return;
    }
    this.save((c: AppSettings) => {
      if (isName) {
        c.dafeiyuNames = c.dafeiyuNames.concat([check.word]);
      } else {
        c.dafeiyuWords = c.dafeiyuWords.concat([check.word]);
      }
    });
    this.draftText = '';
    Haptics.tick();
  }

  private removeCustomEntryByText(text: string): void {
    const isName: boolean = this.sheetKind === 'names';
    this.save((c: AppSettings) => {
      if (isName) {
        c.dafeiyuNames = c.dafeiyuNames.filter((s: string) => s.trim() !== text);
      } else {
        c.dafeiyuWords = c.dafeiyuWords.filter((s: string) => s.trim() !== text);
      }
    });
    Haptics.soft();
  }

  @Builder
  sheetCardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  private clearCustomEntries(): void {
    const isName: boolean = this.sheetKind === 'names';
    this.save((c: AppSettings) => {
      if (isName) {
        c.dafeiyuNames = [];
      } else {
        c.dafeiyuWords = [];
      }
    });
    Haptics.soft();
    Toast.ok(isName ? '已清空自定义屏蔽用户名' : '已清空自定义大肥鱼屏蔽词');
  }

  private isFilterOn(): boolean {
    return this.cfg.aiCommentFilterMode !== 'off';
  }

  private usesDafeiyu(): boolean {
    return this.isFilterOn() && DafeiyuRuleEngine.usesDafeiyuEngine(this.cfg.aiCommentEngine);
  }

  private usesSmart(): boolean {
    return this.isFilterOn() && DafeiyuRuleEngine.usesSmartEngine(this.cfg.aiCommentEngine);
  }

  private sheetOpts(): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.sheetOpen = false;
    });
    opts.preferType = SheetType.BOTTOM;
    return opts;
  }

  @Builder
  configSheet() {
    if (this.sheetKind === 'mode') {
      OptionSheetContent({
        title: '命中处理方式',
        options: DFY_MODE_OPTS,
        selectedId: this.cfg.aiCommentFilterMode,
        onPick: (id: string) => {
          const mode: string = (id === 'off' || id === 'hide' || id === 'tag') ? id : 'fold';
          this.save((c: AppSettings) => { c.aiCommentFilterMode = mode; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'tier') {
      OptionSheetContent({
        title: '大肥鱼屏蔽强度档位',
        options: DFY_TIER_OPTS,
        selectedId: DafeiyuRuleEngine.normalizeTier(this.cfg.dafeiyuTier),
        onPick: (id: string) => {
          const tier: string = DafeiyuRuleEngine.normalizeTier(id);
          this.save((c: AppSettings) => { c.dafeiyuTier = tier; });
          this.sheetOpen = false;
          if (tier === 'kill') {
            Toast.info('已切换至「杀戮」档，如误伤正常评论可随时切回「标准」或折叠模式');
          }
        }
      })
    } else if (this.sheetKind === 'sub') {
      OptionSheetContent({
        title: '楼中楼处理策略',
        options: DFY_SUB_OPTS,
        selectedId: DafeiyuRuleEngine.normalizeSubMode(this.cfg.dafeiyuSubMode),
        onPick: (id: string) => {
          const sub: string = DafeiyuRuleEngine.normalizeSubMode(id);
          this.save((c: AppSettings) => { c.dafeiyuSubMode = sub; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'th') {
      OptionSheetContent({
        title: '智能评分识别灵敏度',
        options: DFY_SMART_TH_OPTS,
        selectedId: String(this.cfg.aiCommentThreshold),
        onPick: (id: string) => {
          const th: number = Number(id);
          this.save((c: AppSettings) => {
            c.aiCommentThreshold = Number.isFinite(th) && th >= 20 && th <= 95 ? Math.round(th) : 55;
          });
          this.sheetOpen = false;
        }
      })
    } else {
      // 自定义大肥鱼屏蔽词 / 自定义屏蔽用户名编辑
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.sheetKind === 'names' ? '自定义大肥鱼屏蔽用户名' : '自定义大肥鱼屏蔽词')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .layoutWeight(1)
          if (shouldShowListSearchToggle(this.currentRuleRowsAll().length, this.searchOpen)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.searchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('dafeiyu_rule_search_toggle')
            .accessibilityText('搜索自定义规则')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.searchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.searchOpen = !this.searchOpen;
              if (!this.searchOpen) {
                this.searchQuery = '';
              }
            })
          }
          if (this.currentEntries().length > 0) {
            Text('清空')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.err)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .onClick(() => { this.clearCustomEntries(); })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.sheetKind === 'names'
          ? ('发评人昵称包含任意条目即整条拦截（不分大小写，全档位生效，「鱼/鲸」简繁通吃，最多 ' + DAFEIYU_MAX_NAMES + ' 条、单条 ' + DAFEIYU_MAX_ENTRY_LEN + ' 字）。内置「肥鱼」账号名规则始终生效。')
          : ('评论正文包含任意条目即拦截（不分大小写，全档位生效，「鱼/鲸」简繁通吃，最多 ' + DAFEIYU_MAX_WORDS + ' 条、单条 ' + DAFEIYU_MAX_ENTRY_LEN + ' 字）。'))
          .fontSize(11.5)
          .fontColor(this.pal.dim2)
          .lineHeight(17)
          .width('100%')

        if (this.searchOpen) {
          UnifiedListSearchBar({
            query: this.searchQuery,
            placeholder: this.sheetKind === 'names' ? '搜索屏蔽用户名...' : '搜索自定义屏蔽词...',
            inputId: 'dafeiyu_rule_search_input',
            onQueryChange: (v: string) => { this.searchQuery = v; },
            onClear: () => { this.searchQuery = ''; }
          })
        } else {
          Row({ space: 8 }) {
            TextInput({
              text: this.draftText,
              placeholder: this.sheetKind === 'names' ? '输入用户名关键词，如 水军...' : '输入大肥鱼屏蔽词，回车添加...'
            })
              .layoutWeight(1)
              .height(40)
              .fontSize(Tokens.fsFoot)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.draftText = v; })
              .onSubmit(() => { this.addCustomEntry(); })

            Text('添加')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => { this.addCustomEntry(); })
          }
          .width('100%')
        }

        Column() {
          Row({ space: 8 }) {
            SymbolGlyph(this.sheetKind === 'names'
              ? $r('sys.symbol.person_badge_nosign')
              : $r('sys.symbol.doc_text_badge_nosign'))
              .fontSize(17)
              .fontColor([this.pal.accent])
              .flexShrink(0)
            Text(this.sheetKind === 'names' ? '已添加屏蔽用户名' : '已添加大肥鱼屏蔽词')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .layoutWeight(1)
            Text(formatListCountLabel(
              this.currentRuleRowsFiltered().length,
              this.currentRuleRowsAll().length,
              '条',
              this.searchQuery
            ))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.currentRuleRowsAll().length === 0) {
            this.sheetCardDivider()
            Text(this.sheetKind === 'names' ? '暂未添加自定义屏蔽用户名' : '暂未添加自定义大肥鱼屏蔽词')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .width('100%')
              .padding(14)
          } else if (this.currentRuleRowsFiltered().length === 0) {
            this.sheetCardDivider()
            Text('未找到匹配「' + this.searchQuery.trim() + '」的条目')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .width('100%')
              .padding(14)
          } else {
            Scroll() {
              Column() {
                ForEach(this.currentRuleRowsFiltered(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.sheetCardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: false,
                      inSheet: true,
                      actionLabel: '移除',
                      removeBtnId: 'dafeiyu_rule_remove_' + row.text,
                      onRemove: () => { this.removeCustomEntryByText(row.text); }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({
              maxHeight: resolveListSheetMaxHeightVp(this.winHeightVp, false, this.searchOpen)
            })
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }
        }
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '打击大肥鱼 Pro',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 1. 命中处理方式
            SettingsGroupTitle({
              label: '工作模式',
              entered: this.entered,
              distanceVp: this.cardDist('g_dfy_mode', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dfy_mode', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.AI_shield'),
                title: '命中处理方式',
                subtitle: '支持「折叠疑似」「仅标 AI 标签」「直接隐藏」三种模式自由切换',
                valueText: findPickLabel(DFY_MODE_OPTS, this.cfg.aiCommentFilterMode, '折叠疑似（推荐）'),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_mode', 40),
                onTap: () => { this.openSheet('mode'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '命中评论完全隐藏不显示',
                subtitle: '开启后被命中的评论直接完全隐藏不渲染；关闭时保留折叠灰条',
                isOn: this.cfg.aiCommentFilterMode === 'hide',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_mode', 40),
                onChanged: (v: boolean) => {
                  const cur: string = this.cfg.aiCommentFilterMode;
                  if (v && cur !== 'hide') {
                    this.save((c: AppSettings) => { c.aiCommentFilterMode = 'hide'; });
                    Toast.ok('已开启：命中评论完全隐藏不显示');
                  } else if (!v && cur === 'hide') {
                    this.save((c: AppSettings) => { c.aiCommentFilterMode = 'fold'; });
                    Toast.ok('已切换为折叠灰条显示');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.info_circle'),
                title: '显示评论区净化浮窗',
                subtitle: '默认关闭不遮挡视野；开启后在动态、专栏与短视频评论区顶部显示快捷浮窗条（视频播放页收纳于「播放工具箱」）',
                isOn: this.cfg.dafeiyuShowCount,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_mode', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.dafeiyuShowCount = v; });
                  if (v) {
                    Toast.ok(this.isFilterOn() ? '已开启评论区净化浮窗' : '已开启，启用评论净化后将在评论区顶部显示');
                  } else {
                    Toast.ok('已关闭评论区净化浮窗');
                  }
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dfy_mode', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dfy_mode', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dfy_mode')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dfy_mode', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_dfy_mode', n);
              this.recordAnchor('dfy_mode', n);
            })

            // 2. 筛选系统选择（直选三选一）
            SettingsGroupTitle({
              label: '筛选系统选择（可自由切换）',
              entered: this.entered,
              distanceVp: this.cardDist('g_dfy_engine', 180)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dfy_engine', n); })
            Column() {
              ForEach(DFY_ENGINE_OPTS, (opt: PickOption, idx: number) => {
                if (idx > 0) {
                  SettingsDivider()
                }
                Row({ space: 12 }) {
                  VividSpinIcon({
                    symbol: this.engineIcon(opt.id),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dfy_engine', 220),
                    glyphSize: 20,
                    slotSize: 22
                  })

                  Column({ space: 3 }) {
                    Text(opt.label)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.cfg.aiCommentEngine === opt.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.cfg.aiCommentEngine === opt.id ? Tokens.accent : Tokens.fg)
                    if (opt.desc !== undefined && opt.desc !== '') {
                      Text(opt.desc)
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                        .lineHeight(16)
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.cfg.aiCommentEngine === opt.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(16)
                      .fontColor([Tokens.accent])
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .backgroundColor(this.cfg.aiCommentEngine === opt.id ? Tokens.accentSoft : Color.Transparent)
                .opacity(this.isFilterOn() ? 1.0 : 0.42)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => {
                  if (!this.isFilterOn()) {
                    Toast.info('请先将「命中处理方式」切换为折叠或隐藏');
                    return;
                  }
                  Haptics.tick();
                  this.save((c: AppSettings) => { c.aiCommentEngine = opt.id; });
                  Toast.ok('已切换至「' + DafeiyuRuleEngine.engineLabel(opt.id) + '」');
                })
              }, (opt: PickOption) => opt.id + '_' + (this.cfg.aiCommentEngine === opt.id ? '1' : '0') + '_' + (this.isFilterOn() ? 'on' : 'off'))
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dfy_engine', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dfy_engine')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dfy_engine', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dfy_engine', n); })

            // 3. 大肥鱼规则筛选 Pro 参数
            SettingsGroupTitle({
              label: '大肥鱼规则筛选（Pro · 简繁通吃）',
              entered: this.entered,
              distanceVp: this.cardDist('g_dfy_pro', 360)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dfy_pro', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '屏蔽强度档位',
                subtitle: DafeiyuRuleEngine.tierDesc(this.cfg.dafeiyuTier),
                valueText: DafeiyuRuleEngine.tierLabel(this.cfg.dafeiyuTier),
                disabled: !this.usesDafeiyu(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_pro', 400),
                onTap: () => { this.openSheet('tier'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.text_bubble_left_2'),
                title: '楼中楼处理策略',
                subtitle: DafeiyuRuleEngine.subModeDesc(this.cfg.dafeiyuSubMode),
                valueText: DafeiyuRuleEngine.subModeLabel(this.cfg.dafeiyuSubMode),
                disabled: !this.usesDafeiyu(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_pro', 400),
                onTap: () => { this.openSheet('sub'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.doc_text_badge_nosign'),
                title: '自定义大肥鱼屏蔽词',
                subtitle: '匹配评论正文，所有档位生效，「鱼/鲸」简繁通吃',
                valueText: this.cfg.dafeiyuWords.length > 0 ? (this.cfg.dafeiyuWords.length + ' 条') : '',
                disabled: !this.usesDafeiyu(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_pro', 400),
                onTap: () => { this.openSheet('words'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_nosign'),
                title: '自定义大肥鱼屏蔽用户名',
                subtitle: '匹配发评人昵称，额外叠加在内置「肥鱼」账号名规则上',
                valueText: this.cfg.dafeiyuNames.length > 0 ? (this.cfg.dafeiyuNames.length + ' 条') : '',
                disabled: !this.usesDafeiyu(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_pro', 400),
                onTap: () => { this.openSheet('names'); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dfy_pro', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dfy_pro')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dfy_pro', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dfy_pro', n); })

            // 4. 智能综合评分参数（原有系统）
            SettingsGroupTitle({
              label: '智能综合评分（原有系统）',
              entered: this.entered,
              distanceVp: this.cardDist('g_dfy_smart', 540)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dfy_smart', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.gauge_with_dots_needle_33percent'),
                title: 'AI 识别灵敏度',
                subtitle: '宽松 68 / 均衡 55 / 严格 42，调节离线多维评分阈值',
                valueText: findPickLabel(DFY_SMART_TH_OPTS, String(this.cfg.aiCommentThreshold), '均衡（55 分·默认）'),
                disabled: !this.usesSmart(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_smart', 580),
                onTap: () => { this.openSheet('th'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.picture_on_square'),
                title: '灰区头像鲸鱼蓝检测',
                subtitle: '仅对灰区疑似评论后台轻量采样头像蓝色占比，首屏零阻塞',
                isOn: this.cfg.aiCommentAvatarScan,
                disabled: !this.usesSmart(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_smart', 580),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiCommentAvatarScan = v; }); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dfy_smart', 580), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dfy_smart')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dfy_smart', 580), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dfy_smart', n); })

            // 5. 评论区豁免与重置（4 项通用豁免已统一收归「动态与评论」，单一真相源无重叠）
            SettingsGroupTitle({
              label: '评论区豁免与重置',
              entered: this.entered,
              distanceVp: this.cardDist('g_dfy_exempt', 700)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dfy_exempt', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_checkmark'),
                title: '评论区通用豁免',
                subtitle: '置顶评论与 UP 主本人 / 点赞 / 回复豁免与关键词、等级过滤共用，统一在「动态与评论」管理',
                valueText: '已启用 ' + this.enabledExemptCount() + ' / 4 项',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_exempt', 740),
                onTap: () => {
                  this.stack.pushPathByName('settings_dyn_comment', makeSettingsAnchorParam('comment_exempt'));
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.bag'),
                title: '带货与口令软广过滤',
                subtitle: '屏蔽商品卡、商业短链、淘口令与外卖密令广告（统一在「动态与评论」管理）',
                valueText: (this.cfg.blockGoodsComment || this.cfg.blockSoftAdComment ||
                  this.cfg.blockGoodsDyn || this.cfg.blockSoftAdDyn) ? '已开启' : '未开启',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_exempt', 740),
                onTap: () => {
                  this.stack.pushPathByName('settings_dyn_comment', makeSettingsAnchorParam('comment_filter'));
                }
              })
                .id('settings_dafeiyu_ad_filter_link')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.arrow_counterclockwise'),
                title: '恢复大肥鱼 Pro 默认参数',
                subtitle: '重置处理方式、筛选系统、档位与楼中楼策略（保留自定义词表）',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_dfy_exempt', 740),
                onTap: () => {
                  const def: AppSettings = defaultAppSettings();
                  this.save((c: AppSettings) => {
                    c.aiCommentFilterMode = def.aiCommentFilterMode;
                    c.aiCommentEngine = def.aiCommentEngine;
                    c.aiCommentThreshold = def.aiCommentThreshold;
                    c.aiCommentAvatarScan = def.aiCommentAvatarScan;
                    c.dafeiyuTier = def.dafeiyuTier;
                    c.dafeiyuSubMode = def.dafeiyuSubMode;
                    c.dafeiyuShowCount = def.dafeiyuShowCount;
                  });
                  Haptics.success();
                  Toast.ok('已恢复大肥鱼 Pro 默认参数');
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dfy_exempt', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_dfy_exempt')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_dfy_exempt', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_dfy_exempt', n); })

            Text('规则筛选参考开源项目 bilibili-dafeiyu-blocker，全流程本机离线运行，共享 UP 白名单自动豁免。杀戮档会拦截含单字鱼/鲸及常见标点的正常评论，若误伤偏多可随时切回「标准」或「折叠疑似」模式。')
              .fontSize(12)
              .fontColor(Tokens.dim2)
              .lineHeight(18)
              .width('100%')
              .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.configSheet(), this.sheetOpts())
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
