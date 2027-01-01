import { buildVideoShareUrl } from '../player/VideoShareRules';
import { Format } from '../../common/Format';
import {
  LOCK_NON_PLAYER_PORTRAIT_DEFAULT,
  formatLockNonPlayerPortraitStatusLabel,
  formatLockNonPlayerPortraitToast
} from '../../common/AppOrientationPolicy';
import { Haptics } from '../../common/Haptics';
import { Motion } from '../../common/Motion';
import {
  formatPlayerToastHintsStatusLabel,
  PLAYER_TOAST_HINTS_DEFAULT
} from '../../common/PlaybackToastPolicy';
import {
  SCREEN_BRIGHTNESS_MAX_PCT,
  SCREEN_BRIGHTNESS_MIN_PCT
} from '../../common/ScreenBrightnessRules';
import { SmartGrip } from '../../common/SmartGrip';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { VideoNotInterestedPanel } from '../../common/VideoNotInterestedPanel';
import { VideoNotInterestedReason } from '../../common/VideoNotInterestedPolicy';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, WatchLaterActionResult } from '../../core/api/BiliVideoApi';
import {
  formatWatchLaterAccessibility,
  formatWatchLaterActionLabel,
  sharedWatchLaterStore
} from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import {
  SLEEP_TIMER_OFF,
  formatSleepBadgeText,
  formatSleepStatusSummary
} from '../../core/player/SleepTimerRules';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { playerToggleVerticalLandscapeFsSetting } from '../player/PlayerFsOrientPill';
import {
  CTRL_SCALE_PCT_DEFAULT,
  CTRL_SCALE_PCT_MAX,
  CTRL_SCALE_PCT_MIN,
  CTRL_SCALE_QUICK_STEPS,
  FS_CTRL_SCALE_FOLLOW,
  PlayerControlLayoutConfig,
  clonePlayerControlLayout,
  controlScaleQuickLabel,
  resolveEffectiveControlScalePct
} from '../player/PlayerControlLayout';
import { VERTICAL_LANDSCAPE_FS_BTN_DEFAULT } from '../player/PlayerFsOrientSwitchRules';
import {
  PLAYER_SHOW_COVER_DEFAULT,
  formatPlayerShowCoverStatusLabel,
  formatPlayerShowCoverToast,
  formatStoryMoreShowCoverSubtitle
} from '../player/PlayerCoverDisplayPolicy';
import {
  isStoryAutoModeActive,
  resolveStoryAutoModeToggleUpdate,
  StoryAutoModeToggleUpdate
} from '../settings/SettingsSearchRules';
import {
  STORY_COMPLETE_MODES,
  STORY_COMPLETE_MODE_DEFAULT,
  STORY_COMPLETE_MODE_NEXT,
  StoryCompleteMode,
  normalizeStoryCompleteMode,
  storyCompleteModeLabel,
  storyCompleteModeSummary
} from './StoryFeedRules';
import { storyBuildSideGestureHintText } from './StoryGestureRules';
import {
  STORY_CARD_HERO_TRANSITION_DEFAULT,
  storyCardHeroMorePillText,
  storyCardHeroStatusSubtitle,
  storyCardHeroToggleToast
} from './StoryCardHeroPolicy';
import {
  STORY_TAP_MODES,
  STORY_TAP_MODE_DEFAULT,
  StoryTapMode,
  normalizeStoryTapMode,
  storyMorePureModeSubtitle,
  storyTapModeChipLabel,
  storyTapModeSwitchToast
} from './StoryTapModePolicy';
import { StoryMediaQuickModel } from './StoryMediaControlController';

/** Story 抽屉快捷「加入稍后再看」（向后兼容导出） */
export function storyRunWatchLaterAction(bvid: string, aid: number = 0): void {
  storyToggleWatchLaterAction(bvid, aid, false);
}

/** Story 抽屉快捷「加入/移出稍后再看」（对齐播放页与工具箱共享状态仓） */
export function storyToggleWatchLaterAction(bvid: string, aid: number = 0, currentlyAdded?: boolean): void {
  if (!BiliHttp.hasLoginCookie()) {
    Toast.info('请先登录 B 站账号后再加入稍后再看');
    return;
  }
  const cleanBv: string = bvid.trim();
  const cleanAid: number = Number.isFinite(aid) && aid > 0 ? Math.floor(aid) : 0;
  if (cleanBv === '' && cleanAid <= 0) {
    Toast.err('未能解析视频 BV 号');
    return;
  }
  const isAdded: boolean = currentlyAdded !== undefined
    ? currentlyAdded
    : sharedWatchLaterStore.isInWatchLater(BiliHttp.authIdentityTag(), cleanBv, cleanAid);
  const task: Promise<WatchLaterActionResult> = isAdded
    ? BiliVideoApi.removeWatchLaterDetailed(cleanBv, cleanAid)
    : BiliVideoApi.addWatchLaterDetailed(cleanBv, cleanAid);
  void task.then((res: WatchLaterActionResult) => {
    if (res.ok) {
      if (res.added) {
        Haptics.success();
        Toast.ok('已加入稍后再看');
      } else {
        Haptics.soft();
        Toast.ok('已移出稍后再看');
      }
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
    } else {
      Toast.err(res.message !== ''
        ? res.message
        : (isAdded ? '移出稍后再看失败，请稍后重试' : '加入稍后再看失败，请稍后重试'));
    }
  });
}

/** Story 抽屉快捷「复制视频链接」 */
export function storyCopyVideoLink(bvid: string, aid: number, isBangumi: boolean, epId: number): void {
  const url: string = buildVideoShareUrl(bvid, aid, isBangumi, epId);
  if (url !== '' && Format.copyText(url)) {
    Haptics.success();
    Toast.ok('已复制视频链接');
  }
}

/**
 * Story 竖屏连刷「更多操作」底部抽屉：
 * - 独立抽离自 StoryPage.ets，防止单文件膨胀；
 * - 顶排提供 4 个高频快捷入口（稍后再看 / 复制链接 / 进入详情 / 清晰度与全景）；
 * - 下方直出与首页共享通道的「不感兴趣」负反馈与立即切下一条开关，两步完成操作。
 */
@Component
export struct StoryMoreSheetView {
  @ObjectLink mediaModel: StoryMediaQuickModel;
  @Prop videoBvid: string = '';
  @Prop videoAid: number = 0;
  @Prop videoTitle: string = '';
  @Prop ownerName: string = '';
  @Prop ownerMid: number = 0;
  @Prop zoneName: string = '';
  @Prop hasValidVideo: boolean = true;
  @Prop isLandscapeVideo: boolean = false;
  @Prop alreadyMarked: boolean = false;
  @Prop autoNextEnabled: boolean = true;
  @Prop subtitleActive: boolean = false;
  @Prop subtitleStatusText: string = '';
  @Prop sponsorActive: boolean = false;
  @Prop sponsorStatusText: string = '';
  @Prop sponsorBadgeText: string = '';
  @Prop screenLocked: boolean = false;
  @Prop pureImmersiveMode: boolean = false;
  @Prop bottomInset: number = 0;

  onBrightnessChange: (pctValue: number, mode: SliderChangeMode) => void = () => {};
  onResetAutoBrightness: () => void = () => {};
  onVolumeChange: (pctValue: number, mode: SliderChangeMode) => void = () => {};
  onToggleMute: () => void = () => {};
  onWatchLater: () => void = () => {};
  onCopyLink: () => void = () => {};
  onOpenDetail: () => void = () => {};
  onOpenLandscapeFullscreen: () => void = () => {};
  onOpenQuality: () => void = () => {};
  onOpenSubtitle: () => void = () => {};
  onOpenSponsor: () => void = () => {};
  onOpenMusicPlayer: () => void = () => {};
  onOpenSleepTimer: () => void = () => {};
  onCaptureVideoFrame: () => void = () => {};
  onToggleScreenLock: () => void = () => {};
  onTogglePureImmersive: () => void = () => {};
  onToggleAutoNext: (enabled: boolean) => void = () => {};
  onSelectNotInterested: (reason: VideoNotInterestedReason) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink(StorageKeys.PLAYBACK_REV) playbackRev: number = 0;
  @StorageLink(StorageKeys.STORY_COMPLETE_MODE) storyCompleteMode: string = STORY_COMPLETE_MODE_DEFAULT;
  @StorageLink(StorageKeys.PORTRAIT_FS_NO_AUTO_NEXT_RELATED) portraitFsNoAutoNextRelated: boolean = false;
  @StorageLink(StorageKeys.STORY_TAP_MODE) storyTapMode: string = STORY_TAP_MODE_DEFAULT;
  @StorageLink('storyTwoFingerImmersive') storyTwoFingerImmersive: boolean = false;
  @StorageLink(StorageKeys.WATCH_LATER_REV) watchLaterRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_TOAST_HINTS_ON) playerToastHintsOn: boolean = PLAYER_TOAST_HINTS_DEFAULT;
  @StorageLink(StorageKeys.LOCK_NON_PLAYER_PORTRAIT) lockNonPlayerPortrait: boolean = LOCK_NON_PLAYER_PORTRAIT_DEFAULT;
  @StorageLink(StorageKeys.VERTICAL_LANDSCAPE_FS_BTN) verticalLandscapeFsBtn: boolean = VERTICAL_LANDSCAPE_FS_BTN_DEFAULT;
  @StorageLink('storyAutoVertical') storyAutoVertical: boolean = true;
  @StorageLink(StorageKeys.STORY_AUTO_ALL_VIDEOS) storyAutoAllVideos: boolean = false;
  @StorageLink('longTakeTransitionOn') longTakeTransitionOn: boolean = true;
  @StorageLink(StorageKeys.STORY_CARD_HERO_TRANSITION) storyCardHeroTransition: boolean = STORY_CARD_HERO_TRANSITION_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_SHOW_COVER) playerShowCover: boolean = PLAYER_SHOW_COVER_DEFAULT;
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;

  aboutToAppear(): void {
    if (BiliHttp.hasLoginCookie()) {
      void BiliUserApi.ensureWatchLaterSynced();
    }
  }

  private isWatchLaterActive(): boolean {
    if (this.watchLaterRev < 0 || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    return sharedWatchLaterStore.isInWatchLater(BiliHttp.authIdentityTag(), this.videoBvid, this.videoAid);
  }

  private completeModeStatusText(): string {
    const revGuard: number = this.playbackRev;
    if (revGuard < 0) {
      return '';
    }
    const cfg: AppSettings = PrefsStore.settings();
    return storyCompleteModeSummary(
      this.storyCompleteMode,
      cfg.playLoopMode,
      cfg.autoPlayNext,
      this.portraitFsNoAutoNextRelated
    );
  }

  private sideGestureHintText(): string {
    const revGuard: number = this.playbackRev;
    if (revGuard < 0) {
      return '';
    }
    const cfg: AppSettings = PrefsStore.settings();
    return storyBuildSideGestureHintText(
      cfg.storySideVerticalGesture,
      cfg.verticalGestureMode,
      cfg.leftSlideBrightness,
      cfg.rightSlideVolume,
      cfg.smartGripOn && cfg.smartGripInvertVert,
      SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)
    );
  }

  private currentStoryLayout(): PlayerControlLayoutConfig {
    const revGuard: number = this.playbackRev;
    return revGuard >= 0 ? PrefsStore.settings().playerLayout : PrefsStore.settings().playerLayout;
  }

  private isStoryFsScaleIndependent(): boolean {
    return this.currentStoryLayout().fsControlScalePct >= 0;
  }

  private activeStoryScalePct(): number {
    return resolveEffectiveControlScalePct(this.currentStoryLayout(), true);
  }

  private mutateStoryLayout(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    next.playerLayout = clonePlayerControlLayout(next.playerLayout);
    mutator(next);
    PrefsStore.saveSettings(next);
  }

  private setActiveStoryScalePct(pct: number): void {
    const clamped: number = Math.max(CTRL_SCALE_PCT_MIN, Math.min(CTRL_SCALE_PCT_MAX, Math.round(pct)));
    this.mutateStoryLayout((c: AppSettings) => {
      if (c.playerLayout.fsControlScalePct >= 0) {
        c.playerLayout.fsControlScalePct = clamped;
      } else {
        c.playerLayout.controlScalePct = clamped;
      }
    });
  }

  @Builder
  quickTile(sym: Resource, label: string, tileId: string, action: () => void) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(sym)
          .fontSize(19)
          .fontColor([Tokens.fg])
      }
      .width(42)
      .height(42)
      .borderRadius(21)
      .backgroundColor(Tokens.surface2)
      .border({ width: 0.5, color: Tokens.lineSoft })

      Text(label)
        .fontSize(11)
        .fontColor(Tokens.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .id(tileId)
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  build() {
    // 单层 Column 直接交由 bindSheet 内置 SheetScroll 垂直滚动，避免无高度约束的嵌套 Scroll 吞掉垂直滑动导致滑不动与底部截断
    Column({ space: 14 }) {
        Row({ space: 8 }) {
          Text('更多操作')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.hasValidVideo) {
          Row({ space: 6 }) {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.isWatchLaterActive() ? $r('sys.symbol.clock_fill') : $r('sys.symbol.clock'))
                  .fontSize(19)
                  .fontColor([this.isWatchLaterActive() ? Tokens.accent : Tokens.fg])
                  .symbolEffect(Motion.replaceEffect(), this.isWatchLaterActive() ? 1 : 0)
              }
              .width(42)
              .height(42)
              .borderRadius(21)
              .backgroundColor(this.isWatchLaterActive() ? Tokens.accentSoft : Tokens.surface2)
              .border({ width: 0.5, color: this.isWatchLaterActive() ? Tokens.accent : Tokens.lineSoft })

              Text(formatWatchLaterActionLabel(this.isWatchLaterActive(), false))
                .fontSize(11)
                .fontWeight(this.isWatchLaterActive() ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.isWatchLaterActive() ? Tokens.accent : Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .id('story_more_watch_later_btn')
            .accessibilityText(formatWatchLaterAccessibility(this.isWatchLaterActive()))
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onWatchLater();
            })
            this.quickTile($r('sys.symbol.link'), '复制链接', 'story_more_copy_link_btn', () => {
              this.onCopyLink();
            })
            this.quickTile($r('sys.symbol.info_circle'), '进入详情', 'story_more_open_detail_btn', () => {
              this.onOpenDetail();
            })
            this.quickTile($r('sys.symbol.play_video'), '清晰度/全景', 'story_more_quality_btn', () => {
              this.onOpenQuality();
            })
          }
          .width('100%')

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.sun_max'))
                  .fontSize(17)
                  .fontColor([Tokens.accent])
              }
              .width(24)
              .height(24)
              .flexShrink(0)
              Text('亮度')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .flexShrink(0)
              Slider({
                value: this.mediaModel.brightnessPct,
                min: SCREEN_BRIGHTNESS_MIN_PCT,
                max: SCREEN_BRIGHTNESS_MAX_PCT,
                step: 1,
                style: SliderStyle.OutSet
              })
                .id('story_more_brightness_slider')
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .trackColor(Tokens.lineSoft)
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.onBrightnessChange(value, mode);
                })
              Text(this.mediaModel.brightnessPct + '%')
                .id('story_more_brightness_pct')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .width(38)
                .textAlign(TextAlign.End)
                .flexShrink(0)
              if (this.mediaModel.hasCustomBrightness) {
                Text('自动')
                  .id('story_more_brightness_auto_btn')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onResetAutoBrightness();
                  })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.mediaModel.isMuted ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker_wave_2'))
                  .fontSize(17)
                  .fontColor([this.mediaModel.isMuted ? Tokens.dim : Tokens.accent])
              }
              .id('story_more_volume_mute_btn')
              .accessibilityText(this.mediaModel.isMuted ? '取消静音' : '静音')
              .width(24)
              .height(24)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                Haptics.tap();
                this.onToggleMute();
              })
              Text('音量')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .flexShrink(0)
              Slider({
                value: this.mediaModel.volumePct,
                min: 0,
                max: 100,
                step: 1,
                style: SliderStyle.OutSet
              })
                .id('story_more_volume_slider')
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .trackColor(Tokens.lineSoft)
                .onChange((value: number, mode: SliderChangeMode) => {
                  this.onVolumeChange(value, mode);
                })
              Text(this.mediaModel.volumePct + '%')
                .id('story_more_volume_pct')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .width(38)
                .textAlign(TextAlign.End)
                .flexShrink(0)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text(this.sideGestureHintText())
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .width('100%')
              .maxLines(2)
          }
          .id('story_more_media_controls')
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)

          if (this.isLandscapeVideo) {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                .fontSize(17)
                .fontColor([Tokens.accent])
              Column({ space: 1 }) {
                Text('全屏播放')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                Text('一键进入横屏全屏观看，退出自动返回竖屏续播')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Text('横屏全屏')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
                .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
            }
            .id('story_more_landscape_fs_btn')
            .width('100%')
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenLandscapeFullscreen();
            })
          }

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.AI_subtitles'))
              .fontSize(17)
              .fontColor([this.subtitleActive ? Tokens.accent : Tokens.fg])
            Column({ space: 1 }) {
              Text('AI / CC 字幕')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.subtitleStatusText !== '' ? this.subtitleStatusText : '管理当前视频字幕轨、双语副字幕与样式')
                .fontSize(11)
                .fontColor(this.subtitleActive ? Tokens.accent : Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.subtitleActive ? '已开启' : '选轨/样式')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.subtitleActive ? Tokens.accentInk : Tokens.accent)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.subtitleActive ? Tokens.accent : Tokens.accentSoft)
          }
          .id('story_more_subtitle_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenSubtitle();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(17)
              .fontColor([this.sponsorActive ? Tokens.accent : Tokens.fg])
            Column({ space: 1 }) {
              Text('空降助手')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.sponsorStatusText !== '' ? this.sponsorStatusText : '跳过广告与恰饭片段、查看社区片段或自主标记提交')
                .fontSize(11)
                .fontColor(this.sponsorActive ? Tokens.accent : Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.sponsorBadgeText !== '' ? this.sponsorBadgeText : '管理/提交')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.sponsorActive ? Tokens.accentInk : Tokens.accent)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.sponsorActive ? Tokens.accent : Tokens.accentSoft)
          }
          .id('story_more_sponsor_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenSponsor();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.timer'))
              .fontSize(17)
              .fontColor([this.sleepModeMin !== SLEEP_TIMER_OFF ? Tokens.accent : Tokens.fg])
            Column({ space: 1 }) {
              Text('定时关闭')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.sleepModeMin !== SLEEP_TIMER_OFF
                ? formatSleepStatusSummary(this.sleepModeMin, this.sleepRemainSec, false)
                : '设定时长或播完当前视频后自动停止播放')
                .fontSize(11)
                .fontColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? Tokens.accent : Tokens.dim2)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.sleepModeMin !== SLEEP_TIMER_OFF
              ? formatSleepBadgeText(this.sleepModeMin, this.sleepRemainSec, false)
              : '设置时长')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? Tokens.accentInk : Tokens.accent)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? Tokens.accent : Tokens.accentSoft)
          }
          .id('story_more_sleep_timer_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenSleepTimer();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.camera'))
              .fontSize(17)
              .fontColor([Tokens.accent])
            Column({ space: 1 }) {
              Text('无弹幕视频截图')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('直接捕获当前纯净视频帧，按原始比例保存至相册')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text('截取当前帧')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
          }
          .id('story_more_screenshot_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onCaptureVideoFrame();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(17)
              .fontColor([Tokens.accent])
            Column({ space: 1 }) {
              Text('转为听音乐模式')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('关闭画面并在听音乐页续听当前进度')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text('转听音乐')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
          }
          .id('story_more_listen_music_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenMusicPlayer();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.eye_slash'))
              .fontSize(17)
              .fontColor([Tokens.accent])
            Column({ space: 1 }) {
              Text('纯净沉浸模式')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(storyMorePureModeSubtitle(this.pureImmersiveMode, this.storyTapMode, this.storyTwoFingerImmersive))
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.pureImmersiveMode ? '退出纯净' : '进入纯净')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
          }
          .id('story_more_pure_mode_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onTogglePureImmersive();
          })

          Row({ space: 10 }) {
            SymbolGlyph(this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'))
              .fontSize(17)
              .fontColor([Tokens.accent])
            Column({ space: 1 }) {
              Text('防误触锁屏')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('锁定上下滑切、进度条与屏幕手势，轻触屏幕点解锁键恢复')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.screenLocked ? '解除锁屏' : '锁定屏幕')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
          }
          .id('story_more_lock_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onToggleScreenLock();
          })

          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.enlarge_window'))
                  .fontSize(15)
                  .fontColor([Tokens.accent])
                Text('全屏按键大小与外观')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .alignItems(VerticalAlign.Center)
              Blank()
              Text(this.activeStoryScalePct() + '%' +
                (this.isStoryFsScaleIndependent() ? ' · 仅全屏' : '') +
                (this.currentStoryLayout().controlChromeStyle === 'minimal' ? ' · 无底框' : ''))
                .fontSize(11)
                .fontColor((this.activeStoryScalePct() !== CTRL_SCALE_PCT_DEFAULT ||
                  this.isStoryFsScaleIndependent() ||
                  this.currentStoryLayout().controlChromeStyle === 'minimal') ? Tokens.accent : Tokens.dim)
                .maxLines(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Text(CTRL_SCALE_PCT_MIN + '%')
                .fontSize(10.5)
                .fontColor(Tokens.dim2)
              Slider({
                value: this.activeStoryScalePct(),
                min: CTRL_SCALE_PCT_MIN,
                max: CTRL_SCALE_PCT_MAX,
                step: 1
              })
                .id('story_more_ctrl_scale_slider')
                .layoutWeight(1)
                .height(28)
                .selectedColor(Tokens.accent)
                .onChange((v: number) => {
                  this.setActiveStoryScalePct(v);
                })
              Text(CTRL_SCALE_PCT_MAX + '%')
                .fontSize(10.5)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(CTRL_SCALE_QUICK_STEPS, (pct: number) => {
                Text(controlScaleQuickLabel(pct))
                  .id('story_more_ctrl_scale_' + pct)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(this.activeStoryScalePct() === pct ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.activeStoryScalePct() === pct ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.activeStoryScalePct() === pct ? Tokens.accent : Tokens.surface)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.setActiveStoryScalePct(pct);
                    Toast.playerInfo((this.isStoryFsScaleIndependent() ? '全屏按键大小已设为 ' : '播放按键大小已设为 ') + pct + '%');
                  })
              }, (pct: number) => 'stctrlsc_' + pct)

              Text(this.isStoryFsScaleIndependent() ? '仅全屏独立：开' : '仅全屏独立')
                .id('story_more_ctrl_scale_scope_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.isStoryFsScaleIndependent() ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.isStoryFsScaleIndependent() ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isStoryFsScaleIndependent() ? Tokens.accent : Tokens.surface)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const nextIndep: boolean = !this.isStoryFsScaleIndependent();
                  Haptics.toggle(nextIndep);
                  this.mutateStoryLayout((c: AppSettings) => {
                    c.playerLayout.fsControlScalePct = nextIndep
                      ? c.playerLayout.controlScalePct
                      : FS_CTRL_SCALE_FOLLOW;
                  });
                  Toast.playerInfo(nextIndep ? '已开启全屏独立大小（不影响半屏）' : '已恢复全局同步按键大小');
                })

              Text(this.currentStoryLayout().controlChromeStyle === 'minimal' ? '无底框极简：开' : '无底框极简')
                .id('story_more_ctrl_chrome_toggle')
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.currentStoryLayout().controlChromeStyle === 'minimal' ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentStoryLayout().controlChromeStyle === 'minimal' ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .margin({ right: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.currentStoryLayout().controlChromeStyle === 'minimal' ? Tokens.accent : Tokens.surface)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  const nextMinimal: boolean = this.currentStoryLayout().controlChromeStyle !== 'minimal';
                  Haptics.toggle(nextMinimal);
                  this.mutateStoryLayout((c: AppSettings) => {
                    c.playerLayout.controlChromeStyle = nextMinimal ? 'minimal' : 'pill';
                  });
                  Toast.playerInfo(nextMinimal ? '已切换无底框极简按键' : '已恢复胶囊底框按键');
                })
            }
            .width('100%')
          }
          .id('story_more_ctrl_scale_row')
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 6 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.hand_tap'))
                  .fontSize(15)
                  .fontColor([Tokens.accent])
                Text('点击手势')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .alignItems(VerticalAlign.Center)
              Blank()
              Text(storyTapModeChipLabel(this.storyTapMode))
                .fontSize(11)
                .fontColor(Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(STORY_TAP_MODES, (mode: StoryTapMode) => {
                Text(storyTapModeChipLabel(mode))
                  .id('story_more_tap_mode_' + mode)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeStoryTapMode(this.storyTapMode) === mode ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeStoryTapMode(this.storyTapMode) === mode ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 10, right: 10, top: 6.5, bottom: 6.5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeStoryTapMode(this.storyTapMode) === mode ? Tokens.accent : Tokens.surface)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    PrefsStore.setStoryTapMode(mode);
                    Toast.playerInfo(storyTapModeSwitchToast(mode));
                  })
              }, (mode: StoryTapMode) => 'sttap_' + mode)
            }
            .width('100%')
          }
          .id('story_more_tap_mode_row')
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 6 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.repeat'))
                  .fontSize(15)
                  .fontColor([Tokens.accent])
                Text('播完行为')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
              }
              .alignItems(VerticalAlign.Center)
              Blank()
              Text(this.completeModeStatusText())
                .fontSize(11)
                .fontColor(Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(STORY_COMPLETE_MODES, (mode: StoryCompleteMode) => {
                Text(storyCompleteModeLabel(mode))
                  .id('story_more_complete_mode_' + mode)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(normalizeStoryCompleteMode(this.storyCompleteMode) === mode ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(normalizeStoryCompleteMode(this.storyCompleteMode) === mode ? Tokens.accentInk : Tokens.fg)
                  .padding({ left: 10, right: 10, top: 6.5, bottom: 6.5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(normalizeStoryCompleteMode(this.storyCompleteMode) === mode ? Tokens.accent : Tokens.surface)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    PrefsStore.setStoryCompleteMode(mode);
                    const nextCfg: AppSettings = PrefsStore.settings();
                    Toast.playerInfo('Story 播完行为：' + storyCompleteModeSummary(
                      mode,
                      nextCfg.playLoopMode,
                      nextCfg.autoPlayNext,
                      nextCfg.portraitFsNoAutoNextRelated
                    ));
                  })
              }, (mode: StoryCompleteMode) => mode)
            }
            .width('100%')
          }
          .id('story_more_complete_mode_row')
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 6 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.pause_fill'))
              .fontSize(17)
              .fontColor([this.portraitFsNoAutoNextRelated ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('竖屏全屏播完不自动连播推荐')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.portraitFsNoAutoNextRelated
                ? (normalizeStoryCompleteMode(this.storyCompleteMode) === STORY_COMPLETE_MODE_NEXT
                  ? 'Story 当前已单独设为自动连播，上方改回「跟随设置」即生效'
                  : '已开启：竖屏全屏与 Story 播完停在当前视频，不自动跳其他推荐')
                : '开启后竖屏全屏与 Story 播完停在当前视频，不自动播放其他推荐')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.portraitFsNoAutoNextRelated ? '已开启' : '已关闭')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.portraitFsNoAutoNextRelated ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.portraitFsNoAutoNextRelated ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_portrait_fs_no_auto_next_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !this.portraitFsNoAutoNextRelated;
            Haptics.toggle(nextOn);
            PrefsStore.setPortraitFsNoAutoNextRelated(nextOn);
            Toast.ok(nextOn
              ? '已开启：竖屏全屏播完不自动播放其他推荐视频'
              : '已关闭：竖屏全屏播完恢复默认连播设置');
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.info_circle'))
              .fontSize(17)
              .fontColor([this.playerToastHintsOn ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('播放时提示信息')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('控制续播、倍速、画质、弹幕与字幕等轻提示（始终保留报错）')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(formatPlayerToastHintsStatusLabel(this.playerToastHintsOn))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerToastHintsOn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerToastHintsOn ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_toast_hints_btn')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !this.playerToastHintsOn;
            Haptics.toggle(nextOn);
            PrefsStore.setPlayerToastHintsOn(nextOn);
            if (nextOn) {
              Toast.ok('已开启播放时提示信息');
            } else {
              Toast.dismiss();
            }
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(17)
              .fontColor([this.verticalLandscapeFsBtn ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('横屏视频全屏按钮')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text('竖屏播放横屏视频时，在画面下方显示「全屏播放」快捷按钮')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(this.verticalLandscapeFsBtn ? '已开启' : '已隐藏')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.verticalLandscapeFsBtn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.verticalLandscapeFsBtn ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_vertical_fs_btn_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            playerToggleVerticalLandscapeFsSetting();
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.rectangle_portrait_rotate'))
              .fontSize(17)
              .fontColor([this.lockNonPlayerPortrait ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('竖屏页与非播放页锁定竖屏')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(this.lockNonPlayerPortrait
                ? '已锁定竖屏不自动旋转（点上方「全屏播放」仍可横屏观看）'
                : '跟随系统旋转；开启后首页/动态等非播放页与竖屏播放页不自动横屏')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(formatLockNonPlayerPortraitStatusLabel(this.lockNonPlayerPortrait))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.lockNonPlayerPortrait ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.lockNonPlayerPortrait ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_lock_portrait_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !this.lockNonPlayerPortrait;
            const nextCfg: AppSettings = PrefsStore.settings();
            nextCfg.lockNonPlayerPortrait = nextOn;
            PrefsStore.saveSettings(nextCfg);
            Haptics.toggle(nextOn);
            Toast.ok(formatLockNonPlayerPortraitToast(nextOn));
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.rectangle_portrait_on_rectangle_portrait'))
              .fontSize(17)
              .fontColor([isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos) ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('自动进入竖屏模式')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos)
                ? '关闭后打开竖屏视频默认进入普通播放页（点上方「进入详情」可立即切换）'
                : '已关闭，后续打开竖屏视频将默认进入普通播放页')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos) ? '已开启' : '已关闭')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos) ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos) ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_auto_vertical_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !isStoryAutoModeActive(this.storyAutoVertical, this.storyAutoAllVideos);
            const upd: StoryAutoModeToggleUpdate = resolveStoryAutoModeToggleUpdate(
              this.storyAutoVertical,
              this.storyAutoAllVideos,
              nextOn
            );
            const nextCfg: AppSettings = PrefsStore.settings();
            nextCfg.storyAutoVertical = upd.storyAutoVertical;
            nextCfg.storyAutoAllVideos = upd.storyAutoAllVideos;
            PrefsStore.saveSettings(nextCfg);
            Haptics.toggle(nextOn);
            Toast.ok(upd.toastText);
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([this.playerShowCover ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('播放页显示封面')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(formatStoryMoreShowCoverSubtitle(this.playerShowCover))
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(formatPlayerShowCoverStatusLabel(this.playerShowCover))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.playerShowCover ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerShowCover ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_show_cover_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !this.playerShowCover;
            Haptics.toggle(nextOn);
            PrefsStore.setPlayerShowCover(nextOn);
            Toast.ok(formatPlayerShowCoverToast(nextOn, true));
          })

          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(17)
              .fontColor([(this.longTakeTransitionOn && this.storyCardHeroTransition) ? Tokens.accent : Tokens.dim])
            Column({ space: 1 }) {
              Text('进入时封面展开过渡')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
              Text(storyCardHeroStatusSubtitle(this.longTakeTransitionOn, this.storyCardHeroTransition))
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
            Text(storyCardHeroMorePillText(this.longTakeTransitionOn, this.storyCardHeroTransition))
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor((this.longTakeTransitionOn && this.storyCardHeroTransition) ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 11, right: 11, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor((this.longTakeTransitionOn && this.storyCardHeroTransition) ? Tokens.accent : Tokens.surface)
          }
          .id('story_more_card_hero_toggle')
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .opacity(this.longTakeTransitionOn ? 1 : 0.72)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            const nextOn: boolean = !this.storyCardHeroTransition;
            const nextCfg: AppSettings = PrefsStore.settings();
            nextCfg.storyCardHeroTransition = nextOn;
            PrefsStore.saveSettings(nextCfg);
            Haptics.toggle(nextOn);
            Toast.ok(storyCardHeroToggleToast(this.longTakeTransitionOn, nextOn));
          })

          Divider()
            .strokeWidth(0.5)
            .color(Tokens.lineSoft)

          VideoNotInterestedPanel({
            idPrefix: 'story_ni',
            isLive: false,
            videoTitle: this.videoTitle,
            ownerName: this.ownerName,
            ownerMid: this.ownerMid,
            zoneName: this.zoneName,
            alreadyMarked: this.alreadyMarked,
            autoNextEnabled: this.autoNextEnabled,
            showBackHeader: false,
            isStoryMode: true,
            onToggleAutoNext: (enabled: boolean) => {
              this.onToggleAutoNext(enabled);
            },
            onSelectReason: (reason: VideoNotInterestedReason) => {
              this.onSelectNotInterested(reason);
            }
          })
        } else {
          Text('当前暂无可操作的视频')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .padding({ top: 12, bottom: 12 })
        }
      }
      .id('story_more_sheet_body')
      .width('100%')
      .height('auto')
      .padding({ left: 16, right: 16, top: 8, bottom: Math.max(24, this.bottomInset + 16) })
      .backgroundColor(Color.Transparent)
  }
}
