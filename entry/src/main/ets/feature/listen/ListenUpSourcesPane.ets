import { columnsTemplateOf, resolveListColumns } from '../../common/Adaptive';
import { EmptyStateView } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  AudioTrackItem,
  AudioUpSourceContinuation,
  AudioUpSourceCursor,
  ListenUpSourceItem,
  ListenUpSourceSortOrder,
  VideoCardItem
} from '../../common/Types';
import { BiliUpSpaceApi, UpVideosPage } from '../../core/api/BiliUpSpaceApi';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { ListenUpSourceAddSheet } from './ListenUpSourceAddSheet';
import {
  LISTEN_UP_SOURCE_MULTI_MAX_UPS,
  LISTEN_UP_SOURCE_SORT_CLICK,
  LISTEN_UP_SOURCE_SORT_PUBDATE,
  MultiUpSourceBatchInput,
  buildUpSourceAudioTrack,
  formatListenUpSourceSubtitle,
  mergeMultiUpSourceCards,
  normalizeListenUpSourceSortOrder
} from './ListenUpSourceRules';

/**
 * 「听 → 来源」UP 主听视频来源列表与投稿连播详情面板：
 * - 总览态：支持添加 UP 主、单 UP 一键连播（后台/锁屏跨页自动续播）、多 UP「全部连播」、管理态排序与移出；
 * - 详情态：展示该 UP 主投稿列表（支持最新发布 / 最多播放切换与加载更多），点击任意投稿或「全部连播」均绑定自动续播游标。
 */
@Component
export struct ListenUpSourcesPane {
  @Prop appliedWinWidthVp: number = 390;
  @Prop bottomInset: number = 20;
  @Prop @Watch('onRefreshTickChanged') refreshTick: number = 0;

  onOpenTrackMenu: (track: AudioTrackItem) => void = () => {};
  onOpenUpSpace: (source: ListenUpSourceItem) => void = () => {};
  onNeedLogin: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioTrackKey') audioTrackKey: string = '';
  @StorageLink(StorageKeys.LISTEN_UP_SOURCES_REV) @Watch('reloadSources') listenUpSourcesRev: number = 0;
  @StorageLink(StorageKeys.LISTEN_SOURCE_DETAIL_OPEN) listenSourceDetailOpen: boolean = false;
  @StorageLink(StorageKeys.LISTEN_RESET_SOURCE_DETAIL_TICK) @Watch('onResetSourceDetailTick') resetDetailTick: number = 0;

  @State private sources: ListenUpSourceItem[] = [];
  @State private manageMode: boolean = false;
  @State private addSheetOpen: boolean = false;
  @State private quickPlayingMid: number = 0;
  @State private playingAllSources: boolean = false;

  @State @Watch('syncDetailOpenFlag') private selectedSource: ListenUpSourceItem | null = null;
  @State private detailSortOrder: ListenUpSourceSortOrder = LISTEN_UP_SOURCE_SORT_PUBDATE;
  @State private detailItems: VideoCardItem[] = [];
  @State private detailLoading: boolean = false;
  @State private detailLoadingMore: boolean = false;
  @State private detailHasMore: boolean = false;
  @State private detailTotalCount: number = 0;
  @State private detailError: string = '';

  private detailPage: number = 0;
  private detailLastAid: number = 0;
  private detailLoadSeq: number = 0;
  private quickPlaySeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.sources = PrefsStore.loadListenUpSources();
    this.syncDetailOpenFlag();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.detailLoadSeq += 1;
    this.quickPlaySeq += 1;
    this.listenSourceDetailOpen = false;
  }

  private reloadSources(): void {
    if (this.listenUpSourcesRev < 0) {
      return;
    }
    this.sources = PrefsStore.loadListenUpSources();
    if (this.sources.length === 0 && this.manageMode) {
      this.manageMode = false;
    }
    if (this.selectedSource !== null) {
      const targetMid: number = this.selectedSource.mid;
      let matched: ListenUpSourceItem | null = null;
      for (let i = 0; i < this.sources.length; i++) {
        if (this.sources[i].mid === targetMid) {
          matched = this.sources[i];
          break;
        }
      }
      this.selectedSource = matched;
    }
  }

  private syncDetailOpenFlag(): void {
    const isOpen: boolean = this.selectedSource !== null;
    if (this.listenSourceDetailOpen !== isOpen) {
      this.listenSourceDetailOpen = isOpen;
    }
  }

  private onResetSourceDetailTick(): void {
    if (this.resetDetailTick > 0 && this.selectedSource !== null) {
      Haptics.soft();
      this.closeSourceDetail();
    }
  }

  private onRefreshTickChanged(): void {
    if (this.refreshTick <= 0) {
      return;
    }
    this.sources = PrefsStore.loadListenUpSources();
    if (this.selectedSource !== null) {
      void this.loadSelectedSourcePage(true);
    }
  }

  private isTrackPlayingKey(key: string): boolean {
    return this.audioActive && this.audioTrackKey === key;
  }

  private openAddSheet(): void {
    Haptics.tap();
    this.addSheetOpen = true;
  }

  private addSheetOptions(): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      SheetSize.MEDIUM,
      () => {
        this.addSheetOpen = false;
      },
      false,
      true
    );
    opts.detents = [SheetSize.MEDIUM, SheetSize.LARGE];
    return opts;
  }

  private openSourceDetail(src: ListenUpSourceItem): void {
    Haptics.tap();
    this.selectedSource = src;
    this.detailSortOrder = normalizeListenUpSourceSortOrder(src.sortOrder);
    this.detailItems = [];
    this.detailPage = 0;
    this.detailLastAid = 0;
    this.detailHasMore = false;
    this.detailTotalCount = src.totalVideos;
    this.detailError = '';
    void this.loadSelectedSourcePage(true);
  }

  private closeSourceDetail(): void {
    this.detailLoadSeq += 1;
    this.selectedSource = null;
    this.detailLoading = false;
    this.detailLoadingMore = false;
  }

  private switchDetailSortOrder(order: ListenUpSourceSortOrder): void {
    if (this.selectedSource === null || this.detailSortOrder === order) {
      return;
    }
    Haptics.tick();
    this.detailSortOrder = order;
    PrefsStore.updateListenUpSourceMeta(
      this.selectedSource.mid,
      this.detailTotalCount,
      this.selectedSource.name,
      this.selectedSource.face,
      order
    );
    void this.loadSelectedSourcePage(true);
  }

  private async loadSelectedSourcePage(reset: boolean): Promise<void> {
    const src: ListenUpSourceItem | null = this.selectedSource;
    if (src === null || src.mid <= 0) {
      return;
    }
    if (!reset && (this.detailLoadingMore || !this.detailHasMore)) {
      return;
    }
    const nextPage: number = reset ? 1 : (this.detailPage + 1);
    const reqLastAid: number = reset ? 0 : this.detailLastAid;
    const seq: number = ++this.detailLoadSeq;
    if (reset) {
      this.detailLoading = true;
      this.detailError = '';
    } else {
      this.detailLoadingMore = true;
    }
    try {
      const pageRes: UpVideosPage = await BiliUpSpaceApi.fetchUpVideosPage(
        src.mid,
        nextPage,
        this.detailSortOrder,
        '',
        reqLastAid
      );
      if (this.disposed || seq !== this.detailLoadSeq || this.selectedSource === null || this.selectedSource.mid !== src.mid) {
        return;
      }
      if (!pageRes.ok) {
        if (reset) {
          this.detailError = '获取该 UP 主投稿失败，请稍后重试';
        } else {
          Toast.err('加载更多投稿失败，请重试');
        }
        return;
      }
      const nextList: VideoCardItem[] = reset ? [] : this.detailItems.slice();
      const seenBvids: Set<string> = new Set<string>();
      for (let i = 0; i < nextList.length; i++) {
        if (nextList[i].bvid !== '') {
          seenBvids.add(nextList[i].bvid);
        }
      }
      let added: number = 0;
      for (let i = 0; i < pageRes.items.length; i++) {
        const it: VideoCardItem = pageRes.items[i];
        if (it.bvid === '' || seenBvids.has(it.bvid)) {
          continue;
        }
        seenBvids.add(it.bvid);
        nextList.push(it);
        added += 1;
      }
      this.detailItems = nextList;
      this.detailPage = nextPage;
      this.detailLastAid = pageRes.lastAid > 0 ? pageRes.lastAid : reqLastAid;
      this.detailTotalCount = pageRes.totalCount > 0 ? pageRes.totalCount : Math.max(this.detailTotalCount, nextList.length);
      this.detailHasMore = pageRes.hasMore && (reset || added > 0 || this.detailLastAid !== reqLastAid);
      if (pageRes.totalCount > 0) {
        PrefsStore.updateListenUpSourceMeta(src.mid, pageRes.totalCount, src.name, src.face, this.detailSortOrder);
      }
    } catch (_e) {
      if (!this.disposed && seq === this.detailLoadSeq) {
        if (reset) {
          this.detailError = '加载投稿异常，请检查网络后重试';
        } else {
          Toast.err('加载更多投稿失败');
        }
      }
    } finally {
      if (!this.disposed && seq === this.detailLoadSeq) {
        this.detailLoading = false;
        this.detailLoadingMore = false;
      }
    }
  }

  private playDetailByBvid(bvid: string, fallbackIdx: number): void {
    let idx: number = fallbackIdx;
    for (let i = 0; i < this.detailItems.length; i++) {
      if (this.detailItems[i].bvid === bvid) {
        idx = i;
        break;
      }
    }
    this.playDetailFromIndex(idx);
  }

  private playDetailFromIndex(startIdx: number): void {
    const src: ListenUpSourceItem | null = this.selectedSource;
    if (src === null || this.detailItems.length === 0) {
      Toast.info('暂无可连播投稿');
      return;
    }
    Haptics.tap();
    const tracks: AudioTrackItem[] = [];
    const tag: string = '来源 · ' + src.name;
    for (let i = 0; i < this.detailItems.length; i++) {
      tracks.push(buildUpSourceAudioTrack(this.detailItems[i], src.name, src.face, tag));
    }
    const safeIdx: number = Math.max(0, Math.min(tracks.length - 1, startIdx));
    const cont: AudioUpSourceContinuation = {
      kind: 'up_single',
      mid: src.mid,
      upName: src.name,
      upFace: src.face,
      order: this.detailSortOrder,
      nextPage: Math.max(2, this.detailPage + 1),
      lastAid: this.detailLastAid,
      hasMore: this.detailHasMore,
      totalCount: this.detailTotalCount
    };
    PrefsStore.updateListenUpSourceMeta(src.mid, this.detailTotalCount, src.name, src.face, this.detailSortOrder, Date.now());
    void AudioPlayerManager.shared().playUpSourceQueue(tracks, safeIdx, cont, true);
  }

  private async quickPlaySingleSource(src: ListenUpSourceItem): Promise<void> {
    if (src.mid <= 0) {
      return;
    }
    Haptics.tap();
    const seq: number = ++this.quickPlaySeq;
    this.quickPlayingMid = src.mid;
    const order: ListenUpSourceSortOrder = normalizeListenUpSourceSortOrder(src.sortOrder);
    try {
      const pageRes: UpVideosPage = await BiliUpSpaceApi.fetchUpVideosPage(src.mid, 1, order, '', 0);
      if (this.disposed || seq !== this.quickPlaySeq) {
        return;
      }
      if (!pageRes.ok || pageRes.items.length === 0) {
        Toast.err(pageRes.ok ? '该 UP 主暂无可播放视频投稿' : '获取投稿失败，请稍后重试');
        return;
      }
      const tracks: AudioTrackItem[] = [];
      const tag: string = '来源 · ' + src.name;
      for (let i = 0; i < pageRes.items.length; i++) {
        tracks.push(buildUpSourceAudioTrack(pageRes.items[i], src.name, src.face, tag));
      }
      const cont: AudioUpSourceContinuation = {
        kind: 'up_single',
        mid: src.mid,
        upName: src.name,
        upFace: src.face,
        order: order,
        nextPage: 2,
        lastAid: pageRes.lastAid,
        hasMore: pageRes.hasMore,
        totalCount: pageRes.totalCount
      };
      PrefsStore.updateListenUpSourceMeta(src.mid, pageRes.totalCount, src.name, src.face, order, Date.now());
      await AudioPlayerManager.shared().playUpSourceQueue(tracks, 0, cont, true);
      Toast.ok('已开始自动连播「' + src.name + '」的投稿');
    } catch (_e) {
      if (!this.disposed && seq === this.quickPlaySeq) {
        Toast.err('启动连播失败，请稍后重试');
      }
    } finally {
      if (!this.disposed && seq === this.quickPlaySeq) {
        this.quickPlayingMid = 0;
      }
    }
  }

  /** 将所有已添加 UP 主的最新投稿按发布时间合并，开启多来源跨页自动连播 */
  private async playAllAddedSources(): Promise<void> {
    if (this.sources.length === 0 || this.playingAllSources) {
      return;
    }
    if (this.sources.length === 1) {
      await this.quickPlaySingleSource(this.sources[0]);
      return;
    }
    Haptics.tap();
    const seq: number = ++this.quickPlaySeq;
    this.playingAllSources = true;
    const targets: ListenUpSourceItem[] = this.sources.slice(0, LISTEN_UP_SOURCE_MULTI_MAX_UPS);
    try {
      const batches: MultiUpSourceBatchInput[] = [];
      const cursors: AudioUpSourceCursor[] = [];
      // 控制并发批次（每次 3 路），兼顾起播速度与防 B 站 412 限流
      const chunkSize: number = 3;
      for (let offset = 0; offset < targets.length; offset += chunkSize) {
        const chunk: ListenUpSourceItem[] = targets.slice(offset, Math.min(targets.length, offset + chunkSize));
        const promises: Promise<UpVideosPage>[] = [];
        for (let i = 0; i < chunk.length; i++) {
          promises.push(
            BiliUpSpaceApi.fetchUpVideosPage(chunk[i].mid, 1, LISTEN_UP_SOURCE_SORT_PUBDATE, '', 0)
              .catch((): UpVideosPage => ({ items: [], hasMore: false, totalCount: 0, lastAid: 0, ok: false }))
          );
        }
        const results: UpVideosPage[] = await Promise.all(promises);
        if (this.disposed || seq !== this.quickPlaySeq) {
          return;
        }
        for (let i = 0; i < chunk.length; i++) {
          const src: ListenUpSourceItem = chunk[i];
          const res: UpVideosPage = results[i];
          if (res.ok && res.items.length > 0) {
            batches.push({ mid: src.mid, name: src.name, face: src.face, cards: res.items });
            cursors.push({
              mid: src.mid,
              name: src.name,
              face: src.face,
              nextPage: 2,
              lastAid: res.lastAid,
              hasMore: res.hasMore,
              totalCount: res.totalCount
            });
            if (res.totalCount > 0) {
              PrefsStore.updateListenUpSourceMeta(src.mid, res.totalCount);
            }
          }
        }
      }
      if (this.disposed || seq !== this.quickPlaySeq) {
        return;
      }
      const mergedCards: VideoCardItem[] = mergeMultiUpSourceCards(batches);
      if (mergedCards.length === 0) {
        Toast.err('未能获取到所选 UP 主的可用投稿');
        return;
      }
      const tracks: AudioTrackItem[] = [];
      for (let i = 0; i < mergedCards.length; i++) {
        const c: VideoCardItem = mergedCards[i];
        tracks.push(buildUpSourceAudioTrack(c, c.ownerName, c.ownerFace, '来源 · ' + c.ownerName));
      }
      let anyMore: boolean = false;
      let totalSum: number = 0;
      for (let i = 0; i < cursors.length; i++) {
        if (cursors[i].hasMore) {
          anyMore = true;
        }
        totalSum += cursors[i].totalCount;
      }
      const cont: AudioUpSourceContinuation = {
        kind: 'up_multi',
        mid: 0,
        upName: String(cursors.length) + ' 位 UP 主',
        upFace: '',
        order: LISTEN_UP_SOURCE_SORT_PUBDATE,
        nextPage: 2,
        lastAid: 0,
        hasMore: anyMore,
        totalCount: totalSum,
        multiCursors: cursors
      };
      await AudioPlayerManager.shared().playUpSourceQueue(tracks, 0, cont, true);
      Toast.ok('已开启 ' + String(cursors.length) + ' 位 UP 主最新投稿连播');
    } catch (_e) {
      if (!this.disposed && seq === this.quickPlaySeq) {
        Toast.err('获取多来源投稿失败，请稍后重试');
      }
    } finally {
      if (!this.disposed && seq === this.quickPlaySeq) {
        this.playingAllSources = false;
      }
    }
  }

  private removeSource(src: ListenUpSourceItem): void {
    Haptics.soft();
    this.sources = PrefsStore.removeListenUpSource(src.mid);
    Toast.info('已移出听视频来源「' + src.name + '」');
  }

  private moveSource(mid: number, delta: number): void {
    Haptics.tick();
    this.sources = PrefsStore.moveListenUpSource(mid, delta);
  }

  @Builder
  overviewBanner() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.headphones'))
          .fontSize(24)
          .maxFontScale(1.15)
          .fontColor([this.pal.accent])
      }
      .width(48)
      .height(48)
      .borderRadius(14)
      .backgroundColor(this.pal.accentSoft)
      .flexShrink(0)

      Column({ space: 4 }) {
        Text('听视频来源 · UP 主')
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text('添加 UP 主自动连播投稿，后台 / 锁屏也能持续听')
          .fontSize(11.5)
          .fontColor(this.pal.dim)
          .lineHeight(16.5)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Text('添加 UP 主')
        .id('listen_sources_add_btn')
        .fontSize(12.5)
        .maxFontScale(1.16)
        .maxLines(1)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.accentInk)
        .padding({ left: 13, right: 13, top: 8, bottom: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accent)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          this.openAddSheet();
        })
    }
    .id('listen_sources_banner')
    .width('100%')
    .padding(14)
    .borderRadius(Tokens.rLg)
    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
    .border(Mat.cardBorder(this.hdsOn, this.pal))
    .alignItems(VerticalAlign.Center)
  }

  private canMoveSourceUp(mid: number): boolean {
    return this.sources.length > 1 && this.sources[0].mid !== mid;
  }

  private canMoveSourceDown(mid: number): boolean {
    return this.sources.length > 1 && this.sources[this.sources.length - 1].mid !== mid;
  }

  private latestSourceOf(fallback: ListenUpSourceItem): ListenUpSourceItem {
    for (let i = 0; i < this.sources.length; i++) {
      if (this.sources[i].mid === fallback.mid) {
        return this.sources[i];
      }
    }
    return fallback;
  }

  @Builder
  sourceRowCard(src: ListenUpSourceItem) {
    Row({ space: 12 }) {
      if (src.face !== '') {
        Image(src.face)
          .width(46)
          .height(46)
          .borderRadius(23)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.pal.surface2)
          .flexShrink(0)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.headphones'))
            .fontSize(19)
            .fontColor([this.pal.accent])
        }
        .width(46)
        .height(46)
        .borderRadius(23)
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
      }

      Column({ space: 3 }) {
        Text(this.latestSourceOf(src).name)
          .fontSize(14.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(formatListenUpSourceSubtitle(this.latestSourceOf(src)))
          .fontSize(12)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      if (this.manageMode) {
        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_up'))
              .fontSize(14)
              .fontColor([this.canMoveSourceUp(src.mid) ? this.pal.fg : this.pal.dim2])
          }
          .id('listen_source_up_' + String(src.mid))
          .accessibilityText('上移 ' + src.name)
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.pal.surface2)
          .opacity(this.canMoveSourceUp(src.mid) ? 1.0 : 0.35)
          .enabled(this.canMoveSourceUp(src.mid))
          .onClick(() => {
            this.moveSource(src.mid, -1);
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(14)
              .fontColor([this.canMoveSourceDown(src.mid) ? this.pal.fg : this.pal.dim2])
          }
          .id('listen_source_down_' + String(src.mid))
          .accessibilityText('下移 ' + src.name)
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.pal.surface2)
          .opacity(this.canMoveSourceDown(src.mid) ? 1.0 : 0.35)
          .enabled(this.canMoveSourceDown(src.mid))
          .onClick(() => {
            this.moveSource(src.mid, 1);
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.trash'))
              .fontSize(14.5)
              .fontColor([Tokens.err])
          }
          .id('listen_source_remove_' + String(src.mid))
          .accessibilityText('移出 ' + src.name)
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.pal.surface2)
          .onClick(() => {
            this.removeSource(this.latestSourceOf(src));
          })
        }
        .flexShrink(0)
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.quickPlayingMid === src.mid) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(this.pal.accent)
            } else {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(15)
                .fontColor([this.pal.accent])
            }
          }
          .id('listen_source_play_' + String(src.mid))
          .accessibilityText('立即连播 ' + src.name + ' 的投稿')
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.pal.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            void this.quickPlaySingleSource(this.latestSourceOf(src));
          })

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([this.pal.dim2])
        }
        .flexShrink(0)
        .alignItems(VerticalAlign.Center)
      }
    }
    .id('listen_source_card_' + String(src.mid))
    .width('100%')
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
    .border(Mat.cardBorder(this.hdsOn, this.pal))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      if (!this.manageMode) {
        this.openSourceDetail(this.latestSourceOf(src));
      }
    })
  }

  @Builder
  detailVideoRow(item: VideoCardItem, idx: number, src: ListenUpSourceItem) {
    Row({ space: 11 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(item.cover)
          .width(74)
          .height(54)
          .borderRadius(10)
          .objectFit(ImageFit.Cover)
          .backgroundColor(this.pal.surface2)
        if (this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, 0))) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.music_fill'))
              .fontSize(17)
              .fontColor(['#FFFFFF'])
          }
          .width(74)
          .height(54)
          .borderRadius(10)
          .backgroundColor('#7A0B0D12')
        }
        if (item.duration > 0) {
          Text(Format.duration(item.duration))
            .fontSize(10)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor('#FFFFFF')
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor('#A6000000')
            .margin({ right: 4, bottom: 4 })
        }
      }
      .width(74)
      .height(54)
      .borderRadius(10)
      .clip(true)
      .flexShrink(0)

      Column({ space: 4 }) {
        Text(item.title)
          .fontSize(13.5)
          .fontWeight(this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, 0))
            ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isTrackPlayingKey(AudioPlayerManager.makeTrackKey(item.bvid, item.cid, 0))
            ? this.pal.accent
            : this.pal.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: 6 }) {
          Text(item.ownerName !== '' ? item.ownerName : src.name)
            .fontSize(11.5)
            .fontColor(this.pal.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          if (item.viewCount > 0) {
            Text('· ' + Format.count(item.viewCount) + '播放')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .maxLines(1)
              .flexShrink(0)
          }
          if (item.isChargeOnly === true) {
            Text('充电')
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(16)
          .maxFontScale(1.15)
          .fontColor([this.pal.dim])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(this.pal.surface2)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        this.onOpenTrackMenu(buildUpSourceAudioTrack(item, src.name, src.face, '来源 · ' + src.name));
      })
    }
    .id('listen_source_video_row_' + String(idx))
    .width('100%')
    .padding({ left: 10, right: 10, top: 9, bottom: 9 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
    .border(Mat.cardBorder(this.hdsOn, this.pal))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.playDetailByBvid(item.bvid, idx);
    })
  }

  @Builder
  detailView(src: ListenUpSourceItem) {
    Column({ space: 12 }) {
      // 顶部栏：返回来源 + UP 主名称（点击进空间） + 全部连播
      Row({ space: 8 }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(14)
            .fontColor([this.pal.accent])
          Text('返回来源')
            .fontSize(12.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        }
        .id('listen_source_detail_back_btn')
        .padding({ left: 10, right: 12, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.soft();
          this.closeSourceDetail();
        })

        Row({ space: 4 }) {
          Text(src.name)
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(11)
            .fontColor([this.pal.dim2])
            .flexShrink(0)
        }
        .id('listen_source_detail_title')
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          Haptics.tap();
          this.onOpenUpSpace(src);
        })

        if (this.detailItems.length > 0) {
          Text('全部连播')
            .id('listen_source_detail_play_all_btn')
            .fontSize(12)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 13, right: 13, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.playDetailFromIndex(0);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 自动续播提示 + 排序切换（最新发布 / 最多播放）
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text('最新发布')
            .id('listen_source_sort_pubdate')
            .fontSize(12)
            .maxFontScale(1.15)
            .fontWeight(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_PUBDATE ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_PUBDATE ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_PUBDATE ? this.pal.accentSoft : this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.switchDetailSortOrder(LISTEN_UP_SOURCE_SORT_PUBDATE);
            })

          Text('最多播放')
            .id('listen_source_sort_click')
            .fontSize(12)
            .maxFontScale(1.15)
            .fontWeight(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_CLICK ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_CLICK ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.detailSortOrder === LISTEN_UP_SOURCE_SORT_CLICK ? this.pal.accentSoft : this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.switchDetailSortOrder(LISTEN_UP_SOURCE_SORT_CLICK);
            })
        }
        .flexShrink(0)

        Blank()

        if (this.detailHasMore) {
          Text(this.detailLoadingMore ? '加载中...' : '加载更多')
            .id('listen_source_detail_load_more_btn')
            .fontSize(12)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .onClick(() => {
              void this.loadSelectedSourcePage(false);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.headphones'))
          .fontSize(12.5)
          .fontColor([this.pal.dim])
          .flexShrink(0)
        Text(
          '已加载 ' + String(this.detailItems.length) + ' 条' +
          (this.detailTotalCount > 0 ? (' / 共 ' + String(this.detailTotalCount) + ' 条') : '') +
          ' · 后台锁屏自动续播后续投稿'
        )
          .fontSize(11.5)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.detailLoading && this.detailItems.length === 0) {
        Column({ space: 10 }) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(this.pal.accent)
          Text('正在加载 ' + src.name + ' 的投稿...')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
        }
        .width('100%')
        .padding({ top: 52, bottom: 52 })
        .alignItems(HorizontalAlign.Center)
      } else if (this.detailItems.length === 0) {
        EmptyStateView({
          symbol: $r('sys.symbol.headphones'),
          title: this.detailError !== '' ? '加载投稿失败' : '该 UP 主暂无视频投稿',
          desc: this.detailError !== '' ? this.detailError : '可切换其他 UP 主来源或稍后再试',
          actionLabel: '重试',
          onAction: () => {
            void this.loadSelectedSourcePage(true);
          }
        })
      } else {
        Grid() {
          ForEach(this.detailItems, (item: VideoCardItem, idx: number) => {
            GridItem() {
              this.detailVideoRow(item, idx, src)
            }
          }, (item: VideoCardItem) => 'upsv_' + this.detailSortOrder + '_' + item.bvid)
        }
        .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
        .columnsGap(10)
        .rowsGap(8)
        .width('100%')

        if (this.detailHasMore) {
          Row({ space: 6 }) {
            if (this.detailLoadingMore) {
              LoadingProgress()
                .width(16)
                .height(16)
                .color(this.pal.accent)
            }
            Text(this.detailLoadingMore ? '正在加载更多投稿...' : '加载更多投稿')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
          }
          .id('listen_source_detail_bottom_more_btn')
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
          .onClick(() => {
            void this.loadSelectedSourcePage(false);
          })
        }
      }
    }
    .id('listen_source_detail_view')
    .width('100%')
  }

  @Builder
  addSheetBuilder() {
    ListenUpSourceAddSheet({
      bottomInset: this.bottomInset,
      onClose: () => {
        this.addSheetOpen = false;
      },
      onNeedLogin: () => {
        this.onNeedLogin();
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      if (this.selectedSource !== null) {
        this.detailView(this.selectedSource)
      } else {
        this.overviewBanner()

        if (this.sources.length === 0) {
          Column({ space: 14 }) {
            EmptyStateView({
              symbol: $r('sys.symbol.headphones'),
              title: '还没有添加听视频来源',
              desc: '把常听的 UP 主加入来源列表，可自动连播 TA 的全部投稿，退后台或锁屏也能持续收听音频',
              actionLabel: '添加 UP 主',
              onAction: () => {
                this.openAddSheet();
              }
            })
          }
          .id('listen_sources_empty_wrap')
          .width('100%')
        } else {
          Row({ space: 8 }) {
            Text('已添加 UP 主来源 (' + String(this.sources.length) + ')')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.sources.length >= 2 && !this.manageMode) {
              Row({ space: 4 }) {
                if (this.playingAllSources) {
                  LoadingProgress()
                    .width(12)
                    .height(12)
                    .color(this.pal.accent)
                } else {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(11.5)
                    .fontColor([this.pal.accent])
                }
                Text(this.playingAllSources ? '加载中...' : '全部连播')
                  .fontSize(12)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
              }
              .id('listen_sources_play_all_btn')
              .padding({ left: 10, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                void this.playAllAddedSources();
              })
            }

            Text(this.manageMode ? '完成' : '管理')
              .id('listen_sources_manage_btn')
              .fontSize(12.5)
              .maxFontScale(1.15)
              .fontWeight(this.manageMode ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.manageMode ? this.pal.accent : this.pal.dim)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .flexShrink(0)
              .onClick(() => {
                Haptics.tick();
                this.manageMode = !this.manageMode;
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Grid() {
            ForEach(this.sources, (src: ListenUpSourceItem) => {
              GridItem() {
                this.sourceRowCard(src)
              }
            }, (src: ListenUpSourceItem) => 'upsrc_' + String(src.mid))
          }
          .columnsTemplate(columnsTemplateOf(resolveListColumns(this.appliedWinWidthVp, 640)))
          .columnsGap(10)
          .rowsGap(8)
          .width('100%')
        }
      }

      // 独立 0x0 锚点承载「添加 UP 主到听视频来源」半模态弹窗
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.addSheetOpen, this.addSheetBuilder(), this.addSheetOptions())
    }
    .id('listen_sources_pane')
    .width('100%')
  }
}
