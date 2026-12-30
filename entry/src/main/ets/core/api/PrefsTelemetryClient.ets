import { deviceInfo } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { FeedbackClient } from './FeedbackClient';
import { XIAOXING_BASE_URL } from './XiaoXingHelpers';
import { AppSettings, defaultAppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  computeDiffSafePrefKeys,
  computePrefsTelemetryFingerprint,
  extractSafePrefsMap,
  resolveTelemetryFormFactor,
  shouldUploadPrefsTelemetry
} from '../storage/PrefsTelemetryRules';

const PREFS_TELEMETRY_URL: string = XIAOXING_BASE_URL + '/api/public/telemetry/prefs';
const BOOT_IDLE_DELAY_MS: number = 28 * 1000;
const MUTATION_DEBOUNCE_MS: number = 45 * 1000;

interface TelemetryUploadResp {
  ok?: boolean;
}

/**
 * 匿名设置偏好无感同步客户端：
 * - 冷启动 28 秒闲时或用户修改设置后 45 秒防抖静默覆盖上报至 desk.juo.de5.net；
 * - 仅传脱敏枚举/布尔/数值档位、偏离默认 diff_keys 与主动触碰 touched_keys；
 * - 无痕模式下自动跳过，任何网络波动完全静默忽略，零弹窗、零冷启动阻塞。
 */
export class PrefsTelemetryClient {
  private static bootTimer: number = -1;
  private static debounceTimer: number = -1;
  private static inFlight: boolean = false;
  private static sessionMutated: boolean = false;

  static scheduleBootCheck(): void {
    if (!PrefsStore.isPrivacyAccepted() || !PrefsStore.isPrefsTelemetryEnabled()) {
      return;
    }
    if (PrefsTelemetryClient.bootTimer >= 0) {
      return;
    }
    PrefsTelemetryClient.bootTimer = setTimeout(() => {
      PrefsTelemetryClient.bootTimer = -1;
      void PrefsTelemetryClient.tryUploadSilent();
    }, BOOT_IDLE_DELAY_MS);
  }

  static scheduleAfterSettingsMutated(): void {
    if (!PrefsStore.isPrivacyAccepted() || !PrefsStore.isPrefsTelemetryEnabled()) {
      return;
    }
    PrefsTelemetryClient.sessionMutated = true;
    if (PrefsTelemetryClient.debounceTimer >= 0) {
      clearTimeout(PrefsTelemetryClient.debounceTimer);
      PrefsTelemetryClient.debounceTimer = -1;
    }
    PrefsTelemetryClient.debounceTimer = setTimeout(() => {
      PrefsTelemetryClient.debounceTimer = -1;
      void PrefsTelemetryClient.tryUploadSilent();
    }, MUTATION_DEBOUNCE_MS);
  }

  static flushIfDirtyOnBackground(): void {
    if (!PrefsTelemetryClient.sessionMutated) {
      return;
    }
    if (PrefsTelemetryClient.debounceTimer >= 0) {
      clearTimeout(PrefsTelemetryClient.debounceTimer);
      PrefsTelemetryClient.debounceTimer = -1;
    }
    void PrefsTelemetryClient.tryUploadSilent();
  }

  private static async tryUploadSilent(): Promise<void> {
    if (PrefsTelemetryClient.inFlight || !PrefsStore.isInitialized()) {
      return;
    }
    try {
      const cfg: AppSettings = PrefsStore.settings();
      const privacyOk: boolean = PrefsStore.isPrivacyAccepted();
      const telemetryOn: boolean = PrefsStore.isPrefsTelemetryEnabled();
      if (!privacyOk || !telemetryOn || cfg.incognitoMode) {
        return;
      }
      const installId: string = FeedbackClient.installId();
      const appVersion: string = FeedbackClient.appVersion();
      const defCfg: AppSettings = defaultAppSettings();
      const safePrefs: Record<string, Object> = extractSafePrefsMap(cfg, defCfg);
      const safeDefaults: Record<string, Object> = extractSafePrefsMap(defCfg, defCfg);
      const diffKeys: string[] = computeDiffSafePrefKeys(safePrefs, safeDefaults);
      const touchedKeys: string[] = PrefsStore.getTouchedSettingKeys();
      const fp: string = computePrefsTelemetryFingerprint(safePrefs, touchedKeys, appVersion);
      const nowMs: number = Date.now();

      const shouldSend: boolean = shouldUploadPrefsTelemetry({
        privacyAccepted: privacyOk,
        telemetryEnabled: telemetryOn,
        incognitoMode: cfg.incognitoMode,
        installId: installId,
        currentFingerprint: fp,
        lastUploadedFingerprint: PrefsStore.getTelemetryLastFingerprint(),
        lastUploadedAtMs: PrefsStore.getTelemetryLastUploadAt(),
        nowMs: nowMs
      });
      if (!shouldSend) {
        PrefsTelemetryClient.sessionMutated = false;
        return;
      }

      PrefsTelemetryClient.inFlight = true;
      const winWidthVp: number = AppStorage.get<number>('windowWidthVp') ?? 390;
      const rawDevType: string = deviceInfo.deviceType !== undefined ? String(deviceInfo.deviceType) : 'phone';
      const osFull: string = deviceInfo.osFullName !== undefined ? deviceInfo.osFullName : '';
      const formFactor: string = resolveTelemetryFormFactor(rawDevType, winWidthVp);

      const bodyObj: Record<string, Object> = {
        'app': 'balabala',
        'schema_version': 1,
        'install_id': installId,
        'app_version': appVersion,
        'os_version': osFull,
        'form_factor': formFactor,
        'simple_mode': cfg.simpleSettingsMode,
        'prefs': safePrefs,
        'defaults': safeDefaults,
        'diff_keys': diffKeys,
        'touched_keys': touchedKeys
      };

      const client: http.HttpRequest = http.createHttp();
      try {
        const resp: http.HttpResponse = await client.request(PREFS_TELEMETRY_URL, {
          method: http.RequestMethod.POST,
          header: {
            'Content-Type': 'application/json; charset=utf-8',
            'Accept': 'application/json'
          },
          extraData: JSON.stringify(bodyObj),
          expectDataType: http.HttpDataType.STRING,
          connectTimeout: 8000,
          readTimeout: 10000
        });
        if (resp.responseCode >= 200 && resp.responseCode < 300) {
          const text: string = typeof resp.result === 'string' ? (resp.result as string) : '';
          let accepted: boolean = true;
          if (text.trim().startsWith('{')) {
            try {
              const parsed: TelemetryUploadResp = JSON.parse(text) as TelemetryUploadResp;
              accepted = parsed.ok !== false;
            } catch (_pe) {
            }
          }
          if (accepted) {
            PrefsStore.markTelemetryUploaded(fp, Date.now());
            PrefsTelemetryClient.sessionMutated = false;
          }
        }
      } finally {
        try {
          client.destroy();
        } catch (_de) {
        }
      }
    } catch (_err) {
      // 完全静默忽略，绝不打扰用户
    } finally {
      PrefsTelemetryClient.inFlight = false;
    }
  }
}
