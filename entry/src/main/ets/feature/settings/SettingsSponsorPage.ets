import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { SponsorServerStatus } from '../../common/Types';
import {
  DEFAULT_SPONSOR_SERVER,
  SECONDARY_SPONSOR_SERVER,
  SPONSOR_CATEGORIES,
  SponsorBlockApi,
  SponsorCategoryMeta,
  generateSponsorUserId,
  isValidSponsorUserId,
  normalizeSponsorServer,
  sponsorActionLabel
} from '../../core/api/SponsorBlockApi';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { shouldShowSponsorSegmentOnBar } from '../player/PlayerSponsorBarRules';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import {
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

const SPONSOR_ACTION_OPTS: PickOption[] = [
  { id: 'auto', label: '自动跳过', desc: '进入片段时自动跳至结束点并提示，进度条默认以分类颜色标注' },
  { id: 'manual', label: '手动跳过', desc: '进入片段时弹出悬浮「跳过」胶囊，进度条默认以分类颜色标注' },
  { id: 'bar', label: '进度条展示', desc: '仅在进度条以分类颜色标注，不自动跳过也不弹窗' },
  { id: 'off', label: '不启用', desc: '忽略此类别空降片段' }
];

/**
 * 空降助手二级页：9 大分项独立四态配置 + 贡献者私人 ID + 社区节点实时健康探测。
 * 补齐 settingsRev 与 onShown 双向热同步，防止 WebDAV 恢复或跨页变更后旧快照回写。
 */
@Component
export struct SettingsSponsorPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_sponsor');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private serverDraft: string = PrefsStore.settings().sponsorBlockServer;
  @State private userIdDraft: string = '';
  @State private userIdVisible: boolean = false;
  @State private editingCatId: string = '';
  @State private editingCatTitle: string = '';
  @State private sheetOpen: boolean = false;
  @State private probing: boolean = false;
  @State private serverStatus: SponsorServerStatus | null = null;
  @State private highlightAnchor: string = '';
  @State private entered: boolean = true;

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private probeSeq: number = 0;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    const ensuredUid: string = PrefsStore.ensureSponsorUserId();
    this.syncFromStore();
    if (this.userIdDraft === '') {
      this.userIdDraft = ensuredUid;
    }
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
    void this.probeServer();
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private categoryIcon(catId: string): Resource {
    if (catId === 'sponsor') {
      return $r('sys.symbol.ad_circle_slash');
    }
    if (catId === 'selfpromo') {
      return $r('sys.symbol.paperplane_fill');
    }
    if (catId === 'interaction') {
      return $r('sys.symbol.hand_tap');
    }
    if (catId === 'intro') {
      return $r('sys.symbol.play_round_rectangle');
    }
    if (catId === 'outro') {
      return $r('sys.symbol.forward_end_fill');
    }
    if (catId === 'preview') {
      return $r('sys.symbol.play_gobackward');
    }
    if (catId === 'music_offtopic') {
      return $r('sys.symbol.music_slash_fill');
    }
    if (catId === 'filler') {
      return $r('sys.symbol.fast_forward');
    }
    if (catId === 'tangents') {
      return $r('sys.symbol.ellipsis_bubble');
    }
    return $r('sys.symbol.goforward_10');
  }

  private syncFromStore(): void {
    const next: AppSettings = PrefsStore.settings();
    this.cfg = next;
    this.lastRev = this.settingsRev;
    this.serverDraft = next.sponsorBlockServer !== '' ? next.sponsorBlockServer : DEFAULT_SPONSOR_SERVER;
    this.userIdDraft = next.sponsorUserId;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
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

  private maskedSponsorUserId(): string {
    const uid: string = this.cfg.sponsorUserId.trim();
    if (uid === '') {
      return '未生成';
    }
    if (this.userIdVisible || uid.length <= 12) {
      return uid;
    }
    return uid.slice(0, 6) + '••••••••••••' + uid.slice(uid.length - 6);
  }

  private applySponsorUserId(raw: string): void {
    const clean: string = raw.trim();
    if (!isValidSponsorUserId(clean)) {
      Toast.err('私人用户 ID 需为至少 30 位无空格字符');
      return;
    }
    this.userIdDraft = clean;
    this.save((c: AppSettings) => { c.sponsorUserId = clean; });
    Haptics.success();
    Toast.ok('已更新空降助手私人用户 ID');
  }

  private async probeServer(): Promise<void> {
    const seq: number = ++this.probeSeq;
    this.probing = true;
    const status: SponsorServerStatus = await SponsorBlockApi.fetchServerStatus(this.cfg.sponsorBlockServer);
    if (seq !== this.probeSeq) {
      return;
    }
    this.serverStatus = status;
    this.probing = false;
  }

  private applyServerUrl(raw: string): void {
    const normalized: string = normalizeSponsorServer(raw);
    this.serverDraft = normalized;
    this.save((c: AppSettings) => { c.sponsorBlockServer = normalized; });
    Haptics.success();
    Toast.ok('已更新服务器：' + normalized);
    void this.probeServer();
  }

  private currentAction(catId: string, fallback: string): string {
    const v: string | undefined = this.cfg.sponsorActions[catId];
    return v !== undefined ? v : fallback;
  }

  @Builder
  actionSheet() {
    OptionSheetContent({
      title: this.editingCatTitle,
      options: SPONSOR_ACTION_OPTS,
      selectedId: this.currentAction(this.editingCatId, 'manual'),
      onPick: (id: string) => {
        const cat: string = this.editingCatId;
        this.save((c: AppSettings) => {
          const nextMap: Record<string, string> = {};
          const keys: string[] = Object.keys(c.sponsorActions);
          for (let i = 0; i < keys.length; i++) {
            nextMap[keys[i]] = c.sponsorActions[keys[i]];
          }
          nextMap[cat] = id;
          c.sponsorActions = nextMap;
        });
        this.sheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '空降助手',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({
              label: '空降助手',
              entered: this.entered,
              distanceVp: this.cardDist('g_main', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_main', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.paperplane_fill'),
                title: '启用空降助手',
                isOn: this.cfg.sponsorBlockOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_main', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorBlockOn = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.fast_forward'),
                title: '手动拖入空降片段时自动跳过',
                subtitle: '进度条拖动落点命中自动跳过区间时直接跳过至片段结尾',
                isOn: this.cfg.sponsorSeekAutoSkip,
                disabled: !this.cfg.sponsorBlockOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_main', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorSeekAutoSkip = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.film'),
                title: '跳过片段时淡出淡入过渡',
                subtitle: '自动或手动跳过赞助等空降片段时，画面平滑淡出至黑幕再淡入衔接，缓解硬切闪眼（开启减弱动效时自动跳过过渡）',
                isOn: this.cfg.sponsorSkipFadeOn,
                disabled: !this.cfg.sponsorBlockOn,
                showNewBadge: isSettingNewBadgeActive('sponsor_skip_fade', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_sponsor_skip_fade',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_main', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorSkipFadeOn = v; }); }
              })
                .id('settings_sponsor_skip_fade_toggle')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.paintpalette'),
                title: '进度条彩色标注跳过片段',
                subtitle: '自动跳过与手动跳过片段也默认在进度条以分类颜色标出，一眼分辨广告与恰饭；关闭后仅「进度条展示」类别显示色段',
                isOn: this.cfg.sponsorShowBarSegments,
                disabled: !this.cfg.sponsorBlockOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_main', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.sponsorShowBarSegments = v; }); }
              })
                .id('settings_sponsor_show_bar_toggle')

              ForEach(SPONSOR_CATEGORIES, (cat: SponsorCategoryMeta) => {
                SettingsDivider()
                SettingsLinkRow({
                  icon: this.categoryIcon(cat.id),
                  title: cat.label,
                  valueText: sponsorActionLabel(this.currentAction(cat.id, cat.defaultAction)),
                  valueDotColor: shouldShowSponsorSegmentOnBar(this.currentAction(cat.id, cat.defaultAction), this.cfg.sponsorShowBarSegments)
                    ? cat.color
                    : '',
                  showArrow: false,
                  disabled: !this.cfg.sponsorBlockOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_main', 40),
                  onTap: () => {
                    this.editingCatId = cat.id;
                    this.editingCatTitle = cat.label;
                    this.sheetOpen = true;
                  }
                })
              }, (cat: SponsorCategoryMeta) => 'sp_cat_' + cat.id)
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'sponsor_main', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_main', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_main')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_main', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_main', n);
              this.recordAnchor('sponsor_main', n);
            })

            SettingsGroupTitle({
              label: '自主提交与贡献者身份',
              entered: this.entered,
              distanceVp: this.cardDist('g_uid', 160)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_uid', n); })

            Column({ space: 10 }) {
              Row({ space: 10 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.key_shield'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_uid', 200),
                  glyphSize: 20,
                  slotSize: 22
                })
                Text('私人用户 ID 与投稿鉴权')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text('在视频播放页「播放工具箱 → 空降提交」或竖屏连刷「更多 → 空降助手」即可随时标记起止时间并向社区提交空降片段；下方私人用户 ID 用于提交与投票鉴权（≥30 位字符，不关联 B 站账号）。')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .lineHeight(17)
                .width('100%')

              Row({ space: 8 }) {
                Text(this.maskedSponsorUserId())
                  .fontSize(12)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(this.userIdVisible ? '隐藏' : '明文')
                  .fontSize(11.5)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .onClick(() => {
                    Haptics.tick();
                    this.userIdVisible = !this.userIdVisible;
                  })
                Text('复制')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .flexShrink(0)
                  .onClick(() => {
                    const uid: string = PrefsStore.ensureSponsorUserId();
                    if (Format.copyText(uid)) {
                      Haptics.success();
                      Toast.ok('已复制私人用户 ID');
                    }
                  })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)

              Row({ space: 8 }) {
                TextInput({ text: this.userIdDraft, placeholder: '可导入已有 BSB 私人用户 ID（≥30 位字符）' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(12.5)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.userIdDraft = v; })
                  .onSubmit(() => { this.applySponsorUserId(this.userIdDraft); })

                Text('保存')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 13, right: 13, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.accent)
                  .flexShrink(0)
                  .onClick(() => { this.applySponsorUserId(this.userIdDraft); })
              }
              .width('100%')

              Row({ space: 8 }) {
                Text('随机生成新 ID')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    const nextId: string = generateSponsorUserId();
                    this.applySponsorUserId(nextId);
                  })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'sponsor_uid', this.winWidthVp))
            .alignItems(HorizontalAlign.Start)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_uid', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_uid')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_uid', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_uid', n);
              this.recordAnchor('sponsor_uid', n);
            })

            SettingsGroupTitle({
              label: '服务器地址',
              entered: this.entered,
              distanceVp: this.cardDist('g_server', 320)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_server', n); })

            Column({ space: 10 }) {
              Row({ space: 10 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.cloud'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_server', 360),
                  glyphSize: 20,
                  slotSize: 22
                })
                Text('空降数据节点')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text('原官服 bsbsb.top 已停服，默认已切换至社区节点并支持自动容灾；也可填写自建镜像地址（自动拼接 /api/skipSegments）')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .width('100%')

              Row({ space: 8 }) {
                TextInput({ text: this.serverDraft, placeholder: DEFAULT_SPONSOR_SERVER })
                  .layoutWeight(1)
                  .height(40)
                  .fontSize(13)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.serverDraft = v; })
                  .onSubmit(() => { this.applyServerUrl(this.serverDraft); })

                Text('保存')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { this.applyServerUrl(this.serverDraft); })
              }
              .width('100%')

              Flex({ wrap: FlexWrap.Wrap }) {
                Text('社区节点 bsb.prts.cc')
                  .fontSize(11.5)
                  .fontColor(this.cfg.sponsorBlockServer === DEFAULT_SPONSOR_SERVER ? Tokens.accent : Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.sponsorBlockServer === DEFAULT_SPONSOR_SERVER ? Tokens.accentSoft : Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(DEFAULT_SPONSOR_SERVER); })

                Text('备用节点 mugendaimewtype')
                  .fontSize(11.5)
                  .fontColor(this.cfg.sponsorBlockServer === SECONDARY_SPONSOR_SERVER ? Tokens.accent : Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.sponsorBlockServer === SECONDARY_SPONSOR_SERVER ? Tokens.accentSoft : Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(SECONDARY_SPONSOR_SERVER); })

                Text('恢复默认')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .margin({ bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => { this.applyServerUrl(DEFAULT_SPONSOR_SERVER); })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'sponsor_server', this.winWidthVp))
            .alignItems(HorizontalAlign.Start)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_server', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_server')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_server', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_server', n);
              this.recordAnchor('sponsor_server', n);
            })

            SettingsGroupTitle({
              label: '服务器状态',
              entered: this.entered,
              distanceVp: this.cardDist('g_status', 480)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_status', n); })

            Column() {
              Row({ space: 10 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.signal_check'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_status', 520),
                  glyphSize: 20,
                  slotSize: 22
                })
                Text('检测数据服务器')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                Blank()
                Text(this.probing ? '检测中...' : '重新检测')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.probing ? Tokens.dim2 : Tokens.accent)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 13, bottom: 13 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                Haptics.tap();
                void this.probeServer();
              })

              SettingsDivider()

              Column({ space: 5 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.dot_radiowaves_left_and_right'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_status', 520),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text(this.serverStatus !== null ? this.serverStatus.hostname : this.cfg.sponsorBlockServer)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.probing
                    ? '测速中...'
                    : (this.serverStatus !== null && this.serverStatus.ok ? '运行正常' : '连接异常'))
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.probing
                      ? Tokens.dim2
                      : (this.serverStatus !== null && this.serverStatus.ok ? Tokens.ok : Tokens.err))
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.serverStatus !== null && this.serverStatus.ok) {
                  if (this.serverStatus.role === 'custom') {
                    Text('自定义服务器 · 延迟 ' + this.serverStatus.rttMs + ' ms · 接口连通正常')
                      .fontSize(12)
                      .fontColor(Tokens.dim)
                  } else {
                    Text((this.serverStatus.role === 'primary' ? '社区节点' : '自定义节点') +
                      ' · 延迟 ' + this.serverStatus.rttMs + ' ms · 活跃连接 ' + this.serverStatus.connections)
                      .fontSize(12)
                      .fontColor(Tokens.dim)
                    Text('API 正常 (' + this.serverStatus.processTimeMs + 'ms) · 数据库 正常 (' + this.serverStatus.dbAvgReadMs + 'ms) · Redis 正常 (' + this.serverStatus.redisTimeMs + 'ms)')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                    Text('负载 ' + this.serverStatus.loadAvg + ' · 连续在线 ' + this.serverStatus.uptimeHours + ' 小时')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                } else if (this.serverStatus !== null && !this.serverStatus.ok) {
                  Text(this.serverStatus.errorMsg)
                    .fontSize(12)
                    .fontColor(Tokens.err)
                } else {
                  Text('正在探测 ' + this.cfg.sponsorBlockServer + ' 实时健康状态...')
                    .fontSize(12)
                    .fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 14 })
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_status', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_status')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_status', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_status', n); })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .onScrollStop(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.actionSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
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
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
