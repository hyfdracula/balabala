import { webview } from '@kit.ArkWeb';
import { AppCtx } from '../../common/AppCtx';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { CourseDetailContent } from '../mine/CourseDetailContent';
import { courseKeyFromUrl, ParsedBiliLink, parseBiliLink, resolveBiliWebRoute } from '../../common/BiliLinkParser';
import { isBiliLotteryH5Url } from '../../common/DynamicLotteryJumpHelper';
import { FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { UpSpaceRouteParam, WebRouteParam } from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { BiliHttp, HttpCookieEntry } from '../../core/net/BiliHttp';

/**
 * 标准移动端 Chrome UA（不携带 ArkWeb/OpenHarmony/HarmonyOS 标识）：
 * B 站充电专属问答（charge-h5）在前端路由守卫中硬编码拦截 HarmonyOS UA 并跳转 `/error?page=HarmonyOS`，
 * 同时桌面端 UA 会重定向至创作者后台。采用标准移动端 Chrome UA 可在应用内完整渲染与交互。
 */
const MOBILE_BILI_WEB_UA: string =
  'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

const ROOT_BACK_PATCH_JS: string =
  '(function(){' +
  'if(!document.getElementById("__balabala_h5_fix")){' +
  'var st=document.createElement("style");st.id="__balabala_h5_fix";' +
  'st.textContent=".isAndroid .shim-top{padding-top:0!important;}.isAndroid #page{--android-navigation-padding:0px!important;padding-top:1.17333rem!important;}";' +
  '(document.head||document.documentElement).appendChild(st);' +
  '}' +
  'if(window.__balabalaBackHooked){return;}' +
  'window.__balabalaBackHooked=true;' +
  'var origGo=window.history.go.bind(window.history);' +
  'window.history.go=function(delta){' +
  'if(delta===-1&&(!window.history.state||!window.history.state.back)&&window.__balabalaWeb&&typeof window.__balabalaWeb.closePage==="function"){' +
  'window.__balabalaWeb.closePage();return;' +
  '}' +
  'return origGo(delta);' +
  '};' +
  '})();';

class BiliWebBridge {
  private readonly onClose: () => void;

  constructor(onClose: () => void) {
    this.onClose = onClose;
  }

  closePage(): void {
    this.onClose();
  }
}

/**
 * 站内 H5 浏览页（用于承载充电专属问答 qa-list / qa-detail / qa-publish 及充电权益页等官方 H5 页面）：
 * - 自动同步当前账号登录态 Cookie 至 ArkWeb（多账号切换/登出自动隔离，不串号）；
 * - 适配移动端 UA 绕过 B 站前端对 HarmonyOS UA 的误拦截；
 * - 拦截站内视频/直播/UP主空间/动态/专栏链接无缝回跳原生页面，支持 WebView 历史回退、深色适配与系统浏览器兜底。
 */
@Component
export struct BiliWebPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('web_view');
  @Prop param: WebRouteParam = { url: '' };

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;

  @State private pageTitle: string = '哔哩哔哩网页';
  @State private currentUrl: string = '';
  @State private loadProgress: number = 0;
  @State private isLoading: boolean = true;
  @State private loadError: string = '';
  @State private courseRevision: number = 0;
  @State private courseVisible: boolean = true;
  private courseKey: string = '';
  @State private menuSheetOpen: boolean = false;

  private webCtrl: webview.WebviewController = new webview.WebviewController();
  private controllerAttached: boolean = false;
  private pageDisposed: boolean = false;
  private lastAuthTag: string = '';
  private readonly shortcutId: string = KeyboardShortcuts.allocId('bweb');
  private readonly webBridge: BiliWebBridge = new BiliWebBridge(() => {
    if (!this.pageDisposed) {
      this.handleBackAction();
    }
  });

  private normalizeInitialUrl(raw: string): string {
    let clean: string = raw.trim();
    if (clean === '') {
      return '';
    }
    if (clean.startsWith('//')) {
      clean = 'https:' + clean;
    } else if (/^http:\/\//i.test(clean)) {
      clean = 'https://' + clean.substring(7);
    } else if (!/^https?:\/\//i.test(clean)) {
      clean = 'https://' + clean;
    }
    const parsed: ParsedBiliLink | null = parseBiliLink(clean);
    if (parsed !== null) {
      const route = resolveBiliWebRoute(parsed, clean);
      if (route !== null) {
        return route.url;
      }
    }
    return clean;
  }

  private defaultTitleForUrl(url: string): string {
    const hint: string = (this.param.title ?? '').trim();
    if (hint !== '' && hint !== '网页链接' && !/^https?:\/\//i.test(hint)) {
      return hint;
    }
    if (isBiliLotteryH5Url(url)) {
      return '互动抽奖';
    }
    const low: string = url.toLowerCase();
    if (low.indexOf('qa-detail') >= 0 || low.indexOf('/qa/detail') >= 0) {
      return '充电专属问答详情';
    }
    if (low.indexOf('qa-publish') >= 0) {
      return '发起充电专属提问';
    }
    if (low.indexOf('qa-list') >= 0 || low.indexOf('qa-set') >= 0 || low.indexOf('/qa/list') >= 0) {
      return '充电专属问答';
    }
    if (low.indexOf('/upower/') >= 0 || low.indexOf('/charge/h5/') >= 0) {
      return '充电专属';
    }
    if (low.indexOf('music.bilibili.com/h5/music-detail') >= 0) {
      return '音乐详情';
    }
    if (low.indexOf('pay.bilibili.com') >= 0 && low.indexOf('battery') >= 0) {
      return '电池充值';
    }
    if (low.indexOf('live-app-guard') >= 0) {
      return '大航海权益';
    }
    return '哔哩哔哩网页';
  }

  private resolvedUpMid(): number {
    if (this.param.upMid !== undefined && this.param.upMid > 0) {
      return Math.floor(this.param.upMid);
    }
    const parsed: ParsedBiliLink | null = parseBiliLink(this.currentUrl !== '' ? this.currentUrl : this.param.url);
    if (parsed !== null && parsed.mid > 0) {
      return Math.floor(parsed.mid);
    }
    return 0;
  }

  private isTrustedBiliWebHost(rawUrl: string): boolean {
    const clean: string = rawUrl.trim();
    const m: RegExpExecArray | null = /^https?:\/\/([^\/?#]+)/i.exec(clean);
    if (m === null || m[1] === undefined) {
      return false;
    }
    const auth: string = m[1];
    if (auth.indexOf('@') >= 0 || auth.indexOf('\\') >= 0) {
      return false;
    }
    const colon: number = auth.indexOf(':');
    const host: string = (colon >= 0 ? auth.substring(0, colon) : auth).toLowerCase();
    return host === 'bilibili.com' || host.endsWith('.bilibili.com');
  }

  private clearWebCookiesOnly(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync(false);
    } catch (_e) {
    }
  }

  private syncBiliCookiesToWeb(targetUrl: string): void {
    if (!this.isTrustedBiliWebHost(targetUrl)) {
      this.clearWebCookiesOnly();
      return;
    }
    const hosts: string[] = [
      'https://www.bilibili.com',
      'https://api.bilibili.com',
      'https://api.vc.bilibili.com',
      'https://t.bilibili.com',
      'https://m.bilibili.com',
      'https://member.bilibili.com',
      'https://music.bilibili.com',
      'https://live.bilibili.com',
      'https://pay.bilibili.com',
      'https://link.bilibili.com'
    ];
    this.clearWebCookiesOnly();
    const entries: HttpCookieEntry[] = BiliHttp.cookieEntries();
    for (let i = 0; i < entries.length; i++) {
      const entry: HttpCookieEntry = entries[i];
      if (entry.name === '' || entry.value === '') {
        continue;
      }
      // 会话凭证保留 HttpOnly 与 SameSite=Lax；bili_jct 等 CSRF 令牌需供 B 站官方 H5 脚本读取，保留 SameSite=Lax
      const isHttpOnlySecret: boolean = entry.name === 'SESSDATA' || entry.name === 'DedeUserID__ckMd5';
      const attrSuffix: string = isHttpOnlySecret
        ? '; Domain=.bilibili.com; Path=/; Secure; HttpOnly; SameSite=Lax'
        : '; Domain=.bilibili.com; Path=/; Secure; SameSite=Lax';
      const cookieStr: string = entry.name + '=' + entry.value + attrSuffix;
      for (let j = 0; j < hosts.length; j++) {
        try {
          webview.WebCookieManager.configCookieSync(hosts[j], cookieStr, false, true);
        } catch (_ce) {
        }
      }
    }
    try {
      webview.WebCookieManager.saveCookieSync();
    } catch (_se) {
    }
  }

  private isUpowerH5Url(url: string): boolean {
    const low: string = url.toLowerCase();
    return low.indexOf('bilibili.com/h5/upower/') >= 0 ||
      low.indexOf('bilibili.com/charge/h5/') >= 0;
  }

  private isLoginGateUrl(url: string): boolean {
    const low: string = url.toLowerCase();
    return low.indexOf('passport.bilibili.com/login') >= 0 ||
      low.indexOf('passport.bilibili.com/h5-app/passport/login') >= 0;
  }

  private handleBackAction(): boolean {
    if (this.menuSheetOpen) {
      this.menuSheetOpen = false;
      return true;
    }
    if (this.controllerAttached) {
      try {
        if (this.webCtrl.accessBackward()) {
          Haptics.soft();
          this.webCtrl.backward();
          return true;
        }
      } catch (_e) {
      }
    }
    Haptics.soft();
    this.stack.pop();
    return true;
  }

  private reloadCurrentPage(): void {
    if (this.courseKey !== '') {
      this.courseRevision++;
      return;
    }
    if (!this.controllerAttached) {
      return;
    }
    this.loadError = '';
    this.isLoading = true;
    this.loadProgress = 12;
    const target: string = this.currentUrl !== '' ? this.currentUrl : this.normalizeInitialUrl(this.param.url);
    this.syncBiliCookiesToWeb(target);
    try {
      if (target !== '') {
        this.webCtrl.loadUrl(target);
      } else {
        this.webCtrl.refresh();
      }
    } catch (_e) {
      this.isLoading = false;
    }
  }

  private openInSystemBrowser(): void {
    const target: string = this.currentUrl !== '' ? this.currentUrl : this.normalizeInitialUrl(this.param.url);
    if (target === '') {
      return;
    }
    Haptics.tap();
    void AppCtx.openSystemUrl(target).then((opened: boolean) => {
      if (!opened) {
        Format.copyText(target);
        Toast.info('已复制链接，可在浏览器粘贴打开');
      }
    });
  }

  private copyCurrentUrl(): void {
    const target: string = this.currentUrl !== '' ? this.currentUrl : this.normalizeInitialUrl(this.param.url);
    if (target === '') {
      return;
    }
    Haptics.soft();
    Format.copyText(target);
    Toast.ok('已复制页面链接');
  }

  private openUpSpace(): void {
    const mid: number = this.resolvedUpMid();
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    const upParam: UpSpaceRouteParam = {
      mid: mid,
      name: 'UID ' + String(mid),
      face: ''
    };
    this.stack.pushPathByName('up_space', upParam);
  }

  private handleInterceptUrl(rawUrl: string, isMainFrame: boolean): boolean {
    const clean: string = rawUrl.trim();
    if (clean === '' || clean === 'about:blank') {
      return false;
    }
    const low: string = clean.toLowerCase();

    // 1. 拦截三方支付 Scheme（允许充电付费拉起系统钱包，其余异常 Scheme 静默拦截防白屏报错）
    if (low.startsWith('alipays://') || low.startsWith('alipay://') ||
      low.startsWith('weixin://') || low.startsWith('hwpay://')) {
      void AppCtx.openSystemUrl(clean);
      return true;
    }

    // 2. 拦截 B 站原生 Scheme 与下载引导页（回跳原生页面或解包为站内 H5）
    if (low.startsWith('bilibili://') || low.startsWith('bili://') || low.startsWith('intent://') ||
      low.indexOf('d.bilibili.com/download_app') >= 0) {
      const parsed: ParsedBiliLink | null = parseBiliLink(clean);
      if (parsed !== null) {
        if ((parsed.kind === 'lottery' || parsed.kind === 'upower_qa' || parsed.kind === 'upower' ||
          parsed.kind === 'music_detail') &&
          parsed.webUrl !== undefined && parsed.webUrl !== '') {
          if (this.controllerAttached && parsed.webUrl !== this.currentUrl) {
            this.currentUrl = parsed.webUrl;
            try {
              this.webCtrl.loadUrl(parsed.webUrl);
            } catch (_e) {
            }
          }
          return true;
        }
        if (parsed.kind !== 'shortlink') {
          void BiliLinkNavigator.open({
            stack: this.stack,
            rawUrl: clean,
            titleHint: ''
          });
          return true;
        }
      }
      return true;
    }

    if (!isMainFrame) {
      return false;
    }

    // 3. PC 创作者端问答链接自动转为移动端 H5
    if (low.indexOf('member.bilibili.com/mall/upower-manage/qa') >= 0) {
      const parsed: ParsedBiliLink | null = parseBiliLink(clean);
      if (parsed !== null && parsed.webUrl !== undefined && parsed.webUrl !== '' && this.controllerAttached) {
        this.currentUrl = parsed.webUrl;
        try {
          this.webCtrl.loadUrl(parsed.webUrl);
        } catch (_e) {
        }
        return true;
      }
    }

    // 4. 未登录时触发登录页拦截，引导至应用统一登录页（返回后自动同步登录态并刷新）
    if (this.isLoginGateUrl(clean) && !BiliHttp.hasLoginCookie()) {
      Haptics.tap();
      Toast.info(isBiliLotteryH5Url(this.currentUrl) ? '请先登录 B 站账号以参与互动抽奖' : '请先登录 B 站账号以继续浏览');
      this.stack.pushPathByName('login', null);
      return true;
    }

    // 5. 充电专属与互动抽奖 H5 页面内部跳转直接放行
    if (this.isUpowerH5Url(clean) || isBiliLotteryH5Url(clean)) {
      this.currentUrl = clean;
      return false;
    }

    // 6. 页面内点击视频 / 番剧 / 直播 / UP 主空间 / 动态 / 专栏链接直接回跳原生页
    if (low.startsWith('http://') || low.startsWith('https://')) {
      const parsed: ParsedBiliLink | null = parseBiliLink(clean);
      if (parsed !== null &&
        (parsed.kind === 'video' || parsed.kind === 'bangumi' || parsed.kind === 'course' || parsed.kind === 'live' ||
          parsed.kind === 'space' || parsed.kind === 'article' || parsed.kind === 'opus' ||
          parsed.kind === 'dynamic')) {
        void BiliLinkNavigator.open({
          stack: this.stack,
          rawUrl: clean,
          titleHint: ''
        });
        return true;
      }
    }

    return false;
  }

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    const initial: string = this.normalizeInitialUrl(this.param.url);
    this.currentUrl = initial;
    this.courseKey = courseKeyFromUrl(initial);
    this.isLoading = this.courseKey === '';
    this.pageTitle = this.defaultTitleForUrl(initial);
    this.lastAuthTag = BiliHttp.authIdentityTag();
    this.webCtrl = new webview.WebviewController();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.controllerAttached = false;
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: this.pageTitle,
      subtitle: '',
      rightSymbol: $r('sys.symbol.dot_grid_1x2'),
      rightAccent: false,
      onBack: () => {
        this.handleBackAction();
      },
      onRight: () => {
        Haptics.tap();
        this.menuSheetOpen = true;
      }
    })
  }

  @Builder
  menuActionItem(sym: Resource, label: string, sub: string, onTap: () => void) {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(sym)
          .fontSize(17)
          .fontColor([Tokens.fg])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(Tokens.surface2)
      .flexShrink(0)

      Column({ space: 2 }) {
        Text(label)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        if (sub !== '') {
          Text(sub)
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([Tokens.dim2])
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      this.menuSheetOpen = false;
      onTap();
    })
  }

  @Builder
  moreMenuSheet() {
    Column({ space: 10 }) {
      Text('页面操作')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ bottom: 2 })

      this.menuActionItem($r('sys.symbol.arrow_clockwise'), '刷新页面', '同步当前账号状态并重新加载', () => {
        Haptics.tap();
        this.reloadCurrentPage();
      })

      if (this.resolvedUpMid() > 0) {
        this.menuActionItem($r('sys.symbol.person'), '前往 UP 主空间', '查看该 UP 主的主页与更多投稿', () => {
          this.openUpSpace();
        })
      }

      this.menuActionItem($r('sys.symbol.link'), '复制链接', this.currentUrl, () => {
        this.copyCurrentUrl();
      })

      this.menuActionItem($r('sys.symbol.arrowshape_turn_up_right'), '在系统浏览器中打开', '交由外部浏览器继续浏览', () => {
        this.openInSystemBrowser();
      })

      Blank().height(Math.max(10, this.bottomInset))
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 8 })
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          if (this.isLoading && this.loadProgress > 0 && this.loadProgress < 100) {
            Row() {
              Row()
                .width(Math.max(8, Math.min(100, this.loadProgress)) + '%')
                .height(2)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            }
            .width('100%')
            .height(2)
            .backgroundColor(Tokens.lineSoft)
          }

          Stack({ alignContent: Alignment.Center }) {
            if (this.courseKey !== '') {
              CourseDetailContent({
                courseKey: this.courseKey,
                revision: this.courseRevision,
                visiblePage: this.courseVisible
              })
            } else {
              Web({ src: '', controller: this.webCtrl })
              .width('100%')
              .height('100%')
              .backgroundColor(Tokens.bg)
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .onlineImageAccess(true)
              .fileAccess(false)
              .mixedMode(MixedMode.None)
              .darkMode(this.themeDark ? WebDarkMode.On : WebDarkMode.Off)
              .forceDarkAccess(this.themeDark)
              .javaScriptProxy({
                object: this.webBridge,
                name: '__balabalaWeb',
                methodList: ['closePage'],
                controller: this.webCtrl
              })
              .onControllerAttached(() => {
                this.controllerAttached = true;
                try {
                  this.webCtrl.setCustomUserAgent(MOBILE_BILI_WEB_UA);
                } catch (_uaErr) {
                }
                const target: string = this.currentUrl !== '' ? this.currentUrl : this.normalizeInitialUrl(this.param.url);
                this.syncBiliCookiesToWeb(target);
                if (target !== '') {
                  try {
                    this.webCtrl.loadUrl(target);
                  } catch (_loadErr) {
                    this.isLoading = false;
                    this.loadError = '页面初始化失败，请稍后重试';
                  }
                } else {
                  this.isLoading = false;
                  this.loadError = '链接地址无效';
                }
              })
              .onLoadIntercept((event: OnLoadInterceptEvent): boolean => {
                try {
                  const reqUrl: string = event.data.getRequestUrl();
                  const isMain: boolean = event.data.isMainFrame();
                  return this.handleInterceptUrl(reqUrl, isMain);
                } catch (_e) {
                  return false;
                }
              })
              .onPageBegin((event: OnPageBeginEvent) => {
                const u: string = (event.url ?? '').trim();
                if (u !== '' && u !== 'about:blank') {
                  this.currentUrl = u;
                  this.loadError = '';
                  this.isLoading = true;
                  if (this.loadProgress < 15) {
                    this.loadProgress = 15;
                  }
                }
              })
              .onProgressChange((event: OnProgressChangeEvent) => {
                this.loadProgress = event.newProgress;
                if (event.newProgress >= 80 && this.controllerAttached) {
                  try {
                    void this.webCtrl.runJavaScript(ROOT_BACK_PATCH_JS);
                  } catch (_jsErr) {
                  }
                }
                if (event.newProgress >= 95) {
                  this.isLoading = false;
                }
              })
              .onTitleReceive((event: OnTitleReceiveEvent) => {
                const t: string = (event.title ?? '').trim();
                if (t !== '' && t !== 'about:blank' && !/^https?:\/\//i.test(t) &&
                  t.indexOf('bilibili.com') < 0) {
                  this.pageTitle = t;
                }
              })
              .onPageEnd((event: OnPageEndEvent) => {
                const u: string = (event.url ?? '').trim();
                if (u !== '' && u !== 'about:blank') {
                  this.currentUrl = u;
                }
                this.isLoading = false;
                this.loadProgress = 100;
                if (this.controllerAttached) {
                  try {
                    void this.webCtrl.runJavaScript(ROOT_BACK_PATCH_JS);
                  } catch (_jsErr) {
                  }
                }
              })
              .onErrorReceive((event: OnErrorReceiveEvent) => {
                try {
                  if (event.request.isMainFrame()) {
                    const info: string = event.error.getErrorInfo();
                    this.isLoading = false;
                    this.loadError = info !== '' ? ('加载失败：' + info) : '页面加载失败，请检查网络连接';
                  }
                } catch (_e) {
                  this.isLoading = false;
                }
              })
              .onWindowExit(() => {
                if (!this.pageDisposed) {
                  this.stack.pop();
                }
              })
            }

            if (this.isLoading && this.loadProgress < 35 && this.loadError === '') {
              Column({ space: 10 }) {
                LoadingProgress()
                  .width(32)
                  .height(32)
                  .color(Tokens.accent)
                Text('正在加载' + (this.pageTitle !== '' ? this.pageTitle : '页面') + '...')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
              .padding(20)
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            }

            if (this.loadError !== '') {
              Column({ space: 14 }) {
                SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
                  .fontSize(38)
                  .fontColor([Tokens.dim2])
                Text(this.loadError)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ maxWidth: 280 })
                Row({ space: 10 }) {
                  Text('重新加载')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 18, right: 18, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      Haptics.tap();
                      this.reloadCurrentPage();
                    })
                  Text('浏览器打开')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      this.openInSystemBrowser();
                    })
                }
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
              .backgroundColor(Tokens.bg)
              .padding(24)
            }
          }
          .width('100%')
          .layoutWeight(1)

          if (this.bottomInset > 0) {
            Row()
              .width('100%')
              .height(this.bottomInset)
              .backgroundColor(Tokens.bg)
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(Tokens.bg)

        Row().width(0).height(0)
          .bindSheet($$this.menuSheetOpen, this.moreMenuSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.menuSheetOpen = false;
          }, false, true, false, this.glassStrength))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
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
    .onShown(() => {
      this.courseVisible = true;
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
      const curAuth: string = BiliHttp.authIdentityTag();
      if (curAuth !== this.lastAuthTag) {
        this.lastAuthTag = curAuth;
        if (this.courseKey === '') {
          this.reloadCurrentPage();
        }
      }
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        if (this.menuSheetOpen) {
          this.menuSheetOpen = false;
          return true;
        }
        if (this.controllerAttached) {
          try {
            if (this.webCtrl.accessBackward()) {
              this.webCtrl.backward();
              return true;
            }
          } catch (_e) {
          }
        }
        return false;
      });
    })
    .onHidden(() => {
      this.courseVisible = false;
      KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    })
    .onBackPressed(() => {
      if (this.menuSheetOpen) {
        this.menuSheetOpen = false;
        return true;
      }
      if (this.controllerAttached) {
        try {
          if (this.webCtrl.accessBackward()) {
            this.webCtrl.backward();
            return true;
          }
        } catch (_e) {
        }
      }
      return false;
    })
  }
}
