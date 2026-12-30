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
import {
  buildLiveEmoteDisplayPackages,
  findOriginLiveEmotePackage,
  isLiveRecentEmotePkg,
  LiveEmoteDisplayResult,
  liveEmotePkgTabKey,
  LiveRecentEmoteSections,
  partitionLiveRecentEmotes,
  resolveLiveEmoteActivePkgIndex,
  resolveLiveEmoteUsageKey
} from '../../core/live/LiveEmoteUsageHelpers';
import { LiveEmoteUsageStore } from '../../core/live/LiveEmoteUsageStore';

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
  @Prop cellWidthVp: number = 0;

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

  private cellWidth(): string {
    if (this.cellWidthVp > 0) {
      return String(this.cellWidthVp) + 'vp';
    }
    return this.isInline ? '14.28%' : (this.isWideBanner ? '33.33%' : (this.compactCols ? '25%' : '20%'));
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
    .width(this.cellWidth())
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
 * - 按账号持久记忆常用直播表情（Frecency 频次 + 近期衰减），命中当前直播间可用且未锁定表情时在首栏置顶「常用」分组并提前包内常用表情；
 * - 区分 `pkgType === 3` 行内小表情（点按插入输入框）与 `pkgType !== 3` 贴纸表情（点按以 `dm_type=1` 直发）；
 * - 面板打开期间不原地重排当前浏览网格，防止连点小表情误触；未解锁/无权限表情带锁角标，点按弹出明确解锁提示。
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

  private rawPackages: LiveEmotePackage[] = [];
  private activePkgKey: string = '';
  private userPickedTab: boolean = false;
  private renderedUsageRev: number = -1;
  private loadSeq: number = 0;
  private tabScroller: Scroller = new Scroller();
  private gridScroller: Scroller = new Scroller();
  @State private gridContentW: number = 0;

  private gridCellWidth(isInline: boolean, isWideBanner: boolean): number {
    if (!(this.gridContentW > 1)) {
      return 0;
    }
    const cols: number = isInline ? 7 : (isWideBanner ? 3 : (this.compact ? 4 : 5));
    return Math.floor((this.gridContentW / cols) * 100) / 100;
  }

  aboutToAppear(): void {
    this.syncAndFetch(false);
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
  }

  private onRoomIdChange(): void {
    this.activePkgIdx = 0;
    this.activePkgKey = '';
    this.userPickedTab = false;
    this.renderedUsageRev = -1;
    this.syncAndFetch(false);
  }

  private rebuildDisplayPackages(preferredKey?: string): void {
    const usageEntries = LiveEmoteUsageStore.getEntries();
    this.renderedUsageRev = LiveEmoteUsageStore.getRevision();
    const built: LiveEmoteDisplayResult = buildLiveEmoteDisplayPackages(this.rawPackages, usageEntries, Date.now());
    this.packages = built.packages;
    const explicitKey: string = preferredKey !== undefined ? preferredKey : '';
    const explicitSelect: boolean = explicitKey !== '';
    const targetKey: string = explicitSelect ? explicitKey : this.activePkgKey;
    const nextIdx: number = resolveLiveEmoteActivePkgIndex(
      built.packages,
      targetKey,
      explicitSelect ? true : this.userPickedTab
    );
    this.activePkgIdx = nextIdx;
    this.activePkgKey = built.packages.length > 0 ? liveEmotePkgTabKey(built.packages[nextIdx]) : '';
    this.prefetchActiveInlineEmotes();
  }

  private syncAndFetch(forceRefresh: boolean): void {
    const rid: number = this.roomId;
    if (rid <= 0) {
      this.rawPackages = [];
      this.packages = [];
      this.loading = false;
      this.needLogin = false;
      this.errorMsg = '正在等待直播间就绪...';
      return;
    }
    if (!forceRefresh) {
      const cached: LiveEmotePackage[] = LiveEmoteApi.getCachedPackages(rid);
      if (cached.length > 0) {
        this.rawPackages = cached;
        this.rebuildDisplayPackages();
        this.errorMsg = '';
        this.needLogin = false;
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
        this.rawPackages = res.packages;
        this.rebuildDisplayPackages();
        this.errorMsg = '';
        this.onLoaded();
      } else {
        this.rawPackages = [];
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

  private isActiveRecentPkg(): boolean {
    return isLiveRecentEmotePkg(this.activePkg());
  }

  private activeEmotes(): LiveEmoteItem[] {
    const pkg: LiveEmotePackage | null = this.activePkg();
    return pkg !== null ? pkg.emoticons : [];
  }

  private activeRecentSections(): LiveRecentEmoteSections {
    return partitionLiveRecentEmotes(this.activeEmotes());
  }

  private activeRecentInlineEmotes(): LiveEmoteItem[] {
    return this.activeRecentSections().inlineItems;
  }

  private activeRecentStickerEmotes(): LiveEmoteItem[] {
    return this.activeRecentSections().stickerItems;
  }

  private isActiveRecentMixed(): boolean {
    const sec: LiveRecentEmoteSections = this.activeRecentSections();
    return sec.inlineItems.length > 0 && sec.stickerItems.length > 0;
  }

  private isActiveRecentStickerFirst(): boolean {
    return this.activeRecentSections().stickerFirst;
  }

  private prefetchActiveInlineEmotes(): void {
    const pkg: LiveEmotePackage | null = this.activePkg();
    if (pkg === null) {
      return;
    }
    if (isLiveRecentEmotePkg(pkg)) {
      const inlineItems: LiveEmoteItem[] = partitionLiveRecentEmotes(pkg.emoticons).inlineItems;
      if (inlineItems.length > 0) {
        EmoteImageCache.prefetchLiveInlineEmotes(inlineItems);
      }
    } else if (isLiveInlineEmotePkg(pkg.pkgType)) {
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
    if (isLiveRecentEmotePkg(pkg)) {
      const sec: LiveRecentEmoteSections = partitionLiveRecentEmotes(pkg.emoticons);
      if (sec.inlineItems.length > 0 && sec.stickerItems.length > 0) {
        return '已按常用频率提前显示';
      }
      if (sec.inlineItems.length > 0) {
        return '常用小表情 · 点按插入弹幕输入框';
      }
      return '常用表情 · 点按直接发送';
    }
    if (isLiveInlineEmotePkg(pkg.pkgType)) {
      return '点按插入弹幕输入框';
    }
    if (pkg.unlockShowText !== '' && pkg.pkgPerm === 0) {
      return pkg.unlockShowText;
    }
    return '点按直接发送表情';
  }

  private tabIdOf(pkg: LiveEmotePackage): string {
    if (isLiveRecentEmotePkg(pkg)) {
      return 'live_emote_pkg_tab_recent';
    }
    return 'live_emote_pkg_tab_' + String(pkg.pkgType) + '_' + String(pkg.pkgId);
  }

  private handleSelectPkg(pkg: LiveEmotePackage, idx: number): void {
    Haptics.tick();
    const clickedKey: string = liveEmotePkgTabKey(pkg);
    this.userPickedTab = true;
    if (LiveEmoteUsageStore.getRevision() !== this.renderedUsageRev) {
      this.rebuildDisplayPackages(clickedKey);
    } else {
      this.activePkgIdx = idx;
      this.activePkgKey = clickedKey;
      this.prefetchActiveInlineEmotes();
    }
    this.gridScroller.scrollEdge(Edge.Top);
  }

  private handleClearRecent(): void {
    Haptics.soft();
    LiveEmoteUsageStore.clearCurrentAccount();
    this.userPickedTab = false;
    this.activePkgKey = '';
    this.rebuildDisplayPackages();
    this.tabScroller.scrollEdge(Edge.Start);
    this.gridScroller.scrollEdge(Edge.Top);
    Toast.info('已清空直播常用表情');
  }

  private isEmoteLockedInCurrentRoom(em: LiveEmoteItem): boolean {
    const originPkg: LiveEmotePackage | null = findOriginLiveEmotePackage(this.rawPackages, em);
    if (originPkg !== null) {
      return isLiveEmoteLocked(em, originPkg);
    }
    return isLiveEmoteLocked(em, this.activePkg() ?? undefined);
  }

  private handleTapEmote(em: LiveEmoteItem): void {
    const originPkg: LiveEmotePackage | null = findOriginLiveEmotePackage(this.rawPackages, em);
    const effectivePkg: LiveEmotePackage | null = originPkg !== null ? originPkg : this.activePkg();
    if (effectivePkg === null) {
      return;
    }
    if (isLiveEmoteLocked(em, effectivePkg)) {
      Haptics.soft();
      Toast.info(resolveLiveEmoteLockHint(em, effectivePkg));
      return;
    }
    Haptics.tick();
    if (isLiveInlineEmotePkg(em.pkgType)) {
      const tok: string = em.emoji.trim();
      if (tok === '') {
        Toast.err('该表情标识缺失，暂无法输入');
        return;
      }
      // 立即落盘记忆，但不原地重排当前可见网格，避免连续点选多个小表情时发生跳位误触
      LiveEmoteUsageStore.recordInlinePick(em);
      this.onPickInline(tok);
    } else {
      this.onSendSticker(em, effectivePkg);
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
        // 顶部表情包分组栏（有使用记录时首栏置顶「常用」分组，其余覆盖通用小表情、房间专属与收藏集/装扮包）
        Row({ space: 6 }) {
          Scroll(this.tabScroller) {
            Row({ space: 6 }) {
              ForEach(this.packages, (pkg: LiveEmotePackage, idx: number) => {
                Row({ space: 4 }) {
                  if (isLiveRecentEmotePkg(pkg)) {
                    SymbolGlyph(this.activePkgIdx === idx ? $r('sys.symbol.clock_fill') : $r('sys.symbol.clock'))
                      .fontSize(13)
                      .fontColor([this.activePkgIdx === idx ? Tokens.accentInk : this.tabIdleFg()])
                  } else if (pkg.currentCover !== '') {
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
                .id(this.tabIdOf(pkg))
                .padding({ left: 8, right: 9, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.activePkgIdx === idx ? Tokens.accent : this.tabIdleBg())
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  this.handleSelectPkg(pkg, idx);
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
          Row({ space: 8 }) {
            Text(this.activeHintText())
              .fontSize(10.5)
              .fontColor(this.hintFg())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            if (this.isActiveRecentPkg()) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(10.5)
                  .fontColor([this.hintFg()])
                Text('清空')
                  .fontSize(10.5)
                  .fontColor(this.hintFg())
              }
              .id('live_emote_recent_clear_btn')
              .accessibilityText('清空直播常用表情')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.handleClearRecent();
              })
            }
          }
          .width('100%')
          .padding({ left: 2, right: 2 })
          .alignItems(VerticalAlign.Center)
        }

        // 表情网格：常用分组在同时包含小表情与贴纸时按分区清晰排布（最常用类型置顶），普通包内部也已将常用表情提前
        Scroll(this.gridScroller) {
          Column() {
            if (this.isActiveRecentPkg() && this.isActiveRecentMixed()) {
              Column({ space: 6 }) {
                if (this.isActiveRecentStickerFirst()) {
                  Text('大表情 · 点按直发')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.hintFg())
                    .width('100%')
                    .padding({ left: 2 })
                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    ForEach(this.activeRecentStickerEmotes(), (em: LiveEmoteItem, idx: number) => {
                      LiveEmoteGridCell({
                        itemUrl: em.url,
                        itemLabel: em.emoji,
                        isInline: false,
                        isWideBanner: isLiveEmoteWideBanner(em),
                        cellWidthVp: this.gridCellWidth(false, isLiveEmoteWideBanner(em)),
                        compactCols: this.compact,
                        locked: false,
                        glassActive: this.glassActive,
                        cellId: 'live_emote_recent_sticker_' + String(idx),
                        onTap: () => {
                          this.handleTapEmote(em);
                        }
                      })
                    }, (em: LiveEmoteItem) => 'lrec_s_' + resolveLiveEmoteUsageKey(em))
                  }
                  .width('100%')

                  Text('小表情 · 点按插入')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.hintFg())
                    .width('100%')
                    .padding({ left: 2, top: 2 })
                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    ForEach(this.activeRecentInlineEmotes(), (em: LiveEmoteItem, idx: number) => {
                      LiveEmoteGridCell({
                        itemUrl: em.url,
                        itemLabel: em.emoji,
                        isInline: true,
                        isWideBanner: false,
                        cellWidthVp: this.gridCellWidth(true, false),
                        compactCols: this.compact,
                        locked: false,
                        glassActive: this.glassActive,
                        cellId: 'live_emote_recent_inline_' + String(idx),
                        onTap: () => {
                          this.handleTapEmote(em);
                        }
                      })
                    }, (em: LiveEmoteItem) => 'lrec_i_' + resolveLiveEmoteUsageKey(em))
                  }
                  .width('100%')
                } else {
                  Text('小表情 · 点按插入')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.hintFg())
                    .width('100%')
                    .padding({ left: 2 })
                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    ForEach(this.activeRecentInlineEmotes(), (em: LiveEmoteItem, idx: number) => {
                      LiveEmoteGridCell({
                        itemUrl: em.url,
                        itemLabel: em.emoji,
                        isInline: true,
                        isWideBanner: false,
                        cellWidthVp: this.gridCellWidth(true, false),
                        compactCols: this.compact,
                        locked: false,
                        glassActive: this.glassActive,
                        cellId: 'live_emote_recent_inline_' + String(idx),
                        onTap: () => {
                          this.handleTapEmote(em);
                        }
                      })
                    }, (em: LiveEmoteItem) => 'lrec_i_' + resolveLiveEmoteUsageKey(em))
                  }
                  .width('100%')

                  Text('大表情 · 点按直发')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.hintFg())
                    .width('100%')
                    .padding({ left: 2, top: 2 })
                  Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                    ForEach(this.activeRecentStickerEmotes(), (em: LiveEmoteItem, idx: number) => {
                      LiveEmoteGridCell({
                        itemUrl: em.url,
                        itemLabel: em.emoji,
                        isInline: false,
                        isWideBanner: isLiveEmoteWideBanner(em),
                        cellWidthVp: this.gridCellWidth(false, isLiveEmoteWideBanner(em)),
                        compactCols: this.compact,
                        locked: false,
                        glassActive: this.glassActive,
                        cellId: 'live_emote_recent_sticker_' + String(idx),
                        onTap: () => {
                          this.handleTapEmote(em);
                        }
                      })
                    }, (em: LiveEmoteItem) => 'lrec_s_' + resolveLiveEmoteUsageKey(em))
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            } else {
              Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                ForEach(this.activeEmotes(), (em: LiveEmoteItem, idx: number) => {
                  LiveEmoteGridCell({
                    itemUrl: em.url,
                    itemLabel: em.emoji,
                    isInline: isLiveInlineEmotePkg(em.pkgType),
                    isWideBanner: !isLiveInlineEmotePkg(em.pkgType) && isLiveEmoteWideBanner(em),
                    cellWidthVp: this.gridCellWidth(
                      isLiveInlineEmotePkg(em.pkgType),
                      !isLiveInlineEmotePkg(em.pkgType) && isLiveEmoteWideBanner(em)
                    ),
                    compactCols: this.compact,
                    locked: this.isEmoteLockedInCurrentRoom(em),
                    glassActive: this.glassActive,
                    cellId: this.isActiveRecentPkg()
                      ? ('live_emote_recent_cell_' + String(idx))
                      : ('live_emote_cell_' + String(em.pkgType) + '_' + String(em.pkgId) + '_' + String(idx)),
                    onTap: () => {
                      this.handleTapEmote(em);
                    }
                  })
                }, (em: LiveEmoteItem) => (this.isActiveRecentPkg()
                  ? ('lrec_' + resolveLiveEmoteUsageKey(em))
                  : ('lem_' + String(em.pkgType) + '_' + String(em.pkgId) + '_' + (em.emoticonUnique !== '' ? em.emoticonUnique : em.emoji))))
              }
              .width('100%')
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const w: number = Number(newArea.width);
            if (Number.isFinite(w) && w > 1 && Math.abs(w - this.gridContentW) > 0.5) {
              this.gridContentW = w;
            }
          })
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
