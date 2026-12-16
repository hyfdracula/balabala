import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { LiveEmoteItem, LiveEmotePackage } from '../../common/Types';
import { LiveEmoteApi, LiveEmotesFetchResult } from '../../core/live/LiveEmoteApi';
import { EmoteImageCache } from '../../core/storage/EmoteImageCache';
import {
  isLiveEmoteLocked,
  isLiveEmoteWideBanner,
  isLiveInlineEmotePkg,
  resolveLiveEmoteLockHint
} from '../../core/live/LiveEmoteProtocol';

@Component
struct LiveEmoteGridCell {
  @Prop @Watch('onUrlChange') itemUrl: string = '';
  @Prop itemLabel: string = '';
  @Prop isInline: boolean = false;
  @Prop isWideBanner: boolean = false;
  @Prop compactCols: boolean = false;
  @Prop locked: boolean = false;
  @Prop glassActive: boolean = false;
  @Prop cellId: string = '';

  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @State private imgFailed: boolean = false;

  private onUrlChange(): void {
    this.imgFailed = false;
  }

  private labelColor(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#C5CEDD' : '#475061';
    }
    return Tokens.dim2;
  }

  private fallbackBg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#38FFFFFF' : '#1A0F172A';
    }
    return Tokens.surface;
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: this.isInline || this.isWideBanner ? 0 : 3 }) {
        if (!this.imgFailed && this.itemUrl !== '') {
          Image(this.itemUrl)
            .width(this.isInline ? 28 : (this.isWideBanner ? 78 : 44))
            .height(this.isInline ? 28 : (this.isWideBanner ? 30 : 44))
            .objectFit(ImageFit.Contain)
            .onError(() => {
              this.imgFailed = true;
            })
        } else {
          Text(this.itemLabel !== '' ? this.itemLabel : '表情')
            .fontSize(10.5)
            .fontColor(this.labelColor())
            .maxLines(2)
            .textAlign(TextAlign.Center)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding({ left: 4, right: 4, top: 4, bottom: 4 })
            .borderRadius(6)
            .backgroundColor(this.fallbackBg())
        }
        if (!this.isInline && !this.isWideBanner && !this.imgFailed && this.itemLabel !== '') {
          Text(this.itemLabel)
            .fontSize(9.5)
            .fontColor(this.labelColor())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .textAlign(TextAlign.Center)
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .padding({ left: 3, right: 3, top: 3, bottom: 3 })
      .opacity(this.locked ? 0.45 : 1.0)

      if (this.locked) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.lock_fill'))
            .fontSize(9)
            .fontColor(['#FFFFFF'])
        }
        .width(15)
        .height(15)
        .borderRadius(7.5)
        .backgroundColor('#99000000')
        .margin({ top: 2, right: 2 })
      }
    }
    .id(this.cellId)
    .width(this.isInline ? '14.28%' : (this.isWideBanner ? '33.33%' : (this.compactCols ? '25%' : '20%')))
    .height(this.isInline ? 40 : (this.isWideBanner ? 44 : 66))
    .borderRadius(8)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 直播间专属表情面板（对接 `/xlive/web-ucenter/v2/emoticon/GetEmoticons`）：
 * - 完整展示当前直播间可用的通用小表情、官方大表情、房间专属表情与用户已拥有的装扮/收藏集表情；
 * - 区分 `pkgType === 3` 行内小表情（点按插入输入框）与 `pkgType !== 3` 贴纸表情（点按以 `dm_type=1` 直发）；
 * - 未解锁/无权限表情带锁角标，点按弹出明确解锁提示；未登录或加载失败时提供清晰说明与重试入口。
 */
@Component
export struct LiveEmotePickerBar {
  @Prop @Watch('onRoomIdChange') roomId: number = 0;
  @Prop compact: boolean = false;
  @Prop glassActive: boolean = false;

  onPickInline: (emojiText: string) => void = () => {};
  onSendSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => void = () => {};
  onLoaded: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private packages: LiveEmotePackage[] = [];
  @State private activePkgIdx: number = 0;
  @State private loading: boolean = false;
  @State private errorMsg: string = '';
  @State private needLogin: boolean = false;

  private loadSeq: number = 0;
  private gridScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.syncAndFetch(false);
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
  }

  private onRoomIdChange(): void {
    this.activePkgIdx = 0;
    this.syncAndFetch(false);
  }

  private syncAndFetch(forceRefresh: boolean): void {
    const rid: number = this.roomId;
    if (rid <= 0) {
      this.packages = [];
      this.loading = false;
      this.needLogin = false;
      this.errorMsg = '正在等待直播间就绪...';
      return;
    }
    if (!forceRefresh) {
      const cached: LiveEmotePackage[] = LiveEmoteApi.getCachedPackages(rid);
      if (cached.length > 0) {
        this.packages = cached;
        this.errorMsg = '';
        this.needLogin = false;
        this.prefetchActiveInlineEmotes();
      }
    }
    const seq: number = ++this.loadSeq;
    this.loading = this.packages.length === 0 || forceRefresh;
    void LiveEmoteApi.fetchRoomEmoticons(rid, forceRefresh).then((res: LiveEmotesFetchResult) => {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loading = false;
      this.needLogin = res.needLogin;
      if (res.ok && res.packages.length > 0) {
        this.packages = res.packages;
        if (this.activePkgIdx >= res.packages.length) {
          this.activePkgIdx = 0;
        }
        this.errorMsg = '';
        this.prefetchActiveInlineEmotes();
        this.onLoaded();
      } else {
        this.packages = [];
        this.errorMsg = res.errorMsg !== '' ? res.errorMsg : '当前直播间暂无可用表情';
      }
    });
  }

  private activePkg(): LiveEmotePackage | null {
    if (this.packages.length === 0) {
      return null;
    }
    const idx: number = Math.max(0, Math.min(this.packages.length - 1, this.activePkgIdx));
    return this.packages[idx];
  }

  private activeEmotes(): LiveEmoteItem[] {
    const pkg: LiveEmotePackage | null = this.activePkg();
    return pkg !== null ? pkg.emoticons : [];
  }

  private prefetchActiveInlineEmotes(): void {
    const pkg: LiveEmotePackage | null = this.activePkg();
    if (pkg !== null && isLiveInlineEmotePkg(pkg.pkgType)) {
      EmoteImageCache.prefetchLiveInlineEmotes(pkg.emoticons);
    }
  }

  private containerBg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#590D121C' : '#96FFFFFF';
    }
    return Tokens.surface2;
  }

  private containerBorder(): BorderOptions {
    if (!this.glassActive) {
      return { width: 0.5, color: Tokens.lineSoft };
    }
    return {
      width: 0.7,
      color: this.themeDark ? '#38FFFFFF' : '#240F172A'
    };
  }

  private tabIdleBg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#3DFFFFFF' : '#70FFFFFF';
    }
    return Tokens.surface;
  }

  private tabIdleFg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#E8EDF5' : '#262C38';
    }
    return Tokens.dim;
  }

  private hintFg(): ResourceColor {
    if (this.glassActive) {
      return this.themeDark ? '#B2BCCB' : '#4E5666';
    }
    return Tokens.dim2;
  }

  private activeHintText(): string {
    const pkg: LiveEmotePackage | null = this.activePkg();
    if (pkg === null) {
      return '';
    }
    if (isLiveInlineEmotePkg(pkg.pkgType)) {
      return '点按插入弹幕输入框';
    }
    if (pkg.unlockShowText !== '' && pkg.pkgPerm === 0) {
      return pkg.unlockShowText;
    }
    return '点按直接发送表情';
  }

  private handleTapEmote(em: LiveEmoteItem): void {
    const pkg: LiveEmotePackage | null = this.activePkg();
    if (pkg === null) {
      return;
    }
    if (isLiveEmoteLocked(em, pkg)) {
      Haptics.soft();
      Toast.info(resolveLiveEmoteLockHint(em, pkg));
      return;
    }
    Haptics.tick();
    if (isLiveInlineEmotePkg(pkg.pkgType)) {
      const tok: string = em.emoji.trim();
      if (tok === '') {
        Toast.err('该表情标识缺失，暂无法输入');
        return;
      }
      this.onPickInline(tok);
    } else {
      this.onSendSticker(em, pkg);
    }
  }

  build() {
    Column({ space: 6 }) {
      if (this.loading && this.packages.length === 0) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(18)
            .height(18)
            .color(Tokens.accent)
          Text('正在加载当前直播间与收藏集表情...')
            .fontSize(12)
            .fontColor(this.hintFg())
        }
        .width('100%')
        .height(88)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      } else if (this.packages.length === 0) {
        Column({ space: 8 }) {
          Text(this.errorMsg !== '' ? this.errorMsg : '当前直播间暂无可用表情')
            .fontSize(12)
            .fontColor(this.hintFg())
            .textAlign(TextAlign.Center)
          if (!this.needLogin && this.roomId > 0) {
            Text('重新加载')
              .id('live_emote_retry_btn')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.syncAndFetch(true);
              })
          }
        }
        .width('100%')
        .height(92)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        // 顶部表情包分组栏（带封面图标 + 包名，覆盖通用小表情、房间专属与收藏集/装扮包）
        Row({ space: 6 }) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.packages, (pkg: LiveEmotePackage, idx: number) => {
                Row({ space: 4 }) {
                  if (pkg.currentCover !== '') {
                    Image(pkg.currentCover)
                      .width(16)
                      .height(16)
                      .objectFit(ImageFit.Contain)
                      .borderRadius(3)
                  }
                  Text(pkg.pkgName)
                    .fontSize(11)
                    .fontWeight(this.activePkgIdx === idx ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.activePkgIdx === idx ? Tokens.accentInk : this.tabIdleFg())
                    .maxLines(1)
                }
                .id('live_emote_pkg_tab_' + String(pkg.pkgType) + '_' + String(pkg.pkgId))
                .padding({ left: 8, right: 9, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.activePkgIdx === idx ? Tokens.accent : this.tabIdleBg())
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  Haptics.tick();
                  this.activePkgIdx = idx;
                  this.prefetchActiveInlineEmotes();
                  this.gridScroller.scrollEdge(Edge.Top);
                })
              }, (pkg: LiveEmotePackage) => 'lpkg_' + String(pkg.pkgType) + '_' + String(pkg.pkgId))
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .align(Alignment.Start)
          .scrollBar(BarState.Off)
          .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.activeHintText() !== '') {
          Row() {
            Text(this.activeHintText())
              .fontSize(10.5)
              .fontColor(this.hintFg())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .padding({ left: 2, right: 2 })
        }

        // 表情网格（按 pkgType 与宽高比自适应：行内小表情 / 官方宽幅贴纸 / 房间与收藏集方图贴纸）
        Scroll(this.gridScroller) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(this.activeEmotes(), (em: LiveEmoteItem, idx: number) => {
              LiveEmoteGridCell({
                itemUrl: em.url,
                itemLabel: em.emoji,
                isInline: isLiveInlineEmotePkg(em.pkgType),
                isWideBanner: !isLiveInlineEmotePkg(em.pkgType) && isLiveEmoteWideBanner(em),
                compactCols: this.compact,
                locked: isLiveEmoteLocked(em, this.activePkg() ?? undefined),
                glassActive: this.glassActive,
                cellId: 'live_emote_cell_' + String(em.pkgType) + '_' + String(em.pkgId) + '_' + String(idx),
                onTap: () => {
                  this.handleTapEmote(em);
                }
              })
            }, (em: LiveEmoteItem) => 'lem_' + String(em.pkgType) + '_' + String(em.pkgId) + '_' + (em.emoticonUnique !== '' ? em.emoticonUnique : em.emoji))
          }
          .width('100%')
        }
        .width('100%')
        .height(this.compact ? 116 : 154)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      }
    }
    .id('live_emote_picker')
    .width('100%')
    .padding(9)
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.containerBg())
    .border(this.containerBorder())
  }
}
