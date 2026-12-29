import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { QuietStartUpdateOffer } from '../../core/update/QuietStartUpdateRules';
import { QuietStartUpdateService } from '../../core/update/QuietStartUpdateService';
import { SettingsSwitch } from './SettingsWidgets';

/**
 * 轻启商店应用内更新半屏卡片内容（冷启动静默弹窗与设置页手动检查共用）。
 */
@Component
export struct QuietStartUpdateSheet {
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.UPDATE_STATE_REV) @Watch('onStateRevChanged') updateStateRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsChanged') settingsRev: number = 0;

  @State private offer: QuietStartUpdateOffer | null = QuietStartUpdateService.getLatestOffer();
  @State private currentVer: string = QuietStartUpdateService.getCurrentVersionName();
  @State private autoCheckOn: boolean = PrefsStore.settings().autoCheckUpdate;
  @State private ignoredCode: number = PrefsStore.getIgnoredUpdateVersionCode();

  aboutToAppear(): void {
    this.syncState();
  }

  private onStateRevChanged(): void {
    this.syncState();
  }

  private onSettingsChanged(): void {
    this.autoCheckOn = PrefsStore.settings().autoCheckUpdate;
  }

  private syncState(): void {
    this.offer = QuietStartUpdateService.getLatestOffer();
    this.currentVer = QuietStartUpdateService.getCurrentVersionName();
    this.autoCheckOn = PrefsStore.settings().autoCheckUpdate;
    this.ignoredCode = PrefsStore.getIgnoredUpdateVersionCode();
  }

  private notesBody(): string {
    if (this.offer === null || this.offer.notes === '') {
      return '包含功能体验优化与问题修复，建议前往轻启商店更新体验。';
    }
    return this.offer.notes;
  }

  private isCurrentOfferIgnored(): boolean {
    return this.offer !== null && this.ignoredCode >= this.offer.versionCode;
  }

  private toggleAutoCheck(nextVal: boolean): void {
    this.autoCheckOn = nextVal;
    const nextCfg: AppSettings = JSON.parse(JSON.stringify(PrefsStore.settings())) as AppSettings;
    nextCfg.autoCheckUpdate = nextVal;
    PrefsStore.saveSettings(nextCfg);
    Toast.info(nextVal ? '已开启启动时自动检查更新' : '已关闭启动时自动检查更新');
  }

  build() {
    Column({ space: 14 }) {
      // 顶部标题与新版本胶囊徽标
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_down_circle'))
            .fontSize(22)
            .fontColor([this.pal.accentInk])
        }
        .width(40)
        .height(40)
        .borderRadius(12)
        .backgroundColor(this.pal.accent)

        Column({ space: 2 }) {
          Row({ space: 8 }) {
            Text('发现新版本')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            if (this.offer !== null) {
              Text('v' + this.offer.versionName)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accent)
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
            }
          }
          .alignItems(VerticalAlign.Center)

          Text(
            '当前 v' + this.currentVer.replace(/^[vV]/, '') +
            (this.offer !== null ? ('  ->  最新 v' + this.offer.versionName) : '') +
            (this.isCurrentOfferIgnored() ? ' · 已忽略启动提醒' : '')
          )
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 更新说明滚动区
      Scroll() {
        Column({ space: 6 }) {
          Text('更新内容')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim2)
            .width('100%')

          Text(this.notesBody())
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
            .lineHeight(21)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .constraintSize({ minHeight: 68, maxHeight: 220 })
      .scrollBar(BarState.Auto)
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)

      // 启动自动检查更新快捷开关行
      Row({ space: 10 }) {
        Column({ space: 2 }) {
          Text('启动时自动检查更新')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
          Text('关闭后仅在「设置 -> 关于 -> 检查更新」手动触发')
            .fontSize(11)
            .fontColor(this.pal.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SettingsSwitch({
          isOn: this.autoCheckOn,
          onChanged: (v: boolean) => {
            this.toggleAutoCheck(v);
          }
        })
          .id('quietstart_update_auto_switch')
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 10, bottom: 10 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)
      .alignItems(VerticalAlign.Center)

      // 主操作：去轻启商店更新（未安装轻启时自动降级跳发布页）
      Row({ space: 6 }) {
        Text('去轻启商店更新')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accentInk)
      }
      .width('100%')
      .height(44)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pal.accent)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .id('quietstart_update_confirm_btn')
      .onClick(() => {
        Haptics.tap();
        void QuietStartUpdateService.openInstallerForCurrentOffer();
      })

      // 次级操作：忽略此版本 | 稍后再说
      Row({ space: 10 }) {
        Text(this.isCurrentOfferIgnored() ? '已忽略此版本' : '忽略此版本')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(38)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.05)')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .id('quietstart_update_ignore_btn')
          .onClick(() => {
            Haptics.soft();
            QuietStartUpdateService.ignoreCurrentOffer();
          })

        Text('稍后再说')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(38)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.05)')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .id('quietstart_update_later_btn')
          .onClick(() => {
            Haptics.tap();
            QuietStartUpdateService.closeSheet();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 10, bottom: 28 })
    .id('quietstart_update_sheet')
  }
}

/**
 * 根页 0x0 独立挂载宿主（挂载于 Index.ets，统一承载启动静默更新弹窗与设置页手动检查弹窗）。
 */
@Component
export struct QuietStartUpdateHost {
  @StorageLink(StorageKeys.UPDATE_SHEET_OPEN) updateSheetOpen: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @Builder
  sheetBuilder() {
    QuietStartUpdateSheet()
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.updateSheetOpen, this.sheetBuilder(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
        this.updateSheetOpen = false;
      }, false, true, false, undefined, this.pal))
  }
}
