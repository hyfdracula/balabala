import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { WebDavClient, WebDavResult } from '../../core/net/WebDavClient';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  settingsCardBorder
} from './SettingsWidgets';

/**
 * WebDAV 云同步与配置/规则备份页（全面对齐 PiliNara）：
 * - 支持坚果云 / Nextcloud / Alist 等标准 WebDAV 服务端；
 * - 一键测试连通、上传全量设置与屏蔽规则/白名单/备注到云端、或从云端拉取恢复；
 * - 同步集成离线 JSON 剪贴板备份与独立屏蔽规则 JSON 导入导出。
 */
@Component
export struct SettingsWebDavPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showPass: boolean = false;
  @State private busy: boolean = false;
  @State private statusMsg: string = '';
  @State private jsonSheetOpen: boolean = false;
  @State private jsonSheetMode: string = 'full'; // 'full' | 'rules'
  @State private jsonDraft: string = '';
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private lastSyncLabel(): string {
    if (this.cfg.webDavLastSyncAt <= 0) {
      return '尚未同步';
    }
    return Format.relativeTime(Math.floor(this.cfg.webDavLastSyncAt / 1000));
  }

  private async runTest(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusMsg = '正在测试 WebDAV 连接...';
    const res: WebDavResult = await WebDavClient.testConnection(
      this.cfg.webDavUrl, this.cfg.webDavUser, this.cfg.webDavPass
    );
    this.busy = false;
    this.statusMsg = res.message;
    if (res.ok) {
      Haptics.success();
      Toast.ok(res.message);
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  private async runUpload(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusMsg = '正在打包并上传云端备份...';
    const payload: string = PrefsStore.exportCloudBackupJson(false);
    const res: WebDavResult = await WebDavClient.uploadBackup(
      this.cfg.webDavUrl, this.cfg.webDavUser, this.cfg.webDavPass, this.cfg.webDavFileName, payload
    );
    this.busy = false;
    this.statusMsg = res.message;
    if (res.ok) {
      this.save((c: AppSettings) => { c.webDavLastSyncAt = Date.now(); });
      Haptics.success();
      Toast.ok('已上传全部设置、屏蔽规则与备注到 WebDAV');
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  private async runDownload(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusMsg = '正在从 WebDAV 拉取远端备份...';
    const savedUrl: string = this.cfg.webDavUrl;
    const savedUser: string = this.cfg.webDavUser;
    const savedPass: string = this.cfg.webDavPass;
    const savedFile: string = this.cfg.webDavFileName;
    const savedAiKey: string = this.cfg.aiApiKey;
    const savedAsrKey: string = this.cfg.asrApiKey;

    const res: WebDavResult = await WebDavClient.downloadBackup(savedUrl, savedUser, savedPass, savedFile);
    this.busy = false;
    if (!res.ok) {
      this.statusMsg = res.message;
      Haptics.warn();
      Toast.err(res.message);
      return;
    }
    const ok: boolean = PrefsStore.importSettingsJson(res.body);
    if (ok) {
      // 保留当前设备上的 WebDAV 与 AI 密钥凭据，防止被脱敏备份覆盖为空
      this.save((c: AppSettings) => {
        if (c.webDavUrl === '') { c.webDavUrl = savedUrl; }
        if (c.webDavUser === '') { c.webDavUser = savedUser; }
        if (c.webDavPass === '') { c.webDavPass = savedPass; }
        if (c.webDavFileName === '') { c.webDavFileName = savedFile; }
        if (c.aiApiKey === '' && savedAiKey !== '') { c.aiApiKey = savedAiKey; }
        if (c.asrApiKey === '' && savedAsrKey !== '') { c.asrApiKey = savedAsrKey; }
        c.webDavLastSyncAt = Date.now();
      });
      this.statusMsg = '已从云端恢复全部配置并立即生效';
      Haptics.success();
      Toast.ok('云端配置已恢复并生效');
    } else {
      this.statusMsg = '云端文件 JSON 格式无效';
      Toast.err('云端文件 JSON 格式无效');
    }
  }

  @Builder
  jsonBackupSheet() {
    Column({ space: 12 }) {
      Text(this.jsonSheetMode === 'rules' ? '屏蔽与过滤规则 JSON 导入导出' : '全量配置 JSON 备份与恢复')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Text(this.jsonSheetMode === 'rules'
        ? '仅包含首页/动态/评论/弹幕屏蔽词、黑名单、白名单与 UP 备注，方便与群友分享或跨设备导入。'
        : '包含全部偏好设置、过滤规则、白名单与 UP 备注（自动剔除账号 Cookie 与 API 密钥）。')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .lineHeight(18)
        .width('100%')

      Text('一键导出并复制到剪贴板')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          const raw: string = this.jsonSheetMode === 'rules'
            ? PrefsStore.exportFilterRulesJson()
            : PrefsStore.exportCloudBackupJson(false);
          this.jsonDraft = raw;
          Format.copyText(raw);
          Haptics.success();
          Toast.ok('已复制 JSON 到剪贴板');
        })

      TextArea({ text: this.jsonDraft, placeholder: '粘贴导出的 JSON 文本...' })
        .width('100%')
        .height(150)
        .fontSize(11.5)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => { this.jsonDraft = v; })

      Text(this.jsonSheetMode === 'rules' ? '导入屏蔽规则并合并生效' : '导入全量配置并立即恢复')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accentSoft)
        .onClick(() => {
          const ok: boolean = this.jsonSheetMode === 'rules'
            ? PrefsStore.importFilterRulesJson(this.jsonDraft)
            : PrefsStore.importSettingsJson(this.jsonDraft);
          if (ok) {
            this.cfg = PrefsStore.settings();
            this.jsonSheetOpen = false;
            Haptics.success();
            Toast.ok('导入成功并已立即生效');
          } else {
            Toast.err('JSON 格式无效，请检查内容');
          }
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: 'WebDAV 云同步与备份',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({ label: '快速填入常用服务端' })
              Row({ space: 8 }) {
                Text('坚果云')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.accent)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.webDavUrl = 'https://dav.jianguoyun.com/dav/BalaBala/'; });
                  })
                Text('Alist / OpenList')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.webDavUrl = 'https://your-host/dav/BalaBala/'; });
                  })
                Text('InfiniCloud')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => { c.webDavUrl = 'https://your-node.teracloud.jp/dav/BalaBala/'; });
                  })
              }
              .width('100%')

              SettingsGroupTitle({ label: 'WebDAV 服务器配置' })
              Column() {
                Row({ space: 10 }) {
                  Text('目录地址').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                  TextInput({ text: this.cfg.webDavUrl, placeholder: 'https://dav.jianguoyun.com/dav/BalaBala/' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.webDavUrl = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 10 }) {
                  Text('用户名').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                  TextInput({ text: this.cfg.webDavUser, placeholder: '邮箱或账号' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.webDavUser = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 8 }) {
                  Text('应用密码').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                  TextInput({ text: this.cfg.webDavPass, placeholder: '第三方应用专用密码' })
                    .layoutWeight(1)
                    .height(38)
                    .type(this.showPass ? InputType.Normal : InputType.Password)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.webDavPass = v; }); })
                  Text(this.showPass ? '隐藏' : '显示')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.accent)
                    .onClick(() => { this.showPass = !this.showPass; })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 10 }) {
                  Text('文件名').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                  TextInput({ text: this.cfg.webDavFileName, placeholder: 'balabala_backup.json' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.save((c: AppSettings) => { c.webDavFileName = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'webdav_server'))
              .clip(true)
              .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('webdav_server', n); })

              SettingsGroupTitle({ label: '云端同步操作' })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.link'),
                  title: this.busy ? '执行中...' : '测试 WebDAV 连接',
                  valueText: this.statusMsg,
                  onTap: () => { void this.runTest(); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_clockwise'),
                  title: '上传备份到云端',
                  subtitle: '同步设置、屏蔽规则、黑/白名单、弹幕词与 UP 备注（不含账号 Cookie）',
                  valueText: this.lastSyncLabel(),
                  onTap: () => { void this.runUpload(); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_down_circle'),
                  title: '从云端拉取并恢复',
                  subtitle: '覆盖当前偏好设置并立即生效（自动保留本机密钥与登录态）',
                  onTap: () => { void this.runDownload(); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              SettingsGroupTitle({ label: '离线 JSON 导入与导出' })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.gearshape'),
                  title: '全量配置 JSON 备份 / 恢复',
                  subtitle: '通过剪贴板导出或粘贴恢复完整本机配置',
                  onTap: () => {
                    this.jsonSheetMode = 'full';
                    this.jsonDraft = '';
                    this.jsonSheetOpen = true;
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '独立屏蔽规则 JSON 导入 / 导出',
                  subtitle: '仅导出或导入关键词/正则屏蔽、黑名单、白名单、弹幕词与 UP 备注',
                  onTap: () => {
                    this.jsonSheetMode = 'rules';
                    this.jsonDraft = '';
                    this.jsonSheetOpen = true;
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.jsonSheetOpen, this.jsonBackupSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.jsonSheetOpen = false;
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
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
