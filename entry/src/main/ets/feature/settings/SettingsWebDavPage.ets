import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { LanSettingsSyncService } from '../../core/net/LanSettingsSyncService';
import { WebDavAutoSyncService } from '../../core/net/WebDavAutoSyncService';
import {
  isWebDavAutoSyncConfigReady,
  webDavTargetKey,
  webDavAutoSyncEnableToast,
  webDavAutoSyncSubtitle
} from '../../core/net/WebDavAutoSyncRules';
import { WebDavClient, WebDavResult } from '../../core/net/WebDavClient';
import {
  DEFAULT_WEBDAV_REMOTE_DIR,
  WebDavPathResolution,
  fixJianguoyunDavPrefix,
  resolveWebDavPath
} from '../../core/net/WebDavPathHelper';
import {
  BackupInspectResult,
  buildBackupExportFileName,
  hasAnyConfiguredApiKey,
  maskApiKeyPreview
} from '../../core/storage/PrefsBackupHelper';
import {
  AppSettings,
  CloudBackupImportResult,
  PrefsStore,
  formatResetModifiedBadge
} from '../../core/storage/PrefsStore';
import {
  BackupFileReadResult,
  BackupFileSaveResult,
  SettingsBackupFileHelper
} from '../../core/storage/SettingsBackupFileHelper';
import { SettingsJsonBackupSheet } from './SettingsBackupSheet';
import { SettingsLanSyncSheet } from './SettingsLanSyncSheet';
import { SettingsResetSheet } from './SettingsResetSheet';
import {
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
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
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_webdav');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink('webDavAutoSyncStatus') autoSyncStatus: string = '';
  @StorageProp('webDavPullOnStartup') pullOnStartup: boolean = false;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showPass: boolean = false;
  @State private busy: boolean = false;
  @State private fileBusy: boolean = false;
  @State private statusMsg: string = '';
  @State private jsonSheetOpen: boolean = false;
  @State private jsonSheetMode: string = 'full'; // 'full' | 'rules'
  @State private jsonInitialDraft: string = '';
  @State private jsonInitialFileName: string = '';
  @State private lanSyncSheetOpen: boolean = false;
  @State private lanSyncInitialMode: string = 'send'; // 'send' | 'receive'
  @State private secretSheetOpen: boolean = false;
  @State private secretSheetMode: string = 'webdav_upload'; // 'webdav_upload' | 'webdav_download'
  @State private secretPassDraft: string = '';
  @State private secretPassConfirm: string = '';
  @State private secretShowPass: boolean = false;
  @State private secretError: string = '';
  @State private secretWorking: boolean = false;
  @State private resetSheetOpen: boolean = false;
  @State private modifiedSettingsCount: number = 0;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  private pendingWebDavBody: string = '';
  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private pageDisposed: boolean = false;

  aboutToAppear(): void {
    this.pageDisposed = false;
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
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.wave.cancelEnter();
    void LanSettingsSyncService.stopHosting();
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
    this.modifiedSettingsCount = PrefsStore.inspectResetDefaults().totalModified;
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
    this.modifiedSettingsCount = PrefsStore.inspectResetDefaults().totalModified;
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
      // local_json_backup 位于首屏顶部，无需滚动即可完整展示
      if (id === 'local_json_backup') {
        return;
      }
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 38);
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
    this.save((c: AppSettings) => {
      const before: string = webDavTargetKey(c);
      mutator(c);
      if (before !== webDavTargetKey(c)) {
        c.webDavLastSyncAt = 0;
      }
    });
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
      return this.pal.err;
    }
    if (level === 'warn') {
      return this.pal.warn;
    }
    return this.pal.dim;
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

  private openJsonSheet(mode: string, initialDraft: string = '', initialFileName: string = ''): void {
    this.jsonSheetMode = mode === 'rules' ? 'rules' : 'full';
    this.jsonInitialDraft = initialDraft;
    this.jsonInitialFileName = initialFileName;
    this.jsonSheetOpen = true;
  }

  private openLanSyncSheet(mode: string): void {
    this.lanSyncInitialMode = mode === 'receive' ? 'receive' : 'send';
    this.lanSyncSheetOpen = true;
  }

  private buildBottomSheetOpts(onDisappear: () => void): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, onDisappear);
    opts.preferType = SheetType.BOTTOM;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    return opts;
  }

  private async runQuickExportFile(): Promise<void> {
    if (this.fileBusy) {
      return;
    }
    if (this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)) {
      this.openJsonSheet('full');
      Toast.info('已开启加密备份 API Key，请设置加密口令后导出文件');
      return;
    }
    this.fileBusy = true;
    const payload: string = PrefsStore.exportCloudBackupJson(false);
    const fileName: string = buildBackupExportFileName('full', false);
    const res: BackupFileSaveResult = await SettingsBackupFileHelper.saveJsonFile(payload, fileName);
    if (this.pageDisposed) {
      return;
    }
    this.fileBusy = false;
    if (res.cancelled) {
      return;
    }
    if (res.ok) {
      Haptics.success();
      Toast.ok('已导出设置 JSON 文件：' + res.fileName);
    } else {
      Haptics.warn();
      Toast.err(res.errorMsg !== '' ? res.errorMsg : '导出设置 JSON 文件失败');
    }
  }

  private async runQuickShareFile(): Promise<void> {
    if (this.fileBusy) {
      return;
    }
    if (this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)) {
      this.openJsonSheet('full');
      Toast.info('已开启加密备份 API Key，请设置加密口令后分享文件');
      return;
    }
    this.fileBusy = true;
    const payload: string = PrefsStore.exportCloudBackupJson(false);
    const fileName: string = buildBackupExportFileName('full', false);
    const res: BackupFileSaveResult = await SettingsBackupFileHelper.shareJsonFile(
      payload,
      fileName,
      'BalaBala 全量设置配置备份 JSON 文件（不含账号 Cookie 与 WebDAV 密码）'
    );
    if (this.pageDisposed) {
      return;
    }
    this.fileBusy = false;
    if (res.cancelled) {
      return;
    }
    if (res.ok) {
      Haptics.success();
    } else {
      Haptics.warn();
      Toast.err(res.errorMsg !== '' ? res.errorMsg : '系统分享暂不可用');
    }
  }

  private async runQuickImportFile(): Promise<void> {
    if (this.fileBusy) {
      return;
    }
    this.fileBusy = true;
    const res: BackupFileReadResult = await SettingsBackupFileHelper.pickAndReadJsonFile();
    if (this.pageDisposed) {
      return;
    }
    this.fileBusy = false;
    if (res.cancelled) {
      return;
    }
    if (!res.ok) {
      Haptics.warn();
      Toast.err(res.errorMsg !== '' ? res.errorMsg : '读取 JSON 文件失败');
      return;
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(res.content);
    const targetMode: string = inspect.kind === 'filter_rules' ? 'rules' : 'full';
    this.openJsonSheet(targetMode, res.content, res.fileName);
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
    WebDavAutoSyncService.cancelScheduled();
    WebDavAutoSyncService.setExternalStatus('');
    this.busy = true;
    this.statusMsg = withEncryptedKeys ? '正在上传加密备份到云端...' : '正在打包并上传云端备份...';
    const target: string = webDavTargetKey(this.cfg);
    const res: WebDavResult = await WebDavClient.uploadBackup(
      this.cfg.webDavUrl, this.cfg.webDavUser, this.cfg.webDavPass, this.cfg.webDavFileName, payload, this.cfg.webDavRemoteDir
    );
    this.busy = false;
    if (target !== webDavTargetKey(PrefsStore.settings())) { return; }
    this.statusMsg = res.message;
    if (res.ok) {
      this.save((c: AppSettings) => { c.webDavLastSyncAt = Date.now(); });
      WebDavAutoSyncService.setExternalStatus('');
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
    WebDavAutoSyncService.cancelScheduled();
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
    WebDavAutoSyncService.cancelScheduled();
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
    const target: string = webDavTargetKey(this.cfg);
    const savedUrl: string = this.cfg.webDavUrl;
    const savedRemoteDir: string = this.cfg.webDavRemoteDir;
    const savedUser: string = this.cfg.webDavUser;
    const savedPass: string = this.cfg.webDavPass;
    const savedFile: string = this.cfg.webDavFileName;

    const res: WebDavResult = await WebDavClient.downloadBackup(savedUrl, savedUser, savedPass, savedFile, savedRemoteDir);
    this.busy = false;
    if (target !== webDavTargetKey(PrefsStore.settings())) { return; }
    if (!res.ok) {
      this.statusMsg = res.message;
      Haptics.warn();
      Toast.err(res.message);
      return;
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(res.body);
    if (!inspect.valid || inspect.kind === 'filter_rules') {
      this.statusMsg = inspect.errorMsg !== '' ? inspect.errorMsg : '云端文件不是有效的全量配置 JSON';
      Toast.err(this.statusMsg);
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
      WebDavAutoSyncService.cancelScheduled();
      WebDavAutoSyncService.setExternalStatus('');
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
    WebDavAutoSyncService.cancelScheduled();
    WebDavAutoSyncService.setExternalStatus('');
    this.statusMsg = res.restoredApiKeys
      ? '已从云端解密恢复全部配置与 API Key'
      : '已从云端恢复常规配置（已保留本机 API Key）';
    Haptics.success();
    Toast.ok(this.statusMsg);
  }

  @Builder
  secretConfirmSheet() {
    Column({ space: 12 }) {
      Text(this.secretSheetMode === 'webdav_upload' ? '加密备份 API Key 二次确认' : '解密云端加密 API Key')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.fg)
        .width('100%')

      Scroll() {
        Column({ space: 12 }) {
      if (this.secretSheetMode === 'webdav_upload') {
        Column({ space: 5 }) {
          Text('即将随本次 WebDAV 备份加密上传的密钥：')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .width('100%')
          Text(this.configuredApiKeySummary())
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.fg)
            .lineHeight(18)
            .width('100%')
          Text('所有 API Key 均采用 PBKDF2-SHA256 + AES-256-GCM 独立口令加密，云端不存明文，且始终不包含账号 Cookie 与 WebDAV 密码。请牢记口令，忘记将无法解密 API Key。')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(17)
            .width('100%')
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.accentSoft)

        Row({ space: 8 }) {
          TextInput({ text: this.secretPassDraft, placeholder: '设置本次备份加密口令（至少 4 位）' })
            .layoutWeight(1)
            .height(40)
            .type(this.secretShowPass ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(this.pal.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.secretPassDraft = v;
              if (this.secretError !== '') { this.secretError = ''; }
            })
          Text(this.secretShowPass ? '隐藏' : '显示')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.accent)
            .onClick(() => { this.secretShowPass = !this.secretShowPass; })
        }
        .width('100%')

        TextInput({ text: this.secretPassConfirm, placeholder: '再次输入口令以完成二次确认' })
          .width('100%')
          .height(40)
          .type(this.secretShowPass ? InputType.Normal : InputType.Password)
          .showPasswordIcon(false)
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.fg)
          .placeholderColor(this.pal.dim2)
          .backgroundColor(this.pal.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => {
            this.secretPassConfirm = v;
            if (this.secretError !== '') { this.secretError = ''; }
          })

        if (this.secretError !== '') {
          Text(this.secretError)
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.err)
            .width('100%')
        }

        Text(this.secretWorking ? '正在加密并上传...' : '确认加密并上传到 WebDAV')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .onClick(() => { void this.confirmEncryptedWebDavUpload(); })

        Text('仅上传常规配置（不含 API Key）')
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .onClick(() => {
            this.secretSheetOpen = false;
            this.resetSecretSheetUi();
            const payload: string = PrefsStore.exportCloudBackupJson(false);
            void this.executeWebDavUpload(payload, false);
          })
      } else {
        Text('检测到云端备份包含 AES-256-GCM 加密的 AI / 语音转写 API Key，请输入导出时设置的加密口令以一并恢复。')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
          .lineHeight(18)
          .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.secretPassDraft, placeholder: '输入备份加密口令...' })
            .layoutWeight(1)
            .height(40)
            .type(this.secretShowPass ? InputType.Normal : InputType.Password)
            .showPasswordIcon(false)
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(this.pal.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.secretPassDraft = v;
              if (this.secretError !== '') { this.secretError = ''; }
            })
          Text(this.secretShowPass ? '隐藏' : '显示')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.accent)
            .onClick(() => { this.secretShowPass = !this.secretShowPass; })
        }
        .width('100%')

        if (this.secretError !== '') {
          Text(this.secretError)
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.err)
            .width('100%')
        }

        Text(this.secretWorking ? '正在解密并恢复...' : '解密并恢复全部配置（含 API Key）')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .onClick(() => { void this.confirmWebDavDecryptRestore(false); })

        Text('跳过 API Key，仅恢复其他配置')
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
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
    SettingsJsonBackupSheet({
      mode: this.jsonSheetMode,
      initialDraft: this.jsonInitialDraft,
      initialFileName: this.jsonInitialFileName,
      cfg: this.cfg,
      onSaveApiKeyToggle: (v: boolean) => {
        this.save((c: AppSettings) => { c.webDavBackupApiKeys = v; });
      },
      onImported: () => {
        this.syncFromStore();
      },
      onClose: () => {
        this.jsonSheetOpen = false;
        this.jsonInitialDraft = '';
        this.jsonInitialFileName = '';
      }
    })
  }

  @Builder
  lanSyncSheet() {
    SettingsLanSyncSheet({
      initialMode: this.lanSyncInitialMode,
      cfg: this.cfg,
      onSaveApiKeyToggle: (v: boolean) => {
        this.save((c: AppSettings) => { c.webDavBackupApiKeys = v; });
      },
      onImported: () => {
        this.syncFromStore();
      },
      onClose: () => {
        this.lanSyncSheetOpen = false;
      }
    })
  }

  @Builder
  resetDefaultsSheet() {
    SettingsResetSheet({
      showBackupShortcut: false,
      onResetDone: () => {
        this.syncFromStore();
      },
      onClose: () => {
        this.resetSheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '设置备份与多设备同步',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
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
              label: '本地 JSON 文件备份与恢复',
              entered: this.entered,
              distanceVp: this.cardDist('g_wd_json', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_json', n); })
            Column() {
              Column({ space: 10 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.doc_text_badge_checkmark'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_json', 30),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('导出或导入 .json 配置文件')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Text('适用于重装、换机迁移；始终不含账号 Cookie 与 WebDAV 密码')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .lineHeight(16)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 8 }) {
                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                      .fontSize(14)
                      .fontColor([this.pal.accentInk])
                    Text(this.fileBusy ? '处理中' : '导出文件')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accentInk)
                      .maxLines(1)
                  }
                  .id('backup_quick_export_file_btn')
                  .layoutWeight(1)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { void this.runQuickExportFile(); })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                      .fontSize(14)
                      .fontColor([this.pal.accent])
                    Text('分享文件')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .maxLines(1)
                  }
                  .id('backup_quick_share_file_btn')
                  .layoutWeight(1)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { void this.runQuickShareFile(); })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.folder'))
                      .fontSize(14)
                      .fontColor([this.pal.fg])
                    Text('导入文件')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                  }
                  .id('backup_quick_import_file_btn')
                  .layoutWeight(1)
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .border({ width: 0.75, color: this.pal.line })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { void this.runQuickImportFile(); })
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })

              SettingsDivider()
              Row() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.gearshape'),
                  title: '全量配置 JSON 备份 / 恢复',
                  subtitle: this.cfg.webDavBackupApiKeys && hasAnyConfiguredApiKey(this.cfg)
                    ? '导出/分享/导入 .json 文件或剪贴板（支持智能合并与 AES-256-GCM 加密 API Key）'
                    : '导出/分享/导入 .json 文件或剪贴板（支持智能合并 / 完全覆盖与加密 API Key）',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_json', 30),
                  onTap: () => {
                    this.openJsonSheet('full');
                  }
                })
              }
              .id('backup_full_json_row')
              .width('100%')
              SettingsDivider()
              Row() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '独立屏蔽规则 JSON 导入 / 导出',
                  subtitle: '导出/分享/导入 .json 规则文件或剪贴板（屏蔽词、黑白名单与 UP 备注）',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_json', 30),
                  onTap: () => {
                    this.openJsonSheet('rules');
                  }
                })
              }
              .id('backup_rules_json_row')
              .width('100%')
            }
            .id('local_json_backup_card')
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'local_json_backup', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_json', 30), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_wd_json')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_json', 30), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_wd_json', n);
              this.recordAnchor('local_json_backup', n);
            })

            SettingsGroupTitle({
              label: '局域网多设备直连同步',
              entered: this.entered,
              distanceVp: this.cardDist('g_wd_lan', 170)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_lan', n); })
            Column() {
              Column({ space: 10 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.dot_radiowaves_left_and_right'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_lan', 200),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('同 Wi-Fi 设备间一键同步设置')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Text('无需配置网盘；手机、折叠屏、平板扫码、自动发现或输入 6 位配对码直连迁移全部设置')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .lineHeight(16)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Row({ space: 8 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.wifi'))
                      .fontSize(14)
                      .fontColor([this.pal.accentInk])
                    Text('分享本机设置')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accentInk)
                      .maxLines(1)
                  }
                  .id('lan_sync_quick_send_btn')
                  .layoutWeight(1)
                  .height(38)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.openLanSyncSheet('send');
                  })

                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                      .fontSize(14)
                      .fontColor([this.pal.accent])
                    Text('接收设备设置')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .maxLines(1)
                  }
                  .id('lan_sync_quick_recv_btn')
                  .layoutWeight(1)
                  .height(38)
                  .justifyContent(FlexAlign.Center)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.openLanSyncSheet('receive');
                  })
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            }
            .id('lan_sync_card')
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'lan_sync', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_lan', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_wd_lan')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_lan', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_wd_lan', n);
              this.recordAnchor('lan_sync', n);
            })

            SettingsGroupTitle({
              label: '快速填入常用服务端',
              entered: this.entered,
              distanceVp: this.cardDist('g_wd_preset', 260)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_preset', n); })
              Flex({ wrap: FlexWrap.Wrap }) {
                Text('坚果云')
                  .id('webdav_preset_jianguoyun')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.accent)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .onClick(() => {
                    this.applyServerPreset('https://dav.jianguoyun.com/dav/');
                  })
                Text('Alist / OpenList')
                  .id('webdav_preset_alist')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .onClick(() => {
                    this.applyServerPreset('https://your-host/dav/');
                  })
                Text('InfiniCloud')
                  .id('webdav_preset_infinicloud')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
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
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_wd_preset', n); })

              SettingsGroupTitle({
                label: 'WebDAV 服务器配置',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_server', 90)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_server', n); })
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
                    .fontColor(this.pal.dim)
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
                  Text('服务地址').fontSize(Tokens.fsBody).fontColor(this.pal.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavUrl, placeholder: 'https://dav.jianguoyun.com/dav/' })
                    .id('webdav_url_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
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
                  Text('远程目录').fontSize(Tokens.fsBody).fontColor(this.pal.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavRemoteDir, placeholder: '如 BalaBala 或 Sync/BalaBala' })
                    .id('webdav_remote_dir_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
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
                  Text('用户名').fontSize(Tokens.fsBody).fontColor(this.pal.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavUser, placeholder: '邮箱或账号' })
                    .id('webdav_user_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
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
                  Text('应用密码').fontSize(Tokens.fsBody).fontColor(this.pal.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavPass, placeholder: '第三方应用专用密码' })
                    .id('webdav_pass_input')
                    .layoutWeight(1)
                    .height(38)
                    .type(this.showPass ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavPass = v; }); })
                  Text(this.showPass ? '隐藏' : '显示')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.accent)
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
                  Text('文件名').fontSize(Tokens.fsBody).fontColor(this.pal.fg).width(68).maxLines(1)
                  TextInput({ text: this.cfg.webDavFileName, placeholder: 'balabala_backup.json' })
                    .id('webdav_filename_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .placeholderFont({ size: Tokens.fsFoot })
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface2)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.saveServerField((c: AppSettings) => { c.webDavFileName = v; }); })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }
              .id('webdav_server_card')
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'webdav_server', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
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
                  .fontColor(this.pal.dim2)
                  .lineHeight(17)
                  .width('100%')
                  .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp) })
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
                        ? (this.currentPathResolution().level === 'warn' ? this.pal.warn : this.pal.fg)
                        : (this.currentPathResolution().isEmptyUrl ? this.pal.fg : this.pal.err))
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
                        ? (this.currentPathResolution().level === 'warn' ? this.pal.warn : this.pal.ok)
                        : (this.currentPathResolution().isEmptyUrl ? this.pal.accent : this.pal.err)])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.currentPathResolution().ok) {
                    Text('远端目录：' + this.currentPathResolution().displayDirUrl)
                      .id('webdav_path_preview_dir')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim)
                      .lineHeight(17)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')

                    Text('备份文件：' + this.currentPathResolution().normalizedFileName)
                      .id('webdav_path_preview_file')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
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
                        .fontColor(this.pal.accent)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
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
                        .fontColor(this.pal.accent)
                        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.accentSoft)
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
                .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                .border(Mat.cardBorder(this.hdsOn, this.pal))
                .shadow(Mat.cardShadow(this.hdsOn, this.pal))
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
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_wd_preview', n); })
              }

              SettingsGroupTitle({
                label: '密钥安全与云端同步',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_sync', 320)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_sync', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.cloud'),
                  title: '改动设置后自动上传备份',
                  subtitle: webDavAutoSyncSubtitle(this.cfg),
                  isOn: this.cfg.webDavAutoSync,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_sync', 360),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.webDavAutoSync = v; });
                    if (v) {
                      Toast.info(webDavAutoSyncEnableToast(PrefsStore.settings()));
                    } else {
                      Toast.ok('已关闭自动上传，仍可手动上传备份');
                    }
                  }
                })
                  .id('webdav_auto_sync_toggle')
                if (this.autoSyncStatus !== '') {
                  Text(this.autoSyncStatus)
                    .id('webdav_auto_sync_status')
                    .fontSize(11.5)
                    .fontColor(this.pal.dim)
                    .lineHeight(16)
                    .width('100%')
                    .padding({ left: 14, right: 14, bottom: 10 })
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_down_circle'),
                  title: '启动时自动拉取云端设置',
                  subtitle: isWebDavAutoSyncConfigReady(this.cfg)
                    ? '启动时静默应用较新的备份，保留本机连接信息和密钥。恢复密钥请手动拉取'
                    : '补全服务地址、用户名和应用密码后，启动时静默应用较新的备份',
                  isOn: this.pullOnStartup,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_wd_sync', 360),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.webDavPullOnStartup = v; });
                  }
                })
                  .id('webdav_startup_pull_toggle')
                SettingsDivider()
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
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(
                this.playerInfoBoxStyle,
                this.hdsOn,
                this.highlightAnchor === 'webdav_apikey' || this.highlightAnchor === 'webdav_autosync' ||
                  this.highlightAnchor === 'webdav_startup_pull',
                this.winWidthVp,
                this.pal
              ))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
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
                this.recordAnchor('webdav_autosync', n);
                this.recordAnchor('webdav_startup_pull', n);
              })

              SettingsGroupTitle({
                label: '重置与初始化',
                entered: this.entered,
                distanceVp: this.cardDist('g_wd_reset', 520)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_wd_reset', n); })
              Column() {
                Row() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_counterclockwise'),
                    title: '恢复默认设置',
                    subtitle: '一键将全部偏好还原为出厂默认（可选保留屏蔽规则与密钥，不退出账号）',
                    valueText: formatResetModifiedBadge(this.modifiedSettingsCount),
                    danger: true,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_wd_reset', 560),
                    onTap: () => {
                      this.resetSheetOpen = true;
                    }
                  })
                }
                .id('webdav_reset_defaults_row')
                .width('100%')
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_wd_reset', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_wd_reset')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_wd_reset', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_wd_reset', n); })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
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

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.jsonSheetOpen, this.jsonBackupSheet(), this.buildBottomSheetOpts(() => {
            this.jsonSheetOpen = false;
            this.jsonInitialDraft = '';
            this.jsonInitialFileName = '';
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.lanSyncSheetOpen, this.lanSyncSheet(), this.buildBottomSheetOpts(() => {
            this.lanSyncSheetOpen = false;
            void LanSettingsSyncService.stopHosting();
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.secretSheetOpen, this.secretConfirmSheet(), this.buildBottomSheetOpts(() => {
            this.secretSheetOpen = false;
            this.pendingWebDavBody = '';
            this.resetSecretSheetUi();
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.resetSheetOpen, this.resetDefaultsSheet(), this.buildBottomSheetOpts(() => {
            this.resetSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal.bg)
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
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
