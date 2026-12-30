import { errorManager } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { AppCtx } from './AppCtx';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';

const MAX_ENTRIES: number = 500;
const MAX_DETAIL_LEN: number = 260;
const FB_STORE_NAME: string = 'balabala_fb';
const KEY_LAST_CRASH: string = 'last_crash_summary';

function pad2(n: number): string {
  return n < 10 ? '0' + String(n) : String(n);
}

function pad3(n: number): string {
  if (n < 10) {
    return '00' + String(n);
  }
  if (n < 100) {
    return '0' + String(n);
  }
  return String(n);
}

function nowStamp(): string {
  const d: Date = new Date();
  return pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds()) + '.' +
    pad3(d.getMilliseconds());
}

function fullNowStamp(): string {
  const d: Date = new Date();
  return String(d.getFullYear()) + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' + pad2(d.getMinutes()) + ':' + pad2(d.getSeconds());
}

/**
 * BalaBala 脱敏运行诊断日志：
 * - 维护 500 条内存环形缓冲，记录应用生命周期、网络失败、播放引擎兜底与未捕获异常；
 * - 严格剥离所有 B 站 Cookie / SESSDATA / bili_jct / DedeUserID / 查询参数 / WebDAV 与 AI 密钥；
 * - 捕获上次未捕获异常摘要落盘，方便用户重启后提反馈时附带定位。
 */
export class DiagLog {
  private static ring: string[] = [];
  private static observersInstalled: boolean = false;
  private static prevCrashSummary: string = '';

  /** 剥离日志中的凭据、Cookie、Bearer/Basic 令牌与 API Key。 */
  static sanitize(raw: string): string {
    if (raw === '') {
      return '';
    }
    let clean: string = raw
      .replace(/([?&;\s,](?:SESSDATA|bili_jct|DedeUserID|DedeUserID__ckMd5|sid|buvid3|buvid4|access_key|refresh_token|csrf|w_rid|token|sig|sign|key|secret|password|pass|auth|mid|cookieMid|uid|aiApiKey|asrApiKey|webDavPass)=)[^&\s;,#'"]+/gi, '$1***')
      .replace(/(^|\b)(SESSDATA|bili_jct|DedeUserID|DedeUserID__ckMd5|access_key|refresh_token|mid|cookieMid|uid|aiApiKey|asrApiKey|webDavPass)=[^&\s;,#'"]+/gi, '$1$2=***')
      .replace(/("(?:SESSDATA|bili_jct|DedeUserID|DedeUserID__ckMd5|sid|buvid3|buvid4|access_key|refresh_token|csrf|w_rid|token|sig|sign|key|secret|password|pass|auth|mid|cookieMid|uid|aiApiKey|asrApiKey|webDavPass)"\s*:\s*)(?:"(?:\\.|[^"\\])*"|-?\d+(?:\.\d+)?)/gi, '$1"***"')
      .replace(/Bearer\s+[A-Za-z0-9._~+/=-]+/gi, 'Bearer ***')
      .replace(/Basic\s+[A-Za-z0-9._~+/=-]+/gi, 'Basic ***')
      .replace(/\bsk-[A-Za-z0-9_-]{8,}/g, 'sk-***');
    if (clean.length > MAX_DETAIL_LEN) {
      clean = clean.slice(0, MAX_DETAIL_LEN) + '...';
    }
    return clean;
  }

  /** 仅保留 URL 的 host + pathname，彻底剥离查询参数、锚点与内嵌账号密码。 */
  static cleanUrl(urlOrPath: string): string {
    if (urlOrPath === '') {
      return '';
    }
    let s: string = urlOrPath.trim();
    const qIdx: number = s.indexOf('?');
    if (qIdx >= 0) {
      s = s.slice(0, qIdx);
    }
    const hIdx: number = s.indexOf('#');
    if (hIdx >= 0) {
      s = s.slice(0, hIdx);
    }
    s = s.replace(/^(https?:\/\/)[^/@\s]+@/i, '$1***@');
    if (s.startsWith('https://')) {
      s = s.slice(8);
    } else if (s.startsWith('http://')) {
      s = s.slice(7);
    }
    return s.length > 140 ? s.slice(0, 140) + '...' : s;
  }

  /** 写入一条运行诊断记录。 */
  static record(cat: string, detail: string): void {
    const tag: string = cat !== '' ? cat.toUpperCase() : 'INFO';
    const line: string = nowStamp() + ' [' + tag + '] ' + DiagLog.sanitize(detail);
    DiagLog.ring.push(line);
    while (DiagLog.ring.length > MAX_ENTRIES) {
      DiagLog.ring.shift();
    }
  }

  /** 已缓冲日志条数。 */
  static count(): number {
    return DiagLog.ring.length;
  }

  /** 是否存在上次会话遗留的未捕获异常记录。 */
  static hasLastCrash(): boolean {
    return DiagLog.prevCrashSummary !== '';
  }

  /** 提交诊断日志后清理已上报的上次崩溃摘要，避免后续工单重复附带旧异常。 */
  static clearLastCrash(): void {
    DiagLog.prevCrashSummary = '';
    try {
      const opts: preferences.Options = { name: FB_STORE_NAME };
      const p: preferences.Preferences = preferences.getPreferencesSync(AppCtx.ability(), opts);
      p.putSync(KEY_LAST_CRASH, '');
      p.flushSync();
    } catch (_e) {
    }
  }

  /** 取最近 limit 条记录（按时间正序）。 */
  static recent(limit: number = 100): string[] {
    if (limit <= 0 || DiagLog.ring.length === 0) {
      return [];
    }
    if (limit >= DiagLog.ring.length) {
      return DiagLog.ring.slice();
    }
    return DiagLog.ring.slice(DiagLog.ring.length - limit);
  }

  /** 清空内存日志缓冲。 */
  static clear(): void {
    DiagLog.ring = [];
  }

  private static loadLastCrash(): void {
    try {
      const opts: preferences.Options = { name: FB_STORE_NAME };
      const p: preferences.Preferences = preferences.getPreferencesSync(AppCtx.ability(), opts);
      const saved: string = p.getSync(KEY_LAST_CRASH, '') as string;
      if (saved !== '') {
        DiagLog.prevCrashSummary = saved;
      }
    } catch (_e) {
    }
  }

  private static persistCrashSummary(err: Error): void {
    try {
      const name: string = err.name !== undefined && err.name !== '' ? err.name : 'Error';
      const msg: string = DiagLog.sanitize(err.message !== undefined ? err.message : '');
      const rawStack: string = err.stack !== undefined ? err.stack : '';
      const stackLines: string[] = rawStack !== '' ? rawStack.split('\n').slice(0, 10) : [];
      const cleanLines: string[] = [];
      for (let i = 0; i < stackLines.length; i++) {
        cleanLines.push(DiagLog.sanitize(stackLines[i].trim()));
      }
      const summary: string = fullNowStamp() + ' ' + name + ': ' + msg +
        (cleanLines.length > 0 ? '\n' + cleanLines.join('\n') : '');
      const clipped: string = summary.length > 1400 ? summary.slice(0, 1400) : summary;
      const opts: preferences.Options = { name: FB_STORE_NAME };
      const p: preferences.Preferences = preferences.getPreferencesSync(AppCtx.ability(), opts);
      p.putSync(KEY_LAST_CRASH, clipped);
      p.flushSync();
    } catch (_e) {
    }
  }

  /** 在主线程注册未捕获 Promise 拒绝与默认异常链监听器（绝不阻断系统默认崩溃处理）。 */
  static installObservers(): void {
    if (DiagLog.observersInstalled) {
      return;
    }
    DiagLog.observersInstalled = true;
    DiagLog.loadLastCrash();

    try {
      errorManager.on('globalUnhandledRejectionDetected', (reason: errorManager.GlobalError) => {
        const name: string = reason !== undefined && reason.name !== undefined ? reason.name : 'UnhandledRejection';
        const msg: string = reason !== undefined && reason.message !== undefined ? reason.message : String(reason);
        const inst: string = reason !== undefined && reason.instanceName !== undefined ? reason.instanceName : '';
        DiagLog.record('ERR', 'unhandledRejection(' + inst + ') ' + name + ': ' + msg);
      });
    } catch (_e) {
    }

    try {
      const prevHandler: errorManager.ErrorHandler | undefined =
        errorManager.setDefaultErrorHandler((errObj: Error) => {
          DiagLog.record('CRASH', (errObj.name ?? 'Error') + ': ' + (errObj.message ?? ''));
          DiagLog.persistCrashSummary(errObj);
          if (prevHandler !== undefined) {
            prevHandler(errObj);
          }
        });
    } catch (_e) {
    }
  }

  /** 拼装纯脱敏运行状态快照（不含任何账号、Cookie、密钥、URL 或过滤关键词）。 */
  static runtimeSnapshotLine(loggedIn: boolean): string {
    try {
      const s: AppSettings = PrefsStore.settings();
      const dark: boolean = AppStorage.get<boolean>('themeDark') === true;
      const cdnTag: string = s.cdnNode === 'custom' ? 'custom' : s.cdnNode;
      const rcmdTag: string = s.rcmdSourceMode !== '' ? s.rcmdSourceMode : (s.useAppRcmd ? 'app' : 'web');
      return 'auth=' + (loggedIn ? 'in' : 'out') +
        ' | theme=' + s.themeMode + '/' + (dark ? (s.pureBlackDark ? 'amoled' : 'dark') : 'light') +
        ' | skin=' + (s.hdsOn ? 'glass' : 'solid') + '/' + s.materialQuality + '/glow=' + String(s.dockGlassStrength) +
        (s.floatingGlassInvertMode !== 'smooth' ? ('/fgi=' + s.floatingGlassInvertMode) : '') +
        (s.playerGlassTier !== 'stable' ? ('/pgt=' + s.playerGlassTier) : '') +
        ' | motion=' + s.motionMode + '/' + s.animationSpeed +
        ' | player=' + s.playerEngine + '/' + s.preferVideoCodec +
        '/wifi=' + String(s.wifiQuality) + '/cell=' + String(s.cellularQuality) +
        '/hdr=' + (s.hdrPlayEnabled ? '1' : '0') +
        '/sdrColor=' + s.sdrFullColorMode + (s.sdrFullColorMode !== 'off'
          ? ('(st=' + (s.sdrFullColorStory ? '1' : '0') + ',pip=' + (s.sdrFullColorPip ? '1' : '0') + ')')
          : '') +
        '/cdn=' + cdnTag + (s.biliDirectTraffic ? '/dt=1' : '') + '/fast=' + (s.smartFastStart ? '1' : '0') +
        '/btr=' + (s.btrEnabled ? (String(s.btrThreads) + 'x' + String(s.btrChunkSizeKb) + 'k') : '0') +
        '/buf=' + String(s.bufferDurationSec) + 's' +
        '/bg=' + (s.bgPlay ? '1' : '0') + '/fgR=' + (s.autoResumeOnForeground ? '1' : '0') + '/pip=' + (s.autoPip ? '1' : '0') +
        ' | danmaku=' + (s.danmakuOn ? '1' : '0') +
        ' | sponsor=' + (s.sponsorBlockOn ? '1' : '0') +
        ' | rcmd=' + rcmdTag +
        (s.guestRcmdMode ? '(guest)' : '') +
        (s.incognitoMode ? ' | incognito=1' : '');
    } catch (_e) {
      return 'auth=' + (loggedIn ? 'in' : 'out');
    }
  }

  private static categorySummaryLine(): string {
    if (DiagLog.ring.length === 0) {
      return '无';
    }
    const counts: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < DiagLog.ring.length; i++) {
      const line: string = DiagLog.ring[i];
      const lbr: number = line.indexOf('[');
      const rbr: number = lbr >= 0 ? line.indexOf(']', lbr + 1) : -1;
      const tag: string = (lbr >= 0 && rbr > lbr) ? line.slice(lbr + 1, rbr) : 'OTHER';
      counts.set(tag, (counts.get(tag) ?? 0) + 1);
    }
    const parts: string[] = [];
    counts.forEach((n: number, tag: string) => {
      parts.push(tag + ':' + String(n));
    });
    return parts.join(' ');
  }

  /** 导出完整脱敏诊断日志文本，供应用内一键附带上传或复制。 */
  static exportContent(appVer: string, envText: string, loggedIn: boolean): string {
    const header: string[] = [
      '# BalaBala 运行诊断日志',
      '导出时间: ' + fullNowStamp(),
      '应用版本: ' + (appVer !== '' ? appVer : 'unknown'),
      '运行环境: ' + (envText !== '' ? envText : 'unknown'),
      '状态快照: ' + DiagLog.runtimeSnapshotLine(loggedIn),
      '记录条数: ' + String(DiagLog.ring.length) + ' (' + DiagLog.categorySummaryLine() + ')',
      '覆盖范围: 应用生命周期 / 网络异常 / 播放引擎与兜底 / 未捕获异常',
      '隐私说明: 已自动剥离 B 站 Cookie、UID、令牌、查询参数及 WebDAV/AI 密钥',
      '----------------------------------------'
    ];
    if (DiagLog.prevCrashSummary !== '') {
      header.push('# 上次会话未捕获异常记录');
      header.push(DiagLog.prevCrashSummary);
      header.push('----------------------------------------');
    }
    const body: string[] = DiagLog.recent(MAX_ENTRIES);
    if (body.length === 0) {
      header.push('(本次会话暂无运行事件记录)');
      return header.join('\n');
    }
    return header.join('\n') + '\n' + body.join('\n');
  }
}
