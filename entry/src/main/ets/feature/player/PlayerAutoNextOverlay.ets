import { Haptics } from '../../common/Haptics';
import { Motion } from '../../common/Motion';
import { Tokens } from '../../common/Tokens';
import {
  PlayerAutoNextBannerMode,
  PlayerAutoNextTargetKind,
  formatAutoNextActionLabel,
  formatAutoNextHeadline,
  resolveAutoNextCardWidthVp
} from './PlayerAutoNextRules';

/**
 * 播放舞台中央的播完自动连播预告 / 评论阅读暂缓浮卡：
 * - 尺寸严格包裹卡片自身（绝不铺满全舞台），不拦截舞台其余区域手势与顶底控制条；
 * - 外层固定 WithTheme(DARK) + 深色高对比玻璃底板，适配亮/暗视频尾帧与深/浅系统主题；
 * - 倒计时态提供「取消」「立即播放」「关闭自动连播」；评论暂缓态提供「重播」「播放下一个」「关闭」。
 */
@Component
export struct PlayerAutoNextOverlay {
  @Prop mode: PlayerAutoNextBannerMode = 'countdown';
  @Prop targetKind: PlayerAutoNextTargetKind = 'related';
  @Prop nextTitle: string = '';
  @Prop remainSec: number = 5;
  @Prop isRandom: boolean = false;
  @Prop stageW: number = 360;
  @Prop stageH: number = 220;
  @Prop animationSpeed: string = 'balanced';

  onPlayNextNow: () => void = () => {};
  onDismiss: () => void = () => {};
  onReplayCurrent: () => void = () => {};
  onDisableAutoPlayNext: () => void = () => {};

  private cardWidthVp(): number {
    return resolveAutoNextCardWidthVp(this.stageW);
  }

  private headlineText(): string {
    return formatAutoNextHeadline(this.mode, this.remainSec, this.targetKind, this.isRandom);
  }

  private primaryActionLabel(): string {
    return formatAutoNextActionLabel(this.mode, this.targetKind);
  }

  private isCompactWidth(): boolean {
    return this.cardWidthVp() < 268;
  }

  private isCompactHeight(): boolean {
    return this.stageH > 0 && this.stageH < 280;
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column({ space: (this.isCompactWidth() || this.isCompactHeight()) ? 5 : 8 }) {
        // 顶行：状态图标 + 倒计时/暂缓文案 + 关闭键
        Row({ space: 6 }) {
          SymbolGlyph(this.mode === 'deferred'
            ? $r('sys.symbol.message_fill')
            : $r('sys.symbol.forward_end_fill'))
            .fontSize(12.5)
            .maxFontScale(1.15)
            .fontColor([this.mode === 'deferred' ? '#FFD666' : Tokens.accent])
            .flexShrink(0)

          Text(this.headlineText())
            .id('player_auto_next_headline')
            .fontSize(this.isCompactWidth() ? 11.5 : 12.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontColor(['#CCFFFFFF'])
          }
          .id('player_auto_next_dismiss_btn')
          .accessibilityText(this.mode === 'countdown' ? '取消自动连播' : '关闭暂缓提示')
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#24FFFFFF')
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
          .onClick(() => {
            Haptics.tap();
            this.onDismiss();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 中行：下一视频标题单行预览
        if (this.nextTitle !== '') {
          Text(this.nextTitle)
            .id('player_auto_next_title')
            .fontSize(this.isCompactWidth() ? 11 : 11.5)
            .maxFontScale(1.15)
            .fontColor('#CCFFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        // 底行：操作按钮组
        Row({ space: this.isCompactWidth() ? 6 : 8 }) {
          if (this.mode === 'countdown') {
            Text('取消')
              .id('player_auto_next_cancel_btn')
              .fontSize(this.isCompactWidth() ? 11 : 11.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F2FFFFFF')
              .maxLines(1)
              .padding({
                left: this.isCompactWidth() ? 10 : 12,
                right: this.isCompactWidth() ? 10 : 12,
                top: this.isCompactHeight() ? 4.5 : 5.5,
                bottom: this.isCompactHeight() ? 4.5 : 5.5
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#29FFFFFF')
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                this.onDismiss();
              })

            if (this.targetKind === 'related') {
              Text('不再连播')
                .id('player_auto_next_disable_btn')
                .fontSize(this.isCompactWidth() ? 11 : 11.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#D9FFFFFF')
                .maxLines(1)
                .padding({
                  left: this.isCompactWidth() ? 9 : 11,
                  right: this.isCompactWidth() ? 9 : 11,
                  top: this.isCompactHeight() ? 4.5 : 5.5,
                  bottom: this.isCompactHeight() ? 4.5 : 5.5
                })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#1FFFFFFF')
                .border({ width: 0.5, color: '#33FFFFFF' })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.onDisableAutoPlayNext();
                })
            }
          } else {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
                .fontSize(11)
                .maxFontScale(1.15)
                .fontColor(['#F2FFFFFF'])
              Text('重播')
                .fontSize(this.isCompactWidth() ? 11 : 11.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#F2FFFFFF')
                .maxLines(1)
            }
            .id('player_auto_next_replay_btn')
            .padding({
              left: this.isCompactWidth() ? 10 : 12,
              right: this.isCompactWidth() ? 10 : 12,
              top: this.isCompactHeight() ? 4.5 : 5.5,
              bottom: this.isCompactHeight() ? 4.5 : 5.5
            })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#29FFFFFF')
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onReplayCurrent();
            })
          }

          Blank()

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontColor(['#FFFFFF'])
            Text(this.primaryActionLabel())
              .fontSize(this.isCompactWidth() ? 11 : 11.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
          }
          .id('player_auto_next_play_btn')
          .padding({
            left: this.isCompactWidth() ? 11 : 13,
            right: this.isCompactWidth() ? 11 : 13,
            top: this.isCompactHeight() ? 4.5 : 5.5,
            bottom: this.isCompactHeight() ? 4.5 : 5.5
          })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onPlayNextNow();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .id('player_auto_next_card')
      .width(this.cardWidthVp())
      .padding({
        left: this.isCompactWidth() ? 10 : 12,
        right: this.isCompactWidth() ? 10 : 12,
        top: this.isCompactHeight() ? 7.5 : 10,
        bottom: this.isCompactHeight() ? 7.5 : 10
      })
      .borderRadius(Tokens.rLg)
      .backgroundColor('#E014161A')
      .border({ width: 0.6, color: '#38FFFFFF' })
      .shadow({ radius: 16, color: '#66000000', offsetX: 0, offsetY: 4 })
      .onClick(() => {})
      .transition(Motion.pillFloatTransition(this.animationSpeed))
    }
  }
}
