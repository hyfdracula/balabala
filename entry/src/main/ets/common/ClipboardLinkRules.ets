import { parseBiliLink } from './BiliLinkParser';
import { DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT, resolveDockCompactViewport } from './DockConfig';

export const CLIPBOARD_LINK_PROMPT_DEFAULT: boolean = true;
export const CLIPBOARD_BANNER_AUTO_HIDE_MS: number = 10000;

export interface ClipboardPromptEvalInput {
  openBiliLinks: boolean;
  clipboardLinkPrompt: boolean;
  hasData: boolean;
  hasUrlPattern: boolean;
  changeCount: number;
  lastHandledChangeCount: number;
  navStackDepth: number;
  playerRouteActive: boolean;
  bigImgOpen: boolean;
  audioPlayerSheetOpen: boolean;
  videoPreviewOpen: boolean;
}

export interface ClipboardBannerOffsetInput {
  winWidthVp: number;
  winHeightVp: number;
  bottomInsetVp: number;
  dockBottomOffsetVp: number;
  dockWidth: string;
  dockAutoHide: boolean;
  dockHidden: boolean;
  sideRailActive: boolean;
  audioBottomBarActive: boolean;
  effectiveUiScale?: number;
  dockFollowSystemScale?: boolean;
}

/**
 * 判定切回前台后是否应展示「检测到剪贴板链接」快捷粘贴胶囊：
 * - 零 READ_PASTEBOARD 权限前提下仅依据系统 detectPatterns(URL) 与 changeCount 变化；
 * - 仅在首页根栈（非播放/Story/大图/子页）且开关均开启、且非本应用刚复制的同一条剪贴板变更时触发。
 */
export function shouldShowClipboardLinkPrompt(input: ClipboardPromptEvalInput): boolean {
  if (!input.openBiliLinks || !input.clipboardLinkPrompt) {
    return false;
  }
  if (!input.hasData || !input.hasUrlPattern) {
    return false;
  }
  if (!Number.isFinite(input.changeCount) || input.changeCount <= 0) {
    return false;
  }
  if (input.changeCount === input.lastHandledChangeCount) {
    return false;
  }
  if (input.navStackDepth > 0 || input.playerRouteActive ||
    input.bigImgOpen || input.audioPlayerSheetOpen || input.videoPreviewOpen) {
    return false;
  }
  return true;
}

/** 从剪贴板文本与 URI 中择优提取首个可被 parseBiliLink 识别的候选串，未识别则回退非空原串 */
export function extractClipboardBiliCandidate(primaryText: string, primaryUri: string): string {
  const text: string = primaryText.trim();
  const uri: string = primaryUri.trim();
  if (text !== '' && parseBiliLink(text) !== null) {
    return text;
  }
  if (uri !== '' && parseBiliLink(uri) !== null) {
    return uri;
  }
  return text !== '' ? text : uri;
}

/** 计算首页底部剪贴板链接快捷胶囊距底边安全偏移（避让底栏、平板侧边栏与独立「听」底条） */
export function resolveClipboardBannerBottomVp(input: ClipboardBannerOffsetInput): number {
  const safeBottom: number = Number.isFinite(input.bottomInsetVp) && input.bottomInsetVp > 0
    ? input.bottomInsetVp
    : 0;
  const compact: boolean = resolveDockCompactViewport(
    input.winWidthVp,
    input.winHeightVp,
    input.effectiveUiScale ?? 1.0,
    input.dockFollowSystemScale ?? DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT
  );
  const extraAudioBar: number = input.audioBottomBarActive ? 66 : 0;
  if (input.sideRailActive || (input.dockAutoHide && input.dockHidden)) {
    return Math.max(14, safeBottom + 14) + extraAudioBar;
  }
  const orbSize: number = (input.dockWidth === 'mini' || compact) ? 50 : 58;
  const userOffset: number = Number.isFinite(input.dockBottomOffsetVp)
    ? Math.max(-16, Math.min(24, input.dockBottomOffsetVp))
    : 0;
  const dockBase: number = Math.max(compact ? 4 : 8, safeBottom + (compact ? 4 : 8) + userOffset);
  return dockBase + orbSize + 12 + extraAudioBar;
}
