import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { WebDavClient, WebDavResult } from '../../core/net/WebDavClient';
import {
  DEFAULT_WEBDAV_REMOTE_DIR,
  WebDavPathResolution,
  fixJianguoyunDavPrefix,
  resolveWebDavPath
} from '../../core/net/WebDavPathHelper';
import {
  BackupInspectResult,
  hasAnyConfiguredApiKey,
  maskApiKeyPreview
} from '../../core/storage/PrefsBackupHelper';
import { AppSettings, CloudBackupImportResult, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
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
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showPass: boolean = false;
  @State private busy: boolean = false;
  @State private statusMsg: string = '';
  @State private jsonSheetOpen: boolean = false;
  @State private jsonSheetMode: string = 'full'; // 'full' | 'rules'
  @State private jsonDraft: string = '';
  @State private jsonIncludeApiKeys: boolean = false;
  @State private jsonPassDraft: string = '';
  @State private jsonPassConfirm: string = '';
  @State private jsonShowPass: boolean = false;
  @State private jsonDecryptNeedPass: boolean = false;
  @State private jsonDecryptPass: string = '';
  @State private jsonSecretError: string = '';
  @State private jsonWorking: boolean = false;
  @State private secretSheetOpen: boolean = false;
  @State private secretSheetMode: string = 'webdav_upload'; // 'webdav_upload' | 'webdav_download'
  @State private secretPassDraft: string = '';
  @State private secretPassConfirm: string = '';
  @State private secretShowPass: boolean = false;
  @State private secretError: string = '';
  @State private secretWorking: boolean = false;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  private pendingWebDavBody: string = '';
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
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
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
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
      // webdav_server 位于首屏顶部，保留上方「快速填入常用服务端」与分组标题不被顶栏遮挡
      if (id === 'webdav_server') {
        return;
      }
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

  private currentPathResolution(): WebDavPathResolution {
    return resolveWebDavPath(this.cfg.webDavUrl, this.cfg.webDavRemoteDir, this.cfg.webDavFileName);
  }

  private saveServerField(mutator: (c: AppSettings) => void): void {
    if (this.statusMsg !== '') {
      this.statusMsg = '';
    }
    this.save(mutator);
  }

  private applyServerPreset(serverUrl: string): void {
    Haptics.tick();
    this.saveServerField((c: AppSettings) => {
      c.webDavUrl = serverUrl;
      if (c.webDavRemoteDir.trim() === '') {
        c.webDavRemoteDir = DEFAULT_WEBDAV_REMOTE_DIR;
      }
    });
  }

  private pathHintColor(level: string): string {
    if (level === 'error') {
      return Tokens.err;
    }
    if (level === 'warn') {
      return Tokens.warn;
    }
    return Tokens.dim;
  }

  private pathPreviewTitle(res: WebDavPathResolution): string {
    if (!res.ok) {
      return res.isEmptyUrl ? '等待填写服务地址' : '路径校验未通过';
    }
    if (res.level === 'warn') {
      return '目标路径存在风险提示';
    }
    return '最终同步路径预览';
  }

  private async runTest(): Promise<void> {
    if (this.busy) {
      return;
    }
    const resolved: WebDavPathResolution = this.currentPathResolution();
    if (!resolved.ok) {
      Haptics.warn();
      this.statusMsg = resolved.message;
      Toast.err(resolved.message);
      return;
    }
    this.busy = true;
    this.statusMsg = '正在测试 WebDAV 连接...';
    const res: WebDavResult = await WebDavClient.testConnection(
      this.cfg.webDavUrl, this.cfg.webDavUser, this.cfg.webDavPass, this.cfg.webDavRemoteDir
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

  private configuredApiKeySummary(): string {
    const parts: string[] = [];
    if (this.cfg.aiApiKey.trim() !== '') {
      parts.push('AI 总结（' + maskApiKeyPreview(this.cfg.aiApiKey) + '）');
    }
    if (this.cfg.asrApiKey.trim() !== '') {
      parts.push('语音转写（' + maskApiKeyPreview(this.cfg.asrApiKey) + '）');
    }
    return parts.join('、');
  }

  private apiKeyToggleSubtitle(): string {
    const summary: string = this.configuredApiKeySummary();
    if (summary !== '') {
      return '当前已配置：' + summary + '；开启后使用 AES-256-GCM 独立口令加密并需二次确认，不含账号 Cookie 与 WebDAV 密码';
    }
    return '当前尚未配置 AI / 语音转写 API Key；开启后在配置密钥时使用 AES-256-GCM 独立口令加密备份（不含账号 Cookie）';
  }

  private resetJsonSecretUi(): void {
    this.jsonIncludeApiKeys = this.cfg.webDavBackupApiKeys;
    this.jsonPassDraft = '';
    this.jsonPassConfirm = '';
    this.jsonShowPass = false;
    this.jsonDecryptNeedPass = false;
    this.jsonDecryptPass = '';
    this.jsonSecretError = '';
    this.jsonWorking = false;
  }

  private resetSecretSheetUi(): void {
    this.secretPassDraft = '';
    this.secretPassConfirm = '';
    this.secretShowPass = false;
    this.secretError = '';
    this.secretWorking = false;
  }

  private async executeWebDavUpload(payload: string, withEncryptedKeys: boolean): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.statusMsg = withEncryptedKeys ? '正在上传加密备份到云端...' : '正在打包并上传云端备份...';
    const res: WebDavResult = await WebDavClient.uploadBackup(
      this.cfg.webDavUrl, this.cfg.webDavUser, this.cfg.webDavPass, this.cfg.webDavFileName, payload, this.cfg.webDavRemoteDir
    );
    this.busy = false;
    this.statusMsg = res.message;
    if (res.ok) {
      this.save((c: AppSettings) => { c.webDavLastSyncAt = Date.now(); });
      Haptics.success();
      Toast.ok(withEncryptedKeys
        ? '已加密上传全部配置与 API Key 到 WebDAV'
        : '已上传全部设置、屏蔽规则与备注到 WebDAV');
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  private async runUpload(): Promise<void> {
    if (this.busy) {
      return;
    }
    const resolved: WebDavPathResolution = this.currentPathResolution();
    if (!resolved.ok) {
      Haptics.warn();
      this.statusMsg = resolved.message;
      Toast.err(resolved.message);
      return;
    }
    if (resolved.isJianguoyunRootRisk) {
      Haptics.warn();
      this.statusMsg = resolved.message;
      Toast.err(resolved.message);
      return;
    }
    if (this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)) {
      this.resetSecretSheetUi();
      this.secretSheetMode = 'webdav_upload';
      this.secretSheetOpen = true;
      return;
    }
    const payload: string = PrefsStore.exportCloudBackupJson(false);
    await this.executeWebDavUpload(payload, false);
  }

  private async confirmEncryptedWebDavUpload(): Promise<void> {
    if (this.secretWorking || this.busy) {
      return;
    }
    const pwd: string = this.secretPassDraft;
    if (pwd.length < 4) {
      this.secretError = '请设置至少 4 位加密口令';
      Haptics.warn();
      return;
    }
    if (pwd !== this.secretPassConfirm) {
      this.secretError = '两次输入的加密口令不一致，请重新核对';
      Haptics.warn();
      return;
    }
    this.secretError = '';
    this.secretWorking = true;
    try {
      const payload: string = await PrefsStore.exportCloudBackupJsonWithEncryptedSecrets(pwd);
      this.secretWorking = false;
      this.secretSheetOpen = false;
      this.resetSecretSheetUi();
      await this.executeWebDavUpload(payload, true);
    } catch (e) {
      this.secretWorking = false;
      this.secretError = '加密失败：' + String(e);
      Haptics.warn();
    }
  }

  private async runDownload(): Promise<void> {
    if (this.busy) {
      return;
    }
    const resolved: WebDavPathResolution = this.currentPathResolution();
    if (!resolved.ok) {
      Haptics.warn();
      this.statusMsg = resolved.message;
      Toast.err(resolved.message);
      return;
    }
    if (resolved.isJianguoyunRootRisk) {
      Haptics.warn();
      this.statusMsg = resolved.message;
      Toast.err(resolved.message);
      return;
    }
    this.busy = true;
    this.statusMsg = '正在从 WebDAV 拉取远端备份...';
    const savedUrl: string = this.cfg.webDavUrl;
    const savedRemoteDir: string = this.cfg.webDavRemoteDir;
    const savedUser: string = this.cfg.webDavUser;
    const savedPass: string = this.cfg.webDavPass;
    const savedFile: string = this.cfg.webDavFileName;

    const res: WebDavResult = await WebDavClient.downloadBackup(savedUrl, savedUser, savedPass, savedFile, savedRemoteDir);
    this.busy = false;
    if (!res.ok) {
      this.statusMsg = res.message;
      Haptics.warn();
      Toast.err(res.message);
      return;
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(res.body);
    if (!inspect.valid) {
      this.statusMsg = '云端文件 JSON 格式无效';
      Toast.err('云端文件 JSON 格式无效');
      return;
    }
    if (inspect.hasEncryptedSecrets) {
      this.pendingWebDavBody = res.body;
      this.resetSecretSheetUi();
      this.secretSheetMode = 'webdav_download';
      this.secretSheetOpen = true;
      this.statusMsg = '云端备份含加密 API Key，等待输入口令解密';
      return;
    }
    const imported: CloudBackupImportResult = await PrefsStore.importCloudBackupJson(res.body, '', true);
    if (imported.ok) {
      this.save((c: AppSettings) => { c.webDavLastSyncAt = Date.now(); });
      this.statusMsg = imported.restoredApiKeys
        ? '已从云端恢复全部配置与 API Key'
        : '已从云端恢复全部配置并立即生效';
      Haptics.success();
      Toast.ok(this.statusMsg);
    } else {
      this.statusMsg = imported.errorMsg !== '' ? imported.errorMsg : '云端文件 JSON 格式无效';
      Toast.err(this.statusMsg);
    }
  }

  private async confirmWebDavDecryptRestore(skipSecrets: boolean): Promise<void> {
    if (this.secretWorking) {
      return;
    }
    const body: string = this.pendingWebDavBody;
    if (body === '') {
      this.secretSheetOpen = false;
      return;
    }
    if (!skipSecrets && this.secretPassDraft === '') {
      this.secretError = '请输入备份加密口令，或点击下方跳过密钥恢复';
      Haptics.warn();
      return;
    }
    this.secretError = '';
    this.secretWorking = true;
    const res: CloudBackupImportResult = await PrefsStore.importCloudBackupJson(
      body,
      skipSecrets ? '' : this.secretPassDraft,
      skipSecrets
    );
    this.secretWorking = false;
    if (!res.ok) {
      this.secretError = res.errorMsg !== '' ? res.errorMsg : '解密失败，请检查口令';
      Haptics.warn();
      return;
    }
    this.pendingWebDavBody = '';
    this.secretSheetOpen = false;
    this.resetSecretSheetUi();
    this.save((c: AppSettings) => { c.webDavLastSyncAt = Date.now(); });
    this.statusMsg = res.restoredApiKeys
      ? '已从云端解密恢复全部配置与 API Key'
      : '已从云端恢复常规配置（已保留本机 API Key）';
    Haptics.success();
    Toast.ok(this.statusMsg);
  }

  private async runJsonExport(): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    if (this.jsonSheetMode === 'rules') {
      const raw: string = PrefsStore.exportFilterRulesJson();
      this.jsonDraft = raw;
      Format.copyText(raw);
      Haptics.success();
      Toast.ok('已复制屏蔽规则 JSON 到剪贴板');
      return;
    }
    const wantEncryptedKeys: boolean = this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg);
    if (!wantEncryptedKeys) {
      const raw: string = PrefsStore.exportCloudBackupJson(false);
      this.jsonDraft = raw;
      this.jsonSecretError = '';
      Format.copyText(raw);
      Haptics.success();
      Toast.ok(this.jsonIncludeApiKeys
        ? '已复制全量配置 JSON（当前未配置 API Key）'
        : '已复制全量配置 JSON 到剪贴板');
      return;
    }
    if (this.jsonPassDraft.length < 4) {
      this.jsonSecretError = '请设置至少 4 位加密口令后再导出';
      Haptics.warn();
      return;
    }
    if (this.jsonPassDraft !== this.jsonPassConfirm) {
      this.jsonSecretError = '两次输入的加密口令不一致，请重新核对';
      Haptics.warn();
      return;
    }
    this.jsonSecretError = '';
    this.jsonWorking = true;
    try {
      const raw: string = await PrefsStore.exportCloudBackupJsonWithEncryptedSecrets(this.jsonPassDraft);
      this.jsonWorking = false;
      this.jsonPassDraft = '';
      this.jsonPassConfirm = '';
      this.jsonDraft = raw;
      Format.copyText(raw);
      Haptics.success();
      Toast.ok('已加密导出全量配置与 API Key 并复制到剪贴板');
    } catch (e) {
      this.jsonWorking = false;
      this.jsonSecretError = '加密导出失败：' + String(e);
      Haptics.warn();
    }
  }

  private async runJsonImport(skipEncryptedSecrets: boolean): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    if (this.jsonSheetMode === 'rules') {
      const ok: boolean = PrefsStore.importFilterRulesJson(this.jsonDraft);
      if (ok) {
        this.cfg = PrefsStore.settings();
        this.jsonSheetOpen = false;
        Haptics.success();
        Toast.ok('导入成功并已立即生效');
      } else {
        Toast.err('JSON 格式无效，请检查内容');
      }
      return;
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(this.jsonDraft);
    if (!inspect.valid) {
      this.jsonSecretError = 'JSON 格式无效，请检查内容';
      Toast.err('JSON 格式无效，请检查内容');
      return;
    }
    if (inspect.hasEncryptedSecrets && !skipEncryptedSecrets && this.jsonDecryptPass === '') {
      this.jsonDecryptNeedPass = true;
      this.jsonSecretError = '检测到加密保护的 API Key，请输入备份口令解密，或点击跳过密钥恢复';
      Haptics.tick();
      return;
    }
    this.jsonSecretError = '';
    this.jsonWorking = true;
    const res: CloudBackupImportResult = await PrefsStore.importCloudBackupJson(
      this.jsonDraft,
      skipEncryptedSecrets ? '' : this.jsonDecryptPass,
      skipEncryptedSecrets
    );
    this.jsonWorking = false;
    if (!res.ok) {
      if (res.needPassphrase) {
        this.jsonDecryptNeedPass = true;
      }
      this.jsonSecretError = res.errorMsg !== '' ? res.errorMsg : '导入失败，请检查内容';
      Haptics.warn();
      return;
    }
    this.cfg = PrefsStore.settings();
    this.resetJsonSecretUi();
    this.jsonSheetOpen = false;
    Haptics.success();
    Toast.ok(res.restoredApiKeys ? '已恢复全部配置与 API Key' : '导入成功并已立即生效');
  }

  @Builder
  secretConfirmSheet() {
    Column({ space: 12 }) {
      Text(this.secretSheetMode === 'webdav_upload' ? '加密备份 API Key 二次确认' : '解密云端加密 API Key')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Scroll() {
        Column({ space: 12 }) {
      if (this.secretSheetMode === 'webdav_upload') {
        Column({ space: 5 }) {
          Text('即将随本次 WebDAV 备份加密上传的密钥：')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .width('100%')
          Text(this.configuredApiKeySummary())
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.fg)
            .lineHeight(18)
            .width('100%')
          Text('所有 API Key 均采用 PBKDF2-SHA256 + AES-256-GCM 独立口令加密，云端不存明文，且始终不包含账号 Cookie 与 WebDAV 密码。请牢记口令，忘记将无法解密 API Key。')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(17)
            .width('100%')
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.accentSoft)

        Row({ space: 8 }) {
          TextInput({ text: this.secretPassDraft, placeholder: '设置本次备份加密口令（至少 4 位）' })
            .layoutWeight(1)
            .height(40)
            .type(this.secretShowPass ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.secretPassDraft = v;
              if (this.secretError !== '') { this.secretError = ''; }
            })
          Text(this.secretShowPass ? '隐藏' : '显示')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.accent)
            .onClick(() => { this.secretShowPass = !this.secretShowPass; })
        }
        .width('100%')

        TextInput({ text: this.secretPassConfirm, placeholder: '再次输入口令以完成二次确认' })
          .width('100%')
          .height(40)
          .type(this.secretShowPass ? InputType.Normal : InputType.Password)
          .showPasswordIcon(false)
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => {
            this.secretPassConfirm = v;
            if (this.secretError !== '') { this.secretError = ''; }
          })

        if (this.secretError !== '') {
          Text(this.secretError)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.err)
            .width('100%')
        }

        Text(this.secretWorking ? '正在加密并上传...' : '确认加密并上传到 WebDAV')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { void this.confirmEncryptedWebDavUpload(); })

        Text('仅上传常规配置（不含 API Key）')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.secretSheetOpen = false;
            this.resetSecretSheetUi();
            const payload: string = PrefsStore.exportCloudBackupJson(false);
            void this.executeWebDavUpload(payload, false);
          })
      } else {
        Text('检测到云端备份包含 AES-256-GCM 加密的 AI / 语音转写 API Key，请输入导出时设置的加密口令以一并恢复。')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .lineHeight(18)
          .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.secretPassDraft, placeholder: '输入备份加密口令...' })
            .layoutWeight(1)
            .height(40)
            .type(this.secretShowPass ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.secretPassDraft = v;
              if (this.secretError !== '') { this.secretError = ''; }
            })
          Text(this.secretShowPass ? '隐藏' : '显示')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.accent)
            .onClick(() => { this.secretShowPass = !this.secretShowPass; })
        }
        .width('100%')

        if (this.secretError !== '') {
          Text(this.secretError)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.err)
            .width('100%')
        }

        Text(this.secretWorking ? '正在解密并恢复...' : '解密并恢复全部配置（含 API Key）')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { void this.confirmWebDavDecryptRestore(false); })

        Text('跳过 API Key，仅恢复其他配置')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => { void this.confirmWebDavDecryptRestore(true); })
      }
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 540 })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  @Builder
  jsonBackupSheet() {
    Column({ space: 12 }) {
      Text(this.jsonSheetMode === 'rules' ? '屏蔽与过滤规则 JSON 导入导出' : '全量配置 JSON 备份与恢复')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Scroll() {
        Column({ space: 12 }) {
      Text(this.jsonSheetMode === 'rules'
        ? '仅包含首页/动态/评论/弹幕屏蔽词、黑名单、白名单与 UP 备注，方便与群友分享或跨设备导入。'
        : '包含全部偏好设置、过滤规则、白名单与 UP 备注（始终不含账号 Cookie 与 WebDAV 密码；API Key 可按需开启加密备份）。')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .lineHeight(18)
        .width('100%')

      if (this.jsonSheetMode === 'full') {
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('同时加密备份 API Key')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(hasAnyConfiguredApiKey(this.cfg)
                ? ('将加密包含：' + this.configuredApiKeySummary())
                : '当前尚未配置 AI / 语音转写 API Key')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(16)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.jsonIncludeApiKeys })
              .selectedColor(Tokens.accent)
              .onChange((v: boolean) => {
                this.jsonIncludeApiKeys = v;
                this.jsonSecretError = '';
                this.save((c: AppSettings) => { c.webDavBackupApiKeys = v; });
              })
          }
          .width('100%')

          if (this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg) && !this.jsonDecryptNeedPass) {
            Text('安全提示：导出前需设置并二次确认加密口令（AES-256-GCM），含加密密钥的备份文本请妥善保存，切勿公开分享。')
              .fontSize(11)
              .fontColor(Tokens.accent)
              .lineHeight(16)
              .width('100%')

            Row({ space: 8 }) {
              TextInput({ text: this.jsonPassDraft, placeholder: '设置加密口令（至少 4 位）' })
                .layoutWeight(1)
                .height(36)
                .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
                .showPasswordIcon(false)
                .fontSize(12)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Tokens.surface)
                .borderRadius(10)
                .padding({ left: 10, right: 10 })
                .onChange((v: string) => {
                  this.jsonPassDraft = v;
                  if (this.jsonSecretError !== '') { this.jsonSecretError = ''; }
                })
              Text(this.jsonShowPass ? '隐藏' : '显示')
                .fontSize(12)
                .fontColor(Tokens.accent)
                .onClick(() => { this.jsonShowPass = !this.jsonShowPass; })
            }
            .width('100%')

            TextInput({ text: this.jsonPassConfirm, placeholder: '再次输入口令二次确认' })
              .width('100%')
              .height(36)
              .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
              .showPasswordIcon(false)
              .fontSize(12)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => {
                this.jsonPassConfirm = v;
                if (this.jsonSecretError !== '') { this.jsonSecretError = ''; }
              })
          }
        }
        .width('100%')
        .padding(11)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
      }

      Text(this.jsonWorking
        ? '处理中...'
        : (this.jsonSheetMode === 'full' && this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg)
          ? '确认加密导出并复制到剪贴板'
          : '一键导出并复制到剪贴板'))
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => { void this.runJsonExport(); })

      TextArea({ text: this.jsonDraft, placeholder: '粘贴导出的 JSON 文本...' })
        .width('100%')
        .height(this.jsonSheetMode === 'full' && this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg) ? 104 : 136)
        .fontSize(11.5)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.jsonDraft = v;
          this.jsonDecryptNeedPass = false;
          this.jsonSecretError = '';
        })

      if (this.jsonSheetMode === 'full' && this.jsonDecryptNeedPass) {
        Column({ space: 8 }) {
          Text('检测到此备份包含加密 API Key，请输入备份口令解密：')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .width('100%')
          Row({ space: 8 }) {
            TextInput({ text: this.jsonDecryptPass, placeholder: '输入导入备份的加密口令...' })
              .layoutWeight(1)
              .height(36)
              .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
              .showPasswordIcon(false)
              .fontSize(12)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => {
                this.jsonDecryptPass = v;
                if (this.jsonSecretError !== '') { this.jsonSecretError = ''; }
              })
            Text(this.jsonShowPass ? '隐藏' : '显示')
              .fontSize(12)
              .fontColor(Tokens.accent)
              .onClick(() => { this.jsonShowPass = !this.jsonShowPass; })
          }
          .width('100%')
        }
        .width('100%')
        .padding(11)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.accentSoft)
      }

      if (this.jsonSecretError !== '') {
        Text(this.jsonSecretError)
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.err)
          .width('100%')
      }

      Text(this.jsonSheetMode === 'rules'
        ? '导入屏蔽规则并合并生效'
        : (this.jsonDecryptNeedPass ? '解密并恢复全部配置（含 API Key）' : '导入全量配置并立即恢复'))
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accentSoft)
        .onClick(() => { void this.runJsonImport(false); })

      if (this.jsonSheetMode === 'full' && this.jsonDecryptNeedPass) {
        Text('跳过 API Key，仅恢复其他配置')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => { void this.runJsonImport(true); })
      }
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 560 })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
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

            SettingsGroupTitle({
              label: '快速填入常用服务端',
              entered: this.entered,
              distanceVp: this.cardDist('g_wd_preset', 0)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_wd_preset', n); })
              Flex({ wrap: FlexWrap.Wrap }) {
                Text('坚果云')
                  .id('webdav_preset_jianguoyun')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.accent)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    this.applyServerPreset('https://dav.jianguoyun.com/dav/');
                  })
                Text('Alist / OpenList')
                  .id('webdav_preset_alist')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.applyServerPreset('https://your-host/dav/');
                  })
                Text('InfiniCloud')
                  .id('webdav_preset_infinicloud')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    this.applyServerPreset('https://your-node.teracloud.jp/dav/');
                  })
              }
              .width('100%')
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_preset', 30), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wd_preset')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_preset', 30), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_wd_preset', n); })

              SettingsGroupTitle({
                label: 'WebDAV 服务器配置',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_server', 90)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_wd_server', n); })
              Column() {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.icloud'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_server', 130),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('服务端连接与同步目录')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 9 })
                .alignItems(VerticalAlign.Center)

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.link'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_srv', 360),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('服务地址').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavUrl, placeholder: 'https://dav.jianguoyun.com/dav/' })
                    .id('webdav_url_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavUrl = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.folder'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_srv', 360),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('远程目录').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavRemoteDir, placeholder: '如 BalaBala 或 Sync/BalaBala' })
                    .id('webdav_remote_dir_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavRemoteDir = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.person'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_srv', 360),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('用户名').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavUser, placeholder: '邮箱或账号' })
                    .id('webdav_user_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavUser = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.lock'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_srv', 360),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('应用密码').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavPass, placeholder: '第三方应用专用密码' })
                    .id('webdav_pass_input')
                    .layoutWeight(1)
                    .height(38)
                    .type(this.showPass ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavPass = v; }); })
                  Text(this.showPass ? '隐藏' : '显示')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.accent)
                    .onClick(() => { this.showPass = !this.showPass; })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })

                SettingsDivider()

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.doc_text'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_srv', 360),
                    glyphSize: 18,
                    slotSize: 20
                  })
                  Text('文件名').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavFileName, placeholder: 'balabala_backup.json' })
                    .id('webdav_filename_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavFileName = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }
              .id('webdav_server_card')
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'webdav_server'))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_server', 130), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wd_server')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_server', 130), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wd_server', n);
                this.recordAnchor('webdav_server', n);
              })

              if (this.cfg.webDavUrl.trim() === '' && this.cfg.webDavRemoteDir.trim() === '') {
                Text('提示：服务地址填服务商 WebDAV 根地址（如坚果云 https://dav.jianguoyun.com/dav/），远程目录填同步子目录（如 BalaBala，支持多级路径并自动逐级创建）；若已在服务地址中填写完整目录，远程目录可留空。')
                  .id('webdav_path_guide_text')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: 6, right: 6 })
              } else {
                Column({ space: 5 }) {
                  Row({ space: 8 }) {
                    VividSpinIcon({
                      symbol: $r('sys.symbol.folder'),
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('c_wd_preview', 260),
                      glyphSize: 20,
                      slotSize: 22
                    })
                    Text(this.pathPreviewTitle(this.currentPathResolution()))
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.currentPathResolution().ok
                        ? (this.currentPathResolution().level === 'warn' ? Tokens.warn : Tokens.fg)
                        : (this.currentPathResolution().isEmptyUrl ? Tokens.fg : Tokens.err))
                      .layoutWeight(1)
                    SymbolGlyph(this.currentPathResolution().ok
                      ? (this.currentPathResolution().level === 'warn'
                        ? $r('sys.symbol.exclamationmark_circle_fill')
                        : $r('sys.symbol.checkmark_circle_fill'))
                      : (this.currentPathResolution().isEmptyUrl
                        ? $r('sys.symbol.info_circle_fill')
                        : $r('sys.symbol.exclamationmark_circle_fill')))
                      .fontSize(14)
                      .fontColor([this.currentPathResolution().ok
                        ? (this.currentPathResolution().level === 'warn' ? Tokens.warn : Tokens.ok)
                        : (this.currentPathResolution().isEmptyUrl ? Tokens.accent : Tokens.err)])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.currentPathResolution().ok) {
                    Text('远端目录：' + this.currentPathResolution().displayDirUrl)
                      .id('webdav_path_preview_dir')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim)
                      .lineHeight(17)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')

                    Text('备份文件：' + this.currentPathResolution().normalizedFileName)
                      .id('webdav_path_preview_file')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .lineHeight(17)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')
                  }

                  if (this.currentPathResolution().message !== '') {
                    Text(this.currentPathResolution().message)
                      .id('webdav_path_hint_text')
                      .fontSize(11.5)
                      .fontColor(this.pathHintColor(this.currentPathResolution().level))
                      .lineHeight(17)
                      .width('100%')
                  }

                  if (this.currentPathResolution().isJianguoyunRootRisk) {
                    Row() {
                      Text('一键填入默认目录 ' + DEFAULT_WEBDAV_REMOTE_DIR)
                        .id('webdav_fill_default_dir_btn')
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => {
                          Haptics.tick();
                          this.saveServerField((c: AppSettings) => { c.webDavRemoteDir = DEFAULT_WEBDAV_REMOTE_DIR; });
                        })
                    }
                    .width('100%')
                    .margin({ top: 3 })
                  } else if (this.currentPathResolution().missingJianguoyunDavPrefix) {
                    Row() {
                      Text('一键补全 /dav/ 前缀')
                        .id('webdav_fix_dav_prefix_btn')
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => {
                          Haptics.tick();
                          this.saveServerField((c: AppSettings) => {
                            c.webDavUrl = fixJianguoyunDavPrefix(c.webDavUrl);
                          });
                        })
                    }
                    .width('100%')
                    .margin({ top: 3 })
                  }
                }
                .id('webdav_path_preview_card')
                .width('100%')
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_preview', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('c_wd_preview')
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_preview', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_wd_preview', n); })
              }

              SettingsGroupTitle({
                label: '密钥安全与云端同步',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_sync', 320)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_wd_sync', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.lock_fill'),
                  title: '备份时加密包含 API Key',
                  subtitle: this.apiKeyToggleSubtitle(),
                  isOn: this.cfg.webDavBackupApiKeys,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_sync', 360),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.webDavBackupApiKeys = v; });
                  }
                })
                SettingsDivider()
                Row() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.link'),
                    title: this.busy ? '执行中...' : '测试 WebDAV 连接',
                    valueText: this.statusMsg,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_sync', 360),
                    onTap: () => { void this.runTest(); }
                  })
                }
                .id('webdav_test_conn_row')
                .width('100%')
                SettingsDivider()
                Row() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_clockwise'),
                    title: '上传备份到云端',
                    subtitle: this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)
                      ? '同步全部设置、规则与 AES-256-GCM 加密的 API Key（上传前二次确认，不含 Cookie）'
                      : '同步设置、屏蔽规则、黑/白名单、弹幕词与 UP 备注（不含账号 Cookie）',
                    valueText: this.lastSyncLabel(),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_sync', 360),
                    onTap: () => { void this.runUpload(); }
                  })
                }
                .id('webdav_upload_row')
                .width('100%')
                SettingsDivider()
                Row() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_down_circle'),
                    title: '从云端拉取并恢复',
                    subtitle: '覆盖当前偏好设置并立即生效（检测到加密 API Key 时提示输入口令解密）',
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_sync', 360),
                    onTap: () => { void this.runDownload(); }
                  })
                }
                .id('webdav_download_row')
                .width('100%')
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'webdav_apikey'))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_sync', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wd_sync')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_sync', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_wd_sync', n);
                this.recordAnchor('webdav_apikey', n);
              })

              SettingsGroupTitle({
                label: '离线 JSON 导入与导出',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_json', 520)
              })
                .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_wd_json', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.gearshape'),
                  title: '全量配置 JSON 备份 / 恢复',
                  subtitle: this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)
                    ? '通过剪贴板导出或恢复完整本机配置（支持 AES-256-GCM 加密包含 API Key）'
                    : '通过剪贴板导出或粘贴恢复完整本机配置（可选加密包含 API Key）',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_json', 560),
                  onTap: () => {
                    this.jsonSheetMode = 'full';
                    this.jsonDraft = '';
                    this.resetJsonSecretUi();
                    this.jsonSheetOpen = true;
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '独立屏蔽规则 JSON 导入 / 导出',
                  subtitle: '仅导出或导入关键词/正则屏蔽、黑名单、白名单、弹幕词与 UP 备注',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_json', 560),
                  onTap: () => {
                    this.jsonSheetMode = 'rules';
                    this.jsonDraft = '';
                    this.resetJsonSecretUi();
                    this.jsonSheetOpen = true;
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_json', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wd_json')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_json', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_wd_json', n); })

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
            this.resetJsonSecretUi();
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.secretSheetOpen, this.secretConfirmSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.secretSheetOpen = false;
            this.pendingWebDavBody = '';
            this.resetSecretSheetUi();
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
