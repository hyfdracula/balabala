import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Motion } from '../../common/Motion';
import {
  formatPlayerToastHintsStatusLabel,
  PLAYER_TOAST_HINTS_DEFAULT
} from '../../common/PlaybackToastPolicy';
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
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { playerToggleVerticalLandscapeFsSetting } from '../player/PlayerFsOrientPill';
import { VERTICAL_LANDSCAPE_FS_BTN_DEFAULT } from '../player/PlayerFsOrientSwitchRules';
import {
  STORY_COMPLETE_MODES,
  STORY_COMPLETE_MODE_DEFAULT,
  StoryCompleteMode,
  normalizeStoryCompleteMode,
  storyCompleteModeLabel,
  storyCompleteModeSummary
} from './StoryFeedRules';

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
export function storyCopyVideoLink(bvid: string): void {
  if (bvid !== '' && Format.copyText('https://www.bilibili.com/video/' + bvid)) {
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
  @Prop bottomInset: number = 0;

  onWatchLater: () => void = () => {};
  onCopyLink: () => void = () => {};
  onOpenDetail: () => void = () => {};
  onOpenLandscapeFullscreen: () => void = () => {};
  onOpenQuality: () => void = () => {};
  onOpenSubtitle: () => void = () => {};
  onOpenSponsor: () => void = () => {};
  onOpenMusicPlayer: () => void = () => {};
  onCaptureVideoFrame: () => void = () => {};
  onToggleScreenLock: () => void = () => {};
  onToggleAutoNext: (enabled: boolean) => void = () => {};
  onSelectNotInterested: (reason: VideoNotInterestedReason) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYBACK_REV) playbackRev: number = 0;
  @StorageLink(StorageKeys.STORY_COMPLETE_MODE) storyCompleteMode: string = STORY_COMPLETE_MODE_DEFAULT;
  @StorageLink(StorageKeys.WATCH_LATER_REV) watchLaterRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_TOAST_HINTS_ON) playerToastHintsOn: boolean = PLAYER_TOAST_HINTS_DEFAULT;
  @StorageLink(StorageKeys.VERTICAL_LANDSCAPE_FS_BTN) verticalLandscapeFsBtn: boolean = VERTICAL_LANDSCAPE_FS_BTN_DEFAULT;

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
    return storyCompleteModeSummary(this.storyCompleteMode, cfg.playLoopMode, cfg.autoPlayNext);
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
                    Toast.playerInfo('Story 播完行为：' + storyCompleteModeSummary(mode, nextCfg.playLoopMode, nextCfg.autoPlayNext));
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
