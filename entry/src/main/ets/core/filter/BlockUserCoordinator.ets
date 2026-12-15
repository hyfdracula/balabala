import { AppCtx } from '../../common/AppCtx';
import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import {
  AccountBlacklistActionResult,
  AccountBlockSyncMode,
  AccountSyncFallbackOutcome,
  canModifyAccountBlacklist,
  normalizeAccountBlockSyncMode,
  resolveRemoteBlockSyncOutcome,
  resolveRemoteUnblockOutcome
} from '../api/AccountBlacklistHelper';
import { BiliUserApi } from '../api/BiliUserApi';
import { BiliHttp } from '../net/BiliHttp';
import { PrefsStore } from '../storage/PrefsStore';

export interface RequestBlockUserOpts {
  mid: number;
  uname: string;
  reSrc?: number;
  /** 是否强制弹出二次确认选择框（常规评论点拉黑时传 true 防误触并直达账号同步） */
  forceAsk?: boolean;
  localSuccessToast?: string;
  onLocalApplied?: () => void;
  onAccountSynced?: (accountBlocked: boolean, res: AccountBlacklistActionResult) => void;
}

/**
 * 全站统一单用户拉黑与 B 站账号黑名单同步调度器：
 * - 默认遵循 `accountBlockSyncMode === 'local_only'`，保留既有 1 步本地屏蔽习惯不打扰老用户；
 * - 当开启「拉黑时询问同步」或由显式拉黑入口触发（`forceAsk=true`）时，弹出三按钮二次确认：
 *   「取消」/「仅本地屏蔽」/「同步到 B 站账号」；
 * - 远端同步一律明示副作用（全端生效、自动取关并移粉、受 B 站黑名单上限限制），失败严格回退远端态并保留本地屏蔽；
 * - 移出 B 站账号黑名单时若存在本地屏蔽，支持选择「仅移出 B 站」或「同时解除本地与 B 站」。
 */
export class BlockUserCoordinator {
  private static displayLabel(mid: number, uname: string): string {
    const clean: string = uname.trim();
    return clean !== '' ? clean : ('UID ' + String(mid));
  }

  private static applyLocalOnly(opts: RequestBlockUserOpts): void {
    PrefsStore.addLocalBlockedUp(opts.mid, opts.uname);
    if (opts.onLocalApplied !== undefined) {
      opts.onLocalApplied();
    }
    const label: string = BlockUserCoordinator.displayLabel(opts.mid, opts.uname);
    Toast.ok(opts.localSuccessToast !== undefined && opts.localSuccessToast !== ''
      ? opts.localSuccessToast
      : ('已加入本地无限黑名单：「' + label + '」'));
  }

  private static executeSyncToAccount(opts: RequestBlockUserOpts, applyLocalFirst: boolean): void {
    if (applyLocalFirst) {
      PrefsStore.addLocalBlockedUp(opts.mid, opts.uname);
      if (opts.onLocalApplied !== undefined) {
        opts.onLocalApplied();
      }
    }
    const reSrc: number = opts.reSrc !== undefined && opts.reSrc > 0 ? opts.reSrc : 11;
    void BiliUserApi.modifyAccountBlacklist(opts.mid, true, opts.uname, reSrc).then((res: AccountBlacklistActionResult) => {
      if (res.ok && !applyLocalFirst) {
        PrefsStore.addLocalBlockedUp(opts.mid, opts.uname);
        if (opts.onLocalApplied !== undefined) {
          opts.onLocalApplied();
        }
      }
      const outcome: AccountSyncFallbackOutcome = resolveRemoteBlockSyncOutcome(
        res,
        applyLocalFirst || res.ok || PrefsStore.isBlockedUp(opts.mid)
      );
      if (outcome.isErrorToast) {
        Haptics.warn();
        Toast.err(outcome.toastMessage);
      } else {
        Haptics.success();
        Toast.ok(outcome.toastMessage);
      }
      if (opts.onAccountSynced !== undefined) {
        opts.onAccountSynced(outcome.finalAccountBlocked, res);
      }
    });
  }

  /**
   * 统一触发单用户拉黑流程（供评论区、卡片菜单、搜索页、相关推荐等入口复用）。
   */
  static requestBlockUser(opts: RequestBlockUserOpts): void {
    const cleanMid: number = Number.isFinite(opts.mid) ? Math.floor(opts.mid) : 0;
    if (cleanMid <= 0) {
      if (opts.uname.trim() !== '') {
        BlockUserCoordinator.applyLocalOnly(opts);
      }
      return;
    }
    const selfMid: number = BiliHttp.cookieMid();
    if (selfMid > 0 && cleanMid === selfMid) {
      Toast.info('不能拉黑自己');
      return;
    }
    const syncMode: AccountBlockSyncMode = normalizeAccountBlockSyncMode(PrefsStore.settings().accountBlockSyncMode);
    const shouldAsk: boolean = opts.forceAsk === true || syncMode === 'ask';
    if (!shouldAsk) {
      BlockUserCoordinator.applyLocalOnly(opts);
      return;
    }

    const label: string = BlockUserCoordinator.displayLabel(cleanMid, opts.uname);
    const guard = canModifyAccountBlacklist(cleanMid, selfMid, BiliHttp.hasLoginCookie());
    if (!guard.allowed) {
      if (opts.forceAsk === true) {
        AppCtx.confirm(
          '屏蔽该用户',
          '确定将「' + label + '」加入本地无限黑名单？\n（当前未登录 B 站账号，仅本地生效；登录后可同步到 B 站账号黑名单）',
          '仅本地屏蔽',
          () => {
            Haptics.warn();
            BlockUserCoordinator.applyLocalOnly(opts);
          },
          true
        );
      } else {
        BlockUserCoordinator.applyLocalOnly(opts);
      }
      return;
    }

    AppCtx.choose(
      '拉黑用户',
      '请选择对「' + label + '」的拉黑方式：\n' +
        '· 仅本地屏蔽：不占 B 站黑名单限额，仅在 BalaBala 全站隐藏；\n' +
        '· 同步到 B 站账号：全端生效，会自动取消关注并移除对方粉丝关系（受 B 站黑名单人数上限限制，可随时解除）。',
      '同步到 B 站账号',
      () => {
        Haptics.warn();
        BlockUserCoordinator.executeSyncToAccount(opts, true);
      },
      '仅本地屏蔽',
      () => {
        Haptics.soft();
        BlockUserCoordinator.applyLocalOnly(opts);
      },
      true
    );
  }

  /**
   * 显式将指定用户同步加入 B 站账号黑名单（带强制二次确认与失败回退）。
   * 供 UP 主空间、关系管理页与黑白名单管理页调用。
   */
  static confirmSyncToAccountBlacklist(
    mid: number,
    uname: string,
    reSrc: number = 11,
    onDone?: (accountBlocked: boolean, res: AccountBlacklistActionResult) => void
  ): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    const selfMid: number = BiliHttp.cookieMid();
    const guard = canModifyAccountBlacklist(cleanMid, selfMid, BiliHttp.hasLoginCookie());
    if (!guard.allowed) {
      Toast.info(guard.reason);
      return;
    }
    const label: string = BlockUserCoordinator.displayLabel(cleanMid, uname);
    AppCtx.confirm(
      '同步拉黑到 B 站账号',
      '确认将「' + label + '」加入 B 站账号黑名单？\n' +
        '拉黑后将在官方客户端等全端生效，系统会自动取消关注并移除对方粉丝关系，并同步加入本地屏蔽（受 B 站黑名单上限限制，可随时在黑名单管理页解除）。',
      '确认同步拉黑',
      () => {
        Haptics.warn();
        const prevLocal: boolean = PrefsStore.isBlockedUp(cleanMid);
        void BiliUserApi.modifyAccountBlacklist(cleanMid, true, uname, reSrc).then((res: AccountBlacklistActionResult) => {
          if (res.ok) {
            PrefsStore.addLocalBlockedUp(cleanMid, uname);
          }
          const outcome: AccountSyncFallbackOutcome = resolveRemoteBlockSyncOutcome(res, res.ok || prevLocal);
          if (outcome.isErrorToast) {
            Haptics.warn();
            Toast.err(outcome.toastMessage);
          } else {
            Haptics.success();
            Toast.ok(outcome.toastMessage);
          }
          if (onDone !== undefined) {
            onDone(outcome.finalAccountBlocked, res);
          }
        });
      },
      true
    );
  }

  /**
   * 显式将指定用户移出 B 站账号黑名单（带二次确认；若本地也在黑名单中，支持选择是否同步解除本地屏蔽）。
   */
  static confirmRemoveFromAccountBlacklist(
    mid: number,
    uname: string,
    onDone?: (stillAccountBlocked: boolean, stillLocalBlocked: boolean, res: AccountBlacklistActionResult) => void
  ): void {
    const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
    const selfMid: number = BiliHttp.cookieMid();
    const guard = canModifyAccountBlacklist(cleanMid, selfMid, BiliHttp.hasLoginCookie());
    if (!guard.allowed) {
      Toast.info(guard.reason);
      return;
    }
    const label: string = BlockUserCoordinator.displayLabel(cleanMid, uname);
    const hasLocal: boolean = PrefsStore.isBlockedUp(cleanMid);

    const runUnblock = (alsoRemoveLocal: boolean): void => {
      void BiliUserApi.modifyAccountBlacklist(cleanMid, false, uname, 11).then((res: AccountBlacklistActionResult) => {
        if (res.ok && alsoRemoveLocal && hasLocal) {
          PrefsStore.removeLocalBlockedUp(cleanMid);
        }
        const outcome: AccountSyncFallbackOutcome = resolveRemoteUnblockOutcome(res, hasLocal, alsoRemoveLocal);
        if (outcome.isErrorToast) {
          Haptics.warn();
          Toast.err(outcome.toastMessage);
        } else {
          Haptics.success();
          Toast.ok(outcome.toastMessage);
        }
        if (onDone !== undefined) {
          onDone(outcome.finalAccountBlocked, outcome.finalLocalBlocked, res);
        }
      });
    };

    if (hasLocal) {
      AppCtx.choose(
        '移出 B 站账号黑名单',
        '确认将「' + label + '」移出 B 站账号黑名单？\n移出后不会自动恢复关注；该用户同时位于本地黑名单中，请选择处理方式：',
        '同时解除本地与 B 站',
        () => {
          Haptics.soft();
          runUnblock(true);
        },
        '仅移出 B 站',
        () => {
          Haptics.soft();
          runUnblock(false);
        },
        false
      );
      return;
    }

    AppCtx.confirm(
      '移出 B 站账号黑名单',
      '确认将「' + label + '」移出 B 站账号黑名单？\n移出后双方将恢复正常关系（不会自动重新关注）。',
      '确认移出',
      () => {
        Haptics.soft();
        runUnblock(false);
      },
      false
    );
  }
}
