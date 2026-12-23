import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { scanBarcode, scanCore } from '@kit.ScanKit';
import { AppCtx } from '../../common/AppCtx';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  LanSyncPeer,
  LanSyncSessionMeta,
  ParsedLanSyncTarget,
  formatLanSyncCodeDisplay,
  formatLanSyncRemainingLabel,
  parseLanSyncInput
} from '../../core/net/LanSettingsSyncProtocol';
import {
  LanSettingsSyncService,
  LanSyncHostStartResult,
  LanSyncPullResult
} from '../../core/net/LanSettingsSyncService';
import {
  BackupImportStrategy,
  BackupInspectResult,
  formatBackupExportTimeLabel,
  hasAnyConfiguredApiKey,
  maskApiKeyPreview
} from '../../core/storage/PrefsBackupHelper';
import { AppSettings, CloudBackupImportResult, PrefsStore } from '../../core/storage/PrefsStore';

const LAN_SYNC_TABS: SegmentOption[] = [
  { id: 'send', label: '分享本机设置' },
  { id: 'receive', label: '接收设备设置' }
];

const SCAN_ERR_USER_CANCELLED: number = 1000500002;

/**
 * 局域网多设备设置同步半模态抽屉：
 * - 发送端：本机启动临时 HTTP 同步服务并展示二维码、局域网地址与 6 位配对码，同时发送不含配对码的同网发现信标，
 *   默认 5 分钟自动过期、5 次错码自动锁定，关闭弹窗立即销毁端口；
 * - 接收端：支持扫码一键直连（系统托管扫码零相机权限）、同 Wi-Fi 自动发现设备列表、手动输入/粘贴地址与配对码；
 * - 复用 PrefsStore 的校验预览、智能合并/完全覆盖策略与 AES-256-GCM 加密 API Key 体系，绝不传输账号 Cookie 与 WebDAV 密码。
 */
@Component
export struct SettingsLanSyncSheet {
  @Prop initialMode: string = 'send'; // 'send' | 'receive'
  @Prop cfg: AppSettings = PrefsStore.settings();
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink('accentRev') accentRev: number = 0;

  onSaveApiKeyToggle: (v: boolean) => void = () => {};
  onImported: () => void = () => {};
  onClose: () => void = () => {};

  @State private activeMode: string = 'send';
  @State private includeApiKeys: boolean = false;
  @State private passDraft: string = '';
  @State private passConfirm: string = '';
  @State private showPass: boolean = false;

  @State private hosting: boolean = false;
  @State private hostStarting: boolean = false;
  @State private hostUri: string = '';
  @State private hostIpPort: string = '';
  @State private hostCode: string = '';
  @State private hostDeviceName: string = '';
  @State private hostExpiresAt: number = 0;
  @State private hostRemainLabel: string = '05:00';
  @State private hostPullCount: number = 0;
  @State private hostLastRemoteIp: string = '';
  @State private hostLocked: boolean = false;
  @State private hostHasEncKeys: boolean = false;

  @State private scanningPeers: boolean = false;
  @State private discoveredPeers: LanSyncPeer[] = [];
  @State private peerAddrInput: string = '';
  @State private peerCodeInput: string = '';
  @State private pulling: boolean = false;
  @State private pulledJson: string = '';
  @State private pulledFromLabel: string = '';
  @State private pulledInspect: BackupInspectResult | null = null;
  @State private importStrategy: BackupImportStrategy = 'merge';
  @State private decryptPass: string = '';
  @State private importing: boolean = false;
  @State private errorMsg: string = '';

  private pageDisposed: boolean = false;
  private countdownTimer: number = -1;
  private discoverSeq: number = 0;
  private pullSeq: number = 0;
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('lan_sync_sheet');

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.activeMode = this.initialMode === 'receive' ? 'receive' : 'send';
    this.includeApiKeys = this.cfg.webDavBackupApiKeys;
    if (this.activeMode === 'receive') {
      void this.runDiscoverPeers(true);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    this.clearCountdownTimer();
    void LanSettingsSyncService.stopHosting();
  }

  private clearCountdownTimer(): void {
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
  }

  private startCountdownTimer(): void {
    this.clearCountdownTimer();
    this.updateRemainLabel();
    this.countdownTimer = setInterval(() => {
      if (this.pageDisposed || !this.hosting) {
        this.clearCountdownTimer();
        return;
      }
      this.updateRemainLabel();
    }, 1000);
  }

  private updateRemainLabel(): void {
    const rem: number = Math.max(0, this.hostExpiresAt - Date.now());
    this.hostRemainLabel = formatLanSyncRemainingLabel(rem);
    if (rem <= 0 && this.hosting) {
      this.hosting = false;
      this.clearCountdownTimer();
      this.errorMsg = '本次局域网分享已超时自动停止，如需继续请重新开启';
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
    if (this.cfg.qqShareAppKey.trim() !== '') {
      parts.push('QQ 互联 AppKey（' + maskApiKeyPreview(this.cfg.qqShareAppKey) + '）');
    }
    return parts.join('、');
  }

  private resetHostUi(): void {
    this.clearCountdownTimer();
    this.hosting = false;
    this.hostUri = '';
    this.hostIpPort = '';
    this.hostCode = '';
    this.hostDeviceName = '';
    this.hostExpiresAt = 0;
    this.hostRemainLabel = '05:00';
    this.hostPullCount = 0;
    this.hostLastRemoteIp = '';
    this.hostLocked = false;
    this.hostHasEncKeys = false;
  }

  private applyHostStartResult(res: LanSyncHostStartResult): void {
    const meta: LanSyncSessionMeta | null = res.meta;
    if (!res.ok || meta === null) {
      this.resetHostUi();
      this.errorMsg = res.errorMsg !== '' ? res.errorMsg : '开启局域网分享失败';
      Haptics.warn();
      return;
    }
    this.errorMsg = '';
    this.hosting = true;
    this.hostUri = res.syncUri;
    this.hostIpPort = meta.ip + ':' + String(meta.port);
    this.hostCode = meta.code;
    this.hostDeviceName = meta.deviceName;
    this.hostExpiresAt = meta.expiresAt;
    this.hostHasEncKeys = meta.hasEncryptedSecrets;
    this.hostLocked = false;
    this.startCountdownTimer();
  }

  private async runStartHosting(): Promise<void> {
    if (this.hostStarting) {
      return;
    }
    this.errorMsg = '';
    const wantEncryptedKeys: boolean = this.includeApiKeys && hasAnyConfiguredApiKey(this.cfg);
    if (wantEncryptedKeys) {
      if (this.passDraft.length < 4) {
        this.errorMsg = '请先设置至少 4 位 API Key 加密口令';
        Haptics.warn();
        return;
      }
      if (this.passDraft !== this.passConfirm) {
        this.errorMsg = '两次输入的加密口令不一致，请重新核对';
        Haptics.warn();
        return;
      }
    }

    this.hostStarting = true;
    let payload: string = '';
    let hasEnc: boolean = false;
    try {
      if (wantEncryptedKeys) {
        payload = await PrefsStore.exportCloudBackupJsonWithEncryptedSecrets(this.passDraft);
        if (this.pageDisposed) {
          return;
        }
        hasEnc = true;
        this.passDraft = '';
        this.passConfirm = '';
      } else {
        payload = PrefsStore.exportCloudBackupJson(false);
      }
    } catch (e) {
      if (this.pageDisposed) {
        return;
      }
      this.hostStarting = false;
      this.errorMsg = '打包本机配置失败：' + (e instanceof Error ? e.message : '请重试');
      Haptics.warn();
      return;
    }

    const settingCount: number = PrefsStore.knownSettingKeys().length;
    const startRes: LanSyncHostStartResult = await LanSettingsSyncService.startHosting(
      payload,
      hasEnc,
      settingCount,
      {
        onClientPulled: (pullCount: number, remoteIp: string) => {
          if (this.pageDisposed) {
            return;
          }
          this.hostPullCount = pullCount;
          this.hostLastRemoteIp = remoteIp;
          Haptics.success();
          Toast.ok('已将配置发送至局域网设备' + (remoteIp !== '' ? ('（' + remoteIp + '）') : ''));
        },
        onLockedOut: () => {
          if (this.pageDisposed) {
            return;
          }
          this.hostLocked = true;
          this.errorMsg = '检测到连续多次错码尝试，本次分享已自动锁定，可点击「刷新配对码」重新放行';
          Haptics.warn();
        },
        onExpired: () => {
          if (this.pageDisposed) {
            return;
          }
          this.resetHostUi();
          this.errorMsg = '本次局域网分享已超过 5 分钟有效期并自动关闭';
        }
      }
    );
    if (this.pageDisposed) {
      void LanSettingsSyncService.stopHosting();
      return;
    }
    this.hostStarting = false;
    this.hostPullCount = 0;
    this.hostLastRemoteIp = '';
    this.applyHostStartResult(startRes);
    if (startRes.ok) {
      Haptics.success();
    }
  }

  private runRefreshCode(): void {
    const res: LanSyncHostStartResult = LanSettingsSyncService.refreshHostPairingCode();
    if (!res.ok) {
      this.errorMsg = res.errorMsg;
      Haptics.warn();
      return;
    }
    this.applyHostStartResult(res);
    Haptics.tick();
    Toast.ok('已刷新 6 位配对码并重置 5 分钟有效期');
  }

  private async runStopHosting(): Promise<void> {
    this.resetHostUi();
    await LanSettingsSyncService.stopHosting();
    if (this.pageDisposed) {
      return;
    }
    Haptics.tick();
    Toast.info('已停止局域网分享并释放端口');
  }

  private switchMode(nextMode: string): void {
    if (nextMode === this.activeMode) {
      return;
    }
    this.errorMsg = '';
    if (this.activeMode === 'send' && this.hosting) {
      this.resetHostUi();
      void LanSettingsSyncService.stopHosting();
    }
    this.activeMode = nextMode;
    if (nextMode === 'receive' && this.discoveredPeers.length === 0) {
      void this.runDiscoverPeers(true);
    }
  }

  private async runDiscoverPeers(silent: boolean): Promise<void> {
    if (this.scanningPeers) {
      return;
    }
    const seq: number = ++this.discoverSeq;
    this.scanningPeers = true;
    if (!silent) {
      this.errorMsg = '';
    }
    const peers: LanSyncPeer[] = await LanSettingsSyncService.discoverPeers(2200, (liveList: LanSyncPeer[]) => {
      if (this.pageDisposed || seq !== this.discoverSeq) {
        return;
      }
      this.discoveredPeers = liveList.slice();
    });
    if (this.pageDisposed || seq !== this.discoverSeq) {
      return;
    }
    this.scanningPeers = false;
    this.discoveredPeers = peers.slice();
    if (!silent) {
      if (peers.length > 0) {
        Haptics.success();
        Toast.ok('发现 ' + String(peers.length) + ' 台局域网分享设备');
      } else {
        Haptics.tick();
        Toast.info('暂未搜到同网分享设备，可使用扫码或手动输入地址');
      }
    }
  }

  private async runScanQr(): Promise<void> {
    if (this.pulling || this.importing) {
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.errorMsg = '应用上下文未就绪，请改用搜索同网设备或手动输入地址';
      return;
    }
    if (!canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.errorMsg = '当前设备不支持系统扫码，请点击「搜索同网设备」或手动输入地址与配对码';
      Haptics.warn();
      return;
    }
    this.errorMsg = '';
    try {
      const scanRes: scanBarcode.ScanResult = await scanBarcode.startScanForResult(ctx, {
        scanTypes: [scanCore.ScanType.QR_CODE],
        enableMultiMode: false,
        enableAlbum: true
      });
      if (this.pageDisposed) {
        return;
      }
      const scannedText: string = typeof scanRes.originalValue === 'string' ? scanRes.originalValue.trim() : '';
      if (scannedText === '') {
        this.errorMsg = '未识别到二维码内容，请重新扫描';
        Haptics.warn();
        return;
      }
      const parsed: ParsedLanSyncTarget = parseLanSyncInput(scannedText, '');
      if (!parsed.ok) {
        this.errorMsg = parsed.errorMsg !== '' ? parsed.errorMsg : '扫描到的二维码不是 BalaBala 局域网同步码';
        Haptics.warn();
        return;
      }
      this.peerAddrInput = parsed.host + ':' + String(parsed.port);
      this.peerCodeInput = parsed.code;
      Haptics.tick();
      await this.runPullFromTarget(parsed);
    } catch (e) {
      if (this.pageDisposed) {
        return;
      }
      const be: BusinessError = e as BusinessError;
      if (be !== null && be !== undefined && be.code === SCAN_ERR_USER_CANCELLED) {
        return;
      }
      this.errorMsg = '当前设备暂不支持系统扫码，请点击「搜索同网设备」或手动输入地址与配对码';
      Haptics.warn();
    }
  }

  private async runPullFromInputs(): Promise<void> {
    if (this.pulling || this.importing) {
      return;
    }
    this.errorMsg = '';
    const parsed: ParsedLanSyncTarget = parseLanSyncInput(this.peerAddrInput, this.peerCodeInput);
    if (!parsed.ok) {
      this.errorMsg = parsed.errorMsg;
      Haptics.warn();
      return;
    }
    await this.runPullFromTarget(parsed);
  }

  private async runPullFromTarget(target: ParsedLanSyncTarget): Promise<void> {
    const seq: number = ++this.pullSeq;
    this.pulling = true;
    this.errorMsg = '';
    const pullRes: LanSyncPullResult = await LanSettingsSyncService.pullConfigFromPeer(
      target.host,
      target.port,
      target.code
    );
    if (this.pageDisposed || seq !== this.pullSeq) {
      return;
    }
    this.pulling = false;
    if (!pullRes.ok) {
      this.errorMsg = pullRes.errorMsg !== '' ? pullRes.errorMsg : '拉取配置失败';
      Haptics.warn();
      return;
    }
    const inspect: BackupInspectResult = PrefsStore.inspectCloudBackup(pullRes.payloadJson);
    if (!inspect.valid || inspect.kind === 'filter_rules') {
      this.errorMsg = inspect.errorMsg !== '' ? inspect.errorMsg : '接收到的配置格式无效，已中止导入';
      Haptics.warn();
      return;
    }
    this.pulledJson = pullRes.payloadJson;
    this.pulledInspect = inspect;
    this.pulledFromLabel = target.deviceName !== ''
      ? (target.deviceName + '（' + target.host + '）')
      : (target.host + ':' + String(target.port));
    this.decryptPass = '';
    Haptics.success();
    Toast.ok('已拉取局域网配置，确认策略后点击下方导入');
  }

  private async runConfirmImport(skipEncryptedSecrets: boolean): Promise<void> {
    if (this.importing || this.pulledJson === '' || this.pulledInspect === null) {
      return;
    }
    if (this.pulledInspect.hasEncryptedSecrets && !skipEncryptedSecrets && this.decryptPass === '') {
      this.errorMsg = '该配置包含加密 API Key，请输入发送端设置的口令，或点击跳过密钥恢复';
      Haptics.tick();
      return;
    }
    this.errorMsg = '';
    this.importing = true;
    const res: CloudBackupImportResult = await PrefsStore.importCloudBackupJson(
      this.pulledJson,
      skipEncryptedSecrets ? '' : this.decryptPass,
      skipEncryptedSecrets,
      this.importStrategy
    );
    if (this.pageDisposed) {
      return;
    }
    this.importing = false;
    if (!res.ok) {
      this.errorMsg = res.errorMsg !== '' ? res.errorMsg : '导入配置失败，请重试';
      Haptics.warn();
      return;
    }
    Haptics.success();
    const strategyTag: string = this.importStrategy === 'merge' ? '已合并同步' : '已覆盖同步';
    const baseMsg: string = res.restoredApiKeys
      ? (strategyTag + '局域网配置与 API Key')
      : (strategyTag + '局域网全部配置并立即生效');
    Toast.ok(res.warningMsg !== undefined && res.warningMsg !== '' ? (baseMsg + '（' + res.warningMsg + '）') : baseMsg);
    this.onImported();
    this.onClose();
  }

  private previewStatsLine(inspect: BackupInspectResult): string {
    const parts: string[] = [];
    if (inspect.recognizedSettingCount > 0) {
      parts.push('识别 ' + String(inspect.recognizedSettingCount) + ' 项设置');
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
      parts.push('打包于 ' + tsLabel);
    }
    return parts.join(' · ');
  }

  private sheetScrollMaxHeightVp(): number {
    const h: number = Number.isFinite(this.winHeightVp) && this.winHeightVp > 0 ? this.winHeightVp : 844;
    return Math.min(500, Math.max(210, Math.round(h * 0.56)));
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
          .fontSize(20)
          .fontColor([this.pal.accent])
        Text('局域网多设备同步')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      SlidingSegment({
        options: LAN_SYNC_TABS,
        selected: this.activeMode,
        compact: true,
        onSelect: (id: string) => {
          this.switchMode(id);
        }
      })
        .id('lan_sync_mode_segment')
        .width('100%')

      Scroll() {
        Column({ space: 11 }) {
          if (this.activeMode === 'send') {
            Text('同一 Wi-Fi 下无需配置网盘，另一台设备打开 BalaBala 扫码、自动发现或输入地址与 6 位配对码即可同步全部设置。')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .lineHeight(18)
              .width('100%')

            if (!this.hosting) {
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text('同时加密包含 API Key')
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

                  Toggle({ type: ToggleType.Switch, isOn: this.includeApiKeys })
                    .id('lan_sync_encrypt_apikey_toggle')
                    .selectedColor(this.pal.accent)
                    .onChange((v: boolean) => {
                      this.includeApiKeys = v;
                      this.errorMsg = '';
                      this.onSaveApiKeyToggle(v);
                    })
                }
                .width('100%')

                if (this.includeApiKeys && hasAnyConfiguredApiKey(this.cfg)) {
                  Text('安全提示：将使用 AES-256-GCM 独立口令加密 API Key，接收端导入时需输入该口令。')
                    .fontSize(11)
                    .fontColor(this.pal.accent)
                    .lineHeight(16)
                    .width('100%')

                  Row({ space: 8 }) {
                    TextInput({ text: this.passDraft, placeholder: '设置加密口令（至少 4 位）' })
                      .layoutWeight(1)
                      .height(36)
                      .type(this.showPass ? InputType.Normal : InputType.Password)
                      .showPasswordIcon(false)
                      .fontSize(12)
                      .fontColor(this.pal.fg)
                      .placeholderColor(this.pal.dim2)
                      .backgroundColor(this.pal.surface)
                      .borderRadius(10)
                      .padding({ left: 10, right: 10 })
                      .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true); })
                      .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
                      .onChange((v: string) => {
                        this.passDraft = v;
                        if (this.errorMsg !== '') { this.errorMsg = ''; }
                      })
                    Text(this.showPass ? '隐藏' : '显示')
                      .fontSize(12)
                      .fontColor(this.pal.accent)
                      .onClick(() => { this.showPass = !this.showPass; })
                  }
                  .width('100%')

                  TextInput({ text: this.passConfirm, placeholder: '再次输入口令确认' })
                    .width('100%')
                    .height(36)
                    .type(this.showPass ? InputType.Normal : InputType.Password)
                    .showPasswordIcon(false)
                    .fontSize(12)
                    .fontColor(this.pal.fg)
                    .placeholderColor(this.pal.dim2)
                    .backgroundColor(this.pal.surface)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true); })
                    .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
                    .onChange((v: string) => {
                      this.passConfirm = v;
                      if (this.errorMsg !== '') { this.errorMsg = ''; }
                    })
                }
              }
              .width('100%')
              .padding(11)
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)

              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.wifi'))
                  .fontSize(16)
                  .fontColor([this.pal.accentInk])
                Text(this.hostStarting ? '正在启动局域网分享...' : '开启局域网分享（本机作为发送端）')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
              }
              .id('lan_sync_start_host_btn')
              .width('100%')
              .height(44)
              .justifyContent(FlexAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => { void this.runStartHosting(); })
            } else {
              Column({ space: 8 }) {
                Column() {
                  QRCode(this.hostUri)
                    .width(152)
                    .height(152)
                    .color('#18191C')
                    .backgroundColor('#FFFFFF')
                }
                .id('lan_sync_qr_card')
                .padding(10)
                .borderRadius(Tokens.rMd)
                .backgroundColor('#FFFFFF')

                Text('另一台设备扫码可一步直连，或手动输入以下配对码')
                  .fontSize(11.5)
                  .fontColor(this.pal.dim)
                  .textAlign(TextAlign.Center)

                Column({ space: 3 }) {
                  Text('6 位安全配对码')
                    .fontSize(11)
                    .fontColor(this.pal.dim2)
                  Text(formatLanSyncCodeDisplay(this.hostCode))
                    .id('lan_sync_code_display')
                    .fontSize(24)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.hostLocked ? this.pal.err : this.pal.accent)
                    .letterSpacing(3)
                }
                .width('100%')
                .padding({ top: 8, bottom: 8, left: 12, right: 12 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.accentSoft)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.wifi'))
                      .fontSize(14)
                      .fontColor([this.pal.ok])
                    Text(this.hostDeviceName + ' · ' + this.hostIpPort)
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                      .wordBreak(WordBreak.BREAK_ALL)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                  }
                  .width('100%')

                  Text(
                    '有效剩余 ' + this.hostRemainLabel +
                    (this.hostPullCount > 0
                      ? (' · 已发送给 ' + String(this.hostPullCount) + ' 台设备' + (this.hostLastRemoteIp !== '' ? ('（最近 ' + this.hostLastRemoteIp + '）') : ''))
                      : ' · 等待接收端连接') +
                    (this.hostHasEncKeys ? ' · 含加密 API Key' : '')
                  )
                    .fontSize(11.5)
                    .fontColor(this.pal.dim)
                    .lineHeight(16)
                    .width('100%')
                }
                .width('100%')
                .padding({ left: 11, right: 11, top: 9, bottom: 9 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.surface2)

                Row({ space: 8 }) {
                  Text('复制地址与口令')
                    .id('lan_sync_copy_uri_btn')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .padding({ top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      if (Format.copyText(this.hostUri)) {
                        Haptics.success();
                        Toast.ok('已复制同步链接，粘贴到接收端即可自动识别');
                      }
                    })

                  Text('刷新配对码')
                    .id('lan_sync_refresh_code_btn')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .padding({ top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.surface2)
                    .border({ width: 0.75, color: this.pal.line })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => { this.runRefreshCode(); })
                }
                .width('100%')

                Text('停止局域网分享')
                  .id('lan_sync_stop_host_btn')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => { void this.runStopHosting(); })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Center)
            }

            Text('隐私保护：仅在当前局域网内明文同步常规偏好，绝不包含 B 站登录 Cookie 与 WebDAV 密码；离开此弹窗立即关闭监听端口。')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .lineHeight(16)
              .width('100%')
          } else {
            // 接收端模式
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.camera'))
                  .fontSize(15)
                  .fontColor([this.pal.accentInk])
                Text('扫码一键直连')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .maxLines(1)
              }
              .id('lan_sync_scan_btn')
              .layoutWeight(1)
              .height(40)
              .justifyContent(FlexAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { void this.runScanQr(); })

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.dot_radiowaves_left_and_right'))
                  .fontSize(15)
                  .fontColor([this.pal.accent])
                Text(this.scanningPeers ? '搜索中...' : '搜索同网设备')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .maxLines(1)
              }
              .id('lan_sync_discover_btn')
              .layoutWeight(1)
              .height(40)
              .justifyContent(FlexAlign.Center)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => { void this.runDiscoverPeers(false); })
            }
            .width('100%')

            if (this.discoveredPeers.length > 0) {
              Column({ space: 6 }) {
                Text('发现同 Wi-Fi 分享设备（点选自动填入地址）')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.dim)
                  .width('100%')

                ForEach(this.discoveredPeers, (peer: LanSyncPeer) => {
                  Row({ space: 8 }) {
                    SymbolGlyph($r('sys.symbol.wifi'))
                      .fontSize(16)
                      .fontColor([this.pal.ok])
                    Column({ space: 2 }) {
                      Text(peer.deviceName)
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.fg)
                        .maxLines(1)
                      Text(peer.ip + ':' + String(peer.port) +
                        (peer.settingCount > 0 ? (' · ' + String(peer.settingCount) + ' 项配置') : '') +
                        (peer.hasEncryptedSecrets ? ' · 含加密密钥' : ''))
                        .fontSize(11)
                        .fontColor(this.pal.dim2)
                        .maxLines(1)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text('选择')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                  }
                  .width('100%')
                  .padding({ left: 11, right: 11, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pal.surface2)
                  .border({ width: 0.75, color: this.pal.line })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tick();
                    this.peerAddrInput = peer.ip + ':' + String(peer.port);
                    this.errorMsg = '';
                    Toast.info('已填入 ' + peer.deviceName + '，请输入对方屏幕的 6 位配对码');
                  })
                }, (peer: LanSyncPeer) => peer.sessionId)
              }
              .id('lan_sync_peers_list')
              .width('100%')
            }

            Column({ space: 8 }) {
              Text('手动输入或粘贴同步链接')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .width('100%')

              TextInput({
                text: this.peerAddrInput,
                placeholder: '地址如 192.168.1.10:51234，或粘贴同步链接'
              })
                .id('lan_sync_addr_input')
                .width('100%')
                .height(38)
                .fontSize(12.5)
                .fontColor(this.pal.fg)
                .placeholderColor(this.pal.dim2)
                .backgroundColor(this.pal.surface)
                .borderRadius(10)
                .padding({ left: 10, right: 10 })
                .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true); })
                .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
                .onChange((v: string) => {
                  this.peerAddrInput = v;
                  if (this.errorMsg !== '') { this.errorMsg = ''; }
                })

              Row({ space: 8 }) {
                TextInput({
                  text: this.peerCodeInput,
                  placeholder: '6 位配对码（粘贴完整链接可留空）'
                })
                  .id('lan_sync_code_input')
                  .layoutWeight(1)
                  .height(38)
                  .type(InputType.Number)
                  .maxLength(8)
                  .fontSize(12.5)
                  .fontColor(this.pal.fg)
                  .placeholderColor(this.pal.dim2)
                  .backgroundColor(this.pal.surface)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true); })
                  .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
                  .onChange((v: string) => {
                    this.peerCodeInput = v;
                    if (this.errorMsg !== '') { this.errorMsg = ''; }
                  })

                Text(this.pulling ? '拉取中...' : '拉取预览')
                  .id('lan_sync_pull_btn')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { void this.runPullFromInputs(); })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)

            if (this.pulledInspect !== null && this.pulledInspect.valid) {
              Column({ space: 8 }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                    .fontSize(15)
                    .fontColor([this.pal.ok])
                  Text('已收到来自 ' + this.pulledFromLabel + ' 的配置')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                }
                .width('100%')

                if (this.previewStatsLine(this.pulledInspect) !== '') {
                  Text(this.previewStatsLine(this.pulledInspect))
                    .fontSize(11.5)
                    .fontColor(this.pal.dim)
                    .lineHeight(16)
                    .width('100%')
                }

                if (this.pulledInspect.warningMsg !== '') {
                  Text(this.pulledInspect.warningMsg)
                    .fontSize(11)
                    .fontColor(this.pal.warn)
                    .lineHeight(16)
                    .width('100%')
                }

                Row({ space: 8 }) {
                  Text('冲突策略')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                  Row({ space: 6 }) {
                    Text('智能合并（推荐）')
                      .id('lan_sync_strategy_merge')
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
                      .id('lan_sync_strategy_overwrite')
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
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.pulledInspect.hasEncryptedSecrets) {
                  Column({ space: 6 }) {
                    Text('包含加密保护的 API Key，请输入发送端设置的口令：')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .width('100%')
                    Row({ space: 8 }) {
                      TextInput({ text: this.decryptPass, placeholder: '输入 API Key 加密口令...' })
                        .layoutWeight(1)
                        .height(36)
                        .type(this.showPass ? InputType.Normal : InputType.Password)
                        .showPasswordIcon(false)
                        .fontSize(12)
                        .fontColor(this.pal.fg)
                        .placeholderColor(this.pal.dim2)
                        .backgroundColor(this.pal.surface)
                        .borderRadius(10)
                        .padding({ left: 10, right: 10 })
                        .onFocus(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true); })
                        .onBlur(() => { KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false); })
                        .onChange((v: string) => {
                          this.decryptPass = v;
                          if (this.errorMsg !== '') { this.errorMsg = ''; }
                        })
                      Text(this.showPass ? '隐藏' : '显示')
                        .fontSize(12)
                        .fontColor(this.pal.accent)
                        .onClick(() => { this.showPass = !this.showPass; })
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(9)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pal.accentSoft)
                }
              }
              .id('lan_sync_preview_card')
              .width('100%')
              .padding(11)
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)
            }
          }
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: this.sheetScrollMaxHeightVp() })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      if (this.errorMsg !== '') {
        Text(this.errorMsg)
          .id('lan_sync_error_text')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.err)
          .lineHeight(17)
          .width('100%')
      }

      if (this.activeMode === 'receive' && this.pulledInspect !== null && this.pulledInspect.valid) {
        Text(this.importing
          ? '正在导入配置...'
          : (this.pulledInspect.hasEncryptedSecrets
            ? '解密并导入全部配置（含 API Key）'
            : (this.importStrategy === 'merge' ? '确认合并导入局域网配置' : '确认覆盖导入局域网配置')))
          .id('lan_sync_import_confirm_btn')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => { void this.runConfirmImport(false); })

        if (this.pulledInspect.hasEncryptedSecrets) {
          Text('跳过 API Key，仅导入其他配置')
            .id('lan_sync_skip_keys_btn')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim)
            .textAlign(TextAlign.Center)
            .width('100%')
            .padding({ top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .onClick(() => { void this.runConfirmImport(true); })
        }
      }
    }
    .id('lan_sync_sheet_root')
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 26 })
  }
}
