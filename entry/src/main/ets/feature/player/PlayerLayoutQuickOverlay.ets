import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  CTRL_SCALE_PCT_DEFAULT,
  CTRL_SCALE_PCT_MAX,
  CTRL_SCALE_PCT_MIN,
  FS_BOTTOM_PAD_MAX,
  FS_BOTTOM_PAD_MIN,
  FS_CTRL_SCALE_FOLLOW,
  FS_SIDE_PAD_MAX,
  FS_SIDE_PAD_MIN,
  FS_TOP_PAD_AUTO,
  FS_TOP_PAD_MAX,
  FS_TOP_PAD_MIN,
  LOCK_POS_Y_MAX,
  LOCK_POS_Y_MIN,
  PlayerControlLayoutConfig,
  PlayerLayoutPresetId,
  PlayerLayoutPresetSpec,
  buildPlayerLayoutPreset,
  clonePlayerControlLayout,
  defaultPlayerControlLayout,
  detectPlayerLayoutPreset,
  resolveEffectiveControlScalePct
} from './PlayerControlLayout';

const QUICK_PRESETS: PlayerLayoutPresetId[] = ['default', 'minimal', 'compact_top', 'one_hand', 'classic_top'];

/**
 * 全屏 / 宽屏播放画面内实时悬浮位置微调卡：
 * - 无全屏黑幕遮挡，拖动滑块或点击预设时可直接看着真实顶栏、底栏与锁屏键即时移动；
 * - 统一包裹在 WithTheme(DARK) 暗色光学作用域与高对比磨砂背底中，深浅主题下字迹均清晰可读；
 * - 右上角可一键进入完整「播放界面控件位置自定义」工作室，或一键重置 / 完成。
 */
@Component
export struct PlayerLayoutQuickOverlay {
  @Prop stageW: number = 800;
  @Prop stageH: number = 390;
  @Prop autoTopPadVp: number = 42;
  @Prop playbackRev: number = 0;
  @Prop isFullscreen: boolean = true;
  @Prop isLive: boolean = false;

  onOpenFullEditor: () => void = () => {};
  onDismiss: () => void = () => {};

  @StorageLink('accentRev') accentRev: number = 0;

  private currentCfg(): AppSettings {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings() : PrefsStore.settings();
  }

  private layout(): PlayerControlLayoutConfig {
    return this.currentCfg().playerLayout;
  }

  private isIndependentFsScale(): boolean {
    return this.isFullscreen && this.layout().fsControlScalePct >= 0;
  }

  private activeScalePct(): number {
    return resolveEffectiveControlScalePct(this.layout(), this.isFullscreen);
  }

  private setActiveScalePct(pct: number): void {
    const clamped: number = Math.max(CTRL_SCALE_PCT_MIN, Math.min(CTRL_SCALE_PCT_MAX, Math.round(pct)));
    this.save((c: AppSettings) => {
      if (this.isFullscreen && c.playerLayout.fsControlScalePct >= 0) {
        c.playerLayout.fsControlScalePct = clamped;
      } else {
        c.playerLayout.controlScalePct = clamped;
      }
    });
  }

  private effectiveTopPad(): number {
    const v: number = this.layout().fsTopBarPadVp;
    return v >= 0 ? v : this.autoTopPadVp;
  }

  private save(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    next.playerLayout = clonePlayerControlLayout(next.playerLayout);
    mutator(next);
    PrefsStore.saveSettings(next);
  }

  private applyPreset(pid: PlayerLayoutPresetId): void {
    const spec: PlayerLayoutPresetSpec = buildPlayerLayoutPreset(pid);
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.playerControlBarStyle = spec.controlBarStyle;
      c.playerLayout = clonePlayerControlLayout(spec.layout);
      if (pid === 'one_hand') {
        c.showFullscreenLockBtn = true;
        c.fullscreenRightLock = true;
      }
    });
    Toast.playerOk('已切换「' + spec.title + '」');
  }

  private cardWidth(): number {
    return Math.max(284, Math.min(384, this.stageW - 80));
  }

  private cardMaxHeight(): number {
    return Math.max(226, Math.min(316, this.stageH - 84));
  }

  private quickPresetLabel(pid: PlayerLayoutPresetId): string {
    if (this.cardWidth() >= 340) {
      return buildPlayerLayoutPreset(pid).title;
    }
    if (pid === 'minimal') {
      return '极简';
    }
    if (pid === 'compact_top') {
      return '贴顶';
    }
    if (pid === 'one_hand') {
      return '单手';
    }
    if (pid === 'classic_top') {
      return '经典';
    }
    return '默认';
  }

  build() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            Text('按键大小与位置微调')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .maxLines(1)
            Blank()
            Text('全部自定义')
              .id(this.isLive ? 'live_layout_quick_more_btn' : 'player_layout_quick_more_btn')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#29FB7299')
              .onClick(() => {
                Haptics.tap();
                this.onOpenFullEditor();
              })
            Text('重置')
              .id(this.isLive ? 'live_layout_quick_reset_btn' : 'player_layout_quick_reset_btn')
              .fontSize(11)
              .fontColor('#D9FFFFFF')
              .padding({ left: 7, right: 7, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#24FFFFFF')
              .onClick(() => {
                Haptics.soft();
                this.save((c: AppSettings) => {
                  c.playerControlBarStyle = 'clean';
                  c.playerLayout = defaultPlayerControlLayout();
                });
                Toast.playerInfo('已恢复默认按键大小与位置');
              })
            Text('完成')
              .id(this.isLive ? 'live_layout_quick_done_btn' : 'player_layout_quick_done_btn')
              .fontSize(11)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                Haptics.tick();
                this.onDismiss();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 5 套一键预设行（新增「极简播放」一键去底框+缩小+精简顶底栏）
          Row({ space: 5 }) {
            ForEach(QUICK_PRESETS, (pid: PlayerLayoutPresetId) => {
              Text(this.quickPresetLabel(pid))
                .id((this.isLive ? 'live_layout_quick_preset_' : 'player_layout_quick_preset_') + pid)
                .fontSize(10.5)
                .fontWeight(detectPlayerLayoutPreset(this.layout(), this.currentCfg().playerControlBarStyle) === pid
                  ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(detectPlayerLayoutPreset(this.layout(), this.currentCfg().playerControlBarStyle) === pid
                  ? '#FFFFFF' : '#CCFFFFFF')
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .layoutWeight(1)
                .padding({ top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(detectPlayerLayoutPreset(this.layout(), this.currentCfg().playerControlBarStyle) === pid
                  ? Tokens.accent : '#24FFFFFF')
                .onClick(() => {
                  this.applyPreset(pid);
                })
            }, (pid: PlayerLayoutPresetId) => 'qlp_' + pid + '_' +
              (detectPlayerLayoutPreset(this.layout(), this.currentCfg().playerControlBarStyle) === pid ? '1' : '0'))
          }
          .width('100%')

          Scroll() {
            Column({ space: 2 }) {
              // 0. 按键大小实时缩放（65%~125%，支持全局同步或仅全屏独立，点右侧数值在 80% 与 100% 间快切）
              Row({ space: 6 }) {
                Text(this.isIndependentFsScale() ? '全屏按键' : '按键大小')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Slider({
                  value: this.activeScalePct(),
                  min: CTRL_SCALE_PCT_MIN,
                  max: CTRL_SCALE_PCT_MAX,
                  step: 1
                })
                  .id(this.isLive ? 'live_layout_quick_scale_slider' : 'player_layout_quick_scale_slider')
                  .layoutWeight(1)
                  .height(30)
                  .selectedColor(Tokens.accent)
                  .trackColor('#40FFFFFF')
                  .blockColor('#FFFFFF')
                  .onChange((v: number) => {
                    this.setActiveScalePct(v);
                  })
                Text(this.activeScalePct() + '%')
                  .id(this.isLive ? 'live_layout_quick_scale_reset_btn' : 'player_layout_quick_scale_reset_btn')
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                  .width(36)
                  .textAlign(TextAlign.End)
                  .onClick(() => {
                    Haptics.tick();
                    this.setActiveScalePct(this.activeScalePct() === CTRL_SCALE_PCT_DEFAULT
                      ? 80
                      : CTRL_SCALE_PCT_DEFAULT);
                  })
              }
              .width('100%')
              .height(32)
              .alignItems(VerticalAlign.Center)

              if (this.isFullscreen) {
                Row({ space: 6 }) {
                  Text('生效范围')
                    .fontSize(11.5)
                    .fontColor('#E6FFFFFF')
                    .width(54)
                    .flexShrink(0)
                  Text(this.isIndependentFsScale() ? '仅全屏独立（不影响半屏）' : '全局同步（半屏/全屏/竖屏）')
                    .fontSize(10.5)
                    .fontColor('#B3FFFFFF')
                    .layoutWeight(1)
                    .maxLines(1)
                  Text(this.isIndependentFsScale() ? '切回同步' : '仅调全屏')
                    .id(this.isLive ? 'live_layout_quick_scale_scope_btn' : 'player_layout_quick_scale_scope_btn')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.isIndependentFsScale() ? '#FFFFFF' : Tokens.accent)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.isIndependentFsScale() ? Tokens.accent : '#29FB7299')
                    .onClick(() => {
                      const nextIndep: boolean = !this.isIndependentFsScale();
                      Haptics.tick();
                      this.save((c: AppSettings) => {
                        c.playerLayout.fsControlScalePct = nextIndep
                          ? c.playerLayout.controlScalePct
                          : FS_CTRL_SCALE_FOLLOW;
                      });
                      Toast.playerInfo(nextIndep ? '已切换为仅调节全屏按键大小' : '已恢复全局同步按键大小');
                    })
                }
                .width('100%')
                .height(30)
                .alignItems(VerticalAlign.Center)
              }

              // 0.5 按键底框样式（胶囊底框 / 无底框极简）
              Row({ space: 6 }) {
                Text('按键外观')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Text(this.layout().controlChromeStyle === 'minimal' ? '无底框极简（减少遮挡）' : '胶囊底框（默认）')
                  .fontSize(11)
                  .fontColor('#B3FFFFFF')
                  .layoutWeight(1)
                  .maxLines(1)
                Text(this.layout().controlChromeStyle === 'minimal' ? '切回底框' : '无底框极简')
                  .id(this.isLive ? 'live_layout_quick_chrome_toggle' : 'player_layout_quick_chrome_toggle')
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.layout().controlChromeStyle === 'minimal' ? '#FFFFFF' : Tokens.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.layout().controlChromeStyle === 'minimal' ? Tokens.accent : '#29FB7299')
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => {
                      c.playerLayout.controlChromeStyle = c.playerLayout.controlChromeStyle === 'minimal' ? 'pill' : 'minimal';
                    });
                  })
              }
              .width('100%')
              .height(30)
              .alignItems(VerticalAlign.Center)

              // 1. 顶栏距顶
              Row({ space: 6 }) {
                Text('顶栏距顶')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Slider({
                  value: this.effectiveTopPad(),
                  min: FS_TOP_PAD_MIN,
                  max: FS_TOP_PAD_MAX,
                  step: 1
                })
                  .id(this.isLive ? 'live_layout_quick_top_slider' : 'player_layout_quick_top_slider')
                  .layoutWeight(1)
                  .height(30)
                  .selectedColor(Tokens.accent)
                  .trackColor('#40FFFFFF')
                  .blockColor('#FFFFFF')
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.playerLayout.fsTopBarPadVp = Math.round(v); });
                  })
                Text(this.layout().fsTopBarPadVp < 0 ? '自动' : (this.layout().fsTopBarPadVp + 'vp'))
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                  .width(36)
                  .textAlign(TextAlign.End)
                  .onClick(() => {
                    Haptics.tick();
                    this.save((c: AppSettings) => {
                      c.playerLayout.fsTopBarPadVp = c.playerLayout.fsTopBarPadVp < 0 ? 10 : FS_TOP_PAD_AUTO;
                    });
                  })
              }
              .width('100%')
              .height(32)
              .alignItems(VerticalAlign.Center)

              // 2. 底栏距底
              Row({ space: 6 }) {
                Text('底栏距底')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Slider({
                  value: this.layout().fsBottomPadVp,
                  min: FS_BOTTOM_PAD_MIN,
                  max: FS_BOTTOM_PAD_MAX,
                  step: 1
                })
                  .layoutWeight(1)
                  .height(30)
                  .selectedColor(Tokens.accent)
                  .trackColor('#40FFFFFF')
                  .blockColor('#FFFFFF')
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.playerLayout.fsBottomPadVp = Math.round(v); });
                  })
                Text(this.layout().fsBottomPadVp + 'vp')
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                  .width(36)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .height(32)
              .alignItems(VerticalAlign.Center)

              // 3. 左右边距（顶/底同步快调）
              Row({ space: 6 }) {
                Text('左右边距')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Slider({
                  value: this.layout().fsTopSidePadVp,
                  min: FS_SIDE_PAD_MIN,
                  max: FS_SIDE_PAD_MAX,
                  step: 1
                })
                  .layoutWeight(1)
                  .height(30)
                  .selectedColor(Tokens.accent)
                  .trackColor('#40FFFFFF')
                  .blockColor('#FFFFFF')
                  .onChange((v: number) => {
                    const side: number = Math.round(v);
                    this.save((c: AppSettings) => {
                      c.playerLayout.fsTopSidePadVp = side;
                      c.playerLayout.fsBottomSidePadVp = side;
                    });
                  })
                Text(this.layout().fsTopSidePadVp + 'vp')
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                  .width(36)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .height(32)
              .alignItems(VerticalAlign.Center)

              // 4. 锁屏高度
              Row({ space: 6 }) {
                Text('锁屏高度')
                  .fontSize(11.5)
                  .fontColor('#E6FFFFFF')
                  .width(54)
                  .flexShrink(0)
                Slider({
                  value: this.layout().lockBtnPosY,
                  min: LOCK_POS_Y_MIN,
                  max: LOCK_POS_Y_MAX,
                  step: 1
                })
                  .layoutWeight(1)
                  .height(30)
                  .selectedColor(Tokens.accent)
                  .trackColor('#40FFFFFF')
                  .blockColor('#FFFFFF')
                  .onChange((v: number) => {
                    this.save((c: AppSettings) => { c.playerLayout.lockBtnPosY = Math.round(v); });
                  })
                Text(this.layout().lockBtnPosY + '%')
                  .fontSize(10.5)
                  .fontColor(Tokens.accent)
                  .width(36)
                  .textAlign(TextAlign.End)
              }
              .width('100%')
              .height(32)
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({ maxHeight: Math.max(138, this.cardMaxHeight() - 78) })
          .scrollBar(BarState.Off)
        }
        .id(this.isLive ? 'live_layout_quick_overlay' : 'player_layout_quick_overlay')
        .width(this.cardWidth())
        .padding({ left: 13, right: 13, top: 10, bottom: 10 })
        .borderRadius(Tokens.rLg)
        .backgroundColor('#E6111827')
        .border({ width: 0.8, color: '#45FFFFFF' })
        .shadow({ radius: 18, color: '#80000000', offsetY: 6 })
        .onClick(() => {})
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}
