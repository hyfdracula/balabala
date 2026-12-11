import { pasteboard } from '@kit.BasicServicesKit';

/**
 * 常用格式化与 B 站内容辅助工具（播放量、时长、相对时间、HTTPS 图片修复）。
 */
export interface CommentTimestampPoint {
  sec: number;
  rawText: string;
  label: string;
  start: number;
  end: number;
  isRangeEnd: boolean;
}

export class Format {
  static count(n: number): string {
    if (!Number.isFinite(n) || n <= 0) {
      return '0';
    }
    if (n >= 100000000) {
      return (n / 100000000).toFixed(1) + '亿';
    }
    if (n >= 10000) {
      return (n / 10000).toFixed(1) + '万';
    }
    return String(Math.floor(n));
  }

  static duration(sec: number): string {
    if (!Number.isFinite(sec) || sec <= 0) {
      return '0:00';
    }
    const total: number = Math.floor(sec);
    const h: number = Math.floor(total / 3600);
    const m: number = Math.floor((total % 3600) / 60);
    const s: number = total % 60;
    const ss: string = s < 10 ? '0' + s : String(s);
    if (h > 0) {
      const mm: string = m < 10 ? '0' + m : String(m);
      return h + ':' + mm + ':' + ss;
    }
    return m + ':' + ss;
  }

  static durationMs(ms: number): string {
    return Format.duration(Math.floor(ms / 1000));
  }

  static relativeTime(unixSec: number): string {
    if (!Number.isFinite(unixSec) || unixSec <= 0) {
      return '';
    }
    const nowSec: number = Math.floor(Date.now() / 1000);
    const diff: number = nowSec - unixSec;
    if (diff < 60) {
      return '刚刚';
    }
    if (diff < 3600) {
      return Math.floor(diff / 60) + '分钟前';
    }
    if (diff < 86400) {
      return Math.floor(diff / 3600) + '小时前';
    }
    if (diff < 86400 * 7) {
      return Math.floor(diff / 86400) + '天前';
    }
    const d: Date = new Date(unixSec * 1000);
    const now: Date = new Date();
    const monNum: number = d.getMonth() + 1;
    const dayNum: number = d.getDate();
    const mon: string = monNum < 10 ? ('0' + monNum) : String(monNum);
    const day: string = dayNum < 10 ? ('0' + dayNum) : String(dayNum);
    if (d.getFullYear() === now.getFullYear()) {
      return mon + '-' + day;
    }
    return d.getFullYear() + '-' + mon + '-' + day;
  }

  /** 格式化视频发布日期时间（YYYY-MM-DD HH:mm），用于视频详情页标题下方独立日期行 */
  static pubDateTime(unixSec: number): string {
    if (!Number.isFinite(unixSec) || unixSec <= 0) {
      return '';
    }
    const d: Date = new Date(unixSec * 1000);
    const monNum: number = d.getMonth() + 1;
    const dayNum: number = d.getDate();
    const hrNum: number = d.getHours();
    const minNum: number = d.getMinutes();
    const mon: string = monNum < 10 ? ('0' + monNum) : String(monNum);
    const day: string = dayNum < 10 ? ('0' + dayNum) : String(dayNum);
    const hr: string = hrNum < 10 ? ('0' + hrNum) : String(hrNum);
    const min: string = minNum < 10 ? ('0' + minNum) : String(minNum);
    return d.getFullYear() + '-' + mon + '-' + day + ' ' + hr + ':' + min;
  }

  static bytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 B';
    }
    if (bytes >= 1073741824) {
      return (bytes / 1073741824).toFixed(2) + ' GB';
    }
    if (bytes >= 1048576) {
      return (bytes / 1048576).toFixed(1) + ' MB';
    }
    if (bytes >= 1024) {
      return (bytes / 1024).toFixed(0) + ' KB';
    }
    return Math.floor(bytes) + ' B';
  }

  /** 将 B 站 http:// 或 // 开头的图片链接规范化为 https://，可选附加缩略图裁剪参数省内存 */
  static imgUrl(raw: string, widthPx: number = 0): string {
    if (raw === undefined || raw === null) {
      return '';
    }
    let u: string = raw.trim();
    if (u === '') {
      return '';
    }
    if (u.startsWith('//')) {
      u = 'https:' + u;
    } else if (u.startsWith('http://')) {
      u = 'https://' + u.substring(7);
    }
    if (widthPx > 0 && u.indexOf('@') < 0 && u.indexOf('?') < 0 && u.indexOf('#') < 0 &&
      (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0)) {
      u = u + '@' + widthPx + 'w.webp';
    }
    return u;
  }

  /**
   * 规范化 B 站评论区 / 用户圆形小头像链接：
   * 附加官方标准方形缩略后缀 `@96w_96h_1c_1s.webp`，提升 CDN 边缘命中率并将单张头像体积压缩至 1~4 KB。
   */
  static avatarUrl(raw: string, sizePx: number = 96): string {
    const u: string = Format.imgUrl(raw, 0);
    if (u === '') {
      return '';
    }
    const cleanSize: number = Math.max(48, Math.floor(sizePx));
    if (u.indexOf('@') < 0 && u.indexOf('?') < 0 && u.indexOf('#') < 0 &&
      (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0)) {
      return u + '@' + cleanSize + 'w_' + cleanSize + 'h_1c_1s.webp';
    }
    return u;
  }

  /** 还原 B 站图床缩略图后缀（如 @720w.webp），获取原图直链供高清查看与保存 */
  static origImgUrl(raw: string): string {
    const u: string = Format.imgUrl(raw, 0);
    if (u === '') {
      return '';
    }
    if (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0) {
      const atIdx: number = u.lastIndexOf('@');
      const slashIdx: number = u.lastIndexOf('/');
      if (atIdx > slashIdx) {
        return u.substring(0, atIdx);
      }
    }
    return u;
  }

  /** 判断是否为 B 站 BFS 图床链接 */
  static isBiliBfsImg(raw: string): boolean {
    const u: string = Format.imgUrl(raw, 0);
    return u !== '' && (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0);
  }

  /** 判断去后缀后的原图是否为 GIF 动图（避免附加 @w.webp 导致动图静帧化） */
  static isGifImg(raw: string): boolean {
    const orig: string = Format.origImgUrl(raw);
    if (orig === '') {
      return false;
    }
    const qIdx: number = orig.indexOf('?');
    const hIdx: number = orig.indexOf('#');
    let endIdx: number = orig.length;
    if (qIdx >= 0 && qIdx < endIdx) {
      endIdx = qIdx;
    }
    if (hIdx >= 0 && hIdx < endIdx) {
      endIdx = hIdx;
    }
    return orig.substring(0, endIdx).toLowerCase().endsWith('.gif');
  }

  /**
   * 静态位图启用 EXIF 自动方向校正（避免手机竖拍原图点开旋转 90°）；
   * GIF 与 SVG 不支持 orientation 旋转属性，保持默认 UP。
   */
  static imageOrientation(raw: string): ImageRotateOrientation {
    if (raw === '' || Format.isGifImg(raw)) {
      return ImageRotateOrientation.UP;
    }
    const orig: string = Format.origImgUrl(raw);
    if (orig === '') {
      return ImageRotateOrientation.AUTO;
    }
    const qIdx: number = orig.indexOf('?');
    const hIdx: number = orig.indexOf('#');
    let endIdx: number = orig.length;
    if (qIdx >= 0 && qIdx < endIdx) {
      endIdx = qIdx;
    }
    if (hIdx >= 0 && hIdx < endIdx) {
      endIdx = hIdx;
    }
    if (orig.substring(0, endIdx).toLowerCase().endsWith('.svg')) {
      return ImageRotateOrientation.UP;
    }
    return ImageRotateOrientation.AUTO;
  }

  /** 判断大图查看器是否支持对该链接切换清晰度 */
  static canSwitchBigImgQuality(raw: string): boolean {
    if (!Format.isBiliBfsImg(raw)) {
      return false;
    }
    const orig: string = Format.origImgUrl(raw);
    return orig !== '' && orig.indexOf('?') < 0 && orig.indexOf('#') < 0;
  }

  /** 按清晰度档位（orig 原图 / hd 高清 / std 省流）解析大图预览链接 */
  static bigImgUrl(raw: string, quality: string): string {
    const norm: string = Format.imgUrl(raw, 0);
    if (norm === '') {
      return '';
    }
    if (!Format.isBiliBfsImg(norm)) {
      return norm;
    }
    const orig: string = Format.origImgUrl(norm);
    if (orig === '') {
      return norm;
    }
    const hasQueryOrHash: boolean = orig.indexOf('?') >= 0 || orig.indexOf('#') >= 0;
    const isGif: boolean = Format.isGifImg(orig);
    if (quality === 'std') {
      if (norm !== orig) {
        return norm;
      }
      if (!hasQueryOrHash && !isGif) {
        return orig + '@640w.webp';
      }
      return orig;
    }
    if (quality === 'hd') {
      if (isGif || hasQueryOrHash) {
        return orig;
      }
      return orig + '@1920w.webp';
    }
    return orig;
  }

  static stripHtml(raw: string): string {
    if (raw === '') {
      return '';
    }
    return raw.replace(/<[^>]+>/g, '')
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&#39;/g, "'");
  }

  /** 写入系统剪贴板（复制 BV 号、链接、评论、配置 JSON） */
  static copyText(text: string): boolean {
    if (text === '') {
      return false;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static cleanTimestampLabel(raw: string): string {
    if (raw === '') {
      return '';
    }
    let s: string = raw.replace(/\[[^\[\]\r\n]{1,16}\]/g, ' ');
    s = s.replace(/^[\s:：\-–—~～·•、,，.。!！?？;；)\]】）]+/, '');
    s = s.replace(/[\s:：\-–—~～·•、,，.。!！?？;；(\[【（]+$/, '');
    s = s.replace(/\s+/g, ' ').trim();
    if (s === '' || s === '到' || s === '至' || s === '和' || s === '与' || s === '空降' || /^\d+$/.test(s)) {
      return '';
    }
    const chars: string[] = Array.from(s);
    if (chars.length > 10) {
      return chars.slice(0, 9).join('') + '…';
    }
    return s;
  }

  private static isTimestampBoundaryBefore(text: string, idx: number): boolean {
    if (idx <= 0) {
      return true;
    }
    const prev: string = text.charAt(idx - 1);
    return !/[0-9A-Za-z_.:：/]/.test(prev);
  }

  private static isTimestampBoundaryAfter(text: string, endIdx: number): boolean {
    if (endIdx >= text.length) {
      return true;
    }
    const next: string = text.charAt(endIdx);
    if (/[0-9A-Za-z_:：]/.test(next)) {
      return false;
    }
    if (next === '.' && (endIdx + 1) < text.length && /\d/.test(text.charAt(endIdx + 1))) {
      return false;
    }
    return true;
  }

  private static isInsideUrlRange(start: number, end: number, urlRanges: number[][]): boolean {
    for (let i = 0; i < urlRanges.length; i++) {
      if (start < urlRanges[i][1] && end > urlRanges[i][0]) {
        return true;
      }
    }
    return false;
  }

  /**
   * 扫描文本中的全部有效时间点（支持半角 `:` 与全角 `：`、mm:ss 与 hh:mm:ss、时间区间如 `0：00-2：03 概览`）。
   * 返回按原文顺序排列的全部命中区间，供富文本内联高亮点击与多空降点胶囊栏复用。
   */
  static scanTimestamps(text: string, maxDurationSec: number = 0): CommentTimestampPoint[] {
    if (text === '' || (text.indexOf(':') < 0 && text.indexOf('：') < 0)) {
      return [];
    }
    const urlRanges: number[][] = [];
    const urlRe: RegExp = /(?:https?:\/\/|bilibili:\/\/)[^\s\u4e00-\u9fff]+/gi;
    let um: RegExpExecArray | null = urlRe.exec(text);
    while (um !== null) {
      urlRanges.push([um.index, um.index + um[0].length]);
      um = urlRe.exec(text);
    }

    const rawMatches: CommentTimestampPoint[] = [];
    const re: RegExp = /(\d{1,3})[:：](\d{2})(?:[:：](\d{2}))?/g;
    let m: RegExpExecArray | null = re.exec(text);
    while (m !== null) {
      const start: number = m.index;
      const rawText: string = m[0];
      const end: number = start + rawText.length;
      if (Format.isTimestampBoundaryBefore(text, start) &&
        Format.isTimestampBoundaryAfter(text, end) &&
        !Format.isInsideUrlRange(start, end, urlRanges)) {
        const hasHours: boolean = m[3] !== undefined && m[3] !== '';
        let secTotal: number = -1;
        if (hasHours) {
          const h: number = Number(m[1]);
          const min: number = Number(m[2]);
          const sec: number = Number(m[3]);
          if (m[1].length <= 2 && Number.isFinite(h) && Number.isFinite(min) && Number.isFinite(sec) &&
            h >= 0 && h <= 99 && min >= 0 && min < 60 && sec >= 0 && sec < 60) {
            secTotal = h * 3600 + min * 60 + sec;
          }
        } else {
          const min: number = Number(m[1]);
          const sec: number = Number(m[2]);
          if (Number.isFinite(min) && Number.isFinite(sec) &&
            min >= 0 && min <= 599 && sec >= 0 && sec < 60) {
            secTotal = min * 60 + sec;
          }
        }
        const upperLimit: number = maxDurationSec > 0 ? (maxDurationSec + 5) : 36000;
        if (secTotal >= 0 && secTotal <= upperLimit) {
          rawMatches.push({
            sec: secTotal,
            rawText: rawText,
            label: '',
            start: start,
            end: end,
            isRangeEnd: false
          });
        }
      }
      m = re.exec(text);
    }

    if (rawMatches.length === 0) {
      return rawMatches;
    }

    // 识别同一行内的「起止时间区间」（如 0：00-2：03 概览），提取对应章节短标签
    const rangeEndIdxOf: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < rawMatches.length - 1; i++) {
      const cur: CommentTimestampPoint = rawMatches[i];
      const next: CommentTimestampPoint = rawMatches[i + 1];
      const between: string = text.substring(cur.end, next.start);
      if (between.indexOf('\n') < 0 && between.indexOf('\r') < 0 &&
        /^\s*[-–—~～至到]\s*$/.test(between) && next.sec >= cur.sec) {
        next.isRangeEnd = true;
        rangeEndIdxOf.set(i, i + 1);
      }
    }

    for (let i = 0; i < rawMatches.length; i++) {
      const cur: CommentTimestampPoint = rawMatches[i];
      if (cur.isRangeEnd) {
        continue;
      }
      const partnerIdx: number | undefined = rangeEndIdxOf.get(i);
      const afterFrom: number = partnerIdx !== undefined ? rawMatches[partnerIdx].end : cur.end;
      const nextMatchIdx: number = partnerIdx !== undefined ? (partnerIdx + 1) : (i + 1);
      let lineEnd: number = text.indexOf('\n', afterFrom);
      if (lineEnd < 0) {
        lineEnd = text.length;
      }
      const afterBound: number = nextMatchIdx < rawMatches.length
        ? Math.min(lineEnd, rawMatches[nextMatchIdx].start)
        : lineEnd;
      let label: string = Format.cleanTimestampLabel(text.substring(afterFrom, afterBound));

      // 若时间点后面没有文案，尝试取同一行时间点前面的短标题（如「概览 0:00」）
      if (label === '') {
        let lineStart: number = text.lastIndexOf('\n', cur.start - 1);
        lineStart = lineStart < 0 ? 0 : (lineStart + 1);
        const prevBound: number = i > 0 ? Math.max(lineStart, rawMatches[i - 1].end) : lineStart;
        const beforeRaw: string = text.substring(prevBound, cur.start)
          .replace(/^\s*\d+[.、)\]]\s*/, '');
        label = Format.cleanTimestampLabel(beforeRaw);
      }
      cur.label = label;
    }

    return rawMatches;
  }

  /**
   * 提取评论中全部去重后的空降时间点（最多返回 60 个）。
   * 对形如 `0：00-2：03 概览\n2：03-3：40 头皮检测` 的区间列表，自动按起点去重并保留对应段落标签。
   */
  static extractTimestamps(text: string, maxDurationSec: number = 0, maxCount: number = 60): CommentTimestampPoint[] {
    const scanned: CommentTimestampPoint[] = Format.scanTimestamps(text, maxDurationSec);
    if (scanned.length === 0) {
      return [];
    }
    const nonRangeEnds: CommentTimestampPoint[] = [];
    for (let i = 0; i < scanned.length; i++) {
      if (!scanned[i].isRangeEnd) {
        nonRangeEnds.push(scanned[i]);
      }
    }
    const source: CommentTimestampPoint[] = nonRangeEnds.length > 0 ? nonRangeEnds : scanned;
    const out: CommentTimestampPoint[] = [];
    const idxBySec: Map<number, number> = new Map<number, number>();
    for (let i = 0; i < source.length; i++) {
      const pt: CommentTimestampPoint = source[i];
      const existingIdx: number | undefined = idxBySec.get(pt.sec);
      if (existingIdx !== undefined) {
        if (out[existingIdx].label === '' && pt.label !== '') {
          out[existingIdx] = pt;
        }
        continue;
      }
      idxBySec.set(pt.sec, out.length);
      out.push(pt);
      if (out.length >= maxCount) {
        break;
      }
    }
    return out;
  }

  /** 提取评论中首个时间轴（如 03:45 或 1:02:30），无则返回 -1 */
  static extractTimestampSec(text: string, maxDurationSec: number = 0): number {
    const pts: CommentTimestampPoint[] = Format.extractTimestamps(text, maxDurationSec, 1);
    return pts.length > 0 ? pts[0].sec : -1;
  }
}
