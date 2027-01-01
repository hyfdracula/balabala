import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import {
  AI_PROVIDER_PRESETS,
  ASR_PROVIDER_PRESETS,
  AiClientApi,
  AiProviderPreset,
  AiTestResult
} from '../../core/api/AiClientApi';
import { AppSettings, PrefsStore, defaultAppSettings } from '../../core/storage/PrefsStore';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  OptionSheetContent,
  PickOption,
  SettingsBannerCard,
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

const AI_EFFORT_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（默认）', desc: '不强制指定推理档位，由模型服务端自动决定' },
  { id: 'low', label: '快速（Low）', desc: '低思考开销，响应最快、节省 Token' },
  { id: 'medium', label: '均衡（Medium）', desc: '兼顾总结质量与推理速度' },
  { id: 'high', label: '深度（High）', desc: '启用高深度推理（适用于 o1/R1/推理模型）' }
];

function findOpt(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return opts.length > 0 ? opts[0].label : '';
}

/**
 * AI 总结与语音转写统一二级页：
 * - 整合原分散在「搜索与过滤」下的「AI 总结」与「转写模型」为单一完整页面；
 * - 与播放页「信息面板标签页」双向联动：开启总开关自动确保「AI 总结」标签可见，若被手动隐藏顶部展示一键恢复横幅；
 * - 总开关 aiSummaryOn 关闭时，整组服务商、接口/模型/Key、连通测试、推理追问及语音转写兜底全部联动置灰禁用；
 * - 监听 settingsRev + onShown 双重热同步，支持搜索锚点直达滚动高亮（含旧路由 settings_asr 定位至 asr_section）。
 */
@Component
export struct SettingsAiSummaryPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_ai', ['settings_asr']);
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showKey: boolean = false;
  @State private showAsrKey: boolean = false;
  @State private testing: boolean = false;
  @State private testFeedback: string = '';
  @State private effortSheetOpen: boolean = false;
  @State private promptDraft: string = '';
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

  private isAiTabShown(): boolean {
    return this.cfg.infoPanelTabs.indexOf('ai') >= 0;
  }

  private setAiTabShown(show: boolean): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.infoPanelTabs.filter((x: string) => x !== 'ai');
      if (show) {
        next.push('ai');
      } else if (c.defaultVideoTab === 'ai') {
        c.defaultVideoTab = 'intro';
      }
      c.infoPanelTabs = next;
    });
    if (show) {
      Toast.ok('已恢复播放页顶栏「AI 总结」标签');
    } else {
      Toast.info('已隐藏顶栏标签，仍可在播放页「更多」进入 AI 总结');
    }
  }

  private hasSavedAiCredentials(): boolean {
    return this.cfg.aiApiKey.trim() !== '' || this.cfg.aiBaseUrl.trim() !== '' || this.cfg.aiModel.trim() !== '';
  }

  private isAsrControlsEnabled(): boolean {
    return this.cfg.asrEnabled;
  }

  private addPromptPreset(): void {
    if (!this.cfg.aiSummaryOn) {
      return;
    }
    const val: string = this.promptDraft.trim();
    if (val === '') {
      return;
    }
    this.save((c: AppSettings) => {
      if (c.aiPromptPresets.indexOf(val) < 0) {
        c.aiPromptPresets = c.aiPromptPresets.concat([val]);
      }
    });
    this.promptDraft = '';
    Haptics.tick();
  }

  private removePromptPreset(idx: number): void {
    if (!this.cfg.aiSummaryOn) {
      return;
    }
    this.save((c: AppSettings) => {
      const next: string[] = c.aiPromptPresets.slice();
      next.splice(idx, 1);
      c.aiPromptPresets = next;
    });
    Haptics.soft();
  }

  private resetPromptPresets(): void {
    if (!this.cfg.aiSummaryOn) {
      return;
    }
    const defList: string[] = defaultAppSettings().aiPromptPresets.slice();
    this.save((c: AppSettings) => {
      c.aiPromptPresets = defList;
    });
    Haptics.success();
    Toast.ok('已恢复默认追问预设');
  }

  @Builder
  effortSheet() {
    OptionSheetContent({
      title: 'AI 思考深度（reasoning_effort）',
      options: AI_EFFORT_OPTS,
      selectedId: this.cfg.aiThinkingEffort,
      onPick: (id: string) => {
        this.save((c: AppSettings) => { c.aiThinkingEffort = id; });
        this.effortSheetOpen = false;
      }
    })
  }

  private selectProvider(p: AiProviderPreset): void {
    if (!this.cfg.aiSummaryOn) {
      return;
    }
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.aiProvider = p.id;
      if (p.baseUrl !== '') {
        c.aiBaseUrl = p.baseUrl;
      }
      if (p.defaultModel !== '') {
        c.aiModel = p.defaultModel;
      }
    });
  }

  private selectAsrProvider(p: AiProviderPreset): void {
    if (!this.isAsrControlsEnabled()) {
      return;
    }
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.asrProvider = p.id;
      if (p.baseUrl !== '') {
        c.asrBaseUrl = p.baseUrl;
      }
      if (p.defaultModel !== '') {
        c.asrModel = p.defaultModel;
      }
    });
  }

  private async runTest(): Promise<void> {
    if (this.testing || !this.cfg.aiSummaryOn) {
      return;
    }
    this.testing = true;
    this.testFeedback = '正在测试接口连通性...';
    const res: AiTestResult = await AiClientApi.testChatConnection(this.cfg.aiBaseUrl, this.cfg.aiModel, this.cfg.aiApiKey);
    this.testing = false;
    if (res.ok) {
      let restoredTab: boolean = false;
      if (this.cfg.aiSummaryOn && !this.isAiTabShown()) {
        this.save((c: AppSettings) => {
          if (c.infoPanelTabs.indexOf('ai') < 0) {
            c.infoPanelTabs = c.infoPanelTabs.concat(['ai']);
            restoredTab = true;
          }
        });
      }
      const msg: string = restoredTab ? (res.message + ' · 已恢复播放页「AI 总结」标签') : res.message;
      this.testFeedback = msg;
      Haptics.success();
      Toast.ok(msg);
    } else {
      this.testFeedback = res.message;
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: 'AI 总结与语音转写',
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

              if (this.cfg.aiSummaryOn && !this.isAiTabShown()) {
                SettingsBannerCard({
                  icon: $r('sys.symbol.exclamationmark_circle_fill'),
                  title: '播放页「AI 总结」标签当前已隐藏',
                  subtitle: '你已启用 AI 总结，但播放页信息面板未勾选「AI 总结」标签（仍可在播放器「更多」工具箱进入），点击即可恢复顶栏入口。',
                  actionLabel: '立即显示',
                  warn: true,
                  entered: this.entered,
                  distanceVp: this.cardDist('b_ai_tab_hidden', 0),
                  onAction: () => {
                    this.setAiTabShown(true);
                  }
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('b_ai_tab_hidden', n); })
              }

              // 1. 总开关与播放页标签联动
              SettingsGroupTitle({
                label: '总开关与入口联动',
                entered: this.entered,
                distanceVp: this.cardDist('g_ai_master', 20)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ai_master', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.wand_and_stars'),
                  title: '启用 AI 总结',
                  subtitle: '开启后可在视频页顶栏「AI 总结」或播放页「更多」工具箱查看总结与字幕问答；关闭后不再读取字幕或调用总结模型，下方 AI 总结配置同步置灰（语音转写可独立开启）',
                  isOn: this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_master', 60),
                  onChanged: (v: boolean) => {
                    let restoredTab: boolean = false;
                    this.save((c: AppSettings) => {
                      c.aiSummaryOn = v;
                      if (v && c.infoPanelTabs.indexOf('ai') < 0) {
                        c.infoPanelTabs = c.infoPanelTabs.concat(['ai']);
                        restoredTab = true;
                      }
                    });
                    if (restoredTab) {
                      Toast.ok('已启用 AI 总结，并同步显示播放页「AI 总结」标签');
                    }
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bookmark'),
                  title: '在播放页显示「AI 总结」标签',
                  subtitle: this.cfg.aiSummaryOn
                    ? (this.isAiTabShown()
                      ? '与「播放设置 → 信息面板标签页」双向同步；隐藏后仍可在播放器「更多」工具箱一键直达'
                      : '当前顶栏标签已隐藏，打开即可立即恢复显示（也可在播放器「更多」进入）')
                    : '需先开启上方「启用 AI 总结」总开关',
                  isOn: this.cfg.aiSummaryOn && this.isAiTabShown(),
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_master', 60),
                  onChanged: (v: boolean) => {
                    this.setAiTabShown(v);
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt'),
                  title: '进入页签自动生成',
                  subtitle: '默认关闭，需手动点击「生成总结」才发起请求，避免进入即消耗 Token',
                  isOn: this.cfg.aiAutoGenerate,
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_master', 60),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiAutoGenerate = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.checkmark_shield'),
                  title: '优先使用 B 站官方总结',
                  subtitle: '有 B 站官方 AI 总结时免费直取，无官方总结时再调用自定义模型 API',
                  isOn: this.cfg.aiPreferOfficial,
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_master', 60),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiPreferOfficial = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '调整播放页信息面板标签顺序',
                  subtitle: '前往「播放设置」调整评论 / 推荐 / AI 总结的排序',
                  valueText: this.cfg.aiSummaryOn && this.isAiTabShown() ? '已展示' : '未展示',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_master', 60),
                  onTap: () => {
                    this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('panel_tabs'));
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'ai_master', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ai_master', 60), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_ai_master')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ai_master', 60), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_ai_master', n);
                this.recordAnchor('ai_master', n);
              })

              // 2. 模型服务商
              SettingsGroupTitle({
                label: '模型服务',
                entered: this.entered,
                distanceVp: this.cardDist('g_ai_provider', 220)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ai_provider', n); })
              Column() {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.AI_wand_stars_and_cloud'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ai_provider', 260),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('兼容 OpenAI 接口服务商预设')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 9 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                ForEach(AI_PROVIDER_PRESETS, (p: AiProviderPreset, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  Row() {
                    Text(p.name)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.cfg.aiProvider === p.id ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.cfg.aiProvider === p.id ? Tokens.accent : Tokens.fg)
                      .layoutWeight(1)
                    if (this.cfg.aiProvider === p.id) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(16)
                        .fontColor([Tokens.accent])
                    }
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 13, bottom: 13 })
                  .onClick(() => { this.selectProvider(p); })
                }, (p: AiProviderPreset) => p.id + '_' + (this.cfg.aiProvider === p.id ? '1' : '0'))
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'ai_provider', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .enabled(this.cfg.aiSummaryOn)
              .clip(true)
              .opacity(this.useBloom()
                ? (this.entered ? (this.cfg.aiSummaryOn ? 1.0 : 0.42) : 0)
                : (this.cfg.aiSummaryOn ? 1.0 : 0.42))
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ai_provider', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_ai_provider')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ai_provider', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_ai_provider', n);
                this.recordAnchor('ai_provider', n);
              })

              Text('选择服务商后会自动填入接口地址与默认模型；接口需兼容 OpenAI Chat Completions。开启「优先使用 B 站官方总结」时，仅在视频无官方总结时才调用 API；未填写 API Key 也可免费读取 B 站官方 AI 总结。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')
                .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp) })

              // 3. 接口与密钥
              SettingsGroupTitle({
                label: '接口与密钥',
                entered: this.entered,
                distanceVp: this.cardDist('g_ai_api', 380)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ai_api', n); })
              Column() {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.key_shield'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ai_api', 420),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('自定义模型连接参数')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 9 })
                .opacity(this.cfg.aiSummaryOn ? 1.0 : 0.42)
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.link'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ai_provider', 260),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('接口地址')
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .width(68)
                  TextInput({ text: this.cfg.aiBaseUrl, placeholder: 'https://api.deepseek.com' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .enabled(this.cfg.aiSummaryOn)
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.aiBaseUrl = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .opacity(this.cfg.aiSummaryOn ? 1.0 : 0.42)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.wand_and_stars'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ai_provider', 260),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('模型')
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .width(68)
                  TextInput({ text: this.cfg.aiModel, placeholder: 'deepseek-chat / qwen-flash' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .enabled(this.cfg.aiSummaryOn)
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.aiModel = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .opacity(this.cfg.aiSummaryOn ? 1.0 : 0.42)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.key'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ai_provider', 260),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('API Key')
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .width(68)
                  TextInput({ text: this.cfg.aiApiKey, placeholder: 'sk-...' })
                    .layoutWeight(1)
                    .height(38)
                    .type(this.showKey ? InputType.Normal : InputType.Password)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .enabled(this.cfg.aiSummaryOn)
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.aiApiKey = v; }); })
                  Text(this.showKey ? '隐藏' : '显示')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.accent)
                    .padding({ left: 4, right: 2 })
                    .enabled(this.cfg.aiSummaryOn)
                    .onClick(() => {
                      if (!this.cfg.aiSummaryOn) {
                        return;
                      }
                      Haptics.tap();
                      this.showKey = !this.showKey;
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .opacity(this.cfg.aiSummaryOn ? 1.0 : 0.42)

                SettingsDivider()

                SettingsLinkRow({
                  icon: $r('sys.symbol.link'),
                  title: this.testing ? '正在测试连接...' : '测试接口连通性',
                  valueText: this.testFeedback,
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_api', 420),
                  onTap: () => { void this.runTest(); }
                })

                SettingsDivider()

                SettingsLinkRow({
                  icon: $r('sys.symbol.trash'),
                  title: '清除接口与密钥',
                  danger: true,
                  disabled: !this.hasSavedAiCredentials(),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_api', 420),
                  onTap: () => {
                    this.save((c: AppSettings) => {
                      c.aiApiKey = '';
                      c.aiBaseUrl = '';
                      c.aiModel = '';
                    });
                    this.testFeedback = '';
                    Toast.ok('已清除本机保存的接口与密钥');
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'ai_api', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ai_api', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_ai_api')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ai_api', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_ai_api', n);
                this.recordAnchor('ai_api', n);
              })

              // 4. 推理与快捷追问预设
              SettingsGroupTitle({
                label: '推理与快捷追问预设',
                entered: this.entered,
                distanceVp: this.cardDist('g_ai_prompt', 560)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ai_prompt', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.AI_lightbulb_max'),
                  title: 'AI 思考深度',
                  subtitle: '支持 OpenAI reasoning_effort 的推理模型可调节思考深度',
                  valueText: findOpt(AI_EFFORT_OPTS, this.cfg.aiThinkingEffort),
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ai_prompt', 600),
                  onTap: () => { this.effortSheetOpen = true; }
                })
                SettingsDivider()
                Column({ space: 10 }) {
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.AI_message'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_ai_prompt', 600),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('快捷追问 Prompt 预设（视频页 AI 对话栏一键发送）')
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.dim)
                      .layoutWeight(1)
                    Text('恢复默认')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .onClick(() => { this.resetPromptPresets(); })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    TextInput({ text: this.promptDraft, placeholder: '新增一条快捷追问指令...' })
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Tokens.surface2)
                      .borderRadius(Tokens.rPill)
                      .padding({ left: 12, right: 12 })
                      .enabled(this.cfg.aiSummaryOn)
                      .onChange((v: string) => { this.promptDraft = v; })
                      .onSubmit(() => { this.addPromptPreset(); })
                    Text('添加')
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.accentInk)
                      .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accent)
                      .onClick(() => { this.addPromptPreset(); })
                  }
                  .width('100%')

                  if (this.cfg.aiPromptPresets.length === 0) {
                    Text('暂无预设，可添加自定义追问或点击右上角恢复默认')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  } else {
                    Column({ space: 6 }) {
                      ForEach(this.cfg.aiPromptPresets, (pt: string, idx: number) => {
                        Row({ space: 8 }) {
                          Text(pt)
                            .fontSize(Tokens.fsFoot)
                            .fontColor(Tokens.fg)
                            .layoutWeight(1)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          SymbolGlyph($r('sys.symbol.xmark'))
                            .fontSize(12)
                            .fontColor([Tokens.dim2])
                            .padding(6)
                            .onClick(() => { this.removePromptPreset(idx); })
                        }
                        .width('100%')
                        .padding({ left: 12, right: 8, top: 7, bottom: 7 })
                        .borderRadius(Tokens.rMd)
                        .backgroundColor(Tokens.surface2)
                      }, (pt: string, idx: number) => 'aip_' + idx + '_' + pt)
                    }
                    .width('100%')
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 14 })
                .opacity(this.cfg.aiSummaryOn ? 1.0 : 0.42)
                .enabled(this.cfg.aiSummaryOn)
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'ai_prompt', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ai_prompt', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_ai_prompt')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ai_prompt', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_ai_prompt', n);
                this.recordAnchor('ai_prompt', n);
              })

              // 5. 语音转写（独立于 AI 总结开关，支持播放页手动转写挂载画面字幕及 AI 问答兜底）
              SettingsGroupTitle({
                label: '语音转写（字幕兜底与 AI 文稿）',
                entered: this.entered,
                distanceVp: this.cardDist('g_asr', 740)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_asr', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.mic'),
                  title: '启用语音转写 API',
                  subtitle: '开启后可在播放页字幕列表、更多工具箱或 AI 问答中手动调用自配接口转写视频音频并挂载为画面字幕，兜底无字幕或官方字幕识别出错的情况（按需手动触发，不自动扣费）',
                  isOn: this.cfg.asrEnabled,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_asr', 780),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.asrEnabled = v; }); }
                })

                SettingsDivider()

                SettingsToggleRow({
                  icon: $r('sys.symbol.waveform_bubble'),
                  title: '未开启画面字幕时仍供 AI 使用',
                  subtitle: this.cfg.aiSummaryOn
                    ? '播放页关闭 CC/AI 字幕（避免与视频内嵌字幕重叠）时，AI 总结与字幕问答仍自动读取官方字幕或调用语音转写'
                    : '仅作用于 AI 总结与字幕问答，需先开启上方「启用 AI 总结」总开关',
                  isOn: this.cfg.aiSummaryOn && this.cfg.asrAlwaysForAi,
                  disabled: !this.cfg.aiSummaryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_asr', 780),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.asrAlwaysForAi = v; }); }
                })

                SettingsDivider()

                Column() {
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.waveform'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_asr', 780),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text('转写服务商与密钥配置')
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.dim)
                      .layoutWeight(1)
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 9 })
                  .alignItems(VerticalAlign.Center)

                  SettingsDivider()

                  ForEach(ASR_PROVIDER_PRESETS, (p: AiProviderPreset, idx: number) => {
                    if (idx > 0) {
                      SettingsDivider()
                    }
                    Row() {
                      Column({ space: 2 }) {
                        Text(p.name)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(this.cfg.asrProvider === p.id ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(this.cfg.asrProvider === p.id ? Tokens.accent : Tokens.fg)
                        Text(p.hint)
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      if (this.cfg.asrProvider === p.id) {
                        SymbolGlyph($r('sys.symbol.checkmark'))
                          .fontSize(16)
                          .fontColor([Tokens.accent])
                      }
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                    .onClick(() => { this.selectAsrProvider(p); })
                  }, (p: AiProviderPreset) => 'asr_' + p.id + '_' + (this.cfg.asrProvider === p.id ? '1' : '0'))

                  SettingsDivider()

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.link'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_asr', 780),
                      glyphSize: 18,
                      slotSize: 20
                    })
                    Text('转写地址').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68)
                    TextInput({ text: this.cfg.asrBaseUrl, placeholder: 'https://api.siliconflow.cn/v1' })
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Tokens.surface2)
                      .borderRadius(10)
                      .padding({ left: 10, right: 10 })
                      .enabled(this.isAsrControlsEnabled())
                      .onChange((v: string) => { this.save((c: AppSettings) => { c.asrBaseUrl = v; }); })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                  SettingsDivider()

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.waveform'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_asr', 780),
                      glyphSize: 18,
                      slotSize: 20
                    })
                    Text('转写模型').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68)
                    TextInput({ text: this.cfg.asrModel, placeholder: 'FunAudioLLM/SenseVoiceSmall' })
                      .layoutWeight(1)
                      .height(38)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Tokens.surface2)
                      .borderRadius(10)
                      .padding({ left: 10, right: 10 })
                      .enabled(this.isAsrControlsEnabled())
                      .onChange((v: string) => { this.save((c: AppSettings) => { c.asrModel = v; }); })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                  SettingsDivider()

                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.key'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_asr', 780),
                      glyphSize: 18,
                      slotSize: 20
                    })
                    Text('API Key').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68)
                    TextInput({ text: this.cfg.asrApiKey, placeholder: 'sk-...' })
                      .layoutWeight(1)
                      .height(38)
                      .type(this.showAsrKey ? InputType.Normal : InputType.Password)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Tokens.surface2)
                      .borderRadius(10)
                      .padding({ left: 10, right: 10 })
                      .enabled(this.isAsrControlsEnabled())
                      .onChange((v: string) => { this.save((c: AppSettings) => { c.asrApiKey = v; }); })
                    Text(this.showAsrKey ? '隐藏' : '显示')
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.accent)
                      .enabled(this.isAsrControlsEnabled())
                      .onClick(() => {
                        if (!this.isAsrControlsEnabled()) {
                          return;
                        }
                        Haptics.tap();
                        this.showAsrKey = !this.showAsrKey;
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }
                .width('100%')
                .opacity(this.isAsrControlsEnabled() ? 1.0 : 0.42)
                .enabled(this.isAsrControlsEnabled())
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'asr_section', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_asr', 780), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_asr')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_asr', 780), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_asr', n);
                this.recordAnchor('asr_section', n);
              })

              Text('支持 Whisper（可返回逐句精准时间轴）及 SenseVoice 等兼容 /audio/transcriptions 的接口；无时间戳的纯文本模型将按语速估算时间轴。上传前将优先选用低码率音轨并自动压码至 64kbps（失败自动回退原音轨），单视频上传上限 50MB（OpenAI 官方端点自动适配 24MB），转写结果自动本地缓存（最多 50 条，清除缓存时同步清理）。')
                .id('settings_asr_limit_hint')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')
                .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp) })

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
          .bindSheet($$this.effortSheetOpen, this.effortSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.effortSheetOpen = false;
          }))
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

/** 兼容旧路由 `settings_asr`：直接复用统一页并自动滚动高亮至语音转写兜底区块 */
@Component
export struct SettingsAsrPage {
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @State private entered: boolean = true;
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;

  aboutToAppear(): void {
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
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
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

  build() {
    SettingsAiSummaryPage({ anchorId: 'asr_section' })
  }
}
