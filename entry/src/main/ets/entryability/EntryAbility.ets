import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import { DiagLog } from '../common/DiagLog';
import { Haptics } from '../common/Haptics';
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
  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onCreate');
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
    DiagLog.record('APP', 'onForeground');
    AvPlayerController.notifyAppBackground(false);
    LocalMpdServer.shared().markNeedsHealthCheck();
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    if (PrefsStore.settings().enterAutoRefresh) {
      AppStorage.setOrCreate('appForegroundTick', Date.now());
    } else {
      HomeRcmdCache.scheduleRefillIfLow();
    }
  }

  onBackground(): void {
    DiagLog.record('APP', 'onBackground');
    AvPlayerController.notifyAppBackground(true);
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
    void this.setupWindowAndLoad(windowStage);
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
        SafeArea.attach(win);
        SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
        Adaptive.attach(win);
        SafeArea.setKeyboardResize(win);
      });
    } catch (err) {
      hilog.error(0x0000, TAG, 'window setup failed: %{public}s', JSON.stringify(err));
      DiagLog.record('ERR', 'window setup: ' + String(err));
    }
  }

  onDestroy(): void {
    DiagLog.record('APP', 'onDestroy');
    AvPlayerController.teardownBackgroundTasks();
    Adaptive.detach();
    SafeArea.detach();
    AppCtx.clearWindow();
    hilog.info(0x0000, TAG, 'EntryAbility onDestroy');
  }
}
