import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { App, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { systemShare } from '@kit.ShareKit';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import {
  extractBiliUriFromShareRecords,
  extractIncomingUriFromWant,
  IncomingLinkPayload,
  mergeShortlinkModifiers,
  parseBiliLink,
  ParsedBiliLink,
  ShareRecordLike
} from '../common/BiliLinkParser';
import { DiagLog } from '../common/DiagLog';
import { DisplayScale } from '../common/DisplayScale';
import { Haptics } from '../common/Haptics';
import { InAppPipManager } from '../common/InAppPip';
import {
  armColdLaunchSplash,
  disposePendingColdLaunchSplash,
  reconcileAlternateIconStateAsync
} from '../common/LaunchIconResolver';
import { SafeArea } from '../common/SafeArea';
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
import { AudioPlayerManager } from '../core/player/AudioPlayerManager';
import { AvPlayerController } from '../core/player/AvPlayerController';
import { LocalMpdServer } from '../core/player/DashMpdBuilder';
import { AvatarCache } from '../core/storage/AvatarCache';
import { EmoteImageCache } from '../core/storage/EmoteImageCache';
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import { OfflineCacheManager } from '../core/storage/OfflineCacheManager';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { DanmakuFontManager } from '../core/danmaku/DanmakuFontManager';

const TAG: string = 'BalaBala';

export default class EntryAbility extends UIAbility {
  private windowStageRef: window.WindowStage | null = null;
  private windowStageEventCb: ((ev: window.WindowStageEventType) => void) | null = null;
  private incomingLinkSeq: number = 0;
  private shortlinkRetryTimer: number = -1;
  private coldLaunchIncomingPending: boolean = false;

  private clearShortlinkRetryTimer(): void {
    if (this.shortlinkRetryTimer >= 0) {
      clearTimeout(this.shortlinkRetryTimer);
      this.shortlinkRetryTimer = -1;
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
  }

  private configureImageMemoryCache(): void {
    try {
      // ArkUI 默认不开启解码后内存图缓存（0），显式启用较大 LRU 内存与原始数据缓存以加速评论头像与封面复用
      App.setImageCacheCount(260);
      App.setImageRawDataCacheSize(48 * 1024 * 1024);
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
    AvatarCache.init(this.context);
    EmoteImageCache.init(this.context);
    if (PrefsStore.isPrivacyAccepted()) {
      void BiliHttp.ensureBuvid();
      void BiliHttp.getWbiMixinKey(false);
    }
    AvPlayerController.warmPool();
    void LocalMpdServer.shared().warmUp();
    const cfg: AppSettings = PrefsStore.settings();
    DisplayScale.setDensityRefreshCallback(() => {
      Adaptive.refreshFromWindow(true, false);
    });
    DisplayScale.initAbility(this.context, cfg.fontScale, cfg.uiScale);
    DanmakuFontManager.ensureActiveFontLoaded(cfg.danmakuFontFamily, cfg.danmakuCustomFontPath);
    PrefsStore.syncRuntimeAppStorage(cfg);
    applyAccentColor(cfg.accentId);

    if (this.context.config !== undefined && this.context.config.colorMode !== undefined) {
      AppStorage.setOrCreate('sysDark',
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    }
    reconcileAlternateIconStateAsync();
    this.coldLaunchIncomingPending = this.handleIncomingLink(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onNewWant');
    this.handleIncomingLink(want);
  }

  onForeground(): void {
    DiagLog.record('APP', 'onForeground');
    DisplayScale.onForeground();
    LocalMpdServer.shared().markNeedsHealthCheck();
    AvPlayerController.notifyAppBackground(false);
    AudioPlayerManager.shared().syncForegroundState();
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
    AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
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
    if (SafeArea.shouldHideSystemBars()) {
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
    AvPlayerController.notifyAppBackground(true);
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, true);
  }

  onBackground(): void {
    DiagLog.record('APP', 'onBackground');
    PrefsStore.flushRecentSeenImmediate();
    AvPlayerController.notifyAppBackground(true);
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
    Adaptive.refreshFromWindow(!SafeArea.shouldHideSystemBars() && !SafeArea.isRotationInProgress());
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
      'dispatchIncomingLink seq=%{public}d kind=%{public}s bv=%{public}s aid=%{public}d ep=%{public}d ss=%{public}d room=%{public}d mid=%{public}d',
      seq,
      link.kind,
      link.bvid,
      link.aid,
      link.epId,
      link.seasonId,
      link.roomId,
      link.mid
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

    // 1. 优先恢复跨设备接续播放
    if (want.parameters !== undefined) {
      const cBvid: Object | undefined = want.parameters['balabala_continue_bvid'];
      if (typeof cBvid === 'string' && cBvid !== '') {
        const cMs: number = Number(want.parameters['balabala_continue_ms'] ?? 0);
        const cCid: number = Number(want.parameters['balabala_continue_cid'] ?? 0);
        const seq: number = ++this.incomingLinkSeq;
        const contLink: ParsedBiliLink = {
          kind: 'video',
          bvid: cBvid,
          aid: bvToAv(cBvid),
          cid: Number.isFinite(cCid) && cCid > 0 ? Math.floor(cCid) : 0,
          pageIndex: 0,
          startMs: Number.isFinite(cMs) && cMs > 0 ? Math.floor(cMs) : 0,
          seasonId: 0,
          epId: 0,
          roomId: 0,
          mid: 0,
          articleId: '',
          shortUrl: '',
          sourceUri: 'continue://' + cBvid
        };
        this.dispatchParsedIncomingLink(contLink, seq);
        return true;
      }
    }

    // 2. 外部哔哩哔哩链接（受「用 BalaBala 打开哔哩哔哩链接」开关控制；用户主动系统分享始终响应）
    const action: string = want.action ?? '';
    const isShareAction: boolean =
      action === 'ohos.want.action.sendData' ||
      action === 'ohos.want.action.sendMultipleData';
    const hasUdmfShareKey: boolean =
      want.parameters !== undefined && want.parameters['ability.params.udkey'] !== undefined;
    const uri: string = extractIncomingUriFromWant(want);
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

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppCtx.bindAbility(this.context);
    this.detachWindowStageEvents();
    this.windowStageRef = windowStage;
    const stageCb = (ev: window.WindowStageEventType): void => {
      if (ev === window.WindowStageEventType.INACTIVE || ev === window.WindowStageEventType.PAUSED) {
        // 失焦/上滑返回桌面瞬间同步校验播放态，若非播放中则立刻解除自动系统画中画，杜绝暂停后桌面短暂弹出模糊浮窗
        AvPlayerController.disarmAutoPiPIfNotPlaying();
        // 失焦/上滑多任务瞬间提前就绪 AVSession 后台模式与 AUDIO_PLAYBACK 长时任务，抢在系统后台管控前完成报备
        AvPlayerController.prewarmBackgroundIfAllowed();
      } else if (ev === window.WindowStageEventType.HIDDEN) {
        DiagLog.record('APP', 'windowStage HIDDEN');
        PrefsStore.flushRecentSeenImmediate();
        AvPlayerController.notifyAppBackground(true);
        AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, true);
      } else if (ev === window.WindowStageEventType.SHOWN ||
        ev === window.WindowStageEventType.ACTIVE ||
        ev === window.WindowStageEventType.RESUMED) {
        SafeArea.syncWindowBackground(SafeArea.shouldHideSystemBars() ? '#000000' : Tokens.bg, false);
        if (AvPlayerController.isAppInBackground()) {
          LocalMpdServer.shared().markNeedsHealthCheck();
          AvPlayerController.notifyAppBackground(false);
          AudioPlayerManager.shared().syncForegroundState();
          AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
          AppStorage.setOrCreate('appForegroundResumeTick', Date.now());
        } else {
          AvPlayerController.notifyAppBackground(false);
          AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, false);
        }
        SafeArea.scheduleSettledInsetsRefresh();
        void SafeArea.syncKeepScreenOnAsync(true);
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
      const pendingIncoming: string = AppStorage.get<string>('incomingLinkReq') ?? '';
      const hasIncomingLaunch: boolean = pendingIncoming !== '' || this.coldLaunchIncomingPending;
      this.coldLaunchIncomingPending = false;
      armColdLaunchSplash(this.context, cfg, PrefsStore.isPrivacyAccepted(), hasIncomingLaunch);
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
    this.clearShortlinkRetryTimer();
    PrefsStore.flushRecentSeenImmediate();
    this.detachWindowStageEvents();
    disposePendingColdLaunchSplash();
    InAppPipManager.disposeAllHandoffs();
    AvPlayerController.teardownBackgroundTasks();
    DisplayScale.detach();
    Adaptive.detach();
    SafeArea.detach();
    AppCtx.clearWindow();
    hilog.info(0x0000, TAG, 'EntryAbility onDestroy');
  }
}
