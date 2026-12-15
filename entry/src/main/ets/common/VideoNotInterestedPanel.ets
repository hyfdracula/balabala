import { Haptics } from './Haptics';
import { Tokens } from './Tokens';
import {
  VideoNotInterestedReason,
  resolveNotInterestedZone
} from './VideoNotInterestedPolicy';

/**
 * 跨播放页 / 直播间 / Story 竖屏连刷复用的「不感兴趣」负反馈面板：
 * - 与首页卡片菜单共用同一套反馈原因（内容 / 看过 / 减少分区 / 不想看 UP 主或主播）；
 * - 内置「标记后立即切下一个（直播间为立即退出）」实时开关，兼顾立即切走与仅留档两种习惯；
 * - 完整适配竖屏底部抽屉与全屏横屏右侧抽屉（SheetType.SIDE），深浅色主题与纯黑 OLED 对比度清晰。
 */
@Component
export struct VideoNotInterestedPanel {
  @Prop idPrefix: string = 'player_ni';
  @Prop isLive: boolean = false;
  @Prop videoTitle: string = '';
  @Prop ownerName: string = '';
  @Prop ownerMid: number = 0;
  @Prop zoneName: string = '';
  @Prop alreadyMarked: boolean = false;
  @Prop autoNextEnabled: boolean = true;
  @Prop showBackHeader: boolean = true;
  @Prop isStoryMode: boolean = false;

  onBack: () => void = () => {};
  onToggleAutoNext: (enabled: boolean) => void = () => {};
  onSelectReason: (reason: VideoNotInterestedReason) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private resolvedZone(): string {
    return resolveNotInterestedZone(this.zoneName, this.isLive);
  }

  private autoNextTitle(): string {
    return this.isLive ? '标记后立即退出直播间' : '标记后立即切下一个';
  }

  private autoNextSubtitle(): string {
    if (this.isLive) {
      return this.autoNextEnabled ? '选择后立即隐藏并退回上一页' : '仅记录隐藏，留在当前直播间';
    }
    if (!this.autoNextEnabled) {
      return '仅记录负反馈并隐藏，留在当前视频';
    }
    return this.isStoryMode ? '选择后立即滑至下一条推荐视频' : '选择后自动切入下一条推荐，无下一条则返回';
  }

  @Builder
  reasonRow(
    sym: Resource,
    title: string,
    desc: string,
    ink: string,
    rowId: string,
    reason: VideoNotInterestedReason
  ) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(sym)
          .fontSize(17)
          .fontColor([ink])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(ink === Tokens.err ? (this.themeDark ? '#29FF5252' : '#18EF4444') : Tokens.surface)
      .flexShrink(0)

      Column({ space: 2 }) {
        Text(title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(ink)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(desc)
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([Tokens.dim2])
        .flexShrink(0)
    }
    .id(rowId)
    .width('100%')
    .constraintSize({ minHeight: 52 })
    .padding({ left: 12, right: 12, top: 9, bottom: 9 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Tokens.surface2)
    .border({ width: 0.5, color: Tokens.lineSoft })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      Haptics.tap();
      this.onSelectReason(reason);
    })
  }

  build() {
    Column({ space: 10 }) {
      if (this.showBackHeader) {
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(16)
              .fontColor([Tokens.fg])
          }
          .id(this.idPrefix + '_back_btn')
          .accessibilityText('返回播放工具箱')
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onBack();
          })

          Column({ space: 1 }) {
            Text('不感兴趣')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('与首页共用推荐负反馈通道，隐藏并减少此类推荐')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.alreadyMarked) {
            Text('已标记')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.hand_thumbsdown'))
            .fontSize(15)
            .fontColor([Tokens.fg])
          Text('不感兴趣')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text(this.alreadyMarked ? '已标记 · 可继续补充屏蔽' : '隐藏并减少推荐')
            .fontSize(11)
            .fontColor(this.alreadyMarked ? Tokens.accent : Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      if (this.videoTitle.trim() !== '') {
        Row({ space: 6 }) {
          Text(this.videoTitle.trim())
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.ownerName.trim() !== '') {
            Text('· ' + this.ownerName.trim())
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '38%' })
          }
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface)
        .border({ width: 0.5, color: Tokens.lineSoft })
        .alignItems(VerticalAlign.Center)
      }

      // 标记后是否立即切下一个视频（默认开启，即时持久化同步至播放设置）
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text(this.autoNextTitle())
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.autoNextSubtitle())
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Toggle({ type: ToggleType.Switch, isOn: this.autoNextEnabled })
          .id(this.idPrefix + '_auto_next_toggle')
          .selectedColor(Tokens.accent)
          .onChange((isOn: boolean) => {
            if (isOn !== this.autoNextEnabled) {
              Haptics.tick();
              this.onToggleAutoNext(isOn);
            }
          })
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 8, bottom: 8 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface)
      .border({ width: 0.5, color: Tokens.lineSoft })
      .alignItems(VerticalAlign.Center)

      Column({ space: 8 }) {
        this.reasonRow(
          $r('sys.symbol.hand_thumbsdown'),
          this.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
          this.isLive ? '隐藏该直播间并同步从首页移除' : '静默上报负反馈并减少此类推荐',
          Tokens.fg,
          this.idPrefix + '_reason_content',
          'content'
        )
        if (!this.isLive) {
          this.reasonRow(
            $r('sys.symbol.checkmark_circle_fill'),
            '看过了 / 重复推荐',
            '标记已看过，减少重复推送该视频',
            Tokens.fg,
            this.idPrefix + '_reason_watched',
            'watched'
          )
          if (this.resolvedZone() !== '') {
            this.reasonRow(
              $r('sys.symbol.funnel'),
              '减少「' + this.resolvedZone() + '」推荐',
              '加入分区屏蔽列表（可在首页筛选管理）',
              Tokens.fg,
              this.idPrefix + '_reason_zone',
              'zone'
            )
          }
        }
        if (this.ownerMid > 0) {
          this.reasonRow(
            $r('sys.symbol.eye_slash'),
            this.isLive ? '不想看该主播' : '不想看该 UP 主',
            this.ownerName.trim() !== ''
              ? ('屏蔽「' + this.ownerName.trim() + '」并过滤其后续推荐')
              : '加入本地屏蔽列表，不再推荐其内容',
            Tokens.err,
            this.idPrefix + '_reason_up',
            'up'
          )
        }
      }
      .width('100%')
    }
    .width('100%')
  }
}
