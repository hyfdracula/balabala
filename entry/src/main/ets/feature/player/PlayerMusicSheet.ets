import { ArrayDataSource } from '../../common/ArrayDataSource';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { VideoBgmTrack, VideoCardItem } from '../../common/Types';
import {
  BiliMusicApi,
  VideoBgmArtist,
  VideoBgmDetail,
  buildBgmSearchKeyword,
  formatBgmCopyText,
  resolveBgmInitialTrackIndex
} from '../../core/api/BiliMusicApi';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';

/**
 * 视频详情页「发现视频音乐」原生半模态抽屉：
 * - 支持单曲与多首识别配乐快速切换（带内存级曲目详情/推荐视频缓存与异步序号防串轨）；
 * - 展示专辑封面、歌名、歌手、榜单荣誉、出处、听过次数、同款视频数、关联音乐人 UP 主；
 * - 一键「搜原曲」「复制歌名」「看原曲 MV」「官方页」以及原生列表点播/听音乐播放同款配乐视频。
 */
@Component
export struct PlayerMusicSheetView {
  @Prop @Watch('onTracksMetaChange') metaDataRev: number = 0;
  @Prop @Watch('onInitialMusicIdChange') initialMusicId: string = '';
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();

  onClose: () => void = () => {};
  onOpenVideo: (v: VideoCardItem) => void = () => {};
  onListenVideo: (v: VideoCardItem) => void = () => {};
  onSearchMusic: (keyword: string) => void = () => {};
  onOpenArtistSpace: (artist: VideoBgmArtist) => void = () => {};
  onOpenWebDetail: (url: string, title: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private selectedIdx: number = 0;
  @State private loadingDetail: boolean = false;
  @State private loadingRecommend: boolean = false;
  @State private loadError: string = '';
  @State private activeDetail: VideoBgmDetail | null = null;
  @State private recommendCount: number = 0;

  private recommendSource: ArrayDataSource<VideoCardItem> = new ArrayDataSource<VideoCardItem>();
  private detailCache: Map<string, VideoBgmDetail | null> = new Map<string, VideoBgmDetail | null>();
  private recommendCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  private listScroller: Scroller = new Scroller();
  private loadSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    const tracks: VideoBgmTrack[] = this.sheetTracks();
    this.selectedIdx = resolveBgmInitialTrackIndex(tracks, this.initialMusicId);
    this.loadActiveTrack(false);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.loadSeq += 1;
  }

  private sheetTracks(): VideoBgmTrack[] {
    return this.metaDataRev >= 0 ? this.panelData.videoBgmTracks : this.panelData.videoBgmTracks;
  }

  private activeTrack(): VideoBgmTrack | null {
    const list: VideoBgmTrack[] = this.sheetTracks();
    if (list.length === 0) {
      return null;
    }
    const idx: number = Math.max(0, Math.min(list.length - 1, this.selectedIdx));
    return list[idx];
  }

  private onTracksMetaChange(): void {
    const list: VideoBgmTrack[] = this.sheetTracks();
    if (list.length === 0) {
      this.selectedIdx = 0;
      this.activeDetail = null;
      this.syncRecommendList([]);
      return;
    }
    if (this.selectedIdx >= list.length) {
      this.selectedIdx = 0;
    }
    this.loadActiveTrack(false);
  }

  private onInitialMusicIdChange(): void {
    const list: VideoBgmTrack[] = this.sheetTracks();
    const nextIdx: number = resolveBgmInitialTrackIndex(list, this.initialMusicId);
    if (nextIdx !== this.selectedIdx) {
      this.selectedIdx = nextIdx;
      this.loadActiveTrack(false);
    }
  }

  private syncRecommendList(items: VideoCardItem[]): void {
    this.recommendCount = items.length;
    this.recommendSource.sync(
      items,
      (v: VideoCardItem) => v.bvid + '_' + String(v.cid),
      (a: VideoCardItem, b: VideoCardItem) => a.bvid === b.bvid && a.cid === b.cid && a.title === b.title
    );
  }

  private selectTrackAt(idx: number): void {
    const list: VideoBgmTrack[] = this.sheetTracks();
    if (idx < 0 || idx >= list.length || idx === this.selectedIdx) {
      return;
    }
    Haptics.tick();
    this.selectedIdx = idx;
    try {
      this.listScroller.scrollToIndex(0, false);
    } catch (_e) {
    }
    this.loadActiveTrack(false);
  }

  private loadActiveTrack(forceRefresh: boolean): void {
    const track: VideoBgmTrack | null = this.activeTrack();
    if (track === null || track.musicId === '') {
      this.loadSeq += 1;
      this.activeDetail = null;
      this.loadingDetail = false;
      this.loadingRecommend = false;
      this.loadError = '';
      this.syncRecommendList([]);
      return;
    }
    const musicId: string = track.musicId;
    const seq: number = ++this.loadSeq;
    this.loadError = '';

    const hasDetailCache: boolean = !forceRefresh && this.detailCache.has(musicId);
    const hasRecCache: boolean = !forceRefresh && this.recommendCache.has(musicId);

    if (hasDetailCache) {
      const cachedDetail: VideoBgmDetail | null | undefined = this.detailCache.get(musicId);
      this.activeDetail = cachedDetail !== undefined ? cachedDetail : null;
      this.loadingDetail = false;
    } else {
      this.activeDetail = null;
      this.loadingDetail = true;
      void BiliMusicApi.fetchBgmDetail(musicId).then((detail: VideoBgmDetail | null) => {
        if (this.disposed || seq !== this.loadSeq) {
          return;
        }
        this.detailCache.set(musicId, detail);
        this.activeDetail = detail;
        this.loadingDetail = false;
      }, () => {
        if (this.disposed || seq !== this.loadSeq) {
          return;
        }
        this.loadingDetail = false;
      });
    }

    if (hasRecCache) {
      const cachedRecs: VideoCardItem[] | undefined = this.recommendCache.get(musicId);
      this.syncRecommendList(cachedRecs !== undefined ? cachedRecs : []);
      this.loadingRecommend = false;
    } else {
      this.syncRecommendList([]);
      this.loadingRecommend = true;
      void BiliMusicApi.fetchBgmRecommendVideos(musicId, 36).then((videos: VideoCardItem[]) => {
        if (this.disposed || seq !== this.loadSeq) {
          return;
        }
        this.recommendCache.set(musicId, videos);
        this.syncRecommendList(videos);
        this.loadingRecommend = false;
      }, () => {
        if (this.disposed || seq !== this.loadSeq) {
          return;
        }
        this.loadingRecommend = false;
        this.loadError = '加载同款配乐视频失败，点击重试';
      });
    }
  }

  private resolvedTitle(): string {
    if (this.activeDetail !== null && this.activeDetail.title !== '') {
      return this.activeDetail.title;
    }
    const t: VideoBgmTrack | null = this.activeTrack();
    return t !== null ? t.title : '';
  }

  private resolvedArtist(): string {
    if (this.activeDetail !== null && this.activeDetail.originArtist !== '') {
      return this.activeDetail.originArtist;
    }
    const t: VideoBgmTrack | null = this.activeTrack();
    return t !== null ? t.actor : '';
  }

  private resolvedCover(): string {
    if (this.activeDetail !== null && this.activeDetail.coverUrl !== '') {
      return this.activeDetail.coverUrl;
    }
    const t: VideoBgmTrack | null = this.activeTrack();
    return t !== null ? t.coverUrl : '';
  }

  private resolvedJumpUrl(): string {
    const t: VideoBgmTrack | null = this.activeTrack();
    return t !== null ? t.jumpUrl : '';
  }

  private clickableArtists(): VideoBgmArtist[] {
    if (this.activeDetail === null || this.activeDetail.artists.length === 0) {
      return [];
    }
    const out: VideoBgmArtist[] = [];
    for (let i = 0; i < this.activeDetail.artists.length; i++) {
      const a: VideoBgmArtist = this.activeDetail.artists[i];
      if (a.mid > 0) {
        out.push(a);
      }
    }
    return out;
  }

  private openOfficialMv(): void {
    const d: VideoBgmDetail | null = this.activeDetail;
    if (d === null || d.mvBvid === '') {
      return;
    }
    Haptics.tap();
    const mvCard: VideoCardItem = {
      id: d.mvBvid,
      bvid: d.mvBvid,
      aid: d.mvAid,
      cid: d.mvCid,
      title: d.title,
      cover: d.coverUrl,
      ownerName: d.originArtist,
      ownerMid: d.artists.length > 0 ? d.artists[0].mid : 0,
      ownerFace: d.artists.length > 0 ? d.artists[0].face : '',
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 0,
      pubdate: 0,
      tname: '音乐',
      badgeText: 'MV',
      isLive: false,
      roomId: 0,
      progressSec: 0
    };
    this.onOpenVideo(mvCard);
  }

  build() {
    Column({ space: 0 }) {
      // 固定顶栏
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('音乐')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
              .backgroundColor(Tokens.accent)
            Text('发现视频音乐')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.sheetTracks().length > 1
            ? ('共识别到 ' + String(this.sheetTracks().length) + ' 首背景音乐 · 点击切换查看')
            : '当前视频识别背景音乐与同款配乐视频')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.resolvedJumpUrl() !== '') {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(12.5)
              .fontColor([Tokens.fg])
            Text('官方页')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
          }
          .id('player_bgm_open_web_btn')
          .height(32)
          .padding({ left: 10, right: 10 })
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            const title: string = this.resolvedTitle();
            this.onOpenWebDetail(
              this.resolvedJumpUrl(),
              title !== '' ? ('音乐详情 · ' + title) : '音乐详情'
            );
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .id('player_bgm_close_btn')
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      // 多首配乐切换胶囊条（仅在识别到 2 首及以上配乐时显示）
      if (this.sheetTracks().length > 1) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.sheetTracks(), (trk: VideoBgmTrack, idx: number) => {
              Row({ space: 5 }) {
                Text(String(idx + 1))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(idx === this.selectedIdx ? Tokens.accentInk : Tokens.dim)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ minWidth: 18, minHeight: 18 })
                  .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                  .borderRadius(9)
                  .backgroundColor(idx === this.selectedIdx ? Tokens.accent : Tokens.surface3)
                Text(trk.title)
                  .fontSize(12.5)
                  .fontWeight(idx === this.selectedIdx ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(idx === this.selectedIdx ? Tokens.accent : Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 170 })
              }
              .id('player_bgm_track_chip_' + String(idx))
              .padding({ left: 7, right: 11, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(idx === this.selectedIdx ? Tokens.accentSoft : Tokens.surface2)
              .border({
                width: idx === this.selectedIdx ? 1 : 0.5,
                color: idx === this.selectedIdx ? Tokens.accent : Tokens.lineSoft
              })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                this.selectTrackAt(idx);
              })
            }, (trk: VideoBgmTrack) => trk.musicId !== '' ? trk.musicId : ('t_' + trk.title))
          }
          .padding({ left: 16, right: 16 })
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ bottom: 8 })
      }

      // 主滚动列表（首项为音乐详情卡片与操作栏，下方为同款配乐视频虚拟化列表）
      List({ scroller: this.listScroller, space: 10 }) {
        if (this.activeTrack() !== null) {
          ListItem() {
            Column({ space: 12 }) {
              // 音乐主信息卡
              Column({ space: 12 }) {
                Row({ space: 12 }) {
                  if (this.resolvedCover() !== '') {
                    Image(this.resolvedCover())
                      .width(74)
                      .height(74)
                      .borderRadius(Tokens.rMd)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface3)
                      .flexShrink(0)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.music_fill'))
                        .fontSize(28)
                        .fontColor([Tokens.accent])
                    }
                    .width(74)
                    .height(74)
                    .borderRadius(Tokens.rMd)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                  }

                  Column({ space: 4 }) {
                    Text(this.resolvedTitle())
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .lineHeight(21)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')

                    if (this.resolvedArtist() !== '') {
                      Text(this.resolvedArtist())
                        .fontSize(12.5)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }

                    if (this.activeDetail !== null && (this.activeDetail.listenPv > 0 || this.activeDetail.relationCount > 0)) {
                      Row({ space: 8 }) {
                        if (this.activeDetail.listenPv > 0) {
                          Text(Format.count(this.activeDetail.listenPv) + '次听过')
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                            .maxLines(1)
                        }
                        if (this.activeDetail.relationCount > 0) {
                          Text(Format.count(this.activeDetail.relationCount) + '个同款视频')
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                            .maxLines(1)
                        }
                      }
                      .width('100%')
                    } else if (this.loadingDetail) {
                      Row({ space: 5 }) {
                        LoadingProgress()
                          .width(12)
                          .height(12)
                          .color(Tokens.dim2)
                        Text('正在获取曲目详情...')
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                    }
                  }
                  .layoutWeight(1)
                  .constraintSize({ minWidth: 0 })
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                // 榜单、专辑、出处与发行日期元数据标签
                if (this.activeDetail !== null && (
                  this.activeDetail.musicRank !== '' ||
                  this.activeDetail.recreationRank !== '' ||
                  this.activeDetail.album !== '' ||
                  this.activeDetail.musicSource !== '' ||
                  this.activeDetail.publishDate !== ''
                )) {
                  Column({ space: 5 }) {
                    if (this.activeDetail.musicRank !== '' || this.activeDetail.recreationRank !== '') {
                      Row({ space: 6 }) {
                        if (this.activeDetail.musicRank !== '') {
                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.flame_fill'))
                              .fontSize(10.5)
                              .fontColor([Tokens.accent])
                            Text(this.activeDetail.musicRank)
                              .fontSize(11)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Tokens.accent)
                              .maxLines(1)
                          }
                          .padding({ left: 7, right: 8, top: 3, bottom: 3 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                        }
                        if (this.activeDetail.recreationRank !== '') {
                          Text(this.activeDetail.recreationRank)
                            .fontSize(11)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accentSoft)
                            .maxLines(1)
                        }
                      }
                      .width('100%')
                    }

                    if (this.activeDetail.musicSource !== '') {
                      Text('出处：' + this.activeDetail.musicSource)
                        .fontSize(11.5)
                        .fontColor(Tokens.dim)
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }

                    if (this.activeDetail.album !== '' || this.activeDetail.publishDate !== '') {
                      Text((this.activeDetail.album !== '' ? ('专辑：《' + this.activeDetail.album + '》') : '') +
                        (this.activeDetail.album !== '' && this.activeDetail.publishDate !== '' ? ' · ' : '') +
                        (this.activeDetail.publishDate !== '' ? ('发行 ' + this.activeDetail.publishDate) : ''))
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }

                // 快捷操作栏（搜原曲 / 复制歌名 / 看原曲 MV）
                Row({ space: 8 }) {
                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.magnifyingglass'))
                      .fontSize(13)
                      .fontColor([Tokens.accentInk])
                    Text('搜原曲')
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accentInk)
                      .maxLines(1)
                  }
                  .id('player_bgm_search_btn')
                  .height(34)
                  .padding({ left: 13, right: 14 })
                  .borderRadius(17)
                  .backgroundColor(Tokens.accent)
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tap();
                    const kw: string = buildBgmSearchKeyword(this.resolvedTitle(), this.resolvedArtist());
                    if (kw !== '') {
                      this.onSearchMusic(kw);
                    }
                  })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.doc_text'))
                      .fontSize(13)
                      .fontColor([Tokens.fg])
                    Text('复制歌名')
                      .fontSize(12.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                  }
                  .id('player_bgm_copy_btn')
                  .height(34)
                  .padding({ left: 12, right: 13 })
                  .borderRadius(17)
                  .backgroundColor(Tokens.surface3)
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.soft();
                    const copyTxt: string = formatBgmCopyText(this.resolvedTitle(), this.resolvedArtist());
                    if (copyTxt !== '') {
                      Format.copyText(copyTxt);
                      Toast.ok('已复制：' + copyTxt);
                    }
                  })

                  if (this.activeDetail !== null && this.activeDetail.mvBvid !== '') {
                    Row({ space: 5 }) {
                      SymbolGlyph($r('sys.symbol.play_circle_fill'))
                        .fontSize(13)
                        .fontColor([Tokens.accent])
                      Text('原曲 MV')
                        .fontSize(12.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .maxLines(1)
                    }
                    .id('player_bgm_mv_btn')
                    .height(34)
                    .padding({ left: 12, right: 13 })
                    .borderRadius(17)
                    .backgroundColor(Tokens.accentSoft)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      this.openOfficialMv();
                    })
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border({ width: 0.5, color: Tokens.lineSoft })
              .alignItems(HorizontalAlign.Start)

              // 关联入驻音乐人 UP 主入口
              if (this.clickableArtists().length > 0) {
                Scroll() {
                  Row({ space: 8 }) {
                    ForEach(this.clickableArtists(), (artist: VideoBgmArtist) => {
                      Row({ space: 6 }) {
                        if (artist.face !== '') {
                          Image(artist.face)
                            .width(22)
                            .height(22)
                            .borderRadius(11)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface3)
                        } else {
                          Stack({ alignContent: Alignment.Center }) {
                            SymbolGlyph($r('sys.symbol.person_fill'))
                              .fontSize(11)
                              .fontColor([Tokens.dim])
                          }
                          .width(22)
                          .height(22)
                          .borderRadius(11)
                          .backgroundColor(Tokens.surface3)
                        }
                        Text(artist.name)
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                          .maxLines(1)
                        if (artist.identity !== '') {
                          Text(artist.identity)
                            .fontSize(10.5)
                            .fontColor(Tokens.dim2)
                            .maxLines(1)
                        }
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(11)
                          .fontColor([Tokens.dim2])
                      }
                      .id('player_bgm_artist_' + String(artist.mid))
                      .padding({ left: 6, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .border({ width: 0.5, color: Tokens.lineSoft })
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onOpenArtistSpace(artist);
                      })
                    }, (artist: VideoBgmArtist) => 'artist_' + String(artist.mid))
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .align(Alignment.Start)
                .scrollBar(BarState.Off)
                .width('100%')
              }

              // 同款配乐视频列表标题
              Row({ space: 6 }) {
                Text('使用该音乐的视频')
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Blank()
                if (this.recommendCount > 0) {
                  Text('精选 ' + String(this.recommendCount) + ' 条')
                    .fontSize(11.5)
                    .fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .padding({ top: 2 })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
          }
        }

        LazyForEach(this.recommendSource, (item: VideoCardItem) => {
          ListItem() {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.TopStart }) {
                Image(item.cover)
                  .width('100%')
                  .height('100%')
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface3)

                if (item.badgeText !== '') {
                  Text(item.badgeText)
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(4)
                    .backgroundColor(Tokens.accent)
                    .margin({ left: 4, top: 4 })
                }

                if (item.duration > 0) {
                  Text(Format.duration(item.duration))
                    .fontSize(9.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                    .borderRadius(4)
                    .backgroundColor('#99000000')
                    .position({ right: 4, bottom: 4 })
                }
              }
              .width(114)
              .height(66)
              .borderRadius(Tokens.rSm)
              .clip(true)
              .flexShrink(0)

              Column({ space: 4 }) {
                Text(item.title)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .lineHeight(18)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Row({ space: 8 }) {
                  if (item.ownerName !== '') {
                    Text(item.ownerName)
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  if (item.viewCount > 0) {
                    Text(Format.count(item.viewCount) + '播放')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              .layoutWeight(1)
              .height(66)
              .constraintSize({ minWidth: 0 })
              .justifyContent(FlexAlign.SpaceBetween)
              .alignItems(HorizontalAlign.Start)

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.headphones'))
                  .fontSize(14.5)
                  .fontColor([Tokens.dim])
              }
              .id('player_bgm_rec_listen_' + item.bvid)
              .accessibilityText('用听音乐播放')
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor(Tokens.surface3)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tap();
                this.onListenVideo(item);
              })
            }
            .id('player_bgm_rec_item_' + item.bvid)
            .width('100%')
            .padding(8)
            .borderRadius(Tokens.rMd)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border({ width: 0.5, color: Tokens.lineSoft })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenVideo(item);
            })
          }
        }, (item: VideoCardItem) => item.bvid + '_' + String(item.cid))

        if (this.loadingRecommend) {
          ListItem() {
            Row({ space: 8 }) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(Tokens.accent)
              Text('正在加载同款配乐视频...')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .padding({ top: 18, bottom: 24 })
            .justifyContent(FlexAlign.Center)
          }
        } else if (this.loadError !== '') {
          ListItem() {
            Column({ space: 8 }) {
              Text(this.loadError)
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Text('重新加载')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  Haptics.tap();
                  this.loadActiveTrack(true);
                })
            }
            .width('100%')
            .padding({ top: 18, bottom: 24 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.recommendCount === 0) {
          ListItem() {
            Text('暂无更多同款配乐视频，可点击上方「搜原曲」探索')
              .fontSize(12)
              .fontColor(Tokens.dim2)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 16, bottom: 24 })
          }
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
      .contentEndOffset(Math.max(18, this.bottomInset + 10))
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .cachedCount(6)
    }
    .id('player_bgm_sheet_root')
    .width('100%')
    .height('100%')
  }
}

/**
 * 发现视频音乐半模态抽屉宿主（封装 bindSheet 与内部 @Builder，避免宿主 PlayerPage 新增 @Builder）。
 */
@Component
export struct PlayerMusicSheetHost {
  @Link open: boolean;
  @Prop initialMusicId: string = '';
  @Prop metaDataRev: number = 0;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  buildSheetOpts: (open: boolean) => SheetOptions = () => ({});
  onClose: () => void = () => {};
  onOpenVideo: (v: VideoCardItem) => void = () => {};
  onListenVideo: (v: VideoCardItem) => void = () => {};
  onSearchMusic: (keyword: string) => void = () => {};
  onOpenArtistSpace: (artist: VideoBgmArtist) => void = () => {};
  onOpenWebDetail: (url: string, title: string) => void = () => {};

  @Builder
  private sheetBody() {
    PlayerMusicSheetView({
      metaDataRev: this.metaDataRev,
      initialMusicId: this.initialMusicId,
      bottomInset: this.bottomInset,
      panelData: this.panelData,
      onClose: this.onClose,
      onOpenVideo: this.onOpenVideo,
      onListenVideo: this.onListenVideo,
      onSearchMusic: this.onSearchMusic,
      onOpenArtistSpace: this.onOpenArtistSpace,
      onOpenWebDetail: this.onOpenWebDetail
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts(this.open))
  }
}
