import { CommonModifier } from '@kit.ArkUI';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier, resolveRegionGlassActive } from '../../common/Mat';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { LiveDanmakuMsg, LiveEmoteItem, LiveEmotePackage, LiveReplyTarget, LiveSuperChatMsg } from '../../common/Types';
import { LiveEmoteApi } from '../../core/live/LiveEmoteApi';
import {
  collectLiveMentionCandidates,
  extractTrailingLiveMentionQuery,
  filterLiveMentionCandidates,
  isLiveDanmakuVisualEqual,
  resolveLiveDanmakuRowKey
} from '../../core/live/LiveEmoteProtocol';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  DANMAKU_SEND_COLORS,
  DanmakuSendColor,
  danmakuColorHexOf
} from '../../core/danmaku/DanmakuSettingsPanel';
import {
  LiveChatMessageContent,
  liveMsgReplyMid,
  liveMsgReplyUname,
  liveMsgShowReply,
  liveMsgStickerEmoji,
  liveMsgStickerHeight,
  liveMsgStickerUnique,
  liveMsgStickerUrl,
  liveMsgStickerWidth
} from '../live/LiveChatMessageContent';
import { LiveEmotePickerBar } from '../live/LiveEmotePickerBar';
import { LiveMentionPickerBar } from '../live/LiveMentionPickerBar';
import {
  formatLiveMedalBadge,
  formatLiveSenderPrefix,
  LiveChatRowMetrics,
  resolveLiveChatRowMetrics,
  shouldSuppressLiveRowTapAfterSenderTap
} from '../live/LivePlayerHelpers';
import { LivePanelDataStore } from './PlayerPanelDataStore';
import {
  LiveChatBoxLayout,
  resolveLiveChatBoxLayout,
  resolvePlayerPanelUsesSurfaceBg
} from './PlayerInfoBoxStylePolicy';

interface LiveDanmakuRow {
  dm: LiveDanmakuMsg;
  key: string;
}

/** 直播全屏醒目留言（SuperChat）悬浮横幅 */
@Component
export struct PlayerLiveSuperChatBanner {
  @Prop uid: number = 0;
  @Prop face: string = '';
  @Prop uname: string = '';
  @Prop price: number = 0;
  @Prop message: string = '';
  @Prop bgColor: string = '';

  onDismiss: () => void = () => {};
  onOpenUserSpace?: () => void;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;

  private isLiveCtrlImmersiveActive(): boolean {
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private useNativeLiveCtrlGlass(): boolean {
    return this.isLiveCtrlImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  @Builder
  dismissBtnInner(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.xmark'))
        .fontSize(11)
        .fontColor([Mat.videoCtrlSubIcon(
          this.isLiveCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#CCFFFFFF',
          this.glassStrength,
          this.playerGlassTier
        )])
    }
    .id('live_fs_sc_banner_close')
    .accessibilityText('关闭醒目留言')
    .width(22)
    .height(22)
    .borderRadius(11)
    .backgroundColor(Mat.videoCtrlBg(
      this.isLiveCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#33000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isLiveCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength,
      false,
      this.playerGlassTier
    ))
    .border(Mat.videoCtrlBorder(
      this.isLiveCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isLiveCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isLiveCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength,
      this.playerGlassTier
    ))
    .onClick(() => {
      Haptics.soft();
      this.onDismiss();
    })
  }

  @Builder
  dismissBtnTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.dismissBtnInner(true)
      }
      .width('100%')
      .height('100%')
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  build() {
    Row({ space: 8 }) {
      Row({ space: 8 }) {
        if (this.face !== '') {
          Image(this.face)
            .width(22)
            .height(22)
            .borderRadius(11)
            .objectFit(ImageFit.Cover)
        }
        Column({ space: 1 }) {
          Row({ space: 6 }) {
            Text(this.uname)
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .maxLines(1)
            Text('SC ¥' + this.price)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FEF08A')
          }
          Text(this.message)
            .fontSize(11.5)
            .fontColor('#FFFFFF')
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .constraintSize({ maxWidth: 230 })
        .alignItems(HorizontalAlign.Start)
      }
      .id('live_fs_sc_banner_user')
      .accessibilityText(this.uid > 0 ? ('查看 ' + this.uname + ' 个人主页') : this.uname)
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.onOpenUserSpace !== undefined) {
          Haptics.tap();
          this.onOpenUserSpace();
        }
      })

      if (this.useNativeLiveCtrlGlass()) {
        WithTheme({ colorMode: ThemeColorMode.DARK }) {
          Tabs({ barPosition: BarPosition.End }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.dismissBtnTabBar())
          }
          .vertical(false)
          .scrollable(false)
          .barOverlap(true)
          .barBackgroundColor(Color.Transparent)
          .barBackgroundBlurStyle(BlurStyle.NONE)
          .barWidth('100%')
          .barHeight('100%')
          .divider(null)
          .width(28)
          .height(28)
          .clip(false)
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      } else {
        this.dismissBtnInner(false)
      }
    }
    .padding({ left: 10, right: 8, top: 6, bottom: 6 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.bgColor !== '' ? this.bgColor : '#D92A60B2')
    .border({ width: 0.5, color: '#4DFFFFFF' })
    .alignItems(VerticalAlign.Center)
  }
}

/** 直播间下半区互动面板（主播信息条、状态栏、SuperChat、聊天弹幕流、弹幕输入框） */
@Component
export struct PlayerLivePanelView {
  @Prop isWideSplit: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop topInset: number = 0;
  @Prop bottomInset: number = 0;

  @Prop anchorMid: number = 0;
  @Prop anchorFace: string = '';
  @Prop anchorOfficialVerify: number = -1;
  @Prop anchorRawName: string = '';
  @Prop anchorDisplayName: string = '';
  @Prop anchorSubtitle: string = '';
  @Prop ownerFollowed: boolean = false;
  @Prop anchorHasLiveReplay: boolean = false;

  @Prop liveWsConnected: boolean = false;
  @Prop livePopularity: number = 0;
  @Prop liveWsStatus: string = '';
  @Prop inAppPipEnabled: boolean = false;

  @Prop liveScRev: number = 0;
  @Prop @Watch('syncLiveDanmakuSource') liveDanmakuRev: number = 0;
  @Prop navPushTransitionActive: boolean = false;
  @Prop danmakuLiveShowMedal: boolean = true;
  @Prop danmakuLiveChatFontSize: number = 13;

  @Prop hasPickedMsg: boolean = false;
  @Prop pickedMsgId: string = '';
  @Prop pickedMsgUid: number = 0;
  @Prop pickedMsgUname: string = '';
  @Prop pickedMsgFace: string = '';
  @Prop pickedMsgContent: string = '';
  @Prop pickedMsgReplyMid: number = 0;
  @Prop pickedMsgReplyUname: string = '';

  @Prop liveChatAutoScroll: boolean = true;
  @Prop liveChatUnread: number = 0;

  @Prop liveColorBarOpen: boolean = false;
  @Prop liveEmoteOpen: boolean = false;
  @Prop liveMentionOpen: boolean = false;
  @Prop replyTargetMid: number = 0;
  @Prop replyTargetUname: string = '';
  @Prop @Watch('onFocusInputTickChange') focusInputTick: number = 0;
  @Prop liveRoomId: number = 0;
  @Prop liveEmoteRev: number = 0;
  @Prop dmSendMode: number = 1;
  @Prop dmSendColorDec: number = 16777215;
  @Prop liveChatDraft: string = '';

  liveData: LivePanelDataStore = new LivePanelDataStore();
  liveChatScroller: Scroller = new Scroller();
  private readonly liveInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private lastInlineSpanTapAt: number = 0;

  onOpenAnchorSpace: () => void = () => {};
  onOpenAnchorReplay: () => void = () => {};
  onOpenUserSpace: (mid: number, uname: string, face: string) => void = () => {};
  onToggleFollow: () => void = () => {};
  onDismissSuperChat: (scId: string) => void = () => {};
  onReconnectWs: () => void = () => {};
  onOpenDmSettings: () => void = () => {};
  onOpenFansMedal: () => void = () => {};
  onOpenMiniWindow: () => void = () => {};
  onReplyPickedMsg: () => void = () => {};
  onCopyPickedMsg: () => void = () => {};
  onBlockPickedWord: () => void = () => {};
  onBlockPickedUser: () => void = () => {};
  onClearPickedMsg: () => void = () => {};
  onTogglePickMsg: (dm: LiveDanmakuMsg) => void = () => {};
  onSelectMention: (target: LiveReplyTarget, fromInlineQuery: boolean) => void = () => {};
  onClearReplyTarget: () => void = () => {};
  onToggleMentionBar: () => void = () => {};
  onListAreaChange: (oldH: number, newH: number) => void = () => {};
  onListScrollIndex: (end: number) => void = () => {};
  onListWillScroll: (scrollOffset: number, scrollState: ScrollState, scrollSource: ScrollSource) => void = () => {};
  onListDidScroll: (scrollOffset: number, scrollState: ScrollState) => void = () => {};
  onListReachEnd: () => void = () => {};
  onListScrollStop: () => void = () => {};
  onScrollToBottom: () => void = () => {};
  onSetSendMode: (mode: number) => void = () => {};
  onSetSendColor: (dec: number) => void = () => {};
  onAppendEmote: (tok: string) => void = () => {};
  onSendSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => void = () => {};
  onEmotesLoaded: () => void = () => {};
  onToggleColorBar: () => void = () => {};
  onToggleEmoteBar: () => void = () => {};
  onOpenGiftSheet: () => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSendDanmaku: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('danmakuComposeImmersive') danmakuComposeImmersive: boolean = PrefsStore.settings().danmakuComposeImmersive;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private liveInputBarMeasuredH: number = 0;
  private liveDanmakuSource: ArrayDataSource<LiveDanmakuRow> = new ArrayDataSource<LiveDanmakuRow>();
  private readonly liveInputBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly liveInputFocusToken: string = KeyboardShortcuts.allocId('live_chat_input');

  aboutToAppear(): void {
    this.syncLiveDanmakuSource();
  }

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.liveInputFocusToken, false);
  }

  private onFocusInputTickChange(): void {
    if (this.focusInputTick <= 0) {
      return;
    }
    try {
      this.getUIContext().getFocusController().requestFocus('live_chat_input');
    } catch (_e) {
    }
  }

  private liveMentionCandidates(): LiveReplyTarget[] {
    const _rev: number = this.liveDanmakuRev + this.liveScRev;
    if (_rev < 0) {
      return [];
    }
    const rawAnchor: string = this.anchorRawName.trim() !== '' ? this.anchorRawName.trim() : this.anchorDisplayName.trim();
    return collectLiveMentionCandidates(
      this.liveData.liveDanmakus,
      this.liveData.liveSuperChats,
      this.anchorMid,
      rawAnchor,
      this.anchorFace,
      BiliHttp.cookieMid(),
      24
    );
  }

  private inlineMentionCandidates(): LiveReplyTarget[] {
    if (this.replyTargetMid > 0 || this.liveMentionOpen || this.liveChatDraft.indexOf('@') < 0) {
      return [];
    }
    const q: string | null = extractTrailingLiveMentionQuery(this.liveChatDraft);
    if (q === null) {
      return [];
    }
    return filterLiveMentionCandidates(this.liveMentionCandidates(), q, 8);
  }

  private liveComposePlaceholder(): string {
    if (this.replyTargetMid > 0 && this.replyTargetUname.trim() !== '') {
      return '回复 @' + this.replyTargetUname.trim() + '...';
    }
    return this.isCompactSplit ? '发条弹幕...' : '发条实时直播弹幕互动...';
  }

  private liveDanmakuList(): LiveDanmakuMsg[] {
    return this.liveDanmakuRev >= 0 ? this.liveData.liveDanmakus : this.liveData.liveDanmakus;
  }

  private liveChatMetrics(): LiveChatRowMetrics {
    return resolveLiveChatRowMetrics(this.danmakuLiveChatFontSize, this.isCompactSplit);
  }

  private liveBoxLayout(): LiveChatBoxLayout {
    const cm: LiveChatRowMetrics = this.liveChatMetrics();
    return resolveLiveChatBoxLayout(
      this.playerInfoBoxStyle,
      this.isCompactSplit,
      Tokens.pagePad,
      cm.rowPadH,
      cm.rowPadV
    );
  }

  private livePanelSurfaceBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }

  private liveSuperChatList(): LiveSuperChatMsg[] {
    return this.liveScRev >= 0 ? this.liveData.liveSuperChats : this.liveData.liveSuperChats;
  }

  private syncLiveDanmakuSource(): void {
    const src: LiveDanmakuMsg[] = this.liveData.liveDanmakus;
    const rows: LiveDanmakuRow[] = [];
    for (let i = 0; i < src.length; i++) {
      const dm: LiveDanmakuMsg = src[i];
      rows.push({
        dm: dm,
        key: resolveLiveDanmakuRowKey(dm.id)
      });
    }
    this.liveDanmakuSource.sync(
      rows,
      (row: LiveDanmakuRow) => row.key,
      (a: LiveDanmakuRow, b: LiveDanmakuRow) => a.key === b.key && isLiveDanmakuVisualEqual(a.dm, b.dm)
    );
  }

  private isLiveComposeGlassActive(): boolean {
    return this.glassStrength >= 0 && this.danmakuComposeImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private resolvedLiveInputBarHeight(): number {
    if (this.liveInputBarMeasuredH >= 44) {
      return this.liveInputBarMeasuredH;
    }
    const basePad: number = this.isCompactHeight ? (Math.max(6, this.bottomInset + 4) + 5) : (this.bottomInset + 18);
    return 36 + basePad;
  }

  private liveComposeFieldBg(): ResourceColor {
    if (this.isLiveComposeGlassActive()) {
      return this.themeDark ? '#5C0D121C' : '#90FFFFFF';
    }
    return this.pal.surface2;
  }

  private liveComposeFieldBorder(): BorderOptions {
    if (!this.isLiveComposeGlassActive()) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.7,
      color: this.themeDark ? '#3DFFFFFF' : '#260F172A'
    };
    return rim;
  }

  private liveComposeChipFg(selected: boolean): ResourceColor {
    if (selected) {
      return this.pal.accentInk;
    }
    if (this.isLiveComposeGlassActive()) {
      return this.themeDark ? '#F0F3F8' : '#181B22';
    }
    return this.pal.fg;
  }

  private liveComposeChipBg(selected: boolean): ResourceColor {
    if (selected) {
      return this.pal.accent;
    }
    if (this.isLiveComposeGlassActive()) {
      return this.themeDark ? '#4D0F141F' : '#85FFFFFF';
    }
    return this.pal.surface2;
  }

  private liveComposeInputFg(): ResourceColor {
    if (this.isLiveComposeGlassActive()) {
      return this.themeDark ? '#F5F7FA' : '#12151C';
    }
    return this.pal.fg;
  }

  private liveComposePlaceholderFg(): ResourceColor {
    if (this.isLiveComposeGlassActive()) {
      return this.themeDark ? '#B0BAC9' : '#4B5260';
    }
    return this.pal.dim2;
  }

  @Builder
  liveInputBarBackdrop() {
    Row()
      .width('100%')
      .height('100%')
      .backgroundColor(Mat.barBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.barEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn), true, this.themeDark, this.materialQuality, this.glassStrength))
      .systemMaterial(Mat.barMaterial(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn), true, this.themeDark, this.materialQuality, this.glassStrength))
      .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  liveChatContentArea(glassOverlap: boolean) {
    if (this.liveDanmakuList().length === 0) {
      Column({ space: 8 }) {
        Text(this.liveWsConnected ? '实时弹幕已就绪，等待观众互动...' : this.liveWsStatus)
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim2)
        if (!this.liveWsConnected) {
          Text('重新连接弹幕')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .onClick(() => {
              this.onReconnectWs();
            })
        } else {
          Text('点击下方输入框即可发送实时弹幕与表情')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
        }
      }
      .width('100%')
      .height(glassOverlap ? '100%' : undefined)
      .layoutWeight(glassOverlap ? 0 : 1)
      .padding({ bottom: glassOverlap ? this.resolvedLiveInputBarHeight() : 0 })
      .justifyContent(FlexAlign.Center)
    } else {
      Stack({ alignContent: Alignment.Bottom }) {
        List({ space: this.liveBoxLayout().listSpace, scroller: this.liveChatScroller }) {
          LazyForEach(this.liveDanmakuSource, (row: LiveDanmakuRow) => {
            ListItem() {
              Row({ space: this.liveChatMetrics().rowGap }) {
                if (this.danmakuLiveShowMedal && formatLiveMedalBadge(row.dm.medalName, row.dm.medalLevel) !== '') {
                  Row() {
                    Text(formatLiveMedalBadge(row.dm.medalName, row.dm.medalLevel))
                      .fontSize(this.liveChatMetrics().medalFontSize)
                      .lineHeight(this.liveChatMetrics().medalHeight)
                      .halfLeading(true)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.accent)
                      .maxLines(1)
                      .height(String(this.liveChatMetrics().medalHeight) + 'fp')
                      .padding({ left: this.liveChatMetrics().medalPadH, right: this.liveChatMetrics().medalPadH })
                      .borderRadius(4)
                      .backgroundColor(this.pal.accentSoft)
                      .textAlign(TextAlign.Center)
                  }
                  .height(String(this.liveChatMetrics().lineHeight) + 'fp')
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)
                }
                Column() {
                  LiveChatMessageContent({
                    dmId: row.key,
                    senderPrefix: formatLiveSenderPrefix(row.dm.uname),
                    isSelf: row.dm.isSelf === true,
                    content: row.dm.content,
                    dmType: row.dm.dmType ?? 0,
                    stickerUrl: liveMsgStickerUrl(row.dm),
                    stickerUnique: liveMsgStickerUnique(row.dm),
                    stickerEmoji: liveMsgStickerEmoji(row.dm),
                    stickerWidth: liveMsgStickerWidth(row.dm),
                    stickerHeight: liveMsgStickerHeight(row.dm),
                    fontSizeVal: this.liveChatMetrics().contentFontSize,
                    lineHeightVal: this.liveChatMetrics().lineHeight,
                    roomId: this.liveRoomId,
                    liveEmoteRev: this.liveEmoteRev,
                    replyMid: liveMsgReplyMid(row.dm),
                    replyUname: liveMsgReplyUname(row.dm),
                    showReply: liveMsgShowReply(row.dm),
                    inlineEmotes: row.dm.inlineEmotes,
                    onClickSender: () => {
                      this.lastInlineSpanTapAt = Date.now();
                      Haptics.tap();
                      this.onOpenUserSpace(row.dm.uid, row.dm.uname, row.dm.face ?? '');
                    },
                    onOpenReplyUser: (mid: number, uname: string) => {
                      this.lastInlineSpanTapAt = Date.now();
                      Haptics.tap();
                      this.onOpenUserSpace(mid, uname, '');
                    }
                  })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({
                left: this.liveBoxLayout().rowPadH,
                right: this.liveBoxLayout().rowPadH,
                top: this.liveBoxLayout().rowPadV,
                bottom: this.liveBoxLayout().rowPadV
              })
              .borderRadius(this.liveBoxLayout().rowRadius)
              .backgroundColor(this.hasPickedMsg && resolveLiveDanmakuRowKey(this.pickedMsgId) === row.key
                ? this.pal.accentSoft
                : (this.liveBoxLayout().showCardBg ? Mat.cardBg(this.hdsOn, this.pal) : Color.Transparent))
              .border(this.liveBoxLayout().showBottomDivider
                ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                : { width: 0, color: Color.Transparent })
              .alignItems(VerticalAlign.Top)
              .onClick(() => {
                if (shouldSuppressLiveRowTapAfterSenderTap(this.lastInlineSpanTapAt, Date.now())) {
                  return;
                }
                Haptics.tick();
                this.onTogglePickMsg(row.dm);
              })
            }
          }, (row: LiveDanmakuRow) => row.key)
        }
        .width('100%')
        .height('100%')
        .cachedCount(this.navPushTransitionActive ? 1 : 6)
        .contentEndOffset(glassOverlap ? (this.resolvedLiveInputBarHeight() + 6) : 0)
        .padding({
          left: this.liveBoxLayout().listPadH,
          right: this.liveBoxLayout().listPadH,
          top: this.liveBoxLayout().listPadTop,
          bottom: 8
        })
        .scrollBar(BarState.Off)
        .onAreaChange((oldArea: Area, newArea: Area) => {
          this.onListAreaChange(Number(oldArea.height), Number(newArea.height));
        })
        .onScrollIndex((_start: number, end: number) => {
          this.onListScrollIndex(end);
        })
        .onWillScroll((scrollOffset: number, scrollState: ScrollState, scrollSource: ScrollSource) => {
          this.onListWillScroll(scrollOffset, scrollState, scrollSource);
        })
        .onDidScroll((scrollOffset: number, scrollState: ScrollState) => {
          this.onListDidScroll(scrollOffset, scrollState);
        })
        .onReachEnd(() => {
          this.onListReachEnd();
        })
        .onScrollStop(() => {
          this.onListScrollStop();
        })

        if (!this.liveChatAutoScroll && this.liveDanmakuList().length > 0) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(12)
              .fontColor([this.pal.accentInk])
            Text(this.liveChatUnread > 0 ? (this.liveChatUnread + ' 条新弹幕') : '回到底部')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
          }
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .margin({ bottom: glassOverlap ? (this.resolvedLiveInputBarHeight() + 10) : 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .shadow({ radius: 10, color: '#33000000', offsetX: 0, offsetY: 3 })
          .onClick(() => {
            Haptics.tick();
            this.onScrollToBottom();
          })
        }
      }
      .width('100%')
      .height(glassOverlap ? '100%' : undefined)
      .layoutWeight(glassOverlap ? 0 : 1)
    }
  }

  @Builder
  liveComposerBody() {
    Column({ space: 8 }) {
      if (this.liveColorBarOpen) {
        Row({ space: 6 }) {
          Text('滚动')
            .fontSize(11)
            .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.liveComposeChipFg(this.dmSendMode === 1))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.liveComposeChipBg(this.dmSendMode === 1))
            .border(this.dmSendMode === 1 ? { width: 0, color: Color.Transparent } : this.liveComposeFieldBorder())
            .onClick(() => {
              Haptics.tick();
              this.onSetSendMode(1);
            })
          Text('顶部')
            .fontSize(11)
            .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.liveComposeChipFg(this.dmSendMode === 5))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.liveComposeChipBg(this.dmSendMode === 5))
            .border(this.dmSendMode === 5 ? { width: 0, color: Color.Transparent } : this.liveComposeFieldBorder())
            .onClick(() => {
              Haptics.tick();
              this.onSetSendMode(5);
            })
          Row({ space: 5 }) {
            ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
              Row()
                .width(18)
                .height(18)
                .borderRadius(9)
                .backgroundColor(clr.hex)
                .border({
                  width: this.dmSendColorDec === clr.dec ? 2 : 0.8,
                  color: this.dmSendColorDec === clr.dec
                    ? this.pal.accent
                    : (this.isLiveComposeGlassActive() ? (this.themeDark ? '#70FFFFFF' : '#380F172A') : this.pal.line)
                })
                .onClick(() => {
                  Haptics.tick();
                  this.onSetSendColor(clr.dec);
                })
            }, (clr: DanmakuSendColor) => 'lclr_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0') + '_' + (this.isLiveComposeGlassActive() ? 'g1' : 'g0'))
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.End)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      if (this.replyTargetMid > 0 && this.replyTargetUname !== '') {
        Row({ space: 6 }) {
          Row({ space: 4 }) {
            Text('回复')
              .fontSize(11)
              .fontColor(this.liveComposePlaceholderFg())
            Text('@' + this.replyTargetUname)
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.isCompactSplit ? 150 : 210 })
          }
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            Haptics.tap();
            this.onOpenUserSpace(this.replyTargetMid, this.replyTargetUname, '');
          })

          Blank()

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(11)
              .fontColor([this.liveComposePlaceholderFg()])
          }
          .id('live_reply_target_clear_btn')
          .accessibilityText('取消 @ 回复')
          .width(22)
          .height(22)
          .borderRadius(11)
          .onClick(() => {
            Haptics.soft();
            this.onClearReplyTarget();
          })
        }
        .id('live_reply_target_bar')
        .width('100%')
        .padding({ left: 10, right: 6, top: 4, bottom: 4 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.liveComposeFieldBg())
        .border(this.liveComposeFieldBorder())
        .alignItems(VerticalAlign.Center)
      } else if (this.inlineMentionCandidates().length > 0) {
        LiveMentionPickerBar({
          candidates: this.inlineMentionCandidates(),
          activeReplyMid: this.replyTargetMid,
          compact: this.isCompactHeight,
          glassActive: this.isLiveComposeGlassActive(),
          mode: 'inline',
          onSelectMention: (target: LiveReplyTarget) => {
            this.onSelectMention(target, true);
          }
        })
      }
      if (this.liveMentionOpen) {
        LiveMentionPickerBar({
          candidates: this.liveMentionCandidates(),
          activeReplyMid: this.replyTargetMid,
          compact: this.isCompactHeight,
          glassActive: this.isLiveComposeGlassActive(),
          mode: 'panel',
          onSelectMention: (target: LiveReplyTarget) => {
            this.onSelectMention(target, false);
          },
          onOpenUserSpace: (target: LiveReplyTarget) => {
            this.onOpenUserSpace(target.mid, target.uname, target.face ?? '');
          },
          onClose: () => {
            this.onToggleMentionBar();
          }
        })
      }
      if (this.liveEmoteOpen) {
        LiveEmotePickerBar({
          roomId: this.liveRoomId,
          compact: this.isCompactHeight,
          glassActive: this.isLiveComposeGlassActive(),
          onPickInline: (tok: string) => {
            this.liveInputCtrl.insertEmote(tok);
          },
          onSendSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => {
            this.onSendSticker(item, pkg);
          },
          onLoaded: () => {
            this.onEmotesLoaded();
          }
        })
      }
      Row({ space: this.isCompactSplit ? 5 : 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(15)
            .height(15)
            .borderRadius(7.5)
            .backgroundColor(danmakuColorHexOf(this.dmSendColorDec))
            .border({ width: 1.5, color: this.liveColorBarOpen ? this.pal.accent : (this.isLiveComposeGlassActive() ? (this.themeDark ? '#B0BAC9' : '#4B5260') : this.pal.dim2) })
        }
        .width(this.isCompactSplit ? 30 : 32)
        .height(this.isCompactSplit ? 30 : 32)
        .borderRadius(16)
        .backgroundColor(this.liveComposeFieldBg())
        .border(this.liveComposeFieldBorder())
        .onClick(() => {
          Haptics.tick();
          this.onToggleColorBar();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(16.5)
            .fontColor([this.liveEmoteOpen ? this.pal.accent : (this.isLiveComposeGlassActive() ? (this.themeDark ? '#D8E0EC' : '#3A404D') : this.pal.dim)])
        }
        .id('live_chat_emote_btn')
        .accessibilityText('直播间表情')
        .width(this.isCompactSplit ? 30 : 32)
        .height(this.isCompactSplit ? 30 : 32)
        .borderRadius(16)
        .backgroundColor(this.liveComposeFieldBg())
        .border(this.liveComposeFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (!this.liveEmoteOpen) {
            this.liveInputCtrl.stopEditing();
          }
          this.onToggleEmoteBar();
        })

        Stack({ alignContent: Alignment.Center }) {
          Text('@')
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor((this.liveMentionOpen || this.replyTargetMid > 0)
              ? this.pal.accent
              : (this.isLiveComposeGlassActive() ? (this.themeDark ? '#D8E0EC' : '#3A404D') : this.pal.dim))
        }
        .id('live_chat_at_btn')
        .accessibilityText('@ 直播间用户')
        .width(this.isCompactSplit ? 30 : 32)
        .height(this.isCompactSplit ? 30 : 32)
        .borderRadius(16)
        .backgroundColor(this.liveComposeFieldBg())
        .border(this.liveComposeFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (!this.liveMentionOpen) {
            this.liveInputCtrl.stopEditing();
          }
          this.onToggleMentionBar();
        })

        EmoteRichInput({
          text: this.liveChatDraft,
          placeholder: this.liveComposePlaceholder(),
          inputId: 'live_chat_input',
          singleLineMode: true,
          fixedHeightVal: 36,
          fontSizeVal: Tokens.fsBody,
          fontColorVal: this.liveComposeInputFg(),
          placeholderColorVal: this.liveComposePlaceholderFg(),
          bgColorVal: this.liveComposeFieldBg(),
          borderOpts: this.liveComposeFieldBorder(),
          borderRadiusVal: Tokens.rPill,
          padLeft: 12,
          padRight: 12,
          padTop: 8,
          padBottom: 8,
          enterKey: EnterKeyType.Send,
          extraEmoteUrls: this.liveEmoteRev >= 0 ? (LiveEmoteApi.getRoomInlineUrls(this.liveRoomId) ?? {}) : {},
          inputController: this.liveInputCtrl,
          onDraftChange: (v: string) => {
            this.onDraftChange(v);
          },
          onInputFocus: () => {
            KeyboardShortcuts.setTextInputFocused(this.liveInputFocusToken, true);
          },
          onInputBlur: () => {
            KeyboardShortcuts.setTextInputFocused(this.liveInputFocusToken, false);
          },
          onSubmitInput: () => {
            this.onSendDanmaku();
          }
        })
          .layoutWeight(1)

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.gift_fill'))
            .fontSize(16)
            .fontColor([this.pal.accent])
        }
        .id('live_chat_gift_btn')
        .accessibilityText('投喂直播礼物')
        .width(this.isCompactSplit ? 30 : 32)
        .height(this.isCompactSplit ? 30 : 32)
        .borderRadius(16)
        .backgroundColor(this.liveComposeFieldBg())
        .border(this.liveComposeFieldBorder())
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.tap();
          this.liveInputCtrl.stopEditing();
          this.onOpenGiftSheet();
        })

        Text('发射')
          .id('live_chat_send_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: this.isCompactSplit ? 10 : 13, right: this.isCompactSplit ? 10 : 13, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.onSendDanmaku();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({
      left: this.isCompactSplit ? 10 : 12,
      right: this.isCompactSplit ? 10 : 12,
      top: this.isCompactHeight ? 5 : 8,
      bottom: this.isCompactHeight ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 10)
    })
  }

  build() {
    Column() {
      if (this.isWideSplit) {
        Row()
          .width('100%')
          .height(this.topInset)
          .linearGradient(this.themeDark
            ? { direction: GradientDirection.Bottom, colors: [[this.pal.bg, 0.0], [this.pal.bg, 1.0]] }
            : { direction: GradientDirection.Bottom, colors: [['#38000000', 0.0], ['#00000000', 1.0]] })
      }
      // 直播间主播信息条（点击头像或昵称直达主播个人主页，右侧提供关注开关；适配竖屏 / 宽屏分栏 / 紧凑外屏）
      Row({ space: this.isCompactSplit ? 8 : 10 }) {
        Row({ space: this.isCompactHeight ? 8 : 10 }) {
          VerifiedAvatarView({
            srcUrl: this.anchorFace,
            avatarSize: this.isCompactHeight ? 28 : 36,
            officialVerify: this.anchorOfficialVerify
          })

          Column({ space: 2 }) {
            Row({ space: 3 }) {
              Text(this.anchorDisplayName)
                .fontSize(this.isCompactHeight ? Tokens.fsFoot : Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ minWidth: 0 })
                .flexShrink(1)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12)
                .fontColor([this.pal.dim2])
                .flexShrink(0)
            }
            .constraintSize({ maxWidth: '100%' })
            .alignItems(VerticalAlign.Center)

            if (!this.isCompactHeight && this.anchorSubtitle !== '') {
              Text(this.anchorSubtitle)
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .id('live_anchor_profile_entry')
        .accessibilityText('进入主播个人主页')
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          this.onOpenAnchorSpace();
        })

        if (this.anchorMid > 0) {
          Row({ space: 6 }) {
            if (this.anchorHasLiveReplay) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.play_video'))
                  .fontSize(11.5)
                  .fontColor([this.pal.accent])
                Text('回放')
                  .fontSize(this.isCompactHeight ? 11 : 11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .maxLines(1)
              }
              .id('live_anchor_replay_btn')
              .accessibilityText('查看主播直播回放')
              .padding({
                left: this.isCompactSplit ? 8 : 10,
                right: this.isCompactSplit ? 8 : 10,
                top: this.isCompactHeight ? 4.5 : 6,
                bottom: this.isCompactHeight ? 4.5 : 6
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenAnchorReplay();
              })
            }

            Text(this.ownerFollowed ? '已关注' : '关注')
              .id('live_anchor_follow_btn')
              .fontSize(this.isCompactHeight ? 11.5 : Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.ownerFollowed ? this.pal.dim : this.pal.accentInk)
              .padding({
                left: this.isCompactSplit ? 10 : 12,
                right: this.isCompactSplit ? 10 : 12,
                top: this.isCompactHeight ? 4.5 : 6,
                bottom: this.isCompactHeight ? 4.5 : 6
              })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.ownerFollowed ? this.pal.surface2 : this.pal.accent)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.onToggleFollow();
              })
          }
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
        }
      }
      .width('100%')
      .padding({
        left: this.isCompactSplit ? 10 : Tokens.pagePad,
        right: this.isCompactSplit ? 10 : Tokens.pagePad,
        top: this.isCompactHeight ? 5 : 9,
        bottom: this.isCompactHeight ? 5 : 8
      })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      // 直播间顶部状态与快捷栏（人气 / 连接态 / 弹幕设置 / 粉丝牌 / 应用内小窗）
      Row({ space: this.isCompactSplit ? 4 : 6 }) {
        Row({ space: 5 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.liveWsConnected ? '#10B981' : this.pal.dim2)
          Text(this.liveWsConnected && this.livePopularity > 0
            ? (Format.count(this.livePopularity) + ' 人气')
            : this.liveWsStatus)
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .padding({ left: this.isCompactSplit ? 8 : 10, right: this.isCompactSplit ? 8 : 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .constraintSize({ maxWidth: this.isCompactSplit ? 112 : 160 })
        .onClick(() => {
          if (!this.liveWsConnected) {
            this.onReconnectWs();
          }
        })

        Blank()

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(12)
            .fontColor([this.pal.accent])
          Text(this.isCompactSplit ? '弹幕' : '弹幕设置')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        }
        .padding({ left: this.isCompactSplit ? 7 : 9, right: this.isCompactSplit ? 7 : 9, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
        .onClick(() => {
          Haptics.tap();
          this.onOpenDmSettings();
        })

        Text('粉丝牌')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .padding({ left: this.isCompactSplit ? 7 : 9, right: this.isCompactSplit ? 7 : 9, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .flexShrink(0)
          .onClick(() => {
            this.onOpenFansMedal();
          })

        if (this.inAppPipEnabled) {
          Text('小窗')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .padding({ left: this.isCompactSplit ? 7 : 9, right: this.isCompactSplit ? 7 : 9, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .flexShrink(0)
            .onClick(() => {
              this.onOpenMiniWindow();
            })
        }
      }
      .width('100%')
      .padding({
        left: this.isCompactSplit ? 10 : Tokens.pagePad,
        right: this.isCompactSplit ? 10 : Tokens.pagePad,
        top: this.isCompactHeight ? 5 : 7,
        bottom: this.isCompactHeight ? 5 : 7
      })
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      // 醒目留言 (SuperChat) 横滑条（显式高度防止与上方状态栏/下方弹幕流重叠，自带单条关闭钮并与全屏关闭态同步）
      if (this.liveSuperChatList().length > 0) {
        Row() {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.liveSuperChatList(), (sc: LiveSuperChatMsg) => {
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Row({ space: 6 }) {
                      if (sc.face !== '') {
                        Image(sc.face)
                          .width(20)
                          .height(20)
                          .borderRadius(10)
                          .objectFit(ImageFit.Cover)
                          .flexShrink(0)
                      }
                      Text(sc.uname)
                        .fontSize(11)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ minWidth: 0 })
                        .layoutWeight(1)
                    }
                    .id('live_sc_user_entry_' + sc.id)
                    .accessibilityText('查看 ' + sc.uname + ' 主页')
                    .layoutWeight(1)
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      Haptics.tap();
                      this.onOpenUserSpace(sc.uid, sc.uname, sc.face);
                    })

                    Text('¥' + sc.price)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FEF08A')
                      .maxLines(1)
                      .flexShrink(0)
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(10.5)
                        .fontColor(['#E6FFFFFF'])
                    }
                    .id('live_sc_card_close_' + sc.id)
                    .accessibilityText('关闭醒目留言')
                    .width(22)
                    .height(22)
                    .borderRadius(11)
                    .backgroundColor('#33000000')
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                    .onClick(() => {
                      Haptics.soft();
                      this.onDismissSuperChat(sc.id);
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(sc.message)
                    .id('live_sc_msg_entry_' + sc.id)
                    .fontSize(11.5)
                    .lineHeight(this.isCompactHeight ? 15 : 16)
                    .fontColor('#FFFFFF')
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .onClick(() => {
                      Haptics.tick();
                      this.onTogglePickMsg({
                        id: sc.id,
                        uname: sc.uname,
                        uid: sc.uid,
                        face: sc.face !== '' ? sc.face : undefined,
                        content: sc.message,
                        colorHex: '#FFFFFF',
                        medalName: '',
                        medalLevel: 0,
                        timeSec: sc.timeSec
                      });
                    })
                }
                .width(this.isCompactSplit ? 204 : 236)
                .height(this.isCompactHeight ? 70 : 76)
                .padding({ left: 10, right: 8, top: 6, bottom: 6 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(sc.bgColor !== '' ? sc.bgColor : '#2A60B2')
                .border({ width: 0.5, color: '#4DFFFFFF' })
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Start)
              }, (sc: LiveSuperChatMsg) => sc.id)
            }
            .padding({ left: this.isCompactSplit ? 10 : Tokens.pagePad, right: this.isCompactSplit ? 10 : Tokens.pagePad })
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .align(Alignment.Start)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .width('100%')
          .height(this.isCompactHeight ? 72 : 78)
          .clip(true)
        }
        .id('live_portrait_sc_strip')
        .width('100%')
        .padding({ top: 7, bottom: 7 })
        .backgroundColor(this.livePanelSurfaceBg())
        .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })
        .flexShrink(0)
      }

      // 点选聊天流弹幕 / 醒目留言快捷操作栏（@TA / TA的主页 / 复制 / 屏蔽词 / 屏蔽TA）
      if (this.hasPickedMsg) {
        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Row({ space: 4 }) {
              if (this.pickedMsgFace !== '') {
                Image(this.pickedMsgFace)
                  .width(18)
                  .height(18)
                  .borderRadius(9)
                  .objectFit(ImageFit.Cover)
                  .flexShrink(0)
              } else {
                SymbolGlyph($r('sys.symbol.person'))
                  .fontSize(12.5)
                  .fontColor([this.pickedMsgUid > 0 ? this.pal.accent : this.pal.dim2])
                  .flexShrink(0)
              }
              Text(this.pickedMsgUname !== '' ? this.pickedMsgUname : '观众')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pickedMsgUid > 0 ? this.pal.accent : this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: this.isCompactSplit ? 108 : 148 })
              if (this.pickedMsgUid > 0) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(10.5)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
              }
            }
            .id('live_picked_user_header')
            .accessibilityText('进入 ' + this.pickedMsgUname + ' 个人主页')
            .padding({ left: 6, right: 6, top: 2.5, bottom: 2.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pickedMsgUid > 0 ? this.pal.accentSoft : this.pal.surface2)
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenUserSpace(this.pickedMsgUid, this.pickedMsgUname, this.pickedMsgFace);
            })

            Text(this.pickedMsgContent)
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(12)
                .fontColor([this.pal.dim2])
            }
            .id('live_picked_close_btn')
            .accessibilityText('关闭操作栏')
            .width(24)
            .height(24)
            .flexShrink(0)
            .onClick(() => {
              this.onClearPickedMsg();
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Scroll() {
            Row({ space: 6 }) {
              Text('@TA')
                .id('live_picked_at_btn')
                .fontSize(11)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pickedMsgUid > 0 ? this.pal.accentInk : this.pal.dim)
                .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pickedMsgUid > 0 ? this.pal.accent : this.pal.surface2)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.onReplyPickedMsg();
                })

              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.person'))
                  .fontSize(11)
                  .fontColor([this.pickedMsgUid > 0 ? this.pal.accent : this.pal.dim])
                Text('主页')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pickedMsgUid > 0 ? this.pal.accent : this.pal.dim)
              }
              .id('live_picked_profile_btn')
              .accessibilityText('进入用户个人主页')
              .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pickedMsgUid > 0 ? this.pal.accentSoft : this.pal.surface2)
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenUserSpace(this.pickedMsgUid, this.pickedMsgUname, this.pickedMsgFace);
              })

              if (this.pickedMsgReplyMid > 0 && this.pickedMsgReplyUname !== '' && this.pickedMsgReplyMid !== this.pickedMsgUid) {
                Text('@' + (this.pickedMsgReplyUname.length > 6 ? (this.pickedMsgReplyUname.substring(0, 6) + '\u2026') : this.pickedMsgReplyUname) + ' 主页')
                  .id('live_picked_reply_profile_btn')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onOpenUserSpace(this.pickedMsgReplyMid, this.pickedMsgReplyUname, '');
                  })
              }

              Text('复制')
                .id('live_picked_copy_btn')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .flexShrink(0)
                .onClick(() => {
                  this.onCopyPickedMsg();
                })

              Text('屏蔽词')
                .id('live_picked_block_word_btn')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#E53945')
                .flexShrink(0)
                .onClick(() => {
                  this.onBlockPickedWord();
                })

              if (this.pickedMsgUid > 0) {
                Text('屏蔽TA')
                  .id('live_picked_block_user_btn')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#B91C1C')
                  .flexShrink(0)
                  .onClick(() => {
                    this.onBlockPickedUser();
                  })
              }
            }
            .alignItems(VerticalAlign.Center)
          }
          .scrollable(ScrollDirection.Horizontal)
          .align(Alignment.Start)
          .scrollBar(BarState.Off)
          .width('100%')
        }
        .id('live_picked_msg_bar')
        .width('100%')
        .padding({ left: this.isCompactSplit ? 10 : Tokens.pagePad, right: this.isCompactSplit ? 10 : Tokens.pagePad, top: 7, bottom: 7 })
        .backgroundColor(this.pal.surface)
        .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })
      }

      // 实时弹幕互动流 + 底部直播弹幕输入栏（开启发弹幕玻璃材质时叠放悬浮折射，关闭时保持实底紧贴布局）
      if (this.isLiveComposeGlassActive()) {
        Stack({ alignContent: Alignment.Bottom }) {
          this.liveChatContentArea(true)

          Stack({ alignContent: Alignment.TopStart }) {
            Tabs({ barPosition: BarPosition.End, barModifier: this.liveInputBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.liveInputBarBackdrop())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height(this.resolvedLiveInputBarHeight())
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)

            Column({ space: 0 }) {
              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.themeDark ? '#2EFFFFFF' : '#73FFFFFF')
                .hitTestBehavior(HitTestMode.None)

              this.liveComposerBody()
            }
            .width('100%')
            .onAreaChange((_oldArea: Area, newArea: Area) => {
              const h: number = Number(newArea.height);
              if (Number.isFinite(h) && h >= 44 && Math.abs(h - this.liveInputBarMeasuredH) >= 1) {
                this.liveInputBarMeasuredH = h;
              }
            })
          }
          .width('100%')
          .backgroundColor(Color.Transparent)
        }
        .layoutWeight(1)
        .width('100%')
      } else {
        this.liveChatContentArea(false)

        Column({ space: 0 }) {
          this.liveComposerBody()
        }
        .width('100%')
        .backgroundColor(this.pal.bg)
        .border({ width: { top: 0.5 }, color: this.pal.lineSoft })
      }
    }
    .width('100%')
    .height('100%')
  }
}
