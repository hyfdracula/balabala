import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { VideoCardItem } from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, WatchLaterActionResult } from '../../core/api/BiliVideoApi';
import {
  applyWatchLaterRemovalToList,
  filterGuardedRemovedWatchLater,
  findWatchLaterItemIndex,
  sharedWatchLaterStore,
  watchLaterItemKey
} from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';
import {
  VideoListBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { pushVideoFromCard } from './MineNavHelper';

const WL_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'unwatched', label: '未看完' },
  { id: 'watched', label: '已看完' }
];

/** 稍后再看列表页（支持筛选与全部连播，对齐 PiliPlus） */
@Component
export struct WatchLaterPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.WATCH_LATER_REV) @Watch('onWatchLaterRevChange') watchLaterRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private resolvedBottomOffset(): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      20,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp, 720),
      resolvePagePad(this.winWidthVp)
    );
  }

  private pageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? Tokens.surface : Tokens.bg;
  }

  @State private items: VideoCardItem[] = [];
  @State private filterMode: string = 'all';
  @State private keyword: string = '';
  @State private loading: boolean = true;
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;
  private pageDisposed: boolean = false;
  private removingKeys: Set<string> = new Set<string>();
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('watch_later');

  aboutToAppear(): void {
    this.pageDisposed = false;
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.load();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.removingKeys.clear();
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private onWatchLaterRevChange(): void {
    if (this.pageDisposed || this.items.length === 0 || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const pruned = filterGuardedRemovedWatchLater<VideoCardItem>(
      sharedWatchLaterStore,
      BiliHttp.authIdentityTag(),
      this.items,
      this.items.length
    );
    if (pruned.removedCount > 0) {
      this.items = pruned.items;
    }
  }

  private async load(): Promise<void> {
    this.loading = true;
    if (BiliHttp.hasLoginCookie()) {
      const next: VideoCardItem[] = await BiliUserApi.fetchWatchLater(1, 50);
      await Motion.awaitTransitionSettle(500);
      if (this.pageDisposed) {
        return;
      }
      this.items = next;
    } else {
      this.items = [];
    }
    this.loading = false;
  }

  private visibleItems(): VideoCardItem[] {
    const q: string = this.keyword.trim().toLowerCase();
    const out: VideoCardItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it: VideoCardItem = this.items[i];
      if (this.filterMode !== 'all') {
        const watched: boolean = it.duration > 0 && it.progressSec >= it.duration * 0.9;
        if (this.filterMode === 'watched' && !watched) {
          continue;
        }
        if (this.filterMode === 'unwatched' && watched) {
          continue;
        }
      }
      if (q !== '' && it.title.toLowerCase().indexOf(q) < 0 && it.ownerName.toLowerCase().indexOf(q) < 0) {
        continue;
      }
      out.push(it);
    }
    return out;
  }

  private playAll(): void {
    const list: VideoCardItem[] = this.visibleItems();
    if (list.length === 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.confirm();
    pushVideoFromCard(this.stack, list[0], list, 0, '稍后再看', 'watch_later');
  }

  private removeOne(item: VideoCardItem): void {
    const key: string = watchLaterItemKey(item.bvid, item.aid, item.id);
    if (key === '' || this.removingKeys.has(key)) {
      return;
    }
    this.removingKeys.add(key);
    void BiliVideoApi.removeWatchLaterDetailed(item.bvid, item.aid).then((res: WatchLaterActionResult) => {
      this.removingKeys.delete(key);
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        Haptics.soft();
        const pruned = applyWatchLaterRemovalToList<VideoCardItem>(
          this.items,
          this.items.length,
          item.bvid,
          item.aid
        );
        this.items = pruned.items;
        Toast.ok('已移出稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err(res.message !== '' ? res.message : '移除失败');
      }
    }).catch(() => {
      this.removingKeys.delete(key);
      if (!this.pageDisposed) {
        Toast.err('移除失败');
      }
    });
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private hasWatchLaterControls(): boolean {
    return this.items.length > 0 || this.keyword !== '';
  }

  private watchLaterTitleH(): number {
    return this.hasWatchLaterControls()
      ? (this.topInset + 156)
      : FloatingBarSpec.titleH(this.topInset, false);
  }

  private watchLaterContentTopPad(): number {
    return this.hasWatchLaterControls()
      ? (this.topInset + 150)
      : FloatingBarSpec.contentTopPad(this.topInset, false);
  }

  private watchLaterTitlePillMaxW(): number {
    const rightReserve: number = this.visibleItems().length > 0 ? 112 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(120, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.watchLaterTitleH(),
          topInset: this.topInset,
          doubleRow: this.hasWatchLaterControls(),
          immersive: false
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 稍后再看标题胶囊 + 右侧悬浮全部连播玻璃胶囊
        Row({ space: 10 }) {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                this.stack.pop();
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

          Row() {
            FloatingTitlePill({
              title: '稍后再看',
              subtitle: this.items.length > 0 ? (this.items.length + ' 个待看视频') : '',
              maxWidthVp: this.watchLaterTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.visibleItems().length > 0) {
            Row() {
              FloatingTextPill({
                label: '全部连播',
                leadingSymbol: $r('sys.symbol.play_fill'),
                accentText: true,
                onTap: () => {
                  this.playAll();
                }
              })
            }
            .id('watch_later_play_all_btn')
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：全部 / 未看 / 已看 悬浮液态玻璃分段胶囊（原生标题栏作用域激活沉浸光感）
        if (this.hasWatchLaterControls()) {
          Row() {
            SlidingSegment({
              options: WL_FILTER_TABS,
              selected: this.filterMode,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              onSelect: (id: string) => {
                this.filterMode = id;
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)

          // 第三行：悬浮液态玻璃搜索胶囊
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
            TextInput({ text: this.keyword, placeholder: '搜索稍后再看标题或 UP 主...' })
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsFoot)
              .placeholderFont({ size: Tokens.fsFoot })
              .maxFontScale(1.18)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .placeholderColor(Mat.floatingSubFg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
              .backgroundColor(Color.Transparent)
              .onChange((v: string) => { this.keyword = v; })
            if (this.keyword !== '') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(15)
                .maxFontScale(1.15)
                .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
                .onClick(() => {
                  Haptics.tap();
                  this.keyword = '';
                })
            }
          }
          .width('100%')
          .height(38)
          .padding({ left: 12, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
          .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
          .border(Mat.floatingBorder(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
          .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality))
          .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
          .alignItems(VerticalAlign.Center)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp) + this.titleBtnRightReserveVp,
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    NavDestination() {
      Column() {
        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else if (!BiliHttp.hasLoginCookie()) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.clock'),
              title: '请先登录 B 站账号',
              desc: '',
              actionLabel: '去登录',
              onAction: () => {
                this.stack.pushPathByName('login', null);
              }
            })
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else if (this.visibleItems().length === 0) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.clock'),
              title: this.items.length === 0 ? '稍后再看为空' : '暂无匹配视频',
              desc: ''
            })
          }
          .width('100%')
          .height('100%')
          .padding({ top: this.watchLaterContentTopPad() })
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: this.listBox().listSpace }) {
            ForEach(this.visibleItems(), (item: VideoCardItem) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      compactList: this.winWidthVp >= 720 && this.winWidthVp < 860,
                      narrowList: this.winWidthVp < 500 || (this.winWidthVp >= 860 && this.winWidthVp < 980),
                      flatContinuous: this.listBox().flatContinuous,
                      flatPadH: 0,
                      flatPadV: this.listBox().flatPadV,
                      flatHideDivider: true,
                      entered: true,
                      hideWatchLater: true,
                      showWatchProgress: true,
                      allowCoverPubTime: false,
                      onRemoveWatchLater: (v: VideoCardItem) => {
                        this.removeOne(v);
                      },
                      onOpen: (v: VideoCardItem) => {
                        const list: VideoCardItem[] = this.visibleItems();
                        const liveIdx: number = findWatchLaterItemIndex<VideoCardItem>(list, v.bvid, v.aid);
                        pushVideoFromCard(this.stack, v, list, liveIdx >= 0 ? liveIdx : 0, '稍后再看', 'watch_later');
                      }
                    })
                  }
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(16)
                      .fontColor([Tokens.dim2])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(this.listBox().flatContinuous ? Color.Transparent : Tokens.surface2)
                  .flexShrink(0)
                  .onClick(() => {
                    this.removeOne(item);
                  })
                }
                .width('100%')
                .padding(this.listBox().flatContinuous
                  ? { left: this.listBox().flatPadH, right: Math.max(4, this.listBox().flatPadH - 6) }
                  : 0)
                .backgroundColor(this.listBox().flatContinuous
                  ? (!this.themeDark ? Tokens.surface : Color.Transparent)
                  : Color.Transparent)
                .border(this.listBox().flatContinuous
                  ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
                  : { width: 0, color: Color.Transparent })
                .alignItems(VerticalAlign.Center)
              }
            }, (item: VideoCardItem) => watchLaterItemKey(item.bvid, item.aid, item.id) + '_' + this.filterMode)
          }
          .lanes(resolveListColumns(this.winWidthVp, 720), this.listBox().laneGutter)
          .contentStartOffset(this.watchLaterContentTopPad())
          .contentEndOffset(this.resolvedBottomOffset())
          .width('100%')
          .height('100%')
          .padding({ left: this.listBox().outerPadH, right: this.listBox().outerPadH })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageRootBg())
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.watchLaterTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageRootBg())
  }
}
