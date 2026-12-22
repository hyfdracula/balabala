/**
 * 评论区楼中楼回复栏展示策略（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 默认保持 `bar`（底部常驻回复栏），100% 兼容用户既有高频回复习惯；
 * - 提供 `fab`（悬浮按钮弹出回复栏）：收起底部常驻输入框以扩大楼中楼阅读视野，改为角落悬浮圆形按钮点击弹出
 *   （类似视频/动态主评论区的右下角悬浮写评论按钮，且兼容智感握持左手镜像到左下角）；
 * - 点击悬浮按钮或任意楼层/回复/对话条目的「回复」按钮时自动弹出回复栏并聚焦输入；点击遮罩、收起按钮、返回键或发送成功后自动收起回悬浮按钮。
 */

export type SubReplyInputMode = 'bar' | 'fab';

export const SUB_REPLY_INPUT_BAR: SubReplyInputMode = 'bar';
export const SUB_REPLY_INPUT_FAB: SubReplyInputMode = 'fab';
export const SUB_REPLY_INPUT_DEFAULT: SubReplyInputMode = SUB_REPLY_INPUT_BAR;

export type SubReplyBackStep = 'close_emote' | 'close_composer' | 'close_dialog' | 'close_sheet';

export interface SubReplyInputOptionSpec {
  id: SubReplyInputMode;
  label: string;
  shortLabel: string;
  desc: string;
}

export const SUB_REPLY_INPUT_OPTIONS: SubReplyInputOptionSpec[] = [
  {
    id: SUB_REPLY_INPUT_BAR,
    label: '底部常驻回复栏（默认）',
    shortLabel: '底部常驻',
    desc: '展开楼中楼时在底部直接显示回复输入框，适合高频连续回复'
  },
  {
    id: SUB_REPLY_INPUT_FAB,
    label: '悬浮按钮弹出回复栏',
    shortLabel: '按钮弹出',
    desc: '收起底部常驻输入栏释放阅读视野，改为悬浮按钮点击弹出（类似主评论区，点单条「回复」也会自动弹出）'
  }
];

/** 归一化持久化或外部传入的楼中楼回复栏模式，缺省或非法值回退 `bar`。 */
export function normalizeSubReplyInputMode(raw: string | undefined | null): SubReplyInputMode {
  if (raw === SUB_REPLY_INPUT_FAB) {
    return SUB_REPLY_INPUT_FAB;
  }
  return SUB_REPLY_INPUT_BAR;
}

/** 是否启用悬浮按钮弹出回复栏模式。 */
export function isSubReplyFabMode(raw: string | undefined | null): boolean {
  return normalizeSubReplyInputMode(raw) === SUB_REPLY_INPUT_FAB;
}

/** 设置行右侧展示的简短状态标签。 */
export function subReplyInputModeShortLabel(raw: string | undefined | null): string {
  const mode: SubReplyInputMode = normalizeSubReplyInputMode(raw);
  for (let i = 0; i < SUB_REPLY_INPUT_OPTIONS.length; i++) {
    if (SUB_REPLY_INPUT_OPTIONS[i].id === mode) {
      return SUB_REPLY_INPUT_OPTIONS[i].shortLabel;
    }
  }
  return '底部常驻';
}

/** 设置页与弹窗标题用的完整模式文案。 */
export function subReplyInputModeLabel(raw: string | undefined | null): string {
  const mode: SubReplyInputMode = normalizeSubReplyInputMode(raw);
  for (let i = 0; i < SUB_REPLY_INPUT_OPTIONS.length; i++) {
    if (SUB_REPLY_INPUT_OPTIONS[i].id === mode) {
      return SUB_REPLY_INPUT_OPTIONS[i].label;
    }
  }
  return '底部常驻回复栏（默认）';
}

/** 设置行副标题：随当前档位动态说明交互差异。 */
export function subReplyInputModeSubtitle(raw: string | undefined | null): string {
  if (isSubReplyFabMode(raw)) {
    return '当前：楼中楼收起底部输入栏，改为悬浮按钮点击弹出（类似主评论区），点击单条「回复」也会自动弹出';
  }
  return '当前：楼中楼底部常驻输入栏；可切换为悬浮按钮点击弹出以减少视野遮挡（覆及视频、竖屏连刷、动态、专栏与消息）';
}

/** 切换楼中楼回复栏模式时的即时轻提示文案。 */
export function subReplyInputModeToastFeedback(raw: string | undefined | null): string {
  if (isSubReplyFabMode(raw)) {
    return '已切换为楼中楼悬浮按钮弹出回复栏';
  }
  return '已恢复楼中楼底部常驻回复栏';
}

/** 楼中楼无其他回复时的底部引导提示文案。 */
export function resolveSubReplyEmptyHint(raw: string | undefined | null, anchorLeft: boolean = false): string {
  if (isSubReplyFabMode(raw)) {
    return anchorLeft ? '暂无其他回复，点击左下角按钮回复该评论' : '暂无其他回复，点击右下角按钮回复该评论';
  }
  return '暂无其他回复，在下方直接回复该评论';
}

/** 是否在底部常规布局流中固定占据高度显示回复栏（仅默认 `bar` 模式为 true）。 */
export function shouldShowSubReplyInlineBar(raw: string | undefined | null): boolean {
  return !isSubReplyFabMode(raw);
}

/** 是否在浮层中弹出显示回复栏（`fab` 模式且已触发打开）。 */
export function shouldShowSubReplyPopupComposer(
  raw: string | undefined | null,
  composerOpen: boolean
): boolean {
  return isSubReplyFabMode(raw) && composerOpen === true;
}

/** 是否展示楼中楼悬浮回复圆钮（`fab` 模式、有楼主上下文且当前未展开弹出回复栏）。 */
export function shouldShowSubReplyFab(
  raw: string | undefined | null,
  composerOpen: boolean,
  hasRoot: boolean = true
): boolean {
  return hasRoot && isSubReplyFabMode(raw) && !composerOpen;
}

/** 计算楼中楼悬浮回复圆钮边长（对齐主评论区悬浮圆钮比例，矮屏/紧凑形态微缩防挡内容）。 */
export function resolveSubReplyFabSizeVp(compact: boolean): number {
  return compact ? 46 : 52;
}

/** 计算楼中楼列表底部安全留白：悬浮按钮模式下多预留圆钮避让区，确保最后一条回复可完整滚出不被圆钮遮住。 */
export function resolveSubReplyListBottomPadVp(
  raw: string | undefined | null,
  compact: boolean,
  bottomInset: number = 0
): number {
  if (!isSubReplyFabMode(raw)) {
    return compact ? 4 : 8;
  }
  const safeInset: number = (Number.isFinite(bottomInset) && bottomInset > 0) ? Math.round(bottomInset) : 0;
  const minPad: number = compact ? 68 : 78;
  return Math.max(minPad, safeInset + (compact ? 60 : 68));
}

/** 智感握持左手镜像判定：与播放页主评论区悬浮按钮保持完全一致的左右锚点规则。 */
export function resolveSubReplyFabAnchorLeft(smartGripOn: boolean, smartGripSide: string): boolean {
  return smartGripOn === true && smartGripSide === 'left';
}

/** 悬浮按钮收起状态下是否存在未发送草稿或已选配图（用于展示角标提示防忘发）。 */
export function hasSubReplyPendingDraft(draft: string, picCount: number): boolean {
  const hasText: boolean = typeof draft === 'string' && draft.trim().length > 0;
  const hasPics: boolean = Number.isFinite(picCount) && picCount > 0;
  return hasText || hasPics;
}

/**
 * 裁定楼中楼抽屉收到侧滑/系统返回键时的分层退栈动作：
 * - 表情面板 > 悬浮模式已弹出的回复栏 > 查看对话 > 关闭楼中楼抽屉；
 * - 确保弹出回复栏时按返回先收起回复栏回到阅读态，而非一步退穿整个楼中楼。
 */
export function resolveSubReplyBackStep(
  subEmoteOpen: boolean,
  subComposerOpen: boolean,
  rawMode: string | undefined | null,
  subDialogOpen: boolean
): SubReplyBackStep {
  if (subEmoteOpen) {
    return 'close_emote';
  }
  if (shouldShowSubReplyPopupComposer(rawMode, subComposerOpen)) {
    return 'close_composer';
  }
  if (subDialogOpen) {
    return 'close_dialog';
  }
  return 'close_sheet';
}
