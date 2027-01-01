import { BusinessError } from '@kit.BasicServicesKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { FloatingBarSpec } from '../../common/Chrome';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  FEEDBACK_KIND_OPTIONS,
  FeedbackClient,
  FeedbackFile,
  FeedbackKindOption,
  FeedbackReply,
  FeedbackTicket,
  FeedbackUploadSpec,
  NewFeedbackTicket,
  UPLOAD_LOG,
  UPLOAD_SCREENSHOT,
  UPLOAD_VIDEO
} from '../../core/api/FeedbackClient';
import { BiliHttp } from '../../core/net/BiliHttp';
import {
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow,
  VividSpinIcon,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsInsetRowPadH
} from './SettingsWidgets';

interface PendingFeedbackFile {
  spec: FeedbackUploadSpec;
  uri: string;
  name: string;
}

const MAX_FEEDBACK_BODY: number = 10000;

/**
 * 应用内反馈与工单页（接入共享反馈后端 https://feedback.juo.de5.net，app='balabala'）：
 * - 双 Tab 切换：「提交反馈」与「我的反馈」；
 * - 支持免权限相册选截图（最多 3 张）与录屏（最多 1 段），并自动附带脱敏运行诊断日志（可随时预览与开关）；
 * - 独立匿名 installId 隔离本机工单，绝不上传 B 站 Cookie、UID、WebDAV 或 AI 密钥。
 */
@Component
export struct SettingsFeedbackPage {
  @Consume('stack') stack: NavPathStack;
  @Prop draftKind: string = '';
  @Prop draftBody: string = '';
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_feedback');
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private tab: string = 'submit'; // 'submit' | 'mine'
  @State private kind: string = 'bug';
  @State private bodyText: string = '';
  @State private contact: string = '';
  @State private autoAttachLog: boolean = false;
  @State private envPreview: string = '';
  @State private logCount: number = 0;
  @State private hasLastCrash: boolean = false;
  @State private pendingFiles: PendingFeedbackFile[] = [];

  @State private submitting: boolean = false;
  @State private submitErr: string = '';
  @State private submitStatusText: string = '';

  @State private mineLoading: boolean = false;
  @State private mineLoaded: boolean = false;
  @State private mineErr: string = '';
  @State private tickets: FeedbackTicket[] = [];

  @State private detailSheetOpen: boolean = false;
  @State private detailTicket: FeedbackTicket | null = null;
  @State private detailBusy: boolean = false;
  @State private detailBanner: string = '';

  @State private logSheetOpen: boolean = false;
  @State private logPreviewText: string = '';
  @State private entered: boolean = true;

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;

  aboutToAppear(): void {
    if (this.draftKind === 'bug' || this.draftKind === 'feature' || this.draftKind === 'ux' || this.draftKind === 'other') {
      this.kind = this.draftKind;
    }
    if (this.draftBody.trim() !== '' && this.bodyText === '') {
      this.bodyText = this.draftBody.trim().slice(0, MAX_FEEDBACK_BODY);
      this.tab = 'submit';
    }
    this.contact = FeedbackClient.contactPref();
    this.autoAttachLog = FeedbackClient.autoLogPref();
    this.envPreview = FeedbackClient.envLine();
    this.logCount = DiagLog.count();
    this.hasLastCrash = DiagLog.hasLastCrash();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private segmentOptions(): SegmentOption[] {
    const mineLabel: string = this.mineLoaded && this.tickets.length > 0
      ? '我的反馈 (' + String(this.tickets.length) + ')'
      : '我的反馈';
    return [
      { id: 'submit', label: '提交反馈' },
      { id: 'mine', label: mineLabel }
    ];
  }

  private kindDescOf(id: string): string {
    for (let i = 0; i < FEEDBACK_KIND_OPTIONS.length; i++) {
      if (FEEDBACK_KIND_OPTIONS[i].id === id) {
        return FEEDBACK_KIND_OPTIONS[i].desc;
      }
    }
    return '';
  }

  private countPending(targetKind: string): number {
    let n: number = 0;
    for (let i = 0; i < this.pendingFiles.length; i++) {
      if (this.pendingFiles[i].spec.kind === targetKind) {
        n++;
      }
    }
    return n;
  }

  private fileNameFromUri(uri: string, fallbackPrefix: string): string {
    const cut: number = uri.lastIndexOf('/');
    const tail: string = cut >= 0 ? uri.slice(cut + 1) : uri;
    let decoded: string = tail;
    try {
      decoded = decodeURIComponent(tail);
    } catch (_e) {
    }
    if (decoded === '') {
      return fallbackPrefix;
    }
    return decoded.length > 72 ? decoded.slice(decoded.length - 72) : decoded;
  }

  private async pickScreenshots(): Promise<void> {
    const cur: number = this.countPending('screenshot');
    const remain: number = UPLOAD_SCREENSHOT.count - cur;
    if (remain <= 0) {
      Toast.info('最多添加 ' + String(UPLOAD_SCREENSHOT.count) + ' 张截图');
      return;
    }
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = remain;
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      const uris: string[] = res.photoUris !== undefined ? res.photoUris : [];
      if (uris.length === 0) {
        return;
      }
      const next: PendingFeedbackFile[] = this.pendingFiles.slice();
      for (let i = 0; i < uris.length; i++) {
        if (this.countPending('screenshot') + i >= UPLOAD_SCREENSHOT.count) {
          break;
        }
        next.push({
          spec: UPLOAD_SCREENSHOT,
          uri: uris[i],
          name: this.fileNameFromUri(uris[i], 'screenshot.png')
        });
      }
      this.pendingFiles = next;
      Haptics.success();
    } catch (_e) {
      Toast.err('无法打开系统相册');
    }
  }

  private async pickVideo(): Promise<void> {
    if (this.countPending('video') >= UPLOAD_VIDEO.count) {
      Toast.info('最多添加 1 段录屏');
      return;
    }
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE;
      opts.maxSelectNumber = 1;
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      const uris: string[] = res.photoUris !== undefined ? res.photoUris : [];
      if (uris.length === 0) {
        return;
      }
      const next: PendingFeedbackFile[] = this.pendingFiles.slice();
      next.push({
        spec: UPLOAD_VIDEO,
        uri: uris[0],
        name: this.fileNameFromUri(uris[0], 'recording.mp4')
      });
      this.pendingFiles = next;
      Haptics.success();
    } catch (_e) {
      Toast.err('无法打开系统相册');
    }
  }

  private removePending(idx: number): void {
    if (idx < 0 || idx >= this.pendingFiles.length) {
      return;
    }
    const next: PendingFeedbackFile[] = this.pendingFiles.slice();
    next.splice(idx, 1);
    this.pendingFiles = next;
    Haptics.soft();
  }

  private buildDiagLogText(): string {
    const ver: string = FeedbackClient.appVersion();
    const env: string = FeedbackClient.envLine();
    this.envPreview = env;
    this.logCount = DiagLog.count();
    this.hasLastCrash = DiagLog.hasLastCrash();
    return DiagLog.exportContent(ver, env, BiliHttp.hasLoginCookie());
  }

  private openLogPreview(): void {
    this.logPreviewText = this.buildDiagLogText();
    this.logSheetOpen = true;
  }

  private copyDiagnostics(): void {
    const text: string = this.buildDiagLogText();
    if (Format.copyText(text)) {
      Haptics.success();
      Toast.ok('已复制脱敏运行诊断日志');
    }
  }

  private async loadMine(silent: boolean = false): Promise<void> {
    if (this.mineLoading) {
      return;
    }
    this.mineLoading = true;
    if (!silent) {
      this.mineErr = '';
    }
    try {
      this.tickets = await FeedbackClient.listMyTickets();
      this.mineLoaded = true;
      this.mineErr = '';
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.mineErr = err !== undefined && err.message !== undefined && err.message !== ''
        ? err.message : '加载工单列表失败';
    } finally {
      this.mineLoading = false;
    }
  }

  private async openDetail(id: string, banner: string = ''): Promise<void> {
    this.detailBanner = banner;
    this.detailBusy = true;
    this.detailSheetOpen = true;
    try {
      this.detailTicket = await FeedbackClient.getTicketDetail(id);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      Toast.err(err !== undefined && err.message !== undefined ? err.message : '读取工单详情失败');
    } finally {
      this.detailBusy = false;
    }
  }

  private async doSubmit(): Promise<void> {
    if (this.submitting) {
      return;
    }
    const cleanBody: string = this.bodyText.trim();
    if (cleanBody === '') {
      Toast.info('请先填写反馈内容再提交');
      return;
    }
    if (cleanBody.length > MAX_FEEDBACK_BODY) {
      this.submitErr = '反馈内容不能超过 ' + String(MAX_FEEDBACK_BODY) + ' 字。';
      return;
    }

    this.submitting = true;
    this.submitErr = '';
    this.submitStatusText = '正在创建工单...';
    const envNow: string = FeedbackClient.envLine();
    this.envPreview = envNow;

    try {
      const req: NewFeedbackTicket = {
        kind: this.kind,
        body: cleanBody,
        env: envNow,
        contact: this.contact.trim()
      };
      const ticketId: string = await FeedbackClient.submitTicket(req);
      FeedbackClient.setContactPref(this.contact.trim());
      FeedbackClient.setAutoLogPref(this.autoAttachLog);

      const uploadWarnings: string[] = [];
      for (let i = 0; i < this.pendingFiles.length; i++) {
        const item: PendingFeedbackFile = this.pendingFiles[i];
        this.submitStatusText = '正在上传' + item.spec.label + ' (' + String(i + 1) + '/' + String(this.pendingFiles.length) + ')...';
        try {
          await FeedbackClient.uploadFile(ticketId, item.spec, item.uri, item.name);
        } catch (e) {
          const err: BusinessError = e as BusinessError;
          uploadWarnings.push(item.spec.label + '上传失败：' + (err !== undefined && err.message !== undefined ? err.message : '未知错误'));
        }
      }

      if (this.autoAttachLog) {
        this.submitStatusText = '正在附带脱敏运行诊断日志...';
        try {
          const logContent: string = this.buildDiagLogText();
          await FeedbackClient.uploadText(ticketId, UPLOAD_LOG, logContent, 'balabala-diag-log.txt');
          DiagLog.clearLastCrash();
          this.hasLastCrash = false;
        } catch (e) {
          const err: BusinessError = e as BusinessError;
          uploadWarnings.push('运行日志上传失败：' + (err !== undefined && err.message !== undefined ? err.message : '未知错误'));
        }
      }

      this.bodyText = '';
      this.pendingFiles = [];
      this.tab = 'mine';
      Haptics.success();
      await this.loadMine(true);

      const banner: string = uploadWarnings.length === 0
        ? '反馈已提交，工单号 ' + ticketId
        : '工单 ' + ticketId + ' 已建立，但' + uploadWarnings.join('；');
      Toast.ok('已提交工单 ' + ticketId);
      await this.openDetail(ticketId, banner);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      this.submitErr = err !== undefined && err.message !== undefined && err.message !== ''
        ? err.message : '提交失败，请检查网络后重试';
      Haptics.warn();
      setTimeout(() => {
        try {
          this.scroller.scrollEdge(Edge.Bottom);
        } catch (_e) {
        }
      }, 100);
    } finally {
      this.submitting = false;
      this.submitStatusText = '';
    }
  }

  private statusInk(s: string): string {
    if (s === 'done') {
      return Tokens.ok;
    }
    if (s === 'doing') {
      return Tokens.accent;
    }
    if (s === 'open') {
      return Tokens.warn;
    }
    return Tokens.dim2;
  }

  private statusBg(s: string): string {
    if (s === 'done') {
      return this.themeDark ? '#243DDC97' : '#1A12B76A';
    }
    if (s === 'doing') {
      return Tokens.accentSoft;
    }
    if (s === 'open') {
      return this.themeDark ? '#29F5B83D' : '#1EE59500';
    }
    return Tokens.surface2;
  }

  private latestReplyPreview(t: FeedbackTicket): string {
    if (t.replies === undefined || t.replies.length === 0) {
      return '';
    }
    const last: FeedbackReply = t.replies[t.replies.length - 1];
    const who: string = FeedbackClient.isDevReply(last) ? '开发者回复' : '补充记录';
    return who + '：' + last.text.replace(/\s+/g, ' ').trim();
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '问题反馈与建议',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  @Builder
  ticketDetailSheet() {
    Column({ space: 10 }) {
      Row() {
        Text('工单详情')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        if (this.detailTicket !== null) {
          Text(FeedbackClient.statusText(this.detailTicket.status))
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.statusInk(this.detailTicket.status))
            .backgroundColor(this.statusBg(this.detailTicket.status))
            .borderRadius(Tokens.rPill)
            .padding({ left: 10, right: 10, top: 3, bottom: 3 })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.detailBanner !== '') {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(16)
            .fontColor([Tokens.ok])
          Text(this.detailBanner)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.ok)
            .lineHeight(18)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 9, bottom: 9 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.themeDark ? '#243DDC97' : '#1812B76A')
      }

      if (this.detailBusy && this.detailTicket === null) {
        Row({ space: 8 }) {
          LoadingProgress().width(18).height(18).color(Tokens.accent)
          Text('正在加载工单详情...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 32, bottom: 32 })
      } else if (this.detailTicket !== null) {
        Scroll() {
          Column({ space: 10 }) {
            Column({ space: 6 }) {
              Row() {
                Text(this.detailTicket.id)
                  .fontSize(Tokens.fsCaption)
                  .fontFamily('monospace')
                  .fontColor(Tokens.dim2)
                Blank()
                Text(FeedbackClient.kindText(this.detailTicket.kind) + ' · ' + FeedbackClient.stampText(this.detailTicket.created_at))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')

              Text(this.detailTicket.title)
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .width('100%')

              if (this.detailTicket.body.trim() !== this.detailTicket.title.trim()) {
                Text(this.detailTicket.body)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .lineHeight(20)
                  .width('100%')
                  .copyOption(CopyOptions.LocalDevice)
              }

              if (this.detailTicket.env !== '') {
                Text('运行环境：' + this.detailTicket.env)
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(16)
                  .width('100%')
                  .margin({ top: 4 })
              }

              if (this.detailTicket.files !== undefined && this.detailTicket.files.length > 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.detailTicket.files, (f: FeedbackFile, idx: number) => {
                    Text(f.name + ' · ' + Format.bytes(f.size))
                      .fontSize(11)
                      .fontColor(Tokens.dim)
                      .backgroundColor(Tokens.surface2)
                      .borderRadius(Tokens.rSm)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .margin({ right: 6, top: 6 })
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }, (f: FeedbackFile, idx: number) => String(idx) + '_' + f.name)
                }
                .width('100%')
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Tokens.surface2)

            Text('处理记录')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ left: 4, top: 4 })

            if (this.detailTicket.replies === undefined || this.detailTicket.replies.length === 0) {
              Text('暂无开发者回复，有处理进展时会在这里更新。')
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.dim2)
                .width('100%')
                .padding(14)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Tokens.surface2)
            } else {
              ForEach(this.detailTicket.replies, (r: FeedbackReply, idx: number) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Text(FeedbackClient.isDevReply(r) ? '开发者' : '我')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(FeedbackClient.isDevReply(r) ? Tokens.accentInk : Tokens.dim)
                      .backgroundColor(FeedbackClient.isDevReply(r) ? Tokens.accent : Tokens.surface3)
                      .borderRadius(Tokens.rPill)
                      .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                    Text(FeedbackClient.stampText(r.at))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text(r.text)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .lineHeight(20)
                    .width('100%')
                    .copyOption(CopyOptions.LocalDevice)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(12)
                .borderRadius(Tokens.rMd)
                .backgroundColor(Tokens.surface2)
              }, (r: FeedbackReply, idx: number) => String(r.at) + '_' + String(idx))
            }
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 420 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row({ space: 10 }) {
          Text('复制工单')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(42)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              if (this.detailTicket !== null && Format.copyText(FeedbackClient.formatTicketCopy(this.detailTicket))) {
                Haptics.success();
                Toast.ok('已复制工单全文与工单号');
              }
            })

          Row({ space: 6 }) {
            if (this.detailBusy) {
              LoadingProgress().width(14).height(14).color(Tokens.accentInk)
            }
            Text(this.detailBusy ? '刷新中...' : '刷新状态')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
          }
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .layoutWeight(1)
          .height(42)
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            if (!this.detailBusy && this.detailTicket !== null) {
              Haptics.tap();
              void this.openDetail(this.detailTicket.id, '');
            }
          })
        }
        .width('100%')
        .padding({ top: 4 })
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  @Builder
  logPreviewSheet() {
    Column({ space: 10 }) {
      Row() {
        Text('脱敏运行诊断日志预览')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('复制日志')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .backgroundColor(Tokens.accentSoft)
          .borderRadius(Tokens.rPill)
          .padding({ left: 11, right: 11, top: 5, bottom: 5 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            if (Format.copyText(this.logPreviewText)) {
              Haptics.success();
              Toast.ok('已复制完整诊断日志');
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('提交时将以 balabala-diag-log.txt 附带。以下即为上传全文，不含任何 B 站 Cookie、UID、账号凭据或 API 密钥。')
        .fontSize(11.5)
        .fontColor(Tokens.dim2)
        .lineHeight(17)
        .width('100%')

      Scroll() {
        Text(this.logPreviewText)
          .fontSize(11)
          .fontFamily('monospace')
          .fontColor(Tokens.dim)
          .lineHeight(16)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%')
      .constraintSize({ maxHeight: 380 })
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  @Builder
  submitTabContent() {
    Column({ space: 10 }) {
      // 1. 反馈类型
      SettingsGroupTitle({
        label: '反馈类型',
        entered: this.entered,
        distanceVp: this.cardDist('g_fb_kind', 0)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_fb_kind', n); })
      Column({ space: 8 }) {
        Row({ space: 10 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.list_bullet_square'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('c_fb_kind', 40),
            glyphSize: 20,
            slotSize: 22
          })
          Text('选择问题或建议类别')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(FEEDBACK_KIND_OPTIONS, (opt: FeedbackKindOption) => {
            Text(opt.label)
              .fontSize(Tokens.fsFoot)
              .fontWeight(this.kind === opt.id ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.kind === opt.id ? Tokens.accentInk : Tokens.fg)
              .backgroundColor(this.kind === opt.id ? Tokens.accent : Tokens.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .margin({ right: 8, bottom: 8 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tick();
                this.kind = opt.id;
              })
          }, (opt: FeedbackKindOption) => opt.id)
        }
        .width('100%')

        Text(this.kindDescOf(this.kind))
          .fontSize(11.5)
          .fontColor(Tokens.dim2)
          .width('100%')
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 10 })
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_kind', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('c_fb_kind')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_kind', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_kind', n); })

      // 2. 问题描述
      SettingsGroupTitle({
        label: '详细描述',
        entered: this.entered,
        distanceVp: this.cardDist('g_fb_body', 160)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_fb_body', n); })
      Column({ space: 6 }) {
        Row({ space: 10 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.doc_plaintext_and_pencil'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('c_fb_body', 200),
            glyphSize: 20,
            slotSize: 22
          })
          Text('现象与复现步骤')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 2, right: 2 })
        .alignItems(VerticalAlign.Center)

        TextArea({
          text: this.bodyText,
          placeholder: '请描述遇到的问题或建议：在哪个页面、做了什么操作、出现什么现象。第一行会自动作为工单标题。'
        })
          .width('100%')
          .constraintSize({ minHeight: 132, maxHeight: 240 })
          .fontSize(Tokens.fsBody)
          .placeholderFont({ size: Tokens.fsBody })
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .lineHeight(21)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .padding({ left: 2, right: 2, top: 2, bottom: 2 })
          .onChange((v: string) => {
            this.bodyText = v;
          })

        Row() {
          Blank()
          Text(String(this.bodyText.length) + ' / ' + String(MAX_FEEDBACK_BODY))
            .fontSize(11)
            .fontColor(this.bodyText.length > MAX_FEEDBACK_BODY ? Tokens.err : Tokens.dim2)
        }
        .width('100%')
        .padding({ left: 2, right: 2 })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_body', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('c_fb_body')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_body', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_body', n); })

      // 3. 截图与录屏附件
      SettingsGroupTitle({
        label: '截图与录屏（可选）',
        entered: this.entered,
        distanceVp: this.cardDist('g_fb_media', 340)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_fb_media', n); })
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.picture_on_square'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('c_fb_media', 380),
            glyphSize: 20,
            slotSize: 22
          })
          Text('相册免权限选取附件')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 10 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(16)
              .fontColor([Tokens.accent])
            Text('添加截图 ' + String(this.countPending('screenshot')) + '/' + String(UPLOAD_SCREENSHOT.count))
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding({ top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            Haptics.tap();
            void this.pickScreenshots();
          })

          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.play_video'))
              .fontSize(16)
              .fontColor([Tokens.accent])
            Text('添加录屏 ' + String(this.countPending('video')) + '/' + String(UPLOAD_VIDEO.count))
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .padding({ top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            Haptics.tap();
            void this.pickVideo();
          })
        }
        .width('100%')

        if (this.pendingFiles.length > 0) {
          Column({ space: 6 }) {
            ForEach(this.pendingFiles, (item: PendingFeedbackFile, idx: number) => {
              Row({ space: 10 }) {
                if (item.spec.kind === 'screenshot') {
                  Image(item.uri)
                    .width(40)
                    .height(40)
                    .borderRadius(Tokens.rSm)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.play_video'))
                      .fontSize(18)
                      .fontColor([Tokens.accent])
                  }
                  .width(40)
                  .height(40)
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(Tokens.accentSoft)
                }

                Column({ space: 2 }) {
                  Text(item.name)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(item.spec.label + ' · 上限 ' + Format.bytes(item.spec.limit))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(13)
                    .fontColor([Tokens.dim2])
                }
                .width(28)
                .height(28)
                .borderRadius(14)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  this.removePending(idx);
                })
              }
              .width('100%')
              .padding({ left: 8, right: 8, top: 6, bottom: 6 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
            }, (item: PendingFeedbackFile, idx: number) => item.uri + '_' + String(idx))
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding(14)
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_media', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('c_fb_media')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_media', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_media', n); })

      // 4. 运行环境与诊断日志
      SettingsGroupTitle({
        label: '环境与运行诊断日志',
        entered: this.entered,
        distanceVp: this.cardDist('g_fb_log', 500)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_fb_log', n); })
      Column() {
        Column({ space: 4 }) {
          Row({ space: 10 }) {
            VividSpinIcon({
              symbol: $r('sys.symbol.info_shield'),
              entered: this.entered,
              cardDelay: this.cardDelayOf('c_fb_log', 540),
              glyphSize: 20,
              slotSize: 22
            })
            Text('设备与版本信息')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            Text('随工单自动附带')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(this.envPreview)
            .fontSize(11.5)
            .fontColor(Tokens.dim)
            .lineHeight(16)
            .width('100%')

          Text('绝不携带 B 站 Cookie、UID、浏览历史、WebDAV 或 AI 密钥。')
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })

        SettingsDivider()

        SettingsToggleRow({
          icon: $r('sys.symbol.doc_plaintext'),
          title: '自动附带脱敏运行诊断日志',
          subtitle: '已记录 ' + String(this.logCount) + ' 条运行事件' +
            (this.hasLastCrash ? '（含上次未捕获异常）' : '') + ' · 便于定位网络/播放/闪退问题',
          isOn: this.autoAttachLog,
          entered: this.entered,
          cardDelay: this.cardDelayOf('c_fb_log', 540),
          onChanged: (on: boolean) => {
            this.autoAttachLog = on;
            FeedbackClient.setAutoLogPref(on);
          }
        })

        SettingsDivider()

        Row({ space: 10 }) {
          Text('预览日志全文')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .backgroundColor(Tokens.accentSoft)
            .borderRadius(Tokens.rPill)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tap();
              this.openLogPreview();
            })

          Text('复制诊断信息')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.copyDiagnostics();
            })
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 12 })
      }
      .width('100%')
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .clip(true)
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_log', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('c_fb_log')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_log', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_log', n); })

      // 5. 可选联系方式
      SettingsGroupTitle({
        label: '联系方式（选填）',
        entered: this.entered,
        distanceVp: this.cardDist('g_fb_contact', 680)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_fb_contact', n); })
      Row({ space: 10 }) {
        VividSpinIcon({
          symbol: $r('sys.symbol.envelope'),
          entered: this.entered,
          cardDelay: this.cardDelayOf('c_fb_contact', 720),
          glyphSize: 20,
          slotSize: 22
        })
        TextInput({
          text: this.contact,
          placeholder: 'QQ 号或邮箱（选填），方便需要补充复现信息时联系你'
        })
          .layoutWeight(1)
          .height(42)
          .fontSize(Tokens.fsBody)
          .placeholderFont({ size: Tokens.fsBody })
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .padding({ left: 2, right: 4 })
          .maxLength(80)
          .onChange((v: string) => {
            this.contact = v;
          })
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 6, bottom: 6 })
      .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
      .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
      .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
      .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
      .alignItems(VerticalAlign.Center)
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_contact', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        centerY: this.wave.scaleCenterY('c_fb_contact')
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_contact', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
        : null)
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_contact', n); })

      if (this.submitErr !== '') {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
            .fontSize(16)
            .fontColor([Tokens.err])
          Text(this.submitErr)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.err)
            .lineHeight(18)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.themeDark ? '#2BFF5C6C' : '#1AE53945')
      }

      // 提交按钮
      Row({ space: 8 }) {
        if (this.submitting) {
          LoadingProgress().width(16).height(16).color(Tokens.accentInk)
        }
        Text(this.submitting ? (this.submitStatusText !== '' ? this.submitStatusText : '正在提交...') : '提交反馈')
          .fontSize(Tokens.fsSub)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
      }
      .width('100%')
      .height(46)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.submitting ? Tokens.dim2 : Tokens.accent)
      .shadow({ radius: 12, color: Tokens.accentGlow, offsetY: 3 })
      .margin({ top: 6 })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        if (!this.submitting) {
          Haptics.tap();
          void this.doSubmit();
        }
      })
    }
    .width('100%')
  }

  @Builder
  mineTabContent() {
    Column({ space: 10 }) {
      Row() {
        Text(this.mineLoaded ? ('本机已提交 ' + String(this.tickets.length) + ' 条 BalaBala 反馈') : '本机 BalaBala 反馈记录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
        Blank()
        Row({ space: 5 }) {
          if (this.mineLoading) {
            LoadingProgress().width(13).height(13).color(Tokens.accent)
          } else {
            SymbolGlyph($r('sys.symbol.arrow_clockwise'))
              .fontSize(13)
              .fontColor([Tokens.accent])
          }
          Text(this.mineLoading ? '刷新中' : '刷新')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
        }
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tap();
          void this.loadMine();
        })
      }
      .width('100%')
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center)

      if (this.mineErr !== '') {
        Row({ space: 8 }) {
          Text(this.mineErr)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.err)
            .layoutWeight(1)
          Text('重试')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.accent)
            .backgroundColor(Tokens.accentSoft)
            .borderRadius(Tokens.rPill)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .onClick(() => {
              void this.loadMine();
            })
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.themeDark ? '#2BFF5C6C' : '#1AE53945')
      }

      if (!this.mineLoaded && this.mineLoading) {
        Column({ space: 10 }) {
          LoadingProgress().width(24).height(24).color(Tokens.accent)
          Text('正在读取我的反馈...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
        }
        .width('100%')
        .padding({ top: 48, bottom: 48 })
        .alignItems(HorizontalAlign.Center)
      } else if (this.tickets.length === 0) {
        Column({ space: 10 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.message_fill'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('c_fb_empty', 80),
            glyphSize: 30,
            slotSize: 34
          })
          Text('还没有提交过反馈')
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          Text('遇到播放卡顿、接口异常、界面问题或功能建议，欢迎随时反馈。')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .textAlign(TextAlign.Center)
            .lineHeight(19)
            .padding({ left: 16, right: 16 })
          Text('去提交一条')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .backgroundColor(Tokens.accent)
            .borderRadius(Tokens.rPill)
            .padding({ left: 18, right: 18, top: 9, bottom: 9 })
            .margin({ top: 4 })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tap();
              this.tab = 'submit';
            })
        }
        .width('100%')
        .padding({ top: 44, bottom: 44 })
        .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
        .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
        .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
        .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
        .alignItems(HorizontalAlign.Center)
        .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
        .animation(this.useBloom() && this.entered
          ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_empty', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
          : null)
        .scale({
          x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
          y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
          centerY: this.wave.scaleCenterY('c_fb_empty')
        })
        .animation(this.useBloom() && this.entered
          ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_empty', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
          : null)
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_empty', n); })
      } else {
        ForEach(this.tickets, (t: FeedbackTicket, idx: number) => {
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              VividSpinIcon({
                symbol: $r('sys.symbol.doc_text_badge_checkmark'),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_fb_t_' + idx, 80 + idx * 110),
                glyphSize: 18,
                slotSize: 20
              })
              Text(t.id)
                .fontSize(11.5)
                .fontFamily('monospace')
                .fontColor(Tokens.dim2)
              Blank()
              Text(FeedbackClient.statusText(t.status))
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.statusInk(t.status))
                .backgroundColor(this.statusBg(t.status))
                .borderRadius(Tokens.rPill)
                .padding({ left: 9, right: 9, top: 2, bottom: 2 })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(t.title)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            Text(FeedbackClient.kindText(t.kind) + ' · ' + FeedbackClient.stampText(t.created_at) +
              (t.files !== undefined && t.files.length > 0 ? (' · ' + String(t.files.length) + ' 个附件') : '') +
              (t.replies !== undefined && t.replies.length > 0 ? (' · ' + String(t.replies.length) + ' 条回复') : ''))
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .width('100%')

            if (this.latestReplyPreview(t) !== '') {
              Text(this.latestReplyPreview(t))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.surface2)
                .margin({ top: 2 })
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding(14)
          .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
          .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
          .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
          .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
          .animation(this.useBloom() && this.entered
            ? Motion.bloomOpacityAnimByDist(this.cardDist('c_fb_t_' + idx, 80 + idx * 110), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .scale({
            x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
          })
          .animation(this.useBloom() && this.entered
            ? Motion.bloomTransformAnimByDist(this.cardDist('c_fb_t_' + idx, 80 + idx * 110), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_fb_t_' + idx, n); })
          .onClick(() => {
            Haptics.tap();
            this.detailTicket = t;
            void this.openDetail(t.id, '');
          })
        }, (t: FeedbackTicket) => t.id + '_' + t.status + '_' + String(t.updated_at))
      }
    }
    .width('100%')
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            Row() {
              SlidingSegment({
                options: this.segmentOptions(),
                selected: this.tab,
                onSelect: (id: string) => {
                  this.tab = id;
                  if (id === 'mine' && !this.mineLoaded) {
                    void this.loadMine();
                  }
                }
              })
            }
            .width('100%')
            .padding({
              left: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)
            })
            .justifyContent(FlexAlign.Center)

            if (this.tab === 'submit') {
              this.submitTabContent()
            } else {
              this.mineTabContent()
            }

            SettingsBottomSpacer({ baseExtraVp: 32 })
          }
          .width('100%')
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp) })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点隔离两个半模态弹窗，避免同节点互相覆盖
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.detailSheetOpen, this.ticketDetailSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.detailSheetOpen = false;
            this.detailBanner = '';
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.logSheetOpen, this.logPreviewSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.logSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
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
  }
}
