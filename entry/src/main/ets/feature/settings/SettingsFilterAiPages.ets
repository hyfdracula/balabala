import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AI_PROVIDER_PRESETS,
  ASR_PROVIDER_PRESETS,
  AiClientApi,
  AiProviderPreset,
  AiTestResult
} from '../../core/api/AiClientApi';
import { DafeiyuRuleEngine } from '../../core/filter/DafeiyuRuleEngine';
import { COMMON_BILI_ZONES, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile,
  PrefsStore,
  defaultAppSettings,
  defaultHomeFilterConfig
} from '../../core/storage/PrefsStore';
import {
  OptionSheetContent,
  PickOption,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow
} from './SettingsWidgets';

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
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('dislikedVideosTick') @Watch('onDislikedTick') dislikedVideosTick: number = 0;

  @State private filter: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
  @State private dislikedCount: number = PrefsStore.dislikedVideoCount();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private tagDraft: string = '';
  @State private profileNameDraft: string = '';

  aboutToAppear(): void {
    this.dislikedCount = PrefsStore.dislikedVideoCount();
  }

  private onDislikedTick(): void {
    this.dislikedCount = PrefsStore.dislikedVideoCount();
  }

  private commit(next: HomeFilterConfig): void {
    const s: AppSettings = PrefsStore.settings();
    s.homeFilter = HomeFilterEngine.cloneConfig(next);
    PrefsStore.saveSettings(s);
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
    if (this.sheetKind === 'blockedUps') {
      const asNum: number = Number(val);
      next.blockedUps.push({ mid: Number.isFinite(asNum) && asNum > 0 ? Math.floor(asNum) : 0, name: val });
    } else if (this.sheetKind === 'whitelistUps') {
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
    if (this.sheetKind === 'blockedUps') {
      next.blockedUps.splice(idx, 1);
    } else if (this.sheetKind === 'whitelistUps') {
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
    } else {
      // 通用标签列表编辑（UP / 关键词 / 分区）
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
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          SettingsGroupTitle({ label: '开关' })
            Column() {
              SettingsToggleRow({
                title: '启用首页筛选',
                isOn: this.filter.enabled,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.enabled = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '严格模式',
                subtitle: '缺少播放量/赞率/分区字段的卡片也将按严格规则过滤',
                isOn: this.filter.strictMode,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.strictMode = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '恢复默认',
                valueText: '清空全部规则',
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
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '质量档位与阈值' })
            Column() {
              SettingsLinkRow({
                title: '质量档位',
                valueText: HomeFilterEngine.tierLabel(this.filter.presetTier),
                onTap: () => { this.openSheet('tier'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '最少播放数',
                valueText: findOpt(MIN_VIEW_OPTS, String(this.filter.minViews)),
                onTap: () => { this.openSheet('minViews'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '赞率下限',
                valueText: findOpt(LIKE_RATE_OPTS, String(this.filter.minLikeRatePct)),
                onTap: () => { this.openSheet('likeRate'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '最短时长',
                valueText: findOpt(MIN_DUR_OPTS, String(this.filter.minDurationSec)),
                onTap: () => { this.openSheet('minDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '最长时长',
                valueText: findOpt(MAX_DUR_OPTS, String(this.filter.maxDurationSec)),
                onTap: () => { this.openSheet('maxDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '发布时间窗',
                valueText: findOpt(PUB_AGE_OPTS, String(this.filter.maxPubAgeDays)),
                onTap: () => { this.openSheet('pubAge'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

              SettingsGroupTitle({ label: '全局生效范围' })
            Column() {
              SettingsToggleRow({
                title: '应用到热门频道',
                subtitle: '综合热门、每周必看、入站必刷均生效',
                isOn: this.filter.applyToHot,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToHot = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '应用到排行榜',
                isOn: this.filter.applyToRank,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRank = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '应用到播放页相关推荐',
                isOn: this.filter.applyToRelated,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRelated = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '应用到搜索结果',
                subtitle: '搜索视频时自动屏蔽命中标题关键词/正则与充电专属视频',
                isOn: this.filter.applyToSearch,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToSearch = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '屏蔽充电专属视频',
                subtitle: '自动隐藏标记为充电专属的付费视频',
                isOn: this.filter.blockChargeOnly,
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.blockChargeOnly = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '豁免已关注 UP 主',
                subtitle: '已关注的 UP 主免受关键词、播放量与赞率过滤',
                isOn: this.filter.exemptFollowedUps,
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
            .clip(true)

            SettingsGroupTitle({ label: 'UP 名单' })
            Column() {
              SettingsLinkRow({
                title: '屏蔽 UP',
                valueText: this.filter.blockedUps.length > 0 ? (this.filter.blockedUps.length + ' 项') : '',
                onTap: () => { this.openSheet('blockedUps'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '共享 UP 白名单',
                subtitle: '白名单 UP 在全站免受关键词与质量阈值过滤',
                valueText: this.filter.whitelistUps.length > 0 ? (this.filter.whitelistUps.length + ' 项') : '',
                onTap: () => { this.openSheet('whitelistUps'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '仅看 UP',
                valueText: this.filter.onlyUps.length > 0 ? (this.filter.onlyUps.length + ' 项') : '',
                onTap: () => { this.openSheet('onlyUps'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '标题与分区' })
            Column() {
              SettingsLinkRow({
                title: '屏蔽标题关键词',
                valueText: this.filter.blockedKeywords.length > 0 ? (this.filter.blockedKeywords.length + ' 项') : '',
                onTap: () => { this.openSheet('blockedKws'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '仅看标题关键词',
                valueText: this.filter.onlyKeywords.length > 0 ? (this.filter.onlyKeywords.length + ' 项') : '',
                onTap: () => { this.openSheet('onlyKws'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '屏蔽分区',
                valueText: this.filter.blockedZones.length > 0 ? (this.filter.blockedZones.length + ' 项') : '',
                onTap: () => { this.openSheet('blockedZones'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '仅看分区',
                valueText: this.filter.onlyZones.length > 0 ? (this.filter.onlyZones.length + ' 项') : '',
                onTap: () => { this.openSheet('onlyZones'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '已隐藏不感兴趣内容',
                subtitle: '清空后已隐藏视频将重新允许推荐',
                valueText: this.dislikedCount > 0 ? (this.dislikedCount + ' 条 · 清空') : '0 条',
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
            .clip(true)

            SettingsGroupTitle({ label: '筛选方案' })
            Column() {
              SettingsLinkRow({
                title: '启用方案',
                valueText: this.activeProfileLabel(),
                onTap: () => { this.openSheet('pickProfile'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '新建方案',
                onTap: () => { this.openSheet('newProfile'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.filterSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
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

const REPLY_LEVEL_OPTS: PickOption[] = [
  { id: '0', label: '不限（LV0+）', desc: '不过滤低等级评论账号' },
  { id: '1', label: 'LV1 及以上', desc: '过滤 LV0 未激活账号评论' },
  { id: '2', label: 'LV2 及以上', desc: '过滤 LV0-LV1 小号评论' },
  { id: '3', label: 'LV3 及以上', desc: '过滤 LV0-LV2 低等级评论' },
  { id: '4', label: 'LV4 及以上', desc: '仅展示 LV4+ 活跃用户评论' },
  { id: '5', label: 'LV5 及以上', desc: '仅展示 LV5-LV6 资深用户评论' },
  { id: '6', label: '仅 LV6 硬核', desc: '仅展示 LV6 用户评论' }
];

const SUB_REPLY_SORT_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认', desc: '使用 B 站默认楼中楼排序' },
  { id: '3', label: '按热度优先', desc: '优先展示高赞回复' },
  { id: '2', label: '按时间最新', desc: '按发布时间倒序排列' }
];

const COMMENT_SORT_OPTS: PickOption[] = [
  { id: '3', label: '按热度排序', desc: '默认优先展示高赞与热门讨论（推荐）' },
  { id: '2', label: '按时间排序', desc: '默认按最新发布时间倒序查看评论' }
];

const COMMENT_FOLD_OPTS: PickOption[] = [
  { id: '0', label: '不折叠', desc: '长评论始终完整展开显示' },
  { id: '4', label: '4 行折叠', desc: '超过 4 行显示「展开全文」' },
  { id: '6', label: '6 行折叠（默认）', desc: '超过 6 行显示「展开全文」，防超长评论卡屏' },
  { id: '8', label: '8 行折叠', desc: '超过 8 行显示「展开全文」' },
  { id: '10', label: '10 行折叠', desc: '超过 10 行显示「展开全文」' }
];

const AI_COMMENT_MODE_OPTS: PickOption[] = [
  { id: 'fold', label: '折叠疑似（推荐）', desc: '将疑似大肥鱼 / AI 评论折叠为单行灰条，展开后附带「疑似AI」标签' },
  { id: 'tag', label: '仅标 AI 标签', desc: '不折叠也不隐藏，在疑似 AI 评论作者旁展示「疑似AI」辨识标签' },
  { id: 'hide', label: '直接隐藏', desc: '命中阈值后直接过滤不显示（UP主/置顶/白名单自动豁免）' },
  { id: 'off', label: '关闭', desc: '关闭大肥鱼 / AI 评论识别与过滤' }
];

const AI_COMMENT_THRESHOLD_OPTS: PickOption[] = [
  { id: '68', label: '宽松（68 分）', desc: '仅拦截明显大肥鱼/自曝 AI 评论，极低误伤' },
  { id: '55', label: '均衡（55 分·默认）', desc: '兼顾识别率与真人防误伤，推荐默认档位' },
  { id: '42', label: '严格（42 分）', desc: '更积极拦截疑似 AI 总结腔与低等级刷评' }
];

const AI_EFFORT_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（默认）', desc: '不强制指定推理档位，由模型服务端自动决定' },
  { id: 'low', label: '快速（Low）', desc: '低思考开销，响应最快、节省 Token' },
  { id: 'medium', label: '均衡（Medium）', desc: '兼顾总结质量与推理速度' },
  { id: 'high', label: '深度（High）', desc: '启用高深度推理（适用于 o1/R1/推理模型）' }
];

/**
 * 动态评论二级页（全面对齐 PiliNara dynamics_setting + reply_setting）：
 * - 动态：UP 列表开关 / 屏蔽带货动态 / 屏蔽充电专属动态 / 隐藏视频投稿动态 / 动态关键词与正则屏蔽；
 * - 评论：屏蔽带货评论 / 最低等级过滤(0-6) / 评论关键词与正则屏蔽 / UP 主本人与点赞回复豁免 / 楼中楼默认排序。
 */
@Component
export struct SettingsDynCommentPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetOpen: boolean = false;
  @State private sheetKind: string = ''; // 'dynKws' | 'replyKws' | 'minLevel' | 'subSort'
  @State private kwDraft: string = '';

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.kwDraft = '';
    this.sheetOpen = true;
  }

  private activeKwList(): string[] {
    return this.sheetKind === 'dynKws' ? this.cfg.dynBlockedKeywords : this.cfg.replyBlockedKeywords;
  }

  private addKw(): void {
    const val: string = this.kwDraft.trim();
    if (val === '') {
      return;
    }
    this.save((c: AppSettings) => {
      if (this.sheetKind === 'dynKws') {
        if (c.dynBlockedKeywords.indexOf(val) < 0) {
          c.dynBlockedKeywords = c.dynBlockedKeywords.concat([val]);
        }
      } else {
        if (c.replyBlockedKeywords.indexOf(val) < 0) {
          c.replyBlockedKeywords = c.replyBlockedKeywords.concat([val]);
        }
      }
    });
    this.kwDraft = '';
    Haptics.tick();
  }

  private removeKwAt(idx: number): void {
    this.save((c: AppSettings) => {
      if (this.sheetKind === 'dynKws') {
        const next: string[] = c.dynBlockedKeywords.slice();
        next.splice(idx, 1);
        c.dynBlockedKeywords = next;
      } else {
        const next: string[] = c.replyBlockedKeywords.slice();
        next.splice(idx, 1);
        c.replyBlockedKeywords = next;
      }
    });
    Haptics.soft();
  }

  @Builder
  dynCommentSheet() {
    if (this.sheetKind === 'aiMode') {
      OptionSheetContent({
        title: '大肥鱼 / AI 评论净化',
        options: AI_COMMENT_MODE_OPTS,
        selectedId: this.cfg.aiCommentFilterMode,
        onPick: (id: string) => {
          const mode: string = (id === 'off' || id === 'hide' || id === 'tag') ? id : 'fold';
          this.save((c: AppSettings) => { c.aiCommentFilterMode = mode; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'aiThreshold') {
      OptionSheetContent({
        title: 'AI 识别灵敏度',
        options: AI_COMMENT_THRESHOLD_OPTS,
        selectedId: String(this.cfg.aiCommentThreshold),
        onPick: (id: string) => {
          const th: number = Number(id);
          this.save((c: AppSettings) => {
            c.aiCommentThreshold = Number.isFinite(th) && th >= 20 && th <= 95 ? Math.round(th) : 55;
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'minLevel') {
      OptionSheetContent({
        title: '评论用户最低等级',
        options: REPLY_LEVEL_OPTS,
        selectedId: String(this.cfg.replyMinLevel),
        onPick: (id: string) => {
          const lv: number = Number(id);
          this.save((c: AppSettings) => { c.replyMinLevel = Number.isFinite(lv) ? lv : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cmtSort') {
      OptionSheetContent({
        title: '评论区默认排序',
        options: COMMENT_SORT_OPTS,
        selectedId: String(this.cfg.defaultCommentSort),
        onPick: (id: string) => {
          const m: number = Number(id);
          this.save((c: AppSettings) => { c.defaultCommentSort = m === 2 ? 2 : 3; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'foldLines') {
      OptionSheetContent({
        title: '评论默认折叠行数',
        options: COMMENT_FOLD_OPTS,
        selectedId: String(this.cfg.commentFoldLines),
        onPick: (id: string) => {
          const n: number = Number(id);
          this.save((c: AppSettings) => { c.commentFoldLines = Number.isFinite(n) && n >= 0 ? n : 6; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subSort') {
      OptionSheetContent({
        title: '楼中楼默认排序',
        options: SUB_REPLY_SORT_OPTS,
        selectedId: String(this.cfg.subReplySortMode),
        onPick: (id: string) => {
          const m: number = Number(id);
          this.save((c: AppSettings) => { c.subReplySortMode = Number.isFinite(m) ? m : 0; });
          this.sheetOpen = false;
        }
      })
    } else {
      Column({ space: 12 }) {
        Text(this.sheetKind === 'dynKws' ? '动态屏蔽词（支持 /正则/）' : '评论屏蔽词（支持 /正则/）')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.kwDraft, placeholder: '输入关键词或 /正则表达式/...' })
            .layoutWeight(1)
            .height(40)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => { this.kwDraft = v; })
            .onSubmit(() => { this.addKw(); })

          Text('添加')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => { this.addKw(); })
        }
        .width('100%')

        if (this.activeKwList().length === 0) {
          Text('暂无屏蔽规则，可输入普通关键词或 /广告|推广/i 格式的正则表达式')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .padding({ top: 10, bottom: 10 })
        } else {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.activeKwList(), (t: string, idx: number) => {
              Row({ space: 6 }) {
                Text(t).fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
              }
              .padding({ left: 11, right: 9, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .margin({ right: 8, bottom: 8 })
              .onClick(() => { this.removeKwAt(idx); })
            }, (t: string, idx: number) => this.sheetKind + '_' + t + '_' + idx)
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
      title: '动态与评论过滤',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({ label: '动态流过滤' })
              Column() {
                SettingsToggleRow({
                  title: '显示 UP 列表',
                  subtitle: '在动态页顶部显示直播、全部动态与关注的 UP 列表',
                  isOn: this.cfg.dynShowUpBar,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.dynShowUpBar = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽带货动态',
                  subtitle: '隐藏附带商品卡片的动态（含转发的原动态）',
                  isOn: this.cfg.blockGoodsDyn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockGoodsDyn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽充电专属动态',
                  subtitle: '隐藏仅充电/包月专属可见的动态与视频动态',
                  isOn: this.cfg.blockChargeDyn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockChargeDyn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '隐藏动态中的视频投稿',
                  subtitle: '在「全部」动态流中仅看图文/转发/专栏，屏蔽视频投稿动态',
                  isOn: this.cfg.blockDynVideo,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockDynVideo = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '动态屏蔽关键词 / 正则',
                  valueText: this.cfg.dynBlockedKeywords.length > 0 ? (this.cfg.dynBlockedKeywords.length + ' 条') : '',
                  onTap: () => { this.openSheet('dynKws'); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              SettingsGroupTitle({ label: '评论区显示与交互' })
              Column() {
                SettingsLinkRow({
                  title: '评论区默认排序',
                  valueText: findOpt(COMMENT_SORT_OPTS, String(this.cfg.defaultCommentSort)),
                  onTap: () => { this.openSheet('cmtSort'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '楼中楼默认排序',
                  valueText: findOpt(SUB_REPLY_SORT_OPTS, String(this.cfg.subReplySortMode)),
                  onTap: () => { this.openSheet('subSort'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '评论默认折叠行数',
                  subtitle: '长评论超过指定行数自动折叠，可点击展开全文',
                  valueText: findOpt(COMMENT_FOLD_OPTS, String(this.cfg.commentFoldLines)),
                  onTap: () => { this.openSheet('foldLines'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '楼中楼显示楼主原消息',
                  subtitle: '关闭后点开回复列表不再重复展示顶部楼主原评论（推荐）',
                  isOn: this.cfg.subReplyShowRoot,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.subReplyShowRoot = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '点赞与点踩按钮互换位置',
                  subtitle: '将点踩按钮放在点赞左侧，适配不同单手习惯',
                  isOn: this.cfg.swapCommentLikeDislike,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.swapCommentLikeDislike = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '评论回车键直接发送',
                  subtitle: '关闭时软键盘回车键插入换行（推荐）；开启后按回车键直接发送评论与回复',
                  isOn: this.cfg.commentEnterToSend,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.commentEnterToSend = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '隐藏视频评论区',
                  subtitle: '开启后播放页自动隐藏评论入口，专注看视频',
                  isOn: this.cfg.hideVideoComments,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hideVideoComments = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '隐藏番剧评论区',
                  subtitle: '开启后番剧/影视播放页不展示评论区',
                  isOn: this.cfg.hideBangumiComments,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hideBangumiComments = v; }); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              SettingsGroupTitle({ label: '评论区过滤与豁免' })
              Column() {
                SettingsLinkRow({
                  title: '打击大肥鱼 Pro（筛选系统选择）',
                  subtitle: '可选智能评分 / 大肥鱼规则 Pro（小杯·标准·杀戮·只屏蔽@）/ 双引擎',
                  valueText: DafeiyuRuleEngine.shortStatusLabel(this.cfg),
                  onTap: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '大肥鱼 / AI 评论净化',
                  subtitle: '离线多维识别 AI 拟态/水军评论，默认折叠为灰条防误伤',
                  valueText: findOpt(AI_COMMENT_MODE_OPTS, this.cfg.aiCommentFilterMode),
                  onTap: () => { this.openSheet('aiMode'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '命中评论完全隐藏不显示',
                  subtitle: '开启后被命中的评论直接完全隐藏不渲染；关闭时保留折叠灰条',
                  isOn: this.cfg.aiCommentFilterMode === 'hide',
                  onChanged: (v: boolean) => {
                    const cur: string = this.cfg.aiCommentFilterMode;
                    if (v && cur !== 'hide') {
                      this.save((c: AppSettings) => { c.aiCommentFilterMode = 'hide'; });
                      Toast.ok('已开启：命中评论完全隐藏不显示');
                    } else if (!v && cur === 'hide') {
                      this.save((c: AppSettings) => { c.aiCommentFilterMode = 'fold'; });
                      Toast.ok('已切换为折叠灰条显示');
                    }
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: 'AI 识别灵敏度',
                  subtitle: '宽松 68 / 均衡 55 / 严格 42，调节离线评分阈值',
                  valueText: findOpt(AI_COMMENT_THRESHOLD_OPTS, String(this.cfg.aiCommentThreshold)),
                  disabled: this.cfg.aiCommentFilterMode === 'off' || !DafeiyuRuleEngine.usesSmartEngine(this.cfg.aiCommentEngine),
                  onTap: () => { this.openSheet('aiThreshold'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '灰区头像鲸鱼蓝检测',
                  subtitle: '仅对灰区疑似评论后台轻量采样头像蓝色占比，首屏零阻塞',
                  isOn: this.cfg.aiCommentAvatarScan,
                  disabled: this.cfg.aiCommentFilterMode === 'off' || !DafeiyuRuleEngine.usesSmartEngine(this.cfg.aiCommentEngine),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiCommentAvatarScan = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽带货评论',
                  subtitle: '隐藏评论区商品推广评论（含楼中楼）',
                  isOn: this.cfg.blockGoodsComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockGoodsComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽纯 @ 人的水评',
                  subtitle: '隐藏只包含 @好友 而无实质内容的评论',
                  isOn: this.cfg.blockAtOnlyComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockAtOnlyComment = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '评论用户最低等级',
                  subtitle: '过滤低等级小号与水军评论（含楼中楼）',
                  valueText: findOpt(REPLY_LEVEL_OPTS, String(this.cfg.replyMinLevel)),
                  onTap: () => { this.openSheet('minLevel'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '评论屏蔽关键词 / 正则',
                  valueText: this.cfg.replyBlockedKeywords.length > 0 ? (this.cfg.replyBlockedKeywords.length + ' 条') : '',
                  onTap: () => { this.openSheet('replyKws'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '保留 UP 主置顶评论',
                  subtitle: '置顶评论免受关键词与低等级过滤',
                  isOn: this.cfg.exemptTopComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptTopComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '豁免 UP 主本人评论',
                  isOn: this.cfg.exemptUpOwnerComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpOwnerComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '豁免 UP 主点赞的评论',
                  isOn: this.cfg.exemptUpLikedComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpLikedComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '豁免 UP 主回复的评论',
                  isOn: this.cfg.exemptUpRepliedComment,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpRepliedComment = v; }); }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              Text('所有过滤规则均支持普通子串与 /正则表达式/i 匹配，在下次加载或下拉刷新时生效，共享 UP 白名单自动豁免。')
                .fontSize(12)
                .fontColor(Tokens.dim2)
                .lineHeight(18)
                .width('100%')
                .padding({ left: 6, right: 6, top: 2 })

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.dynCommentSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.sheetOpen = false;
          }))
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
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * AI 总结二级页：总开关 + 5 大模型服务商预设 + 接口地址/模型/API Key 显隐 + 实测连通 + 一键清除。
 */
@Component
export struct SettingsAiSummaryPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showKey: boolean = false;
  @State private testing: boolean = false;
  @State private testFeedback: string = '';
  @State private effortSheetOpen: boolean = false;
  @State private promptDraft: string = '';

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private isAiPanelTabVisible(): boolean {
    const tabs: string[] = this.cfg.infoPanelTabs;
    return tabs.length === 0 || tabs.indexOf('ai') >= 0;
  }

  private ensureAiPanelTabVisible(c: AppSettings): boolean {
    if (c.infoPanelTabs.length > 0 && c.infoPanelTabs.indexOf('ai') < 0) {
      c.infoPanelTabs = c.infoPanelTabs.concat(['ai']);
      return true;
    }
    return false;
  }

  private setAiPanelTabVisible(show: boolean): void {
    const curTabs: string[] = this.cfg.infoPanelTabs.length > 0
      ? this.cfg.infoPanelTabs.slice()
      : ['comments', 'ai'];
    const idx: number = curTabs.indexOf('ai');
    if (show) {
      if (idx >= 0 && this.cfg.infoPanelTabs.length > 0) {
        return;
      }
      if (idx < 0) {
        curTabs.push('ai');
      }
      this.save((c: AppSettings) => { c.infoPanelTabs = curTabs; });
      Toast.ok('已恢复播放页顶栏「AI 总结」标签');
    } else {
      if (idx < 0) {
        return;
      }
      if (curTabs.length <= 1) {
        Toast.info('至少保留一个信息面板标签页');
        this.cfg = PrefsStore.settings();
        return;
      }
      curTabs.splice(idx, 1);
      this.save((c: AppSettings) => { c.infoPanelTabs = curTabs; });
      Toast.info('已隐藏顶栏标签，仍可在播放页「更多」进入 AI 总结');
    }
  }

  private addPromptPreset(): void {
    const val: string = this.promptDraft.trim();
    if (val === '') {
      return;
    }
    this.save((c: AppSettings) => {
      if (c.aiPromptPresets.indexOf(val) < 0) {
        c.aiPromptPresets = c.aiPromptPresets.concat([val]);
      }
    });
    this.promptDraft = '';
    Haptics.tick();
  }

  private removePromptPreset(idx: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.aiPromptPresets.slice();
      next.splice(idx, 1);
      c.aiPromptPresets = next;
    });
    Haptics.soft();
  }

  private resetPromptPresets(): void {
    const defList: string[] = defaultAppSettings().aiPromptPresets.slice();
    this.save((c: AppSettings) => {
      c.aiPromptPresets = defList;
    });
    Haptics.success();
    Toast.ok('已恢复默认追问预设');
  }

  @Builder
  effortSheet() {
    OptionSheetContent({
      title: 'AI 思考深度（reasoning_effort）',
      options: AI_EFFORT_OPTS,
      selectedId: this.cfg.aiThinkingEffort,
      onPick: (id: string) => {
        this.save((c: AppSettings) => { c.aiThinkingEffort = id; });
        this.effortSheetOpen = false;
      }
    })
  }

  private selectProvider(p: AiProviderPreset): void {
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.aiProvider = p.id;
      if (p.baseUrl !== '') {
        c.aiBaseUrl = p.baseUrl;
      }
      if (p.defaultModel !== '') {
        c.aiModel = p.defaultModel;
      }
    });
  }

  private async runTest(): Promise<void> {
    if (this.testing) {
      return;
    }
    this.testing = true;
    this.testFeedback = '正在测试接口连通性...';
    const res: AiTestResult = await AiClientApi.testChatConnection(this.cfg.aiBaseUrl, this.cfg.aiModel, this.cfg.aiApiKey);
    this.testing = false;
    if (res.ok) {
      let restoredTab: boolean = false;
      if (this.cfg.aiSummaryOn && !this.isAiPanelTabVisible()) {
        this.save((c: AppSettings) => {
          restoredTab = this.ensureAiPanelTabVisible(c);
        });
      }
      const msg: string = restoredTab ? (res.message + ' · 已恢复播放页「AI 总结」标签') : res.message;
      this.testFeedback = msg;
      Haptics.success();
      Toast.ok(msg);
    } else {
      this.testFeedback = res.message;
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: 'AI 总结',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          SettingsGroupTitle({ label: '总开关' })
            Column() {
              SettingsToggleRow({
                title: '启用 AI 总结',
                subtitle: '开启后可在视频页顶栏「AI 总结」或播放页「更多」工具箱查看总结与字幕问答；关闭后不再读取字幕或调用模型',
                isOn: this.cfg.aiSummaryOn,
                onChanged: (v: boolean) => {
                  let restoredTab: boolean = false;
                  this.save((c: AppSettings) => {
                    c.aiSummaryOn = v;
                    if (v) {
                      restoredTab = this.ensureAiPanelTabVisible(c);
                    }
                  });
                  if (v && restoredTab) {
                    Toast.ok('已启用 AI 总结，并恢复播放页顶栏「AI 总结」标签');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '播放页顶栏显示「AI 总结」标签',
                subtitle: this.isAiPanelTabVisible()
                  ? '已在视频信息栏展示「AI 总结」页签；隐藏后仍可在播放器「更多」工具箱一键直达'
                  : '当前顶栏标签已在播放设置中隐藏，打开即可立即恢复显示（也可在播放器「更多」进入）',
                isOn: this.isAiPanelTabVisible(),
                disabled: !this.cfg.aiSummaryOn,
                onChanged: (v: boolean) => {
                  this.setAiPanelTabVisible(v);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '进入页签自动生成',
                subtitle: '默认关闭，需手动点击「生成总结」才发起请求，避免进入即消耗 Token',
                isOn: this.cfg.aiAutoGenerate,
                disabled: !this.cfg.aiSummaryOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiAutoGenerate = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '优先使用 B 站官方总结',
                subtitle: '有 B 站官方 AI 总结时免费直取，无官方总结时再调用自定义模型 API',
                isOn: this.cfg.aiPreferOfficial,
                disabled: !this.cfg.aiSummaryOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiPreferOfficial = v; }); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '模型服务' })
            Column() {
              ForEach(AI_PROVIDER_PRESETS, (p: AiProviderPreset, idx: number) => {
                if (idx > 0) {
                  SettingsDivider()
                }
                Row() {
                  Text(p.name)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(this.cfg.aiProvider === p.id ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.cfg.aiProvider === p.id ? Tokens.accent : Tokens.fg)
                    .layoutWeight(1)
                  if (this.cfg.aiProvider === p.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(16)
                      .fontColor([Tokens.accent])
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 13, bottom: 13 })
                .onClick(() => { this.selectProvider(p); })
              }, (p: AiProviderPreset) => p.id + '_' + (this.cfg.aiProvider === p.id ? '1' : '0'))
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Text('选择服务商后会自动填入接口地址与默认模型；接口需兼容 OpenAI Chat Completions。开启「优先使用 B 站官方总结」时，仅在视频无官方总结时才调用 API；未填写 API Key 也可免费读取 B 站官方 AI 总结。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(17)
              .width('100%')
              .padding({ left: 6, right: 6 })

            SettingsGroupTitle({ label: '接口与密钥' })
            Column() {
              Row({ space: 10 }) {
                Text('接口地址')
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .width(74)
                TextInput({ text: this.cfg.aiBaseUrl, placeholder: 'https://api.deepseek.com' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.aiBaseUrl = v; }); })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()

              Row({ space: 10 }) {
                Text('模型')
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .width(74)
                TextInput({ text: this.cfg.aiModel, placeholder: 'deepseek-chat / qwen-flash' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.aiModel = v; }); })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()

              Row({ space: 8 }) {
                Text('API Key')
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .width(74)
                TextInput({ text: this.cfg.aiApiKey, placeholder: 'sk-...' })
                  .layoutWeight(1)
                  .height(38)
                  .type(this.showKey ? InputType.Normal : InputType.Password)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.aiApiKey = v; }); })
                Text(this.showKey ? '隐藏' : '显示')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.accent)
                  .padding({ left: 4, right: 2 })
                  .onClick(() => {
                    Haptics.tap();
                    this.showKey = !this.showKey;
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()

              SettingsLinkRow({
                title: this.testing ? '正在测试连接...' : '测试接口连通性',
                valueText: this.testFeedback,
                onTap: () => { void this.runTest(); }
              })

              SettingsDivider()

              SettingsLinkRow({
                title: '清除接口与密钥',
                danger: true,
                onTap: () => {
                  this.save((c: AppSettings) => {
                    c.aiApiKey = '';
                    c.aiBaseUrl = '';
                    c.aiModel = '';
                  });
                  this.testFeedback = '';
                  Toast.ok('已清除本机保存的接口与密钥');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '推理与快捷追问预设' })
            Column() {
              SettingsLinkRow({
                title: 'AI 思考深度',
                subtitle: '支持 OpenAI reasoning_effort 的推理模型可调节思考深度',
                valueText: findOpt(AI_EFFORT_OPTS, this.cfg.aiThinkingEffort),
                onTap: () => { this.effortSheetOpen = true; }
              })
              SettingsDivider()
              Column({ space: 10 }) {
                Row() {
                  Text('快捷追问 Prompt 预设（视频页 AI 对话栏一键发送）')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.dim)
                    .layoutWeight(1)
                  Text('恢复默认')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                    .onClick(() => { this.resetPromptPresets(); })
                }
                .width('100%')

                Row({ space: 8 }) {
                  TextInput({ text: this.promptDraft, placeholder: '新增一条快捷追问指令...' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rPill)
                    .padding({ left: 12, right: 12 })
                    .onChange((v: string) => { this.promptDraft = v; })
                    .onSubmit(() => { this.addPromptPreset(); })
                  Text('添加')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .onClick(() => { this.addPromptPreset(); })
                }
                .width('100%')

                if (this.cfg.aiPromptPresets.length === 0) {
                  Text('暂无预设，可添加自定义追问或点击右上角恢复默认')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                } else {
                  Column({ space: 6 }) {
                    ForEach(this.cfg.aiPromptPresets, (pt: string, idx: number) => {
                      Row({ space: 8 }) {
                        Text(pt)
                          .fontSize(Tokens.fsFoot)
                          .fontColor(Tokens.fg)
                          .layoutWeight(1)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        SymbolGlyph($r('sys.symbol.xmark'))
                          .fontSize(12)
                          .fontColor([Tokens.dim2])
                          .padding(6)
                          .onClick(() => { this.removePromptPreset(idx); })
                      }
                      .width('100%')
                      .padding({ left: 12, right: 8, top: 7, bottom: 7 })
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(Tokens.surface2)
                    }, (pt: string, idx: number) => 'aip_' + idx + '_' + pt)
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 14 })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.effortSheetOpen, this.effortSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.effortSheetOpen = false;
      }))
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

/**
 * 转写模型二级页：无官方字幕视频的语音转文字模型配置。
 */
@Component
export struct SettingsAsrPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showKey: boolean = false;

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '转写模型',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          SettingsGroupTitle({ label: '语音转写兜底' })
            Column() {
              SettingsToggleRow({
                title: '启用无字幕语音转写',
                subtitle: '当视频没有官方 CC/AI 字幕时，调用转写模型识别语音后交给 AI 总结',
                isOn: this.cfg.asrEnabled,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.asrEnabled = v; }); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '转写服务商' })
            Column() {
              ForEach(ASR_PROVIDER_PRESETS, (p: AiProviderPreset, idx: number) => {
                if (idx > 0) {
                  SettingsDivider()
                }
                Row() {
                  Column({ space: 2 }) {
                    Text(p.name)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.cfg.asrProvider === p.id ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.cfg.asrProvider === p.id ? Tokens.accent : Tokens.fg)
                    Text(p.hint)
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.cfg.asrProvider === p.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(16)
                      .fontColor([Tokens.accent])
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .onClick(() => {
                  Haptics.tick();
                  this.save((c: AppSettings) => {
                    c.asrProvider = p.id;
                    if (p.baseUrl !== '') {
                      c.asrBaseUrl = p.baseUrl;
                    }
                    if (p.defaultModel !== '') {
                      c.asrModel = p.defaultModel;
                    }
                  });
                })
              }, (p: AiProviderPreset) => p.id + '_' + (this.cfg.asrProvider === p.id ? '1' : '0'))
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '转写接口与密钥' })
            Column() {
              Row({ space: 10 }) {
                Text('接口地址').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                TextInput({ text: this.cfg.asrBaseUrl, placeholder: 'https://api.siliconflow.cn/v1' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.asrBaseUrl = v; }); })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()

              Row({ space: 10 }) {
                Text('模型').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                TextInput({ text: this.cfg.asrModel, placeholder: 'FunAudioLLM/SenseVoiceSmall' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.asrModel = v; }); })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })

              SettingsDivider()

              Row({ space: 8 }) {
                Text('API Key').fontSize(Tokens.fsBody).fontColor(Tokens.fg).width(74)
                TextInput({ text: this.cfg.asrApiKey, placeholder: 'sk-...' })
                  .layoutWeight(1)
                  .height(38)
                  .type(this.showKey ? InputType.Normal : InputType.Password)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.save((c: AppSettings) => { c.asrApiKey = v; }); })
                Text(this.showKey ? '隐藏' : '显示')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.accent)
                  .onClick(() => { this.showKey = !this.showKey; })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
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

interface RemarkItemView {
  mid: string;
  remark: string;
}

/**
 * 黑白名单与 UP 备注管理二级页（对齐 PiliNara）：
 * 集中管理本地无限屏蔽 UP 黑名单、共享 UP 白名单、UP 本地备注（含全局替换昵称开关）与标题屏蔽词/正则。
 */
@Component
export struct SettingsBlacklistPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private blockedMids: number[] = [];
  @State private blockedUps: BlockedUpEntry[] = [];
  @State private whitelistUps: BlockedUpEntry[] = [];
  @State private remarkItems: RemarkItemView[] = [];
  @State private remarkReplaceName: boolean = false;
  @State private blockedKws: string[] = [];
  @State private kwDraft: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    const cfg: AppSettings = PrefsStore.settings();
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
      Scroll() {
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
            .border(Mat.cardBorder(this.hdsOn))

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
            .border(Mat.cardBorder(this.hdsOn))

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
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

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
            .border(Mat.cardBorder(this.hdsOn))

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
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
