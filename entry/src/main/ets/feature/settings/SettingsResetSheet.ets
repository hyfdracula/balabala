import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  PrefsResetExecutionResult,
  PrefsResetOptions,
  PrefsResetSummary,
  PrefsStore,
  formatResetCategoryBreakdown
} from '../../core/storage/PrefsStore';
import { WidgetSyncBridge } from '../../widget/WidgetSyncBridge';

/**
 * 「恢复默认设置」独立二次确认半模态抽屉（供总设置页与设置备份同步页共用）：
 * - 实时展示偏离默认值的项数与分域明细，避免盲目一键清空；
 * - 默认勾选两项安全保护（保留黑白名单/屏蔽词/UP 备注；保留 WebDAV/API 密钥配置），用户可按需取消实现彻底清空；
 * - 明确承诺绝不退出 B 站账号、不删除观看历史/离线缓存/笔记/AI 总结与歌单；
 * - 重置后立即联动刷新主题/强调色/材质/缩放、桌面卡片数据源与可选系统桌面图标，无需重启应用。
 */
@Component
export struct SettingsResetSheet {
  @Prop showBackupShortcut: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  onOpenBackup: () => void = () => {};
  onResetDone: () => void = () => {};
  onClose: () => void = () => {};

  @State private keepPersonalRules: boolean = true;
  @State private keepCredentials: boolean = true;
  @State private working: boolean = false;
  @State private summary: PrefsResetSummary = PrefsStore.inspectResetDefaults({
    keepPersonalRules: true,
    keepCredentials: true
  });
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.keepPersonalRules = true;
    this.keepCredentials = true;
    this.working = false;
    this.refreshSummary();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private currentOptions(): PrefsResetOptions {
    return {
      keepPersonalRules: this.keepPersonalRules,
      keepCredentials: this.keepCredentials
    };
  }

  private refreshSummary(): void {
    this.summary = PrefsStore.inspectResetDefaults(this.currentOptions());
  }

  private dangerSoftBg(): string {
    return this.themeDark ? '#29FF5C6C' : '#18E53945';
  }

  private impactBadgeText(): string {
    if (this.summary.totalModified > 0) {
      return '将重置 ' + String(this.summary.totalModified) + ' 项';
    }
    if (!this.keepPersonalRules && this.summary.hasExternalRuleItems) {
      return '将清空规则';
    }
    return '当前已默认';
  }

  private personalRulesSubtitle(): string {
    if (this.summary.preservedRuleEntries > 0) {
      return this.keepPersonalRules
        ? ('当前有 ' + String(this.summary.preservedRuleEntries) + ' 条黑白名单、屏蔽词与 UP 备注将被保留（过滤开关仍重置）')
        : ('关闭后将一并清空当前 ' + String(this.summary.preservedRuleEntries) + ' 条本地黑白名单、屏蔽词与 UP 备注');
    }
    return this.keepPersonalRules
      ? '保留本地黑白名单、各区屏蔽词与 UP 备注，仍重置全部过滤开关'
      : '将同时清空本地黑白名单、各区屏蔽词与 UP 备注';
  }

  private credentialsSubtitle(): string {
    if (this.summary.hasPreservedCredentials) {
      return this.keepCredentials
        ? '检测到已填写 WebDAV / API Key / 微信或空降 ID，重置时将予以保留'
        : '关闭后将一并清空已填写的 WebDAV 密码、API Key、微信 AppID 与空降 ID';
    }
    return this.keepCredentials
      ? '保留 WebDAV 地址密码、AI/语音转写 API Key、微信 AppID 与空降 ID'
      : '将同时清空 WebDAV 地址密码、AI/语音转写 API Key 与相关 ID';
  }

  private async runReset(): Promise<void> {
    if (this.working) {
      return;
    }
    this.working = true;
    Haptics.warn();
    try {
      const res: PrefsResetExecutionResult = await PrefsStore.resetToDefaultsAsync(this.currentOptions());
      if (res.widgetDataSourceChanged) {
        WidgetSyncBridge.onDataSourceChanged(res.nextWidgetDataSource);
      }
      if (this.disposed) {
        return;
      }
      this.working = false;
      Haptics.success();
      Toast.ok(res.toastText);
      this.onResetDone();
      this.onClose();
    } catch (_e) {
      if (!this.disposed) {
        this.working = false;
        Haptics.warn();
        Toast.err('恢复默认设置失败，请重试');
      }
    }
  }

  build() {
    Column({ space: 12 }) {
      // 标题与影响范围胶囊
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
            .fontSize(17)
            .fontColor([this.pal.err])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.dangerSoftBg())

        Column({ space: 2 }) {
          Text('恢复默认设置')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('一键将应用偏好还原为出厂默认')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.impactBadgeText())
          .id('settings_reset_impact_badge')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.summary.totalModified > 0 || (!this.keepPersonalRules && this.summary.hasExternalRuleItems)
            ? this.pal.err
            : this.pal.dim)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.summary.totalModified > 0 || (!this.keepPersonalRules && this.summary.hasExternalRuleItems)
            ? this.dangerSoftBg()
            : this.pal.surface2)
          .flexShrink(0)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 8 }) {
          // 1. 将重置范围概览
          Column({ space: 5 }) {
            Text('以下偏好将立即恢复出厂默认')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .width('100%')

            Text('· 外观与显示：主题、纯黑、主题色、缩放、材质光感、动效、顶底栏与导航自定义、简洁模式')
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .lineHeight(16.5)
              .width('100%')

            Text('· 播放与手势：画质、音质、编码线路、手势预设、控件与三连栏布局、弹幕、字幕与空降助手')
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .lineHeight(16.5)
              .width('100%')

            Text('· 首页与交互：推荐频道、动态与评论过滤开关、搜索排序、我的页布局与退出确认方式')
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .lineHeight(16.5)
              .width('100%')

            Text(formatResetCategoryBreakdown(this.summary) !== ''
              ? ('当前偏离默认：' + formatResetCategoryBreakdown(this.summary))
              : '当前全部偏好设置均与默认值一致；仍可执行重置以复位隐藏界面状态，或取消下方保留项以清空规则/密钥。')
              .id('settings_reset_breakdown_text')
              .fontSize(11.5)
              .fontWeight(formatResetCategoryBreakdown(this.summary) !== '' ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(formatResetCategoryBreakdown(this.summary) !== '' ? this.pal.accent : this.pal.dim2)
              .lineHeight(16.5)
              .width('100%')
              .margin({ top: 1 })

            if (this.summary.hasCustomAppIcon) {
              Text('当前自定义的桌面图标也将同步尝试恢复为经典默认图标。')
                .fontSize(11.5)
                .fontColor(this.pal.warn)
                .lineHeight(16.5)
                .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)

          // 2. 两项默认开启的安全保留开关
          Column() {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text('保留屏蔽词、过滤规则与 UP 备注')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .width('100%')
                Text(this.personalRulesSubtitle())
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
                  .lineHeight(16)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.keepPersonalRules })
                .id('settings_reset_keep_rules_toggle')
                .selectedColor(this.pal.accent)
                .onChange((v: boolean) => {
                  if (v !== this.keepPersonalRules) {
                    Haptics.tick();
                    this.keepPersonalRules = v;
                    this.refreshSummary();
                  }
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .alignItems(VerticalAlign.Center)

            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.pal.lineSoft)

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text('保留 WebDAV 与 AI / 转写密钥配置')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .width('100%')
                Text(this.credentialsSubtitle())
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
                  .lineHeight(16)
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.keepCredentials })
                .id('settings_reset_keep_creds_toggle')
                .selectedColor(this.pal.accent)
                .onChange((v: boolean) => {
                  if (v !== this.keepCredentials) {
                    Haptics.tick();
                    this.keepCredentials = v;
                    this.refreshSummary();
                  }
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .clip(true)

          // 3. 账号与数据安全声明
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.checkmark_shield'))
              .fontSize(16)
              .fontColor([this.pal.ok])
              .margin({ top: 1 })
            Text('账号与个人数据不受影响：不会退出 B 站登录，不删除观看历史、离线缓存、视频笔记、AI 总结记录与自建歌单。')
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .lineHeight(17)
              .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Top)

          // 4. 不可撤销提示与快捷先备份入口
          Row({ space: 8 }) {
            Text(this.showBackupShortcut
              ? '重置后无法撤销，如需留档可先备份当前配置 JSON。'
              : '重置后无法撤销，如需留档可先在上方导出配置 JSON 备份。')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .lineHeight(16)
              .layoutWeight(1)
            if (this.showBackupShortcut) {
              Text('先去备份')
                .id('settings_reset_go_backup_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onClose();
                  this.onOpenBackup();
                })
            }
          }
          .width('100%')
          .padding({ left: 2, right: 2 })
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 490 })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      // 底部双按钮：取消 + 确认恢复默认
      Row({ space: 10 }) {
        Text('取消')
          .id('settings_reset_cancel_btn')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(42)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (!this.working) {
              Haptics.tap();
              this.onClose();
            }
          })

        Text(this.working ? '正在恢复...' : '确认恢复默认')
          .id('settings_reset_confirm_btn')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
          .layoutWeight(1.35)
          .height(42)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.err)
          .opacity(this.working ? 0.6 : 1.0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            void this.runReset();
          })
      }
      .width('100%')
      .padding({ top: 2 })
    }
    .id('settings_reset_defaults_sheet')
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }
}
