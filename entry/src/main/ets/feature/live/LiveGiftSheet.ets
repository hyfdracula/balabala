import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { LiveGiftApi, LiveGiftBagFetchResult, LiveGiftCatalogFetchResult, LiveWalletFetchResult } from '../../core/live/LiveGiftApi';
import {
  applyLocalBagDeduction,
  clampGiftSendCount,
  computeGiftTotalCost,
  evaluateLiveGiftEligibility,
  formatBatteryNumber,
  formatGiftPriceLabel,
  formatGoldSeedsToYuan,
  LIVE_BAG_TAB_ID,
  LIVE_BATTERY_RECHARGE_URL,
  LiveBagGiftItem,
  LiveGiftCatalog,
  LiveGiftEligibilityResult,
  LiveGiftItem,
  LiveGiftSendResult,
  LiveGiftSentNotice,
  LiveGiftTab,
  LiveWalletBalance,
  resolveGiftCountOptions
} from '../../core/live/LiveGiftProtocol';
import { BiliHttp } from '../../core/net/BiliHttp';

interface GiftSheetTabSpec {
  tabId: number;
  label: string;
  isBag: boolean;
}

/** 直播全屏底栏独立投喂礼物圆钮（拆分出宿主 @Builder，避免 LivePlayerPage 膨胀） */
@Component
export struct LiveFsGiftButton {
  @Prop btnSize: number = 36;
  @Prop iconSize: number = 18;
  @Prop minimal: boolean = false;
  onTap: () => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.gift_fill'))
        .fontSize(this.iconSize)
        .fontColor(['#FFFFFF'])
        .symbolShadow(this.minimal ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
    }
    .accessibilityText('投喂直播礼物')
    .width(this.btnSize)
    .height(this.btnSize)
    .borderRadius(this.btnSize / 2)
    .backgroundColor(this.minimal ? Color.Transparent : '#66000000')
    .responseRegion({ x: -4, y: -4, width: this.btnSize + 8, height: this.btnSize + 8 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

@Component
struct LiveGiftCardCell {
  @Prop @Watch('onIconChange') iconUrl: string = '';
  @Prop title: string = '';
  @Prop priceText: string = '';
  @Prop badgeText: string = '';
  @Prop countBadge: string = '';
  @Prop selected: boolean = false;
  @Prop locked: boolean = false;
  @Prop webOnly: boolean = false;
  @Prop colWidthPct: string = '25%';
  @Prop compact: boolean = false;
  @Prop cellId: string = '';

  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  @State private imgFailed: boolean = false;

  private onIconChange(): void {
    this.imgFailed = false;
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.TopEnd }) {
        Column({ space: this.compact ? 2 : 3 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (!this.imgFailed && this.iconUrl !== '') {
              Image(this.iconUrl)
                .width(this.compact ? 36 : 42)
                .height(this.compact ? 36 : 42)
                .objectFit(ImageFit.Contain)
                .onError(() => {
                  this.imgFailed = true;
                })
            } else {
              SymbolGlyph($r('sys.symbol.gift_fill'))
                .fontSize(this.compact ? 24 : 28)
                .fontColor([this.selected ? this.pal.accent : this.pal.gold])
            }
          }
          .width(this.compact ? 40 : 46)
          .height(this.compact ? 40 : 46)

          Text(this.title)
            .fontSize(this.compact ? 10.5 : 11)
            .fontWeight(this.selected ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.selected ? this.pal.accent : this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .textAlign(TextAlign.Center)

          Text(this.priceText)
            .fontSize(9.5)
            .fontColor(this.selected ? this.pal.accent : (this.webOnly ? this.pal.gold : this.pal.dim))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 4, right: 4, top: 6, bottom: 5 })
        .opacity(this.locked ? 0.5 : 1.0)

        if (this.locked) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.lock_fill'))
              .fontSize(9)
              .fontColor(['#FFFFFF'])
          }
          .width(16)
          .height(16)
          .borderRadius(8)
          .backgroundColor('#99000000')
          .margin({ top: 4, right: 4 })
        } else if (this.countBadge !== '') {
          Text(this.countBadge)
            .fontSize(9)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .margin({ top: 3, right: 3 })
            .maxLines(1)
        } else if (this.badgeText !== '') {
          Text(this.badgeText)
            .fontSize(8.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.gold)
            .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
            .borderRadius(4)
            .backgroundColor(this.pal.goldBg)
            .margin({ top: 3, right: 3 })
            .maxLines(1)
            .constraintSize({ maxWidth: 46 })
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }

        if (this.countBadge !== '' && this.badgeText !== '') {
          Text(this.badgeText)
            .fontSize(8.5)
            .fontColor(this.pal.dim)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor(this.pal.surface)
            .position({ x: 3, y: 3 })
            .maxLines(1)
            .constraintSize({ maxWidth: 48 })
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .width('100%')
      .height(this.compact ? 82 : 94)
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.selected ? this.pal.accentSoft : this.pal.surface2)
      .border({
        width: this.selected ? 1.4 : 0.6,
        color: this.selected ? this.pal.accent : this.pal.lineSoft
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.onTap();
      })
    }
    .id(this.cellId)
    .width(this.colWidthPct)
    .padding(3)
  }
}

/**
 * 直播间投喂礼物半模态面板（支持房间礼物目录、粉丝团/专属分类、个人背包免费道具、钱包电池/银瓜子余额与付费二次确认防误扣费）：
 * - 完整适配直板竖屏、横屏全屏、折叠屏双栏与平板视口，并自动响应深浅色与 OLED 纯黑主题；
 * - 免费背包礼物一键直发，付费电池礼物强约束内联二次确认（展示消耗电池数与人民币约合值），切换礼物/数量/分类自动重置确认态；
 * - 余额不足提供站内 B 站官方电池充值页入口，大航海等网页专属权益礼物提供网页端跳转，绝不盲目扣费。
 */
@Component
export struct LiveGiftSheetView {
  @Prop @Watch('onRoomContextChange') roomId: number = 0;
  @Prop areaId: number = 0;
  @Prop parentAreaId: number = 0;
  @Prop anchorMid: number = 0;
  @Prop anchorName: string = '';
  @Prop isFullscreen: boolean = false;
  @Prop isLandscape: boolean = false;

  onGiftSent: (notice: LiveGiftSentNotice) => void = () => {};
  onOpenLogin: () => void = () => {};
  onOpenWebUrl: (url: string, title: string) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  @State private catalogTabs: LiveGiftTab[] = [];
  @State private bagItems: LiveBagGiftItem[] = [];
  @State private activeTabId: number = 0;
  @State private selectedGiftId: number = 0;
  @State private selectedBagId: number = 0;
  @State private sendCount: number = 1;
  @State private wallet: LiveWalletBalance = { loaded: false, goldSeeds: 0, silver: 0, bp: 0, source: 'none' };

  @State private loadingCatalog: boolean = true;
  @State private loadingBag: boolean = false;
  @State private loadingWallet: boolean = false;
  @State private catalogError: string = '';
  @State private bagError: string = '';
  @State private bagNeedLogin: boolean = false;
  @State private bagTabDisabled: boolean = false;

  @State private confirmPending: boolean = false;
  @State private sending: boolean = false;

  private loadSeq: number = 0;
  private configDict: Map<number, LiveGiftItem> = new Map<number, LiveGiftItem>();
  private gridScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.reloadAll(false);
  }

  aboutToDisappear(): void {
    this.loadSeq += 1;
  }

  private onRoomContextChange(): void {
    this.confirmPending = false;
    this.selectedGiftId = 0;
    this.selectedBagId = 0;
    this.sendCount = 1;
    this.reloadAll(false);
  }

  private isCompactLandscape(): boolean {
    return this.isLandscape;
  }

  private gridColWidthPct(): string {
    return this.isCompactLandscape() ? '16.66%' : '25%';
  }

  private isBagTabActive(): boolean {
    return this.activeTabId === LIVE_BAG_TAB_ID;
  }

  private buildTabSpecs(): GiftSheetTabSpec[] {
    const out: GiftSheetTabSpec[] = [];
    if (this.catalogTabs.length > 0) {
      out.push({
        tabId: this.catalogTabs[0].tabId,
        label: this.catalogTabs[0].tabName,
        isBag: false
      });
    } else {
      out.push({ tabId: 0, label: '礼物', isBag: false });
    }
    if (!this.bagTabDisabled) {
      const bagLabel: string = this.bagItems.length > 0
        ? ('背包 (' + String(this.bagItems.length) + ')')
        : '背包';
      out.push({ tabId: LIVE_BAG_TAB_ID, label: bagLabel, isBag: true });
    }
    for (let i = 1; i < this.catalogTabs.length; i++) {
      out.push({
        tabId: this.catalogTabs[i].tabId,
        label: this.catalogTabs[i].tabName,
        isBag: false
      });
    }
    return out;
  }

  private activeCatalogItems(): LiveGiftItem[] {
    if (this.isBagTabActive()) {
      return [];
    }
    for (let i = 0; i < this.catalogTabs.length; i++) {
      if (this.catalogTabs[i].tabId === this.activeTabId) {
        return this.catalogTabs[i].items;
      }
    }
    return this.catalogTabs.length > 0 ? this.catalogTabs[0].items : [];
  }

  private selectedCatalogGift(): LiveGiftItem | null {
    if (this.isBagTabActive()) {
      return null;
    }
    const items: LiveGiftItem[] = this.activeCatalogItems();
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === this.selectedGiftId) {
        return items[i];
      }
    }
    return items.length > 0 ? items[0] : null;
  }

  private selectedBagGift(): LiveBagGiftItem | null {
    if (!this.isBagTabActive()) {
      return null;
    }
    for (let i = 0; i < this.bagItems.length; i++) {
      if (this.bagItems[i].bagId === this.selectedBagId) {
        return this.bagItems[i];
      }
    }
    return this.bagItems.length > 0 ? this.bagItems[0] : null;
  }

  private ensureValidSelection(): void {
    if (this.isBagTabActive()) {
      if (this.bagItems.length === 0) {
        this.selectedBagId = 0;
        this.sendCount = 1;
        return;
      }
      let found: LiveBagGiftItem | null = null;
      for (let i = 0; i < this.bagItems.length; i++) {
        if (this.bagItems[i].bagId === this.selectedBagId) {
          found = this.bagItems[i];
          break;
        }
      }
      if (found === null) {
        found = this.bagItems[0];
        this.selectedBagId = found.bagId;
        this.sendCount = 1;
      } else {
        this.sendCount = clampGiftSendCount(this.sendCount, null, found);
      }
      return;
    }

    const items: LiveGiftItem[] = this.activeCatalogItems();
    if (items.length === 0) {
      this.selectedGiftId = 0;
      this.sendCount = 1;
      return;
    }
    let foundItem: LiveGiftItem | null = null;
    for (let i = 0; i < items.length; i++) {
      if (items[i].id === this.selectedGiftId) {
        foundItem = items[i];
        break;
      }
    }
    if (foundItem === null) {
      let preferred: LiveGiftItem = items[0];
      for (let i = 0; i < items.length; i++) {
        if (items[i].usable && items[i].payType !== 'interactive_pay') {
          preferred = items[i];
          break;
        }
      }
      this.selectedGiftId = preferred.id;
      this.sendCount = 1;
    } else {
      this.sendCount = clampGiftSendCount(this.sendCount, foundItem, null);
    }
  }

  private reloadAll(forceRefresh: boolean): void {
    const rid: number = Math.floor(this.roomId);
    const seq: number = ++this.loadSeq;
    this.confirmPending = false;
    if (rid <= 0) {
      this.loadingCatalog = false;
      this.catalogError = '直播间信息尚未就绪';
      return;
    }
    if (!forceRefresh) {
      const cached: LiveGiftCatalog | null = LiveGiftApi.getCachedCatalog(rid);
      if (cached !== null && cached.tabs.length > 0) {
        this.applyCatalog(cached);
      }
    }
    this.loadingCatalog = this.catalogTabs.length === 0 || forceRefresh;
    this.catalogError = '';
    void LiveGiftApi.fetchRoomGiftCatalog(rid, this.areaId, this.parentAreaId, forceRefresh).then((res: LiveGiftCatalogFetchResult) => {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loadingCatalog = false;
      if (res.ok && res.catalog.tabs.length > 0) {
        this.applyCatalog(res.catalog);
      } else if (this.catalogTabs.length === 0) {
        this.catalogError = res.errorMsg !== '' ? res.errorMsg : '礼物列表加载失败';
      }
      this.refreshBagOnly(seq);
    });
    this.refreshWalletOnly(seq);
  }

  private applyCatalog(catalog: LiveGiftCatalog): void {
    this.catalogTabs = catalog.tabs;
    this.configDict = catalog.configById;
    this.bagTabDisabled = catalog.bagTabDisabled;
    if (!this.isBagTabActive()) {
      let tabExists: boolean = false;
      for (let i = 0; i < catalog.tabs.length; i++) {
        if (catalog.tabs[i].tabId === this.activeTabId) {
          tabExists = true;
          break;
        }
      }
      if (!tabExists && catalog.tabs.length > 0) {
        this.activeTabId = catalog.tabs[0].tabId;
      }
    } else if (this.bagTabDisabled && catalog.tabs.length > 0) {
      this.activeTabId = catalog.tabs[0].tabId;
    }
    this.ensureValidSelection();
  }

  private refreshBagOnly(seq: number): void {
    const rid: number = Math.floor(this.roomId);
    if (rid <= 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      this.loadingBag = false;
      this.bagNeedLogin = true;
      this.bagError = '登录后即可查看并投喂背包免费礼物';
      this.bagItems = [];
      return;
    }
    this.loadingBag = true;
    this.bagNeedLogin = false;
    this.bagError = '';
    void LiveGiftApi.fetchUserGiftBag(rid, this.configDict).then((res: LiveGiftBagFetchResult) => {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loadingBag = false;
      this.bagNeedLogin = res.needLogin;
      if (res.ok) {
        this.bagItems = res.items;
        this.bagError = '';
        if (this.isBagTabActive()) {
          this.ensureValidSelection();
        }
      } else {
        this.bagError = res.errorMsg !== '' ? res.errorMsg : '背包加载失败';
      }
    });
  }

  private refreshWalletOnly(seq: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      this.loadingWallet = false;
      this.wallet = { loaded: false, goldSeeds: 0, silver: 0, bp: 0, source: 'none' };
      return;
    }
    this.loadingWallet = true;
    void LiveGiftApi.fetchWalletBalance(this.roomId).then((res: LiveWalletFetchResult) => {
      if (seq !== this.loadSeq) {
        return;
      }
      this.loadingWallet = false;
      if (res.ok && res.wallet.loaded) {
        this.wallet = res.wallet;
      }
    });
  }

  private currentEligibility(): LiveGiftEligibilityResult {
    return evaluateLiveGiftEligibility({
      isLoggedIn: BiliHttp.hasLoginCookie(),
      senderUid: BiliHttp.cookieMid(),
      roomId: Math.floor(this.roomId),
      anchorMid: Math.floor(this.anchorMid),
      count: this.sendCount,
      isBag: this.isBagTabActive(),
      catalogItem: this.selectedCatalogGift(),
      bagItem: this.selectedBagGift(),
      wallet: this.wallet,
      nowSec: Math.floor(Date.now() / 1000)
    });
  }

  private currentPresetCounts(): number[] {
    return resolveGiftCountOptions(this.selectedCatalogGift(), this.selectedBagGift());
  }

  private selectTab(tabId: number): void {
    if (this.activeTabId === tabId) {
      return;
    }
    Haptics.tick();
    this.activeTabId = tabId;
    this.confirmPending = false;
    this.sendCount = 1;
    this.ensureValidSelection();
    this.gridScroller.scrollEdge(Edge.Top);
  }

  private selectCatalogItem(item: LiveGiftItem): void {
    Haptics.tick();
    this.confirmPending = false;
    this.selectedGiftId = item.id;
    this.sendCount = clampGiftSendCount(1, item, null);
    if (!item.usable) {
      Toast.info(item.specialTips !== '' ? item.specialTips : '该礼物暂未解锁');
    }
  }

  private selectBagItem(bag: LiveBagGiftItem): void {
    Haptics.tick();
    this.confirmPending = false;
    this.selectedBagId = bag.bagId;
    this.sendCount = clampGiftSendCount(1, null, bag);
  }

  private setCountClamped(next: number): void {
    const clamped: number = clampGiftSendCount(next, this.selectedCatalogGift(), this.selectedBagGift());
    if (clamped !== this.sendCount) {
      Haptics.tick();
      this.sendCount = clamped;
      this.confirmPending = false;
    }
  }

  private primaryButtonLabel(elig: LiveGiftEligibilityResult): string {
    if (this.sending) {
      return '投喂中...';
    }
    if (elig.reason === 'need_login') {
      return '去登录';
    }
    if (elig.reason === 'insufficient_gold') {
      return '去充值';
    }
    if (elig.reason === 'web_only') {
      return '网页开通';
    }
    if (elig.reason === 'locked') {
      return '未解锁';
    }
    if (this.isBagTabActive()) {
      return '发送背包';
    }
    if (elig.requiresConfirm && this.confirmPending) {
      return '确认投喂';
    }
    return '投喂';
  }

  private selectedSummaryText(elig: LiveGiftEligibilityResult): string {
    if (this.isBagTabActive()) {
      const bag: LiveBagGiftItem | null = this.selectedBagGift();
      if (bag === null) {
        return this.bagNeedLogin ? '登录后即可使用背包免费礼物' : '暂无可投喂背包礼物';
      }
      if (!elig.allowed && elig.message !== '') {
        return elig.message;
      }
      return bag.giftName + ' · 剩余 ' + String(bag.giftNum) + ' 个 · ' + bag.cornerMark;
    }
    const item: LiveGiftItem | null = this.selectedCatalogGift();
    if (item === null) {
      return '请选择要投喂的礼物';
    }
    if (!elig.allowed && elig.message !== '') {
      return elig.message;
    }
    if (item.coinType === 'gold' && elig.totalCost > 0) {
      const descPrefix: string = item.desc !== '' ? (item.desc + ' · ') : '';
      return descPrefix + '需 ' + formatBatteryNumber(elig.totalCost) + ' 电池（约 \u00A5' + formatGoldSeedsToYuan(elig.totalCost) + '）';
    }
    if (item.coinType === 'silver' && elig.totalCost > 0) {
      return '需消耗 ' + String(elig.totalCost) + ' 银瓜子';
    }
    return item.desc !== '' ? item.desc : (item.name + ' · ' + formatGiftPriceLabel(item));
  }

  private handlePrimaryAction(): void {
    if (this.sending) {
      return;
    }
    const elig: LiveGiftEligibilityResult = this.currentEligibility();
    if (!elig.allowed) {
      if (elig.reason === 'need_login') {
        Haptics.tap();
        this.onOpenLogin();
        return;
      }
      if (elig.reason === 'insufficient_gold') {
        Haptics.tap();
        this.onOpenWebUrl(LIVE_BATTERY_RECHARGE_URL, '电池充值');
        return;
      }
      if (elig.reason === 'web_only') {
        const item: LiveGiftItem | null = this.selectedCatalogGift();
        const url: string = item !== null && item.specialUrl !== ''
          ? item.specialUrl
          : ('https://live.bilibili.com/' + String(Math.floor(this.roomId)));
        Haptics.tap();
        this.onOpenWebUrl(url, item !== null ? item.name : '大航海权益');
        return;
      }
      Haptics.soft();
      Toast.info(elig.message !== '' ? elig.message : '当前暂不可投喂');
      return;
    }
    if (elig.requiresConfirm && !this.confirmPending) {
      Haptics.tap();
      this.confirmPending = true;
      return;
    }
    void this.executeSendNow();
  }

  private async executeSendNow(): Promise<void> {
    if (this.sending) {
      return;
    }
    const rid: number = Math.floor(this.roomId);
    const ruid: number = Math.floor(this.anchorMid);
    const qty: number = Math.max(1, Math.floor(this.sendCount));
    const isBag: boolean = this.isBagTabActive();
    const bag: LiveBagGiftItem | null = isBag ? this.selectedBagGift() : null;
    const item: LiveGiftItem | null = !isBag ? this.selectedCatalogGift() : null;
    if ((isBag && bag === null) || (!isBag && item === null)) {
      return;
    }

    this.sending = true;
    this.confirmPending = false;
    Haptics.confirm();
    const seq: number = this.loadSeq;

    let res: LiveGiftSendResult;
    if (isBag && bag !== null) {
      res = await LiveGiftApi.sendBagGift(rid, ruid, bag, qty);
    } else if (item !== null) {
      res = await LiveGiftApi.sendPaidGift(rid, ruid, item, qty);
    } else {
      this.sending = false;
      return;
    }
    if (seq !== this.loadSeq) {
      return;
    }
    this.sending = false;

    if (res.ok) {
      Haptics.success();
      const giftId: number = isBag && bag !== null ? bag.giftId : (item !== null ? item.id : 0);
      const giftName: string = isBag && bag !== null ? bag.giftName : (item !== null ? item.name : '礼物');
      const iconUrl: string = isBag && bag !== null ? bag.iconUrl : (item !== null ? item.iconUrl : '');
      const coinType: string = isBag && bag !== null ? bag.coinType : (item !== null ? item.coinType : 'gold');
      const totalCost: number = isBag
        ? 0
        : (res.totalCoin > 0 ? res.totalCoin : computeGiftTotalCost(item !== null ? item.price : 0, qty, false));

      if (isBag && bag !== null) {
        this.bagItems = applyLocalBagDeduction(this.bagItems, bag.bagId, qty, res.bagLeftNum);
        this.ensureValidSelection();
        this.refreshBagOnly(seq);
      } else {
        if (res.goldRemainSeeds >= 0 || res.silverRemain >= 0) {
          this.wallet = {
            loaded: true,
            goldSeeds: res.goldRemainSeeds >= 0 ? res.goldRemainSeeds : Math.max(0, this.wallet.goldSeeds - (coinType === 'gold' ? totalCost : 0)),
            silver: res.silverRemain >= 0 ? res.silverRemain : Math.max(0, this.wallet.silver - (coinType === 'silver' ? totalCost : 0)),
            bp: this.wallet.bp,
            source: this.wallet.source
          };
        } else if (this.wallet.loaded) {
          this.wallet = {
            loaded: true,
            goldSeeds: coinType === 'gold' ? Math.max(0, this.wallet.goldSeeds - totalCost) : this.wallet.goldSeeds,
            silver: coinType === 'silver' ? Math.max(0, this.wallet.silver - totalCost) : this.wallet.silver,
            bp: this.wallet.bp,
            source: this.wallet.source
          };
        }
        this.refreshWalletOnly(seq);
      }

      Toast.ok('已投喂 ' + giftName + ' \u00D7 ' + String(qty));
      this.onGiftSent({
        giftId: giftId,
        giftName: giftName,
        giftNum: qty,
        iconUrl: iconUrl,
        coinType: coinType,
        totalCost: totalCost,
        isBag: isBag,
        sentAtMs: Date.now()
      });
    } else {
      Haptics.soft();
      Toast.err(res.errorMsg !== '' ? res.errorMsg : '投喂失败，请稍后重试');
      if (res.shouldRefreshBag) {
        this.refreshBagOnly(seq);
      }
      if (res.insufficientBalance) {
        this.refreshWalletOnly(seq);
      }
    }
  }

  private walletBadgeText(): string {
    if (!BiliHttp.hasLoginCookie()) {
      return '未登录';
    }
    if (this.loadingWallet && !this.wallet.loaded) {
      return '余额加载中';
    }
    if (!this.wallet.loaded) {
      return '点击刷新余额';
    }
    const base: string = formatBatteryNumber(this.wallet.goldSeeds) + ' 电池';
    if (this.wallet.silver > 0 && !this.isCompactLandscape()) {
      return base + ' · ' + String(this.wallet.silver) + ' 银瓜子';
    }
    return base;
  }

  build() {
    Column({ space: this.isCompactLandscape() ? 7 : 10 }) {
      // 1. 顶栏：受赠主播提示 + 实时电池/银瓜子余额 + 充值/刷新入口
      Row({ space: 8 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.gift_fill'))
            .fontSize(15)
            .fontColor([this.pal.accent])
          Text(this.anchorName !== '' ? ('投喂 · ' + this.anchorName) : '投喂礼物')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
        }
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(11.5)
            .fontColor([this.pal.gold])
          Text(this.walletBadgeText())
            .id('live_gift_wallet_text')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
        }
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
        .onClick(() => {
          Haptics.tick();
          if (!BiliHttp.hasLoginCookie()) {
            this.onOpenLogin();
          } else {
            this.refreshWalletOnly(this.loadSeq);
          }
        })

        if (BiliHttp.hasLoginCookie()) {
          Text('充值')
            .id('live_gift_recharge_btn')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenWebUrl(LIVE_BATTERY_RECHARGE_URL, '电池充值');
            })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(13)
            .fontColor([this.pal.dim])
        }
        .id('live_gift_refresh_btn')
        .accessibilityText('刷新礼物与背包')
        .width(26)
        .height(26)
        .borderRadius(13)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          Haptics.tick();
          this.reloadAll(true);
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 2. 礼物分类标签栏（礼物 / 背包 / 粉丝团 / 航海 / 专属）
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.buildTabSpecs(), (tab: GiftSheetTabSpec) => {
            Row({ space: 4 }) {
              if (tab.isBag) {
                SymbolGlyph($r('sys.symbol.bag_fill'))
                  .fontSize(11.5)
                  .fontColor([this.activeTabId === tab.tabId ? this.pal.accentInk : this.pal.dim])
              }
              Text(tab.isBag
                ? (this.bagItems.length > 0 ? ('背包 (' + String(this.bagItems.length) + ')') : '背包')
                : tab.label)
                .fontSize(12)
                .fontWeight(this.activeTabId === tab.tabId ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.activeTabId === tab.tabId ? this.pal.accentInk : this.pal.dim)
                .maxLines(1)
            }
            .id(tab.isBag ? 'live_gift_tab_bag' : ('live_gift_tab_' + String(tab.tabId)))
            .padding({ left: 11, right: 11, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.activeTabId === tab.tabId ? this.pal.accent : this.pal.surface2)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.selectTab(tab.tabId);
            })
          }, (tab: GiftSheetTabSpec) => 'gtab_' + String(tab.tabId))
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .width('100%')

      // 3. 礼物网格主区
      if (this.isBagTabActive()) {
        if (this.loadingBag && this.bagItems.length === 0) {
          Row({ space: 8 }) {
            LoadingProgress().width(20).height(20).color(this.pal.accent)
            Text('正在加载背包礼物...').fontSize(Tokens.fsFoot).fontColor(this.pal.dim2)
          }
          .width('100%')
          .height(this.isCompactLandscape() ? 132 : 210)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
        } else if (this.bagNeedLogin) {
          Column({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.bag'))
              .fontSize(30)
              .fontColor([this.pal.dim2])
            Text('登录后即可查看并投喂背包免费礼物')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
            Text('去登录')
              .id('live_gift_bag_login_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .onClick(() => {
                Haptics.tap();
                this.onOpenLogin();
              })
          }
          .width('100%')
          .height(this.isCompactLandscape() ? 132 : 210)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.bagError !== '' && this.bagItems.length === 0) {
          Column({ space: 8 }) {
            Text(this.bagError)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
              .textAlign(TextAlign.Center)
            Text('重新加载')
              .id('live_gift_bag_retry_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
              .padding({ left: 14, right: 14, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .onClick(() => {
                Haptics.tick();
                this.refreshBagOnly(this.loadSeq);
              })
          }
          .width('100%')
          .height(this.isCompactLandscape() ? 132 : 210)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else if (this.bagItems.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.bag'))
              .fontSize(28)
              .fontColor([this.pal.dim2])
            Text('背包暂时空空如也')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
            Text('返回常规礼物')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 12, right: 12, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .onClick(() => {
                this.selectTab(this.catalogTabs.length > 0 ? this.catalogTabs[0].tabId : 0);
              })
          }
          .width('100%')
          .height(this.isCompactLandscape() ? 132 : 210)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          Scroll(this.gridScroller) {
            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.bagItems, (bag: LiveBagGiftItem) => {
                LiveGiftCardCell({
                  iconUrl: bag.iconUrl,
                  title: bag.giftName,
                  priceText: bag.bindRoomId > 0 && bag.bindRoomId !== Math.floor(this.roomId) ? '限绑定间' : '免费',
                  badgeText: bag.cornerMark,
                  countBadge: '\u00D7' + String(bag.giftNum),
                  selected: this.selectedBagId === bag.bagId,
                  locked: bag.bindRoomId > 0 && bag.bindRoomId !== Math.floor(this.roomId),
                  webOnly: false,
                  colWidthPct: this.gridColWidthPct(),
                  compact: this.isCompactLandscape(),
                  cellId: 'live_gift_bag_cell_' + String(bag.bagId),
                  onTap: () => {
                    this.selectBagItem(bag);
                  }
                })
              }, (bag: LiveBagGiftItem) => 'lbg_' + String(bag.bagId))
            }
            .width('100%')
          }
          .width('100%')
          .height(this.isCompactLandscape() ? 132 : 210)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Off)
        }
      } else if (this.loadingCatalog && this.catalogTabs.length === 0) {
        Row({ space: 8 }) {
          LoadingProgress().width(20).height(20).color(this.pal.accent)
          Text('正在加载当前直播间礼物...').fontSize(Tokens.fsFoot).fontColor(this.pal.dim2)
        }
        .width('100%')
        .height(this.isCompactLandscape() ? 132 : 210)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      } else if (this.activeCatalogItems().length === 0) {
        Column({ space: 8 }) {
          Text(this.catalogError !== '' ? this.catalogError : '当前分类暂无可投喂礼物')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim)
            .textAlign(TextAlign.Center)
          Text('重新加载')
            .id('live_gift_retry_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .padding({ left: 14, right: 14, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .onClick(() => {
              Haptics.tick();
              this.reloadAll(true);
            })
        }
        .width('100%')
        .height(this.isCompactLandscape() ? 132 : 210)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        Scroll(this.gridScroller) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
            ForEach(this.activeCatalogItems(), (item: LiveGiftItem) => {
              LiveGiftCardCell({
                iconUrl: item.iconUrl,
                title: item.name,
                priceText: formatGiftPriceLabel(item),
                badgeText: item.cornerMark !== '' ? item.cornerMark : item.leftCornerText,
                countBadge: '',
                selected: this.selectedGiftId === item.id,
                locked: !item.usable,
                webOnly: item.payType === 'interactive_pay',
                colWidthPct: this.gridColWidthPct(),
                compact: this.isCompactLandscape(),
                cellId: 'live_gift_cell_' + String(this.activeTabId) + '_' + String(item.id),
                onTap: () => {
                  this.selectCatalogItem(item);
                }
              })
            }, (item: LiveGiftItem) => 'lgc_' + String(this.activeTabId) + '_' + String(item.id))
          }
          .width('100%')
        }
        .width('100%')
        .height(this.isCompactLandscape() ? 132 : 210)
        .align(Alignment.TopStart)
        .scrollBar(BarState.Off)
      }

      // 4. 选中礼物说明条 / 付费电池防误扣二次确认条
      if (this.confirmPending && !this.isBagTabActive() && this.selectedCatalogGift() !== null) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(14)
            .fontColor([this.pal.gold])
            .flexShrink(0)
          Text('确认消耗 ' + formatBatteryNumber(this.currentEligibility().totalCost) +
            ' 电池（约 \u00A5' + formatGoldSeedsToYuan(this.currentEligibility().totalCost) +
            '）投喂「' + this.selectedCatalogGift()!.name + ' \u00D7 ' + String(this.sendCount) + '」？')
            .id('live_gift_confirm_text')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .id('live_gift_confirm_cancel_btn')
            .fontSize(11.5)
            .fontColor(this.pal.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface)
            .flexShrink(0)
            .onClick(() => {
              Haptics.soft();
              this.confirmPending = false;
            })
        }
        .id('live_gift_confirm_bar')
        .width('100%')
        .padding({ left: 10, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.goldBg)
        .border({ width: 0.8, color: this.pal.gold })
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 6 }) {
          Text(this.selectedSummaryText(this.currentEligibility()))
            .id('live_gift_summary_text')
            .fontSize(11.5)
            .fontColor(this.currentEligibility().allowed ? this.pal.dim : this.pal.gold)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 4, right: 4 })
      }

      // 5. 底部数量步进与投喂操作条
      Row({ space: 8 }) {
        // 快捷数量档位
        Scroll() {
          Row({ space: 5 }) {
            ForEach(this.currentPresetCounts(), (qty: number) => {
              Text(this.isBagTabActive() && this.selectedBagGift() !== null && qty === this.selectedBagGift()!.giftNum && qty > 1
                ? '全部'
                : String(qty))
                .id('live_gift_qty_preset_' + String(qty))
                .fontSize(11)
                .fontWeight(this.sendCount === qty ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.sendCount === qty ? this.pal.accentInk : this.pal.fg)
                .padding({ left: 9, right: 9, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.sendCount === qty ? this.pal.accent : this.pal.surface2)
                .onClick(() => {
                  this.setCountClamped(qty);
                })
            }, (qty: number) => 'gqty_' + String(qty))
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .align(Alignment.Start)
        .scrollBar(BarState.Off)
        .constraintSize({ minWidth: 0 })
        .layoutWeight(1)

        // 精细加减步进器
        Row({ space: 2 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.minus'))
              .fontSize(11)
              .fontColor([this.sendCount > 1 ? this.pal.fg : this.pal.dim2])
          }
          .id('live_gift_qty_minus')
          .accessibilityText('减少数量')
          .width(26)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.setCountClamped(this.sendCount - 1);
          })

          Text(String(this.sendCount))
            .id('live_gift_qty_value')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .constraintSize({ minWidth: 24 })
            .textAlign(TextAlign.Center)
            .maxLines(1)

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(11)
              .fontColor([this.pal.fg])
          }
          .id('live_gift_qty_plus')
          .accessibilityText('增加数量')
          .width(26)
          .height(30)
          .borderRadius(15)
          .onClick(() => {
            this.setCountClamped(this.sendCount + 1);
          })
        }
        .padding({ left: 3, right: 3 })
        .height(34)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)

        // 主投喂按钮
        Row({ space: 4 }) {
          if (this.sending) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color(this.pal.accentInk)
          }
          Text(this.primaryButtonLabel(this.currentEligibility()))
            .fontSize(12.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.currentEligibility().reason === 'locked' ? this.pal.dim : this.pal.accentInk)
            .maxLines(1)
        }
        .id('live_gift_send_btn')
        .height(36)
        .padding({ left: 16, right: 16 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.currentEligibility().reason === 'locked'
          ? this.pal.surface2
          : this.pal.accent)
        .opacity(this.sending ? 0.72 : 1.0)
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          this.handlePrimaryAction();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .id('live_gift_sheet')
    .width('100%')
    .height('auto')
    .padding({
      left: 14,
      right: 14,
      top: this.isCompactLandscape() ? 4 : 6,
      bottom: Math.max(18, this.bottomInset + 10)
    })
  }
}
