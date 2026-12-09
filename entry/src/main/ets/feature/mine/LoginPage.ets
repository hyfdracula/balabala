import { webview } from '@kit.ArkWeb';
import { FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AccountProfile, SavedAccountEntry } from '../../common/Types';
import {
  BiliAuthApi,
  LoginCaptchaResult,
  QrGenerateResult,
  QrPollResult,
  RawCookieVerifyStatus,
  SmsLoginResult,
  SmsSendResult
} from '../../core/api/BiliAuthApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

const LOGIN_MODE_TABS: SegmentOption[] = [
  { id: 'qr', label: '扫码登录' },
  { id: 'sms', label: '手机号登录' },
  { id: 'web', label: '网页登录' }
];

const WEB_LOGIN_URL: string = 'https://passport.bilibili.com/h5-app/passport/login';

interface CountryCodeOpt {
  cid: string;
  label: string;
}

const COUNTRY_CODES: CountryCodeOpt[] = [
  { cid: '86', label: '+86 中国大陆' },
  { cid: '852', label: '+852 中国香港' },
  { cid: '853', label: '+853 中国澳门' },
  { cid: '886', label: '+886 中国台湾' },
  { cid: '1', label: '+1 美国/加拿大' },
  { cid: '81', label: '+81 日本' }
];

class GeeTestBridge {
  private onOk: (challenge: string, validate: string, seccode: string) => void;
  private onErr: (msg: string) => void;

  constructor(
    onOk: (challenge: string, validate: string, seccode: string) => void,
    onErr: (msg: string) => void
  ) {
    this.onOk = onOk;
    this.onErr = onErr;
  }

  onVerified(challenge: string, validate: string, seccode: string): void {
    this.onOk(challenge, validate, seccode);
  }

  onFailed(msg: string): void {
    this.onErr(msg);
  }
}

function buildGeeTestHtml(gt: string, challenge: string): string {
  const safeGt: string = gt.replace(/[^a-zA-Z0-9_-]/g, '');
  const safeCh: string = challenge.replace(/[^a-zA-Z0-9_-]/g, '');
  return '<!DOCTYPE html><html><head><meta charset="utf-8"/>' +
    '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"/>' +
    '<style>html,body{margin:0;padding:16px;background:#fff;font-family:-apple-system,sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;min-height:240px;}' +
    '#box{width:100%;max-width:320px;display:flex;justify-content:center;}' +
    '#tip{margin-top:14px;font-size:13px;color:#666;text-align:center;}</style>' +
    '<script src="https://static.geetest.com/static/js/gt.0.4.9.js"></script></head><body>' +
    '<div id="box"></div><div id="tip">正在加载安全验证...</div><script>' +
    'function fail(m){document.getElementById("tip").innerText=m;if(window.biliGtBridge){window.biliGtBridge.onFailed(m);}}' +
    'if(typeof initGeetest==="function"){' +
    'initGeetest({gt:"' + safeGt + '",challenge:"' + safeCh + '",offline:false,new_captcha:true,product:"bind",width:"300px",https:true},function(obj){' +
    'obj.onReady(function(){document.getElementById("tip").innerText="请完成下方人机验证";obj.verify();});' +
    'obj.onSuccess(function(){var r=obj.getValidate();if(r&&window.biliGtBridge){window.biliGtBridge.onVerified(r.geetest_challenge,r.geetest_validate,r.geetest_seccode);}});' +
    'obj.onError(function(e){fail("验证加载异常");});' +
    'obj.onClose(function(){document.getElementById("tip").innerText="已取消，点击重新获取";});' +
    '});}else{fail("验证脚本加载失败");}' +
    '</script></body></html>';
}

/**
 * B 站多方式登录页：
 * - 扫码登录（原生 QRCode + 自动轮询）
 * - 手机号短信验证码登录（可视内嵌 GeeTest 人机验证 + 官方 Web SMS 登录接口）
 * - 官方 H5 网页登录兜底（ArkWeb 自动捕获登录态 Cookie）
 * - 可折叠 Cookie 导入与多账号快捷切换
 */
@Component
export struct LoginPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private loginMode: string = 'qr';
  @State private qrUrl: string = '';
  @State private qrKey: string = '';
  @State private statusText: string = '正在生成二维码...';
  @State private expired: boolean = false;
  @State private showCookieBox: boolean = false;
  @State private cookieInput: string = '';
  @State private savedAccounts: SavedAccountEntry[] = [];

  // 手机号验证码登录状态
  @State private countryCid: string = '86';
  @State private countryPickerOpen: boolean = false;
  @State private phoneInput: string = '';
  @State private smsCodeInput: string = '';
  @State private smsCaptchaKey: string = '';
  @State private smsCountdown: number = 0;
  @State private smsBusy: boolean = false;
  @State private smsStatusText: string = '';

  // GeeTest 可视验证半模态
  @State private gtSheetOpen: boolean = false;
  @State private gtToken: string = '';
  @State private gtId: string = '';
  @State private gtChallenge: string = '';
  private gtWebCtrl: webview.WebviewController = new webview.WebviewController();
  private gtBridge: GeeTestBridge | null = null;

  // 官方 H5 网页登录兜底（无痕会话隔离 + 服务端真实登录态校验，避免退出后残留旧 Cookie 自动跳转）
  private h5WebCtrl: webview.WebviewController = new webview.WebviewController();
  @State private h5Loading: boolean = false;
  @State private h5Syncing: boolean = false;
  private h5Captured: boolean = false;
  private h5LastRejectedSess: string = '';
  private pageDisposed: boolean = false;

  private pollTimer: number = -1;
  private smsTimer: number = -1;

  aboutToAppear(): void {
    this.savedAccounts = PrefsStore.loadSavedAccounts();
    this.gtBridge = new GeeTestBridge(
      (ch: string, val: string, sec: string) => {
        this.gtSheetOpen = false;
        void this.sendSmsAfterCaptcha(ch, val, sec);
      },
      (msg: string) => {
        this.smsBusy = false;
        this.smsStatusText = msg;
      }
    );
    void this.loadQr();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.stopPolling();
    this.stopSmsTimer();
    BiliAuthApi.clearWebSessionData();
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private stopSmsTimer(): void {
    if (this.smsTimer >= 0) {
      clearInterval(this.smsTimer);
      this.smsTimer = -1;
    }
  }

  private startSmsCountdown(): void {
    this.stopSmsTimer();
    this.smsCountdown = 60;
    this.smsTimer = setInterval(() => {
      if (this.smsCountdown > 1) {
        this.smsCountdown -= 1;
      } else {
        this.smsCountdown = 0;
        this.stopSmsTimer();
      }
    }, 1000);
  }

  private async loadQr(): Promise<void> {
    this.stopPolling();
    this.expired = false;
    this.qrUrl = '';
    this.statusText = '正在生成二维码...';
    const res: QrGenerateResult = await BiliAuthApi.generateWebQr();
    if (!res.ok) {
      this.statusText = res.message;
      this.expired = true;
      return;
    }
    this.qrUrl = res.url;
    this.qrKey = res.qrcodeKey;
    this.statusText = '使用哔哩哔哩 App 扫码';
    this.pollTimer = setInterval(() => {
      void this.pollOnce();
    }, 2400);
  }

  private async persistCurrentAccount(): Promise<void> {
    const prof: AccountProfile = await BiliAuthApi.fetchProfile();
    if (prof.isLogin && prof.mid > 0) {
      const ck: string = BiliHttp.cookieHeader();
      if (ck !== '') {
        this.savedAccounts = PrefsStore.saveAccountEntry({
          mid: prof.mid,
          uname: prof.uname,
          face: prof.face,
          cookieStr: ck,
          updatedAt: Date.now()
        });
      }
    }
  }

  private async completeLoginSuccess(): Promise<void> {
    this.stopPolling();
    await this.persistCurrentAccount();
    Haptics.success();
    Toast.ok('登录成功');
    AppStorage.setOrCreate('authRefreshTick', Date.now());
    this.stack.pop();
  }

  private switchAccount(acc: SavedAccountEntry): void {
    Haptics.confirm();
    if (!BiliHttp.hasValidSessionInRawString(acc.cookieStr)) {
      Toast.err('凭据已失效，请重新登录');
      return;
    }
    BiliAuthApi.clearSessionAppKeyCache();
    BiliHttp.clearAuthCookies(false);
    const ok: boolean = BiliHttp.importRawCookieString(acc.cookieStr);
    if (ok) {
      Toast.ok('已切换至「' + acc.uname + '」');
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      this.stack.pop();
    } else {
      Toast.err('凭据已失效，请重新登录');
    }
  }

  private async pollOnce(): Promise<void> {
    if (this.qrKey === '' || this.loginMode !== 'qr') {
      return;
    }
    const res: QrPollResult = await BiliAuthApi.pollWebQr(this.qrKey);
    if (res.status === 'success') {
      await this.completeLoginSuccess();
    } else if (res.status === 'scanned') {
      this.statusText = '已扫码，请在手机上确认';
    } else if (res.status === 'expired') {
      this.stopPolling();
      this.expired = true;
      this.statusText = '二维码已过期，点击刷新';
    }
  }

  private async requestSmsCaptcha(): Promise<void> {
    const tel: string = this.phoneInput.trim();
    if (tel.length < 6) {
      Toast.info('请输入正确的手机号');
      return;
    }
    if (this.smsBusy || this.smsCountdown > 0) {
      return;
    }
    Haptics.tap();
    this.smsBusy = true;
    this.smsStatusText = '正在获取安全验证...';
    const cap: LoginCaptchaResult = await BiliAuthApi.fetchLoginCaptcha();
    this.smsBusy = false;
    if (!cap.ok) {
      this.smsStatusText = cap.message;
      Toast.err(cap.message);
      return;
    }
    this.gtToken = cap.token;
    this.gtId = cap.gt;
    this.gtChallenge = cap.challenge;
    this.smsStatusText = '';
    this.gtSheetOpen = true;
  }

  private async sendSmsAfterCaptcha(challenge: string, validate: string, seccode: string): Promise<void> {
    const tel: string = this.phoneInput.trim();
    this.smsBusy = true;
    this.smsStatusText = '正在发送短信验证码...';
    const res: SmsSendResult = await BiliAuthApi.sendWebSmsCode(
      this.countryCid,
      tel,
      this.gtToken,
      challenge,
      validate,
      seccode
    );
    this.smsBusy = false;
    if (res.ok && res.captchaKey !== '') {
      this.smsCaptchaKey = res.captchaKey;
      this.smsStatusText = '验证码已发送至 +' + this.countryCid + ' ' + tel;
      this.startSmsCountdown();
      Haptics.success();
      Toast.ok('验证码已发送');
    } else {
      this.smsStatusText = res.message;
      Toast.err(res.message);
    }
  }

  private async submitSmsLogin(): Promise<void> {
    const tel: string = this.phoneInput.trim();
    const code: string = this.smsCodeInput.trim();
    if (tel.length < 6) {
      Toast.info('请输入手机号');
      return;
    }
    if (this.smsCaptchaKey === '') {
      Toast.info('请先获取短信验证码');
      return;
    }
    if (code.length < 4) {
      Toast.info('请输入短信验证码');
      return;
    }
    if (this.smsBusy) {
      return;
    }
    Haptics.confirm();
    this.smsBusy = true;
    this.smsStatusText = '正在登录...';
    const res: SmsLoginResult = await BiliAuthApi.loginWithWebSms(
      this.countryCid,
      tel,
      code,
      this.smsCaptchaKey
    );
    this.smsBusy = false;
    if (res.ok) {
      await this.completeLoginSuccess();
    } else {
      this.smsStatusText = res.message;
      Toast.err(res.message);
    }
  }

  private enterWebLoginMode(): void {
    this.h5Captured = false;
    this.h5Syncing = false;
    this.h5LastRejectedSess = '';
    this.h5Loading = true;
    BiliAuthApi.clearWebSessionData();
    if (this.loginMode !== 'web') {
      this.h5WebCtrl = new webview.WebviewController();
      this.loginMode = 'web';
    } else {
      this.reloadWebLoginFresh();
    }
  }

  private reloadWebLoginFresh(): void {
    this.h5Captured = false;
    this.h5Syncing = false;
    this.h5LastRejectedSess = '';
    this.h5Loading = true;
    BiliAuthApi.clearWebSessionData();
    try {
      this.h5WebCtrl.removeCache(true);
    } catch (_e) {
    }
    try {
      this.h5WebCtrl.clearHistory();
    } catch (_e) {
    }
    try {
      this.h5WebCtrl.loadUrl(WEB_LOGIN_URL);
    } catch (_e) {
    }
  }

  private extractSessDataFromRaw(raw: string): string {
    const parts: string[] = raw.split(';');
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq > 0 && p.substring(0, eq).trim() === 'SESSDATA') {
        const val: string = p.substring(eq + 1).trim();
        const low: string = val.toLowerCase();
        if (val !== '' && low !== 'deleted' && low !== 'null' && low !== 'undefined') {
          return val;
        }
      }
    }
    return '';
  }

  private async trySyncWebCookies(showTipIfMissing: boolean): Promise<void> {
    if (this.h5Captured || this.h5Syncing || this.pageDisposed) {
      return;
    }
    const urls: string[] = [
      'https://passport.bilibili.com',
      'https://www.bilibili.com',
      'https://m.bilibili.com',
      'https://api.bilibili.com'
    ];
    let merged: string = '';
    for (let i = 0; i < urls.length; i++) {
      try {
        const ck: string = webview.WebCookieManager.fetchCookieSync(urls[i], true);
        if (ck !== '') {
          merged = merged !== '' ? (merged + '; ' + ck) : ck;
        }
      } catch (_e) {
      }
    }
    const sessVal: string = this.extractSessDataFromRaw(merged);
    if (sessVal === '' || !BiliHttp.hasValidSessionInRawString(merged)) {
      if (showTipIfMissing) {
        Toast.info('暂未检测到登录态，请先在网页内完成登录');
      }
      return;
    }
    if (!showTipIfMissing && sessVal === this.h5LastRejectedSess) {
      return;
    }
    this.h5Syncing = true;
    try {
      const verifyStatus: RawCookieVerifyStatus = await BiliAuthApi.verifyRawCookieLogin(merged);
      if (this.pageDisposed || this.h5Captured) {
        return;
      }
      if (verifyStatus === 'valid') {
        BiliAuthApi.clearSessionAppKeyCache();
        BiliHttp.clearAuthCookies(false);
        const ok: boolean = BiliHttp.importRawCookieString(merged);
        if (ok) {
          this.h5Captured = true;
          BiliAuthApi.clearWebSessionData();
          await this.completeLoginSuccess();
          return;
        }
      } else if (verifyStatus === 'invalid') {
        this.h5LastRejectedSess = sessVal;
        BiliAuthApi.clearWebSessionData();
        if (showTipIfMissing) {
          Toast.info('当前网页登录态已失效，已重置登录页');
          this.reloadWebLoginFresh();
        }
        return;
      } else if (showTipIfMissing) {
        Toast.err('网络异常，暂无法校验登录态，请稍后重试');
        return;
      }
    } finally {
      this.h5Syncing = false;
    }
  }

  private submitCookie(): void {
    const ok: boolean = BiliHttp.importRawCookieString(this.cookieInput);
    if (!ok) {
      Toast.err('未识别到 SESSDATA');
      return;
    }
    void this.completeLoginSuccess();
  }

  @Builder
  geetestSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('安全验证')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('改用网页登录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.gtSheetOpen = false;
            this.enterWebLoginMode();
          })
      }
      .width('100%')

      Web({ src: 'about:blank', controller: this.gtWebCtrl })
        .width('100%')
        .height(340)
        .borderRadius(Tokens.rMd)
        .backgroundColor('#FFFFFF')
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .onlineImageAccess(true)
        .mixedMode(MixedMode.Compatible)
        .onControllerAttached(() => {
          try {
            if (this.gtBridge !== null) {
              this.gtWebCtrl.registerJavaScriptProxy(
                this.gtBridge,
                'biliGtBridge',
                ['onVerified', 'onFailed']
              );
            }
            const html: string = buildGeeTestHtml(this.gtId, this.gtChallenge);
            this.gtWebCtrl.loadData(html, 'text/html', 'UTF-8', 'https://passport.bilibili.com');
          } catch (_e) {
          }
        })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 24 })
    .backgroundColor(Tokens.bg)
  }

  @Builder
  countryPickerSheet() {
    Column({ space: 8 }) {
      Text('选择国家 / 地区区号')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ bottom: 4 })

      ForEach(COUNTRY_CODES, (c: CountryCodeOpt) => {
        Row() {
          Text(c.label)
            .fontSize(Tokens.fsBody)
            .fontWeight(this.countryCid === c.cid ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.countryCid === c.cid ? Tokens.accent : Tokens.fg)
          Blank()
          if (this.countryCid === c.cid) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([Tokens.accent])
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.countryCid === c.cid ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          Haptics.tick();
          this.countryCid = c.cid;
          this.countryPickerOpen = false;
        })
      }, (c: CountryCodeOpt) => c.cid)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 24 })
    .backgroundColor(Tokens.bg)
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '登录 B 站账号',
      subtitle: '',
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack() {
        Scroll() {
          Column({ space: 14 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 顶部三种登录方式切换
            Row() {
              SlidingSegment({
                options: LOGIN_MODE_TABS,
                selected: this.loginMode,
                compact: false,
                onSelect: (id: string) => {
                  if (id === 'web') {
                    this.enterWebLoginMode();
                    return;
                  }
                  this.loginMode = id;
                  if (id === 'qr' && this.qrUrl === '') {
                    void this.loadQr();
                  }
                }
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)

            // 多账号快捷切换
            if (this.savedAccounts.length > 0) {
              Column({ space: 8 }) {
                Row() {
                  Text('已保存账号')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.savedAccounts.length + ' 个')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')

                ForEach(this.savedAccounts, (acc: SavedAccountEntry) => {
                  Row({ space: 10 }) {
                    Image(acc.face)
                      .width(36)
                      .height(36)
                      .borderRadius(18)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(acc.uname !== '' ? acc.uname : ('UID ' + acc.mid))
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        if (acc.mid === BiliHttp.cookieMid()) {
                          Text('当前')
                            .fontSize(10)
                            .fontColor(Tokens.accent)
                            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accentSoft)
                        }
                      }
                      Text('UID ' + acc.mid)
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text('切换')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        this.switchAccount(acc);
                      })

                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(15)
                      .fontColor([Tokens.dim2])
                      .padding(6)
                      .onClick(() => {
                        Haptics.soft();
                        this.savedAccounts = PrefsStore.removeAccountEntry(acc.mid);
                        Toast.ok('已移除');
                      })
                  }
                  .width('100%')
                  .padding(10)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(VerticalAlign.Center)
                }, (acc: SavedAccountEntry) => String(acc.mid))
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            }

            if (this.loginMode === 'qr') {
              Column({ space: 14 }) {
                Stack({ alignContent: Alignment.Center }) {
                  if (this.qrUrl !== '') {
                    QRCode(this.qrUrl)
                      .width(204)
                      .height(204)
                      .color('#18191C')
                      .backgroundColor('#FFFFFF')
                  } else {
                    LoadingProgress()
                      .width(36)
                      .height(36)
                      .color(Tokens.accent)
                  }

                  if (this.expired) {
                    Column({ space: 8 }) {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(28)
                        .fontColor(['#FFFFFF'])
                      Text('点击刷新')
                        .fontSize(Tokens.fsFoot)
                        .fontColor('#FFFFFF')
                    }
                    .width(204)
                    .height(204)
                    .justifyContent(FlexAlign.Center)
                    .backgroundColor('#CC000000')
                    .borderRadius(Tokens.rMd)
                    .onClick(() => {
                      Haptics.tap();
                      void this.loadQr();
                    })
                  }
                }
                .width(228)
                .height(228)
                .borderRadius(Tokens.rLg)
                .backgroundColor('#FFFFFF')
                .shadow({ radius: 14, color: '#14000000', offsetY: 4 })

                Text(this.statusText)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.dim)
                  .textAlign(TextAlign.Center)

                Text('刷新二维码')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.loadQr();
                  })
              }
              .width('100%')
              .padding(22)
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
              .alignItems(HorizontalAlign.Center)
            } else if (this.loginMode === 'sms') {
              Column({ space: 12 }) {
                Row({ space: 8 }) {
                  Row({ space: 4 }) {
                    Text('+' + this.countryCid)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    SymbolGlyph($r('sys.symbol.chevron_down'))
                      .fontSize(12)
                      .fontColor([Tokens.dim2])
                  }
                  .height(44)
                  .padding({ left: 12, right: 10 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(VerticalAlign.Center)
                  .onClick(() => {
                    Haptics.tap();
                    this.countryPickerOpen = true;
                  })

                  TextInput({ text: this.phoneInput, placeholder: '输入手机号' })
                    .type(InputType.PhoneNumber)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rMd)
                    .padding({ left: 14, right: 14 })
                    .onChange((v: string) => { this.phoneInput = v; })
                }
                .width('100%')

                Row({ space: 8 }) {
                  TextInput({ text: this.smsCodeInput, placeholder: '短信验证码' })
                    .type(InputType.Number)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rMd)
                    .padding({ left: 14, right: 14 })
                    .onChange((v: string) => { this.smsCodeInput = v; })
                    .onSubmit(() => { void this.submitSmsLogin(); })

                  Text(this.smsCountdown > 0 ? (this.smsCountdown + 's') : '获取验证码')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.smsCountdown > 0 || this.smsBusy ? Tokens.dim2 : Tokens.accent)
                    .padding({ left: 14, right: 14 })
                    .height(44)
                    .textAlign(TextAlign.Center)
                    .borderRadius(Tokens.rMd)
                    .backgroundColor(this.smsCountdown > 0 || this.smsBusy ? Tokens.surface2 : Tokens.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      void this.requestSmsCaptcha();
                    })
                }
                .width('100%')

                if (this.smsStatusText !== '') {
                  Text(this.smsStatusText)
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                    .width('100%')
                }

                Text(this.smsBusy ? '处理中...' : '登录')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 12, bottom: 12 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .opacity(this.smsBusy ? 0.6 : 1)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    void this.submitSmsLogin();
                  })

                Row() {
                  Text('收不到短信或验证失败？')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                  Text('切换官方网页登录')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .onClick(() => {
                      Haptics.tap();
                      this.enterWebLoginMode();
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 4 })
              }
              .width('100%')
              .padding(18)
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .shadow(Mat.cardShadow(this.hdsOn))
            } else {
              // 官方 H5 网页登录（完整兜底：支持手机号、密码、QQ/微信与风控验证）
              Column({ space: 10 }) {
                Row({ space: 8 }) {
                  Text('官方网页登录')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text('重新加载')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      Haptics.tap();
                      this.reloadWebLoginFresh();
                    })
                  Text(this.h5Syncing ? '校验中...' : '同步登录态')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .opacity(this.h5Syncing ? 0.7 : 1)
                    .onClick(() => {
                      Haptics.tap();
                      void this.trySyncWebCookies(true);
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Stack({ alignContent: Alignment.Center }) {
                  Web({ src: WEB_LOGIN_URL, controller: this.h5WebCtrl, incognitoMode: true })
                    .width('100%')
                    .height(480)
                    .borderRadius(Tokens.rMd)
                    .javaScriptAccess(true)
                    .domStorageAccess(true)
                    .onlineImageAccess(true)
                    .mixedMode(MixedMode.Compatible)
                    .onControllerAttached(() => {
                      try {
                        this.h5WebCtrl.removeCache(true);
                      } catch (_e) {
                      }
                    })
                    .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
                      try {
                        const rawUrl: string = event.data.getRequestUrl();
                        const lowUrl: string = rawUrl.toLowerCase();
                        if (lowUrl.startsWith('bilibili://') || lowUrl.startsWith('bili://') || lowUrl.startsWith('intent://')) {
                          return true;
                        }
                      } catch (_e) {
                      }
                      return false;
                    })
                    .onPageBegin((event: OnPageBeginEvent) => {
                      if (event.url !== '' && event.url !== 'about:blank') {
                        this.h5Loading = true;
                      }
                    })
                    .onProgressChange((event: OnProgressChangeEvent) => {
                      if (event.newProgress >= 95) {
                        this.h5Loading = false;
                      }
                    })
                    .onErrorReceive(() => {
                      this.h5Loading = false;
                    })
                    .onPageEnd((event: OnPageEndEvent) => {
                      const url: string = event.url ?? '';
                      this.h5Loading = false;
                      if (url === '' || url === 'about:blank') {
                        return;
                      }
                      void this.trySyncWebCookies(false);
                    })

                  if (this.h5Loading) {
                    LoadingProgress().width(28).height(28).color(Tokens.accent)
                  }
                }
                .width('100%')
                .height(480)
                .borderRadius(Tokens.rMd)
                .clip(true)
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            }

            Column({ space: 10 }) {
              Row() {
                Text('粘贴 Cookie 登录')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                Blank()
                SymbolGlyph(this.showCookieBox ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                  .fontSize(15)
                  .fontColor([Tokens.dim2])
              }
              .width('100%')
              .padding({ top: 2, bottom: 2 })
              .onClick(() => {
                Haptics.tap();
                this.showCookieBox = !this.showCookieBox;
              })

              if (this.showCookieBox) {
                TextArea({ text: this.cookieInput, placeholder: '粘贴含 SESSDATA=...; bili_jct=... 的 Cookie' })
                  .width('100%')
                  .height(88)
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .onChange((v: string) => {
                    this.cookieInput = v;
                  })

                Text('确认导入')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 11, bottom: 11 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.submitCookie();
                  })
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Text('凭据仅保存于本机')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .textAlign(TextAlign.Center)
              .width('100%')
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: this.bottomInset + 24 })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .backgroundColor(Tokens.bg)

        // 独立 0x0 锚点挂载区号选择与 GeeTest 人机验证
        Row().width(0).height(0)
          .bindSheet($$this.countryPickerOpen, this.countryPickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.countryPickerOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.gtSheetOpen, this.geetestSheet(), Mat.sheetOpts(this.hdsOn, '64%', () => {
            this.gtSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
