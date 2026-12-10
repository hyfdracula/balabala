import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, BlockedUpEntry, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

interface RemarkItemView {
  mid: string;
  remark: string;
}

/**
 * 黑白名单与 UP 备注管理二级页：
 * 集中管理本地无限屏蔽 UP 黑名单、共享 UP 白名单、UP 本地备注与全局标题屏蔽词/正则；
 * 补齐 settingsRev 与 onShown 热同步，确保其他页面拉黑/加白/改备注后返回即时刷新。
 */
@Component
export struct SettingsBlacklistPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private blockedMids: number[] = [];
  @State private blockedUps: BlockedUpEntry[] = [];
  @State private whitelistUps: BlockedUpEntry[] = [];
  @State private remarkItems: RemarkItemView[] = [];
  @State private remarkReplaceName: boolean = false;
  @State private blockedKws: string[] = [];
  @State private kwDraft: string = '';
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.reload();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.reload();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private reload(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.lastRev = this.settingsRev;
    this.blockedMids = PrefsStore.loadBlockedMids();
    this.blockedUps = cfg.homeFilter.blockedUps.slice();
    this.whitelistUps = cfg.homeFilter.whitelistUps.slice();
    this.remarkReplaceName = cfg.remarkReplaceName;
    const rmList: RemarkItemView[] = [];
    const rks: string[] = Object.keys(cfg.upRemarks);
    for (let i = 0; i < rks.length; i++) {
      const rv: string = cfg.upRemarks[rks[i]];
      if (rv !== undefined && rv.trim() !== '') {
        rmList.push({ mid: rks[i], remark: rv });
      }
    }
    this.remarkItems = rmList;

    const kws: string[] = PrefsStore.loadBlockedKeywords().slice();
    const fkws: string[] = cfg.homeFilter.blockedKeywords;
    for (let i = 0; i < fkws.length; i++) {
      if (kws.indexOf(fkws[i]) < 0) {
        kws.push(fkws[i]);
      }
    }
    this.blockedKws = kws;
  }

  private removeMid(mid: number): void {
    PrefsStore.removeLocalBlockedUp(mid);
    this.reload();
    Toast.ok('已解除对该 UP 主的屏蔽');
  }

  private removeWhitelistAt(idx: number): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeFilter.whitelistUps.splice(idx, 1);
    PrefsStore.saveSettings(cfg);
    this.reload();
    Toast.ok('已移出共享白名单');
  }

  private removeRemark(midStr: string): void {
    const mid: number = Number(midStr);
    if (mid > 0) {
      PrefsStore.setUpRemark(mid, '');
      this.reload();
      Toast.ok('已清除该 UP 主备注');
    }
  }

  private addKeyword(): void {
    const kw: string = this.kwDraft.trim();
    if (kw === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.homeFilter.blockedKeywords.indexOf(kw) < 0) {
      cfg.homeFilter.blockedKeywords.push(kw);
      PrefsStore.saveSettings(cfg);
    }
    this.kwDraft = '';
    this.reload();
    Haptics.tick();
  }

  private removeKeyword(kw: string): void {
    const nextLegacy: string[] = [];
    const oldLegacy: string[] = PrefsStore.loadBlockedKeywords();
    for (let i = 0; i < oldLegacy.length; i++) {
      if (oldLegacy[i] !== kw) {
        nextLegacy.push(oldLegacy[i]);
      }
    }
    PrefsStore.saveBlockedKeywords(nextLegacy);
    const cfg: AppSettings = PrefsStore.settings();
    const nextF: string[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedKeywords.length; i++) {
      if (cfg.homeFilter.blockedKeywords[i] !== kw) {
        nextF.push(cfg.homeFilter.blockedKeywords[i]);
      }
    }
    cfg.homeFilter.blockedKeywords = nextF;
    PrefsStore.saveSettings(cfg);
    this.reload();
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '黑白名单与 UP 备注',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({ label: '本地无限屏蔽 UP 黑名单（不占 B 站限额）' })
            Column({ space: 6 }) {
              if (this.blockedMids.length === 0 && this.blockedUps.length === 0) {
                Text('暂无屏蔽的 UP 主，可在首页卡片「⋯」菜单或 UP 空间一键屏蔽')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding(14)
              } else {
                ForEach(this.blockedUps, (u: BlockedUpEntry, idx: number) => {
                  Row() {
                    Text(u.name !== '' ? (u.mid > 0 ? (u.name + ' (UID ' + u.mid + ')') : u.name) : ('UID：' + u.mid))
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.fg)
                      .layoutWeight(1)
                    Text('解除')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        if (u.mid > 0) {
                          this.removeMid(u.mid);
                        } else {
                          const cfg: AppSettings = PrefsStore.settings();
                          cfg.homeFilter.blockedUps.splice(idx, 1);
                          PrefsStore.saveSettings(cfg);
                          this.reload();
                        }
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }, (u: BlockedUpEntry, idx: number) => 'bu_' + u.mid + '_' + u.name + '_' + idx)

                ForEach(this.blockedMids, (mid: number) => {
                  if (!this.blockedUps.some((b: BlockedUpEntry) => b.mid === mid)) {
                    Row() {
                      Text('UP 主 UID：' + mid).fontSize(Tokens.fsBody).fontColor(Tokens.fg).layoutWeight(1)
                      Text('解除')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.accent)
                        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => { this.removeMid(mid); })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  }
                }, (mid: number) => 'mid_' + mid)
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'bl_ups'))
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('bl_ups', n); })

            SettingsGroupTitle({ label: '共享 UP 白名单（全站豁免关键词与质量过滤）' })
            Column({ space: 6 }) {
              if (this.whitelistUps.length === 0) {
                Text('暂无白名单 UP，可在视频卡片「⋯」菜单或 UP 空间一键加入')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding(14)
              } else {
                ForEach(this.whitelistUps, (u: BlockedUpEntry, idx: number) => {
                  Row() {
                    Text(u.name !== '' ? (u.mid > 0 ? (u.name + ' (UID ' + u.mid + ')') : u.name) : ('UID：' + u.mid))
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.fg)
                      .layoutWeight(1)
                    Text('移出')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .onClick(() => { this.removeWhitelistAt(idx); })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }, (u: BlockedUpEntry, idx: number) => 'wl_' + u.mid + '_' + idx)
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'bl_whitelist'))
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('bl_whitelist', n); })

            SettingsGroupTitle({ label: 'UP 本地备注（UpRemarks）' })
            Column() {
              SettingsToggleRow({
                title: '用备注全局替换 UP 原昵称',
                subtitle: '关闭时显示为「原昵称 (备注)」；在任意 UP 主空间页可随时编辑备注',
                isOn: this.remarkReplaceName,
                onChanged: (v: boolean) => {
                  const cfg: AppSettings = PrefsStore.settings();
                  cfg.remarkReplaceName = v;
                  PrefsStore.saveSettings(cfg);
                  this.reload();
                }
              })
              if (this.remarkItems.length === 0) {
                SettingsDivider()
                Text('暂未设置 UP 备注，进入任意 UP 主空间点击「设备注」即可添加')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding(14)
                  .width('100%')
              } else {
                ForEach(this.remarkItems, (rm: RemarkItemView) => {
                  SettingsDivider()
                  Row() {
                    Column({ space: 2 }) {
                      Text(rm.remark).fontSize(Tokens.fsBody).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
                      Text('UID ' + rm.mid).fontSize(11).fontColor(Tokens.dim2)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text('清除')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.err)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .onClick(() => { this.removeRemark(rm.mid); })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }, (rm: RemarkItemView) => 'rm_' + rm.mid)
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'bl_remarks'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('bl_remarks', n); })

            SettingsGroupTitle({ label: '全局标题屏蔽词 / 正则' })
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                TextInput({ text: this.kwDraft, placeholder: '输入要屏蔽的标题词...' })
                  .layoutWeight(1)
                  .height(38)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .fontColor(Tokens.fg)
                  .padding({ left: 14, right: 14 })
                  .onChange((v: string) => { this.kwDraft = v; })
                  .onSubmit(() => { this.addKeyword(); })
                Text('添加')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { this.addKeyword(); })
              }
              .width('100%')

              if (this.blockedKws.length === 0) {
                Text('暂无屏蔽关键词')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              } else {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.blockedKws, (kw: string) => {
                    Row({ space: 6 }) {
                      Text(kw).fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                      SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
                    }
                    .padding({ left: 11, right: 9, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .margin({ right: 8, bottom: 8 })
                    .onClick(() => { this.removeKeyword(kw); })
                  }, (kw: string) => kw)
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'bl_keywords'))
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('bl_keywords', n); })

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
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
    .onShown(() => {
      this.reload();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
