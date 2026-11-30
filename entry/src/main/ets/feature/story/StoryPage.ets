import { HdsNavDestination } from '@kit.UIDesignKit';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  PlayStreamBundle,
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoDetailModel
} from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AvPlayerController, computeVideoRenderBox, VideoRenderBox } from '../../core/player/AvPlayerController';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 沉浸式竖屏连刷 Story 模式：
 * - 上下滑动丝滑切换下一条视频（独立原生 AVPlayer 复用单 Surface 零显存泄漏）；
 * - 按「Story 模式分辨率」快速起播，右侧悬浮一键点赞 / 稍后再看 / 进详情页 / UP 主空间；
 * - 单击播放/暂停，支持自动连刷下一条。
 */
@Component
export struct StoryPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: StoryRouteParam = {};
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;

  @State private items: VideoCardItem[] = [];
  @State private currentIndex: number = 0;
  @State private isPlaying: boolean = false;
  @State private isBuffering: boolean = true;
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private likedIds: string[] = [];
  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private videoW: number = 16;
  @State private videoH: number = 9;

  private avCtrl: AvPlayerController | null = null;
  private xController: XComponentController = new XComponentController();
  private surfaceId: string = '';
  private freshIdx: number = 2;
  private sessionSeq: number = 0;

  aboutToAppear(): void {
    SafeArea.syncSystemBar(true, '#000000');
    void SafeArea.setKeepScreenOn(true);

    this.avCtrl = new AvPlayerController({
      onStateChange: (st: string) => {
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.isBuffering = false;
        }
      },
      onTimeUpdate: (ms: number) => {
        this.currentMs = ms;
      },
      onDuration: (durMs: number) => {
        if (durMs > 0) {
          this.durationMs = durMs;
        }
      },
      onBuffering: (buf: boolean) => {
        this.isBuffering = buf;
      },
      onCompleted: () => {
        if (this.currentIndex + 1 < this.items.length) {
          this.currentIndex += 1;
          void this.playItemAt(this.currentIndex);
        }
      },
      onError: (_msg: string) => {
        this.isBuffering = false;
      },
      onVideoSize: (w: number, h: number) => {
        if (w > 0 && h > 0) {
          this.videoW = w;
          this.videoH = h;
        }
      }
    });

    if (this.param.initialItems !== undefined && this.param.initialItems.length > 0) {
      this.items = this.param.initialItems.slice();
      this.currentIndex = this.param.startIndex !== undefined ? this.param.startIndex : 0;
    } else {
      void this.loadMoreFeed();
    }
  }

  aboutToDisappear(): void {
    void SafeArea.setKeepScreenOn(false);
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    if (this.avCtrl !== null) {
      void this.avCtrl.release();
      this.avCtrl = null;
    }
  }

  private async loadMoreFeed(): Promise<void> {
    const res: FeedResult = await BiliFeedApi.fetchRecommend(this.freshIdx, 14);
    this.freshIdx += 1;
    if (res.items.length > 0) {
      const merged: VideoCardItem[] = this.items.concat(res.items);
      const wasEmpty: boolean = this.items.length === 0;
      this.items = merged;
      if (wasEmpty && this.surfaceId !== '') {
        void this.playItemAt(0);
      }
    }
  }

  private async onSurfaceReady(sid: string): Promise<void> {
    this.surfaceId = sid;
    if (this.avCtrl !== null) {
      await this.avCtrl.init(sid);
    }
    if (this.items.length > 0) {
      void this.playItemAt(this.currentIndex);
    }
  }

  private async playItemAt(idx: number): Promise<void> {
    if (idx < 0 || idx >= this.items.length || this.avCtrl === null) {
      return;
    }
    const seq: number = ++this.sessionSeq;
    const item: VideoCardItem = this.items[idx];
    this.isBuffering = true;
    this.currentMs = 0;
    this.durationMs = item.duration * 1000;

    let bvid: string = item.bvid;
    let cid: number = item.cid;
    if (bvid === '' || cid <= 0) {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid !== '' ? bvid : String(item.aid));
      if (seq !== this.sessionSeq) {
        return;
      }
      if (detail !== null) {
        bvid = detail.bvid;
        cid = detail.cid;
      }
    }
    if (bvid === '' || cid <= 0) {
      this.isBuffering = false;
      return;
    }
    const storyQn: number = PrefsStore.settings().storyQuality;
    const stream: PlayStreamBundle | null = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
    if (seq !== this.sessionSeq || this.avCtrl === null) {
      return;
    }
    const directMp4: string = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, storyQn);
    if (seq !== this.sessionSeq || this.avCtrl === null) {
      return;
    }
    this.avCtrl.setMetadata(item.title, item.ownerName, item.cover, this.durationMs);
    if (stream !== null) {
      await this.avCtrl.playBundle(stream, storyQn, directMp4, 0, true);
    } else if (directMp4 !== '') {
      await this.avCtrl.loadDirectUrl(directMp4, 0);
    }
    if (idx >= this.items.length - 3) {
      void this.loadMoreFeed();
    }
  }

  private currentItem(): VideoCardItem | null {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex];
    }
    return null;
  }

  private isLiked(item: VideoCardItem): boolean {
    return this.likedIds.indexOf(item.bvid) >= 0;
  }

  private toggleLikeCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null || it.bvid === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    const next: boolean = !this.isLiked(it);
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    void BiliVideoApi.likeVideo(it.bvid, next).then((ok: boolean) => {
      if (ok) {
        if (next) {
          this.likedIds = this.likedIds.concat([it.bvid]);
          Toast.ok('点赞成功');
        } else {
          const arr: string[] = [];
          for (let i = 0; i < this.likedIds.length; i++) {
            if (this.likedIds[i] !== it.bvid) {
              arr.push(this.likedIds[i]);
            }
          }
          this.likedIds = arr;
        }
      }
    });
  }

  private openDetailCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    Haptics.tap();
    if (this.avCtrl !== null) {
      this.avCtrl.pause();
    }
    const p: PlayerRouteParam = {
      bvid: it.bvid,
      aid: it.aid,
      cid: it.cid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: it.ownerFace,
      duration: it.duration,
      startMs: this.currentMs
    };
    this.stack.pushPathByName('player', p);
  }

  private storyRenderBox(): VideoRenderBox {
    // 竖屏视频无拉伸满屏裁剪，横屏视频严格保持原比例居中播放，彻底根除竖屏拉长变形
    const mode: string = this.videoH > this.videoW ? 'fill' : 'fit';
    return computeVideoRenderBox(this.stageW, this.stageH, this.videoW, this.videoH, mode);
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Center }) {
        // 底层单一复用的 XComponent 硬件播放舞台（按视频真实分辨率自适应，零拉伸）
        XComponent({
          id: 'balabala_story_surface',
          type: XComponentType.SURFACE,
          controller: this.xController
        })
          .width(this.storyRenderBox().w)
          .height(this.storyRenderBox().h)
          .onLoad(() => {
            const sid: string = this.xController.getXComponentSurfaceId();
            void this.onSurfaceReady(sid);
          })

        // 上下滑动翻页控制层（透明手势 + 封面/文案叠层）
        if (this.items.length > 0) {
          Swiper() {
            ForEach(this.items, (item: VideoCardItem, idx: number) => {
              Stack({ alignContent: Alignment.BottomStart }) {
                // 非当前或缓冲前显示高清封面
                if (idx !== this.currentIndex || this.isBuffering) {
                  Image(item.cover)
                    .width('100%')
                    .height('100%')
                    .objectFit(ImageFit.Contain)
                    .backgroundColor('#000000')
                }

                // 单击播放/暂停透明层
                Row()
                  .width('100%')
                  .height('100%')
                  .onClick(() => {
                    Haptics.tap();
                    if (this.avCtrl !== null) {
                      this.avCtrl.togglePlayPause();
                    }
                  })

                // 暂停大图标提示
                if (idx === this.currentIndex && !this.isPlaying && !this.isBuffering) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.play_fill'))
                      .fontSize(38)
                      .fontColor(['#E6FFFFFF'])
                  }
                  .width(72)
                  .height(72)
                  .borderRadius(36)
                  .backgroundColor('#66000000')
                  .position({ x: '41%', y: '44%' })
                  .hitTestBehavior(HitTestMode.None)
                }

                // 底部渐变信息 + 右侧互动悬浮栏
                Row({ space: 12 }) {
                  Column({ space: 6 }) {
                    Row({ space: 8 }) {
                      if (item.ownerFace !== '') {
                        Image(item.ownerFace)
                          .width(34)
                          .height(34)
                          .borderRadius(17)
                          .objectFit(ImageFit.Cover)
                          .border({ width: 1.5, color: '#CCFFFFFF' })
                      }
                      Text('@' + item.ownerName)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                    }
                    .onClick(() => {
                      if (item.ownerMid > 0) {
                        Haptics.tap();
                        const up: UpSpaceRouteParam = { mid: item.ownerMid, name: item.ownerName, face: item.ownerFace };
                        this.stack.pushPathByName('up_space', up);
                      }
                    })

                    Text(item.title)
                      .fontSize(Tokens.fsSub)
                      .fontColor('#F2FFFFFF')
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .lineHeight(21)

                    Text(Format.count(item.viewCount) + '播放 · ' + Format.duration(item.duration) + ' · 上下滑切换')
                      .fontSize(11.5)
                      .fontColor('#B3FFFFFF')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Column({ space: 16 }) {
                    Column({ space: 4 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.hand_thumbsup_fill'))
                          .fontSize(22)
                          .fontColor([this.isLiked(item) ? Tokens.accent : '#FFFFFF'])
                      }
                      .width(46)
                      .height(46)
                      .borderRadius(23)
                      .backgroundColor('#59000000')
                      Text(item.likeCount > 0 ? Format.count(item.likeCount) : '点赞')
                        .fontSize(11)
                        .fontColor('#FFFFFF')
                    }
                    .onClick(() => { this.toggleLikeCurrent(); })

                    Column({ space: 4 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.clock'))
                          .fontSize(21)
                          .fontColor(['#FFFFFF'])
                      }
                      .width(46)
                      .height(46)
                      .borderRadius(23)
                      .backgroundColor('#59000000')
                      Text('稍后再看').fontSize(11).fontColor('#FFFFFF')
                    }
                    .onClick(() => {
                      if (!BiliHttp.hasLoginCookie()) {
                        Toast.info('登录后即可加入稍后再看');
                        return;
                      }
                      void BiliVideoApi.addWatchLater(item.bvid).then((ok: boolean) => {
                        if (ok) {
                          Haptics.success();
                          Toast.ok('已加入稍后再看');
                        }
                      });
                    })

                    Column({ space: 4 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.info_circle'))
                          .fontSize(21)
                          .fontColor(['#FFFFFF'])
                      }
                      .width(46)
                      .height(46)
                      .borderRadius(23)
                      .backgroundColor('#59000000')
                      Text('详情页').fontSize(11).fontColor('#FFFFFF')
                    }
                    .onClick(() => { this.openDetailCurrent(); })
                  }
                  .alignItems(HorizontalAlign.Center)
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 44, bottom: this.bottomInset + 22 })
                .alignItems(VerticalAlign.Bottom)
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], ['#C4000000', 1.0]]
                })

                // 底部极细进度线
                if (idx === this.currentIndex && this.durationMs > 0) {
                  Row() {
                    Row()
                      .width(Math.min(100, Math.max(0, Math.round((this.currentMs / this.durationMs) * 100))) + '%')
                      .height(2.5)
                      .backgroundColor(Tokens.accent)
                  }
                  .width('100%')
                  .height(2.5)
                  .backgroundColor('#33FFFFFF')
                }
              }
              .width('100%')
              .height('100%')
            }, (item: VideoCardItem) => item.id)
          }
          .index(this.currentIndex)
          .vertical(true)
          .loop(false)
          .indicator(false)
          .width('100%')
          .height('100%')
          .onChange((idx: number) => {
            this.currentIndex = idx;
            Haptics.soft();
            void this.playItemAt(idx);
          })
        } else {
          LoadingProgress().width(36).height(36).color('#FFFFFF')
        }

        if (this.isBuffering) {
          LoadingProgress().width(34).height(34).color('#FFFFFF').hitTestBehavior(HitTestMode.None)
        }

        // 左上角悬浮返回 + Story 标签
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(20)
              .fontColor(['#FFFFFF'])
          }
          .width(38)
          .height(38)
          .borderRadius(19)
          .backgroundColor('#66000000')
          .onClick(() => {
            Haptics.tap();
            this.stack.pop();
          })

          Text('Story 竖屏连刷')
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
        }
        .position({ x: 16, y: this.topInset + 10 })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .clip(true)
      .backgroundColor('#000000')
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100 && Number.isFinite(h) && h > 100) {
          this.stageW = w;
          this.stageH = h;
        }
      })
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor('#000000')
  }
}
