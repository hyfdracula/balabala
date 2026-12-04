import { Format } from '../../common/Format';
import { AccountProfile } from '../../common/Types';
import { BILI_API_BASE, BILI_PASS_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { PrefsStore } from '../storage/PrefsStore';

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
