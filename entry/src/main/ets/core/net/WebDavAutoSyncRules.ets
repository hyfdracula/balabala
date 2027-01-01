import { AppSettings } from '../storage/PrefsStore';
import { WebDavPathResolution, resolveWebDavPath } from './WebDavPathHelper';

/**
 * WebDAV 设置改动自动上传纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 仅在用户显式开启 `webDavAutoSync`、配置完整且无需独立口令加密 API Key 时触发；
 * - WebDAV 传输配置本身（地址/目录/账号/密码/文件名/同步时间/自动同步开关/API Key 开关）改动不直接触发上传，
 *   避免输入过程中反复上传；但首次开启自动同步或配置由未完成变为就绪时触发一次初始上传；
 * - 其余任意偏好设置或备份内容（屏蔽规则/黑名单/UP 备注等）改动会合并防抖后自动上传。
 */
export const WEBDAV_AUTO_SYNC_DEBOUNCE_MS: number = 4000;

export type WebDavAutoSyncSkipReason = 'disabled' | 'config_incomplete' | 'encrypted_keys_manual';

export type WebDavAutoSyncReason =
  'disabled' | 'config_incomplete' | 'encrypted_keys_manual' |
  'enabled' | 'config_ready' | 'resumed' | 'settings_changed' | 'content_changed' |
  'infra_only' | 'no_change';

export interface WebDavAutoSyncDecision {
  trigger: boolean;
  reason: WebDavAutoSyncReason;
  delayMs: number;
  changedKeys: string[];
}

const WEBDAV_INFRA_KEYS: Set<string> = new Set<string>([
  'webDavUrl',
  'webDavRemoteDir',
  'webDavUser',
  'webDavPass',
  'webDavFileName',
  'webDavLastSyncAt',
  'webDavBackupApiKeys',
  'webDavAutoSync',
  'webDavPullOnStartup'
]);

/** 同步时间只属于当前账号的目标文件，密码更新不改变文件身份。 */
export function webDavTargetKey(cfg: AppSettings): string {
  return JSON.stringify([cfg.webDavUrl, cfg.webDavRemoteDir, cfg.webDavUser, cfg.webDavFileName]);
}

function makeDecision(
  trigger: boolean,
  reason: WebDavAutoSyncReason,
  changedKeys: string[] = []
): WebDavAutoSyncDecision {
  return {
    trigger: trigger,
    reason: reason,
    delayMs: WEBDAV_AUTO_SYNC_DEBOUNCE_MS,
    changedKeys: changedKeys
  };
}

function valuesEqual(a: Object | undefined | null, b: Object | undefined | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === undefined || a === null || b === undefined || b === null) {
    return false;
  }
  if (typeof a !== 'object' || typeof b !== 'object') {
    return false;
  }
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch (_e) {
    return false;
  }
}

export function collectChangedSettingKeys(prev: AppSettings, next: AppSettings): string[] {
  const prevRec: Record<string, Object> = prev as Object as Record<string, Object>;
  const nextRec: Record<string, Object> = next as Object as Record<string, Object>;
  const keys: string[] = Object.keys(nextRec);
  const out: string[] = [];
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (!valuesEqual(prevRec[k], nextRec[k])) {
      out.push(k);
    }
  }
  return out;
}

export function isWebDavAutoSyncConfigReady(cfg: AppSettings): boolean {
  if (cfg === null || cfg === undefined) {
    return false;
  }
  if (cfg.webDavUrl.trim() === '' || cfg.webDavUser.trim() === '' || cfg.webDavPass.trim() === '') {
    return false;
  }
  const resolved: WebDavPathResolution = resolveWebDavPath(
    cfg.webDavUrl,
    cfg.webDavRemoteDir,
    cfg.webDavFileName
  );
  return resolved.ok && !resolved.isJianguoyunRootRisk;
}

export function requiresManualEncryptedBackup(cfg: AppSettings): boolean {
  return cfg.webDavBackupApiKeys &&
    (cfg.aiApiKey.trim() !== '' || cfg.asrApiKey.trim() !== '');
}

export function resolveWebDavAutoSyncBlocker(cfg: AppSettings): string {
  if (!cfg.webDavAutoSync) {
    return 'disabled';
  }
  if (!isWebDavAutoSyncConfigReady(cfg)) {
    return 'config_incomplete';
  }
  if (requiresManualEncryptedBackup(cfg)) {
    return 'encrypted_keys_manual';
  }
  return '';
}

export function decideWebDavAutoSync(prev: AppSettings | null, next: AppSettings): WebDavAutoSyncDecision {
  const changedKeys: string[] = prev === null ? [] : collectChangedSettingKeys(prev, next);
  const blocker: string = resolveWebDavAutoSyncBlocker(next);
  if (blocker === 'disabled') {
    return makeDecision(false, 'disabled', changedKeys);
  }
  if (blocker === 'config_incomplete') {
    return makeDecision(false, 'config_incomplete', changedKeys);
  }
  if (blocker === 'encrypted_keys_manual') {
    return makeDecision(false, 'encrypted_keys_manual', changedKeys);
  }
  if (prev === null) {
    return makeDecision(false, 'no_change', changedKeys);
  }
  if (!prev.webDavAutoSync) {
    return makeDecision(true, 'enabled', changedKeys);
  }
  const prevBlocker: string = resolveWebDavAutoSyncBlocker(prev);
  if (prevBlocker === 'config_incomplete' || prevBlocker === 'encrypted_keys_manual') {
    return makeDecision(true, 'resumed', changedKeys);
  }
  const meaningful: string[] = [];
  for (let i = 0; i < changedKeys.length; i++) {
    if (!WEBDAV_INFRA_KEYS.has(changedKeys[i])) {
      meaningful.push(changedKeys[i]);
    }
  }
  if (meaningful.length > 0) {
    return makeDecision(true, 'settings_changed', meaningful);
  }
  if (changedKeys.length > 0) {
    return makeDecision(false, 'infra_only', changedKeys);
  }
  return makeDecision(false, 'no_change', changedKeys);
}

export function decideWebDavAutoSyncForContentChange(cfg: AppSettings): WebDavAutoSyncDecision {
  const blocker: string = resolveWebDavAutoSyncBlocker(cfg);
  if (blocker === 'disabled') {
    return makeDecision(false, 'disabled');
  }
  if (blocker === 'config_incomplete') {
    return makeDecision(false, 'config_incomplete');
  }
  if (blocker === 'encrypted_keys_manual') {
    return makeDecision(false, 'encrypted_keys_manual');
  }
  return makeDecision(true, 'content_changed');
}

export function formatWebDavAutoSyncSeconds(): string {
  return String(Math.max(1, Math.round(WEBDAV_AUTO_SYNC_DEBOUNCE_MS / 1000)));
}

export function webDavAutoSyncSubtitle(cfg: AppSettings): string {
  if (requiresManualEncryptedBackup(cfg)) {
    return '已开启加密备份 API Key（需独立口令确认），自动同步仅适用于常规配置，含密钥备份请使用手动上传';
  }
  if (!isWebDavAutoSyncConfigReady(cfg)) {
    return '完整填写服务地址、用户名与应用密码后，修改任意设置会在约 ' +
      formatWebDavAutoSyncSeconds() + ' 秒后自动上传到云端';
  }
  return '开启后每次修改设置都会在约 ' + formatWebDavAutoSyncSeconds() +
    ' 秒后自动上传最新备份（不含账号 Cookie、WebDAV 密码与 API Key）';
}

export function webDavAutoSyncEnableToast(cfg: AppSettings): string {
  if (requiresManualEncryptedBackup(cfg)) {
    return '已开启加密备份 API Key（需口令确认），自动同步将跳过，含密钥备份请手动上传';
  }
  if (!isWebDavAutoSyncConfigReady(cfg)) {
    return '请先完整填写 WebDAV 服务地址、用户名与应用密码，完成后修改设置即自动上传';
  }
  return '已开启自动同步：修改设置后约 ' + formatWebDavAutoSyncSeconds() + ' 秒自动上传云端备份';
}

export function webDavAutoSyncSkipStatus(reason: string): string {
  if (reason === 'config_incomplete') {
    return 'WebDAV 配置未完整，补全服务地址、用户名与应用密码后将自动上传';
  }
  if (reason === 'encrypted_keys_manual') {
    return '已开启加密备份 API Key（需口令确认），自动同步已跳过，请使用手动上传';
  }
  return '';
}
