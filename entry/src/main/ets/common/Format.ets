import { pasteboard } from '@kit.BasicServicesKit';

/**
 * 常用格式化与 B 站内容辅助工具（播放量、时长、相对时间、HTTPS 图片修复）。
 */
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
    if (widthPx > 0 && u.indexOf('@') < 0 && (u.indexOf('hdslb.com') >= 0 || u.indexOf('biliimg.com') >= 0)) {
      u = u + '@' + widthPx + 'w.webp';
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

  /** 提取评论中首个时间轴（如 03:45 或 1:02:30），无则返回 -1 */
  static extractTimestampSec(text: string): number {
    const m = text.match(/(?:(\d{1,2})[:：])?(\d{1,2})[:：](\d{2})/);
    if (m === null) {
      return -1;
    }
    const h: number = m[1] !== undefined && m[1] !== '' ? Number(m[1]) : 0;
    const min: number = Number(m[2]);
    const sec: number = Number(m[3]);
    if (!Number.isFinite(h) || !Number.isFinite(min) || !Number.isFinite(sec) || sec >= 60) {
      return -1;
    }
    return h * 3600 + min * 60 + sec;
  }
}
