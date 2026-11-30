import { HdsNavDestination } from '@kit.UIDesignKit';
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
import { COMMON_BILI_ZONES, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile,
  PrefsStore,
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

  @State private filter: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private tagDraft: string = '';
  @State private profileNameDraft: string = '';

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
      return '屏蔽 UP';
    }
    if (this.sheetKind === 'onlyUps') {
      return '仅看 UP';
    }
    if (this.sheetKind === 'blockedKws') {
      return '屏蔽标题关键词';
    }
    if (this.sheetKind === 'onlyKws') {
      return '仅看标题关键词';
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

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '首页筛选',
          topInset: this.topInset,
          onBack: () => { this.stack.pop(); }
        })

        Scroll() {
          Column({ space: 10 }) {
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

            SettingsGroupTitle({ label: 'UP 名单' })
            Column() {
              SettingsLinkRow({
                title: '屏蔽 UP',
                valueText: this.filter.blockedUps.length > 0 ? (this.filter.blockedUps.length + ' 项') : '',
                onTap: () => { this.openSheet('blockedUps'); }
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
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.filterSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 动态评论二级页：显示 UP 列表 / 屏蔽带货动态 / 屏蔽带货评论。
 */
@Component
export struct SettingsDynCommentPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '动态评论',
          topInset: this.topInset,
          onBack: () => { this.stack.pop(); }
        })

        Scroll() {
          Column({ space: 10 }) {
            SettingsGroupTitle({ label: '动态评论' })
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
                title: '屏蔽带货评论',
                subtitle: '隐藏评论区商品推广评论（含楼中楼）',
                isOn: this.cfg.blockGoodsComment,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockGoodsComment = v; }); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Text('开关在下次加载时生效，已打开的列表下拉刷新即可重新过滤；仅隐藏不展示，不影响数据本身。过滤规则与 PiliPlus 的「屏蔽带货动态 / 屏蔽带货评论」同源。')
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
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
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

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private showKey: boolean = false;
  @State private testing: boolean = false;
  @State private testFeedback: string = '';

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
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
    this.testFeedback = res.message;
    if (res.ok) {
      Haptics.success();
      Toast.ok(res.message);
    } else {
      Haptics.warn();
      Toast.err(res.message);
    }
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: 'AI 总结',
          topInset: this.topInset,
          onBack: () => { this.stack.pop(); }
        })

        Scroll() {
          Column({ space: 10 }) {
            SettingsGroupTitle({ label: '总开关' })
            Column() {
              SettingsToggleRow({
                title: '启用 AI 总结',
                subtitle: '关闭后视频页 AI 总结入口显示为已关闭，不再读取字幕或调用模型',
                isOn: this.cfg.aiSummaryOn,
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.aiSummaryOn = v; }); }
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

            Text('选择服务商后会自动填入接口地址与默认模型；接口需兼容 OpenAI Chat Completions。未填写 API Key 时仍可免费读取 B 站官方 AI 总结。')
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

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 2 })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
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

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '转写模型',
          topInset: this.topInset,
          onBack: () => { this.stack.pop(); }
        })

        Scroll() {
          Column({ space: 10 }) {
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
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 黑名单管理二级页：集中管理已屏蔽的 UP 主（UID/名称）与屏蔽关键词。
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
  @State private blockedKws: string[] = [];
  @State private kwDraft: string = '';

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.blockedMids = PrefsStore.loadBlockedMids();
    this.blockedUps = PrefsStore.settings().homeFilter.blockedUps.slice();
    const kws: string[] = PrefsStore.loadBlockedKeywords().slice();
    const fkws: string[] = PrefsStore.settings().homeFilter.blockedKeywords;
    for (let i = 0; i < fkws.length; i++) {
      if (kws.indexOf(fkws[i]) < 0) {
        kws.push(fkws[i]);
      }
    }
    this.blockedKws = kws;
  }

  private removeMid(mid: number): void {
    const next: number[] = [];
    for (let i = 0; i < this.blockedMids.length; i++) {
      if (this.blockedMids[i] !== mid) {
        next.push(this.blockedMids[i]);
      }
    }
    PrefsStore.saveBlockedKeywords(this.blockedKws);
    // 更新 legacy mids（通过重建设置过滤项同步）
    const cfg: AppSettings = PrefsStore.settings();
    const nextUps: BlockedUpEntry[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      if (cfg.homeFilter.blockedUps[i].mid !== mid) {
        nextUps.push(cfg.homeFilter.blockedUps[i]);
      }
    }
    cfg.homeFilter.blockedUps = nextUps;
    PrefsStore.saveSettings(cfg);
    PrefsStore.saveBlockedMids(next);
    this.reload();
    Toast.ok('已解除对该 UP 主的屏蔽');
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

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '黑名单管理',
          topInset: this.topInset,
          onBack: () => { this.stack.pop(); }
        })

        Scroll() {
          Column({ space: 12 }) {
            SettingsGroupTitle({ label: '已屏蔽的 UP 主' })
            Column({ space: 6 }) {
              if (this.blockedMids.length === 0 && this.blockedUps.length === 0) {
                Text('暂无屏蔽的 UP 主，可在首页卡片「⋯」菜单中一键屏蔽')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .padding(14)
              } else {
                ForEach(this.blockedMids, (mid: number) => {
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
                }, (mid: number) => 'mid_' + mid)

                ForEach(this.blockedUps, (u: BlockedUpEntry, idx: number) => {
                  Row() {
                    Text(u.name !== '' ? u.name : ('UID：' + u.mid))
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
                        const cfg: AppSettings = PrefsStore.settings();
                        cfg.homeFilter.blockedUps.splice(idx, 1);
                        PrefsStore.saveSettings(cfg);
                        this.reload();
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                }, (u: BlockedUpEntry, idx: number) => u.name + '_' + idx)
              }
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            SettingsGroupTitle({ label: '标题屏蔽关键词' })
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
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}
