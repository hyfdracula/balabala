import { resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  formatWidgetDuration,
  formatWidgetViewCount,
  normalizeWidgetDataSource,
  WIDGET_DATA_SOURCE_AUTO,
  WIDGET_DATA_SOURCE_POPULAR,
  WIDGET_DIM_2X2,
  WIDGET_DIM_2X4,
  WIDGET_DIM_4X4,
  WIDGET_FORM_QUICK,
  WIDGET_FORM_RCMD,
  widgetDataSourceBadge,
  WidgetDataSource,
  WidgetHotItem,
  WidgetSnapshot,
  WidgetVideoItem
} from '../../widget/WidgetProtocol';
import {
  OpenFormManagerResult,
  PublishedWidgetSummary,
  WidgetSyncBridge
} from '../../widget/WidgetSyncBridge';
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

const RCMD_DIM_OPTIONS: SegmentOption[] = [
  { id: WIDGET_DIM_2X2, label: '2×2 封面卡' },
  { id: WIDGET_DIM_2X4, label: '2×4 推荐卡' },
  { id: WIDGET_DIM_4X4, label: '4×4 三连卡' }
];

const QUICK_DIM_OPTIONS: SegmentOption[] = [
  { id: WIDGET_DIM_2X2, label: '2×2 快捷格' },
  { id: WIDGET_DIM_2X4, label: '2×4 搜索热搜' }
];

/**
 * 桌面小卡片配置与加桌引导页：
 * - 实时预览「哔哩推荐」（2×2 / 2×4 / 4×4）与「快捷直达」（2×2 / 2×4）两套原生 ArkTS 服务卡片；
 * - 一键拉起鸿蒙系统卡片管理页（formProvider.openFormManager）添加至桌面或负一屏，并实时展示已加桌卡片数；
 * - 支持切换卡片内容来源（智能跟随首页推荐 / 始终全站热门）与立即手动刷新全部已加桌卡片。
 */
@Component
export struct SettingsDesktopWidgetPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_desktop_widget');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink(StorageKeys.WINDOW_ACTIVE_TICK) @Watch('onWindowActiveTick') windowActiveTick: number = 0;

  @State private dataSource: WidgetDataSource = normalizeWidgetDataSource(PrefsStore.settings().widgetDataSource);
  @State private rcmdDim: string = WIDGET_DIM_2X4;
  @State private quickDim: string = WIDGET_DIM_2X4;
  @State private pinnedTotal: number = 0;
  @State private pinnedRcmd: number = 0;
  @State private pinnedQuick: number = 0;
  @State private refreshingAll: boolean = false;
  @State private previewVideos: WidgetVideoItem[] = [];
  @State private previewHots: WidgetHotItem[] = [];
  @State private entered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private lastRev: number = -1;
  private pageDisposed: boolean = false;
  private resumeSyncTimer: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    void this.loadLiveState(false);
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
    this.pageDisposed = true;
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.resumeSyncTimer >= 0) {
      clearTimeout(this.resumeSyncTimer);
      this.resumeSyncTimer = -1;
    }
  }

  private onWindowActiveTick(): void {
    if (this.pageDisposed) {
      return;
    }
    void this.refreshPinnedSummaryOnly();
    if (this.resumeSyncTimer >= 0) {
      clearTimeout(this.resumeSyncTimer);
    }
    this.resumeSyncTimer = setTimeout(() => {
      this.resumeSyncTimer = -1;
      if (!this.pageDisposed) {
        void this.refreshPinnedSummaryOnly();
      }
    }, 650);
  }

  private async refreshPinnedSummaryOnly(): Promise<void> {
    try {
      const summary: PublishedWidgetSummary = await WidgetSyncBridge.listPublishedWidgets();
      if (this.pageDisposed) {
        return;
      }
      this.pinnedTotal = summary.totalCount;
      this.pinnedRcmd = summary.rcmdCount;
      this.pinnedQuick = summary.quickCount;
    } catch (_e) {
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

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.dataSource = normalizeWidgetDataSource(cfg.widgetDataSource);
    this.lastRev = this.settingsRev;
  }

  private applySnapshot(snap: WidgetSnapshot): void {
    this.previewVideos = snap.videos.slice(0, 3);
    this.previewHots = snap.hotItems.slice(0, 2);
  }

  private async loadLiveState(forceRefresh: boolean): Promise<void> {
    if (forceRefresh) {
      this.refreshingAll = true;
    }
    try {
      if (forceRefresh) {
        const updated: number = await WidgetSyncBridge.refreshAllPublishedWidgets(true);
        if (this.pageDisposed) {
          return;
        }
        if (updated > 0) {
          Toast.ok('已刷新 ' + String(updated) + ' 张桌面卡片');
        } else {
          Toast.ok('已更新卡片推荐与热搜数据');
        }
      } else {
        const snap: WidgetSnapshot = WidgetSyncBridge.loadPreviewSnapshot();
        this.applySnapshot(snap);
        if (snap.videos.length === 0 || snap.hotItems.length === 0) {
          await WidgetSyncBridge.refreshAllPublishedWidgets(false);
        }
      }
      if (this.pageDisposed) {
        return;
      }
      this.applySnapshot(WidgetSyncBridge.loadPreviewSnapshot());
      const summary: PublishedWidgetSummary = await WidgetSyncBridge.listPublishedWidgets();
      if (this.pageDisposed) {
        return;
      }
      this.pinnedTotal = summary.totalCount;
      this.pinnedRcmd = summary.rcmdCount;
      this.pinnedQuick = summary.quickCount;
    } catch (_e) {
      if (!this.pageDisposed && forceRefresh) {
        Toast.info('刷新稍有延迟，请稍后重试');
      }
    } finally {
      if (!this.pageDisposed) {
        this.refreshingAll = false;
      }
    }
  }

  private switchDataSource(nextMode: WidgetDataSource): void {
    if (this.dataSource === nextMode) {
      return;
    }
    Haptics.tap();
    const s: AppSettings = PrefsStore.settings();
    s.widgetDataSource = nextMode;
    PrefsStore.saveSettings(s);
    this.dataSource = nextMode;
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    WidgetSyncBridge.onDataSourceChanged(nextMode);
    Toast.ok(nextMode === WIDGET_DATA_SOURCE_POPULAR
      ? '已切换为全站热门（桌面卡片不展示个人推荐）'
      : '已切换为智能跟随首页推荐');
    void this.loadLiveState(false);
  }

  private triggerAddToDesktop(formName: string, dim: string): void {
    Haptics.tap();
    const res: OpenFormManagerResult = WidgetSyncBridge.openSystemFormManager(formName, dim);
    if (!res.ok) {
      Toast.info(res.message);
    }
  }

  private pinnedStatusTitle(): string {
    if (this.pinnedTotal <= 0) {
      return '尚未添加桌面小卡片';
    }
    return '已添加 ' + String(this.pinnedTotal) + ' 张桌面卡片（推荐 ' +
      String(this.pinnedRcmd) + ' · 快捷 ' + String(this.pinnedQuick) + '）';
  }

  private previewTitleAt(idx: number, fallback: string): string {
    return idx < this.previewVideos.length && this.previewVideos[idx].title !== ''
      ? this.previewVideos[idx].title
      : fallback;
  }

  private previewMetaAt(idx: number, fallback: string): string {
    if (idx >= this.previewVideos.length) {
      return fallback;
    }
    const v: WidgetVideoItem = this.previewVideos[idx];
    const views: string = formatWidgetViewCount(v.viewCount);
    return views !== '' ? (v.ownerName + ' · ' + views) : v.ownerName;
  }

  private previewCoverAt(idx: number): string {
    return idx < this.previewVideos.length ? this.previewVideos[idx].coverUrl : '';
  }

  private previewDurAt(idx: number): string {
    return idx < this.previewVideos.length ? formatWidgetDuration(this.previewVideos[idx].durationSec) : '';
  }

  private previewHotShowAt(idx: number, fallback: string): string {
    return idx < this.previewHots.length && this.previewHots[idx].showName !== ''
      ? this.previewHots[idx].showName
      : fallback;
  }

  @Builder
  rcmdPreviewCard() {
    Column() {
      if (this.rcmdDim === WIDGET_DIM_2X2) {
        Stack({ alignContent: Alignment.TopStart }) {
          if (this.previewCoverAt(0) !== '') {
            Image(this.previewCoverAt(0))
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              Image($r('app.media.icon_tv_pink'))
                .width(42)
                .height(42)
                .borderRadius(11)
            }
            .width('100%')
            .height('100%')
            .backgroundColor('#231C26')
          }

          Column()
            .width('100%')
            .height('100%')
            .linearGradient({
              angle: 180,
              colors: [['#66000000', 0.0], ['#14000000', 0.35], ['#D9000000', 1.0]]
            })

          Column() {
            Row() {
              Row({ space: 4 }) {
                Image($r('app.media.icon_tv_pink'))
                  .width(14)
                  .height(14)
                  .borderRadius(4)
                Text(widgetDataSourceBadge(this.dataSource))
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 6, right: 7, top: 3, bottom: 3 })
              .borderRadius(10)
              .backgroundColor('#66000000')

              Blank()

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                  .fontSize(12)
                  .fontColor(['#FFFFFF'])
              }
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor('#66000000')
            }
            .width('100%')

            Blank()

            Text(this.previewTitleAt(0, 'B 站精选推荐视频预览'))
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .lineHeight(16.5)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text(this.previewMetaAt(0, 'BalaBala · 12.8万'))
              .fontSize(10)
              .fontColor('#D9FFFFFF')
              .maxLines(1)
              .margin({ top: 3 })
              .width('100%')
          }
          .width('100%')
          .height('100%')
          .padding(10)
          .alignItems(HorizontalAlign.Start)
        }
        .width(164)
        .height(164)
        .borderRadius(20)
        .clip(true)
        .border({ width: 0.6, color: this.pal.line })
      } else if (this.rcmdDim === WIDGET_DIM_4X4) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Image($r('app.media.icon_tv_pink'))
              .width(18)
              .height(18)
              .borderRadius(5)
            Text('哔哩推荐')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text(widgetDataSourceBadge(this.dataSource))
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(8)
              .backgroundColor(this.pal.accentSoft)
            Blank()
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(11)
                .fontColor([this.pal.accent])
              Text('换一换')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
            }
            .height(24)
            .padding({ left: 8, right: 8 })
            .borderRadius(12)
            .backgroundColor(this.pal.accentSoft)
          }
          .width('100%')

          ForEach([0, 1, 2], (idx: number) => {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.BottomEnd }) {
                if (this.previewCoverAt(idx) !== '') {
                  Image(this.previewCoverAt(idx))
                    .width('100%')
                    .height('100%')
                    .objectFit(ImageFit.Cover)
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    Image($r('app.media.icon_tv_pink'))
                      .width(22)
                      .height(22)
                      .borderRadius(6)
                  }
                  .width('100%')
                  .height('100%')
                  .backgroundColor(this.pal.surface2)
                }
                if (this.previewDurAt(idx) !== '') {
                  Text(this.previewDurAt(idx))
                    .fontSize(9)
                    .fontColor('#FFFFFF')
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .margin({ right: 4, bottom: 4 })
                    .borderRadius(4)
                    .backgroundColor('#99000000')
                }
              }
              .width(96)
              .height(60)
              .borderRadius(8)
              .clip(true)

              Column({ space: 4 }) {
                Text(this.previewTitleAt(idx, '精选视频 #' + String(idx + 1)))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .lineHeight(16.5)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.previewMetaAt(idx, 'UP主 · 热门'))
                  .fontSize(10.5)
                  .fontColor(this.pal.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }, (idx: number) => 'prev4x4_' + String(idx))

          Row({ space: 6 }) {
            ForEach(['搜索', '动态', '稍后再看', '历史'], (lbl: string) => {
              Text(lbl)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .height(28)
                .borderRadius(9)
                .backgroundColor(this.pal.surface2)
            }, (lbl: string) => 'prev4x4_bar_' + lbl)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 320 })
        .padding(12)
        .borderRadius(20)
        .backgroundColor(this.themeDark ? '#181A22' : '#FFFFFF')
        .border({ width: 0.6, color: this.pal.line })
      } else {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Image($r('app.media.icon_tv_pink'))
              .width(17)
              .height(17)
              .borderRadius(5)
            Text('哔哩推荐')
              .fontSize(12.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text(widgetDataSourceBadge(this.dataSource))
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(8)
              .backgroundColor(this.pal.accentSoft)
            Blank()
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(11)
                .fontColor([this.pal.accent])
              Text('换一换')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
            }
            .height(22)
            .padding({ left: 8, right: 8 })
            .borderRadius(11)
            .backgroundColor(this.pal.accentSoft)
          }
          .width('100%')

          Row({ space: 10 }) {
            Stack({ alignContent: Alignment.BottomEnd }) {
              if (this.previewCoverAt(0) !== '') {
                Image(this.previewCoverAt(0))
                  .width('100%')
                  .height('100%')
                  .objectFit(ImageFit.Cover)
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  Image($r('app.media.icon_tv_pink'))
                    .width(26)
                    .height(26)
                    .borderRadius(7)
                }
                .width('100%')
                .height('100%')
                .backgroundColor(this.pal.surface2)
              }
              if (this.previewDurAt(0) !== '') {
                Text(this.previewDurAt(0))
                  .fontSize(9)
                  .fontColor('#FFFFFF')
                  .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                  .margin({ right: 5, bottom: 5 })
                  .borderRadius(4)
                  .backgroundColor('#99000000')
              }
            }
            .width(134)
            .height(84)
            .borderRadius(10)
            .clip(true)

            Column() {
              Text(this.previewTitleAt(0, '点击「换一换」或打开首页即可同步精选推荐'))
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .lineHeight(17)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              Text(this.previewMetaAt(0, 'BalaBala · 精选'))
                .fontSize(10.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .margin({ top: 3 })
                .width('100%')
              Blank()
              Row({ space: 5 }) {
                ForEach(['动态', '稍后再看', '历史'], (lbl: string) => {
                  Text(lbl)
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(lbl === '稍后再看' ? 1.3 : 1)
                    .height(21)
                    .borderRadius(7)
                    .backgroundColor(this.pal.surface2)
                }, (lbl: string) => 'prev2x4_q_' + lbl)
              }
              .width('100%')
            }
            .layoutWeight(1)
            .height(84)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 320 })
        .padding(12)
        .borderRadius(20)
        .backgroundColor(this.themeDark ? '#181A22' : '#FFFFFF')
        .border({ width: 0.6, color: this.pal.line })
      }
    }
    .id('settings_widget_rcmd_preview')
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  quickPreviewCard() {
    Column() {
      if (this.quickDim === WIDGET_DIM_2X2) {
        Column({ space: 7 }) {
          Row({ space: 6 }) {
            Image($r('app.media.icon_tv_pink'))
              .width(15)
              .height(15)
              .borderRadius(4)
            Text('搜视频 / UP')
              .fontSize(11)
              .fontColor(this.pal.dim)
              .layoutWeight(1)
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(12)
              .fontColor([this.pal.accent])
          }
          .width('100%')
          .height(28)
          .padding({ left: 8, right: 8 })
          .borderRadius(14)
          .backgroundColor(this.pal.surface2)

          Row({ space: 6 }) {
            Column({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.bolt_fill'))
                .fontSize(16)
                .fontColor([this.pal.accent])
              Text('动态')
                .fontSize(10.5)
                .fontColor(this.pal.fg)
            }
            .layoutWeight(1)
            .height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(11)
            .backgroundColor(this.pal.surface2)

            Column({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.play_square'))
                .fontSize(16)
                .fontColor([this.pal.accent])
              Text('稍后再看')
                .fontSize(10.5)
                .fontColor(this.pal.fg)
            }
            .layoutWeight(1)
            .height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(11)
            .backgroundColor(this.pal.surface2)
          }
          .width('100%')

          Row({ space: 6 }) {
            Column({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.clock'))
                .fontSize(16)
                .fontColor([this.pal.accent])
              Text('历史')
                .fontSize(10.5)
                .fontColor(this.pal.fg)
            }
            .layoutWeight(1)
            .height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(11)
            .backgroundColor(this.pal.surface2)

            Column({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.star_fill'))
                .fontSize(16)
                .fontColor([this.pal.accent])
              Text('收藏')
                .fontSize(10.5)
                .fontColor(this.pal.fg)
            }
            .layoutWeight(1)
            .height(48)
            .justifyContent(FlexAlign.Center)
            .borderRadius(11)
            .backgroundColor(this.pal.surface2)
          }
          .width('100%')
        }
        .width(164)
        .height(164)
        .padding(10)
        .borderRadius(20)
        .backgroundColor(this.themeDark ? '#181A22' : '#FFFFFF')
        .border({ width: 0.6, color: this.pal.line })
      } else {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Row({ space: 6 }) {
              Image($r('app.media.icon_tv_pink'))
                .width(17)
                .height(17)
                .borderRadius(5)
              Text('搜索 B 站视频、番剧、UP 主...')
                .fontSize(11.5)
                .fontColor(this.pal.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.pal.accent])
            }
            .layoutWeight(1)
            .height(30)
            .padding({ left: 9, right: 10 })
            .borderRadius(15)
            .backgroundColor(this.pal.surface2)

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(13)
                .fontColor([this.pal.accent])
            }
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.pal.accentSoft)
          }
          .width('100%')

          Row({ space: 6 }) {
            Row({ space: 4 }) {
              Text('热')
                .fontSize(9.5)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal.accent)
              Text(this.previewHotShowAt(0, '今日 B 站实时热搜'))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .layoutWeight(1)
            .height(28)
            .padding({ left: 8, right: 8 })
            .borderRadius(9)
            .backgroundColor(this.pal.accentSoft)

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.flame_fill'))
                .fontSize(11)
                .fontColor([this.pal.accent])
              Text(this.previewHotShowAt(1, '点击词条直达搜索'))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .layoutWeight(1)
            .height(28)
            .padding({ left: 8, right: 8 })
            .borderRadius(9)
            .backgroundColor(this.pal.accentSoft)
          }
          .width('100%')

          Row({ space: 7 }) {
            ForEach(['动态', '稍后再看', '历史记录', '我的收藏'], (lbl: string) => {
              Column({ space: 3 }) {
                SymbolGlyph(
                  lbl === '动态'
                    ? $r('sys.symbol.bolt_fill')
                    : (lbl === '稍后再看'
                      ? $r('sys.symbol.play_square')
                      : (lbl === '历史记录' ? $r('sys.symbol.clock') : $r('sys.symbol.star_fill')))
                )
                  .fontSize(15)
                  .fontColor([this.pal.accent])
                Text(lbl)
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .maxLines(1)
              }
              .layoutWeight(1)
              .height(48)
              .justifyContent(FlexAlign.Center)
              .borderRadius(11)
              .backgroundColor(this.pal.surface2)
            }, (lbl: string) => 'prevq_' + lbl)
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 320 })
        .padding(12)
        .borderRadius(20)
        .backgroundColor(this.themeDark ? '#181A22' : '#FFFFFF')
        .border({ width: 0.6, color: this.pal.line })
      }
    }
    .id('settings_widget_quick_preview')
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '桌面小卡片',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 1. 当前加桌状态横幅 + 立即刷新按钮
            Column({ space: 10 }) {
              Row({ space: 12 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.square_grid_2x2'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('wg_status', 0)
                })
                Column({ space: 2 }) {
                  Text(this.pinnedStatusTitle())
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .width('100%')
                  Text('支持 2×2 / 2×4 / 4×4 多种规格与自由拖拽调整大小，自动适配深浅色模式')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim)
                    .lineHeight(17)
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Row({ space: 8 }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                    .fontSize(13)
                    .fontColor([this.pal.accent])
                  Text(this.refreshingAll ? '正在刷新...' : '立即刷新所有卡片')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                }
                .id('settings_widget_refresh_all_btn')
                .height(34)
                .padding({ left: 14, right: 14 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  if (!this.refreshingAll) {
                    Haptics.tap();
                    void this.loadLiveState(true);
                  }
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('wg_status', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('wg_status')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('wg_status', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_status', n); })

            // 2. 卡片一：哔哩推荐（2x2 / 2x4 / 4x4）
            SettingsGroupTitle({
              label: '哔哩推荐卡片（封面直达 · 换一换）',
              entered: this.entered,
              distanceVp: this.cardDist('wg_rcmd_t', 120)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_rcmd_t', n); })

            Column({ space: 12 }) {
              SlidingSegment({
                options: RCMD_DIM_OPTIONS,
                selected: this.rcmdDim,
                compact: true,
                onSelect: (id: string) => {
                  Haptics.tick();
                  this.rcmdDim = id;
                }
              })
                .id('settings_widget_rcmd_dim_seg')
                .width('100%')

              this.rcmdPreviewCard()

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.square_grid_2x2'))
                  .fontSize(15)
                  .fontColor([this.pal.accentInk])
                Text('添加「哔哩推荐 ' + this.rcmdDim.replace('*', '×') + '」到桌面')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
              }
              .id('settings_widget_add_rcmd_btn')
              .width('100%')
              .height(42)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                this.triggerAddToDesktop(WIDGET_FORM_RCMD, this.rcmdDim);
              })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('wg_rcmd_c', 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('wg_rcmd_c')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('wg_rcmd_c', 160), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_rcmd_c', n); })

            // 3. 卡片二：快捷直达（搜索 + 热搜 + 四快捷入口）
            SettingsGroupTitle({
              label: '快捷直达卡片（搜索 · 热搜 · 快捷入口）',
              entered: this.entered,
              distanceVp: this.cardDist('wg_quick_t', 420)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_quick_t', n); })

            Column({ space: 12 }) {
              SlidingSegment({
                options: QUICK_DIM_OPTIONS,
                selected: this.quickDim,
                compact: true,
                onSelect: (id: string) => {
                  Haptics.tick();
                  this.quickDim = id;
                }
              })
                .id('settings_widget_quick_dim_seg')
                .width('100%')

              this.quickPreviewCard()

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(15)
                  .fontColor([this.pal.accentInk])
                Text('添加「快捷直达 ' + this.quickDim.replace('*', '×') + '」到桌面')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
              }
              .id('settings_widget_add_quick_btn')
              .width('100%')
              .height(42)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                this.triggerAddToDesktop(WIDGET_FORM_QUICK, this.quickDim);
              })
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 14, bottom: 14 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('wg_quick_c', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('wg_quick_c')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('wg_quick_c', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_quick_c', n); })

            // 4. 卡片推荐来源偏好
            SettingsGroupTitle({
              label: '推荐卡片内容来源',
              entered: this.entered,
              distanceVp: this.cardDist('wg_src_t', 700)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_src_t', n); })

            Column() {
              Row({ space: 12 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.house'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('wg_src_c', 740)
                })
                Column({ space: 2 }) {
                  Text('智能跟随首页推荐（默认）')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .width('100%')
                  Text('优先同步你在首页刷到的已过滤精选视频，后台周期刷新自动回退全站热门')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim)
                    .lineHeight(17)
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph(
                  this.dataSource === WIDGET_DATA_SOURCE_AUTO
                    ? $r('sys.symbol.checkmark_circle_fill')
                    : $r('sys.symbol.circle')
                )
                  .fontSize(20)
                  .fontColor([this.dataSource === WIDGET_DATA_SOURCE_AUTO ? this.pal.accent : this.pal.dim2])
              }
              .id('settings_widget_source_auto_row')
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.switchDataSource(WIDGET_DATA_SOURCE_AUTO);
              })

              SettingsDivider()

              Row({ space: 12 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.flame_fill'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('wg_src_c', 740)
                })
                Column({ space: 2 }) {
                  Text('始终展示全站热门')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .width('100%')
                  Text('桌面仅展示公开热门视频，不在桌面暴露个人主页推荐偏好')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim)
                    .lineHeight(17)
                    .width('100%')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SymbolGlyph(
                  this.dataSource === WIDGET_DATA_SOURCE_POPULAR
                    ? $r('sys.symbol.checkmark_circle_fill')
                    : $r('sys.symbol.circle')
                )
                  .fontSize(20)
                  .fontColor([this.dataSource === WIDGET_DATA_SOURCE_POPULAR ? this.pal.accent : this.pal.dim2])
              }
              .id('settings_widget_source_popular_row')
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.switchDataSource(WIDGET_DATA_SOURCE_POPULAR);
              })
            }
            .id('settings_widget_source_card')
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('wg_src_c', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('wg_src_c')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('wg_src_c', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('wg_src_c', n); })

            // 5. 桌面手动添加与使用说明
            SettingsBannerCard({
              icon: $r('sys.symbol.info_circle'),
              title: '桌面添加与尺寸调节说明',
              subtitle: '除上方一键加桌外，也可在桌面长按或上滑 BalaBala 应用图标，选择「服务卡片」浏览并添加至桌面或负一屏；长按已添加的卡片可拖拽自由切换 2×2 / 2×4 / 4×4 尺寸。'
            })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({
            left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
            right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp)
          })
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
      void this.loadLiveState(false);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
