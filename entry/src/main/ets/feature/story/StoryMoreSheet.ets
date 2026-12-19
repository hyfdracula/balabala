import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import {
  formatPlayerToastHintsStatusLabel,
  PLAYER_TOAST_HINTS_DEFAULT
} from '../../common/PlaybackToastPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { VideoNotInterestedPanel } from '../../common/VideoNotInterestedPanel';
import { VideoNotInterestedReason } from '../../common/VideoNotInterestedPolicy';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

/** Story 抽屉快捷「加入稍后再看」（从 StoryPage 抽离防大文件膨胀） */
export function storyRunWatchLaterAction(bvid: string): void {
  if (!BiliHttp.hasLoginCookie()) {
    Toast.info('请先登录 B 站账号后再加入稍后再看');
    return;
  }
  if (bvid === '') {
    Toast.err('未能解析视频 BV 号');
    return;
  }
  void BiliVideoApi.addWatchLater(bvid).then((ok: boolean) => {
    if (ok) {
      Haptics.success();
      Toast.ok('已加入稍后再看');
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
    } else {
      Toast.err('加入失败，请稍后重试');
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
  @Prop videoTitle: string = '';
  @Prop ownerName: string = '';
  @Prop ownerMid: number = 0;
  @Prop zoneName: string = '';
  @Prop hasValidVideo: boolean = true;
  @Prop alreadyMarked: boolean = false;
  @Prop autoNextEnabled: boolean = true;
  @Prop subtitleActive: boolean = false;
  @Prop subtitleStatusText: string = '';
  @Prop screenLocked: boolean = false;
  @Prop bottomInset: number = 0;

  onWatchLater: () => void = () => {};
  onCopyLink: () => void = () => {};
  onOpenDetail: () => void = () => {};
  onOpenQuality: () => void = () => {};
  onOpenSubtitle: () => void = () => {};
  onOpenMusicPlayer: () => void = () => {};
  onToggleScreenLock: () => void = () => {};
  onToggleAutoNext: (enabled: boolean) => void = () => {};
  onSelectNotInterested: (reason: VideoNotInterestedReason) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_TOAST_HINTS_ON) playerToastHintsOn: boolean = PLAYER_TOAST_HINTS_DEFAULT;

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
    Scroll() {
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
            this.quickTile($r('sys.symbol.clock'), '稍后再看', 'story_more_watch_later_btn', () => {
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
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: Math.max(24, this.bottomInset + 16) })
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .backgroundColor(Color.Transparent)
  }
}
