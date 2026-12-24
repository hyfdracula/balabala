import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { QqShareHelper, QqShareSelfCheckResult } from '../../common/QqShareHelper';
import {
  QQ_SHARE_STYLE_ARK_CARD,
  QQ_SHARE_STYLE_BIG_IMAGE,
  ResolvedQqShareConfig,
  formatQqConfigMissingHint,
  maskQqSecret,
  normalizeQqShareStyle,
  qqShareStyleSummary,
  resolveEffectiveQqShareConfig,
  validateQqConnectAppId
} from '../../common/QqShareProtocol';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsBannerCard,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

interface QqStyleOption {
  id: string;
  title: string;
  desc: string;
  badge: string;
}

const QQ_STYLE_OPTIONS: QqStyleOption[] = [
  {
    id: QQ_SHARE_STYLE_ARK_CARD,
    title: 'Ark 图文分享卡片（默认）',
    desc: '直发 QQ 原生 Ark 富媒体卡片，包含视频封面图、标题、UP 主信息与点击直达 B 站链接',
    badge: 'msg_style=0'
  },
  {
    id: QQ_SHARE_STYLE_BIG_IMAGE,
    title: 'QQ 大图海报卡片',
    desc: '离屏绘制 760x740 高清视频封面与可扫码直达二维码，经 QQ 互联大图通道直发好友或群聊',
    badge: 'msg_style=6'
  }
];

/**
 * QQ 互联 Ark 图片分享卡片配置二级设置页：
 * - 支持自由切换「Ark 图文分享卡片（msg_style=0）」与「QQ 大图海报卡片（msg_style=6）」；
 * - 支持录入并保存 QQ 互联开放平台分配的纯数字 AppID 与 AppKey（AppKey 走密码框隐藏，并在备份中受 AES-256-GCM 口令保护）；
 * - 提供一键「环境与签名自检」（现场跑官方 RFC 2104 HMAC-SHA1 测试向量 + 检测本机 QQ 客户端安装态）；
 * - 未配置或未安装 QQ 时在播放页自动提供「封面图卡」系统分享无缝兜底，绝不破坏既有分享体验。
 */
@Component
export struct SettingsQqSharePage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_qq_share');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private appIdDraft: string = PrefsStore.settings().qqShareAppId;
  @State private appKeyDraft: string = PrefsStore.settings().qqShareAppKey;
  @State private showAppKey: boolean = false;
  @State private qqInstalled: boolean = false;
  @State private checkFeedback: string = '';
  @State private checkDetail: string = '';
  @State private checkOk: boolean = false;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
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
    const latest: AppSettings = PrefsStore.settings();
    this.cfg = latest;
    this.appIdDraft = latest.qqShareAppId;
    this.appKeyDraft = latest.qqShareAppKey;
    this.qqInstalled = QqShareHelper.isQqInstalled();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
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

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private effectiveConfig(): ResolvedQqShareConfig {
    return resolveEffectiveQqShareConfig(this.cfg.qqShareAppId, this.cfg.qqShareAppKey, this.cfg.qqShareStyle);
  }

  private saveCredentials(): void {
    const cleanId: string = this.appIdDraft.trim();
    const cleanKey: string = this.appKeyDraft.trim();
    if (cleanId !== '' && validateQqConnectAppId(cleanId) <= 0) {
      Haptics.warn();
      Toast.err('AppID 须为纯数字编号（例如 102012345）');
      return;
    }
    if ((cleanId !== '' && cleanKey === '') || (cleanId === '' && cleanKey !== '')) {
      Haptics.warn();
      Toast.err('请同时填写 QQ 互联 AppID 与 AppKey，或清空两项以停用');
      return;
    }
    this.save((c: AppSettings) => {
      c.qqShareAppId = cleanId;
      c.qqShareAppKey = cleanKey;
    });
    this.appIdDraft = cleanId;
    this.appKeyDraft = cleanKey;
    this.qqInstalled = QqShareHelper.isQqInstalled();
    Haptics.success();
    if (cleanId === '' && cleanKey === '') {
      this.checkFeedback = '';
      this.checkDetail = '';
      Toast.ok('已清空 QQ 互联凭据，将回退封面图卡系统分享');
    } else {
      Toast.ok('已保存 QQ 互联凭据（AppID ' + cleanId + '）');
    }
  }

  private clearCredentials(): void {
    Haptics.soft();
    this.appIdDraft = '';
    this.appKeyDraft = '';
    this.save((c: AppSettings) => {
      c.qqShareAppId = '';
      c.qqShareAppKey = '';
    });
    this.checkFeedback = '';
    this.checkDetail = '';
    this.checkOk = false;
    Toast.ok('已清除本地保存的 QQ 互联 AppID 与 AppKey');
  }

  private runSelfCheck(): void {
    Haptics.tap();
    const res: QqShareSelfCheckResult = QqShareHelper.runSelfCheck(
      this.appIdDraft,
      this.appKeyDraft,
      this.cfg.qqShareStyle
    );
    this.qqInstalled = res.qqInstalled;
    this.checkOk = res.ok;
    this.checkFeedback = res.summary;
    this.checkDetail = res.detail;
    if (res.ok) {
      Haptics.success();
      Toast.ok(res.summary);
    } else {
      Haptics.warn();
      Toast.info(res.summary);
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: 'QQ Ark 图片分享卡片',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  @Builder
  guideStepRow(num: string, title: string, desc: string) {
    Row({ space: 10 }) {
      Text(num)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.accentInk)
        .width(20)
        .height(20)
        .textAlign(TextAlign.Center)
        .borderRadius(10)
        .backgroundColor(this.pal.accent)
      Column({ space: 2 }) {
        Text(title)
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .width('100%')
        Text(desc)
          .fontSize(11.5)
          .fontColor(this.pal.dim)
          .lineHeight(17)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 14 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 1. 顶部状态横幅
              SettingsBannerCard({
                icon: $r('sys.symbol.paperplane_fill'),
                title: this.effectiveConfig().configured
                  ? ('QQ 互联 Ark 分享已就绪（AppID ' + this.effectiveConfig().appIdText + '）')
                  : 'QQ 互联 Ark 图片分享卡片（待配置）',
                subtitle: this.effectiveConfig().configured
                  ? (qqShareStyleSummary(this.cfg.qqShareStyle) + ' · 本机 QQ 客户端：' + (this.qqInstalled ? '已安装' : '未检测到，将自动回退封面图卡'))
                  : (formatQqConfigMissingHint(this.effectiveConfig().missingReason) + '；开源版不内置私钥，未配置前播放页仍可一键发送高清「封面图卡」到 QQ。'),
                entered: this.entered,
                distanceVp: this.cardDist('b_qq_status', 0)
              })
                .id('settings_qq_share_banner')
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('b_qq_status', n); })

              // 2. 分享卡片形态选择
              SettingsGroupTitle({
                label: 'QQ 分享卡片形态',
                entered: this.entered,
                distanceVp: this.cardDist('g_qq_style', 140)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_qq_style', n); })

              Column() {
                ForEach(QQ_STYLE_OPTIONS, (opt: QqStyleOption, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: opt.id === QQ_SHARE_STYLE_BIG_IMAGE
                        ? $r('sys.symbol.picture_on_square')
                        : $r('sys.symbol.paperplane_fill'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_qq_style', 180),
                      glyphSize: 18,
                      slotSize: 22
                    })
                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(opt.title)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(normalizeQqShareStyle(this.cfg.qqShareStyle) === opt.id ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(normalizeQqShareStyle(this.cfg.qqShareStyle) === opt.id ? this.pal.accent : this.pal.fg)
                        Text(opt.badge)
                          .fontSize(10)
                          .fontColor(this.pal.dim)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor(this.pal.surface2)
                      }
                      .alignItems(VerticalAlign.Center)
                      Text(opt.desc)
                        .fontSize(11.5)
                        .fontColor(this.pal.dim)
                        .lineHeight(17)
                        .width('100%')
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    if (normalizeQqShareStyle(this.cfg.qqShareStyle) === opt.id) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(16)
                        .fontColor([this.pal.accent])
                    }
                  }
                  .id('settings_qq_share_style_' + opt.id)
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.qqShareStyle = opt.id; });
                  })
                }, (opt: QqStyleOption) => opt.id + '_' + (normalizeQqShareStyle(this.cfg.qqShareStyle) === opt.id ? '1' : '0'))
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'qq_style', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_qq_style', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_qq_style')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_qq_style', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_qq_style', n);
                this.recordAnchor('qq_style', n);
              })

              // 3. QQ 互联开发者凭据
              SettingsGroupTitle({
                label: 'QQ 互联凭据（HMAC-SHA1 签名）',
                entered: this.entered,
                distanceVp: this.cardDist('g_qq_creds', 340)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_qq_creds', n); })

              Column() {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.key_shield'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_qq_creds', 380),
                    glyphSize: 18,
                    slotSize: 22
                  })
                  Text('仅保存在本机隐私存储；明文导出自动脱敏，加密备份受 AES-256-GCM 保护')
                    .fontSize(11.5)
                    .fontColor(this.pal.dim)
                    .lineHeight(16)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.info_circle'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_qq_creds', 380),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('AppID')
                    .fontSize(Tokens.fsBody)
                    .fontColor(this.pal.fg)
                    .width(64)
                  TextInput({ text: this.appIdDraft, placeholder: 'QQ 互联纯数字 AppID' })
                    .id('settings_qq_share_appid_input')
                    .layoutWeight(1)
                    .height(38)
                    .type(InputType.Number)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => {
                      this.appIdDraft = v;
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.key'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_qq_creds', 380),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('AppKey')
                    .fontSize(Tokens.fsBody)
                    .fontColor(this.pal.fg)
                    .width(64)
                  TextInput({ text: this.appKeyDraft, placeholder: 'QQ 互联 AppKey' })
                    .id('settings_qq_share_appkey_input')
                    .layoutWeight(1)
                    .height(38)
                    .type(this.showAppKey ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => {
                      this.appKeyDraft = v;
                    })
                  Text(this.showAppKey ? '隐藏' : '显示')
                    .id('settings_qq_share_toggle_key_btn')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.accent)
                    .padding({ left: 4, right: 2 })
                    .onClick(() => {
                      Haptics.tap();
                      this.showAppKey = !this.showAppKey;
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 10 }) {
                  Text('保存配置')
                    .id('settings_qq_share_save_btn')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accentInk)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(38)
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.accentRev >= 0 ? this.pal.accent : this.pal.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      this.saveCredentials();
                    })

                  Text('签名与环境自检')
                    .id('settings_qq_share_test_btn')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .height(38)
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accentSoft)
                    .border({ width: 0.8, color: this.pal.accentTintBorder })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      this.runSelfCheck();
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 10 })

                if (this.cfg.qqShareAppId !== '' || this.cfg.qqShareAppKey !== '') {
                  Row({ space: 8 }) {
                    Text('当前已保存：AppID ' + (this.cfg.qqShareAppId !== '' ? this.cfg.qqShareAppId : '空') +
                      ' · AppKey ' + maskQqSecret(this.cfg.qqShareAppKey))
                      .fontSize(11)
                      .fontColor(this.pal.dim)
                      .layoutWeight(1)
                    Text('清空')
                      .id('settings_qq_share_clear_btn')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.err)
                      .padding({ left: 8, right: 4, top: 2, bottom: 2 })
                      .onClick(() => {
                        this.clearCredentials();
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, bottom: 10 })
                  .alignItems(VerticalAlign.Center)
                }

                if (this.checkFeedback !== '') {
                  Column({ space: 3 }) {
                    Text(this.checkFeedback)
                      .id('settings_qq_share_check_feedback')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.checkOk ? this.pal.accent : this.pal.fg)
                      .width('100%')
                    if (this.checkDetail !== '') {
                      Text(this.checkDetail)
                        .fontSize(11)
                        .fontColor(this.pal.dim)
                        .lineHeight(16)
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 8, bottom: 12 })
                  .backgroundColor(this.pal.surface2)
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'qq_creds', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_qq_creds', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_qq_creds')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_qq_creds', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_qq_creds', n);
                this.recordAnchor('qq_creds', n);
              })

              // 4. QQ 互联开发者注册与接入说明
              SettingsGroupTitle({
                label: 'QQ 互联接入说明与回退策略',
                entered: this.entered,
                distanceVp: this.cardDist('g_qq_guide', 580)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_qq_guide', n); })

              Column({ space: 10 }) {
                this.guideStepRow(
                  '1',
                  '在 QQ 互联开放平台创建鸿蒙移动应用',
                  '登录 connect.qq.com，创建移动应用并填写鸿蒙包名（com.balabala.app）与 AppIdentifier，审核通过后获取纯数字 AppID 与 AppKey，并开启「分享至 QQ」接口权限。'
                )
                this.guideStepRow(
                  '2',
                  '鸿蒙 QQ 端签名与发送链路',
                  'BalaBala 已内置零依赖 QQ 互联 HarmonyOS OpenAPI v1.0.4 签名与拉起协议：Ark 图文卡通过 App Linking 唤起 QQ 选人，大图卡通过临时读权限直发离屏二维码海报。'
                )
                this.guideStepRow(
                  '3',
                  '未配置或未安装 QQ 时的无缝兜底',
                  '未填写凭据或本机未安装鸿蒙版 QQ 时，不会阻塞分享，可在播放页一键改发「封面图卡」系统分享，稳定保留视频封面、标题与扫码直达能力。'
                )
              }
              .width('100%')
              .padding(14)
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'qq_guide', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_qq_guide', 620), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_qq_guide')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_qq_guide', 620), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_qq_guide', n);
                this.recordAnchor('qq_guide', n);
              })

              Blank().height(this.bottomInset + 24)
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
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal.bg)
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
    .backgroundColor(this.pal.bg)
  }
}
