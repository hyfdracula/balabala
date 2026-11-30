import { Format } from '../../common/Format';
import { AccountProfile } from '../../common/Types';
import { BILI_API_BASE, BILI_PASS_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';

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
      const jumpUrl: string = String(data['url'] ?? '');
      BiliAuthApi.extractCookiesFromUrl(jumpUrl);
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

  private static extractCookiesFromUrl(url: string): void {
    const qIdx: number = url.indexOf('?');
    if (qIdx < 0) {
      return;
    }
    const query: string = url.substring(qIdx + 1);
    const pairs: string[] = query.split('&');
    const keep: string[] = ['SESSDATA', 'bili_jct', 'DedeUserID', 'DedeUserID__ckMd5', 'sid'];
    for (let i = 0; i < pairs.length; i++) {
      const eq: number = pairs[i].indexOf('=');
      if (eq > 0) {
        const k: string = decodeURIComponent(pairs[i].substring(0, eq));
        const v: string = decodeURIComponent(pairs[i].substring(eq + 1));
        if (keep.indexOf(k) >= 0 && v !== '') {
          BiliHttp.setCookiePair(k, v);
        }
      }
    }
  }

  static async fetchProfile(): Promise<AccountProfile> {
    const profile: AccountProfile = emptyAccountProfile();
    if (!BiliHttp.hasLoginCookie()) {
      return profile;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
    if (!res.ok || res.raw === null) {
      return profile;
    }
    const data = res.raw['data'] as Record<string, Object> | undefined;
    if (data === undefined || data['isLogin'] !== true) {
      return profile;
    }
    profile.isLogin = true;
    profile.mid = Number(data['mid'] ?? 0);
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
    return profile;
  }

  static async logout(): Promise<void> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf !== '') {
      await BiliHttp.postFormJson(BILI_PASS_BASE + '/login/exit/v2', { 'biliCSRF': csrf });
    }
    BiliHttp.clearAuthCookies();
  }
}
