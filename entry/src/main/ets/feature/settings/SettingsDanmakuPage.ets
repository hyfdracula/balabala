import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  OptionSheetContent,
  PickOption,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow
} from './SettingsWidgets';

const DM_AREA_OPTS: PickOption[] = [
  { id: '0.25', label: '1/4 屏', desc: '仅顶部少量区域显示，视野最干净' },
  { id: '0.5', label: '半屏（默认）', desc: '上半屏展示，兼顾互动与观感' },
  { id: '0.75', label: '3/4 屏', desc: '大部分区域展示弹幕' },
  { id: '1', label: '满屏', desc: '全屏铺满弹幕氛围' }
];

const HIGH_ENERGY_OPTS: PickOption[] = [
  { id: 'auto', label: '官方优先 + 本地高斯兜底（默认）', desc: '有官方高能曲线优先显示官方，缺失时按弹幕密度本地生成' },
  { id: 'official', label: '仅官方高能进度条', desc: '仅在 B 站下发官方看点曲线时展示' },
  { id: 'gaussian', label: '强制本地高斯密度曲线', desc: '始终根据已加载弹幕的时间分布生成高能波纹' },
  { id: 'off', label: '关闭高能进度条', desc: '隐藏进度条上方高能波纹' }
];

const SUB_PREF_OPTS: PickOption[] = [
  { id: 'zh', label: '优先中文（默认）', desc: '存在中文 CC / AI 字幕轨时优先自动挂载' },
  { id: 'first', label: '自动加载首轨', desc: '不限语言，自动挂载接口返回的首条字幕' },
  { id: 'manual', label: '仅手动开启', desc: '进入视频不自动拉取字幕，需在工具箱内手动选择' }
];

function optLabelOf(list: PickOption[], id: string): string {
  for (let i = 0; i < list.length; i++) {
    if (list[i].id === id) {
      return list[i].label;
    }
  }
  return list.length > 0 ? list[0].label : '';
}

/**
 * 弹幕与字幕设置二级页（全面对齐 PiliNara dm_settings + play_settings 字幕区）：
 * - 弹幕基础外观（开关 / 不透明度 / 字号缩放 / 行高倍率 / 滚动速度 / 显示区域 / 彩色与位置屏蔽）；
 * - 弹幕互动与 Pakku（点击弹幕操作条 / 小窗隐藏弹幕 / 合并重复弹幕 / 放大阈值与增长率 / 高能进度条来源）；
 * - 弹幕屏蔽词 / 正则管理与 JSON 批量导入导出、已点选屏蔽发送者管理；
 * - 双语字幕偏好与独立样式（主字幕字号 / 副字幕字号 / 副字幕不透明度 / 双语行距）。
 */
@Component
export struct SettingsDanmakuPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = ''; // 'area' | 'highEnergy' | 'subPref' | 'blockWords'
  @State private sheetOpen: boolean = false;
  @State private wordDraft: string = '';
  @State private jsonDraft: string = '';

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.wordDraft = '';
    this.jsonDraft = '';
    this.sheetOpen = true;
  }

  private addBlockWord(): void {
    const w: string = this.wordDraft.trim();
    if (w === '') {
      return;
    }
    if (this.cfg.danmakuBlockedWords.indexOf(w) < 0) {
      this.save((c: AppSettings) => {
        c.danmakuBlockedWords = c.danmakuBlockedWords.concat([w]);
      });
      Haptics.tick();
    }
    this.wordDraft = '';
  }

  private exportRulesJson(): void {
    const payload: Record<string, Object> = {
      'danmakuBlockedWords': this.cfg.danmakuBlockedWords,
      'danmakuBlockedHashes': this.cfg.danmakuBlockedHashes,
      'danmakuMergeDup': this.cfg.danmakuMergeDup,
      'danmakuMergeScaleOn': this.cfg.danmakuMergeScaleOn,
      'danmakuMergeThreshold': this.cfg.danmakuMergeThreshold,
      'danmakuMergeRate': this.cfg.danmakuMergeRate
    };
    if (Format.copyText(JSON.stringify(payload, null, 2))) {
      Haptics.success();
      Toast.ok('已复制弹幕屏蔽规则 JSON 到剪贴板');
    }
  }

  private importRulesJson(): void {
    const raw: string = this.jsonDraft.trim();
    if (raw === '') {
      Toast.info('请先粘贴弹幕规则 JSON');
      return;
    }
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>;
      const rawWords = parsed['danmakuBlockedWords'];
      const rawHashes = parsed['danmakuBlockedHashes'];
      let added: number = 0;
      this.save((c: AppSettings) => {
        if (Array.isArray(rawWords)) {
          const nextW: string[] = c.danmakuBlockedWords.slice();
          for (let i = 0; i < rawWords.length; i++) {
            const w: string = String(rawWords[i] ?? '').trim();
            if (w !== '' && nextW.indexOf(w) < 0) {
              nextW.push(w);
              added += 1;
            }
          }
          c.danmakuBlockedWords = nextW;
        }
        if (Array.isArray(rawHashes)) {
          const nextH: string[] = c.danmakuBlockedHashes.slice();
          for (let i = 0; i < rawHashes.length; i++) {
            const h: string = String(rawHashes[i] ?? '').trim();
            if (h !== '' && nextH.indexOf(h) < 0) {
              nextH.push(h);
              added += 1;
            }
          }
          c.danmakuBlockedHashes = nextH;
        }
      });
      this.jsonDraft = '';
      Haptics.success();
      Toast.ok('已导入 ' + added + ' 条弹幕规则');
    } catch (_e) {
      Haptics.warn();
      Toast.err('JSON 格式无效，请检查内容');
    }
  }

  @Builder
  dmSheet() {
    if (this.sheetKind === 'area') {
      OptionSheetContent({
        title: '弹幕显示区域',
        options: DM_AREA_OPTS,
        selectedId: String(this.cfg.danmakuArea),
        onPick: (id: string) => {
          const v: number = Number(id);
          this.save((c: AppSettings) => { c.danmakuArea = Number.isFinite(v) ? v : 0.5; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'highEnergy') {
      OptionSheetContent({
        title: '高能进度条来源',
        options: HIGH_ENERGY_OPTS,
        selectedId: this.cfg.danmakuHighEnergyMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.danmakuHighEnergyMode = id;
            c.danmakuGaussianCurve = id === 'auto' || id === 'gaussian';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subPref') {
      OptionSheetContent({
        title: '自动字幕选择偏好',
        options: SUB_PREF_OPTS,
        selectedId: this.cfg.subtitlePref,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.subtitlePref = id; });
          this.sheetOpen = false;
        }
      })
    } else {
      Column({ space: 12 }) {
        Row() {
          Text('弹幕屏蔽词 / 正则管理')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('导出 JSON')
            .fontSize(11.5)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => { this.exportRulesJson(); })
        }
        .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.wordDraft, placeholder: '普通关键词或 /正则/i ...' })
            .layoutWeight(1)
            .height(38)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => { this.wordDraft = v; })
            .onSubmit(() => { this.addBlockWord(); })
          Text('添加')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => { this.addBlockWord(); })
        }
        .width('100%')

        Row({ space: 8 }) {
          TextInput({ text: this.jsonDraft, placeholder: '粘贴弹幕规则 JSON 批量导入...' })
            .layoutWeight(1)
            .height(36)
            .fontSize(12)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => { this.jsonDraft = v; })
          Text('导入')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .padding({ left: 12, right: 12, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => { this.importRulesJson(); })
        }
        .width('100%')

        if (this.cfg.danmakuBlockedWords.length === 0) {
          Text('暂无弹幕屏蔽词；支持 /广告|剧透/i 格式的正则表达式')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .padding({ top: 6, bottom: 8 })
        } else {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.cfg.danmakuBlockedWords, (kw: string) => {
              Row({ space: 5 }) {
                Text(kw).fontSize(12).fontColor(Tokens.fg)
                SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
              }
              .padding({ left: 10, right: 8, top: 6, bottom: 6 })
              .margin({ right: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                Haptics.soft();
                this.save((c: AppSettings) => {
                  c.danmakuBlockedWords = c.danmakuBlockedWords.filter((w: string) => w !== kw);
                });
              })
            }, (kw: string) => kw)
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
      title: '弹幕与字幕',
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

            SettingsGroupTitle({ label: '弹幕显示与排版（对齐 PiliNara）' })
              Column() {
                SettingsToggleRow({
                  title: '默认开启弹幕',
                  subtitle: '进入视频与直播页默认展示弹幕画布',
                  isOn: this.cfg.danmakuOn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuOn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '启用点击弹幕互动',
                  subtitle: '点击屏幕上飘过的弹幕可一键复制、屏蔽词或屏蔽该发送者',
                  isOn: this.cfg.danmakuClickEnabled,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuClickEnabled = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '弹幕显示区域',
                  valueText: optLabelOf(DM_AREA_OPTS, String(this.cfg.danmakuArea)),
                  showArrow: false,
                  onTap: () => { this.openSheet('area'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '高能进度条',
                  subtitle: '选择官方高能曲线或本地高斯弹幕密度曲线',
                  valueText: optLabelOf(HIGH_ENERGY_OPTS, this.cfg.danmakuHighEnergyMode),
                  showArrow: false,
                  onTap: () => { this.openSheet('highEnergy'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '画中画小窗不加载弹幕',
                  subtitle: '开启小窗播放时自动隐藏弹幕，画面更干净',
                  isOn: this.cfg.pipHideDanmaku,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.pipHideDanmaku = v; }); }
                })
                SettingsDivider()

                // 不透明度 / 字号 / 行高 / 速度 滑条组
                Column({ space: 6 }) {
                  Row() {
                    Text('弹幕不透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(Math.round(this.cfg.danmakuOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: Math.round(this.cfg.danmakuOpacity * 100), min: 20, max: 100, step: 5 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuOpacity = v / 100; });
                    })

                  Row() {
                    Text('弹幕字号缩放').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(Math.round(this.cfg.danmakuFontScale * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: Math.round(this.cfg.danmakuFontScale * 100), min: 70, max: 150, step: 10 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuFontScale = v / 100; });
                    })

                  Row() {
                    Text('弹幕行高倍率').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuLineHeight.toFixed(1) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: Math.round(this.cfg.danmakuLineHeight * 10), min: 12, max: 22, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuLineHeight = v / 10; });
                    })

                  Row() {
                    Text('弹幕滚动速度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.danmakuSpeed.toFixed(1) + 'x').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: Math.round(this.cfg.danmakuSpeed * 10), min: 6, max: 18, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.danmakuSpeed = v / 10; });
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              SettingsGroupTitle({ label: 'Pakku 弹幕聚合与类型屏蔽' })
              Column() {
                SettingsToggleRow({
                  title: '合并重复弹幕（Pakku）',
                  subtitle: '自动合并相似刷屏弹幕并标注 ×N 计数',
                  isOn: this.cfg.danmakuMergeDup,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuMergeDup = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '合并后动态放大字号',
                  subtitle: '重复条数达到阈值时自动按比例增大弹幕字号',
                  isOn: this.cfg.danmakuMergeScaleOn,
                  disabled: !this.cfg.danmakuMergeDup,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuMergeScaleOn = v; }); }
                })
                if (this.cfg.danmakuMergeDup && this.cfg.danmakuMergeScaleOn) {
                  SettingsDivider()
                  Column({ space: 6 }) {
                    Row() {
                      Text('放大起效阈值').fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
                      Blank()
                      Text(this.cfg.danmakuMergeThreshold + ' 条起').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%')
                    Slider({ value: this.cfg.danmakuMergeThreshold, min: 2, max: 8, step: 1 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.danmakuMergeThreshold = Math.round(v); });
                      })

                    Row() {
                      Text('字号增长率').fontSize(Tokens.fsFoot).fontColor(Tokens.dim)
                      Blank()
                      Text('+' + Math.round(this.cfg.danmakuMergeRate * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                    }.width('100%')
                    Slider({ value: Math.round(this.cfg.danmakuMergeRate * 100), min: 5, max: 35, step: 5 })
                      .selectedColor(Tokens.accent)
                      .onChange((v: number) => {
                        this.save((c: AppSettings) => { c.danmakuMergeRate = v / 100; });
                      })
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                }
                SettingsDivider()
                SettingsToggleRow({
                  title: '显示会员彩色弹幕',
                  subtitle: '关闭后过滤所有非白色彩色弹幕',
                  isOn: !this.cfg.danmakuBlockColor,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockColor = !v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽滚动弹幕',
                  isOn: this.cfg.danmakuBlockScroll,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockScroll = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽顶部弹幕',
                  isOn: this.cfg.danmakuBlockTop,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockTop = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  title: '屏蔽底部弹幕',
                  isOn: this.cfg.danmakuBlockBottom,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.danmakuBlockBottom = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '弹幕屏蔽词 / 正则与 JSON 导入导出',
                  valueText: this.cfg.danmakuBlockedWords.length > 0 ? (this.cfg.danmakuBlockedWords.length + ' 条') : '',
                  onTap: () => { this.openSheet('blockWords'); }
                })
                if (this.cfg.danmakuBlockedHashes.length > 0) {
                  SettingsDivider()
                  SettingsLinkRow({
                    title: '清空已点选屏蔽的弹幕发送者',
                    valueText: this.cfg.danmakuBlockedHashes.length + ' 人',
                    danger: true,
                    onTap: () => {
                      Haptics.soft();
                      this.save((c: AppSettings) => { c.danmakuBlockedHashes = []; });
                      Toast.ok('已清空弹幕发送者屏蔽列表');
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              SettingsGroupTitle({ label: '字幕与双语样式' })
              Column() {
                SettingsToggleRow({
                  title: '默认开启 CC / AI 字幕',
                  subtitle: '视频包含字幕轨时自动挂载渲染',
                  isOn: this.cfg.subtitleOn,
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.subtitleOn = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  title: '自动字幕选择偏好',
                  valueText: optLabelOf(SUB_PREF_OPTS, this.cfg.subtitlePref),
                  showArrow: false,
                  disabled: !this.cfg.subtitleOn,
                  onTap: () => { this.openSheet('subPref'); }
                })
                SettingsDivider()
                Column({ space: 6 }) {
                  Row() {
                    Text('主字幕字号').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.subtitleFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: this.cfg.subtitleFontSize, min: 11, max: 24, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleFontSize = Math.round(v); });
                    })

                  Row() {
                    Text('副字幕字号（双语）').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.secondarySubFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: this.cfg.secondarySubFontSize, min: 10, max: 20, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.secondarySubFontSize = Math.round(v); });
                    })

                  Row() {
                    Text('副字幕不透明度').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(Math.round(this.cfg.secondarySubOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: Math.round(this.cfg.secondarySubOpacity * 100), min: 30, max: 100, step: 5 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.secondarySubOpacity = v / 100; });
                    })

                  Row() {
                    Text('双语字幕行距').fontSize(Tokens.fsBody).fontColor(Tokens.fg)
                    Blank()
                    Text(this.cfg.subtitleSpacing + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
                  }.width('100%')
                  Slider({ value: this.cfg.subtitleSpacing, min: 0, max: 12, step: 1 })
                    .selectedColor(Tokens.accent)
                    .onChange((v: number) => {
                      this.save((c: AppSettings) => { c.subtitleSpacing = Math.round(v); });
                    })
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

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.dmSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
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
