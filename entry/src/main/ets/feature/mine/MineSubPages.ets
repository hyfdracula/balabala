import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AiSummaryItem,
  FavDetailRouteParam,
  FavFolderItem,
  MessageFeedItem,
  OfflineCacheFolder,
  OfflineCacheItem,
  PlayerRouteParam,
  RelationUserItem,
  RelationsRouteParam,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import { BiliUserApi, HistoryPageResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';

function pushVideoFromCard(stack: NavPathStack, item: VideoCardItem, playlist?: VideoCardItem[], index?: number): void {
  const p: PlayerRouteParam = {
    bvid: item.bvid,
    aid: item.aid,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    ownerName: item.ownerName,
    ownerMid: item.ownerMid,
    ownerFace: item.ownerFace,
    duration: item.duration,
    playlist: playlist,
    playlistIndex: index
  };
  stack.pushPathByName('player', p);
}

const WL_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'unwatched', label: '未看完' },
  { id: 'watched', label: '已看完' }
];

/** 稍后再看列表页（支持筛选与全部连播，对齐 PiliPlus） */
@Component
export struct WatchLaterPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private items: VideoCardItem[] = [];
  @State private filterMode: string = 'all';
  @State private keyword: string = '';
  @State private loading: boolean = true;

  aboutToAppear(): void {
    void this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    if (BiliHttp.hasLoginCookie()) {
      this.items = await BiliUserApi.fetchWatchLater(1, 50);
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
    Haptics.confirm();
    pushVideoFromCard(this.stack, list[0], list, 0);
  }

  private removeOne(item: VideoCardItem): void {
    void BiliUserApi.removeWatchLater(item.aid).then((ok: boolean) => {
      if (ok) {
        Haptics.soft();
        this.items = this.items.filter((v: VideoCardItem) => v.aid !== item.aid);
        Toast.ok('已移出稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err('移除失败');
      }
    });
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '稍后再看',
          subtitle: this.items.length > 0 ? (this.items.length + ' 个待看视频') : '',
          onBack: () => {
            this.stack.pop();
          }
        })

        if (this.items.length > 0) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
              TextInput({ text: this.keyword, placeholder: '搜索稍后再看标题或 UP 主...' })
                .layoutWeight(1)
                .height(34)
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .onChange((v: string) => { this.keyword = v; })
              if (this.keyword !== '') {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(12)
                  .fontColor([Tokens.dim2])
                  .padding(4)
                  .onClick(() => { this.keyword = ''; })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Row({ space: 8 }) {
              SlidingSegment({
                options: WL_FILTER_TABS,
                selected: this.filterMode,
                compact: true,
                onSelect: (id: string) => {
                  this.filterMode = id;
                }
              })
              Blank()
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(12)
                  .fontColor([Tokens.accentInk])
                Text('全部连播')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
              }
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.playAll();
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
        }

        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (!BiliHttp.hasLoginCookie()) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock'),
            title: '请先登录 B 站账号',
            desc: '登录后同步你的稍后再看队列',
            actionLabel: '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        } else if (this.visibleItems().length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock'),
            title: this.items.length === 0 ? '稍后再看空空如也' : '该筛选下暂无视频',
            desc: '在首页视频卡片长按或播放页即可一键加入'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.visibleItems(), (item: VideoCardItem, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        const list: VideoCardItem[] = this.visibleItems();
                        pushVideoFromCard(this.stack, v, list, idx);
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
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.removeOne(item);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (item: VideoCardItem) => item.id + '_' + this.filterMode)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}


/** 观看历史页（支持历史搜索、单条删除与一键清空，对齐 PiliPlus） */
@Component
export struct HistoryPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private items: VideoCardItem[] = [];
  @State private keyword: string = '';
  @State private loading: boolean = true;
  private nextMax: number = 0;
  private nextViewAt: number = 0;
  private hasMore: boolean = false;

  aboutToAppear(): void {
    void this.load(true);
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.loading = true;
      this.nextMax = 0;
      this.nextViewAt = 0;
    }
    if (BiliHttp.hasLoginCookie()) {
      const res: HistoryPageResult = await BiliUserApi.fetchHistory(this.nextMax, this.nextViewAt, 20);
      this.nextMax = res.nextMax;
      this.nextViewAt = res.nextViewAt;
      this.hasMore = res.hasMore;
      if (reset) {
        this.items = res.items.length > 0 ? res.items : PrefsStore.loadLocalHistory();
      } else {
        const merged: VideoCardItem[] = this.items.slice();
        for (let i = 0; i < res.items.length; i++) {
          merged.push(res.items[i]);
        }
        this.items = merged;
      }
    } else {
      this.items = PrefsStore.loadLocalHistory();
      this.hasMore = false;
    }
    this.loading = false;
  }

  private filteredItems(): VideoCardItem[] {
    const q: string = this.keyword.trim().toLowerCase();
    if (q === '') {
      return this.items;
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < this.items.length; i++) {
      const it: VideoCardItem = this.items[i];
      if (it.title.toLowerCase().indexOf(q) >= 0 || it.ownerName.toLowerCase().indexOf(q) >= 0) {
        out.push(it);
      }
    }
    return out;
  }

  private deleteOne(item: VideoCardItem): void {
    Haptics.soft();
    PrefsStore.deleteLocalHistoryItem(item.bvid);
    this.items = this.items.filter((v: VideoCardItem) => v.bvid !== item.bvid);
    if (BiliHttp.hasLoginCookie() && item.aid > 0) {
      void BiliUserApi.deleteHistoryItem(item.aid);
    }
    Toast.ok('已删除该条历史');
  }

  private clearAll(): void {
    Haptics.warn();
    PrefsStore.clearLocalHistory();
    this.items = [];
    this.hasMore = false;
    if (BiliHttp.hasLoginCookie()) {
      void BiliUserApi.clearHistory();
    }
    Toast.ok('已清空观看历史');
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '观看历史',
          subtitle: BiliHttp.hasLoginCookie() ? '云端与本机进度同步' : '本机游客观看记录',
          onBack: () => {
            this.stack.pop();
          }
        })

        if (this.items.length > 0 || this.keyword !== '') {
          Row({ space: 8 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
              TextInput({ text: this.keyword, placeholder: '搜索历史标题或 UP 主...' })
                .layoutWeight(1)
                .height(34)
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .onChange((v: string) => {
                  this.keyword = v;
                })
            }
            .layoutWeight(1)
            .padding({ left: 12, right: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Text('清空')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.err)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.clearAll();
              })
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
          .alignItems(VerticalAlign.Center)
        }

        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.filteredItems().length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.play_circle'),
            title: this.items.length === 0 ? '暂无观看历史' : '没有匹配的历史记录',
            desc: '看完的视频会自动记录进度（无痕模式下不记录）'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.filteredItems(), (item: VideoCardItem) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        pushVideoFromCard(this.stack, v);
                      }
                    })
                  }
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(15)
                      .fontColor([Tokens.dim2])
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.deleteOne(item);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (item: VideoCardItem) => item.id)

            if (this.hasMore && this.keyword.trim() === '') {
              ListItem() {
                Row() {
                  Text('加载更早记录')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      void this.load(false);
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 8, bottom: this.bottomInset + 20 })
              }
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}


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
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private activeTab: string = 'folder';
  @State private folders: FavFolderItem[] = [];
  @State private bangumis: VideoCardItem[] = [];
  @State private cinemas: VideoCardItem[] = [];
  @State private loading: boolean = true;
  @State private createSheetOpen: boolean = false;
  @State private newFolderTitle: string = '';
  @State private newFolderIntro: string = '';
  @State private newFolderPrivate: boolean = false;

  aboutToAppear(): void {
    this.activeTab = this.initialTab !== '' ? this.initialTab : 'folder';
    void this.loadAll();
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

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          SubPageHeader({
            title: '我的收藏',
            onBack: () => {
              this.stack.pop();
            }
          })

          Row({ space: 8 }) {
            SlidingSegment({
              options: FAV_TABS,
              selected: this.activeTab,
              compact: true,
              onSelect: (id: string) => {
                this.activeTab = id;
              }
            })
            Blank()
            if (this.activeTab === 'folder' && BiliHttp.hasLoginCookie()) {
              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(13)
                  .fontColor([Tokens.accent])
                Text('新建')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .padding({ left: 11, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.createSheetOpen = true;
              })
            }
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
          .alignItems(VerticalAlign.Center)

        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (!BiliHttp.hasLoginCookie()) {
          EmptyStateView({
            symbol: $r('sys.symbol.star'),
            title: '请先登录 B 站账号',
            actionLabel: '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        } else if (this.activeTab === 'folder') {
          if (this.folders.length === 0) {
            EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '暂无收藏夹' })
          } else {
            Scroll() {
              Grid() {
                ForEach(this.folders, (f: FavFolderItem) => {
                  GridItem() {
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
              .columnsTemplate('1fr 1fr')
              .columnsGap(10)
              .rowsGap(10)
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 24 })
            }
            .layoutWeight(1)
            .scrollBar(BarState.Off)
          }
        } else {
          Column() {
            if ((this.activeTab === 'bangumi' ? this.bangumis : this.cinemas).length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.play_square'),
                title: this.activeTab === 'bangumi' ? '暂无追番' : '暂无追剧'
              })
            } else {
              List({ space: 10 }) {
                ForEach(this.activeTab === 'bangumi' ? this.bangumis : this.cinemas, (item: VideoCardItem) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      Image(item.cover)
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
                        this.stack.pushPathByName('player', p);
                      }
                    })
                  }
                }, (item: VideoCardItem) => item.id)
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
              .scrollBar(BarState.Off)
            }
          }
          .layoutWeight(1)
          .width('100%')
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
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

/** 单个收藏夹详情页（支持夹内搜索、全部连播与移除视频，对齐 PiliPlus） */
@Component
export struct FavDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: FavDetailRouteParam = { mediaId: 0, title: '', cover: '', mediaCount: 0 };
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private items: VideoCardItem[] = [];
  @State private keyword: string = '';
  @State private loading: boolean = true;
  private pageNum: number = 1;

  aboutToAppear(): void {
    void this.load(true);
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.pageNum = 1;
      this.loading = true;
    }
    const list: VideoCardItem[] = await BiliUserApi.fetchFavFolderVideos(this.param.mediaId, this.pageNum, this.keyword);
    if (reset) {
      this.items = list;
    } else {
      const next: VideoCardItem[] = this.items.slice();
      for (let i = 0; i < list.length; i++) {
        next.push(list[i]);
      }
      this.items = next;
    }
    if (list.length > 0) {
      this.pageNum += 1;
    }
    this.loading = false;
  }

  private removeOne(item: VideoCardItem): void {
    void BiliUserApi.removeFavResource(this.param.mediaId, item.aid).then((ok: boolean) => {
      if (ok) {
        Haptics.soft();
        this.items = this.items.filter((v: VideoCardItem) => v.aid !== item.aid);
        Toast.ok('已移出该收藏夹');
      } else {
        Toast.err('移除失败');
      }
    });
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: this.param.title !== '' ? this.param.title : '收藏夹',
          subtitle: this.param.mediaCount + ' 个内容',
          onBack: () => {
            this.stack.pop();
          }
        })

        Row({ space: 8 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(15)
              .fontColor([Tokens.dim2])
            TextInput({ text: this.keyword, placeholder: '在当前收藏夹中搜索...' })
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Color.Transparent)
              .onChange((v: string) => {
                this.keyword = v;
              })
              .onSubmit(() => {
                void this.load(true);
              })
          }
          .layoutWeight(1)
          .padding({ left: 12, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border(Mat.cardBorder(this.hdsOn))

          if (this.items.length > 0) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(12)
                .fontColor([Tokens.accentInk])
              Text('连播')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
            }
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              Haptics.confirm();
              pushVideoFromCard(this.stack, this.items[0], this.items, 0);
            })
          }
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        if (this.loading && this.items.length === 0) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.items.length === 0) {
          EmptyStateView({ symbol: $r('sys.symbol.folder'), title: '该收藏夹暂无匹配视频' })
        } else {
          List({ space: 10 }) {
            ForEach(this.items, (item: VideoCardItem, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Column() {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        pushVideoFromCard(this.stack, v, this.items, idx);
                      }
                    })
                  }
                  .layoutWeight(1)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(15)
                      .fontColor([Tokens.dim2])
                  }
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.removeOne(item);
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
            }, (item: VideoCardItem) => item.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}


const MSG_TABS: SegmentOption[] = [
  { id: 'reply', label: '回复我的' },
  { id: 'at', label: '@我' },
  { id: 'like', label: '收到的赞' }
];

/** 统一消息中心页 */
@Component
export struct MessagesPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private tab: string = 'reply';
  @State private list: MessageFeedItem[] = [];
  @State private loading: boolean = true;

  aboutToAppear(): void {
    void this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    this.list = BiliHttp.hasLoginCookie() ? await BiliUserApi.fetchMessages(this.tab) : [];
    this.loading = false;
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '消息中心',
          onBack: () => {
            this.stack.pop();
          }
        })

        Row() {
          SlidingSegment({
            options: MSG_TABS,
            selected: this.tab,
            compact: true,
            onSelect: (id: string) => {
              this.tab = id;
              void this.load();
            }
          })
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })

        if (this.loading) {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.list.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.bell'),
            title: BiliHttp.hasLoginCookie() ? '暂时没有新消息' : '登录后查看消息通知'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.list, (m: MessageFeedItem) => {
              ListItem() {
                Row({ space: 10 }) {
                  Image(m.userAvatar)
                    .width(40)
                    .height(40)
                    .borderRadius(20)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 4 }) {
                    Row() {
                      Text(m.userName)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                      Blank()
                      Text(Format.relativeTime(m.timeSec))
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                    .width('100%')
                    if (m.summary !== '') {
                      Text(m.summary)
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim)
                        .maxLines(3)
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(12)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
              }
            }, (m: MessageFeedItem) => m.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}


const OFFLINE_VIEW_TABS: SegmentOption[] = [
  { id: 'all', label: '全部缓存' },
  { id: 'folders', label: '文件夹' }
];

/** 个人资产页（AI 总结库 / 视频笔记库 / 离线缓存管理 + 文件夹视图与连播，对齐 PiliNara） */
@Component
export struct PersonalHubPage {
  @Consume('stack') stack: NavPathStack;
  @Prop mode: string = 'ai'; // 'ai' | 'notes' | 'offline'
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private summaries: AiSummaryItem[] = [];
  @State private notes: VideoNoteItem[] = [];
  @State private caches: OfflineCacheItem[] = [];
  @State private cacheFolders: OfflineCacheFolder[] = [];
  @State private offlineTab: string = 'all'; // 'all' | 'folders'
  @State private activeFolderId: string = ''; // '' = 根目录/未归档列表，非空 = 正在查看指定文件夹
  @State private newFolderDraft: string = '';
  @State private createFolderOpen: boolean = false;
  @State private movingCache: OfflineCacheItem | null = null;
  @State private moveSheetOpen: boolean = false;

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.summaries = PrefsStore.loadAiSummaries();
    this.notes = PrefsStore.loadNotes();
    this.caches = PrefsStore.loadOfflineCaches();
    this.cacheFolders = PrefsStore.loadCacheFolders();
  }

  private cachesInFolder(folderId: string): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      const fid: string = this.caches[i].folderId ?? '';
      if (fid === folderId) {
        out.push(this.caches[i]);
      }
    }
    return out;
  }

  private folderNameOf(folderId: string): string {
    if (folderId === '') {
      return '默认未归档';
    }
    for (let i = 0; i < this.cacheFolders.length; i++) {
      if (this.cacheFolders[i].id === folderId) {
        return this.cacheFolders[i].name;
      }
    }
    return '离线文件夹';
  }

  private playCacheList(list: OfflineCacheItem[], startIdx: number): void {
    if (list.length === 0) {
      return;
    }
    const cards: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: OfflineCacheItem = list[i];
      cards.push({
        id: 'off_' + c.bvid + '_' + c.cid,
        bvid: c.bvid,
        aid: 0,
        cid: c.cid,
        title: c.title,
        cover: c.cover,
        ownerName: c.ownerName,
        ownerMid: 0,
        ownerFace: '',
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: c.durationSec,
        pubdate: 0,
        tname: '',
        badgeText: c.qualityLabel,
        isLive: false,
        roomId: 0,
        progressSec: 0
      });
    }
    const idx: number = Math.max(0, Math.min(cards.length - 1, startIdx));
    pushVideoFromCard(this.stack, cards[idx], cards, idx);
  }

  @Builder
  createFolderSheet() {
    Column({ space: 12 }) {
      Text('新建离线缓存文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      TextInput({ text: this.newFolderDraft, placeholder: '输入文件夹名称（如：番剧、学习课程、音乐）' })
        .width('100%')
        .height(42)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => { this.newFolderDraft = v; })
      Text('创建文件夹')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          const name: string = this.newFolderDraft.trim();
          if (name === '') {
            Toast.info('请输入文件夹名称');
            return;
          }
          this.cacheFolders = PrefsStore.createCacheFolder(name);
          this.newFolderDraft = '';
          this.createFolderOpen = false;
          Haptics.success();
          Toast.ok('已创建文件夹「' + name + '」');
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  moveCacheSheet() {
    Column({ space: 10 }) {
      Text('归档至离线文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Row() {
        Text('默认未归档')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
        Blank()
        if (this.movingCache !== null && (this.movingCache.folderId ?? '') === '') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .onClick(() => {
        if (this.movingCache !== null) {
          this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, '');
          this.moveSheetOpen = false;
          Haptics.tick();
          Toast.ok('已移出文件夹');
        }
      })

      ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
        Row() {
          SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([Tokens.accent]).margin({ right: 8 })
          Text(f.name)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
          if (this.movingCache !== null && this.movingCache.folderId === f.id) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          if (this.movingCache !== null) {
            this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, f.id);
            this.moveSheetOpen = false;
            Haptics.success();
            Toast.ok('已移入「' + f.name + '」');
          }
        })
      }, (f: OfflineCacheFolder) => f.id)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  private pageTitle(): string {
    if (this.mode === 'notes') {
      return '视频笔记';
    }
    if (this.mode === 'offline') {
      return '离线缓存';
    }
    return 'AI 总结';
  }

  private openByBvid(bvid: string, title: string, cover: string): void {
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: 0,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: '',
      ownerMid: 0,
      ownerFace: '',
      duration: 0
    };
    this.stack.pushPathByName('player', p);
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: this.pageTitle(),
          onBack: () => {
            this.stack.pop();
          }
        })

        if (this.mode === 'ai') {
          if (this.summaries.length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.wand_and_stars'),
              title: '还没有 AI 总结记录',
              desc: '在视频播放页切换「AI 总结」即可一键生成并自动归档'
            })
          } else {
            List({ space: 10 }) {
              ForEach(this.summaries, (item: AiSummaryItem) => {
                ListItem() {
                  Column({ space: 8 }) {
                    Text(item.title)
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                    Text(item.summary)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)
                      .maxLines(4)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    this.openByBvid(item.bvid, item.title, item.cover);
                  })
                }
              }, (item: AiSummaryItem) => item.bvid)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
            .scrollBar(BarState.Off)
          }
        } else if (this.mode === 'notes') {
          if (this.notes.length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.square_and_pencil'),
              title: '还没有视频笔记',
              desc: '在视频播放页点击「记笔记」即可记录带时间戳的灵感'
            })
          } else {
            List({ space: 10 }) {
              ForEach(this.notes, (n: VideoNoteItem) => {
                ListItem() {
                  Column({ space: 6 }) {
                    Row() {
                      Text(n.title)
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(Format.duration(n.timestampSec))
                        .fontSize(11)
                        .fontColor(Tokens.accent)
                        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    .width('100%')

                    Text(n.content)
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)

                    Row() {
                      Blank()
                      Text('删除')
                        .fontSize(11.5)
                        .fontColor(Tokens.err)
                        .onClick(() => {
                          Haptics.soft();
                          this.notes = PrefsStore.deleteNote(n.id);
                          Toast.ok('已删除笔记');
                        })
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    this.openByBvid(n.bvid, n.title, n.cover);
                  })
                }
              }, (n: VideoNoteItem) => n.id)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
            .scrollBar(BarState.Off)
          }
        } else {
          // 离线缓存管理（全部缓存 / 文件夹双视图 + 新建/移动/删除文件夹 + 连播此文件夹，对齐 PiliNara）
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              SlidingSegment({
                options: OFFLINE_VIEW_TABS,
                selected: this.offlineTab,
                compact: true,
                onSelect: (id: string) => {
                  this.offlineTab = id;
                  if (id === 'all') {
                    this.activeFolderId = '';
                  }
                }
              })
              Blank()
              if (this.offlineTab === 'folders' && this.activeFolderId === '') {
                Text('+ 新建文件夹')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.tap();
                    this.createFolderOpen = true;
                  })
              } else if (this.caches.length > 0) {
                Text(this.activeFolderId !== '' ? '连播此文件夹' : '全部连播')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.confirm();
                    const list: OfflineCacheItem[] = this.activeFolderId !== ''
                      ? this.cachesInFolder(this.activeFolderId)
                      : this.caches;
                    this.playCacheList(list, 0);
                  })
              }
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 2 })

            if (this.offlineTab === 'folders' && this.activeFolderId !== '') {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.chevron_left')).fontSize(14).fontColor([Tokens.accent])
                Text('返回文件夹列表 · ' + this.folderNameOf(this.activeFolderId))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2, bottom: 4 })
              .onClick(() => {
                Haptics.tick();
                this.activeFolderId = '';
              })
            }

            if (this.offlineTab === 'folders' && this.activeFolderId === '') {
              List({ space: 10 }) {
                // 默认未归档文件夹
                ListItem() {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.folder_fill'))
                        .fontSize(22)
                        .fontColor([Tokens.dim])
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(12)
                    .backgroundColor(Tokens.surface2)

                    Column({ space: 3 }) {
                      Text('默认未归档')
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                      Text(this.cachesInFolder('').length + ' 个离线视频')
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
                  }
                  .width('100%')
                  .padding(12)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .onClick(() => {
                    Haptics.tap();
                    this.offlineTab = 'all';
                  })
                }

                ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.folder_fill'))
                          .fontSize(22)
                          .fontColor([Tokens.accent])
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(12)
                      .backgroundColor(Tokens.accentSoft)

                      Column({ space: 3 }) {
                        Text(f.name)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        Text(this.cachesInFolder(f.id).length + ' 个离线视频')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([Tokens.dim2])
                        .padding(6)
                        .onClick(() => {
                          Haptics.soft();
                          this.cacheFolders = PrefsStore.deleteCacheFolder(f.id);
                          this.caches = PrefsStore.loadOfflineCaches();
                          Toast.ok('已删除文件夹，视频已保留在全部缓存');
                        })
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .onClick(() => {
                      Haptics.tap();
                      this.activeFolderId = f.id;
                    })
                  }
                }, (f: OfflineCacheFolder) => f.id + '_' + this.cachesInFolder(f.id).length)
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
              .scrollBar(BarState.Off)
            } else if ((this.activeFolderId !== '' ? this.cachesInFolder(this.activeFolderId) : this.caches).length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.arrow_down_circle'),
                title: this.activeFolderId !== '' ? '该文件夹暂无视频' : '暂无离线缓存',
                desc: this.activeFolderId !== ''
                  ? '在「全部缓存」中点击视频右侧文件夹图标即可归档移入'
                  : '在视频播放页点击「缓存」即可保存至本机离线观看'
              })
            } else {
              List({ space: 10 }) {
                ForEach(
                  this.activeFolderId !== '' ? this.cachesInFolder(this.activeFolderId) : this.caches,
                  (c: OfflineCacheItem, cIdx: number) => {
                    ListItem() {
                      Row({ space: 10 }) {
                        Image(c.cover)
                          .width(116)
                          .height(68)
                          .borderRadius(Tokens.rMd)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                        Column({ space: 4 }) {
                          Text(c.title)
                            .fontSize(Tokens.fsFoot)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                          Text(
                            c.qualityLabel + ' · ' + Format.bytes(c.sizeBytes) +
                            ((c.folderId ?? '') !== '' ? (' · ' + this.folderNameOf(c.folderId ?? '')) : '')
                          )
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)

                        SymbolGlyph($r('sys.symbol.folder'))
                          .fontSize(16)
                          .fontColor([Tokens.accent])
                          .padding(6)
                          .onClick(() => {
                            Haptics.tap();
                            this.movingCache = c;
                            this.moveSheetOpen = true;
                          })

                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(16)
                          .fontColor([Tokens.dim2])
                          .padding(6)
                          .onClick(() => {
                            Haptics.soft();
                            this.caches = PrefsStore.deleteOfflineCache(c.bvid, c.cid);
                            Toast.ok('已清理缓存记录');
                          })
                      }
                      .width('100%')
                      .padding(10)
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .onClick(() => {
                        Haptics.tap();
                        const list: OfflineCacheItem[] = this.activeFolderId !== ''
                          ? this.cachesInFolder(this.activeFolderId)
                          : this.caches;
                        this.playCacheList(list, cIdx);
                      })
                    }
                  },
                  (c: OfflineCacheItem) => c.bvid + '_' + c.cid + '_' + (c.folderId ?? '')
                )
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
              .scrollBar(BarState.Off)
            }

            Row().width(0).height(0)
              .bindSheet($$this.createFolderOpen, this.createFolderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.createFolderOpen = false;
              }))
            Row().width(0).height(0)
              .bindSheet($$this.moveSheetOpen, this.moveCacheSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.moveSheetOpen = false;
              }))
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

const REL_TABS: SegmentOption[] = [
  { id: 'following', label: '关注' },
  { id: 'follower', label: '粉丝' }
];

/** 关注 / 粉丝关系管理页（对齐 PiliPlus 关系页） */
@Component
export struct RelationsPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: RelationsRouteParam = { mid: 0, mode: 'following', title: '关注与粉丝' };
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private mode: string = 'following';
  @State private list: RelationUserItem[] = [];
  @State private loading: boolean = true;
  private pageNum: number = 1;

  aboutToAppear(): void {
    this.mode = this.param.mode === 'follower' ? 'follower' : 'following';
    void this.load(true);
  }

  private async load(reset: boolean): Promise<void> {
    if (reset) {
      this.pageNum = 1;
      this.loading = true;
    }
    const targetMid: number = this.param.mid > 0 ? this.param.mid : BiliHttp.cookieMid();
    const res: RelationUserItem[] = await BiliUserApi.fetchRelations(targetMid, this.mode, this.pageNum);
    if (reset) {
      this.list = res;
    } else {
      const merged: RelationUserItem[] = this.list.slice();
      for (let i = 0; i < res.length; i++) {
        merged.push(res[i]);
      }
      this.list = merged;
    }
    if (res.length > 0) {
      this.pageNum += 1;
    }
    this.loading = false;
  }

  private toggleFollow(u: RelationUserItem, idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录');
      return;
    }
    const next: boolean = !u.isFollowed;
    void BiliUserApi.modifyRelation(u.mid, next).then((ok: boolean) => {
      if (ok) {
        const cloned: RelationUserItem[] = this.list.slice();
        if (idx >= 0 && idx < cloned.length) {
          cloned[idx] = {
            mid: u.mid,
            uname: u.uname,
            face: u.face,
            sign: u.sign,
            isFollowed: next
          };
          this.list = cloned;
        }
        Toast.ok(next ? '已关注' : '已取消关注');
      } else {
        Toast.err('操作失败');
      }
    });
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: this.param.title !== '' ? this.param.title : '关注与粉丝',
          onBack: () => {
            this.stack.pop();
          }
        })

        Row() {
          SlidingSegment({
            options: REL_TABS,
            selected: this.mode,
            compact: true,
            onSelect: (id: string) => {
              this.mode = id;
              void this.load(true);
            }
          })
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })

        if (this.loading && this.list.length === 0) {
          Column() {
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.list.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.person_2'),
            title: this.mode === 'follower' ? '暂无粉丝数据或已设隐私' : '暂无关注列表'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.list, (u: RelationUserItem, idx: number) => {
              ListItem() {
                Row({ space: 10 }) {
                  Image(u.face)
                    .width(42)
                    .height(42)
                    .borderRadius(21)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 3 }) {
                    Text(PrefsStore.formatUpName(u.mid, u.uname))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (u.sign !== '') {
                      Text(u.sign)
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(u.isFollowed ? '已关注' : '+ 关注')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(u.isFollowed ? Tokens.dim : Tokens.accentInk)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(u.isFollowed ? Tokens.surface2 : Tokens.accent)
                    .onClick(() => {
                      this.toggleFollow(u, idx);
                    })
                }
                .width('100%')
                .padding(12)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .onClick(() => {
                  Haptics.tap();
                  const p: UpSpaceRouteParam = { mid: u.mid, name: u.uname, face: u.face };
                  this.stack.pushPathByName('up_space', p);
                })
              }
            }, (u: RelationUserItem) => this.mode + '_' + u.mid)

            ListItem() {
              Row() {
                Text('加载更多')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    void this.load(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 6, bottom: this.bottomInset + 20 })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}
