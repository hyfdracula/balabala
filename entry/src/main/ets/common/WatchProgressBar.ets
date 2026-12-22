import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import {
  EMPTY_WATCH_PROGRESS_DISPLAY,
  WatchProgressDisplay,
  formatWatchProgressPercentWidth
} from '../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../core/storage/WatchProgressSync';

/**
 * 封面底部观看进度条叠加层（对齐「我的」页历史记录样式：深色半透底轨 + 主题强调色填充）：
 * - 作为独立叶子组件订阅 `WATCH_PROGRESS_REV` 与 `ACCENT_REV`，在 `LazyForEach` 与 `@Reusable`
 *   卡片中云端同步或实时进度推进时仅刷新本进度条，不触发父行重建与封面闪烁；
 * - 未观看时高度收缩为 0 且不拦截任何触控事件。
 */
@Component
export struct CoverWatchProgressOverlay {
  @Prop bvid: string = '';
  @Prop cid: number = 0;
  @Prop durationSec: number = 0;
  @Prop epId: number = 0;
  @Prop embeddedProgressSec: number = 0;
  @Prop embeddedCompleted: boolean = false;
  @Prop useStoreLookup: boolean = true;
  @Prop strictCid: boolean = false;
  @Prop barHeight: number = 3.5;
  @Prop bottomRadius: number = 0;

  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private resolvedDisplay(): WatchProgressDisplay {
    const rev: number = this.watchProgressRev;
    if (rev < -1) {
      return EMPTY_WATCH_PROGRESS_DISPLAY;
    }
    return WatchProgressSync.resolveForVideo(
      this.bvid,
      this.cid,
      this.durationSec,
      this.epId,
      this.embeddedProgressSec,
      this.embeddedCompleted,
      this.useStoreLookup,
      this.strictCid
    );
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.resolvedDisplay().hasProgress) {
        Row()
          .width('100%')
          .height(this.barHeight)
          .backgroundColor('#73000000')
        Row()
          .width(formatWatchProgressPercentWidth(this.resolvedDisplay().barRatio))
          .height(this.barHeight)
          .backgroundColor(this.pal.accent)
      }
    }
    .width('100%')
    .height(this.resolvedDisplay().hasProgress ? this.barHeight : 0)
    .borderRadius(this.bottomRadius > 0
      ? { bottomLeft: this.bottomRadius, bottomRight: this.bottomRadius }
      : 0)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 列表项内联观看进度标签（「已看完」高对比小胶囊 / 「已看 XX%」柔和文案）：
 * - 独立订阅 `WATCH_PROGRESS_REV`，与封面进度条协同刷新且零重建宿主列表项；
 * - 未观看时不占用视觉空间，深浅色 / OLED 纯黑与全套主题强调色均保持清晰对比。
 */
@Component
export struct WatchProgressInlineTag {
  @Prop bvid: string = '';
  @Prop cid: number = 0;
  @Prop durationSec: number = 0;
  @Prop epId: number = 0;
  @Prop embeddedProgressSec: number = 0;
  @Prop embeddedCompleted: boolean = false;
  @Prop useStoreLookup: boolean = true;
  @Prop strictCid: boolean = false;
  @Prop compact: boolean = false;
  @Prop leadingGap: number = 0;

  @StorageLink(StorageKeys.WATCH_PROGRESS_REV) watchProgressRev: number = 0;
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private resolvedDisplay(): WatchProgressDisplay {
    const rev: number = this.watchProgressRev;
    if (rev < -1) {
      return EMPTY_WATCH_PROGRESS_DISPLAY;
    }
    return WatchProgressSync.resolveForVideo(
      this.bvid,
      this.cid,
      this.durationSec,
      this.epId,
      this.embeddedProgressSec,
      this.embeddedCompleted,
      this.useStoreLookup,
      this.strictCid
    );
  }

  build() {
    Row() {
      if (this.resolvedDisplay().hasProgress) {
        if (this.resolvedDisplay().completed) {
          Text(this.resolvedDisplay().label)
            .fontSize(this.compact ? 9.5 : 10)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim)
            .maxLines(1)
            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
            .borderRadius(4)
            .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#12000000')
            .margin({ left: this.leadingGap })
        } else {
          Text(this.resolvedDisplay().label)
            .fontSize(this.compact ? 10 : 10.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim)
            .maxLines(1)
            .margin({ left: this.leadingGap })
        }
      }
    }
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }
}
