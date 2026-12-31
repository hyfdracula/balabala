import { CommonModifier } from '@kit.ArkUI';
import { resolvePagePad } from '../../common/Adaptive';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { EmotePickerBar, RichEmoteText, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  CommentJumpLink,
  PlayerRouteParam,
  UpSpaceRouteParam,
  WhisperCardPayload,
  WhisperChatRouteParam,
  WhisperMessageItem,
  WhisperSubCardItem
} from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  buildOptimisticWhisperMessage,
  canOpenWhisperTalkerSpace,
  mergeWhisperMessagesWithLocalSent,
  resolveWhisperChatDisplayTitle,
  shouldAckWhisperSession,
  WhisperLocalMergeResult
} from '../../common/WhisperEntryRules';
import { BiliAuthApi } from '../../core/api/BiliAuthApi';
import { BiliUserApi, WhisperMessagesFetchResult, WhisperSendResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv } from '../../core/net/Md5';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  resolveWhisperChatContentHeight,
  shouldPinWhisperChatAfterResize
} from './WhisperChatLayoutRules';

/**
 * 完整 B 站私信聊天页（对齐 PiliNara 私信系统）：
 * - 拉取历史会话消息，按本人/对方区分左右气泡，内联渲染 B 站表情；
 * - 支持发送文本与表情消息、长按本人消息撤回、一键直达对方空间。
 */
@Component
export struct WhisperChatPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: WhisperChatRouteParam = { talkerId: 0, uname: '', face: '' };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.UP_REMARK_REV) upRemarkRev: number = 0;

  @State private messages: WhisperMessageItem[] = [];
  @State private loading: boolean = true;
  @State private sending: boolean = false;
  @State private draft: string = '';
  @State private emoteOpen: boolean = false;
  @State private listWidthVp: number = 0;
  @State private inputBarMeasuredH: number = 0;

  private myMid: number = 0;
  private scroller: Scroller = new Scroller();
  private latestAckSeqno: string = '';
  private lastCardLongPressAt: number = 0;
  private pageDisposed: boolean = false;
  private loadReqSeq: number = 0;
  private scrollBottomTimer: number = -1;
  private chatViewportH: number = 0;
  private localSentBuffer: WhisperMessageItem[] = [];
  private readonly inputBarModifier: CommonModifier = new CommonModifier().clip(false).hitTestBehavior(HitTestMode.None);
  private readonly chatInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('whisper_chat');

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.myMid = BiliHttp.cookieMid();
    this.latestAckSeqno = (this.param.maxSeqno ?? '').trim();
    this.localSentBuffer = [];
    void this.loadMessages(true);
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.clearChatPinBottomTimer();
    this.pageTrans.unbind();
    if (this.param.talkerId > 0) {
      const seq: string = this.latestAckSeqno !== '' ? this.latestAckSeqno : (this.param.maxSeqno ?? '');
      if (shouldAckWhisperSession(seq, this.messages.length)) {
        BiliUserApi.markWhisperTalkerCleared(this.param.talkerId, this.param.sessionType ?? 1, seq);
      }
    }
  }

  private scrollToBottomSoon(): void {
    this.scheduleChatPinBottom(60);
  }

  private clearChatPinBottomTimer(): void {
    if (this.scrollBottomTimer >= 0) {
      clearTimeout(this.scrollBottomTimer);
      this.scrollBottomTimer = -1;
    }
  }

  private scheduleChatPinBottom(delayMs: number = 80): void {
    this.clearChatPinBottomTimer();
    const safeDelay: number = Number.isFinite(delayMs) && delayMs >= 0 ? Math.floor(delayMs) : 80;
    this.scrollBottomTimer = setTimeout(() => {
      this.scrollBottomTimer = -1;
      if (this.pageDisposed) {
        return;
      }
      try {
        this.scroller.scrollEdge(Edge.Bottom);
      } catch (_e) {
      }
    }, safeDelay);
  }

  private pinChatListToBottom(): void {
    if (this.pageDisposed) {
      return;
    }
    try {
      this.scroller.scrollEdge(Edge.Bottom);
    } catch (_e) {
    }
    this.scheduleChatPinBottom(90);
  }

  private async loadMessages(showLoadingIfEmpty: boolean = true): Promise<void> {
    const reqSeq: number = ++this.loadReqSeq;
    if (showLoadingIfEmpty && this.messages.length === 0) {
      this.loading = true;
    }
    if (this.myMid <= 0 && BiliHttp.hasLoginCookie()) {
      const resolvedMid: number = await BiliAuthApi.resolveLoggedInMid();
      if (this.pageDisposed || reqSeq !== this.loadReqSeq) {
        return;
      }
      if (resolvedMid > 0) {
        this.myMid = resolvedMid;
      }
    }
    const sType: number = this.param.sessionType ?? 1;
    const res: WhisperMessagesFetchResult = await BiliUserApi.fetchWhisperMessagesWithMeta(this.param.talkerId, sType);
    if (this.pageDisposed || reqSeq !== this.loadReqSeq) {
      return;
    }
    const mergeRes: WhisperLocalMergeResult = mergeWhisperMessagesWithLocalSent(
      res.items,
      this.localSentBuffer,
      Math.floor(Date.now() / 1000)
    );
    this.localSentBuffer = mergeRes.remainingLocal;
    this.messages = mergeRes.merged;
    this.loading = false;
    if (this.param.talkerId > 0) {
      const bestSeq: string = res.maxSeqno !== '' ? res.maxSeqno : (this.param.maxSeqno ?? '').trim();
      if (bestSeq !== '') {
        this.latestAckSeqno = bestSeq;
      }
      if (shouldAckWhisperSession(bestSeq, res.items.length)) {
        BiliUserApi.markWhisperTalkerCleared(this.param.talkerId, sType, bestSeq);
        void BiliUserApi.ackWhisperSession(this.param.talkerId, bestSeq, sType);
      }
    }
    if (mergeRes.merged.length > 0) {
      this.scrollToBottomSoon();
    }
  }

  private async handleSend(): Promise<void> {
    const txt: string = this.draft.trim();
    if (txt === '' || this.sending || this.param.talkerId <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    this.sending = true;
    Haptics.confirm();
    if (this.myMid <= 0) {
      const resolvedMid: number = await BiliAuthApi.resolveLoggedInMid();
      if (this.pageDisposed) {
        return;
      }
      if (resolvedMid > 0) {
        this.myMid = resolvedMid;
      }
    }
    const res: WhisperSendResult = await BiliUserApi.sendWhisperMessageDetailed(
      this.param.talkerId,
      txt,
      this.param.sessionType ?? 1
    );
    if (this.pageDisposed) {
      return;
    }
    this.sending = false;
    if (res.ok) {
      this.draft = '';
      this.emoteOpen = false;
      Haptics.success();
      if (this.myMid > 0) {
        const localMsg: WhisperMessageItem = buildOptimisticWhisperMessage(
          res.msgKey,
          this.myMid,
          this.param.talkerId,
          txt,
          Math.floor(Date.now() / 1000)
        );
        this.localSentBuffer.push(localMsg);
        const mergeNow: WhisperLocalMergeResult = mergeWhisperMessagesWithLocalSent(
          this.messages,
          [localMsg],
          Math.floor(Date.now() / 1000)
        );
        this.messages = mergeNow.merged;
        this.loading = false;
        this.scrollToBottomSoon();
      }
      await this.loadMessages(false);
    } else {
      Toast.err(res.message !== '' ? res.message : '私信发送失败，请检查账号权限或隐私限制');
    }
  }

  private handleRecall(msg: WhisperMessageItem): void {
    if (msg.senderUid !== this.myMid || msg.recalled || msg.msgKey === '') {
      return;
    }
    Haptics.warn();
    void BiliUserApi.recallWhisperMessageDetailed(
      this.param.talkerId,
      msg.msgKey,
      this.param.sessionType ?? 1
    ).then((res: WhisperSendResult) => {
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        const nextBuf: WhisperMessageItem[] = [];
        for (let i = 0; i < this.localSentBuffer.length; i++) {
          if (this.localSentBuffer[i].msgKey !== msg.msgKey) {
            nextBuf.push(this.localSentBuffer[i]);
          }
        }
        this.localSentBuffer = nextBuf;
        Toast.ok('已撤回该条私信');
        void this.loadMessages(false);
      } else {
        Toast.err(res.message !== '' ? res.message : '撤回失败（可能超过 2 分钟撤回时限）');
      }
    });
  }

  private canOpenTalkerSpace(): boolean {
    return canOpenWhisperTalkerSpace(this.param.talkerId, this.param.sessionType ?? 1);
  }

  private openTalkerSpace(): void {
    if (!this.canOpenTalkerSpace()) {
      return;
    }
    Haptics.tap();
    const up: UpSpaceRouteParam = {
      mid: this.param.talkerId,
      name: this.param.uname,
      face: this.param.face
    };
    this.stack.pushPathByName('up_space', up);
  }

  private resolvedChatTitle(): string {
    const _rev: number = this.upRemarkRev;
    const formatted: string = (_rev >= 0 && this.param.talkerId > 0 && this.param.uname.trim() !== '')
      ? PrefsStore.formatUpName(this.param.talkerId, this.param.uname)
      : '';
    return resolveWhisperChatDisplayTitle(this.param.talkerId, this.param.uname, formatted);
  }

  private containerWidth(): number {
    if (this.listWidthVp > 100) {
      return this.listWidthVp;
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private pagePad(): number {
    return resolvePagePad(this.containerWidth());
  }

  private bubbleMaxWidth(hasAvatar: boolean): number {
    const containerW: number = this.containerWidth();
    const pad: number = resolvePagePad(containerW);
    const rowW: number = Math.max(160, containerW - pad * 2);
    const avatarReserve: number = hasAvatar ? 42 : 0;
    const avail: number = Math.max(120, rowW - avatarReserve - 16);
    const ratioCap: number = Math.floor(rowW * 0.74);
    const largeCap: number = 520;
    return Math.max(120, Math.min(avail, ratioCap, largeCap));
  }

  private bubbleContentMaxWidth(hasAvatar: boolean): number {
    return Math.max(94, this.bubbleMaxWidth(hasAvatar) - 26);
  }

  private cardBubbleWidth(hasAvatar: boolean): number {
    const maxW: number = this.bubbleMaxWidth(hasAvatar);
    const desiredCap: number = this.containerWidth() >= 600 ? 320 : 272;
    return Math.max(180, Math.min(maxW, desiredCap));
  }

  private cardCoverHeight(cardW: number): number {
    return Math.max(100, Math.round(cardW * 9 / 16));
  }

  private isVideoCardPayload(card: WhisperCardPayload): boolean {
    if (card.kind === 'video_push') {
      return true;
    }
    if (card.kind === 'share') {
      return card.bvid !== '' || card.aid > 0 ||
        (card.epId !== undefined && card.epId > 0) ||
        (card.seasonId !== undefined && card.seasonId > 0) ||
        card.source === 5 || card.source === 7 || card.source === 9 || card.source === 16 || card.source === 17;
    }
    return false;
  }

  private openVideoFromWhisper(
    bvidRaw: string,
    aidRaw: number,
    title: string,
    cover: string,
    authorName: string,
    authorMid: number,
    durationSec: number,
    isUpOwnPush: boolean,
    isMine: boolean
  ): boolean {
    const resolvedBvid: string = bvidRaw !== '' ? bvidRaw : (aidRaw > 0 ? avToBv(aidRaw) : '');
    if (resolvedBvid === '') {
      return false;
    }
    PlayPreloadCache.warmVideo(resolvedBvid, 0, undefined, true);
    const ownerName: string = authorName !== '' ? authorName : (isUpOwnPush && !isMine ? this.param.uname : '');
    const ownerMid: number = authorMid > 0
      ? authorMid
      : (isUpOwnPush && !isMine ? this.param.talkerId : 0);
    const p: PlayerRouteParam = {
      bvid: resolvedBvid,
      aid: aidRaw > 0 ? aidRaw : 0,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: ownerName,
      ownerMid: ownerMid,
      ownerFace: (isUpOwnPush && !isMine) ? this.param.face : '',
      duration: durationSec > 0 ? durationSec : 0
    };
    HeroTransition.clearPendingPlayerSource();
    pushFreshPlayerRoute(this.stack, p);
    return true;
  }

  private handleTextLinkTap(link: CommentJumpLink): void {
    if (Date.now() - this.lastCardLongPressAt < 650) {
      return;
    }
    const target: string = link.url !== '' ? link.url : link.key;
    if (target === '') {
      return;
    }
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: target,
      titleHint: link.title,
      linkKind: link.kind,
      picUrls: link.picUrls,
      picRid: link.picRid
    });
  }

  private handleSubCardTap(sub: WhisperSubCardItem, isMine: boolean): void {
    if (Date.now() - this.lastCardLongPressAt < 650) {
      return;
    }
    Haptics.tap();
    if (this.openVideoFromWhisper(sub.bvid, sub.aid, sub.title, sub.cover, '', 0, 0, true, isMine)) {
      return;
    }
    if (sub.url !== '') {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: sub.url,
        titleHint: sub.title
      });
      return;
    }
    Toast.info('该视频暂无可跳转链接');
  }

  private resolvedImageCardW(card: WhisperCardPayload, hasAvatar: boolean): number {
    const maxW: number = Math.min(this.bubbleMaxWidth(hasAvatar), 236);
    const iw: number = card.imageWidth ?? 0;
    const ih: number = card.imageHeight ?? 0;
    if (iw > 0 && ih > 0) {
      const ratio: number = iw / ih;
      if (ratio < 0.72) {
        return Math.max(120, Math.min(maxW, Math.round(210 * ratio)));
      }
      return Math.max(132, maxW);
    }
    return Math.max(132, Math.min(maxW, 204));
  }

  private resolvedImageCardH(card: WhisperCardPayload, cardW: number): number {
    const iw: number = card.imageWidth ?? 0;
    const ih: number = card.imageHeight ?? 0;
    if (iw > 0 && ih > 0) {
      return Math.max(92, Math.min(252, Math.round(cardW * ih / iw)));
    }
    return Math.max(112, Math.round(cardW * 0.75));
  }

  private handleCardTap(msg: WhisperMessageItem, card: WhisperCardPayload, isMine: boolean): void {
    if (Date.now() - this.lastCardLongPressAt < 650) {
      return;
    }
    Haptics.tap();
    if (card.kind === 'image') {
      const targetImg: string = (card.rawImageUrl !== undefined && card.rawImageUrl !== '') ? card.rawImageUrl : card.cover;
      if (targetImg !== '') {
        HeroTransition.openBigImage(this.getUIContext(), targetImg, 'whisper_img_' + msg.msgKey, Tokens.rMd);
      }
      return;
    }
    if (card.invalid === true) {
      Toast.info('该视频或内容已失效，无法打开');
      return;
    }
    if (card.epId !== undefined && card.epId > 0) {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: 'https://www.bilibili.com/bangumi/play/ep' + String(card.epId),
        titleHint: card.title
      });
      return;
    }
    if (card.seasonId !== undefined && card.seasonId > 0) {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: 'https://www.bilibili.com/bangumi/play/ss' + String(card.seasonId),
        titleHint: card.title
      });
      return;
    }
    if (card.kind === 'live' && card.roomId !== undefined && card.roomId > 0) {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: card.url !== '' ? card.url : ('https://live.bilibili.com/' + String(card.roomId)),
        titleHint: card.title
      });
      return;
    }
    if (this.isVideoCardPayload(card)) {
      const opened: boolean = this.openVideoFromWhisper(
        card.bvid,
        card.aid,
        card.title,
        card.cover,
        card.author,
        card.authorMid ?? 0,
        card.durationSec ?? 0,
        card.kind === 'video_push',
        isMine
      );
      if (opened) {
        return;
      }
    }
    if (card.url !== '') {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: card.url,
        titleHint: card.title
      });
      return;
    }
    Toast.info('该卡片暂无可跳转链接');
  }

  private whisperCardBg(isMine: boolean): ResourceColor {
    if (isMine) {
      return this.themeDark ? '#262936' : '#FFFFFF';
    }
    return Mat.cardBg(this.hdsOn);
  }

  private whisperCardBorder(isMine: boolean): BorderOptions {
    if (isMine) {
      return { width: 1, color: Tokens.accentSoft };
    }
    return Mat.cardBorder(this.hdsOn);
  }

  @Builder
  whisperCardBubble(msg: WhisperMessageItem, card: WhisperCardPayload, isMine: boolean, hasAvatar: boolean) {
    if (card.kind === 'image') {
      Column({ space: 4 }) {
        Image(card.cover)
          .width(this.resolvedImageCardW(card, hasAvatar))
          .height(this.resolvedImageCardH(card, this.resolvedImageCardW(card, hasAvatar)))
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .clip(true)
        Text(Format.relativeTime(msg.timestamp) + (isMine ? ' · 长按可撤回' : ''))
          .fontSize(9.5)
          .fontColor(Tokens.dim2)
          .padding({ left: 4, right: 4, bottom: 2 })
      }
      .padding(4)
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.whisperCardBg(isMine))
      .border(this.whisperCardBorder(isMine))
      .alignItems(isMine ? HorizontalAlign.End : HorizontalAlign.Start)
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        this.handleCardTap(msg, card, isMine);
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            if (isMine) {
              this.lastCardLongPressAt = Date.now();
              this.handleRecall(msg);
            }
          })
      )
    } else if (card.kind === 'video_list' && card.subCards !== undefined && card.subCards.length > 0) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          Text(card.badge)
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
          Text(card.title)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        ForEach(card.subCards, (sub: WhisperSubCardItem, sIdx: number) => {
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              if (sub.cover !== '') {
                Image(sub.cover)
                  .width('100%')
                  .height('100%')
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
              } else {
                SymbolGlyph($r('sys.symbol.play_video'))
                  .fontSize(20)
                  .fontColor([Tokens.accent])
              }
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(11)
                  .fontColor(['#FFFFFF'])
                  .margin({ left: 1 })
              }
              .width(24)
              .height(24)
              .borderRadius(12)
              .backgroundColor('#7A000000')
              .hitTestBehavior(HitTestMode.None)
            }
            .width(96)
            .height(54)
            .borderRadius(Tokens.rSm)
            .backgroundColor(Tokens.surface2)
            .clip(true)
            .flexShrink(0)

            Column({ space: 3 }) {
              Text(sub.title)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .lineHeight(17)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Row({ space: 6 }) {
                if (sub.statPrimary !== '') {
                  Text(sub.statPrimary)
                    .fontSize(10)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                }
                if (sub.statSecondary !== '') {
                  Text(sub.statSecondary)
                    .fontSize(10)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                }
                if (sub.statPrimary === '' && sub.pubDate !== '') {
                  Text(sub.pubDate)
                    .fontSize(10)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                }
              }
              .width('100%')
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .id('whisper_subvideo_' + msg.msgKey + '_' + String(sIdx))
          .width('100%')
          .padding(6)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.themeDark ? '#18FFFFFF' : '#08000000')
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.handleSubCardTap(sub, isMine);
          })
        }, (sub: WhisperSubCardItem) => sub.bvid !== '' ? sub.bvid : (sub.aid > 0 ? ('av' + String(sub.aid)) : sub.url))

        Row() {
          Text('点击视频即可播放')
            .fontSize(10)
            .fontColor(Tokens.accent)
          Blank()
          Text(Format.relativeTime(msg.timestamp))
            .fontSize(9.5)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .id('whisper_card_vlist_' + msg.msgKey)
      .width(this.cardBubbleWidth(hasAvatar))
      .padding({ left: 11, right: 11, top: 10, bottom: 9 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.whisperCardBg(isMine))
      .border(this.whisperCardBorder(isMine))
      .clip(true)
    } else if (this.isVideoCardPayload(card)) {
      Column({ space: 0 }) {
        // 16:9 视频封面窗口（缺封面精简包自动降级可点击占位视频卡，失效视频呈现灰态）
        Stack({ alignContent: Alignment.Center }) {
          if (card.cover !== '' && card.invalid !== true) {
            Image(card.cover)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .backgroundColor(Tokens.surface2)
          } else {
            Column({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.play_video'))
                .fontSize(28)
                .fontColor([card.invalid === true ? Tokens.dim2 : Tokens.accent])
              Text(card.invalid === true ? '视频已失效' : (card.bvid !== '' ? card.bvid : '点击播放视频'))
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxLines(1)
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor(this.themeDark ? '#1D202A' : '#ECEFF4')
          }

          if (card.cover !== '' && card.invalid !== true) {
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Bottom,
                colors: [['#22000000', 0.0], ['#00000000', 0.45], ['#88000000', 1.0]]
              })
              .hitTestBehavior(HitTestMode.None)

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(18)
                .fontColor(['#FFFFFF'])
                .margin({ left: 2 })
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor('#7A000000')
            .border({ width: 0.8, color: '#55FFFFFF' })
            .hitTestBehavior(HitTestMode.None)
          }

          // 顶部角标 + 底部播放数据/时长栏
          Column() {
            Row() {
              Text(card.invalid === true ? '已失效' : card.badge)
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(card.invalid === true ? '#99555555' : '#99000000')
              Blank()
            }
            .width('100%')

            Blank()

            Row({ space: 6 }) {
              if (card.viewCount !== undefined && card.viewCount > 0) {
                Text(Format.count(card.viewCount) + '播放')
                  .fontSize(10)
                  .fontColor('#F2FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor('#7A000000')
              }
              if (card.danmakuCount !== undefined && card.danmakuCount > 0) {
                Text(Format.count(card.danmakuCount) + '弹幕')
                  .fontSize(10)
                  .fontColor('#F2FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor('#7A000000')
              }
              Blank()
              if (card.durationSec !== undefined && card.durationSec > 0) {
                Text(Format.duration(card.durationSec))
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor('#99000000')
              }
            }
            .width('100%')
          }
          .width('100%')
          .height('100%')
          .padding(8)
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height(this.cardCoverHeight(this.cardBubbleWidth(hasAvatar)))
        .backgroundColor(Tokens.surface2)
        .opacity(card.invalid === true ? 0.65 : 1.0)

        Column({ space: 5 }) {
          Text(card.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(card.invalid === true ? Tokens.dim2 : Tokens.fg)
            .lineHeight(20)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (card.subtitle !== '') {
            Text(card.subtitle)
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .lineHeight(17)
              .maxLines(3)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          Row({ space: 6 }) {
            if (card.author !== '') {
              Text(card.author)
                .fontSize(10.5)
                .fontColor(Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            } else {
              Text(card.invalid === true ? '视频已失效' : '点击观看视频')
                .fontSize(10.5)
                .fontColor(card.invalid === true ? Tokens.dim2 : Tokens.accent)
                .maxLines(1)
                .layoutWeight(1)
            }
            Text(Format.relativeTime(msg.timestamp) + (isMine ? ' · 长按撤回' : ''))
              .fontSize(9.5)
              .fontColor(Tokens.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ left: 11, right: 11, top: 9, bottom: 9 })
      }
      .id('whisper_card_video_' + msg.msgKey)
      .width(this.cardBubbleWidth(hasAvatar))
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.whisperCardBg(isMine))
      .border(this.whisperCardBorder(isMine))
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        this.handleCardTap(msg, card, isMine);
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            if (isMine) {
              this.lastCardLongPressAt = Date.now();
              this.handleRecall(msg);
            }
          })
      )
    } else {
      // 专栏 / 直播 / 通知 / 动态 / 往期卡片
      Column({ space: 0 }) {
        if (card.cover !== '') {
          Stack({ alignContent: Alignment.TopStart }) {
            Image(card.cover)
              .width('100%')
              .height(Math.max(88, Math.round(this.cardBubbleWidth(hasAvatar) * 0.48)))
              .objectFit(ImageFit.Cover)
              .backgroundColor(Tokens.surface2)
            Text(card.badge)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(card.kind === 'live' ? '#CCFB7299' : '#99000000')
              .margin({ left: 8, top: 8 })
          }
          .width('100%')
        }

        Column({ space: 5 }) {
          if (card.cover === '') {
            Row({ space: 6 }) {
              Text(card.badge)
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
              Blank()
            }
            .width('100%')
          }

          Text(card.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .lineHeight(20)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (card.subtitle !== '') {
            Text(card.subtitle)
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .lineHeight(17)
              .maxLines(4)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }

          Row({ space: 6 }) {
            if (card.url !== '') {
              Row({ space: 2 }) {
                Text(card.kind === 'live' ? '进入直播间' : (card.kind === 'article' ? '阅读专栏' : '查看详情'))
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(10)
                  .fontColor([Tokens.accent])
              }
            }
            Blank()
            Text(Format.relativeTime(msg.timestamp) + (isMine ? ' · 长按撤回' : ''))
              .fontSize(9.5)
              .fontColor(Tokens.dim2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .padding({ left: 11, right: 11, top: 9, bottom: 9 })
      }
      .width(this.cardBubbleWidth(hasAvatar))
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.whisperCardBg(isMine))
      .border(this.whisperCardBorder(isMine))
      .clip(true)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        this.handleCardTap(msg, card, isMine);
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            if (isMine) {
              this.lastCardLongPressAt = Date.now();
              this.handleRecall(msg);
            }
          })
      )
    }
  }

  private resolvedInputBarHeight(): number {
    return this.inputBarMeasuredH > 40 ? this.inputBarMeasuredH : (58 + this.bottomInset);
  }

  private isBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private inputFieldBg(): ResourceColor {
    if (this.isBarGlassOn()) {
      return this.themeDark ? '#24FFFFFF' : '#12000000';
    }
    return Tokens.surface2;
  }

  @Builder
  inputBarBackdrop() {
    Row()
      .width('100%')
      .height('100%')
      .backgroundColor(Mat.barBg(this.isBarGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.barEffect(this.isBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .systemMaterial(Mat.barMaterial(this.isBarGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: this.resolvedChatTitle(),
      subtitle: '',
      titlePillId: 'whisper_chat_title_pill',
      rightLabel: this.canOpenTalkerSpace() ? '主页' : '',
      rightLeadingSymbol: this.canOpenTalkerSpace() ? $r('sys.symbol.person') : undefined,
      rightAccent: false,
      onBack: () => { this.stack.pop(); },
      onRight: () => { this.openTalkerSpace(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Bottom }) {
        if (this.loading && this.messages.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .width('100%')
          .height('100%')
          .padding({ bottom: this.resolvedInputBarHeight() })
          .justifyContent(FlexAlign.Center)
        } else if (this.messages.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.message'),
              title: '暂无聊天记录',
              desc: '在下方输入消息即可发起私信会话'
            })
          }
          .width('100%')
          .height('100%')
          .padding({ bottom: this.resolvedInputBarHeight() })
        } else {
          List({ space: 10, scroller: this.scroller }) {
            ForEach(this.messages, (msg: WhisperMessageItem) => {
              ListItem() {
                if (msg.recalled) {
                  Text(msg.senderUid === this.myMid ? '你撤回了一条消息' : '对方撤回了一条消息')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                    .padding({ top: 4, bottom: 4 })
                } else if (msg.card !== undefined && msg.card.isSystemTip === true) {
                  Text(msg.card.title)
                    .fontSize(11)
                    .fontColor(msg.card.url !== '' ? Tokens.accent : Tokens.dim2)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 4, bottom: 4 })
                    .onClick(() => {
                      if (msg.card !== undefined && msg.card.url !== '') {
                        Haptics.tap();
                        void BiliLinkNavigator.open({
                          stack: this.stack,
                          rawUrl: msg.card.url,
                          titleHint: msg.card.title
                        });
                      }
                    })
                } else if (msg.senderUid === this.myMid) {
                  Row({ space: 8 }) {
                    Blank()
                    if (msg.card !== undefined) {
                      this.whisperCardBubble(msg, msg.card, true, false)
                    } else {
                      Column({ space: 4 }) {
                        RichEmoteText({
                          content: msg.content,
                          fontSizeVal: Tokens.fsBody,
                          fontColorVal: Tokens.accentInk,
                          linkColorVal: Tokens.accentInk,
                          underlineLinks: true,
                          lineHeightVal: 20,
                          fillWidth: false,
                          maxWidthVal: this.bubbleContentMaxWidth(false),
                          enableLinks: true,
                          onLinkClick: (link: CommentJumpLink) => {
                            this.handleTextLinkTap(link);
                          }
                        })
                        Text(Format.relativeTime(msg.timestamp) + ' · 长按可撤回')
                          .fontSize(9.5)
                          .fontColor('#CCFFFFFF')
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: this.bubbleContentMaxWidth(false) })
                      }
                      .constraintSize({ maxWidth: this.bubbleMaxWidth(false) })
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Tokens.accent)
                      .alignItems(HorizontalAlign.End)
                      .clip(true)
                      .gesture(
                        LongPressGesture({ repeat: false, duration: 420 })
                          .onAction(() => {
                            this.lastCardLongPressAt = Date.now();
                            this.handleRecall(msg);
                          })
                      )
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                } else {
                  Row({ space: 8 }) {
                    if (this.param.face !== '') {
                      Image(this.param.face)
                        .width(34)
                        .height(34)
                        .borderRadius(17)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                        .flexShrink(0)
                        .onClick(() => {
                          if (this.param.talkerId > 0) {
                            Haptics.tap();
                            const up: UpSpaceRouteParam = { mid: this.param.talkerId, name: this.param.uname, face: this.param.face };
                            this.stack.pushPathByName('up_space', up);
                          }
                        })
                    }
                    if (msg.card !== undefined) {
                      this.whisperCardBubble(msg, msg.card, false, this.param.face !== '')
                    } else {
                      Column({ space: 4 }) {
                        RichEmoteText({
                          content: msg.content,
                          fontSizeVal: Tokens.fsBody,
                          fontColorVal: Tokens.fg,
                          lineHeightVal: 20,
                          fillWidth: false,
                          maxWidthVal: this.bubbleContentMaxWidth(this.param.face !== ''),
                          enableLinks: true,
                          onLinkClick: (link: CommentJumpLink) => {
                            this.handleTextLinkTap(link);
                          }
                        })
                        Text(Format.relativeTime(msg.timestamp))
                          .fontSize(9.5)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: this.bubbleContentMaxWidth(this.param.face !== '') })
                      }
                      .constraintSize({ maxWidth: this.bubbleMaxWidth(this.param.face !== '') })
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .alignItems(HorizontalAlign.Start)
                      .clip(true)
                    }
                    Blank()
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                }
              }
            }, (msg: WhisperMessageItem) => msg.msgKey + '_' + (msg.recalled ? '1' : '0') + '_' + (msg.card !== undefined ? msg.card.kind : 't'))
          }
          .width('100%')
          .height('100%')
          .contentStartOffset(FloatingBarSpec.contentTopPad(this.topInset, false))
          .contentEndOffset(this.resolvedInputBarHeight() + 8)
          .padding({ left: this.pagePad(), right: this.pagePad(), top: 6, bottom: 12 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
            if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
              return { offsetRemain: 0 };
            }
            return undefined;
          })
        }

        // 底部悬浮私信输入栏（底层 Tabs BarPosition.End 激活 API 26 原生 Mat.bar 光感折射，上层交互输入区不与键盘/安全区冲突）
        Stack({ alignContent: Alignment.TopStart }) {
          Tabs({ barPosition: BarPosition.End, barModifier: this.inputBarModifier }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.inputBarBackdrop())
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
          .height(this.resolvedInputBarHeight())
          .clip(false)
          .expandSafeArea([], [])
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)

          Column({ space: 0 }) {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.hdsOn && this.materialQuality !== 'smooth'
                ? (this.themeDark ? '#26FFFFFF' : '#66FFFFFF')
                : Tokens.lineSoft)
              .hitTestBehavior(HitTestMode.None)

            Column({ space: 8 }) {
              if (this.emoteOpen) {
                EmotePickerBar({
                  onPick: (tok: string) => {
                    this.chatInputCtrl.insertEmote(tok);
                  }
                })
              }
              Row({ space: 8 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.face_smiling'))
                    .fontSize(19)
                    .fontColor([this.emoteOpen ? Tokens.accent : Tokens.dim])
                }
                .id('whisper_emote_toggle_btn')
                .width(36)
                .height(36)
                .borderRadius(18)
                .backgroundColor(this.inputFieldBg())
                .onClick(() => {
                  Haptics.tick();
                  if (!this.emoteOpen) {
                    this.chatInputCtrl.stopEditing();
                  }
                  this.emoteOpen = !this.emoteOpen;
                })

                EmoteRichInput({
                  text: this.draft,
                  placeholder: '发送私信消息...',
                  inputId: 'whisper_msg_input',
                  singleLineMode: true,
                  fixedHeightVal: 38,
                  fontSizeVal: Tokens.fsBody,
                  bgColorVal: this.inputFieldBg(),
                  borderRadiusVal: Tokens.rPill,
                  padLeft: 14,
                  padRight: 14,
                  padTop: 9,
                  padBottom: 9,
                  enterKey: EnterKeyType.Send,
                  inputController: this.chatInputCtrl,
                  onInputFocus: () => {
                    this.scheduleChatPinBottom(160);
                  },
                  onDraftChange: (v: string) => { this.draft = v; },
                  onSubmitInput: () => { void this.handleSend(); }
                })
                  .layoutWeight(1)

                Text(this.sending ? '...' : '发送')
                  .id('whisper_send_btn')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { void this.handleSend(); })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: this.pagePad(), right: this.pagePad(), top: 8, bottom: this.bottomInset + 12 })
          }
          .width('100%')
          .onAreaChange((_oldArea: Area, newArea: Area) => {
            const h: number = Number(newArea.height);
            if (Number.isFinite(h) && h >= 44 && Math.abs(h - this.inputBarMeasuredH) >= 1) {
              const prevContentH: number = resolveWhisperChatContentHeight(this.chatViewportH, this.resolvedInputBarHeight());
              this.inputBarMeasuredH = h;
              const nextContentH: number = resolveWhisperChatContentHeight(this.chatViewportH, this.resolvedInputBarHeight());
              if (shouldPinWhisperChatAfterResize(prevContentH, nextContentH)) {
                this.pinChatListToBottom();
              }
            }
          })
        }
        .width('100%')
        .backgroundColor(Color.Transparent)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 100 && Math.abs(w - this.listWidthVp) >= 1) {
          this.listWidthVp = w;
        }
        const h: number = Number(newArea.height);
        if (Number.isFinite(h) && h > 100 && Math.abs(h - this.chatViewportH) >= 1) {
          const prevContentH: number = resolveWhisperChatContentHeight(this.chatViewportH, this.resolvedInputBarHeight());
          this.chatViewportH = h;
          const nextContentH: number = resolveWhisperChatContentHeight(this.chatViewportH, this.resolvedInputBarHeight());
          if (shouldPinWhisperChatAfterResize(prevContentH, nextContentH)) {
            this.pinChatListToBottom();
          }
        }
      })
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      return false;
    })
  }
}
