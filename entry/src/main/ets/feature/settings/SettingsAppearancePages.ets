import { bundleManager } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { THEME_AUTO, THEME_DARK, THEME_LIGHT, applyAccentColor } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { ACCENT_PRESETS, AccentPreset, Tokens } from '../../common/Tokens';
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

const THEME_OPTIONS: PickOption[] = [
  { id: THEME_AUTO, label: '跟随系统', desc: '自动随鸿蒙系统深浅模式切换' },
  { id: THEME_LIGHT, label: '浅色', desc: '明亮干净的日间视觉' },
  { id: THEME_DARK, label: '深色', desc: '深邃低眩光夜间护眼视觉' }
];

const LAYOUT_OPTIONS: PickOption[] = [
  { id: 'list', label: '长条', desc: '单列横向卡片，标题与播放量一目了然' },
  { id: 'grid2', label: '双列卡', desc: '经典双列瀑布流，一屏信息均衡' },
  { id: 'grid3', label: '三列卡', desc: '高密度三列浏览，快速扫图' },
  { id: 'large', label: '大封面', desc: '16:9 宽幅大封面沉浸卡片' }
];

const ANIM_OPTIONS: PickOption[] = [
  { id: 'scale', label: '缩放展开', desc: '弹性微缩绽放入场（默认）' },
  { id: 'glow', label: '微亮落位', desc: '轻柔淡入落位，克制细腻' },
  { id: 'float', label: '上浮', desc: '经典纵向轻盈上浮入场' }
];

const MATERIAL_OPTIONS: PickOption[] = [
  { id: 'exquisite', label: '精美', desc: '高饱和原生 HDS 沉浸液态玻璃与光感描边' },
  { id: 'soft', label: '轻柔', desc: '柔和低饱和磨砂质感，柔和通透' },
  { id: 'smooth', label: '流畅', desc: '关闭实时 GPU 模糊，极致省电与高帧率' }
];

const DOCK_WIDTH_OPTIONS: PickOption[] = [
  { id: 'auto', label: '自适应', desc: '根据屏幕宽度自动匹配最佳比例' },
  { id: 'standard', label: '标准', desc: '宽裕舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致极简底栏，释放更多画面（182vp）' }
];

const DOCK_LAYOUT_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中', desc: '导航胶囊与右侧功能圆钮整体居中紧邻（默认）' },
  { id: 'split', label: '分开', desc: '导航胶囊靠左、快捷按钮靠右两端分布' }
];

/**
 * 外观设置二级页：主题、8色主题色、条目展示（长条/双列/三列/大封面）、条目入场动效、
 * 沉浸光感材质三档、底栏宽度/布局/滚动隐藏、三级精细震动反馈。
 */
@Component
export struct SettingsAppearancePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'theme' | 'accent' | 'layout' | 'anim' | 'material' | 'dockW' | 'dockL'
  @State private sheetOpen: boolean = false;

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    this.activeSheet = kind;
    this.sheetOpen = true;
  }

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
  }

  private accentLabel(): string {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === this.cfg.accentId) {
        return ACCENT_PRESETS[i].name;
      }
    }
    return '珊瑚粉';
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'accent') {
      Column({ space: 14 }) {
        Text('主题色')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(ACCENT_PRESETS, (p: AccentPreset) => {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(p.light)
                if (this.cfg.accentId === p.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(18)
                    .fontColor(['#FFFFFF'])
                }
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .border({
                width: this.cfg.accentId === p.id ? 2.5 : 0,
                color: p.light
              })
              Text(p.name)
                .fontSize(11.5)
                .fontWeight(this.cfg.accentId === p.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.cfg.accentId === p.id ? Tokens.accent : Tokens.dim)
            }
            .width('24%')
            .margin({ bottom: 12 })
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              Haptics.tick();
              applyAccentColor(p.id);
              this.save((c: AppSettings) => { c.accentId = p.id; });
              this.sheetOpen = false;
            })
          }, (p: AccentPreset) => p.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'theme') {
      OptionSheetContent({
        title: '主题模式',
        options: THEME_OPTIONS,
        selectedId: this.cfg.themeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.themeMode = id; });
          AppStorage.setOrCreate('themeReq', id + '|' + Date.now());
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'layout') {
      OptionSheetContent({
        title: '条目展示',
        options: LAYOUT_OPTIONS,
        selectedId: this.cfg.homeLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeLayout = id; });
          this.sheetOpen = false;
          Toast.info('已切换为「' + this.optionLabel(LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'anim') {
      OptionSheetContent({
        title: '条目入场动效',
        options: ANIM_OPTIONS,
        selectedId: this.cfg.itemEnterAnim,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.itemEnterAnim = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'material') {
      OptionSheetContent({
        title: '沉浸光感材质',
        options: MATERIAL_OPTIONS,
        selectedId: this.cfg.materialQuality,
        onPick: (id: string) => {
          Mat.invalidate();
          this.save((c: AppSettings) => {
            c.materialQuality = id;
            c.hdsOn = id !== 'smooth';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'dockW') {
      OptionSheetContent({
        title: '底部导航栏宽度',
        options: DOCK_WIDTH_OPTIONS,
        selectedId: this.cfg.dockWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else {
      OptionSheetContent({
        title: '页签与迷你栏布局',
        options: DOCK_LAYOUT_OPTIONS,
        selectedId: this.cfg.dockLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockLayout = id; });
          this.sheetOpen = false;
        }
      })
    }
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '外观设置',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 10 }) {
            SettingsGroupTitle({ label: '主题' })
            Column() {
              SettingsLinkRow({
                title: '主题',
                valueText: this.optionLabel(THEME_OPTIONS, this.cfg.themeMode),
                showArrow: false,
                onTap: () => { this.openSheet('theme'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '主题色',
                valueText: this.accentLabel(),
                showArrow: false,
                onTap: () => { this.openSheet('accent'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '界面' })
            Column() {
              SettingsLinkRow({
                title: '条目展示',
                subtitle: '长条 / 双列卡 / 三列卡 / 大封面',
                valueText: this.optionLabel(LAYOUT_OPTIONS, this.cfg.homeLayout),
                showArrow: false,
                onTap: () => { this.openSheet('layout'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '条目入场动效',
                subtitle: '缩放展开 / 微亮落位 / 上浮',
                valueText: this.optionLabel(ANIM_OPTIONS, this.cfg.itemEnterAnim),
                showArrow: false,
                onTap: () => { this.openSheet('anim'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '沉浸光感材质',
                subtitle: '精美 / 轻柔 / 流畅',
                valueText: this.optionLabel(MATERIAL_OPTIONS, this.cfg.materialQuality),
                showArrow: false,
                onTap: () => { this.openSheet('material'); }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '底栏' })
            Column() {
              SettingsLinkRow({
                title: '底部导航栏宽度',
                subtitle: '自适应 / 标准 / 紧凑 / 迷你',
                valueText: this.optionLabel(DOCK_WIDTH_OPTIONS, this.cfg.dockWidth),
                showArrow: false,
                onTap: () => { this.openSheet('dockW'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                title: '页签与迷你栏布局',
                subtitle: '居中 / 分开（默认居中）',
                valueText: this.optionLabel(DOCK_LAYOUT_OPTIONS, this.cfg.dockLayout),
                showArrow: false,
                onTap: () => { this.openSheet('dockL'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '底栏滚动隐藏',
                subtitle: '上滑隐藏悬浮页签栏，下滑恢复',
                isOn: this.cfg.dockAutoHide,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.dockAutoHide = v; });
                  if (!v) {
                    AppStorage.setOrCreate('dockHidden', false);
                  }
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            SettingsGroupTitle({ label: '反馈' })
            Column() {
              SettingsToggleRow({
                title: '震动反馈',
                subtitle: '切换与双击页签时的轻触感反馈',
                isOn: this.cfg.haptics,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.haptics = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '点赞震动反馈',
                subtitle: '点赞成功时的触感确认，取消点赞不震',
                isOn: this.cfg.likeHaptics,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.likeHaptics = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                title: '三连长按震动',
                subtitle: '长按点赞三连期间持续震动，松手即停',
                isOn: this.cfg.tripleHoldHaptics,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.tripleHoldHaptics = v; });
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
      .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 应用图标切换页：基于 HarmonyOS API 26 bundleManager.setAlternateIcon，
 * 支持在「默认」与「小电视」桌面图标间即时切换，无需重启应用。
 */
@Component
export struct SettingsAppIconPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private selectedIcon: string = PrefsStore.settings().appIcon;
  @State private switching: boolean = false;

  aboutToAppear(): void {
    // 同步当前系统实际启用的备用图标状态
    try {
      bundleManager.getAlternateIcons().then((list: Array<bundleManager.AlternateIconInfo>) => {
        let active: string = '';
        for (let i = 0; i < list.length; i++) {
          if (list[i].enabled) {
            active = list[i].iconName;
            break;
          }
        }
        this.selectedIcon = active;
      }).catch(() => {
      });
    } catch (_e) {
    }
  }

  private async pickIcon(name: string): Promise<void> {
    if (this.switching || this.selectedIcon === name) {
      return;
    }
    this.switching = true;
    Haptics.confirm();
    try {
      await bundleManager.setAlternateIcon(name);
      this.selectedIcon = name;
      const cfg: AppSettings = PrefsStore.settings();
      cfg.appIcon = name;
      PrefsStore.saveSettings(cfg);
      Haptics.success();
      Toast.ok(name === 'tv_pink' ? '已切换为「小电视」桌面图标' : '已恢复默认桌面图标');
    } catch (e) {
      const err = e as BusinessError;
      if (err.code === 17700309 && name === '') {
        this.selectedIcon = '';
        const cfg: AppSettings = PrefsStore.settings();
        cfg.appIcon = '';
        PrefsStore.saveSettings(cfg);
        Toast.ok('当前已为默认桌面图标');
      } else if (err.code === 17700310) {
        Toast.err('切换失败：分身应用或自定义系统主题下暂不支持更换图标');
      } else {
        Toast.err('图标切换失败（' + err.code + '）');
      }
    }
    this.switching = false;
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '应用图标',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 14 }) {
            Text('选择桌面图标，切换后立即生效。分身应用不支持更换。')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ left: 4, right: 4 })

            Row() {
              // 选项 1：默认
              Column({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  Image($r('app.media.icon_default_dark'))
                    .width(74)
                    .height(74)
                    .borderRadius(18)
                    .objectFit(ImageFit.Cover)
                    .border({
                      width: this.selectedIcon === '' ? 2 : 0,
                      color: Tokens.accent
                    })
                  if (this.selectedIcon === '') {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(12)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(22)
                    .height(22)
                    .borderRadius(11)
                    .backgroundColor(Tokens.accent)
                    .border({ width: 1.5, color: Tokens.bg })
                  }
                }
                .width(78)
                .height(78)

                Text('默认')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(this.selectedIcon === '' ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.selectedIcon === '' ? Tokens.accent : Tokens.dim)
              }
              .layoutWeight(1)
              .padding({ top: 18, bottom: 18 })
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                void this.pickIcon('');
              })

              // 选项 2：小电视
              Column({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  Image($r('app.media.icon_tv_pink'))
                    .width(74)
                    .height(74)
                    .borderRadius(18)
                    .objectFit(ImageFit.Cover)
                    .border({
                      width: this.selectedIcon === 'tv_pink' ? 2 : 0,
                      color: Tokens.accent
                    })
                  if (this.selectedIcon === 'tv_pink') {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(12)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(22)
                    .height(22)
                    .borderRadius(11)
                    .backgroundColor(Tokens.accent)
                    .border({ width: 1.5, color: Tokens.bg })
                  }
                }
                .width(78)
                .height(78)

                Text('小电视')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(this.selectedIcon === 'tv_pink' ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.selectedIcon === 'tv_pink' ? Tokens.accent : Tokens.dim)
              }
              .layoutWeight(1)
              .padding({ top: 18, bottom: 18 })
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                void this.pickIcon('tv_pink');
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 4 })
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
