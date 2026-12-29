import { bundleManager, common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { PrefsStore } from '../storage/PrefsStore';
import {
  buildQuietStartUpdateCheckUrl,
  parseAndValidateQuietStartResponse,
  QUIETSTART_BALABALA_APP_ID,
  QUIETSTART_CHANNEL_STABLE,
  QUIETSTART_DEFAULT_BUNDLE_NAME,
  QUIETSTART_STORE_ABILITY_NAME,
  QUIETSTART_STORE_BUNDLE_NAME,
  QUIETSTART_UPDATE_PARAM_KEY,
  QuietStartParsedCheckResult,
  QuietStartUpdateOffer,
  resolveQuietStartFallbackReleaseUrl,
  shouldAutoPromptQuietStartOffer,
  shouldFallbackToBrowserReleasePage
} from './QuietStartUpdateRules';

interface RuntimeSelfBundleInfo {
  bundleName: string;
  versionCode: number;
  versionName: string;
}

/**
 * 轻启商店（QuietStart Store · APP_ID=446）HarmonyOS 应用内更新服务：
 * - 启动静默检查：每次进程冷启动且同意隐私指引后延迟空闲探测一次，网络异常或已忽略版本完全静默不打扰；
 * - 手动检查更新：设置页「关于 -> 检查更新」与「关于项目」弹窗一键触发，即使已忽略过该版本也会打开更新详情；
 * - 一键跳转更新：优先带 `quietstart.update` intent 拉起轻启商店直装，未安装轻启时自动降级打开对应 GitHub / Gitee Release 页。
 */
export class QuietStartUpdateService {
  private static startupChecked: boolean = false;
  private static startupTimer: number = -1;
  private static busy: boolean = false;
  private static pendingManualUpgrade: boolean = false;
  private static generation: number = 0;
  private static latestOffer: QuietStartUpdateOffer | null = null;
  private static currentVerName: string = '';
  private static currentVerCode: number = 0;
  private static stateRev: number = 0;

  static getLatestOffer(): QuietStartUpdateOffer | null {
    return QuietStartUpdateService.latestOffer;
  }

  static getCurrentVersionName(): string {
    if (QuietStartUpdateService.currentVerName !== '') {
      return QuietStartUpdateService.currentVerName;
    }
    return AppCtx.appVersion();
  }

  static getCurrentVersionCode(): number {
    return QuietStartUpdateService.currentVerCode;
  }

  private static bumpStateRev(): void {
    QuietStartUpdateService.stateRev += 1;
    AppStorage.setOrCreate(StorageKeys.UPDATE_STATE_REV, QuietStartUpdateService.stateRev);
  }

  private static setSheetOpen(open: boolean): void {
    AppStorage.setOrCreate(StorageKeys.UPDATE_SHEET_OPEN, open);
    QuietStartUpdateService.bumpStateRev();
  }

  static closeSheet(): void {
    QuietStartUpdateService.setSheetOpen(false);
  }

  static cancelPendingStartupCheck(): void {
    if (QuietStartUpdateService.startupTimer >= 0) {
      clearTimeout(QuietStartUpdateService.startupTimer);
      QuietStartUpdateService.startupTimer = -1;
    }
  }

  /**
   * 冷启动静默检查更新：默认延迟 2.4s 避开首屏封面渲染与开屏过渡，每次进程最多自动检查一次。
   */
  static scheduleStartupSilentCheck(delayMs: number = 2400): void {
    if (QuietStartUpdateService.startupChecked || QuietStartUpdateService.startupTimer >= 0) {
      return;
    }
    if (!PrefsStore.isPrivacyAccepted() || !PrefsStore.settings().autoCheckUpdate) {
      return;
    }
    const waitMs: number = Math.max(300, Math.floor(delayMs));
    QuietStartUpdateService.startupTimer = setTimeout(() => {
      QuietStartUpdateService.startupTimer = -1;
      if (!QuietStartUpdateService.startupChecked &&
        PrefsStore.isPrivacyAccepted() &&
        PrefsStore.settings().autoCheckUpdate) {
        void QuietStartUpdateService.runCheck(false);
      }
    }, waitMs);
  }

  /**
   * 用户手动点击「检查更新」：立即请求（若后台静默检查正在进行，自动升级为手动反馈模式）。
   */
  static async checkManual(): Promise<void> {
    QuietStartUpdateService.cancelPendingStartupCheck();
    if (QuietStartUpdateService.busy) {
      QuietStartUpdateService.pendingManualUpgrade = true;
      Toast.info('正在检查更新...');
      return;
    }
    await QuietStartUpdateService.runCheck(true);
  }

  private static async readSelfBundleInfo(): Promise<RuntimeSelfBundleInfo | null> {
    try {
      const info: bundleManager.BundleInfo = await bundleManager.getBundleInfoForSelf(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
      );
      const bName: string = typeof info.name === 'string' && info.name !== ''
        ? info.name
        : QUIETSTART_DEFAULT_BUNDLE_NAME;
      const vCode: number = typeof info.versionCode === 'number' ? Math.floor(info.versionCode) : 0;
      const vName: string = typeof info.versionName === 'string' && info.versionName !== ''
        ? info.versionName
        : AppCtx.appVersion();
      if (vCode <= 0) {
        return null;
      }
      QuietStartUpdateService.currentVerName = vName;
      QuietStartUpdateService.currentVerCode = vCode;
      return {
        bundleName: bName,
        versionCode: vCode,
        versionName: vName
      };
    } catch (_e) {
      return null;
    }
  }

  private static async fetchUpdateOffer(
    bundleInfo: RuntimeSelfBundleInfo
  ): Promise<QuietStartParsedCheckResult> {
    const url: string = buildQuietStartUpdateCheckUrl(
      QUIETSTART_BALABALA_APP_ID,
      bundleInfo.bundleName,
      bundleInfo.versionCode,
      QUIETSTART_CHANNEL_STABLE
    );
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: 4000,
        readTimeout: 6000,
        usingCache: false,
        header: {
          'Accept': 'application/json',
          'User-Agent': 'BalaBala/' + (bundleInfo.versionName !== '' ? bundleInfo.versionName : '1.0')
        }
      });
      if (resp.responseCode !== 200 || typeof resp.result !== 'string') {
        return {
          status: 'invalid',
          offer: null,
          reason: 'http_' + String(resp.responseCode)
        };
      }
      return parseAndValidateQuietStartResponse(
        resp.result as string,
        QUIETSTART_BALABALA_APP_ID,
        bundleInfo.bundleName,
        bundleInfo.versionCode,
        QUIETSTART_CHANNEL_STABLE
      );
    } catch (_err) {
      return { status: 'invalid', offer: null, reason: 'network_error' };
    } finally {
      try {
        req.destroy();
      } catch (_de) {
      }
    }
  }

  private static async runCheck(manual: boolean): Promise<void> {
    if (!manual) {
      QuietStartUpdateService.startupChecked = true;
    }
    QuietStartUpdateService.busy = true;
    QuietStartUpdateService.pendingManualUpgrade = manual;
    AppStorage.setOrCreate(StorageKeys.UPDATE_CHECKING, true);
    QuietStartUpdateService.bumpStateRev();
    const runId: number = ++QuietStartUpdateService.generation;

    try {
      const bundleInfo: RuntimeSelfBundleInfo | null = await QuietStartUpdateService.readSelfBundleInfo();
      if (runId !== QuietStartUpdateService.generation) {
        return;
      }
      const isManualNow: boolean = manual || QuietStartUpdateService.pendingManualUpgrade;
      if (bundleInfo === null) {
        if (isManualNow) {
          Toast.info('暂时无法读取当前版本信息');
        }
        return;
      }

      const parsed: QuietStartParsedCheckResult = await QuietStartUpdateService.fetchUpdateOffer(bundleInfo);
      if (runId !== QuietStartUpdateService.generation) {
        return;
      }
      const reportManual: boolean = manual || QuietStartUpdateService.pendingManualUpgrade;

      if (parsed.status === 'up_to_date') {
        QuietStartUpdateService.latestOffer = null;
        AppStorage.setOrCreate(StorageKeys.UPDATE_AVAILABLE_VER, '');
        QuietStartUpdateService.bumpStateRev();
        if (reportManual) {
          Haptics.soft();
          const curLabel: string = bundleInfo.versionName !== '' ? ('（v' + bundleInfo.versionName.replace(/^[vV]/, '') + '）') : '';
          Toast.ok('当前已是最新版本' + curLabel);
        }
        return;
      }

      if (parsed.status !== 'has_update' || parsed.offer === null) {
        DiagLog.record('UPDATE', 'check_failed reason=' + parsed.reason);
        if (reportManual) {
          Toast.info('暂时无法检查更新，请稍后再试');
        }
        return;
      }

      const offer: QuietStartUpdateOffer = parsed.offer;
      QuietStartUpdateService.latestOffer = offer;
      AppStorage.setOrCreate(StorageKeys.UPDATE_AVAILABLE_VER, offer.versionName);
      QuietStartUpdateService.bumpStateRev();

      if (reportManual) {
        Haptics.soft();
        QuietStartUpdateService.setSheetOpen(true);
        return;
      }

      const fsActive: boolean = AppStorage.get<boolean>(StorageKeys.PLAYER_FULLSCREEN_ACTIVE) === true;
      if (shouldAutoPromptQuietStartOffer({
        privacyAccepted: PrefsStore.isPrivacyAccepted(),
        autoCheckUpdate: PrefsStore.settings().autoCheckUpdate,
        offer: offer,
        ignoredVersionCode: PrefsStore.getIgnoredUpdateVersionCode(),
        playerFullscreenActive: fsActive
      })) {
        QuietStartUpdateService.setSheetOpen(true);
      }
    } finally {
      if (runId === QuietStartUpdateService.generation) {
        QuietStartUpdateService.busy = false;
        QuietStartUpdateService.pendingManualUpgrade = false;
        AppStorage.setOrCreate(StorageKeys.UPDATE_CHECKING, false);
        QuietStartUpdateService.bumpStateRev();
      }
    }
  }

  /**
   * 忽略当前检测到的版本：后续冷启动不再自动弹出该版本，直到轻启上架更高 versionCode；
   * 用户在设置页手动点「检查更新」仍可随时唤出并更新。
   */
  static ignoreCurrentOffer(): void {
    const offer: QuietStartUpdateOffer | null = QuietStartUpdateService.latestOffer;
    QuietStartUpdateService.setSheetOpen(false);
    if (offer === null) {
      return;
    }
    PrefsStore.setIgnoredUpdateVersionCode(offer.versionCode);
    QuietStartUpdateService.bumpStateRev();
    Toast.info('已忽略 v' + offer.versionName + ' 的启动自动提醒');
  }

  /**
   * 拉起轻启商店直装更新；若设备未安装轻启商店（16000001 / 16000019），自动降级至系统浏览器打开发布页。
   */
  static async openInstallerForCurrentOffer(): Promise<void> {
    const offer: QuietStartUpdateOffer | null = QuietStartUpdateService.latestOffer;
    if (offer === null) {
      QuietStartUpdateService.setSheetOpen(false);
      return;
    }
    const ability: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ability === null) {
      Toast.info('暂时无法打开更新页面，请稍后重试');
      return;
    }

    const params: Record<string, Object> = {};
    params[QUIETSTART_UPDATE_PARAM_KEY] = offer.intent;
    const storeWant: Want = {
      bundleName: QUIETSTART_STORE_BUNDLE_NAME,
      abilityName: QUIETSTART_STORE_ABILITY_NAME,
      action: 'ohos.want.action.viewData',
      uri: offer.uri,
      parameters: params
    };

    try {
      await ability.startAbility(storeWant);
      QuietStartUpdateService.setSheetOpen(false);
      DiagLog.record('UPDATE', 'opened_quietstart_store ver=' + offer.versionName);
      return;
    } catch (err) {
      const code: number = (err as BusinessError).code ?? 0;
      if (!shouldFallbackToBrowserReleasePage(code)) {
        DiagLog.record('UPDATE', 'open_store_aborted code=' + String(code));
        return;
      }
      const fallbackUrl: string = resolveQuietStartFallbackReleaseUrl(offer);
      if (fallbackUrl === '') {
        Toast.info('未检测到轻启商店，且缺少有效发布页链接');
        return;
      }
      try {
        await ability.startAbility({
          action: 'ohos.want.action.viewData',
          entities: ['entity.system.browsable'],
          uri: fallbackUrl
        });
        QuietStartUpdateService.setSheetOpen(false);
        Toast.info('未安装轻启商店，已打开版本发布页');
        DiagLog.record('UPDATE', 'fallback_release_page ver=' + offer.versionName);
      } catch (_be) {
        Toast.info('暂时无法打开更新页面，请稍后重试');
      }
    }
  }
}
