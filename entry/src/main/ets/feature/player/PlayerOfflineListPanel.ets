import { ArrayDataSource } from '../../common/ArrayDataSource';
import { TopGradientBlurBackdrop } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  normalizeTopBarMaskStyle
} from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { OfflineCacheFolder, OfflineCacheItem, VideoCardItem } from '../../common/Types';
import { CoverWatchProgressOverlay, WatchProgressInlineTag } from '../../common/WatchProgressBar';
import {
  buildEpisodeLocateSig,
  EPISODE_SMOOTH_SCROLL_MAX_DISTANCE,
  resolveEpisodeDisplayIndex,
  shouldRelocateEpisodeOnExtentChange,
  shouldRetryEpisodeLocateAfterSettle,
  shouldScrollToEpisodeLocate,
  shouldUseSmoothEpisodeScroll
} from './PlayerEpisodeLocateHelpers';
import { isContinuousPlayerInfoBox, PLAYER_INFO_BOX_STYLE_DEFAULT } from './PlayerInfoBoxStylePolicy';
import { loopModeLabel } from './PlayerModels';
import {
  buildStableOfflineExpandedEntries,
  computeOfflineCachesTotalBytes,
  formatOfflineListCountBadge,
  OfflineExpandedListEntry,
  resolveActiveOfflineCacheIndex,
  resolveOfflineListColumns,
  resolveOfflineListContentTopPadVp,
  resolveOfflineListHeaderHeightVp
} from './PlayerOfflineListPolicy';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import { resolvePlayerPanelTopMaskSpec } from './PlayerPanelHeader';

/**
 * 播放页下方「全部离线视频列表」展开面板组件（独立模块化，严禁回写膨胀 PlayerPage.ets）：
 * - 对齐官方 / PiliPlus 离线播放体验：直接展示本机全部离线缓存视频，点击任意条目即时切换，无需弹层；
 * - 完整适配 HDS 沉浸光感悬浮顶栏与经典实色顶栏、浅色/深色/OLED 纯黑、圆角卡片/官方接续式、
 *   以及手机竖屏 / 平板宽屏左右分栏 / 折叠屏展开态双列网格；
 * - 顶栏提供连播模式轮切、正序/倒序切换与「更多（三点菜单）」直达入口，方便用户随时切入视频详情页。
 */
@Component
export struct PlayerOfflineListPanel {
  @Prop @Watch('onSourceChange') offlineCachesRev: number = 0;
  @Prop @Watch('onSourceChange') currentBvid: string = '';
  @Prop @Watch('onSourceChange') currentCid: number = 0;
  @Prop @Watch('onSourceChange') currentEpId: number = 0;
  @Prop @Watch('onSourceChange') activeLocalFilePath: string = '';
  @Prop playLoopMode: string = 'list';
  @Prop immersive: boolean = false;
  @Prop wideSplit: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop panelWinW: number = 390;
  @Prop topInset: number = 0;
  @Prop headerTopPad: number = 8;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();

  onSelectItem: (card: VideoCardItem, origIdx: number) => void = () => {};
  onCycleLoopMode: () => void = () => {};
  onOpenMoreOptions: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: string = 'glass';
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;

  @State private reverseOrder: boolean = false;
  @State private totalCount: number = 0;
  @State private activeIdx: number = -1;
  @State private totalBytes: number = 0;

  private listScroller: ListScroller = new ListScroller();
  private listSource: ArrayDataSource<OfflineExpandedListEntry> = new ArrayDataSource<OfflineExpandedListEntry>();
  private lastEntries: OfflineExpandedListEntry[] = [];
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

  private currentCaches(): OfflineCacheItem[] {
    return this.offlineCachesRev >= 0 ? this.panelData.offlineCaches : this.panelData.offlineCaches;
  }

  private currentFolders(): OfflineCacheFolder[] {
    return this.offlineCachesRev >= 0 ? this.panelData.offlineCacheFolders : this.panelData.offlineCacheFolders;
  }

  private onSourceChange(): void {
    this.syncEntries();
    this.scheduleLocate(true);
  }

  private toggleReverseOrder(): void {
    Haptics.tick();
    this.reverseOrder = !this.reverseOrder;
    this.syncEntries();
    const total: number = this.totalCount;
    const displayIdx: number = this.activeIdx >= 0
      ? resolveEpisodeDisplayIndex(this.activeIdx, total, this.reverseOrder)
      : -1;
    this.lastLocatedSig = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.offlineCachesRev,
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
        this.listScroller.scrollToItemInGroup(0, 0, false, ScrollAlign.START);
      } catch (_e) {
      }
    }, 16);
  }

  private syncEntries(): void {
    const caches: OfflineCacheItem[] = this.currentCaches();
    const folders: OfflineCacheFolder[] = this.currentFolders();
    const nextActiveIdx: number = resolveActiveOfflineCacheIndex(
      caches,
      this.currentBvid,
      this.currentCid,
      this.currentEpId,
      this.activeLocalFilePath
    );
    this.totalCount = caches.length;
    this.activeIdx = nextActiveIdx;
    this.totalBytes = computeOfflineCachesTotalBytes(caches);

    const next: OfflineExpandedListEntry[] = buildStableOfflineExpandedEntries(
      this.lastEntries,
      caches,
      folders,
      nextActiveIdx,
      this.reverseOrder
    );
    this.lastEntries = next;
    this.listSource.sync(
      next,
      (e: OfflineExpandedListEntry): string => e.stableId,
      (a: OfflineExpandedListEntry, b: OfflineExpandedListEntry): boolean => a === b
    );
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
    if (this.disposed || !this.listReady || this.activeIdx < 0 || this.totalCount <= 0) {
      return;
    }
    const displayIdx: number = resolveEpisodeDisplayIndex(this.activeIdx, this.totalCount, this.reverseOrder);
    const sig: string = buildEpisodeLocateSig(
      this.currentBvid,
      this.currentCid,
      this.offlineCachesRev,
      displayIdx,
      this.totalCount
    );
    if (!forceRelocate && !shouldScrollToEpisodeLocate(sig, this.lastLocatedSig, displayIdx, this.totalCount)) {
      this.lastLocatedSig = sig;
      return;
    }
    if (displayIdx < 0 || displayIdx >= this.totalCount) {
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
      this.listScroller.scrollToItemInGroup(0, displayIdx, useSmooth, ScrollAlign.CENTER);
      this.lastLocatedSig = sig;
      this.scheduleLocateVerify(displayIdx, this.totalCount, sig);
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
          this.listScroller.scrollToItemInGroup(0, displayIdx, false, ScrollAlign.CENTER);
        } catch (_e) {
        }
      }
    }, 110);
  }

  private listColumns(): number {
    return resolveOfflineListColumns(this.panelWinW, this.wideSplit);
  }

  private isContinuousStyle(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private isNarrowHeader(): boolean {
    return this.isCompactSplit || this.panelWinW < 360;
  }

  private horizPad(): number {
    return this.isCompactSplit ? 10 : Tokens.pagePad;
  }

  private headerHeightVp(): number {
    return resolveOfflineListHeaderHeightVp(this.headerTopPad);
  }

  private contentTopPadVp(): number {
    return resolveOfflineListContentTopPadVp(this.immersive, this.headerTopPad);
  }

  private hasTopBarMask(): boolean {
    return normalizeTopBarMaskStyle(this.topBarMaskStyle) !== 'none';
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

  private floatingFg(): ResourceColor {
    return Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
  }

  private floatingIcon(): ResourceColor {
    return Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier);
  }

  private headerElId(suffix: string): string {
    return 'player_offline_list_' + suffix;
  }

  private itemSubtitleText(entry: OfflineExpandedListEntry): string {
    const parts: string[] = [];
    if (entry.cache.ownerName !== '') {
      parts.push(entry.cache.ownerName);
    }
    if (entry.cache.qualityLabel !== '') {
      parts.push(entry.cache.qualityLabel);
    }
    if (entry.cache.sizeBytes > 0) {
      parts.push(Format.bytes(entry.cache.sizeBytes));
    }
    if (entry.folderName !== '') {
      parts.push(entry.folderName);
    }
    return parts.join(' · ');
  }

  @Builder
  private floatingHeaderBar() {
    Row({ space: 6 }) {
      // 左侧标题胶囊（全部离线视频 + 序号计数）
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          SymbolGlyph($r('sys.symbol.list_bullet'))
            .fontSize(15.5)
            .maxFontScale(1.15)
            .fontColor([this.floatingIcon()])
          SymbolGlyph($r('sys.symbol.play_fill'))
            .fontSize(7.5)
            .maxFontScale(1.1)
            .fontColor([this.pal.accent])
            .translate({ x: 2, y: 1 })
        }
        .width(19)
        .height(17)
        .flexShrink(0)

        Text(this.isNarrowHeader() ? '离线视频' : '全部离线视频')
          .id(this.headerElId('title'))
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.floatingFg())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })

        if (formatOfflineListCountBadge(this.activeIdx, this.totalCount) !== '') {
          Text(formatOfflineListCountBadge(this.activeIdx, this.totalCount))
            .id(this.headerElId('count'))
            .fontSize(10.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.themeDark ? '#26FFFFFF' : '#14000000')
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .height(36)
      .padding({ left: 11, right: 11 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
      .alignItems(VerticalAlign.Center)
      .flexShrink(1)
      .constraintSize({ minWidth: 0 })

      Blank()

      // 连播模式胶囊
      Row({ space: 4 }) {
        SymbolGlyph(this.loopIcon())
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.playLoopMode === 'pause' ? this.floatingIcon() : this.pal.accent])
        if (!this.isNarrowHeader()) {
          Text(loopModeLabel(this.playLoopMode))
            .fontSize(11.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.playLoopMode === 'pause' ? this.floatingFg() : this.pal.accent)
            .maxLines(1)
        }
      }
      .id(this.headerElId('loop_btn'))
      .accessibilityText('切换连播模式，当前' + loopModeLabel(this.playLoopMode))
      .width(this.isNarrowHeader() ? 36 : undefined)
      .height(36)
      .padding(this.isNarrowHeader() ? { left: 0, right: 0 } : { left: 10, right: 10 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        Haptics.tick();
        this.onCycleLoopMode();
      })

      // 正序 / 倒序胶囊
      if (this.totalCount > 1) {
        Row({ space: 3 }) {
          SymbolGlyph(this.reverseOrder
            ? $r('sys.symbol.text_and_arrow_up')
            : $r('sys.symbol.text_and_arrow_down'))
            .fontSize(13)
            .maxFontScale(1.15)
            .fontColor([this.reverseOrder ? this.pal.accent : this.floatingIcon()])
          if (!this.isNarrowHeader()) {
            Text(this.reverseOrder ? '倒序' : '正序')
              .fontSize(11.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.reverseOrder ? this.pal.accent : this.floatingFg())
              .maxLines(1)
          }
        }
        .id(this.headerElId('sort_btn'))
        .accessibilityText(this.reverseOrder ? '当前倒序展示，点击切换正序' : '当前正序展示，点击切换倒序')
        .width(this.isNarrowHeader() ? 36 : undefined)
        .height(36)
        .padding(this.isNarrowHeader() ? { left: 0, right: 0 } : { left: 10, right: 10 })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
        .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          this.toggleReverseOrder();
        })
      }

      // 三点更多菜单圆钮（直达视频详情页与离线开关）
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
          .fontSize(16)
          .maxFontScale(1.15)
          .fontColor([this.floatingIcon()])
      }
      .id(this.headerElId('more_btn'))
      .accessibilityText('更多选项与视频详情页')
      .width(36)
      .height(36)
      .borderRadius(18)
      .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        Haptics.tap();
        this.onOpenMoreOptions();
      })
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.horizPad(),
      right: this.horizPad(),
      top: this.headerTopPad,
      bottom: 4
    })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private classicHeaderBar() {
    Row({ space: 6 }) {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          SymbolGlyph($r('sys.symbol.list_bullet'))
            .fontSize(16)
            .maxFontScale(1.15)
            .fontColor([this.pal.fg])
          SymbolGlyph($r('sys.symbol.play_fill'))
            .fontSize(8)
            .maxFontScale(1.1)
            .fontColor([this.pal.accent])
            .translate({ x: 2, y: 1 })
        }
        .width(20)
        .height(18)
        .flexShrink(0)

        Text(this.isNarrowHeader() ? '离线视频' : '全部离线视频')
          .id(this.headerElId('title'))
          .fontSize(Tokens.fsBody)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })

        if (formatOfflineListCountBadge(this.activeIdx, this.totalCount) !== '') {
          Text(formatOfflineListCountBadge(this.activeIdx, this.totalCount))
            .id(this.headerElId('count'))
            .fontSize(11)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })

      Row({ space: 6 }) {
        Row({ space: 3.5 }) {
          SymbolGlyph(this.loopIcon())
            .fontSize(12.5)
            .fontColor([this.playLoopMode === 'pause' ? this.pal.dim : this.pal.accent])
          if (!this.isNarrowHeader()) {
            Text(loopModeLabel(this.playLoopMode))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playLoopMode === 'pause' ? this.pal.dim : this.pal.accent)
              .maxLines(1)
          }
        }
        .id(this.headerElId('loop_btn'))
        .accessibilityText('切换连播模式，当前' + loopModeLabel(this.playLoopMode))
        .height(28)
        .padding(this.isNarrowHeader() ? { left: 8, right: 8 } : { left: 9, right: 9 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.playLoopMode === 'pause' ? this.pal.surface2 : this.pal.accentSoft)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          this.onCycleLoopMode();
        })

        if (this.totalCount > 1) {
          Row({ space: 3 }) {
            SymbolGlyph(this.reverseOrder
              ? $r('sys.symbol.text_and_arrow_up')
              : $r('sys.symbol.text_and_arrow_down'))
              .fontSize(12.5)
              .fontColor([this.reverseOrder ? this.pal.accent : this.pal.fg])
            if (!this.isNarrowHeader()) {
              Text(this.reverseOrder ? '倒序' : '正序')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.reverseOrder ? this.pal.accent : this.pal.fg)
                .maxLines(1)
            }
          }
          .id(this.headerElId('sort_btn'))
          .accessibilityText(this.reverseOrder ? '当前倒序展示，点击切换正序' : '当前正序展示，点击切换倒序')
          .height(28)
          .padding(this.isNarrowHeader() ? { left: 8, right: 8 } : { left: 9, right: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.reverseOrder ? this.pal.accentSoft : this.pal.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleReverseOrder();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
            .fontSize(14.5)
            .fontColor([this.pal.fg])
        }
        .id(this.headerElId('more_btn'))
        .accessibilityText('更多选项与视频详情页')
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(this.pal.surface2)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.tap();
          this.onOpenMoreOptions();
        })
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .width('100%')
    .padding({
      left: this.horizPad(),
      right: this.horizPad(),
      top: 8,
      bottom: 8
    })
    .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private listSummaryHeader() {
    Row({ space: 6 }) {
      Text('共 ' + String(this.totalCount) + ' 个离线缓存' +
        (this.totalBytes > 0 ? (' · ' + Format.bytes(this.totalBytes)) : ''))
        .fontSize(11.5)
        .fontColor(this.pal.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1)
      Blank()
      Text('点三点菜单进视频详情')
        .fontSize(11)
        .fontColor(this.pal.dim2)
        .maxLines(1)
        .flexShrink(0)
    }
    .width('100%')
    .padding({
      left: this.isContinuousStyle() && this.listColumns() === 1 ? this.horizPad() : 2,
      right: this.isContinuousStyle() && this.listColumns() === 1 ? this.horizPad() : 2,
      top: 2,
      bottom: 4
    })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private listBody() {
    List({
      space: this.isContinuousStyle() && this.listColumns() === 1 ? 0 : 8,
      scroller: this.listScroller
    }) {
      ListItemGroup({ header: () => { this.listSummaryHeader(); }, space: this.isContinuousStyle() && this.listColumns() === 1 ? 0 : 8 }) {
        LazyForEach(this.listSource, (entry: OfflineExpandedListEntry) => {
          ListItem() {
            Column({ space: 0 }) {
              Row({ space: 10 }) {
                // 封面缩略图 + 序号/分P角标 + 时长 + 本地观看进度条
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (entry.cache.cover !== '') {
                    Image(entry.cache.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(this.pal.surface2)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(22)
                        .fontColor([this.pal.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(this.pal.surface2)
                  }

                  if (entry.cache.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (entry.cache.durationSec > 0) {
                    Row()
                      .width('100%')
                      .height(22)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(entry.cache.durationSec))
                      .fontSize(9.5)
                      .maxFontScale(1.15)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 5 })
                      .hitTestBehavior(HitTestMode.None)
                  }

                  CoverWatchProgressOverlay({
                    bvid: entry.cache.bvid,
                    cid: entry.cache.cid,
                    durationSec: entry.cache.durationSec,
                    epId: entry.cache.epId ?? 0,
                    barHeight: 3.5,
                    bottomRadius: this.isContinuousStyle() ? 6 : Tokens.rSm
                  })
                    .position({ left: 0, bottom: 0 })

                  Text(String(entry.origIdx + 1))
                    .fontSize(9.5)
                    .maxFontScale(1.15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(entry.active ? this.pal.accentInk : '#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor(entry.active ? this.pal.accent : '#99000000')
                    .position({ x: 4, y: 4 })
                    .hitTestBehavior(HitTestMode.None)
                }
                .width(this.isCompactSplit ? 100 : 112)
                .height(this.isCompactSplit ? 60 : 66)
                .borderRadius(this.isContinuousStyle() ? 6 : Tokens.rSm)
                .clip(true)
                .backgroundColor(this.pal.surface2)
                .flexShrink(0)

                // 标题 + 播放中标签 / UP主·画质·大小·文件夹 + 进度文字
                Column({ space: 4 }) {
                  Text(entry.displayTitle)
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
                        .maxFontScale(1.15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.accent)
                        .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
                        .flexShrink(0)
                    }
                    Text(this.itemSubtitleText(entry))
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                      .constraintSize({ minWidth: 0 })
                    WatchProgressInlineTag({
                      bvid: entry.cache.bvid,
                      cid: entry.cache.cid,
                      durationSec: entry.cache.durationSec,
                      epId: entry.cache.epId ?? 0
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .height(this.isCompactSplit ? 60 : 66)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)
              }
              .id('player_offline_list_item_' + String(entry.origIdx))
              .width('100%')
              .padding(this.isContinuousStyle() && this.listColumns() === 1
                ? { left: this.horizPad(), right: this.horizPad(), top: 9, bottom: 9 }
                : { left: 9, right: 10, top: 9, bottom: 9 })
              .borderRadius(this.isContinuousStyle() && this.listColumns() === 1 ? 0 : Tokens.rCard)
              .backgroundColor(entry.active
                ? this.pal.accentTintCard
                : (this.isContinuousStyle() && this.listColumns() === 1
                  ? Color.Transparent
                  : Mat.cardBg(this.hdsOn)))
              .border(this.isContinuousStyle() && this.listColumns() === 1
                ? { width: 0, color: Color.Transparent }
                : (entry.active
                  ? { width: 1, color: this.pal.accentTintBorder }
                  : Mat.cardBorder(this.hdsOn)))
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onClick(() => {
                this.onSelectItem(entry.card, entry.origIdx);
              })

              if (this.isContinuousStyle() && this.listColumns() === 1) {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(this.pal.lineSoft)
              }
            }
            .width('100%')
          }
        }, (entry: OfflineExpandedListEntry) => entry.key)
      }
    }
    .id('player_offline_list_scroll')
    .lanes(this.listColumns(), 10)
    .cachedCount(6)
    .width('100%')
    .layoutWeight(this.immersive ? 0 : 1)
    .height(this.immersive ? '100%' : undefined)
    .contentStartOffset(this.contentTopPadVp())
    .contentEndOffset(Math.max(20, this.bottomInset + 16))
    .padding(this.isContinuousStyle() && this.listColumns() === 1
      ? { left: 0, right: 0 }
      : { left: this.horizPad(), right: this.horizPad() })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .onScrollVisibleContentChange((start: VisibleListContentInfo, end: VisibleListContentInfo) => {
      if (start.itemIndexInGroup !== undefined) {
        this.visibleStart = start.itemIndexInGroup;
      }
      if (end.itemIndexInGroup !== undefined) {
        this.visibleEnd = end.itemIndexInGroup;
      }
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
        const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.totalCount);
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

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.immersive) {
        Stack({ alignContent: Alignment.Top }) {
          this.listBody()

          if (this.hasTopBarMask()) {
            TopGradientBlurBackdrop({
              maskHeightVp: resolvePlayerPanelTopMaskSpec(
                this.topBarMaskStyle,
                this.headerHeightVp(),
                false,
                this.wideSplit,
                this.topInset,
                false
              ).maskHeightVp,
              topInset: this.wideSplit ? this.topInset : 0,
              doubleRow: false,
              immersive: false,
              edgeOnly: false
            })
              .zIndex(2)
              .hitTestBehavior(HitTestMode.None)
          }

          Tabs({ barPosition: BarPosition.End }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.floatingHeaderBar())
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
          .height(this.headerHeightVp())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .zIndex(3)
          .hitTestBehavior(HitTestMode.Transparent)
        }
        .width('100%')
        .height('100%')
        .clip(true)
      } else {
        Column() {
          if (this.wideSplit && this.topInset > 0) {
            Row()
              .width('100%')
              .height(this.topInset)
              .linearGradient(this.pal.isDark
                ? { direction: GradientDirection.Bottom, colors: [[this.pal.bg, 0.0], [this.pal.bg, 1.0]] }
                : { direction: GradientDirection.Bottom, colors: [['#1A000000', 0.0], ['#00000000', 1.0]] })
          }
          this.classicHeaderBar()
          this.listBody()
        }
        .width('100%')
        .height('100%')
        .clip(true)
      }
    }
    .id('player_offline_list_panel')
    .width('100%')
    .height('100%')
    .clip(true)
  }
}
