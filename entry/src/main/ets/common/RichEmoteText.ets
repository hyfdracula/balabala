import { RichTextSegment, tokenizeRichText } from './CommentLinkHelper';
import { Haptics } from './Haptics';
import { Tokens } from './Tokens';
import { CommentJumpLink, EmoteItem, EmotePackage } from './Types';
import { BiliEmoteApi } from '../core/api/BiliEmoteApi';

/**
 * B 站表情与站内链接富文本组件（支持全量官方、装扮、UP 专属内联表情及 B 站站内链接高亮直达）：
 * 使用 ArkUI 原生 Text + ImageSpan / SymbolSpan / Span 实现零重排混排。
 */
@Component
export struct RichEmoteText {
  @Prop content: string = '';
  @Prop fontSizeVal: number = Tokens.fsBody;
  @Prop fontColorVal: string = Tokens.fg;
  @Prop lineHeightVal: number = 21;
  @Prop maxLinesVal: number = 0;
  @Prop fillWidth: boolean = true;
  @Prop maxWidthVal: number = 0;
  @Prop enableLinks: boolean = false;
  @Prop clickableLinks: boolean = true;
  @Prop jumpLinks: CommentJumpLink[] = [];
  onLinkClick?: (link: CommentJumpLink) => void;
  @StorageLink('emoteMapRev') emoteMapRev: number = 0;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  aboutToAppear(): void {
    void BiliEmoteApi.ensureRemoteLoaded();
  }

  private segments(): RichTextSegment[] {
    const _rev: number = this.emoteMapRev;
    if (_rev < 0) {
      return [];
    }
    return tokenizeRichText(this.content, this.jumpLinks, this.enableLinks);
  }

  private linkAccentColor(): string {
    const _d: boolean = this.themeDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d) {
      return Tokens.accent;
    }
    return Tokens.accent;
  }

  private linkSymbolOf(kind: string): Resource {
    if (kind === 'video' || kind === 'bangumi') {
      return $r('sys.symbol.play_circle');
    }
    if (kind === 'live') {
      return $r('sys.symbol.play_video');
    }
    if (kind === 'space') {
      return $r('sys.symbol.person');
    }
    if (kind === 'article' || kind === 'opus' || kind === 'dynamic') {
      return $r('sys.symbol.doc_plaintext');
    }
    return $r('sys.symbol.link');
  }

  private triggerLinkClick(seg: RichTextSegment): void {
    if (this.onLinkClick === undefined || seg.url === '') {
      return;
    }
    const item: CommentJumpLink = {
      key: seg.linkKey,
      title: seg.linkTitle,
      url: seg.url,
      kind: seg.linkKind
    };
    this.onLinkClick(item);
  }

  build() {
    Text() {
      ForEach(this.segments(), (seg: RichTextSegment) => {
        if (seg.segKind === 'emote' && seg.url !== '') {
          ImageSpan(seg.url)
            .width(seg.large ? (this.fontSizeVal + 14) : (this.fontSizeVal + 6))
            .height(seg.large ? (this.fontSizeVal + 14) : (this.fontSizeVal + 6))
            .objectFit(ImageFit.Contain)
            .verticalAlign(ImageSpanAlignment.CENTER)
            .margin({ left: 1.5, right: 1.5 })
        } else if (seg.segKind === 'link_icon') {
          SymbolSpan(this.linkSymbolOf(seg.linkKind))
            .fontSize(Math.max(12, this.fontSizeVal - 0.5))
            .fontColor([this.linkAccentColor()])
        } else if (seg.segKind === 'link_text' && this.clickableLinks && this.onLinkClick !== undefined) {
          Span(seg.text)
            .fontSize(this.fontSizeVal)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.linkAccentColor())
            .onClick(() => {
              this.triggerLinkClick(seg);
            })
        } else if (seg.segKind === 'link_text') {
          Span(seg.text)
            .fontSize(this.fontSizeVal)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.linkAccentColor())
        } else {
          Span(seg.text)
            .fontSize(this.fontSizeVal)
            .fontColor(this.fontColorVal)
        }
      }, (seg: RichTextSegment, idx: number) => idx + '_' + seg.segKind + '_' + seg.linkKind + '_' + seg.text + '_' + seg.url + '_' + (this.themeDark ? 'd' : 'l') + '_' + this.accentRev)
    }
    .lineHeight(this.lineHeightVal)
    .maxLines(this.maxLinesVal > 0 ? this.maxLinesVal : 999)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .wordBreak(WordBreak.BREAK_WORD)
    .width(this.fillWidth ? '100%' : undefined)
    .constraintSize(this.maxWidthVal > 0 ? { maxWidth: this.maxWidthVal } : {})
  }
}

/**
 * 可嵌入评论 / 动态 / 直播 / 私信输入区的 B 站表情快捷选择面板。
 */
@Component
export struct EmotePickerBar {
  onPick: (token: string) => void = () => {};
  @StorageLink('emoteMapRev') @Watch('onEmoteRevChange') emoteMapRev: number = 0;
  @State private packages: EmotePackage[] = BiliEmoteApi.getPackages();
  @State private activePkgIdx: number = 0;

  aboutToAppear(): void {
    void BiliEmoteApi.ensureRemoteLoaded().then((pkgs: EmotePackage[]) => {
      if (pkgs.length > 0) {
        this.packages = pkgs;
      }
    });
  }

  private onEmoteRevChange(): void {
    const pkgs: EmotePackage[] = BiliEmoteApi.getPackages();
    if (pkgs.length > 0) {
      this.packages = pkgs;
    }
  }

  private activeEmotes(): EmoteItem[] {
    const idx: number = Math.max(0, Math.min(this.packages.length - 1, this.activePkgIdx));
    return this.packages.length > 0 ? this.packages[idx].emotes : [];
  }

  build() {
    Column({ space: 8 }) {
      // 表情包分组切换
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.packages, (pkg: EmotePackage, idx: number) => {
            Text(pkg.name)
              .fontSize(11)
              .fontWeight(this.activePkgIdx === idx ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activePkgIdx === idx ? Tokens.accentInk : Tokens.dim)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activePkgIdx === idx ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.activePkgIdx = idx;
              })
          }, (pkg: EmotePackage, idx: number) => pkg.id + '_' + idx)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // 表情网格（紧凑横滑/多行）
      Scroll() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.activeEmotes(), (em: EmoteItem) => {
            Column({ space: 2 }) {
              Image(em.url)
                .width(28)
                .height(28)
                .objectFit(ImageFit.Contain)
            }
            .width(42)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .borderRadius(8)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
            .onClick(() => {
              Haptics.tick();
              this.onPick(em.text);
            })
          }, (em: EmoteItem) => em.text + '_' + em.url.length)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 132 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding(10)
    .borderRadius(Tokens.rMd)
    .backgroundColor(Tokens.surface2)
  }
}
