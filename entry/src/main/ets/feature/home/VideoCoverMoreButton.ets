import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { StoryRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { WATCH_LATER_REMOVE_MENU_LABEL, canRemoveWatchLaterItem } from '../../core/api/WatchLaterStateHelper';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoNotInterestedReason, applyVideoNotInterested } from './VideoCardLayoutHelper';

/**
 * 全站统一的视频封面右上角三点操作钮（供动态视频卡、动态详情、我的稍后再看预览等直接挂载）：
 * - 半透深色圆钮 + 白色竖三点图标，视觉统一且零遮挡封面主体；
 * - 点击弹出统一液态玻璃菜单：加入稍后再看 / 竖屏沉浸连刷 / 复制视频链接 / UP 主空间 / 白名单 / 屏蔽 UP 主。
 */
@Component
export struct VideoCoverMoreButton {
  @Prop item: VideoCardItem = {
    id: '', bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', viewCount: 0,
    danmakuCount: 0, likeCount: 0, duration: 0, pubdate: 0,
    tname: '', badgeText: '', isLive: false, roomId: 0, progressSec: 0
  };
  @Prop hideWatchLater: boolean = false;
  @Prop compact: boolean = false;
  @Prop inlineTone: boolean = false;
  onWatchLater: ((item: VideoCardItem) => void) | null = null;
  onRemoveWatchLater: ((item: VideoCardItem) => void) | null = null;
  onOpenUp: ((item: VideoCardItem) => void) | null = null;
  onBlockKeyword?: () => void;
  onBlockUp: ((item: VideoCardItem) => void) | null = null;
  onNotInterested: ((item: VideoCardItem, reason: VideoNotInterestedReason) => void) | null = null;

  @Consume('stack') stack: NavPathStack;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private menuOpen: boolean = false;
  @State private dislikeMenuOpen: boolean = false;

  private canShowRemoveWatchLater(): boolean {
    return this.onRemoveWatchLater !== null &&
      canRemoveWatchLaterItem(this.item.isLive, this.item.bvid, this.item.aid);
  }

  private triggerRemoveWatchLater(): void {
    if (this.onRemoveWatchLater !== null) {
      this.onRemoveWatchLater(this.item);
    }
  }

  private triggerWatchLater(): void {
    if (this.onWatchLater !== null) {
      this.onWatchLater(this.item);
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再加入稍后再看');
      return;
    }
    void BiliVideoApi.addWatchLater(this.item.bvid).then((ok: boolean) => {
      if (ok) {
        Haptics.success();
        Toast.ok('已加入稍后再看');
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
      } else {
        Toast.err('加入稍后再看失败');
      }
    });
  }

  private triggerOpenUp(): void {
    if (this.onOpenUp !== null) {
      this.onOpenUp(this.item);
      return;
    }
    if (this.item.ownerMid > 0) {
      const up: UpSpaceRouteParam = {
        mid: this.item.ownerMid,
        name: this.item.ownerName,
        face: this.item.ownerFace
      };
      this.stack.pushPathByName('up_space', up);
    }
  }

  private triggerBlockUp(): void {
    if (this.onBlockUp !== null) {
      this.onBlockUp(this.item);
      return;
    }
    if (this.item.ownerMid > 0) {
      BlockUserCoordinator.requestBlockUser({
        mid: this.item.ownerMid,
        uname: this.item.ownerName,
        reSrc: 14
      });
    }
  }

  private triggerNotInterested(reason: VideoNotInterestedReason): void {
    this.menuOpen = false;
    this.dislikeMenuOpen = false;
    if (this.onNotInterested !== null) {
      this.onNotInterested(this.item, reason);
      return;
    }
    const msg: string = applyVideoNotInterested(this.item, reason);
    Haptics.soft();
    Toast.ok(msg);
  }

  @Builder
  menuRow(sym: Resource, label: string, ink: string, action: () => void, showChevron: boolean = false) {
    Row({ space: 10 }) {
      SymbolGlyph(sym)
        .fontSize(16)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontColor(ink)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([Tokens.dim2])
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(Tokens.rMd)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  @Builder
  popupContent() {
    Column({ space: 2 }) {
      if (this.dislikeMenuOpen) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(14)
            .fontColor([Tokens.dim])
          Column({ space: 1 }) {
            Text('不感兴趣')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('选择后将隐藏并减少推荐')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 8, right: 10, top: 7, bottom: 7 })
        .borderRadius(Tokens.rMd)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tap();
          this.dislikeMenuOpen = false;
        })

        Divider()
          .strokeWidth(0.5)
          .color(Tokens.lineSoft)
          .margin({ left: 8, right: 8, top: 2, bottom: 2 })

        this.menuRow(
          $r('sys.symbol.hand_thumbsdown'),
          this.item.isLive ? '不感兴趣该直播' : '不感兴趣该内容',
          Tokens.fg,
          () => {
            this.triggerNotInterested('content');
          }
        )
        if (!this.item.isLive) {
          this.menuRow($r('sys.symbol.checkmark_circle_fill'), '看过了 / 重复推荐', Tokens.fg, () => {
            this.triggerNotInterested('watched');
          })
          if (this.item.tname.trim() !== '' && this.item.tname.trim() !== '竖屏') {
            this.menuRow(
              $r('sys.symbol.funnel'),
              '减少「' + this.item.tname.trim() + '」推荐',
              Tokens.fg,
              () => {
                this.triggerNotInterested('zone');
              }
            )
          }
        }
        if (this.item.ownerMid > 0) {
          this.menuRow(
            $r('sys.symbol.eye_slash'),
            this.item.isLive ? '不想看该主播' : '不想看该 UP 主',
            Tokens.err,
            () => {
              this.triggerNotInterested('up');
            }
          )
        }
      } else {
        if (this.canShowRemoveWatchLater()) {
          Row() {
            this.menuRow($r('sys.symbol.trash'), WATCH_LATER_REMOVE_MENU_LABEL, Tokens.err, () => {
              this.menuOpen = false;
              this.triggerRemoveWatchLater();
            })
          }
          .id('video_more_remove_watch_later')
          .width('100%')
        } else if (!this.hideWatchLater && !this.item.isLive && this.item.bvid !== '') {
          this.menuRow($r('sys.symbol.clock'), '加入稍后再看', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerWatchLater();
          })
        }
        if (!this.item.isLive && this.item.bvid !== '') {
          this.menuRow($r('sys.symbol.play_circle_fill'), '竖屏沉浸连刷', Tokens.fg, () => {
            this.menuOpen = false;
            const sp: StoryRouteParam = { initialItems: [this.item], startIndex: 0 };
            pushFreshStoryRoute(this.stack, sp);
          })
          this.menuRow($r('sys.symbol.headphones'), '用听音乐播放', Tokens.fg, () => {
            this.menuOpen = false;
            AudioPlayerManager.shared().openVideoCardInMusicPlayer(this.item, '视频卡片', 0);
            Toast.ok('已在「听音乐」中播放');
          })
          this.menuRow($r('sys.symbol.link'), '复制视频链接', Tokens.fg, () => {
            this.menuOpen = false;
            if (Format.copyText('https://www.bilibili.com/video/' + this.item.bvid)) {
              Haptics.success();
              Toast.ok('已复制视频链接');
            }
          })
        }
        if (this.item.ownerMid > 0) {
          this.menuRow($r('sys.symbol.person'), '进入 UP 主空间', Tokens.fg, () => {
            this.menuOpen = false;
            this.triggerOpenUp();
          })
          this.menuRow(
            $r('sys.symbol.star_fill'),
            PrefsStore.isWhitelistedUp(this.item.ownerMid) ? '移出白名单' : '加入白名单',
            Tokens.accent,
            () => {
              this.menuOpen = false;
              const added: boolean = PrefsStore.toggleWhitelistUp(this.item.ownerMid, this.item.ownerName);
              Toast.ok(added ? '已加入共享白名单（免受屏蔽词过滤）' : '已移出共享白名单');
            }
          )
        }
        if ((this.canShowRemoveWatchLater() || (!this.item.isLive && this.item.bvid !== '') || this.item.ownerMid > 0) &&
          (this.onNotInterested !== null || this.item.ownerMid > 0)) {
          Divider()
            .strokeWidth(0.5)
            .color(Tokens.lineSoft)
            .margin({ left: 8, right: 8, top: 2, bottom: 2 })
        }
        if (this.onNotInterested !== null) {
          this.menuRow($r('sys.symbol.hand_thumbsdown'), '不感兴趣', Tokens.fg, () => {
            this.dislikeMenuOpen = true;
          }, true)
        }
        if (this.onBlockKeyword !== undefined) {
          Row() {
            this.menuRow($r('sys.symbol.eye_slash'), '屏蔽关键词', Tokens.fg, () => {
              this.menuOpen = false;
              this.onBlockKeyword?.();
            })
          }
          .id('home_hero_block_keyword')
          .width('100%')
        }
        if (this.item.ownerMid > 0) {
          Row() {
            this.menuRow($r('sys.symbol.eye_slash'), '屏蔽该 UP 主', Tokens.err, () => {
              this.menuOpen = false;
              this.triggerBlockUp();
            })
          }
          .id('video_more_block_up')
          .width('100%')
        }
      }
    }
    .width(196)
    .padding(6)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
        .fontSize(this.compact ? 12 : 14)
        .fontColor([this.inlineTone ? Tokens.dim2 : '#F2FFFFFF'])
    }
    .width(this.inlineTone ? (this.compact ? 22 : 24) : (this.compact ? 24 : 28))
    .height(this.inlineTone ? (this.compact ? 20 : 22) : (this.compact ? 24 : 28))
    .borderRadius(this.inlineTone ? Tokens.rSm : (this.compact ? 12 : 14))
    .backgroundColor(this.inlineTone ? Color.Transparent : '#73000000')
    .flexShrink(0)
    .accessibilityText('更多操作')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
    .onClick(() => {
      Haptics.tap();
      this.dislikeMenuOpen = false;
      this.menuOpen = true;
    })
    .bindPopup(
      this.menuOpen,
      Mat.popupOpts(
        this.hdsOn,
        () => {
          this.popupContent();
        },
        Placement.BottomRight,
        { x: 0, y: 4 },
        (visible: boolean) => {
          this.menuOpen = visible;
          if (!visible) {
            this.dislikeMenuOpen = false;
          }
        },
        16,
        Motion.popupMenuTransition(this.motionMode, true, this.animationSpeed)
      )
    )
  }
}
