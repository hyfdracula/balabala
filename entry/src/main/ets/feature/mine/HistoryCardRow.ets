import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { VideoCardItem } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';
import {
  VideoListBoxLayout,
  resolveVideoListBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import { sameHistoryCardRenderFields } from './HistoryHelpers';

/**
 * 观看历史列表单行可观察模型：
 * - 配合 LazyForEach 纯稳定媒体键与 @ObjectLink 实现原地进度/直播开播态增量刷新；
 * - 零 ListItem 销毁重建、零封面图重解码闪烁、零滚动位置漂移。
 */
@Observed
export class HistoryRowEntry {
  readonly stableKey: string;
  item: VideoCardItem;
  rev: number = 0;

  constructor(stableKey: string, item: VideoCardItem) {
    this.stableKey = stableKey;
    this.item = item;
  }

  updateFrom(next: VideoCardItem): boolean {
    if (sameHistoryCardRenderFields(this.item, next)) {
      return false;
    }
    this.item = next;
    this.rev += 1;
    return true;
  }
}

/**
 * 观看历史单行卡片视图：
 * - 直接订阅 winWidthVp 与 themeDark，确保折叠屏展开/分栏切宽与深浅色切换时无需重建整表数据源。
 */
@Component
export struct HistoryCardRow {
  @ObjectLink entry: HistoryRowEntry;
  @Prop allowCoverPubTime: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  onOpen: (v: VideoCardItem) => void = () => {};
  onDelete: (v: VideoCardItem) => void = () => {};

  private listBox(): VideoListBoxLayout {
    return resolveVideoListBoxLayout(
      this.playerInfoBoxStyle,
      resolveListColumns(this.winWidthVp, 720),
      resolvePagePad(this.winWidthVp)
    );
  }

  build() {
    Row({ space: 8 }) {
      Column() {
        VideoCardView({
          item: this.entry.item,
          columns: 1,
          compactList: this.winWidthVp >= 720 && this.winWidthVp < 860,
          narrowList: this.winWidthVp < 500 || (this.winWidthVp >= 860 && this.winWidthVp < 980),
          flatContinuous: this.listBox().flatContinuous,
          flatPadH: 0,
          flatPadV: this.listBox().flatPadV,
          flatHideDivider: true,
          entered: true,
          allowCoverPubTime: this.allowCoverPubTime,
          onOpen: (v: VideoCardItem) => {
            this.onOpen(v);
          }
        })
      }
      .layoutWeight(1)

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(15)
          .fontColor([this.themeDark ? Tokens.dim2 : Tokens.dim2])
      }
      .width(32)
      .height(32)
      .borderRadius(16)
      .backgroundColor(this.listBox().flatContinuous ? Color.Transparent : (this.themeDark ? Tokens.surface2 : Tokens.surface2))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.onDelete(this.entry.item);
      })
    }
    .width('100%')
    .padding(this.listBox().flatContinuous ? { left: this.listBox().flatPadH, right: Math.max(4, this.listBox().flatPadH - 6) } : 0)
    .backgroundColor(this.listBox().flatContinuous
      ? (!this.themeDark ? Tokens.surface : Color.Transparent)
      : Color.Transparent)
    .border(this.listBox().flatContinuous
      ? { width: { bottom: 0.5 }, color: Tokens.lineSoft }
      : { width: 0, color: Color.Transparent })
    .alignItems(VerticalAlign.Center)
  }
}
