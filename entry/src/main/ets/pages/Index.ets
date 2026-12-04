import { image } from '@kit.ImageKit';
import { common, Configuration } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { AppCtx } from '../common/AppCtx';
import { FloatingBarSpec } from '../common/Chrome';
import { DiagLog } from '../common/DiagLog';
import { GlassToastHost } from '../common/GlassToastHost';
import { Haptics } from '../common/Haptics';
import { ImageSaveHelper, ImageSaveResult } from '../common/ImageSaveHelper';
import { InAppPipManager, InAppPipOverlay } from '../common/InAppPip';
import { Motion, MOTION_VIVID } from '../common/Motion';
import { SafeArea } from '../common/SafeArea';
import { SmartGrip } from '../common/SmartGrip';
import { applyTheme, bumpThemeRevNow, markThemeTransition, resolveDark, THEME_AUTO } from '../common/Theme';
import { Toast } from '../common/Toast';
import { Tokens } from '../common/Tokens';
import {
  ArticleDetailRouteParam,
  DynamicDetailRouteParam,
  FavDetailRouteParam,
  PlayerRouteParam,
  RelationsRouteParam,
  SearchRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  WhisperChatRouteParam
} from '../common/Types';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { PrefsStore } from '../core/storage/PrefsStore';
import { ArticleDetailPage } from '../feature/article/ArticleDetailPage';
import { DynamicDetailPage } from '../feature/dynamic/DynamicDetailPage';
import { LoginPage } from '../feature/mine/LoginPage';
import {
  FavDetailPage,
  FavoritesPage,
  HistoryPage,
  MessagesPage,
  PersonalHubPage,
  RelationsPage,
  WatchLaterPage
} from '../feature/mine/MineSubPages';
import { WhisperChatPage } from '../feature/mine/WhisperChatPage';
import { PlayerPage } from '../feature/player/PlayerPage';
import { SearchPage } from '../feature/search/SearchPage';
import { SettingsAppIconPage, SettingsAppearancePage } from '../feature/settings/SettingsAppearancePages';
import {
  SettingsAiSummaryPage,
  SettingsAsrPage,
  SettingsBlacklistPage,
  SettingsDynCommentPage,
  SettingsHomeFilterPage
} from '../feature/settings/SettingsFilterAiPages';
import { SettingsWebDavPage } from '../feature/settings/SettingsWebDavPage';
import { SettingsFeedbackPage } from '../feature/settings/SettingsFeedbackPage';
import { SettingsPage } from '../feature/settings/SettingsPage';
import {
  SettingsGesturePage,
  SettingsPlayerPage,
  SettingsSponsorPage
} from '../feature/settings/SettingsPlayerPages';
import { SettingsDanmakuPage } from '../feature/settings/SettingsDanmakuPage';
import { ShellPage } from '../feature/shell/ShellPage';
import { ShellTopBar } from '../feature/shell/ShellTopBar';
import { StoryPage } from '../feature/story/StoryPage';
import { UpSpacePage } from '../feature/up/UpSpacePage';

/**
 * 应用根页面：
 * - 承载 Navigation 栈与全站路由映射；
 * - 复刻 Agent Mobile 的 4 帧 GPU 快照深浅主题无缝溶解幕布（彻底根除切换闪烁与材质错位）；
 * - 挂载顶层全透传液态玻璃 Toast 宿主与全屏 geometryTransition 一镜到底大图浏览器。
 */
@Entry
@Component
struct Index {
  @Provide('stack') stack: NavPathStack = new NavPathStack();
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeRev') themeRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('homeActiveTab') homeActiveTab: string = 'rcmd';
  @StorageLink('bigImg') @Watch('onBigImgChange') bigImg: string = '';
  @StorageLink('bigImgGeoId') bigImgGeoId: string = '';
  @StorageLink('bigImgCloseReq') @Watch('onBigImgCloseReq') bigImgCloseReq: number = 0;
  @StorageLink('sysConfigTick') @Watch('onSysConfigTick') sysConfigTick: number = 0;
  @StorageLink('themeReq') @Watch('onThemeReq') themeReq: string = '';
  @StorageLink('incomingBvidReq') @Watch('onIncomingBvid') incomingBvidReq: string = '';

  @State private themeMode: string = THEME_AUTO;
  @State private themeVeilOn: boolean = false;
  @State private themeVeilOpacity: number = 0;
  @State private themeVeilSnap: image.PixelMap | null = null;
  @State private themeVeilBg: string = Tokens.bg;
  @State private bigImgOpen: boolean = false;
  @State private viewerImgUrl: string = '';
  @State private savingBigImg: boolean = false;

  private themeSwapSeq: number = 0;
  private themeSwapTimers: number[] = [];
  private readonly bigImgDarkToken: string = SafeArea.newDarkToken('big_img');

  aboutToAppear(): void {
    const cfg = PrefsStore.settings();
    this.themeMode = cfg.themeMode;
    SmartGrip.init(cfg.smartGripOn);
    this.consumeIncomingBvid();
  }

  aboutToDisappear(): void {
    SmartGrip.dispose();
    SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
  }

  onPageShow(): void {
    this.reconcileSystemTheme();
    this.consumeIncomingBvid();
    if (SafeArea.isInDarkSurface()) {
      SafeArea.syncSystemBar(true, '#000000', true);
    } else {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }
  }

  onBackPress(): boolean {
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
      return true;
    }
    // 对齐 PiliNara「返回时直接退出」：关闭时在动态/我的页按返回先回到首页
    if (!PrefsStore.settings().backExitDirect) {
      const curTab: number = AppStorage.get<number>('shellTab') ?? 0;
      if (curTab !== 0) {
        Haptics.soft();
        AppStorage.setOrCreate('shellTab', 0);
        return true;
      }
    }
    return false;
  }

  private onBigImgChange(): void {
    if (this.bigImg !== '') {
      this.viewerImgUrl = this.bigImg;
      this.savingBigImg = false;
      this.bigImgOpen = true;
      SafeArea.enterDarkSurface(this.bigImgDarkToken);
    } else {
      this.bigImgOpen = false;
      SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
    }
  }

  private onBigImgCloseReq(): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
  }

  private systemDark(): boolean {
    return AppStorage.get<boolean>('sysDark') === true;
  }

  private clearThemeSwapTimers(): void {
    for (let i = 0; i < this.themeSwapTimers.length; i++) {
      clearTimeout(this.themeSwapTimers[i]);
    }
    this.themeSwapTimers = [];
  }

  private releaseThemeSnap(): void {
    if (this.themeVeilSnap !== null) {
      const old: image.PixelMap = this.themeVeilSnap;
      this.themeVeilSnap = null;
      try {
        void old.release();
      } catch (_e) {
      }
    }
  }

  /** Agent Mobile 同款 4 帧 GPU 快照深浅主题平滑溶解切换 */
  private performThemeSwitch(mode: string, sysDark: boolean, trustSysDark: boolean): void {
    this.themeMode = mode;
    const prevDark: boolean = Tokens.isDark;
    const prevBg: string = Tokens.bg;
    const nextDark: boolean = resolveDark(mode, sysDark);
    if (nextDark === prevDark) {
      applyTheme(mode, sysDark, trustSysDark, false);
      return;
    }
    this.themeSwapSeq += 1;
    const seq: number = this.themeSwapSeq;
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
    this.themeVeilBg = prevBg;
    try {
      this.themeVeilSnap = this.getUIContext().getComponentSnapshot().getSync('balabala_theme_root', {
        waitUntilRenderFinished: false
      });
    } catch (_e) {
      this.themeVeilSnap = null;
    }
    this.themeVeilOpacity = 1;
    this.themeVeilOn = true;
    markThemeTransition(1100);

    const t1: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      applyTheme(mode, sysDark, trustSysDark, true);
    }, 16);
    this.themeSwapTimers.push(t1);

    const t2: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      bumpThemeRevNow();
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }, 76);
    this.themeSwapTimers.push(t2);

    const t3: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      try {
        this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
          this.themeVeilOpacity = 0;
        });
      } catch (_e) {
        this.themeVeilOpacity = 0;
      }
    }, 140);
    this.themeSwapTimers.push(t3);

    const t4: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      this.themeVeilOn = false;
      this.themeVeilOpacity = 0;
      this.releaseThemeSnap();
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }, 430);
    this.themeSwapTimers.push(t4);
  }

  private onSysConfigTick(): void {
    if (this.themeMode !== THEME_AUTO) {
      return;
    }
    const sysDarkNow: boolean = this.systemDark();
    if (resolveDark(this.themeMode, sysDarkNow) !== Tokens.isDark) {
      this.performThemeSwitch(this.themeMode, sysDarkNow, true);
    }
  }

  private reconcileSystemTheme(): void {
    if (this.themeMode !== THEME_AUTO) {
      return;
    }
    try {
      const cfg: Configuration = AppCtx.ability().config;
      if (cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
        cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
        const isDark: boolean = cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        AppStorage.setOrCreate('sysDark', isDark);
        if (isDark !== Tokens.isDark) {
          this.performThemeSwitch(this.themeMode, isDark, true);
        }
      }
    } catch (_e) {
    }
  }

  private onThemeReq(): void {
    const raw: string = this.themeReq;
    if (raw === '') {
      return;
    }
    const bar: number = raw.indexOf('|');
    const mode: string = bar > 0 ? raw.substring(0, bar) : raw;
    if (mode !== '') {
      this.performThemeSwitch(mode, this.systemDark(), false);
    }
  }

  private onIncomingBvid(): void {
    this.consumeIncomingBvid();
  }

  private consumeIncomingBvid(): void {
    const raw: string = this.incomingBvidReq;
    if (raw === '') {
      return;
    }
    this.incomingBvidReq = '';
    const parts: string[] = raw.split('|');
    const bvid: string = parts.length > 0 ? parts[0] : '';
    const startMs: number = parts.length > 2 ? Number(parts[2]) : 0;
    const cid: number = parts.length > 3 ? Number(parts[3]) : 0;
    if (bvid.startsWith('BV1')) {
      const safeCid: number = Number.isFinite(cid) ? cid : 0;
      PlayPreloadCache.warmVideo(bvid, safeCid);
      const p: PlayerRouteParam = {
        bvid: bvid, aid: 0, cid: safeCid, title: bvid, cover: '',
        ownerName: '', ownerMid: 0, ownerFace: '', duration: 0,
        startMs: Number.isFinite(startMs) && startMs > 0 ? startMs : 0
      };
      this.stack.pushPathByName('player', p);
    }
  }

  private closeBigImg(): void {
    if (!this.bigImgOpen && this.bigImg === '') {
      return;
    }
    Haptics.soft();
    this.bigImgOpen = false;
    this.bigImg = '';
    this.bigImgGeoId = '';
  }

  private showViewerToast(msg: string, isErr: boolean = false): void {
    if (isErr) {
      Haptics.error();
    }
    if (this.bigImgOpen) {
      AppCtx.showToast(msg, isErr ? 2400 : 1800);
    } else if (isErr) {
      Toast.err(msg);
    } else {
      Toast.ok(msg);
    }
  }

  private async onSaveBigImgClick(result: SaveButtonOnClickResult, error?: BusinessError<void>): Promise<void> {
    if (this.savingBigImg) {
      return;
    }
    const targetUrl: string = this.viewerImgUrl !== '' ? this.viewerImgUrl : this.bigImg;
    if (targetUrl === '') {
      return;
    }
    if (result === SaveButtonOnClickResult.CANCELED_BY_USER) {
      this.showViewerToast('已取消保存', false);
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('保存环境未就绪，请重试', true);
      return;
    }
    Haptics.tap();
    this.savingBigImg = true;
    let res: ImageSaveResult;
    try {
      if (result === SaveButtonOnClickResult.SUCCESS) {
        res = await ImageSaveHelper.saveAfterSecurityClick(ctx, targetUrl);
      } else {
        DiagLog.record(
          'APP',
          'IMG_SAVE SaveButton fallback result=' + String(result) +
            ' code=' + String(error !== undefined ? error.code : '') +
            ' msg=' + String(error !== undefined ? error.message : '')
        );
        res = await ImageSaveHelper.saveWithCreationDialog(ctx, targetUrl);
      }
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE unexpected err=' + String(e));
      res = { ok: false, message: '保存图片失败，请重试' };
    }
    this.savingBigImg = false;
    if (res.ok) {
      Haptics.success();
      this.showViewerToast(res.message, false);
    } else if (res.canceled === true) {
      this.showViewerToast(res.message, false);
    } else {
      this.showViewerToast(res.message, true);
    }
  }

  @Builder
  bigImgViewerCover() {
    Stack({ alignContent: Alignment.Bottom }) {
      Stack({ alignContent: Alignment.Center }) {
        Image(this.viewerImgUrl)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#F2000000')
      .onClick(() => {
        this.closeBigImg();
      })

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(17)
          .fontColor(['#FFFFFF'])
      }
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor('#73000000')
      .border({ width: 0.5, color: '#33FFFFFF' })
      .position({ right: 16, top: this.topInset + 10 })
      .onClick(() => {
        this.closeBigImg();
      })

      Column({ space: 10 }) {
        if (this.savingBigImg) {
          Row({ space: 6 }) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color('#FFFFFF')
            Text('正在保存原图...')
              .fontSize(12.5)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#B3000000')
        }

        SaveButton({
          icon: SaveIconStyle.FULL_FILLED,
          text: SaveDescription.SAVE_IMAGE,
          buttonType: ButtonType.Capsule
        })
          .iconSize(16)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .iconColor('#FFFFFF')
          .backgroundColor('#E6242936')
          .borderWidth(1)
          .borderStyle(BorderStyle.Solid)
          .borderColor('#4DFFFFFF')
          .textIconSpace(6)
          .padding({ left: 18, right: 20, top: 10, bottom: 10 })
          .userCancelEvent(true)
          .enabled(!this.savingBigImg)
          .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
            void this.onSaveBigImgClick(result, error);
          })
      }
      .alignItems(HorizontalAlign.Center)
      .margin({ bottom: Math.max(24, this.bottomInset + 18) })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  pageMap(name: string, param: Object) {
    if (name === 'player') {
      PlayerPage({ param: param as PlayerRouteParam })
    } else if (name === 'search') {
      SearchPage({ initialKeyword: param !== null && param !== undefined ? ((param as SearchRouteParam).initialKeyword ?? '') : '' })
    } else if (name === 'login') {
      LoginPage()
    } else if (name === 'settings') {
      SettingsPage()
    } else if (name === 'settings_appearance') {
      SettingsAppearancePage()
    } else if (name === 'settings_icon') {
      SettingsAppIconPage()
    } else if (name === 'settings_player') {
      SettingsPlayerPage()
    } else if (name === 'settings_danmaku') {
      SettingsDanmakuPage()
    } else if (name === 'settings_gesture') {
      SettingsGesturePage()
    } else if (name === 'settings_sponsor') {
      SettingsSponsorPage()
    } else if (name === 'settings_home_filter') {
      SettingsHomeFilterPage()
    } else if (name === 'settings_dyn_comment') {
      SettingsDynCommentPage()
    } else if (name === 'settings_ai') {
      SettingsAiSummaryPage()
    } else if (name === 'settings_asr') {
      SettingsAsrPage()
    } else if (name === 'settings_blacklist') {
      SettingsBlacklistPage()
    } else if (name === 'settings_webdav') {
      SettingsWebDavPage()
    } else if (name === 'settings_feedback') {
      SettingsFeedbackPage()
    } else if (name === 'story') {
      StoryPage({ param: param !== null && param !== undefined ? (param as StoryRouteParam) : {} })
    } else if (name === 'watch_later') {
      WatchLaterPage()
    } else if (name === 'history') {
      HistoryPage()
    } else if (name === 'favorites') {
      FavoritesPage({ initialTab: 'folder' })
    } else if (name === 'favorites_bangumi') {
      FavoritesPage({ initialTab: 'bangumi' })
    } else if (name === 'fav_detail') {
      FavDetailPage({ param: param as FavDetailRouteParam })
    } else if (name === 'messages') {
      MessagesPage()
    } else if (name === 'hub_ai') {
      PersonalHubPage({ mode: 'ai' })
    } else if (name === 'hub_notes') {
      PersonalHubPage({ mode: 'notes' })
    } else if (name === 'hub_offline') {
      PersonalHubPage({ mode: 'offline' })
    } else if (name === 'up_space') {
      UpSpacePage({ param: param as UpSpaceRouteParam })
    } else if (name === 'relations') {
      RelationsPage({ param: param as RelationsRouteParam })
    } else if (name === 'dynamic_detail') {
      DynamicDetailPage({ param: param as DynamicDetailRouteParam })
    } else if (name === 'article_detail') {
      ArticleDetailPage({ param: param as ArticleDetailRouteParam })
    } else if (name === 'whisper_chat') {
      WhisperChatPage({ param: param as WhisperChatRouteParam })
    }
  }

  @Builder
  shellTitleBar() {
    ShellTopBar()
  }

  private isShellDoubleTopBar(): boolean {
    // 首页顶栏在 Navigation.title 中始终预留双行透传高度，确保切换至热门/番剧/排行/直播时二级子分区胶囊完整落在可点击热区内
    return this.shellTab === 0;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Navigation(this.stack) {
        Stack() {
          ForEach([this.themeRev], (_rev: number) => {
            ShellPage()
          }, (rev: number) => 'shell_' + rev)
        }
        .width('100%')
        .height('100%')
      }
      .id('balabala_nav_root')
      .navDestination(this.pageMap)
      .mode(NavigationMode.Stack)
      .title(
        {
          builder: () => {
            this.shellTitleBar();
          },
          height: FloatingBarSpec.titleH(this.topInset, this.isShellDoubleTopBar())
        },
        FloatingBarSpec.titleOpts()
      )
      .hideBackButton(true)
      .hideToolBar(true)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .backgroundColor(this.themeBg)
      .width('100%')
      .height('100%')

      // 深浅主题 4 帧 GPU 快照无缝溶解幕布
      if (this.themeVeilOn) {
        Stack() {
          if (this.themeVeilSnap !== null) {
            Image(this.themeVeilSnap)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Fill)
              .syncLoad(true)
          } else {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor(this.themeVeilBg)
          }
        }
        .width('100%')
        .height('100%')
        .opacity(this.themeVeilOpacity)
        .hitTestBehavior(HitTestMode.None)
      }

      // 应用内可拖曳缩放悬浮视频/直播小窗（对齐 PiliNara）
      InAppPipOverlay({
        onExpand: (p: PlayerRouteParam) => {
          if (!InAppPipManager.hasExpandHandoff()) {
            if (p.isBangumi === true && ((p.seasonId ?? 0) > 0 || (p.epId ?? 0) > 0)) {
              PlayPreloadCache.warmBangumi(p.seasonId ?? 0, p.epId ?? 0, false);
            } else if (p.isLive !== true && p.bvid !== '') {
              PlayPreloadCache.warmVideo(p.bvid, p.cid);
            }
          }
          this.stack.pushPathByName('player', p);
        }
      })

      // 顶层液态玻璃弹簧 Toast 宿主
      Row() {
        GlassToastHost()
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)

      // 独立 0x0 锚点挂载全屏模态大图查看器（覆盖半模态评论抽屉，内置 SaveButton 一键保存原图至相册）
      Row()
        .width(0)
        .height(0)
        .bindContentCover($$this.bigImgOpen, this.bigImgViewerCover(), {
          modalTransition: ModalTransition.ALPHA,
          backgroundColor: Color.Transparent,
          onWillDismiss: (action: DismissContentCoverAction) => {
            this.closeBigImg();
            action.dismiss();
          },
          onDisappear: () => {
            if (this.bigImg === '') {
              this.bigImgOpen = false;
              this.viewerImgUrl = '';
              SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
            }
          }
        })
    }
    .id('balabala_theme_root')
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
  }
}
