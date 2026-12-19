/**
 * 播放时提示信息（Toast）分流与开关纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - general 通道：全站常规提示、登录引导、报错、互动操作回执（点赞/投币/收藏/复制/分享/下载/投屏等），始终展示；
 * - playback 通道：播放页、Story 竖屏连刷、直播间、悬浮小窗与纯音频播放中的状态/播控轻提示
 *   （续播进度、连播切集、空降自动跳过、倍速/锁速、画质切换与降级、字幕与弹幕开关、画面比例/缩放/镜像/锁屏/全景等），
 *   受「播放时显示提示信息（playerToastHintsOn）」开关控制（默认开启，保持原有体验）；
 * - 任意通道的错误级提示（err）始终放行，避免静默掩盖播放或网络异常。
 */
export const PLAYER_TOAST_HINTS_DEFAULT: boolean = true;

export type ToastChannel = 'general' | 'playback';
export type ToastSeverity = 'ok' | 'info' | 'err';

export function normalizePlayerToastHintsOn(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_TOAST_HINTS_DEFAULT;
}

export function shouldDispatchToast(
  channel: ToastChannel,
  kind: ToastSeverity,
  playerToastHintsOn: boolean | undefined | null
): boolean {
  if (channel !== 'playback') {
    return true;
  }
  if (kind === 'err') {
    return true;
  }
  return normalizePlayerToastHintsOn(playerToastHintsOn);
}

export function formatPlayerToastHintsStatusLabel(enabled: boolean): string {
  return enabled ? '显示（默认）' : '已关闭';
}
