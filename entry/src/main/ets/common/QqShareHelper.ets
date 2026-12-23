import { bundleManager, common, OpenLinkOptions, Want, wantConstant } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { AppCtx } from './AppCtx';
import { DiagLog } from './DiagLog';
import {
  QQ_OPEN_PROBE_LINK,
  QQ_OPEN_SHARE_LINK,
  QQ_OPEN_SHARE_TYPE_CHAT,
  QQ_PACKAGE_CANDIDATES,
  QQ_RESULT_CANCEL,
  QQ_RESULT_SUCCESS,
  QQ_SHARE_STYLE_ARK_CARD,
  QQ_SHARE_STYLE_BIG_IMAGE,
  QqArkShareJsonBuildResult,
  QqShareCallbackResult,
  QqShareReqParamsPayload,
  QqShareStyle,
  ResolvedQqShareConfig,
  buildQqArkCardShareJson,
  buildQqBigImageShareJson,
  buildQqShareReqParams,
  formatQqConfigMissingHint,
  maskQqSecret,
  parseQqShareCallback,
  resolveEffectiveQqShareConfig,
  signQqSharePayload
} from './QqShareProtocol';
import {
  ShareCardCopyModel,
  ShareVideoPayload,
  buildShareCardCopy
} from './ShareCardRules';
import { ShareHelper } from './ShareHelper';
import { Toast } from './Toast';

const LOG_TAG: string = 'QqShareHelper';

const OFFICIAL_VECTOR_APP_ID: number = 222222;
const OFFICIAL_VECTOR_APP_KEY: string = 'fakeAppKey';
const OFFICIAL_VECTOR_NONCE: number = 1234;
const OFFICIAL_VECTOR_TS: number = 1618924373;
const OFFICIAL_VECTOR_JSON: string =
  '{"msg_style": 0, "title":"标题", "summary":"内容", "brief":"互联分享", "url":"https://www.qq.com", "picture_url":"https://www.qq.com/picture.png"}';
const OFFICIAL_VECTOR_EXPECTED_SIGN: string = 'Ngyk0JS5pQR8ffygeeMHFUNFQQA=';

export type QqShareLaunchStatus =
  | 'launched_ark'
  | 'launched_big_image'
  | 'not_configured'
  | 'qq_not_installed'
  | 'busy'
  | 'failed';

export interface QqShareLaunchOutcome {
  ok: boolean;
  status: QqShareLaunchStatus;
  message: string;
}

export interface QqShareRuntimeStatus {
  config: ResolvedQqShareConfig;
  qqInstalled: boolean;
}

export interface QqShareSelfCheckResult {
  ok: boolean;
  qqInstalled: boolean;
  signSelfTestOk: boolean;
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

function generateShareNonce(): number {
  return Math.floor(Math.random() * 900000000) + 100;
}

/**
 * 鸿蒙原生 QQ 互联 Ark 分享运行时适配器（零第三方 ohpm 依赖）：
 * - 通过 `bundleManager.canOpenLink('qqopenapi://qm.qq.com/auth')` 检测手机 QQ 客户端是否已安装（需 module.json5 querySchemes）；
 * - Ark 图文卡片（msg_style=0）通过 `UIAbilityContext.openLink('https://qm.qq.com/share', { appLinkingOnly: true, parameters: { qqShareReqParams } })` 直唤 QQ 选人卡片；
 * - QQ 大图海报（msg_style=6，或在离线缓存仅有本地封面图时自动回退）通过 `startAbility` + `FLAG_AUTH_READ_URI_PERMISSION` + `PARAMS_STREAM` 发送离屏高清封面二维码海报；
 * - 统一在 EntryAbility 冷/热启动承接 `qqopenapi://<appId>/share` 的 `qqShareRsp` 回调并给出清晰提示。
 */
export class QqShareHelper {
  private static launchBusy: boolean = false;
  private static pendingCallback: ((res: QqShareCallbackResult) => void) | null = null;

  /** 检测当前设备是否已安装支持 QQ 互联的手机 QQ 客户端 */
  static isQqInstalled(): boolean {
    try {
      return bundleManager.canOpenLink(QQ_OPEN_PROBE_LINK);
    } catch (err) {
      hilog.warn(0x0000, LOG_TAG, 'canOpenLink qqopenapi err: %{public}s', formatErr(err as Object));
      return false;
    }
  }

  static getConfigStatus(): QqShareRuntimeStatus {
    const cfg: AppSettings = PrefsStore.settings();
    const resolved: ResolvedQqShareConfig = resolveEffectiveQqShareConfig(
      cfg.qqShareAppId,
      cfg.qqShareAppKey,
      cfg.qqShareStyle
    );
    return {
      config: resolved,
      qqInstalled: QqShareHelper.isQqInstalled()
    };
  }

  /**
   * 处理 EntryAbility `onCreate` / `onNewWant` 收到的 QQ 互联分享回调：
   * 返回 `true` 表示已消费 QQ 回调，调用方无需再走 B 站深链解析。
   */
  static handleCallbackWant(want: Want | undefined): boolean {
    if (want === undefined) {
      return false;
    }
    const uri: string = typeof want.uri === 'string' ? want.uri : '';
    if (uri === '') {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const resolved: ResolvedQqShareConfig = resolveEffectiveQqShareConfig(
      cfg.qqShareAppId,
      cfg.qqShareAppKey,
      cfg.qqShareStyle
    );
    const params: Record<string, Object> | undefined = want.parameters as Record<string, Object> | undefined;
    let rspObj: Record<string, Object> | undefined = undefined;
    if (params !== undefined) {
      const rawRsp: Object | undefined = params['qqShareRsp'];
      if (rawRsp !== undefined && rawRsp !== null && typeof rawRsp === 'object') {
        rspObj = rawRsp as Record<string, Object>;
      }
    }
    const parsed: QqShareCallbackResult | null = parseQqShareCallback(
      uri,
      rspObj,
      resolved.appId > 0 ? resolved.appId : 0
    );
    if (parsed === null) {
      return false;
    }
    DiagLog.record(
      'QQ_SHARE',
      'callback resultType=' + String(parsed.resultType) + ' code=' + String(parsed.code)
    );
    hilog.info(
      0x0000,
      LOG_TAG,
      'QQ share callback resultType=%{public}d code=%{public}d',
      parsed.resultType,
      parsed.code
    );
    const cb = QqShareHelper.pendingCallback;
    QqShareHelper.pendingCallback = null;
    if (cb !== null) {
      try {
        cb(parsed);
      } catch (_ce) {
      }
    }
    if (parsed.resultType === QQ_RESULT_SUCCESS) {
      Toast.ok(parsed.userHint);
    } else if (parsed.resultType === QQ_RESULT_CANCEL) {
      Toast.info(parsed.userHint);
    } else {
      Toast.err(parsed.userHint);
    }
    return true;
  }

  private static async launchBigImageViaWant(
    ctx: common.UIAbilityContext,
    posterUri: string,
    reqParams: QqShareReqParamsPayload
  ): Promise<boolean> {
    for (let i = 0; i < QQ_PACKAGE_CANDIDATES.length; i++) {
      const bundle: string = QQ_PACKAGE_CANDIDATES[i];
      const params: Record<string, Object> = {};
      params['qqShareReqParams'] = reqParams as Object;
      params[wantConstant.Params.PARAMS_STREAM] = [posterUri] as Object;
      const want: Want = {
        bundleName: bundle,
        abilityName: 'EntryAbility',
        action: 'ohos.want.action.sendData',
        uri: QQ_OPEN_SHARE_LINK,
        flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION,
        parameters: params
      };
      try {
        await ctx.startAbility(want);
        DiagLog.record('QQ_SHARE', 'startAbility big_image ok bundle=' + bundle);
        return true;
      } catch (err) {
        hilog.warn(0x0000, LOG_TAG, 'startAbility %{public}s fail: %{public}s', bundle, formatErr(err as Object));
      }
    }
    return false;
  }

  /**
   * 发起 QQ 互联 Ark 图片分享卡片：
   * - 未配置 QQ 互联 AppID/AppKey：返回 `not_configured`，由 UI 引导配置或一键改发封面图卡；
   * - 设备未安装 QQ 客户端：返回 `qq_not_installed`，由调用方平滑回退封面图卡系统分享；
   * - `ark_card` 模式（默认）：使用 `msg_style=0` 发送带封面与链接的原生 Ark 图文卡片；若仅有本地 `file://` 封面则自动切 `msg_style=6` 大图海报；
   * - `big_image` 模式：离屏绘制 760x740 封面二维码海报并通过 `msg_style=6` + `PARAMS_STREAM` 直发 QQ。
   */
  static async shareVideoArkCard(
    payload: ShareVideoPayload,
    overrideStyle?: QqShareStyle,
    onCallback?: (res: QqShareCallbackResult) => void
  ): Promise<QqShareLaunchOutcome> {
    if (QqShareHelper.launchBusy) {
      return { ok: false, status: 'busy', message: '正在唤起 QQ 分享，请稍候' };
    }
    const copy: ShareCardCopyModel = buildShareCardCopy(payload);
    if (copy.cleanUrl === '') {
      return { ok: false, status: 'failed', message: '分享链接尚未就绪' };
    }

    const cfg: AppSettings = PrefsStore.settings();
    const resolved: ResolvedQqShareConfig = resolveEffectiveQqShareConfig(
      cfg.qqShareAppId,
      cfg.qqShareAppKey,
      overrideStyle !== undefined ? overrideStyle : cfg.qqShareStyle
    );
    if (!resolved.configured) {
      return {
        ok: false,
        status: 'not_configured',
        message: formatQqConfigMissingHint(resolved.missingReason)
      };
    }

    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return { ok: false, status: 'failed', message: '应用上下文尚未就绪，请重试' };
    }

    if (!QqShareHelper.isQqInstalled()) {
      DiagLog.record('QQ_SHARE', 'qq_not_installed appId=' + resolved.appIdText);
      return {
        ok: false,
        status: 'qq_not_installed',
        message: '未检测到手机 QQ 客户端'
      };
    }

    QqShareHelper.launchBusy = true;
    QqShareHelper.pendingCallback = onCallback !== undefined ? onCallback : null;
    try {
      const tsSec: number = Math.floor(Date.now() / 1000);
      const nonce: number = generateShareNonce();
      const wantStyle: QqShareStyle = resolved.style;

      if (wantStyle === QQ_SHARE_STYLE_ARK_CARD) {
        const arkBuilt: QqArkShareJsonBuildResult = buildQqArkCardShareJson(copy, payload.coverUrl);
        if (arkBuilt.hasNetworkCover) {
          const reqParams: QqShareReqParamsPayload = buildQqShareReqParams(
            resolved.appId,
            resolved.appKey,
            arkBuilt.shareJson,
            tsSec,
            nonce,
            QQ_OPEN_SHARE_TYPE_CHAT
          );
          const linkParams: Record<string, Object> = {};
          linkParams['qqShareReqParams'] = reqParams as Object;
          const opts: OpenLinkOptions = {
            appLinkingOnly: true,
            parameters: linkParams
          };
          try {
            await ctx.openLink(QQ_OPEN_SHARE_LINK, opts);
            DiagLog.record(
              'QQ_SHARE',
              'openLink ark ok appId=' + resolved.appIdText + ' key=' + maskQqSecret(resolved.appKey)
            );
            hilog.info(0x0000, LOG_TAG, 'openLink QQ ark card ok appId=%{public}d', resolved.appId);
            return { ok: true, status: 'launched_ark', message: '已唤起 QQ Ark 图文卡片分享' };
          } catch (openErr) {
            const errText: string = formatErr(openErr as Object);
            DiagLog.record('QQ_SHARE', 'openLink ark fail err=' + errText);
            hilog.warn(0x0000, LOG_TAG, 'openLink QQ ark failed: %{public}s', errText);
            QqShareHelper.pendingCallback = null;
            return {
              ok: false,
              status: 'failed',
              message: '无法拉起 QQ App Linking（请确认 QQ 已更新至鸿蒙最新版）'
            };
          }
        }
      }

      // 大图海报通道（用户选择 big_image，或离线视频无公网封面 URL 时的自动升级兜底）
      const posterUri: string = await ShareHelper.preparePosterCardUri(ctx, payload);
      if (posterUri === '') {
        QqShareHelper.pendingCallback = null;
        return { ok: false, status: 'failed', message: '封面海报图生成失败，请改用系统分享' };
      }
      const bigImgJson: string = buildQqBigImageShareJson(posterUri);
      const reqParams: QqShareReqParamsPayload = buildQqShareReqParams(
        resolved.appId,
        resolved.appKey,
        bigImgJson,
        tsSec,
        nonce,
        QQ_OPEN_SHARE_TYPE_CHAT
      );
      const launched: boolean = await QqShareHelper.launchBigImageViaWant(ctx, posterUri, reqParams);
      if (launched) {
        DiagLog.record('QQ_SHARE', 'big_image ok appId=' + resolved.appIdText);
        return { ok: true, status: 'launched_big_image', message: '已唤起 QQ 大图卡片分享' };
      }
      QqShareHelper.pendingCallback = null;
      return {
        ok: false,
        status: 'failed',
        message: '无法通过 QQ 互联拉起大图分享，请尝试系统封面图卡分享'
      };
    } catch (err) {
      QqShareHelper.pendingCallback = null;
      const errText: string = formatErr(err as Object);
      DiagLog.record('QQ_SHARE', 'shareVideoArkCard exception=' + errText);
      hilog.warn(0x0000, LOG_TAG, 'shareVideoArkCard err: %{public}s', errText);
      return { ok: false, status: 'failed', message: 'QQ 分享调用异常，请改用封面图卡分享' };
    } finally {
      QqShareHelper.launchBusy = false;
    }
  }

  /** 设置页「自检配置与签名算法」：核验 QQ 互联官方签名向量、凭据合法性与本机 QQ 客户端状态 */
  static runSelfCheck(appIdRaw: string, appKeyRaw: string, styleRaw: string): QqShareSelfCheckResult {
    const vectorSign: string = signQqSharePayload(
      OFFICIAL_VECTOR_APP_ID,
      OFFICIAL_VECTOR_APP_KEY,
      OFFICIAL_VECTOR_NONCE,
      OFFICIAL_VECTOR_TS,
      OFFICIAL_VECTOR_JSON
    );
    const signSelfTestOk: boolean = vectorSign === OFFICIAL_VECTOR_EXPECTED_SIGN;
    const qqInstalled: boolean = QqShareHelper.isQqInstalled();
    const resolved: ResolvedQqShareConfig = resolveEffectiveQqShareConfig(appIdRaw, appKeyRaw, styleRaw);

    if (!signSelfTestOk) {
      return {
        ok: false,
        qqInstalled: qqInstalled,
        signSelfTestOk: false,
        summary: '本地 HMAC-SHA1 签名校验异常',
        detail: '期望签名与计算结果不一致'
      };
    }
    if (!resolved.configured) {
      return {
        ok: false,
        qqInstalled: qqInstalled,
        signSelfTestOk: true,
        summary: formatQqConfigMissingHint(resolved.missingReason),
        detail: 'HMAC-SHA1 签名算法自检通过 · QQ 客户端：' + (qqInstalled ? '已检测到' : '未检测到')
      };
    }
    const sampleSign: string = signQqSharePayload(
      resolved.appId,
      resolved.appKey,
      123456,
      Math.floor(Date.now() / 1000),
      '{"msg_style":0,"title":"BalaBala","summary":"QQ Ark 自检","brief":"[BalaBala] 自检","url":"https://www.bilibili.com","picture_url":"https://www.bilibili.com/favicon.ico"}'
    );
    const styleName: string = resolved.style === QQ_SHARE_STYLE_BIG_IMAGE ? 'QQ 大图海报' : 'Ark 图文卡片';
    return {
      ok: true,
      qqInstalled: qqInstalled,
      signSelfTestOk: true,
      summary: qqInstalled
        ? ('配置就绪（AppID ' + resolved.appIdText + ' · ' + styleName + '）· 已检测到手机 QQ')
        : ('凭据与签名自检通过（AppID ' + resolved.appIdText + '）· 本机暂未安装手机 QQ'),
      detail: '官方向量核验通过 · 试签摘要 ' + maskQqSecret(sampleSign)
    };
  }
}
