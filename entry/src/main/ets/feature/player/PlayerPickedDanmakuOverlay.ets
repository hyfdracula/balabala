import { Format } from '../../common/Format';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import {
  computePickedDanmakuCardFrame,
  estimatePickedDanmakuCardHeight,
  PICKED_DANMAKU_CARET_HEIGHT,
  PickedDanmakuAnchor,
  PickedDanmakuCardFrame
} from '../../core/danmaku/DanmakuPinRules';

/**
 * 点选弹幕快捷互动浮卡与全舞台外部点击关闭层：
 * - 优先锚定在被点选冻结的那条弹幕正下方（底部空间不足时自动翻转至正上方），附带指向该弹幕的三角尖端；
 * - 外层全舞台透明背板承接卡片外任意单击/拖动，即刻关闭菜单并通知画布恢复该条弹幕继续滚动，
 *   绝不误触底部播控条显隐或误点穿到下方的其它弹幕；
 * - 显式固定 width（严禁仅写 maxWidth 导致横屏子行居中溢出）并包裹 WithTheme(DARK) 保障视频暗底可读性。
 */
@Component
export struct PlayerPickedDanmakuOverlay {
  @Prop progressMs: number = 0;
  @Prop isLive: boolean = false;
  @Prop senderName: string = '';
  @Prop @Watch('onAnchorReset') content: string = '';
  @Prop hasSenderHash: boolean = false;
  @Prop canLike: boolean = false;
  @Prop isLiked: boolean = false;
  @Prop likeCount: number = 0;
  @Prop stageW: number = 360;
  @Prop stageH: number = 220;
  @Prop sidePad: number = 12;
  @Prop topY: number = 14;
  @Prop topSafePad: number = 8;
  @Prop anchorValid: boolean = false;
  @Prop anchorX: number = 0;
  @Prop @Watch('onAnchorReset') anchorY: number = 0;
  @Prop anchorW: number = 0;
  @Prop anchorH: number = 0;
  @Prop anchorTapX: number = -1;
  @Prop animationSpeed: string = ANIM_SPEED_BALANCED;

  @StorageLink('accentRev') accentRev: number = 0;
  @State private measuredCardH: number = 0;

  onDismiss: () => void = () => {};
  onKeepAlive: () => void = () => {};
  onToggleLike: () => void = () => {};
  onCopy: () => void = () => {};
  onBlockWord: () => void = () => {};
  onBlockUser: () => void = () => {};
  onOpenList: () => void = () => {};
  onDisableClick: () => void = () => {};

  private onAnchorReset(): void {
    this.measuredCardH = 0;
  }

  private prelimCardWidth(): number {
    const safeW: number = Number.isFinite(this.stageW) && this.stageW > 0 ? this.stageW : 360;
    const safePad: number = Number.isFinite(this.sidePad) && this.sidePad >= 0 ? this.sidePad : 12;
    return Math.min(392, Math.max(220, safeW - safePad * 2));
  }

  private currentAnchor(): PickedDanmakuAnchor | null {
    if (!this.anchorValid || this.anchorW <= 0 || this.anchorH <= 0) {
      return null;
    }
    return {
      x: this.anchorX,
      y: this.anchorY,
      width: this.anchorW,
      height: this.anchorH,
      tapX: this.anchorTapX
    };
  }

  private cardFrame(): PickedDanmakuCardFrame {
    const estH: number = this.measuredCardH > 20
      ? this.measuredCardH
      : estimatePickedDanmakuCardHeight(
        this.prelimCardWidth(),
        this.displayText(),
        this.isLive,
        this.canLike,
        this.hasSenderHash
      );
    return computePickedDanmakuCardFrame(
      this.stageW,
      this.stageH,
      this.sidePad,
      this.topY,
      estH,
      this.currentAnchor(),
      this.topSafePad
    );
  }

  private isCompactPillMode(): boolean {
    return this.cardFrame().width < 360;
  }

  private pillPadX(): number {
    return this.isCompactPillMode() ? 7.5 : 9;
  }

  private pillGapRight(): number {
    return this.isCompactPillMode() ? 4.5 : 6;
  }

  private wrapperTopY(): number {
    const f: PickedDanmakuCardFrame = this.cardFrame();
    if (f.placement === 'below' && f.arrowOffsetX >= 0) {
      return Math.max(0, f.y - PICKED_DANMAKU_CARET_HEIGHT);
    }
    return f.y;
  }

  private displayText(): string {
    return this.isLive && this.senderName !== ''
      ? (this.senderName + '：' + this.content)
      : this.content;
  }

  private accentColor(): string {
    return this.accentRev >= 0 ? Tokens.accent : Tokens.accent;
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.TopStart }) {
        // 全舞台透明外部关闭背板：单击卡片外任意位置即刻关闭菜单并释放被冻结的弹幕，屏蔽穿透至下方舞台手势
        Column()
          .id('player_picked_dm_backdrop')
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.onDismiss();
          })
          .gesture(
            PanGesture({ fingers: 1, direction: PanDirection.All, distance: 12 })
              .onActionStart(() => {
                this.onDismiss();
              })
          )

        Column({ space: 0 }) {
          if (this.cardFrame().placement === 'below' && this.cardFrame().arrowOffsetX >= 0) {
            Stack({ alignContent: Alignment.Top }) {
              Row()
                .width(10)
                .height(10)
                .backgroundColor('#E6111827')
                .border({ width: { top: 0.6, left: 0.6 }, color: '#45FFFFFF' })
                .rotate({ angle: 45 })
                .offset({ y: 2.5 })
            }
            .id('player_picked_dm_caret_top')
            .width(14)
            .height(PICKED_DANMAKU_CARET_HEIGHT)
            .clip(true)
            .margin({ left: Math.max(0, this.cardFrame().arrowOffsetX - 7) })
            .hitTestBehavior(HitTestMode.None)
          }

          Column({ space: 7 }) {
            Row({ space: 6 }) {
              if (!this.isLive) {
                Text(Format.durationMs(this.progressMs))
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFE4EC')
                  .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor('#59FB7299')
                  .flexShrink(0)
              }
              Text(this.displayText())
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(11)
                  .fontColor(['#D9FFFFFF'])
              }
              .id('player_picked_dm_close')
              .accessibilityText('关闭弹幕选项')
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor('#2EFFFFFF')
              .flexShrink(0)
              .responseRegion({ x: -8, y: -8, width: 40, height: 40 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                this.onDismiss();
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
              if (this.canLike) {
                Row({ space: 4 }) {
                  SymbolGlyph(this.isLiked
                    ? $r('sys.symbol.hand_thumbsup_fill')
                    : $r('sys.symbol.hand_thumbsup'))
                    .fontSize(12.5)
                    .fontColor(['#FFFFFF'])
                  Text(this.likeCount > 0
                    ? Format.count(this.likeCount)
                    : (this.isLiked ? '已赞' : '点赞'))
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                }
                .id('player_picked_dm_like')
                .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                .margin({ right: this.pillGapRight(), bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isLiked ? this.accentColor() : '#42FFFFFF')
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  this.onToggleLike();
                })
              }
              Text('复制')
                .id('player_picked_dm_copy')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                .margin({ right: this.pillGapRight(), bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#38FFFFFF')
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  this.onCopy();
                })
              Text('屏蔽词')
                .id('player_picked_dm_block_word')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                .margin({ right: this.pillGapRight(), bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#80EF4444')
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  this.onBlockWord();
                })
              if (this.hasSenderHash) {
                Text('屏蔽TA')
                  .id('player_picked_dm_block_user')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                  .margin({ right: this.pillGapRight(), bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#99DC2626')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.onBlockUser();
                  })
              }
              if (!this.isLive) {
                Text('列表')
                  .id('player_picked_dm_list')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E6FFFFFF')
                  .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                  .margin({ right: this.pillGapRight(), bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#2EFFFFFF')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.onOpenList();
                  })
              }
              Text('关闭点选')
                .id('player_picked_dm_disable')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#CCFFFFFF')
                .padding({ left: this.pillPadX(), right: this.pillPadX(), top: 4.5, bottom: 4.5 })
                .margin({ bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#24FFFFFF')
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  this.onDisableClick();
                })
            }
            .width('100%')
          }
          .id('player_picked_dm_card')
          .width(this.cardFrame().width)
          .alignItems(HorizontalAlign.Start)
          .clip(true)
          .padding({ left: 12, right: 10, top: 8, bottom: 8 })
          .borderRadius(Tokens.rCard)
          .backgroundColor('#E6111827')
          .border({ width: 0.6, color: '#45FFFFFF' })
          .shadow({ radius: 14, color: '#59000000', offsetY: 4 })
          .onAreaChange((_oldVal: Area, newVal: Area) => {
            const h: number = Number(newVal.height);
            if (Number.isFinite(h) && h > 20 && Math.abs(h - this.measuredCardH) >= 1.5) {
              this.measuredCardH = Math.ceil(h);
            }
          })
          .onClick(() => {
            this.onKeepAlive();
          })

          if (this.cardFrame().placement === 'above' && this.cardFrame().arrowOffsetX >= 0) {
            Stack({ alignContent: Alignment.Top }) {
              Row()
                .width(10)
                .height(10)
                .backgroundColor('#E6111827')
                .border({ width: { bottom: 0.6, right: 0.6 }, color: '#45FFFFFF' })
                .rotate({ angle: 45 })
                .offset({ y: -5.5 })
            }
            .id('player_picked_dm_caret_bottom')
            .width(14)
            .height(PICKED_DANMAKU_CARET_HEIGHT)
            .clip(true)
            .margin({ left: Math.max(0, this.cardFrame().arrowOffsetX - 7) })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .width(this.cardFrame().width)
        .alignItems(HorizontalAlign.Start)
        .position({ x: this.cardFrame().x, y: this.wrapperTopY() })
        .transition(Motion.pillFloatTransition(this.animationSpeed))
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Default)
    }
  }
}
