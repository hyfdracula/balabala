import { BREAKPOINT_SM_END, resolvePagePad } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { VividSpinIcon } from '../../common/MotionWidgets';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AccountProfile,
  FavDetailRouteParam,
  FavFolderItem,
  OfflineCacheItem,
  PlayerRouteParam,
  RelationsRouteParam,
  SavedAccountEntry,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import { BiliAuthApi, ProfileFetchResult, emptyAccountProfile } from '../../core/api/BiliAuthApi';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCardView';

/**
 * 旗舰重构「我的」页（完全落地一屏高频直达设计）：
 * 1) 顶栏合并为单一「消息中心」+「设置」两枚玻璃按钮，上滑启用高密度磨砂彻底杜绝穿帮；
 * 2) 压缩顶部个人抬头卡（UID/硬币/经验下沉至个人空间弹层），首屏直接释放 ~95vp 空间；
 * 3) 首屏上半区 2+2 Bento 高频区：淡粉视觉焦点「稍后再看」+「离线缓存」+「AI 总结」/「视频笔记」，零底栏遮挡；
 * 4) 紧凑「继续观看（历史记录 >）」带深底槽粉色进度条；
 * 5) 「我的收藏」采用叠层文件夹轮廓 + 首个视频真实封面 + 数量角标，整合「追番 · 影视 | 全部 >」。
 */
@Component
export struct MineTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('showVipBadge') showVipBadge: boolean = true;
  @StorageLink('hideMessageEntry') hideMessageEntry: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('authRefreshTick') @Watch('onRefreshSignal') authRefreshTick: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink('mineAssetsTick') @Watch('onAssetsSignal') mineAssetsTick: number = 0;
  @StorageLink('settingsRev') @Watch('onMineSettingsChange') settingsRev: number = 0;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('mineProfileTapTick') @Watch('onMineProfileTap') mineProfileTapTick: number = 0;

  @State private profile: AccountProfile = emptyAccountProfile();
  @State private historyItems: VideoCardItem[] = [];
  @State private watchLaterItems: VideoCardItem[] = [];
  @State private watchLaterCount: number = 0;
  @State private favFolders: FavFolderItem[] = [];
  @State private unreadMsgCount: number = 0;
  @State private todayCoinExp: number = 0;
  @State private showWatchLaterPreview: boolean = true;
  @State private cardOrder: string[] = ['bento', 'history', 'watch_later', 'favorites'];
  @State private aiSummaryCount: number = 0;
  @State private noteCount: number = 0;
  @State private offlineCount: number = 0;
  @State private offlineBytes: number = 0;
  @State private scrolled: boolean = false;
  @State private refreshing: boolean = false;
  @State private profileSheetOpen: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private entered: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private enterTimer: number = -1;
  private profileNeedsRetry: boolean = false;
  private reloadSeq: number = 0;

  private buildHydratedLocalProfile(): AccountProfile | null {
    if (!BiliHttp.hasLoginCookie()) {
      return null;
    }
    const cookieMid: number = BiliHttp.cookieMid();
    const cached: AccountProfile | null = PrefsStore.loadCachedProfile();
    if (cached !== null && cached.isLogin && cached.mid > 0 && (cookieMid <= 0 || cached.mid === cookieMid)) {
      return cached;
    }
    const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    for (let i = 0; i < saved.length; i++) {
      if (cookieMid > 0 && saved[i].mid === cookieMid) {
        const p: AccountProfile = emptyAccountProfile();
        p.isLogin = true;
        p.mid = saved[i].mid;
        p.uname = saved[i].uname !== '' ? saved[i].uname : ('UID ' + saved[i].mid);
        p.face = saved[i].face;
        return p;
      }
    }
    if (cookieMid > 0) {
      const fallback: AccountProfile = emptyAccountProfile();
      fallback.isLogin = true;
      fallback.mid = cookieMid;
      fallback.uname = 'UID ' + cookieMid;
      return fallback;
    }
    return null;
  }

  aboutToAppear(): void {
    const hydrated: AccountProfile | null = this.buildHydratedLocalProfile();
    if (hydrated !== null) {
      this.profile = hydrated;
      this.syncTopBarState();
    }
    this.reloadLocalCounts();
    void this.reloadAll();
    if (this.shellTab === 2) {
      this.triggerEntrance();
    }
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private onShellTabChange(): void {
    if (this.shellTab === 2) {
      this.triggerEntrance();
      if (BiliHttp.hasLoginCookie() && (!this.profile.isLogin || this.profileNeedsRetry) && !this.refreshing) {
        void this.reloadAll();
      }
    }
  }

  private onForegroundResume(): void {
    if (this.profileNeedsRetry && BiliHttp.hasLoginCookie() && !this.refreshing) {
      void this.reloadAll();
    }
  }

  private triggerEntrance(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      this.entered = true;
      return;
    }
    this.wave.reset();
    this.hdrEntered = false;
    this.entered = false;
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
    }
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      this.hdrEntered = true;
      this.entered = true;
    }, 28);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private onRefreshSignal(): void {
    void this.reloadAll();
  }

  private onAssetsSignal(): void {
    this.reloadLocalCounts();
    if (BiliHttp.hasLoginCookie()) {
      void this.refreshWatchLaterCount();
    }
  }

  private onMineSettingsChange(): void {
    const cfg = PrefsStore.settings();
    this.showWatchLaterPreview = cfg.mineShowWatchLaterPreview;
    this.cardOrder = cfg.mineCardOrder.slice();
  }

  private reloadLocalCounts(): void {
    const cfg = PrefsStore.settings();
    this.showWatchLaterPreview = cfg.mineShowWatchLaterPreview;
    this.cardOrder = cfg.mineCardOrder.slice();
    this.aiSummaryCount = PrefsStore.loadAiSummaries().length;
    this.noteCount = PrefsStore.loadNotes().length;
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    this.offlineCount = caches.length;
    let totalBytes: number = 0;
    for (let i = 0; i < caches.length; i++) {
      totalBytes += caches[i].sizeBytes;
    }
    this.offlineBytes = totalBytes;
    if (!BiliHttp.hasLoginCookie()) {
      this.historyItems = PrefsStore.loadLocalHistory();
    }
  }

  private async refreshWatchLaterCount(): Promise<void> {
    const wl: VideoCardItem[] = await BiliUserApi.fetchWatchLater(1, 50);
    this.watchLaterItems = wl;
    this.watchLaterCount = wl.length;
  }

  private onMineProfileTap(): void {
    if (this.mineProfileTapTick <= 0) {
      return;
    }
    if (!this.profile.isLogin) {
      this.stack.pushPathByName('login', null);
    } else {
      this.profileSheetOpen = true;
    }
  }

  private syncTopBarState(): void {
    AppStorage.setOrCreate('mineLoggedIn', this.profile.isLogin);
    AppStorage.setOrCreate('mineStatusSub',
      this.profile.isLogin ? ('LV' + this.profile.level + ' · ' + this.profile.uname) : '点击登录账号');
    AppStorage.setOrCreate('mineUnreadMsg', this.unreadMsgCount);
  }

  private async reloadAll(): Promise<void> {
    const seq: number = ++this.reloadSeq;
    this.refreshing = true;
    this.reloadLocalCounts();
    if (!BiliHttp.hasLoginCookie()) {
      this.profileNeedsRetry = false;
      this.profile = emptyAccountProfile();
      this.historyItems = PrefsStore.loadLocalHistory();
      this.watchLaterItems = [];
      this.watchLaterCount = 0;
      this.favFolders = [];
      this.unreadMsgCount = 0;
      this.todayCoinExp = 0;
      this.syncTopBarState();
      this.refreshing = false;
      return;
    }
    const res: ProfileFetchResult = await BiliAuthApi.fetchProfileWithStatus();
    if (seq !== this.reloadSeq) {
      return;
    }
    if (res.authState === 'logged_in' && res.profile.isLogin && res.profile.mid > 0) {
      this.profileNeedsRetry = false;
      this.profile = res.profile;
      const ck: string = BiliHttp.cookieHeader();
      if (ck !== '') {
        PrefsStore.saveAccountEntry({
          mid: res.profile.mid,
          uname: res.profile.uname,
          face: res.profile.face,
          cookieStr: ck,
          updatedAt: Date.now()
        });
      }
      const results = await Promise.all([
        BiliUserApi.fetchHistory(0, 0, 12),
        BiliUserApi.fetchWatchLater(1, 50),
        BiliUserApi.fetchFavFoldersWithFirstCovers(res.profile.mid),
        BiliUserApi.fetchMessageUnreadTotal(),
        BiliUserApi.fetchTodayCoinExp()
      ]);
      if (seq !== this.reloadSeq) {
        return;
      }
      this.historyItems = results[0].items.length > 0 ? results[0].items : PrefsStore.loadLocalHistory();
      this.watchLaterItems = results[1];
      this.watchLaterCount = results[1].length;
      this.favFolders = results[2];
      this.unreadMsgCount = results[3];
      this.todayCoinExp = results[4];
    } else if (res.authState === 'transient_error' && BiliHttp.hasLoginCookie()) {
      // 网络抖动或冷启动风控时保留已登录态缓存，避免闪回「点击登录」造成假掉登录
      this.profileNeedsRetry = true;
      if (!this.profile.isLogin) {
        const hydrated: AccountProfile | null = this.buildHydratedLocalProfile();
        if (hydrated !== null) {
          this.profile = hydrated;
        }
      }
    } else {
      this.profileNeedsRetry = false;
      this.profile = emptyAccountProfile();
      this.historyItems = PrefsStore.loadLocalHistory();
      this.watchLaterItems = [];
      this.watchLaterCount = 0;
      this.favFolders = [];
      this.unreadMsgCount = 0;
      this.todayCoinExp = 0;
    }
    this.syncTopBarState();
    this.refreshing = false;
  }

  private openVideo(item: VideoCardItem): void {
    if (!item.isLive && item.bvid !== '') {
      PlayPreloadCache.warmVideo(item.bvid, item.cid);
    }
    const p: PlayerRouteParam = {
      bvid: item.bvid,
      aid: item.aid,
      cid: item.cid,
      title: item.title,
      cover: item.cover,
      ownerName: item.ownerName,
      ownerMid: item.ownerMid,
      ownerFace: item.ownerFace,
      duration: item.duration
    };
    this.stack.pushPathByName('player', p);
  }

  private openFolder(folder: FavFolderItem): void {
    const p: FavDetailRouteParam = {
      mediaId: folder.id,
      title: folder.title,
      cover: folder.cover,
      mediaCount: folder.mediaCount
    };
    this.stack.pushPathByName('fav_detail', p);
  }

  private openSelfSpace(): void {
    if (!this.profile.isLogin) {
      this.stack.pushPathByName('login', null);
      return;
    }
    const p: UpSpaceRouteParam = {
      mid: this.profile.mid,
      name: this.profile.uname,
      face: this.profile.face
    };
    this.stack.pushPathByName('up_space', p);
  }

  private progressRatio(item: VideoCardItem): number {
    if (item.duration <= 0 || item.progressSec <= 0) {
      return 0;
    }
    return Math.min(1, Math.max(0.04, item.progressSec / item.duration));
  }

  @Builder
  profileDetailSheet() {
    Column({ space: 14 }) {
      Row({ space: 12 }) {
        if (this.profile.face !== '') {
          Image(this.profile.face)
            .width(56)
            .height(56)
            .borderRadius(28)
            .objectFit(ImageFit.Cover)
        }
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(this.profile.uname)
              .fontSize(Tokens.fsTitle)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('LV' + this.profile.level)
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.levelBg)
          }
          Text('UID ' + this.profile.mid + ' · 硬币 ' + this.profile.coins)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')

      // 经验条收纳在二级账号详情面板，不占首页首屏空间
      Column({ space: 6 }) {
        Row() {
          Text('成长经验')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.profile.currentExp + ' / ' + this.profile.nextExp)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .width('100%')

        Progress({
          value: this.profile.currentExp,
          total: Math.max(1, this.profile.nextExp),
          type: ProgressType.Linear
        })
          .width('100%')
          .height(6)
          .color(Tokens.accent)
          .backgroundColor(Tokens.surface3)

        // PiliNara 每日投币经验进度指示
        Row() {
          Text('今日投币经验')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim)
          Blank()
          Text(this.todayCoinExp + ' / 50' + (this.todayCoinExp >= 50 ? '（已满）' : ''))
            .fontSize(Tokens.fsCaption)
            .fontColor(this.todayCoinExp >= 50 ? Tokens.accent : Tokens.dim2)
        }
        .width('100%')
        .padding({ top: 6 })

        Progress({
          value: this.todayCoinExp,
          total: 50,
          type: ProgressType.Linear
        })
          .width('100%')
          .height(5)
          .color(this.todayCoinExp >= 50 ? '#10B981' : Tokens.accent)
          .backgroundColor(Tokens.surface3)
      }
      .width('100%')
      .padding(14)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)

      Row({ space: 8 }) {
        Text('关注 ' + this.profile.following)
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.profileSheetOpen = false;
            const p: RelationsRouteParam = { mid: this.profile.mid, mode: 'following', title: '我的关注' };
            this.stack.pushPathByName('relations', p);
          })

        Text('粉丝 ' + this.profile.follower)
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.profileSheetOpen = false;
            const p: RelationsRouteParam = { mid: this.profile.mid, mode: 'follower', title: '我的粉丝' };
            this.stack.pushPathByName('relations', p);
          })

        Text('切换账号')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.profileSheetOpen = false;
            this.stack.pushPathByName('login', null);
          })
      }
      .width('100%')

      Row({ space: 10 }) {
        Text('进入个人空间')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.profileSheetOpen = false;
            this.openSelfSpace();
          })

        Text('退出登录')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.err)
          .textAlign(TextAlign.Center)
          .layoutWeight(0.75)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.warn();
            this.profileSheetOpen = false;
            void BiliAuthApi.logout().then(() => {
              Toast.ok('已退出当前账号');
              AppStorage.setOrCreate('authRefreshTick', Date.now());
            });
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 24 })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Refresh({ refreshing: $$this.refreshing }) {
        Scroll(this.scroller) {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 1. 紧凑型个人抬头卡（释放首屏高度）
            Row({ space: 12 }) {
              if (this.profile.isLogin && this.profile.face !== '') {
                Image(this.profile.face)
                  .width(48)
                  .height(48)
                  .borderRadius(24)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.person_fill'))
                    .fontSize(24)
                    .fontColor([Tokens.accent])
                }
                .width(48)
                .height(48)
                .borderRadius(24)
                .backgroundColor(Tokens.accentSoft)
              }

              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Text(this.profile.isLogin ? this.profile.uname : '点击登录 B 站账号')
                    .fontSize(17)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  if (this.showVipBadge && this.profile.isLogin && this.profile.vipLabel !== '') {
                    Text(this.profile.vipLabel)
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.gold)
                  }
                  if (this.profile.isLogin && this.profile.level > 0) {
                    Text('LV' + this.profile.level)
                      .fontSize(10)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.levelBg)
                  }
                }
                .alignItems(VerticalAlign.Center)

                if (this.profile.isLogin) {
                  Text('关注 ' + this.profile.following + ' · 动态 ' + this.profile.dynamicCount + ' · 粉丝 ' + this.profile.follower)
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              Row({ space: 2 }) {
                Text(this.profile.isLogin ? '空间' : '登录')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tap();
              if (this.profile.isLogin) {
                this.profileSheetOpen = true;
              } else {
                this.stack.pushPathByName('login', null);
              }
            })

            // 2. 首屏高频快捷区（手机保持 2+2 双行，折叠屏展开内屏与平板自适应四列单行释放纵向空间）
            if (this.winWidthVp >= BREAKPOINT_SM_END) {
              Row({ space: 10 }) {
                Row({ space: 9 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.clock_fill'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 120), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 24,
                    slotSize: 26
                  })
                  Column({ space: 2 }) {
                    Text('历史记录')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Row({ space: 2 }) {
                      Text(String(this.historyItems.length))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .contentTransition(Motion.numTransitionIfPos(this.historyItems.length))
                      Text('条')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .layoutWeight(1)
                .padding({ left: 12, right: 10, top: 13, bottom: 13 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('history', null);
                })

                Row({ space: 9 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.arrow_down_circle'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 140), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 24,
                    slotSize: 26
                  })
                  Column({ space: 2 }) {
                    Text('离线缓存')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Row({ space: 2 }) {
                      Text(String(this.offlineCount))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .contentTransition(Motion.numTransitionIfPos(this.offlineCount))
                      Text('个')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .layoutWeight(1)
                .padding({ left: 12, right: 10, top: 13, bottom: 13 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_offline', null);
                })

                Row({ space: 9 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.wand_and_stars'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 160), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 24,
                    slotSize: 26
                  })
                  Column({ space: 2 }) {
                    Text('AI 总结')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Row({ space: 2 }) {
                      Text(String(this.aiSummaryCount))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .contentTransition(Motion.numTransitionIfPos(this.aiSummaryCount))
                      Text('篇')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .layoutWeight(1)
                .padding({ left: 12, right: 10, top: 13, bottom: 13 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_ai', null);
                })

                Row({ space: 9 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.square_and_pencil'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 180), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 24,
                    slotSize: 26
                  })
                  Column({ space: 2 }) {
                    Text('视频笔记')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                    Row({ space: 2 }) {
                      Text(String(this.noteCount))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .contentTransition(Motion.numTransitionIfPos(this.noteCount))
                      Text('条')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .layoutWeight(1)
                .padding({ left: 12, right: 10, top: 13, bottom: 13 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_notes', null);
                })
              }
              .width('100%')
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('mine_row1', n); })
            } else {
            Column({ space: 9 }) {
              // Row 1：历史记录 + 离线缓存（与下方 AI 总结 / 视频笔记完全统一风格，大气 25vp 图标）
              Row({ space: 9 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.clock_fill'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 120), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 25,
                    slotSize: 27
                  })
                  Text('历史记录')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Row({ space: 2 }) {
                    Text(String(this.historyItems.length))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .contentTransition(Motion.numTransitionIfPos(this.historyItems.length))
                    Text('条')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .padding({ left: 13, right: 12, top: 15, bottom: 15 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('history', null);
                })

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.arrow_down_circle'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row1', 140), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 25,
                    slotSize: 27
                  })
                  Text('离线缓存')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Row({ space: 2 }) {
                    Text(String(this.offlineCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .contentTransition(Motion.numTransitionIfPos(this.offlineCount))
                    Text('个')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .padding({ left: 13, right: 12, top: 15, bottom: 15 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_offline', null);
                })
              }
              .width('100%')
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('mine_row1', n); })

              // Row 2：AI 总结 + 视频笔记（同款统一风格 + 大气 25vp 图标）
              Row({ space: 9 }) {
                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.wand_and_stars'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row2', 180), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 25,
                    slotSize: 27
                  })
                  Text('AI 总结')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Row({ space: 2 }) {
                    Text(String(this.aiSummaryCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .contentTransition(Motion.numTransitionIfPos(this.aiSummaryCount))
                    Text('篇')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .padding({ left: 13, right: 12, top: 15, bottom: 15 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_ai', null);
                })

                Row({ space: 8 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.square_and_pencil'),
                    entered: this.entered,
                    cardDelay: Motion.bloomDelayByDistance(this.wave.distanceOf('mine_row2', 200), Motion.BASE_DELAY_PRIMARY),
                    glyphSize: 25,
                    slotSize: 27
                  })
                  Text('视频笔记')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Row({ space: 2 }) {
                    Text(String(this.noteCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .contentTransition(Motion.numTransitionIfPos(this.noteCount))
                    Text('条')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .padding({ left: 13, right: 12, top: 15, bottom: 15 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('hub_notes', null);
                })
              }
              .width('100%')
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('mine_row2', n); })
            }
            .width('100%')
            }

            // 3. 稍后再看（与历史记录互换位置，紧凑横向轨道直接预览播放队列）
            Column({ space: 8 }) {
              Row() {
                Text('稍后再看')
                  .fontSize(Tokens.fsSection)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Blank()
                Row({ space: 2 }) {
                  Text(this.profile.isLogin && this.watchLaterCount > 0 ? ('全部 ' + this.watchLaterCount) : '全部')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(13)
                    .fontColor([Tokens.dim2])
                }
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('watch_later', null);
                })
              }
              .width('100%')

              if (!this.profile.isLogin) {
                Row({ space: 10 }) {
                  SymbolGlyph($r('sys.symbol.clock_fill'))
                    .fontSize(18)
                    .fontColor([Tokens.accent])
                  Text('登录后即可同步稍后再看队列')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                  Text('去登录')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .padding(14)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('login', null);
                })
              } else if (this.watchLaterItems.length === 0) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.clock'))
                    .fontSize(18)
                    .fontColor([Tokens.dim2])
                  Text('暂无稍后再看视频')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')
                .padding(16)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
              } else if (this.showWatchLaterPreview) {
                Scroll() {
                  Row({ space: 10 }) {
                    ForEach(this.watchLaterItems.slice(0, 10), (item: VideoCardItem, idx: number) => {
                      Column({ space: 5 }) {
                        Stack({ alignContent: Alignment.BottomStart }) {
                          Image(item.cover)
                            .id('hl_mine_wl_' + item.id)
                            .width(156)
                            .height(90)
                            .borderRadius(Tokens.rMd)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)

                          Row() {
                            VideoCoverMoreButton({
                              item: item,
                              hideWatchLater: true,
                              compact: true
                            })
                          }
                          .position({ right: 5, top: 5 })

                          if (item.duration > 0) {
                            Text(Format.duration(item.duration))
                              .fontSize(10)
                              .fontColor('#FFFFFF')
                              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                              .borderRadius(5)
                              .backgroundColor('#99000000')
                              .position({ x: 112, y: 66 })
                          }

                          if (item.progressSec > 0 && item.duration > 0) {
                            Stack({ alignContent: Alignment.Start }) {
                              Row()
                                .width('100%')
                                .height(3.5)
                                .backgroundColor('#73000000')
                              Row()
                                .width(Math.round(156 * this.progressRatio(item)))
                                .height(3.5)
                                .backgroundColor(Tokens.accent)
                            }
                            .width(156)
                            .height(3.5)
                            .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                            .clip(true)
                          }
                        }
                        .width(156)
                        .height(90)

                        Text(item.title)
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width(156)

                        Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(item.ownerMid, item.ownerName) : item.ownerName)
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width(156)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        Haptics.tap();
                        HeroTransition.captureForPlayer(
                          this.getUIContext(),
                          'hl_mine_wl_' + item.id,
                          Tokens.rMd,
                          HeroTransition.playerMatchKey(item.bvid, item.roomId)
                        );
                        if (!item.isLive && item.bvid !== '') {
                          PlayPreloadCache.warmVideo(item.bvid, item.cid);
                        }
                        const p: PlayerRouteParam = {
                          bvid: item.bvid, aid: item.aid, cid: item.cid, title: item.title, cover: item.cover,
                          ownerName: item.ownerName, ownerMid: item.ownerMid, ownerFace: item.ownerFace,
                          duration: item.duration, playlist: this.watchLaterItems, playlistIndex: idx
                        };
                        this.stack.pushPathByName('player', p);
                      })
                    }, (item: VideoCardItem) => 'wl_' + item.id + '_' + item.progressSec)
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .align(Alignment.Start)
                .scrollBar(BarState.Off)
                .width('100%')
              }
            }
            .width('100%')

            // 4. 我的收藏（真实首个视频封面 + 文件夹叠层边线 + 整合「追番 · 影视 | 全部 >」）
            Column({ space: 8 }) {
              Row() {
                Text('我的收藏')
                  .fontSize(Tokens.fsSection)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Blank()
                Row({ space: 8 }) {
                  Text('追番 · 影视')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                    .onClick(() => {
                      Haptics.tap();
                      this.stack.pushPathByName('favorites_bangumi', null);
                    })
                  Text('|')
                    .fontSize(11)
                    .fontColor(Tokens.line)
                  Row({ space: 2 }) {
                    Text('全部')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(13)
                      .fontColor([Tokens.dim2])
                  }
                  .onClick(() => {
                    Haptics.tap();
                    this.stack.pushPathByName('favorites', null);
                  })
                }
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')

              if (!this.profile.isLogin) {
                Row({ space: 10 }) {
                  SymbolGlyph($r('sys.symbol.star_fill'))
                    .fontSize(18)
                    .fontColor([Tokens.accent])
                  Text('登录后即可查看你的全部收藏夹、追番与追剧')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                  Text('去登录')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .padding(14)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .onClick(() => {
                  Haptics.tap();
                  this.stack.pushPathByName('login', null);
                })
              } else if (this.favFolders.length === 0) {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(18)
                    .fontColor([Tokens.dim2])
                  Text('还没有创建收藏夹')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')
                .padding(16)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
              } else {
                Scroll() {
                  Row({ space: 10 }) {
                    ForEach(this.favFolders, (folder: FavFolderItem) => {
                      Column({ space: 6 }) {
                        // 叠层文件夹轮廓 + 真实首个视频封面
                        Column() {
                          // 顶部微露的文件夹叠卡边线
                          Row()
                            .width(136)
                            .height(5)
                            .borderRadius({ topLeft: 8, topRight: 8 })
                            .backgroundColor(this.themeDark ? '#28FFFFFF' : '#1A18191C')

                          Stack({ alignContent: Alignment.BottomEnd }) {
                            if (folder.cover !== '') {
                              Image(folder.cover)
                                .width(156)
                                .height(92)
                                .borderRadius(Tokens.rMd)
                                .objectFit(ImageFit.Cover)
                                .backgroundColor(Tokens.surface2)
                            } else {
                              // 仅当收藏夹为空没有视频时，使用柔和无 AI 味的极简暗影占位
                              Stack({ alignContent: Alignment.Center }) {
                                SymbolGlyph($r('sys.symbol.play_square'))
                                  .fontSize(26)
                                  .fontColor([Tokens.dim2])
                              }
                              .width(156)
                              .height(92)
                              .borderRadius(Tokens.rMd)
                              .backgroundColor(Tokens.surface2)
                            }

                            Text(String(folder.mediaCount))
                              .fontSize(11)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#FFFFFF')
                              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                              .borderRadius(6)
                              .backgroundColor('#99000000')
                              .margin({ right: 6, bottom: 6 })
                          }
                          .width(156)
                          .height(92)
                        }
                        .alignItems(HorizontalAlign.Center)

                        Text(folder.title)
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .width(156)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onClick(() => {
                        Haptics.tap();
                        this.openFolder(folder);
                      })
                    }, (folder: FavFolderItem) => String(folder.id) + '_' + folder.cover)
                  }
                  .constraintSize({ minWidth: '100%' })
                  .justifyContent(FlexAlign.Start)
                }
                .scrollable(ScrollDirection.Horizontal)
                .align(Alignment.TopStart)
                .scrollBar(BarState.Off)
                .width('100%')
              }
            }
            .width('100%')

            // 留足悬浮底栏呼吸空间，首屏干净无遮挡
            Blank().height(this.bottomInset + Tokens.dockReserve + 22)
          }
          .width('100%')
          .constraintSize(this.winWidthVp >= 1080 ? { maxWidth: 960 } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onDidScroll(() => {
          const y: number = this.scroller.currentOffset().yOffset;
          const isSc: boolean = y > 10;
          if (isSc !== this.scrolled) {
            this.scrolled = isSc;
          }
        })
      }
      .onRefreshing(() => {
        Haptics.soft();
        void this.reloadAll();
      })
      .width('100%')
      .height('100%')

      // 独立 0x0 锚点挂载个人详情半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.profileSheetOpen,
          this.profileDetailSheet(),
          Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.profileSheetOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
