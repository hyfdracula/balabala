import {
  resolveFolderColumns,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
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
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  FavDetailRouteParam,
  FavFolderItem,
  PlayerRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';

const FAV_TABS: SegmentOption[] = [
  { id: 'folder', label: '收藏夹' },
  { id: 'bangumi', label: '追番' },
  { id: 'cinema', label: '追剧' }
];

/** 我的收藏总页（收藏夹[真实封面] + 追番 + 追剧一站整合） */
@Component
export struct FavoritesPage {
  @Consume('stack') stack: NavPathStack;
  @Prop initialTab: string = 'folder';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private activeTab: string = 'folder';
  @State private folders: FavFolderItem[] = [];
  @State private bangumis: VideoCardItem[] = [];
  @State private cinemas: VideoCardItem[] = [];
  @State private loading: boolean = true;
  @State private createSheetOpen: boolean = false;
  @State private newFolderTitle: string = '';
  @State private newFolderIntro: string = '';
  @State private newFolderPrivate: boolean = false;
  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    this.activeTab = this.initialTab !== '' ? this.initialTab : 'folder';
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
    void this.loadAll();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      const res = await Promise.all([
        BiliUserApi.fetchFavFoldersWithFirstCovers(mid),
        BiliUserApi.fetchBangumiFollows(mid, 1),
        BiliUserApi.fetchBangumiFollows(mid, 2)
      ]);
      this.folders = res[0];
      this.bangumis = res[1];
      this.cinemas = res[2];
    }
    this.loading = false;
  }

  private submitCreateFolder(): void {
    const title: string = this.newFolderTitle.trim();
    if (title === '') {
      Toast.info('请输入收藏夹名称');
      return;
    }
    Haptics.confirm();
    void BiliUserApi.createFavFolder(title, this.newFolderIntro, this.newFolderPrivate).then((ok: boolean) => {
      if (ok) {
        this.createSheetOpen = false;
        this.newFolderTitle = '';
        this.newFolderIntro = '';
        this.newFolderPrivate = false;
        Toast.ok('已新建收藏夹');
        void this.loadAll();
      } else {
        Toast.err('创建失败，请检查登录状态');
      }
    });
  }

  @Builder
  createFolderSheet() {
    Column({ space: 12 }) {
      Text('新建收藏夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      TextInput({ text: this.newFolderTitle, placeholder: '收藏夹标题（必填）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.newFolderTitle = v; })

      TextInput({ text: this.newFolderIntro, placeholder: '简介（可选）' })
        .width('100%')
        .height(40)
        .fontSize(Tokens.fsFoot)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.newFolderIntro = v; })

      Row() {
        Text('设为私密收藏夹')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.fg)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.newFolderPrivate })
          .selectedColor(Tokens.accent)
          .onChange((v: boolean) => { this.newFolderPrivate = v; })
      }
      .width('100%')

      Text('确认创建')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => { this.submitCreateFolder(); })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private favTitleH(): number {
    return this.topInset + 108;
  }

  private favContentTopPad(): number {
    return this.topInset + 102;
  }

  private favTitlePillMaxW(): number {
    const rightReserve: number = (this.activeTab === 'folder' && BiliHttp.hasLoginCookie()) ? 96 : 12;
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(132, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  @Builder
  pageTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.favTitleH(),
          topInset: this.topInset,
          doubleRow: true,
          immersive: false
        })
          .zIndex(0)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 我的收藏标题胶囊 + 右侧悬浮新建玻璃胶囊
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
              title: '我的收藏',
              subtitle: '',
              maxWidthVp: this.favTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.activeTab === 'folder' && BiliHttp.hasLoginCookie()) {
            Row() {
              FloatingTextPill({
                label: '新建',
                leadingSymbol: $r('sys.symbol.plus'),
                accentText: true,
                onTap: () => {
                  this.createSheetOpen = true;
                }
              })
            }
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：收藏夹 / 追番 / 追剧 悬浮液态玻璃分段胶囊（对齐观看历史与离线缓存沉浸光感）
        Row() {
          SlidingSegment({
            options: FAV_TABS,
            selected: this.activeTab,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.activeTab = id;
            }
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp),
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
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          if (this.loading) {
            Column() {
              LoadingProgress().width(32).height(32).color(Tokens.accent)
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.favContentTopPad() })
            .justifyContent(FlexAlign.Center)
          } else if (!BiliHttp.hasLoginCookie()) {
            Column() {
              EmptyStateView({
                symbol: $r('sys.symbol.star'),
                title: '请先登录 B 站账号',
                actionLabel: '去登录',
                onAction: () => {
                  this.stack.pushPathByName('login', null);
                }
              })
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.favContentTopPad() })
            .justifyContent(FlexAlign.Center)
          } else if (this.activeTab === 'folder') {
            if (this.folders.length === 0) {
              Column() {
                EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '暂无收藏夹' })
              }
              .width('100%')
              .height('100%')
              .padding({ top: this.favContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: 10 }) {
                ForEach(this.folders, (f: FavFolderItem) => {
                  ListItem() {
                    Column({ space: 6 }) {
                      Stack({ alignContent: Alignment.BottomEnd }) {
                        if (f.cover !== '') {
                          Image(f.cover)
                            .width('100%')
                            .aspectRatio(1.65)
                            .borderRadius(Tokens.rMd)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                        } else {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.play_square'))
                              .fontSize(26)
                              .fontColor([Tokens.dim2])
                          }
                          .width('100%')
                          .aspectRatio(1.65)
                          .borderRadius(Tokens.rMd)
                          .backgroundColor(Tokens.surface2)
                        }
                        Text(f.mediaCount + ' 个视频')
                          .fontSize(10.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(6)
                          .backgroundColor('#99000000')
                          .margin({ right: 6, bottom: 6 })
                      }
                      .width('100%')

                      Text(f.title)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                        .padding({ left: 4, right: 4, bottom: 4 })
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                    .padding(6)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      const p: FavDetailRouteParam = {
                        mediaId: f.id,
                        title: f.title,
                        cover: f.cover,
                        mediaCount: f.mediaCount
                      };
                      this.stack.pushPathByName('fav_detail', p);
                    })
                  }
                }, (f: FavFolderItem) => String(f.id))
              }
              .lanes(resolveFolderColumns(this.winWidthVp), 10)
              .contentStartOffset(this.favContentTopPad())
              .contentEndOffset(this.bottomInset + 24)
              .width('100%')
              .height('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
          } else {
            Column() {
              if ((this.activeTab === 'bangumi' ? this.bangumis : this.cinemas).length === 0) {
                Column() {
                  EmptyStateView({
                    symbol: $r('sys.symbol.play_square'),
                    title: this.activeTab === 'bangumi' ? '暂无追番' : '暂无追剧'
                  })
                }
                .width('100%')
                .height('100%')
                .padding({ top: this.favContentTopPad() })
                .justifyContent(FlexAlign.Center)
              } else {
                List({ space: 10 }) {
                  ForEach(this.activeTab === 'bangumi' ? this.bangumis : this.cinemas, (item: VideoCardItem) => {
                    ListItem() {
                      Row({ space: 12 }) {
                        Image(item.cover)
                          .id('hl_fav_bgm_' + item.id)
                          .width(74)
                          .height(100)
                          .borderRadius(Tokens.rMd)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                        Column({ space: 6 }) {
                          Text(item.title)
                            .fontSize(Tokens.fsSub)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                          if (item.ownerName !== '') {
                            Text(item.ownerName)
                              .fontSize(Tokens.fsCaption)
                              .fontColor(Tokens.dim2)
                          }
                          if (item.badgeText !== '') {
                            Text(item.badgeText)
                              .fontSize(10.5)
                              .fontColor(Tokens.accent)
                              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                              .borderRadius(Tokens.rPill)
                              .backgroundColor(Tokens.accentSoft)
                          }
                        }
                        .alignItems(HorizontalAlign.Start)
                        .layoutWeight(1)
                      }
                      .width('100%')
                      .padding(10)
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        if (item.aid > 0) {
                          Haptics.tap();
                          HeroTransition.captureForPlayer(
                            this.getUIContext(),
                            'hl_fav_bgm_' + item.id,
                            Tokens.rMd,
                            HeroTransition.playerMatchKey('', 0, item.aid, 0)
                          );
                          const p: PlayerRouteParam = {
                            bvid: '',
                            aid: 0,
                            cid: 0,
                            title: item.title,
                            cover: item.cover,
                            ownerName: item.tname !== '' ? item.tname : '追番',
                            ownerMid: 0,
                            ownerFace: '',
                            duration: 0,
                            isBangumi: true,
                            seasonId: item.aid,
                            epId: 0
                          };
                          pushFreshPlayerRoute(this.stack, p);
                        }
                      })
                    }
                  }, (item: VideoCardItem) => item.id + '_' + item.progressSec)
                }
                .lanes(resolveListColumns(this.winWidthVp), 10)
                .contentStartOffset(this.favContentTopPad())
                .contentEndOffset(this.bottomInset + 20)
                .width('100%')
                .height('100%')
                .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
                .scrollBar(BarState.Off)
              }
            }
            .width('100%')
            .height('100%')
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Tokens.bg)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.createSheetOpen, this.createFolderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.createSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: this.favTitleH() },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
