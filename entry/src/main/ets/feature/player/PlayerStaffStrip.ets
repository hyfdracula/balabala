import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { Haptics } from '../../common/Haptics';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { VideoStaffMember } from '../../common/Types';
import {
  canFollowStaffMember,
  formatCoCreationHeaderText,
  formatStaffFollowerText,
  isPrimaryStaffMember,
  resolveStaffMemberFollowed,
  resolveStaffMemberRoleLabel
} from '../../core/api/BiliStaffHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  PlayerIntroSectionStyle,
  resolvePlayerIntroSectionStyle
} from './PlayerInfoBoxStylePolicy';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';

/**
 * 播放页简介区「联合投稿（多 UP 共创）」横向创作者条：
 * - 仅在非番剧、非直播且存在 2 位及以上共创成员时替换单 UP 头栏，保留单 UP 稿件原有布局零变动；
 * - 每张创作者卡片分离「头像/昵称/分工角色/粉丝数」进空间热区与右侧独立「关注/已关注」胶囊，防误触；
 * - 直接订阅全局 `StorageKeys.THEME_PALETTE`、`FOLLOW_UP_REV`、`UP_REMARK_REV` 与 `AUTH_REFRESH_TICK`，
 *   深浅色切色、个人空间关注/取关或改备注后返回播放页即时原位刷新；
 * - 头像复用 `VerifiedAvatarView` 统一渲染个人/机构官方认证闪电徽标；
 * - `ForEach` 键严格使用稳定纯 mid（`'staff_' + member.mid`），状态变化零重建、零头像闪烁。
 */
@Component
export struct PlayerStaffStripView {
  @Prop staffDataRev: number = 0;
  @Prop ownerMid: number = 0;
  @Prop ownerFollowed: boolean = false;
  @Prop staffFollowPendingRev: number = 0;
  @Prop isCompactSplit: boolean = false;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  pendingFollowMids: Set<number> = new Set<number>();

  onOpenStaffSpace: (member: VideoStaffMember) => void = () => {};
  onToggleStaffFollow: (member: VideoStaffMember) => void = () => {};
  onOpenAllStaff: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.UP_REMARK_REV) upRemarkRev: number = 0;
  @StorageLink(StorageKeys.AUTH_REFRESH_TICK) authRefreshTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private introSecStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  private staffList(): VideoStaffMember[] {
    return this.staffDataRev >= 0 ? this.panelData.staff : this.panelData.staff;
  }

  private currentSelfMid(): number {
    const _tick: number = this.authRefreshTick;
    return _tick >= 0 ? BiliHttp.cookieMid() : 0;
  }

  private memberDisplayName(member: VideoStaffMember): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return member.name;
    }
    const formatted: string = PrefsStore.formatUpName(member.mid, member.name);
    return formatted !== '' ? formatted : ('UP ' + String(member.mid));
  }

  private isMemberFollowed(member: VideoStaffMember): boolean {
    const _rev: number = this.followUpRev;
    const _tick: number = this.authRefreshTick;
    const hasLogin: boolean = _tick >= 0 && BiliHttp.hasLoginCookie();
    const authTag: string = hasLogin ? BiliHttp.authIdentityTag() : '';
    const cached: boolean | undefined = (_rev >= 0 && authTag !== '')
      ? FollowedUpLabel.getCachedState(authTag, member.mid)
      : undefined;
    return resolveStaffMemberFollowed(member.mid, this.ownerMid, this.ownerFollowed, hasLogin, cached);
  }

  private isMemberPending(mid: number): boolean {
    return this.staffFollowPendingRev >= 0 && this.pendingFollowMids.has(mid);
  }

  build() {
    Column({ space: 8 }) {
      // 联合投稿摘要头栏 + 一键「全部」纵览入口
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(13)
          .fontColor([this.pal.accent])
          .flexShrink(0)
        Text(formatCoCreationHeaderText(this.staffList().length))
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })

        Row({ space: 2 }) {
          Text('全部')
            .fontSize(11)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(10.5)
            .fontColor([this.pal.accent])
        }
        .id('player_staff_all_btn')
        .accessibilityText('查看全部联合投稿创作者')
        .padding({ left: 8, right: 6, top: 3, bottom: 3 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tap();
          this.onOpenAllStaff();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 横向可滚动共创 UP 卡片条（单行自适应高度，防大字号裁剪）
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.staffList(), (member: VideoStaffMember, idx: number) => {
            Row({ space: 8 }) {
              // 左侧头像 + 昵称 + 分工角色热区（直达该 UP 个人空间）
              Row({ space: 8 }) {
                if (member.face !== '') {
                  VerifiedAvatarView({
                    srcUrl: member.face,
                    avatarSize: this.isCompactSplit ? 32 : 36,
                    officialVerify: member.officialType ?? -1
                  })
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.person_fill'))
                      .fontSize(this.isCompactSplit ? 14 : 16)
                      .fontColor([this.pal.dim2])
                  }
                  .width(this.isCompactSplit ? 32 : 36)
                  .height(this.isCompactSplit ? 32 : 36)
                  .borderRadius(this.isCompactSplit ? 16 : 18)
                  .backgroundColor(this.pal.surface3)
                  .flexShrink(0)
                }

                Column({ space: 3 }) {
                  Text(this.memberDisplayName(member))
                    .fontSize(this.isCompactSplit ? 12.5 : 13)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  Row({ space: 4 }) {
                    Text(resolveStaffMemberRoleLabel(member, this.ownerMid))
                      .fontSize(10)
                      .maxFontScale(1.15)
                      .maxLines(1)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(isPrimaryStaffMember(member, this.ownerMid, idx) ? this.pal.accent : this.pal.dim)
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(isPrimaryStaffMember(member, this.ownerMid, idx) ? this.pal.accentSoft : this.pal.surface3)
                      .flexShrink(0)

                    if (!this.isCompactSplit && formatStaffFollowerText(member.follower) !== '') {
                      Text(formatStaffFollowerText(member.follower))
                        .fontSize(10.5)
                        .fontColor(this.pal.dim2)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                        .constraintSize({ minWidth: 0 })
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .alignItems(HorizontalAlign.Start)
              }
              .id('player_staff_entry_' + String(member.mid))
              .accessibilityText('进入创作者 ' + this.memberDisplayName(member) + ' 个人主页')
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                this.onOpenStaffSpace(member);
              })

              // 右侧独立关注/已关注胶囊（与头像热区物理隔离，本人账号自动隐藏）
              if (canFollowStaffMember(member.mid, this.currentSelfMid())) {
                Row({ space: 2 }) {
                  if (!this.isMemberFollowed(member)) {
                    SymbolGlyph($r('sys.symbol.plus'))
                      .fontSize(9.5)
                      .fontColor([this.pal.accentInk])
                  }
                  Text(this.isMemberFollowed(member) ? '已关注' : '关注')
                    .fontSize(11)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isMemberFollowed(member) ? this.pal.dim : this.pal.accentInk)
                }
                .id('player_staff_follow_' + String(member.mid))
                .accessibilityText((this.isMemberFollowed(member) ? '已关注 ' : '关注 ') + this.memberDisplayName(member))
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isMemberFollowed(member) ? this.pal.surface3 : this.pal.accent)
                .border({
                  width: this.isMemberFollowed(member) ? 0.5 : 0,
                  color: this.pal.line
                })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .opacity(this.isMemberPending(member.mid) ? 0.6 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
                .onClick(() => {
                  this.onToggleStaffFollow(member);
                })
              }
            }
            .id('player_staff_card_' + String(member.mid))
            .width(this.isCompactSplit ? 196 : 220)
            .padding({ left: 9, right: 9, top: 8, bottom: 8 })
            .borderRadius(this.introSecStyle().staffCardRadius)
            .backgroundColor(this.introSecStyle().staffCardTransparentBg ? Color.Transparent : this.pal.surface2)
            .border({
              width: this.introSecStyle().staffCardTransparentBg ? 0.75 : 0.5,
              color: this.introSecStyle().staffCardTransparentBg ? this.pal.line : this.pal.lineSoft
            })
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
          }, (member: VideoStaffMember) => 'staff_' + String(member.mid))
        }
      }
      .id('player_staff_scroll')
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
    }
    .id('player_staff_strip_root')
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}

/**
 * 全部联合投稿创作者半模态纵览列表：
 * - 竖向完整展示每位参与创作的 UP 主头像（含官方认证徽标）、完整昵称、分工角色、粉丝数与独立关注按钮；
 * - 解决 3~10 位共创成员或折叠屏/小窗窄列中横向滑动浏览不便的问题。
 */
@Component
export struct PlayerStaffSheetView {
  @Prop staffDataRev: number = 0;
  @Prop ownerMid: number = 0;
  @Prop ownerFollowed: boolean = false;
  @Prop staffFollowPendingRev: number = 0;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  pendingFollowMids: Set<number> = new Set<number>();

  onClose: () => void = () => {};
  onOpenStaffSpace: (member: VideoStaffMember) => void = () => {};
  onToggleStaffFollow: (member: VideoStaffMember) => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.FOLLOW_UP_REV) followUpRev: number = 0;
  @StorageLink(StorageKeys.UP_REMARK_REV) upRemarkRev: number = 0;
  @StorageLink(StorageKeys.AUTH_REFRESH_TICK) authRefreshTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private introSecStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  private staffList(): VideoStaffMember[] {
    return this.staffDataRev >= 0 ? this.panelData.staff : this.panelData.staff;
  }

  private currentSelfMid(): number {
    const _tick: number = this.authRefreshTick;
    return _tick >= 0 ? BiliHttp.cookieMid() : 0;
  }

  private memberDisplayName(member: VideoStaffMember): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return member.name;
    }
    const formatted: string = PrefsStore.formatUpName(member.mid, member.name);
    return formatted !== '' ? formatted : ('UP ' + String(member.mid));
  }

  private isMemberFollowed(member: VideoStaffMember): boolean {
    const _rev: number = this.followUpRev;
    const _tick: number = this.authRefreshTick;
    const hasLogin: boolean = _tick >= 0 && BiliHttp.hasLoginCookie();
    const authTag: string = hasLogin ? BiliHttp.authIdentityTag() : '';
    const cached: boolean | undefined = (_rev >= 0 && authTag !== '')
      ? FollowedUpLabel.getCachedState(authTag, member.mid)
      : undefined;
    return resolveStaffMemberFollowed(member.mid, this.ownerMid, this.ownerFollowed, hasLogin, cached);
  }

  private isMemberPending(mid: number): boolean {
    return this.staffFollowPendingRev >= 0 && this.pendingFollowMids.has(mid);
  }

  build() {
    Column({ space: 0 }) {
      // 抽屉标题栏
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(17)
          .fontColor([this.pal.accent])
          .flexShrink(0)
        Text('联合投稿创作者')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
        Text('共 ' + String(this.staffList().length) + ' 位')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim2)
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .flexShrink(0)

        Blank()

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([this.pal.dim])
        }
        .id('player_staff_sheet_close')
        .accessibilityText('关闭联合投稿创作者列表')
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 14, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      Divider()
        .strokeWidth(0.5)
        .color(this.pal.lineSoft)

      List({ space: 10 }) {
        ForEach(this.staffList(), (member: VideoStaffMember, idx: number) => {
          ListItem() {
            Row({ space: 10 }) {
              Row({ space: 10 }) {
                if (member.face !== '') {
                  VerifiedAvatarView({
                    srcUrl: member.face,
                    avatarSize: 42,
                    officialVerify: member.officialType ?? -1
                  })
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.person_fill'))
                      .fontSize(18)
                      .fontColor([this.pal.dim2])
                  }
                  .width(42)
                  .height(42)
                  .borderRadius(21)
                  .backgroundColor(this.pal.surface2)
                  .flexShrink(0)
                }

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.memberDisplayName(member))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ minWidth: 0 })
                      .flexShrink(1)
                    Text(resolveStaffMemberRoleLabel(member, this.ownerMid))
                      .fontSize(10.5)
                      .maxFontScale(1.15)
                      .maxLines(1)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(isPrimaryStaffMember(member, this.ownerMid, idx) ? this.pal.accent : this.pal.dim)
                      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      .borderRadius(6)
                      .backgroundColor(isPrimaryStaffMember(member, this.ownerMid, idx) ? this.pal.accentSoft : this.pal.surface3)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (formatStaffFollowerText(member.follower) !== '') {
                    Text(formatStaffFollowerText(member.follower))
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .alignItems(HorizontalAlign.Start)
              }
              .id('player_staff_sheet_entry_' + String(member.mid))
              .accessibilityText('进入创作者 ' + this.memberDisplayName(member) + ' 个人主页')
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.onOpenStaffSpace(member);
              })

              if (canFollowStaffMember(member.mid, this.currentSelfMid())) {
                Row({ space: 3 }) {
                  if (!this.isMemberFollowed(member)) {
                    SymbolGlyph($r('sys.symbol.plus'))
                      .fontSize(10.5)
                      .fontColor([this.pal.accentInk])
                  }
                  Text(this.isMemberFollowed(member) ? '已关注' : '关注')
                    .fontSize(Tokens.fsCaption)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isMemberFollowed(member) ? this.pal.dim : this.pal.accentInk)
                }
                .id('player_staff_sheet_follow_' + String(member.mid))
                .accessibilityText((this.isMemberFollowed(member) ? '已关注 ' : '关注 ') + this.memberDisplayName(member))
                .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isMemberFollowed(member) ? this.pal.surface2 : this.pal.accent)
                .border({
                  width: this.isMemberFollowed(member) ? 0.5 : 0,
                  color: this.pal.line
                })
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .opacity(this.isMemberPending(member.mid) ? 0.6 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onToggleStaffFollow(member);
                })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(this.introSecStyle().continuous ? 6 : Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.lineSoft })
            .alignItems(VerticalAlign.Center)
          }
        }, (member: VideoStaffMember) => 'staff_sheet_' + String(member.mid))
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 16, right: 16, top: 12, bottom: Math.max(16, this.bottomInset + 8) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
    }
    .id('player_staff_sheet_root')
    .width('100%')
    .height('100%')
  }
}

/**
 * 全部联合投稿创作者半模态宿主（封装 0x0 锚点与内部 @Builder，避免宿主 PlayerPage 新增 @Builder）。
 */
@Component
export struct PlayerStaffSheetHost {
  @Link open: boolean;
  @Prop staffDataRev: number = 0;
  @Prop ownerMid: number = 0;
  @Prop ownerFollowed: boolean = false;
  @Prop staffFollowPendingRev: number = 0;
  @Prop bottomInset: number = 20;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  pendingFollowMids: Set<number> = new Set<number>();
  buildSheetOpts: (open: boolean) => SheetOptions = () => ({});
  onClose: () => void = () => {};
  onOpenStaffSpace: (member: VideoStaffMember) => void = () => {};
  onToggleStaffFollow: (member: VideoStaffMember) => void = () => {};

  @Builder
  private sheetBody() {
    PlayerStaffSheetView({
      staffDataRev: this.staffDataRev,
      ownerMid: this.ownerMid,
      ownerFollowed: this.ownerFollowed,
      staffFollowPendingRev: this.staffFollowPendingRev,
      bottomInset: this.bottomInset,
      panelData: this.panelData,
      pendingFollowMids: this.pendingFollowMids,
      onClose: this.onClose,
      onOpenStaffSpace: this.onOpenStaffSpace,
      onToggleStaffFollow: this.onToggleStaffFollow
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts(this.open))
  }
}
