import { Format } from '../../common/Format';
import { SegmentOption } from '../../common/SlidingSegment';

/**
 * 播放页 `@Watch` 联动规则纯函数集合：
 * `@Watch` 只负责“某个值变了就重新计算”，真正决定界面结果的判断统一收口在这里并由单测锁死，
 * 避免多个字段连锁触发时各处判断互相打架。
 */

export interface CommentCountInput {
  commentClosed: boolean;
  /** 当前已加载评论所属视频 oid（'' 表示尚未加载） */
  loadedCommentOid: string;
  currentAid: number;
  commentServerTotal: number;
  detailAid: number;
  detailReplyCount: number;
  commentsLoading: boolean;
  loadedCommentCount: number;
}

export interface PanelTabDisplayResult {
  display: SegmentOption[];
  dualRight: SegmentOption[];
}

export interface KeepScreenOnInput {
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  popCommitted: boolean;
  enteringPip: boolean;
  openingInAppPip: boolean;
  audioOnlyMode: boolean;
  playError: string;
  dataSaverHold: boolean;
  cellularConfirmHold: boolean;
  isPlaying: boolean;
  isBuffering: boolean;
  isFullscreen: boolean;
}

export interface BottomFabInput {
  bottomDualColumn: boolean;
  dualRightTab: string;
  activeTab: string;
  isLive: boolean;
  compactPanelHeight: boolean;
  smartGripOn: boolean;
  introScrolled: boolean;
}

export type BottomFabKind = 'compose' | 'quick' | 'none';

/**
 * 评论页签数字：只信任“属于当前视频”的数据源，切视频后绝不残留上一个视频的评论数。
 * 优先级：已加载且属于当前视频的服务端总数 > 当前视频详情里的回复数 > 当前视频已加载条数。
 */
export function playerCommentTabCount(input: CommentCountInput): number {
  if (input.commentClosed) {
    return 0;
  }
  const loadedMatchesCurrent: boolean = input.loadedCommentOid !== '' &&
    (input.currentAid <= 0 || input.loadedCommentOid === String(input.currentAid));
  if (loadedMatchesCurrent && input.commentServerTotal > 0) {
    return input.commentServerTotal;
  }
  if (input.detailAid > 0 && input.detailAid === input.currentAid && input.detailReplyCount > 0) {
    return input.detailReplyCount;
  }
  if (loadedMatchesCurrent && !input.commentsLoading && input.loadedCommentCount > 0) {
    return input.loadedCommentCount;
  }
  return 0;
}

export function playerCommentTabLabel(input: CommentCountInput): string {
  const count: number = playerCommentTabCount(input);
  return count > 0 ? ('评论 ' + Format.count(count)) : '评论';
}

/** 根据原始页签生成展示页签（评论页签带数字）与双栏右侧页签（去掉「简介」）。 */
export function playerBuildPanelTabDisplay(panelTabs: SegmentOption[], commentLabel: string): PanelTabDisplayResult {
  const display: SegmentOption[] = [];
  const dualRight: SegmentOption[] = [];
  for (let i = 0; i < panelTabs.length; i++) {
    const t: SegmentOption = panelTabs[i];
    const item: SegmentOption = t.id === 'comments' ? { id: t.id, label: commentLabel } : t;
    display.push(item);
    if (item.id !== 'intro') {
      dualRight.push(item);
    }
  }
  return { display: display, dualRight: dualRight };
}

/** 展示页签是否需要更新（只在 id 或文案真的变化时才写回，避免无意义重绘打断页签滑块动画）。 */
export function playerPanelTabDisplayChanged(
  panelTabs: SegmentOption[],
  display: SegmentOption[],
  dualRight: SegmentOption[],
  commentLabel: string
): boolean {
  let expectedDualRight: number = 0;
  for (let i = 0; i < panelTabs.length; i++) {
    if (panelTabs[i].id !== 'intro') {
      expectedDualRight += 1;
    }
  }
  if (display.length !== panelTabs.length || dualRight.length !== expectedDualRight) {
    return true;
  }
  for (let i = 0; i < panelTabs.length; i++) {
    const expectedLabel: string = panelTabs[i].id === 'comments' ? commentLabel : panelTabs[i].label;
    if (display[i].id !== panelTabs[i].id || display[i].label !== expectedLabel) {
      return true;
    }
  }
  return false;
}

/** 双栏右侧当前页签：失效时优先回落「评论」，其次第一个可用页签。 */
export function playerEffectiveDualRightTab(dualRight: SegmentOption[], current: string): string {
  for (let i = 0; i < dualRight.length; i++) {
    if (dualRight[i].id === current) {
      return current;
    }
  }
  for (let i = 0; i < dualRight.length; i++) {
    if (dualRight[i].id === 'comments') {
      return 'comments';
    }
  }
  return dualRight.length > 0 ? dualRight[0].id : 'comments';
}

export function playerTabIndexOf(tabs: SegmentOption[], id: string): number {
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === id) {
      return i;
    }
  }
  return 0;
}

/**
 * 屏幕常亮：仅在页面前台可见、真正在看视频时保持；
 * 听视频、出错、省流/流量确认拦截、退后台、进画中画、正在退出页面时一律释放，避免息屏失效耗电。
 */
export function playerShouldKeepScreenOn(input: KeepScreenOnInput): boolean {
  if (input.pageDisposed || !input.pageActive || input.appBackgrounded || input.popCommitted ||
    input.enteringPip || input.openingInAppPip) {
    return false;
  }
  if (input.audioOnlyMode || input.playError !== '' || input.dataSaverHold || input.cellularConfirmHold) {
    return false;
  }
  return input.isPlaying || input.isBuffering || input.isFullscreen;
}

/**
 * 右下悬浮按钮：评论页显示「写评论」，智感握姿单手模式下简介页下滑后显示「快速去评论」；
 * 直播、面板高度局促（小外屏/半高分屏）时不显示，双栏模式不显示快速去评论。
 */
export function playerBottomFabKind(input: BottomFabInput): BottomFabKind {
  const commentsVisible: boolean = input.bottomDualColumn
    ? input.dualRightTab === 'comments'
    : input.activeTab === 'comments';
  if (commentsVisible && !input.isLive && !input.compactPanelHeight) {
    return 'compose';
  }
  if (!input.bottomDualColumn && input.activeTab !== 'comments' && !input.isLive &&
    !input.compactPanelHeight && input.smartGripOn && input.introScrolled) {
    return 'quick';
  }
  return 'none';
}
