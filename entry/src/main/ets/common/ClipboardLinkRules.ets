import {
  courseKeyFromUrl,
  isBiliShortHostName,
  ParsedBiliLink,
  parseBiliLink,
  unwrapSocialBridgeBiliUrl
} from './BiliLinkParser';
import {
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockCompactViewport
} from './DockConfig';
import { AUDIO_MINI_BAR_GAP_VP, AUDIO_MINI_BAR_HEIGHT_VP, isShellDockAutoCollapsed } from './SafeAreaReservePolicy';

export const CLIPBOARD_LINK_PROMPT_DEFAULT: boolean = true;
export const CLIPBOARD_BANNER_AUTO_HIDE_MS: number = 10000;

export type ClipboardLinkPromptScope = 'strict' | 'all_web';
export const CLIPBOARD_LINK_PROMPT_SCOPE_STRICT: ClipboardLinkPromptScope = 'strict';
export const CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB: ClipboardLinkPromptScope = 'all_web';
export const CLIPBOARD_LINK_PROMPT_SCOPE_DEFAULT: ClipboardLinkPromptScope = CLIPBOARD_LINK_PROMPT_SCOPE_STRICT;

export function normalizeClipboardLinkPromptScope(raw: string | undefined | null): ClipboardLinkPromptScope {
  if (typeof raw === 'string' && raw.trim().toLowerCase() === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB) {
    return CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB;
  }
  return CLIPBOARD_LINK_PROMPT_SCOPE_STRICT;
}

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

export interface ClipboardZeroPermMetaInput {
  hasData: boolean;
  isRemoteData: boolean;
  changeCount: number;
  lastHandledChangeCount: number;
  dataSource: string;
  runtimeBundleName?: string;
  hasPlainText: boolean;
  hasUriType: boolean;
  hasHttpUrlPattern: boolean;
  hasUrlPattern: boolean;
  hasEmailPattern: boolean;
  httpUrlPatternSupported: boolean;
  promptScope?: ClipboardLinkPromptScope;
}

export interface ClipboardZeroPermDecision {
  allowPrompt: boolean;
  markHandled: boolean;
  reason: string;
}

export interface ClipboardBiliMatch {
  candidate: string;
  parsed: ParsedBiliLink;
  kindLabel: string;
  preview: string;
}

export interface ClipboardBannerOffsetInput {
  winWidthVp: number;
  winHeightVp: number;
  bottomInsetVp: number;
  dockBottomOffsetVp: number;
  dockWidth: string;
  dockAutoHide: boolean;
  dockHidden: boolean;
  dockAlwaysShow?: boolean;
  shellTab?: number;
  sideRailActive: boolean;
  audioBottomBarActive: boolean;
  effectiveUiScale?: number;
  dockFollowSystemScale?: boolean;
  dockFollowSystemHeight?: boolean;
}

function unescapeClipboardShareText(raw: string): string {
  let out: string = raw;
  if (out.indexOf('\\/') >= 0) {
    out = out.replace(/\\\//g, '/');
  }
  if (out.indexOf('\\u002f') >= 0 || out.indexOf('\\u002F') >= 0 || out.indexOf('\\U002F') >= 0) {
    out = out.replace(/\\u002f/gi, '/');
  }
  if (out.indexOf('\\u003f') >= 0 || out.indexOf('\\u003F') >= 0 || out.indexOf('\\U003F') >= 0) {
    out = out.replace(/\\u003f/gi, '?');
  }
  if (out.indexOf('\\u003d') >= 0 || out.indexOf('\\u003D') >= 0 || out.indexOf('\\U003D') >= 0) {
    out = out.replace(/\\u003d/gi, '=');
  }
  if (out.indexOf('\\u0026') >= 0 || out.indexOf('\\u0026'.toUpperCase()) >= 0) {
    out = out.replace(/\\u0026/gi, '&');
  }
  if (out.indexOf('&amp;') >= 0 || out.indexOf('&AMP;') >= 0) {
    out = out.replace(/&amp;/gi, '&');
  }
  return out;
}

function trimClipboardUrlPunctuation(raw: string): string {
  return raw.replace(/[),.;!?\]}>”’）》」』]+$/, '');
}

function isCommercialBiliShortPath(pathPart: string): boolean {
  const low: string = pathPart.trim().toLowerCase();
  return low.startsWith('/mall-') || low.startsWith('/cm-') ||
    low.startsWith('/goods-') || low.startsWith('/shop-') ||
    low.startsWith('mall-') || low.startsWith('cm-') ||
    low.startsWith('goods-') || low.startsWith('shop-');
}

function parseHttpHostAndPath(rawUrl: string): [string, string] {
  const s: string = rawUrl.trim();
  let rest: string = '';
  if (/^https?:\/\//i.test(s)) {
    rest = s.replace(/^https?:\/\//i, '');
  } else if (s.startsWith('//')) {
    rest = s.substring(2);
  } else {
    return ['', ''];
  }
  const hostEnd: number = rest.search(/[/?#]/);
  const authority: string = hostEnd >= 0 ? rest.substring(0, hostEnd) : rest;
  if (authority === '' || authority.indexOf('@') >= 0) {
    return ['', ''];
  }
  const colonIdx: number = authority.lastIndexOf(':');
  const host: string = (colonIdx > 0 ? authority.substring(0, colonIdx) : authority).toLowerCase();
  const pathPart: string = hostEnd >= 0 ? rest.substring(hostEnd) : '';
  return [host, pathPart];
}

function isAllowedBiliHttpUrl(rawUrl: string): boolean {
  const hostAndPath: [string, string] = parseHttpHostAndPath(rawUrl);
  const host: string = hostAndPath[0];
  const pathPart: string = hostAndPath[1];
  if (host === '') {
    return false;
  }
  if (isBiliShortHostName(host)) {
    const cleanPath: string = pathPart.split(/[?#]/)[0];
    return cleanPath.length > 1 && !isCommercialBiliShortPath(cleanPath);
  }
  if (host === 'bilibili.com' || host.endsWith('.bilibili.com')) {
    const lowPath: string = pathPart.toLowerCase();
    if (host === 'mall.bilibili.com') {
      return lowPath.startsWith('/page-redirect/tab3-');
    }
    if (host === 'member.bilibili.com') {
      return lowPath.indexOf('/mall/upower-manage/qa') >= 0;
    }
    if (host === 'search.bilibili.com' || host === 'show.bilibili.com' ||
      host === 'gaoneng.bilibili.com' || host === 'cm.bilibili.com' ||
      host === 'account.bilibili.com' || host === 'passport.bilibili.com' ||
      host === 'pay.bilibili.com') {
      return false;
    }
    return true;
  }
  return false;
}

function isAllowedBiliSchemeUrl(rawUrl: string): boolean {
  const low: string = rawUrl.trim().toLowerCase();
  if (!/^(?:bilibili|bili|balabala):\/\//.test(low)) {
    return false;
  }
  const norm: string = low.startsWith('bili://')
    ? ('bilibili://' + low.substring(7))
    : (low.startsWith('balabala://') ? ('bilibili://' + low.substring(11)) : low);
  if (norm.startsWith('bilibili://search') || norm.startsWith('bilibili://mall')) {
    return false;
  }
  return true;
}

export function formatClipboardBiliKindLabel(kind: string): string {
  if (kind === 'video') {
    return '视频';
  }
  if (kind === 'shortlink') {
    return '分享短链';
  }
  if (kind === 'course') {
    return '课程';
  }
  if (kind === 'bangumi') {
    return '番剧';
  }
  if (kind === 'live') {
    return '直播间';
  }
  if (kind === 'space') {
    return 'UP 主空间';
  }
  if (kind === 'dynamic') {
    return '动态';
  }
  if (kind === 'article' || kind === 'opus') {
    return '专栏图文';
  }
  return '链接';
}

export function formatClipboardBiliPreview(parsed: ParsedBiliLink): string {
  if (parsed.kind === 'video') {
    if (parsed.bvid !== '') {
      return parsed.bvid;
    }
    if (parsed.aid > 0) {
      return 'av' + String(parsed.aid);
    }
  }
  if (parsed.kind === 'shortlink' && parsed.shortUrl !== '') {
    return parsed.shortUrl.replace(/^https?:\/\//i, '');
  }
  if (parsed.kind === 'course') {
    return courseKeyFromUrl(parsed.webUrl || '');
  }
  if (parsed.kind === 'bangumi') {
    if (parsed.epId > 0) {
      return 'ep' + String(parsed.epId);
    }
    if (parsed.seasonId > 0) {
      return 'ss' + String(parsed.seasonId);
    }
  }
  if (parsed.kind === 'live' && parsed.roomId > 0) {
    return '房间 ' + String(parsed.roomId);
  }
  if (parsed.kind === 'space' && parsed.mid > 0) {
    return 'UID ' + String(parsed.mid);
  }
  if (parsed.kind === 'article' && parsed.articleId !== '') {
    return 'cv' + parsed.articleId;
  }
  return '';
}

function buildClipboardMatch(candidate: string, parsed: ParsedBiliLink): ClipboardBiliMatch {
  return {
    candidate: candidate,
    parsed: parsed,
    kindLabel: formatClipboardBiliKindLabel(parsed.kind),
    preview: formatClipboardBiliPreview(parsed)
  };
}

/**
 * 本地严格校验文本是否包含可直达的 B 站分享链接（bilibili.com / b23.tv / bili2233.cn / bilibili:// / QQ 微信 B 站中转）
 * 或独立/文案内嵌的 BV 号 / av 号：
 * - 普通网页与其他站点链接（即使路径或参数包含 /av123、?aid=123、/ep12、/cv123、/BV1...）一律返回 null；
 * - 商业带货短链（b23.tv/cm-* / mall-*）、站内搜索页与纯首页链接一律返回 null；
 * - 单词内部片段（如 save123、nav456、java17）绝不误判为 av 号。
 */
export function matchLocalBiliFormat(rawInput: string): ClipboardBiliMatch | null {
  const clean: string = rawInput.trim();
  if (clean === '') {
    return null;
  }
  const normalized: string = unescapeClipboardShareText(clean);

  // 1. 优先严格扫描显式带协议的 URL（排除所有非 B 站域名链接，防止外链路径中的 av/ep/cv/aid/BV 误触发）
  const schemeRe: RegExp = /(?:https?|bilibili|bili|balabala):\/\/[^\s"'<>，。；！？、】）》」』”’}]+/gi;
  let sm: RegExpExecArray | null = schemeRe.exec(normalized);
  while (sm !== null) {
    const candidateUrl: string = trimClipboardUrlPunctuation(sm[0]);
    if (candidateUrl !== '') {
      if (isAllowedBiliSchemeUrl(candidateUrl)) {
        const parsedScheme: ParsedBiliLink | null = parseBiliLink(candidateUrl);
        if (parsedScheme !== null) {
          return buildClipboardMatch(candidateUrl, parsedScheme);
        }
      } else if (/^https?:\/\//i.test(candidateUrl)) {
        if (isAllowedBiliHttpUrl(candidateUrl)) {
          const parsedHttp: ParsedBiliLink | null = parseBiliLink(candidateUrl);
          if (parsedHttp !== null) {
            return buildClipboardMatch(candidateUrl, parsedHttp);
          }
        } else {
          const unwrapped: string = unwrapSocialBridgeBiliUrl(candidateUrl);
          if (unwrapped !== '' && (isAllowedBiliSchemeUrl(unwrapped) || isAllowedBiliHttpUrl(unwrapped))) {
            const parsedBridge: ParsedBiliLink | null = parseBiliLink(unwrapped);
            if (parsedBridge !== null) {
              return buildClipboardMatch(unwrapped, parsedBridge);
            }
          }
        }
      }
    }
    sm = schemeRe.exec(normalized);
  }

  // 2. 移除所有已扫描的带协议 URL 后再检查纯文本片段，彻底隔绝普通外链路径/查询参数污染
  const plainRemainder: string = normalized.replace(
    /(?:https?|bilibili|bili|balabala):\/\/[^\s"'<>，。；！？、】）》」』”’}]+/gi,
    ' '
  );

  // 3. 裸 B 站域名或官方短链（无 http(s):// 前缀，如 b23.tv/xxx、www.bilibili.com/video/BV...）
  const bareBiliRe: RegExp = /(?:^|[\s"'<>（(【\[，。；！？、：:])((?:(?:www|m|live|space|t|d|music|member)\.)?bilibili\.com\/[^\s"'<>，。；！？、】）》」』”’]+|(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+(?:\?[^\s"'<>，。；！？、】）》」』”’]+)?)/gi;
  let bm: RegExpExecArray | null = bareBiliRe.exec(plainRemainder);
  while (bm !== null) {
    if (bm.length > 1 && bm[1] !== undefined) {
      const bareClean: string = trimClipboardUrlPunctuation(bm[1]);
      if (bareClean !== '') {
        const fullUrl: string = 'https://' + bareClean;
        if (isAllowedBiliHttpUrl(fullUrl)) {
          const parsedBare: ParsedBiliLink | null = parseBiliLink(fullUrl);
          if (parsedBare !== null) {
            return buildClipboardMatch(fullUrl, parsedBare);
          }
        }
      }
    }
    bm = bareBiliRe.exec(plainRemainder);
  }

  // 3.5 移除无协议头的非 B 站域名路径（如 example.com/blog/av12345、other.site/video/BV1...），防止外链路径污染纯文本 BV/av 识别
  const nonUrlRemainder: string = plainRemainder.replace(
    /(?:^|[\s"'<>（(【\[，。；！？、：:])[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,16}(?::\d{1,5})?\/[^\s"'<>，。；！？、】）》」』”’}]+/gi,
    ' '
  );

  // 4. 独立或文案内嵌的 BV 号（前后必须为非字母数字下划线边界）
  const bvMatch: RegExpMatchArray | null = nonUrlRemainder.match(/(?:^|[^0-9A-Za-z_])(BV1[0-9A-Za-z]{9})(?:$|[^0-9A-Za-z_])/i);
  if (bvMatch !== null && bvMatch.length > 1 && bvMatch[1] !== undefined) {
    const bvid: string = 'BV1' + bvMatch[1].substring(3);
    const parsedBv: ParsedBiliLink | null = parseBiliLink(bvid);
    if (parsedBv !== null) {
      return buildClipboardMatch(bvid, parsedBv);
    }
  }

  // 5. 独立或文案内嵌的 av 号（排除 save123 / nav456 / av0 / 超长数字）
  const avMatch: RegExpMatchArray | null = nonUrlRemainder.match(/(?:^|[^0-9A-Za-z_])av(\d{1,12})(?:$|[^0-9A-Za-z_])/i);
  if (avMatch !== null && avMatch.length > 1 && avMatch[1] !== undefined) {
    const aidNum: number = Number(avMatch[1]);
    if (Number.isFinite(aidNum) && aidNum > 0 && aidNum <= 999999999999) {
      const avToken: string = 'av' + String(Math.floor(aidNum));
      const parsedAv: ParsedBiliLink | null = parseBiliLink(avToken);
      if (parsedAv !== null) {
        return buildClipboardMatch(avToken, parsedAv);
      }
    }
  }

  // 6. 整串精确为 B 站番剧/专栏编号（ep/ss/cv）
  if (/^(?:ep|ss|cv)\d{3,10}$/i.test(clean)) {
    const parsedId: ParsedBiliLink | null = parseBiliLink(clean);
    if (parsedId !== null) {
      return buildClipboardMatch(clean, parsedId);
    }
  }

  return null;
}

/** 从剪贴板主文本与 URI 中执行严格本地 B 站格式匹配，未匹配（含普通网页外链）返回 null */
export function matchClipboardBiliTarget(primaryText: string, primaryUri: string): ClipboardBiliMatch | null {
  const textMatch: ClipboardBiliMatch | null = matchLocalBiliFormat(primaryText);
  if (textMatch !== null) {
    return textMatch;
  }
  return matchLocalBiliFormat(primaryUri);
}

/** 判断剪贴板来源应用是否为 BalaBala 本身（兼容 #721 自定义侧载包名与 Text/TextInput/ArkWeb 选字复制） */
export function isSelfClipboardDataSource(dataSource: string, runtimeBundleName?: string): boolean {
  const norm: string = dataSource.trim().toLowerCase();
  if (norm === '') {
    return false;
  }
  if (norm === 'com.balabala.app' || norm === 'balabala') {
    return true;
  }
  const customBundle: string = (runtimeBundleName ?? '').trim().toLowerCase();
  return customBundle !== '' && norm === customBundle;
}

/** 判断剪贴板来源应用是否为官方哔哩哔哩客户端 */
export function isBiliOfficialDataSource(dataSource: string): boolean {
  const norm: string = dataSource.trim().toLowerCase();
  if (norm === '') {
    return false;
  }
  return norm === 'yylx.danmaku.bili' ||
    norm === 'tv.danmaku.bili' ||
    norm === 'com.bilibili.app.in' ||
    norm === 'tv.danmaku.bilibilihd' ||
    norm === 'com.bilibili.app.blue' ||
    norm === '哔哩哔哩' ||
    norm === '哔哩哔哩hd' ||
    norm === '哔哩哔哩 hd' ||
    norm === '哔哩哔哩概念版' ||
    norm === 'bilibili' ||
    norm === 'bilibili hd';
}

/**
 * 零 READ_PASTEBOARD 权限前提下的剪贴板元数据前置过滤器：
 * - 过滤空数据、跨设备远端数据、已处理过的同一 changeCount、BalaBala 自复制、纯图片/非文本、file:// 纯 URI 与纯邮箱；
 * - 鸿蒙零权限下系统 detectPatterns(HTTP_URL/URL) 无法区分域名，默认「精准防误弹（strict）」仅在剪贴板来源明确为官方哔哩哔哩
 *   且含链接时自动提示，彻底杜绝复制任意非 B 站网页链接后回首页误弹「检测到剪贴板链接」；
 * - 仅当用户在设置中显式开启「兼容所有网页（all_web）」时，才对第三方来源的 HTTP_URL（API 24+）或非邮箱 URL（< API 24）放行单次提示。
 */
export function evaluateZeroPermClipboardMeta(input: ClipboardZeroPermMetaInput): ClipboardZeroPermDecision {
  if (!input.hasData) {
    return { allowPrompt: false, markHandled: false, reason: 'empty' };
  }
  if (input.isRemoteData) {
    return { allowPrompt: false, markHandled: false, reason: 'remote' };
  }
  if (!Number.isFinite(input.changeCount) || input.changeCount <= 0 ||
    input.changeCount === input.lastHandledChangeCount) {
    return { allowPrompt: false, markHandled: false, reason: 'handled' };
  }
  if (isSelfClipboardDataSource(input.dataSource, input.runtimeBundleName)) {
    return { allowPrompt: false, markHandled: true, reason: 'self_source' };
  }
  if (!input.hasPlainText && !input.hasUriType) {
    return { allowPrompt: false, markHandled: true, reason: 'non_text' };
  }
  if (isBiliOfficialDataSource(input.dataSource)) {
    if (input.hasHttpUrlPattern || (input.hasUrlPattern && !input.hasEmailPattern)) {
      return { allowPrompt: true, markHandled: false, reason: 'bili_source_url' };
    }
    return { allowPrompt: false, markHandled: true, reason: 'bili_source_no_url' };
  }
  const scope: ClipboardLinkPromptScope = normalizeClipboardLinkPromptScope(input.promptScope);
  if (input.httpUrlPatternSupported) {
    if (input.hasHttpUrlPattern) {
      if (scope === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB) {
        return { allowPrompt: true, markHandled: false, reason: 'http_url' };
      }
      return { allowPrompt: false, markHandled: true, reason: 'unverified_external_source' };
    }
    if (input.hasUriType && !input.hasPlainText) {
      return { allowPrompt: false, markHandled: true, reason: 'non_http_uri' };
    }
    if (input.hasEmailPattern) {
      return { allowPrompt: false, markHandled: true, reason: 'email_only' };
    }
    return { allowPrompt: false, markHandled: true, reason: 'no_http_url' };
  }
  if (input.hasUriType && !input.hasPlainText) {
    return { allowPrompt: false, markHandled: true, reason: 'non_http_uri' };
  }
  if (input.hasUrlPattern && !input.hasEmailPattern) {
    if (scope === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB) {
      return { allowPrompt: true, markHandled: false, reason: 'legacy_url' };
    }
    return { allowPrompt: false, markHandled: true, reason: 'unverified_external_source' };
  }
  if (input.hasEmailPattern) {
    return { allowPrompt: false, markHandled: true, reason: 'email_only' };
  }
  return { allowPrompt: false, markHandled: true, reason: 'no_http_url' };
}

/**
 * 判定切回前台后是否应展示「检测到剪贴板链接」快捷粘贴胶囊：
 * - 零 READ_PASTEBOARD 权限前提下依据系统元数据过滤与 changeCount 变化；
 * - 若系统已授予 READ_PASTEBOARD，则已提前完成本地 B 站格式校验，普通外链不会进入此处；
 * - 仅在首页根栈（非播放/Story/大图/子页）且开关均开启、且非已处理的同一条剪贴板变更时触发。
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

/** 从剪贴板文本与 URI 中择优提取首个通过严格本地 B 站格式校验的候选串，未识别则回退非空原串 */
export function extractClipboardBiliCandidate(primaryText: string, primaryUri: string): string {
  const text: string = primaryText.trim();
  const uri: string = primaryUri.trim();
  if (text !== '' && matchLocalBiliFormat(text) !== null) {
    return text;
  }
  if (uri !== '' && matchLocalBiliFormat(uri) !== null) {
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
  const extraAudioBar: number = input.audioBottomBarActive ? AUDIO_MINI_BAR_HEIGHT_VP + AUDIO_MINI_BAR_GAP_VP : 0;
  if (input.sideRailActive || isShellDockAutoCollapsed(
    input.dockAutoHide, input.dockAlwaysShow === true, input.dockHidden, input.shellTab ?? 0
  )) {
    return Math.max(14, safeBottom + 14) + extraAudioBar;
  }
  const orbSize: number = resolveDockBaseOrbSizeVp(
    input.dockWidth,
    compact,
    input.dockFollowSystemHeight ?? DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT
  );
  const dockBase: number = resolveDockBottomMarginVp(safeBottom, compact, input.dockBottomOffsetVp);
  // 保留原有标准屏 10vp、紧凑屏 12vp 的视觉间距，底栏下移与最小边距交给主壳几何策略。
  return dockBase + orbSize + (compact ? 12 : 10) + extraAudioBar;
}
