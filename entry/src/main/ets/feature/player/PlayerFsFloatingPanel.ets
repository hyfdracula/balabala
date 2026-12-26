import { Haptics } from '../../common/Haptics';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { SubtitleAiBadge } from '../../common/SubtitleAiBadge';
import {
  isAiGeneratedSubtitleTrack,
  subtitleTrackA11yLabel,
  subtitleTrackDisplayBaseLabel
} from '../../common/SubtitleTrackRules';
import { Tokens } from '../../common/Tokens';
import { LiveQualityOption, SubtitleTrackMeta } from '../../common/Types';
import { isHdrQuality, liveQualityLabelOf, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { SPEED_LIST } from './PlayerModels';

export function formatSpeedBadgeText(sp: number): string {
  if (!Number.isFinite(sp) || sp <= 0) {
    return '1.0x';
  }
  if (Math.abs(sp - Math.round(sp)) < 0.005) {
    return sp.toFixed(1) + 'x';
  }
  return sp + 'x';
}

/**
 * 全屏播放页悬浮磨砂玻璃控制面板（倍速 / 分辨率 / 字幕）：
 * - 锚定在对应底栏按钮正上方，点击外部或返回键即刻收起；
 * - 深浅色主题与沉浸光感/实色双皮肤自适应，滚动条清晰可见。
 */
@Component
export struct PlayerFsFloatingPanel {
  @Prop panelKind: string = ''; // 'speed' | 'quality' | 'subtitle'
  @Prop stageW: number = 800;
  @Prop stageH: number = 390;
  @Prop topSafePad: number = 12;
  @Prop bottomOffset: number = 64;
  @Prop anchorCenterX: number = 0;

  @Prop isLive: boolean = false;
  @Prop liveOptions: LiveQualityOption[] = [];
  @Prop currentLiveQn: number = 150;
  @Prop acceptQuality: number[] = [80, 64, 32, 16];
  @Prop currentQuality: number = 80;
  @Prop hasDashVideos: boolean = false;
  @Prop isPlayingOffline: boolean = false;
  @Prop offlineQualityLabel: string = '';
  @Prop dvBadgeText: string = '';
  @Prop playbackSpeed: number = 1.0;

  @Prop subtitleTracks: SubtitleTrackMeta[] = [];
  @Prop subtitleOn: boolean = false;
  @Prop activeSubIdx: number = -1;
  @Prop secondarySubIdx: number = -1;
  @Prop subtitleBottomOffsetFs: number = 9;
  @Prop asrConfigured: boolean = false;
  @Prop asrLoading: boolean = false;
  @Prop asrStatusHint: string = '';
  @Prop hasAsrTrack: boolean = false;

  hasTrackForQnFn: (qn: number) => boolean = () => true;
  onSelectSpeed: (sp: number) => void = () => {};
  onSelectLiveQn: (qn: number) => void = () => {};
  onSelectVodQn: (qn: number) => void = () => {};
  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onTriggerAsr: (forceRefresh: boolean) => void = () => {};
  onAdjustSubtitlePosFs: (deltaPct: number) => void = () => {};
  onOpenSubtitleSettings: () => void = () => {};
  onDismiss: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  private isGlassActive(): boolean {
    return this.glassStrength >= 0 && resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private useNativePanelGlass(): boolean {
    return this.isGlassActive() && Mat.useNativeGlass(this.isGlassActive(), true, this.materialQuality);
  }

  private panelWidth(): number {
    const raw: number = this.panelKind === 'speed' ? 172 : (this.panelKind === 'subtitle' ? 236 : 216);
    return Math.min(raw, Math.max(148, this.stageW - 32));
  }

  private panelMaxHeight(): number {
    const topReserve: number = Math.max(12, this.topSafePad + 8);
    const botReserve: number = Math.max(54, this.bottomOffset + 8);
    const avail: number = Math.max(88, this.stageH - topReserve - botReserve);
    return Math.min(332, avail);
  }

  private estimatedContentHeight(): number {
    if (this.panelKind === 'speed') {
      const n: number = Math.max(1, SPEED_LIST.length);
      return n * 45 + Math.max(0, n - 1) * 0.5 + 8;
    }
    if (this.panelKind === 'quality') {
      const n: number = this.isLive
        ? Math.max(1, this.liveOptions.length)
        : ((this.acceptQuality.length > 0 ? this.acceptQuality.length : 4) + (this.isPlayingOffline ? 1 : 0));
      return n * 46 + Math.max(0, n - 1) * 0.5 + 8;
    }
    const asrExtraH: number = this.isLive ? 0 : 46;
    if (this.subtitleTracks.length === 0) {
      return 146 + asrExtraH;
    }
    let h: number = 45 + this.subtitleTracks.length * 45.5 + 98 + asrExtraH;
    if (this.subtitleTracks.length > 1 && this.subtitleOn && this.activeSubIdx >= 0) {
      h += 28 + 42 + Math.max(0, this.subtitleTracks.length - 1) * 42.5;
    }
    return h;
  }

  private panelResolvedHeight(): number {
    return Math.min(this.panelMaxHeight(), Math.max(96, Math.ceil(this.estimatedContentHeight())));
  }

  private resolvedLeftX(): number {
    const w: number = this.panelWidth();
    const minX: number = 14;
    const maxX: number = Math.max(minX, this.stageW - w - 16);
    let desired: number;
    if (this.anchorCenterX > 0) {
      desired = this.anchorCenterX - w / 2;
    } else if (this.panelKind === 'quality') {
      desired = this.stageW - w - 116;
    } else if (this.panelKind === 'speed') {
      desired = this.stageW - w - 58;
    } else {
      desired = this.stageW - w - 20;
    }
    return Math.max(minX, Math.min(maxX, Math.round(desired)));
  }

  private panelBgColor(inScope: boolean): ResourceColor {
    if (inScope && this.useNativePanelGlass()) {
      return Color.Transparent;
    }
    if (!this.isGlassActive()) {
      return this.themeDark ? '#F2171C28' : '#F5FFFFFF';
    }
    return Color.Transparent;
  }

  private panelBlurEffect(inScope: boolean): BackgroundEffectOptions | undefined {
    if ((inScope && this.useNativePanelGlass()) || !this.isGlassActive()) {
      return undefined;
    }
    return Mat.glassEffect(true, true, this.themeDark, this.materialQuality, this.glassStrength);
  }

  private panelBorder(inScope: boolean): BorderOptions {
    if (inScope && this.useNativePanelGlass()) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (!this.isGlassActive()) {
      const solid: BorderOptions = { width: 1, color: this.themeDark ? '#2BFFFFFF' : '#1F000000' };
      return solid;
    }
    return Mat.glassRimBorder(true, this.themeDark, this.glassStrength);
  }

  private panelShadow(inScope: boolean): ShadowOptions | undefined {
    if (inScope && this.useNativePanelGlass()) {
      return undefined;
    }
    const s: ShadowOptions = {
      radius: 26,
      color: this.themeDark ? '#66000000' : '#3A000000',
      offsetX: 0,
      offsetY: 8
    };
    return s;
  }

  private itemFg(active: boolean): ResourceColor {
    if (active) {
      return this.themeDark ? '#FFFFFF' : '#111318';
    }
    return this.themeDark ? '#E6FFFFFF' : '#262A33';
  }

  private itemSubFg(): ResourceColor {
    return this.themeDark ? '#99FFFFFF' : '#6B7280';
  }

  private dividerColor(): ResourceColor {
    return this.themeDark ? '#24FFFFFF' : '#18000000';
  }

  @Builder
  rowDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.dividerColor())
      .padding({ left: 16, right: 16 })
  }

  @Builder
  speedRows() {
    Column() {
      ForEach(SPEED_LIST, (sp: number, idx: number) => {
        Column() {
          if (idx > 0) {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.dividerColor())
              .margin({ left: 16, right: 16 })
          }
          Row({ space: 8 }) {
            Text(formatSpeedBadgeText(sp))
              .fontSize(15.5)
              .fontWeight(Math.abs(this.playbackSpeed - sp) < 0.01 ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.itemFg(Math.abs(this.playbackSpeed - sp) < 0.01))
              .maxLines(1)
            if (Math.abs(this.playbackSpeed - sp) < 0.01) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
            }
            Blank()
          }
          .width('100%')
          .height(45)
          .padding({ left: 18, right: 16 })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(Math.abs(this.playbackSpeed - sp) < 0.01
            ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
            : Color.Transparent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            Haptics.tick();
            this.onSelectSpeed(sp);
            this.onDismiss();
          })
        }
        .width('100%')
      }, (sp: number) => 'fsp_sp_' + sp + '_' + (Math.abs(this.playbackSpeed - sp) < 0.01 ? '1' : '0'))
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  qualityRows() {
    Column() {
      if (this.isLive) {
        ForEach(this.liveOptions, (opt: LiveQualityOption, idx: number) => {
          Column() {
            if (idx > 0) {
              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.dividerColor())
                .margin({ left: 16, right: 16 })
            }
            Row({ space: 6 }) {
              Text(opt.desc !== '' ? opt.desc : liveQualityLabelOf(opt.qn))
                .fontSize(15)
                .fontWeight(this.currentLiveQn === opt.qn ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.itemFg(this.currentLiveQn === opt.qn))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.currentLiveQn === opt.qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                  .flexShrink(0)
              }
              Blank()
            }
            .width('100%')
            .height(46)
            .padding({ left: 18, right: 16 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.currentLiveQn === opt.qn
              ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
              : Color.Transparent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onSelectLiveQn(opt.qn);
              this.onDismiss();
            })
          }
          .width('100%')
        }, (opt: LiveQualityOption) => 'fsp_lqn_' + opt.qn + '_' + (this.currentLiveQn === opt.qn ? '1' : '0'))
      } else {
        if (this.isPlayingOffline) {
          Column() {
            Row({ space: 6 }) {
              Text(this.offlineQualityLabel !== ''
                ? ('本地缓存 · ' + this.offlineQualityLabel)
                : '本地离线缓存')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.itemFg(true))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                .flexShrink(0)
              Blank()
            }
            .id('player_fs_quality_offline_row')
            .width('100%')
            .height(46)
            .padding({ left: 18, right: 14 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#14000000')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onDismiss();
            })
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.dividerColor())
              .margin({ left: 16, right: 16 })
          }
          .width('100%')
        }
        ForEach(
          this.acceptQuality.length > 0 ? this.acceptQuality : [80, 64, 32, 16],
          (qn: number, idx: number) => {
            Column() {
              if (idx > 0) {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(this.dividerColor())
                  .margin({ left: 16, right: 16 })
              }
              Row({ space: 6 }) {
                Text(qualityLabelOf(qn))
                  .fontSize(15)
                  .fontWeight(!this.isPlayingOffline && this.currentQuality === qn ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.itemFg(!this.isPlayingOffline && this.currentQuality === qn))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                if (!this.isPlayingOffline && this.currentQuality === qn) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(15)
                    .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                    .flexShrink(0)
                }
                if (isHdrQuality(qn)) {
                  Text(qn === 126 ? 'Dolby' : 'HDR')
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#D97706')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#29F59E0B')
                    .flexShrink(0)
                }
                if (qn === 126 && this.dvBadgeText !== '') {
                  Text(this.dvBadgeText)
                    .fontSize(9.5)
                    .fontColor(this.itemSubFg())
                    .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#14000000')
                    .flexShrink(0)
                } else if (qn === 125 && !SafeArea.isDisplayHdrSupported()) {
                  Text('SDR')
                    .fontSize(9.5)
                    .fontColor(this.itemSubFg())
                    .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#14000000')
                    .flexShrink(0)
                }
                if (qn >= 112 && this.hasDashVideos && !this.hasTrackForQnFn(qn)) {
                  Text('大会员')
                    .fontSize(9.5)
                    .fontColor(Tokens.accent)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
                Blank()
              }
              .id('player_fs_quality_row_' + String(qn))
              .width('100%')
              .height(46)
              .padding({ left: 18, right: 14 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(!this.isPlayingOffline && this.currentQuality === qn
                ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
                : Color.Transparent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                Haptics.tick();
                this.onSelectVodQn(qn);
                this.onDismiss();
              })
            }
            .width('100%')
          },
          (qn: number) => 'fsp_qn_' + qn + '_' + (!this.isPlayingOffline && this.currentQuality === qn ? '1' : '0') + '_' + (qn === 126 ? this.dvBadgeText : '')
        )
      }
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  asrSubtitleActionRow() {
    if (!this.isLive) {
      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(this.dividerColor())
        .margin({ left: 16, right: 16 })

      Row({ space: 6 }) {
        if (this.asrLoading) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(Tokens.accent)
            .flexShrink(0)
          Text(this.asrStatusHint !== '' ? this.asrStatusHint : '正在语音转写...')
            .fontSize(13.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        } else {
          SymbolGlyph(this.hasAsrTrack ? $r('sys.symbol.arrow_clockwise') : $r('sys.symbol.wand_and_stars'))
            .fontSize(14)
            .fontColor([Tokens.accent])
            .flexShrink(0)
          Text(this.hasAsrTrack
            ? '重新语音转写'
            : (this.subtitleTracks.length > 0 ? '改用语音转写' : '语音转写字幕'))
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (!this.asrConfigured) {
            Text('配置')
              .fontSize(9.5)
              .fontColor(this.itemSubFg())
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#14000000')
              .flexShrink(0)
          }
          Blank()
        }
      }
      .width('100%')
      .height(45)
      .padding({ left: 18, right: 16 })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        if (this.asrLoading) {
          return;
        }
        Haptics.tap();
        this.onDismiss();
        this.onTriggerAsr(this.hasAsrTrack);
      })
    }
  }

  @Builder
  subtitleRows() {
    Column() {
      if (this.subtitleTracks.length === 0) {
        Row({ space: 6 }) {
          Text('当前视频暂无官方外挂字幕')
            .fontSize(13.5)
            .fontColor(this.itemSubFg())
            .maxLines(1)
        }
        .width('100%')
        .height(44)
        .padding({ left: 18, right: 16 })
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 6 }) {
          Text('关闭字幕')
            .fontSize(15)
            .fontWeight((!this.subtitleOn || this.activeSubIdx < 0) ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.itemFg(!this.subtitleOn || this.activeSubIdx < 0))
          if (!this.subtitleOn || this.activeSubIdx < 0) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(15)
              .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
          }
          Blank()
        }
        .id('player_fs_subtitle_close_row')
        .width('100%')
        .height(45)
        .padding({ left: 18, right: 16 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor((!this.subtitleOn || this.activeSubIdx < 0)
          ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
          : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tick();
          this.onSelectSubtitleTrack(-1);
          this.onDismiss();
        })

        ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, idx: number) => {
          Column() {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.dividerColor())
              .margin({ left: 16, right: 16 })
            Row({ space: 6 }) {
              Text(subtitleTrackDisplayBaseLabel(tr))
                .fontSize(15)
                .fontWeight(this.subtitleOn && this.activeSubIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.itemFg(this.subtitleOn && this.activeSubIdx === idx))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (isAiGeneratedSubtitleTrack(tr)) {
                SubtitleAiBadge({
                  onAccentBg: false,
                  compact: false,
                  badgeId: 'player_fs_sub1_ai_badge_' + idx
                })
              }
              if (this.subtitleOn && this.activeSubIdx === idx) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                  .flexShrink(0)
              }
              Blank()
            }
            .id('player_fs_subtitle_track_row_' + String(idx))
            .accessibilityText(subtitleTrackA11yLabel(tr, '', this.subtitleOn && this.activeSubIdx === idx))
            .width('100%')
            .height(45)
            .padding({ left: 18, right: 16 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.subtitleOn && this.activeSubIdx === idx
              ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
              : Color.Transparent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onSelectSubtitleTrack(idx);
              this.onDismiss();
            })
          }
          .width('100%')
        }, (tr: SubtitleTrackMeta, idx: number) =>
          'fsp_sub1_' + tr.id + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
          idx + '_' + (this.subtitleOn && this.activeSubIdx === idx ? '1' : '0')
        )

        if (this.subtitleTracks.length > 1 && this.subtitleOn && this.activeSubIdx >= 0) {
          Row() {
            Text('双语副字幕')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.itemSubFg())
          }
          .width('100%')
          .padding({ left: 18, right: 16, top: 8, bottom: 4 })

          Row({ space: 6 }) {
            Text('关闭副字幕')
              .fontSize(14)
              .fontWeight(this.secondarySubIdx < 0 ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.itemFg(this.secondarySubIdx < 0))
            if (this.secondarySubIdx < 0) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(14)
                .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
            }
            Blank()
          }
          .width('100%')
          .height(42)
          .padding({ left: 18, right: 16 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            Haptics.tick();
            this.onSelectSecondarySubtitleTrack(-1);
            this.onDismiss();
          })

          ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, idx: number) => {
            if (idx !== this.activeSubIdx) {
              Column() {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(this.dividerColor())
                  .margin({ left: 16, right: 16 })
                Row({ space: 6 }) {
                  Text(subtitleTrackDisplayBaseLabel(tr))
                    .fontSize(14)
                    .fontWeight(this.secondarySubIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.itemFg(this.secondarySubIdx === idx))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)
                  if (isAiGeneratedSubtitleTrack(tr)) {
                    SubtitleAiBadge({
                      onAccentBg: false,
                      compact: true,
                      badgeId: 'player_fs_sub2_ai_badge_' + idx
                    })
                  }
                  if (this.secondarySubIdx === idx) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(14)
                      .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                      .flexShrink(0)
                  }
                  Blank()
                }
                .accessibilityText(subtitleTrackA11yLabel(tr, '副字幕 ', this.secondarySubIdx === idx))
                .width('100%')
                .height(42)
                .padding({ left: 18, right: 16 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  Haptics.tick();
                  this.onSelectSecondarySubtitleTrack(idx);
                  this.onDismiss();
                })
              }
              .width('100%')
            }
          }, (tr: SubtitleTrackMeta, idx: number) =>
            'fsp_sub2_' + tr.id + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
            idx + '_' + this.activeSubIdx + '_' + (this.secondarySubIdx === idx ? '1' : '0')
          )
        }
      }

      // 自备语音转写兜底入口（无官方字幕或需要重新转写时一键生成/刷新画面字幕）
      this.asrSubtitleActionRow()

      // 横屏距底位置快捷微调行（一键上移/下移，实时所见即所得）
      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(this.dividerColor())
        .margin({ left: 16, right: 16 })

      Row({ space: 6 }) {
        Text('距底')
          .fontSize(13)
          .fontColor(this.itemSubFg())
        Blank()
        Text('下移')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.itemFg(false))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? '#24FFFFFF' : '#14000000')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            this.onAdjustSubtitlePosFs(-3);
          })
        Text(this.subtitleBottomOffsetFs + '%')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accent)
          .width(34)
          .textAlign(TextAlign.Center)
        Text('上移')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.itemFg(false))
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? '#24FFFFFF' : '#14000000')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            this.onAdjustSubtitlePosFs(3);
          })
      }
      .width('100%')
      .height(44)
      .padding({ left: 18, right: 14 })
      .alignItems(VerticalAlign.Center)

      Row()
        .width('100%')
        .height(0.5)
        .backgroundColor(this.dividerColor())
        .margin({ left: 16, right: 16 })

      // 直达完整字幕位置与样式自定义抽屉
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
          .fontSize(14)
          .fontColor([Tokens.accent])
        Text('字幕位置与样式自定义')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
        Blank()
      }
      .id('player_fs_subtitle_style_btn')
      .width('100%')
      .height(45)
      .padding({ left: 18, right: 16 })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        Haptics.tap();
        this.onDismiss();
        this.onOpenSubtitleSettings();
      })
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  panelScrollInner(inScope: boolean) {
    Scroll() {
      Column() {
        if (this.panelKind === 'speed') {
          this.speedRows()
        } else if (this.panelKind === 'quality') {
          this.qualityRows()
        } else if (this.panelKind === 'subtitle') {
          this.subtitleRows()
        }
      }
      .width('100%')
    }
    .id('player_fs_floating_panel')
    .width(inScope ? '100%' : this.panelWidth())
    .height(inScope ? '100%' : undefined)
    .constraintSize({ maxHeight: this.panelMaxHeight() })
    .scrollBar(BarState.Auto)
    .edgeEffect(EdgeEffect.Spring)
    .borderRadius(22)
    .clip(true)
    .backgroundColor(this.panelBgColor(inScope))
    .backgroundEffect(this.panelBlurEffect(inScope))
    .border(this.panelBorder(inScope))
    .shadow(this.panelShadow(inScope))
    .systemMaterial(inScope && this.useNativePanelGlass()
      ? Mat.sheetMaterial(true, this.themeDark, this.materialQuality, true, this.glassStrength)
      : Mat.empty())
  }

  @Builder
  panelScrollTabBar() {
    WithTheme({ colorMode: this.themeDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
      Stack({ alignContent: Alignment.Center }) {
        this.panelScrollInner(true)
      }
      .width('100%')
      .height('100%')
      .clip(false)
      .backgroundColor(Color.Transparent)
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      // 点击空白区域即刻收起面板
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.onDismiss();
        })

      if (this.useNativePanelGlass()) {
        WithTheme({ colorMode: this.themeDark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT }) {
          Tabs({ barPosition: BarPosition.End }) {
            TabContent() {
              Column()
                .width('100%')
                .height('100%')
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.None)
            }
            .tabBar(this.panelScrollTabBar())
          }
          .vertical(false)
          .scrollable(false)
          .barOverlap(true)
          .barBackgroundColor(Color.Transparent)
          .barBackgroundBlurStyle(BlurStyle.NONE)
          .barWidth('100%')
          .barHeight('100%')
          .divider(null)
          .width(this.panelWidth())
          .height(this.panelResolvedHeight())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .margin({
            left: this.resolvedLeftX(),
            bottom: Math.max(54, this.bottomOffset)
          })
          .transition(
            TransitionEffect.OPACITY
              .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
              .combine(TransitionEffect.translate({ y: 10 }))
              .animation(Motion.flagshipSnappy(0, this.animationSpeed))
          )
        }
      } else {
        Column() {
          this.panelScrollInner(false)
        }
        .margin({
          left: this.resolvedLeftX(),
          bottom: Math.max(54, this.bottomOffset)
        })
        .transition(
          TransitionEffect.OPACITY
            .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
            .combine(TransitionEffect.translate({ y: 10 }))
            .animation(Motion.flagshipSnappy(0, this.animationSpeed))
        )
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Default)
  }
}
