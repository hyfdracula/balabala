import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want, wantConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { App, UIContext, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import { CarDisplayMonitor } from '../common/CarDisplayMonitor';
import {
  extractBiliUriFromShareRecords,
  extractIncomingUriFromWant,
  IncomingLinkPayload,
  mergeShortlinkModifiers,
  parseBiliLink,
  ParsedBiliLink,
  ShareRecordLike
} from '../common/BiliLinkParser';
import {
  ContinuationLaunchPlan,
  ContinuationPlayParams,
  extractContinuationPlayParams,
  populateContinueWantParams,
  resolveContinuationLaunchPlan,
  resolveWindowStageRestoreAction,
  WindowStageRestoreAction
} from '../common/ContinuationLifecyclePolicy';
import { DiagLog } from '../common/DiagLog';
import { DisplayScale } from '../common/DisplayScale';
import { GlassToastWindowRegistry } from '../common/GlassToastHost';
import { Haptics } from '../common/Haptics';
import { InAppPipManager } from '../common/InAppPip';
import {
  armColdLaunchSplash,
  disposePendingColdLaunchSplash,
  reconcileAlternateIconStateAsync
} from '../common/LaunchIconResolver';
import { SafeArea } from '../common/SafeArea';
import { COLD_START_BG_WARM_DELAY_MS } from '../common/ScrollPerfRules';
import { runStartupStepSafe } from '../common/StartupResiliencePolicy';
import { StorageKeys } from '../common/StorageKeys';
import { WechatShareHelper } from '../common/WechatShareHelper';
import {
  applyAccentColor,
  applyTheme,
  isApplyingColorMode,
  syncStartWindowBackgroundForTheme,
  THEME_AUTO
} from '../common/Theme';
import { resolveAppearanceThemeBg } from '../common/ThemeAppearance';
import { Tokens } from '../common/Tokens';
import { ActiveContinuePayload } from '../common/Types';
import { BiliHttp } from '../core/net/BiliHttp';
import { bvToAv } from '../core/net/Md5';
import { WebDavAutoSyncService } from '../core/net/WebDavAutoSyncService';
import { CastManager } from '../core/cast/CastManager';
import { AudioPlayerManager } from '../core/player/AudioPlayerManager';
import { AvPlayerController } from '../core/player/AvPlayerController';
import { PlayerInstanceHandoff } from '../core/player/PlayerInstanceHandoff';
import { LocalMpdServer } from '../core/player/DashMpdBuilder';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { SleepTimerManager } from '../core/player/SleepTimerManager';
import { AvatarCache } from '../core/storage/AvatarCache';
import { EmoteImageCache } from '../core/storage/EmoteImageCache';
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import { OfflineCacheManager } from '../core/storage/OfflineCacheManager';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { PrefsTelemetryClient } from '../core/api/PrefsTelemetryClient';
import { DanmakuFontManager } from '../core/danmaku/DanmakuFontManager';
import { parseWidgetRouterParamsFromWant, WidgetRouterAction } from '../widget/WidgetProtocol';
import { WidgetSyncBridge } from '../widget/WidgetSyncBridge';
import { extractQrAuthUrlFromBrowserScheme } from '../feature/mine/LoginQrAssistRules';

const TAG: string = 'BalaBala';

export default class EntryAbility extends UIAbility {
  private windowStageRef: window.WindowStage | null = null;
  private windowStageEventCb: ((ev: window.WindowStageEventType) => void) | null = null;
  private incomingLinkSeq: number = 0;
  private shortlinkRetryTimer: number = -1;
  private coldWarmTimer: number = -1;
  private coldLaunchIncomingPending: boolean = false;
  private mainContentLoaded: boolean = false;
  private windowLoadInFlight: boolean = false;
  private windowStageGen: number = 0;
  private expectSystemPageStackRestore: boolean = false;

  private clearShortlinkRetryTimer(): void {
    if (this.shortlinkRetryTimer >= 0) {
      clearTimeout(this.shortlinkRetryTimer);
      this.shortlinkRetryTimer = -1;
    }
  }

  private clearColdWarmTimer(): void {
    if (this.coldWarmTimer >= 0) {
      clearTimeout(this.coldWarmTimer);
      this.coldWarmTimer = -1;
    }
  }

  private detachWindowStageEvents(): void {
    if (this.windowStageRef !== null && this.windowStageEventCb !== null) {
      try {
        this.windowStageRef.off('windowStageEvent', this.windowStageEventCb);
      } catch (_oe) {
      }
    }
    this.windowStageRef = null;
    this.windowStageEventCb = null;
    AppCtx.clearWindowStage();
  }

  private configureImageMemoryCache(): void {
    try {
      // 平衡多视频往返复用流畅度与原生堆上限：140 张解码图 + 24MB 原始数据缓存，防止连续进出多视频后 brk 膨胀触发 Native reach limit
      App.setImageCacheCount(140);
      App.setImageRawDataCacheSize(24 * 1024 * 1024);
    } catch (_e) {
    }
  }

  onMemoryLevel(level: AbilityConstant.MemoryLevel): void {
    DiagLog.record('MEM', 'onMemoryLevel=' + String(level));
    PlayPreloadCache.cancelAllUnconfirmedTouchPrewarms();
    LocalMpdServer.shared().cancelOrphanPrewarmSlots();
    LocalMpdServer.shared().releaseIdleResources();
    if (level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_CRITICAL) {
      try {
        App.setImageCacheCount(48);
        App.setImageRawDataCacheSize(8 * 1024 * 1024);
      } catch (_me) {
      }
    } else if (level === AbilityConstant.MemoryLevel.MEMORY_LEVEL_LOW) {
      try {
        App.setImageCacheCount(80);
        App.setImageRawDataCacheSize(14 * 1024 * 1024);
      } catch (_me) {
      }
    }
  }

  private runInitStep(stepName: string, fn: () => void): void {
    runStartupStepSafe(stepName, fn, (step: string, errText: string) => {
      hilog.error(0x0000, TAG, 'startup step failed step=%{public}s err=%{public}s', step, errText);
      DiagLog.record('ERR', 'startup_' + step + ': ' + errText);
    });
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onCreate launchReason=%{public}d', launchParam.launchReason);
    this.configureImageMemoryCache();
    AppCtx.bindAbility(this.context);
    this.runInitStep('prefs_init', () => {
      PrefsStore.init(this.context);
    });
    // 先安装全局崩溃观察器，确保后续冷启动任意模块异常都能落盘可诊断，且非核心初始化单点失败绝不拖垮冷启动
    this.runInitStep('diag_observers', () => {
      DiagLog.installObservers();
      DiagLog.record('APP', 'onCreate');
    });
    this.runInitStep('widget_sync_init', () => {
      WidgetSyncBridge.init(this.context);
    });
    this.runInitStep('http_cookies', () => {
      BiliHttp.initCookies();
    });
    this.runInitStep('home_rcmd_cache', () => {
      HomeRcmdCache.init(this.context);
    });
    this.runInitStep('avatar_cache', () => {
      AvatarCache.init(this.context);
    });
    this.runInitStep('emote_cache', () => {
      EmoteImageCache.init(this.context);
    });
    this.runInitStep('http_warm', () => {
      if (PrefsStore.isPrivacyAccepted()) {
        void BiliHttp.ensureBuvid();
        void BiliHttp.getWbiMixinKey(false);
      }
    });
    this.runInitStep('player_warm', () => {
      this.clearColdWarmTimer();
      this.coldWarmTimer = setTimeout(() => {
        this.coldWarmTimer = -1;
        AvPlayerController.warmPool();
        void LocalMpdServer.shared().warmUp();
      }, COLD_START_BG_WARM_DELAY_MS);
    });
    this.runInitStep('sleep_timer_bind', () => {
      SleepTimerManager.shared().registerStopHandler('core_av_player', () => {
        AvPlayerController.pauseActivePlayback();
      });
      SleepTimerManager.shared().registerStopHandler('core_audio_player', () => {
        AudioPlayerManager.shared().pauseForSleepTimer();
      });
      SleepTimerManager.shared().registerStopHandler('core_cast_manager', () => {
        void CastManager.shared().pauseIfPlaying();
      });
    });
    this.runInitStep('settings_sync', () => {
      WebDavAutoSyncService.install();
      PrefsStore.setSettingsMutatedHook(() => {
        WebDavAutoSyncService.onSettingsMutated();
        if (PrefsStore.isPrivacyAccepted() && PrefsStore.isPrefsTelemetryEnabled()) {
          PrefsTelemetryClient.scheduleAfterSettingsMutated();
        }
      });
      PrefsStore.setAuxPrefsMutatedHook(() => {
        WebDavAutoSyncService.onBackupContentMutated();
      });
      if (PrefsStore.isPrivacyAccepted() && PrefsStore.isPrefsTelemetryEnabled()) {
        PrefsTelemetryClient.scheduleBootCheck();
      }
    });
    const cfg: AppSettings = PrefsStore.settings();
    this.runInitStep('display_scale', () => {
      DisplayScale.setDensityRefreshCallback(() => {
        Adaptive.refreshFromWindow(true, false);
      });
      DisplayScale.initAbility(this.context, cfg.fontScale, cfg.uiScale, cfg.pcUiScale);
    });
    this.runInitStep('free_window_prefs_hook', () => {
      PrefsStore.setPcImmersiveTitleBarHook((enabled: boolean) => {
        SafeArea.setPcImmersiveTitleBarEnabled(enabled);
      });
      SafeArea.setPcImmersiveTitleBarEnabled(cfg.pcImmersiveTitleBar);
    });
    this.runInitStep('danmaku_font', () => {
      DanmakuFontManager.ensureActiveFontLoaded(cfg.danmakuFontFamily, cfg.danmakuCustomFontPath);
    });
    this.runInitStep('prefs_sync_storage', () => {
      PrefsStore.syncRuntimeAppStorage(cfg);
      applyAccentColor(cfg.accentId);
      AppCtx.syncMissionContinueState(cfg.appContinueOn);
    });
    this.runInitStep('car_display_monitor', () => {
      if (PrefsStore.isPrivacyAccepted()) {
        CarDisplayMonitor.init(this.context, () => {
          SafeArea.refreshCarDisplayState(true);
          DisplayScale.onDisplayOrFoldChanged();
          Adaptive.refreshFromWindow(!SafeArea.shouldHideSystemBars() && !SafeArea.isRotationInProgress(), true);
        });
      }
    });

    this.runInitStep('sys_color_mode', () => {
      if (this.context.config !== undefined && this.context.config.colorMode !== undefined) {
        AppStorage.setOrCreate('sysDark',
          this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      }
    });
    this.runInitStep('reconcile_alt_icon', () => {
      reconcileAlternateIconStateAsync();
    });
    this.coldLaunchIncomingPending = false;
    this.runInitStep('incoming_link', () => {
      this.coldLaunchIncomingPending = this.handleIncomingLink(want);
    });
    this.runInitStep('continuation_launch', () => {
      this.handleContinuationLaunch(want, launchParam, true);
    });
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onNewWant launchReason=%{public}d', launchParam.launchReason);
    this.handleIncomingLink(want);
    this.handleContinuationLaunch(want, launchParam, false);
  }

  private handleContinuationLaunch(
    want: Want,
    launchParam: AbilityConstant.LaunchParam,
    isColdStart: boolean
  ): void {
    const plan: ContinuationLaunchPlan = resolveContinuationLaunchPlan(
      launchParam.launchReason,
      isColdStart,
      this.mainContentLoaded,
      want.parameters
    );
    if (!plan.isContinuation) {
      return;
    }
    hilog.info(
      0x0000,
      TAG,
      'continuation launch cold=%{public}d loaded=%{public}d restore=%{public}d sysStack=%{public}d',
      isColdStart ? 1 : 0,
      this.mainContentLoaded ? 1 : 0,
      plan.shouldCallRestoreWindowStage ? 1 : 0,
      plan.expectSystemPageStackRestore ? 1 : 0
    );
    DiagLog.record(
      'APP',
      'continuation cold=' + (isColdStart ? '1' : '0') +
        ' loaded=' + (this.mainContentLoaded ? '1' : '0') +
        ' restore=' + (plan.shouldCallRestoreWindowStage ? '1' : '0') +
        ' sysStack=' + (plan.expectSystemPageStackRestore ? '1' : '0')
    );
    if (plan.shouldSyncMissionContinueState) {
      AppCtx.syncMissionContinueState(PrefsStore.settings().appContinueOn);
    }
    if (plan.shouldApplyThemeEarly) {
      const cfg: AppSettings = PrefsStore.settings();
      const sysDark: boolean = AppStorage.get<boolean>('sysDark') === true;
      applyAccentColor(cfg.accentId);
      applyTheme(cfg.themeMode, sysDark);
    }
    this.expectSystemPageStackRestore = plan.expectSystemPageStackRestore;
    if (plan.shouldCallRestoreWindowStage) {
      try {
        this.context.restoreWindowStage(new LocalStorage());
      } catch (err) {
        const be: BusinessError = err as BusinessError;
        this.expectSystemPageStackRestore = false;
        hilog.error(0x0000, TAG, 'restoreWindowStage failed code=%{public}d msg=%{public}s',
          be.code ?? -1, be.message ?? '');
        DiagLog.record('ERR', 'restoreWindowStage code=' + String(be.code ?? -1));
      }
    }
  }

  onForeground(): void {
    DiagLog.record('APP', 'onForeground');
    DisplayScale.onForeground();
    if (this.context.config !== undefined) {
      CarDisplayMonitor.updateConfigDisplayId(this.context.config.displayId);
    }
    CarDisplayMonitor.pollMobilityStatus(false);
    SafeArea.refreshCarDisplayState(true);
    SafeArea.reconcileNonPlayerOrientation(false);
    Adaptive.refreshFromWindow(false, false);
    LocalMpdServer.shared().markNeedsHealthCheck();
    AvPlayerController.notifyAppBackground(false);
    AudioPlayerManager.shared().syncForegroundState();
    SleepTimerManager.shared().reconcileNow();
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
    AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
    OfflineCacheManager.onAppForeground();
    OfflineCacheManager.scheduleForegroundGalleryFlush();
    if (this.context.config !== undefined) {
      const fgMode: string = AppStorage.get<string>('themeMode') ?? THEME_AUTO;
      if (fgMode === THEME_AUTO && (
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
      )) {
        const fgDark: boolean = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        const prevSysDark: boolean | undefined = AppStorage.get<boolean>('sysDark');
        AppStorage.setOrCreate('sysDark', fgDark);
        if (prevSysDark !== fgDark || fgDark !== Tokens.isDark) {
          const prevTick: number = AppStorage.get<number>('sysConfigTick') ?? 0;
          AppStorage.setOrCreate('sysConfigTick', Math.max(Date.now(), prevTick + 1));
        }
      }
    }
    SafeArea.syncWindowBackground(Tokens.bg, true);
    if (SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) {
      SafeArea.syncWindowBackground('#000000', false);
    }
    if (SafeArea.shouldHideStatusBar()) {
      SafeArea.syncImmersiveBarsNow();
    }
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    SafeArea.refreshCurrentInsets();
    SafeArea.scheduleSettledInsetsRefresh();
    void SafeArea.syncKeepScreenOnAsync(true);
    // 切后台返回前台仅静默补齐预缓存池，不触发当前页刷新，保持原浏览状态（重启冷启动自动刷新由首页 ensureLoaded 按 enterAutoRefresh 控制）
    if (PrefsStore.isPrivacyAccepted()) {
      HomeRcmdCache.scheduleRefillIfLow();
    }
  }

  onWillBackground(): void {
    DiagLog.record('APP', 'onWillBackground');
    PrefsStore.flushRecentSeenImmediate();
    AudioPlayerManager.shared().flushSnapshotImmediate();
    AvPlayerController.notifyAppBackground(true);
    OfflineCacheManager.onAppBackgroundTransition();
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, true);
  }

  onBackground(): void {
    DiagLog.record('APP', 'onBackground');
    PrefsStore.flushRecentSeenImmediate();
    PrefsTelemetryClient.flushIfDirtyOnBackground();
    AudioPlayerManager.shared().flushSnapshotImmediate();
    AvPlayerController.notifyAppBackground(true);
    OfflineCacheManager.onAppBackgroundTransition();
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, true);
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
    // 全站采用单页 Navigation（NavPathStack）而非多页 Router；显式关闭系统默认 Router 页面栈迁移，
    // 统一交由目标端 onWindowStageRestore 初始化窗口并按接续参数直达播放页与断点进度。
    wantParam[wantConstant.Params.SUPPORT_CONTINUE_PAGE_STACK_KEY] = false;
    populateContinueWantParams(
      wantParam,
      active.bvid,
      active.cid,
      active.progressMs,
      active.title,
      active.cover,
      active.ownerName
    );
    return AbilityConstant.OnContinueResult.AGREE;
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const displayIdChanged: boolean = CarDisplayMonitor.updateConfigDisplayId(newConfig.displayId);
    if (displayIdChanged) {
      CarDisplayMonitor.pollMobilityStatus(false);
      SafeArea.refreshCarDisplayState(true);
    }
    DisplayScale.onConfigurationUpdate(newConfig);
    if (displayIdChanged) {
      DisplayScale.onDisplayOrFoldChanged();
    }
    Adaptive.refreshFromWindow(
      !SafeArea.shouldHideSystemBars() && !SafeArea.isRotationInProgress(),
      displayIdChanged
    );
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
      const pureBlack: boolean = AppStorage.get<boolean>('pureBlackDark') === true;
      const targetBg: string = resolveAppearanceThemeBg(isDark, pureBlack);
      const prevTick: number = AppStorage.get<number>('sysConfigTick') ?? 0;
      const nextTick: number = Math.max(Date.now(), prevTick + 1);
      AppStorage.setOrCreate('sysDark', isDark);
      AppStorage.setOrCreate('sysConfigTick', nextTick);
      SafeArea.syncSystemBar(isDark, targetBg, true);
      syncStartWindowBackgroundForTheme(mode, isDark, pureBlack);
    }
  }

  private dispatchParsedIncomingLink(link: ParsedBiliLink, seq: number): void {
    const payload: IncomingLinkPayload = {
      seq: seq,
      ts: Date.now(),
      link: link
    };
    hilog.info(
      0x0000,
      TAG,
      'dispatchIncomingLink seq=%{public}d kind=%{public}s bv=%{public}s aid=%{public}d ep=%{public}d ss=%{public}d room=%{public}d mid=%{public}d ms=%{public}d',
      seq,
      link.kind,
      link.bvid,
      link.aid,
      link.epId,
      link.seasonId,
      link.roomId,
      link.mid,
      link.startMs
    );
    DiagLog.record(
      'LINK',
      'dispatch kind=' + link.kind + ' bv=' + link.bvid + ' aid=' + link.aid +
        ' ep=' + link.epId + ' ss=' + link.seasonId + ' room=' + link.roomId +
        ' mid=' + link.mid + ' p=' + link.pageIndex + ' ms=' + link.startMs
    );
    AppStorage.setOrCreate('incomingLinkReq', JSON.stringify(payload));
  }

  private resolveShortlinkAndDispatch(
    targetShort: string,
    seq: number,
    allowRetry: boolean,
    outerLink: ParsedBiliLink | null = null
  ): void {
    void BiliHttp.resolveRedirectUrl(targetShort).then((resolved: string) => {
      if (seq !== this.incomingLinkSeq) {
        return;
      }
      if (resolved === '') {
        if (allowRetry) {
          hilog.warn(0x0000, TAG, 'shortlink resolve empty, retrying once: %{public}s', targetShort);
          DiagLog.record('LINK', 'shortlink retry=' + targetShort);
          this.clearShortlinkRetryTimer();
          this.shortlinkRetryTimer = setTimeout(() => {
            this.shortlinkRetryTimer = -1;
            if (seq === this.incomingLinkSeq) {
              this.resolveShortlinkAndDispatch(targetShort, seq, false, outerLink);
            }
          }, 600);
          return;
        }
        hilog.warn(0x0000, TAG, 'shortlink resolve empty: %{public}s', targetShort);
        DiagLog.record('LINK', 'shortlink empty=' + targetShort);
        AppCtx.showToast('短链解析失败，请复制链接后在首页粘贴打开');
        return;
      }
      const finalParsed: ParsedBiliLink | null = parseBiliLink(resolved);
      if (finalParsed !== null && finalParsed.kind !== 'shortlink') {
        this.dispatchParsedIncomingLink(mergeShortlinkModifiers(finalParsed, outerLink), seq);
      } else if (finalParsed !== null && finalParsed.kind === 'shortlink' &&
        finalParsed.shortUrl !== '' && finalParsed.shortUrl !== targetShort && allowRetry) {
        this.resolveShortlinkAndDispatch(
          finalParsed.shortUrl,
          seq,
          false,
          mergeShortlinkModifiers(finalParsed, outerLink)
        );
      } else {
        hilog.warn(0x0000, TAG, 'shortlink target unrecognized: %{public}s', resolved);
        DiagLog.record('LINK', 'shortlink unrecognized=' + resolved);
        AppCtx.showToast('暂不支持在应用内打开该短链目标');
      }
    });
  }

  private processIncomingUri(uri: string, action: string, bypassToggle: boolean = false): boolean {
    const trimmed: string = uri.trim();
    if (trimmed === '') {
      return false;
    }
    const cleanForLog: string = trimmed.length > 180 ? (trimmed.substring(0, 180) + '...') : trimmed;
    hilog.info(0x0000, TAG, 'handleIncomingLink action=%{public}s uri=%{public}s', action, cleanForLog);
    DiagLog.record('LINK', 'recv action=' + action + ' uri=' + cleanForLog);

    if (!bypassToggle && !PrefsStore.settings().openBiliLinks) {
      hilog.info(0x0000, TAG, 'handleIncomingLink skipped: openBiliLinks disabled');
      return true;
    }

    const parsed: ParsedBiliLink | null = parseBiliLink(trimmed);
    if (parsed === null) {
      hilog.warn(0x0000, TAG, 'handleIncomingLink unrecognized uri=%{public}s', cleanForLog);
      DiagLog.record('LINK', 'unrecognized uri=' + cleanForLog);
      return false;
    }

    this.clearShortlinkRetryTimer();
    const seq: number = ++this.incomingLinkSeq;
    if (parsed.kind === 'shortlink' && parsed.shortUrl !== '') {
      this.resolveShortlinkAndDispatch(parsed.shortUrl, seq, true, parsed);
      return true;
    }

    this.dispatchParsedIncomingLink(parsed, seq);
    return true;
  }

  private tryHandleSystemShareWant(want: Want): void {
    try {
      systemShare.getSharedData(want).then((data: systemShare.SharedData) => {
        const records: Array<systemShare.SharedRecord> = data.getRecords();
        const shareLikes: Array<ShareRecordLike> = [];
        for (let i = 0; i < records.length; i++) {
          const rec: systemShare.SharedRecord = records[i];
          let extraCopy: Record<string, Object> | undefined = undefined;
          if (rec.extraData !== undefined) {
            const map: Record<string, Object> = {};
            const eKeys: string[] = Object.keys(rec.extraData);
            for (let k = 0; k < eKeys.length; k++) {
              const ek: string = eKeys[k];
              const ev: string | number | boolean | Array<string | number | boolean> | undefined = rec.extraData[ek];
              if (ev !== undefined) {
                map[ek] = ev as Object;
              }
            }
            extraCopy = map;
          }
          shareLikes.push({
            content: rec.content,
            uri: rec.uri,
            title: rec.title,
            description: rec.description,
            extraData: extraCopy
          });
        }
        const hit: string = extractBiliUriFromShareRecords(shareLikes);
        if (hit !== '') {
          this.processIncomingUri(hit, want.action ?? 'ohos.want.action.sendData', true);
          return;
        }
        DiagLog.record('LINK', 'share records without bili link count=' + String(records.length));
        AppCtx.showToast('未在分享内容中识别到 B 站链接');
      }).catch((err: BusinessError) => {
        hilog.warn(0x0000, TAG, 'getSharedData failed code=%{public}d msg=%{public}s', err.code, err.message);
        DiagLog.record('LINK', 'getSharedData err=' + String(err.code));
      });
    } catch (_e) {
    }
  }

  /** 支持系统/浏览器/微信/QQ 链接直达 B 站视频/番剧/直播/空间/短链、系统分享接收、微信 OpenSDK 分享回调与跨设备应用接续恢复；返回是否承接了外部跳链/分享/接续意图 */
  private handleIncomingLink(want: Want): boolean {
    // 0. 优先承接微信 OpenSDK 分享回调，避免误走 B 站链接解析
    if (WechatShareHelper.handleCallbackWant(want)) {
      return false;
    }

    // 0.2 承接离线缓存后台下载通知点击直达「离线缓存」管理页
    if (want.parameters !== undefined && want.parameters['balabalaOfflineNav'] === 'hub_offline') {
      DiagLog.record('CACHE_BG', 'notification tap -> hub_offline');
      AppStorage.setOrCreate(StorageKeys.OFFLINE_HUB_NAV_REQ, String(Date.now()));
      return true;
    }

    // 0.5 优先承接 BalaBala 桌面小卡片点击直达意图（不受外部链接开关影响）
    const widgetAction: WidgetRouterAction | null = parseWidgetRouterParamsFromWant(
      want.parameters,
      ++this.incomingLinkSeq,
      Date.now()
    );
    if (widgetAction !== null) {
      hilog.info(
        0x0000,
        TAG,
        'dispatchWidgetRouter action=%{public}s bvid=%{public}s kw=%{public}s',
        widgetAction.action,
        widgetAction.bvid,
        widgetAction.keyword
      );
      DiagLog.record('WIDGET', 'router action=' + widgetAction.action + ' bv=' + widgetAction.bvid);
      AppStorage.setOrCreate(StorageKeys.WIDGET_NAV_REQ, JSON.stringify(widgetAction));
      return true;
    }

    // 1. 优先恢复跨设备接续播放
    const contParams: ContinuationPlayParams | null = extractContinuationPlayParams(want.parameters);
    if (contParams !== null) {
      const seq: number = ++this.incomingLinkSeq;
      const contLink: ParsedBiliLink = {
        kind: 'video',
        bvid: contParams.bvid,
        aid: bvToAv(contParams.bvid),
        cid: contParams.cid,
        pageIndex: 0,
        startMs: contParams.startMs,
        seasonId: 0,
        epId: 0,
        roomId: 0,
        mid: 0,
        articleId: '',
        shortUrl: '',
        sourceUri: 'continue://' + contParams.bvid
      };
      this.dispatchParsedIncomingLink(contLink, seq);
      return true;
    }

    // 2. 外部哔哩哔哩链接（受「用 BalaBala 打开哔哩哔哩链接」开关控制；用户主动系统分享始终响应）
    const action: string = want.action ?? '';
    const isShareAction: boolean =
      action === 'ohos.want.action.sendData' ||
      action === 'ohos.want.action.sendMultipleData';
    const hasUdmfShareKey: boolean =
      want.parameters !== undefined && want.parameters['ability.params.udkey'] !== undefined;
    const uri: string = extractIncomingUriFromWant(want);
    if (uri !== '' && extractQrAuthUrlFromBrowserScheme(uri) !== '') {
      hilog.info(0x0000, TAG, 'handleIncomingLink intercepted qr auth self-redirect');
      DiagLog.record('AUTH', 'qr_ext_self_redirect_want');
      AppStorage.setOrCreate(StorageKeys.QR_LOGIN_SELF_REDIRECT_TICK, Date.now());
      return true;
    }
    if (uri !== '') {
      const handled: boolean = this.processIncomingUri(uri, action, isShareAction);
      if (handled) {
        return true;
      }
    }

    // 3. 系统分享面板传入的超链接 / 文本（如 微信 / QQ / 浏览器点击「系统分享 -> BalaBala」）
    // 若 want.uri 仅为缩略图 file:// 或未识别的框架 URI，不能提前 return 截断 getSharedData 解析
    if (isShareAction || hasUdmfShareKey) {
      this.tryHandleSystemShareWant(want);
      return true;
    }
    return false;
  }

  private attachWindowStageEvents(windowStage: window.WindowStage): void {
    AppCtx.bindAbility(this.context);
    this.detachWindowStageEvents();
    this.windowStageRef = windowStage;
    AppCtx.bindWindowStage(windowStage);
    const stageCb = (ev: window.WindowStageEventType): void => {
      if (ev === window.WindowStageEventType.INACTIVE || ev === window.WindowStageEventType.PAUSED) {
        // 失焦/上滑返回桌面瞬间同步校验播放态，若非播放中则立刻解除自动系统画中画，杜绝暂停后桌面短暂弹出模糊浮窗
        AvPlayerController.disarmAutoPiPIfNotPlaying();
        // 失焦/上滑多任务瞬间提前就绪 AVSession 后台模式与 AUDIO_PLAYBACK / DATA_TRANSFER 长时任务，抢在系统后台管控前完成报备
        AvPlayerController.prewarmBackgroundIfAllowed();
        OfflineCacheManager.onAppBackgroundTransition();
      } else if (ev === window.WindowStageEventType.HIDDEN) {
        DiagLog.record('APP', 'windowStage HIDDEN');
        PrefsStore.flushRecentSeenImmediate();
        AudioPlayerManager.shared().flushSnapshotImmediate();
        AvPlayerController.notifyAppBackground(true);
        OfflineCacheManager.onAppBackgroundTransition();
        AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, true);
      } else if (ev === window.WindowStageEventType.SHOWN ||
        ev === window.WindowStageEventType.ACTIVE ||
        ev === window.WindowStageEventType.RESUMED) {
        SafeArea.syncWindowBackground(SafeArea.shouldHideSystemBars() ? '#000000' : Tokens.bg, false);
        if (SafeArea.shouldHideStatusBar()) {
          SafeArea.syncImmersiveBarsNow();
        }
        if (AvPlayerController.isAppInBackground()) {
          LocalMpdServer.shared().markNeedsHealthCheck();
          AvPlayerController.notifyAppBackground(false);
          AudioPlayerManager.shared().syncForegroundState();
          OfflineCacheManager.onAppForeground();
          AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
          AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
        } else {
          AvPlayerController.notifyAppBackground(false);
          AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
        }
        SleepTimerManager.shared().reconcileNow();
        AppStorage.setOrCreate(StorageKeys.WINDOW_ACTIVE_TICK, Date.now());
        SafeArea.scheduleSettledInsetsRefresh();
        void SafeArea.syncKeepScreenOnAsync(true);
      }
    };
    this.windowStageEventCb = stageCb;
    try {
      windowStage.on('windowStageEvent', stageCb);
    } catch (_we) {
    }
  }

  private hasMainWindowLoadedPage(win: window.Window): boolean {
    try {
      const ui: UIContext = win.getUIContext();
      if (ui === undefined || ui === null) {
        return false;
      }
      const stackSize: number = ui.getRouter().getStackSize();
      if (Number.isFinite(stackSize) && stackSize > 0) {
        return true;
      }
      const stateName: string = ui.getRouter().getState().name;
      return typeof stateName === 'string' && stateName !== '';
    } catch (_e) {
      return false;
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    this.expectSystemPageStackRestore = false;
    this.attachWindowStageEvents(windowStage);
    void this.setupWindowAndLoad(windowStage);
  }

  /**
   * 鸿蒙跨设备应用接续（冷启动与热启动）及状态恢复的窗口回调：
   * 系统在该路径下不会调用 onWindowStageCreate，必须在此接管窗口初始化与主页面加载，
   * 否则冷启动接续时主窗口始终无 UIContent，永久卡在启动页。
   */
  onWindowStageRestore(windowStage: window.WindowStage): void {
    hilog.info(
      0x0000,
      TAG,
      'EntryAbility onWindowStageRestore loaded=%{public}d inFlight=%{public}d sysStack=%{public}d',
      this.mainContentLoaded ? 1 : 0,
      this.windowLoadInFlight ? 1 : 0,
      this.expectSystemPageStackRestore ? 1 : 0
    );
    DiagLog.record(
      'APP',
      'onWindowStageRestore loaded=' + (this.mainContentLoaded ? '1' : '0') +
        ' inFlight=' + (this.windowLoadInFlight ? '1' : '0') +
        ' sysStack=' + (this.expectSystemPageStackRestore ? '1' : '0')
    );
    this.attachWindowStageEvents(windowStage);

    let winHasPage: boolean = false;
    if (!this.mainContentLoaded && this.expectSystemPageStackRestore) {
      try {
        const win: window.Window = windowStage.getMainWindowSync();
        winHasPage = this.hasMainWindowLoadedPage(win);
      } catch (_e) {
        winHasPage = false;
      }
    }

    const action: WindowStageRestoreAction = resolveWindowStageRestoreAction(
      this.mainContentLoaded,
      this.windowLoadInFlight,
      this.expectSystemPageStackRestore,
      winHasPage
    );
    const wasColdSystemRestored: boolean = !this.mainContentLoaded && this.expectSystemPageStackRestore && winHasPage;
    this.expectSystemPageStackRestore = false;

    if (action === 'skip_in_flight') {
      return;
    }
    if (action === 'bind_existing_chrome') {
      this.coldLaunchIncomingPending = false;
      disposePendingColdLaunchSplash();
      void this.configureRestoredWindowChrome(windowStage, wasColdSystemRestored);
      if (wasColdSystemRestored) {
        this.pullSettingsAfterLoad();
      }
      return;
    }
    void this.setupWindowAndLoad(windowStage);
  }

  onWindowStageDestroy(): void {
    this.windowStageGen++;
    this.mainContentLoaded = false;
    this.windowLoadInFlight = false;
    this.expectSystemPageStackRestore = false;
    GlassToastWindowRegistry.dispose();
    this.detachWindowStageEvents();
  }

  private async configureRestoredWindowChrome(
    windowStage: window.WindowStage,
    needsInitialLayoutSetup: boolean
  ): Promise<void> {
    const gen: number = this.windowStageGen;
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      this.mainContentLoaded = true;
      AppCtx.bindWindow(win);
      this.configureImageMemoryCache();

      if (needsInitialLayoutSetup) {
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
            hilog.error(0x0000, TAG, 'restore layoutFullScreen failed: %{public}s', JSON.stringify(e));
          }),
          win.setWindowSystemBarEnable(['status']).catch((e: BusinessError) => {
            hilog.error(0x0000, TAG, 'restore barEnable failed: %{public}s', JSON.stringify(e));
          })
        ];
        await Promise.all(initTasks);
        if (gen !== this.windowStageGen) {
          return;
        }
        await SafeArea.syncSystemBarAsync(Tokens.isDark, Tokens.bg, true);
        if (gen !== this.windowStageGen) {
          return;
        }
        SafeArea.refreshInsets(win);
        SafeArea.syncWindowBackground(Tokens.bg, true);
        SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
      } else {
        SafeArea.attach(win);
        SafeArea.syncWindowBackground(
          (SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) ? '#000000' : Tokens.bg,
          false
        );
        if (SafeArea.shouldHideStatusBar()) {
          SafeArea.syncImmersiveBarsNow();
        }
        SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
      }

      SafeArea.syncFreeWindowChromeAfterLoad(win);
      Adaptive.attach(win);
      DisplayScale.attachWindowStage(windowStage, win);
      SafeArea.setKeyboardResize(win);
      SafeArea.reconcileNonPlayerOrientation(false);
    } catch (err) {
      hilog.error(0x0000, TAG, 'configureRestoredWindowChrome failed: %{public}s', JSON.stringify(err));
      DiagLog.record('ERR', 'restore chrome: ' + String(err));
    }
  }

  private pullSettingsAfterLoad(): void {
    this.runInitStep('webdav_startup_pull', () => {
      if (PrefsStore.isPrivacyAccepted()) {
        void WebDavAutoSyncService.pullOnStartup();
      }
    });
  }

  private async setupWindowAndLoad(windowStage: window.WindowStage): Promise<void> {
    const gen: number = ++this.windowStageGen;
    this.windowLoadInFlight = true;
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      AppCtx.bindWindow(win);
      this.runInitStep('safe_area_preload', () => {
        SafeArea.preloadSavedInsets(this.context);
      });

      const sysDark: boolean = AppStorage.get<boolean>('sysDark') === true;
      const cfg: AppSettings = PrefsStore.settings();
      this.runInitStep('window_theme_early', () => {
        applyAccentColor(cfg.accentId);
        applyTheme(cfg.themeMode, sysDark);
      });
      const pendingIncoming: string = AppStorage.get<string>('incomingLinkReq') ?? '';
      const pendingWidgetNav: string = AppStorage.get<string>(StorageKeys.WIDGET_NAV_REQ) ?? '';
      const hasIncomingLaunch: boolean = pendingIncoming !== '' || this.coldLaunchIncomingPending || pendingWidgetNav !== '';
      this.coldLaunchIncomingPending = false;
      // 隔离冷启动图标预备，杜绝 HDS/主题图标解码在改包名或异构系统主题下抛错阻断 loadContent('pages/Index')
      this.runInitStep('cold_launch_splash', () => {
        armColdLaunchSplash(this.context, cfg, PrefsStore.isPrivacyAccepted(), hasIncomingLaunch, Tokens.isDark);
      });
      try {
        win.setWindowBackgroundColor(Tokens.bg);
      } catch (_e) {
      }
      this.runInitStep('safe_area_attach_pre', () => {
        SafeArea.attach(win);
      });

      const initTasks: Array<Promise<void>> = [
        win.setWindowLayoutFullScreen(true).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'layoutFullScreen failed: %{public}s', JSON.stringify(e));
        }),
        win.setWindowSystemBarEnable(['status']).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'barEnable failed: %{public}s', JSON.stringify(e));
        })
      ];
      await Promise.all(initTasks);
      if (gen !== this.windowStageGen) {
        return;
      }
      try {
        await SafeArea.syncSystemBarAsync(Tokens.isDark, Tokens.bg, true);
      } catch (sbe) {
        hilog.warn(0x0000, TAG, 'syncSystemBarAsync pre-load failed: %{public}s', String(sbe));
      }
      if (gen !== this.windowStageGen) {
        return;
      }
      this.runInitStep('window_insets_adaptive_pre', () => {
        SafeArea.refreshInsets(win);
        Adaptive.attach(win);
      });

      windowStage.loadContent('pages/Index', (err) => {
        if (gen !== this.windowStageGen) {
          return;
        }
        this.windowLoadInFlight = false;
        if (err.code) {
          hilog.error(0x0000, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
          DiagLog.record('ERR', 'loadContent code=' + String(err.code) + ' ' + err.message);
          return;
        }
        this.mainContentLoaded = true;
        this.runInitStep('post_load_chrome', () => {
          AppCtx.bindWindow(win);
          this.configureImageMemoryCache();
          SafeArea.attach(win);
          SafeArea.syncFreeWindowChromeAfterLoad(win);
          SafeArea.syncWindowBackground(Tokens.bg, true);
          SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
          Adaptive.attach(win);
          DisplayScale.attachWindowStage(windowStage, win);
          SafeArea.setKeyboardResize(win);
          SafeArea.reconcileNonPlayerOrientation(false);
        });
        this.pullSettingsAfterLoad();
      });
    } catch (err) {
      if (gen === this.windowStageGen) {
        this.windowLoadInFlight = false;
      }
      hilog.error(0x0000, TAG, 'window setup failed: %{public}s', JSON.stringify(err));
      DiagLog.record('ERR', 'window setup: ' + String(err));
    }
  }

  onDestroy(): void {
    DiagLog.record('APP', 'onDestroy');
    WebDavAutoSyncService.cancelStartupPull();
    PrefsStore.setSettingsMutatedHook(null);
    PrefsStore.setAuxPrefsMutatedHook(null);
    this.windowStageGen++;
    this.mainContentLoaded = false;
    this.windowLoadInFlight = false;
    this.expectSystemPageStackRestore = false;
    this.clearShortlinkRetryTimer();
    this.clearColdWarmTimer();
    PrefsStore.flushRecentSeenImmediate();
    AudioPlayerManager.shared().flushSnapshotImmediate();
    PrefsStore.setPcImmersiveTitleBarHook(null);
    GlassToastWindowRegistry.dispose();
    this.detachWindowStageEvents();
    disposePendingColdLaunchSplash();
    InAppPipManager.disposeAllHandoffs();
    PlayerInstanceHandoff.disposeAll();
    SleepTimerManager.shared().dispose();
    WidgetSyncBridge.dispose();
    OfflineCacheManager.teardownBackgroundTasks();
    AvPlayerController.teardownBackgroundTasks();
    CarDisplayMonitor.dispose();
    DisplayScale.detach();
    Adaptive.detach();
    SafeArea.detach();
    AppCtx.clearWindow();
    hilog.info(0x0000, TAG, 'EntryAbility onDestroy');
  }
}
