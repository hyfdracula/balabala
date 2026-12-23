import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  BackupImportStrategy,
  BackupInspectResult,
  buildBackupExportFileName,
  formatBackupExportTimeLabel,
  hasAnyConfiguredApiKey,
  maskApiKeyPreview
} from '../../core/storage/PrefsBackupHelper';
import { AppSettings, CloudBackupImportResult, PrefsStore } from '../../core/storage/PrefsStore';
import {
  BackupFileReadResult,
  BackupFileSaveResult,
  SettingsBackupFileHelper
} from '../../core/storage/SettingsBackupFileHelper';

interface ExportBuildPayload {
  ok: boolean;
  payload: string;
  encrypted: boolean;
  fileName: string;
}

/**
 * 本地配置 JSON 备份与恢复半模态抽屉：
 * - 支持全量配置（balabala_backup_v1）与独立屏蔽规则（balabala_filter_rules_v1）双模式；
 * - 导出同时支持「保存为 .json 文件（DocumentViewPicker）」「系统分享文件（ShareKit）」与「一键复制到剪贴板」；
 * - 导入同时支持「从本地选择 .json 文件」与「粘贴 JSON 文本」，展示实时校验预览、版本兼容提示与冲突策略（智能合并 / 完全覆盖）；
 * - 完整兼容 AES-256-GCM 独立口令加密 API Key 备份与解密恢复，绝不含账号 Cookie 与 WebDAV 密码。
 */
@Component
export struct SettingsJsonBackupSheet {
  @Prop mode: string = 'full'; // 'full' | 'rules'
  @Prop initialDraft: string = '';
  @Prop initialFileName: string = '';
  @Prop cfg: AppSettings = PrefsStore.settings();
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  onSaveApiKeyToggle: (v: boolean) => void = () => {};
  onImported: () => void = () => {};
  onClose: () => void = () => {};

  @State private effectiveMode: string = 'full';
  @State private jsonDraft: string = '';
  @State private pickedFileName: string = '';
  @State private importStrategy: BackupImportStrategy = 'merge';
  @State private jsonIncludeApiKeys: boolean = false;
  @State private jsonPassDraft: string = '';
  @State private jsonPassConfirm: string = '';
  @State private jsonShowPass: boolean = false;
  @State private jsonDecryptNeedPass: boolean = false;
  @State private jsonDecryptPass: string = '';
  @State private jsonSecretError: string = '';
  @State private jsonWorking: boolean = false;
  @State private previewInspect: BackupInspectResult | null = null;
  private pageDisposed: boolean = false;

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.effectiveMode = this.mode === 'rules' ? 'rules' : 'full';
    this.jsonIncludeApiKeys = this.cfg.webDavBackupApiKeys;
    this.jsonDraft = this.initialDraft;
    this.pickedFileName = this.initialFileName;
    this.refreshPreview(this.jsonDraft);
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
  }

  private configuredApiKeySummary(): string {
    const parts: string[] = [];
    if (this.cfg.aiApiKey.trim() !== '') {
      parts.push('AI 总结（' + maskApiKeyPreview(this.cfg.aiApiKey) + '）');
    }
    if (this.cfg.asrApiKey.trim() !== '') {
      parts.push('语音转写（' + maskApiKeyPreview(this.cfg.asrApiKey) + '）');
    }
    if (this.cfg.qqShareAppKey.trim() !== '') {
      parts.push('QQ 互联 AppKey（' + maskApiKeyPreview(this.cfg.qqShareAppKey) + '）');
    }
    return parts.join('、');
  }

  private refreshPreview(raw: string): void {
    const clean: string = raw.trim();
    if (clean === '') {
      this.previewInspect = null;
      this.jsonDecryptNeedPass = false;
      return;
    }
    const inspect: BackupInspectResult = this.effectiveMode === 'rules'
      ? PrefsStore.inspectFilterRules(clean)
      : PrefsStore.inspectCloudBackup(clean);
    this.previewInspect = inspect;
    this.jsonDecryptNeedPass = this.effectiveMode === 'full' && inspect.valid && inspect.hasEncryptedSecrets;
  }

  private async buildExportPayload(): Promise<ExportBuildPayload> {
    if (this.effectiveMode === 'rules') {
      const raw: string = PrefsStore.exportFilterRulesJson();
      return {
        ok: true,
        payload: raw,
        encrypted: false,
        fileName: buildBackupExportFileName('rules', false)
      };
    }
    const wantEncryptedKeys: boolean = this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg);
    if (!wantEncryptedKeys) {
      const raw: string = PrefsStore.exportCloudBackupJson(false);
      this.jsonSecretError = '';
      return {
        ok: true,
        payload: raw,
        encrypted: false,
        fileName: buildBackupExportFileName('full', false)
      };
    }
    if (this.jsonPassDraft.length < 4) {
      this.jsonSecretError = '请设置至少 4 位加密口令后再导出';
      Haptics.warn();
      return { ok: false, payload: '', encrypted: false, fileName: '' };
    }
    if (this.jsonPassDraft !== this.jsonPassConfirm) {
      this.jsonSecretError = '两次输入的加密口令不一致，请重新核对';
      Haptics.warn();
      return { ok: false, payload: '', encrypted: false, fileName: '' };
    }
    this.jsonSecretError = '';
    try {
      const raw: string = await PrefsStore.exportCloudBackupJsonWithEncryptedSecrets(this.jsonPassDraft);
      if (this.pageDisposed) {
        return { ok: false, payload: '', encrypted: false, fileName: '' };
      }
      this.jsonPassDraft = '';
      this.jsonPassConfirm = '';
      return {
        ok: true,
        payload: raw,
        encrypted: true,
        fileName: buildBackupExportFileName('full', true)
      };
    } catch (e) {
      if (this.pageDisposed) {
        return { ok: false, payload: '', encrypted: false, fileName: '' };
      }
      this.jsonSecretError = '加密导出失败：' + (e instanceof Error ? e.message : '请重试');
      Haptics.warn();
      return { ok: false, payload: '', encrypted: false, fileName: '' };
    }
  }

  private async runExportToFile(): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    this.jsonWorking = true;
    const built = await this.buildExportPayload();
    if (this.pageDisposed) {
      return;
    }
    if (!built.ok) {
      this.jsonWorking = false;
      return;
    }
    this.jsonDraft = built.payload;
    this.pickedFileName = '';
    this.refreshPreview(built.payload);
    const res: BackupFileSaveResult = await SettingsBackupFileHelper.saveJsonFile(built.payload, built.fileName);
    if (this.pageDisposed) {
      return;
    }
    this.jsonWorking = false;
    if (res.cancelled) {
      return;
    }
    if (res.ok) {
      this.jsonSecretError = '';
      Haptics.success();
      Toast.ok(built.encrypted
        ? ('已加密导出配置 JSON 文件：' + res.fileName)
        : ('已导出 JSON 文件：' + res.fileName));
    } else {
      this.jsonSecretError = res.errorMsg !== '' ? res.errorMsg : '导出 JSON 文件失败';
      Haptics.warn();
      Toast.err(this.jsonSecretError);
    }
  }

  private async runShareJsonFile(): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    this.jsonWorking = true;
    const built = await this.buildExportPayload();
    if (this.pageDisposed) {
      return;
    }
    if (!built.ok) {
      this.jsonWorking = false;
      return;
    }
    this.jsonDraft = built.payload;
    this.pickedFileName = '';
    this.refreshPreview(built.payload);
    const desc: string = this.effectiveMode === 'rules'
      ? 'BalaBala 屏蔽与过滤规则 JSON 文件'
      : (built.encrypted ? 'BalaBala 全量配置备份 JSON（含加密 API Key）' : 'BalaBala 全量配置备份 JSON 文件');
    const res: BackupFileSaveResult = await SettingsBackupFileHelper.shareJsonFile(built.payload, built.fileName, desc);
    if (this.pageDisposed) {
      return;
    }
    this.jsonWorking = false;
    if (res.cancelled) {
      return;
    }
    if (res.ok) {
      this.jsonSecretError = '';
      Haptics.success();
    } else {
      this.jsonSecretError = res.errorMsg !== '' ? res.errorMsg : '系统分享暂不可用';
      Haptics.warn();
      Toast.err(this.jsonSecretError);
    }
  }

  private async runExportToClipboard(): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    this.jsonWorking = true;
    const built = await this.buildExportPayload();
    if (this.pageDisposed) {
      return;
    }
    this.jsonWorking = false;
    if (!built.ok) {
      return;
    }
    this.jsonDraft = built.payload;
    this.pickedFileName = '';
    this.refreshPreview(built.payload);
    Format.copyText(built.payload);
    Haptics.success();
    if (this.effectiveMode === 'rules') {
      Toast.ok('已复制屏蔽规则 JSON 到剪贴板');
    } else if (built.encrypted) {
      Toast.ok('已加密导出全量配置与 API Key 并复制到剪贴板');
    } else {
      Toast.ok(this.jsonIncludeApiKeys
        ? '已复制全量配置 JSON（当前未配置 API Key）'
        : '已复制全量配置 JSON 到剪贴板');
    }
  }

  private async runPickFileForImport(): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    this.jsonWorking = true;
    this.jsonSecretError = '';
    const res: BackupFileReadResult = await SettingsBackupFileHelper.pickAndReadJsonFile();
    if (this.pageDisposed) {
      return;
    }
    this.jsonWorking = false;
    if (res.cancelled) {
      return;
    }
    if (!res.ok) {
      this.jsonSecretError = res.errorMsg !== '' ? res.errorMsg : '读取 JSON 文件失败';
      Haptics.warn();
      Toast.err(this.jsonSecretError);
      return;
    }
    this.pickedFileName = res.fileName;
    this.jsonDraft = res.content;
    this.jsonDecryptPass = '';
    this.refreshPreview(res.content);
    if (this.previewInspect !== null && !this.previewInspect.valid) {
      this.jsonSecretError = this.previewInspect.errorMsg !== '' ? this.previewInspect.errorMsg : '所选文件不是有效的配置 JSON';
      Haptics.warn();
    } else {
      Haptics.tick();
      Toast.info('已载入文件：' + res.fileName + '，确认策略后点击下方导入');
    }
  }

  private async runJsonImport(skipEncryptedSecrets: boolean): Promise<void> {
    if (this.jsonWorking) {
      return;
    }
    if (this.effectiveMode === 'rules') {
      const inspectRules: BackupInspectResult = PrefsStore.inspectFilterRules(this.jsonDraft);
      if (!inspectRules.valid) {
        this.jsonSecretError = inspectRules.errorMsg !== '' ? inspectRules.errorMsg : 'JSON 格式无效，请检查内容';
        Haptics.warn();
        Toast.err(this.jsonSecretError);
        return;
      }
      const ok: boolean = PrefsStore.importFilterRulesJson(this.jsonDraft, this.importStrategy);
      if (ok) {
        Haptics.success();
        Toast.ok(this.importStrategy === 'merge' ? '已合并导入屏蔽规则并生效' : '已覆盖导入屏蔽规则并生效');
        this.onImported();
        this.onClose();
      } else {
        this.jsonSecretError = 'JSON 格式无效，请检查内容';
        Haptics.warn();
        Toast.err(this.jsonSecretError);
      }
      return;
    }

    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(this.jsonDraft);
    this.previewInspect = inspect;
    if (!inspect.valid) {
      this.jsonSecretError = inspect.errorMsg !== '' ? inspect.errorMsg : 'JSON 格式无效，请检查内容';
      Haptics.warn();
      Toast.err(this.jsonSecretError);
      return;
    }
    if (inspect.kind === 'filter_rules') {
      this.jsonSecretError = '该文件为「独立屏蔽规则」，请点上方切换按钮按规则导入以免影响其他设置';
      Haptics.warn();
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
      skipEncryptedSecrets,
      this.importStrategy
    );
    if (this.pageDisposed) {
      return;
    }
    this.jsonWorking = false;
    if (!res.ok) {
      if (res.needPassphrase) {
        this.jsonDecryptNeedPass = true;
      }
      this.jsonSecretError = res.errorMsg !== '' ? res.errorMsg : '导入失败，请检查内容';
      Haptics.warn();
      return;
    }
    Haptics.success();
    const strategyTag: string = this.importStrategy === 'merge' ? '已合并恢复' : '已覆盖恢复';
    const baseMsg: string = res.restoredApiKeys ? (strategyTag + '全部配置与 API Key') : (strategyTag + '全部配置并立即生效');
    Toast.ok(res.warningMsg !== undefined && res.warningMsg !== '' ? (baseMsg + '（' + res.warningMsg + '）') : baseMsg);
    this.onImported();
    this.onClose();
  }

  private previewTitleLabel(inspect: BackupInspectResult): string {
    if (inspect.kind === 'filter_rules') {
      return this.effectiveMode === 'full' ? '识别为独立屏蔽规则文件' : '已校验 · 独立屏蔽规则';
    }
    if (inspect.kind === 'legacy_settings') {
      return '已校验 · 旧版设置 JSON（兼容）';
    }
    return '已校验 · 全量配置备份 v' + String(inspect.schemaVersion > 0 ? inspect.schemaVersion : 1);
  }

  private previewStatsLine(inspect: BackupInspectResult): string {
    const parts: string[] = [];
    if (inspect.recognizedSettingCount > 0) {
      parts.push(this.effectiveMode === 'rules'
        ? ('识别 ' + String(inspect.recognizedSettingCount) + ' 组规则')
        : ('识别 ' + String(inspect.recognizedSettingCount) + ' 项设置'));
    }
    if (inspect.blockedMidCount > 0) {
      parts.push(String(inspect.blockedMidCount) + ' 位黑名单');
    }
    if (inspect.blockedKeywordCount > 0) {
      parts.push(String(inspect.blockedKeywordCount) + ' 条屏蔽词');
    }
    if (inspect.upRemarkCount > 0) {
      parts.push(String(inspect.upRemarkCount) + ' 条 UP 备注');
    }
    const tsLabel: string = formatBackupExportTimeLabel(inspect.exportedAt);
    if (tsLabel !== '') {
      parts.push('导出于 ' + tsLabel);
    }
    return parts.join(' · ');
  }

  build() {
    Column({ space: 12 }) {
      Text(this.effectiveMode === 'rules' ? '屏蔽与过滤规则 JSON 导入导出' : '全量配置 JSON 备份与恢复')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.fg)
        .width('100%')

      Scroll() {
        Column({ space: 11 }) {
          Text(this.effectiveMode === 'rules'
            ? '仅包含首页/动态/评论/弹幕屏蔽词、黑名单、白名单与 UP 备注，支持导出为 .json 文件、系统分享或剪贴板导入。'
            : '涵盖全部偏好设置、导航栏与播放布局、过滤规则、黑白名单与 UP 备注；始终不含账号 Cookie 与 WebDAV 密码（API Key 可按需开启加密备份）。')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .lineHeight(18)
            .width('100%')

          if (this.effectiveMode === 'full') {
            Column({ space: 8 }) {
              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text('同时加密备份 API Key')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text(hasAnyConfiguredApiKey(this.cfg)
                    ? ('将加密包含：' + this.configuredApiKeySummary())
                    : '当前尚未配置 AI / 语音转写 API Key')
                    .fontSize(11.5)
                    .fontColor(this.pal.dim2)
                    .lineHeight(16)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Toggle({ type: ToggleType.Switch, isOn: this.jsonIncludeApiKeys })
                  .id('json_sheet_encrypt_apikey_toggle')
                  .selectedColor(this.pal.accent)
                  .onChange((v: boolean) => {
                    this.jsonIncludeApiKeys = v;
                    this.jsonSecretError = '';
                    this.onSaveApiKeyToggle(v);
                  })
              }
              .width('100%')

              if (this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg) && !this.jsonDecryptNeedPass) {
                Text('安全提示：导出前需设置并二次确认加密口令（AES-256-GCM），含加密密钥的备份文件请妥善保存，切勿公开分享。')
                  .fontSize(11)
                  .fontColor(this.pal.accent)
                  .lineHeight(16)
                  .width('100%')

                Row({ space: 8 }) {
                  TextInput({ text: this.jsonPassDraft, placeholder: '设置加密口令（至少 4 位）' })
                    .layoutWeight(1)
                    .height(36)
                    .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(12)
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => {
                      this.jsonPassDraft = v;
                      if (this.jsonSecretError !== '') { this.jsonSecretError = ''; }
                    })
                  Text(this.jsonShowPass ? '隐藏' : '显示')
                    .fontSize(12)
                    .fontColor(this.pal.accent)
                    .onClick(() => { this.jsonShowPass = !this.jsonShowPass; })
                }
                .width('100%')

                TextInput({ text: this.jsonPassConfirm, placeholder: '再次输入口令二次确认' })
                  .width('100%')
                  .height(36)
                  .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
                  .showPasswordIcon(false)
                  .fontSize(12)
                  .fontColor(this.pal.fg)
                  .placeholderColor(this.pal.dim2)
                  .backgroundColor(this.pal.surface)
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
            .backgroundColor(this.pal.surface2)
          }

          // 导出操作组：文件保存 + 系统分享 + 剪贴板复制
          Row({ space: 8 }) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(15)
                .fontColor([this.pal.accentInk])
              Text(this.jsonWorking ? '处理中...' : '导出 JSON 文件')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accentInk)
                .maxLines(1)
            }
            .id('json_sheet_export_file_btn')
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { void this.runExportToFile(); })

            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                .fontSize(15)
                .fontColor([this.pal.accent])
              Text('分享 JSON 文件')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxLines(1)
            }
            .id('json_sheet_share_file_btn')
            .layoutWeight(1)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => { void this.runShareJsonFile(); })
          }
          .width('100%')

          Text(this.jsonWorking
            ? '处理中...'
            : (this.effectiveMode === 'full' && this.jsonIncludeApiKeys && hasAnyConfiguredApiKey(this.cfg)
              ? '确认加密导出并复制到剪贴板'
              : '一键导出并复制到剪贴板'))
            .id('json_sheet_export_clip_btn')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => { void this.runExportToClipboard(); })

          // 导入操作组：选择本地文件 + 冲突合并策略 + 校验预览 + 文本框
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(16)
              .fontColor([this.pal.accent])
            Text(this.pickedFileName !== ''
              ? ('已选文件：' + this.pickedFileName)
              : '从本地选择 .json 配置文件')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .wordBreak(WordBreak.BREAK_ALL)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(this.pickedFileName !== '' ? '重选' : '浏览')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
          }
          .id('json_sheet_pick_file_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.75, color: this.pal.line })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => { void this.runPickFileForImport(); })

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Text('冲突策略')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
              Row({ space: 6 }) {
                Text('智能合并（推荐）')
                  .id('json_sheet_strategy_merge')
                  .fontSize(12)
                  .fontWeight(this.importStrategy === 'merge' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.importStrategy === 'merge' ? this.pal.accentInk : this.pal.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.importStrategy === 'merge' ? this.pal.accent : this.pal.surface)
                  .onClick(() => {
                    Haptics.tick();
                    this.importStrategy = 'merge';
                  })
                Text('完全覆盖')
                  .id('json_sheet_strategy_overwrite')
                  .fontSize(12)
                  .fontWeight(this.importStrategy === 'overwrite' ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.importStrategy === 'overwrite' ? this.pal.accentInk : this.pal.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.importStrategy === 'overwrite' ? this.pal.accent : this.pal.surface)
                  .onClick(() => {
                    Haptics.tick();
                    this.importStrategy = 'overwrite';
                  })
              }
              .layoutWeight(1)
              .justifyContent(FlexAlign.End)
            }
            .id('json_sheet_strategy_row')
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(this.importStrategy === 'merge'
              ? '合并模式：屏蔽词、黑白名单与 UP 备注去重合并，旧备份未含字段保留本机当前值。'
              : '覆盖模式：完全以导入文件为准重置偏好，仍保护本机登录态与 WebDAV 密码。')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .lineHeight(16)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 11, right: 11, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)

          if (this.previewInspect !== null && this.previewInspect.valid) {
            Column({ space: 5 }) {
              Row({ space: 6 }) {
                SymbolGlyph(this.effectiveMode === 'full' && this.previewInspect.kind === 'filter_rules'
                  ? $r('sys.symbol.exclamationmark_triangle')
                  : $r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(14)
                  .fontColor([this.effectiveMode === 'full' && this.previewInspect.kind === 'filter_rules'
                    ? this.pal.warn
                    : this.pal.ok])
                Text(this.previewTitleLabel(this.previewInspect))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .layoutWeight(1)
              }
              .width('100%')

              if (this.previewStatsLine(this.previewInspect) !== '') {
                Text(this.previewStatsLine(this.previewInspect))
                  .fontSize(11.5)
                  .fontColor(this.pal.dim)
                  .lineHeight(16)
                  .width('100%')
              }

              if (this.previewInspect.hasEncryptedSecrets) {
                Text('包含 AES-256-GCM 加密 API Key（需输入导出时口令，也可跳过）')
                  .fontSize(11)
                  .fontColor(this.pal.accent)
                  .lineHeight(16)
                  .width('100%')
              }

              if (this.previewInspect.warningMsg !== '') {
                Text(this.previewInspect.warningMsg)
                  .fontSize(11)
                  .fontColor(this.pal.warn)
                  .lineHeight(16)
                  .width('100%')
              }

              if (this.effectiveMode === 'full' && this.previewInspect.kind === 'filter_rules') {
                Text('切换为「独立屏蔽规则」安全导入')
                  .id('json_sheet_switch_rules_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .onClick(() => {
                    Haptics.tick();
                    this.effectiveMode = 'rules';
                    this.jsonSecretError = '';
                    this.refreshPreview(this.jsonDraft);
                  })
              }
            }
            .id('json_sheet_preview_card')
            .width('100%')
            .padding({ left: 11, right: 11, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
          }

          TextArea({ text: this.jsonDraft, placeholder: '粘贴导出的 JSON 文本，或点击上方选择本地 .json 文件...' })
            .id('json_sheet_textarea')
            .width('100%')
            .height(92)
            .fontSize(11.5)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(this.pal.surface2)
            .borderRadius(Tokens.rMd)
            .onChange((v: string) => {
              this.jsonDraft = v;
              if (v.trim() === '') {
                this.pickedFileName = '';
              }
              this.jsonSecretError = '';
              this.refreshPreview(v);
            })

          if (this.effectiveMode === 'full' && this.jsonDecryptNeedPass) {
            Column({ space: 8 }) {
              Text('检测到此备份包含加密 API Key，请输入备份口令解密：')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .width('100%')
              Row({ space: 8 }) {
                TextInput({ text: this.jsonDecryptPass, placeholder: '输入导入备份的加密口令...' })
                  .layoutWeight(1)
                  .height(36)
                  .type(this.jsonShowPass ? InputType.Normal : InputType.Password)
                  .showPasswordIcon(false)
                  .fontSize(12)
                  .fontColor(this.pal.fg)
                  .placeholderColor(this.pal.dim2)
                  .backgroundColor(this.pal.surface)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => {
                    this.jsonDecryptPass = v;
                    if (this.jsonSecretError !== '') { this.jsonSecretError = ''; }
                  })
                Text(this.jsonShowPass ? '隐藏' : '显示')
                  .fontSize(12)
                  .fontColor(this.pal.accent)
                  .onClick(() => { this.jsonShowPass = !this.jsonShowPass; })
              }
              .width('100%')
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.accentSoft)
          }
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 440 })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      if (this.jsonSecretError !== '') {
        Text(this.jsonSecretError)
          .id('json_sheet_error_text')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.err)
          .lineHeight(17)
          .width('100%')
      }

      Text(this.effectiveMode === 'rules'
        ? (this.importStrategy === 'merge' ? '合并导入屏蔽规则并生效' : '覆盖导入屏蔽规则并生效')
        : (this.jsonDecryptNeedPass
          ? '解密并恢复全部配置（含 API Key）'
          : (this.importStrategy === 'merge' ? '导入并合并全量配置' : '导入并覆盖全量配置')))
        .id('json_sheet_import_confirm_btn')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.accent)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 10, bottom: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => { void this.runJsonImport(false); })

      if (this.effectiveMode === 'full' && this.jsonDecryptNeedPass) {
        Text('跳过 API Key，仅恢复其他配置')
          .id('json_sheet_skip_keys_btn')
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .onClick(() => { void this.runJsonImport(true); })
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 26 })
  }
}
