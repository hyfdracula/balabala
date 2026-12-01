import { FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AccountProfile, SavedAccountEntry } from '../../common/Types';
import { BiliAuthApi, QrGenerateResult, QrPollResult } from '../../core/api/BiliAuthApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 面向小白极简登录页：
 * - 首选 B 站 App 扫码登录（原生 QRCode 矢量组件 + 自动轮询状态提示）
 * - 附带可折叠「粘贴 Cookie 登录」供高级用户或模拟器调试使用
 */
@Component
export struct LoginPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private qrUrl: string = '';
  @State private qrKey: string = '';
  @State private statusText: string = '正在生成登录二维码...';
  @State private expired: boolean = false;
  @State private showCookieBox: boolean = false;
  @State private cookieInput: string = '';
  @State private savedAccounts: SavedAccountEntry[] = [];

  private pollTimer: number = -1;

  aboutToAppear(): void {
    this.savedAccounts = PrefsStore.loadSavedAccounts();
    void this.loadQr();
  }

  aboutToDisappear(): void {
    this.stopPolling();
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private async loadQr(): Promise<void> {
    this.stopPolling();
    this.expired = false;
    this.qrUrl = '';
    this.statusText = '正在生成登录二维码...';
    const res: QrGenerateResult = await BiliAuthApi.generateWebQr();
    if (!res.ok) {
      this.statusText = res.message;
      this.expired = true;
      return;
    }
    this.qrUrl = res.url;
    this.qrKey = res.qrcodeKey;
    this.statusText = '请使用哔哩哔哩手机 App 扫一扫';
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

  private switchAccount(acc: SavedAccountEntry): void {
    Haptics.confirm();
    BiliHttp.clearAuthCookies();
    const ok: boolean = BiliHttp.importRawCookieString(acc.cookieStr);
    if (ok) {
      Toast.ok('已切换至「' + acc.uname + '」');
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      this.stack.pop();
    } else {
      Toast.err('凭据无效，请重新扫码登录');
    }
  }

  private async pollOnce(): Promise<void> {
    if (this.qrKey === '') {
      return;
    }
    const res: QrPollResult = await BiliAuthApi.pollWebQr(this.qrKey);
    if (res.status === 'success') {
      this.stopPolling();
      await this.persistCurrentAccount();
      Haptics.success();
      Toast.ok('登录成功，正在同步个人数据');
      AppStorage.setOrCreate('authRefreshTick', Date.now());
      this.stack.pop();
    } else if (res.status === 'scanned') {
      this.statusText = '已扫码，请在手机上点击「确认登录」';
    } else if (res.status === 'expired') {
      this.stopPolling();
      this.expired = true;
      this.statusText = '二维码已过期，点击刷新';
    }
  }

  private submitCookie(): void {
    const ok: boolean = BiliHttp.importRawCookieString(this.cookieInput);
    if (!ok) {
      Toast.err('未识别到 SESSDATA，请检查 Cookie 内容');
      return;
    }
    Haptics.success();
    void this.persistCurrentAccount();
    Toast.ok('凭据已保存，正在校验账号');
    AppStorage.setOrCreate('authRefreshTick', Date.now());
    this.stack.pop();
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '登录 B 站账号',
      subtitle: '凭据仅存本机，解锁 1080P+ 与收藏/动态',
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 16 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          // 多账号快捷切换（对齐 PiliPlus 多账号管理）
            if (this.savedAccounts.length > 0) {
              Column({ space: 10 }) {
                Row() {
                  Text('已保存账号（一键切换）')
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
                      .width(38)
                      .height(38)
                      .borderRadius(19)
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
                        Toast.ok('已移除该保存账号');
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
              .padding(16)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            }

            Column({ space: 16 }) {
              Text('扫码登录')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)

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

              Row({ space: 10 }) {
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
            }
            .width('100%')
            .padding(22)
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .alignItems(HorizontalAlign.Center)

            Column({ space: 10 }) {
              Row() {
                Text('其他登录方式（粘贴 Cookie）')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                Blank()
                SymbolGlyph(this.showCookieBox ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                  .fontSize(15)
                  .fontColor([Tokens.dim2])
              }
              .width('100%')
              .padding({ top: 4, bottom: 4 })
              .onClick(() => {
                Haptics.tap();
                this.showCookieBox = !this.showCookieBox;
              })

              if (this.showCookieBox) {
                TextArea({ text: this.cookieInput, placeholder: '粘贴含 SESSDATA=...; bili_jct=... 的完整 Cookie' })
                  .width('100%')
                  .height(92)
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
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Text('隐私说明：登录凭据仅加密保存在当前设备本地，不经任何第三方服务器。不登录也可免账号刷推荐、看热门和搜索视频。')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .lineHeight(18)
              .padding({ left: 6, right: 6 })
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
