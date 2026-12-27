import { ArrayDataSource } from '../../common/ArrayDataSource';
import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  resolveRegionGlassActive
} from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { PlayerPlaylistKind, VideoCardItem } from '../../common/Types';
import { CoverWatchProgressOverlay, WatchProgressInlineTag } from '../../common/WatchProgressBar';
import { Toast } from '../../common/Toast';
import { BiliVideoApi, WatchLaterActionResult } from '../../core/api/BiliVideoApi';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import {
  buildEpisodeLocateSig,
  EPISODE_SMOOTH_SCROLL_MAX_DISTANCE,
  resolveEpisodeDisplayIndex,
  resolveEpisodeInitialIndex,
  shouldRelocateEpisodeOnExtentChange,
  shouldRetryEpisodeLocateAfterSettle,
  shouldScrollToEpisodeLocate,
  shouldUseSmoothEpisodeScroll
} from './PlayerEpisodeLocateHelpers';
import { loopModeLabel } from './PlayerModels';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import {
  buildStablePlaylistEntries,
  formatPlaylistProgressText,
  PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP,
  PLAYER_PLAYLIST_BAR_HEIGHT_VP,
  PlayerPlaylistEntry,
  playlistItemIdentityKey,
  resolvePlaylistDisplayTitle,
  resolvePlaylistKindBadge,
  shouldShowPlaylistKindBadge
} from './PlayerPlaylistRules';

/**
 * 播放页简介区底部悬浮外部播放列表入口条（稍后再看 / 收藏夹 / 合集 / 离线缓存）：
 * - 视觉对齐悬浮玻璃长条：左侧列表播放图标 + 列表名与当前序号 + 右侧展开上箭头；
 * - 沉浸光感下经独立紧凑 Tabs(BarPosition.End) 激活 API 26 原生 ImmersiveMaterial，
 *   非沉浸/流畅档或浅暗主题均自动切换高对比毛玻璃或实色卡片，确保文字与图标清晰可读。
 */
@Component
export struct PlayerPlaylistFloatingBar {
  @Prop playlistTitle: string = '';
  @Prop playlistKind: PlayerPlaylistKind = 'custom';
  @Prop activeIdx: number = -1;
  @Prop totalCount: number = 0;
  @Prop immersive: boolean = false;
  @Prop compactPad: boolean = false;
  @Prop bottomInset: number = 0;

  onOpenPlaylist: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('accentRev') accentRev: number = 0;

  private isFallbackBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private useNativeBarGlass(): boolean {
    return this.immersive && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private resolvedTitle(): string {
    return resolvePlaylistDisplayTitle(this.playlistTitle, this.playlistKind);
  }

  private resolvedProgress(): string {
    return formatPlaylistProgressText(this.activeIdx, this.totalCount);
  }

  private horizPad(): number {
    return this.compactPad ? 10 : Tokens.pagePad;
  }

  private barFgColor(inNativeScope: boolean): ResourceColor {
    if (inNativeScope) {
      return Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
    }
    return this.pal.fg;
  }

  private barSubFgColor(inNativeScope: boolean): ResourceColor {
    if (inNativeScope) {
      return Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
    }
    return this.pal.dim;
  }

  private barIconColor(inNativeScope: boolean): ResourceColor {
    if (inNativeScope) {
      return Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
    }
    return this.pal.fg;
  }

  private barSubIconColor(inNativeScope: boolean): ResourceColor {
    if (inNativeScope) {
      return Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
    }
    return this.pal.dim;
  }

  @Builder
  private playlistBarInner(inNativeScope: boolean) {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        SymbolGlyph($r('sys.symbol.list_bullet'))
          .fontSize(18)
          .maxFontScale(1.15)
          .fontColor([this.barIconColor(inNativeScope)])
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(8.5)
          .maxFontScale(1.1)
          .fontColor([this.pal.accent])
          .translate({ x: 2, y: 1 })
      }
      .width(22)
      .height(20)
      .flexShrink(0)

      Text(this.resolvedTitle())
        .fontSize(Tokens.fsBody)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.barFgColor(inNativeScope))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })

      if (this.resolvedProgress() !== '') {
        Text(this.resolvedProgress())
          .fontSize(11.5)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(inNativeScope ? this.barSubFgColor(true) : this.pal.accent)
          .maxLines(1)
          .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(inNativeScope
            ? (this.themeDark ? '#24FFFFFF' : '#14000000')
            : this.pal.accentSoft)
          .flexShrink(0)
      }

      SymbolGlyph($r('sys.symbol.chevron_up'))
        .fontSize(16)
        .maxFontScale(1.15)
        .fontColor([this.barSubIconColor(inNativeScope)])
        .flexShrink(0)
    }
    .id('player_playlist_floating_bar')
    .accessibilityText(this.resolvedTitle() + ' 播放列表，' + this.resolvedProgress() + '，点击展开')
    .width('100%')
    .height(PLAYER_PLAYLIST_BAR_HEIGHT_VP)
    .padding({ left: 14, right: 14 })
    .borderRadius(16)
    .backgroundColor(inNativeScope
      ? Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality)
      : (this.isFallbackBarGlassOn() ? Color.Transparent : this.pal.surface))
    .backgroundEffect(inNativeScope
      ? Mat.floatingEffect(this.hdsOn, true, true, this.themeDark, this.materialQuality, this.glassStrength)
      : Mat.glassEffect(this.isFallbackBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .border(inNativeScope
      ? Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength)
      : Mat.glassRimBorder(this.isFallbackBarGlassOn(), this.themeDark, this.glassStrength))
    .shadow(inNativeScope
      ? Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality)
      : Mat.glassFloatShadow(this.isFallbackBarGlassOn(), this.themeDark))
    .systemMaterial(inNativeScope
      ? Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier)
      : Mat.empty())
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      Haptics.tap();
      this.onOpenPlaylist();
    })
  }

  @Builder
  private playlistBarTabBar() {
    Row() {
      this.playlistBarInner(true)
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.horizPad(),
      right: this.horizPad(),
      top: 10,
      bottom: 10
    })
    .alignItems(VerticalAlign.Center)
    .clip(false)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    if (this.totalCount > 0) {
      if (this.useNativeBarGlass()) {
        Tabs({ barPosition: BarPosition.End }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.playlistBarTabBar())
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .barWidth('100%')
        .barHeight('100%')
        .divider(null)
        .width('100%')
        .height(PLAYER_PLAYLIST_BAR_HEIGHT_VP + 20)
        .clip(false)
        .backgroundColor(Color.Transparent)
        .margin({ bottom: Math.max(0, this.bottomInset + PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP - 10) })
        .hitTestBehavior(HitTestMode.Transparent)
      } else {
        Row() {
          this.playlistBarInner(false)
        }
        .width('100%')
        .padding({ left: this.horizPad(), right: this.horizPad() })
        .margin({ bottom: this.bottomInset + PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP })
        .hitTestBehavior(HitTestMode.Transparent)
      }
    }
  }
}

/**
 * 播放页外部播放列表抽屉视图（稍后再看 / 收藏夹 / UP 合集 / 离线缓存 / 听单续看）：
 * - 零拷贝共享 PlayerPanelDataStore.playlistItems + LazyForEach 增量差分渲染；
 * - 打开时自动定位当前播放条目，支持正序/倒序切换、连播模式轮切、点击即播与稍后再看单条移出。
 */
@Component
export struct PlayerPlaylistSheetView {
  @Prop playlistTitle: string = '';
  @Prop playlistKind: PlayerPlaylistKind = 'custom';
  @Prop @Watch('onSourceChange') playlistDataRev: number = 0;
  @Prop @Watch('onSourceChange') activeIdx: number = -1;
  @Prop @Watch('onSourceChange') currentBvid: string = '';
  @Prop @Watch('onSourceChange') currentCid: number = 0;
  @Prop playLoopMode: string = 'list';
  @Prop @Watch('onSortChange') reverseOrder: boolean = false;
  @Prop hasMultiParts: boolean = false;
  @Prop hasSeasonEpisodes: boolean = false;
  @Prop partsCount: number = 0;
  @Prop seasonCount: number = 0;
  @Prop removingRev: number = 0;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  isItemRemovingFn: (item: VideoCardItem) => boolean = () => false;

  onClose: () => void = () => {};
  onSelectItem: (item: VideoCardItem, origIdx: number) => void = () => {};
  onRemoveItem: (item: VideoCardItem, origIdx: number) => void = () => {};
  onCycleLoopMode: () => void = () => {};
  onToggleReverse: () => void = () => {};
  onOpenVideoEpisodes: (kind: string) => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;

  private listScroller: ListScroller = new ListScroller();
  private listSource: ArrayDataSource<PlayerPlaylistEntry> = new ArrayDataSource<PlayerPlaylistEntry>();
  private lastEntries: PlayerPlaylistEntry[] = [];
  private disposed: boolean = false;
  private listReady: boolean = false;
  private visibleStart: number = -1;
  private visibleEnd: number = -1;
  private lastListHeightVp: number = 0;
  private lastLocatedSig: string = '';
  private locateTimer: number = -1;
  private verifyTimer: number = -1;
  private sortResetTimer: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    this.syncEntries();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearTimers();
    this.listReady = false;
    this.visibleStart = -1;
    this.visibleEnd = -1;
    this.lastListHeightVp = 0;
    this.lastLocatedSig = '';
  }

  private clearLocateTimer(): void {
    if (this.locateTimer >= 0) {
      clearTimeout(this.locateTimer);
      this.locateTimer = -1;
    }
  }

  private clearVerifyTimer(): void {
    if (this.verifyTimer >= 0) {
      clearTimeout(this.verifyTimer);
      this.verifyTimer = -1;
    }
  }

  private clearSortResetTimer(): void {
    if (this.sortResetTimer >= 0) {
      clearTimeout(this.sortResetTimer);
      this.sortResetTimer = -1;
    }
  }

  private clearTimers(): void {
    this.clearLocateTimer();
    this.clearVerifyTimer();
    this.clearSortResetTimer();
  }

  private sheetItems(): VideoCardItem[] {
    return this.playlistDataRev >= 0 ? this.panelData.playlistItems : this.panelData.playlistItems;
  }

  private onSourceChange(): void {
    this.syncEntries();
    this.scheduleLocate(true);
  }

  private onSortChange(): void {
    this.syncEntries();
    const total: number = this.sheetItems().length;
    const displayIdx: number = this.activeIdx >= 0
      ? resolveEpisodeDisplayIndex(this.activeIdx, total, this.reverseOrder)
      : -1;
    this.lastLocatedSig = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.playlistDataRev,
      displayIdx,
      total
    );
    this.clearSortResetTimer();
    this.sortResetTimer = setTimeout(() => {
      this.sortResetTimer = -1;
      if (this.disposed || !this.listReady) {
        return;
      }
      try {
        this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
      } catch (_e) {
      }
    }, 16);
  }

  private syncEntries(): void {
    const items: VideoCardItem[] = this.sheetItems();
    const next: PlayerPlaylistEntry[] = buildStablePlaylistEntries(
      this.lastEntries,
      items,
      this.activeIdx,
      this.reverseOrder
    );
    this.lastEntries = next;
    this.listSource.sync(
      next,
      (e: PlayerPlaylistEntry): string => e.stableId,
      (a: PlayerPlaylistEntry, b: PlayerPlaylistEntry): boolean => a === b
    );
  }

  private initialListIndex(): number {
    const total: number = this.sheetItems().length;
    if (this.activeIdx < 0 || total <= 0) {
      return 0;
    }
    return resolveEpisodeInitialIndex(this.activeIdx, total, this.reverseOrder, 1);
  }

  private scheduleLocate(smooth: boolean, forceRelocate: boolean = false): void {
    this.clearLocateTimer();
    this.locateTimer = setTimeout(() => {
      this.locateTimer = -1;
      if (!this.disposed) {
        this.locateActive(smooth, forceRelocate);
      }
    }, 16);
  }

  private locateActive(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.disposed || !this.listReady || this.activeIdx < 0) {
      return;
    }
    const total: number = this.sheetItems().length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.activeIdx, total, this.reverseOrder);
    const sig: string = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.playlistDataRev,
      displayIdx,
      total
    );
    if (!forceRelocate && !shouldScrollToEpisodeLocate(sig, this.lastLocatedSig, displayIdx, total)) {
      this.lastLocatedSig = sig;
      return;
    }
    if (displayIdx < 0 || displayIdx >= total) {
      return;
    }
    const useSmooth: boolean = shouldUseSmoothEpisodeScroll(
      displayIdx,
      this.visibleStart,
      this.visibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    try {
      this.listScroller.scrollToIndex(displayIdx, useSmooth, ScrollAlign.CENTER);
      this.lastLocatedSig = sig;
      this.scheduleLocateVerify(displayIdx, total, sig);
    } catch (_e) {
    }
  }

  private scheduleLocateVerify(displayIdx: number, total: number, sig: string): void {
    this.clearVerifyTimer();
    this.verifyTimer = setTimeout(() => {
      this.verifyTimer = -1;
      if (this.disposed || !this.listReady || this.lastLocatedSig !== sig) {
        return;
      }
      if (shouldRetryEpisodeLocateAfterSettle(displayIdx, total, this.visibleStart, this.visibleEnd)) {
        try {
          this.listScroller.scrollToIndex(displayIdx, false, ScrollAlign.CENTER);
        } catch (_e) {
        }
      }
    }, 110);
  }

  private headerSubtitle(): string {
    const total: number = this.sheetItems().length;
    const progress: string = this.activeIdx >= 0 && this.activeIdx < total
      ? ('当前第 ' + String(this.activeIdx + 1) + ' / ' + String(total) + ' 个')
      : ('共 ' + String(total) + ' 个视频');
    return progress + ' · ' + loopModeLabel(this.playLoopMode);
  }

  private loopIcon(): Resource {
    if (this.playLoopMode === 'single') {
      return $r('sys.symbol.repeat_1');
    }
    if (this.playLoopMode === 'list_loop') {
      return $r('sys.symbol.repeat');
    }
    if (this.playLoopMode === 'reverse') {
      return $r('sys.symbol.text_and_arrow_up');
    }
    if (this.playLoopMode === 'random') {
      return $r('sys.symbol.shuffle');
    }
    if (this.playLoopMode === 'pause') {
      return $r('sys.symbol.pause_circle');
    }
    return $r('sys.symbol.order_play');
  }

  private isRemovablePlaylist(): boolean {
    return this.playlistKind === 'watch_later';
  }

  build() {
    Column({ space: 10 }) {
      // 顶栏：分类徽标 + 标题 + 连播模式 / 倒序 / 关闭
      Row({ space: 8 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            if (shouldShowPlaylistKindBadge(this.playlistTitle, this.playlistKind)) {
              Text(resolvePlaylistKindBadge(this.playlistKind))
                .fontSize(10.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(5)
                .backgroundColor(this.pal.accent)
                .flexShrink(0)
            } else {
              Stack({ alignContent: Alignment.BottomEnd }) {
                SymbolGlyph($r('sys.symbol.list_bullet'))
                  .fontSize(17)
                  .fontColor([this.pal.fg])
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(8)
                  .fontColor([this.pal.accent])
                  .translate({ x: 2, y: 1 })
              }
              .width(20)
              .height(18)
              .flexShrink(0)
            }
            Text(resolvePlaylistDisplayTitle(this.playlistTitle, this.playlistKind))
              .id('player_playlist_sheet_title')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.headerSubtitle())
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        // 连播模式切换胶囊
        Row({ space: 4 }) {
          SymbolGlyph(this.loopIcon())
            .fontSize(12.5)
            .fontColor([this.playLoopMode === 'pause' ? this.pal.dim : this.pal.accent])
          Text(loopModeLabel(this.playLoopMode))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.playLoopMode === 'pause' ? this.pal.dim : this.pal.accent)
            .maxLines(1)
        }
        .id('player_playlist_sheet_loop_btn')
        .accessibilityText('切换连播模式，当前' + loopModeLabel(this.playLoopMode))
        .height(30)
        .padding({ left: 9, right: 10 })
        .borderRadius(15)
        .backgroundColor(this.playLoopMode === 'pause' ? this.pal.surface2 : this.pal.accentSoft)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          this.onCycleLoopMode();
        })

        // 正序 / 倒序切换胶囊
        if (this.sheetItems().length > 1) {
          Row({ space: 3 }) {
            SymbolGlyph(this.reverseOrder
              ? $r('sys.symbol.text_and_arrow_up')
              : $r('sys.symbol.text_and_arrow_down'))
              .fontSize(12.5)
              .fontColor([this.reverseOrder ? this.pal.accent : this.pal.fg])
            Text(this.reverseOrder ? '倒序' : '正序')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.reverseOrder ? this.pal.accent : this.pal.fg)
              .maxLines(1)
          }
          .id('player_playlist_sheet_sort_btn')
          .accessibilityText(this.reverseOrder ? '当前倒序展示，点击切换正序' : '当前正序展示，点击切换倒序')
          .height(30)
          .padding({ left: 9, right: 10 })
          .borderRadius(15)
          .backgroundColor(this.reverseOrder ? this.pal.accentSoft : this.pal.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            this.onToggleReverse();
          })
        }

        // 关闭圆钮
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.pal.dim])
        }
        .id('player_playlist_sheet_close_btn')
        .accessibilityText('关闭播放列表')
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 2 })
      .alignItems(VerticalAlign.Center)

      // 当当前视频本身同时拥有分 P / 所属合集时，提供快捷直达入口（尤其方便全屏抽屉内一键切换）
      if (this.hasMultiParts || this.hasSeasonEpisodes) {
        Row({ space: 8 }) {
          Text('当前视频选集')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .flexShrink(0)
          if (this.hasMultiParts) {
            Text('视频分P (' + String(this.partsCount) + ')')
              .id('player_playlist_sheet_jump_parts')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tick();
                this.onOpenVideoEpisodes('parts');
              })
          }
          if (this.hasSeasonEpisodes) {
            Text('所属合集 (' + String(this.seasonCount) + ')')
              .id('player_playlist_sheet_jump_season')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tick();
                this.onOpenVideoEpisodes('season');
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
        .alignItems(VerticalAlign.Center)
      }

      if (this.sheetItems().length === 0) {
        Column({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.list_bullet'))
            .fontSize(28)
            .fontColor([this.pal.dim2])
          Text('播放列表为空')
            .fontSize(Tokens.fsBody)
            .fontColor(this.pal.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 8, initialIndex: this.initialListIndex(), scroller: this.listScroller }) {
          LazyForEach(this.listSource, (entry: PlayerPlaylistEntry) => {
            ListItem() {
              Row({ space: 10 }) {
                // 封面缩略图 + 序号 + 时长 + 观看进度条
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (entry.item.cover !== '') {
                    Image(entry.item.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(this.pal.surface)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(22)
                        .fontColor([this.pal.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(this.pal.surface)
                  }

                  if (entry.item.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (entry.item.duration > 0) {
                    Row()
                      .width('100%')
                      .height(22)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(entry.item.duration))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 5 })
                      .hitTestBehavior(HitTestMode.None)
                  }

                  CoverWatchProgressOverlay({
                    bvid: entry.item.bvid,
                    cid: entry.item.cid,
                    durationSec: entry.item.duration,
                    epId: entry.item.epId ?? 0,
                    barHeight: 3.5,
                    bottomRadius: Tokens.rSm
                  })
                    .position({ left: 0, bottom: 0 })

                  Text(String(entry.origIdx + 1))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(entry.active ? this.pal.accentInk : '#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor(entry.active ? this.pal.accent : '#99000000')
                    .position({ x: 4, y: 4 })
                    .hitTestBehavior(HitTestMode.None)

                  if (ChargeContentLabel.isCardChargeOnly(entry.item)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ right: 4, top: 4 })
                  }
                }
                .width(104)
                .height(62)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .backgroundColor(this.pal.surface)
                .flexShrink(0)

                // 标题 + UP 主 / 播放中徽标 + 进度标签
                Column({ space: 4 }) {
                  Text(entry.item.title)
                    .fontSize(Tokens.fsBody)
                    .lineHeight(18.5)
                    .fontWeight(entry.active ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(entry.active ? this.pal.accent : this.pal.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  Row({ space: 6 }) {
                    if (entry.active) {
                      Text('播放中')
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.accent)
                        .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
                        .flexShrink(0)
                    }
                    if (entry.item.ownerName !== '') {
                      Text(entry.item.ownerName)
                        .fontSize(11)
                        .fontColor(this.pal.dim2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                        .constraintSize({ minWidth: 0 })
                    } else if (entry.item.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(11)
                          .fontColor([this.pal.dim2])
                        Text(Format.count(entry.item.viewCount))
                          .fontSize(11)
                          .fontColor(this.pal.dim2)
                      }
                      .alignItems(VerticalAlign.Center)
                      .layoutWeight(1)
                    } else {
                      Blank()
                    }
                    WatchProgressInlineTag({
                      bvid: entry.item.bvid,
                      cid: entry.item.cid,
                      durationSec: entry.item.duration,
                      epId: entry.item.epId ?? 0
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .height(62)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)

                // 稍后再看列表支持原地移出单条
                if (this.isRemovablePlaylist()) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.removingRev >= 0 && this.isItemRemovingFn(entry.item)) {
                      LoadingProgress()
                        .width(14)
                        .height(14)
                        .color(this.pal.dim)
                    } else {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(14.5)
                        .fontColor([this.pal.dim2])
                    }
                  }
                  .id('player_playlist_sheet_remove_' + String(entry.origIdx))
                  .accessibilityText('从稍后再看移出 ' + entry.item.title)
                  .width(30)
                  .height(30)
                  .borderRadius(15)
                  .backgroundColor(this.pal.surface)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                  .onClick(() => {
                    this.onRemoveItem(entry.item, entry.origIdx);
                  })
                }
              }
              .id('player_playlist_sheet_item_' + String(entry.origIdx))
              .width('100%')
              .padding({ left: 8, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(entry.active ? this.pal.accentTintCard : this.pal.surface2)
              .border({ width: entry.active ? 1 : 0, color: this.pal.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onTouch((ev: TouchEvent) => {
                if (ev.type === TouchType.Down && !entry.active && entry.item.preferOffline !== true &&
                  entry.item.bvid !== '') {
                  PlayPreloadCache.warmVideo(entry.item.bvid, entry.item.cid);
                }
              })
              .onClick(() => {
                this.onSelectItem(entry.item, entry.origIdx);
              })
            }
          }, (entry: PlayerPlaylistEntry) => entry.key)
        }
        .id('player_playlist_sheet_list')
        .cachedCount(6)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: Math.max(20, this.bottomInset + 16) })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onScrollIndex((start: number, end: number) => {
          this.visibleStart = start;
          this.visibleEnd = end;
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.clearVerifyTimer();
          }
        })
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = Number(newArea.height);
          if (Number.isFinite(h) && h > 0) {
            const prevH: number = this.lastListHeightVp;
            this.lastListHeightVp = h;
            const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.sheetItems().length);
            this.listReady = true;
            if (resized) {
              this.scheduleLocate(false, true);
            } else {
              this.locateActive(false);
            }
          } else {
            this.listReady = false;
          }
        })
        .onDisAppear(() => {
          this.clearVerifyTimer();
          this.listReady = false;
          this.visibleStart = -1;
          this.visibleEnd = -1;
          this.lastListHeightVp = 0;
          this.lastLocatedSig = '';
        })
      }
    }
    .id('player_playlist_sheet_root')
    .width('100%')
    .height('100%')
  }
}

/**
 * 播放页外部播放列表抽屉宿主（封装 bindSheet、倒序状态与内部 @Builder，零新增 PlayerPage @Builder）。
 */
@Component
export struct PlayerPlaylistSheetHost {
  @Link open: boolean;
  @Prop playlistTitle: string = '';
  @Prop playlistKind: PlayerPlaylistKind = 'custom';
  @Prop playlistDataRev: number = 0;
  @Prop activeIdx: number = -1;
  @Prop currentBvid: string = '';
  @Prop currentCid: number = 0;
  @Prop playLoopMode: string = 'list';
  @Prop hasMultiParts: boolean = false;
  @Prop hasSeasonEpisodes: boolean = false;
  @Prop partsCount: number = 0;
  @Prop seasonCount: number = 0;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  buildSheetOpts: (open: boolean) => SheetOptions = () => ({});

  onClose: () => void = () => {};
  onSelectItem: (item: VideoCardItem, origIdx: number) => void = () => {};
  onWatchLaterItemRemoved: (item: VideoCardItem) => void = () => {};
  onCycleLoopMode: () => void = () => {};
  onOpenVideoEpisodes: (kind: string) => void = () => {};

  @State private reverseOrder: boolean = false;
  @State private removingRev: number = 0;
  private removingKeys: Set<string> = new Set<string>();
  private hostDisposed: boolean = false;

  aboutToAppear(): void {
    this.hostDisposed = false;
  }

  aboutToDisappear(): void {
    this.hostDisposed = true;
    this.removingKeys.clear();
  }

  private handleRemoveWatchLaterItem(item: VideoCardItem): void {
    if (this.playlistKind !== 'watch_later') {
      return;
    }
    const key: string = playlistItemIdentityKey(item);
    if (key === '' || this.removingKeys.has(key)) {
      return;
    }
    this.removingKeys.add(key);
    this.removingRev += 1;
    void BiliVideoApi.removeWatchLaterDetailed(item.bvid, item.aid).then((res: WatchLaterActionResult) => {
      this.removingKeys.delete(key);
      if (this.hostDisposed) {
        return;
      }
      this.removingRev += 1;
      if (res.ok) {
        Haptics.soft();
        this.onWatchLaterItemRemoved(item);
        Toast.ok('已移出稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err(res.message !== '' ? res.message : '移出稍后再看失败');
      }
    }).catch(() => {
      this.removingKeys.delete(key);
      if (!this.hostDisposed) {
        this.removingRev += 1;
        Toast.err('移出稍后再看失败');
      }
    });
  }

  @Builder
  private sheetBody() {
    PlayerPlaylistSheetView({
      playlistTitle: this.playlistTitle,
      playlistKind: this.playlistKind,
      playlistDataRev: this.playlistDataRev,
      activeIdx: this.activeIdx,
      currentBvid: this.currentBvid,
      currentCid: this.currentCid,
      playLoopMode: this.playLoopMode,
      reverseOrder: this.reverseOrder,
      hasMultiParts: this.hasMultiParts,
      hasSeasonEpisodes: this.hasSeasonEpisodes,
      partsCount: this.partsCount,
      seasonCount: this.seasonCount,
      removingRev: this.removingRev,
      bottomInset: this.bottomInset,
      panelData: this.panelData,
      isItemRemovingFn: (item: VideoCardItem): boolean => this.removingKeys.has(playlistItemIdentityKey(item)),
      onClose: this.onClose,
      onSelectItem: this.onSelectItem,
      onRemoveItem: (item: VideoCardItem) => {
        this.handleRemoveWatchLaterItem(item);
      },
      onCycleLoopMode: this.onCycleLoopMode,
      onToggleReverse: () => {
        this.reverseOrder = !this.reverseOrder;
      },
      onOpenVideoEpisodes: this.onOpenVideoEpisodes
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts(this.open))
  }
}