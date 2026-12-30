import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { ListenUpSourceItem, RelationUserItem, SearchUpItem } from '../../common/Types';
import { BiliFeedApi } from '../../core/api/BiliFeedApi';
import { BiliUpSpaceApi, RelationsPageResult, UpSpaceInfo } from '../../core/api/BiliUpSpaceApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  LISTEN_UP_SOURCE_SORT_PUBDATE,
  ListenUpSourceCandidate,
  UpSourceSearchInputParseResult,
  isUpInListenSources,
  mergeUpSourceCandidates,
  parseUpSourceSearchInput
} from './ListenUpSourceRules';

/**
 * 「添加 UP 主到听视频来源」半模态弹窗内容组件：
 * - 登录态默认展示已关注 UP 主并支持分页继续加载，一键加入来源列表；
 * - 支持按 UP 主昵称关键词、纯数字 UID、`UID:xxx` 或 `space.bilibili.com/xxx` 链接精确搜索；
 * - 采用 height('100%') + List().layoutWeight(1) 单层滚动，避免 bindSheet 内嵌套无约束 Scroll 抢滑。
 */
@Component
export struct ListenUpSourceAddSheet {
  @Prop bottomInset: number = 20;
  onClose: () => void = () => {};
  onNeedLogin: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.LISTEN_UP_SOURCES_REV) @Watch('syncAddedSources') listenUpSourcesRev: number = 0;

  @State private sources: ListenUpSourceItem[] = [];
  @State private isLoggedIn: boolean = false;
  @State private searchDraft: string = '';
  @State private hasSearched: boolean = false;
  @State private searching: boolean = false;
  @State private searchError: string = '';
  @State private searchResults: ListenUpSourceCandidate[] = [];

  @State private followedList: ListenUpSourceCandidate[] = [];
  @State private followedLoading: boolean = false;
  @State private followedLoadingMore: boolean = false;
  @State private followedHasMore: boolean = false;
  @State private followedError: string = '';
  private followedPage: number = 0;
  private searchSeq: number = 0;
  private followSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.sources = PrefsStore.loadListenUpSources();
    this.isLoggedIn = BiliHttp.hasLoginCookie();
    if (this.isLoggedIn) {
      void this.loadFollowedPage(true);
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.searchSeq += 1;
    this.followSeq += 1;
  }

  private syncAddedSources(): void {
    if (this.listenUpSourcesRev >= 0) {
      this.sources = PrefsStore.loadListenUpSources();
    }
  }

  private isAdded(mid: number): boolean {
    return isUpInListenSources(this.sources, mid);
  }

  private relationToCandidate(u: RelationUserItem): ListenUpSourceCandidate {
    return {
      mid: u.mid,
      name: u.uname,
      face: u.face,
      sign: u.sign,
      fans: 0,
      videos: 0,
      isFollowed: true,
      exactMatch: false
    };
  }

  private searchUpToCandidate(u: SearchUpItem): ListenUpSourceCandidate {
    return {
      mid: u.mid,
      name: u.uname,
      face: u.face,
      sign: u.sign,
      fans: u.fans,
      videos: u.videos,
      isFollowed: false,
      exactMatch: false
    };
  }

  private spaceInfoToCandidate(info: UpSpaceInfo): ListenUpSourceCandidate {
    return {
      mid: info.mid,
      name: info.name,
      face: info.face,
      sign: info.sign,
      fans: info.follower,
      videos: 0,
      isFollowed: info.isFollowed,
      exactMatch: true
    };
  }

  private async loadFollowedPage(reset: boolean): Promise<void> {
    const selfMid: number = BiliHttp.cookieMid();
    if (!BiliHttp.hasLoginCookie() || selfMid <= 0) {
      this.isLoggedIn = false;
      this.followedList = [];
      this.followedHasMore = false;
      return;
    }
    if (!reset && (this.followedLoadingMore || !this.followedHasMore)) {
      return;
    }
    const nextPage: number = reset ? 1 : (this.followedPage + 1);
    const seq: number = ++this.followSeq;
    if (reset) {
      this.followedLoading = true;
      this.followedError = '';
    } else {
      this.followedLoadingMore = true;
    }
    try {
      const res: RelationsPageResult = await BiliUpSpaceApi.fetchRelations(selfMid, 'following', nextPage, 30);
      if (this.disposed || seq !== this.followSeq) {
        return;
      }
      if (!res.ok) {
        if (reset) {
          this.followedError = res.message !== '' ? res.message : '加载关注列表失败，可直接搜索 UP 主昵称或 UID';
        }
        return;
      }
      const incoming: ListenUpSourceCandidate[] = [];
      for (let i = 0; i < res.items.length; i++) {
        incoming.push(this.relationToCandidate(res.items[i]));
      }
      this.followedPage = nextPage;
      this.followedHasMore = res.hasMore && res.items.length > 0;
      this.followedList = reset
        ? incoming
        : mergeUpSourceCandidates(null, this.followedList, incoming);
    } catch (_e) {
      if (!this.disposed && seq === this.followSeq && reset) {
        this.followedError = '加载关注列表失败，可直接搜索 UP 主昵称或 UID';
      }
    } finally {
      if (!this.disposed && seq === this.followSeq) {
        this.followedLoading = false;
        this.followedLoadingMore = false;
      }
    }
  }

  private async executeSearch(): Promise<void> {
    const parsed: UpSourceSearchInputParseResult = parseUpSourceSearchInput(this.searchDraft);
    if (parsed.kind === 'empty') {
      this.hasSearched = false;
      this.searchResults = [];
      this.searchError = '';
      return;
    }
    const seq: number = ++this.searchSeq;
    this.hasSearched = true;
    this.searching = true;
    this.searchError = '';
    try {
      let exactUidCand: ListenUpSourceCandidate | null = null;
      const followedMatches: ListenUpSourceCandidate[] = [];
      const globalMatches: ListenUpSourceCandidate[] = [];

      const selfMid: number = BiliHttp.cookieMid();
      const canSearchFollow: boolean = BiliHttp.hasLoginCookie() && selfMid > 0;

      const uidPromise: Promise<UpSpaceInfo | null> = parsed.kind === 'uid' && parsed.uid > 0
        ? BiliUpSpaceApi.fetchUpSpaceInfo(parsed.uid, false).catch(() => null)
        : Promise.resolve(null);
      const followPromise: Promise<RelationsPageResult | null> = canSearchFollow
        ? BiliUpSpaceApi.searchFollowings(selfMid, parsed.keyword, 1, 15).catch(() => null)
        : Promise.resolve(null);
      const globalPromise: Promise<SearchUpItem[]> = BiliFeedApi.searchUsers(parsed.keyword, 1, 20).catch(() => []);

      const uidInfo: UpSpaceInfo | null = await uidPromise;
      const followRes: RelationsPageResult | null = await followPromise;
      const globalRes: SearchUpItem[] = await globalPromise;
      if (this.disposed || seq !== this.searchSeq) {
        return;
      }
      if (uidInfo !== null && uidInfo.mid > 0) {
        exactUidCand = this.spaceInfoToCandidate(uidInfo);
      }
      if (followRes !== null && followRes.ok && followRes.items.length > 0) {
        for (let i = 0; i < followRes.items.length; i++) {
          followedMatches.push(this.relationToCandidate(followRes.items[i]));
        }
      }
      for (let i = 0; i < globalRes.length; i++) {
        globalMatches.push(this.searchUpToCandidate(globalRes[i]));
      }
      this.searchResults = mergeUpSourceCandidates(exactUidCand, followedMatches, globalMatches);
      if (this.searchResults.length === 0) {
        this.searchError = parsed.kind === 'uid'
          ? '未找到对应 UID 的 UP 主，请检查 UID 是否正确'
          : '未找到匹配的 UP 主，可尝试输入完整昵称或 UID';
      }
    } catch (_e) {
      if (!this.disposed && seq === this.searchSeq) {
        this.searchError = '搜索 UP 主失败，请检查网络后重试';
      }
    } finally {
      if (!this.disposed && seq === this.searchSeq) {
        this.searching = false;
      }
    }
  }

  private toggleCandidate(cand: ListenUpSourceCandidate): void {
    const item: ListenUpSourceItem = {
      mid: cand.mid,
      name: cand.name,
      face: cand.face,
      sign: cand.sign,
      fans: cand.fans,
      addedAt: Date.now(),
      lastPlayedAt: 0,
      totalVideos: cand.videos,
      sortOrder: LISTEN_UP_SOURCE_SORT_PUBDATE
    };
    const added: boolean = PrefsStore.toggleListenUpSource(item);
    this.sources = PrefsStore.loadListenUpSources();
    if (added) {
      Haptics.success();
      Toast.ok('已加入听视频来源「' + cand.name + '」');
    } else {
      Haptics.soft();
      Toast.info('已移出听视频来源「' + cand.name + '」');
    }
  }

  private candidateSubtitle(cand: ListenUpSourceCandidate): string {
    const parts: string[] = [];
    if (cand.exactMatch) {
      parts.push('UID ' + String(cand.mid));
    }
    if (cand.fans > 0) {
      parts.push('粉丝 ' + Format.count(cand.fans));
    }
    if (cand.videos > 0) {
      parts.push(String(cand.videos) + ' 条投稿');
    }
    if (parts.length > 0) {
      return parts.join(' · ');
    }
    if (cand.sign !== '') {
      return cand.sign;
    }
    return 'UID ' + String(cand.mid);
  }

  private activeDisplayList(): ListenUpSourceCandidate[] {
    return this.hasSearched ? this.searchResults : this.followedList;
  }

  @Builder
  candidateRow(cand: ListenUpSourceCandidate) {
    Row({ space: 12 }) {
      if (cand.face !== '') {
        Image(cand.face)
          .width(44)
          .height(44)
          .borderRadius(22)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.pal.surface3)
          .flexShrink(0)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.headphones'))
            .fontSize(18)
            .fontColor([this.pal.accent])
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
      }

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(cand.name)
            .fontSize(14)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          if (cand.isFollowed) {
            Text('已关注')
              .fontSize(10)
              .maxFontScale(1.12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text(this.candidateSubtitle(cand))
          .fontSize(11.5)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Text(this.isAdded(cand.mid) ? '已添加' : '添加')
        .id('listen_source_add_toggle_' + String(cand.mid))
        .accessibilityText((this.isAdded(cand.mid) ? '移出听视频来源 ' : '添加听视频来源 ') + cand.name)
        .fontSize(12.5)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isAdded(cand.mid) ? this.pal.dim : this.pal.accentInk)
        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.isAdded(cand.mid) ? this.pal.surface3 : this.pal.accent)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          this.toggleCandidate(cand);
        })
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.pal.surface2)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 12 }) {
      Column({ space: 4 }) {
        Text('添加 UP 主到听视频来源')
          .fontSize(Tokens.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .width('100%')
        Text('加入后可在「来源」中自动连播 TA 的全部投稿，退后台或锁屏也能持续收听')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .lineHeight(18)
          .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 搜索栏（支持昵称 / UID / 主页链接）
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          TextInput({ text: this.searchDraft, placeholder: '搜索 UP 主昵称或输入 UID...' })
            .id('listen_source_add_search_input')
            .layoutWeight(1)
            .height(40)
            .fontSize(13.5)
            .placeholderFont({ size: 13.5 })
            .maxFontScale(1.18)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(Color.Transparent)
            .padding({ left: 4, right: 4, top: 0, bottom: 0 })
            .enterKeyType(EnterKeyType.Search)
            .onChange((v: string) => {
              this.searchDraft = v;
              if (v.trim() === '' && this.hasSearched) {
                this.hasSearched = false;
                this.searchResults = [];
                this.searchError = '';
              }
            })
            .onSubmit(() => {
              Haptics.tap();
              void this.executeSearch();
            })
          if (this.searchDraft !== '') {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(16)
                .fontColor([this.pal.dim2])
            }
            .id('listen_source_add_clear_btn')
            .accessibilityText('清空搜索内容')
            .width(26)
            .height(26)
            .onClick(() => {
              Haptics.tick();
              this.searchDraft = '';
              this.hasSearched = false;
              this.searchResults = [];
              this.searchError = '';
            })
          }
        }
        .layoutWeight(1)
        .height(42)
        .padding({ left: 12, right: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)

        Text('搜索')
          .id('listen_source_add_search_btn')
          .fontSize(13)
          .maxFontScale(1.18)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            void this.executeSearch();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 区域提示标题
      Row({ space: 6 }) {
        Text(this.hasSearched ? '搜索结果' : (this.isLoggedIn ? '我的关注 UP 主' : '通过搜索添加 UP 主'))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim)
          .layoutWeight(1)
        if (!this.hasSearched && this.isLoggedIn && this.followedList.length > 0) {
          Text('已加载 ' + String(this.followedList.length) + ' 位')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
        }
      }
      .width('100%')

      // 主列表内容区（受控 layoutWeight(1) 单层 List，不与 SheetScroll 抢滑）
      if ((this.hasSearched && this.searching) || (!this.hasSearched && this.followedLoading && this.followedList.length === 0)) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(this.pal.accent)
          Text(this.hasSearched ? '正在搜索 UP 主...' : '正在加载关注列表...')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.activeDisplayList().length === 0) {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(30)
            .fontColor([this.pal.dim2])
          Text(this.hasSearched
            ? (this.searchError !== '' ? this.searchError : '未找到匹配的 UP 主')
            : (this.isLoggedIn
              ? (this.followedError !== '' ? this.followedError : '暂无关注 UP 主，请在上方搜索昵称或 UID')
              : '未登录时可直接搜索 UP 主昵称、UID 或主页链接添加'))
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
            .textAlign(TextAlign.Center)
            .lineHeight(19)
            .padding({ left: 16, right: 16 })
          if (!this.hasSearched && !this.isLoggedIn) {
            Text('登录同步关注列表')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .onClick(() => {
                Haptics.tap();
                this.onClose();
                this.onNeedLogin();
              })
          }
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.activeDisplayList(), (cand: ListenUpSourceCandidate) => {
            ListItem() {
              this.candidateRow(cand)
            }
          }, (cand: ListenUpSourceCandidate) => (this.hasSearched ? 'sr_' : 'fl_') + String(cand.mid))

          if (!this.hasSearched && this.followedHasMore) {
            ListItem() {
              Row({ space: 6 }) {
                if (this.followedLoadingMore) {
                  LoadingProgress()
                    .width(16)
                    .height(16)
                    .color(this.pal.accent)
                }
                Text(this.followedLoadingMore ? '正在加载更多关注...' : '加载更多关注 UP 主')
                  .fontSize(12.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
              }
              .id('listen_source_add_load_more_follow_btn')
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.accentSoft)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                void this.loadFollowedPage(false);
              })
            }
          }
        }
        .id('listen_source_add_list')
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          if (!this.hasSearched && this.followedHasMore && !this.followedLoadingMore) {
            void this.loadFollowedPage(false);
          }
        })
      }
    }
    .id('listen_source_add_sheet')
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 16, bottom: Math.max(18, this.bottomInset + 12) })
  }
}
