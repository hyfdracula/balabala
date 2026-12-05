import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { AccountProfile } from '../../common/Types';
import { BILI_API_BASE, BILI_PASS_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { md5Hex } from '../net/Md5';
import { PrefsStore } from '../storage/PrefsStore';

const TV_APP_KEY: string = '4409e2ce8ffd12b8';
const TV_APP_SEC: string = '59b43e04ad6965f34319062b478f83dd';

function signTvParams(params: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = TV_APP_KEY;
  out['ts'] = String(Math.floor(Date.now() / 1000));
  const sorted: string[] = Object.keys(out).sort();
  const parts: string[] = [];
  for (let i = 0; i < sorted.length; i++) {
    const k: string = sorted[i];
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
  }
  out['sign'] = md5Hex(parts.join('&') + TV_APP_SEC);
  return out;
}

export type ProfileAuthState = 'logged_in' | 'logged_out' | 'transient_error';

export interface ProfileFetchResult {
  profile: AccountProfile;
  authState: ProfileAuthState;
}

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

  /**
   * 使用当前已登录 Web Cookie（SESSDATA + bili_jct）自动换取并持久化 App 端 access_key，
   * 供 app.bilibili.com/x/v2/feed/index/story（原生竖屏个性化流）与 App 端推荐流鉴权使用。
   */
  static async ensureAppAccessKey(forceRefresh: boolean = false): Promise<string> {
    if (!BiliHttp.hasLoginCookie()) {
      return '';
    }
    const mid: number = BiliHttp.cookieMid();
    const csrf: string = BiliHttp.csrfToken();
    if (mid <= 0 || csrf === '') {
      return '';
    }
    if (!forceRefresh) {
      const cached: string = PrefsStore.loadAppAccessKey(mid);
      if (cached !== '') {
        return cached;
      }
      if (Date.now() < BiliAuthApi.appAccessKeyFailUntil) {
        return '';
      }
    } else {
      PrefsStore.clearAppAccessKey();
    }
    if (BiliAuthApi.appAccessKeyPending !== null) {
      return BiliAuthApi.appAccessKeyPending;
    }
    BiliAuthApi.appAccessKeyPending = (async (): Promise<string> => {
      try {
        await BiliHttp.ensureBuvid();
        const authRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/qrcode/auth_code',
          signTvParams({ 'local_id': '0' })
        );
        if (!authRes.ok || authRes.raw === null) {
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
          DiagLog.record('AUTH', 'app_ak auth_code fail code=' + String(authRes.code));
          return '';
        }
        const authData = authRes.raw['data'] as Record<string, Object> | undefined;
        const authCode: string = authData !== undefined ? String(authData['auth_code'] ?? '').trim() : '';
        if (authCode === '') {
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
          return '';
        }
        const confirmRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/h5/qrcode/confirm',
          {
            'auth_code': authCode,
            'build': '7082000',
            'csrf': csrf,
            'scanning_type': '1'
          },
          undefined,
          { 'referer': 'https://www.bilibili.com/' }
        );
        if (!confirmRes.ok) {
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
          DiagLog.record('AUTH', 'app_ak confirm fail code=' + String(confirmRes.code));
          return '';
        }
        const pollRes: HttpJsonResult = await BiliHttp.postFormJson(
          BILI_PASS_BASE + '/x/passport-tv-login/qrcode/poll',
          signTvParams({
            'auth_code': authCode,
            'local_id': '0'
          })
        );
        if (!pollRes.ok || pollRes.raw === null) {
          BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
          DiagLog.record('AUTH', 'app_ak poll fail code=' + String(pollRes.code));
          return '';
        }
        const pollData = pollRes.raw['data'] as Record<string, Object> | undefined;
        const token: string = pollData !== undefined ? String(pollData['access_token'] ?? '').trim() : '';
        if (token !== '') {
          PrefsStore.saveAppAccessKey(mid, token);
          BiliAuthApi.appAccessKeyFailUntil = 0;
          DiagLog.record('AUTH', 'app_ak ok mid=' + String(mid));
          return token;
        }
        BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
        return '';
      } catch (_e) {
        BiliAuthApi.appAccessKeyFailUntil = Date.now() + 5 * 60 * 1000;
        return '';
      } finally {
        BiliAuthApi.appAccessKeyPending = null;
      }
    })();
    return BiliAuthApi.appAccessKeyPending;
  }

  static async generateWebQr(): Promise<QrGenerateResult> {
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/web/qrcode/generate'
    );
    if (res.ok && res.raw !== null) {
      const data = res.raw['data'] as Record<string, Object> | undefined;
      if (data !== undefined) {
        const url: string = String(data['url'] ?? '');
        const key: string = String(data['qrcode_key'] ?? '');
        if (url !== '' && key !== '') {
          return { ok: true, url: url, qrcodeKey: key, message: '' };
        }
      }
    }
    return { ok: false, url: '', qrcodeKey: '', message: res.message !== '' ? res.message : '获取二维码失败' };
  }

  static async pollWebQr(qrcodeKey: string): Promise<QrPollResult> {
    const prevSess: string = BiliHttp.getCookie('SESSDATA');
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_PASS_BASE + '/x/passport-login/web/qrcode/poll',
      { 'qrcode_key': qrcodeKey }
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
      // 同时从回调 URL 兜底解析 SESSDATA / bili_jct / DedeUserID，防止某些环境下 Set-Cookie 缺失
      // 若本次响应 Set-Cookie 已写入新 SESSDATA，仅补全缺失字段，严禁覆盖原编码
      const capturedFreshSess: boolean = BiliHttp.hasLoginCookie() && BiliHttp.getCookie('SESSDATA') !== prevSess;
      const jumpUrl: string = String(data['url'] ?? '');
      BiliAuthApi.extractCookiesFromUrl(jumpUrl, !capturedFreshSess);
      const refreshTok: string = String(data['refresh_token'] ?? '').trim();
      if (refreshTok !== '') {
        PrefsStore.saveRefreshToken(refreshTok);
      }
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
          BiliAuthApi.extractCookiesFromUrl(jumpUrl, !capturedFreshSess);
        }
        const refreshTok: string = String(data['refresh_token'] ?? '').trim();
        if (refreshTok !== '') {
          PrefsStore.saveRefreshToken(refreshTok);
        }
        if (statusNum === 0 && BiliHttp.hasLoginCookie()) {
          return { ok: true, message: '登录成功' };
        }
        const subMsg: string = String(data['message'] ?? '');
        if (subMsg !== '') {
          return { ok: false, message: subMsg };
        }
      }
      if (BiliHttp.hasLoginCookie()) {
        return { ok: true, message: '登录成功' };
      }
    }
    return {
      ok: false,
      message: res.message !== '' ? res.message : ('登录失败（code ' + res.code + '）')
    };
  }

  private static extractCookiesFromUrl(url: string, overwriteExisting: boolean = false): void {
    const qIdx: number = url.indexOf('?');
    if (qIdx < 0) {
      return;
    }
    const query: string = url.substring(qIdx + 1);
    const pairs: string[] = query.split('&');
    const keep: string[] = ['SESSDATA', 'bili_jct', 'DedeUserID', 'DedeUserID__ckMd5', 'sid'];
    const batch: Record<string, string> = {};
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
          batch[k] = k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v;
        }
      }
    }
    BiliHttp.setCookiePairs(batch, overwriteExisting);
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

  static async logout(): Promise<void> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf !== '') {
      await BiliHttp.postFormJson(BILI_PASS_BASE + '/login/exit/v2', { 'biliCSRF': csrf });
    }
    BiliHttp.clearAuthCookies(true);
  }
}
