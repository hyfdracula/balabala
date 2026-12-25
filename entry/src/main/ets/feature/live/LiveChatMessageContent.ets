import { Tokens } from '../../common/Tokens';
import { LiveDanmakuEmote, LiveDanmakuMsg } from '../../common/Types';
import { BiliEmoteApi } from '../../core/api/BiliEmoteApi';
import { LiveEmoteApi } from '../../core/live/LiveEmoteApi';
import {
  computeLiveStickerDisplaySize,
  LiveStickerDisplaySize,
  LiveTextSegment,
  tokenizeLiveDanmakuText
} from '../../core/live/LiveEmoteProtocol';

/**
 * 直播间聊天流单条消息统一排版与富媒体渲染器（融合 #390 零错位排版 + #391 贴纸与行内表情）：
 * - 观众昵称前缀（`senderPrefix`）与正文统一合并进同一 `Text`（`halfLeading(true)` + 统一 `lineHeightVal`），
 *   消除独立昵称 sibling 与正文首行基线错位，并与左侧 `fp` 粉丝勋章槽位保持 0.0px 首行垂直居中对齐；
 * - 贴纸大表情（`official_*` / `room_*` / `upower_[...]` 收藏集与装扮表情）首行保持昵称与粉丝勋章共线对齐，
 *   下方独立出图并按类别矫正宽高，避免长昵称挤压贴纸或 `20x20` 误导尺寸缩成噪点；
 * - 行内小表情（`inlineEmotes` + 房间表情表 + 全局回退表）通过原生 `ImageSpan` 混排且高度收敛在 `lineHeightVal` 之内。
 */
@Component
export struct LiveChatMessageContent {
  @Prop dmId: string = '';
  @Prop senderPrefix: string = '';
  @Prop isSelf: boolean = false;
  @Prop content: string = '';
  @Prop dmType: number = 0;
  @Prop @Watch('onStickerUrlChange') stickerUrl: string = '';
  @Prop stickerUnique: string = '';
  @Prop stickerEmoji: string = '';
  @Prop stickerWidth: number = 0;
  @Prop stickerHeight: number = 0;
  @Prop fontSizeVal: number = 13;
  @Prop lineHeightVal: number = 19;
  @Prop roomId: number = 0;
  @Prop liveEmoteRev: number = 0;
  inlineEmotes?: Record<string, LiveDanmakuEmote>;

  @StorageLink('emoteMapRev') emoteMapRev: number = 0;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @State private stickerLoadFailed: boolean = false;

  private onStickerUrlChange(): void {
    this.stickerLoadFailed = false;
  }

  private effectiveLineHeight(): number {
    if (Number.isFinite(this.lineHeightVal) && this.lineHeightVal >= this.fontSizeVal + 3) {
      return this.lineHeightVal;
    }
    return Math.max(this.fontSizeVal + 5, Math.round(this.fontSizeVal * 1.44));
  }

  private inlineEmoteSize(): number {
    return Math.min(this.effectiveLineHeight(), Math.round(this.fontSizeVal * 1.44));
  }

  private senderColor(): ResourceColor {
    const _d: boolean = this.themeDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d) {
      return this.isSelf ? Tokens.accent : Tokens.dim;
    }
    return this.isSelf ? Tokens.accent : Tokens.dim;
  }

  private stickerDisplaySize(): LiveStickerDisplaySize {
    return computeLiveStickerDisplaySize({
      url: this.stickerUrl,
      emoticonUnique: this.stickerUnique,
      emoji: this.stickerEmoji,
      width: this.stickerWidth,
      height: this.stickerHeight,
      isDynamic: false,
      inPlayerArea: 1,
      bulgeDisplay: 0
    }, this.fontSizeVal);
  }

  private stickerFallbackLabel(): string {
    const raw: string = this.stickerEmoji.trim() !== '' ? this.stickerEmoji.trim() : this.content.trim();
    if (raw !== '' && !raw.startsWith('official_') && !raw.startsWith('room_') && !raw.startsWith('upower_')) {
      return raw;
    }
    return '表情加载失败';
  }

  private hasInlineCandidates(): boolean {
    if (this.inlineEmotes !== undefined && Object.keys(this.inlineEmotes).length > 0) {
      return true;
    }
    return this.content.indexOf('[') >= 0;
  }

  private resolvedSegments(): LiveTextSegment[] {
    const _rev: number = this.emoteMapRev + this.liveEmoteRev;
    if (_rev < 0) {
      return [];
    }
    return tokenizeLiveDanmakuText(
      this.content,
      this.inlineEmotes,
      LiveEmoteApi.getRoomInlineUrls(this.roomId),
      (tok: string): string => BiliEmoteApi.lookupUrl(tok)
    );
  }

  build() {
    Column({ space: 4 }) {
      if (this.stickerUrl !== '' && !this.stickerLoadFailed) {
        if (this.senderPrefix !== '') {
          Text(this.senderPrefix)
            .fontSize(this.fontSizeVal)
            .lineHeight(this.effectiveLineHeight())
            .halfLeading(true)
            .fontWeight(this.isSelf ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.senderColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        Image(this.stickerUrl)
          .width(this.stickerDisplaySize().widthVp)
          .height(this.stickerDisplaySize().heightVp)
          .objectFit(ImageFit.Contain)
          .borderRadius(4)
          .onError(() => {
            this.stickerLoadFailed = true;
          })
      } else if (this.dmType === 1 || this.stickerLoadFailed) {
        if (this.senderPrefix !== '') {
          Text(this.senderPrefix)
            .fontSize(this.fontSizeVal)
            .lineHeight(this.effectiveLineHeight())
            .halfLeading(true)
            .fontWeight(this.isSelf ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.senderColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
            .fontSize(Math.max(11, this.fontSizeVal - 1))
            .fontColor([Tokens.dim2])
          Text(this.stickerFallbackLabel())
            .fontSize(Math.max(11, this.fontSizeVal - 1))
            .fontColor(Tokens.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .padding({ left: 7, right: 8, top: 3, bottom: 3 })
        .borderRadius(6)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
      } else if (this.hasInlineCandidates()) {
        Text() {
          if (this.senderPrefix !== '') {
            Span(this.senderPrefix)
              .fontSize(this.fontSizeVal)
              .fontWeight(this.isSelf ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.senderColor())
          }
          ForEach(this.resolvedSegments(), (seg: LiveTextSegment) => {
            if (seg.isEmote && seg.url !== '') {
              ImageSpan(seg.url)
                .width(this.inlineEmoteSize())
                .height(this.inlineEmoteSize())
                .objectFit(ImageFit.Contain)
                .verticalAlign(ImageSpanAlignment.CENTER)
                .margin({ left: 1.5, right: 1.5 })
            } else {
              Span(seg.text)
                .fontSize(this.fontSizeVal)
                .fontColor(Tokens.fg)
            }
          }, (seg: LiveTextSegment, idx: number) => this.dmId + '_' + String(idx) + '_' + (seg.isEmote ? 'e' : 't') + '_' + seg.text + '_' + seg.url.length + '_' + (this.themeDark ? 'd' : 'l'))
        }
        .fontSize(this.fontSizeVal)
        .lineHeight(this.effectiveLineHeight())
        .halfLeading(true)
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')
      } else {
        Text() {
          if (this.senderPrefix !== '') {
            Span(this.senderPrefix)
              .fontSize(this.fontSizeVal)
              .fontWeight(this.isSelf ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.senderColor())
          }
          Span(this.content)
            .fontSize(this.fontSizeVal)
            .fontColor(Tokens.fg)
        }
        .fontSize(this.fontSizeVal)
        .lineHeight(this.effectiveLineHeight())
        .halfLeading(true)
        .wordBreak(WordBreak.BREAK_WORD)
        .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

export function liveMsgStickerUrl(dm: LiveDanmakuMsg): string {
  return dm.sticker !== undefined ? dm.sticker.url : '';
}

export function liveMsgStickerUnique(dm: LiveDanmakuMsg): string {
  return dm.sticker !== undefined ? dm.sticker.emoticonUnique : '';
}

export function liveMsgStickerEmoji(dm: LiveDanmakuMsg): string {
  return dm.sticker !== undefined ? dm.sticker.emoji : '';
}

export function liveMsgStickerWidth(dm: LiveDanmakuMsg): number {
  return dm.sticker !== undefined ? dm.sticker.width : 0;
}

export function liveMsgStickerHeight(dm: LiveDanmakuMsg): number {
  return dm.sticker !== undefined ? dm.sticker.height : 0;
}
