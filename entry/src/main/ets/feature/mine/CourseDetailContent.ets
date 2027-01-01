import { playerAudioBarExtraVp } from '../../common/SafeAreaReservePolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { BiliCourseApi } from '../../core/api/BiliCourseApi';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { CourseStageLayout, resolveCourseStageLayout } from './CourseLayoutRules';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { PlayStreamBundle } from '../../common/Types';
import { asObj } from '../../core/api/BiliApiJson';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { PlaybackTransport } from '../../core/player/PlaybackTransport';
import {
  CourseRequestScope, CourseDetail, CourseLesson, initialCourseLesson, parseCourseDetail
} from '../../core/api/PurchasedCourseRules';

/** 课堂只复用音视频轨解析与本地 DASH 服务，不进入普通稿件或番剧的历史、预热及回退链。 */
@Component
export struct CourseDetailContent {
  @Consume('stack') stack: NavPathStack;
  @StorageProp(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageProp(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;
  courseKey: string = '';
  @StorageProp('authRefreshTick') @Watch('onAccountChanged') authTick: number = 0;
  @Prop @Watch('reload') revision: number = 0;
  @Prop @Watch('onVisibilityChanged') visiblePage: boolean = true;
  @State private detail: CourseDetail = { title: '', subtitle: '', cover: '', lessons: [] };
  @State private selected: number = -1;
  @State private loading: boolean = true;
  @State private failed: boolean = false;
  @State private preparing: boolean = false;
  @State private source: string = '';
  @State private layout: CourseStageLayout = { split: false, height: 200 };
  private player: VideoController = new VideoController();
  private session: number = 0;
  private requests: CourseRequestScope = new CourseRequestScope();

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    this.stopPlayback();
  }

  private onAccountChanged(): void {
    if (!this.requests.sameAccount(BiliHttp.authIdentityTag())) {
      this.reload();
    }
  }

  private onVisibilityChanged(): void {
    if (!this.visiblePage) {
      this.stopPlayback();
    } else if (this.loading || !this.requests.sameAccount(BiliHttp.authIdentityTag())) {
      this.reload();
    }
  }

  private stopPlayback(): void {
    this.requests.invalidate();
    if (this.source !== '') {
      this.player.stop();
      this.source = '';
    }
    if (this.session > 0) {
      LocalMpdServer.shared().cancelSession(this.session);
      this.session = 0;
    }
    this.preparing = false;
  }

  private reload(): void {
    this.stopPlayback();
    this.requests.reset(BiliHttp.authIdentityTag());
    this.loading = true;
    this.failed = false;
    this.selected = -1;
    this.detail = { title: '', subtitle: '', cover: '', lessons: [] };
    if (this.visiblePage) {
      void this.loadDetail(this.requests.token());
    }
  }

  private async loadDetail(seq: number): Promise<void> {
    try {
      const res = await BiliCourseApi.detail(this.courseKey);
      if (this.requests.isStale(seq)) {
        return;
      }
      const detail = res.ok && this.requests.sameAccount(BiliHttp.authIdentityTag()) ? parseCourseDetail(res.raw) : null;
      if (detail === null) {
        this.failed = true;
        return;
      }
      this.detail = detail;
      this.selected = initialCourseLesson(detail.lessons, this.courseKey);
    } catch (_err) {
      if (!this.requests.isStale(seq)) {
        this.failed = true;
      }
    } finally {
      if (!this.requests.isStale(seq)) {
        this.loading = false;
      }
    }
  }

  private selectLesson(index: number): void {
    Haptics.tap();
    const lesson = this.detail.lessons[index];
    if (lesson === undefined || !lesson.playable) {
      if (!BiliHttp.hasLoginCookie()) {
        this.stack.pushPathByName('login', null);
      } else {
        Toast.info('当前账号暂不可播放该课时，请确认课程权益');
      }
      return;
    }
    if (!this.requests.sameAccount(BiliHttp.authIdentityTag())) {
      this.reload();
      return;
    }
    if (index === this.selected && (this.source !== '' || this.preparing)) {
      return;
    }
    this.stopPlayback();
    this.selected = index;
    this.preparing = true;
    void this.playLesson(lesson, this.requests.token());
  }

  private async playLesson(lesson: CourseLesson, seq: number): Promise<void> {
    try {
      const quality: number = 80;
      const res = await BiliCourseApi.play(lesson, quality);
      if (this.requests.isStale(seq, BiliHttp.authIdentityTag())) {
        return;
      }
      const data = res.ok && res.raw !== null ? asObj(res.raw['data']) : null;
      if (data === null) {
        if (BiliCourseApi.needsLogin(res)) {
          this.stack.pushPathByName('login', null);
        }
        return;
      }
      const bundle: PlayStreamBundle = BiliVideoApi.parsePlayUrlBundleFromData(data, quality);
      if (bundle.dashVideos.length === 0 || bundle.dashAudios.length === 0) {
        return;
      }
      const video = PlaybackTransport.pickBestVideoTrack(bundle.dashVideos, bundle.quality, 'avc');
      const audio = PlaybackTransport.pickBestAudioTrack(bundle.dashAudios, 30280);
      const server = LocalMpdServer.shared();
      const url = await server.publishDashSession(bundle, video, audio);
      const match = url.match(/\/stream_(\d+)\.mpd/);
      if (match === null) {
        return;
      }
      const sid = Number(match[1]);
      if (this.requests.isStale(seq, BiliHttp.authIdentityTag())) {
        server.cancelSession(sid);
        return;
      }
      this.session = sid;
      AudioPlayerManager.shared().pauseForVideoPlayerEntry();
      AvPlayerController.pauseActivePlayback();
      this.source = url;
    } catch (_err) {
      // 请求和代理错误统一在下方收口，过期请求不影响新课时。
    } finally {
      if (!this.requests.isStale(seq)) {
        this.preparing = false;
        if (this.source === '') {
          this.stopPlayback();
          Toast.info('课时暂时无法播放，请检查网络或课程权益后重试');
        }
      }
    }
  }

  @Builder
  stage() {
    Stack() {
      if (this.source !== '') {
        Video({ src: this.source, controller: this.player })
          .id('course_video')
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .controls(true)
          .autoPlay(true)
          .onError(() => {
            if (this.source !== '') {
              this.stopPlayback();
              Toast.info('播放失败，请点击重试');
            }
          })
      } else {
        Image(Format.imgUrl(this.detail.cover, 960))
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .opacity(0.68)
          .hitTestBehavior(HitTestMode.None)
        if (this.preparing) {
          LoadingProgress().width(36).height(36).color(Color.White)
        } else if (this.selected >= 0) {
          Button(this.detail.lessons[this.selected].playable ? '播放课时' :
            (BiliHttp.hasLoginCookie() ? '暂不可播放' : '登录后查看'))
            .id('course_play')
            .fontColor(Color.White)
            .backgroundColor('#CC17181C')
            .onClick(() => { this.selectLesson(this.selected); })
        } else {
          Text('当前课时不可用').fontColor(Color.White)
        }
      }
    }
    .width(this.layout.split ? '54%' : '100%')
    .height(this.layout.height)
    .backgroundColor(Color.Black)
    .flexShrink(0)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  catalogue() {
    List() {
      ListItem() {
        Column({ space: 6 }) {
          Text(this.detail.title)
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          if (this.detail.subtitle !== '') {
            Text(this.detail.subtitle).fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
          }
          Text('课程目录（' + String(this.detail.lessons.length) + '）')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .margin({ top: 12 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ top: 16, bottom: 10 })
      }
      ForEach(this.detail.lessons, (lesson: CourseLesson, index: number) => {
        ListItem() {
          Row({ space: 12 }) {
            Text(String(index + 1))
              .fontSize(Tokens.fsFoot)
              .fontColor(this.selected === index ? Tokens.accent : Tokens.dim2)
            Column({ space: 6 }) {
              Text(lesson.title)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.selected === index ? Tokens.accent : Tokens.fg)
              Text((!lesson.playable ? '暂不可播放  ' : (lesson.label !== '' ? lesson.label + '  ' : '')) +
                Format.duration(lesson.duration))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            SymbolGlyph(lesson.playable ? $r('sys.symbol.play_circle') : $r('sys.symbol.lock'))
              .fontColor([this.selected === index ? Tokens.accent : Tokens.dim2])
              .fontSize(18)
          }
          .id('course_lesson_' + String(lesson.id))
          .width('100%')
          .padding(12)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.selected === index ? Tokens.accentSoft : Color.Transparent)
          .onClick(() => { this.selectLesson(index); })
        }
      }, (lesson: CourseLesson) => String(lesson.id))
    }
    .id('course_catalogue')
    .layoutWeight(1)
    .padding({ left: 16, right: 16 })
  }

  build() {
    Stack() {
      if (this.loading) {
        LoadingProgress().width(36).height(36).color(Tokens.accent)
      } else if (this.failed) {
        Button('课程加载失败，点击重试')
          .id('course_retry')
          .fontColor(Tokens.accentInk)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.reload(); })
      } else {
        Flex({ direction: this.layout.split ? FlexDirection.Row : FlexDirection.Column }) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.stage()
          }
          this.catalogue()
        }
        .width('100%')
        .height('100%')
        // web_view 已扣除系统底部安全区，普通听单横条在该路由也可见。
        .padding({ bottom: playerAudioBarExtraVp(0, this.audioActive, this.audioMiniRightMode, false) })
      }
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_old: SizeOptions, size: SizeOptions) => {
      this.layout = resolveCourseStageLayout(Number(size.width), Number(size.height));
    })
  }
}
