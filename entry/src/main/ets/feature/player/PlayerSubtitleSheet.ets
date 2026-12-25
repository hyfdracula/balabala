import { Haptics } from '../../common/Haptics';
import { Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { SubtitleAiBadge } from '../../common/SubtitleAiBadge';
import {
  isAiGeneratedSubtitleTrack,
  subtitleTrackA11yLabel,
  subtitleTrackDisplayBaseLabel
} from '../../common/SubtitleTrackRules';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { PlayStreamBundle, SubtitleCue, SubtitleTrackMeta } from '../../common/Types';
import { AiClientApi, ASR_LOCAL_TRACK_ID, AsrTranscribeResult } from '../../core/api/AiClientApi';
import { AsrAudioSourceCandidate } from '../../core/api/AsrAudioPolicy';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { clonePlayerControlLayout } from './PlayerControlLayout';
import { playerPickAsrAudioCandidates } from './PlayerPureHelpers';
import {
  SUBTITLE_CTRL_BTN_MODES,
  SUBTITLE_CTRL_BTN_TAP_MODES,
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  playerShouldShowSubtitleCtrlBtn,
  playerShouldShowSubtitlePillInTopBar,
  playerSubtitleCtrlBtnLabel,
  subtitleCtrlBtnModeLabel,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeLabel,
  subtitleCtrlBtnTapModeShortLabel,
  subtitleTrackChipLabel
} from './PlayerSubtitleRules';

export {
  SUBTITLE_CTRL_BTN_MODES,
  SUBTITLE_CTRL_BTN_TAP_MODES,
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  playerShouldShowSubtitleCtrlBtn,
  playerShouldShowSubtitlePillInTopBar,
  playerSubtitleCtrlBtnLabel,
  subtitleCtrlBtnModeLabel,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeLabel,
  subtitleCtrlBtnTapModeShortLabel,
  subtitleTrackChipLabel
} from './PlayerSubtitleRules';

export interface SubtitleChoice {
  id: string;
  label: string;
}

export interface SubtitleColorChoice {
  name: string;
  hex: string;
}

export interface SubtitlePresetChoice {
  id: string;
  label: string;
  desc: string;
}

export interface SubtitlePosQuickChoice {
  pct: number;
  label: string;
}

export const SUBTITLE_ALIGN_CHOICES: SubtitleChoice[] = [
  { id: 'left', label: '居左' },
  { id: 'center', label: '居中' },
  { id: 'right', label: '居右' }
];

export const SUBTITLE_WEIGHT_CHOICES: SubtitleChoice[] = [
  { id: 'normal', label: '常规' },
  { id: 'medium', label: '中等' },
  { id: 'bold', label: '加粗' }
];

export const SUBTITLE_STROKE_CHOICES: SubtitleChoice[] = [
  { id: 'none', label: '无' },
  { id: 'shadow', label: '柔和投影' },
  { id: 'outline', label: '清晰描边' }
];

export const SUBTITLE_TEXT_COLORS: SubtitleColorChoice[] = [
  { name: '纯白', hex: '#FFFFFF' },
  { name: '暖黄', hex: '#FFE066' },
  { name: '晴空', hex: '#7DD3FC' },
  { name: '樱粉', hex: '#FDA4AF' },
  { name: '柔绿', hex: '#86EFAC' },
  { name: '暖米', hex: '#F5F5DC' }
];

export const SUBTITLE_BG_COLORS: SubtitleColorChoice[] = [
  { name: '纯黑', hex: '#000000' },
  { name: '午夜蓝', hex: '#0F172A' },
  { name: '暖炭', hex: '#1F1A17' },
  { name: '深墨绿', hex: '#0D241E' }
];

export const SUBTITLE_PRESETS: SubtitlePresetChoice[] = [
  { id: 'default', label: '默认清晰', desc: '半透黑底 · 白字投影 · 9% 距底' },
  { id: 'cinema', label: '影院无底框', desc: '透明无底框 · 加粗描边 · 10% 距底' },
  { id: 'classic_yellow', label: '经典黄字', desc: '暖黄加粗 · 清晰描边 · 11% 距底' },
  { id: 'high_pos', label: '高位防遮挡', desc: '18% 距底 · 避让硬字幕与底栏' }
];

export const SUBTITLE_FS_POS_QUICKS: SubtitlePosQuickChoice[] = [
  { pct: 5, label: '偏低 5%' },
  { pct: 9, label: '默认 9%' },
  { pct: 16, label: '居中偏下 16%' },
  { pct: 24, label: '偏高 24%' },
  { pct: 34, label: '高位 34%' }
];

export function subtitleHexWithAlpha(rgbHex: string, alpha: number): string {
  const clamped: number = Math.max(0, Math.min(1, Number.isFinite(alpha) ? alpha : 0.6));
  if (clamped <= 0.005) {
    return '#00000000';
  }
  const clean: string = rgbHex.trim().toUpperCase();
  const body: string = /^#[0-9A-F]{6}$/.test(clean) ? clean.slice(1) : '000000';
  const aInt: number = Math.max(0, Math.min(255, Math.round(clamped * 255)));
  const aHex: string = aInt < 16 ? ('0' + aInt.toString(16).toUpperCase()) : aInt.toString(16).toUpperCase();
  return '#' + aHex + body;
}

export function subtitleFontWeightOf(mode: string): FontWeight {
  if (mode === 'bold') {
    return FontWeight.Bold;
  }
  if (mode === 'normal') {
    return FontWeight.Normal;
  }
  return FontWeight.Medium;
}

export function subtitleTextShadowOf(strokeStyle: string): ShadowOptions | Array<ShadowOptions> {
  if (strokeStyle === 'outline') {
    const out: Array<ShadowOptions> = [
      { radius: 2, color: '#EB000000', offsetX: 1.2, offsetY: 1.2 },
      { radius: 2, color: '#EB000000', offsetX: -1.2, offsetY: -1.2 },
      { radius: 2, color: '#EB000000', offsetX: 1.2, offsetY: -1.2 },
      { radius: 2, color: '#EB000000', offsetX: -1.2, offsetY: 1.2 }
    ];
    return out;
  }
  if (strokeStyle === 'none') {
    const none: ShadowOptions = { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 };
    return none;
  }
  const soft: ShadowOptions = { radius: 4, color: '#CC000000', offsetX: 0, offsetY: 1.5 };
  return soft;
}

export function subtitleTextAlignOf(align: string): TextAlign {
  if (align === 'left') {
    return TextAlign.Start;
  }
  if (align === 'right') {
    return TextAlign.End;
  }
  return TextAlign.Center;
}

export function subtitleHorizAlignOf(align: string): HorizontalAlign {
  if (align === 'left') {
    return HorizontalAlign.Start;
  }
  if (align === 'right') {
    return HorizontalAlign.End;
  }
  return HorizontalAlign.Center;
}

export function detectSubtitlePreset(cfg: AppSettings): string {
  if (cfg.subtitleBgOpacity <= 0.02 && cfg.subtitleStrokeStyle === 'outline' &&
    cfg.subtitleTextColor.toUpperCase() === '#FFFFFF' && cfg.subtitleFontWeight === 'bold') {
    return 'cinema';
  }
  if (cfg.subtitleTextColor.toUpperCase() === '#FFE066' && cfg.subtitleStrokeStyle === 'outline') {
    return 'classic_yellow';
  }
  if (cfg.subtitleBottomOffsetFs >= 17 && cfg.subtitleBottomOffsetFs <= 19 &&
    cfg.subtitleTextColor.toUpperCase() === '#FFFFFF' && cfg.subtitleBgOpacity >= 0.6) {
    return 'high_pos';
  }
  if (cfg.subtitleBottomOffsetFs === 9 && cfg.subtitleBottomOffset === 6 &&
    cfg.subtitleFontSize === 14 && cfg.subtitleFontWeight === 'medium' &&
    cfg.subtitleTextColor.toUpperCase() === '#FFFFFF' && cfg.subtitleStrokeStyle === 'shadow' &&
    Math.abs(cfg.subtitleBgOpacity - 0.6) < 0.03 && cfg.subtitleBgColor.toUpperCase() === '#000000' &&
    cfg.subtitleBgRadius === 6 && cfg.subtitleHorizontalAlign === 'center') {
    return 'default';
  }
  return 'custom';
}

export function applySubtitlePresetTo(cfg: AppSettings, preset: string): void {
  if (preset === 'cinema') {
    cfg.subtitleBottomOffsetFs = 10;
    cfg.subtitleBottomOffset = 6;
    cfg.subtitleFontSize = 16;
    cfg.subtitleFontWeight = 'bold';
    cfg.subtitleTextColor = '#FFFFFF';
    cfg.subtitleStrokeStyle = 'outline';
    cfg.subtitleBgOpacity = 0;
    cfg.subtitleBgColor = '#000000';
    cfg.subtitleBgRadius = 6;
    cfg.subtitleOpacity = 1.0;
    cfg.subtitleHorizontalAlign = 'center';
    cfg.subtitleMaxWidthPct = 84;
    return;
  }
  if (preset === 'classic_yellow') {
    cfg.subtitleBottomOffsetFs = 11;
    cfg.subtitleBottomOffset = 7;
    cfg.subtitleFontSize = 16;
    cfg.subtitleFontWeight = 'bold';
    cfg.subtitleTextColor = '#FFE066';
    cfg.subtitleStrokeStyle = 'outline';
    cfg.subtitleBgOpacity = 0.45;
    cfg.subtitleBgColor = '#000000';
    cfg.subtitleBgRadius = 6;
    cfg.subtitleOpacity = 1.0;
    cfg.subtitleHorizontalAlign = 'center';
    cfg.subtitleMaxWidthPct = 84;
    return;
  }
  if (preset === 'high_pos') {
    cfg.subtitleBottomOffsetFs = 18;
    cfg.subtitleBottomOffset = 12;
    cfg.subtitleFontSize = 15;
    cfg.subtitleFontWeight = 'medium';
    cfg.subtitleTextColor = '#FFFFFF';
    cfg.subtitleStrokeStyle = 'shadow';
    cfg.subtitleBgOpacity = 0.65;
    cfg.subtitleBgColor = '#000000';
    cfg.subtitleBgRadius = 8;
    cfg.subtitleOpacity = 1.0;
    cfg.subtitleHorizontalAlign = 'center';
    cfg.subtitleMaxWidthPct = 86;
    return;
  }
  resetSubtitleStyleDefaultsTo(cfg);
}

export function resetSubtitleStyleDefaultsTo(cfg: AppSettings): void {
  cfg.subtitleFontSize = 14;
  cfg.secondarySubFontSize = 12;
  cfg.secondarySubOpacity = 0.85;
  cfg.subtitleSpacing = 4;
  cfg.subtitleBottomOffsetFs = 9;
  cfg.subtitleBottomOffset = 6;
  cfg.subtitleHorizontalAlign = 'center';
  cfg.subtitleMaxWidthPct = 86;
  cfg.subtitleFontWeight = 'medium';
  cfg.subtitleTextColor = '#FFFFFF';
  cfg.subtitleStrokeStyle = 'shadow';
  cfg.subtitleBgOpacity = 0.6;
  cfg.subtitleBgColor = '#000000';
  cfg.subtitleBgRadius = 6;
  cfg.subtitleOpacity = 1.0;
}

export function subtitleStyleSummaryText(cfg: AppSettings): string {
  const preset: string = detectSubtitlePreset(cfg);
  let tag: string = '自定义';
  if (preset === 'default') {
    tag = '默认清晰';
  } else if (preset === 'cinema') {
    tag = '影院无底框';
  } else if (preset === 'classic_yellow') {
    tag = '经典黄字';
  } else if (preset === 'high_pos') {
    tag = '高位防遮挡';
  }
  return '横屏距底 ' + cfg.subtitleBottomOffsetFs + '% · ' + cfg.subtitleFontSize + 'vp · ' + tag;
}

/**
 * 实时 AI / CC 字幕效果预览画布：
 * - 模拟横屏视频画面与底部导航手势条，实时反映距底百分比、字号、字重、颜色、描边/阴影、底框、对齐与双语间距。
 */
@Component
export struct SubtitlePreviewCard {
  @Prop fontSize: number = 14;
  @Prop secondaryFontSize: number = 12;
  @Prop secondaryOpacity: number = 0.85;
  @Prop spacing: number = 4;
  @Prop bottomOffsetFs: number = 9;
  @Prop horizontalAlign: string = 'center';
  @Prop maxWidthPct: number = 86;
  @Prop fontWeightMode: string = 'medium';
  @Prop textColor: string = '#FFFFFF';
  @Prop strokeStyle: string = 'shadow';
  @Prop bgOpacity: number = 0.6;
  @Prop bgColor: string = '#000000';
  @Prop bgRadius: number = 6;
  @Prop overallOpacity: number = 1.0;
  @Prop showSecondary: boolean = true;
  @Prop cardHeight: number = 126;

  private previewBottomPad(): number {
    const clamped: number = Math.max(2, Math.min(45, this.bottomOffsetFs));
    return Math.max(5, Math.min(this.cardHeight - 44, Math.round(this.cardHeight * clamped / 100)));
  }

  private previewPrimaryFont(): number {
    return Math.max(10.5, Math.min(20, Math.round(this.fontSize * 0.86)));
  }

  private previewSecondaryFont(): number {
    return Math.max(9.5, Math.min(16, Math.round(this.secondaryFontSize * 0.84)));
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 模拟横屏视频明暗画面背景（便于同时观察字幕在暗部与亮部的对比度）
      Column()
        .width('100%')
        .height('100%')
        .linearGradient({
          angle: 135,
          colors: [['#111827', 0.0], ['#24344D', 0.45], ['#52657F', 0.72], ['#151C28', 1.0]]
        })

      // 顶部状态角标
      Row() {
        Text('横屏预览')
          .fontSize(10)
          .fontColor('#CCFFFFFF')
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#59000000')
        Blank()
        Text('距底 ' + this.bottomOffsetFs + '% · ' + this.fontSize + 'vp')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F2FFFFFF')
          .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#59000000')
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8 })
      .position({ x: 0, y: 0 })

      // 实时渲染主/副字幕
      Column({ space: Math.max(0, Math.round(this.spacing * 0.75)) }) {
        Text('AI 字幕位置与样式实时预览')
          .fontSize(this.previewPrimaryFont())
          .fontWeight(subtitleFontWeightOf(this.fontWeightMode))
          .fontColor(this.textColor)
          .textAlign(subtitleTextAlignOf(this.horizontalAlign))
          .textShadow(subtitleTextShadowOf(this.strokeStyle))
          .maxLines(2)
          .padding(this.bgOpacity > 0.01
            ? { left: 9, right: 9, top: 3.5, bottom: 3.5 }
            : { left: 3, right: 3, top: 1.5, bottom: 1.5 })
          .borderRadius(this.bgRadius)
          .backgroundColor(subtitleHexWithAlpha(this.bgColor, this.bgOpacity))
          .constraintSize({ maxWidth: this.maxWidthPct + '%' })

        if (this.showSecondary) {
          Text('Real-time bilingual subtitle preview')
            .fontSize(this.previewSecondaryFont())
            .fontWeight(FontWeight.Normal)
            .fontColor(this.textColor)
            .opacity(this.secondaryOpacity)
            .textAlign(subtitleTextAlignOf(this.horizontalAlign))
            .textShadow(subtitleTextShadowOf(this.strokeStyle))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .padding(this.bgOpacity > 0.01
              ? { left: 8, right: 8, top: 2.5, bottom: 2.5 }
              : { left: 3, right: 3, top: 1, bottom: 1 })
            .borderRadius(this.bgRadius)
            .backgroundColor(subtitleHexWithAlpha(this.bgColor, Math.max(0, this.bgOpacity * 0.85)))
            .constraintSize({ maxWidth: Math.max(46, this.maxWidthPct - 2) + '%' })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, bottom: this.previewBottomPad() })
      .alignItems(subtitleHorizAlignOf(this.horizontalAlign))
      .opacity(this.overallOpacity)

      // 底部模拟系统手势指示条，直观参照距底安全高度
      Row()
        .width(56)
        .height(3)
        .borderRadius(1.5)
        .backgroundColor('#66FFFFFF')
        .margin({ bottom: 4 })
    }
    .width('100%')
    .height(this.cardHeight)
    .borderRadius(Tokens.rMd)
    .clip(true)
    .border({ width: 0.5, color: Tokens.line })
  }
}

/**
 * 播放页专属 AI / CC 字幕与自定义样式抽屉：
 * - Tab 1「轨道与转写」：开关与官方主/副字幕轨、无官方字幕时一键调用 AI 语音转写生成画面字幕、SRT/VTT 导出、播放控件按钮显示自定义；
 * - Tab 2「位置与样式」：所见即所得实时预览画布 + 4 套风格预设 + 横屏/半屏距底位置、字号、字重、颜色、描边/阴影、背景底框、对齐、行宽与双语样式全量定制。
 */
@Component
export struct PlayerSubtitleSheetView {
  @Prop @Watch('onInitialTabChange') initialTab: string = 'tracks'; // 'tracks' | 'style'
  @Prop isStory: boolean = false;
  @Prop subtitleTracks: SubtitleTrackMeta[] = [];
  @Prop hasSubtitleCues: boolean = false;
  @Prop subtitleOn: boolean = false;
  @Prop activeSubIdx: number = -1;
  @Prop secondarySubIdx: number = -1;
  @Prop asrLoading: boolean = false;
  @Prop asrHint: string = '';
  @Prop asrError: string = '';
  @Prop bottomInset: number = 20;

  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onGenerateAsrSubtitle: () => void = () => {};
  onOpenAsrSettings: () => void = () => {};
  onExportSubtitles: (fmt: 'srt' | 'vtt') => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('playbackRev') @Watch('onExternalRev') playbackRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeTab: string = 'tracks';

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
    this.activeTab = this.initialTab === 'style' ? 'style' : 'tracks';
  }

  private onInitialTabChange(): void {
    this.activeTab = this.initialTab === 'style' ? 'style' : 'tracks';
  }

  private onExternalRev(): void {
    this.cfg = PrefsStore.settings();
  }

  private mutate(fn: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    fn(s);
    PrefsStore.saveSettings(s);
    this.cfg = PrefsStore.settings();
  }

  @Builder
  tabPill(id: string, label: string) {
    Text(label)
      .fontSize(12.5)
      .fontWeight(this.activeTab === id ? FontWeight.Bold : FontWeight.Medium)
      .fontColor(this.activeTab === id ? Tokens.accentInk : Tokens.fg)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .padding({ top: 7.5, bottom: 7.5 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.activeTab === id ? Tokens.accent : Color.Transparent)
      .onClick(() => {
        if (this.activeTab !== id) {
          Haptics.tick();
          this.activeTab = id;
        }
      })
  }

  build() {
    Column({ space: 0 }) {
      // 标题栏：标题 + 一键恢复默认样式
      Row({ space: 8 }) {
        Text('AI / CC 字幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        if (this.activeTab === 'style') {
          Text('恢复默认')
            .fontSize(11.5)
            .fontColor(Tokens.fg)
            .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.soft();
              this.mutate((c: AppSettings) => {
                resetSubtitleStyleDefaultsTo(c);
              });
              Toast.info('已恢复字幕默认位置与样式');
            })
        } else if (this.hasSubtitleCues) {
          Row({ space: 6 }) {
            Text('SRT')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                this.onExportSubtitles('srt');
              })
            Text('VTT')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 9, right: 9, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                this.onExportSubtitles('vtt');
              })
          }
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 14, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      Column({ space: 14 }) {
        // 双页签切换：轨道与转写 | 位置与样式
        Row({ space: 4 }) {
          this.tabPill('tracks', '轨道与 AI 转写')
          this.tabPill('style', '位置与样式')
        }
        .width('100%')
        .padding(3)
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)

        if (this.activeTab === 'tracks') {
          // 1. 当前视频字幕轨选择
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('当前视频字幕轨')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .flexShrink(0)
              Blank()
              if (this.subtitleOn && this.activeSubIdx >= 0 && this.activeSubIdx < this.subtitleTracks.length) {
                Row({ space: 4 }) {
                  Text('已开启 · ' + subtitleTrackDisplayBaseLabel(this.subtitleTracks[this.activeSubIdx]))
                    .fontSize(11)
                    .fontColor(Tokens.accent)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 160 })
                  if (isAiGeneratedSubtitleTrack(this.subtitleTracks[this.activeSubIdx])) {
                    SubtitleAiBadge({
                      onAccentBg: false,
                      compact: true,
                      badgeId: this.isStory ? 'story_sub_sheet_active_ai_badge' : 'sub_sheet_active_ai_badge'
                    })
                  }
                }
                .alignItems(VerticalAlign.Center)
                .flexShrink(1)
              } else {
                Text(this.subtitleTracks.length > 0 ? '已关闭（可手动点选）' : '暂无官方外挂字幕')
                  .fontSize(11)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.subtitleTracks.length > 0) {
              Flex({ wrap: FlexWrap.Wrap }) {
                Text('关闭字幕')
                  .id(this.isStory ? 'story_sub_sheet_close_btn' : 'sub_sheet_close_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight((!this.subtitleOn || this.activeSubIdx < 0) ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor((!this.subtitleOn || this.activeSubIdx < 0) ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor((!this.subtitleOn || this.activeSubIdx < 0) ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tick();
                    this.onSelectSubtitleTrack(-1);
                  })

                ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
                  Row({ space: 5 }) {
                    Text(subtitleTrackDisplayBaseLabel(tr))
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(this.subtitleOn && this.activeSubIdx === tIdx ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: 220 })
                    if (isAiGeneratedSubtitleTrack(tr)) {
                      SubtitleAiBadge({
                        onAccentBg: this.subtitleOn && this.activeSubIdx === tIdx,
                        compact: false,
                        badgeId: (this.isStory ? 'story_sub_sheet_ai_badge_' : 'sub_sheet_ai_badge_') + tIdx
                      })
                    }
                  }
                  .accessibilityText(subtitleTrackA11yLabel(tr, '', this.subtitleOn && this.activeSubIdx === tIdx))
                  .padding({ left: 12, right: isAiGeneratedSubtitleTrack(tr) ? 9 : 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                  .alignItems(VerticalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tick();
                    this.onSelectSubtitleTrack(tIdx);
                  })
                }, (tr: SubtitleTrackMeta, tIdx: number) =>
                  'psub1_' + tr.id + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
                  tIdx + '_' + (this.subtitleOn && this.activeSubIdx === tIdx ? '1' : '0')
                )
              }
              .width('100%')
            }

            // 双语副字幕轨
            if (this.subtitleTracks.length > 1 && this.subtitleOn && this.activeSubIdx >= 0) {
              Column({ space: 6 }) {
                Text('双语副字幕（同屏对照）')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  Text('关闭副字幕')
                    .fontSize(11.5)
                    .fontWeight(this.secondarySubIdx < 0 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.secondarySubIdx < 0 ? Tokens.accentInk : Tokens.fg)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.secondarySubIdx < 0 ? Tokens.accent : Tokens.surface2)
                    .onClick(() => {
                      Haptics.tick();
                      this.onSelectSecondarySubtitleTrack(-1);
                    })
                  ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
                    if (tIdx !== this.activeSubIdx) {
                      Row({ space: 4 }) {
                        Text('副 · ' + subtitleTrackDisplayBaseLabel(tr))
                          .fontSize(11.5)
                          .fontWeight(this.secondarySubIdx === tIdx ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(this.secondarySubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ maxWidth: 200 })
                        if (isAiGeneratedSubtitleTrack(tr)) {
                          SubtitleAiBadge({
                            onAccentBg: this.secondarySubIdx === tIdx,
                            compact: true,
                            badgeId: (this.isStory ? 'story_sub_sheet_sub2_ai_badge_' : 'sub_sheet_sub2_ai_badge_') + tIdx
                          })
                        }
                      }
                      .accessibilityText(subtitleTrackA11yLabel(tr, '副字幕 ', this.secondarySubIdx === tIdx))
                      .padding({ left: 10, right: isAiGeneratedSubtitleTrack(tr) ? 8 : 10, top: 6, bottom: 6 })
                      .margin({ right: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.secondarySubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        Haptics.tick();
                        this.onSelectSecondarySubtitleTrack(tIdx);
                      })
                    }
                  }, (tr: SubtitleTrackMeta, tIdx: number) =>
                    'psub2_' + tr.id + '_' + tr.lanDoc + '_' + (isAiGeneratedSubtitleTrack(tr) ? 'ai' : 'cc') + '_' +
                    tIdx + '_' + this.activeSubIdx + '_' + (this.secondarySubIdx === tIdx ? '1' : '0')
                  )
                }
                .width('100%')
              }
              .width('100%')
            }
          }
          .width('100%')

          // 2. AI 语音转写生成画面字幕（兜底无官方字幕视频）
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.wand_and_stars'))
                .fontSize(16)
                .fontColor([Tokens.accent])
              Column({ space: 2 }) {
                Text(playerHasAsrSubtitleTrack(this.subtitleTracks) ? 'AI 语音转写字幕已就绪' : 'AI 语音转写生成字幕')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                Text(this.asrLoading
                  ? (this.asrHint !== '' ? this.asrHint : '正在识别视频语音生成时间轴字幕...')
                  : (this.asrError !== ''
                    ? this.asrError
                    : (AiClientApi.hasAsrConfig(this.cfg)
                      ? '调用已配置的语音转写 API 为当前视频生成时间轴字幕并实时显示'
                      : '当前视频无官方字幕时，可在「AI 总结与语音转写」配置转写 API 自动生成')))
                  .fontSize(11)
                  .fontColor(this.asrError !== '' ? Tokens.err : Tokens.dim2)
                  .lineHeight(15.5)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.asrLoading) {
                LoadingProgress()
                  .width(20)
                  .height(20)
                  .color(Tokens.accent)
              } else if (AiClientApi.hasAsrConfig(this.cfg)) {
                Text(playerHasAsrSubtitleTrack(this.subtitleTracks) ? '重新转写' : '立即生成')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onGenerateAsrSubtitle();
                  })
              } else {
                Text('去配置')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onOpenAsrSettings();
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding(12)
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)

          // 3. 播放控件自定义显示 AI 字幕按钮（#314）
          Column({ space: 8 }) {
            Row() {
              Text('播放控件显示 AI 字幕按钮')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Blank()
              Text(subtitleCtrlBtnModeShortLabel(this.cfg.playerSubtitleBtnMode))
                .fontSize(11)
                .fontColor(Tokens.accent)
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SUBTITLE_CTRL_BTN_MODES, (m: string) => {
                Text(subtitleCtrlBtnModeShortLabel(m))
                  .id('sub_sheet_btn_mode_' + m)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === m ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === m ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === m ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => {
                      const nextMode: string = normalizeSubtitleBtnMode(m);
                      c.playerSubtitleBtnMode = nextMode;
                      if (nextMode !== 'off' && c.playerLayout.subtitleBtnPos === 'hidden') {
                        c.playerLayout = clonePlayerControlLayout(c.playerLayout);
                        c.playerLayout.subtitleBtnPos = 'auto';
                      }
                    });
                  })
              }, (m: string) => 'psbm_' + m)
            }
            .width('100%')

            Row() {
              Text('按钮点击动作')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim)
              Blank()
              Text(subtitleCtrlBtnTapModeShortLabel(this.cfg.playerSubtitleBtnTapMode))
                .fontSize(11)
                .fontColor(Tokens.accent)
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SUBTITLE_CTRL_BTN_TAP_MODES, (tm: string) => {
                Text(subtitleCtrlBtnTapModeShortLabel(tm))
                  .id('sub_sheet_btn_tap_' + tm)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode) === tm ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode) === tm ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode) === tm ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.playerSubtitleBtnTapMode = normalizeSubtitleBtnTapMode(tm); });
                  })
              }, (tm: string) => 'psbt_' + tm)
            }
            .width('100%')

            Text(normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode) === 'toggle'
              ? '提示：默认在竖屏半屏与全屏播放控件均显示 AI 字幕按钮，单击一键开关，长按打开选轨与样式。'
              : '提示：单击打开选轨与样式面板，长按播放控件 AI 字幕按钮可一键开关字幕。')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .lineHeight(15.5)
              .width('100%')
          }
          .width('100%')

          // 4. 默认自动开启策略快捷开关
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text(this.isStory ? 'Story 连刷默认自动开启字幕' : '新视频默认自动开启字幕')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.isStory
                ? '与 Story 内开关字幕自动同步记忆；关闭后新刷视频默认不叠放字幕，随时点顶栏按钮或「更多」手动开启'
                : '与播放内开关字幕自动同步记忆；关闭后新视频默认不叠放字幕，随时点控件按钮手动开启')
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .lineHeight(15.5)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Toggle({ type: ToggleType.Switch, isOn: this.isStory ? this.cfg.storySubtitleOn : this.cfg.subtitleOn })
              .id(this.isStory ? 'story_sub_sheet_auto_toggle' : 'sub_sheet_auto_on_toggle')
              .selectedColor(Tokens.accent)
              .onChange((val: boolean) => {
                const cur: boolean = this.isStory ? this.cfg.storySubtitleOn : this.cfg.subtitleOn;
                if (val === cur) {
                  return;
                }
                Haptics.toggle(val);
                this.mutate((c: AppSettings) => {
                  if (this.isStory) {
                    c.storySubtitleOn = val;
                  } else {
                    c.subtitleOn = val;
                  }
                });
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
        } else {
          // ===== Tab 2: 位置与样式全量自定义 =====
          SubtitlePreviewCard({
            fontSize: this.cfg.subtitleFontSize,
            secondaryFontSize: this.cfg.secondarySubFontSize,
            secondaryOpacity: this.cfg.secondarySubOpacity,
            spacing: this.cfg.subtitleSpacing,
            bottomOffsetFs: this.cfg.subtitleBottomOffsetFs,
            horizontalAlign: this.cfg.subtitleHorizontalAlign,
            maxWidthPct: this.cfg.subtitleMaxWidthPct,
            fontWeightMode: this.cfg.subtitleFontWeight,
            textColor: this.cfg.subtitleTextColor,
            strokeStyle: this.cfg.subtitleStrokeStyle,
            bgOpacity: this.cfg.subtitleBgOpacity,
            bgColor: this.cfg.subtitleBgColor,
            bgRadius: this.cfg.subtitleBgRadius,
            overallOpacity: this.cfg.subtitleOpacity,
            showSecondary: true,
            cardHeight: 118
          })

          // 1. 一键风格预设
          Column({ space: 6 }) {
            Text('一键风格预设')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SUBTITLE_PRESETS, (ps: SubtitlePresetChoice) => {
                Text(ps.label)
                  .fontSize(12)
                  .fontWeight(detectSubtitlePreset(this.cfg) === ps.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(detectSubtitlePreset(this.cfg) === ps.id ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(detectSubtitlePreset(this.cfg) === ps.id ? Tokens.accent : Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { applySubtitlePresetTo(c, ps.id); });
                    Toast.info('已应用「' + ps.label + '」字幕预设');
                  })
              }, (ps: SubtitlePresetChoice) => 'sp_' + ps.id + '_' + (detectSubtitlePreset(this.cfg) === ps.id ? '1' : '0'))
            }
            .width('100%')
          }
          .width('100%')

          // 2. 垂直位置（横屏/全屏 + 半屏/小窗）
          Column({ space: 6 }) {
            Row() {
              Text('横屏 / 全屏距底位置（越大越靠上）')
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleBottomOffsetFs + '%')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.subtitleBottomOffsetFs, min: 2, max: 45, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleBottomOffsetFs = Math.round(v); });
              })

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(SUBTITLE_FS_POS_QUICKS, (q: SubtitlePosQuickChoice) => {
                Text(q.label)
                  .fontSize(11)
                  .fontWeight(this.cfg.subtitleBottomOffsetFs === q.pct ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.subtitleBottomOffsetFs === q.pct ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.subtitleBottomOffsetFs === q.pct ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.subtitleBottomOffsetFs = q.pct; });
                  })
              }, (q: SubtitlePosQuickChoice) => 'spq_' + q.pct + '_' + (this.cfg.subtitleBottomOffsetFs === q.pct ? '1' : '0'))
            }
            .width('100%')

            Row() {
              Text('竖屏 / 半屏 / Story 距底位置')
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleBottomOffset + '%')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.subtitleBottomOffset, min: 2, max: 35, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleBottomOffset = Math.round(v); });
              })
          }
          .width('100%')

          // 3. 文字样式（字号 / 字重 / 颜色 / 描边阴影 / 对齐 / 行宽）
          Column({ space: 8 }) {
            Row() {
              Text('主字幕字号（全屏自动 +3vp）')
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleFontSize + ' vp')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.subtitleFontSize, min: 11, max: 30, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleFontSize = Math.round(v); });
              })

            Text('字体粗细').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              ForEach(SUBTITLE_WEIGHT_CHOICES, (opt: SubtitleChoice) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.cfg.subtitleFontWeight === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.subtitleFontWeight === opt.id ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 6.5, bottom: 6.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.subtitleFontWeight === opt.id ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.subtitleFontWeight = opt.id; });
                  })
              }, (opt: SubtitleChoice) => 'sw_' + opt.id + '_' + (this.cfg.subtitleFontWeight === opt.id ? '1' : '0'))
            }
            .width('100%')

            Row() {
              Text('主字幕颜色').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Row({ space: 8 }) {
                ForEach(SUBTITLE_TEXT_COLORS, (clr: SubtitleColorChoice) => {
                  Stack({ alignContent: Alignment.Center }) {
                    Row()
                      .width(22)
                      .height(22)
                      .borderRadius(11)
                      .backgroundColor(clr.hex)
                      .border({
                        width: this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? 2.2 : 0.8,
                        color: this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? Tokens.accent : Tokens.line
                      })
                  }
                  .width(26)
                  .height(26)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.subtitleTextColor = clr.hex; });
                  })
                }, (clr: SubtitleColorChoice) => 'stc_' + clr.hex + '_' + (this.cfg.subtitleTextColor.toUpperCase() === clr.hex ? '1' : '0'))
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('描边与投影').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              ForEach(SUBTITLE_STROKE_CHOICES, (opt: SubtitleChoice) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.cfg.subtitleStrokeStyle === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.subtitleStrokeStyle === opt.id ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 6.5, bottom: 6.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.subtitleStrokeStyle === opt.id ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.subtitleStrokeStyle = opt.id; });
                  })
              }, (opt: SubtitleChoice) => 'sst_' + opt.id + '_' + (this.cfg.subtitleStrokeStyle === opt.id ? '1' : '0'))
            }
            .width('100%')

            Text('水平对齐').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
            Row({ space: 8 }) {
              ForEach(SUBTITLE_ALIGN_CHOICES, (opt: SubtitleChoice) => {
                Text(opt.label)
                  .fontSize(12)
                  .fontWeight(this.cfg.subtitleHorizontalAlign === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.subtitleHorizontalAlign === opt.id ? Tokens.accentInk : Tokens.fg)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 6.5, bottom: 6.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.cfg.subtitleHorizontalAlign === opt.id ? Tokens.accent : Tokens.surface2)
                  .onClick(() => {
                    Haptics.tick();
                    this.mutate((c: AppSettings) => { c.subtitleHorizontalAlign = opt.id; });
                  })
              }, (opt: SubtitleChoice) => 'sal_' + opt.id + '_' + (this.cfg.subtitleHorizontalAlign === opt.id ? '1' : '0'))
            }
            .width('100%')

            Row() {
              Text('字幕最大行宽').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleMaxWidthPct + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.subtitleMaxWidthPct, min: 50, max: 96, step: 2 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleMaxWidthPct = Math.round(v); });
              })
          }
          .width('100%')

          // 4. 背景底框与不透明度
          Column({ space: 8 }) {
            Row() {
              Text('底框背景透明度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleBgOpacity <= 0.01 ? '无底框' : (Math.round(this.cfg.subtitleBgOpacity * 100) + '%'))
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: Math.round(this.cfg.subtitleBgOpacity * 100), min: 0, max: 95, step: 5 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleBgOpacity = Math.round(v) / 100; });
              })

            if (this.cfg.subtitleBgOpacity > 0.01) {
              Column({ space: 6 }) {
                Text('底框色调').fontSize(Tokens.fsFoot).fontColor(Tokens.fg).width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(SUBTITLE_BG_COLORS, (clr: SubtitleColorChoice) => {
                    Row({ space: 5 }) {
                      Row()
                        .width(13)
                        .height(13)
                        .borderRadius(6.5)
                        .backgroundColor(clr.hex)
                        .border({ width: 0.8, color: '#66FFFFFF' })
                      Text(clr.name)
                        .fontSize(11.5)
                        .fontWeight(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? Tokens.accent : Tokens.fg)
                    }
                    .padding({ left: 9, right: 10, top: 5.5, bottom: 5.5 })
                    .margin({ right: 8, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? Tokens.accentSoft : Tokens.surface2)
                    .onClick(() => {
                      Haptics.tick();
                      this.mutate((c: AppSettings) => { c.subtitleBgColor = clr.hex; });
                    })
                  }, (clr: SubtitleColorChoice) => 'sbc_' + clr.hex + '_' + (this.cfg.subtitleBgColor.toUpperCase() === clr.hex ? '1' : '0'))
                }
                .width('100%')
              }
              .width('100%')

              Row() {
                Text('底框圆角').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
                Blank()
                Text(this.cfg.subtitleBgRadius + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
              }
              .width('100%')
              Slider({ value: this.cfg.subtitleBgRadius, min: 0, max: 18, step: 1 })
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.mutate((c: AppSettings) => { c.subtitleBgRadius = Math.round(v); });
                })
            }

            Row() {
              Text('整体字幕不透明度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(Math.round(this.cfg.subtitleOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: Math.round(this.cfg.subtitleOpacity * 100), min: 40, max: 100, step: 5 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleOpacity = Math.round(v) / 100; });
              })
          }
          .width('100%')

          // 5. 双语副字幕微调
          Column({ space: 6 }) {
            Row() {
              Text('副字幕字号（双语）').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.secondarySubFontSize + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.secondarySubFontSize, min: 10, max: 24, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.secondarySubFontSize = Math.round(v); });
              })

            Row() {
              Text('副字幕不透明度').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(Math.round(this.cfg.secondarySubOpacity * 100) + '%').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: Math.round(this.cfg.secondarySubOpacity * 100), min: 30, max: 100, step: 5 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.secondarySubOpacity = Math.round(v) / 100; });
              })

            Row() {
              Text('双语字幕行距').fontSize(Tokens.fsFoot).fontColor(Tokens.fg)
              Blank()
              Text(this.cfg.subtitleSpacing + ' vp').fontSize(Tokens.fsCaption).fontColor(Tokens.accent)
            }
            .width('100%')
            Slider({ value: this.cfg.subtitleSpacing, min: 0, max: 16, step: 1 })
              .selectedColor(Tokens.accent)
              .onChange((v: number) => {
                this.mutate((c: AppSettings) => { c.subtitleSpacing = Math.round(v); });
              })
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 4, bottom: Math.max(24, this.bottomInset + 16) })
    }
    .width('100%')
  }
}

export interface AsrTrackEnsureResult {
  tracks: SubtitleTrackMeta[];
  index: number;
}

export function playerHasAsrSubtitleTrack(tracks: SubtitleTrackMeta[]): boolean {
  for (let i = 0; i < tracks.length; i++) {
    if (tracks[i].id === ASR_LOCAL_TRACK_ID || tracks[i].url === '__asr__') {
      return true;
    }
  }
  return false;
}

export function playerEnsureAsrTrackEntry(tracks: SubtitleTrackMeta[]): AsrTrackEnsureResult {
  for (let i = 0; i < tracks.length; i++) {
    if (tracks[i].id === ASR_LOCAL_TRACK_ID || tracks[i].url === '__asr__') {
      return { tracks: tracks, index: i };
    }
  }
  const nextTracks: SubtitleTrackMeta[] = tracks.slice();
  nextTracks.push({
    id: ASR_LOCAL_TRACK_ID,
    lan: 'asr_local',
    lanDoc: '语音转写字幕',
    url: '',
    isAi: true
  });
  return { tracks: nextTracks, index: nextTracks.length - 1 };
}

export function playerComputeSubtitleBottomPad(
  stageH: number,
  isFsOrSplit: boolean,
  controlsActive: boolean,
  controlsFloorPad: number,
  cfg: AppSettings
): number {
  const sh: number = Math.max(160, stageH);
  const pct: number = isFsOrSplit ? cfg.subtitleBottomOffsetFs : cfg.subtitleBottomOffset;
  const clamped: number = Math.max(2, Math.min(45, pct));
  const userPad: number = Math.max(8, Math.round(sh * clamped / 100));
  if (controlsActive) {
    return Math.max(controlsFloorPad, userPad);
  }
  return userPad;
}

export function playerAdjustSubtitlePosFs(deltaPct: number): void {
  const cfg: AppSettings = PrefsStore.settings();
  const nextPct: number = Math.max(2, Math.min(45, cfg.subtitleBottomOffsetFs + deltaPct));
  cfg.subtitleBottomOffsetFs = nextPct;
  PrefsStore.saveSettings(cfg);
  Toast.playerInfo('横屏字幕距底 ' + nextPct + '%');
}

export function playerSetSubtitleBtnMode(mode: string): void {
  const next: string = normalizeSubtitleBtnMode(mode);
  const cfg: AppSettings = PrefsStore.settings();
  cfg.playerSubtitleBtnMode = next;
  if (next !== 'off' && cfg.playerLayout.subtitleBtnPos === 'hidden') {
    cfg.playerLayout = clonePlayerControlLayout(cfg.playerLayout);
    cfg.playerLayout.subtitleBtnPos = 'auto';
  }
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo('AI 字幕控件按钮：' + subtitleCtrlBtnModeShortLabel(next));
}

export function playerSetSubtitleBtnTapMode(mode: string): void {
  const next: string = normalizeSubtitleBtnTapMode(mode);
  const cfg: AppSettings = PrefsStore.settings();
  cfg.playerSubtitleBtnTapMode = next;
  PrefsStore.saveSettings(cfg);
  Haptics.tick();
  Toast.playerInfo('AI 字幕按钮点击动作：' + subtitleCtrlBtnTapModeShortLabel(next));
}

export function playerToggleCenterPlayBtn(): void {
  const cfg: AppSettings = PrefsStore.settings();
  cfg.centerPlayBtn = !cfg.centerPlayBtn;
  PrefsStore.saveSettings(cfg);
  Haptics.toggle(cfg.centerPlayBtn);
  Toast.playerInfo(cfg.centerPlayBtn ? '已开启暂停中央图标' : '已隐藏暂停中央图标');
}

export function playerComputeSubtitleFloorPad(
  isFullscreen: boolean,
  showHighEnergy: boolean,
  twoRowVisibleProgress: boolean,
  addBottomSafe: boolean,
  bottomInset: number
): number {
  const baseCtrl: number = isFullscreen ? (showHighEnergy ? 84 : 74) : (showHighEnergy ? 62 : 54);
  return baseCtrl + (twoRowVisibleProgress ? 24 : 0) + (addBottomSafe ? bottomInset : 0);
}

export interface PlayerAsrSubtitleFlowCtx {
  isLive: boolean;
  bvid: string;
  cid: number;
  epId: number;
  isBangumi: boolean;
  streamBundle: PlayStreamBundle | null;
  durationMs: number;
  fallbackDurationSec: number;
  asrLoading: boolean;
  asrHint: string;
  cachedAsrCues: SubtitleCue[];
  aiContextSource: string;
  aiContextCues: SubtitleCue[];
  isStale: () => boolean;
  onOpenSettings: () => void;
  onLoadingChange: (loading: boolean, hint: string) => void;
  onError: (err: string) => void;
  onMountCues: (cues: SubtitleCue[]) => void;
}

export async function playerExecuteAsrSubtitleFlow(ctx: PlayerAsrSubtitleFlowCtx): Promise<void> {
  if (ctx.isLive || ctx.bvid === '' || ctx.cid <= 0) {
    return;
  }
  const cfg: AppSettings = PrefsStore.settings();
  if (!AiClientApi.hasAsrConfig(cfg)) {
    Toast.info('请先在「AI 总结与语音转写」开启并配置转写 API');
    ctx.onOpenSettings();
    return;
  }
  if (ctx.asrLoading) {
    Toast.info(ctx.asrHint !== '' ? ctx.asrHint : '正在语音转写中，请稍候...');
    return;
  }
  if (ctx.cachedAsrCues.length > 0) {
    ctx.onMountCues(ctx.cachedAsrCues);
    return;
  }
  if (ctx.aiContextSource === 'asr' && ctx.aiContextCues.length > 0) {
    ctx.onMountCues(ctx.aiContextCues);
    return;
  }
  ctx.onError('');
  ctx.onLoadingChange(true, '正在准备音频流进行 AI 语音转写...');
  Toast.info('正在调用语音转写生成 AI 字幕...');
  try {
    const asrRes: AsrTranscribeResult = await playerRunAsrSubtitleTranscribe(
      cfg, ctx.bvid, ctx.cid, ctx.epId, ctx.isBangumi, ctx.streamBundle, ctx.durationMs, ctx.fallbackDurationSec,
      (stageHint: string) => {
        if (!ctx.isStale()) {
          ctx.onLoadingChange(true, stageHint);
        }
      }
    );
    if (ctx.isStale()) {
      return;
    }
    if (asrRes.ok && asrRes.cues.length > 0) {
      AiClientApi.saveAsrSubtitleCache({
        bvid: ctx.bvid,
        cid: ctx.cid,
        model: cfg.asrModel.trim(),
        updatedAt: Date.now(),
        truncated: asrRes.truncated === true,
        estimatedTimestamps: asrRes.estimatedTimestamps === true,
        cues: asrRes.cues
      });
      ctx.onError('');
      ctx.onMountCues(asrRes.cues);
    } else {
      const errMsg: string = asrRes.error !== '' ? asrRes.error : '语音转写未能生成有效字幕';
      ctx.onError(errMsg);
      Haptics.warn();
      Toast.err(errMsg);
    }
  } finally {
    if (!ctx.isStale()) {
      ctx.onLoadingChange(false, '');
    }
  }
}

/**
 * 播放页顶栏 / 底栏通用 AI 字幕快捷按钮胶囊（独立组件，支持原生光感作用域与长按快捷开关）。
 */
@Component
export struct PlayerSubtitleCtrlPill {
  @Prop btnId: string = 'player_fs_subtitle_btn';
  @Prop label: string = 'AI字幕';
  @Prop active: boolean = false;
  @Prop available: boolean = false;
  @Prop boldInactive: boolean = false;
  @Prop fontSize: number = 13;
  @Prop padH: number = 9;
  @Prop padV: number = 6;
  @Prop pillHeight: number = 0;
  @Prop immersive: boolean = false;
  @Prop inScope: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = 'exquisite';
  @Prop minimalChrome: boolean = false;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  onTap: () => void = () => {};
  onLongTap: () => void = () => {};
  onTouchActive: (active: boolean) => void = () => {};
  onMeasureX: (x: number, w: number) => void = () => {};
  private lastLongPressAt: number = 0;

  build() {
    Text(this.label)
      .id(this.btnId)
      .accessibilityText(this.active ? 'AI 字幕，已开启' : 'AI 字幕，已关闭')
      .fontSize(this.fontSize)
      .maxFontScale(1.15)
      .fontWeight(this.active ? FontWeight.Bold : (this.boldInactive ? FontWeight.Medium : FontWeight.Normal))
      .fontColor(this.active
        ? Tokens.accent
        : (this.minimalChrome
          ? (this.available ? '#FFFFFF' : '#CCFFFFFF')
          : Mat.videoCtrlFg(this.immersive, this.inScope, this.materialQuality, this.available ? '#FFFFFF' : '#CCFFFFFF', undefined, this.playerGlassTier)))
      .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
      .maxLines(1)
      .textAlign(TextAlign.Center)
      .height(this.pillHeight > 0 ? this.pillHeight : 'auto')
      .padding(this.pillHeight > 0
        ? { left: this.padH, right: this.padH }
        : { left: this.padH, right: this.padH, top: this.padV, bottom: this.padV })
      .borderRadius(this.pillHeight > 0 ? (this.pillHeight / 2) : Tokens.rPill)
      .backgroundColor(this.minimalChrome ? Color.Transparent : Mat.videoCtrlBg(this.immersive, this.inScope, this.materialQuality, '#66000000'))
      .backgroundEffect(this.minimalChrome ? undefined : Mat.videoCtrlEffect(this.immersive, this.inScope, this.materialQuality, undefined, false, this.playerGlassTier))
      .border(this.minimalChrome
        ? { width: 0, color: Color.Transparent }
        : (this.active
          ? { width: 0.8, color: Tokens.accent }
          : Mat.videoCtrlBorder(this.immersive, this.inScope, this.materialQuality)))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersive, this.inScope, this.materialQuality))
      .systemMaterial(this.minimalChrome ? Mat.empty() : Mat.videoCtrl(this.immersive, true, this.inScope, this.themeDark, this.materialQuality, undefined, this.playerGlassTier))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
      .onAreaChange((_o: Area, n: Area) => {
        const x: number = Number(n.position.x);
        const w: number = Number(n.width);
        if (Number.isFinite(x) && Number.isFinite(w) && w > 0) {
          this.onMeasureX(x, w);
        }
      })
      .hitTestBehavior(HitTestMode.Block)
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.onTouchActive(true);
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.onTouchActive(false);
        }
      })
      .onClick(() => {
        if (Date.now() - this.lastLongPressAt < 500) {
          return;
        }
        this.onTap();
      })
      .priorityGesture(
        LongPressGesture({ repeat: false, duration: 300 })
          .onAction(() => {
            this.lastLongPressAt = Date.now();
            this.onLongTap();
          })
      )
  }
}

export async function playerRunAsrSubtitleTranscribe(
  cfg: AppSettings,
  bvid: string,
  cid: number,
  epId: number,
  isBangumi: boolean,
  streamBundle: PlayStreamBundle | null,
  durationMs: number,
  fallbackDurationSec: number,
  onStage: (hint: string) => void
): Promise<AsrTranscribeResult> {
  let audioCands: AsrAudioSourceCandidate[] = playerPickAsrAudioCandidates(streamBundle);
  if (audioCands.length === 0 && cid > 0) {
    const fetchedBundle: PlayStreamBundle | null = (isBangumi && epId > 0)
      ? await BiliVideoApi.fetchBangumiPlayUrl(epId, cid, 32)
      : await BiliVideoApi.fetchPlayUrl(bvid, cid, 32);
    audioCands = playerPickAsrAudioCandidates(fetchedBundle);
  }
  const durSec: number = durationMs > 0 ? Math.round(durationMs / 1000) : fallbackDurationSec;
  return await AiClientApi.transcribeVideoAudio(cfg, [], durSec, onStage, true, audioCands);
}

/**
 * 播放页实时 CC / AI 双语字幕叠加层（独立组件监听 settingsRev，消除宿主页面大量样式 @State 膨胀）。
 */
@Component
export struct PlayerSubtitleOverlay {
  @Prop activeSubtitleText: string = '';
  @Prop activeSecondarySubText: string = '';
  @Prop isFullscreen: boolean = false;
  @Prop isLandscapeFs: boolean = false;
  @Prop isWideSplit: boolean = false;
  @Prop stageH: number = 390;
  @Prop controlsActive: boolean = false;
  @Prop controlsFloorPad: number = 74;
  @Prop overlayOpacity: number = 1.0;
  @Prop translateY: number = 0;

  @StorageLink('playbackRev') @Watch('onSettingsRev') playbackRev: number = 0;
  @State private cfg: AppSettings = PrefsStore.settings();

  aboutToAppear(): void {
    this.cfg = PrefsStore.settings();
  }

  private onSettingsRev(): void {
    this.cfg = PrefsStore.settings();
  }

  build() {
    Column({ space: this.cfg.subtitleSpacing }) {
      Blank()
      if (this.activeSubtitleText !== '') {
        Text(this.activeSubtitleText)
          .fontSize(this.isFullscreen ? this.cfg.subtitleFontSize + 3 : this.cfg.subtitleFontSize)
          .fontWeight(subtitleFontWeightOf(this.cfg.subtitleFontWeight))
          .fontColor(this.cfg.subtitleTextColor)
          .textAlign(subtitleTextAlignOf(this.cfg.subtitleHorizontalAlign))
          .textShadow(subtitleTextShadowOf(this.cfg.subtitleStrokeStyle))
          .padding(this.cfg.subtitleBgOpacity > 0.01
            ? { left: 10, right: 10, top: 4, bottom: 4 }
            : { left: 4, right: 4, top: 2, bottom: 2 })
          .borderRadius(this.cfg.subtitleBgRadius)
          .backgroundColor(subtitleHexWithAlpha(this.cfg.subtitleBgColor, this.cfg.subtitleBgOpacity))
          .constraintSize({ maxWidth: this.cfg.subtitleMaxWidthPct + '%' })
      }
      if (this.activeSecondarySubText !== '') {
        Text(this.activeSecondarySubText)
          .fontSize(this.isFullscreen ? this.cfg.secondarySubFontSize + 2 : this.cfg.secondarySubFontSize)
          .fontWeight(FontWeight.Normal)
          .fontColor(this.cfg.subtitleTextColor)
          .opacity(this.cfg.secondarySubOpacity)
          .textAlign(subtitleTextAlignOf(this.cfg.subtitleHorizontalAlign))
          .textShadow(subtitleTextShadowOf(this.cfg.subtitleStrokeStyle))
          .padding(this.cfg.subtitleBgOpacity > 0.01
            ? { left: 9, right: 9, top: 3, bottom: 3 }
            : { left: 4, right: 4, top: 1.5, bottom: 1.5 })
          .borderRadius(this.cfg.subtitleBgRadius)
          .backgroundColor(subtitleHexWithAlpha(this.cfg.subtitleBgColor, Math.max(0, this.cfg.subtitleBgOpacity * 0.85)))
          .constraintSize({ maxWidth: Math.max(46, this.cfg.subtitleMaxWidthPct - 2) + '%' })
      }
    }
    .width('100%')
    .height('100%')
    .padding({
      left: this.isLandscapeFs ? 24 : 12,
      right: this.isLandscapeFs ? 24 : 12,
      bottom: playerComputeSubtitleBottomPad(
        this.stageH,
        this.isFullscreen || this.isWideSplit,
        this.controlsActive,
        this.controlsFloorPad,
        this.cfg
      )
    })
    .alignItems(subtitleHorizAlignOf(this.cfg.subtitleHorizontalAlign))
    .opacity(this.overlayOpacity * this.cfg.subtitleOpacity)
    .translate({ y: this.translateY })
    .hitTestBehavior(HitTestMode.None)
  }
}

export function playerResolveQuickSubtitleAction(
  isLive: boolean,
  audioOnly: boolean,
  subtitleOn: boolean,
  activeSubIdx: number,
  tracks: SubtitleTrackMeta[],
  asrConfigured: boolean
): number {
  if (isLive || audioOnly) {
    return -2;
  }
  if (subtitleOn && activeSubIdx >= 0) {
    return -1;
  }
  if (tracks.length > 0) {
    const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(tracks);
    return zhIdx >= 0 ? zhIdx : 0;
  }
  return asrConfigured ? -3 : -4;
}

/**
 * 播放页字幕设置抽屉宿主（封装 bindSheet 与内部 @Builder，避免宿主 PlayerPage 新增 @Builder）。
 */
@Component
export struct PlayerSubtitleSheetHost {
  @Link open: boolean;
  @Prop initialTab: string = 'tracks';
  @Prop subtitleTracks: SubtitleTrackMeta[] = [];
  @Prop hasSubtitleCues: boolean = false;
  @Prop subtitleOn: boolean = false;
  @Prop activeSubIdx: number = -1;
  @Prop secondarySubIdx: number = -1;
  @Prop asrLoading: boolean = false;
  @Prop asrHint: string = '';
  @Prop asrError: string = '';
  @Prop bottomInset: number = 20;

  buildSheetOpts: (open: boolean) => SheetOptions = () => ({});
  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onGenerateAsrSubtitle: () => void = () => {};
  onOpenAsrSettings: () => void = () => {};
  onExportSubtitles: (fmt: 'srt' | 'vtt') => void = () => {};

  @Builder
  private sheetBody() {
    PlayerSubtitleSheetView({
      initialTab: this.initialTab,
      subtitleTracks: this.subtitleTracks,
      hasSubtitleCues: this.hasSubtitleCues,
      subtitleOn: this.subtitleOn,
      activeSubIdx: this.activeSubIdx,
      secondarySubIdx: this.secondarySubIdx,
      asrLoading: this.asrLoading,
      asrHint: this.asrHint,
      asrError: this.asrError,
      bottomInset: this.bottomInset,
      onSelectSubtitleTrack: this.onSelectSubtitleTrack,
      onSelectSecondarySubtitleTrack: this.onSelectSecondarySubtitleTrack,
      onGenerateAsrSubtitle: this.onGenerateAsrSubtitle,
      onOpenAsrSettings: this.onOpenAsrSettings,
      onExportSubtitles: this.onExportSubtitles
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts(this.open))
  }
}
