import { Format } from '../../common/Format';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { VideoShotCache, VideoShotPreviewCanvas } from '../../core/player/VideoShotPreview';
import { PlayerGestureHudModel } from './PlayerGestureEngine';
import {
  SEEK_CANCEL_FADE_ANIM_MS,
  SEEK_PREVIEW_STYLE_CENTER,
  SEEK_PREVIEW_STYLE_DEFAULT,
  SeekPreviewPlacementResult,
  computeSeekPreviewPlacement,
  formatSeekDeltaBadgeText,
  normalizeSeekPreviewStyle
} from './PlayerSeekPreviewRules';

const SEEK_HUD_TEXT_SHADOW: Array<ShadowOptions> = [
  { radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 },
  { radius: 6, color: '#66000000', offsetX: 0, offsetY: 0 }
];

/**
 * 播放页与 Story 竖屏连刷共享的进度预览浮层组件（跟手缩略图 + 叠加时间码 + 上滑取消淡出 + 无帧降级时间码）：
 * - 支持两种呈现形态：
 *   1. `follow_bar`（默认）：紧贴进度条上方随目标进度水平移动并夹紧舞台边界，缩略图内直接叠加实时目标时间码与相对步进角标（如 +5s），
 *      底部微指示条精准指向当前进度位置；无预览帧时自动降级为紧凑时间码浮标；
 *   2. `center`（经典）：保持原画面正中卡片排版，同样享有上滑取消淡出与步进角标。
 * - 全容器显式 `.hitTestBehavior(HitTestMode.None)`，零手势拦截；统一包裹 `WithTheme(DARK)` 保障浅深色对比度。
 */
@Component
export struct PlayerSeekPreviewOverlay {
  @ObjectLink hud: PlayerGestureHudModel;
  @Prop idPrefix: string = 'player';
  @Prop visible: boolean = false;
  @Prop previewStyle: string = SEEK_PREVIEW_STYLE_DEFAULT;
  @Prop dragPreviewMs: number = 0;
  @Prop durationMs: number = 0;
  @Prop appliedDeltaMs: number = 0;
  @Prop showDeltaBadge: boolean = false;
  @Prop dragPreviewSheetUrl: string = '';
  @Prop dragPreviewCol: number = 0;
  @Prop dragPreviewRow: number = 0;
  @Prop dragPreviewRev: number = 0;
  @Prop previewShotBoxW: number = 128;
  @Prop previewShotBoxH: number = 72;
  @Prop viewPointBadgeText: string = '';
  @Prop sponsorBadgeText: string = '';
  @Prop sponsorBadgeColor: string = '';
  @Prop showCancelHint: boolean = false;
  @Prop stageW: number = 390;
  @Prop stageH: number = 220;
  @Prop trackLeftVp: number = 16;
  @Prop trackRightVp: number = 374;
  @Prop anchorBottomVp: number = 48;
  @Prop topSafeVp: number = 12;
  @Prop useNativeGlass: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  videoShotCache: VideoShotCache = new VideoShotCache();

  private lastShotBoxW: number = 128;
  private lastShotBoxH: number = 72;
  private lastTrackLeftVp: number = 16;
  private lastTrackRightVp: number = 374;
  private lastAnchorBottomVp: number = 48;

  private isCancelStateNow(): boolean {
    return this.hud.seekCancelArmed || this.hud.seekCancelFading;
  }

  private effectiveShotBoxW(): number {
    if (this.visible && this.previewShotBoxW > 0) {
      this.lastShotBoxW = this.previewShotBoxW;
      return this.previewShotBoxW;
    }
    return this.lastShotBoxW;
  }

  private effectiveShotBoxH(): number {
    if (this.visible && this.previewShotBoxH > 0) {
      this.lastShotBoxH = this.previewShotBoxH;
      return this.previewShotBoxH;
    }
    return this.lastShotBoxH;
  }

  private effectiveTrackLeftVp(): number {
    if (this.visible) {
      this.lastTrackLeftVp = this.trackLeftVp;
      return this.trackLeftVp;
    }
    return this.lastTrackLeftVp;
  }

  private effectiveTrackRightVp(): number {
    if (this.visible) {
      this.lastTrackRightVp = this.trackRightVp;
      return this.trackRightVp;
    }
    return this.lastTrackRightVp;
  }

  private effectiveAnchorBottomVp(): number {
    if (this.visible) {
      this.lastAnchorBottomVp = this.anchorBottomVp;
      return this.anchorBottomVp;
    }
    return this.lastAnchorBottomVp;
  }

  private shouldMountNow(): boolean {
    return this.visible || this.hud.seekCancelFading;
  }

  private isCenterStyle(): boolean {
    return normalizeSeekPreviewStyle(this.previewStyle) === SEEK_PREVIEW_STYLE_CENTER;
  }

  private hasThumbNow(): boolean {
    return this.dragPreviewSheetUrl !== '' && this.effectiveShotBoxW() > 0 && this.effectiveShotBoxH() > 0;
  }

  private deltaBadgeText(): string {
    if (!this.showDeltaBadge) {
      return '';
    }
    return formatSeekDeltaBadgeText(this.appliedDeltaMs);
  }

  private progressRatioNow(): number {
    if (!Number.isFinite(this.durationMs) || this.durationMs <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.dragPreviewMs / this.durationMs));
  }

  private cancelCaptionText(): string {
    if (this.hud.seekCancelFading) {
      return this.hud.seekCancelFadeText !== '' ? this.hud.seekCancelFadeText : '已取消跳转';
    }
    return '松手取消跳转';
  }

  private placementNow(): SeekPreviewPlacementResult {
    const isCancel: boolean = this.isCancelStateNow();
    const hasThumb: boolean = this.hasThumbNow();
    const hasExtra: boolean = !isCancel && (this.viewPointBadgeText !== '' || this.sponsorBadgeText !== '');
    const hasDelta: boolean = !isCancel && this.deltaBadgeText() !== '';
    return computeSeekPreviewPlacement({
      stageW: this.stageW,
      stageH: this.stageH,
      progressRatio: this.progressRatioNow(),
      hasThumbnail: hasThumb,
      isCancelState: isCancel,
      shotBoxW: this.effectiveShotBoxW(),
      shotBoxH: this.effectiveShotBoxH(),
      hasDeltaBadge: hasDelta,
      hasExtraBadge: hasExtra,
      hasCancelHint: !isCancel && this.showCancelHint,
      trackLeftVp: this.effectiveTrackLeftVp(),
      trackRightVp: this.effectiveTrackRightVp(),
      anchorBottomVp: this.effectiveAnchorBottomVp(),
      topSafeVp: this.topSafeVp
    });
  }

  @Builder
  private followBarCardInner() {
    Column({ space: 4 }) {
      if (this.hasThumbNow()) {
        // 缩略图本体 + 底部实时目标时间码叠加层（上滑取消时无缝叠加取消遮罩并淡出）
        Stack({ alignContent: Alignment.Bottom }) {
          VideoShotPreviewCanvas({
            cache: this.videoShotCache,
            sheetUrl: this.dragPreviewSheetUrl,
            col: this.dragPreviewCol,
            row: this.dragPreviewRow,
            renderRev: this.dragPreviewRev,
            boxW: this.effectiveShotBoxW(),
            boxH: this.effectiveShotBoxH()
          })

          if (this.isCancelStateNow()) {
            Column({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(20)
                .fontColor(['#F87171'])
              Text(this.cancelCaptionText())
                .id(this.idPrefix + '_seek_preview_cancel')
                .fontSize(11.5)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FEE2E2')
                .textShadow(SEEK_HUD_TEXT_SHADOW)
            }
            .width(this.effectiveShotBoxW())
            .height(this.effectiveShotBoxH())
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .borderRadius(8)
            .backgroundColor('#C42B0F14')
            .border({ width: 1.2, color: '#EF4444' })
            .hitTestBehavior(HitTestMode.None)
          } else {
            Row({ space: 4 }) {
              Text(Format.durationMs(this.dragPreviewMs))
                .id(this.idPrefix + '_seek_preview_time')
                .fontSize(12)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .textShadow(SEEK_HUD_TEXT_SHADOW)
              Text('/ ' + Format.durationMs(this.durationMs))
                .fontSize(10)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor('#D9FFFFFF')
                .textShadow(SEEK_HUD_TEXT_SHADOW)
              if (this.deltaBadgeText() !== '') {
                Text(this.deltaBadgeText())
                  .id(this.idPrefix + '_seek_preview_delta')
                  .fontSize(10)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accent)
                  .textShadow(SEEK_HUD_TEXT_SHADOW)
              }
            }
            .width(this.effectiveShotBoxW())
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding({ left: 6, right: 6, top: 10, bottom: 4 })
            .borderRadius({ bottomLeft: 8, bottomRight: 8 })
            .linearGradient({
              angle: 180,
              colors: [['#00000000', 0.0], ['#BF000000', 0.55], ['#E6000000', 1.0]]
            })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .id(this.idPrefix + '_seek_preview_thumb')
        .width(this.effectiveShotBoxW())
        .height(this.effectiveShotBoxH())
        .borderRadius(8)
        .clip(true)
        .hitTestBehavior(HitTestMode.None)

        if (!this.isCancelStateNow() && this.viewPointBadgeText !== '') {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(10.5)
              .fontColor([Tokens.accent])
            Text(this.viewPointBadgeText)
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(100, this.placementNow().cardW - 26) })
          }
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#2BFFFFFF')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)
        }

        if (!this.isCancelStateNow() && this.sponsorBadgeText !== '') {
          Row({ space: 4 }) {
            Row()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.sponsorBadgeColor !== '' ? this.sponsorBadgeColor : '#10B981')
              .flexShrink(0)
            Text(this.sponsorBadgeText)
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: Math.max(100, this.placementNow().cardW - 26) })
          }
          .id(this.idPrefix + '_seek_sponsor_badge')
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#2BFFFFFF')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)
        }

        if (!this.isCancelStateNow() && this.showCancelHint) {
          Text('上滑取消跳转')
            .fontSize(10)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor('#B8FFFFFF')
            .hitTestBehavior(HitTestMode.None)
        }
      } else {
        // 无预览帧时自动降级为紧凑跟手时间码浮标（或上滑取消态胶囊）
        if (this.isCancelStateNow()) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(14)
              .fontColor(['#F87171'])
            Text(this.cancelCaptionText())
              .id(this.idPrefix + '_seek_preview_cancel')
              .fontSize(12)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FEE2E2')
              .textShadow(SEEK_HUD_TEXT_SHADOW)
          }
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)
        } else {
          Row({ space: 4 }) {
            Text(Format.durationMs(this.dragPreviewMs))
              .id(this.idPrefix + '_seek_preview_time')
              .fontSize(13.5)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(FontWeight.Bold)
              .fontColor(Mat.videoCtrlFg(this.immersiveActive, false, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .textShadow(SEEK_HUD_TEXT_SHADOW)
            Text('/ ' + Format.durationMs(this.durationMs))
              .fontSize(11)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlSubFg(this.immersiveActive, false, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true))
              .textShadow(SEEK_HUD_TEXT_SHADOW)
            if (this.deltaBadgeText() !== '') {
              Text(this.deltaBadgeText())
                .id(this.idPrefix + '_seek_preview_delta')
                .fontSize(11)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accent)
                .textShadow(SEEK_HUD_TEXT_SHADOW)
            }
          }
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.None)

          if (this.viewPointBadgeText !== '') {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.list_bullet'))
                .fontSize(10.5)
                .fontColor([Tokens.accent])
              Text(this.viewPointBadgeText)
                .fontSize(10.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: Math.max(100, this.placementNow().cardW - 26) })
            }
            .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#2BFFFFFF')
            .alignItems(VerticalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }

          if (this.sponsorBadgeText !== '') {
            Row({ space: 4 }) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.sponsorBadgeColor !== '' ? this.sponsorBadgeColor : '#10B981')
                .flexShrink(0)
              Text(this.sponsorBadgeText)
                .fontSize(10.5)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: Math.max(100, this.placementNow().cardW - 26) })
            }
            .id(this.idPrefix + '_seek_sponsor_badge')
            .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#2BFFFFFF')
            .alignItems(VerticalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }

          if (this.showCancelHint) {
            Text('上滑取消跳转')
              .fontSize(10)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontColor(Mat.videoCtrlSubFg(this.immersiveActive, false, this.materialQuality, '#B3FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .hitTestBehavior(HitTestMode.None)
          }
        }
      }
    }
    .id(this.idPrefix + '_seek_preview_card')
    .width(this.placementNow().cardW)
    .padding(this.hasThumbNow()
      ? { left: 4, right: 4, top: 4, bottom: this.isCancelStateNow() ? 4 : 5 }
      : { left: 12, right: 12, top: 7, bottom: 7 })
    .borderRadius(this.hasThumbNow() ? 11 : Tokens.rCard)
    .backgroundColor(this.isCancelStateNow()
      ? '#E02B0F14'
      : Mat.videoCtrlBg(this.immersiveActive, false, this.materialQuality, '#D9000000'))
    .backgroundEffect(this.isCancelStateNow()
      ? undefined
      : Mat.videoCtrlEffect(this.immersiveActive, false, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(this.isCancelStateNow()
      ? { width: 1, color: '#EF4444' }
      : Mat.videoCtrlBorder(this.immersiveActive, false, this.materialQuality, { width: 0.6, color: '#40FFFFFF' }, this.glassStrength))
    .shadow({ radius: 14, color: '#73000000', offsetX: 0, offsetY: 4 })
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private centerCardInner(inScope: boolean) {
    Column({ space: 5 }) {
      if (this.isCancelStateNow()) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(14)
            .fontColor(['#F87171'])
          Text(this.hud.seekCancelFading ? this.cancelCaptionText() : '松手取消跳转 · 保持原进度')
            .id(this.idPrefix + '_seek_preview_cancel')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FCA5A5')
        }
      } else {
        if (this.hasThumbNow()) {
          VideoShotPreviewCanvas({
            cache: this.videoShotCache,
            sheetUrl: this.dragPreviewSheetUrl,
            col: this.dragPreviewCol,
            row: this.dragPreviewRow,
            renderRev: this.dragPreviewRev,
            boxW: this.previewShotBoxW,
            boxH: this.previewShotBoxH
          })
            .id(this.idPrefix + '_seek_preview_thumb')
        }
        Row({ space: 6 }) {
          Text(Format.durationMs(this.dragPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
            .id(this.idPrefix + '_seek_preview_time')
            .fontSize(Tokens.fsSub)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
            .textShadow(SEEK_HUD_TEXT_SHADOW)
          if (this.deltaBadgeText() !== '') {
            Text(this.deltaBadgeText())
              .id(this.idPrefix + '_seek_preview_delta')
              .fontSize(12)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .textShadow(SEEK_HUD_TEXT_SHADOW)
          }
        }
        .alignItems(VerticalAlign.Center)
        if (this.viewPointBadgeText !== '') {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(11)
              .fontColor([Tokens.accent])
            Text(this.viewPointBadgeText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 200 })
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#33FFFFFF')
          .alignItems(VerticalAlign.Center)
        }
        if (this.sponsorBadgeText !== '') {
          Row({ space: 5 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.sponsorBadgeColor !== '' ? this.sponsorBadgeColor : '#10B981')
              .flexShrink(0)
            Text(this.sponsorBadgeText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 200 })
          }
          .id(this.idPrefix + '_seek_sponsor_badge')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#33FFFFFF')
          .alignItems(VerticalAlign.Center)
        }
        if (this.showCancelHint) {
          Text('上滑取消跳转')
            .fontSize(10.5)
            .fontColor(Mat.videoCtrlSubFg(this.immersiveActive, inScope, this.materialQuality, '#B3FFFFFF', this.glassStrength, this.playerGlassTier, true))
        }
      }
    }
    .id(this.idPrefix + '_seek_preview_card')
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.isCancelStateNow()
      ? '#D92B0F14'
      : Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#CC000000'))
    .backgroundEffect(this.isCancelStateNow()
      ? undefined
      : Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(this.isCancelStateNow()
      ? { width: 1, color: '#EF4444' }
      : Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(this.isCancelStateNow()
      ? undefined
      : Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(this.isCancelStateNow()
      ? Mat.empty()
      : Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private centerCardTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.centerCardInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    if (this.shouldMountNow()) {
      if (this.isCenterStyle()) {
        Stack({ alignContent: Alignment.Center }) {
          Column() {
            if (this.useNativeGlass && !this.isCancelStateNow()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.centerCardTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(Math.max(228, this.previewShotBoxW + 40))
                .height(this.hasThumbNow() ? (this.previewShotBoxH + 88) : (this.sponsorBadgeText !== '' ? 104 : 78))
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
              }
            } else {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                this.centerCardInner(false)
              }
            }
          }
          .opacity(this.hud.seekCancelFading ? this.hud.seekCancelFadeOpacity : 1.0)
          .translate({ y: this.hud.seekCancelFading ? (-8 * (1 - this.hud.seekCancelFadeOpacity)) : 0 })
          .animation(this.hud.seekCancelFading
            ? { duration: Motion.scaleDuration(SEEK_CANCEL_FADE_ANIM_MS, this.animationSpeed, 110), curve: Curve.EaseOut }
            : null)
          .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      } else {
        Stack({ alignContent: Alignment.BottomStart }) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            // 外层负责 0ms 零延迟跟手定位；内层专责上滑取消淡出动画，互不干扰
            Column({ space: 3 }) {
              Column({ space: 3 }) {
                this.followBarCardInner()

                // 底部微指示条：精确对齐当前目标进度在轨道上的水平锚点
                Row() {
                  Row()
                    .width(14)
                    .height(3)
                    .borderRadius(1.5)
                    .backgroundColor(this.isCancelStateNow() ? '#F87171' : Tokens.accent)
                    .translate({ x: Math.max(0, this.placementNow().pointerOffsetX - 7) })
                }
                .width(this.placementNow().cardW)
                .height(3)
                .hitTestBehavior(HitTestMode.None)
              }
              .opacity(this.hud.seekCancelFading ? this.hud.seekCancelFadeOpacity : 1.0)
              .translate({ y: this.hud.seekCancelFading ? (-8 * (1 - this.hud.seekCancelFadeOpacity)) : 0 })
              .animation(this.hud.seekCancelFading
                ? { duration: Motion.scaleDuration(SEEK_CANCEL_FADE_ANIM_MS, this.animationSpeed, 110), curve: Curve.EaseOut }
                : null)
              .hitTestBehavior(HitTestMode.None)
            }
            .translate({
              x: this.placementNow().leftX,
              y: -this.placementNow().bottomOffsetVp
            })
            .hitTestBehavior(HitTestMode.None)
          }
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
      }
    }
  }
}
