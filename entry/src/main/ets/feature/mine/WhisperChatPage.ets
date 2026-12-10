import { resolvePagePad } from '../../common/Adaptive';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  UpSpaceRouteParam,
  WhisperChatRouteParam,
  WhisperMessageItem
} from '../../common/Types';
import { BiliUserApi, WhisperMessagesFetchResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';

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
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private messages: WhisperMessageItem[] = [];
  @State private loading: boolean = true;
  @State private sending: boolean = false;
  @State private draft: string = '';
  @State private emoteOpen: boolean = false;
  @State private listWidthVp: number = 0;

  private myMid: number = 0;
  private scroller: Scroller = new Scroller();
  private latestAckSeqno: string = '';

  aboutToAppear(): void {
    this.myMid = BiliHttp.cookieMid();
    this.latestAckSeqno = (this.param.maxSeqno ?? '').trim();
    void this.loadMessages();
  }

  aboutToDisappear(): void {
    if (this.param.talkerId > 0) {
      const seq: string = this.latestAckSeqno !== '' ? this.latestAckSeqno : (this.param.maxSeqno ?? '');
      BiliUserApi.markWhisperTalkerCleared(this.param.talkerId, this.param.sessionType ?? 1, seq);
    }
  }

  private async loadMessages(): Promise<void> {
    this.loading = true;
    const sType: number = this.param.sessionType ?? 1;
    const res: WhisperMessagesFetchResult = await BiliUserApi.fetchWhisperMessagesWithMeta(this.param.talkerId, sType);
    this.messages = res.items;
    this.loading = false;
    if (this.param.talkerId > 0) {
      const bestSeq: string = res.maxSeqno !== '' ? res.maxSeqno : (this.param.maxSeqno ?? '').trim();
      if (bestSeq !== '') {
        this.latestAckSeqno = bestSeq;
      }
      BiliUserApi.markWhisperTalkerCleared(this.param.talkerId, sType, bestSeq);
      void BiliUserApi.ackWhisperSession(this.param.talkerId, bestSeq, sType);
    }
    setTimeout(() => {
      try {
        this.scroller.scrollEdge(Edge.Bottom);
      } catch (_e) {
      }
    }, 60);
  }

  private async handleSend(): Promise<void> {
    const txt: string = this.draft.trim();
    if (txt === '' || this.sending || this.param.talkerId <= 0) {
      return;
    }
    this.sending = true;
    Haptics.confirm();
    const ok: boolean = await BiliUserApi.sendWhisperMessage(this.param.talkerId, txt);
    this.sending = false;
    if (ok) {
      this.draft = '';
      this.emoteOpen = false;
      Haptics.success();
      await this.loadMessages();
    } else {
      Toast.err('私信发送失败，请检查账号权限或隐私限制');
    }
  }

  private handleRecall(msg: WhisperMessageItem): void {
    if (msg.senderUid !== this.myMid || msg.recalled || msg.msgKey === '') {
      return;
    }
    Haptics.warn();
    void BiliUserApi.recallWhisperMessage(this.param.talkerId, msg.msgKey).then((ok: boolean) => {
      if (ok) {
        Toast.ok('已撤回该条私信');
        void this.loadMessages();
      } else {
        Toast.err('撤回失败（可能超过 2 分钟撤回时限）');
      }
    });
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

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: this.param.uname !== '' ? this.param.uname : ('用户 ' + this.param.talkerId),
      subtitle: '',
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Column() {
        if (this.loading && this.messages.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            LoadingProgress().width(30).height(30).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.messages.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.message'),
              title: '暂无聊天记录',
              desc: ''
            })
          }
          .layoutWeight(1)
          .width('100%')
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
                } else if (msg.senderUid === this.myMid) {
                  Row({ space: 8 }) {
                    Blank()
                    Column({ space: 4 }) {
                      RichEmoteText({
                        content: msg.content,
                        fontSizeVal: Tokens.fsBody,
                        fontColorVal: Tokens.accentInk,
                        lineHeightVal: 20,
                        fillWidth: false,
                        maxWidthVal: this.bubbleContentMaxWidth(false)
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
                          this.handleRecall(msg);
                        })
                    )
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
                    Column({ space: 4 }) {
                      RichEmoteText({
                        content: msg.content,
                        fontSizeVal: Tokens.fsBody,
                        fontColorVal: Tokens.fg,
                        lineHeightVal: 20,
                        fillWidth: false,
                        maxWidthVal: this.bubbleContentMaxWidth(this.param.face !== '')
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
                    Blank()
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                }
              }
            }, (msg: WhisperMessageItem) => msg.msgKey + '_' + (msg.recalled ? '1' : '0'))
          }
          .layoutWeight(1)
          .width('100%')
          .contentStartOffset(FloatingBarSpec.contentTopPad(this.topInset, false))
          .padding({ left: this.pagePad(), right: this.pagePad(), top: 6, bottom: 12 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
        }

        Column({ space: 8 }) {
          if (this.emoteOpen) {
            EmotePickerBar({
              onPick: (tok: string) => {
                this.draft = this.draft + tok;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face_smiling'))
                .fontSize(19)
                .fontColor([this.emoteOpen ? Tokens.accent : Tokens.dim])
            }
            .width(36)
            .height(36)
            .borderRadius(18)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.emoteOpen = !this.emoteOpen;
            })

            TextInput({ text: this.draft, placeholder: '发送私信消息...' })
              .layoutWeight(1)
              .height(38)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.draft = v; })
              .onSubmit(() => { void this.handleSend(); })

            Text(this.sending ? '...' : '发送')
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
        .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.bg)
        .backgroundEffect(Mat.glassEffect(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
        .border({ width: { top: 0.5 }, color: this.hdsOn ? Mat.cardBorderColor(true) : Tokens.lineSoft })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 100 && Math.abs(w - this.listWidthVp) >= 1) {
          this.listWidthVp = w;
        }
      })
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
