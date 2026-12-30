import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AccountProfile, SavedAccountEntry } from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { LoginQrAssistHelper, QrSaveResult } from './LoginQrAssistHelper';
import {
  computeQrRemainingSec,
  formatQrCountdownLabel,
  QR_LOGIN_TTL_SEC,
  QrExternalOpenOutcome,
  shouldBlockQrAction,
  shouldPollQrNow,
  shouldShowQrCopyUrlBar,
  shouldTriggerQrSelfRedirectFallback
} from './LoginQrAssistRules';
import {
  BiliAuthApi,
  isSafePassportVerifyUrl,
  LoginCaptchaResult,
  normalizeSmsCid,
  normalizeSmsCode,
  normalizeSmsTel,
  QrGenerateResult,
  QrLoginMode,
  QrPollResult,
  RawCookieVerifyStatus,
  SmsLoginResult,
  SmsSendResult,
  validateSmsPhone
} from '../../core/api/BiliAuthApi';
import { resolveLoginInitialQrMode } from '../../core/api/BiliAppAuthRules';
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

const GT_BASE_URL: string = 'https://passport.bilibili.com/';

class GeeTestBridge {
  private onOk: (challenge: string, validate: string, seccode: string) => void;
  private onErr: (msg: string) => void;
  private onStatus: (state: string, msg: string) => void;

  constructor(
    onOk: (challenge: string, validate: string, seccode: string) => void,
    onErr: (msg: string) => void,
    onStatus: (state: string, msg: string) => void
  ) {
    this.onOk = onOk;
    this.onErr = onErr;
    this.onStatus = onStatus;
  }

  onVerified(challenge: string, validate: string, seccode: string): void {
    this.onOk(challenge, validate, seccode);
  }

  onFailed(msg: string): void {
    this.onErr(msg);
  }

  onStateChange(state: string, msg: string): void {
    this.onStatus(state, msg);
  }
}

/**
 * 生成极验人机验证页面 HTML：
 * - 避免在 CSS/HTML 中出现裸 '#'（全部改用 rgb() 与类选择器），兼容所有版本 ArkWeb loadData，杜绝 '#' 截断；
 * - 携带空 data favicon 避免无效 404 请求；
 * - 脚本采用异步加载 + 备用地址兜底 + 超时看门狗，页面首帧即刻展示可见提示文案。
 */
function buildGeeTestHtml(gt: string, challenge: string): string {
  const safeGt: string = gt.replace(/[^a-zA-Z0-9_-]/g, '');
  const safeCh: string = challenge.replace(/[^a-zA-Z0-9_-]/g, '');
  return '<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"/>' +
    '<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"/>' +
    '<link rel="icon" href="data:,"/>' +
    '<style>' +
    '*{box-sizing:border-box;}' +
    'html,body{margin:0;padding:0;width:100%;min-height:100%;background:rgb(255,255,255);color:rgb(24,25,28);' +
    'font-family:-apple-system,BlinkMacSystemFont,"HarmonyOS Sans SC","PingFang SC",sans-serif;}' +
    'body{display:flex;flex-direction:column;align-items:center;justify-content:center;padding:20px 16px;min-height:360px;}' +
    '.gt-box{width:100%;max-width:320px;display:flex;justify-content:center;align-items:center;}' +
    '.gt-tip{margin-top:12px;font-size:14px;line-height:20px;color:rgb(97,102,109);text-align:center;}' +
    '.gt-retry{display:none;margin-top:16px;padding:9px 20px;border:none;border-radius:999px;background:rgb(251,114,153);' +
    'color:rgb(255,255,255);font-size:14px;font-weight:500;}' +
    '</style></head><body>' +
    '<div id="box" class="gt-box"></div>' +
    '<div id="tip" class="gt-tip">正在加载安全验证...</div>' +
    '<button id="retry" class="gt-retry" type="button">重新打开验证</button>' +
    '<script>' +
    '(function(){' +
    'var tipEl=document.getElementById("tip");' +
    'var retryEl=document.getElementById("retry");' +
    'var gtObj=null;var settled=false;var timer=null;' +
    'function setTip(t){if(tipEl){tipEl.innerText=t;}}' +
    'function notify(st,m){try{if(window.biliGtBridge&&typeof window.biliGtBridge.onStateChange==="function"){window.biliGtBridge.onStateChange(st,m);}}catch(e){}}' +
    'function clearWatchdog(){if(timer!==null){clearTimeout(timer);timer=null;}}' +
    'function fail(m){clearWatchdog();if(settled){return;}settled=true;setTip(m);if(retryEl){retryEl.style.display="none";}try{if(window.biliGtBridge&&typeof window.biliGtBridge.onFailed==="function"){window.biliGtBridge.onFailed(m);}}catch(e){}}' +
    'window.onerror=function(msg){fail("安全验证脚本异常："+String(msg||"未知错误"));return false;};' +
    'if(retryEl){retryEl.onclick=function(){if(gtObj&&typeof gtObj.verify==="function"){retryEl.style.display="none";setTip("请完成下方安全验证");notify("ready","请完成下方安全验证");gtObj.verify();}};}' +
    'timer=setTimeout(function(){fail("安全验证加载超时，请重试或改用网页登录");},15000);' +
    'function startGeetest(){' +
    'if(typeof window.initGeetest!=="function"){fail("安全验证初始化函数不可用");return;}' +
    'setTip("正在初始化安全验证...");notify("loading","正在初始化安全验证...");' +
    'try{' +
    'window.initGeetest({gt:"' + safeGt + '",challenge:"' + safeCh + '",offline:false,new_captcha:true,product:"bind",width:"300px",https:true},function(obj){' +
    'gtObj=obj;' +
    'obj.onReady(function(){clearWatchdog();if(settled){return;}setTip("请完成下方安全验证");notify("ready","请完成下方安全验证");try{obj.verify();}catch(e){fail("唤起验证窗口失败");}});' +
    'obj.onSuccess(function(){clearWatchdog();if(settled){return;}var r=obj.getValidate();if(r&&r.geetest_challenge&&r.geetest_validate&&r.geetest_seccode){settled=true;setTip("验证通过，正在发送短信...");if(window.biliGtBridge&&typeof window.biliGtBridge.onVerified==="function"){window.biliGtBridge.onVerified(r.geetest_challenge,r.geetest_validate,r.geetest_seccode);}else{fail("验证桥接回调缺失");}}else{fail("未获取到完整校验结果，请重试");}});' +
    'obj.onError(function(e){var d=(e&&(e.msg||e.error_code))?String(e.msg||e.error_code):"验证服务异常";fail("安全验证加载异常："+d);});' +
    'obj.onClose(function(){clearWatchdog();if(settled){return;}setTip("已关闭验证，点击下方按钮可重新验证");if(retryEl){retryEl.style.display="inline-block";}notify("closed","已关闭验证，可点击重试");});' +
    '});' +
    '}catch(err){fail("安全验证启动异常："+String(err));}' +
    '}' +
    'function loadScript(urls,idx){' +
    'if(idx>=urls.length){fail("验证脚本加载失败，请检查网络或改用网页登录");return;}' +
    'var s=document.createElement("script");s.async=true;s.src=urls[idx];' +
    's.onload=function(){startGeetest();};' +
    's.onerror=function(){loadScript(urls,idx+1);};' +
    'document.head.appendChild(s);' +
    '}' +
    'notify("loading","正在加载验证脚本...");' +
    'loadScript(["https://static.geetest.com/static/js/gt.0.4.9.js","https://static.geetest.com/static/tools/gt.js"],0);' +
    '})();' +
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
  @Prop initialQrMode: string = '';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink(StorageKeys.QR_LOGIN_SELF_REDIRECT_TICK) @Watch('onQrSelfRedirectTick') qrSelfRedirectTick: number = 0;

  @State private loginMode: string = 'qr';
  @State private qrAuthMode: QrLoginMode = 'web';
  @State private qrUrl: string = '';
  @State private qrKey: string = '';
  @State private statusText: string = '正在生成二维码...';
  @State private qrPollError: boolean = false;
  @State private expired: boolean = false;
  @State private qrRemainingSec: number = 0;
  @State private qrSaving: boolean = false;
  @State private qrOpeningExternal: boolean = false;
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
  @State private smsStatusIsError: boolean = false;
  @State private smsVerifyUrl: string = '';
  private smsSentCid: string = '';
  private smsSentTel: string = '';

  // GeeTest 可视验证半模态
  @State private gtSheetOpen: boolean = false;
  @State private gtToken: string = '';
  @State private gtId: string = '';
  @State private gtChallenge: string = '';
  @State private gtLoading: boolean = false;
  @State private gtStatusText: string = '正在加载安全验证...';
  @State private gtErrorText: string = '';
  @State private gtSessionSeq: number = 0;
  private gtWebCtrl: webview.WebviewController = new webview.WebviewController();
  private gtBridge: GeeTestBridge | null = null;
  private gtDispatchedSeq: number = 0;

  // 官方 H5 网页登录兜底（无痕会话隔离 + 服务端真实登录态校验，避免退出后残留旧 Cookie 自动跳转）
  private h5WebCtrl: webview.WebviewController = new webview.WebviewController();
  @State private h5TargetUrl: string = WEB_LOGIN_URL;
  @State private h5Loading: boolean = false;
  @State private h5Syncing: boolean = false;
  private h5Captured: boolean = false;
  private h5LastRejectedSess: string = '';
  private pageDisposed: boolean = false;

  private pollTimer: number = -1;
  private qrCountdownTimer: number = -1;
  private smsTimer: number = -1;
  private qrLoadSeq: number = 0;
  private qrExpireAtMs: number = 0;
  private qrExtOpenAtMs: number = 0;
  private qrExtOpenHandled: boolean = false;
  private qrPollInFlight: boolean = false;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('login');

  aboutToAppear(): void {
    this.savedAccounts = PrefsStore.loadSavedAccounts();
    this.qrAuthMode = resolveLoginInitialQrMode(this.initialQrMode);
    void this.loadQr();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.stopPolling();
    this.stopQrCountdown();
    this.stopSmsTimer();
    BiliAuthApi.clearWebSessionData();
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private stopQrCountdown(): void {
    if (this.qrCountdownTimer >= 0) {
      clearInterval(this.qrCountdownTimer);
      this.qrCountdownTimer = -1;
    }
  }

  private startQrCountdown(): void {
    this.stopQrCountdown();
    this.qrExpireAtMs = Date.now() + QR_LOGIN_TTL_SEC * 1000;
    this.qrRemainingSec = QR_LOGIN_TTL_SEC;
    this.qrCountdownTimer = setInterval(() => {
      this.reconcileQrCountdown();
    }, 1000);
  }

  private reconcileQrCountdown(): void {
    if (this.pageDisposed || this.qrExpireAtMs <= 0) {
      return;
    }
    const remain: number = computeQrRemainingSec(this.qrExpireAtMs, Date.now());
    this.qrRemainingSec = remain;
    if (remain <= 0 && !this.expired && this.qrKey !== '') {
      this.stopPolling();
      this.stopQrCountdown();
      this.expired = true;
      this.qrPollError = false;
      this.statusText = '二维码已过期，点击刷新';
    }
  }

  private onAppForegroundResume(): void {
    if (this.pageDisposed || this.loginMode !== 'qr') {
      return;
    }
    this.reconcileQrCountdown();
    if (shouldPollQrNow({
      pageDisposed: this.pageDisposed,
      loginMode: this.loginMode,
      qrKey: this.qrKey,
      expired: this.expired,
      pollInFlight: this.qrPollInFlight
    })) {
      if (this.pollTimer < 0) {
        this.pollTimer = setInterval(() => {
          void this.pollOnce();
        }, 2400);
      }
      void this.pollOnce();
    }
  }

  private onQrSelfRedirectTick(): void {
    if (this.pageDisposed || this.loginMode !== 'qr') {
      return;
    }
    if (shouldTriggerQrSelfRedirectFallback(this.qrExtOpenAtMs, Date.now(), this.qrExtOpenHandled)) {
      this.presentExternalOpenFallback(true);
    }
  }

  private copyQrAuthUrl(targetUrl: string = this.qrUrl): void {
    const clean: string = targetUrl.trim();
    if (!shouldShowQrCopyUrlBar(clean, this.expired)) {
      return;
    }
    Format.copyText(clean);
    Haptics.tick();
    Toast.ok('已复制授权链接，可粘贴至已登录的 B 站私信发送后点击打开');
  }

  private async openQrInBrowserFallback(targetUrl: string): Promise<void> {
    const opened: boolean = await LoginQrAssistHelper.openQrInSystemBrowser(targetUrl);
    if (!opened && !this.pageDisposed) {
      Format.copyText(targetUrl.trim());
      Toast.info('未能拉起系统浏览器，已复制授权链接');
    }
  }

  private presentExternalOpenFallback(isSelfRedirect: boolean): void {
    if (this.pageDisposed || this.qrExtOpenHandled) {
      return;
    }
    this.qrExtOpenHandled = true;
    const targetUrl: string = this.qrUrl.trim();
    if (!shouldShowQrCopyUrlBar(targetUrl, this.expired)) {
      Toast.info('二维码已过期，请刷新后重试');
      return;
    }
    const title: string = isSelfRedirect ? '未拉起哔哩哔哩客户端' : '暂未找到可用客户端';
    const message: string = isSelfRedirect
      ? '当前设备可能未安装哔哩哔哩官方客户端，或在打开方式中选到了 BalaBala。可改用系统浏览器打开授权链接，或复制链接发至已登录的 B 站私信点击打开。'
      : '未检测到支持直接打开的哔哩哔哩客户端。可改用系统浏览器打开授权链接，或保存二维码后在 B 站相册扫码。';
    AppCtx.choose(
      title,
      message,
      '浏览器打开',
      () => {
        void this.openQrInBrowserFallback(targetUrl);
      },
      '复制授权链接',
      () => {
        this.copyQrAuthUrl(targetUrl);
      }
    );
  }

  private handleQrExternalOutcome(outcome: QrExternalOpenOutcome): void {
    if (this.pageDisposed) {
      return;
    }
    if (outcome.status === 'external_opened') {
      this.qrExtOpenHandled = true;
      return;
    }
    if (outcome.status === 'user_canceled') {
      this.qrExtOpenHandled = true;
      return;
    }
    this.presentExternalOpenFallback(outcome.status === 'self_redirect');
  }

  private async triggerOpenQrInOtherApp(): Promise<void> {
    if (this.expired) {
      Toast.info('二维码已过期，请先刷新');
      return;
    }
    if (shouldBlockQrAction(this.qrUrl, this.expired, this.qrOpeningExternal)) {
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('当前环境暂不支持跳转其他应用');
      return;
    }
    Haptics.tap();
    this.qrOpeningExternal = true;
    this.qrExtOpenAtMs = Date.now();
    this.qrExtOpenHandled = false;
    try {
      await LoginQrAssistHelper.openQrInOtherApp(
        ctx,
        this.qrUrl,
        AppCtx.bundleName(),
        (outcome: QrExternalOpenOutcome) => {
          this.handleQrExternalOutcome(outcome);
        }
      );
    } finally {
      if (!this.pageDisposed) {
        this.qrOpeningExternal = false;
      }
    }
  }

  private async onSaveQrClick(result: SaveButtonOnClickResult, error?: BusinessError<void>): Promise<void> {
    if (this.expired) {
      Toast.info('二维码已过期，请先刷新');
      return;
    }
    if (shouldBlockQrAction(this.qrUrl, this.expired, this.qrSaving)) {
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('保存环境未就绪，请重试');
      return;
    }
    Haptics.tap();
    this.qrSaving = true;
    try {
      const res: QrSaveResult = await LoginQrAssistHelper.saveQrToGallery(
        ctx,
        result,
        error,
        this.qrUrl,
        this.qrAuthMode,
        this.qrKey
      );
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        Haptics.success();
        Toast.ok(res.message);
      } else if (res.canceled) {
        Toast.info(res.message);
      } else {
        Toast.err(res.message);
      }
    } finally {
      if (!this.pageDisposed) {
        this.qrSaving = false;
      }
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

  private qrWaitingHint(): string {
    return this.qrAuthMode === 'web'
      ? '使用哔哩哔哩 App 扫码（标准网页码）'
      : '使用哔哩哔哩 App 扫码（App 授权码）';
  }

  private toggleQrAuthMode(): void {
    Haptics.tap();
    this.qrAuthMode = this.qrAuthMode === 'web' ? 'app' : 'web';
    void this.loadQr();
  }

  private async loadQr(): Promise<void> {
    this.stopPolling();
    this.stopQrCountdown();
    const seq: number = ++this.qrLoadSeq;
    const mode: QrLoginMode = this.qrAuthMode;
    this.expired = false;
    this.qrPollError = false;
    this.qrUrl = '';
    this.qrKey = '';
    this.qrExpireAtMs = 0;
    this.qrRemainingSec = 0;
    this.qrExtOpenAtMs = 0;
    this.qrExtOpenHandled = false;
    this.statusText = mode === 'web' ? '正在生成标准网页二维码...' : '正在生成 App 授权二维码...';
    const res: QrGenerateResult = mode === 'app'
      ? await BiliAuthApi.generateAppQr()
      : await BiliAuthApi.generateWebQr();
    if (this.pageDisposed || seq !== this.qrLoadSeq) {
      return;
    }
    if (!res.ok) {
      this.qrPollError = true;
      this.statusText = res.message !== '' ? res.message : '获取二维码失败，点击刷新';
      this.expired = true;
      return;
    }
    this.qrUrl = res.url;
    this.qrKey = res.qrcodeKey;
    this.qrPollError = false;
    this.statusText = this.qrWaitingHint();
    this.startQrCountdown();
    hilog.info(0x0000, 'BalaLogin', 'qr_ready mode=%{public}s url=%{public}s', mode, DiagLog.cleanUrl(res.url));
    this.pollTimer = setInterval(() => {
      void this.pollOnce();
    }, 2400);
  }

  private async persistCurrentAccount(): Promise<void> {
    const prof: AccountProfile = await BiliAuthApi.fetchProfile();
    if (prof.isLogin && prof.mid > 0) {
      const ck: string = BiliHttp.cookieHeader();
      if (ck !== '') {
        const ak: string = PrefsStore.loadAppAccessKey(prof.mid);
        const issuer: string = PrefsStore.loadAppAccessKeyIssuer(prof.mid);
        const appRef: string = PrefsStore.loadAppRefreshToken(prof.mid);
        const nextSaved: SavedAccountEntry[] = PrefsStore.saveAccountEntry({
          mid: prof.mid,
          uname: prof.uname,
          face: prof.face,
          cookieStr: ck,
          updatedAt: Date.now(),
          appAccessKey: ak !== '' ? ak : undefined,
          appAccessKeyIssuer: issuer !== '' ? issuer : undefined,
          appRefreshToken: appRef !== '' ? appRef : undefined
        });
        if (!this.pageDisposed) {
          this.savedAccounts = nextSaved;
        }
      }
    }
  }

  private async completeLoginSuccess(): Promise<void> {
    this.stopPolling();
    this.stopQrCountdown();
    await this.persistCurrentAccount();
    // 后台静默补齐 App access_key（若已通过 App 扫码拿到则命中缓存零请求，不阻塞返回）
    BiliAuthApi.triggerBackgroundAppAccessKey();
    Haptics.success();
    Toast.ok('登录成功');
    AppStorage.setOrCreate('authRefreshTick', Date.now());
    if (!this.pageDisposed) {
      this.stack.pop();
    }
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
      const savedAk: string = (acc.appAccessKey ?? '').trim();
      if (acc.mid > 0 && savedAk !== '') {
        PrefsStore.saveAppAccessKey(
          acc.mid,
          savedAk,
          (acc.appAccessKeyIssuer ?? '').trim(),
          (acc.appRefreshToken ?? '').trim()
        );
      }
      Toast.ok('已切换至「' + acc.uname + '」');
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      this.stack.pop();
    } else {
      Toast.err('凭据已失效，请重新登录');
    }
  }

  private async pollOnce(): Promise<void> {
    if (!shouldPollQrNow({
      pageDisposed: this.pageDisposed,
      loginMode: this.loginMode,
      qrKey: this.qrKey,
      expired: this.expired,
      pollInFlight: this.qrPollInFlight
    })) {
      return;
    }
    const targetKey: string = this.qrKey;
    this.qrPollInFlight = true;
    let res: QrPollResult;
    try {
      res = await BiliAuthApi.pollWebQr(targetKey);
    } finally {
      this.qrPollInFlight = false;
    }
    if (this.pageDisposed || this.loginMode !== 'qr' || this.qrKey !== targetKey) {
      return;
    }
    if (res.status === 'success') {
      this.qrPollError = false;
      await this.completeLoginSuccess();
    } else if (res.status === 'scanned') {
      this.qrPollError = false;
      this.statusText = '已扫码，请在手机上确认登录';
    } else if (res.status === 'expired') {
      this.stopPolling();
      this.stopQrCountdown();
      this.qrRemainingSec = 0;
      this.expired = true;
      this.qrPollError = false;
      this.statusText = '二维码已过期，点击刷新';
    } else if (res.status === 'error') {
      this.qrPollError = true;
      this.statusText = res.message !== '' ? res.message : '扫码状态查询失败，请稍后重试或刷新二维码';
      DiagLog.record('AUTH', 'qr_poll_err ' + this.statusText);
    } else if (res.status === 'waiting' && this.qrPollError) {
      this.qrPollError = false;
      this.statusText = this.qrWaitingHint();
    }
  }

  private closeGtSheet(): void {
    this.gtSheetOpen = false;
    this.gtLoading = false;
  }

  private createGtBridgeForSession(sessionSeq: number): GeeTestBridge {
    return new GeeTestBridge(
      (ch: string, val: string, sec: string) => {
        if (this.pageDisposed || this.gtSessionSeq !== sessionSeq) {
          return;
        }
        this.closeGtSheet();
        void this.sendSmsAfterCaptcha(ch, val, sec);
      },
      (msg: string) => {
        if (this.pageDisposed || this.gtSessionSeq !== sessionSeq) {
          return;
        }
        const detail: string = msg !== '' ? msg : '安全验证加载失败，请重试或改用网页登录';
        this.gtLoading = false;
        this.gtErrorText = detail;
        this.gtStatusText = detail;
        this.smsBusy = false;
        this.smsStatusIsError = true;
        this.smsStatusText = detail;
        DiagLog.record('AUTH', 'gt_fail ' + detail);
        hilog.warn(0x0000, 'BalaLogin', 'gt_fail seq=%{public}d msg=%{public}s', sessionSeq, detail);
      },
      (state: string, msg: string) => {
        if (this.pageDisposed || this.gtSessionSeq !== sessionSeq) {
          return;
        }
        if (msg !== '') {
          this.gtStatusText = msg;
        }
        if (state === 'ready' || state === 'closed') {
          this.gtLoading = false;
          this.gtErrorText = '';
        }
        hilog.info(0x0000, 'BalaLogin', 'gt_state seq=%{public}d state=%{public}s', sessionSeq, state);
      }
    );
  }

  private openGtSheetWithCaptcha(cap: LoginCaptchaResult): void {
    const nextSeq: number = this.gtSessionSeq + 1;
    this.gtSessionSeq = nextSeq;
    this.gtDispatchedSeq = 0;
    this.gtToken = cap.token;
    this.gtId = cap.gt;
    this.gtChallenge = cap.challenge;
    this.gtLoading = true;
    this.gtErrorText = '';
    this.gtStatusText = '正在加载安全验证...';
    this.smsStatusIsError = false;
    this.smsVerifyUrl = '';
    this.smsStatusText = '';
    // 每次打开弹窗前强制重建独立 WebviewController，杜绝二次打开复用旧 controller 触发 17100001
    this.gtWebCtrl = new webview.WebviewController();
    this.gtBridge = this.createGtBridgeForSession(nextSeq);
    this.gtSheetOpen = true;
    hilog.info(0x0000, 'BalaLogin', 'gt_sheet_open seq=%{public}d', nextSeq);
  }

  private loadGtHtmlIntoWeb(sessionSeq: number, registerProxy: boolean): void {
    if (this.pageDisposed || !this.gtSheetOpen || this.gtSessionSeq !== sessionSeq) {
      return;
    }
    try {
      if (registerProxy && this.gtBridge !== null) {
        this.gtWebCtrl.registerJavaScriptProxy(
          this.gtBridge,
          'biliGtBridge',
          ['onVerified', 'onFailed', 'onStateChange']
        );
      }
      const html: string = buildGeeTestHtml(this.gtId, this.gtChallenge);
      this.gtDispatchedSeq = sessionSeq;
      // API 26 ArkWeb 传入 baseUrl + historyUrl 时，底层会自动对 UTF-8 HTML 做 Base64 封装，
      // 第三参数 encoding 应传 'UTF-8' 作为 charset；且 HTML 内已完全消除裸 '#' 字符，避免截断。
      this.gtWebCtrl.loadData(
        html,
        'text/html',
        'UTF-8',
        GT_BASE_URL,
        GT_BASE_URL
      );
      hilog.info(0x0000, 'BalaLogin', 'gt_loadData_ok seq=%{public}d htmlLen=%{public}d', sessionSeq, html.length);
    } catch (err) {
      const errMsg: string = '安全验证组件初始化失败：' + String(err);
      this.gtLoading = false;
      this.gtErrorText = errMsg;
      this.gtStatusText = errMsg;
      this.smsStatusIsError = true;
      this.smsStatusText = errMsg;
      DiagLog.record('AUTH', 'gt_init_err ' + String(err));
      hilog.error(0x0000, 'BalaLogin', 'gt_init_err seq=%{public}d err=%{public}s', sessionSeq, String(err));
    }
  }

  private clearStaleSmsError(): void {
    if (this.smsVerifyUrl !== '') {
      this.smsVerifyUrl = '';
    }
    if (this.smsStatusIsError) {
      this.smsStatusIsError = false;
      this.smsStatusText = '';
    }
  }

  private async retryGtCaptchaInSheet(): Promise<void> {
    if (this.smsBusy) {
      return;
    }
    Haptics.tap();
    this.smsBusy = true;
    this.gtLoading = true;
    this.gtErrorText = '';
    this.gtStatusText = '正在重新获取安全验证...';
    try {
      const cap: LoginCaptchaResult = await BiliAuthApi.fetchLoginCaptcha();
      if (this.pageDisposed || !this.gtSheetOpen) {
        return;
      }
      if (!cap.ok) {
        this.gtLoading = false;
        this.gtErrorText = cap.message;
        this.gtStatusText = cap.message;
        this.smsStatusIsError = true;
        this.smsStatusText = cap.message;
        Toast.err(cap.message);
        return;
      }
      this.gtToken = cap.token;
      this.gtId = cap.gt;
      this.gtChallenge = cap.challenge;
      this.gtStatusText = '正在加载安全验证...';
      this.loadGtHtmlIntoWeb(this.gtSessionSeq, false);
    } finally {
      if (!this.pageDisposed) {
        this.smsBusy = false;
      }
    }
  }

  private async requestSmsCaptcha(): Promise<void> {
    const phoneErr: string = validateSmsPhone(this.phoneInput, this.countryCid);
    if (phoneErr !== '') {
      Toast.info(phoneErr);
      return;
    }
    if (this.smsBusy || this.smsCountdown > 0) {
      return;
    }
    Haptics.tap();
    this.smsBusy = true;
    this.smsStatusIsError = false;
    this.smsVerifyUrl = '';
    this.smsStatusText = '正在获取安全验证...';
    try {
      const cap: LoginCaptchaResult = await BiliAuthApi.fetchLoginCaptcha();
      if (this.pageDisposed) {
        return;
      }
      if (!cap.ok) {
        this.smsStatusIsError = true;
        this.smsStatusText = cap.message;
        Toast.err(cap.message);
        return;
      }
      this.openGtSheetWithCaptcha(cap);
    } finally {
      if (!this.pageDisposed) {
        this.smsBusy = false;
      }
    }
  }

  private async sendSmsAfterCaptcha(challenge: string, validate: string, seccode: string): Promise<void> {
    const cleanCid: string = normalizeSmsCid(this.countryCid);
    const cleanTel: string = normalizeSmsTel(this.phoneInput, cleanCid);
    this.smsBusy = true;
    this.smsStatusIsError = false;
    this.smsVerifyUrl = '';
    this.smsStatusText = '正在发送短信验证码...';
    try {
      const res: SmsSendResult = await BiliAuthApi.sendWebSmsCode(
        cleanCid,
        cleanTel,
        this.gtToken,
        challenge,
        validate,
        seccode
      );
      if (this.pageDisposed) {
        return;
      }
      if (res.ok && res.captchaKey !== '') {
        this.smsCaptchaKey = res.captchaKey;
        this.smsSentCid = cleanCid;
        this.smsSentTel = cleanTel;
        this.smsStatusIsError = false;
        this.smsStatusText = '验证码已发送至 +' + cleanCid + ' ' + cleanTel;
        this.startSmsCountdown();
        Haptics.success();
        Toast.ok('验证码已发送');
      } else {
        this.smsStatusIsError = true;
        this.smsStatusText = res.message;
        Toast.err(res.message);
      }
    } finally {
      if (!this.pageDisposed) {
        this.smsBusy = false;
      }
    }
  }

  private async submitSmsLogin(): Promise<void> {
    const phoneErr: string = validateSmsPhone(this.phoneInput, this.countryCid);
    if (phoneErr !== '') {
      Toast.info(phoneErr);
      return;
    }
    const cleanCid: string = normalizeSmsCid(this.countryCid);
    const cleanTel: string = normalizeSmsTel(this.phoneInput, cleanCid);
    if (this.smsCaptchaKey === '') {
      Toast.info('请先获取短信验证码');
      return;
    }
    if (this.smsSentTel !== '' && (cleanCid !== this.smsSentCid || cleanTel !== this.smsSentTel)) {
      Toast.info('手机号或区号已变更，请重新获取验证码');
      return;
    }
    const code: string = normalizeSmsCode(this.smsCodeInput);
    if (code.length < 4 || !/^\d+$/.test(code)) {
      Toast.info('请输入正确的短信验证码');
      return;
    }
    if (this.smsBusy) {
      return;
    }
    Haptics.confirm();
    this.smsBusy = true;
    this.smsStatusIsError = false;
    this.smsVerifyUrl = '';
    this.smsStatusText = '正在登录...';
    try {
      const res: SmsLoginResult = await BiliAuthApi.loginWithWebSms(
        cleanCid,
        cleanTel,
        code,
        this.smsCaptchaKey
      );
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        this.smsStatusIsError = false;
        this.smsStatusText = '登录成功，正在同步账号...';
        await this.completeLoginSuccess();
      } else {
        if (res.shouldClearCaptchaKey === true) {
          this.smsCaptchaKey = '';
        }
        this.smsStatusIsError = true;
        this.smsStatusText = res.message;
        const vUrl: string = res.verifyUrl ?? '';
        this.smsVerifyUrl = (res.needsWebVerify === true && isSafePassportVerifyUrl(vUrl)) ? vUrl : '';
        Toast.err(res.message);
      }
    } finally {
      if (!this.pageDisposed) {
        this.smsBusy = false;
      }
    }
  }

  private enterWebLoginMode(targetUrl: string = WEB_LOGIN_URL): void {
    const safeUrl: string = isSafePassportVerifyUrl(targetUrl) ? targetUrl.trim() : WEB_LOGIN_URL;
    this.h5TargetUrl = safeUrl;
    this.h5Captured = false;
    this.h5Syncing = false;
    this.h5LastRejectedSess = '';
    this.h5Loading = true;
    BiliAuthApi.clearWebSessionData();
    if (this.loginMode !== 'web') {
      this.h5WebCtrl = new webview.WebviewController();
      this.loginMode = 'web';
    } else {
      this.reloadWebLoginFresh(safeUrl);
    }
  }

  private reloadWebLoginFresh(targetUrl: string = this.h5TargetUrl): void {
    const safeUrl: string = isSafePassportVerifyUrl(targetUrl) ? targetUrl.trim() : WEB_LOGIN_URL;
    this.h5TargetUrl = safeUrl;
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
      this.h5WebCtrl.loadUrl(safeUrl);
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
        const prevMid: number = BiliHttp.cookieMid();
        const prevAk: string = prevMid > 0 ? PrefsStore.loadAppAccessKey(prevMid) : '';
        const prevIssuer: string = prevMid > 0 ? PrefsStore.loadAppAccessKeyIssuer(prevMid) : '';
        const prevAppRef: string = prevMid > 0 ? PrefsStore.loadAppRefreshToken(prevMid) : '';
        BiliAuthApi.clearSessionAppKeyCache();
        BiliHttp.clearAuthCookies(false);
        const ok: boolean = BiliHttp.importRawCookieString(merged);
        if (ok) {
          const newMid: number = BiliHttp.cookieMid();
          if (prevMid > 0 && newMid === prevMid && prevAk !== '') {
            PrefsStore.saveAppAccessKey(newMid, prevAk, prevIssuer, prevAppRef);
          }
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
          this.reloadWebLoginFresh(WEB_LOGIN_URL);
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
    if (!BiliHttp.hasValidSessionInRawString(this.cookieInput)) {
      Toast.err('未识别到 SESSDATA');
      return;
    }
    // 粘贴新凭据前先清理旧登录态字段，防止残留旧 bili_jct 导致写接口报 -111；同账号重导保留已有的 App 凭据
    const prevMid: number = BiliHttp.cookieMid();
    const prevAk: string = prevMid > 0 ? PrefsStore.loadAppAccessKey(prevMid) : '';
    const prevIssuer: string = prevMid > 0 ? PrefsStore.loadAppAccessKeyIssuer(prevMid) : '';
    const prevAppRef: string = prevMid > 0 ? PrefsStore.loadAppRefreshToken(prevMid) : '';
    BiliAuthApi.clearSessionAppKeyCache();
    BiliHttp.clearAuthCookies(false);
    const ok: boolean = BiliHttp.importRawCookieString(this.cookieInput);
    if (!ok) {
      Toast.err('未识别到 SESSDATA');
      return;
    }
    const newMid: number = BiliHttp.cookieMid();
    if (prevMid > 0 && newMid === prevMid && prevAk !== '') {
      PrefsStore.saveAppAccessKey(newMid, prevAk, prevIssuer, prevAppRef);
    }
    const missingCsrf: boolean = BiliHttp.csrfToken() === '';
    if (missingCsrf) {
      DiagLog.record('AUTH', 'cookie_import missing_bili_jct');
    }
    void this.completeLoginSuccess().then(() => {
      if (missingCsrf) {
        Toast.info('Cookie 缺少 bili_jct，点赞/投币等互动建议补全后重登');
      }
    });
  }

  @Builder
  geetestSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('安全验证')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        if (this.gtLoading) {
          LoadingProgress()
            .width(16)
            .height(16)
            .color(Tokens.accent)
        }
        Blank()
        Text('重试')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            void this.retryGtCaptchaInSheet();
          })
        Text('改用网页登录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.closeGtSheet();
            this.enterWebLoginMode();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.gtErrorText !== '') {
        Column({ space: 8 }) {
          Text(this.gtErrorText)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.err)
            .width('100%')
          Row({ space: 8 }) {
            Text('重新加载验证')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                void this.retryGtCaptchaInSheet();
              })
            Text('改用网页登录')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                this.closeGtSheet();
                this.enterWebLoginMode();
              })
          }
          .width('100%')
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
      } else if (this.gtStatusText !== '') {
        Text(this.gtStatusText)
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim)
          .width('100%')
      }

      Stack({ alignContent: Alignment.Center }) {
        Web({ src: '', controller: this.gtWebCtrl })
          .width('100%')
          .height('100%')
          .backgroundColor('#FFFFFF')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .onlineImageAccess(true)
          .mixedMode(MixedMode.Compatible)
          .onControllerAttached(() => {
            const seq: number = this.gtSessionSeq;
            if (this.gtDispatchedSeq !== seq) {
              this.loadGtHtmlIntoWeb(seq, true);
            }
          })
          .onPageBegin((event: OnPageBeginEvent) => {
            const url: string = event.url ?? '';
            hilog.info(0x0000, 'BalaLogin', 'gt_pageBegin url=%{public}s', DiagLog.cleanUrl(url));
          })
          .onPageEnd((event: OnPageEndEvent) => {
            const url: string = event.url ?? '';
            hilog.info(0x0000, 'BalaLogin', 'gt_pageEnd url=%{public}s', DiagLog.cleanUrl(url));
          })
          .onErrorReceive((event: OnErrorReceiveEvent) => {
            try {
              const isMain: boolean = event.request.isMainFrame();
              const code: number = event.error.getErrorCode();
              const info: string = event.error.getErrorInfo();
              const reqUrl: string = DiagLog.cleanUrl(event.request.getRequestUrl());
              DiagLog.record('AUTH', 'gt_web_err main=' + String(isMain) + ' code=' + String(code) + ' info=' + info + ' url=' + reqUrl);
              hilog.warn(0x0000, 'BalaLogin', 'gt_web_err main=%{public}s code=%{public}d info=%{public}s url=%{public}s',
                String(isMain), code, info, reqUrl);
              if (isMain || reqUrl.indexOf('geetest') >= 0) {
                const msg: string = '安全验证资源加载失败（' + info + '，code ' + String(code) + '）';
                this.gtLoading = false;
                this.gtErrorText = msg;
                this.gtStatusText = msg;
                this.smsStatusIsError = true;
                this.smsStatusText = msg;
              }
            } catch (e) {
              DiagLog.record('AUTH', 'gt_web_err_cb ' + String(e));
            }
          })
          .onHttpErrorReceive((event: OnHttpErrorReceiveEvent) => {
            try {
              const isMain: boolean = event.request.isMainFrame();
              const status: number = event.response.getResponseCode();
              const reason: string = event.response.getReasonMessage();
              const reqUrl: string = DiagLog.cleanUrl(event.request.getRequestUrl());
              DiagLog.record('AUTH', 'gt_http_err main=' + String(isMain) + ' status=' + String(status) + ' url=' + reqUrl);
              hilog.warn(0x0000, 'BalaLogin', 'gt_http_err main=%{public}s status=%{public}d reason=%{public}s url=%{public}s',
                String(isMain), status, reason, reqUrl);
              if (status >= 400 && (isMain || reqUrl.indexOf('geetest') >= 0)) {
                const msg: string = '安全验证服务异常（HTTP ' + String(status) + '）';
                this.gtLoading = false;
                this.gtErrorText = msg;
                this.gtStatusText = msg;
                this.smsStatusIsError = true;
                this.smsStatusText = msg;
              }
            } catch (e) {
              DiagLog.record('AUTH', 'gt_http_err_cb ' + String(e));
            }
          })
          .onConsole((event: OnConsoleEvent): boolean => {
            try {
              const msg: string = event.message.getMessage();
              const lvl: MessageLevel = event.message.getMessageLevel();
              if (lvl === MessageLevel.Error || lvl === MessageLevel.Warn) {
                DiagLog.record('AUTH', 'gt_console ' + msg);
                hilog.warn(0x0000, 'BalaLogin', 'gt_console lvl=%{public}d msg=%{public}s', Number(lvl), msg);
              }
            } catch (_e) {
            }
            return false;
          })
      }
      .width('100%')
      .layoutWeight(1)
      .constraintSize({ minHeight: 360 })
      .borderRadius(Tokens.rMd)
      .backgroundColor('#FFFFFF')
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 20 })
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
          if (this.countryCid !== c.cid) {
            this.countryCid = c.cid;
            this.clearStaleSmsError();
          }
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
            .id('login_mode_segment')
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
              Column({ space: 12 }) {
                Text(this.qrAuthMode === 'web' ? '标准网页扫码（推荐）' : 'App 授权扫码（备选）')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.qrAuthMode === 'web' ? Tokens.accent : Tokens.warn)
                  .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.qrAuthMode === 'web' ? Tokens.accentSoft : Tokens.surface2)

                if (this.qrUrl !== '') {
                  Text(formatQrCountdownLabel(this.expired ? 0 : this.qrRemainingSec))
                    .id('login_qr_countdown_text')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.expired ? Tokens.err : (this.qrRemainingSec <= 30 ? Tokens.warn : Tokens.dim))
                    .textAlign(TextAlign.Center)
                }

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
                  .id('login_qr_status_text')
                  .fontSize(Tokens.fsBody)
                  .fontColor(this.qrPollError ? Tokens.err : Tokens.dim)
                  .textAlign(TextAlign.Center)

                Text(this.qrAuthMode === 'web'
                  ? '可由其他应用直接打开，或保存后用 B 站扫码'
                  : '备选通道，如官方提示风险请切回标准网页码')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 8, right: 8 })

                // 主操作行：其他应用打开 + 原生安全控件保存至相册
                Row({ space: 10 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                      .fontSize(15)
                      .fontColor([Tokens.accentInk])
                    Text(this.qrOpeningExternal ? '正在打开...' : '其他应用打开')
                      .fontSize(Tokens.fsFoot)
                      .minFontSize(11)
                      .maxFontSize(Tokens.fsFoot)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accentInk)
                  }
                  .id('login_qr_open_other_btn')
                  .height(38)
                  .padding({ left: 16, right: 16 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .opacity(shouldBlockQrAction(this.qrUrl, this.expired, this.qrOpeningExternal) ? 0.52 : 1)
                  .alignItems(VerticalAlign.Center)
                  .justifyContent(FlexAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    void this.triggerOpenQrInOtherApp();
                  })

                  SaveButton({
                    icon: SaveIconStyle.LINES,
                    text: SaveDescription.SAVE_TO_GALLERY,
                    buttonType: ButtonType.Capsule
                  })
                    .id('login_qr_save_btn')
                    .height(38)
                    .iconSize(15)
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.themeDark ? '#FFFFFFFF' : '#FF18191C')
                    .iconColor(this.themeDark ? '#FFFFFFFF' : '#FF18191C')
                    .backgroundColor(this.themeDark ? '#FF2A3040' : '#FFE8ECF2')
                    .borderWidth(1)
                    .borderStyle(BorderStyle.Solid)
                    .borderColor(this.themeDark ? '#33FFFFFF' : '#1F000000')
                    .textIconSpace(5)
                    .padding({ left: 15, right: 16, top: 8, bottom: 8 })
                    .userCancelEvent(true)
                    .enabled(!shouldBlockQrAction(this.qrUrl, this.expired, this.qrSaving))
                    .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
                      void this.onSaveQrClick(result, error);
                    })
                }
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)

                // 次操作行：刷新二维码 + 保留标准网页/App 授权扫码切换
                Row({ space: 10 }) {
                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                      .fontSize(14)
                      .fontColor([Tokens.accent])
                    Text('刷新二维码')
                      .fontSize(Tokens.fsFoot)
                      .minFontSize(11)
                      .maxFontSize(Tokens.fsFoot)
                      .maxLines(1)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  }
                  .id('login_qr_refresh_btn')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.loadQr();
                  })

                  Text(this.qrAuthMode === 'web' ? '切换 App 授权扫码' : '切回标准网页扫码')
                    .id('login_qr_mode_switch_btn')
                    .fontSize(Tokens.fsFoot)
                    .minFontSize(11)
                    .maxFontSize(Tokens.fsFoot)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .border({ width: 1, color: Tokens.line })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.toggleQrAuthMode();
                    })
                }
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)

                // 授权链接预览条（参考 PiliPlus：点击即可复制，便于发至已登录 B 站私信点击授权）
                if (shouldShowQrCopyUrlBar(this.qrUrl, this.expired)) {
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      SymbolGlyph($r('sys.symbol.link'))
                        .fontSize(13)
                        .fontColor([Tokens.dim])
                      Text('授权链接')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                      Blank()
                      Text('点击复制')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Text(this.qrUrl)
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')
                  }
                  .id('login_qr_copy_url_btn')
                  .width('100%')
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .border({ width: 1, color: Tokens.line })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    this.copyQrAuthUrl();
                  })
                }
              }
              .width('100%')
              .padding(20)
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
                  .id('login_sms_country_btn')
                  .onClick(() => {
                    Haptics.tap();
                    this.countryPickerOpen = true;
                  })

                  TextInput({ text: this.phoneInput, placeholder: '输入手机号' })
                    .id('login_sms_phone_input')
                    .type(InputType.PhoneNumber)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rMd)
                    .padding({ left: 14, right: 14 })
                    .onChange((v: string) => {
                      this.phoneInput = v;
                      this.clearStaleSmsError();
                    })
                }
                .width('100%')

                Row({ space: 8 }) {
                  TextInput({ text: this.smsCodeInput, placeholder: '短信验证码' })
                    .id('login_sms_code_input')
                    .type(InputType.Number)
                    .layoutWeight(1)
                    .height(44)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rMd)
                    .padding({ left: 14, right: 14 })
                    .onChange((v: string) => {
                      this.smsCodeInput = v;
                      this.clearStaleSmsError();
                    })
                    .onSubmit(() => { void this.submitSmsLogin(); })

                  Text(this.smsCountdown > 0 ? (this.smsCountdown + 's') : '获取验证码')
                    .id('login_sms_send_btn')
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
                  Column({ space: 6 }) {
                    Text(this.smsStatusText)
                      .id('login_sms_status_text')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.smsStatusIsError ? Tokens.err : Tokens.dim)
                      .width('100%')
                    if (this.smsVerifyUrl !== '') {
                      Text('前往完成安全验证')
                        .id('login_sms_verify_jump_btn')
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => {
                          Haptics.tap();
                          this.enterWebLoginMode(this.smsVerifyUrl);
                        })
                    }
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }

                Text(this.smsBusy ? '处理中...' : '登录')
                  .id('login_sms_submit_btn')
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
                    .id('login_sms_to_web_btn')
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
                  Web({ src: this.h5TargetUrl, controller: this.h5WebCtrl, incognitoMode: true })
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
          .bindSheet($$this.gtSheetOpen, this.geetestSheet(), Mat.sheetOpts(this.hdsOn, '68%', () => {
            this.closeGtSheet();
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
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
