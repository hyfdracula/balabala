import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { COMMON_BILI_ZONES, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { countUniqueLocalBlockedUps } from '../../core/filter/LocalBlacklistHelper';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile,
  PrefsStore,
  defaultHomeFilterConfig
} from '../../core/storage/PrefsStore';
import { BlockedUpsManageSheet } from './LocalBlacklistSheet';
import { SettingsAiSummaryPage, SettingsAsrPage } from './SettingsAiSummaryPage';
import { SettingsBlacklistPage } from './SettingsBlacklistPage';
import { SettingsDynCommentPage } from './SettingsDynCommentPage';
import { SettingsRouteParam } from './SettingsRegistry';
import {
  OptionSheetContent,
  PickOption,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

export {
  SettingsAiSummaryPage,
  SettingsAsrPage,
  SettingsBlacklistPage,
  SettingsDynCommentPage
};

const TIER_OPTS: PickOption[] = [
  { id: 'off', label: '不限', desc: '不设播放量与赞率下限' },
  { id: 'light', label: '轻度', desc: '≥ 500 播放 · ≥ 1% 赞率' },
  { id: 'sift', label: '淘沙', desc: '≥ 1000 播放 · ≥ 2% 赞率（过滤低质引流视频）' },
  { id: 'strict', label: '严选', desc: '≥ 1 万播放 · ≥ 4% 赞率（只看高口碑精品）' }
];

const MIN_VIEW_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '500', label: '≥ 500' },
  { id: '1000', label: '≥ 1000' },
  { id: '5000', label: '≥ 5000' },
  { id: '10000', label: '≥ 1 万' },
  { id: '50000', label: '≥ 5 万' }
];

const LIKE_RATE_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '1', label: '≥ 1%' },
  { id: '2', label: '≥ 2%' },
  { id: '3', label: '≥ 3%' },
  { id: '5', label: '≥ 5%' },
  { id: '8', label: '≥ 8%' }
];

const MIN_DUR_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '30', label: '≥ 30 秒' },
  { id: '60', label: '≥ 1 分钟' },
  { id: '180', label: '≥ 3 分钟' },
  { id: '300', label: '≥ 5 分钟' },
  { id: '600', label: '≥ 10 分钟' }
];

const MAX_DUR_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '300', label: '≤ 5 分钟' },
  { id: '900', label: '≤ 15 分钟' },
  { id: '1800', label: '≤ 30 分钟' },
  { id: '3600', label: '≤ 1 小时' }
];

const PUB_AGE_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '1', label: '24 小时内' },
  { id: '7', label: '7 天内' },
  { id: '30', label: '30 天内' },
  { id: '365', label: '1 年内' }
];

function findOpt(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return '不限';
}

/**
 * 首页筛选二级页：总开关/严格模式/恢复默认 + 质量档位与 5 大阈值 + UP/标题/分区黑白名单 + 筛选方案管理。
 */
@Component
export struct SettingsHomeFilterPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_home_filter');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('dislikedVideosTick') @Watch('onDislikedTick') dislikedVideosTick: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private filter: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
  @State private blockedMids: number[] = PrefsStore.loadBlockedMids();
  @State private dislikedCount: number = PrefsStore.dislikedVideoCount();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private tagDraft: string = '';
  @State private profileNameDraft: string = '';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private cachedSheetOpts: SheetOptions | null = null;

  aboutToAppear(): void {
    this.syncFromStore();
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

  private syncFromStore(): void {
    this.filter = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    this.blockedMids = PrefsStore.loadBlockedMids();
    this.dislikedCount = PrefsStore.dislikedVideoCount();
    this.lastRev = this.settingsRev;
  }

  private blockedUpTotalCount(): number {
    return countUniqueLocalBlockedUps(this.filter.blockedUps, this.blockedMids);
  }

  private filterSheetOpts(): SheetOptions {
    if (!this.sheetOpen && this.cachedSheetOpts !== null) {
      return this.cachedSheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.sheetOpen = false;
    });
    opts.preferType = SheetType.BOTTOM;
    this.cachedSheetOpts = opts;
    return opts;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private onDislikedTick(): void {
    this.dislikedCount = PrefsStore.dislikedVideoCount();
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

  private commit(next: HomeFilterConfig): void {
    const s: AppSettings = PrefsStore.settings();
    s.homeFilter = HomeFilterEngine.cloneConfig(next);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.filter = HomeFilterEngine.cloneConfig(s.homeFilter);
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.tagDraft = '';
    this.profileNameDraft = '';
    this.sheetOpen = true;
  }

  private currentList(): string[] {
    if (this.sheetKind === 'blockedUps') {
      const names: string[] = [];
      for (let i = 0; i < this.filter.blockedUps.length; i++) {
        names.push(this.filter.blockedUps[i].name !== '' ? this.filter.blockedUps[i].name : ('UID:' + this.filter.blockedUps[i].mid));
      }
      return names;
    }
    if (this.sheetKind === 'whitelistUps') {
      const names: string[] = [];
      for (let i = 0; i < this.filter.whitelistUps.length; i++) {
        names.push(this.filter.whitelistUps[i].name !== '' ? this.filter.whitelistUps[i].name : ('UID:' + this.filter.whitelistUps[i].mid));
      }
      return names;
    }
    if (this.sheetKind === 'onlyUps') {
      return this.filter.onlyUps;
    }
    if (this.sheetKind === 'blockedKws') {
      return this.filter.blockedKeywords;
    }
    if (this.sheetKind === 'onlyKws') {
      return this.filter.onlyKeywords;
    }
    if (this.sheetKind === 'blockedZones') {
      return this.filter.blockedZones;
    }
    if (this.sheetKind === 'onlyZones') {
      return this.filter.onlyZones;
    }
    return [];
  }

  private addTag(raw: string): void {
    const val: string = raw.trim();
    if (val === '') {
      return;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'whitelistUps') {
      const asNum: number = Number(val);
      next.whitelistUps.push({ mid: Number.isFinite(asNum) && asNum > 0 ? Math.floor(asNum) : 0, name: val });
    } else if (this.sheetKind === 'onlyUps' && next.onlyUps.indexOf(val) < 0) {
      next.onlyUps.push(val);
    } else if (this.sheetKind === 'blockedKws' && next.blockedKeywords.indexOf(val) < 0) {
      next.blockedKeywords.push(val);
    } else if (this.sheetKind === 'onlyKws' && next.onlyKeywords.indexOf(val) < 0) {
      next.onlyKeywords.push(val);
    } else if (this.sheetKind === 'blockedZones' && next.blockedZones.indexOf(val) < 0) {
      next.blockedZones.push(val);
    } else if (this.sheetKind === 'onlyZones' && next.onlyZones.indexOf(val) < 0) {
      next.onlyZones.push(val);
    }
    this.tagDraft = '';
    this.commit(next);
    Haptics.tick();
  }

  private removeTagAt(idx: number): void {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'whitelistUps') {
      next.whitelistUps.splice(idx, 1);
    } else if (this.sheetKind === 'onlyUps') {
      next.onlyUps.splice(idx, 1);
    } else if (this.sheetKind === 'blockedKws') {
      next.blockedKeywords.splice(idx, 1);
    } else if (this.sheetKind === 'onlyKws') {
      next.onlyKeywords.splice(idx, 1);
    } else if (this.sheetKind === 'blockedZones') {
      next.blockedZones.splice(idx, 1);
    } else if (this.sheetKind === 'onlyZones') {
      next.onlyZones.splice(idx, 1);
    }
    this.commit(next);
    Haptics.soft();
  }

  private listSheetTitle(): string {
    if (this.sheetKind === 'blockedUps') {
      return '屏蔽 UP（UID 或昵称）';
    }
    if (this.sheetKind === 'whitelistUps') {
      return '共享 UP 白名单（免受关键词/阈值过滤）';
    }
    if (this.sheetKind === 'onlyUps') {
      return '仅看 UP';
    }
    if (this.sheetKind === 'blockedKws') {
      return '屏蔽标题词（支持 /正则/）';
    }
    if (this.sheetKind === 'onlyKws') {
      return '仅看标题词（支持 /正则/）';
    }
    if (this.sheetKind === 'blockedZones') {
      return '屏蔽分区';
    }
    return '仅看分区';
  }

  private activeProfileLabel(): string {
    if (this.filter.activeProfileId === '') {
      return '未启用';
    }
    for (let i = 0; i < this.filter.savedProfiles.length; i++) {
      if (this.filter.savedProfiles[i].id === this.filter.activeProfileId) {
        return this.filter.savedProfiles[i].name;
      }
    }
    return '未启用';
  }

  private saveNewProfile(): void {
    const name: string = this.profileNameDraft.trim();
    if (name === '') {
      Toast.info('请输入方案名称');
      return;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    const prof: HomeFilterProfile = {
      id: 'fp_' + Date.now(),
      name: name,
      strictMode: next.strictMode,
      presetTier: next.presetTier,
      minViews: next.minViews,
      minLikeRatePct: next.minLikeRatePct,
      minDurationSec: next.minDurationSec,
      maxDurationSec: next.maxDurationSec,
      maxPubAgeDays: next.maxPubAgeDays,
      onlyUps: next.onlyUps.slice(),
      blockedKeywords: next.blockedKeywords.slice(),
      onlyKeywords: next.onlyKeywords.slice(),
      blockedZones: next.blockedZones.slice(),
      onlyZones: next.onlyZones.slice()
    };
    next.savedProfiles.push(prof);
    next.activeProfileId = prof.id;
    this.commit(next);
    this.sheetOpen = false;
    Haptics.success();
    Toast.ok('已保存筛选方案「' + name + '」');
  }

  @Builder
  filterSheet() {
    if (this.sheetKind === 'tier') {
      OptionSheetContent({
        title: '质量档位',
        options: TIER_OPTS,
        selectedId: this.filter.presetTier,
        onPick: (id: string) => {
          this.commit(HomeFilterEngine.applyTierPreset(this.filter, id));
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'minViews') {
      OptionSheetContent({
        title: '最少播放数',
        options: MIN_VIEW_OPTS,
        selectedId: String(this.filter.minViews),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minViews = Number(id);
          n.presetTier = 'custom';
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'likeRate') {
      OptionSheetContent({
        title: '赞率下限',
        options: LIKE_RATE_OPTS,
        selectedId: String(this.filter.minLikeRatePct),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minLikeRatePct = Number(id);
          n.presetTier = 'custom';
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'minDur') {
      OptionSheetContent({
        title: '最短时长',
        options: MIN_DUR_OPTS,
        selectedId: String(this.filter.minDurationSec),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minDurationSec = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'maxDur') {
      OptionSheetContent({
        title: '最长时长',
        options: MAX_DUR_OPTS,
        selectedId: String(this.filter.maxDurationSec),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.maxDurationSec = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'pubAge') {
      OptionSheetContent({
        title: '发布时间窗',
        options: PUB_AGE_OPTS,
        selectedId: String(this.filter.maxPubAgeDays),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.maxPubAgeDays = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'newProfile') {
      Column({ space: 12 }) {
        Text('新建筛选方案')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Text('将当前阈值、关键词与分区规则保存为一个可随时一键切换的方案：')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .width('100%')
        TextInput({ text: this.profileNameDraft, placeholder: '例如：下饭长视频 / 科技严选' })
          .width('100%')
          .height(42)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.profileNameDraft = v; })
        Text('保存方案')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.saveNewProfile(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'pickProfile') {
      Column({ space: 10 }) {
        Text('启用方案')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        if (this.filter.savedProfiles.length === 0) {
          Text('暂未保存筛选方案，可先配置规则后点击「新建方案」保存。')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .padding({ top: 14, bottom: 14 })
        } else {
          ForEach(this.filter.savedProfiles, (p: HomeFilterProfile, idx: number) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(p.name)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.filter.activeProfileId === p.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.filter.activeProfileId === p.id ? Tokens.accent : Tokens.fg)
                Text('档位：' + HomeFilterEngine.tierLabel(p.presetTier) + ' · 关键词 ' + (p.blockedKeywords.length + p.onlyKeywords.length) + ' 条')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
                .padding(6)
                .onClick(() => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.savedProfiles.splice(idx, 1);
                  if (n.activeProfileId === p.id) {
                    n.activeProfileId = '';
                  }
                  this.commit(n);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.filter.activeProfileId === p.id ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.commit(HomeFilterEngine.applyProfile(this.filter, p));
              this.sheetOpen = false;
              Toast.ok('已启用筛选方案「' + p.name + '」');
            })
          }, (p: HomeFilterProfile) => p.id)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'blockedUps') {
      BlockedUpsManageSheet({
        onChanged: () => {
          this.syncFromStore();
        },
        onOpenFullPage: () => {
          this.sheetOpen = false;
          const p: SettingsRouteParam = { anchorId: 'bl_ups' };
          this.stack.pushPathByName('settings_blacklist', p);
        }
      })
    } else {
      // 通用标签列表编辑（白名单 / 仅看 UP / 关键词 / 分区）
      Column({ space: 12 }) {
        Text(this.listSheetTitle())
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.tagDraft, placeholder: '输入后点击添加...' })
            .layoutWeight(1)
            .height(40)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => { this.tagDraft = v; })
            .onSubmit(() => { this.addTag(this.tagDraft); })

          Text('添加')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => { this.addTag(this.tagDraft); })
        }
        .width('100%')

        if (this.sheetKind === 'blockedZones' || this.sheetKind === 'onlyZones') {
          Text('常用分区快捷点选')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(COMMON_BILI_ZONES, (z: string) => {
              Text('+ ' + z)
                .fontSize(12)
                .fontColor(this.currentList().indexOf(z) >= 0 ? Tokens.accent : Tokens.dim)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.currentList().indexOf(z) >= 0 ? Tokens.accentSoft : Tokens.surface2)
                .margin({ right: 6, bottom: 6 })
                .onClick(() => { this.addTag(z); })
            }, (z: string) => z)
          }
          .width('100%')
        }

        if (this.currentList().length === 0) {
          Text('暂无规则条目')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .padding({ top: 10, bottom: 10 })
        } else {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.currentList(), (t: string, idx: number) => {
              Row({ space: 6 }) {
                Text(t).fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
              }
              .padding({ left: 11, right: 9, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .margin({ right: 8, bottom: 8 })
              .onClick(() => { this.removeTagAt(idx); })
            }, (t: string, idx: number) => t + '_' + idx)
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页筛选',
      topInset: this.topInset,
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
              label: '质量筛选总开关',
              entered: this.entered,
              distanceVp: this.cardDist('g_master', 0)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_master', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.funnel'),
                title: '启用首页质量筛选',
                subtitle: '开启后启用严格模式、质量档位/阈值与「仅看」规则；拉黑 UP、充电专属、屏蔽关键词与屏蔽分区始终生效',
                isOn: this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.enabled = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.checkmark_shield'),
                title: '严格模式',
                subtitle: this.filter.enabled
                  ? '缺少播放量/赞率/分区字段的卡片也将按严格规则过滤'
                  : '需先开启上方「启用首页质量筛选」',
                isOn: this.filter.strictMode,
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.strictMode = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.arrow_counterclockwise'),
                title: '恢复默认',
                valueText: '清空全部规则',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onTap: () => {
                  this.commit(defaultHomeFilterConfig());
                  PrefsStore.clearDislikedVideos();
                  this.dislikedCount = 0;
                  Toast.ok('已清空全部首页筛选规则');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'filter_master'))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_master', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_master')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_master', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_master', n);
              this.recordAnchor('filter_master', n);
            })

            SettingsGroupTitle({
              label: '质量档位与阈值',
              entered: this.entered,
              distanceVp: this.cardDist('g_quality', 160)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_quality', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.star_trophy'),
                title: '质量档位',
                valueText: HomeFilterEngine.tierLabel(this.filter.presetTier),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('tier'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.play_circle'),
                title: '最少播放数',
                valueText: findOpt(MIN_VIEW_OPTS, String(this.filter.minViews)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minViews'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_thumbsup'),
                title: '赞率下限',
                valueText: findOpt(LIKE_RATE_OPTS, String(this.filter.minLikeRatePct)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('likeRate'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.timer'),
                title: '最短时长',
                valueText: findOpt(MIN_DUR_OPTS, String(this.filter.minDurationSec)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hourglass'),
                title: '最长时长',
                valueText: findOpt(MAX_DUR_OPTS, String(this.filter.maxDurationSec)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('maxDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.calendar'),
                title: '发布时间窗',
                valueText: findOpt(PUB_AGE_OPTS, String(this.filter.maxPubAgeDays)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('pubAge'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'filter_quality'))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_quality', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_quality')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_quality', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_quality', n);
              this.recordAnchor('filter_quality', n);
            })

            SettingsGroupTitle({
              label: '全局生效范围',
              entered: this.entered,
              distanceVp: this.cardDist('g_scope', 360)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_scope', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.flame'),
                title: '应用到热门频道',
                subtitle: '综合热门、每周必看、入站必刷均生效',
                isOn: this.filter.applyToHot,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToHot = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.crown'),
                title: '应用到排行榜',
                isOn: this.filter.applyToRank,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRank = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_square'),
                title: '应用到播放页相关推荐',
                isOn: this.filter.applyToRelated,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRelated = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '应用到搜索结果',
                subtitle: '搜索视频时自动屏蔽命中标题关键词/正则与充电专属视频',
                isOn: this.filter.applyToSearch,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToSearch = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.bolt_shield'),
                title: '屏蔽充电专属视频',
                subtitle: '自动隐藏标记为充电专属的付费视频',
                isOn: this.filter.blockChargeOnly,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.blockChargeOnly = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.person_badge_heart'),
                title: '豁免已关注 UP 主',
                subtitle: '已关注的 UP 主免受关键词、播放量与赞率过滤',
                isOn: this.filter.exemptFollowedUps,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.exemptFollowedUps = v;
                  this.commit(n);
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_scope', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_scope')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_scope', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_scope', n); })

            SettingsGroupTitle({
              label: 'UP 名单',
              entered: this.entered,
              distanceVp: this.cardDist('g_ups', 560)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_ups', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_nosign'),
                title: '屏蔽 UP',
                subtitle: '支持查看拉黑时间、填写拉黑备注与切换排序',
                valueText: this.blockedUpTotalCount() > 0 ? (this.blockedUpTotalCount() + ' 项') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('blockedUps'); }
              })
              .id('home_filter_blocked_ups_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_checkmark'),
                title: '共享 UP 白名单',
                subtitle: '白名单 UP 在全站免受关键词与质量阈值过滤',
                valueText: this.filter.whitelistUps.length > 0 ? (this.filter.whitelistUps.length + ' 项') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('whitelistUps'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_star'),
                title: '仅看 UP',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.filter.onlyUps.length > 0 ? (this.filter.onlyUps.length + ' 项') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('onlyUps'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ups', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_ups')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_ups', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_ups', n); })

            SettingsGroupTitle({
              label: '标题与分区',
              entered: this.entered,
              distanceVp: this.cardDist('g_kw_zone', 720)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_kw_zone', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.doc_text_badge_nosign'),
                title: '屏蔽标题关键词',
                valueText: this.filter.blockedKeywords.length > 0 ? (this.filter.blockedKeywords.length + ' 项') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('blockedKws'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.doc_text_badge_checkmark'),
                title: '仅看标题关键词',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.filter.onlyKeywords.length > 0 ? (this.filter.onlyKeywords.length + ' 项') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('onlyKws'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.nosign'),
                title: '屏蔽分区',
                valueText: this.filter.blockedZones.length > 0 ? (this.filter.blockedZones.length + ' 项') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('blockedZones'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.square_grid_2x2'),
                title: '仅看分区',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.filter.onlyZones.length > 0 ? (this.filter.onlyZones.length + ' 项') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('onlyZones'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '已隐藏不感兴趣内容',
                subtitle: '清空后已隐藏视频将重新允许推荐',
                valueText: this.dislikedCount > 0 ? (this.dislikedCount + ' 条 · 清空') : '0 条',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => {
                  if (this.dislikedCount <= 0) {
                    Toast.info('当前暂无已标记不感兴趣的内容');
                    return;
                  }
                  PrefsStore.clearDislikedVideos();
                  this.dislikedCount = 0;
                  Haptics.success();
                  Toast.ok('已清空不感兴趣隐藏记录');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_kw_zone', 760), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_kw_zone')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_kw_zone', 760), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_kw_zone', n); })

            SettingsGroupTitle({
              label: '筛选方案',
              entered: this.entered,
              distanceVp: this.cardDist('g_profile', 900)
            })
              .onAreaChange((_o: Area, n: Area) => { this.wave.record('g_profile', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.bookmark'),
                title: '启用方案',
                valueText: this.activeProfileLabel(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('pickProfile'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.plus_bookmark'),
                title: '新建方案',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('newProfile'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_profile', 940), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_profile')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_profile', 940), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => { this.wave.record('c_profile', n); })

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
      .bindSheet($$this.sheetOpen, this.filterSheet(), this.filterSheetOpts())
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
