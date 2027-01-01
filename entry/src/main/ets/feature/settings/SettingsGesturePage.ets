import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SmartGrip } from '../../common/SmartGrip';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore, applyGesturePresetTo, gesturePresetDisplayName } from '../../core/storage/PrefsStore';
import { formatLongPressHudSummary } from '../player/PlayerLongPressHudPolicy';
import {
  PinchFullscreenMode,
  formatPinchFullscreenToast,
  formatPinchGestureSummaryText,
  normalizePinchFullscreenMode
} from '../player/PlayerPinchFullscreenRules';
import {
  SEEK_PREVIEW_STYLE_CENTER,
  SEEK_PREVIEW_STYLE_FOLLOW_BAR,
  SLIDE_SEEK_STEP_SEC_OPTIONS,
  normalizeSeekPreviewStyle,
  normalizeSlideSeekStepSec,
  seekPreviewStyleOptionDesc,
  seekPreviewStyleOptionLabel,
  seekPreviewStyleShortLabel,
  seekPreviewStyleToastText,
  slideSeekStepOptionDesc,
  slideSeekStepOptionLabel,
  slideSeekStepShortLabel,
  slideSeekStepToastText
} from '../player/PlayerSeekPreviewRules';
import {
  VOLUME_SLIDE_SENSITIVITY_MODES,
  normalizeVolumeSlideSensitivity,
  volumeSlideSensitivityDesc,
  volumeSlideSensitivityLabel,
  volumeSlideSensitivityShortLabel,
  volumeSlideSensitivityToastText
} from '../player/PlayerVolumeRules';
import {
  StoryTapMode,
  normalizeStoryTapMode,
  storyGestureHelpImmersiveSummary,
  storyHasGestureImmersiveEntry,
  storyTapModeOptionDesc,
  storyTapModeOptionLabel,
  storyTapModeSettingSubtitle,
  storyTapModeShortLabel,
  storyTapModeSwitchToast
} from '../story/StoryTapModePolicy';
import { LongPressHudConfigSheet } from './LongPressHudConfigSheet';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import { formatCenterSwipeFsToast } from './SettingsSearchRules';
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
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';

const GESTURE_PRESET_OPTS: PickOption[] = [
  { id: 'bili', label: 'Bilibili 经典', desc: '双击播放/暂停，左亮右音，中区上滑全屏，长按 2x，整段横滑' },
  { id: 'piliplus', label: 'PiliPlus 全能', desc: '三区双击 ±10s 累加，中区下滑进全屏，长按上滑锁速+左右调速，PiliPlus 缩放' },
  { id: 'pilinara', label: 'PiliNara 防误触精修', desc: '三区双击累加，中区上滑全屏松手触发防误触，横滑上滑取消，长按锁速/调速' },
  { id: 'bilipai', label: 'BiliPai 现代跟手', desc: '双击暂停，中区上滑即刻全屏，0.35s 极速长按 2x + 左右调速，90s 精准横滑' },
  { id: 'biliyou', label: 'BiliYou 精准长视频', desc: '三区双击 ±10s，固定 60s 精细横滑 + 上滑取消，关闭中区全屏杜绝误触' },
  { id: 'youtube', label: 'YouTube 风格', desc: '三区双击累加 ±10s，中区上滑全屏，0.3s 极速长按 2x，90s 横滑' },
  { id: 'onehand', label: '单手智感握持（BalaBala 专属）', desc: '联动鸿蒙智感握姿，大拇指侧竖滑直接调音量、对侧调亮度，单手全操控' },
  { id: 'speed3x', label: '极速刷片 3x', desc: '三区双击 ±15s 累加，0.3s 极速长按直冲 3.0x + 上滑锁速 + 左右调速' },
  { id: 'minimal', label: '极简防误触', desc: '仅保留单击控条与双击播放/暂停，关闭所有滑动、长按与双指缩放' }
];

const CENTER_SWIPE_FS_OPTS: PickOption[] = [
  { id: 'up_enter', label: '上滑进入全屏 / 下滑退出全屏', desc: '主流直觉风格（PiliNara / BiliPai / YouTube）' },
  { id: 'down_enter_up_exit', label: '下滑进入全屏 / 上滑退出全屏', desc: '反向单手顺手风格（下滑展开全屏，上滑收回退出）' },
  { id: 'down_enter', label: '下滑进入全屏 / 下滑退出全屏', desc: 'PiliPlus 经典单向顺手风格' },
  { id: 'off', label: '关闭中区竖滑全屏', desc: '整屏保持左/右二分，避免误触全屏（BiliYou 风格）' }
];

const DBL_TAP_OPTS: PickOption[] = [
  { id: 'play_pause', label: '播放 / 暂停', desc: '双击画面任意处切换播放与暂停' },
  { id: 'seek_10', label: '左快退 10s / 中暂停 / 右快进 10s', desc: '分三区双击，快速跳过片段' },
  { id: 'none', label: '关闭', desc: '禁用双击画面手势' }
];

const DBL_SEEK_SEC_OPTS: PickOption[] = [
  { id: '5', label: '5 秒' },
  { id: '10', label: '10 秒（默认）' },
  { id: '15', label: '15 秒' },
  { id: '30', label: '30 秒' }
];

const SEEK_RANGE_OPTS: PickOption[] = [
  { id: 'full', label: '自适应阻尼（默认）', desc: '按视频时长平滑阻尼自适应，小幅微调细腻、长视频不易过冲' },
  { id: '30', label: '30 秒', desc: '超精细微调，横滑一屏 ±30 秒' },
  { id: '60', label: '60 秒', desc: '精细微调，横滑一屏 ±60 秒' },
  { id: '90', label: '90 秒', desc: '横滑一屏 ±90 秒' },
  { id: '180', label: '180 秒', desc: '长视频适用，横滑一屏 ±3 分钟' }
];

const SEEK_PREVIEW_STYLE_OPTS: PickOption[] = [
  {
    id: SEEK_PREVIEW_STYLE_FOLLOW_BAR,
    label: seekPreviewStyleOptionLabel(SEEK_PREVIEW_STYLE_FOLLOW_BAR),
    desc: seekPreviewStyleOptionDesc(SEEK_PREVIEW_STYLE_FOLLOW_BAR)
  },
  {
    id: SEEK_PREVIEW_STYLE_CENTER,
    label: seekPreviewStyleOptionLabel(SEEK_PREVIEW_STYLE_CENTER),
    desc: seekPreviewStyleOptionDesc(SEEK_PREVIEW_STYLE_CENTER)
  }
];

const SLIDE_SEEK_STEP_OPTS: PickOption[] = SLIDE_SEEK_STEP_SEC_OPTIONS.map((sec: number): PickOption => ({
  id: String(sec),
  label: slideSeekStepOptionLabel(sec),
  desc: slideSeekStepOptionDesc(sec)
}));

const VERT_GESTURE_OPTS: PickOption[] = [
  { id: 'left_bright_right_vol', label: '左半屏亮度 / 右半屏音量' },
  { id: 'left_vol_right_bright', label: '左半屏音量 / 右半屏亮度' },
  { id: 'off', label: '关闭竖向滑动手势' }
];

const VOL_SLIDE_SENSITIVITY_OPTS: PickOption[] = VOLUME_SLIDE_SENSITIVITY_MODES.map((id: string): PickOption => ({
  id: id,
  label: volumeSlideSensitivityLabel(id),
  desc: volumeSlideSensitivityDesc(id)
}));

const LONG_SPEED_OPTS: PickOption[] = [
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2x' },
  { id: '3', label: '3x' }
];

const LONG_DELAY_OPTS: PickOption[] = [
  { id: '300', label: '0.3 秒（极速）' },
  { id: '350', label: '0.35 秒（跟手）' },
  { id: '400', label: '0.4 秒（PiliPlus）' },
  { id: '450', label: '0.45 秒（均衡）' },
  { id: '500', label: '0.5 秒（经典）' },
  { id: '800', label: '0.8 秒（防误触）' }
];

const PINCH_MODE_OPTS: PickOption[] = [
  { id: 'free', label: '自由缩放（0.25x~4x · 可平移）', desc: '支持缩小至 0.25x 与放大至 4x，缩放后均可单指拖动平移，退出全屏自动复位' },
  { id: 'piliplus', label: 'PiliPlus（还原按钮）', desc: '缩小或放大画面后支持单指平移，并在屏幕常驻显示一键「还原」胶囊按钮' }
];

const PINCH_FULLSCREEN_OPTS: PickOption[] = [
  {
    id: 'large_screen',
    label: '平板 / 大屏启用（默认）',
    desc: '平板、2in1 与折叠屏展开态支持非全屏双指外扩进全屏、全屏未缩放时双指捏合退全屏；全屏外扩与已缩放态继续保留画面缩放，直板手机保持原有缩放'
  },
  {
    id: 'all',
    label: '所有设备启用',
    desc: '手机与平板 / 折叠屏均支持非全屏双指外扩进全屏、全屏未缩放时双指捏合退全屏；全屏外扩与已缩放态继续保留画面缩放'
  },
  {
    id: 'off',
    label: '关闭（仅画面缩放）',
    desc: '完全保持原有 0.25x~4x 双指画面缩放，不通过双指捏合进退全屏'
  }
];

const SPEED_LOCK_HINT_OPTS: PickOption[] = [
  { id: 'pill_keep', label: '顶部恢复按钮（常驻）', desc: '默认：上滑锁定后顶部常驻「锁定 x · 恢复」胶囊（单提示），点按即可一键恢复原速' },
  { id: 'pill_auto_hide', label: '顶部恢复按钮（1 秒后隐藏）', desc: '上滑锁定后顶部「锁定 x · 恢复」胶囊约 0.9 秒自动隐藏（单提示），减少画面遮挡' },
  { id: 'toast_only', label: '仅底部轻提示（关闭顶部框）', desc: '关闭顶部「锁定 x · 恢复」浮层，仅弹出与点击选倍速一致的底部轻提示，不遮挡顶部区域' }
];

const SPEED_LOCK_UNLOCK_OPTS: PickOption[] = [
  { id: 'long_press', label: '长按松手取消（默认）', desc: '保留原有交互：锁定倍速后再次长按松手即可恢复原倍速，上滑可重新锁定' },
  { id: 'slide_up', label: '长按上滑取消锁定', desc: '与上滑锁速逻辑动效一致：锁定倍速后长按上滑松手恢复原倍速，仅长按左右滑仍保持锁定' },
  { id: 'slide_down', label: '长按下滑取消锁定', desc: '与上滑锁速对称的反向动效：锁定倍速后长按下滑松手恢复原倍速，仅长按左右滑仍保持锁定' }
];

const STORY_TAP_MODE_OPTS: PickOption[] = [
  {
    id: 'classic',
    label: storyTapModeOptionLabel('classic'),
    desc: storyTapModeOptionDesc('classic')
  },
  {
    id: 'pure_toggle',
    label: storyTapModeOptionLabel('pure_toggle'),
    desc: storyTapModeOptionDesc('pure_toggle')
  }
];

function optLabel(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return opts.length > 0 ? opts[0].label : '';
}

/**
 * 手势操控二级页：
 * - 专注手势交互（9 套预设、双击、横竖滑、长按调速锁速、双指缩放与智感握姿）；
 * - 进度条显隐与贴底位置已统一归口「播放设置」，本页仅保留快捷跳转入口，消除双处重复；
 * - 竖向滑动手势关闭时联动置灰亮度/音量/单手自适应子开关。
 */
@Component
export struct SettingsGesturePage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_gesture');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('smartGripStatus') smartGripStatus: string = '';
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private highlightAnchor: string = '';
  @State private entered: boolean = true;

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private slideCardY: number = -1;
  private seekPreviewStyleRowY: number = -1;
  private slideSeekStepRowY: number = -1;
  private centerSwipeFsRowY: number = -1;
  private volumeSlideSensRowY: number = -1;
  private longZoomCardY: number = -1;
  private longPressHideControlsRowY: number = -1;
  private longPressHudRowY: number = -1;
  private pinchFsRowY: number = -1;
  private pinchZoomRowY: number = -1;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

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
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void, markCustom: boolean = true): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    if (markCustom) {
      s.gesturePreset = 'custom';
    }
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

  private tryScrollSlideRowAnchor(): void {
    if (this.anchorScrolled || this.slideCardY < 0) {
      return;
    }
    if (this.anchorId === 'seek_preview_style' && this.seekPreviewStyleRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.slideCardY + this.seekPreviewStyleRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'slide_seek_step' && this.slideSeekStepRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.slideCardY + this.slideSeekStepRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'center_swipe_fs' && this.centerSwipeFsRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.slideCardY + this.centerSwipeFsRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'volume_slide_sensitivity' && this.volumeSlideSensRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.slideCardY + this.volumeSlideSensRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private tryScrollLongZoomRowAnchor(): void {
    if (this.anchorScrolled || this.longZoomCardY < 0) {
      return;
    }
    if (this.anchorId === 'long_press_hide_controls' && this.longPressHideControlsRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.longZoomCardY + this.longPressHideControlsRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'long_press_hud' && this.longPressHudRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.longZoomCardY + this.longPressHudRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'pinch_fullscreen' && this.pinchFsRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.longZoomCardY + this.pinchFsRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    } else if (this.anchorId === 'pinch_zoom' && this.pinchZoomRowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.longZoomCardY + this.pinchZoomRowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private longPressHudSummaryText(): string {
    return formatLongPressHudSummary(
      this.cfg.longPressHudScalePct,
      this.cfg.longPressHudShowSpeeds,
      this.cfg.longPressHudShowHint,
      this.cfg.longPressHudAutoHideMode,
      this.cfg.longPressHudAutoHideMs
    );
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.sheetOpen = true;
  }

  private presetName(): string {
    return gesturePresetDisplayName(this.cfg.gesturePreset);
  }

  private progressSummaryText(): string {
    if (this.cfg.hidePlayerProgressBar) {
      return '完全隐藏';
    }
    if (!this.cfg.hiddenBottomProgress) {
      return '仅控条显示';
    }
    return this.cfg.portraitFsProgressPos === 'safe' ? '常显细条 · 避让安全区' : '常显细条 · 贴紧底边';
  }

  @Builder
  gestureSheet() {
    if (this.sheetKind === 'preset') {
      OptionSheetContent({
        title: '手势方案（集各家之长）',
        options: GESTURE_PRESET_OPTS,
        selectedId: this.cfg.gesturePreset,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { applyGesturePresetTo(c, id); }, false);
          if (id === 'onehand') {
            SmartGrip.setEnabled(true);
          }
          this.sheetOpen = false;
          Toast.ok('已应用「' + optLabel(GESTURE_PRESET_OPTS, id) + '」方案');
        }
      })
    } else if (this.sheetKind === 'centerFs') {
      OptionSheetContent({
        title: '下拉 / 上滑进退全屏（中区竖滑）',
        options: CENTER_SWIPE_FS_OPTS,
        selectedId: this.cfg.centerSwipeFullscreen,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.centerSwipeFullscreen = id; });
          this.sheetOpen = false;
          Toast.ok(formatCenterSwipeFsToast(id));
        }
      })
        .id('settings_gesture_center_fs_sheet')
    } else if (this.sheetKind === 'dblTap') {
      OptionSheetContent({
        title: '双击屏幕',
        options: DBL_TAP_OPTS,
        selectedId: this.cfg.doubleTapAction,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.doubleTapAction = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'dblSeekSec') {
      OptionSheetContent({
        title: '双击快进/快退时长',
        options: DBL_SEEK_SEC_OPTS,
        selectedId: String(this.cfg.doubleTapSeekSec),
        onPick: (id: string) => {
          const sec: number = Number(id);
          this.save((c: AppSettings) => { c.doubleTapSeekSec = Number.isFinite(sec) ? sec : 10; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'seekRange') {
      OptionSheetContent({
        title: '滑动快进/快退时长',
        options: SEEK_RANGE_OPTS,
        selectedId: this.cfg.slideSeekRange,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.slideSeekRange = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'seekPreviewStyle') {
      OptionSheetContent({
        title: '进度拖动缩略图预览样式',
        options: SEEK_PREVIEW_STYLE_OPTS,
        selectedId: normalizeSeekPreviewStyle(this.cfg.seekPreviewStyle),
        onPick: (id: string) => {
          const normalized: string = normalizeSeekPreviewStyle(id);
          this.save((c: AppSettings) => { c.seekPreviewStyle = normalized; }, false);
          this.sheetOpen = false;
          Toast.ok(seekPreviewStyleToastText(normalized));
        }
      })
        .id('settings_gesture_seek_preview_style_sheet')
    } else if (this.sheetKind === 'slideSeekStep') {
      OptionSheetContent({
        title: '横向滑动快进步进',
        options: SLIDE_SEEK_STEP_OPTS,
        selectedId: String(normalizeSlideSeekStepSec(this.cfg.slideSeekStepSec)),
        onPick: (id: string) => {
          const normalized: number = normalizeSlideSeekStepSec(Number(id));
          this.save((c: AppSettings) => { c.slideSeekStepSec = normalized; }, false);
          this.sheetOpen = false;
          Toast.ok(slideSeekStepToastText(normalized));
        }
      })
        .id('settings_gesture_slide_seek_step_sheet')
    } else if (this.sheetKind === 'vert') {
      OptionSheetContent({
        title: '竖向滑动手势',
        options: VERT_GESTURE_OPTS,
        selectedId: this.cfg.verticalGestureMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.verticalGestureMode = id; }, false);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'volSlideSens') {
      OptionSheetContent({
        title: '滑动调节音量灵敏度',
        options: VOL_SLIDE_SENSITIVITY_OPTS,
        selectedId: normalizeVolumeSlideSensitivity(this.cfg.volumeSlideSensitivity),
        onPick: (id: string) => {
          const normalized: string = normalizeVolumeSlideSensitivity(id);
          this.save((c: AppSettings) => { c.volumeSlideSensitivity = normalized; }, false);
          this.sheetOpen = false;
          Toast.ok(volumeSlideSensitivityToastText(normalized));
        }
      })
        .id('settings_gesture_volume_slide_sensitivity_sheet')
    } else if (this.sheetKind === 'longSpeed') {
      OptionSheetContent({
        title: '长按倍速',
        options: LONG_SPEED_OPTS,
        selectedId: String(this.cfg.longPressSpeed),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.longPressSpeed = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'longDelay') {
      OptionSheetContent({
        title: '长按触发延迟',
        options: LONG_DELAY_OPTS,
        selectedId: String(this.cfg.longPressDelayMs),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.longPressDelayMs = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'speedLockHint') {
      OptionSheetContent({
        title: '倍速锁定提示样式',
        options: SPEED_LOCK_HINT_OPTS,
        selectedId: this.cfg.speedLockHintMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.speedLockHintMode = id;
            c.speedLockPillAutoHide = id === 'pill_auto_hide';
          }, false);
          this.sheetOpen = false;
        }
      })
        .id('settings_gesture_speed_lock_hint_sheet')
    } else if (this.sheetKind === 'longPressHud') {
      LongPressHudConfigSheet({
        slideSpeedEnabled: this.cfg.longPressSlideSpeed,
        slideUpLockEnabled: this.cfg.longPressSlideUpLock,
        onChanged: () => {
          this.syncFromStore();
        }
      })
    } else if (this.sheetKind === 'speedLockUnlock') {
      OptionSheetContent({
        title: '倍速锁定取消方式',
        options: SPEED_LOCK_UNLOCK_OPTS,
        selectedId: this.cfg.speedLockUnlockMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.speedLockUnlockMode = id; }, false);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'storyTapMode') {
      OptionSheetContent({
        title: 'Story 竖屏点击手势',
        options: STORY_TAP_MODE_OPTS,
        selectedId: normalizeStoryTapMode(this.cfg.storyTapMode),
        onPick: (id: string) => {
          const nextMode: StoryTapMode = normalizeStoryTapMode(id);
          this.save((c: AppSettings) => {
            c.storyTapMode = nextMode;
            if (!storyHasGestureImmersiveEntry(c.storyTwoFingerImmersive, nextMode)) {
              c.storyHideImmersiveBtn = false;
            }
          }, false);
          this.sheetOpen = false;
          Toast.ok(storyTapModeSwitchToast(nextMode));
        }
      })
        .id('settings_gesture_story_tap_mode_sheet')
    } else if (this.sheetKind === 'pinchFullscreen') {
      OptionSheetContent({
        title: '双指放大进退全屏',
        options: PINCH_FULLSCREEN_OPTS,
        selectedId: normalizePinchFullscreenMode(this.cfg.pinchFullscreenMode),
        onPick: (id: string) => {
          const nextMode: PinchFullscreenMode = normalizePinchFullscreenMode(id);
          this.save((c: AppSettings) => { c.pinchFullscreenMode = nextMode; }, false);
          this.sheetOpen = false;
          Toast.ok(formatPinchFullscreenToast(nextMode));
        }
      })
        .id('settings_gesture_pinch_fullscreen_sheet')
    } else {
      OptionSheetContent({
        title: '双指缩放模式',
        options: PINCH_MODE_OPTS,
        selectedId: this.cfg.pinchZoomMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.pinchZoomMode = id; });
          this.sheetOpen = false;
        }
      })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '手势操控',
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
              label: '交互方案',
              entered: this.entered,
              distanceVp: this.cardDist('g_preset', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_preset', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.wand_and_stars'),
                title: '手势方案',
                subtitle: '预设一键切换；改动任一分项后会变成「自定义」',
                valueText: this.presetName(),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset', 40),
                onTap: () => { this.openSheet('preset'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_tap'),
                title: '双击屏幕',
                valueText: optLabel(DBL_TAP_OPTS, this.cfg.doubleTapAction),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset', 40),
                onTap: () => { this.openSheet('dblTap'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '双击暂停不呼出控制栏',
                subtitle: '双击画面或按空格键暂停/续播时不呼出控制栏、侧边按钮与中央暂停键（单击仍可唤出）',
                isOn: this.cfg.doubleTapSilentPause,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.doubleTapSilentPause = v; }, false); }
              })
                .id('settings_gesture_double_tap_silent_pause_toggle')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.goforward_10'),
                title: '双击快进/快退时长',
                subtitle: '三区双击时左右两侧快退/快进的秒数',
                valueText: this.cfg.doubleTapSeekSec + ' 秒',
                showArrow: false,
                disabled: this.cfg.doubleTapAction !== 'seek_10',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset', 40),
                onTap: () => { this.openSheet('dblSeekSec'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.fast_forward'),
                title: '双击连续累加跳转',
                subtitle: '0.85 秒内连续双击自动累加（-10s → -20s → -30s）并显示侧边角标',
                isOn: this.cfg.doubleTapStackSeek,
                disabled: this.cfg.doubleTapAction !== 'seek_10',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.doubleTapStackSeek = v; }); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'preset', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_preset', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_preset')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_preset', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_preset', n);
              this.recordAnchor('preset', n);
            })

            SettingsGroupTitle({
              label: '滑动与点击',
              entered: this.entered,
              distanceVp: this.cardDist('g_slide', 160)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_slide', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_left_arrow_right'),
                title: '滑动调节播放进度',
                subtitle: '画面横向滑动调节播放进度',
                isOn: this.cfg.slideSeekOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.slideSeekOn = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.goforward_30'),
                title: '滑动快进/快退时长',
                subtitle: '横向滑满一屏对应的快进/快退量（角落起手不触发）',
                valueText: optLabel(SEEK_RANGE_OPTS, this.cfg.slideSeekRange),
                showArrow: false,
                disabled: !this.cfg.slideSeekOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('seekRange'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.goforward_10'),
                title: '横向滑动快进步进',
                subtitle: '横向滑动画面时的时间步进粒度（可选 1 秒精细连续 / 5 秒步进 / 10 秒步进；直接拖进度条保持精细）',
                valueText: slideSeekStepShortLabel(this.cfg.slideSeekStepSec),
                showArrow: false,
                disabled: !this.cfg.slideSeekOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('slideSeekStep'); }
              })
                .id('settings_gesture_slide_seek_step')
                .backgroundColor(this.highlightAnchor === 'slide_seek_step' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.slideSeekStepRowY = rowY;
                    this.tryScrollSlideRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.rectangle_on_rectangle'),
                title: '进度拖动缩略图预览样式',
                subtitle: '横滑或拖动进度条时优先贴在进度条上方随手指展示缩略图与实时时间码（无帧降级仅时间码），或切回经典居中样式',
                valueText: seekPreviewStyleShortLabel(this.cfg.seekPreviewStyle),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('seekPreviewStyle'); }
              })
                .id('settings_gesture_seek_preview_style')
                .backgroundColor(this.highlightAnchor === 'seek_preview_style' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.seekPreviewStyleRowY = rowY;
                    this.tryScrollSlideRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_counterclockwise'),
                title: '横滑 / 拖进度条上滑取消跳转',
                subtitle: '横滑或直接拖动进度条时手指上滑即可显示取消态，松手安全淡出并回到原进度',
                isOn: this.cfg.slideSeekCancelUp,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.slideSeekCancelUp = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.a_4d_vibration'),
                title: '进度调节震感反馈',
                subtitle: !this.cfg.haptics
                  ? '需先在「外观设置 → 触感反馈」开启「震动反馈」总开关'
                  : (!this.cfg.slideSeekOn
                    ? '画面横滑已关闭，当前仅拖动进度条与 Story 竖屏生效（与「外观设置」同步）'
                    : '横向滑动画面或拖动进度条调节播放进度时按刻度触发线性马达震动（与「外观设置」同步）'),
                isOn: this.cfg.seekHaptics,
                disabled: !this.cfg.haptics,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.seekHaptics = v; }, false); }
              })
                .id('settings_gesture_seek_haptics_toggle')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '下拉 / 上滑进退全屏（中区竖滑）',
                subtitle: '画面中间 1/3 区域上下滑快速进退全屏；选择「下滑进入全屏」即可下拉全屏',
                valueText: optLabel(CENTER_SWIPE_FS_OPTS, this.cfg.centerSwipeFullscreen),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('centerFs'); }
              })
                .id('settings_gesture_center_swipe_fs')
                .backgroundColor(this.highlightAnchor === 'center_swipe_fs' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.centerSwipeFsRowY = rowY;
                    this.tryScrollSlideRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.hand_point_up_tap'),
                title: '松手触发全屏切换',
                subtitle: '滑到阈值松手生效，拉回取消',
                isOn: this.cfg.swipeFullscreenOnRelease,
                disabled: this.cfg.centerSwipeFullscreen === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.swipeFullscreenOnRelease = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_rotate'),
                title: '横屏全屏下拉切竖屏全屏',
                subtitle: '开启后在横屏全屏画面中区下滑切换为竖屏全屏（再次下滑退出全屏）；关闭保持原下滑直接退出全屏',
                isOn: this.cfg.landscapeFsSwipeDownPortrait,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.landscapeFsSwipeDownPortrait = v; }, false); }
              })
                .id('settings_gesture_landscape_fs_swipe_down_portrait')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                title: '半屏下拉进入竖屏观看',
                subtitle: this.cfg.centerSwipeFullscreen === 'up_enter'
                  ? '普通播放横屏/竖屏视频时，下拉顶缘拉手或信息区（竖屏拉满后继续下拉）或于画面中区下拉直接进入 Story 竖屏观看（无需开启 Story 自动模式，与「竖屏刷」按钮共存）'
                  : (this.cfg.centerSwipeFullscreen === 'off'
                    ? '当前已关闭画面中区竖滑全屏，仍可通过信息区顶缘下拉按钮或竖屏拉满后继续下拉进入 Story 竖屏观看'
                    : '当前画面中区下滑已用于进入全屏，仍可通过信息区顶缘下拉按钮或竖屏拉满后继续下拉进入 Story 竖屏观看'),
                isOn: this.cfg.playerSwipeDownStory,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.playerSwipeDownStory = v; }, false); }
              })
                .id('settings_gesture_swipe_down_story')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.adapt_window_height'),
                title: '评论区上下滑动收起/展开视频',
                subtitle: '视频暂停时在评论区上滑可跟手缩小收起视频，下滑至顶部自动放大恢复（与「播放设置」同步；关闭后仅保留手动「收起/展开视频」按钮）',
                isOn: this.cfg.playerCommentSwipeCollapse,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerCommentSwipeCollapse = v; }, false);
                  Toast.ok(v ? '已开启评论区上下滑动收起/展开视频' : '已关闭评论区上下滑动改变视频大小（保留手动收起按钮）');
                }
              })
                .id('settings_gesture_comment_swipe_collapse_toggle')
              if (this.cfg.playerCommentSwipeCollapse) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.uiwindow_split_1x2'),
                  title: '滑动松手支持半展开停靠',
                  subtitle: '视频暂停时评论区慢滑松手后可平滑停靠在半展开位置（与「播放设置」同步，快滑仍可一键全收起/全展开；关闭后恢复两态吸附）',
                  isOn: this.cfg.playerCommentSwipeFreeDock,
                  showNewBadge: isSettingNewBadgeActive('comment_swipe_free_dock', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_gesture_comment_swipe_free_dock',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_slide', 200),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerCommentSwipeFreeDock = v; }, false);
                    Toast.ok(v ? '已开启暂停态半展开停靠' : '已切换为全展开/全收起两态吸附');
                  }
                })
                  .id('settings_gesture_comment_swipe_free_dock_toggle')
              }
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '竖屏视频下拉放大视频区域',
                subtitle: '普通播放页观看竖屏/方形视频时，拖动顶缘拉手或下拉信息区可放大至满宽（左右顶边），继续下拉可进 Story，上滑恢复 16:9（与「播放设置」同步）',
                isOn: this.cfg.portraitVideoPullExpand,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.portraitVideoPullExpand = v; }, false);
                  Toast.ok(v ? '已开启竖屏视频下拉放大视频区域' : '已关闭竖屏视频下拉放大');
                }
              })
                .id('settings_gesture_portrait_pull_expand_toggle')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '竖向滑动手势',
                subtitle: '上下滑动的动作分配（改它不影响手势方案）',
                valueText: optLabel(VERT_GESTURE_OPTS, this.cfg.verticalGestureMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('vert'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.sun_max'),
                title: '竖向滑动调节亮度',
                subtitle: this.cfg.verticalGestureMode === 'off'
                  ? '需先在上方开启「竖向滑动手势」'
                  : '在亮度对应侧上下滑动调节屏幕亮度',
                isOn: this.cfg.leftSlideBrightness,
                disabled: this.cfg.verticalGestureMode === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.leftSlideBrightness = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.a_4d_vibration'),
                title: '亮度调节震感反馈',
                subtitle: !this.cfg.haptics
                  ? '需先在「外观设置 → 触感反馈」开启「震动反馈」总开关'
                  : (this.cfg.verticalGestureMode === 'off' || !this.cfg.leftSlideBrightness
                    ? '需先开启上方「竖向滑动手势」与「竖向滑动调节亮度」'
                    : '上下滑动调节屏幕亮度时按刻度触发线性马达震动（与「外观设置」同步）'),
                isOn: this.cfg.brightnessHaptics,
                disabled: !this.cfg.haptics || this.cfg.verticalGestureMode === 'off' || !this.cfg.leftSlideBrightness,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.brightnessHaptics = v; }, false); }
              })
                .id('settings_gesture_brightness_haptics_toggle')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.speaker_wave_2'),
                title: '竖向滑动调节音量',
                subtitle: this.cfg.verticalGestureMode === 'off'
                  ? '需先在上方开启「竖向滑动手势」'
                  : '在音量对应侧上下滑动无极调节媒体音量（0%~100% 连续跟手）',
                isOn: this.cfg.rightSlideVolume,
                disabled: this.cfg.verticalGestureMode === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.rightSlideVolume = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.gauge_with_dots_needle_33percent'),
                title: '滑动调节音量灵敏度',
                subtitle: this.cfg.verticalGestureMode === 'off' || !this.cfg.rightSlideVolume
                  ? '需先开启上方「竖向滑动手势」与「竖向滑动调节音量」'
                  : '调节竖向滑动调音的变化幅度，与实体按键幅度有落差时可调高（播放页 / 直播 / Story 通用）',
                valueText: volumeSlideSensitivityShortLabel(this.cfg.volumeSlideSensitivity),
                showArrow: false,
                disabled: this.cfg.verticalGestureMode === 'off' || !this.cfg.rightSlideVolume,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => { this.openSheet('volSlideSens'); }
              })
                .id('settings_gesture_volume_slide_sensitivity')
                .backgroundColor(this.highlightAnchor === 'volume_slide_sensitivity' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.volumeSlideSensRowY = rowY;
                    this.tryScrollSlideRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.pause_circle'),
                title: '暂停时显示中央暂停图标',
                subtitle: '暂停时在画面中央显示大播放图标（与「播放设置」同步，普通播放页与 Story 竖屏生效）；关闭后中央保持无遮挡',
                isOn: this.cfg.centerPlayBtn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.centerPlayBtn = v; }, false); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_fill'),
                title: '中央播放按钮仅保留三角',
                subtitle: '关闭时保留圆形底圈/玻璃外圈（默认），开启后去掉外圈仅显示播放三角图标',
                isOn: this.cfg.centerPlayBtnMinimal,
                disabled: !this.cfg.centerPlayBtn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.centerPlayBtnMinimal = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.adapt_window_width'),
                title: '播放进度条显示与贴底位置',
                subtitle: '底部细进度条、完全隐藏进度条及竖屏全屏安全区位置已统一收归「播放设置」',
                valueText: this.progressSummaryText(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slide', 200),
                onTap: () => {
                  this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('screen_panel'));
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'slide' || this.highlightAnchor === 'seek_preview_style' || this.highlightAnchor === 'slide_seek_step' || this.highlightAnchor === 'center_swipe_fs' || this.highlightAnchor === 'volume_slide_sensitivity', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_slide', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_slide')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_slide', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_slide', n);
              this.recordAnchor('slide', n);
              const cardY: number = Number(n.position.y);
              if (Number.isFinite(cardY) && cardY >= 0) {
                this.slideCardY = cardY;
                this.tryScrollSlideRowAnchor();
              }
            })

            SettingsGroupTitle({
              label: '长按与缩放',
              entered: this.entered,
              distanceVp: this.cardDist('g_long_zoom', 320)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_long_zoom', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.bolt_fill'),
                title: '长按加速播放',
                subtitle: '按住画面时临时加速播放，松手恢复原倍速',
                isOn: this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressBoostOn = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.gauge_with_dots_needle_33percent'),
                title: '长按倍速',
                valueText: this.cfg.longPressSpeed + 'x',
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('longSpeed'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.timer'),
                title: '长按触发延迟',
                valueText: (this.cfg.longPressDelayMs / 1000).toFixed(2).replace(/0$/, '') + ' 秒',
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('longDelay'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.lock_fill'),
                title: '长按上滑锁定倍速',
                subtitle: '长按加速时手指向上滑动并松手即可保持当前倍速',
                isOn: this.cfg.longPressSlideUpLock,
                disabled: !this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressSlideUpLock = v; }); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.bell'),
                title: '倍速锁定提示样式',
                subtitle: '单提示防重：可选顶部常驻恢复按钮、1 秒自动隐藏，或关闭顶部框仅留底部轻提示',
                valueText: optLabel(SPEED_LOCK_HINT_OPTS, this.cfg.speedLockHintMode),
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn || !this.cfg.longPressSlideUpLock,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('speedLockHint'); }
              })
                .id('settings_gesture_speed_lock_hint_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.lock_open'),
                title: '倍速锁定取消方式',
                subtitle: '可选原长按松手取消，或动效一致的长按上滑/下滑取消锁定',
                valueText: optLabel(SPEED_LOCK_UNLOCK_OPTS, this.cfg.speedLockUnlockMode),
                showArrow: false,
                disabled: !this.cfg.longPressBoostOn || !this.cfg.longPressSlideUpLock,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('speedLockUnlock'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.slider_horizontal_2_square'),
                title: '长按左右滑动实时调速',
                subtitle: '长按加速不松手左右滑动，在 0.5x ~ 3.0x 间丝滑切换并带触感刻度',
                isOn: this.cfg.longPressSlideSpeed,
                disabled: !this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressSlideSpeed = v; }); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '长按倍速时自动隐藏控制栏',
                subtitle: '开启后（默认）长按倍速播放时自动收起顶底播放控制条，避免手势期间常驻遮挡画面；关闭可恢复原行为',
                isOn: this.cfg.longPressHideControls,
                disabled: !this.cfg.longPressBoostOn,
                showNewBadge: isSettingNewBadgeActive('long_press_hide_controls', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_long_press_hide_controls',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.longPressHideControls = v; }, false); }
              })
                .id('settings_gesture_long_press_hide_controls_row')
                .backgroundColor(this.highlightAnchor === 'long_press_hide_controls' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.longPressHideControlsRowY = rowY;
                    this.tryScrollLongZoomRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.textformat_size_square'),
                title: '长按倍速浮层样式与自动隐藏',
                subtitle: '调节长按倍速控件大小（60%~130%）、自定义显示内容（档位栏 / 操作提示），支持非全屏或全场景自动隐藏减少画面遮挡',
                valueText: this.longPressHudSummaryText(),
                showArrow: true,
                disabled: !this.cfg.longPressBoostOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('longPressHud'); }
              })
                .id('settings_gesture_long_press_hud_row')
                .backgroundColor(this.highlightAnchor === 'long_press_hud' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.longPressHudRowY = rowY;
                    this.tryScrollLongZoomRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '双指放大进退全屏',
                subtitle: '对齐官方 HD 手感：非全屏双指外扩放大进入全屏，全屏未缩放时双指捏合缩小退出全屏（全屏外扩与已缩放态继续保持画面缩放）',
                valueText: optLabel(PINCH_FULLSCREEN_OPTS, normalizePinchFullscreenMode(this.cfg.pinchFullscreenMode)),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('pinchFullscreen'); }
              })
                .id('settings_gesture_pinch_fullscreen')
                .backgroundColor(this.highlightAnchor === 'pinch_fullscreen' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.pinchFsRowY = rowY;
                    this.tryScrollLongZoomRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.hand_zoom_in'),
                title: '双指缩放',
                subtitle: '播放时双指捏合缩放画面（0.25x~4x），缩放后可单指拖动平移；关闭可防误触放大（仍可在工具箱手动调节）',
                isOn: this.cfg.pinchZoomOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.pinchZoomOn = v; }); }
              })
                .id('settings_gesture_pinch_zoom')
                .backgroundColor(this.highlightAnchor === 'pinch_zoom' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.pinchZoomRowY = rowY;
                    this.tryScrollLongZoomRowAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.aspectratio'),
                title: '双指缩放模式',
                subtitle: '自由缩放（可平移 / 退全屏复位）或 PiliPlus（还原按钮）',
                valueText: optLabel(PINCH_MODE_OPTS, this.cfg.pinchZoomMode),
                showArrow: false,
                disabled: !this.cfg.pinchZoomOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_long_zoom', 360),
                onTap: () => { this.openSheet('pinchMode'); }
              })
                .id('settings_gesture_pinch_mode')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'long_zoom' || this.highlightAnchor === 'long_press_hud' || this.highlightAnchor === 'pinch_fullscreen' || this.highlightAnchor === 'pinch_zoom', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_long_zoom', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_long_zoom')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_long_zoom', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_long_zoom', n);
              this.recordAnchor('long_zoom', n);
              const cardY: number = Number(n.position.y);
              if (Number.isFinite(cardY) && cardY >= 0) {
                this.longZoomCardY = cardY;
                this.tryScrollLongZoomRowAnchor();
              }
            })

            SettingsGroupTitle({
              label: 'Story 竖屏连刷',
              entered: this.entered,
              distanceVp: this.cardDist('g_story', 480)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_story', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_tap'),
                title: 'Story 点击手势',
                subtitle: storyTapModeSettingSubtitle(this.cfg.storyTapMode),
                valueText: storyTapModeShortLabel(this.cfg.storyTapMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_story', 520),
                onTap: () => { this.openSheet('storyTapMode'); }
              })
                .id('settings_story_tap_mode')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: 'Story 两侧竖滑调亮度/音量',
                subtitle: this.cfg.verticalGestureMode === 'off'
                  ? '需先在上方开启「竖向滑动手势」；关闭时仍可在 Story 更多操作中拖动滑条调节'
                  : '在 Story 画面左/右侧边缘上下滑直接调节亮度与音量，中间主体区保持上下滑切换视频（跟随上方竖向手势与智感握姿配置）',
                isOn: this.cfg.storySideVerticalGesture,
                disabled: this.cfg.verticalGestureMode === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_story', 520),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.storySideVerticalGesture = v;
                  }, false);
                }
              })
                .id('settings_story_side_vertical_gesture')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.hand_raised_fingers_spread'),
                title: 'Story 双指长按切换纯净沉浸',
                subtitle: '双指在 Story 画面按住 0.45 秒快速进入或退出纯净沉浸；默认保留顶部沉浸按钮与单指长按倍速、双指捏合等现有手势',
                isOn: this.cfg.storyTwoFingerImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_story', 520),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.storyTwoFingerImmersive = v;
                    if (!storyHasGestureImmersiveEntry(v, c.storyTapMode)) {
                      c.storyHideImmersiveBtn = false;
                    }
                  }, false);
                }
              })
                .id('settings_story_two_finger_immersive')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '隐藏 Story 顶部沉浸按钮',
                subtitle: !storyHasGestureImmersiveEntry(this.cfg.storyTwoFingerImmersive, this.cfg.storyTapMode)
                  ? '需先将上方「Story 点击手势」切为「单击纯净 / 双击暂停」或开启「Story 双指长按切换纯净沉浸」后才可隐藏顶部眼睛按钮'
                  : '默认保留顶部按钮与手势并存；开启后隐藏右上角眼睛按钮（通过单击/双指长按或返回键仍可随时进出纯净模式）',
                isOn: storyHasGestureImmersiveEntry(this.cfg.storyTwoFingerImmersive, this.cfg.storyTapMode) && this.cfg.storyHideImmersiveBtn,
                disabled: !storyHasGestureImmersiveEntry(this.cfg.storyTwoFingerImmersive, this.cfg.storyTapMode),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_story', 520),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.storyHideImmersiveBtn = v;
                    if (v && !storyHasGestureImmersiveEntry(c.storyTwoFingerImmersive, c.storyTapMode)) {
                      c.storyTwoFingerImmersive = true;
                    }
                  }, false);
                }
              })
                .id('settings_story_hide_immersive_btn')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'story_gesture', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_story', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_story')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_story', 520), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_story', n);
              this.recordAnchor('story_gesture', n);
            })

            SettingsGroupTitle({
              label: '智感握姿',
              entered: this.entered,
              distanceVp: this.cardDist('g_grip', 640)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_grip', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.hand'),
                title: '智感握姿',
                subtitle: this.cfg.smartGripOn && this.smartGripStatus !== ''
                  ? (this.smartGripStatus + ' · 首页搜索键、评论悬浮键与竖屏互动栏自动跟随握持手左右切换')
                  : '接入鸿蒙智感握姿传感器，实时感知左右手握持姿态，自动将悬浮搜索键、评论按钮与竖屏互动栏切换至大拇指侧',
                isOn: this.cfg.smartGripOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_grip', 680),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.smartGripOn = v; }, false);
                  SmartGrip.setEnabled(v);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_2_circlepath'),
                title: '单手智感自适应亮/音侧',
                subtitle: this.cfg.verticalGestureMode === 'off'
                  ? '需先开启「竖向滑动手势」与「智感握姿」'
                  : '大拇指握持侧上下滑直接调节音量，对侧调节亮度，无需跨屏够边',
                isOn: this.cfg.smartGripInvertVert,
                disabled: !this.cfg.smartGripOn || this.cfg.verticalGestureMode === 'off',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_grip', 680),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.smartGripInvertVert = v; }); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'smart_grip', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_grip', 680), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_grip')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_grip', 680), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_grip', n);
              this.recordAnchor('smart_grip', n);
            })

            SettingsGroupTitle({
              label: '手势说明',
              entered: this.entered,
              distanceVp: this.cardDist('g_help', 800)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_help', n); })

            Column({ space: 5 }) {
              Row({ space: 8 }) {
                VividSpinIcon({
                  symbol: $r('sys.symbol.info_circle'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_help', 840),
                  glyphSize: 20,
                  slotSize: 22
                })
                Text('当前方案：' + this.presetName()).fontSize(12).fontWeight(FontWeight.Medium).fontColor(Tokens.accent)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
              Text('单击画面：显隐控制栏（3.6 秒后自动收起；未自动起播停留封面时，单击画面任意处立即开始播放）').fontSize(12).fontColor(Tokens.dim)
              Text('双击画面：' + optLabel(DBL_TAP_OPTS, this.cfg.doubleTapAction)
                + (this.cfg.doubleTapAction === 'seek_10' ? ('（±' + this.cfg.doubleTapSeekSec + 's' + (this.cfg.doubleTapStackSeek ? ' · 连续累加' : '') + '）') : '')
                + (this.cfg.doubleTapSilentPause ? (this.cfg.doubleTapAction !== 'none' ? ' · 静默暂停' : ' · 空格静默暂停') : '')
                + '（直播不响应）').fontSize(12).fontColor(Tokens.dim)
              Text('横向滑动：' + (this.cfg.slideSeekOn
                ? ('调节播放进度（整宽 = ' + optLabel(SEEK_RANGE_OPTS, this.cfg.slideSeekRange)
                  + ' · ' + slideSeekStepShortLabel(this.cfg.slideSeekStepSec)
                  + ' · 预览：' + seekPreviewStyleShortLabel(this.cfg.seekPreviewStyle)
                  + (this.cfg.slideSeekCancelUp ? ' · 上滑可取消' : '')
                  + (this.cfg.haptics && this.cfg.seekHaptics ? ' · 震感' : '') + '）')
                : '已关闭（拖动进度条预览：' + seekPreviewStyleShortLabel(this.cfg.seekPreviewStyle) + '）')).fontSize(12).fontColor(Tokens.dim)
              Text('竖向滑动：' + (this.cfg.verticalGestureMode === 'off'
                ? '已关闭'
                : ('亮度（' + (this.cfg.leftSlideBrightness ? ('开' + (this.cfg.haptics && this.cfg.brightnessHaptics ? ' · 震感' : '')) : '关') + '）/ 音量（' + (this.cfg.rightSlideVolume ? '开' : '关') + '）'
                  + (this.cfg.smartGripOn && this.cfg.smartGripInvertVert ? ' · 智感随拇指切换' : '')))).fontSize(12).fontColor(Tokens.dim)
              Text('中区竖滑：' + optLabel(CENTER_SWIPE_FS_OPTS, this.cfg.centerSwipeFullscreen)
                + (this.cfg.centerSwipeFullscreen !== 'off' && this.cfg.swipeFullscreenOnRelease ? '（松手触发）' : '')).fontSize(12).fontColor(Tokens.dim)
              Text('长按画面：' + (this.cfg.longPressBoostOn
                ? (this.cfg.longPressSpeed + 'x · ' + (this.cfg.longPressDelayMs / 1000).toFixed(2).replace(/0$/, '') + ' 秒'
                  + (this.cfg.longPressSlideUpLock
                    ? (' · 上滑锁定'
                      + (this.cfg.speedLockHintMode === 'toast_only'
                        ? '（仅底部轻提示）'
                        : (this.cfg.speedLockHintMode === 'pill_auto_hide' ? '（顶部提示 1 秒隐藏）' : '（顶部常驻恢复按钮）'))
                      + (this.cfg.speedLockUnlockMode === 'slide_up'
                        ? ' · 上滑取消'
                        : (this.cfg.speedLockUnlockMode === 'slide_down' ? ' · 下滑取消' : ' · 长按取消')))
                    : '')
                  + (this.cfg.longPressSlideSpeed ? ' · 左右调速' : '')
                  + (this.cfg.longPressHideControls ? ' · 自动隐藏控制栏' : '')
                  + ' · 浮层：' + this.longPressHudSummaryText())
                : '已关闭')).fontSize(12).fontColor(Tokens.dim)
              Text('双指捏合：' + formatPinchGestureSummaryText(this.cfg.pinchZoomOn, this.cfg.pinchFullscreenMode)).fontSize(12).fontColor(Tokens.dim)
              Text('详情页缩放：评论区上下滑收起/展开（' + (this.cfg.playerCommentSwipeCollapse ? (this.cfg.playerCommentSwipeFreeDock ? '开 · 支持半展开停靠' : '开 · 两态吸附') : '关') + '）/ 竖屏视频下拉放大（' + (this.cfg.portraitVideoPullExpand ? '开' : '关') + '）').fontSize(12).fontColor(Tokens.dim)
              Text('Story 亮音：' + (this.cfg.storySideVerticalGesture && this.cfg.verticalGestureMode !== 'off'
                ? '画面左/右侧边缘上下滑调亮度与音量，中间上下滑切视频（更多操作内亦提供滑条）'
                : '侧滑手势已关闭（可在 Story 更多操作内使用亮度与音量滑条）')).fontSize(12).fontColor(Tokens.dim)
              Text('Story 沉浸：' + storyGestureHelpImmersiveSummary(
                this.cfg.storyTapMode,
                this.cfg.storyTwoFingerImmersive,
                this.cfg.storyHideImmersiveBtn
              )).fontSize(12).fontColor(Tokens.dim)
            }
            .width('100%')
            .padding(14)
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .alignItems(HorizontalAlign.Start)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_help', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_help')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_help', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_help', n); })

            Text('双击与滑动在直播中受限：直播仅保留单击显隐控制栏，双击与横滑不响应。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp) })
              .width('100%')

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
      .bindSheet($$this.sheetOpen, this.gestureSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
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
