import { bundleManager, common, OpenLinkOptions, Want, wantConstant } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { AppCtx } from './AppCtx';
import { DiagLog } from './DiagLog';
import {
  ShareCardCopyModel,
  ShareVideoPayload,
  buildShareCardCopy
} from './ShareCardRules';
import { ShareHelper } from './ShareHelper';
import { resolveRuntimeBundleName } from './StartupResiliencePolicy';
import { Toast } from './Toast';
import {
  ResolvedWechatShareConfig,
  WECHAT_BUNDLE_CANDIDATES,
  WECHAT_ENTRY_ABILITY,
  WECHAT_ERR_OK,
  WECHAT_ERR_USER_CANCEL,
  WECHAT_OPEN_SDK_LINK,
  WECHAT_PROBE_LINK,
  WECHAT_SHARE_STYLE_POSTER_IMAGE,
  WECHAT_SHARE_STYLE_WEBPAGE_CARD,
  WECHAT_WANT_REQUEST_KEY,
  WechatShareCallbackResult,
  WechatShareParamsBuildResult,
  WechatShareScene,
  WechatShareStyle,
  buildWechatImageShareWantParams,
  buildWechatWebpageShareWantParams,
  formatWechatConfigMissingHint,
  maskWechatAppId,
  parseWechatShareCallback,
  resolveEffectiveWechatShareConfig,
  wechatShareSceneLabel,
  wechatShareStyleLabel
} from './WechatShareProtocol';

const LOG_TAG: string = 'WechatShareHelper';

const SELF_CHECK_SAMPLE_APP_ID: string = 'wx0123456789abcdef';

export type WechatShareLaunchStatus =
  | 'launched_webpage'
  | 'launched_poster_image'
  | 'not_configured'
  | 'wechat_not_installed'
  | 'busy'
  | 'failed';

export interface WechatShareLaunchOutcome {
  ok: boolean;
  status: WechatShareLaunchStatus;
  message: string;
}

export interface WechatAppSignatureInfo {
  bundleName: string;
  appIdentifier: string;
}

export interface WechatShareRuntimeStatus {
  config: ResolvedWechatShareConfig;
  wechatInstalled: boolean;
  openSdkLinkReady: boolean;
  signature: WechatAppSignatureInfo;
}

export interface WechatShareSelfCheckResult {
  ok: boolean;
  wechatInstalled: boolean;
  openSdkLinkReady: boolean;
  protocolSelfTestOk: boolean;
  bundleName: string;
  appIdentifier: string;
  summary: string;
  detail: string;
}

function formatErr(err: Object): string {
  try {
    const rec = err as Record<string, Object>;
    const code: string = rec['code'] !== undefined ? String(rec['code']) : '';
    const msg: string = rec['message'] !== undefined ? String(rec['message']) : '';
    if (code !== '' || msg !== '') {
      return (code !== '' ? ('code=' + code + ' ') : '') + msg;
    }
  } catch (_e) {
  }
  return String(err);
}

function buildShareTransaction(): string {
  const rand: number = Math.floor(Math.random() * 900000) + 100000;
  return 'balabala_wx_' + String(Date.now()) + '_' + String(rand);
}

/**
 * 鸿蒙原生微信 OpenSDK 分享运行时适配器（零第三方 ohpm 依赖）：
 * - 对齐 `@tencent/wechat_open_sdk`（v1.0.14–1.0.23）协议：通过 `bundleManager.canOpenLink('weixin://')`
 *   检测微信安装状态（需 module.json5 querySchemes 声明 `weixin` 与 `wxopensdk`）；
 * - 网页链接卡片（`WXWebpageObject`, `TYPE_URL = 5`）：复用 `ShareHelper.prepareVideoThumbnailBytes` 生成
 *   1:1 方形封面缩略图（<= 28KB JPEG，兼顾鸿蒙/Android/iOS 三端显示），优先通过
 *   `UIAbilityContext.openLink('wxopensdk://open_sdk_request_link', ...)` 拉起微信，不可用时降级 `startAbility`；
 * - 海报图直发（`WXImageObject`, `TYPE_IMAGE = 2`）：复用 760x740 离屏封面二维码海报，通过 `startAbility`
 *   + `ohos.want.action.sendData` + `FLAG_AUTH_READ_URI_PERMISSION` 直发微信；
 * - 统一处理 `openLink` `AbilityResult` 与 `EntryAbility` 冷/热启动收到的 `wxopensdk_response` 回调。
 */
export class WechatShareHelper {
  private static launchBusy: boolean = false;
  private static pendingCallback: ((res: WechatShareCallbackResult) => void) | null = null;

  /** 检测当前设备是否已安装鸿蒙微信客户端 */
  static isWechatInstalled(): boolean {
    try {
      return bundleManager.canOpenLink(WECHAT_PROBE_LINK);
    } catch (err) {
      hilog.warn(0x0000, LOG_TAG, 'canOpenLink weixin err: %{public}s', formatErr(err as Object));
      return false;
    }
  }

  /** 检测当前设备的微信是否支持 OpenSDK `wxopensdk://` 链接唤起（1.0.10+） */
  static canOpenWechatSdkLink(): boolean {
    try {
      return bundleManager.canOpenLink(WECHAT_OPEN_SDK_LINK);
    } catch (err) {
      hilog.warn(0x0000, LOG_TAG, 'canOpenLink wxopensdk err: %{public}s', formatErr(err as Object));
      return false;
    }
  }

  /** 读取当前安装包的包名与 AGC `appIdentifier`（供开发者在微信开放平台填写和排错） */
  static getSelfAppSignatureInfo(): WechatAppSignatureInfo {
    let bundleName: string = resolveRuntimeBundleName(AppCtx.bundleName());
    let appIdentifier: string = '';
    try {
      const info: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_SIGNATURE_INFO
      );
      if (info.name !== undefined && info.name !== '') {
        bundleName = info.name;
      }
      if (info.signatureInfo !== undefined && info.signatureInfo.appIdentifier !== undefined) {
        appIdentifier = info.signatureInfo.appIdentifier.trim();
      }
    } catch (_sigErr) {
      try {
        const basic: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
          bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT
        );
        if (basic.name !== undefined && basic.name !== '') {
          bundleName = basic.name;
        }
      } catch (_basicErr) {
      }
    }
    return {
      bundleName: bundleName,
      appIdentifier: appIdentifier
    };
  }

  static getConfigStatus(): WechatShareRuntimeStatus {
    const cfg: AppSettings = PrefsStore.settings();
    const resolved: ResolvedWechatShareConfig = resolveEffectiveWechatShareConfig(
      cfg.wechatShareAppId,
      cfg.wechatShareStyle,
      cfg.wechatShareScene
    );
    return {
      config: resolved,
      wechatInstalled: WechatShareHelper.isWechatInstalled(),
      openSdkLinkReady: WechatShareHelper.canOpenWechatSdkLink(),
      signature: WechatShareHelper.getSelfAppSignatureInfo()
    };
  }

  private static dispatchParsedCallback(parsed: WechatShareCallbackResult): void {
    DiagLog.record(
      'WX_SHARE',
      'callback errCode=' + String(parsed.errCode) + ' tx=' + parsed.transaction
    );
    hilog.info(
      0x0000,
      LOG_TAG,
      'WeChat share callback errCode=%{public}d errStr=%{public}s',
      parsed.errCode,
      parsed.errStr
    );
    const cb = WechatShareHelper.pendingCallback;
    WechatShareHelper.pendingCallback = null;
    if (cb !== null) {
      try {
        cb(parsed);
      } catch (_ce) {
      }
    }
    if (parsed.errCode === WECHAT_ERR_OK) {
      Toast.ok(parsed.userHint);
    } else if (parsed.errCode === WECHAT_ERR_USER_CANCEL) {
      Toast.info(parsed.userHint);
    } else {
      Toast.err(parsed.userHint);
    }
  }

  /**
   * 处理 EntryAbility `onCreate` / `onNewWant` 收到的微信 OpenSDK 分享回执：
   * 返回 `true` 表示已消费微信回调，调用方无需再走 B 站深链解析。
   */
  static handleCallbackWant(want: Want | undefined): boolean {
    if (want === undefined || want.parameters === undefined) {
      return false;
    }
    const params: Record<string, Object> = want.parameters as Record<string, Object>;
    const parsed: WechatShareCallbackResult | null = parseWechatShareCallback(params, true);
    if (parsed === null) {
      return false;
    }
    WechatShareHelper.dispatchParsedCallback(parsed);
    return true;
  }

  private static handleAbilityResult(result: common.AbilityResult | undefined): void {
    if (result === undefined || result.resultCode !== 0 || result.want === undefined ||
      result.want.parameters === undefined) {
      return;
    }
    const params: Record<string, Object> = result.want.parameters as Record<string, Object>;
    const parsed: WechatShareCallbackResult | null = parseWechatShareCallback(params, false);
    if (parsed !== null) {
      WechatShareHelper.dispatchParsedCallback(parsed);
    }
  }

  private static async launchViaOpenLink(
    ctx: common.UIAbilityContext,
    params: Record<string, Object>
  ): Promise<boolean> {
    const opts: OpenLinkOptions = {
      appLinkingOnly: false,
      parameters: params
    };
    try {
      await ctx.openLink(WECHAT_OPEN_SDK_LINK, opts, (err: BusinessError, abilityResult: common.AbilityResult) => {
        if (err !== undefined && err !== null && err.code !== 0) {
          hilog.warn(0x0000, LOG_TAG, 'openLink callback err=%{public}s', formatErr(err as Object));
          return;
        }
        WechatShareHelper.handleAbilityResult(abilityResult);
      });
      return true;
    } catch (err) {
      hilog.warn(0x0000, LOG_TAG, 'openLink wxopensdk fail: %{public}s', formatErr(err as Object));
      return false;
    }
  }

  private static async launchViaWant(
    ctx: common.UIAbilityContext,
    params: Record<string, Object>,
    fileUriStr: string
  ): Promise<boolean> {
    const cleanUri: string = fileUriStr.trim();
    const hasUri: boolean = cleanUri !== '';
    for (let i = 0; i < WECHAT_BUNDLE_CANDIDATES.length; i++) {
      const bundle: string = WECHAT_BUNDLE_CANDIDATES[i];
      const want: Want = {
        bundleName: bundle,
        abilityName: WECHAT_ENTRY_ABILITY,
        parameters: params
      };
      if (hasUri) {
        want.action = 'ohos.want.action.sendData';
        want.uri = cleanUri;
        want.flags = wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION;
      }
      try {
        await ctx.startAbility(want);
        DiagLog.record('WX_SHARE', 'startAbility ok bundle=' + bundle + ' hasUri=' + (hasUri ? '1' : '0'));
        return true;
      } catch (err) {
        hilog.warn(0x0000, LOG_TAG, 'startAbility %{public}s fail: %{public}s', bundle, formatErr(err as Object));
      }
    }
    return false;
  }

  /**
   * 发起微信 OpenSDK 分享卡片：
   * - 未配置微信开放平台移动应用 AppID：返回 `not_configured`，由 UI 展示平台限制说明并引导配置或一键改用「封面图卡」；
   * - 设备未安装微信客户端：返回 `wechat_not_installed`，由调用方无缝回退「封面图卡」系统分享；
   * - `webpage_card`（默认）：发送带 1:1 封面缩略图（<= 28KB JPEG）、标题、UP 主描述与 B 站链接的原生微信网页卡片；
   * - `poster_image`：发送 760x740 离屏封面二维码海报到微信好友或朋友圈。
   */
  static async shareVideoCard(
    payload: ShareVideoPayload,
    overrideStyle?: WechatShareStyle,
    overrideScene?: WechatShareScene,
    onCallback?: (res: WechatShareCallbackResult) => void
  ): Promise<WechatShareLaunchOutcome> {
    if (WechatShareHelper.launchBusy) {
      return { ok: false, status: 'busy', message: '正在唤起微信分享，请稍候' };
    }
    const copy: ShareCardCopyModel = buildShareCardCopy(payload);
    if (copy.cleanUrl === '') {
      return { ok: false, status: 'failed', message: '分享链接尚未就绪' };
    }

    const cfg: AppSettings = PrefsStore.settings();
    const resolved: ResolvedWechatShareConfig = resolveEffectiveWechatShareConfig(
      cfg.wechatShareAppId,
      overrideStyle !== undefined ? overrideStyle : cfg.wechatShareStyle,
      overrideScene !== undefined ? overrideScene : cfg.wechatShareScene
    );
    if (!resolved.configured) {
      return {
        ok: false,
        status: 'not_configured',
        message: formatWechatConfigMissingHint(resolved.missingReason)
      };
    }

    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return { ok: false, status: 'failed', message: '应用上下文尚未就绪，请重试' };
    }

    if (!WechatShareHelper.isWechatInstalled()) {
      DiagLog.record('WX_SHARE', 'wechat_not_installed appId=' + maskWechatAppId(resolved.appId));
      return {
        ok: false,
        status: 'wechat_not_installed',
        message: '未检测到鸿蒙微信客户端'
      };
    }

    WechatShareHelper.launchBusy = true;
    WechatShareHelper.pendingCallback = onCallback !== undefined ? onCallback : null;
    try {
      const tx: string = buildShareTransaction();
      const thumbBytes: Uint8Array | undefined = await ShareHelper.prepareVideoThumbnailBytes(payload.coverUrl);

      if (resolved.style === WECHAT_SHARE_STYLE_WEBPAGE_CARD) {
        const built: WechatShareParamsBuildResult = buildWechatWebpageShareWantParams(
          resolved.appId,
          copy,
          thumbBytes,
          resolved.scene,
          tx,
          WECHAT_ENTRY_ABILITY
        );
        if (!built.ok) {
          WechatShareHelper.pendingCallback = null;
          return { ok: false, status: 'failed', message: '微信网页卡片参数校验失败，请改用封面图卡' };
        }
        let launched: boolean = false;
        if (WechatShareHelper.canOpenWechatSdkLink()) {
          launched = await WechatShareHelper.launchViaOpenLink(ctx, built.params);
        }
        if (!launched) {
          launched = await WechatShareHelper.launchViaWant(ctx, built.params, '');
        }
        if (launched) {
          DiagLog.record(
            'WX_SHARE',
            'webpage ok appId=' + maskWechatAppId(resolved.appId) +
            ' scene=' + resolved.scene +
            ' thumb=' + String(built.thumbByteLen)
          );
          hilog.info(
            0x0000,
            LOG_TAG,
            'WeChat webpage share launched scene=%{public}s thumbBytes=%{public}d',
            resolved.scene,
            built.thumbByteLen
          );
          return {
            ok: true,
            status: 'launched_webpage',
            message: '已唤起微信' + wechatShareSceneLabel(resolved.scene) + '链接卡片分享'
          };
        }
        WechatShareHelper.pendingCallback = null;
        return {
          ok: false,
          status: 'failed',
          message: '无法拉起微信 OpenSDK（请确认微信已更新至鸿蒙最新版）'
        };
      }

      // 微信海报图直发通道（WXImageObject + FLAG_AUTH_READ_URI_PERMISSION）
      const posterUri: string = await ShareHelper.preparePosterCardUri(ctx, payload);
      if (posterUri === '') {
        WechatShareHelper.pendingCallback = null;
        return { ok: false, status: 'failed', message: '封面海报图生成失败，请改用系统分享' };
      }
      const imgBuilt: WechatShareParamsBuildResult = buildWechatImageShareWantParams(
        resolved.appId,
        copy,
        posterUri,
        thumbBytes,
        resolved.scene,
        tx,
        WECHAT_ENTRY_ABILITY
      );
      if (!imgBuilt.ok) {
        WechatShareHelper.pendingCallback = null;
        return { ok: false, status: 'failed', message: '微信海报参数构造失败，请改用系统封面图卡' };
      }
      const imgLaunched: boolean = await WechatShareHelper.launchViaWant(ctx, imgBuilt.params, posterUri);
      if (imgLaunched) {
        DiagLog.record(
          'WX_SHARE',
          'poster_image ok appId=' + maskWechatAppId(resolved.appId) + ' scene=' + resolved.scene
        );
        return {
          ok: true,
          status: 'launched_poster_image',
          message: '已唤起微信' + wechatShareSceneLabel(resolved.scene) + '封面海报分享'
        };
      }
      WechatShareHelper.pendingCallback = null;
      return {
        ok: false,
        status: 'failed',
        message: '无法通过微信 OpenSDK 直发海报，请改用系统「封面图卡」分享'
      };
    } catch (err) {
      WechatShareHelper.pendingCallback = null;
      const errText: string = formatErr(err as Object);
      DiagLog.record('WX_SHARE', 'shareVideoCard exception=' + errText);
      hilog.warn(0x0000, LOG_TAG, 'shareVideoCard err: %{public}s', errText);
      return { ok: false, status: 'failed', message: '微信分享调用异常，请改用封面图卡分享' };
    } finally {
      WechatShareHelper.launchBusy = false;
    }
  }

  /** 设置页「协议与环境自检」：核验 OpenSDK 序列化协议、当前包 Bundle ID / AppIdentifier 与本机微信安装状态 */
  static runSelfCheck(appIdRaw: string, styleRaw: string, sceneRaw: string): WechatShareSelfCheckResult {
    const sampleCopy: ShareCardCopyModel = buildShareCardCopy({
      title: 'BalaBala 微信分享自检',
      ownerName: 'BalaBala',
      url: 'https://www.bilibili.com/video/BV1xx411c7mD',
      coverUrl: ''
    });
    const sampleThumb: Uint8Array = new Uint8Array([0xff, 0xd8, 0xff, 0xd9]);
    const sampleBuilt: WechatShareParamsBuildResult = buildWechatWebpageShareWantParams(
      SELF_CHECK_SAMPLE_APP_ID,
      sampleCopy,
      sampleThumb,
      'session',
      'selfcheck'
    );
    const reqObj: Record<string, Object> | undefined =
      sampleBuilt.params[WECHAT_WANT_REQUEST_KEY] as Record<string, Object> | undefined;
    const protocolSelfTestOk: boolean = sampleBuilt.ok && sampleBuilt.hasThumb &&
      reqObj !== undefined && reqObj['__type__'] === 2;

    const wechatInstalled: boolean = WechatShareHelper.isWechatInstalled();
    const openSdkLinkReady: boolean = WechatShareHelper.canOpenWechatSdkLink();
    const sig: WechatAppSignatureInfo = WechatShareHelper.getSelfAppSignatureInfo();
    const resolved: ResolvedWechatShareConfig = resolveEffectiveWechatShareConfig(appIdRaw, styleRaw, sceneRaw);
    const idNote: string = sig.appIdentifier !== '' ? sig.appIdentifier : '模拟器/调试签名下为空';

    if (!protocolSelfTestOk) {
      return {
        ok: false,
        wechatInstalled: wechatInstalled,
        openSdkLinkReady: openSdkLinkReady,
        protocolSelfTestOk: false,
        bundleName: sig.bundleName,
        appIdentifier: sig.appIdentifier,
        summary: '微信 OpenSDK 本地协议序列化自检异常',
        detail: 'Bundle ID：' + sig.bundleName + ' · AppIdentifier：' + idNote
      };
    }

    if (!resolved.configured) {
      return {
        ok: false,
        wechatInstalled: wechatInstalled,
        openSdkLinkReady: openSdkLinkReady,
        protocolSelfTestOk: true,
        bundleName: sig.bundleName,
        appIdentifier: sig.appIdentifier,
        summary: formatWechatConfigMissingHint(resolved.missingReason),
        detail: '协议自检通过 · 微信客户端：' + (wechatInstalled ? '已检测到' : '未检测到') +
          ' · AppIdentifier：' + idNote
      };
    }

    const styleName: string = wechatShareStyleLabel(resolved.style);
    const sceneName: string = wechatShareSceneLabel(resolved.scene);
    return {
      ok: true,
      wechatInstalled: wechatInstalled,
      openSdkLinkReady: openSdkLinkReady,
      protocolSelfTestOk: true,
      bundleName: sig.bundleName,
      appIdentifier: sig.appIdentifier,
      summary: wechatInstalled
        ? ('配置就绪（' + maskWechatAppId(resolved.appId) + ' · ' + styleName + ' / ' + sceneName + '）· 已检测到微信')
        : ('AppID 与协议自检通过（' + maskWechatAppId(resolved.appId) + '）· 本机暂未安装微信'),
      detail: 'OpenSDK 通道：' + (openSdkLinkReady ? 'wxopensdk 链接就绪' : 'Want 回退就绪') +
        ' · Bundle ID：' + sig.bundleName +
        ' · AppIdentifier：' + idNote
    };
  }
}
