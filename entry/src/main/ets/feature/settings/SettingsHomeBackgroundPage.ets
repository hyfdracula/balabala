import { resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HomeBackgroundManager, HomeBgImageSize } from '../home/HomeBackgroundManager';
import {
  applyHomeBgDragDelta,
  computeHomeBgCoverLayout,
  computeHomeBgPreviewFrame,
  HOME_BG_COLOR_PRESETS,
  HOME_BG_DIM_DEFAULT,
  HOME_BG_MODE_COLOR,
  HOME_BG_MODE_LOCAL,
  HOME_BG_MODE_OFF,
  HOME_BG_MODE_RANDOM,
  HOME_BG_OPACITY_DEFAULT,
  HOME_BG_POS_X_DEFAULT,
  HOME_BG_POS_Y_DEFAULT,
  HomeBgColorPreset,
  HomeBgCoverLayout,
  HomeBgPosPoint,
  HomeBgPreviewFrame,
  homeBgColorName,
  homeBgModeLabel,
  homeBgPosXLabel,
  homeBgPosYLabel,
  isHomeBgImageMode,
  normalizeHomeBgColor,
  normalizeHomeBgDim,
  normalizeHomeBgMode,
  normalizeHomeBgOpacity,
  normalizeHomeBgPosX,
  normalizeHomeBgPosY,
  resolveHomeBgColorPresetId,
  resolveHomeBgEffectiveDim,
  resolveHomeBgPositionHint
} from '../home/HomeBackgroundRules';
import {
  PickOption,
  SettingsBottomSpacer,
  SettingsChipSelectorRow,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

const PREVIEW_IMAGE_STAGE_H: number = 220;

const HOME_BG_MODE_OPTIONS: PickOption[] = [
  { id: HOME_BG_MODE_OFF, label: '关闭（默认）', desc: '保持原有首页外观' },
  { id: HOME_BG_MODE_LOCAL, label: '本地图片', desc: '从图库选择一张本地图片' },
  { id: HOME_BG_MODE_COLOR, label: '纯色', desc: '选择一种纯色作为首页背景' },
  { id: HOME_BG_MODE_RANDOM, label: '随机网络图', desc: '随机获取网络图片并缓存到本机' }
];

function buildHomeBgColorOptions(): PickOption[] {
  const out: PickOption[] = [];
  for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
    const p: HomeBgColorPreset = HOME_BG_COLOR_PRESETS[i];
    out.push({ id: p.id, label: p.name });
  }
  return out;
}

/**
 * 首页自定义背景设置子页：
 * - 支持本地图片 / 纯色 / 随机网络图片，提供透明度与遮罩暗化强度实时预览；
 * - 默认关闭保持既有首页外观；深色模式自动追加基础暗化保障可读性；所有关键控件带稳定语义 id。
 */
@Component
export struct SettingsHomeBackgroundPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_home_background');

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private previewLocalUri: string = '';
  @State private previewRandomUri: string = '';
  @State private localImgW: number = 0;
  @State private localImgH: number = 0;
  @State private randomImgW: number = 0;
  @State private randomImgH: number = 0;
  @State private previewStageW: number = 0;
  @State private opacitySlider: number = HOME_BG_OPACITY_DEFAULT;
  @State private dimSlider: number = HOME_BG_DIM_DEFAULT;
  @State private posXSlider: number = HOME_BG_POS_X_DEFAULT;
  @State private posYSlider: number = HOME_BG_POS_Y_DEFAULT;
  @State private opacitySliding: boolean = false;
  @State private dimSliding: boolean = false;
  @State private posXSliding: boolean = false;
  @State private posYSliding: boolean = false;
  @State private previewDragging: boolean = false;
  @State private pickingLocal: boolean = false;
  @State private randomLoading: boolean = false;
  @State private entered: boolean = true;
  @State private previewFailedSig: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private lastRev: number = -1;
  private pageDisposed: boolean = false;
  private dragStartPosX: number = HOME_BG_POS_X_DEFAULT;
  private dragStartPosY: number = HOME_BG_POS_Y_DEFAULT;
  private dragStartOffsetX: number = 0;
  private dragStartOffsetY: number = 0;

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.syncFromStore();
    this.ensureRandomCached();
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
    this.pageDisposed = true;
    this.wave.cancelEnter();
    this.pageTrans.unbind();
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
    if (!this.opacitySliding) {
      this.opacitySlider = normalizeHomeBgOpacity(this.cfg.homeBgOpacity);
    }
    if (!this.dimSliding) {
      this.dimSlider = normalizeHomeBgDim(this.cfg.homeBgDim);
    }
    if (!this.posXSliding && !this.previewDragging) {
      this.posXSlider = normalizeHomeBgPosX(this.cfg.homeBgPosX);
    }
    if (!this.posYSliding && !this.previewDragging) {
      this.posYSlider = normalizeHomeBgPosY(this.cfg.homeBgPosY);
    }
    this.refreshPreview();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private refreshPreview(): void {
    this.previewLocalUri = HomeBackgroundManager.resolveImageUri(this.cfg.homeBgLocalPath);
    const localSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.cfg.homeBgLocalPath);
    this.localImgW = localSz.width;
    this.localImgH = localSz.height;

    this.previewRandomUri = HomeBackgroundManager.resolveImageUri(this.cfg.homeBgRandomPath);
    const randomSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.cfg.homeBgRandomPath);
    this.randomImgW = randomSz.width;
    this.randomImgH = randomSz.height;
    this.previewFailedSig = '';
  }

  private ensureRandomCached(): void {
    if (normalizeHomeBgMode(this.cfg.homeBgMode) === HOME_BG_MODE_RANDOM &&
      this.cfg.homeBgRandomPath === '' && !this.randomLoading) {
      void this.refreshRandom(false);
    }
  }

  private currentMode(): string {
    return normalizeHomeBgMode(this.cfg.homeBgMode);
  }

  private currentOpacity(): number {
    return this.opacitySliding
      ? normalizeHomeBgOpacity(this.opacitySlider)
      : normalizeHomeBgOpacity(this.cfg.homeBgOpacity);
  }

  private currentDim(): number {
    return this.dimSliding ? normalizeHomeBgDim(this.dimSlider) : normalizeHomeBgDim(this.cfg.homeBgDim);
  }

  private currentPosX(): number {
    return (this.posXSliding || this.previewDragging)
      ? normalizeHomeBgPosX(this.posXSlider)
      : normalizeHomeBgPosX(this.cfg.homeBgPosX);
  }

  private currentPosY(): number {
    return (this.posYSliding || this.previewDragging)
      ? normalizeHomeBgPosY(this.posYSlider)
      : normalizeHomeBgPosY(this.cfg.homeBgPosY);
  }

  private isPosModified(): boolean {
    return this.currentPosX() !== HOME_BG_POS_X_DEFAULT || this.currentPosY() !== HOME_BG_POS_Y_DEFAULT;
  }

  private effectiveDim(): number {
    return resolveHomeBgEffectiveDim(this.currentDim(), this.themeDark);
  }

  private previewUri(): string {
    const mode: string = this.currentMode();
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.previewLocalUri;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.previewRandomUri;
    }
    return '';
  }

  private activeImgW(): number {
    const mode: string = this.currentMode();
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.localImgW;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.randomImgW;
    }
    return 0;
  }

  private activeImgH(): number {
    const mode: string = this.currentMode();
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.localImgH;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.randomImgH;
    }
    return 0;
  }

  private hasActiveImgSize(): boolean {
    return this.activeImgW() > 0 && this.activeImgH() > 0;
  }

  private recordFallbackPreviewSize(uri: string, w: number, h: number): void {
    if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 1 || h <= 1) {
      return;
    }
    if (uri === this.previewLocalUri && (this.localImgW <= 0 || this.localImgH <= 0)) {
      this.localImgW = w;
      this.localImgH = h;
    } else if (uri === this.previewRandomUri && (this.randomImgW <= 0 || this.randomImgH <= 0)) {
      this.randomImgW = w;
      this.randomImgH = h;
    }
  }

  private effectivePreviewStageW(): number {
    if (this.previewStageW > 40) {
      return this.previewStageW;
    }
    const maxRead: number = resolveReadingMaxWidth(this.winWidthVp);
    const outerW: number = maxRead > 0 ? Math.min(this.winWidthVp, maxRead) : this.winWidthVp;
    return Math.max(220, outerW - 56);
  }

  private previewViewportFrame(): HomeBgPreviewFrame {
    return computeHomeBgPreviewFrame(
      this.effectivePreviewStageW(),
      PREVIEW_IMAGE_STAGE_H,
      this.winWidthVp,
      this.winHeightVp,
      14,
      12
    );
  }

  private previewCoverLayout(): HomeBgCoverLayout {
    const frame: HomeBgPreviewFrame = this.previewViewportFrame();
    return computeHomeBgCoverLayout(
      frame.frameW,
      frame.frameH,
      this.activeImgW(),
      this.activeImgH(),
      this.currentPosX(),
      this.currentPosY()
    );
  }

  private previewFooterText(): string {
    const mode: string = this.currentMode();
    if (mode === HOME_BG_MODE_COLOR) {
      return homeBgModeLabel(mode) + ' · ' + homeBgColorName(this.cfg.homeBgColor);
    }
    if (isHomeBgImageMode(mode) && this.previewImageVisible()) {
      const layout: HomeBgCoverLayout = this.previewCoverLayout();
      if (layout.canPanX) {
        return homeBgModeLabel(mode) + ' · 横向 ' + String(this.currentPosX()) + '%';
      }
      if (layout.canPanY) {
        return homeBgModeLabel(mode) + ' · 纵向 ' + String(this.currentPosY()) + '%';
      }
    }
    return homeBgModeLabel(mode);
  }

  private previewImageVisible(): boolean {
    const uri: string = this.previewUri();
    return uri !== '' && this.previewFailedSig !== uri;
  }

  private localStatusText(): string {
    if (this.pickingLocal) {
      return '选择中...';
    }
    if (this.cfg.homeBgLocalPath !== '' && this.previewLocalUri !== '') {
      return '已选择';
    }
    return '去选择';
  }

  private randomStatusText(): string {
    if (this.randomLoading) {
      return '获取中...';
    }
    if (this.cfg.homeBgRandomPath !== '' && this.previewRandomUri !== '') {
      return '已缓存';
    }
    return '未获取';
  }

  private dimValueLabel(): string {
    const baseText: string = String(this.currentDim()) + '%';
    if (this.themeDark) {
      return baseText + '（深色实际 ' + String(this.effectiveDim()) + '%）';
    }
    return baseText;
  }

  private onPickMode(id: string): void {
    const nextMode = normalizeHomeBgMode(id);
    this.save((c: AppSettings) => {
      c.homeBgMode = nextMode;
    });
    this.refreshPreview();
    if (nextMode === HOME_BG_MODE_RANDOM) {
      if (this.cfg.homeBgRandomPath === '' || this.previewRandomUri === '') {
        void this.refreshRandom(true);
      }
    } else if (nextMode === HOME_BG_MODE_LOCAL) {
      if (this.cfg.homeBgLocalPath === '' || this.previewLocalUri === '') {
        Toast.info('请点击下方「选择本地图片」从图库挑选一张图片');
      }
    }
  }

  private onPickColor(id: string): void {
    for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
      if (HOME_BG_COLOR_PRESETS[i].id === id) {
        const hex: string = HOME_BG_COLOR_PRESETS[i].hex;
        this.save((c: AppSettings) => {
          c.homeBgColor = normalizeHomeBgColor(hex);
        });
        return;
      }
    }
  }

  private commitOpacity(value: number): void {
    const next: number = normalizeHomeBgOpacity(value);
    this.opacitySlider = next;
    this.opacitySliding = false;
    this.save((c: AppSettings) => {
      c.homeBgOpacity = next;
    });
  }

  private commitDim(value: number): void {
    const next: number = normalizeHomeBgDim(value);
    this.dimSlider = next;
    this.dimSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgDim = next;
    });
  }

  private commitPosX(value: number): void {
    const next: number = normalizeHomeBgPosX(value);
    this.posXSlider = next;
    this.posXSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgPosX = next;
    });
  }

  private commitPosY(value: number): void {
    const next: number = normalizeHomeBgPosY(value);
    this.posYSlider = next;
    this.posYSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgPosY = next;
    });
  }

  private applyQuickPosX(target: number): void {
    if (!this.previewImageVisible()) {
      return;
    }
    Haptics.tick();
    this.commitPosX(target);
  }

  private applyQuickPosY(target: number): void {
    if (!this.previewImageVisible()) {
      return;
    }
    Haptics.tick();
    this.commitPosY(target);
  }

  private resetPosition(): void {
    Haptics.tap();
    this.posXSlider = HOME_BG_POS_X_DEFAULT;
    this.posYSlider = HOME_BG_POS_Y_DEFAULT;
    this.posXSliding = false;
    this.posYSliding = false;
    this.previewDragging = false;
    this.save((c: AppSettings) => {
      c.homeBgPosX = HOME_BG_POS_X_DEFAULT;
      c.homeBgPosY = HOME_BG_POS_Y_DEFAULT;
    });
    Toast.ok('背景位置已恢复居中');
  }

  private beginPreviewDrag(ev: GestureEvent): void {
    this.previewDragging = true;
    this.dragStartPosX = this.currentPosX();
    this.dragStartPosY = this.currentPosY();
    this.dragStartOffsetX = Number.isFinite(ev.offsetX) ? ev.offsetX : 0;
    this.dragStartOffsetY = Number.isFinite(ev.offsetY) ? ev.offsetY : 0;
    this.posXSlider = this.dragStartPosX;
    this.posYSlider = this.dragStartPosY;
  }

  private updatePreviewDrag(offsetX: number, offsetY: number): void {
    const layout: HomeBgCoverLayout = this.previewCoverLayout();
    const next: HomeBgPosPoint = applyHomeBgDragDelta(
      this.dragStartPosX,
      this.dragStartPosY,
      offsetX,
      offsetY,
      layout.overflowX,
      layout.overflowY
    );
    if (layout.canPanX) {
      this.posXSliding = true;
      this.posXSlider = next.posX;
    }
    if (layout.canPanY) {
      this.posYSliding = true;
      this.posYSlider = next.posY;
    }
  }

  private endPreviewDrag(commitX: boolean, commitY: boolean): void {
    this.previewDragging = false;
    if (commitX) {
      this.commitPosX(this.posXSlider);
    }
    if (commitY) {
      this.commitPosY(this.posYSlider);
    }
  }

  private async pickLocalImage(): Promise<void> {
    if (this.pickingLocal) {
      return;
    }
    this.pickingLocal = true;
    const res = await HomeBackgroundManager.pickLocalImage();
    this.pickingLocal = false;
    if (this.pageDisposed) {
      return;
    }
    if (res.cancelled) {
      return;
    }
    if (!res.ok) {
      Toast.err(res.errorMsg);
      return;
    }
    this.posXSlider = HOME_BG_POS_X_DEFAULT;
    this.posYSlider = HOME_BG_POS_Y_DEFAULT;
    this.posXSliding = false;
    this.posYSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgLocalPath = res.relativePath;
      c.homeBgMode = HOME_BG_MODE_LOCAL;
      c.homeBgPosX = HOME_BG_POS_X_DEFAULT;
      c.homeBgPosY = HOME_BG_POS_Y_DEFAULT;
    });
    this.refreshPreview();
    Toast.ok('已设置首页本地背景');
  }

  private async refreshRandom(showToast: boolean): Promise<void> {
    if (this.randomLoading) {
      return;
    }
    this.randomLoading = true;
    const res = await HomeBackgroundManager.refreshRandomWallpaper();
    this.randomLoading = false;
    if (this.pageDisposed) {
      return;
    }
    if (!res.ok) {
      if (showToast) {
        Toast.err(res.errorMsg);
      }
      return;
    }
    this.posXSlider = HOME_BG_POS_X_DEFAULT;
    this.posYSlider = HOME_BG_POS_Y_DEFAULT;
    this.posXSliding = false;
    this.posYSliding = false;
    this.save((c: AppSettings) => {
      c.homeBgRandomPath = res.relativePath;
      c.homeBgPosX = HOME_BG_POS_X_DEFAULT;
      c.homeBgPosY = HOME_BG_POS_Y_DEFAULT;
    });
    this.refreshPreview();
    if (showToast) {
      Toast.ok('已更换随机网络背景');
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页背景',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  @Builder
  previewCard() {
    Column({ space: 8 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (isHomeBgImageMode(this.currentMode()) && this.previewImageVisible()) {
          // 底层半透明全画幅参考图：让用户一眼看清宽图/长图超出首页屏幕的部分及左右/上下边界
          Image(this.previewUri())
            .width(this.previewCoverLayout().ready ? this.previewCoverLayout().renderW : this.previewViewportFrame().frameW)
            .height(this.previewCoverLayout().ready ? this.previewCoverLayout().renderH : this.previewViewportFrame().frameH)
            .objectFit(ImageFit.Cover)
            .orientation(Format.imageOrientation(this.previewUri()))
            .translate({
              x: this.previewCoverLayout().translateX,
              y: this.previewCoverLayout().translateY
            })
            .opacity(0.32)
            .draggable(false)
            .hitTestBehavior(HitTestMode.None)

          Column()
            .width('100%')
            .height('100%')
            .backgroundColor('#4D000000')
            .hitTestBehavior(HitTestMode.None)

          // 中央按当前首页窗口真实比例缩略的取景框：所见即所得还原首页裁剪范围、透明度与暗化效果
          Stack({ alignContent: Alignment.Center }) {
            Image(this.previewUri())
              .width(this.previewCoverLayout().ready ? this.previewCoverLayout().renderW : '100%')
              .height(this.previewCoverLayout().ready ? this.previewCoverLayout().renderH : '100%')
              .objectFit(ImageFit.Cover)
              .orientation(Format.imageOrientation(this.previewUri()))
              .translate({
                x: this.previewCoverLayout().translateX,
                y: this.previewCoverLayout().translateY
              })
              .opacity(this.currentOpacity() / 100)
              .draggable(false)
              .onComplete((ev) => {
                if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                  this.recordFallbackPreviewSize(this.previewUri(), ev.width, ev.height);
                }
              })
              .onError(() => {
                this.previewFailedSig = this.previewUri();
              })

            Column()
              .width('100%')
              .height('100%')
              .backgroundColor('#000000')
              .opacity(this.effectiveDim() / 100)
              .hitTestBehavior(HitTestMode.None)

            // 首页卡片极简轮廓示意，方便直观判断主体构图与遮罩可读性
            Column({ space: 5 }) {
              Row({ space: 4 }) {
                Column().layoutWeight(1).height(9).borderRadius(4.5).backgroundColor('#38FFFFFF')
                Column().width(14).height(9).borderRadius(4.5).backgroundColor('#2EFFFFFF')
              }.width('100%')

              Row({ space: 5 }) {
                Column().layoutWeight(1).height(34).borderRadius(5).backgroundColor('#24FFFFFF')
                Column().layoutWeight(1).height(34).borderRadius(5).backgroundColor('#24FFFFFF')
              }.width('100%')

              Row({ space: 5 }) {
                Column().layoutWeight(1).height(34).borderRadius(5).backgroundColor('#20FFFFFF')
                Column().layoutWeight(1).height(34).borderRadius(5).backgroundColor('#20FFFFFF')
              }.width('100%')

              Blank()

              Row()
                .width('64%')
                .height(8)
                .borderRadius(4)
                .backgroundColor('#36FFFFFF')
            }
            .width('100%')
            .height('100%')
            .padding({ left: 7, right: 7, top: 8, bottom: 7 })
            .alignItems(HorizontalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }
          .id('settings_home_bg_preview_frame')
          .width(this.previewViewportFrame().frameW)
          .height(this.previewViewportFrame().frameH)
          .borderRadius(12)
          .clip(true)
          .backgroundColor(this.themeDark ? '#121318' : '#F4F5F8')
          .border({
            width: 1.5,
            color: this.previewDragging ? this.pal.accent : '#D9FFFFFF'
          })
          .shadow({ radius: 12, color: '#44000000', offsetX: 0, offsetY: 4 })
          .hitTestBehavior(HitTestMode.None)

          if (this.previewCoverLayout().canPanX || this.previewCoverLayout().canPanY) {
            Column() {
              Blank().hitTestBehavior(HitTestMode.None)
              Row({ space: 4 }) {
                SymbolGlyph(this.previewCoverLayout().canPanX
                  ? $r('sys.symbol.arrow_left_arrow_right')
                  : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                  .fontSize(11)
                  .fontColor(['#FFFFFF'])
                Text(this.previewCoverLayout().canPanX ? '左右拖动调整' : '上下拖动调整')
                  .fontSize(10)
                  .fontColor('#FFFFFF')
                  .fontWeight(FontWeight.Medium)
              }
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(10)
              .backgroundColor('#8A000000')
              .margin({ right: 8, bottom: 8 })
              .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .height('100%')
            .alignItems(HorizontalAlign.End)
            .hitTestBehavior(HitTestMode.None)
          }

          // 置顶拖拽手势层（位于提示角标之上，彻底避免 HitTestMode.None 父容器内 Blank 子节点拦截同级命中测试）；
          // 按实际溢出方向动态挂载，横向溢出时不抢占外层 Scroll 竖向滚动
          if (this.previewCoverLayout().canPanX) {
            Column()
              .id('settings_home_bg_preview_pan_x')
              .width('100%')
              .height('100%')
              .backgroundColor('#01000000')
              .gesture(
                PanGesture({ direction: PanDirection.Horizontal, distance: 4 })
                  .onActionStart((ev: GestureEvent) => {
                    this.beginPreviewDrag(ev);
                  })
                  .onActionUpdate((ev: GestureEvent) => {
                    this.updatePreviewDrag(ev.offsetX - this.dragStartOffsetX, 0);
                  })
                  .onActionEnd(() => {
                    this.endPreviewDrag(true, false);
                  })
                  .onActionCancel(() => {
                    this.endPreviewDrag(true, false);
                  })
              )
          } else if (this.previewCoverLayout().canPanY) {
            Column()
              .id('settings_home_bg_preview_pan_y')
              .width('100%')
              .height('100%')
              .backgroundColor('#01000000')
              .gesture(
                PanGesture({ direction: PanDirection.Vertical, distance: 4 })
                  .onActionStart((ev: GestureEvent) => {
                    this.beginPreviewDrag(ev);
                  })
                  .onActionUpdate((ev: GestureEvent) => {
                    this.updatePreviewDrag(0, ev.offsetY - this.dragStartOffsetY);
                  })
                  .onActionEnd(() => {
                    this.endPreviewDrag(false, true);
                  })
                  .onActionCancel(() => {
                    this.endPreviewDrag(false, true);
                  })
              )
          }
        } else {
          if (this.currentMode() === HOME_BG_MODE_COLOR) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(normalizeHomeBgColor(this.cfg.homeBgColor))
              .opacity(this.currentOpacity() / 100)
          }
          if (this.currentMode() !== HOME_BG_MODE_OFF) {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor('#000000')
              .opacity(this.effectiveDim() / 100)
          }
          if (this.currentMode() === HOME_BG_MODE_OFF) {
            Text('未启用自定义背景，首页保持默认外观')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
          } else if (isHomeBgImageMode(this.currentMode()) && !this.previewImageVisible()) {
            Text(this.currentMode() === HOME_BG_MODE_RANDOM
              ? (this.randomLoading ? '正在获取随机网络图片...' : '尚未获取到随机图片，请点击下方「换一张」')
              : (this.pickingLocal ? '正在读取图片...' : '尚未选择本地图片，请点击下方「选择本地图片」'))
              .fontSize(Tokens.fsCaption)
              .fontColor('#FFFFFF')
              .textAlign(TextAlign.Center)
              .padding({ left: 16, right: 16 })
          }
        }
      }
      .id('settings_home_bg_preview')
      .width('100%')
      .height((isHomeBgImageMode(this.currentMode()) && this.previewImageVisible()) ? PREVIEW_IMAGE_STAGE_H : 150)
      .borderRadius(16)
      .clip(true)
      .backgroundColor((isHomeBgImageMode(this.currentMode()) && this.previewImageVisible())
        ? (this.themeDark ? '#14161D' : '#1E222B')
        : (this.themeDark ? this.pal.surface2 : this.pal.bgEl))
      .border({ width: 0.5, color: this.pal.line })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 40 && Math.abs(w - this.previewStageW) > 1) {
          this.previewStageW = w;
        }
      })

      Row() {
        Text('首页背景预览')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.fg)
          .fontWeight(FontWeight.Medium)
        Blank()
        Text(this.previewFooterText())
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 14, bottom: 12 })
  }

  @Builder
  positionControlsCard() {
    Column() {
      Row({ space: 8 }) {
        Text(resolveHomeBgPositionHint(
          this.previewCoverLayout().canPanX,
          this.previewCoverLayout().canPanY,
          this.previewImageVisible() && this.hasActiveImgSize()
        ))
          .fontSize(11)
          .lineHeight(16)
          .fontColor(this.pal.dim)
          .layoutWeight(1)

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
            .fontSize(12)
            .fontColor([this.isPosModified() ? this.pal.accent : this.pal.dim2])
          Text('居中重置')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.isPosModified() ? this.pal.accent : this.pal.dim2)
        }
        .id('settings_home_bg_pos_reset_btn')
        .padding({ left: 9, right: 9, top: 5, bottom: 5 })
        .borderRadius(12)
        .backgroundColor(this.isPosModified() ? this.pal.accentSoft : this.pal.surface2)
        .enabled(this.previewImageVisible() && this.isPosModified())
        .opacity(this.previewImageVisible() && this.isPosModified() ? 1 : 0.55)
        .onClick(() => {
          this.resetPosition();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: 12, bottom: 8 })

      SettingsDivider()

      Column({ space: 4 }) {
        Row() {
          Text('水平位置（左右）')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
          Blank()
          Text(homeBgPosXLabel(this.currentPosX()))
            .id('settings_home_bg_pos_x_value')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        }
        .width('100%')

        Slider({
          value: this.posXSlider,
          min: 0,
          max: 100,
          step: 1,
          style: SliderStyle.OutSet
        })
          .id('settings_home_bg_pos_x_slider')
          .width('100%')
          .enabled(this.previewImageVisible())
          .selectedColor(this.pal.accent)
          .blockColor('#FFFFFF')
          .trackColor(this.pal.surface3)
          .onChange((v: number, mode: SliderChangeMode) => {
            if (!this.previewImageVisible()) {
              return;
            }
            const snapped: number = normalizeHomeBgPosX(v);
            this.posXSlider = snapped;
            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
              this.posXSliding = true;
            } else {
              this.commitPosX(snapped);
            }
          })

        Row({ space: 8 }) {
          Text('靠左')
            .id('settings_home_bg_pos_x_left')
            .fontSize(11)
            .fontWeight(this.currentPosX() === 0 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosX() === 0 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosX() === 0 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosX(0); })

          Text('居中')
            .id('settings_home_bg_pos_x_center')
            .fontSize(11)
            .fontWeight(this.currentPosX() === 50 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosX() === 50 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosX() === 50 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosX(50); })

          Text('靠右')
            .id('settings_home_bg_pos_x_right')
            .fontSize(11)
            .fontWeight(this.currentPosX() === 100 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosX() === 100 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosX() === 100 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosX(100); })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)

        if (this.previewImageVisible() && this.hasActiveImgSize() && !this.previewCoverLayout().canPanX) {
          Text('当前屏幕比例下图片已横向贴合；换用较宽图片或切换竖屏时左右位移生效')
            .fontSize(11)
            .lineHeight(15)
            .fontColor(this.pal.dim2)
            .width('100%')
            .padding({ top: 3 })
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 10 })

      SettingsDivider()

      Column({ space: 4 }) {
        Row() {
          Text('垂直位置（上下）')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
          Blank()
          Text(homeBgPosYLabel(this.currentPosY()))
            .id('settings_home_bg_pos_y_value')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        }
        .width('100%')

        Slider({
          value: this.posYSlider,
          min: 0,
          max: 100,
          step: 1,
          style: SliderStyle.OutSet
        })
          .id('settings_home_bg_pos_y_slider')
          .width('100%')
          .enabled(this.previewImageVisible())
          .selectedColor(this.pal.accent)
          .blockColor('#FFFFFF')
          .trackColor(this.pal.surface3)
          .onChange((v: number, mode: SliderChangeMode) => {
            if (!this.previewImageVisible()) {
              return;
            }
            const snapped: number = normalizeHomeBgPosY(v);
            this.posYSlider = snapped;
            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
              this.posYSliding = true;
            } else {
              this.commitPosY(snapped);
            }
          })

        Row({ space: 8 }) {
          Text('靠顶')
            .id('settings_home_bg_pos_y_top')
            .fontSize(11)
            .fontWeight(this.currentPosY() === 0 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosY() === 0 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosY() === 0 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosY(0); })

          Text('居中')
            .id('settings_home_bg_pos_y_center')
            .fontSize(11)
            .fontWeight(this.currentPosY() === 50 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosY() === 50 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosY() === 50 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosY(50); })

          Text('靠底')
            .id('settings_home_bg_pos_y_bottom')
            .fontSize(11)
            .fontWeight(this.currentPosY() === 100 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.currentPosY() === 100 ? this.pal.accent : this.pal.dim)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(10)
            .backgroundColor(this.currentPosY() === 100 ? this.pal.accentSoft : this.pal.surface2)
            .enabled(this.previewImageVisible())
            .onClick(() => { this.applyQuickPosY(100); })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceBetween)

        if (this.previewImageVisible() && this.hasActiveImgSize() && !this.previewCoverLayout().canPanY) {
          Text('当前屏幕比例下图片已纵向贴合；横屏、平板或换用较长竖图时上下位移生效')
            .fontSize(11)
            .lineHeight(15)
            .fontColor(this.pal.dim2)
            .width('100%')
            .padding({ top: 3 })
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 10, bottom: 14 })
    }
    .width('100%')
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              SettingsGroupTitle({
                label: '首页背景',
                entered: this.entered,
                distanceVp: 0
              })

              Column() {
                this.previewCard()
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_preview')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_preview', n); })

              SettingsGroupTitle({
                label: '背景来源',
                entered: this.entered,
                distanceVp: this.cardDist('g_source', 140)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_source', n); })

              Column() {
                SettingsChipSelectorRow({
                  icon: $r('sys.symbol.picture_on_square'),
                  title: '背景来源',
                  subtitle: '可选择本地图片、纯色或随机网络图片；默认关闭保持原有首页外观',
                  options: HOME_BG_MODE_OPTIONS,
                  selectedId: normalizeHomeBgMode(this.cfg.homeBgMode),
                  idPrefix: 'settings_home_bg_mode',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_source', 180),
                  onPick: (id: string) => { this.onPickMode(id); }
                })

                if (this.currentMode() === HOME_BG_MODE_LOCAL) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.folder'),
                    title: this.cfg.homeBgLocalPath !== '' ? '更换本地图片' : '选择本地图片',
                    subtitle: this.cfg.homeBgLocalPath !== '' && this.previewLocalUri !== ''
                      ? '图片已保存到应用私有目录，重启后仍可继续使用，宽图或长图均可在预览与滑块中自由定位'
                      : '从系统图库选择一张图片作为首页背景，支持 JPG / PNG / WebP / GIF / BMP / HEIC',
                    valueText: this.localStatusText(),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onTap: () => { void this.pickLocalImage(); }
                  })
                    .id('settings_home_bg_pick_local_row')
                }

                if (this.currentMode() === HOME_BG_MODE_RANDOM) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_clockwise'),
                    title: this.randomLoading ? '正在获取随机网络图片...' : '换一张随机网络图片',
                    subtitle: '从 B 站热门视频封面中随机挑选并缓存到本机，无网络时保留上一张',
                    valueText: this.randomStatusText(),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onTap: () => {
                      if (!this.randomLoading) {
                        void this.refreshRandom(true);
                      }
                    }
                  })
                    .id('settings_home_bg_random_refresh_row')
                }

                if (this.currentMode() === HOME_BG_MODE_COLOR) {
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.paintpalette'),
                    title: '纯色配色',
                    subtitle: '选择一种基础底色作为首页背景',
                    options: buildHomeBgColorOptions(),
                    selectedId: resolveHomeBgColorPresetId(this.cfg.homeBgColor),
                    idPrefix: 'settings_home_bg_color',
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_source', 180),
                    onPick: (id: string) => { this.onPickColor(id); }
                  })
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_source', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_source')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_source', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_source', n); })

              if (isHomeBgImageMode(this.currentMode())) {
                SettingsGroupTitle({
                  label: '显示位置',
                  entered: this.entered,
                  distanceVp: this.cardDist('g_pos', 260)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_pos', n); })

                Column() {
                  this.positionControlsCard()
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('c_pos', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('c_pos')
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('c_pos', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_pos', n); })
              }

              SettingsGroupTitle({
                label: '透明度与遮罩',
                entered: this.entered,
                distanceVp: this.cardDist('g_tune', 380)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_tune', n); })

              Column() {
                Column({ space: 4 }) {
                  Row() {
                    Text('背景透明度')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Blank()
                    Text(String(this.currentOpacity()) + '%')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .width('100%')

                  Slider({
                    value: this.opacitySlider,
                    min: 0,
                    max: 100,
                    step: 5,
                    style: SliderStyle.OutSet
                  })
                    .id('settings_home_bg_opacity_slider')
                    .width('100%')
                    .enabled(this.currentMode() !== HOME_BG_MODE_OFF)
                    .selectedColor(this.pal.accent)
                    .blockColor('#FFFFFF')
                    .trackColor(this.pal.surface3)
                    .onChange((v: number, mode: SliderChangeMode) => {
                      if (this.currentMode() === HOME_BG_MODE_OFF) {
                        return;
                      }
                      const snapped: number = normalizeHomeBgOpacity(v);
                      this.opacitySlider = snapped;
                      if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                        this.opacitySliding = true;
                      } else {
                        this.commitOpacity(snapped);
                      }
                    })

                  Row() {
                    Text('0% 隐藏')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                    Blank()
                    Text('100% 不透明')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 8 })

                SettingsDivider()

                Column({ space: 4 }) {
                  Row() {
                    Text('遮罩暗化强度')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                    Blank()
                    Text(this.dimValueLabel())
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                  }
                  .width('100%')

                  Slider({
                    value: this.dimSlider,
                    min: 0,
                    max: 100,
                    step: 5,
                    style: SliderStyle.OutSet
                  })
                    .id('settings_home_bg_dim_slider')
                    .width('100%')
                    .enabled(this.currentMode() !== HOME_BG_MODE_OFF)
                    .selectedColor(this.pal.accent)
                    .blockColor('#FFFFFF')
                    .trackColor(this.pal.surface3)
                    .onChange((v: number, mode: SliderChangeMode) => {
                      if (this.currentMode() === HOME_BG_MODE_OFF) {
                        return;
                      }
                      const snapped: number = normalizeHomeBgDim(v);
                      this.dimSlider = snapped;
                      if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                        this.dimSliding = true;
                      } else {
                        this.commitDim(snapped);
                      }
                    })

                  Row() {
                    Text('0% 无压暗')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                    Blank()
                    Text('100% 最深')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                  }
                  .width('100%')

                  Text(this.themeDark
                    ? '深色模式已自动额外叠加基础压暗（最高 90%），让卡片与文字在自定义背景上保持清晰可读'
                    : '深色模式下会自动额外叠加 18% 基础压暗，最高 90%，避免夜间浅色背景刺眼')
                    .fontSize(11)
                    .lineHeight(16)
                    .fontColor(this.pal.dim2)
                    .width('100%')
                    .padding({ top: 2 })
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 14 })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_tune', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_tune')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_tune', 360), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_tune', n); })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0
              ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) }
              : {})
            .padding({
              left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              top: 2
            })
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
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
      this.ensureRandomCached();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
