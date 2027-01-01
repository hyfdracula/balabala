/**
 * 冷启动「灵动封面汇聚」运行期零耦合交接协调器：
 * - 在冷启动首帧桥接 HomeFeedCanvas('rcmd') 真实上屏条目与 LaunchIconSplashOverlay 悬浮飞行封面，确保第 i 张飞行封面与底层第 i 个卡片槽位严格为同一张本地 file:// 位图；
 * - 仅对命中的 2~8 张首屏目标卡片按 item.id 挂载一次性显隐回调（飞行期隐藏底层卡片封面防重影，落位瞬间同步显形并卸载覆盖层），其余全站卡片 1ns 布尔短路零开销；
 * - 任意用户触控滑动、下拉刷新、切 Tab、外链跳转或 2.4s 硬看门狗触发时立即显形全部底层封面并快收遮罩，绝不滞留。
 */
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import {
  MAX_LAUNCH_CHOREO_COVERS,
  MIN_LAUNCH_CHOREO_COVERS,
  computeLaunchCoverTargetSlots,
  LaunchCoverTargetSlot,
  trimLaunchCoverSlotsToReadyCount
} from './LaunchCoverChoreoPolicy';
import { VideoCardItem } from './Types';

export interface LaunchChoreoBoundEntry {
  id: string;
  itemIndex: number;
  coverUri: string;
  slot: LaunchCoverTargetSlot;
}

interface PendingColdStartViewport {
  winWidthVp: number;
  winHeightVp: number;
  contentBottomVp: number;
  topInsetVp: number;
  layoutMode: string;
  infoBoxStyle: string;
  coverAspectRatio: string;
  coverMarginOverrideVp: number;
  fontScale: number;
  immersiveCoverOn: boolean;
}

export class LaunchCoverChoreoCoordinator {
  private static awaitingColdStartFeed: boolean = false;
  private static sessionActive: boolean = false;
  private static pendingViewport: PendingColdStartViewport | null = null;
  private static boundEntries: LaunchChoreoBoundEntry[] = [];
  private static hiddenItemIds: Set<string> = new Set<string>();
  private static visListeners: Map<string, (hidden: boolean) => void> = new Map<string, (hidden: boolean) => void>();
  private static overlayInterruptCb: (() => void) | null = null;
  private static watchdogTimer: number = -1;

  private static clearWatchdog(): void {
    if (LaunchCoverChoreoCoordinator.watchdogTimer >= 0) {
      clearTimeout(LaunchCoverChoreoCoordinator.watchdogTimer);
      LaunchCoverChoreoCoordinator.watchdogTimer = -1;
    }
  }

  /** 在 Index.aboutToAppear 消费冷启动开屏图标时同步预备首帧封面交接窗口 */
  static armColdStartSession(
    winWidthVp: number,
    winHeightVp: number,
    topInsetVp: number,
    layoutMode: string,
    infoBoxStyle: string,
    coverAspectRatio: string,
    fontScale: number,
    immersiveCoverOn: boolean,
    coverMarginOverrideVp: number = -1
  ): void {
    LaunchCoverChoreoCoordinator.revealAllAndReset();
    LaunchCoverChoreoCoordinator.awaitingColdStartFeed = true;
    LaunchCoverChoreoCoordinator.pendingViewport = {
      winWidthVp: winWidthVp,
      winHeightVp: winHeightVp,
      contentBottomVp: winHeightVp,
      topInsetVp: topInsetVp,
      layoutMode: layoutMode,
      infoBoxStyle: infoBoxStyle,
      coverAspectRatio: coverAspectRatio,
      coverMarginOverrideVp: coverMarginOverrideVp,
      fontScale: fontScale,
      immersiveCoverOn: immersiveCoverOn
    };
    LaunchCoverChoreoCoordinator.watchdogTimer = setTimeout(() => {
      LaunchCoverChoreoCoordinator.watchdogTimer = -1;
      LaunchCoverChoreoCoordinator.revealAllAndReset();
    }, 2600);
  }

  /** 页签挂载前由主壳提供可见底边，设置页独立预览仍按完整窗口计算。 */
  static setColdStartBottomInset(insetVp: number): void {
    const vp: PendingColdStartViewport | null = LaunchCoverChoreoCoordinator.pendingViewport;
    if (vp !== null && LaunchCoverChoreoCoordinator.awaitingColdStartFeed && Number.isFinite(insetVp)) {
      vp.contentBottomVp = Math.max(0, vp.winHeightVp - Math.max(0, insetVp));
    }
  }

  static isAwaitingColdStartFeed(): boolean {
    return LaunchCoverChoreoCoordinator.awaitingColdStartFeed;
  }

  static isSessionActive(): boolean {
    return LaunchCoverChoreoCoordinator.sessionActive;
  }

  /** 由 HomeFeedCanvas('rcmd') 首帧同步绑定真实上屏推荐列表，锁定拥有本地 file:// 封面的目标槽位 */
  static bindColdStartFeed(
    items: VideoCardItem[],
    immersiveCoverOn: boolean,
    dividerAfterCount: number
  ): void {
    if (!LaunchCoverChoreoCoordinator.awaitingColdStartFeed) {
      return;
    }
    LaunchCoverChoreoCoordinator.awaitingColdStartFeed = false;
    const vp: PendingColdStartViewport | null = LaunchCoverChoreoCoordinator.pendingViewport;
    if (vp === null || items.length < MIN_LAUNCH_CHOREO_COVERS) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
      return;
    }

    const rawSlots: LaunchCoverTargetSlot[] = computeLaunchCoverTargetSlots({
      winWidthVp: vp.winWidthVp,
      winHeightVp: vp.winHeightVp,
      topInsetVp: vp.topInsetVp,
      layoutMode: vp.layoutMode,
      infoBoxStyle: vp.infoBoxStyle,
      coverAspectRatio: vp.coverAspectRatio,
      fontScale: vp.fontScale,
      hasSubBar: false,
      immersiveCoverOn: immersiveCoverOn,
      totalItemCount: items.length,
      dividerAfterCount: dividerAfterCount,
      coverMarginOverrideVp: vp.coverMarginOverrideVp
    });
    if (rawSlots.length < MIN_LAUNCH_CHOREO_COVERS) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
      return;
    }

    const resolvedUris: string[] = [];
    for (let i = 0; i < rawSlots.length; i++) {
      const idx: number = rawSlots[i].itemIndex;
      if (idx < 0 || idx >= items.length) {
        break;
      }
      const uri: string = HomeRcmdCache.resolveCover(items[idx].cover);
      if (!uri.startsWith('file://')) {
        break;
      }
      resolvedUris.push(uri);
    }

    const finalSlots: LaunchCoverTargetSlot[] = trimLaunchCoverSlotsToReadyCount(
      rawSlots, resolvedUris.length, vp.contentBottomVp
    );
    if (finalSlots.length < MIN_LAUNCH_CHOREO_COVERS) {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
      return;
    }

    const entries: LaunchChoreoBoundEntry[] = [];
    LaunchCoverChoreoCoordinator.hiddenItemIds.clear();
    for (let i = 0; i < finalSlots.length; i++) {
      const sl: LaunchCoverTargetSlot = finalSlots[i];
      const item: VideoCardItem = items[sl.itemIndex];
      entries.push({
        id: item.id,
        itemIndex: sl.itemIndex,
        coverUri: resolvedUris[i],
        slot: sl
      });
      if (item.id !== '') {
        LaunchCoverChoreoCoordinator.hiddenItemIds.add(item.id);
      }
    }
    LaunchCoverChoreoCoordinator.boundEntries = entries;
    LaunchCoverChoreoCoordinator.sessionActive = true;
  }

  static getColdStartEntries(): LaunchChoreoBoundEntry[] {
    return LaunchCoverChoreoCoordinator.boundEntries.slice();
  }

  /** 为设置页「预览效果」构造纯覆盖层演示条目（不隐藏底层任何页面节点） */
  static buildPreviewEntries(
    winWidthVp: number,
    winHeightVp: number,
    topInsetVp: number,
    layoutMode: string,
    infoBoxStyle: string,
    coverAspectRatio: string,
    fontScale: number,
    immersiveCoverOn: boolean,
    coverMarginOverrideVp: number = -1
  ): LaunchChoreoBoundEntry[] {
    const uris: string[] = HomeRcmdCache.peekCachedCoverUris(MAX_LAUNCH_CHOREO_COVERS + 2);
    if (uris.length < MIN_LAUNCH_CHOREO_COVERS) {
      return [];
    }
    // 预览态按虚拟足量列表结算目标布局槽位，再按实际可用本地封面张数对齐整行裁剪
    const virtualTotal: number = Math.max(24, uris.length + 5);
    const rawSlots: LaunchCoverTargetSlot[] = computeLaunchCoverTargetSlots({
      winWidthVp: winWidthVp,
      winHeightVp: winHeightVp,
      topInsetVp: topInsetVp,
      layoutMode: layoutMode,
      infoBoxStyle: infoBoxStyle,
      coverAspectRatio: coverAspectRatio,
      fontScale: fontScale,
      hasSubBar: false,
      immersiveCoverOn: immersiveCoverOn,
      totalItemCount: virtualTotal,
      dividerAfterCount: 0,
      coverMarginOverrideVp: coverMarginOverrideVp
    });
    const finalSlots: LaunchCoverTargetSlot[] = trimLaunchCoverSlotsToReadyCount(rawSlots, uris.length);
    if (finalSlots.length < MIN_LAUNCH_CHOREO_COVERS) {
      return [];
    }
    const out: LaunchChoreoBoundEntry[] = [];
    for (let i = 0; i < finalSlots.length; i++) {
      out.push({
        id: 'preview_choreo_' + String(i),
        itemIndex: finalSlots[i].itemIndex,
        coverUri: uris[i],
        slot: finalSlots[i]
      });
    }
    return out;
  }

  static hasHiddenTargets(): boolean {
    return LaunchCoverChoreoCoordinator.hiddenItemIds.size > 0;
  }

  static isItemCoverHidden(itemId: string): boolean {
    return LaunchCoverChoreoCoordinator.hiddenItemIds.size > 0 &&
      itemId !== '' &&
      LaunchCoverChoreoCoordinator.hiddenItemIds.has(itemId);
  }

  static registerCoverVisListener(itemId: string, cb: (hidden: boolean) => void): boolean {
    if (!LaunchCoverChoreoCoordinator.isItemCoverHidden(itemId)) {
      return false;
    }
    LaunchCoverChoreoCoordinator.visListeners.set(itemId, cb);
    return true;
  }

  static unregisterCoverVisListener(itemId: string, cb: (hidden: boolean) => void): void {
    if (LaunchCoverChoreoCoordinator.visListeners.size === 0 || itemId === '') {
      return;
    }
    const cur: ((hidden: boolean) => void) | undefined = LaunchCoverChoreoCoordinator.visListeners.get(itemId);
    if (cur === cb) {
      LaunchCoverChoreoCoordinator.visListeners.delete(itemId);
    }
  }

  static bindOverlayInterruptListener(cb: (() => void) | null): void {
    LaunchCoverChoreoCoordinator.overlayInterruptCb = cb;
  }

  /** 仅显形底层真实卡片封面（用于 Stage 4 落位交接帧：先显形底层封面，下一帧再卸载顶层覆盖层实现零闪跳） */
  static revealUnderlyingCovers(): void {
    if (LaunchCoverChoreoCoordinator.hiddenItemIds.size === 0 &&
      LaunchCoverChoreoCoordinator.visListeners.size === 0) {
      return;
    }
    LaunchCoverChoreoCoordinator.hiddenItemIds.clear();
    if (LaunchCoverChoreoCoordinator.visListeners.size > 0) {
      const cbs: Array<(hidden: boolean) => void> = [];
      LaunchCoverChoreoCoordinator.visListeners.forEach((fn: (hidden: boolean) => void) => {
        cbs.push(fn);
      });
      LaunchCoverChoreoCoordinator.visListeners.clear();
      for (let i = 0; i < cbs.length; i++) {
        try {
          cbs[i](false);
        } catch (_e) {
        }
      }
    }
  }

  /** 用户在开屏飞行途中主动滑动列表/下拉刷新/切频道/点击卡片时立即交接显形并通知覆盖层快收 */
  static notifyUserInteracted(): void {
    if (!LaunchCoverChoreoCoordinator.sessionActive &&
      !LaunchCoverChoreoCoordinator.awaitingColdStartFeed &&
      LaunchCoverChoreoCoordinator.hiddenItemIds.size === 0) {
      return;
    }
    LaunchCoverChoreoCoordinator.awaitingColdStartFeed = false;
    LaunchCoverChoreoCoordinator.sessionActive = false;
    LaunchCoverChoreoCoordinator.revealUnderlyingCovers();
    const interrupt: (() => void) | null = LaunchCoverChoreoCoordinator.overlayInterruptCb;
    if (interrupt !== null) {
      try {
        interrupt();
      } catch (_e) {
      }
    }
  }

  /** 彻底结束本次冷启动转场会话并确保全部底层封面恢复可见 */
  static revealAllAndReset(): void {
    LaunchCoverChoreoCoordinator.clearWatchdog();
    LaunchCoverChoreoCoordinator.awaitingColdStartFeed = false;
    LaunchCoverChoreoCoordinator.sessionActive = false;
    LaunchCoverChoreoCoordinator.pendingViewport = null;
    LaunchCoverChoreoCoordinator.boundEntries = [];
    LaunchCoverChoreoCoordinator.revealUnderlyingCovers();
  }
}
