import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { App, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import { DiagLog } from '../common/DiagLog';
import { DisplayScale } from '../common/DisplayScale';
import { Haptics } from '../common/Haptics';
import { InAppPipManager } from '../common/InAppPip';
import { SafeArea } from '../common/SafeArea';
import { applyAccentColor, applyTheme, isApplyingColorMode, THEME_AUTO } from '../common/Theme';
import { Tokens } from '../common/Tokens';
import { ActiveContinuePayload } from '../common/Types';
import { BiliHttp } from '../core/net/BiliHttp';
import { AvPlayerController } from '../core/player/AvPlayerController';
import { LocalMpdServer } from '../core/player/DashMpdBuilder';
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';

const TAG: string = 'BalaBala';

export default class EntryAbility extends UIAbility {
  private windowStageRef: window.WindowStage | null = null;
  private windowStageEventCb: ((ev: window.WindowStageEventType) => void) | null = null;
  private hasBeenBackground: boolean = false;

  private detachWindowStageEvents(): void {
    if (this.windowStageRef !== null && this.windowStageEventCb !== null) {
      try {
        this.windowStageRef.off('windowStageEvent', this.windowStageEventCb);
      } catch (_oe) {
      }
    }
    this.windowStageRef = null;
    this.windowStageEventCb = null;
  }

  private configureImageMemoryCache(): void {
    try {
      // ArkUI 默认不开启解码后内存图缓存（0），显式启用 LRU 内存与原始数据缓存以消除刷新/切页重解码闪烁
      App.setImageCacheCount(160);
      App.setImageRawDataCacheSize(32 * 1024 * 1024);
    } catch (_e) {
    }
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onCreate');
    this.configureImageMemoryCache();
    AppCtx.bindAbility(this.context);
    PrefsStore.init(this.context);
    DiagLog.installObservers();
    DiagLog.record('APP', 'onCreate');
    BiliHttp.initCookies();
    HomeRcmdCache.init(this.context);
    void BiliHttp.ensureBuvid();
    void BiliHttp.getWbiMixinKey(false);
    AvPlayerController.warmPool();
    void LocalMpdServer.shared().warmUp();
    const cfg: AppSettings = PrefsStore.settings();
    DisplayScale.setDensityRefreshCallback(() => {
      Adaptive.refreshFromWindow(true, false);
    });
    DisplayScale.initAbility(this.context, cfg.fontScale, cfg.uiScale);
    PrefsStore.syncRuntimeAppStorage(cfg);
    applyAccentColor(cfg.accentId);

    if (this.context.config !== undefined && this.context.config.colorMode !== undefined) {
      AppStorage.setOrCreate('sysDark',
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    }
    this.handleIncomingLink(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onNewWant');
    this.handleIncomingLink(want);
  }

  onForeground(): void {
    const resumedFromBackground: boolean = this.hasBeenBackground;
    this.hasBeenBackground = false;
    DiagLog.record('APP', 'onForeground');
    DisplayScale.onForeground();
    LocalMpdServer.shared().markNeedsHealthCheck();
    AvPlayerController.notifyAppBackground(false);
    AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
    SafeArea.syncWindowBackground(Tokens.bg, true);
    if (SafeArea.isFullscreenActive()) {
      SafeArea.syncWindowBackground('#000000', false);
    }
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    if (resumedFromBackground && PrefsStore.settings().enterAutoRefresh) {
      AppStorage.setOrCreate('appForegroundTick', Date.now());
    } else {
      HomeRcmdCache.scheduleRefillIfLow();
    }
  }

  onWillBackground(): void {
    DiagLog.record('APP', 'onWillBackground');
    AvPlayerController.notifyAppBackground(true);
  }

  onBackground(): void {
    this.hasBeenBackground = true;
    DiagLog.record('APP', 'onBackground');
    AvPlayerController.notifyAppBackground(true);
  }

  onBackPressed(): boolean {
    // 根页返回桌面时保持 UIAbility 退入后台而非销毁，确保开启后台播放或应用内小窗时持续发声
    return true;
  }

  /** 鸿蒙原生分布式应用接续（手机/平板跨设备流转断点续播） */
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    if (!PrefsStore.settings().appContinueOn) {
      return AbilityConstant.OnContinueResult.REJECT;
    }
    const active: ActiveContinuePayload | undefined = AppStorage.get<ActiveContinuePayload>('activeContinuePlay');
    if (active === undefined || active.bvid === '') {
      return AbilityConstant.OnContinueResult.MISMATCH;
    }
    wantParam['balabala_continue_bvid'] = active.bvid;
    wantParam['balabala_continue_cid'] = active.cid;
    wantParam['balabala_continue_ms'] = active.progressMs;
    wantParam['balabala_continue_title'] = active.title;
    wantParam['balabala_continue_cover'] = active.cover;
    wantParam['balabala_continue_owner'] = active.ownerName;
    return AbilityConstant.OnContinueResult.AGREE;
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    DisplayScale.onConfigurationUpdate(newConfig);
    Adaptive.refreshFromWindow(false);
    const mode: string = AppStorage.get<string>('themeMode') ?? THEME_AUTO;
    if (isApplyingColorMode()) {
      return;
    }
    if (mode !== THEME_AUTO) {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
      return;
    }
    if (newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
      newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate('sysDark', isDark);
      AppStorage.setOrCreate('sysConfigTick', Date.now());
      SafeArea.syncSystemBar(isDark, Tokens.bg, true);
    }
  }

  /** 支持系统链接直达 B 站 BV 视频链接与跨设备应用接续恢复 */
  private handleIncomingLink(want: Want): void {
    // 1. 优先恢复跨设备接续播放
    if (want.parameters !== undefined) {
      const cBvid: Object | undefined = want.parameters['balabala_continue_bvid'];
      if (typeof cBvid === 'string' && cBvid !== '') {
        const cMs: number = Number(want.parameters['balabala_continue_ms'] ?? 0);
        const cCid: number = Number(want.parameters['balabala_continue_cid'] ?? 0);
        AppStorage.setOrCreate('incomingBvidReq', cBvid + '|' + Date.now() + '|' + Math.max(0, Math.floor(cMs)) + '|' + Math.max(0, Math.floor(cCid)));
        return;
      }
    }

    // 2. 外部哔哩哔哩链接（受「用 BalaBala 打开哔哩哔哩链接」开关控制）
    if (!PrefsStore.settings().openBiliLinks) {
      return;
    }
    const uri: string = want.uri !== undefined ? want.uri : '';
    if (uri === '') {
      return;
    }
    const bvMatch = uri.match(/BV1[0-9A-Za-z]{9}/);
    if (bvMatch !== null && bvMatch.length > 0) {
      AppStorage.setOrCreate('incomingBvidReq', bvMatch[0] + '|' + Date.now() + '|0|0');
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppCtx.bindAbility(this.context);
    this.detachWindowStageEvents();
    this.windowStageRef = windowStage;
    const stageCb = (ev: window.WindowStageEventType): void => {
      if (ev === window.WindowStageEventType.INACTIVE || ev === window.WindowStageEventType.PAUSED) {
        // 失焦/上滑多任务瞬间提前就绪 AVSession 后台模式与 AUDIO_PLAYBACK 长时任务，抢在系统后台管控前完成报备
        AvPlayerController.prewarmBackgroundIfAllowed();
      } else if (ev === window.WindowStageEventType.HIDDEN) {
        DiagLog.record('APP', 'windowStage HIDDEN');
        AvPlayerController.notifyAppBackground(true);
      } else if (ev === window.WindowStageEventType.SHOWN ||
        ev === window.WindowStageEventType.ACTIVE ||
        ev === window.WindowStageEventType.RESUMED) {
        if (AvPlayerController.isAppInBackground()) {
          LocalMpdServer.shared().markNeedsHealthCheck();
          AvPlayerController.notifyAppBackground(false);
          AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
        } else {
          AvPlayerController.notifyAppBackground(false);
        }
      }
    };
    this.windowStageEventCb = stageCb;
    try {
      windowStage.on('windowStageEvent', stageCb);
    } catch (_we) {
    }
    void this.setupWindowAndLoad(windowStage);
  }

  onWindowStageDestroy(): void {
    this.detachWindowStageEvents();
  }

  private async setupWindowAndLoad(windowStage: window.WindowStage): Promise<void> {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      AppCtx.bindWindow(win);
      SafeArea.preloadSavedInsets(this.context);

      const sysDark: boolean = AppStorage.get<boolean>('sysDark') === true;
      const cfg: AppSettings = PrefsStore.settings();
      applyAccentColor(cfg.accentId);
      applyTheme(cfg.themeMode, sysDark);
      try {
        win.setWindowBackgroundColor(Tokens.bg);
      } catch (_e) {
      }
      SafeArea.attach(win);

      const initTasks: Array<Promise<void>> = [
        win.setWindowLayoutFullScreen(true).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'layoutFullScreen failed: %{public}s', JSON.stringify(e));
        }),
        win.setWindowSystemBarEnable(['status']).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'barEnable failed: %{public}s', JSON.stringify(e));
        })
      ];
      await Promise.all(initTasks);
      await SafeArea.syncSystemBarAsync(Tokens.isDark, Tokens.bg, true);
      SafeArea.refreshInsets(win);
      Adaptive.attach(win);

      windowStage.loadContent('pages/Index', (err) => {
        if (err.code) {
          hilog.error(0x0000, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
          DiagLog.record('ERR', 'loadContent code=' + String(err.code) + ' ' + err.message);
          return;
        }
        AppCtx.bindWindow(win);
        this.configureImageMemoryCache();
        SafeArea.attach(win);
        SafeArea.syncWindowBackground(Tokens.bg, true);
        SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
        Adaptive.attach(win);
        DisplayScale.attachWindowStage(windowStage, win);
        SafeArea.setKeyboardResize(win);
      });
    } catch (err) {
      hilog.error(0x0000, TAG, 'window setup failed: %{public}s', JSON.stringify(err));
      DiagLog.record('ERR', 'window setup: ' + String(err));
    }
  }

  onDestroy(): void {
    DiagLog.record('APP', 'onDestroy');
    this.detachWindowStageEvents();
    InAppPipManager.disposeAllHandoffs();
    AvPlayerController.teardownBackgroundTasks();
    DisplayScale.detach();
    Adaptive.detach();
    SafeArea.detach();
    AppCtx.clearWindow();
    hilog.info(0x0000, TAG, 'EntryAbility onDestroy');
  }
}
