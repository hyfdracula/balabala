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
  OfflineCacheItem,
  PlayerRouteParam,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import { BiliUserApi, HistoryPageResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';

function pushVideoFromCard(stack: NavPathStack, item: VideoCardItem): void {
  const p: PlayerRouteParam = {
    bvid: item.bvid,
    aid: item.aid,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    ownerName: item.ownerName,
    ownerMid: item.ownerMid,
    ownerFace: item.ownerFace,
    duration: item.duration
  };
  stack.pushPathByName('player', p);
}

/** 稍后再看列表页 */
@Component
export struct WatchLaterPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private items: VideoCardItem[] = [];
  @State private loading: boolean = true;

  aboutToAppear(): void {
    void this.load();
  }

  private async load(): Promise<void> {
    this.loading = true;
    if (BiliHttp.hasLoginCookie()) {
      this.items = await BiliUserApi.fetchWatchLater(1, 40);
    } else {
      this.items = [];
    }
    this.loading = false;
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
        } else if (this.items.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.clock'),
            title: '稍后再看空空如也',
            desc: '在首页视频卡片点「⋯」即可一键加入'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.items, (item: VideoCardItem) => {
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

/** 观看历史页 */
@Component
export struct HistoryPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private items: VideoCardItem[] = [];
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

        if (this.loading) {
          Column() {
            LoadingProgress().width(32).height(32).color(Tokens.accent)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.items.length === 0) {
          EmptyStateView({
            symbol: $r('sys.symbol.play_circle'),
            title: '暂无观看历史',
            desc: '看完的视频会自动记录进度'
          })
        } else {
          List({ space: 10 }) {
            ForEach(this.items, (item: VideoCardItem) => {
              ListItem() {
                VideoCardView({
                  item: item,
                  columns: 1,
                  entered: true,
                  onOpen: (v: VideoCardItem) => {
                    pushVideoFromCard(this.stack, v);
                  }
                })
              }
            }, (item: VideoCardItem) => item.id)

            if (this.hasMore) {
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

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '我的收藏',
          onBack: () => {
            this.stack.pop();
          }
        })

        Row() {
          SlidingSegment({
            options: FAV_TABS,
            selected: this.activeTab,
            compact: true,
            onSelect: (id: string) => {
              this.activeTab = id;
            }
          })
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })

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
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

/** 单个收藏夹详情页（支持夹内搜索） */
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
        .margin({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
        .padding({ left: 12, right: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))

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
            ForEach(this.items, (item: VideoCardItem) => {
              ListItem() {
                VideoCardView({
                  item: item,
                  columns: 1,
                  entered: true,
                  onOpen: (v: VideoCardItem) => {
                    pushVideoFromCard(this.stack, v);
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

/** 个人资产页（AI 总结库 / 视频笔记库 / 离线缓存管理） */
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

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.summaries = PrefsStore.loadAiSummaries();
    this.notes = PrefsStore.loadNotes();
    this.caches = PrefsStore.loadOfflineCaches();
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
          if (this.caches.length === 0) {
            EmptyStateView({
              symbol: $r('sys.symbol.arrow_down_circle'),
              title: '暂无离线缓存',
              desc: '在视频播放页点击「缓存」即可保存至本机离线观看'
            })
          } else {
            List({ space: 10 }) {
              ForEach(this.caches, (c: OfflineCacheItem) => {
                ListItem() {
                  Row({ space: 12 }) {
                    Image(c.cover)
                      .width(120)
                      .height(72)
                      .borderRadius(Tokens.rMd)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                    Column({ space: 4 }) {
                      Text(c.title)
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(2)
                      Text(c.qualityLabel + ' · ' + Format.bytes(c.sizeBytes))
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(16)
                      .fontColor([Tokens.dim2])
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
                    this.openByBvid(c.bvid, c.title, c.cover);
                  })
                }
              }, (c: OfflineCacheItem) => c.bvid + '_' + c.cid)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 20 })
            .scrollBar(BarState.Off)
          }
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
