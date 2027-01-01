import { resolveReadingMaxWidth } from '../../common/Adaptive';
import {
  FloatingBarSpec,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { DiagLog } from '../../common/DiagLog';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { MarkdownTextView } from '../../common/MarkdownText';
import { shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { Toast } from '../../common/Toast';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  allocateAppMouseTextSelectionOwnerId,
  markAppMouseTextSelectionPress
} from '../../core/comment/CommentCopyPolicy';
import { XiaoXingAskResult, XiaoXingClient } from '../../core/api/XiaoXingClient';
import {
  DEFAULT_XIAOXING_QUICK_PROMPTS,
  FeedbackDraftRouteParam,
  XIAOXING_MAX_QUESTION_CHARS,
  XiaoXingAction,
  XiaoXingMessage,
  XiaoXingStatusInfo,
  formatXiaoXingQuotaBadge,
  normalizeXiaoXingQuestion
} from '../../core/api/XiaoXingHelpers';
import {
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsPageOuterPadH
} from './SettingsWidgets';

/**
 * BalaBala 软件内「问小行」AI 助手问答页：
 * - 与 QQ 群助手小行共享 Cloudflare D1 实时产品设置文档与工单修复进度；
 * - 零配置开箱即用（免费日额度充足，由后端 OpenCode DeepSeek 托管），支持 SSE 流式输出；
 * - 支持一键附带脱敏设置摘要与最近运行日志排查故障，并支持回答底部一键直达设置页或转提交反馈工单。
 */
@Component
export struct XiaoXingAssistantPage {
  @Consume('stack') stack: NavPathStack;
  @Prop initialQuestion: string = '';

  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('xiaoxing_assistant');
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private messages: XiaoXingMessage[] = [];
  @State private draft: string = '';
  @State private sending: boolean = false;
  @State private streamText: string = '';
  @State private streamActions: XiaoXingAction[] = [];
  @State private attachDiagLog: boolean = false;
  @State private diagLogCount: number = 0;

  @State private statusLoaded: boolean = false;
  @State private serviceReady: boolean = true;
  @State private modelLabel: string = 'DeepSeek（OpenCode）';
  @State private dailyLimit: number = 200;
  @State private remainingToday: number = 200;
  @State private latestVersion: string = '';
  @State private quickPrompts: string[] = DEFAULT_XIAOXING_QUICK_PROMPTS.slice();
  @State private entered: boolean = true;

  @State private headerScrolled: boolean = false;
  private listScroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scrollTimer: number = -1;
  private autoSendTimer: number = -1;
  private disposed: boolean = false;
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('xiaoxing_input');
  private readonly mouseSelectionOwnerId: number = allocateAppMouseTextSelectionOwnerId();
  private mouseSelectionPressed: boolean = false;

  private pressMouseSelection(): void {
    this.mouseSelectionPressed = true;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, true);
  }

  private releaseMouseSelectionPress(): void {
    if (!this.mouseSelectionPressed) {
      return;
    }
    this.mouseSelectionPressed = false;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, false);
  }

  private handleSelectableMouseTouch(ev: TouchEvent): void {
    if (ev.source !== SourceType.Mouse) {
      return;
    }
    if (ev.type === TouchType.Down) {
      this.pressMouseSelection();
    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.releaseMouseSelectionPress();
    }
  }

  private handleSelectableMouseEvent(ev: MouseEvent): void {
    if (ev.action === MouseAction.Press) {
      if (ev.button === MouseButton.Left) {
        this.pressMouseSelection();
      }
    } else if (ev.action === MouseAction.Release || ev.action === MouseAction.CANCEL) {
      this.releaseMouseSelectionPress();
    }
  }

  aboutToAppear(): void {
    this.messages = XiaoXingClient.loadHistory();
    this.diagLogCount = DiagLog.count();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;
      this.wave.armEnter(() => {
        this.entered = true;
      });
    } else {
      this.entered = true;
    }
    this.refreshStatus();
    const initQ: string = normalizeXiaoXingQuestion(this.initialQuestion);
    if (initQ !== '') {
      this.draft = initQ;
      this.autoSendTimer = setTimeout(() => {
        this.autoSendTimer = -1;
        if (!this.disposed && !this.sending && this.draft.trim() === initQ) {
          this.sendQuestion(initQ);
        }
      }, 260);
    } else if (this.messages.length > 0) {
      this.scheduleScrollBottom(80);
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.releaseMouseSelectionPress();
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
    if (this.autoSendTimer >= 0) {
      clearTimeout(this.autoSendTimer);
      this.autoSendTimer = -1;
    }
  }

  private async refreshStatus(): Promise<void> {
    const info: XiaoXingStatusInfo = await XiaoXingClient.fetchStatus();
    if (this.disposed) {
      return;
    }
    this.statusLoaded = true;
    this.serviceReady = info.ready;
    this.modelLabel = info.modelLabel;
    this.dailyLimit = info.dailyLimit;
    this.remainingToday = info.remainingToday;
    this.latestVersion = info.latestVersion;
    if (info.quickPrompts.length > 0) {
      this.quickPrompts = info.quickPrompts.slice();
    }
  }

  private scheduleScrollBottom(delayMs: number = 40): void {
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      if (!this.disposed) {
        try {
          this.listScroller.scrollEdge(Edge.Bottom);
        } catch (_e) {
        }
      }
    }, delayMs);
  }

  private clearConversation(): void {
    if (this.sending) {
      Toast.info('小行正在回复中，请稍候');
      return;
    }
    this.messages = [];
    this.streamText = '';
    this.streamActions = [];
    XiaoXingClient.clearHistory();
    Haptics.tap();
    Toast.info('已清空对话记录');
  }

  private handleActionTap(act: XiaoXingAction): void {
    Haptics.tap();
    if (act.type === 'open_setting' && act.route !== '') {
      this.stack.pushPathByName(act.route, null);
      return;
    }
    if (act.type === 'create_feedback') {
      const param: FeedbackDraftRouteParam = {
        draftKind: act.kind !== '' ? act.kind : 'bug',
        draftBody: act.draft
      };
      this.stack.pushPathByName('settings_feedback', param);
    }
  }

  private async sendQuestion(overrideText: string = ''): Promise<void> {
    if (this.sending) {
      return;
    }
    const raw: string = overrideText !== '' ? overrideText : this.draft;
    const question: string = normalizeXiaoXingQuestion(raw);
    if (question === '') {
      Toast.info('先输入你想问小行的问题');
      return;
    }

    Haptics.tap();
    const prior: XiaoXingMessage[] = this.messages.slice();
    const userMsg: XiaoXingMessage = {
      id: 'u_' + String(Date.now()),
      role: 'user',
      content: question,
      createdAt: Date.now(),
      actions: [],
      errorText: ''
    };
    const nextList: XiaoXingMessage[] = this.messages.slice();
    nextList.push(userMsg);
    this.messages = nextList;
    XiaoXingClient.saveHistory(nextList);

    this.draft = '';
    this.sending = true;
    this.streamText = '';
    this.streamActions = [];
    this.scheduleScrollBottom(30);

    const res: XiaoXingAskResult = await XiaoXingClient.askStream(
      question,
      prior,
      this.attachDiagLog,
      (limit: number, rem: number, latestVer: string, mdl: string) => {
        if (this.disposed) {
          return;
        }
        if (limit >= 0) {
          this.dailyLimit = limit;
        }
        if (rem >= 0) {
          this.remainingToday = rem;
        }
        if (latestVer !== '') {
          this.latestVersion = latestVer;
        }
        if (mdl !== '') {
          this.modelLabel = mdl;
        }
        this.serviceReady = true;
        this.statusLoaded = true;
      },
      (acc: string) => {
        if (this.disposed) {
          return;
        }
        this.streamText = acc;
        this.scheduleScrollBottom(45);
      },
      (acts: XiaoXingAction[]) => {
        if (this.disposed) {
          return;
        }
        this.streamActions = acts.slice();
        this.scheduleScrollBottom(45);
      }
    );

    if (this.disposed) {
      return;
    }

    const finalActions: XiaoXingAction[] = res.actions.length > 0 ? res.actions : this.streamActions.slice();
    if (!res.ok && finalActions.length === 0) {
      finalActions.push({
        type: 'create_feedback',
        route: 'settings_feedback',
        label: '直接提交反馈工单',
        kind: 'bug',
        draft: question
      });
    }

    const replyMsg: XiaoXingMessage = {
      id: 'a_' + String(Date.now()),
      role: 'assistant',
      content: res.ok ? res.content : (res.content !== '' ? res.content : res.error),
      createdAt: Date.now(),
      actions: finalActions,
      errorText: res.ok ? '' : res.error
    };
    const committed: XiaoXingMessage[] = this.messages.slice();
    committed.push(replyMsg);
    this.messages = committed;
    XiaoXingClient.saveHistory(committed);

    this.sending = false;
    this.streamText = '';
    this.streamActions = [];
    this.scheduleScrollBottom(40);
  }

  private pageBgColor(): string {
    return this.themeDark && this.pureBlackDark ? Tokens.bg : Tokens.bg;
  }

  @Builder
  topFloatingBar() {
    Stack({ alignContent: Alignment.Top }) {
      TopGradientBlurBackdrop({
        maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, false),
        topInset: this.topInset,
        doubleRow: false,
        immersive: false,
        titleContentTopVp: FloatingBarSpec.contentTopPad(this.topInset, false),
        stickyScrolled: this.headerScrolled
      })
        .hitTestBehavior(HitTestMode.None)

      Row({ space: 8 }) {
        GlassSymbolButton({
          symbol: $r('sys.symbol.chevron_left'),
          label: '返回',
          btnSize: 40,
          iconSize: 19,
          onTap: () => {
            this.stack.pop();
          }
        })
          .id('xiaoxing_back_btn')

        FloatingTitlePill({
          title: '问小行',
          subtitle: this.statusLoaded ? (this.serviceReady ? '在线答疑' : '维护中') : '',
          dotColor: this.serviceReady ? '#10B981' : this.pal.dim2,
          maxWidthVp: 168
        })

        Blank()

        GlassSymbolButton({
          symbol: $r('sys.symbol.doc_plaintext_and_pencil'),
          label: '提反馈',
          btnSize: 40,
          iconSize: 18,
          onTap: () => {
            this.stack.pushPathByName('settings_feedback', null);
          }
        })
          .id('xiaoxing_goto_feedback_btn')

        if (this.messages.length > 0) {
          GlassSymbolButton({
            symbol: $r('sys.symbol.trash'),
            label: '清空对话',
            btnSize: 40,
            iconSize: 18,
            onTap: () => {
              this.clearConversation();
            }
          })
            .id('xiaoxing_clear_btn')
        }
      }
      .width('100%')
      .height(FloatingBarSpec.SINGLE_H)
      .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp) + this.titleBtnRightReserveVp })
      .margin({ top: FloatingBarSpec.titleTopPad(this.topInset) })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  actionChipsRow(actions: XiaoXingAction[], msgId: string) {
    if (actions.length > 0) {
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
        ForEach(actions, (act: XiaoXingAction) => {
          Row({ space: 5 }) {
            SymbolGlyph(act.type === 'open_setting'
              ? $r('sys.symbol.arrow_right_circle')
              : $r('sys.symbol.doc_plaintext_and_pencil'))
              .fontSize(14)
              .fontColor([act.type === 'open_setting' ? this.pal.accent : this.pal.fg])
            Text(act.label)
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(act.type === 'open_setting' ? this.pal.accent : this.pal.fg)
              .maxLines(1)
          }
          .padding({ left: 11, right: 12, top: 7, bottom: 7 })
          .margin({ right: 8, top: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(act.type === 'open_setting' ? this.pal.accentSoft : this.pal.surface2)
          .border({
            width: 0.5,
            color: act.type === 'open_setting' ? this.pal.accent : this.pal.line
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.handleActionTap(act);
          })
        }, (act: XiaoXingAction) => msgId + '_' + act.type + '_' + act.route + '_' + act.label)
      }
      .width('100%')
    }
  }

  @Builder
  welcomeCard() {
    Column({ space: 14 }) {
      Column({ space: 10 }) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.AI_message'))
              .fontSize(22)
              .fontColor([this.pal.accentInk])
          }
          .width(44)
          .height(44)
          .borderRadius(14)
          .backgroundColor(this.pal.accent)

          Column({ space: 3 }) {
            Text('你好，我是小行')
              .fontSize(Tokens.fsTitle)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('与 QQ 群小行共享实时设置文档与修单进度')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
              .maxLines(2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          Text(formatXiaoXingQuotaBadge(this.remainingToday, this.dailyLimit, this.serviceReady))
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.serviceReady ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .margin({ right: 8, top: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.serviceReady ? this.pal.accentSoft : this.pal.surface2)

          Text(this.modelLabel)
            .fontSize(11.5)
            .fontColor(this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .margin({ right: 8, top: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)

          if (this.latestVersion !== '') {
            Text('最新正式版 ' + this.latestVersion)
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .margin({ top: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
          }
        }
        .width('100%')

        if (this.statusLoaded && !this.serviceReady) {
          Text('云端模型密钥尚未启用，你仍可先直接点击右上角提交反馈工单。')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim)
            .lineHeight(18)
            .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 16 })
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))

      Column({ space: 6 }) {
        Text('猜你想问')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim)
          .padding({ left: 4, bottom: 2 })
          .width('100%')

        Column() {
          ForEach(this.quickPrompts, (prompt: string, idx: number) => {
            if (idx > 0) {
              Divider()
                .strokeWidth(0.5)
                .color(this.pal.lineSoft)
                .margin({ left: 14, right: 14 })
            }
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.wand_and_stars'))
                .fontSize(15)
                .fontColor([this.pal.accent])
              Text(prompt)
                .fontSize(Tokens.fsBody)
                .fontColor(this.pal.fg)
                .layoutWeight(1)
                .maxLines(2)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(14)
                .fontColor([this.pal.dim2])
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
            .onClick(() => {
              this.sendQuestion(prompt);
            })
          }, (prompt: string) => 'qp_' + prompt)
        }
        .width('100%')
        .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
        .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
        .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
        .clip(true)
      }
      .width('100%')
    }
    .width('100%')
    .id('xiaoxing_welcome_card')
  }

  @Builder
  messageBubble(msg: XiaoXingMessage) {
    if (msg.role === 'user') {
      Row() {
        Blank()
        Text(msg.content)
          .fontSize(Tokens.fsBody)
          .fontColor(this.pal.accentInk)
          .lineHeight(22)
          .copyOption(CopyOptions.LocalDevice)
          .onTouch((ev: TouchEvent) => {
            this.handleSelectableMouseTouch(ev);
          })
          .onMouse((ev: MouseEvent) => {
            this.handleSelectableMouseEvent(ev);
          })
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius({ topLeft: 16, topRight: 16, bottomLeft: 16, bottomRight: 5 })
          .backgroundColor(this.pal.accent)
          .constraintSize({ maxWidth: '84%' })
      }
      .width('100%')
    } else {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.AI_message'))
            .fontSize(13)
            .fontColor([this.pal.accent])
          Text('小行')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim)
        }
        .width('100%')
        .padding({ left: 2 })

        Column() {
          if (msg.errorText !== '' && msg.content === msg.errorText) {
            Text(msg.errorText)
              .fontSize(Tokens.fsBody)
              .fontColor(this.pal.dim)
              .lineHeight(22)
              .width('100%')
          } else {
            MarkdownTextView({
              content: msg.content,
              fontSize: Tokens.fsBody,
              lineHeight: 22,
              textColor: this.pal.fg,
              enableTimestamps: false,
              copyable: true
            })
          }
          this.actionChipsRow(msg.actions, msg.id)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .borderRadius({ topLeft: 6, topRight: 16, bottomLeft: 16, bottomRight: 16 })
        .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
        .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  streamingBubble() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.AI_message'))
          .fontSize(13)
          .fontColor([this.pal.accent])
        Text(this.streamText === '' ? '小行正在检索知识库与工单进度...' : '小行正在回答...')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
      }
      .width('100%')
      .padding({ left: 2 })

      Column() {
        if (this.streamText === '') {
          Row({ space: 8 }) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(this.pal.accent)
            Text('正在结合最新设置与修单记录组织答复')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
          }
          .padding({ top: 2, bottom: 2 })
        } else {
          MarkdownTextView({
            content: this.streamText,
            fontSize: Tokens.fsBody,
            lineHeight: 22,
            textColor: this.pal.fg,
            enableTimestamps: false,
            copyable: true
          })
          this.actionChipsRow(this.streamActions, 'stream_cur')
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius({ topLeft: 6, topRight: 16, bottomLeft: 16, bottomRight: 16 })
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  composerBar() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph(this.attachDiagLog ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.doc_text'))
            .fontSize(13)
            .fontColor([this.attachDiagLog ? this.pal.accent : this.pal.dim])
          Text(this.attachDiagLog
            ? ('已附带脱敏日志 (' + String(Math.min(40, this.diagLogCount)) + '条)')
            : '附带脱敏日志排查')
            .fontSize(11.5)
            .fontColor(this.attachDiagLog ? this.pal.accent : this.pal.dim)
            .maxLines(1)
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.attachDiagLog ? this.pal.accentSoft : this.pal.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .id('xiaoxing_toggle_log_btn')
        .onClick(() => {
          Haptics.tap();
          this.attachDiagLog = !this.attachDiagLog;
          this.diagLogCount = DiagLog.count();
        })

        Blank()

        Text(!this.serviceReady
          ? '云端维护中'
          : (this.dailyLimit > 0 && this.remainingToday <= 0 ? '今日请求已达上限' : '免费直连 · 绝不上传 Cookie'))
          .fontSize(11.5)
          .fontColor(this.pal.dim2)
          .maxLines(1)
      }
      .width('100%')

      Row({ space: 8 }) {
        TextInput({
          text: this.draft,
          placeholder: '问问小行：设置在哪、播放卡顿、工单进度...'
        })
          .layoutWeight(1)
          .height(42)
          .fontSize(Tokens.fsBody)
          .fontColor(this.pal.fg)
          .placeholderColor(this.pal.dim2)
          .caretColor(this.pal.accent)
          .backgroundColor(this.pal.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 15, right: 14 })
          .maxLength(XIAOXING_MAX_QUESTION_CHARS)
          .enterKeyType(EnterKeyType.Send)
          .id('xiaoxing_question_input')
          .onFocus(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
          })
          .onBlur(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
          })
          .onChange((val: string) => {
            this.draft = val;
          })
          .onSubmit(() => {
            this.sendQuestion();
          })

        Stack({ alignContent: Alignment.Center }) {
          if (this.sending) {
            LoadingProgress()
              .width(20)
              .height(20)
              .color(this.pal.accentInk)
          } else {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(18)
              .fontColor([this.draft.trim() !== '' ? this.pal.accentInk : this.pal.dim2])
          }
        }
        .width(42)
        .height(42)
        .borderRadius(21)
        .backgroundColor(this.draft.trim() !== '' || this.sending ? this.pal.accent : this.pal.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .id('xiaoxing_send_btn')
        .onClick(() => {
          this.sendQuestion();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
    .padding({
      left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
      right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
      top: 10,
      bottom: Math.max(12, this.bottomInset + 8)
    })
    .backgroundColor(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn)
      ? Mat.floatingBg(true, false, this.themeDark, this.materialQuality)
      : this.pal.surface)
    .border({ width: { top: 0.5 }, color: this.pal.lineSoft })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Scroll(this.listScroller) {
            Column({ space: 14 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false) + 6)

              if (this.messages.length === 0 && !this.sending) {
                this.welcomeCard()
              } else {
                ForEach(this.messages, (msg: XiaoXingMessage) => {
                  this.messageBubble(msg)
                }, (msg: XiaoXingMessage) => msg.id)

                if (this.sending) {
                  this.streamingBubble()
                }
              }

              Blank().height(16)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({
              left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp)
            })
          }
          .layoutWeight(1)
          .width('100%')
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onDidScroll(() => {
            this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.listScroller, this.headerScrolled);
          })
          .onScrollStop(() => {
            this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.listScroller, this.headerScrolled);
          })
          .onWillScroll((_xOffset: number, _yOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): OffsetResult | void => {
            if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
              return { xOffset: 0, yOffset: 0 };
            }
            return undefined;
          })
          .align(Alignment.Top)

          this.composerBar()
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)

        this.topFloatingBar()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageBgColor())
    }
    .hideTitleBar(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageBgColor())
  }
}
