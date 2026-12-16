import {
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DOCK_DYNAMIC_BADGE_OFF,
  DynamicUnreadSnapshot,
  DynamicUnreadStateTracker,
  DynamicUpdateParseResult,
  normalizeDockDynamicBadgeMode,
  shouldPollDynamicUnread
} from '../../common/DynamicUnreadPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { BiliDynamicApi } from '../../core/api/BiliDynamicApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 导航栏动态新动态未读角标运行期协调器（单一事实源，零播放器重依赖）：
 * - 默认关闭（'off'）时绝不发起网络探测，完全保持原版清爽导航栏与零冷启动开销；
 * - 用户在设置中开启「数字角标」或「精简红点」后，汇总冷启动、回前台、周期轮询、账号切换与动态页首屏刷新信号；
 * - 通过 `DynamicUnreadStateTracker` 隔离多账号基线、实施 60s 节流与 20s 消红防回弹保护，杜绝未读数抖动与串号。
 */
export class DynamicUnreadCoordinator {
  private static readonly tracker: DynamicUnreadStateTracker = new DynamicUnreadStateTracker();
  private static inFlight: boolean = false;
  private static reqSeq: number = 0;

  private static syncAccountScope(): string {
    try {
      if (!BiliHttp.hasLoginCookie()) {
        DynamicUnreadCoordinator.tracker.syncAccount('guest', '');
        return 'guest';
      }
      const authTag: string = BiliHttp.authIdentityTag();
      const persisted: string = PrefsStore.isInitialized()
        ? PrefsStore.loadDynamicUnreadBaseline(authTag)
        : '';
      DynamicUnreadCoordinator.tracker.syncAccount(authTag, persisted);
      return authTag;
    } catch (_e) {
      return 'guest';
    }
  }

  private static syncAppStorage(): void {
    try {
      const snap: DynamicUnreadSnapshot = DynamicUnreadCoordinator.tracker.getSnapshot();
      const curCount: number | undefined = AppStorage.get<number>(StorageKeys.DYN_UNREAD_COUNT);
      if (curCount !== snap.unreadCount) {
        AppStorage.setOrCreate(StorageKeys.DYN_UNREAD_COUNT, snap.unreadCount);
      }
      const curDot: boolean | undefined = AppStorage.get<boolean>(StorageKeys.DYN_UNREAD_DOT);
      if (curDot !== snap.hasRedDot) {
        AppStorage.setOrCreate(StorageKeys.DYN_UNREAD_DOT, snap.hasRedDot);
      }
    } catch (_e) {
    }
  }

  private static isDynamicTabActiveNow(): boolean {
    return (AppStorage.get<number>(StorageKeys.SHELL_TAB) ?? 0) === 1;
  }

  private static activeBadgeMode(): string {
    try {
      const raw: string | undefined = AppStorage.get<string>(StorageKeys.DOCK_DYNAMIC_BADGE_MODE);
      if (raw !== undefined && raw !== '') {
        return normalizeDockDynamicBadgeMode(raw);
      }
      return PrefsStore.isInitialized()
        ? normalizeDockDynamicBadgeMode(PrefsStore.settings().dockDynamicBadgeMode)
        : DOCK_DYNAMIC_BADGE_DEFAULT;
    } catch (_e) {
      return DOCK_DYNAMIC_BADGE_DEFAULT;
    }
  }

  /**
   * 轻量刷新关注动态未读数（受默认关闭开关、60s 节流、账号登录态、前后台与动态页活跃态共同门控）。
   */
  static async refreshIfNeeded(_reason: string, force: boolean = false): Promise<void> {
    if (!PrefsStore.isPrivacyAccepted()) {
      return;
    }
    const mode: string = DynamicUnreadCoordinator.activeBadgeMode();
    if (mode === DOCK_DYNAMIC_BADGE_OFF) {
      DynamicUnreadCoordinator.tracker.clearDisplayedOnly();
      DynamicUnreadCoordinator.syncAppStorage();
      return;
    }
    const authTag: string = DynamicUnreadCoordinator.syncAccountScope();
    const loggedIn: boolean = BiliHttp.hasLoginCookie() && authTag !== 'guest';
    if (!loggedIn) {
      DynamicUnreadCoordinator.tracker.clearDisplayedOnly();
      DynamicUnreadCoordinator.syncAppStorage();
      return;
    }
    const nowMs: number = Date.now();
    const allowed: boolean = shouldPollDynamicUnread({
      loggedIn: loggedIn,
      mode: mode,
      isDynamicTabActive: DynamicUnreadCoordinator.isDynamicTabActiveNow(),
      inFlight: DynamicUnreadCoordinator.inFlight,
      appInBackground: AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true,
      playerRouteActive: AppStorage.get<boolean>(StorageKeys.PLAYER_ROUTE_ACTIVE) === true,
      nowMs: nowMs,
      lastAttemptAt: DynamicUnreadCoordinator.tracker.getLastAttemptAt(),
      clearGuardUntil: DynamicUnreadCoordinator.tracker.getClearGuardUntil(),
      force: force
    });
    if (!allowed) {
      return;
    }

    DynamicUnreadCoordinator.inFlight = true;
    DynamicUnreadCoordinator.tracker.markAttempt(nowMs);
    const mySeq: number = ++DynamicUnreadCoordinator.reqSeq;
    const savedBase: string = DynamicUnreadCoordinator.tracker.getSavedBaseline();

    try {
      const result: DynamicUpdateParseResult = await BiliDynamicApi.fetchDynamicUpdateCount(savedBase);
      if (mySeq !== DynamicUnreadCoordinator.reqSeq) {
        return;
      }
      if (!BiliHttp.hasLoginCookie() || BiliHttp.authIdentityTag() !== authTag) {
        DynamicUnreadCoordinator.syncAccountScope();
        DynamicUnreadCoordinator.syncAppStorage();
        return;
      }
      if (DynamicUnreadCoordinator.activeBadgeMode() === DOCK_DYNAMIC_BADGE_OFF) {
        DynamicUnreadCoordinator.tracker.clearDisplayedOnly();
        DynamicUnreadCoordinator.syncAppStorage();
        return;
      }
      DynamicUnreadCoordinator.tracker.applyPollResult(
        authTag,
        result,
        DynamicUnreadCoordinator.isDynamicTabActiveNow(),
        Date.now()
      );
      DynamicUnreadCoordinator.syncAppStorage();
    } catch (_e) {
    } finally {
      if (mySeq === DynamicUnreadCoordinator.reqSeq) {
        DynamicUnreadCoordinator.inFlight = false;
      }
    }
  }

  /** 进入动态页时立即清零角标、挂起一次性自动刷新信号并推进已知基线 */
  static onEnterDynamicTab(): void {
    try {
      const authTag: string = DynamicUnreadCoordinator.syncAccountScope();
      const nextBase: string = DynamicUnreadCoordinator.tracker.onEnterDynamicTab(Date.now());
      if (nextBase !== '' && authTag !== 'guest' && PrefsStore.isInitialized()) {
        PrefsStore.saveDynamicUnreadBaseline(authTag, nextBase);
      }
      DynamicUnreadCoordinator.syncAppStorage();
    } catch (_e) {
    }
  }

  /** 由 DynamicTabPage 消费一次：若因有新动态角标切入动态页且位于顶部，触发静默刷新呈现最新动态 */
  static consumePendingAutoRefresh(): boolean {
    try {
      return DynamicUnreadCoordinator.tracker.consumePendingAutoRefresh();
    } catch (_e) {
      return false;
    }
  }

  /** 动态页「全部关注」首屏加载/刷新成功后持久化最新基线并确保角标归零 */
  static recordFeedTopBaseline(rawBaseline: string): void {
    try {
      const authTag: string = DynamicUnreadCoordinator.syncAccountScope();
      if (authTag === 'guest') {
        return;
      }
      const nextBase: string = DynamicUnreadCoordinator.tracker.recordFeedTopBaseline(authTag, rawBaseline, Date.now());
      if (nextBase !== '' && PrefsStore.isInitialized()) {
        PrefsStore.saveDynamicUnreadBaseline(authTag, nextBase);
      }
      DynamicUnreadCoordinator.syncAppStorage();
    } catch (_e) {
    }
  }

  /** 设置页切换角标模式时即时生效：关闭即清空并停止拉取，开启即刻检测一次 */
  static onBadgeModeChanged(rawMode: string): void {
    try {
      const mode: string = normalizeDockDynamicBadgeMode(rawMode);
      if (mode === DOCK_DYNAMIC_BADGE_OFF) {
        DynamicUnreadCoordinator.reqSeq += 1;
        DynamicUnreadCoordinator.inFlight = false;
        DynamicUnreadCoordinator.tracker.clearDisplayedOnly();
        DynamicUnreadCoordinator.syncAppStorage();
        return;
      }
      if (!DynamicUnreadCoordinator.isDynamicTabActiveNow()) {
        void DynamicUnreadCoordinator.refreshIfNeeded('mode_enabled', true);
      }
    } catch (_e) {
    }
  }

  /** 登录、退出或切换多账号时重置未读态并切换基线作用域 */
  static onAuthChanged(): void {
    try {
      DynamicUnreadCoordinator.reqSeq += 1;
      DynamicUnreadCoordinator.inFlight = false;
      if (!BiliHttp.hasLoginCookie()) {
        DynamicUnreadCoordinator.tracker.resetAll();
        DynamicUnreadCoordinator.syncAppStorage();
        return;
      }
      DynamicUnreadCoordinator.syncAccountScope();
      DynamicUnreadCoordinator.tracker.clearDisplayedOnly();
      DynamicUnreadCoordinator.syncAppStorage();
      if (
        DynamicUnreadCoordinator.activeBadgeMode() !== DOCK_DYNAMIC_BADGE_OFF &&
        !DynamicUnreadCoordinator.isDynamicTabActiveNow()
      ) {
        void DynamicUnreadCoordinator.refreshIfNeeded('auth_changed', true);
      }
    } catch (_e) {
    }
  }
}
