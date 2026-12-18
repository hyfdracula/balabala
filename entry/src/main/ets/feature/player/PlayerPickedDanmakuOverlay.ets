import { Format } from '../../common/Format';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import {
  computePickedDanmakuCardFrame,
  PickedDanmakuCardFrame
} from '../../core/danmaku/DanmakuPinRules';

/**
 * 点选弹幕快捷互动浮卡与全舞台外部点击关闭层：
 * - 外层全舞台透明背板承接卡片外任意单击/拖动，即刻关闭菜单并通知画布恢复该条弹幕继续滚动，
 *   绝不误触底部播控条显隐或误点穿到下方的其它弹幕；
 * - 显式固定 width（严禁仅写 maxWidth 导致横屏子行居中溢出）并包裹 WithTheme(DARK) 保障视频暗底可读性。
 */
@Component
export struct PlayerPickedDanmakuOverlay {
  @Prop progressMs: number = 0;
  @Prop isLive: boolean = false;
  @Prop senderName: string = '';
  @Prop content: string = '';
  @Prop hasSenderHash: boolean = false;
  @Prop canLike: boolean = false;
  @Prop isLiked: boolean = false;
  @Prop likeCount: number = 0;
  @Prop stageW: number = 360;
  @Prop stageH: number = 220;
  @Prop sidePad: number = 12;
  @Prop topY: number = 14;
  @Prop animationSpeed: string = ANIM_SPEED_BALANCED;

  @StorageLink('accentRev') accentRev: number = 0;

  onDismiss: () => void = () => {};
  onKeepAlive: () => void = () => {};
  onToggleLike: () => void = () => {};
  onCopy: () => void = () => {};
  onBlockWord: () => void = () => {};
  onBlockUser: () => void = () => {};
  onOpenList: () => void = () => {};
  onDisableClick: () => void = () => {};

  private cardFrame(): PickedDanmakuCardFrame {
    return computePickedDanmakuCardFrame(this.stageW, this.stageH, this.sidePad, this.topY);
  }

  private displayText(): string {
    return this.senderName !== '' ? (this.senderName + ': ' + this.content) : this.content;
  }

  private accentColor(): ResourceColor {
    return this.accentRev >= 0 ? Tokens.accent : Tokens.accent;
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.TopStart }) {
        // 全舞台透明外部关闭背板：点击或滑动浮卡外任意位置即刻关闭并恢复该条弹幕继续滚动
        Row()
          .id('player_picked_dm_backdrop')
          .accessibilityText('点击空白处关闭弹幕选项')
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .onClick(() => {
            this.onDismiss();
          })
          .parallelGesture(
            PanGesture({ fingers: 1, direction: PanDirection.All, distance: 12 })
              .onActionStart(() => {
                this.onDismiss();
              })
          )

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
              .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
              .margin({ right: 6, bottom: 4 })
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
              .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
              .margin({ right: 6, bottom: 4 })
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
              .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
              .margin({ right: 6, bottom: 4 })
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
                .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                .margin({ right: 6, bottom: 4 })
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
                .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                .margin({ right: 6, bottom: 4 })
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
              .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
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
        .position({ x: this.cardFrame().x, y: this.cardFrame().y })
        .transition(Motion.pillFloatTransition(this.animationSpeed))
        .onClick(() => {
          this.onKeepAlive();
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Default)
    }
  }
}
