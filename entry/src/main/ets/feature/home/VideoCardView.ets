import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import { VideoCardItem } from '../../common/Types';

/**
 * 自适应视频卡片组件：
 * - columns === 1：精致横排长条卡（大封面 + 完整标题 + 清晰数据）
 * - columns === 2：经典双列卡（16:9 封面 + 角标 + 2 行标题 + ⋯ 玻璃锚点菜单）
 * - columns === 3：紧凑三列卡（干净克制、零溢出，手机端也能轻松同屏浏览更多内容）
 */
@Component
export struct VideoCardView {
  @Prop item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop columns: number = 2;
  @Prop largeCover: boolean = false;
  @Prop entered: boolean = true;
  @Prop distanceVp: number = 0;
  @Prop enableBloom: boolean = false;
  onOpen: (item: VideoCardItem, geoId: string) => void = () => {};
  onWatchLater: (item: VideoCardItem) => void = () => {};
  onOpenUp: (item: VideoCardItem) => void = () => {};
  onBlockUp: (item: VideoCardItem) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';

  @State private pressing: boolean = false;
  @State private menuOpen: boolean = false;

  private geoKey(): string {
    return this.item.bvid !== '' ? ('v_' + this.item.bvid) : ('live_' + this.item.roomId);
  }

  @Builder
  moreMenuBuilder() {
    Column({ space: 2 }) {
      if (!this.item.isLive && this.item.bvid !== '') {
        this.menuActionRow($r('sys.symbol.clock'), '加入稍后再看', Tokens.fg, () => {
          this.menuOpen = false;
          this.onWatchLater(this.item);
        })
      }
      if (this.item.ownerMid > 0) {
        this.menuActionRow($r('sys.symbol.person'), '进入 UP 主空间', Tokens.fg, () => {
          this.menuOpen = false;
          this.onOpenUp(this.item);
        })
        this.menuActionRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
          this.menuOpen = false;
          this.onBlockUp(this.item);
        })
      }
    }
    .width(172)
    .padding(6)
  }

  @Builder
  menuActionRow(sym: Resource, label: string, ink: string, action: () => void) {
    Row({ space: 10 }) {
      SymbolGlyph(sym)
        .fontSize(16)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontColor(ink)
        .fontWeight(FontWeight.Medium)
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(Tokens.rMd)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  @Builder
  coverBox(radius: number, aspect: number) {
    Stack({ alignContent: Alignment.BottomStart }) {
      Image(this.item.cover)
        .width('100%')
        .aspectRatio(aspect)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Tokens.surface2)
        .borderRadius(radius)
        .geometryTransition(Motion.geoId(this.geoKey()), { follow: false })

      // 底部微暗渐变蒙层，保证时长与播放量在明亮封面下依然清晰可读
      Row()
        .width('100%')
        .height(this.columns >= 3 ? 28 : 38)
        .borderRadius({ bottomLeft: radius, bottomRight: radius })
        .linearGradient({
          angle: 180,
          colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
        })
        .hitTestBehavior(HitTestMode.None)

      Row() {
        if (this.item.isLive) {
          Row({ space: 3 }) {
            Row()
              .width(5)
              .height(5)
              .borderRadius(3)
              .backgroundColor('#FFFFFF')
            Text('直播')
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
        } else if (this.columns < 3 && this.item.viewCount > 0) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.play_circle'))
              .fontSize(11)
              .fontColor(['#F2FFFFFF'])
            Text(Format.count(this.item.viewCount))
              .fontSize(10.5)
              .fontColor('#F2FFFFFF')
          }
        }
        Blank()
        if (!this.item.isLive && this.item.duration > 0) {
          Text(Format.duration(this.item.duration))
            .fontSize(this.columns >= 3 ? 9.5 : 10.5)
            .fontColor('#FFFFFF')
            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor('#80000000')
        }
      }
      .width('100%')
      .padding({ left: 6, right: 6, bottom: 5 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.None)

      if (this.item.badgeText !== '' && !this.item.isLive && this.columns < 3) {
        Text(this.item.badgeText)
          .fontSize(9.5)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor('#CCFB7299')
          .position({ x: 6, y: 6 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
  }

  private enterStartScale(): number {
    if (this.itemEnterAnim === 'glow') {
      return 0.992;
    }
    if (this.itemEnterAnim === 'float') {
      return 1.0;
    }
    return Motion.CARD_BLOOM_SCALE_START;
  }

  private enterStartLift(): number {
    if (this.itemEnterAnim === 'glow') {
      return 4;
    }
    if (this.itemEnterAnim === 'float') {
      return 22;
    }
    return Motion.CARD_BLOOM_LIFT_VP;
  }

  build() {
    if (this.largeCover) {
      // 大封面单列沉浸卡片（16:9 宽幅大封面）
      Column() {
        this.coverBox(Tokens.rMd, 1.77)

        Row({ space: 10 }) {
          if (this.item.ownerFace !== '') {
            Image(this.item.ownerFace)
              .width(34)
              .height(34)
              .borderRadius(17)
              .objectFit(ImageFit.Cover)
              .backgroundColor(Tokens.surface2)
          }
          Column({ space: 4 }) {
            Text(this.item.title)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(2)
              .lineHeight(20)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Row({ space: 6 }) {
              Text(this.item.ownerName + (this.item.viewCount > 0 ? (' · ' + Format.count(this.item.viewCount) + '播放') : ''))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                  .fontSize(14)
                  .fontColor([Tokens.dim2])
              }
              .width(24)
              .height(24)
              .borderRadius(Tokens.rPill)
              .onClick(() => {
                Haptics.tap();
                this.menuOpen = true;
              })
              .bindPopup(
                this.menuOpen,
                Mat.popupOpts(
                  this.hdsOn,
                  () => { this.moreMenuBuilder(); },
                  Placement.BottomRight,
                  { x: 0, y: 4 },
                  (visible: boolean) => { this.menuOpen = visible; },
                  16,
                  Motion.popupMenuTransition(this.motionMode, true)
                )
              )
            }
            .width('100%')
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 12, right: 10, top: 10, bottom: 12 })
        .alignItems(VerticalAlign.Top)
      }
      .width('100%')
      .borderRadius(Tokens.rLg)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.enableBloom ? (this.entered ? 1 : 0) : 1)
      .animation(this.enableBloom && this.entered ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode) : null)
      .scale({
        x: this.pressing ? 0.97 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1),
        y: this.pressing ? 0.97 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1)
      })
      .translate({ y: this.enableBloom && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.pressing
        ? Motion.flagshipSnappy()
        : (this.enableBloom && this.entered ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode) : Motion.flagshipSnappy()))
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) {
          this.pressing = true;
        } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
          this.pressing = false;
        }
      })
      .onClick(() => {
        Haptics.tap();
        this.onOpen(this.item, this.geoKey());
      })
    } else if (this.columns === 1) {
      // 单列长条精致卡片
      Row({ space: 12 }) {
        Column() {
          this.coverBox(Tokens.rMd, 1.6)
        }
        .width(148)
        .flexShrink(0)

        Column({ space: 6 }) {
          Text(this.item.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(2)
            .lineHeight(20)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Blank()

          Row({ space: 6 }) {
            Text(this.item.ownerName)
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (!this.item.isLive && this.item.viewCount > 0) {
              Text(Format.count(this.item.viewCount) + '播放')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                .fontSize(14)
                .fontColor([Tokens.dim2])
            }
            .width(24)
            .height(24)
            .borderRadius(Tokens.rPill)
            .onClick(() => {
              Haptics.tap();
              this.menuOpen = true;
            })
            .bindPopup(
              this.menuOpen,
              Mat.popupOpts(
                this.hdsOn,
                () => {
                  this.moreMenuBuilder();
                },
                Placement.BottomRight,
                { x: 0, y: 4 },
                (visible: boolean) => {
                  this.menuOpen = visible;
                },
                16,
                Motion.popupMenuTransition(this.motionMode, true)
              )
            )
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .height(92)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding(10)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .opacity(this.enableBloom ? (this.entered ? 1 : 0) : 1)
      .animation(this.enableBloom && this.entered ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode) : null)
      .scale({
        x: this.pressing ? 0.97 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1),
        y: this.pressing ? 0.97 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1)
      })
      .translate({ y: this.enableBloom && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.pressing
        ? Motion.flagshipSnappy()
        : (this.enableBloom && this.entered ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode) : Motion.flagshipSnappy()))
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) {
          this.pressing = true;
        } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
          this.pressing = false;
        }
      })
      .onClick(() => {
        Haptics.tap();
        this.onOpen(this.item, this.geoKey());
      })
    } else {
      // 双列卡 / 三列卡
      Column() {
        this.coverBox(this.columns >= 3 ? Tokens.rSm : Tokens.rMd, this.columns >= 3 ? 1.55 : 1.72)

        Column({ space: this.columns >= 3 ? 4 : 5 }) {
          Text(this.item.title)
            .fontSize(this.columns >= 3 ? 12 : 13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(2)
            .lineHeight(this.columns >= 3 ? 16.5 : 18.5)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .height(this.columns >= 3 ? 33 : 37)

          Row({ space: 4 }) {
            Text(this.item.ownerName)
              .fontSize(this.columns >= 3 ? 10.5 : 11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.columns < 3) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
              }
              .width(22)
              .height(22)
              .borderRadius(Tokens.rPill)
              .onClick(() => {
                Haptics.tap();
                this.menuOpen = true;
              })
              .bindPopup(
                this.menuOpen,
                Mat.popupOpts(
                  this.hdsOn,
                  () => {
                    this.moreMenuBuilder();
                  },
                  Placement.BottomRight,
                  { x: 0, y: 4 },
                  (visible: boolean) => {
                    this.menuOpen = visible;
                  },
                  16,
                  Motion.popupMenuTransition(this.motionMode, true)
                )
              )
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({
          left: this.columns >= 3 ? 6 : 9,
          right: this.columns >= 3 ? 6 : 8,
          top: this.columns >= 3 ? 6 : 8,
          bottom: this.columns >= 3 ? 7 : 9
        })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .borderRadius(this.columns >= 3 ? Tokens.rMd : Tokens.rCard)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border(Mat.cardBorder(this.hdsOn))
      .shadow(Mat.cardShadow(this.hdsOn))
      .clip(true)
      .opacity(this.enableBloom ? (this.entered ? 1 : 0) : 1)
      .animation(this.enableBloom && this.entered ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode) : null)
      .scale({
        x: this.pressing ? 0.96 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1),
        y: this.pressing ? 0.96 : (this.enableBloom && !this.entered ? this.enterStartScale() : 1)
      })
      .translate({ y: this.enableBloom && !this.entered ? this.enterStartLift() : 0 })
      .animation(this.pressing
        ? Motion.flagshipSnappy()
        : (this.enableBloom && this.entered ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode) : Motion.flagshipSnappy()))
      .onTouch((e: TouchEvent) => {
        if (e.type === TouchType.Down) {
          this.pressing = true;
        } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
          this.pressing = false;
        }
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            Haptics.long();
            this.menuOpen = true;
          })
      )
      .onClick(() => {
        Haptics.tap();
        this.onOpen(this.item, this.geoKey());
      })
    }
  }
}
