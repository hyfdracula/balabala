import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, DEFAULT_MINE_SHORTCUTS, PrefsStore } from '../../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';
import { SettingsDivider, SettingsReorderToggleRow } from '../settings/SettingsWidgets';
import {
  ALL_MINE_SHORTCUTS,
  MINE_SHORTCUT_AI,
  MINE_SHORTCUT_BANGUMI,
  MINE_SHORTCUT_FAVORITES,
  MINE_SHORTCUT_FOLLOWING,
  MINE_SHORTCUT_HISTORY,
  MINE_SHORTCUT_MESSAGES,
  MINE_SHORTCUT_NOTES,
  MINE_SHORTCUT_OFFLINE,
  MINE_SHORTCUT_WATCH_LATER,
  mineShortcutDesc,
  mineShortcutSimpleGateId,
  mineShortcutTitle,
  moveMineShortcut,
  orderedMineShortcutIds,
  toggleMineShortcut
} from './MineShortcutsConfig';
import { VividSpinIcon } from '../../common/MotionWidgets';

/** 将快捷入口 ID 映射为已验证的 HarmonyOS 系统图标资源 */
export function mineShortcutSymbol(id: string): Resource {
  if (id === MINE_SHORTCUT_HISTORY) {
    return $r('sys.symbol.clock_fill');
  }
  if (id === MINE_SHORTCUT_OFFLINE) {
    return $r('sys.symbol.arrow_down_circle');
  }
  if (id === MINE_SHORTCUT_AI) {
    return $r('sys.symbol.wand_and_stars');
  }
  if (id === MINE_SHORTCUT_NOTES) {
    return $r('sys.symbol.square_and_pencil');
  }
  if (id === MINE_SHORTCUT_FAVORITES) {
    return $r('sys.symbol.star_fill');
  }
  if (id === MINE_SHORTCUT_WATCH_LATER) {
    return $r('sys.symbol.play_square');
  }
  if (id === MINE_SHORTCUT_BANGUMI) {
    return $r('sys.symbol.film');
  }
  if (id === MINE_SHORTCUT_MESSAGES) {
    return $r('sys.symbol.bell');
  }
  if (id === MINE_SHORTCUT_FOLLOWING) {
    return $r('sys.symbol.person_2');
  }
  return $r('sys.symbol.square_grid_2x2');
}

/**
 * 「我的」页顶部 Bento 快捷按钮独立组件（同时承载窄屏紧凑态与平板/折叠宽屏态）：
 * - 以独立 @Component + @Prop 取代带参 @Builder，彻底消除 ArkUI 按值传参导致异步数据刷新冻结在 0 条的历史缺陷；
 * - 独立数字 Text 仅绑定纯正整数，满足 NumericTextTransition 规范，单位与「+」后缀独立渲染；
 * - 支持点按直达目标页面，长按直接呼出「自定义快捷入口」半模态并防误触串联点按。
 */
@Component
export struct MineShortcutTile {
  @Prop tileId: string = '';
  @Prop title: string = '';
  @Prop symbol: Resource = $r('sys.symbol.clock_fill');
  @Prop showCount: boolean = true;
  @Prop count: number = 0;
  @Prop plusSign: boolean = false;
  @Prop unitText: string = '';
  @Prop wide: boolean = false;
  @Prop stacked: boolean = false;
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  @Prop hdsOn: boolean = true;
  @Prop flatContinuous: boolean = false;
  @Prop showRightHairline: boolean = false;
  onTap: () => void = () => {};
  onLongPressCustomize: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isFlatGridCell(): boolean {
    return this.flatContinuous || isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private lastLongPressAt: number = 0;

  build() {
    Row({ space: this.wide ? 9 : 8 }) {
      VividSpinIcon({
        symbol: this.symbol,
        entered: this.entered,
        cardDelay: this.cardDelay,
        glyphSize: this.wide ? 24 : 25,
        slotSize: this.wide ? 26 : 27
      })

      if (this.wide || this.stacked) {
        if (this.showCount) {
          Column({ space: 2 }) {
            Text(this.title)
              .fontSize(Tokens.fsBody)
              .minFontSize(11)
              .maxFontSize(Tokens.fsBody)
              .maxFontScale(1.25)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Row({ space: 2 }) {
              Row({ space: 0 }) {
                Text(String(this.count))
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.2)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .contentTransition(Motion.numTransitionIfPos(this.count))
                if (this.plusSign) {
                  Text('+')
                    .fontSize(Tokens.fsCaption)
                    .maxFontScale(1.2)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                }
              }
              Text(this.unitText)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.2)
                .fontColor(Tokens.dim2)
                .maxLines(1)
            }
          }
          .alignItems(HorizontalAlign.Start)
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        } else {
          Stack({ alignContent: Alignment.Start }) {
            // 隐形双行占位，保证宽屏/大字模式下与同行带计数卡片严格等高并随字体缩放同步，同时标题垂直居中
            Column({ space: 2 }) {
              Text('\u3000')
                .fontSize(Tokens.fsBody)
                .minFontSize(11)
                .maxFontSize(Tokens.fsBody)
                .maxFontScale(1.25)
                .maxLines(1)
              Text('\u3000')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.2)
                .maxLines(1)
            }
            .visibility(Visibility.Hidden)
            .hitTestBehavior(HitTestMode.None)

            Text(this.title)
              .fontSize(Tokens.fsBody)
              .minFontSize(11)
              .maxFontSize(Tokens.fsBody)
              .maxFontScale(1.25)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
        }
      } else {
        Row({ space: 4 }) {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .layoutWeight(1)
          if (this.showCount) {
            Row({ space: 2 }) {
              Row({ space: 0 }) {
                Text(String(this.count))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .contentTransition(Motion.numTransitionIfPos(this.count))
                if (this.plusSign) {
                  Text('+')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                }
              }
              Text(this.unitText)
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .maxLines(1)
            }
            .flexShrink(0)
          }
        }
        .constraintSize({ minWidth: 0 })
        .layoutWeight(1)
        .alignItems(VerticalAlign.Center)
      }
    }
    .id('mine_bento_' + this.tileId)
    .width('100%')
    .padding(this.isFlatGridCell()
      ? (this.wide
        ? { left: 14, right: 12, top: 13, bottom: 13 }
        : (this.stacked
          ? { left: 14, right: 12, top: 12, bottom: 12 }
          : { left: 14, right: 14, top: 14, bottom: 14 }))
      : (this.wide
        ? { left: 12, right: 10, top: 13, bottom: 13 }
        : (this.stacked
          ? { left: 11, right: 10, top: 12, bottom: 12 }
          : { left: 13, right: 12, top: 15, bottom: 15 })))
    .borderRadius(this.isFlatGridCell() ? 0 : Tokens.rCard)
    .backgroundColor(this.isFlatGridCell() ? Color.Transparent : Mat.cardBg(this.hdsOn))
    .border(this.isFlatGridCell()
      ? { width: { bottom: 0.5, right: this.showRightHairline ? 0.5 : 0 }, color: Tokens.lineSoft }
      : Mat.cardBorder(this.hdsOn))
    .shadow(this.isFlatGridCell() ? undefined : Mat.feedCardShadow(this.hdsOn))
    .clip(true)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: this.isFlatGridCell() ? 0.98 : 0.96 })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          this.lastLongPressAt = Date.now();
          Haptics.tick();
          this.onLongPressCustomize();
        })
    )
    .onClick(() => {
      if ((Date.now() - this.lastLongPressAt) < 600) {
        return;
      }
      Haptics.tap();
      this.onTap();
    })
  }
}

/**
 * 「我的」页原地「自定义快捷入口」半模态内容组件：
 * - 实时开关增删与上下排序，保存后经 PrefsStore + generalRev 热同步至「我的」页与「我的页显示设置」；
 * - 简洁模式下开启默认快捷项自动双向放行 simpleMineVisibleIds；
 * - 底部提供直达「我的页显示设置」二级页入口（管理底部展示模块与其他细节）。
 */
@Component
export struct MineShortcutsSheetContent {
  @Prop hdsOn: boolean = true;
  onOpenMoreSettings: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('generalRev') @Watch('syncFromStore') generalRev: number = 0;

  @State private shortcuts: string[] = PrefsStore.settings().mineShortcuts.slice();
  @State private simpleMineIds: string[] = PrefsStore.settings().simpleMineVisibleIds.slice();

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.shortcuts = cfg.mineShortcuts.slice();
    this.simpleMineIds = cfg.simpleMineVisibleIds.slice();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.syncFromStore();
  }

  private itemSubtitle(scId: string): string {
    const enabled: boolean = this.shortcuts.indexOf(scId) >= 0;
    const gate: string = mineShortcutSimpleGateId(scId);
    if (this.simpleSettingsMode && enabled && gate !== '' && this.simpleMineIds.indexOf(gate) < 0) {
      return '已被简洁模式隐藏，重新开启可自动放行显示';
    }
    return mineShortcutDesc(scId);
  }

  private setEnabled(scId: string, enable: boolean): void {
    let syncedSimple: boolean = false;
    this.save((c: AppSettings) => {
      c.mineShortcuts = toggleMineShortcut(c.mineShortcuts, scId, enable);
      if (enable && c.simpleSettingsMode) {
        const gate: string = mineShortcutSimpleGateId(scId);
        if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
          c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
          syncedSimple = true;
        }
      }
    });
    if (syncedSimple) {
      Toast.ok('已开启「' + mineShortcutTitle(scId) + '」并同步放行简洁模式');
    }
  }

  private moveItem(scId: string, delta: number): void {
    this.save((c: AppSettings) => {
      c.mineShortcuts = moveMineShortcut(c.mineShortcuts, scId, delta);
    });
  }

  private resetDefault(): void {
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.mineShortcuts = DEFAULT_MINE_SHORTCUTS.slice();
      if (c.simpleSettingsMode) {
        for (let i = 0; i < DEFAULT_MINE_SHORTCUTS.length; i++) {
          const gate: string = mineShortcutSimpleGateId(DEFAULT_MINE_SHORTCUTS[i]);
          if (gate !== '' && c.simpleMineVisibleIds.indexOf(gate) < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat([gate]);
          }
        }
      }
    });
    Toast.info('已恢复默认 4 项快捷入口');
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('自定义快捷入口')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('已启用 ' + this.shortcuts.length + ' / ' + ALL_MINE_SHORTCUTS.length + ' 项 · 支持自由增删与上下排序')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('恢复默认')
          .id('mine_sheet_shortcuts_reset_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.resetDefault();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 10 }) {
          Column() {
            ForEach(orderedMineShortcutIds(this.shortcuts), (scId: string, idx: number) => {
              if (idx > 0) {
                SettingsDivider()
              }
              SettingsReorderToggleRow({
                title: mineShortcutTitle(scId),
                subtitle: this.itemSubtitle(scId),
                isOn: this.shortcuts.indexOf(scId) >= 0,
                showMoveArrows: this.shortcuts.indexOf(scId) >= 0 && this.shortcuts.length > 1,
                canMoveUp: this.shortcuts.indexOf(scId) > 0,
                canMoveDown: this.shortcuts.indexOf(scId) >= 0 &&
                  this.shortcuts.indexOf(scId) < this.shortcuts.length - 1,
                onMoveUp: () => { this.moveItem(scId, -1); },
                onMoveDown: () => { this.moveItem(scId, 1); },
                onChanged: (v: boolean) => { this.setEnabled(scId, v); }
              })
                .id('mine_sheet_shortcut_' + scId)
            }, (scId: string) => 'msh_' + scId)
          }
          .width('100%')
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border(Mat.cardBorder(this.hdsOn))
          .clip(true)

          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(15)
              .fontColor([Tokens.dim])
            Text('更多「我的」页显示设置（底部模块与排序）')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .layoutWeight(1)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(13)
              .fontColor([Tokens.dim2])
          }
          .id('mine_sheet_more_display_btn')
          .width('100%')
          .padding({ left: 14, right: 12, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenMoreSettings();
          })

          Blank().height(16)
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.PARENT_FIRST
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 12 })
  }
}
