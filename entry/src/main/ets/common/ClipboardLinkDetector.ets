import { abilityAccessCtrl, bundleManager } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PrefsStore } from '../core/storage/PrefsStore';
import { AppCtx } from './AppCtx';
import {
  ClipboardBiliMatch,
  ClipboardLinkPromptScope,
  ClipboardZeroPermDecision,
  evaluateZeroPermClipboardMeta,
  extractClipboardBiliCandidate,
  isBiliOfficialDataSource,
  isSelfClipboardDataSource,
  matchClipboardBiliTarget,
  normalizeClipboardLinkPromptScope
} from './ClipboardLinkRules';

const TAG: string = 'BalaBala';

export interface ClipboardProbeResult {
  changeCount: number;
  verifiedMatch: ClipboardBiliMatch | null;
  fromBiliOfficial?: boolean;
}

export interface ClipboardAuthorizedReadResult {
  hasContent: boolean;
  rawCandidate: string;
  match: ClipboardBiliMatch | null;
}

/**
 * 鸿蒙剪贴板双层智能探测器：
 * - 第一层（已获系统 READ_PASTEBOARD 授权时自动启用，静默检查不弹权限框）：直接读取本地剪贴板并执行严格
 *   B 站格式校验（bilibili.com / b23.tv / bili2233.cn / BV / av 号），普通网页与其他站点链接零弹窗；
 * - 第二层（零权限默认模式，100% 符合鸿蒙隐私合规）：组合 hasData + isRemoteData + getChangeCount（持久化）
 *   + getDataSource（过滤 BalaBala 及自定义侧载包名自复制）+ hasDataType + detectPatterns([HTTP_URL, URL, EMAIL_ADDRESS])
 *   前置过滤非网页链接、邮箱、图片、文件 URI 与本应用选字复制，绝不主动调用 getData()，仅在用户点击安全控件
 *   PasteButton 授权后读取并在本地执行严格 B 站格式校验。
 */
export class ClipboardLinkDetector {
  private static hydrated: boolean = false;
  private static lastHandledChangeCount: number = -1;

  private static ensureHydrated(): void {
    if (ClipboardLinkDetector.hydrated) {
      return;
    }
    ClipboardLinkDetector.hydrated = true;
    const saved: number = PrefsStore.getClipboardHandledChangeCount();
    if (saved > 0) {
      ClipboardLinkDetector.lastHandledChangeCount = saved;
    }
  }

  static getLastHandledChangeCount(): number {
    ClipboardLinkDetector.ensureHydrated();
    return ClipboardLinkDetector.lastHandledChangeCount;
  }

  static markChangeCountHandled(changeCount: number): void {
    ClipboardLinkDetector.ensureHydrated();
    if (Number.isFinite(changeCount) && changeCount > 0) {
      const clean: number = Math.floor(changeCount);
      if (ClipboardLinkDetector.lastHandledChangeCount !== clean) {
        ClipboardLinkDetector.lastHandledChangeCount = clean;
        PrefsStore.setClipboardHandledChangeCount(clean);
      }
    }
  }

  /** 本应用写入剪贴板后立即记录并持久化 changeCount，避免回到前台或冷重启时重复提示自己刚复制的链接 */
  static markSelfCopied(): void {
    try {
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const count: number = board.getChangeCount();
      if (Number.isFinite(count) && count > 0) {
        ClipboardLinkDetector.markChangeCountHandled(count);
      }
    } catch (_e) {
    }
  }

  /** 静默检查当前进程是否已具备 READ_PASTEBOARD 权限（仅查状态，绝不触发权限申请弹窗） */
  static hasReadPasteboardPermission(): boolean {
    try {
      const bundleInfo: bundleManager.BundleInfo = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION
      );
      const tokenId: number = bundleInfo.appInfo.accessTokenId;
      const atManager: abilityAccessCtrl.AtManager = abilityAccessCtrl.createAtManager();
      const status: abilityAccessCtrl.GrantStatus = atManager.checkAccessTokenSync(
        tokenId,
        'ohos.permission.READ_PASTEBOARD'
      );
      return status === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
    } catch (_e) {
      return false;
    }
  }

  private static readDataSourceSafe(board: pasteboard.SystemPasteboard): string {
    try {
      const src: string = board.getDataSource();
      return typeof src === 'string' ? src.trim() : '';
    } catch (_e) {
      return '';
    }
  }

  private static isRemoteDataSafe(board: pasteboard.SystemPasteboard): boolean {
    try {
      if (board.isRemoteData() === true) {
        return true;
      }
    } catch (_e) {
    }
    try {
      if (typeof board.hasRemoteData === 'function' && board.hasRemoteData() === true) {
        return true;
      }
    } catch (_e2) {
    }
    return false;
  }

  private static hasDataTypeSafe(board: pasteboard.SystemPasteboard, mimeType: string): boolean {
    try {
      return board.hasDataType(mimeType) === true;
    } catch (_e) {
      return false;
    }
  }

  /**
   * 探测外部剪贴板是否包含待提示的新链接：
   * - 已获 READ_PASTEBOARD 权限：在弹窗前直接做本地 B 站格式检测，普通外链返回 changeCount=0；
   * - 零权限模式：默认 strict 仅放行官方哔哩哔哩来源链接，杜绝任意非 B 站网页链接误弹窗；仅用户显式选择 all_web 时放行通用 HTTP_URL。
   */
  static async probeClipboardPrompt(promptScope?: ClipboardLinkPromptScope): Promise<ClipboardProbeResult> {
    const emptyRes: ClipboardProbeResult = { changeCount: 0, verifiedMatch: null, fromBiliOfficial: false };
    if (!PrefsStore.isPrivacyAccepted()) {
      return emptyRes;
    }
    const effectiveScope: ClipboardLinkPromptScope = normalizeClipboardLinkPromptScope(promptScope);
    try {
      ClipboardLinkDetector.ensureHydrated();
      const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const hasData: boolean = await board.hasData();
      if (!hasData) {
        return emptyRes;
      }
      const isRemote: boolean = ClipboardLinkDetector.isRemoteDataSafe(board);
      if (isRemote) {
        return emptyRes;
      }
      const count: number = board.getChangeCount();
      if (!Number.isFinite(count) || count <= 0 || count === ClipboardLinkDetector.lastHandledChangeCount) {
        return emptyRes;
      }
      const selfBundle: string = AppCtx.bundleName();
      const dataSource: string = ClipboardLinkDetector.readDataSourceSafe(board);
      if (isSelfClipboardDataSource(dataSource, selfBundle)) {
        ClipboardLinkDetector.markChangeCountHandled(count);
        hilog.info(0x0000, TAG, 'clipboard probe skipped: self source=%{private}s cnt=%{private}d', dataSource, count);
        return emptyRes;
      }
      const hasPlainText: boolean = ClipboardLinkDetector.hasDataTypeSafe(board, pasteboard.MIMETYPE_TEXT_PLAIN);
      const hasUriType: boolean = ClipboardLinkDetector.hasDataTypeSafe(board, pasteboard.MIMETYPE_TEXT_URI);
      if (!hasPlainText && !hasUriType) {
        ClipboardLinkDetector.markChangeCountHandled(count);
        hilog.info(0x0000, TAG, 'clipboard probe skipped: non-text cnt=%{private}d', count);
        return emptyRes;
      }

      // 第一层：若系统已授予 READ_PASTEBOARD，直接做本地 B 站链接与 BV/av 号精准格式检测
      if (ClipboardLinkDetector.hasReadPasteboardPermission()) {
        try {
          const data: pasteboard.PasteData = await board.getData();
          const primaryText: string = data.getPrimaryText() ?? '';
          const primaryUri: string = data.getPrimaryUri() ?? '';
          const match: ClipboardBiliMatch | null = matchClipboardBiliTarget(primaryText, primaryUri);
          if (match !== null) {
            hilog.info(
              0x0000,
              TAG,
              'clipboard probe authorized match kind=%{public}s cnt=%{private}d src=%{private}s',
              match.parsed.kind,
              count,
              dataSource
            );
            return {
              changeCount: count,
              verifiedMatch: match,
              fromBiliOfficial: isBiliOfficialDataSource(dataSource)
            };
          }
          ClipboardLinkDetector.markChangeCountHandled(count);
          hilog.info(0x0000, TAG, 'clipboard probe authorized non-bili ignored cnt=%{private}d src=%{private}s', count, dataSource);
          return emptyRes;
        } catch (_readErr) {
          // 权限瞬时收回时安全降级回零权限元数据探测
        }
      }

      // 第二层：零权限元数据模式探测（API 24+ 优先 HTTP_URL，低版本回退 URL）
      let httpUrlPatternSupported: boolean = false;
      let hasHttpUrlPattern: boolean = false;
      let hasUrlPattern: boolean = false;
      let hasEmailPattern: boolean = false;
      const httpPatternVal: pasteboard.Pattern | undefined = pasteboard.Pattern.HTTP_URL;
      if (httpPatternVal !== undefined) {
        try {
          const matchedFull: Array<pasteboard.Pattern> = await board.detectPatterns([
            httpPatternVal,
            pasteboard.Pattern.URL,
            pasteboard.Pattern.EMAIL_ADDRESS
          ]);
          httpUrlPatternSupported = true;
          hasHttpUrlPattern = matchedFull.indexOf(httpPatternVal) >= 0;
          hasUrlPattern = matchedFull.indexOf(pasteboard.Pattern.URL) >= 0;
          hasEmailPattern = matchedFull.indexOf(pasteboard.Pattern.EMAIL_ADDRESS) >= 0;
        } catch (_httpPatErr) {
          httpUrlPatternSupported = false;
        }
      }
      if (!httpUrlPatternSupported) {
        const matchedLegacy: Array<pasteboard.Pattern> = await board.detectPatterns([pasteboard.Pattern.URL]);
        hasUrlPattern = matchedLegacy.indexOf(pasteboard.Pattern.URL) >= 0;
        try {
          const matchedEmail: Array<pasteboard.Pattern> = await board.detectPatterns([pasteboard.Pattern.EMAIL_ADDRESS]);
          hasEmailPattern = matchedEmail.indexOf(pasteboard.Pattern.EMAIL_ADDRESS) >= 0;
        } catch (_emailErr) {
          hasEmailPattern = false;
        }
      }

      const decision: ClipboardZeroPermDecision = evaluateZeroPermClipboardMeta({
        hasData: hasData,
        isRemoteData: isRemote,
        changeCount: count,
        lastHandledChangeCount: ClipboardLinkDetector.lastHandledChangeCount,
        dataSource: dataSource,
        runtimeBundleName: selfBundle,
        hasPlainText: hasPlainText,
        hasUriType: hasUriType,
        hasHttpUrlPattern: hasHttpUrlPattern,
        hasUrlPattern: hasUrlPattern,
        hasEmailPattern: hasEmailPattern,
        httpUrlPatternSupported: httpUrlPatternSupported,
        promptScope: effectiveScope
      });
      hilog.info(
        0x0000,
        TAG,
        'clipboard probe zero-perm cnt=%{private}d src=%{private}s scope=%{public}s http=%{public}d url=%{public}d email=%{public}d decision=%{public}s',
        count,
        dataSource,
        effectiveScope,
        hasHttpUrlPattern ? 1 : 0,
        hasUrlPattern ? 1 : 0,
        hasEmailPattern ? 1 : 0,
        decision.reason
      );
      if (decision.allowPrompt) {
        return {
          changeCount: count,
          verifiedMatch: null,
          fromBiliOfficial: decision.reason === 'bili_source_url'
        };
      }
      if (decision.markHandled) {
        ClipboardLinkDetector.markChangeCountHandled(count);
      }
      return emptyRes;
    } catch (_e) {
      return emptyRes;
    }
  }

  /** 兼容旧调用：返回待提示的外部链接 changeCount（0 表示无需提示） */
  static async probeExternalUrlChangeCount(promptScope?: ClipboardLinkPromptScope): Promise<number> {
    const res: ClipboardProbeResult = await ClipboardLinkDetector.probeClipboardPrompt(promptScope);
    return res.changeCount;
  }

  /** 仅在 PasteButton 授权 SUCCESS 回调内调用，读取并返回严格本地 B 站格式校验结果 */
  static async readAuthorizedMatch(): Promise<ClipboardAuthorizedReadResult> {
    const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
    const count: number = board.getChangeCount();
    if (Number.isFinite(count) && count > 0) {
      ClipboardLinkDetector.markChangeCountHandled(count);
    }
    const data: pasteboard.PasteData = await board.getData();
    const primaryText: string = (data.getPrimaryText() ?? '').trim();
    const primaryUri: string = (data.getPrimaryUri() ?? '').trim();
    const hasContent: boolean = primaryText !== '' || primaryUri !== '';
    const match: ClipboardBiliMatch | null = matchClipboardBiliTarget(primaryText, primaryUri);
    const rawCandidate: string = match !== null
      ? match.candidate
      : extractClipboardBiliCandidate(primaryText, primaryUri);
    return {
      hasContent: hasContent,
      rawCandidate: rawCandidate,
      match: match
    };
  }

  /** 兼容旧调用：在 PasteButton 授权 SUCCESS 回调内读取择优候选串 */
  static async readAuthorizedCandidate(): Promise<string> {
    const res: ClipboardAuthorizedReadResult = await ClipboardLinkDetector.readAuthorizedMatch();
    return res.rawCandidate;
  }
}
