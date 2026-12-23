import { pasteboard } from '@kit.BasicServicesKit';
import { extractClipboardBiliCandidate } from './ClipboardLinkRules';

/**
 * 鸿蒙零权限剪贴板 URL 变更探测器：
 * - 使用系统无权限的 hasData + getChangeCount + detectPatterns([URL]) 识别外部复制的链接；
 * - 绝不主动调用 getData()，仅在用户点击安全控件 PasteButton 授权后才读取真实剪贴板文本；
 * - 与 Format.copyText 联动记录自复制 changeCount，杜绝本应用内复制链接误弹提示。
 */
export class ClipboardLinkDetector {
  private static lastHandledChangeCount: number = -1;

  static getLastHandledChangeCount(): number {
    return ClipboardLinkDetector.lastHandledChangeCount;
  }

  static markChangeCountHandled(changeCount: number): void {
    if (Number.isFinite(changeCount) && changeCount > 0) {
      ClipboardLinkDetector.lastHandledChangeCount = changeCount;
    }
  }

  /** 本应用写入剪贴板后立即记录 changeCount，避免回到前台时重复提示自己刚复制的链接 */
  static markSelfCopied(): void {
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const count: number = board.getChangeCount();
      if (Number.isFinite(count) && count > 0) {
        ClipboardLinkDetector.lastHandledChangeCount = count;
      }
    } catch (_e) {
    }
  }

  /**
   * 零权限探测外部剪贴板是否包含新的 URL 模式：
   * 返回 >0 表示检测到未处理的新 URL 对应 changeCount；返回 0 表示无需提示。
   */
  static async probeExternalUrlChangeCount(): Promise<number> {
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const hasData: boolean = await board.hasData();
      if (!hasData) {
        return 0;
      }
      const count: number = board.getChangeCount();
      if (!Number.isFinite(count) || count <= 0 || count === ClipboardLinkDetector.lastHandledChangeCount) {
        return 0;
      }
      const matched: Array<pasteboard.Pattern> = await board.detectPatterns([pasteboard.Pattern.URL]);
      if (matched.indexOf(pasteboard.Pattern.URL) >= 0) {
        return count;
      }
      // 非 URL 文本同样记为已探测，避免同一条非链接剪贴板内容反复探测
      ClipboardLinkDetector.lastHandledChangeCount = count;
      return 0;
    } catch (_e) {
      return 0;
    }
  }

  /** 仅在 PasteButton 授权 SUCCESS 回调内调用，读取并返回择优后的剪贴板候选链接 */
  static async readAuthorizedCandidate(): Promise<string> {
    const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
    const count: number = board.getChangeCount();
    if (Number.isFinite(count) && count > 0) {
      ClipboardLinkDetector.lastHandledChangeCount = count;
    }
    const data: pasteboard.PasteData = await board.getData();
    const primaryText: string = data.getPrimaryText() ?? '';
    const primaryUri: string = data.getPrimaryUri() ?? '';
    return extractClipboardBiliCandidate(primaryText, primaryUri);
  }
}
