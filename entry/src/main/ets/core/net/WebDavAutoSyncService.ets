import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { WebDavClient, WebDavResult } from './WebDavClient';
import {
  WEBDAV_AUTO_SYNC_DEBOUNCE_MS,
  WebDavAutoSyncDecision,
  decideWebDavAutoSync,
  decideWebDavAutoSyncForContentChange,
  isWebDavAutoSyncConfigReady,
  webDavTargetKey,
  webDavAutoSyncSkipStatus
} from './WebDavAutoSyncRules';

/**
 * WebDAV 冷启动拉取与设置改动自动上传服务：
 * - 监听 PrefsStore 设置与备份内容变更，防抖合并后异步上传最新常规备份包；
 * - 上传期间再次发生变更会排入下一轮，避免并发 PUT 与丢更新；
 * - 手动上传/云端恢复前可取消待执行队列，避免重复上行覆盖；
 * - API Key 加密备份需每次独立口令确认，不在此自动通道内静默上传。
 */
export class WebDavAutoSyncService {
  private static installed: boolean = false;
  private static lastSnapshot: AppSettings | null = null;
  private static debounceTimer: number = -1;
  private static uploading: boolean = false;
  private static pendingAfterUpload: boolean = false;
  private static statusText: string = '';
  private static startupPending: boolean = false;
  private static pullGeneration: number = 0;
  private static applyingPull: boolean = false;

  private static cloneSettings(src: AppSettings): AppSettings {
    try {
      return JSON.parse(JSON.stringify(src)) as AppSettings;
    } catch (_e) {
      return src;
    }
  }

  private static captureSnapshot(): void {
    WebDavAutoSyncService.lastSnapshot = WebDavAutoSyncService.cloneSettings(PrefsStore.settings());
  }

  static install(): void {
    WebDavAutoSyncService.installed = true;
    WebDavAutoSyncService.pullGeneration++;
    WebDavAutoSyncService.startupPending = PrefsStore.settings().webDavPullOnStartup;
    WebDavAutoSyncService.clearTimer();
    WebDavAutoSyncService.pendingAfterUpload = false;
    if (PrefsStore.settings().webDavAutoSync) {
      WebDavAutoSyncService.captureSnapshot();
    } else {
      WebDavAutoSyncService.lastSnapshot = null;
    }
    WebDavAutoSyncService.publishStatus('');
  }

  static cancelStartupPull(): void {
    WebDavAutoSyncService.startupPending = false;
    WebDavAutoSyncService.pullGeneration++;
  }

  /** 每次 Ability 创建只消费一次。窗口重建不重拉，本机编辑或手动同步优先于迟到的响应。 */
  static async pullOnStartup(): Promise<void> {
    if (!WebDavAutoSyncService.startupPending) {
      return;
    }
    WebDavAutoSyncService.startupPending = false;
    const generation: number = WebDavAutoSyncService.pullGeneration;
    try {
      const cfg: AppSettings = PrefsStore.settings();
      if (!cfg.webDavPullOnStartup || WebDavAutoSyncService.uploading || !isWebDavAutoSyncConfigReady(cfg)) {
        return;
      }
      const target: string = webDavTargetKey(cfg);
      const res: WebDavResult = await WebDavClient.downloadBackup(
        cfg.webDavUrl, cfg.webDavUser, cfg.webDavPass, cfg.webDavFileName, cfg.webDavRemoteDir
      );
      if (!res.ok || generation !== WebDavAutoSyncService.pullGeneration ||
        target !== webDavTargetKey(PrefsStore.settings())) {
        return;
      }
      // 仅在同步写入期间抑制设置与屏蔽词等变更回传，网络等待期间仍处理本机编辑。
      WebDavAutoSyncService.applyingPull = true;
      try {
        PrefsStore.importWebDavStartupBackup(res.body);
      } finally {
        WebDavAutoSyncService.applyingPull = false;
        if (PrefsStore.settings().webDavAutoSync) {
          WebDavAutoSyncService.captureSnapshot();
        }
      }
    } catch (_e) {
      // 离线或服务异常不打断启动，下次冷启动再尝试。
    }
  }

  private static clearTimer(): void {
    if (WebDavAutoSyncService.debounceTimer >= 0) {
      clearTimeout(WebDavAutoSyncService.debounceTimer);
      WebDavAutoSyncService.debounceTimer = -1;
    }
  }

  private static publishStatus(text: string): void {
    const clean: string = text.length > 140 ? text.substring(0, 140) : text;
    if (WebDavAutoSyncService.statusText === clean) {
      return;
    }
    WebDavAutoSyncService.statusText = clean;
    AppStorage.setOrCreate('webDavAutoSyncStatus', clean);
  }

  private static schedule(delayMs: number): void {
    const safeDelay: number = Number.isFinite(delayMs) && delayMs > 0
      ? Math.floor(delayMs)
      : WEBDAV_AUTO_SYNC_DEBOUNCE_MS;
    WebDavAutoSyncService.clearTimer();
    WebDavAutoSyncService.debounceTimer = setTimeout(() => {
      WebDavAutoSyncService.debounceTimer = -1;
      void WebDavAutoSyncService.flushPending();
    }, safeDelay);
    WebDavAutoSyncService.publishStatus('已检测到设置变更，等待自动上传云端备份');
  }

  private static handleDecision(decision: WebDavAutoSyncDecision): void {
    if (decision.trigger) {
      WebDavAutoSyncService.schedule(decision.delayMs);
      return;
    }
    if (decision.reason === 'disabled') {
      WebDavAutoSyncService.clearTimer();
      WebDavAutoSyncService.pendingAfterUpload = false;
      WebDavAutoSyncService.publishStatus('');
      return;
    }
    if (decision.reason === 'config_incomplete' || decision.reason === 'encrypted_keys_manual') {
      WebDavAutoSyncService.clearTimer();
      WebDavAutoSyncService.publishStatus(webDavAutoSyncSkipStatus(decision.reason));
    }
  }

  static onSettingsMutated(): void {
    if (WebDavAutoSyncService.applyingPull) {
      return;
    }
    WebDavAutoSyncService.cancelStartupPull();
    if (!WebDavAutoSyncService.installed) {
      WebDavAutoSyncService.install();
      return;
    }
    const next: AppSettings = PrefsStore.settings();
    if (!next.webDavAutoSync) {
      // 自动同步关闭时走零拷贝早退，避免设置滑杆等高频保存热路径额外序列化整份配置
      if (WebDavAutoSyncService.lastSnapshot !== null) {
        WebDavAutoSyncService.lastSnapshot = null;
        WebDavAutoSyncService.clearTimer();
        WebDavAutoSyncService.pendingAfterUpload = false;
        WebDavAutoSyncService.publishStatus('');
      }
      return;
    }
    const prev: AppSettings | null = WebDavAutoSyncService.lastSnapshot;
    if (prev === null) {
      WebDavAutoSyncService.lastSnapshot = WebDavAutoSyncService.cloneSettings(next);
      WebDavAutoSyncService.handleDecision(decideWebDavAutoSyncForContentChange(next));
      return;
    }
    WebDavAutoSyncService.lastSnapshot = WebDavAutoSyncService.cloneSettings(next);
    const decision: WebDavAutoSyncDecision = decideWebDavAutoSync(prev, next);
    WebDavAutoSyncService.handleDecision(decision);
  }

  static onBackupContentMutated(): void {
    if (!WebDavAutoSyncService.installed || WebDavAutoSyncService.applyingPull) {
      return;
    }
    WebDavAutoSyncService.cancelStartupPull();
    const decision: WebDavAutoSyncDecision = decideWebDavAutoSyncForContentChange(PrefsStore.settings());
    WebDavAutoSyncService.handleDecision(decision);
  }

  private static async flushPending(): Promise<void> {
    if (WebDavAutoSyncService.uploading) {
      WebDavAutoSyncService.pendingAfterUpload = true;
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const decision: WebDavAutoSyncDecision = decideWebDavAutoSyncForContentChange(cfg);
    if (!decision.trigger) {
      if (decision.reason === 'config_incomplete' || decision.reason === 'encrypted_keys_manual') {
        WebDavAutoSyncService.publishStatus(webDavAutoSyncSkipStatus(decision.reason));
      }
      return;
    }
    WebDavAutoSyncService.uploading = true;
    WebDavAutoSyncService.publishStatus('正在自动上传云端备份...');
    try {
      const target: string = webDavTargetKey(cfg);
      const payload: string = PrefsStore.exportCloudBackupJson(false);
      const res: WebDavResult = await WebDavClient.uploadBackup(
        cfg.webDavUrl,
        cfg.webDavUser,
        cfg.webDavPass,
        cfg.webDavFileName,
        payload,
        cfg.webDavRemoteDir
      );
      if (res.ok) {
        const latest: AppSettings = PrefsStore.settings();
        if (latest.webDavAutoSync && target === webDavTargetKey(latest)) {
          latest.webDavLastSyncAt = Date.now();
          PrefsStore.saveSettings(latest);
          WebDavAutoSyncService.publishStatus('已自动上传最新备份到云端');
        }
      } else {
        WebDavAutoSyncService.publishStatus('自动上传失败：' + res.message);
      }
    } catch (_e) {
      WebDavAutoSyncService.publishStatus('自动上传异常，请检查网络或 WebDAV 配置');
    }
    WebDavAutoSyncService.uploading = false;
    if (WebDavAutoSyncService.pendingAfterUpload) {
      WebDavAutoSyncService.pendingAfterUpload = false;
      const latestCfg: AppSettings = PrefsStore.settings();
      if (latestCfg.webDavAutoSync) {
        WebDavAutoSyncService.schedule(WEBDAV_AUTO_SYNC_DEBOUNCE_MS);
      }
    }
  }

  static cancelScheduled(): void {
    WebDavAutoSyncService.cancelStartupPull();
    WebDavAutoSyncService.clearTimer();
    WebDavAutoSyncService.pendingAfterUpload = false;
  }

  static setExternalStatus(text: string): void {
    WebDavAutoSyncService.publishStatus(text);
  }

  static getStatusText(): string {
    return WebDavAutoSyncService.statusText;
  }

  static isUploading(): boolean {
    return WebDavAutoSyncService.uploading;
  }
}
