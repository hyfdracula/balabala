import { BiliCourseApi } from '../../core/api/BiliCourseApi';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Tokens } from '../../common/Tokens';
import { WebRouteParam } from '../../common/Types';
import { BiliHttp, HttpJsonResult } from '../../core/net/BiliHttp';
import {
  CourseRequestScope, PAID_COURSE_LIST_URL, PurchasedCourse, PurchasedCoursePage, parsePurchasedCoursePage
} from '../../core/api/PurchasedCourseRules';

@Component
export struct PurchasedCoursesEntry {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @State private showing: boolean = false;
  private options: SheetOptions = {};

  private sheetOptions(): SheetOptions {
    if (this.showing) {
      this.options = Mat.sheetOpts(this.hdsOn, BiliHttp.hasLoginCookie() ? '74%' : SheetSize.FIT_CONTENT, () => {
        this.showing = false;
      });
    }
    return this.options;
  }

  @Builder
  courses() {
    PurchasedCoursesSheet({
      onLogin: () => {
        this.showing = false;
        this.stack.pushPathByName('login', null);
      },
      onOpen: (param: WebRouteParam) => {
        this.showing = false;
        this.stack.pushPathByName('web_view', param);
      }
    })
  }

  build() {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.play_square'))
        .fontSize(14)
        .maxFontScale(1.15)
        .fontColor([Tokens.accent])
      Text('已购课程')
        .fontSize(Tokens.fsCaption)
        .fontWeight(FontWeight.Medium)
        .maxFontScale(1.2)
        .maxLines(1)
        .fontColor(Tokens.accent)
      Row().width(0).height(0)
        .bindSheet($$this.showing, this.courses(), this.sheetOptions())
    }
    .id('mine_purchased_courses')
    .padding({ left: 10, right: 6, top: 6, bottom: 6 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Tokens.accentSoft)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      Haptics.tap();
      this.showing = true;
    })
  }
}

@Component
struct PurchasedCoursesSheet {
  onLogin: () => void = () => {};
  onOpen: (param: WebRouteParam) => void = () => {};
  @StorageLink('authRefreshTick') @Watch('reload') authTick: number = 0;
  @State private items: PurchasedCourse[] = [];
  @State private hasMore: boolean = false;
  @State private loading: boolean = false;
  @State private failed: boolean = false;
  @State private loginRequired: boolean = false;
  private requests: CourseRequestScope = new CourseRequestScope();
  private page: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    this.requests.invalidate();
  }

  private reload(): void {
    this.requests.reset(BiliHttp.authIdentityTag());
    this.page = 0;
    this.items = [];
    this.hasMore = false;
    this.failed = false;
    this.loading = false;
    this.loginRequired = !BiliHttp.hasLoginCookie();
    if (!this.loginRequired) {
      void this.loadNext();
    }
  }

  private async loadNext(): Promise<void> {
    if (this.loading) {
      return;
    }
    this.requests.invalidate();
    const seq = this.requests.token();
    if (!this.requests.sameAccount(BiliHttp.authIdentityTag())) {
      this.reload();
      return;
    }
    const next = this.page + 1;
    this.loading = true;
    this.failed = false;
    try {
      const res: HttpJsonResult = await BiliCourseApi.paid(next);
      if (this.requests.isStale(seq)) {
        return;
      }
      if (!this.requests.sameAccount(BiliHttp.authIdentityTag())) {
        this.reload();
        return;
      }
      if (BiliCourseApi.needsLogin(res)) {
        this.items = [];
        this.loginRequired = true;
        return;
      }
      const result: PurchasedCoursePage | null = res.ok ? parsePurchasedCoursePage(res.raw, next, this.items) : null;
      if (result === null) {
        this.failed = true;
        return;
      }
      this.items = result.items;
      this.hasMore = result.hasMore;
      this.page = next;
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

  @Builder
  courseRow(item: PurchasedCourse) {
    Row({ space: 12 }) {
      if (item.cover !== '') {
        Image(Format.imgUrl(item.cover, 320))
          .width('30%')
          .aspectRatio(1.6)
          .borderRadius(Tokens.rSm)
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)
      }
      Column({ space: 5 }) {
        Text(item.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.subtitle !== '') {
          Text(item.subtitle)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      if (item.url !== '') {
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
      }
    }
    .id('mine_course_item_' + String(item.id))
    .width('100%')
    .padding({ top: 12, bottom: 12 })
    .enabled(item.url !== '')
    .onClick(() => {
      Haptics.tap();
      this.onOpen({ url: item.url, title: item.title });
    })
  }

  @Builder
  loadControl() {
    if (this.loading) {
      LoadingProgress().width(32).height(32).color(Tokens.accent)
    } else if (this.failed || this.hasMore) {
      Text(this.failed ? '课程加载失败，点击重试' : '加载更多课程')
        .id('mine_courses_load')
        .fontSize(Tokens.fsFoot)
        .fontColor(Tokens.accent)
        .padding(12)
        .onClick(() => { void this.loadNext(); })
    } else if (this.items.length === 0) {
      Text('当前账号暂无已购课程').fontSize(Tokens.fsBody).fontColor(Tokens.dim)
    }
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('已购课程')
          .fontSize(Tokens.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        if (!this.loginRequired) {
          Text('网页版')
            .id('mine_courses_web')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.accent)
            .padding(8)
            .onClick(() => { this.onOpen({ url: PAID_COURSE_LIST_URL, title: '已购课程' }); })
        }
      }
      .width('100%')
      if (this.loginRequired) {
        Text('登录购买课程的 B 站账号，即可查看已购课程。')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.dim)
          .width('100%')
        Button('去登录')
          .id('mine_courses_login')
          .width('100%')
          .margin({ top: 10, bottom: 12 })
          .backgroundColor(Tokens.accent)
          .fontColor(Tokens.accentInk)
          .onClick(() => { this.onLogin(); })
      } else if (this.items.length === 0) {
        Column() {
          this.loadControl()
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List() {
          ForEach(this.items, (item: PurchasedCourse) => {
            ListItem() { this.courseRow(item) }
          }, (item: PurchasedCourse) => String(item.id))
          if (this.hasMore || this.failed || this.loading) {
            ListItem() {
              Row() { this.loadControl() }
                .width('100%')
                .justifyContent(FlexAlign.Center)
            }
          }
        }
        .id('mine_courses_list')
        .width('100%')
        .layoutWeight(1)
        .divider({ strokeWidth: 0.5, color: Tokens.lineSoft })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.PARENT_FIRST })
      }
    }
    .width('100%')
    .height(this.loginRequired ? 'auto' : '100%')
    .padding({ left: 20, right: 20, top: 14, bottom: 22 })
  }
}
