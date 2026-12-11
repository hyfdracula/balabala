import { webview } from '@kit.ArkWeb';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { AccountProfile } from '../../common/Types';
import { BILI_API_BASE, BILI_PASS_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { md5Hex } from '../net/Md5';
import { PrefsStore } from '../storage/PrefsStore';

const ANDROID_LOGIN_APP_KEY: string = '783bbb7264451d82';
const ANDROID_LOGIN_APP_SEC: string = '2653583c8873dea268ab9386918b1d65';
const ANDROID_API_APP_KEY: string = '1d8b6e7d45233436';
const ANDROID_API_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';
const APP_LOGIN_UA: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2';

function signAppKeyParams(
  params: Record<string, string>,
  appKey: string,
  appSec: string
): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = appKey;
  out['ts'] = String(Math.floor(Date.now() / 1000));
  const sorted: string[] = Object.keys(out).sort();
  const parts: string[] = [];
  for (let i = 0; i < sorted.length; i++) {
    const k: string = sorted[i];
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
  }
  out['sign'] = md5Hex(parts.join('&') + appSec);
  return out;
}

type AppKeyVerifyStatus = 'valid' | 'rejected' | 'network_err';

export type ProfileAuthState = 'logged_in' | 'logged_out' | 'transient_error';
export type RawCookieVerifyStatus = 'valid' | 'invalid' | 'network_error';

export interface ProfileFetchResult {
  profile: AccountProfile;
  authState: ProfileAuthState;
}

export type QrLoginMode = 'web' | 'app';

export interface QrGenerateResult {
  ok: boolean;
  url: string;
  qrcodeKey: string;
  message: string;
}

export interface QrPollResult {
  status: 'waiting' | 'scanned' | 'expired' | 'success' | 'error';
  message: string;
}

export interface LoginCaptchaResult {
  ok: boolean;
  token: string;
  gt: string;
  challenge: string;
  message: string;
}

export interface SmsSendResult {
  ok: boolean;
  captchaKey: string;
  message: string;
}

export interface SmsLoginResult {
  ok: boolean;
  message: string;
}

export function emptyAccountProfile(): AccountProfile {
  const p: AccountProfile = {
    isLogin: false,
    mid: 0,
    uname: '点击登录 B 站账号',
    face: '',
    level: 0,
    currentExp: 0,
    nextExp: 1,
    coins: 0,
    vipStatus: 0,
    vipLabel: '',
    following: 0,
    follower: 0,
    dynamicCount: 0
  };
  return p;
}

/**
 * B 站登录与账号状态接口（Web 扫码登录 + Cookie 导入 + 账号信息与统计）。
 */
export class BiliAuthApi {
  private static appAccessKeyPending: Promise<string> | null = null;
  private static appAccessKeyFailUntil: number = 0;
  private static appAccessKeyFailMid: number = 0;
  private static verifiedAppKeyMid: number = 0;
  private static verifiedAppKeyVal: string = '';
  private static verifiedAppKeyAt: number = 0;

  static clearSessionAppKeyCache(): void {
    BiliAuthApi.verifiedAppKeyMid = 0;
    BiliAuthApi.verifiedAppKeyVal = '';
    BiliAuthApi.verifiedAppKeyAt = 0;
    BiliAuthApi.appAccessKeyFailMid = 0;
    BiliAuthApi.appAccessKeyFailUntil = 0;
  }

  /** 解析并同步当前已登录账号的 mid（依次从 Cookie、本地缓存档案、/nav 恢复并回写 DedeUserID） */
  static async resolveLoggedInMid(): Promise<number> {
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    let mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      return mid;
    }
    const cachedProf: AccountProfile | null = PrefsStore.loadCachedProfile();
    if (cachedProf !== null && cachedProf.isLogin && cachedProf.mid > 0) {
      mid = Math.floor(cachedProf.mid);
      BiliHttp.setCookiePair('DedeUserID', String(mid));
      return mid;
    }
    await BiliHttp.getWbiMixinKey(true);
    mid = BiliHttp.cookieMid();
    return mid > 0 ? mid : 0;
  }

  /** 当 App 端推荐/Story 响应检测到静默降级或鉴权失效时，立即撤销本地 App 凭据并进入短暂冷却 */
  static invalidateAppAccessKey(reason: string): void {
    let mid: number = BiliHttp.cookieMid();
    if (mid <= 0) {
      const cachedProf: AccountProfile | null = PrefsStore.loadCachedProfile();
      if (cachedProf !== null && cachedProf.isLogin && cachedProf.mid > 0) {
        mid = Math.floor(cachedProf.mid);
      }
    }
    BiliAuthApi.clearSessionAppKeyCache();
    PrefsStore.clearAppAccessKey();
    BiliAuthApi.appAccessKeyFailMid = mid;
    BiliAuthApi.appAccessKeyFailUntil = Date.now() + 90 * 1000;
    DiagLog.record('AUTH', 'app_ak_invalidated ' + reason);
  }

  private static appPassportHeaders(): Record<string, string> {
    return {
      '__no_cookie__': '1',
      'user-agent': APP_LOGIN_UA,
      'buvid': BiliHttp.appBuvid(),
      'env': 'prod',
      'app-key': 'android64',
      'x-bili-aurora-zone': 'sh001'
    };
  }

  /**
   * 通过 oauth2/info + Android API 密钥（1d8b6e7d45233436）真实验证 access_key 与当前账号 mid 是否匹配，
   * 杜绝跨 appkey 凭据在 /x/v2/feed/index/story 被静默降级成未登录热门池。
   */
  private static async verifyAppAccessKeyStatus(
    accessKey: string,
    expectedMid: number
  ): Promise<AppKeyVerifyStatus> {
    const clean: string = accessKey.trim();
    if (clean === '' || expectedMid <= 0) {
      return 'rejected';
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/oauth2/info',
      signAppKeyParams({ 'access_key': clean }, ANDROID_API_APP_KEY, ANDROID_API_APP_SEC),
      BiliAuthApi.appPassportHeaders()
    );
    if (res.statusCode === 0 || res.statusCode >= 500) {
      return 'network_err';
    }
    if (!res.ok || res.raw === null) {
      DiagLog.record('AUTH', 'app_ak_verify reject code=' + String(res.code));
      return 'rejected';
    }
    const data = res.raw['data'] as Record<string, Object> | undefined;
    const midVal: number = data !== undefined ? Math.floor(Number(data['mid'] ?? 0)) : 0;
    if (midVal === expectedMid) {
      BiliAuthApi.verifiedAppKeyMid = expectedMid;
      BiliAuthApi.verifiedAppKeyVal = clean;
      BiliAuthApi.verifiedAppKeyAt = Date.now();
      return 'valid';
    }
    DiagLog.record('AUTH', 'app_ak_verify mid_mismatch got=' + String(midVal));
    return 'rejected';
  }

  private static extractAccessTokenFromPoll(pollData: Record<string, Object>): string {
    const direct: string = String(pollData['access_token'] ?? '').trim();
    if (direct !== '') {
      return direct;
    }
    const tokInfo = pollData['token_info'] as Record<string, Object> | undefined;
    if (tokInfo !== undefined) {
      return String(tokInfo['access_token'] ?? '').trim();
    }
    return '';
  }

  /**
   * 获取经过真实验证、且与 Android 粉版 API 密钥（1d8b6e7d45233436）配套的 App 端 access_key；
   * 仅接受来自 783bbb7264451d82 且通过 oauth2/info 校验的凭据，任何旧版 TV 密钥缓存或失败换取一律不放行。
   */
  static async ensureAppAccessKey(forceRefresh: boolean = false): Promise<string> {
    if (!BiliHttp.hasLoginCookie()) {
      BiliAuthApi.clearSessionAppKeyCache();
      return '';
    }
    const mid: number = await BiliAuthApi.resolveLoggedInMid();
    if (mid <= 0) {
      return '';
    }
    const csrf: string = BiliHttp.csrfToken();
    if (!forceRefresh) {
      const cached: string = PrefsStore.loadAppAccessKey(mid);
      if (cached !== '') {
        const issuer: string = PrefsStore.loadAppAccessKeyIssuer(mid);
        if (issuer === ANDROID_LOGIN_APP_KEY &&
          BiliAuthApi.verifiedAppKeyMid === mid &&
          BiliAuthApi.verifiedAppKeyVal === cached &&
          (Date.now() - BiliAuthApi.verifiedAppKeyAt) < 30 * 60 * 1000) {
          return cached;
        }
      } else if (BiliAuthApi.appAccessKeyFailMid === mid && Date.now() < BiliAuthApi.appAccessKeyFailUntil) {
        return '';
      }
    } else {
      BiliAuthApi.clearSessionAppKeyCache();
      PrefsStore.clearAppAccessKey();
    }
    if (BiliAuthApi.appAccessKeyPending !== null) {
      return BiliAuthApi.appAccessKeyPending;
    }
    BiliAuthApi.appAccessKeyPending = (async (): Promise<string> => {
      try {
        if (!forceRefresh) {
          const cached: string = PrefsStore.loadAppAccessKey(mid);
          const issuer: string = PrefsStore.loadAppAccessKeyIssuer(mid);
          if (cached !== '') {
            if (issuer !== ANDROID_LOGIN_APP_KEY) {
              // 清理历史版本由 TV appkey（4409e2ce8ffd12b8）换取的不兼容缓存，防止 Story 静默退化为游客热门
              PrefsStore.clearAppAccessKey();
              BiliAuthApi.clearSessionAppKeyCache();
              DiagLog.record('AUTH', 'app_ak purge_legacy issuer=' + (issuer !== '' ? issuer : 'legacy'));
            } else {
              let st: AppKeyVerifyStatus = await BiliAuthApi.verifyAppAccessKeyStatus(cached, mid);
              if (st === 'network_err') {
                await BiliAuthApi.delayMs(250);
                st = await BiliAuthApi.verifyAppAccessKeyStatus(cached, mid);
              }
              if (st === 'valid') {
                return cached;
              }
              if (st === 'network_err') {
                // oauth2/info 偶发弱网抖动时不丢弃已通过 Android 登录签发的本地凭据，由后续业务响应自带的 mid 退化检测实时把关
                DiagLog.record('AUTH', 'app_ak verify_net_err use_cached mid=' + String(mid));
                return cached;
              }
              PrefsStore.clearAppAccessKey();
              BiliAuthApi.clearSessionAppKeyCache();
            }
          }
          if (BiliAuthApi.appAccessKeyFailMid === mid && Date.now() < BiliAuthApi.appAccessKeyFailUntil) {
            return '';
          }
        }
        if (csrf === '') {
          return '';
        }
        await BiliHttp.ensureBuvid();
        const authRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/qrcode/auth_code',
          signAppKeyParams({
            'local_id': '0',
            'mobi_app': 'android',
            'platform': 'android'
          }, ANDROID_LOGIN_APP_KEY, ANDROID_LOGIN_APP_SEC),
          undefined,
          BiliAuthApi.appPassportHeaders()
        );
        if (!authRes.ok || authRes.raw === null) {
          BiliAuthApi.appAccessKeyFailMid = mid;
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 60 * 1000;
          DiagLog.record('AUTH', 'app_ak auth_code fail code=' + String(authRes.code));
          return '';
        }
        const authData = authRes.raw['data'] as Record<string, Object> | undefined;
        const authCode: string = authData !== undefined ? String(authData['auth_code'] ?? '').trim() : '';
        if (authCode === '') {
          BiliAuthApi.appAccessKeyFailMid = mid;
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 60 * 1000;
          return '';
        }
        const confirmRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/h5/qrcode/confirm',
          {
            'auth_code': authCode,
            'build': '8430300',
            'csrf': csrf,
            'scanning_type': '1'
          },
          undefined,
          { 'referer': 'https://www.bilibili.com/' }
        );
        if (!confirmRes.ok) {
          BiliAuthApi.appAccessKeyFailMid = mid;
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 90 * 1000;
          DiagLog.record('AUTH', 'app_ak confirm fail code=' + String(confirmRes.code));
          return '';
        }
        const pollRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/qrcode/poll',
          signAppKeyParams({
            'auth_code': authCode,
            'local_id': '0',
            'mobi_app': 'android',
            'platform': 'android'
          }, ANDROID_LOGIN_APP_KEY, ANDROID_LOGIN_APP_SEC),
          undefined,
          BiliAuthApi.appPassportHeaders()
        );
        if (!pollRes.ok || pollRes.raw === null) {
          BiliAuthApi.appAccessKeyFailMid = mid;
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 90 * 1000;
          DiagLog.record('AUTH', 'app_ak poll fail code=' + String(pollRes.code));
          return '';
        }
        const pollData = pollRes.raw['data'] as Record<string, Object> | undefined;
        const token: string = pollData !== undefined ? BiliAuthApi.extractAccessTokenFromPoll(pollData) : '';
        if (token !== '') {
          const verifyStatus: AppKeyVerifyStatus = await BiliAuthApi.verifyAppAccessKeyStatus(token, mid);
          if (verifyStatus === 'valid') {
            PrefsStore.saveAppAccessKey(mid, token, ANDROID_LOGIN_APP_KEY);
            BiliAuthApi.appAccessKeyFailMid = 0;
            BiliAuthApi.appAccessKeyFailUntil = 0;
            DiagLog.record('AUTH', 'app_ak ok verified mid=' + String(mid));
            return token;
          }
        }
        BiliAuthApi.appAccessKeyFailMid = mid;
        BiliAuthApi.appAccessKeyFailUntil = Date.now() + 90 * 1000;
        return '';
      } catch (_e) {
        BiliAuthApi.appAccessKeyFailMid = mid;
        BiliAuthApi.appAccessKeyFailUntil = Date.now() + 60 * 1000;
        return '';
      } finally {
        BiliAuthApi.appAccessKeyPending = null;
      }
    })();
    return BiliAuthApi.appAccessKeyPending;
  }

  /** 后台静默补齐 App access_key（不阻塞登录主流程，内部自带并发去重与异常兜底） */
  static triggerBackgroundAppAccessKey(): void {
    void (async (): Promise<void> => {
      try {
        await BiliAuthApi.ensureAppAccessKey();
      } catch (_e) {
      }
    })();
  }

  /**
   * 生成标准 Web 登录二维码（默认模式，避免触发官方 App 扫码高风控拦截）。
   * 登录成功后在后台通过 ensureAppAccessKey() 静默补齐 App access_key。
   */
  static async generateWebQr(): Promise<QrGenerateResult> {
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/web/qrcode/generate',
      undefined,
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (res.ok && res.raw !== null) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      if (data !== undefined) {
        const url: string = String(data['url'] ?? '').trim();
        const key: string = String(data['qrcode_key'] ?? '').trim();
        if (url !== '' && key !== '') {
          DiagLog.record('AUTH', 'web_qr_gen ok ' + DiagLog.cleanUrl(url));
          return { ok: true, url: url, qrcodeKey: key, message: '' };
        }
      }
    }
    const msg: string = res.message !== '' ? res.message : '获取标准网页二维码失败';
    DiagLog.record('AUTH', 'web_qr_gen fail code=' + String(res.code));
    return { ok: false, url: '', qrcodeKey: '', message: msg };
  }

  /**
   * 备选：手动切换 App 授权扫码（/x/passport-tv-login/qrcode/auth_code），
   * 一次扫码同时取得 Web Cookie 与原生 App access_key。
   */
  static async generateAppQr(): Promise<QrGenerateResult> {
    await BiliHttp.ensureBuvid();
    const appRes: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_PASS_BASE + '/x/passport-tv-login/qrcode/auth_code',
      signAppKeyParams({
        'local_id': '0',
        'mobi_app': 'android',
        'platform': 'android'
      }, ANDROID_LOGIN_APP_KEY, ANDROID_LOGIN_APP_SEC),
      undefined,
      BiliAuthApi.appPassportHeaders()
    );
    if (appRes.ok && appRes.raw !== null) {
      const data = appRes.raw['data'] as Record<string, Object> | undefined;
      if (data !== undefined) {
        const url: string = String(data['url'] ?? '').trim();
        const authCode: string = String(data['auth_code'] ?? '').trim();
        if (url !== '' && authCode !== '') {
          DiagLog.record('AUTH', 'app_qr_gen ok ' + DiagLog.cleanUrl(url));
          return { ok: true, url: url, qrcodeKey: 'app:' + authCode, message: '' };
        }
      }
    }
    const msg: string = appRes.message !== '' ? appRes.message : '获取 App 授权二维码失败';
    DiagLog.record('AUTH', 'app_qr_gen fail code=' + String(appRes.code));
    return { ok: false, url: '', qrcodeKey: '', message: msg };
  }

  private static async pollAppQr(authCode: string): Promise<QrPollResult> {
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_PASS_BASE + '/x/passport-tv-login/qrcode/poll',
      signAppKeyParams({
        'auth_code': authCode,
        'local_id': '0',
        'mobi_app': 'android',
        'platform': 'android'
      }, ANDROID_LOGIN_APP_KEY, ANDROID_LOGIN_APP_SEC),
      undefined,
      BiliAuthApi.appPassportHeaders()
    );
    if (res.raw === null) {
      return { status: 'error', message: res.message !== '' ? res.message : '网络异常' };
    }
    if (res.code === 86039) {
      return { status: 'waiting', message: '等待使用 B 站 App 扫码' };
    }
    if (res.code === 86090) {
      return { status: 'scanned', message: '已扫码，请在手机上确认登录' };
    }
    if (res.code === 86038) {
      return { status: 'expired', message: '二维码已失效，点击刷新' };
    }
    if (res.code === 0) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      if (data === undefined) {
        return { status: 'error', message: '返回数据异常' };
      }
      const cookieInfo = data['cookie_info'] as Record<string, Object> | undefined;
      const cookieArr = cookieInfo !== undefined ? cookieInfo['cookies'] : undefined;
      if (Array.isArray(cookieArr)) {
        const batch: Record<string, string> = {};
        for (let i = 0; i < cookieArr.length; i++) {
          const item = cookieArr[i] as Record<string, Object> | undefined;
          if (item !== undefined) {
            const cname: string = String(item['name'] ?? '').trim();
            const cval: string = String(item['value'] ?? '').trim();
            if (cname !== '' && cval !== '') {
              batch[cname] = cval;
            }
          }
        }
        BiliHttp.setCookiePairs(batch, true);
      }
      const tokenInfo = data['token_info'] as Record<string, Object> | undefined;
      const accessToken: string = BiliAuthApi.extractAccessTokenFromPoll(data);
      const refreshTok: string = String(data['refresh_token'] ?? (tokenInfo !== undefined ? tokenInfo['refresh_token'] : '') ?? '').trim();
      const rawMid: number = Math.floor(Number(data['mid'] ?? (tokenInfo !== undefined ? tokenInfo['mid'] : 0) ?? 0));
      const finalMid: number = rawMid > 0 ? rawMid : BiliHttp.cookieMid();
      if (refreshTok !== '') {
        PrefsStore.saveRefreshToken(refreshTok);
      }
      if (accessToken !== '' && finalMid > 0) {
        PrefsStore.saveAppAccessKey(finalMid, accessToken, ANDROID_LOGIN_APP_KEY);
        BiliAuthApi.verifiedAppKeyMid = finalMid;
        BiliAuthApi.verifiedAppKeyVal = accessToken;
        BiliAuthApi.verifiedAppKeyAt = Date.now();
        BiliAuthApi.appAccessKeyFailUntil = 0;
        DiagLog.record('AUTH', 'app_qr_login ok mid=' + String(finalMid));
      }
      if (BiliHttp.hasLoginCookie()) {
        return { status: 'success', message: '登录成功' };
      }
      return { status: 'error', message: '登录凭据写入失败，请重试' };
    }
    return { status: 'error', message: res.message !== '' ? res.message : '扫码状态异常' };
  }

  static async pollWebQr(qrcodeKey: string): Promise<QrPollResult> {
    await BiliHttp.ensureBuvid();
    if (qrcodeKey.startsWith('app:')) {
      return await BiliAuthApi.pollAppQr(qrcodeKey.substring(4));
    }
    const prevSess: string = BiliHttp.getCookie('SESSDATA');
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/web/qrcode/poll',
      { 'qrcode_key': qrcodeKey },
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (res.raw === null) {
      return { status: 'error', message: res.message !== '' ? res.message : '网络异常' };
    }
    const data = res.raw['data'] as Record<string, Object> | undefined;
    if (data === undefined) {
      return { status: 'error', message: '返回数据异常' };
    }
    const code: number = Number(data['code'] ?? -1);
    if (code === 0) {
      // 同时从回调 URL 兜底解析 SESSDATA / bili_jct / DedeUserID，防止某些环境下 Set-Cookie 缺失或仅刷新了部分字段：
      // SESSDATA 若刚由 Set-Cookie 刷新则保留原编码不覆盖；其余 auth 字段（尤其 bili_jct）始终允许同步最新值，杜绝新 SESSDATA 配旧 bili_jct 触发 -111
      const capturedFreshSess: boolean = BiliHttp.hasLoginCookie() && BiliHttp.getCookie('SESSDATA') !== prevSess;
      const jumpUrl: string = String(data['url'] ?? '');
      BiliAuthApi.extractCookiesFromUrl(jumpUrl, !capturedFreshSess, true);
      const refreshTok: string = String(data['refresh_token'] ?? '').trim();
      if (refreshTok !== '') {
        PrefsStore.saveRefreshToken(refreshTok);
      }
      BiliAuthApi.clearSessionAppKeyCache();
      DiagLog.record('AUTH', 'web_qr_login ok mid=' + String(BiliHttp.cookieMid()) + ' csrf=' + (BiliHttp.csrfToken() !== '' ? '1' : '0'));
      BiliAuthApi.triggerBackgroundAppAccessKey();
      return { status: 'success', message: '登录成功' };
    }
    if (code === 86101) {
      return { status: 'waiting', message: '等待使用 B 站 App 扫码' };
    }
    if (code === 86090) {
      return { status: 'scanned', message: '已扫码，请在手机上确认登录' };
    }
    if (code === 86038) {
      return { status: 'expired', message: '二维码已失效，点击刷新' };
    }
    return { status: 'error', message: String(data['message'] ?? '扫码状态异常') };
  }

  /** 拉取手机号短信登录所需 GeeTest 人机校验参数（由用户在可视 Web 内手动完成校验） */
  static async fetchLoginCaptcha(): Promise<LoginCaptchaResult> {
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/captcha',
      { 'source': 'main_web' },
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (res.ok && res.raw !== null) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      if (data !== undefined) {
        const token: string = String(data['token'] ?? '');
        const geetest = data['geetest'] as Record<string, Object> | undefined;
        const gt: string = geetest !== undefined ? String(geetest['gt'] ?? '') : '';
        const challenge: string = geetest !== undefined ? String(geetest['challenge'] ?? '') : '';
        if (token !== '' && gt !== '' && challenge !== '') {
          return { ok: true, token: token, gt: gt, challenge: challenge, message: '' };
        }
      }
    }
    return {
      ok: false,
      token: '',
      gt: '',
      challenge: '',
      message: res.message !== '' ? res.message : '获取安全验证参数失败'
    };
  }

  /** 发送 B 站 Web 端手机短信登录验证码 */
  static async sendWebSmsCode(
    cid: string,
    tel: string,
    token: string,
    challenge: string,
    validate: string,
    seccode: string
  ): Promise<SmsSendResult> {
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_PASS_BASE + '/x/passport-login/web/sms/send',
      {
        'cid': cid.trim() !== '' ? cid.trim() : '86',
        'tel': tel.trim(),
        'source': 'main_web',
        'token': token,
        'challenge': challenge,
        'validate': validate,
        'seccode': seccode
      }
    );
    if (res.ok && res.raw !== null) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      const key: string = data !== undefined ? String(data['captcha_key'] ?? '') : '';
      if (key !== '') {
        return { ok: true, captchaKey: key, message: '验证码已发送' };
      }
    }
    return {
      ok: false,
      captchaKey: '',
      message: res.message !== '' ? res.message : ('发送验证码失败（code ' + res.code + '）')
    };
  }

  /** 使用手机号 + 短信验证码完成登录并自动保存 Cookie */
  static async loginWithWebSms(
    cid: string,
    tel: string,
    code: string,
    captchaKey: string
  ): Promise<SmsLoginResult> {
    const prevSess: string = BiliHttp.getCookie('SESSDATA');
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_PASS_BASE + '/x/passport-login/web/sms/login',
      {
        'cid': cid.trim() !== '' ? cid.trim() : '86',
        'tel': tel.trim(),
        'code': code.trim(),
        'source': 'main_web',
        'captcha_key': captchaKey,
        'keep': 'true'
      }
    );
    if (res.ok && res.raw !== null) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      if (data !== undefined) {
        const statusNum: number = Number(data['status'] ?? 0);
        const jumpUrl: string = String(data['url'] ?? '');
        if (jumpUrl !== '') {
          const capturedFreshSess: boolean = BiliHttp.hasLoginCookie() && BiliHttp.getCookie('SESSDATA') !== prevSess;
          BiliAuthApi.extractCookiesFromUrl(jumpUrl, !capturedFreshSess, true);
        }
        const refreshTok: string = String(data['refresh_token'] ?? '').trim();
        if (refreshTok !== '') {
          PrefsStore.saveRefreshToken(refreshTok);
        }
        if (statusNum === 0 && BiliHttp.hasLoginCookie()) {
          BiliAuthApi.clearSessionAppKeyCache();
          return { ok: true, message: '登录成功' };
        }
        const subMsg: string = String(data['message'] ?? '');
        if (subMsg !== '') {
          return { ok: false, message: subMsg };
        }
      }
      if (BiliHttp.hasLoginCookie()) {
        BiliAuthApi.clearSessionAppKeyCache();
        return { ok: true, message: '登录成功' };
      }
    }
    return {
      ok: false,
      message: res.message !== '' ? res.message : ('登录失败（code ' + res.code + '）')
    };
  }

  private static extractCookiesFromUrl(
    url: string,
    overwriteSess: boolean = false,
    overwriteOtherAuth: boolean = true
  ): void {
    const qIdx: number = url.indexOf('?');
    if (qIdx < 0) {
      return;
    }
    const query: string = url.substring(qIdx + 1);
    const pairs: string[] = query.split('&');
    const keep: string[] = ['SESSDATA', 'bili_jct', 'DedeUserID', 'DedeUserID__ckMd5', 'sid'];
    const sessBatch: Record<string, string> = {};
    const otherBatch: Record<string, string> = {};
    let hasSess: boolean = false;
    let hasOther: boolean = false;
    for (let i = 0; i < pairs.length; i++) {
      const eq: number = pairs[i].indexOf('=');
      if (eq > 0) {
        let k: string = pairs[i].substring(0, eq);
        let v: string = pairs[i].substring(eq + 1);
        try {
          k = decodeURIComponent(k);
          v = decodeURIComponent(v);
        } catch (_de) {
        }
        if (keep.indexOf(k) >= 0 && v !== '') {
          if (k === 'SESSDATA') {
            sessBatch[k] = v.replace(/,/g, '%2C');
            hasSess = true;
          } else {
            otherBatch[k] = v;
            hasOther = true;
          }
        }
      }
    }
    if (hasSess) {
      BiliHttp.setCookiePairs(sessBatch, overwriteSess);
    }
    if (hasOther) {
      BiliHttp.setCookiePairs(otherBatch, overwriteOtherAuth);
    }
  }

  private static isTransientNavFailure(res: HttpJsonResult): boolean {
    if (res.raw === null) {
      return true;
    }
    if (res.statusCode === 0 || res.statusCode === 412 || res.statusCode >= 500) {
      return true;
    }
    if (res.code === -352 || res.code === -1 || res.code === -412) {
      return true;
    }
    return false;
  }

  private static delayMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  static async fetchProfileWithStatus(): Promise<ProfileFetchResult> {
    const profile: AccountProfile = emptyAccountProfile();
    if (!BiliHttp.hasLoginCookie()) {
      return { profile: profile, authState: 'logged_out' };
    }
    await BiliHttp.ensureBuvid();
    let res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
    const firstTransient: boolean = BiliAuthApi.isTransientNavFailure(res);
    const firstData: Record<string, Object> | undefined =
      res.raw !== null ? (res.raw['data'] as Record<string, Object> | undefined) : undefined;
    const firstNotLogin: boolean = !firstTransient && (res.code === -101 ||
      (firstData !== undefined && firstData['isLogin'] !== true));
    if (firstTransient || firstNotLogin) {
      // 网络波动、冷启动风控或偶发边界节点抖动时自动重试一次，杜绝误判掉登录
      await BiliAuthApi.delayMs(300);
      await BiliHttp.ensureBuvid();
      res = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
    }
    if (BiliAuthApi.isTransientNavFailure(res)) {
      return { profile: profile, authState: 'transient_error' };
    }
    if (!res.ok || res.raw === null) {
      return {
        profile: profile,
        authState: res.code === -101 ? 'logged_out' : 'transient_error'
      };
    }
    const data = res.raw['data'] as Record<string, Object> | undefined;
    if (data === undefined || data['isLogin'] !== true) {
      return { profile: profile, authState: 'logged_out' };
    }
    profile.isLogin = true;
    profile.mid = Number(data['mid'] ?? 0);
    if (profile.mid > 0 && BiliHttp.cookieMid() !== Math.floor(profile.mid)) {
      BiliHttp.setCookiePair('DedeUserID', String(Math.floor(profile.mid)));
    }
    profile.uname = String(data['uname'] ?? '');
    profile.face = Format.imgUrl(String(data['face'] ?? ''), 160);
    profile.coins = Number(data['money'] ?? 0);
    profile.vipStatus = Number(data['vipStatus'] ?? 0);
    const vipLabelObj = data['vip_label'] as Record<string, Object> | undefined;
    if (vipLabelObj !== undefined) {
      profile.vipLabel = String(vipLabelObj['text'] ?? '');
    }
    const lvObj = data['level_info'] as Record<string, Object> | undefined;
    if (lvObj !== undefined) {
      profile.level = Number(lvObj['current_level'] ?? 0);
      profile.currentExp = Number(lvObj['current_exp'] ?? 0);
      const nextRaw = lvObj['next_exp'];
      profile.nextExp = typeof nextRaw === 'number' && nextRaw > 0 ? nextRaw : Math.max(1, profile.currentExp);
    }

    const statRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav/stat');
    if (statRes.ok && statRes.raw !== null) {
      const s = statRes.raw['data'] as Record<string, Object> | undefined;
      if (s !== undefined) {
        profile.following = Number(s['following'] ?? 0);
        profile.follower = Number(s['follower'] ?? 0);
        profile.dynamicCount = Number(s['dynamic_count'] ?? 0);
      }
    }
    PrefsStore.saveCachedProfile(profile);
    return { profile: profile, authState: 'logged_in' };
  }

  static async fetchProfile(): Promise<AccountProfile> {
    const r: ProfileFetchResult = await BiliAuthApi.fetchProfileWithStatus();
    return r.profile;
  }

  /** 彻底清理 ArkWeb 持久态与无痕态的 Cookie 与 WebStorage，防止退出后网页登录残留旧凭据自动跳转 */
  static clearWebSessionData(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync(false);
    } catch (_e) {
    }
    try {
      webview.WebCookieManager.clearAllCookiesSync(true);
    } catch (_e) {
    }
    try {
      webview.WebCookieManager.clearSessionCookieSync();
    } catch (_e) {
    }
    try {
      webview.WebCookieManager.saveCookieSync();
    } catch (_e) {
    }
    try {
      webview.WebStorage.deleteAllData(false);
    } catch (_e) {
    }
    try {
      webview.WebStorage.deleteAllData(true);
    } catch (_e) {
    }
  }

  /**
   * 独立校验候选 Cookie 串在 B 站服务端是否真实处于有效登录态（不污染当前 BiliHttp 会话 Cookie），
   * 防止 ArkWeb 残留或已注销的 SESSDATA 触发伪登录跳转。
   */
  static async verifyRawCookieLogin(rawCookie: string): Promise<RawCookieVerifyStatus> {
    const parsed: Map<string, string> = new Map<string, string>();
    const parts: string[] = rawCookie.split(';');
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const k: string = p.substring(0, eq).trim();
      let v: string = p.substring(eq + 1).trim();
      if (v.length >= 2 &&
        ((v.startsWith('"') && v.endsWith('"')) || (v.startsWith("'") && v.endsWith("'")))) {
        v = v.substring(1, v.length - 1).trim();
      }
      if (k === 'SESSDATA' && v.indexOf(',') >= 0) {
        v = v.replace(/,/g, '%2C');
      }
      const low: string = v.toLowerCase();
      if (k !== '' && v !== '' && low !== 'deleted' && low !== 'null' && low !== 'undefined') {
        parsed.set(k, v);
      }
    }
    const sess: string = parsed.get('SESSDATA') ?? '';
    if (sess === '') {
      return 'invalid';
    }
    await BiliHttp.ensureBuvid();
    const b3: string = BiliHttp.getCookie('buvid3');
    const b4: string = BiliHttp.getCookie('buvid4');
    const bNut: string = BiliHttp.getCookie('b_nut');
    if (!parsed.has('buvid3') && b3 !== '') {
      parsed.set('buvid3', b3);
    }
    if (!parsed.has('buvid4') && b4 !== '') {
      parsed.set('buvid4', b4);
    }
    if (!parsed.has('b_nut') && bNut !== '') {
      parsed.set('b_nut', bNut);
    }
    const headerParts: string[] = [];
    parsed.forEach((val: string, key: string) => {
      headerParts.push(key + '=' + val);
    });
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/nav',
      undefined,
      {
        '__no_cookie__': '1',
        'cookie': headerParts.join('; ')
      }
    );
    if (BiliAuthApi.isTransientNavFailure(res)) {
      return 'network_error';
    }
    if (!res.ok || res.raw === null) {
      return res.code === -101 ? 'invalid' : 'network_error';
    }
    const data = res.raw['data'] as Record<string, Object> | undefined;
    if (data !== undefined && data['isLogin'] === true && Number(data['mid'] ?? 0) > 0) {
      return 'valid';
    }
    return 'invalid';
  }

  static async logout(): Promise<void> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf !== '') {
      await BiliHttp.postFormJson(BILI_PASS_BASE + '/login/exit/v2', { 'biliCSRF': csrf });
    }
    BiliAuthApi.clearSessionAppKeyCache();
    BiliHttp.clearAuthCookies(true);
    BiliAuthApi.clearWebSessionData();
  }
}
