import { resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  WechatAppSignatureInfo,
  WechatShareHelper,
  WechatShareSelfCheckResult
} from '../../common/WechatShareHelper';
import {
  ResolvedWechatShareConfig,
  WECHAT_SHARE_SCENE_SESSION,
  WECHAT_SHARE_SCENE_TIMELINE,
  WECHAT_SHARE_STYLE_POSTER_IMAGE,
  WECHAT_SHARE_STYLE_WEBPAGE_CARD,
  formatWechatConfigMissingHint,
  maskWechatAppId,
  normalizeWechatShareScene,
  normalizeWechatShareStyle,
  resolveEffectiveWechatShareConfig,
  validateWechatOpenAppId,
  wechatShareSceneLabel,
  wechatShareStyleSummary
} from '../../common/WechatShareProtocol';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsBannerCard,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  VividSpinIcon,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

interface WechatOptionItem {
  id: string;
  title: string;
  desc: string;
  badge: string;
}

const WECHAT_STYLE_OPTIONS: WechatOptionItem[] = [
  {
    id: WECHAT_SHARE_STYLE_WEBPAGE_CARD,
    title: '原生链接卡片（带封面缩略图）',
    desc: '通过微信 OpenSDK 发送 WXWebpageObject，携带 1:1 封面缩略图、视频标题、UP 主摘要与 B 站直达链接',
    badge: 'TYPE_URL'
  },
  {
    id: WECHAT_SHARE_STYLE_POSTER_IMAGE,
    title: '微信直发封面海报',
    desc: '离屏渲染 760x740 高清视频封面与可扫码直达二维码，经微信 OpenSDK 直发好友或朋友圈',
    badge: 'TYPE_IMAGE'
  }
];

const WECHAT_SCENE_OPTIONS: WechatOptionItem[] = [
  {
    id: WECHAT_SHARE_SCENE_SESSION,
    title: '发送给微信好友 / 群聊（默认）',
    desc: '唤起微信选人列表，将视频链接卡片或海报发送至聊天会话',
    badge: 'scene=0'
  },
  {
    id: WECHAT_SHARE_SCENE_TIMELINE,
    title: '分享到微信朋友圈',
    desc: '唤起微信朋友圈发布页，附带视频封面缩略图与直达链接',
    badge: 'scene=1'
  }
];

/**
 * 微信链接分享卡片配置二级设置页：
 * - 透明说明鸿蒙系统分享（ShareKit）传给微信的链接被微信端忽略封面缩略图与副标题的平台现状；
 * - 提供零第三方 ohpm 依赖的微信 OpenSDK 原生链接卡片配置入口（移动应用 AppID、卡片形态、目标场景）；
 * - 现场展示并支持一键复制当前安装包的 Bundle ID 与 AGC AppIdentifier，配合「协议与环境自检」一键排错；
 * - 未配置或个人构建时，始终保留播放页「封面图卡」无门槛带封面扫码分享兜底。
 */
@Component
export struct SettingsWechatSharePage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_wechat_share');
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
  @State private appIdDraft: string = PrefsStore.settings().wechatShareAppId;
  @State private wechatInstalled: boolean = false;
  @State private openSdkLinkReady: boolean = false;
  @State private selfBundleName: string = AppCtx.bundleName();
  @State private selfAppIdentifier: string = '';
  @State private checkFeedback: string = '';
  @State private checkDetail: string = '';
  @State private checkOk: boolean = false;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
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
    this.appIdDraft = latest.wechatShareAppId;
    this.wechatInstalled = WechatShareHelper.isWechatInstalled();
    this.openSdkLinkReady = WechatShareHelper.canOpenWechatSdkLink();
    const sig: WechatAppSignatureInfo = WechatShareHelper.getSelfAppSignatureInfo();
    this.selfBundleName = sig.bundleName;
    this.selfAppIdentifier = sig.appIdentifier;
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

  private effectiveConfig(): ResolvedWechatShareConfig {
    return resolveEffectiveWechatShareConfig(
      this.cfg.wechatShareAppId,
      this.cfg.wechatShareStyle,
      this.cfg.wechatShareScene
    );
  }

  private saveAppId(): void {
    const raw: string = this.appIdDraft.trim();
    if (raw !== '') {
      const valid: string = validateWechatOpenAppId(raw);
      if (valid === '') {
        Haptics.warn();
        Toast.err('AppID 格式应为 wx 开头的 18 位十六进制编号（如 wx0123456789abcdef）');
        return;
      }
      this.save((c: AppSettings) => {
        c.wechatShareAppId = valid;
      });
      this.appIdDraft = valid;
      this.wechatInstalled = WechatShareHelper.isWechatInstalled();
      this.openSdkLinkReady = WechatShareHelper.canOpenWechatSdkLink();
      Haptics.success();
      Toast.ok('已保存微信开放平台 AppID（' + maskWechatAppId(valid) + '）');
      return;
    }
    this.save((c: AppSettings) => {
      c.wechatShareAppId = '';
    });
    this.appIdDraft = '';
    this.checkFeedback = '';
    this.checkDetail = '';
    this.checkOk = false;
    Haptics.success();
    Toast.ok('已清空微信开放平台 AppID，将引导使用封面图卡');
  }

  private clearAppId(): void {
    Haptics.soft();
    this.appIdDraft = '';
    this.save((c: AppSettings) => {
      c.wechatShareAppId = '';
    });
    this.checkFeedback = '';
    this.checkDetail = '';
    this.checkOk = false;
    Toast.ok('已清除本地保存的微信开放平台 AppID');
  }

  private runSelfCheck(): void {
    Haptics.tap();
    const res: WechatShareSelfCheckResult = WechatShareHelper.runSelfCheck(
      this.appIdDraft,
      this.cfg.wechatShareStyle,
      this.cfg.wechatShareScene
    );
    this.wechatInstalled = res.wechatInstalled;
    this.openSdkLinkReady = res.openSdkLinkReady;
    this.selfBundleName = res.bundleName;
    this.selfAppIdentifier = res.appIdentifier;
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
      title: '微信链接分享卡片',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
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
                  ? ('微信 OpenSDK 分享已就绪（' + maskWechatAppId(this.effectiveConfig().appId) + '）')
                  : '微信链接分享卡片（待配置 AppID）',
                subtitle: this.effectiveConfig().configured
                  ? (wechatShareStyleSummary(this.cfg.wechatShareStyle) + ' · 目标：' +
                    wechatShareSceneLabel(this.cfg.wechatShareScene) + ' · 本机微信：' +
                    (this.wechatInstalled ? '已安装' : '未检测到，将自动回退封面图卡'))
                  : ('鸿蒙系统分享传给微信的链接会被微信端忽略封面缩略图；' +
                    formatWechatConfigMissingHint(this.effectiveConfig().missingReason) + '。'),
                entered: this.entered,
                distanceVp: this.cardDist('b_wx_status', 0)
              })
                .id('settings_wechat_share_banner')
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('b_wx_status', n); })

              // 2. 微信分享卡片形态
              SettingsGroupTitle({
                label: '微信分享卡片形态',
                entered: this.entered,
                distanceVp: this.cardDist('g_wx_style', 140)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wx_style', n); })

              Column() {
                ForEach(WECHAT_STYLE_OPTIONS, (opt: WechatOptionItem, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: opt.id === WECHAT_SHARE_STYLE_POSTER_IMAGE
                        ? $r('sys.symbol.picture_on_square')
                        : $r('sys.symbol.link'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_wx_style', 180),
                      glyphSize: 18,
                      slotSize: 22
                    })
                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(opt.title)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(normalizeWechatShareStyle(this.cfg.wechatShareStyle) === opt.id
                            ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(normalizeWechatShareStyle(this.cfg.wechatShareStyle) === opt.id
                            ? this.pal.accent : this.pal.fg)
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

                    if (normalizeWechatShareStyle(this.cfg.wechatShareStyle) === opt.id) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(16)
                        .fontColor([this.pal.accent])
                    }
                  }
                  .id('settings_wechat_share_style_' + opt.id)
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.wechatShareStyle = opt.id; });
                  })
                }, (opt: WechatOptionItem) => opt.id + '_' + (normalizeWechatShareStyle(this.cfg.wechatShareStyle) === opt.id ? '1' : '0'))
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'wx_style', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wx_style', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wx_style')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wx_style', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wx_style', n);
                this.recordAnchor('wx_style', n);
              })

              // 3. 默认微信分享目标场景
              SettingsGroupTitle({
                label: '默认微信分享场景',
                entered: this.entered,
                distanceVp: this.cardDist('g_wx_scene', 320)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wx_scene', n); })

              Column() {
                ForEach(WECHAT_SCENE_OPTIONS, (opt: WechatOptionItem, idx: number) => {
                  if (idx > 0) {
                    SettingsDivider()
                  }
                  Row({ space: 10 }) {
                    VividSpinIcon({
                      symbol: opt.id === WECHAT_SHARE_SCENE_TIMELINE
                        ? $r('sys.symbol.circle_grid_2x2')
                        : $r('sys.symbol.message'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_wx_scene', 350),
                      glyphSize: 18,
                      slotSize: 22
                    })
                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(opt.title)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(normalizeWechatShareScene(this.cfg.wechatShareScene) === opt.id
                            ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(normalizeWechatShareScene(this.cfg.wechatShareScene) === opt.id
                            ? this.pal.accent : this.pal.fg)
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

                    if (normalizeWechatShareScene(this.cfg.wechatShareScene) === opt.id) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(16)
                        .fontColor([this.pal.accent])
                    }
                  }
                  .id('settings_wechat_share_scene_' + opt.id)
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.wechatShareScene = opt.id; });
                  })
                }, (opt: WechatOptionItem) => opt.id + '_' + (normalizeWechatShareScene(this.cfg.wechatShareScene) === opt.id ? '1' : '0'))
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'wx_scene', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wx_scene', 350), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wx_scene')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wx_scene', 350), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wx_scene', n);
                this.recordAnchor('wx_scene', n);
              })

              // 4. 微信开放平台移动应用 AppID 配置与本机签名自检
              SettingsGroupTitle({
                label: '微信开放平台 AppID（OpenSDK）',
                entered: this.entered,
                distanceVp: this.cardDist('g_wx_creds', 480)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wx_creds', n); })

              Column() {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.key_shield'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wx_creds', 510),
                    glyphSize: 18,
                    slotSize: 22
                  })
                  Text('微信分享仅需移动应用 AppID（无需 AppSecret）；微信客户端会校验 AppID + Bundle ID + AppIdentifier 三者一致')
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
                    cardDelay: this.cardDelayOf('c_wx_creds', 510),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('AppID')
                    .fontSize(Tokens.fsBody)
                    .fontColor(this.pal.fg)
                    .width(56)
                  TextInput({ text: this.appIdDraft, placeholder: 'wx 开头的 18 位移动应用 AppID' })
                    .id('settings_wechat_share_appid_input')
                    .layoutWeight(1)
                    .height(38)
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
                    symbol: $r('sys.symbol.checkmark_shield'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wx_creds', 510),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Column({ space: 2 }) {
                    Text('当前安装包标识（填报微信开放平台用）')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                      .width('100%')
                    Text('Bundle ID：' + this.selfBundleName +
                      '\nAppIdentifier：' + (this.selfAppIdentifier !== '' ? this.selfAppIdentifier : '未获取到（模拟器或自动调试签名下可能为空）'))
                      .id('settings_wechat_share_sig_info')
                      .fontSize(11)
                      .fontColor(this.pal.dim)
                      .lineHeight(16)
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text('复制')
                    .id('settings_wechat_share_copy_sig_btn')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      const infoText: string = 'Bundle ID: ' + this.selfBundleName + '\nAppIdentifier: ' +
                        (this.selfAppIdentifier !== '' ? this.selfAppIdentifier : '(empty)');
                      if (Format.copyText(infoText)) {
                        Haptics.success();
                        Toast.ok('已复制 Bundle ID 与 AppIdentifier');
                      }
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 10 }) {
                  Text('保存配置')
                    .id('settings_wechat_share_save_btn')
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
                      this.saveAppId();
                    })

                  Text('协议与环境自检')
                    .id('settings_wechat_share_test_btn')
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

                if (this.cfg.wechatShareAppId !== '') {
                  Row({ space: 8 }) {
                    Text('当前已保存：AppID ' + maskWechatAppId(this.cfg.wechatShareAppId))
                      .fontSize(11)
                      .fontColor(this.pal.dim)
                      .layoutWeight(1)
                    Text('清空')
                      .id('settings_wechat_share_clear_btn')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.err)
                      .padding({ left: 8, right: 4, top: 2, bottom: 2 })
                      .onClick(() => {
                        this.clearAppId();
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, bottom: 10 })
                  .alignItems(VerticalAlign.Center)
                }

                if (this.checkFeedback !== '') {
                  Column({ space: 3 }) {
                    Text(this.checkFeedback)
                      .id('settings_wechat_share_check_feedback')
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
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'wx_creds', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wx_creds', 510), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wx_creds')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wx_creds', 510), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wx_creds', n);
                this.recordAnchor('wx_creds', n);
              })

              // 5. 平台边界与接入说明
              SettingsGroupTitle({
                label: '为什么系统分享到微信无缩略图？',
                entered: this.entered,
                distanceVp: this.cardDist('g_wx_guide', 700)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wx_guide', n); })

              Column({ space: 10 }) {
                this.guideStepRow(
                  '1',
                  '鸿蒙系统分享（ShareKit）在微信端的已知限制',
                  '鸿蒙系统分享面板本身已携带 1:1 封面缩略图与副标题（分享到备忘录/华为分享可正常展示），但鸿蒙版微信客户端在接收系统分享超链接时暂未适配 thumbnail 与 description 字段，导致仅保留标题并退化为默认链接图标。'
                )
                this.guideStepRow(
                  '2',
                  '如何获得带封面缩略图的微信原生链接卡片',
                  '具备企业/组织主体资质的开发者可在 open.weixin.qq.com 创建鸿蒙移动应用，填入上方 Bundle ID 与 AppIdentifier 并审核通过后，将 wx 开头的移动应用 AppID 填入本页即可启用原生 WXWebpageObject 带封面链接卡片（零第三方依赖）。'
                )
                this.guideStepRow(
                  '3',
                  '个人/开源版免配置推荐方案：封面图卡',
                  '微信开放平台暂不对个人开发者开放移动应用资质。未配置 AppID 时，播放页「封面图卡」会离屏绘制 16:9 高清封面 + 标题 + UP主 + 扫码二维码，发到微信 100% 显示完整封面且长按即可直达视频。'
                )
              }
              .width('100%')
              .padding(14)
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'wx_guide', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wx_guide', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wx_guide')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wx_guide', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wx_guide', n);
                this.recordAnchor('wx_guide', n);
              })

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
    .backgroundColor(Color.Transparent)
  }
}
