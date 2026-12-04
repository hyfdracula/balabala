import { image } from '@kit.ImageKit';
import { common, Configuration } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { AppCtx } from '../common/AppCtx';
import { FloatingBarSpec } from '../common/Chrome';
import { DiagLog } from '../common/DiagLog';
import { GlassToastHost } from '../common/GlassToastHost';
import { Haptics } from '../common/Haptics';
import { BigImageOpenSnapshot, HeroPlayerHandler, HeroRectVp, HeroTransition } from '../common/HeroTransition';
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
import { SettingsDafeiyuPage } from '../feature/settings/SettingsDafeiyuPage';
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

interface BigImgNaturalSize {
  width: number;
  height: number;
}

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
  @StorageLink('winWidthVp') @Watch('onBigImgViewportChange') winWidthVp: number = 390;
  @StorageLink('winHeightVp') @Watch('onBigImgViewportChange') winHeightVp: number = 844;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('homeActiveTab') homeActiveTab: string = 'rcmd';
  @StorageLink('bigImg') @Watch('onBigImgChange') bigImg: string = '';
  @StorageLink('bigImgGeoId') bigImgGeoId: string = '';
  @StorageLink('bigImgOpenTick') @Watch('onBigImgOpenTick') bigImgOpenTick: number = 0;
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
  // 大图一镜到底 / 默认缩放淡入双模式状态
  @State private bigImgHeroMode: boolean = false;
  @State private bigImgBgOpacity: number = 0;
  @State private bigImgChromeOpacity: number = 0;
  @State private bigImgBoxX: number = 0;
  @State private bigImgBoxY: number = 0;
  @State private bigImgBoxW: number = 390;
  @State private bigImgBoxH: number = 844;
  @State private bigImgBoxRadius: number = 0;
  @State private bigImgFadeScale: number = 1;
  @State private bigImgFadeAlpha: number = 1;
  @State private bigImgDragX: number = 0;
  @State private bigImgDragY: number = 0;
  @State private bigImgDragScale: number = 1;
  // 多图左右滑动浏览状态
  @State private bigImgUrls: string[] = [];
  @State private bigImgIndex: number = 0;
  @State private bigImgDisplayIndex: number = 0;
  @State private bigImgSessionId: number = 0;
  @State private bigImgHeroStage: boolean = false;
  @State private bigImgSwiperVisible: boolean = false;
  @State private bigImgClosing: boolean = false;
  @State private bigImgDragging: boolean = false;

  private themeSwapSeq: number = 0;
  private themeSwapTimers: number[] = [];
  private bigImgSource: BigImageOpenSnapshot | null = null;
  private bigImgSwiperCtrl: SwiperController = new SwiperController();
  private bigImgNatSizes: Map<number, BigImgNaturalSize> = new Map<number, BigImgNaturalSize>();
  private bigImgNatW: number = 0;
  private bigImgNatH: number = 0;
  private bigImgAnimSeq: number = 0;
  private bigImgSwiping: boolean = false;
  private bigImgSwipeAnimating: boolean = false;
  private bigImgLastDragEndAt: number = 0;
  private bigImgLastSwipeEndAt: number = 0;
  private bigImgTimers: number[] = [];
  private bigImgHandoffTimer: number = -1;
  private bigImgSwipeGuardTimer: number = -1;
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
    this.clearBigImgTimers();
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

  private clearBigImgTimers(): void {
    for (let i = 0; i < this.bigImgTimers.length; i++) {
      clearTimeout(this.bigImgTimers[i]);
    }
    this.bigImgTimers = [];
    if (this.bigImgHandoffTimer >= 0) {
      clearTimeout(this.bigImgHandoffTimer);
      this.bigImgHandoffTimer = -1;
    }
    if (this.bigImgSwipeGuardTimer >= 0) {
      clearTimeout(this.bigImgSwipeGuardTimer);
      this.bigImgSwipeGuardTimer = -1;
    }
  }

  private scheduleBigImgTimer(fn: () => void, ms: number): void {
    const id: number = setTimeout(() => {
      const idx: number = this.bigImgTimers.indexOf(id);
      if (idx >= 0) {
        this.bigImgTimers.splice(idx, 1);
      }
      fn();
    }, ms);
    this.bigImgTimers.push(id);
  }

  private scheduleHeroToSwiperHandoff(seq: number, delayMs: number): void {
    if (this.bigImgHandoffTimer >= 0) {
      clearTimeout(this.bigImgHandoffTimer);
      this.bigImgHandoffTimer = -1;
    }
    this.bigImgHandoffTimer = setTimeout(() => {
      this.bigImgHandoffTimer = -1;
      if (seq !== this.bigImgAnimSeq || this.bigImgClosing || !this.bigImgOpen) {
        return;
      }
      if (this.bigImgUrls.length <= 1 || !this.bigImgHeroStage) {
        return;
      }
      if (this.bigImgDragging) {
        this.scheduleHeroToSwiperHandoff(seq, 120);
        return;
      }
      this.bigImgSwiperVisible = true;
      this.scheduleBigImgTimer(() => {
        if (seq !== this.bigImgAnimSeq || this.bigImgClosing || !this.bigImgOpen || this.bigImgDragging) {
          return;
        }
        this.bigImgHeroStage = false;
      }, 16);
    }, delayMs);
  }

  private scheduleBigImgSwipeGuard(delayMs: number = 90, forceClearAnimating: boolean = false): void {
    if (this.bigImgSwipeGuardTimer >= 0) {
      clearTimeout(this.bigImgSwipeGuardTimer);
      this.bigImgSwipeGuardTimer = -1;
    }
    if (!this.bigImgSwiping) {
      return;
    }
    const seq: number = this.bigImgAnimSeq;
    this.bigImgSwipeGuardTimer = setTimeout(() => {
      this.bigImgSwipeGuardTimer = -1;
      if (seq !== this.bigImgAnimSeq) {
        return;
      }
      if (this.bigImgSwiping && (forceClearAnimating || !this.bigImgSwipeAnimating)) {
        this.bigImgSwipeAnimating = false;
        this.bigImgSwiping = false;
        this.bigImgLastSwipeEndAt = Date.now();
      }
    }, delayMs);
  }

  private resetBigImgDragImmediate(): void {
    this.bigImgDragging = false;
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    this.bigImgBgOpacity = 1;
    this.bigImgChromeOpacity = 1;
  }

  private canTapCloseBigImg(): boolean {
    if (this.bigImgDragging || this.bigImgSwiping || this.bigImgClosing) {
      return false;
    }
    const now: number = Date.now();
    if ((now - this.bigImgLastDragEndAt) < 180 || (now - this.bigImgLastSwipeEndAt) < 180) {
      return false;
    }
    return true;
  }

  private updateBigImgSelection(nextIdx: number): void {
    if (nextIdx < 0 || nextIdx >= this.bigImgUrls.length) {
      return;
    }
    if (nextIdx !== this.bigImgDisplayIndex) {
      this.bigImgDisplayIndex = nextIdx;
      Haptics.tick();
    }
    const nextUrl: string = this.bigImgUrls[nextIdx];
    if (nextUrl !== '' && nextUrl !== this.viewerImgUrl) {
      this.viewerImgUrl = nextUrl;
    }
    const known: BigImgNaturalSize | undefined = this.bigImgNatSizes.get(nextIdx);
    if (known !== undefined) {
      this.bigImgNatW = known.width;
      this.bigImgNatH = known.height;
    } else {
      this.bigImgNatW = 0;
      this.bigImgNatH = 0;
    }
  }

  private recordBigImgSize(idx: number, natW: number, natH: number): void {
    if (!Number.isFinite(natW) || !Number.isFinite(natH) || natW <= 0 || natH <= 0) {
      return;
    }
    const sz: BigImgNaturalSize = { width: natW, height: natH };
    this.bigImgNatSizes.set(idx, sz);
    if (idx === this.bigImgDisplayIndex) {
      this.handleBigImgDecoded(natW, natH);
    }
  }

  private onBigImgViewportChange(): void {
    if (!this.bigImgOpen || this.bigImgClosing || !this.bigImgHeroMode || !this.bigImgHeroStage) {
      return;
    }
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const wRef: number = this.bigImgNatW > 0 ? this.bigImgNatW : this.bigImgBoxW;
    const hRef: number = this.bigImgNatH > 0 ? this.bigImgNatH : this.bigImgBoxH;
    const target: HeroRectVp = HeroTransition.computeImageTargetRect(wRef, hRef, winW, winH);
    this.bigImgBoxX = target.left;
    this.bigImgBoxY = target.top;
    this.bigImgBoxW = target.width;
    this.bigImgBoxH = target.height;
  }

  private onBigImgOpenTick(): void {
    if (this.bigImg !== '' && (!this.bigImgOpen || this.bigImgClosing)) {
      this.openBigImgViewer(this.bigImg);
    }
  }

  private onBigImgChange(): void {
    if (this.bigImg !== '') {
      this.openBigImgViewer(this.bigImg);
    } else if (!this.bigImgClosing && this.bigImgOpen) {
      this.finalizeBigImgClosed(this.bigImgAnimSeq);
    }
  }

  private openBigImgViewer(url: string): void {
    this.clearBigImgTimers();
    this.bigImgAnimSeq += 1;
    const seq: number = this.bigImgAnimSeq;
    this.bigImgClosing = false;
    this.bigImgDragging = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    this.bigImgNatW = 0;
    this.bigImgNatH = 0;
    this.bigImgNatSizes.clear();
    this.savingBigImg = false;

    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const snap: BigImageOpenSnapshot | null = HeroTransition.consumePendingBigImage(url);
    this.bigImgSource = snap;

    const urls: string[] = (snap !== null && snap.urls.length > 0) ? snap.urls.slice() : [url];
    const startIdx: number = (snap !== null && snap.initialIndex >= 0 && snap.initialIndex < urls.length)
      ? snap.initialIndex
      : 0;
    this.bigImgSessionId = seq;
    this.bigImgUrls = urls;
    this.bigImgIndex = startIdx;
    this.bigImgDisplayIndex = startIdx;
    this.viewerImgUrl = urls[startIdx];

    const isMulti: boolean = urls.length > 1;
    const useHero: boolean = HeroTransition.isEnabled() && snap !== null && snap.rect !== null;
    this.bigImgHeroMode = useHero;
    this.bigImgHeroStage = useHero;
    this.bigImgSwiperVisible = isMulti && !useHero;
    SafeArea.enterDarkSurface(this.bigImgDarkToken);

    if (useHero && snap !== null && snap.rect !== null) {
      const r: HeroRectVp = snap.rect;
      this.bigImgBoxX = r.left;
      this.bigImgBoxY = r.top;
      this.bigImgBoxW = r.width;
      this.bigImgBoxH = r.height;
      this.bigImgBoxRadius = snap.radiusVp;
      this.bigImgBgOpacity = 0;
      this.bigImgChromeOpacity = 0;
      this.bigImgFadeScale = 1;
      this.bigImgFadeAlpha = 1;
      this.bigImgOpen = true;

      const initTarget: HeroRectVp = HeroTransition.computeImageTargetRect(r.width, r.height, winW, winH);
      this.scheduleBigImgTimer(() => {
        if (seq !== this.bigImgAnimSeq || this.bigImgClosing) {
          return;
        }
        const finalTarget: HeroRectVp = (this.bigImgNatW > 0 && this.bigImgNatH > 0)
          ? HeroTransition.computeImageTargetRect(this.bigImgNatW, this.bigImgNatH, winW, winH)
          : initTarget;
        try {
          this.getUIContext().animateTo({ curve: HeroTransition.imageOpenSpring }, () => {
            this.bigImgBoxX = finalTarget.left;
            this.bigImgBoxY = finalTarget.top;
            this.bigImgBoxW = finalTarget.width;
            this.bigImgBoxH = finalTarget.height;
            this.bigImgBoxRadius = 0;
          });
          this.getUIContext().animateTo({ duration: 220, curve: Motion.std }, () => {
            this.bigImgBgOpacity = 1;
          });
          this.getUIContext().animateTo({ duration: 200, delay: 90, curve: Motion.std }, () => {
            this.bigImgChromeOpacity = 1;
          });
        } catch (_e) {
          this.bigImgBoxX = finalTarget.left;
          this.bigImgBoxY = finalTarget.top;
          this.bigImgBoxW = finalTarget.width;
          this.bigImgBoxH = finalTarget.height;
          this.bigImgBoxRadius = 0;
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
        }
        if (isMulti) {
          this.scheduleHeroToSwiperHandoff(seq, 290);
        }
      }, 16);
    } else {
      this.bigImgBoxX = 0;
      this.bigImgBoxY = 0;
      this.bigImgBoxW = winW;
      this.bigImgBoxH = winH;
      this.bigImgBoxRadius = 0;
      this.bigImgBgOpacity = 0;
      this.bigImgChromeOpacity = 0;
      this.bigImgFadeScale = 0.94;
      this.bigImgFadeAlpha = 0;
      this.bigImgOpen = true;

      this.scheduleBigImgTimer(() => {
        if (seq !== this.bigImgAnimSeq || this.bigImgClosing) {
          return;
        }
        try {
          this.getUIContext().animateTo({ duration: 210, curve: Motion.std }, () => {
            this.bigImgBgOpacity = 1;
            this.bigImgChromeOpacity = 1;
            this.bigImgFadeScale = 1;
            this.bigImgFadeAlpha = 1;
          });
        } catch (_e) {
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
          this.bigImgFadeScale = 1;
          this.bigImgFadeAlpha = 1;
        }
      }, 16);
    }
  }

  private handleBigImgDecoded(natW: number, natH: number): void {
    if (!Number.isFinite(natW) || !Number.isFinite(natH) || natW <= 0 || natH <= 0) {
      return;
    }
    const sz: BigImgNaturalSize = { width: natW, height: natH };
    this.bigImgNatSizes.set(this.bigImgDisplayIndex, sz);
    if (this.bigImgNatW === natW && this.bigImgNatH === natH) {
      return;
    }
    this.bigImgNatW = natW;
    this.bigImgNatH = natH;
    if (!this.bigImgHeroMode || !this.bigImgHeroStage || this.bigImgClosing || this.bigImgDragging || !this.bigImgOpen) {
      return;
    }
    const seq: number = this.bigImgAnimSeq;
    // 异步延后一拍更新状态，避免命中缓存时在 onComplete 同步构建期修改 @State
    this.scheduleBigImgTimer(() => {
      if (seq !== this.bigImgAnimSeq || !this.bigImgHeroStage || this.bigImgClosing || this.bigImgDragging || !this.bigImgOpen) {
        return;
      }
      const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
      const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
      const target: HeroRectVp = HeroTransition.computeImageTargetRect(natW, natH, winW, winH);
      try {
        this.getUIContext().animateTo({ curve: HeroTransition.imageOpenSpring }, () => {
          this.bigImgBoxX = target.left;
          this.bigImgBoxY = target.top;
          this.bigImgBoxW = target.width;
          this.bigImgBoxH = target.height;
          this.bigImgBoxRadius = 0;
        });
      } catch (_e) {
        this.bigImgBoxX = target.left;
        this.bigImgBoxY = target.top;
        this.bigImgBoxW = target.width;
        this.bigImgBoxH = target.height;
      }
      if (this.bigImgUrls.length > 1 && this.bigImgHandoffTimer >= 0) {
        this.scheduleHeroToSwiperHandoff(seq, 240);
      }
    }, 0);
  }

  private finalizeBigImgClosed(seq: number): void {
    if (seq !== this.bigImgAnimSeq) {
      return;
    }
    this.clearBigImgTimers();
    this.bigImgClosing = false;
    this.bigImgDragging = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.bigImgOpen = false;
    this.bigImg = '';
    this.bigImgGeoId = '';
    this.viewerImgUrl = '';
    this.bigImgUrls = [];
    this.bigImgIndex = 0;
    this.bigImgDisplayIndex = 0;
    this.bigImgHeroStage = false;
    this.bigImgSwiperVisible = false;
    this.bigImgSource = null;
    this.bigImgNatW = 0;
    this.bigImgNatH = 0;
    this.bigImgNatSizes.clear();
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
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
      HeroTransition.clearPendingPlayerSource();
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

  private resolveBigImgReturnRect(): HeroRectVp | null {
    const snap: BigImageOpenSnapshot | null = this.bigImgSource;
    if (!this.bigImgHeroMode || !HeroTransition.isEnabled() || snap === null || snap.rect === null) {
      return null;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - snap.winW) > 6 || Math.abs(curH - snap.winH) > 6) {
      return null;
    }
    const curIdx: number = this.bigImgDisplayIndex;
    let targetNodeId: string = '';
    if (curIdx >= 0 && curIdx < snap.nodeIds.length) {
      targetNodeId = snap.nodeIds[curIdx];
    } else if (curIdx === snap.initialIndex) {
      targetNodeId = snap.nodeId;
    }
    if (targetNodeId !== '') {
      const live: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), targetNodeId);
      if (live !== null) {
        return live;
      }
    }
    if (curIdx === snap.initialIndex) {
      return snap.rect;
    }
    return null;
  }

  private runHeroCloseAnim(seq: number, retRect: HeroRectVp, retRadius: number): void {
    if (seq !== this.bigImgAnimSeq) {
      return;
    }
    this.bigImgSwiperVisible = false;
    try {
      this.getUIContext().animateTo({
        duration: 245,
        curve: HeroTransition.closeCurve,
        onFinish: () => {
          this.finalizeBigImgClosed(seq);
        }
      }, () => {
        this.bigImgBoxX = retRect.left;
        this.bigImgBoxY = retRect.top;
        this.bigImgBoxW = retRect.width;
        this.bigImgBoxH = retRect.height;
        this.bigImgBoxRadius = retRadius;
        this.bigImgDragX = 0;
        this.bigImgDragY = 0;
        this.bigImgDragScale = 1;
      });
      this.getUIContext().animateTo({ duration: 190, curve: Motion.std }, () => {
        this.bigImgBgOpacity = 0;
        this.bigImgChromeOpacity = 0;
      });
    } catch (_e) {
      this.finalizeBigImgClosed(seq);
    }
  }

  private closeBigImg(): void {
    if (!this.bigImgOpen && this.bigImg === '') {
      return;
    }
    if (this.bigImgClosing) {
      // 再次触发关闭时立即落地，防止动画被打断导致卡住
      this.finalizeBigImgClosed(this.bigImgAnimSeq);
      return;
    }
    Haptics.soft();
    this.bigImgClosing = true;
    this.bigImgDragging = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.clearBigImgTimers();
    const seq: number = this.bigImgAnimSeq;
    const retRect: HeroRectVp | null = this.resolveBigImgReturnRect();
    const curNat: BigImgNaturalSize | undefined = this.bigImgNatSizes.get(this.bigImgDisplayIndex);
    const hasCurNat: boolean = (curNat !== undefined && curNat.width > 0 && curNat.height > 0)
      || (this.bigImgNatW > 0 && this.bigImgNatH > 0);
    const canHeroClose: boolean = retRect !== null && this.bigImgSource !== null && (this.bigImgHeroStage || hasCurNat);

    // 兜底定时器，确保即使切后台打断 animateTo 也能安全关闭模态层
    this.scheduleBigImgTimer(() => {
      this.finalizeBigImgClosed(seq);
    }, 390);

    if (canHeroClose && retRect !== null && this.bigImgSource !== null) {
      const retRadius: number = this.bigImgSource.radiusVp;
      if (this.bigImgHeroStage) {
        this.runHeroCloseAnim(seq, retRect, retRadius);
      } else {
        const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
        const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
        const wRef: number = (curNat !== undefined && curNat.width > 0) ? curNat.width : this.bigImgNatW;
        const hRef: number = (curNat !== undefined && curNat.height > 0) ? curNat.height : this.bigImgNatH;
        const startRect: HeroRectVp = HeroTransition.computeImageTargetRect(wRef, hRef, curW, curH);
        const curUrl: string = (this.bigImgDisplayIndex >= 0 && this.bigImgDisplayIndex < this.bigImgUrls.length)
          ? this.bigImgUrls[this.bigImgDisplayIndex]
          : this.viewerImgUrl;
        this.viewerImgUrl = curUrl;
        this.bigImgBoxX = startRect.left;
        this.bigImgBoxY = startRect.top;
        this.bigImgBoxW = startRect.width;
        this.bigImgBoxH = startRect.height;
        this.bigImgBoxRadius = 0;
        this.bigImgHeroStage = true;
        this.scheduleBigImgTimer(() => {
          this.runHeroCloseAnim(seq, retRect, retRadius);
        }, 16);
      }
    } else {
      try {
        this.getUIContext().animateTo({
          duration: 185,
          curve: Motion.std,
          onFinish: () => {
            this.finalizeBigImgClosed(seq);
          }
        }, () => {
          this.bigImgBgOpacity = 0;
          this.bigImgChromeOpacity = 0;
          this.bigImgFadeScale = 0.92;
          this.bigImgFadeAlpha = 0;
          this.bigImgDragY = this.bigImgDragY > 0 ? this.bigImgDragY + 36 : 0;
        });
      } catch (_e) {
        this.finalizeBigImgClosed(seq);
      }
    }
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
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景暗幕（随展开/下拉跟手/归位平滑渐变）
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor('#F2000000')
        .opacity(this.bigImgBgOpacity)
        .onClick(() => {
          if (this.canTapCloseBigImg()) {
            this.closeBigImg();
          }
        })

      // 多图横向滑动画廊（原生 Swiper 跟手翻页 + 边缘弹性 + 预加载相邻图）
      if (this.bigImgUrls.length > 1) {
        Swiper(this.bigImgSwiperCtrl) {
          ForEach(this.bigImgUrls, (imgUrl: string, idx: number) => {
            Stack({ alignContent: Alignment.Center }) {
              Image(imgUrl)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .onComplete((ev) => {
                  if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                    this.recordBigImgSize(idx, ev.width, ev.height);
                  }
                })
            }
            .width('100%')
            .height('100%')
            .onClick(() => {
              if (this.canTapCloseBigImg()) {
                this.closeBigImg();
              }
            })
          }, (imgUrl: string, idx: number) => this.bigImgSessionId + '_' + idx + '_' + imgUrl)
        }
        .width('100%')
        .height('100%')
        .index(this.bigImgIndex)
        .autoPlay(false)
        .loop(false)
        .indicator(false)
        .itemSpace(16)
        .cachedCount(2)
        .effectMode(EdgeEffect.Spring)
        .disableSwipe(this.bigImgDragging || this.bigImgClosing || this.bigImgHeroStage)
        .scale({
          x: this.bigImgFadeScale * this.bigImgDragScale,
          y: this.bigImgFadeScale * this.bigImgDragScale
        })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgSwiperVisible ? this.bigImgFadeAlpha : 0)
        .hitTestBehavior(this.bigImgSwiperVisible ? HitTestMode.Default : HitTestMode.None)
        .onGestureSwipe((_idx: number, _extra: SwiperAnimationEvent) => {
          this.bigImgSwiping = true;
          this.bigImgSwipeAnimating = false;
          if (this.bigImgDragging) {
            this.resetBigImgDragImmediate();
          }
        })
        .onAnimationStart((_idx: number, targetIdx: number, _extra: SwiperAnimationEvent) => {
          this.bigImgSwiping = true;
          this.bigImgSwipeAnimating = true;
          this.updateBigImgSelection(targetIdx);
          this.scheduleBigImgSwipeGuard(650, true);
        })
        .onAnimationEnd((idx: number, _extra: SwiperAnimationEvent) => {
          if (this.bigImgSwipeGuardTimer >= 0) {
            clearTimeout(this.bigImgSwipeGuardTimer);
            this.bigImgSwipeGuardTimer = -1;
          }
          this.bigImgSwipeAnimating = false;
          this.bigImgSwiping = false;
          this.bigImgLastSwipeEndAt = Date.now();
          this.updateBigImgSelection(idx);
        })
        .onChange((idx: number) => {
          if (this.bigImgIndex !== idx) {
            this.bigImgIndex = idx;
          }
          this.updateBigImgSelection(idx);
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.scheduleBigImgSwipeGuard(90, false);
          }
        })
      }

      if (this.bigImgHeroMode && this.bigImgHeroStage) {
        // 一镜到底共享几何容器：从缩略图原始位置/圆角无缝飞出并按真实原图比例展开，关闭时精确归位至当前图缩略图
        Stack({ alignContent: Alignment.Center }) {
          Image(this.viewerImgUrl)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .syncLoad(this.bigImgClosing)
            .onComplete((ev) => {
              if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                this.handleBigImgDecoded(ev.width, ev.height);
              }
            })
        }
        .position({ x: this.bigImgBoxX, y: this.bigImgBoxY })
        .width(this.bigImgBoxW)
        .height(this.bigImgBoxH)
        .borderRadius(this.bigImgBoxRadius)
        .clip(true)
        .scale({
          x: this.bigImgDragScale * this.bigImgFadeScale,
          y: this.bigImgDragScale * this.bigImgFadeScale
        })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgFadeAlpha)
        .onClick(() => {
          if (this.canTapCloseBigImg()) {
            this.closeBigImg();
          }
        })
      } else if (this.bigImgUrls.length <= 1) {
        // 单图默认模式 / 无源锚点（如「看高清封面」）：保留清爽居中缩放淡入体验
        Stack({ alignContent: Alignment.Center }) {
          Image(this.viewerImgUrl)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)
        }
        .width('100%')
        .height('100%')
        .scale({ x: this.bigImgFadeScale * this.bigImgDragScale, y: this.bigImgFadeScale * this.bigImgDragScale })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgFadeAlpha)
        .onClick(() => {
          if (this.canTapCloseBigImg()) {
            this.closeBigImg();
          }
        })
      }

      // 多图顶部页码指示胶囊（与关闭按钮同一水平基准线，避让状态栏/挖孔）
      if (this.bigImgUrls.length > 1) {
        Row() {
          Text((this.bigImgDisplayIndex + 1) + ' / ' + this.bigImgUrls.length)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#73000000')
            .border({ width: 0.5, color: '#33FFFFFF' })
        }
        .width('100%')
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .position({ x: 0, top: this.topInset + 10 })
        .opacity(this.bigImgChromeOpacity)
        .hitTestBehavior(HitTestMode.None)
      }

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
      .opacity(this.bigImgChromeOpacity)
      .onClick(() => {
        this.closeBigImg();
      })

      Column({ space: 10 }) {
        if (this.bigImgUrls.length > 1 && this.bigImgUrls.length <= 9) {
          Row({ space: 6 }) {
            ForEach(this.bigImgUrls, (_imgUrl: string, dotIdx: number) => {
              Row()
                .width(this.bigImgDisplayIndex === dotIdx ? 16 : 6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.bigImgDisplayIndex === dotIdx ? '#FFFFFF' : '#66FFFFFF')
                .animation(Motion.flagshipSnappy())
            }, (_imgUrl: string, dotIdx: number) => 'dot_' + this.bigImgSessionId + '_' + dotIdx)
          }
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#52000000')
          .hitTestBehavior(HitTestMode.None)
        }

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
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, bottom: Math.max(24, this.bottomInset + 18) })
      .opacity(this.bigImgChromeOpacity)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .parallelGesture(
      PanGesture({ direction: PanDirection.Down, distance: 12 })
        .onActionStart((ev: GestureEvent) => {
          if (this.bigImgClosing || this.savingBigImg || this.bigImgSwiping) {
            return;
          }
          if (this.bigImgUrls.length > 1 && Math.abs(ev.offsetX) > Math.abs(ev.offsetY)) {
            return;
          }
          this.bigImgDragging = true;
        })
        .onActionUpdate((ev: GestureEvent) => {
          if (!this.bigImgDragging || this.bigImgClosing || this.bigImgSwiping) {
            return;
          }
          const dy: number = Math.max(0, ev.offsetY);
          const dx: number = ev.offsetX * 0.65;
          const prog: number = Math.min(1, dy / 340);
          this.bigImgDragX = dx;
          this.bigImgDragY = dy;
          this.bigImgDragScale = Math.max(0.68, 1 - prog * 0.28);
          this.bigImgBgOpacity = Math.max(0.18, 1 - prog * 0.82);
          this.bigImgChromeOpacity = Math.max(0, 1 - prog * 2.5);
        })
        .onActionEnd((ev: GestureEvent) => {
          if (!this.bigImgDragging || this.bigImgClosing) {
            return;
          }
          this.bigImgDragging = false;
          this.bigImgLastDragEndAt = Date.now();
          if (ev.offsetY > 92 || ev.velocityY > 620) {
            this.closeBigImg();
          } else {
            try {
              this.getUIContext().animateTo(Motion.flagshipFollow(), () => {
                this.bigImgDragX = 0;
                this.bigImgDragY = 0;
                this.bigImgDragScale = 1;
                this.bigImgBgOpacity = 1;
                this.bigImgChromeOpacity = 1;
              });
            } catch (_e) {
              this.bigImgDragX = 0;
              this.bigImgDragY = 0;
              this.bigImgDragScale = 1;
              this.bigImgBgOpacity = 1;
              this.bigImgChromeOpacity = 1;
            }
          }
        })
        .onActionCancel(() => {
          if (!this.bigImgDragging || this.bigImgClosing) {
            return;
          }
          this.bigImgDragging = false;
          this.bigImgLastDragEndAt = Date.now();
          this.bigImgDragX = 0;
          this.bigImgDragY = 0;
          this.bigImgDragScale = 1;
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
        })
    )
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
    } else if (name === 'settings_dafeiyu') {
      SettingsDafeiyuPage()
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
      .customNavContentTransition((from: NavContentInfo, to: NavContentInfo, operation: NavigationOperation): NavigationAnimatedTransition | undefined => {
        if (!HeroTransition.isEnabled()) {
          return undefined;
        }
        if (from.mode === NavDestinationMode.DIALOG || to.mode === NavDestinationMode.DIALOG) {
          return undefined;
        }
        if (operation === NavigationOperation.PUSH && to.name === 'player') {
          const handler: HeroPlayerHandler | undefined = HeroTransition.getPlayerHandler(to.navDestinationId);
          if (handler !== undefined && handler.canPush()) {
            const anim: NavigationAnimatedTransition = {
              timeout: 700,
              transition: (proxy: NavigationTransitionProxy) => {
                handler.runPush(proxy);
              },
              onTransitionEnd: (_ok: boolean) => {
                handler.onPushEnded();
              }
            };
            return anim;
          }
          return undefined;
        }
        if (operation === NavigationOperation.POP && from.name === 'player') {
          const handler: HeroPlayerHandler | undefined = HeroTransition.getPlayerHandler(from.navDestinationId);
          if (handler !== undefined && handler.canPop()) {
            const anim: NavigationAnimatedTransition = {
              timeout: 700,
              transition: (proxy: NavigationTransitionProxy) => {
                handler.runPop(proxy);
              },
              onTransitionEnd: (_ok: boolean) => {
                handler.onPopEnded();
              }
            };
            return anim;
          }
          return undefined;
        }
        if (operation === NavigationOperation.PUSH && to.name === 'search') {
          const handler: HeroPlayerHandler | undefined = HeroTransition.getSearchHandler(to.navDestinationId);
          if (handler !== undefined && handler.canPush()) {
            const anim: NavigationAnimatedTransition = {
              timeout: 700,
              transition: (proxy: NavigationTransitionProxy) => {
                handler.runPush(proxy);
              },
              onTransitionEnd: (_ok: boolean) => {
                handler.onPushEnded();
              }
            };
            return anim;
          }
          return undefined;
        }
        if (operation === NavigationOperation.POP && from.name === 'search') {
          const handler: HeroPlayerHandler | undefined = HeroTransition.getSearchHandler(from.navDestinationId);
          if (handler !== undefined && handler.canPop()) {
            const anim: NavigationAnimatedTransition = {
              timeout: 700,
              transition: (proxy: NavigationTransitionProxy) => {
                handler.runPop(proxy);
              },
              onTransitionEnd: (_ok: boolean) => {
                handler.onPopEnded();
              }
            };
            return anim;
          }
          return undefined;
        }
        return undefined;
      })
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
          HeroTransition.clearPendingPlayerSource();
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

      // 独立 0x0 锚点挂载全屏模态大图查看器（覆盖半模态评论抽屉，支持一镜到底与默认平滑淡入双态 + SaveButton 保存原图）
      Row()
        .width(0)
        .height(0)
        .bindContentCover($$this.bigImgOpen, this.bigImgViewerCover(), {
          modalTransition: ModalTransition.NONE,
          backgroundColor: Color.Transparent,
          onWillDismiss: (action: DismissContentCoverAction) => {
            if (this.bigImgClosing) {
              this.finalizeBigImgClosed(this.bigImgAnimSeq);
              action.dismiss();
              return;
            }
            this.closeBigImg();
          },
          onDisappear: () => {
            if (!this.bigImgClosing && this.bigImg === '') {
              this.bigImgOpen = false;
              this.viewerImgUrl = '';
              this.bigImgUrls = [];
              this.bigImgIndex = 0;
              this.bigImgDisplayIndex = 0;
              this.bigImgHeroStage = false;
              this.bigImgSwiperVisible = false;
              this.bigImgSource = null;
              this.bigImgNatSizes.clear();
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
