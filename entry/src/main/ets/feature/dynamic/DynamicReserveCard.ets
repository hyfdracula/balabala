import { AppCtx } from '../../common/AppCtx';
import { ParsedBiliLink, parseBiliLink } from '../../common/BiliLinkParser';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { CommentJumpLink, DynamicReserveInfo } from '../../common/Types';
import { BiliUserApi, DynamicReserveClickResult } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';

interface ReserveOverrideEntry {
  btnStatus: number;
  reserveTotal: number;
  desc2: string;
  updatedAt: number;
}

const EMPTY_RESERVE: DynamicReserveInfo = {
  rid: 0,
  title: '',
  desc1: '',
  desc1Style: 0,
  desc2: '',
  desc2Visible: false,
  desc3: '',
  desc3JumpUrl: '',
  reserveTotal: 0,
  state: 0,
  stype: 0,
  upMid: 0,
  jumpUrl: '',
  hasButton: false,
  btnType: 0,
  btnStatus: 1,
  btnCheckText: '已预约',
  btnUncheckText: '预约',
  btnToast: '',
  btnDisable: false,
  btnJumpText: '',
  btnJumpUrl: '',
  dynId: '',
  fetchedAt: 0
};

/**
 * 动态预约活动状态同步中心：
 * - 按「账号 mid + 预约 rid」隔离缓存最新预约状态，切换账号自动隔离，防迟到响应串号；
 * - 对同一预约卡片请求加在途锁，杜绝连点导致的重复提交/秒取消；
 * - 预约成功后通过 AppStorage('dynReserveRev') 即时同步动态流、动态详情页与 UP 空间页。
 */
export class DynamicReserveStore {
  private static overrides: Map<string, ReserveOverrideEntry> = new Map<string, ReserveOverrideEntry>();
  private static pendingKeys: Set<string> = new Set<string>();

  private static makeKey(mid: number, rid: number): string {
    return String(mid) + ':' + String(rid);
  }

  private static bumpRev(): void {
    const cur: number = AppStorage.get<number>('dynReserveRev') ?? 0;
    AppStorage.setOrCreate('dynReserveRev', cur + 1);
  }

  static resolve(r: DynamicReserveInfo): DynamicReserveInfo {
    if (r.rid <= 0) {
      return r;
    }
    const mid: number = BiliHttp.cookieMid();
    const key: string = DynamicReserveStore.makeKey(mid, r.rid);
    const hit: ReserveOverrideEntry | undefined = DynamicReserveStore.overrides.get(key);
    if (hit === undefined || hit.updatedAt < r.fetchedAt) {
      return r;
    }
    return {
      rid: r.rid,
      title: r.title,
      desc1: r.desc1,
      desc1Style: r.desc1Style,
      desc2: hit.desc2 !== '' ? hit.desc2 : r.desc2,
      desc2Visible: hit.desc2 !== '' ? true : r.desc2Visible,
      desc3: r.desc3,
      desc3JumpUrl: r.desc3JumpUrl,
      reserveTotal: hit.reserveTotal,
      state: r.state,
      stype: r.stype,
      upMid: r.upMid,
      jumpUrl: r.jumpUrl,
      hasButton: r.hasButton,
      btnType: r.btnType,
      btnStatus: hit.btnStatus,
      btnCheckText: r.btnCheckText,
      btnUncheckText: r.btnUncheckText,
      btnToast: r.btnToast,
      btnDisable: r.btnDisable,
      btnJumpText: r.btnJumpText,
      btnJumpUrl: r.btnJumpUrl,
      dynId: r.dynId,
      fetchedAt: r.fetchedAt,
      isLottery: r.isLottery
    };
  }

  static isPending(r: DynamicReserveInfo): boolean {
    if (r.rid <= 0) {
      return false;
    }
    const key: string = DynamicReserveStore.makeKey(BiliHttp.cookieMid(), r.rid);
    return DynamicReserveStore.pendingKeys.has(key);
  }

  static async toggle(r: DynamicReserveInfo): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      Haptics.warn();
      Toast.info('请先登录 B 站账号后再预约');
      return;
    }
    const cur: DynamicReserveInfo = DynamicReserveStore.resolve(r);
    if (cur.rid <= 0 || cur.dynId === '' || cur.btnDisable) {
      return;
    }
    const reqMid: number = BiliHttp.cookieMid();
    const key: string = DynamicReserveStore.makeKey(reqMid, cur.rid);
    if (DynamicReserveStore.pendingKeys.has(key)) {
      return;
    }
    DynamicReserveStore.pendingKeys.add(key);
    DynamicReserveStore.bumpRev();
    Haptics.tap();

    let res: DynamicReserveClickResult;
    try {
      res = await BiliUserApi.clickDynamicReserve(cur.rid, cur.btnStatus, cur.dynId, cur.reserveTotal);
    } finally {
      DynamicReserveStore.pendingKeys.delete(key);
    }

    // 账号已切换或登出，丢弃迟到响应
    if (BiliHttp.cookieMid() !== reqMid) {
      DynamicReserveStore.bumpRev();
      return;
    }

    if (res.ok) {
      DynamicReserveStore.overrides.set(key, {
        btnStatus: res.finalBtnStatus,
        reserveTotal: res.reserveUpdate,
        desc2: res.descUpdate,
        updatedAt: Date.now()
      });
      DynamicReserveStore.bumpRev();
      const nowReserved: boolean = cur.btnType > 0
        ? (res.finalBtnStatus === cur.btnType)
        : (res.finalBtnStatus === 2);
      if (nowReserved) {
        Haptics.success();
        Toast.ok(res.toast !== '' ? res.toast : (cur.btnToast !== '' ? cur.btnToast : '预约成功'));
      } else {
        Haptics.soft();
        Toast.info(res.toast !== '' ? res.toast : '已取消预约');
      }
    } else {
      DynamicReserveStore.bumpRev();
      Haptics.warn();
      Toast.err(res.message !== '' ? res.message : '操作失败，请稍后重试');
    }
  }

  static normalizeJumpUrl(raw: string): string {
    const clean: string = raw.trim();
    if (clean === '') {
      return '';
    }
    if (clean.startsWith('//')) {
      return 'https:' + clean;
    }
    if (clean.startsWith('bilibili://')) {
      const m: RegExpMatchArray | null = clean.match(/[?&]url=([^&]+)/);
      if (m !== null && m.length > 1) {
        try {
          const decoded: string = decodeURIComponent(m[1]).trim();
          if (decoded.startsWith('http://') || decoded.startsWith('https://')) {
            return decoded;
          }
          if (decoded.startsWith('//')) {
            return 'https:' + decoded;
          }
        } catch (_e) {
        }
      }
    }
    return clean;
  }

  static openJumpUrl(
    rawUrl: string,
    title: string,
    authorName: string,
    authorMid: number,
    authorFace: string,
    onOpenVideo?: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void,
    onOpenLive?: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void,
    onOpenLink?: (link: CommentJumpLink) => void
  ): void {
    const url: string = DynamicReserveStore.normalizeJumpUrl(rawUrl);
    if (url === '') {
      return;
    }
    const liveMatch: RegExpMatchArray | null = url.match(/live\.bilibili\.com\/(\d+)/);
    if (liveMatch !== null && liveMatch.length > 1 && onOpenLive !== undefined) {
      const roomId: number = Number(liveMatch[1]);
      if (Number.isFinite(roomId) && roomId > 0) {
        Haptics.tap();
        onOpenLive(roomId, title, '', authorName, authorMid, authorFace);
        return;
      }
    }
    const bvMatch: RegExpMatchArray | null = url.match(/(BV1[0-9A-Za-z]{9})/);
    if (bvMatch !== null && bvMatch.length > 1 && onOpenVideo !== undefined) {
      Haptics.tap();
      onOpenVideo(bvMatch[1], 0, title, '', authorName, authorMid, authorFace);
      return;
    }
    if (onOpenLink !== undefined) {
      const parsed: ParsedBiliLink | null = parseBiliLink(url);
      if (parsed !== null) {
        Haptics.tap();
        onOpenLink({
          key: url,
          title: parsed.kind === 'lottery' ? '互动抽奖' : (title !== '' ? title : url),
          url: (parsed.webUrl !== undefined && parsed.webUrl !== '') ? parsed.webUrl : url,
          kind: parsed.kind
        });
        return;
      }
    }
    if (url.startsWith('http://') || url.startsWith('https://')) {
      Haptics.tap();
      void AppCtx.openSystemUrl(url).then((opened: boolean) => {
        if (!opened) {
          Format.copyText(url);
          Toast.info('已复制活动链接，可在浏览器打开');
        }
      });
      return;
    }
    Format.copyText(url);
    Toast.info('已复制活动链接');
  }
}

/**
 * 动态「预约 / 预约抽奖」活动附加卡片：
 * - 完整展示预约标题、预约时间与人数、预约有奖（礼物图标 + 奖品文案 + 规则/开奖链接）与预约按钮；
 * - 支持直接点击预约/取消预约、已开播/已发布跳转直播间或视频页、已结束禁用兜底；
 * - 自适应浅色 / 深色 / 纯黑主题与大卡 / 长条 / 窄双列 / 三列 / 详情页 / 转发内嵌多种容器。
 */
@Component
export struct DynamicReserveCard {
  @Prop reserve: DynamicReserveInfo = EMPTY_RESERVE;
  @Prop compact: boolean = false;
  @Prop dense: boolean = false;
  @Prop stacked: boolean = false;
  @Prop isDetail: boolean = false;
  @Prop inRepost: boolean = false;
  @Prop authorName: string = '';
  @Prop authorMid: number = 0;
  @Prop authorFace: string = '';
  onOpenVideo?: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void;
  onOpenLive?: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => void;
  onOpenLink?: (link: CommentJumpLink) => void;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('dynReserveRev') reserveRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private resolved(): DynamicReserveInfo {
    const _rev: number = this.reserveRev;
    if (_rev < 0) {
      return this.reserve;
    }
    return DynamicReserveStore.resolve(this.reserve);
  }

  private accentColor(): string {
    return (this.accentRev >= 0 && this.themeDark !== undefined) ? Tokens.accent : Tokens.accent;
  }

  private cardBgColor(): string {
    if (this.themeDark === undefined) {
      return Tokens.surface2;
    }
    return this.inRepost ? Tokens.surface : Tokens.surface2;
  }

  private cardBorderColor(hasPrize: boolean): string {
    if (this.accentRev < 0 && this.themeDark) {
      return Tokens.lineSoft;
    }
    if (this.inRepost) {
      return Tokens.line;
    }
    return hasPrize ? Tokens.accentTintBorder : Tokens.lineSoft;
  }

  private isCanJump(r: DynamicReserveInfo): boolean {
    return r.btnJumpUrl !== '';
  }

  private isReserved(r: DynamicReserveInfo): boolean {
    if (this.isCanJump(r)) {
      return false;
    }
    return r.btnType > 0 ? (r.btnStatus === r.btnType) : (r.btnStatus === 2);
  }

  private buttonLabel(r: DynamicReserveInfo, pending: boolean): string {
    if (pending) {
      return '处理中';
    }
    if (this.isCanJump(r)) {
      if (r.btnJumpText !== '') {
        return r.btnJumpText;
      }
      return r.btnUncheckText !== '' ? r.btnUncheckText : '去看看';
    }
    if (this.isReserved(r)) {
      return r.btnCheckText !== '' ? r.btnCheckText : '已预约';
    }
    return r.btnUncheckText !== '' ? r.btnUncheckText : '预约';
  }

  private buttonBgColor(r: DynamicReserveInfo): string {
    if (this.isCanJump(r)) {
      return this.accentColor();
    }
    if (this.isReserved(r) || r.btnDisable) {
      return this.inRepost ? Tokens.surface2 : Tokens.surface3;
    }
    return this.accentColor();
  }

  private buttonFgColor(r: DynamicReserveInfo): string {
    if (this.isCanJump(r)) {
      return Tokens.accentInk;
    }
    if (r.btnDisable) {
      return Tokens.dim2;
    }
    if (this.isReserved(r)) {
      return Tokens.dim;
    }
    return Tokens.accentInk;
  }

  private handleButtonClick(r: DynamicReserveInfo): void {
    if (DynamicReserveStore.isPending(r)) {
      return;
    }
    if (this.isCanJump(r)) {
      DynamicReserveStore.openJumpUrl(
        r.btnJumpUrl,
        r.title,
        this.authorName,
        this.authorMid,
        this.authorFace,
        this.onOpenVideo,
        this.onOpenLive,
        this.onOpenLink
      );
      return;
    }
    if (r.btnDisable) {
      Toast.info('当前活动已结束或暂不可预约');
      return;
    }
    void DynamicReserveStore.toggle(r);
  }

  @Builder
  infoColumn() {
    Column({ space: this.dense ? 2 : (this.compact ? 3 : 4) }) {
      if (this.resolved().title !== '') {
        Text(this.resolved().title)
          .fontSize(this.dense ? 11.5 : (this.compact ? 12.5 : (this.isDetail ? Tokens.fsBody : 13.5)))
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .lineHeight(this.dense ? 15.5 : (this.compact ? 17 : 19))
          .maxLines(this.isDetail ? 2 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      if (this.resolved().desc1 !== '' || (this.resolved().desc2Visible && this.resolved().desc2 !== '')) {
        Text() {
          if (this.resolved().desc1 !== '') {
            Span(this.resolved().desc1)
              .fontColor(this.resolved().desc1Style === 1 ? this.accentColor() : Tokens.dim2)
              .fontWeight(this.resolved().desc1Style === 1 ? FontWeight.Medium : FontWeight.Normal)
          }
          if (this.resolved().desc1 !== '' && this.resolved().desc2Visible && this.resolved().desc2 !== '') {
            Span('  ')
              .fontColor(Tokens.dim2)
          }
          if (this.resolved().desc2Visible && this.resolved().desc2 !== '') {
            Span(this.resolved().desc2)
              .fontColor(Tokens.dim2)
          }
        }
        .fontSize(this.dense ? 10 : (this.compact ? 11 : 12))
        .lineHeight(this.dense ? 14 : (this.compact ? 15.5 : 17))
        .maxLines(this.isDetail ? 2 : 1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
      }

      if (this.resolved().desc3 !== '') {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.gift'))
            .fontSize(this.dense ? 11.5 : (this.compact ? 12.5 : 14))
            .fontColor([this.accentColor()])
            .flexShrink(0)
          Text(this.resolved().desc3)
            .fontSize(this.dense ? 10.5 : (this.compact ? 11 : 12.5))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentColor())
            .lineHeight(this.dense ? 14 : (this.compact ? 15.5 : 17))
            .maxLines(this.isDetail ? 2 : 1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.resolved().desc3JumpUrl !== '' && !this.dense) {
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(10.5)
              .fontColor([this.accentColor()])
              .opacity(0.8)
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ top: 1 })
        .clickEffect(this.resolved().desc3JumpUrl !== ''
          ? { level: ClickEffectLevel.LIGHT, scale: 0.98 }
          : { level: ClickEffectLevel.LIGHT, scale: 1 })
        .onClick(() => {
          const cur: DynamicReserveInfo = this.resolved();
          const targetUrl: string = cur.desc3JumpUrl !== '' ? cur.desc3JumpUrl : cur.jumpUrl;
          if (targetUrl !== '') {
            DynamicReserveStore.openJumpUrl(
              targetUrl,
              cur.title,
              this.authorName,
              this.authorMid,
              this.authorFace,
              this.onOpenVideo,
              this.onOpenLive,
              this.onOpenLink
            );
          }
        })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }

  private isButtonFullWidth(): boolean {
    return this.dense;
  }

  @Builder
  actionButton() {
    Row({ space: 4 }) {
      if (DynamicReserveStore.isPending(this.resolved())) {
        LoadingProgress()
          .width(this.dense ? 11 : 12)
          .height(this.dense ? 11 : 12)
          .color(this.buttonFgColor(this.resolved()))
      }
      Text(this.buttonLabel(this.resolved(), DynamicReserveStore.isPending(this.resolved())))
        .fontSize(this.dense ? 11 : (this.compact ? 11.5 : Tokens.fsCaption))
        .fontWeight(FontWeight.Medium)
        .fontColor(this.buttonFgColor(this.resolved()))
        .maxLines(1)
    }
    .width(this.isButtonFullWidth() ? '100%' : undefined)
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minWidth: this.isButtonFullWidth() ? 0 : (this.compact ? 56 : 66) })
    .padding({
      left: this.dense ? 10 : (this.compact ? 12 : 15),
      right: this.dense ? 10 : (this.compact ? 12 : 15),
      top: this.dense ? 5 : (this.compact ? 6 : 7.5),
      bottom: this.dense ? 5 : (this.compact ? 6 : 7.5)
    })
    .borderRadius(this.isContinuous() ? 4 : Tokens.rPill)
    .backgroundColor(this.buttonBgColor(this.resolved()))
    .opacity(DynamicReserveStore.isPending(this.resolved()) ? 0.72 : (this.resolved().btnDisable && !this.isCanJump(this.resolved()) ? 0.65 : 1))
    .flexShrink(0)
    .clickEffect(this.resolved().btnDisable && !this.isCanJump(this.resolved())
      ? { level: ClickEffectLevel.LIGHT, scale: 1 }
      : { level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.handleButtonClick(this.resolved());
    })
  }

  build() {
    Column() {
      if (this.stacked || this.dense) {
        Column({ space: this.dense ? 6 : 8 }) {
          this.infoColumn()
          if (this.resolved().hasButton) {
            Row() {
              if (!this.dense) {
                Blank()
              }
              this.actionButton()
            }
            .width('100%')
          }
        }
        .width('100%')
      } else {
        Row({ space: this.compact ? 8 : 10 }) {
          Column() {
            this.infoColumn()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.resolved().hasButton) {
            this.actionButton()
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({
      left: this.dense ? 8 : (this.compact ? 10 : 12),
      right: this.dense ? 8 : (this.compact ? 10 : 12),
      top: this.dense ? 7 : (this.compact ? 8 : 10),
      bottom: this.dense ? 7 : (this.compact ? 8 : 10)
    })
    .borderRadius(this.isContinuous() ? 4 : (this.dense ? Tokens.rSm : Tokens.rMd))
    .backgroundColor(this.cardBgColor())
    .border({ width: 0.5, color: this.cardBorderColor(this.resolved().desc3 !== '') })
    .onClick(() => {
      const r: DynamicReserveInfo = this.resolved();
      if (r.jumpUrl !== '') {
        DynamicReserveStore.openJumpUrl(
          r.jumpUrl,
          r.title,
          this.authorName,
          this.authorMid,
          this.authorFace,
          this.onOpenVideo,
          this.onOpenLive,
          this.onOpenLink
        );
      }
    })
  }
}
