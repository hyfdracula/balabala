import { ComponentContent } from '@kit.ArkUI';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette } from './Tokens';
import {
  PULL_REFRESH_INDICATOR_BOTTOM_PAD_VP,
  PULL_REFRESH_INDICATOR_BOX_HEIGHT_VP,
  PULL_REFRESH_INDICATOR_SIZE_VP,
  PULL_REFRESH_STATUS_INACTIVE,
  PULL_REFRESH_TRIGGER_OFFSET_VP,
  PullRefreshVisualState,
  normalizePullRefreshOffsetVp,
  resolvePullRefreshVisualState,
  shouldDispatchPullRefreshOffset
} from './PullRefreshIndicatorPolicy';

/**
 * 隐藏 ArkUI Refresh 顶部默认加载圆圈的零尺寸透明占位节点（官方 API 12+ ComponentContent 方案）：
 * - 不设固定高度，遵循 Refresh 自适应区域契约，保持 pullToRefresh / refreshOffset / 弹簧回弹手感；
 * - 零交互拦截、零销毁重建开销；调用方须在 aboutToDisappear 成对调用 disposeHiddenRefreshContent 释放。
 */
@Builder
function hiddenRefreshSlotBuilder(): void {
  Row()
    .width('100%')
    .opacity(0)
    .hitTestBehavior(HitTestMode.None)
}

export function createHiddenRefreshContent(uiContext: UIContext): ComponentContent<Object> {
  return new ComponentContent<Object>(uiContext, wrapBuilder(hiddenRefreshSlotBuilder));
}

export function disposeHiddenRefreshContent(content: ComponentContent<Object> | undefined): void {
  if (content === undefined) {
    return;
  }
  try {
    if (!content.isDisposed()) {
      content.dispose();
    }
  } catch (_e) {
  }
}

/**
 * 轻量化下拉状态桥接控制器：
 * - 将 Refresh 高频 onOffsetChange / onStateChange 事件直接路由至叶子组件 FloatingRefreshTopSpacer，
 *   避免在 HomeFeedCanvas / DynamicTabPage / MineTabPage / ListenTabPage 等大型宿主引入高频 @State 重渲染；
 * - 同步缓存最新偏移与状态，支持叶子组件延后挂载或冻结唤醒时即时回放。
 */
export class FloatingRefreshController {
  private offsetVp: number = 0;
  private status: number = PULL_REFRESH_STATUS_INACTIVE;
  private onOffsetCb: ((offsetVp: number) => void) | undefined = undefined;
  private onStatusCb: ((status: number) => void) | undefined = undefined;

  attach(onOffset: (offsetVp: number) => void, onStatus: (status: number) => void): void {
    this.onOffsetCb = onOffset;
    this.onStatusCb = onStatus;
    onStatus(this.status);
    onOffset(this.offsetVp);
  }

  detach(): void {
    this.onOffsetCb = undefined;
    this.onStatusCb = undefined;
  }

  notifyOffset(rawOffsetVp: number, triggerOffsetVp: number = PULL_REFRESH_TRIGGER_OFFSET_VP): void {
    const next: number = normalizePullRefreshOffsetVp(rawOffsetVp);
    if (!shouldDispatchPullRefreshOffset(this.offsetVp, next, triggerOffsetVp)) {
      return;
    }
    this.offsetVp = next;
    if (this.onOffsetCb !== undefined) {
      this.onOffsetCb(next);
    }
  }

  notifyState(nextStatus: number): void {
    if (this.status === nextStatus) {
      return;
    }
    this.status = nextStatus;
    if (nextStatus === PULL_REFRESH_STATUS_INACTIVE && this.offsetVp > 0) {
      this.offsetVp = 0;
      if (this.onOffsetCb !== undefined) {
        this.onOffsetCb(0);
      }
    }
    if (this.onStatusCb !== undefined) {
      this.onStatusCb(nextStatus);
    }
  }

  reset(): void {
    this.status = PULL_REFRESH_STATUS_INACTIVE;
    this.offsetVp = 0;
    if (this.onStatusCb !== undefined) {
      this.onStatusCb(this.status);
    }
    if (this.onOffsetCb !== undefined) {
      this.onOffsetCb(0);
    }
  }
}

/**
 * 悬浮顶栏通用顶部留白 + 紧跟卡片下拉刷新圆圈组件：
 * - 直接替代 Scroll 内首行的 Blank().height(FloatingBarSpec.contentTopPad(...))；
 * - 静止态与普通上滑浏览时高度严格等于 topPadVp 且不挂载内部圆圈节点，完整保留卡片穿透顶栏玻璃折射；
 * - 下拉/刷新态下，圆圈位于留白区底端（紧贴下方首行卡片上方），随 Scroll 与卡片 1:1 物理同步下移，
 *   彻底解决默认 Refresh 圆圈高挂在状态栏/顶栏胶囊背后且远离卡片的问题；
 * - 直接订阅 StorageKeys.THEME_PALETTE，确保浅/深/纯黑与主题色实时同步零滞留。
 */
@Component
export struct FloatingRefreshTopSpacer {
  @Prop topPadVp: number = 96;
  @Prop refreshing: boolean = false;
  @Prop triggerOffsetVp: number = PULL_REFRESH_TRIGGER_OFFSET_VP;
  @Prop indicatorId: string = '';
  controller: FloatingRefreshController = new FloatingRefreshController();

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @State private pullOffsetVp: number = 0;
  @State private refreshStatus: number = PULL_REFRESH_STATUS_INACTIVE;

  aboutToAppear(): void {
    this.controller.attach(
      (offsetVp: number) => {
        this.pullOffsetVp = offsetVp;
      },
      (status: number) => {
        this.refreshStatus = status;
      }
    );
  }

  aboutToDisappear(): void {
    this.controller.detach();
  }

  private visualState(): PullRefreshVisualState {
    return resolvePullRefreshVisualState(
      this.pullOffsetVp,
      this.refreshStatus,
      this.refreshing,
      this.triggerOffsetVp
    );
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.visualState().mounted) {
        Row() {
          LoadingProgress()
            .width(PULL_REFRESH_INDICATOR_SIZE_VP)
            .height(PULL_REFRESH_INDICATOR_SIZE_VP)
            .color(this.pal.accent)
        }
        .id(this.indicatorId !== '' ? this.indicatorId : 'floating_pull_refresh_indicator')
        .width('100%')
        .height(PULL_REFRESH_INDICATOR_BOX_HEIGHT_VP)
        .margin({ bottom: PULL_REFRESH_INDICATOR_BOTTOM_PAD_VP })
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .opacity(this.visualState().opacity)
        .scale({ x: this.visualState().scale, y: this.visualState().scale })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height(Math.max(0, this.topPadVp))
    .clip(false)
    .hitTestBehavior(HitTestMode.None)
  }
}
