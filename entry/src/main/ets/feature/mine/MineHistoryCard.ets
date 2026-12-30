import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { VideoCardItem } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCoverMoreButton';
import { VideoDetailPreview } from '../home/VideoDetailPreviewHost';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';
import {
  formatMineHistoryDurationBadge,
  mineHistoryBangumiTag,
  mineHistoryCardHasMoreActions,
  mineHistoryLiveBadgeText,
  mineHistoryProgressRatio
} from './MineModulesConfig';

/**
 * 「我的」页历史记录横向卡片可观察模型：
 * - 配合 ForEach 纯稳定媒体键与 @ObjectLink 实现原地增量更新（播放进度/直播状态变更零销毁闪烁）；
 * - 所有构建期读取的字段均为一级可观察属性，严格满足 HarmonyOS @Observed 浅层响应语义。
 */
@Observed
export class MineHistoryEntry {
  readonly stableKey: string;
  bvid: string = '';
  title: string = '';
  cover: string = '';
  ownerName: string = '';
  ownerMid: number = 0;
  duration: number = 0;
  progressSec: number = 0;
  badgeText: string = '';
  tname: string = '';
  isLive: boolean = false;
  liveStatus: number = 0;
  isBangumi: boolean = false;
  item: VideoCardItem;

  constructor(stableKey: string, item: VideoCardItem) {
    this.stableKey = stableKey;
    this.item = item;
    this.syncFields(item);
  }

  private syncFields(next: VideoCardItem): boolean {
    const nextLiveStatus: number = next.liveStatus !== undefined ? next.liveStatus : 0;
    const nextBangumi: boolean = next.isBangumi === true;
    let changed: boolean = false;
    if (this.bvid !== next.bvid) {
      this.bvid = next.bvid;
      changed = true;
    }
    if (this.title !== next.title) {
      this.title = next.title;
      changed = true;
    }
    if (this.cover !== next.cover) {
      this.cover = next.cover;
      changed = true;
    }
    if (this.ownerName !== next.ownerName) {
      this.ownerName = next.ownerName;
      changed = true;
    }
    if (this.ownerMid !== next.ownerMid) {
      this.ownerMid = next.ownerMid;
      changed = true;
    }
    if (this.duration !== next.duration) {
      this.duration = next.duration;
      changed = true;
    }
    if (this.progressSec !== next.progressSec) {
      this.progressSec = next.progressSec;
      changed = true;
    }
    if (this.badgeText !== next.badgeText) {
      this.badgeText = next.badgeText;
      changed = true;
    }
    if (this.tname !== next.tname) {
      this.tname = next.tname;
      changed = true;
    }
    if (this.isLive !== next.isLive) {
      this.isLive = next.isLive;
      changed = true;
    }
    if (this.liveStatus !== nextLiveStatus) {
      this.liveStatus = nextLiveStatus;
      changed = true;
    }
    if (this.isBangumi !== nextBangumi) {
      this.isBangumi = nextBangumi;
      changed = true;
    }
    this.item = next;
    return changed;
  }

  updateFrom(next: VideoCardItem): boolean {
    return this.syncFields(next);
  }
}

/**
 * 「我的」页历史记录横向预览单卡组件：
 * - 统一 156x90 封面比例，与「稍后再看」「我的收藏」横向轨道保持视觉节奏一致；
 * - 展示断点进度条、已看/总时长或「已看完」角标、直播开播态徽标、充电专属/番剧标识；
 * - 支持点按直达续播（完整透传番剧/直播/多 P 断点与 Hero 转场）与长按快速详情预览。
 */
@Component
export struct MineHistoryCard {
  @ObjectLink entry: MineHistoryEntry;
  onOpen: (item: VideoCardItem, heroId: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private coverCornerRadius(): number {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle) ? 6 : Tokens.rMd;
  }

  private lastLongPressAt: number = 0;

  private heroNodeId(): string {
    return 'hl_mine_hist_' + this.entry.stableKey;
  }

  private durationBadgeText(): string {
    return formatMineHistoryDurationBadge(
      this.entry.progressSec,
      this.entry.duration,
      this.entry.badgeText,
      Format.duration
    );
  }

  private hasProgressBar(): boolean {
    return !this.entry.isLive && this.entry.progressSec > 0 && this.entry.duration > 0;
  }

  build() {
    Column({ space: 5 }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Image(this.entry.cover)
          .id(this.heroNodeId())
          .width(156)
          .height(90)
          .borderRadius(this.coverCornerRadius())
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)

        if (this.entry.isLive) {
          Text(mineHistoryLiveBadgeText(this.entry.liveStatus, this.entry.badgeText))
            .fontSize(10)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor(this.entry.liveStatus === 1 ? Tokens.accent : '#99000000')
            .position({ x: 6, y: 6 })
        } else {
          if (this.chargeVideoRev >= 0 && ChargeContentLabel.isCardChargeOnly(this.entry.item)) {
            ChargeCoverBadge({ compact: true })
              .position({ x: 5, y: 5 })
          } else if (this.entry.isBangumi && mineHistoryBangumiTag(true, this.entry.badgeText, this.entry.tname) !== '') {
            Text(mineHistoryBangumiTag(true, this.entry.badgeText, this.entry.tname))
              .fontSize(9.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(5)
              .backgroundColor('#99000000')
              .position({ x: 5, y: 5 })
          }

          if (this.durationBadgeText() !== '') {
            Text(this.durationBadgeText())
              .fontSize(10)
              .maxFontScale(1.15)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 144 })
              .fontColor('#FFFFFF')
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(5)
              .backgroundColor('#99000000')
              .position({ right: 6, bottom: this.hasProgressBar() ? 8 : 6 })
          }
        }

        if (this.hasProgressBar()) {
          Stack({ alignContent: Alignment.Start }) {
            Row()
              .width('100%')
              .height(3.5)
              .backgroundColor('#73000000')
            Row()
              .width(Math.round(156 * mineHistoryProgressRatio(this.entry.progressSec, this.entry.duration)))
              .height(3.5)
              .backgroundColor(Tokens.accent)
          }
          .width(156)
          .height(3.5)
          .borderRadius({ bottomLeft: this.coverCornerRadius(), bottomRight: this.coverCornerRadius() })
          .clip(true)
        }
      }
      .width(156)
      .height(90)
      .borderRadius(this.coverCornerRadius())
      .clip(true)

      Text(this.entry.title)
        .fontSize(Tokens.fsFoot)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(156)

      Row({ space: 4 }) {
        Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(this.entry.ownerMid, this.entry.ownerName) : this.entry.ownerName)
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (mineHistoryCardHasMoreActions(this.entry.isLive, this.entry.bvid, this.entry.ownerMid)) {
          VideoCoverMoreButton({
            item: this.entry.item,
            hideWatchLater: false,
            compact: true,
            inlineTone: true
          })
        }
      }
      .width(156)
      .alignItems(VerticalAlign.Center)
    }
    .id('mine_history_card_' + this.entry.stableKey)
    .alignItems(HorizontalAlign.Start)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          this.lastLongPressAt = Date.now();
          Haptics.tap();
          VideoDetailPreview.open({
            item: this.entry.item,
            hideWatchLater: false,
            onPlay: (v: VideoCardItem) => {
              this.onOpen(v, this.heroNodeId());
            }
          });
        })
    )
    .onClick(() => {
      if ((Date.now() - this.lastLongPressAt) < 600) {
        return;
      }
      Haptics.tap();
      this.onOpen(this.entry.item, this.heroNodeId());
    })
  }
}
