import { CommentItem } from '../../common/Types';

/**
 * 评论区楼中楼（含「查看对话」）跨路由往返滚动位置快照与恢复纯逻辑模块（零 HarmonyOS SDK 依赖，可单测）：
 * - 当用户在楼中楼/查看对话内点击头像、昵称或跳转链接进入个人空间/其他页面时，宿主须先收起 `bindSheet`
 *   避免半模态浮层覆盖新入栈页面；返回后重新挂载 `bindSheet` 会新建 `List` 实例并默认回顶；
 * - 本模块以「语义锚点（首条可见回复 rpid）+ 列表下标兜底 + 项内相对顶部偏移（itemTopY）」三层信息捕获与结算恢复目标，
 *   兼顾 `List({ initialIndex })` 首帧直达防闪顶、项内像素级精确对齐（`scrollBy`）、以及返场期间黑名单移除/删评/横竖屏或折叠屏宽度变化时的鲁棒回锚；
 * - 零 SDK 耦合设计，便于播放页（`PlayerPage` + `PlayerSubReplySheet`）及动态/专栏/消息/Story 等兄弟楼中楼入口统一复用。
 */

export type SubReplyScrollAnchorKind = 'leading' | 'reply' | 'footer';

export interface SubReplyScrollSnapshot {
  /** 所属根评论 rpid，用于校验恢复时仍处于同一楼层 */
  rootRpid: string;
  /** 「查看对话」链 ID；主楼中楼列表固定为空字符串 '' */
  dialogId: string;
  /** 首条可见项类型：前导项（楼主原评/查看更早/所属楼层条）、回复项或底部页脚 */
  anchorKind: SubReplyScrollAnchorKind;
  /** 当 anchorKind === 'reply' 时记录首条可见回复 rpid，用于跨列表变更精准回锚 */
  anchorRpid: string;
  /** 捕获时 List 首条可见项下标（作为原回复被删/被拉黑时的降级兜底） */
  listIndex: number;
  /** 捕获时是否成功取得该项相对 List 容器的顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 捕获时该项相对 List 容器的顶部 Y 坐标（vp） */
  itemTopY: number;
  /** 捕获时 Scroller.currentOffset().yOffset（vp），仅作 index === 0 且无 itemTopY 时的兜底 */
  yOffset: number;
}

export interface SubReplyScrollRestoreTarget {
  /** 是否需要执行滚动恢复（原位置已在顶部 0 处或快照不匹配时返回 false） */
  shouldRestore: boolean;
  /** 供 List({ initialIndex }) 与 scrollToIndex 使用的安全目标下标 */
  targetIndex: number;
  /** 是否精准命中原锚点（若原回复已移除而降级到兜底下标，则不复用旧项的 itemTopY 微调） */
  exactAnchorMatch: boolean;
  /** 是否携带可复用的原项顶部 Y 坐标 */
  hasItemTopY: boolean;
  /** 原项捕获时的相对顶部 Y 坐标（vp） */
  itemTopY: number;
  /** 当无法取得 itemTopY 且目标为 0 号项时的兜底总偏移（vp） */
  fallbackYOffset: number;
}

export interface SubReplyScrollState {
  /** 主楼中楼列表当前实时可见首项索引（由 List.onScrollIndex 持续刷新，零 @State 重绘开销） */
  liveMainStart: number;
  /** 「查看对话」列表当前实时可见首项索引 */
  liveDialogStart: number;
  /** 进入「查看对话」前暂存的主楼中楼位置（从对话内跳转个人空间并返场时晋升为 pendingMainRestore） */
  savedMainBeforeDialog: SubReplyScrollSnapshot | null;
  /** 待恢复的主楼中楼滚动快照 */
  pendingMainRestore: SubReplyScrollSnapshot | null;
  /** 待恢复的「查看对话」滚动快照 */
  pendingDialogRestore: SubReplyScrollSnapshot | null;
}

export const SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP: number = 1;
export const SUB_REPLY_SCROLL_MIN_CLAMP_SPAN_VP: number = 200;

/** 创建一份初始的楼中楼滚动状态容器（非响应式普通对象，挂载在宿主组件上零重绘成本）。 */
export function createSubReplyScrollState(): SubReplyScrollState {
  return {
    liveMainStart: 0,
    liveDialogStart: 0,
    savedMainBeforeDialog: null,
    pendingMainRestore: null,
    pendingDialogRestore: null
  };
}

/** 清空全部实时游标与待恢复快照（关闭楼中楼、切换视频、打开新楼层或切换排序时调用）。 */
export function resetSubReplyScrollState(state: SubReplyScrollState): void {
  state.liveMainStart = 0;
  state.liveDialogStart = 0;
  state.savedMainBeforeDialog = null;
  state.pendingMainRestore = null;
  state.pendingDialogRestore = null;
}

/** 仅清空待恢复快照（不打断当前仍打开列表的实时游标，供取消返场重开时调用）。 */
export function clearPendingSubReplyScrollRestore(state: SubReplyScrollState): void {
  state.pendingMainRestore = null;
  state.pendingDialogRestore = null;
}

/**
 * 退出「查看对话」子视图时清理对话态滚动游标与快照：
 * 刻意保留 `pendingMainRestore`，确保用户在「查看对话」内进个人空间返场后再退回楼中楼列表时，
 * 底层刚从 `Visibility.None` 恢复可见的主楼中楼列表仍能精准恢复到打开对话前的浏览位置。
 */
export function clearSubReplyDialogScrollState(state: SubReplyScrollState): void {
  state.liveDialogStart = 0;
  state.savedMainBeforeDialog = null;
  state.pendingDialogRestore = null;
}

/** 计算主楼中楼列表位于回复 `ForEach` 之前的前导 `ListItem` 数量（楼主原评块 + 查看更早横条）。 */
export function computeSubReplyLeadingItemCount(showRootBlock: boolean, showLoadPrevBar: boolean): number {
  return (showRootBlock ? 1 : 0) + (showLoadPrevBar ? 1 : 0);
}

/**
 * 在收起楼中楼/进入查看对话前捕获当前列表的语义+几何滚动快照：
 * - 位于列表最顶部（`firstVisibleIndex === 0` 且无明显向下偏移）时返回 `null`，避免无意义滚动介入；
 * - 若首条可见项属于具体某条回复，记录其 `rpid` 以便返场时跨删评/拉黑/换行重排精准回锚。
 */
export function captureSubReplyScrollSnapshot(
  rootRpid: string,
  dialogId: string,
  items: CommentItem[],
  leadingCount: number,
  firstVisibleIndex: number,
  hasItemTopY: boolean,
  itemTopY: number,
  yOffset: number
): SubReplyScrollSnapshot | null {
  const cleanRoot: string = rootRpid.trim();
  if (cleanRoot === '') {
    return null;
  }
  const safeLeading: number = Number.isFinite(leadingCount) && leadingCount > 0 ? Math.floor(leadingCount) : 0;
  const safeStart: number = Number.isFinite(firstVisibleIndex) && firstVisibleIndex > 0 ? Math.floor(firstVisibleIndex) : 0;
  const safeYOffset: number = Number.isFinite(yOffset) && yOffset > 0 ? yOffset : 0;
  const validTopY: boolean = hasItemTopY && Number.isFinite(itemTopY);
  const safeTopY: number = validTopY ? itemTopY : 0;

  if (safeStart === 0 && safeYOffset <= SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP &&
    (!validTopY || safeTopY >= -SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP)) {
    return null;
  }

  let anchorKind: SubReplyScrollAnchorKind;
  let anchorRpid: string = '';
  if (safeStart < safeLeading) {
    anchorKind = 'leading';
  } else if (safeStart < safeLeading + items.length) {
    const replyIdx: number = safeStart - safeLeading;
    anchorKind = 'reply';
    anchorRpid = items[replyIdx].rpid;
  } else {
    anchorKind = 'footer';
  }

  return {
    rootRpid: cleanRoot,
    dialogId: dialogId.trim(),
    anchorKind: anchorKind,
    anchorRpid: anchorRpid,
    listIndex: safeStart,
    hasItemTopY: validTopY,
    itemTopY: safeTopY,
    yOffset: safeYOffset
  };
}

/**
 * 结算重新挂载后的楼中楼 `List` 恢复目标：
 * - 校验 `rootRpid` 与 `dialogId` 严格一致，杜绝跨楼层/跨对话串台；
 * - 优先按 `anchorRpid` 在当前最新列表中重定位下标（自动适配返场期间的拉黑移除、删评及 `showRoot`/`hasPrev` 增减）；
 * - 若原回复已不存在，则降级钳制到安全有效下标且关闭 `exactAnchorMatch`（不复用旧项的 `itemTopY` 偏移）。
 */
export function resolveSubReplyScrollRestoreTarget(
  snapshot: SubReplyScrollSnapshot | null,
  currentRootRpid: string,
  currentDialogId: string,
  items: CommentItem[],
  leadingCount: number,
  hasFooter: boolean = true
): SubReplyScrollRestoreTarget {
  const emptyTarget: SubReplyScrollRestoreTarget = {
    shouldRestore: false,
    targetIndex: 0,
    exactAnchorMatch: false,
    hasItemTopY: false,
    itemTopY: 0,
    fallbackYOffset: 0
  };
  if (snapshot === null) {
    return emptyTarget;
  }
  const cleanRoot: string = currentRootRpid.trim();
  const cleanDialog: string = currentDialogId.trim();
  if (cleanRoot === '' || snapshot.rootRpid !== cleanRoot || snapshot.dialogId !== cleanDialog) {
    return emptyTarget;
  }
  const safeLeading: number = Number.isFinite(leadingCount) && leadingCount > 0 ? Math.floor(leadingCount) : 0;
  const totalListItems: number = safeLeading + items.length + (hasFooter ? 1 : 0);
  if (totalListItems <= 0) {
    return emptyTarget;
  }

  let targetIndex: number = 0;
  let exactAnchorMatch: boolean = false;
  if (snapshot.anchorKind === 'reply' && snapshot.anchorRpid !== '') {
    let foundIdx: number = -1;
    for (let i = 0; i < items.length; i++) {
      if (items[i].rpid === snapshot.anchorRpid) {
        foundIdx = i;
        break;
      }
    }
    if (foundIdx >= 0) {
      targetIndex = safeLeading + foundIdx;
      exactAnchorMatch = true;
    } else {
      targetIndex = Math.max(0, Math.min(totalListItems - 1, snapshot.listIndex));
      exactAnchorMatch = false;
    }
  } else if (snapshot.anchorKind === 'leading') {
    if (snapshot.listIndex >= 0 && snapshot.listIndex < safeLeading) {
      targetIndex = snapshot.listIndex;
      exactAnchorMatch = true;
    } else {
      targetIndex = Math.max(0, Math.min(totalListItems - 1, safeLeading));
      exactAnchorMatch = false;
    }
  } else {
    targetIndex = Math.max(0, totalListItems - 1);
    exactAnchorMatch = false;
  }

  const hasSubItemShift: boolean = exactAnchorMatch && (
    (snapshot.hasItemTopY && snapshot.itemTopY < -SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP) ||
    snapshot.yOffset > SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP
  );
  const shouldRestore: boolean = targetIndex > 0 || hasSubItemShift;
  if (!shouldRestore) {
    return emptyTarget;
  }

  return {
    shouldRestore: true,
    targetIndex: targetIndex,
    exactAnchorMatch: exactAnchorMatch,
    hasItemTopY: exactAnchorMatch && snapshot.hasItemTopY,
    itemTopY: snapshot.itemTopY,
    fallbackYOffset: exactAnchorMatch ? snapshot.yOffset : 0
  };
}

/**
 * 计算 `List({ initialIndex })` 首帧对齐后的项内像素级微调位移 `dy`（供 `Scroller.scrollBy(0, dy)` 消费）：
 * - 由于捕获与恢复均基于同一 `List` 容器坐标系的 `getItemRect(index).y`，容器 `padding.top` 在差值
 *   `currentItemTopY - savedItemTopY` 中自动消去，天然免疫 padding 坐标原点差异；
 * - 正值代表内容继续向上滚（恢复被卷出视口顶部的上半截），负值代表内容向下回吐；
 * - 误差小于 1vp 归零防微抖，并按项高/视口高度合理钳制，防止横竖屏或折叠屏宽度骤变导致越界过冲。
 */
export function computeSubReplyScrollRefineDeltaVp(
  currentItemTopY: number,
  savedItemTopY: number,
  itemHeightVp: number,
  viewportHeightVp: number
): number {
  if (!Number.isFinite(currentItemTopY) || !Number.isFinite(savedItemTopY)) {
    return 0;
  }
  const rawDelta: number = currentItemTopY - savedItemTopY;
  if (Math.abs(rawDelta) < SUB_REPLY_SCROLL_MIN_EFFECTIVE_VP) {
    return 0;
  }
  const safeItemH: number = Number.isFinite(itemHeightVp) && itemHeightVp > 0 ? itemHeightVp : 0;
  const safeViewH: number = Number.isFinite(viewportHeightVp) && viewportHeightVp > 0 ? viewportHeightVp : 0;
  const maxDown: number = Math.max(SUB_REPLY_SCROLL_MIN_CLAMP_SPAN_VP, safeItemH, safeViewH);
  const maxUp: number = Math.max(SUB_REPLY_SCROLL_MIN_CLAMP_SPAN_VP, safeViewH);
  if (rawDelta > maxDown) {
    return maxDown;
  }
  if (rawDelta < -maxUp) {
    return -maxUp;
  }
  return rawDelta;
}
