/**
 * 离线缓存视频保存到系统图库（MediaLibraryKit）的纯逻辑规则：
 * - 零 @kit.* 运行时依赖，可直接在 Node 回归单测中全量验证；
 * - 严格遵循鸿蒙 PhotoCreationConfig / CreateOptions 文件名合法性规范与 100 条/批上限；
 * - 遵循新旧体验并存原则：自动同步图库默认关闭，保留既有应用内沙箱缓存行为，由用户按需开启或手动保存。
 */

export const AUTO_SAVE_CACHE_TO_GALLERY_DEFAULT: boolean = false;

/**
 * 鸿蒙 API 20+ SaveButton 点击后临时授权有效期为 60 秒；
 * 保守按 50 秒判定有效窗口，避免边界竞态，超窗后自动降级至系统 showAssetsCreationDialog 弹窗授权。
 */
export const GALLERY_SAVE_AUTH_WINDOW_MS: number = 50000;

/** showAssetsCreationDialog 单次弹窗最多支持 100 个媒体文件 */
export const GALLERY_BATCH_MAX_PER_DIALOG: number = 100;

/** 图库视频标题最大字符数（保证三字节中文 + 分P后缀 + BV号 + .mp4 远低于 255 字节上限） */
export const GALLERY_TITLE_MAX_CHARS: number = 64;

export interface GalleryItemRef {
  bvid: string;
  cid: number;
  title: string;
  filePath: string;
  partTitle?: string;
  partIndex?: number;
  savedToGallery?: boolean;
}

export function normalizeAutoSaveCacheToGallery(raw: boolean | undefined): boolean {
  return raw === true;
}

export function isGalleryAuthWindowValid(grantedAtMs: number, nowMs: number): boolean {
  if (!Number.isFinite(grantedAtMs) || !Number.isFinite(nowMs) || grantedAtMs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - grantedAtMs;
  return elapsed >= 0 && elapsed <= GALLERY_SAVE_AUTH_WINDOW_MS;
}

export function buildOfflineCacheKey(bvid: string, cid: number): string {
  return bvid + '_' + String(cid);
}

/**
 * 清洗并生成符合鸿蒙媒体库 CreateOptions / PhotoCreationConfig 规范的视频标题（不含扩展名）：
 * - 剔除非法字符：\ / : * ? " ' ` < > | { } [ ]、控制字符、字面量代理对与连续双点 `..`；
 * - 剔除末尾常见视频扩展名（.mp4/.flv/.mkv/.mov/.webm）；
 * - 限制长度并拼入清洗后的分 P 标识与短 BV 号，防止重名冲突或 -3006 参数校验失败。
 */
export function sanitizeGalleryVideoTitle(
  rawTitle: string,
  bvid: string,
  partTitle?: string,
  partIndex?: number
): string {
  const cleanPiece = (input: string): string => {
    let s: string = input.replace(/[\uD800-\uDFFF]/g, '');
    s = s.replace(/[\u2600-\u27BF]/g, '');
    s = s.replace(/[\x00-\x1F\x7F]/g, ' ');
    s = s.replace(/[\\/:*?"'`<>|{}\[\]]/g, '_');
    while (s.indexOf('..') >= 0) {
      s = s.replace(/\.\./g, '_');
    }
    s = s.replace(/\s+/g, ' ').trim();
    s = s.replace(/\.(mp4|flv|mkv|mov|webm|m4v)$/i, '');
    s = s.replace(/^[._\s]+|[._\s]+$/g, '');
    return s;
  };

  const baseTitle: string = cleanPiece(rawTitle);
  const cleanPart: string = cleanPiece(partTitle ?? '');
  const cleanBvid: string = cleanPiece(bvid).replace(/[^A-Za-z0-9_-]/g, '').slice(0, 20);

  let combined: string = baseTitle;
  if (cleanPart !== '' && cleanPart !== baseTitle) {
    const pPrefix: string = (partIndex !== undefined && partIndex > 0) ? ('P' + String(partIndex) + '_') : '';
    combined = combined !== '' ? (combined + '_' + pPrefix + cleanPart) : (pPrefix + cleanPart);
  } else if (combined !== '' && partIndex !== undefined && partIndex > 1) {
    combined = combined + '_P' + String(partIndex);
  }

  if (combined.length > GALLERY_TITLE_MAX_CHARS) {
    combined = combined.slice(0, GALLERY_TITLE_MAX_CHARS).replace(/[._\s]+$/g, '');
  }

  if (combined === '') {
    combined = cleanBvid !== '' ? ('BalaBala_' + cleanBvid) : 'BalaBala_Video';
  } else if (cleanBvid !== '' && combined.indexOf(cleanBvid) < 0) {
    combined = combined + '_' + cleanBvid;
  }

  while (combined.indexOf('..') >= 0) {
    combined = combined.replace(/\.\./g, '_');
  }
  combined = combined.replace(/^[._\s]+|[._\s]+$/g, '');
  if (combined === '') {
    return 'BalaBala_Video';
  }
  return combined;
}

/** 校验媒体库返回的目标 URI 是否有效（排除空串以及 -3006 / -2004 / -203 等批量错误码） */
export function isValidGalleryAssetUri(uri: string): boolean {
  const trimmed: string = uri.trim();
  if (trimmed === '') {
    return false;
  }
  if (trimmed.startsWith('-')) {
    return false;
  }
  return trimmed.startsWith('file://') || trimmed.startsWith('datashare://');
}

export function isGalleryInvalidCharErrorUri(uri: string): boolean {
  return uri.trim() === '-3006';
}

export function dedupeGalleryItems<T extends GalleryItemRef>(
  items: T[],
  skipAlreadySaved: boolean
): T[] {
  const seen: Set<string> = new Set<string>();
  const out: T[] = [];
  for (let i = 0; i < items.length; i++) {
    const it: T = items[i];
    if (it.filePath.trim() === '') {
      continue;
    }
    if (skipAlreadySaved && it.savedToGallery === true) {
      continue;
    }
    const key: string = buildOfflineCacheKey(it.bvid, it.cid);
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(it);
  }
  return out;
}

export function chunkGalleryItems<T>(
  items: T[],
  chunkSize: number = GALLERY_BATCH_MAX_PER_DIALOG
): T[][] {
  const safeSize: number = Number.isFinite(chunkSize) && chunkSize >= 1
    ? Math.floor(chunkSize)
    : GALLERY_BATCH_MAX_PER_DIALOG;
  const out: T[][] = [];
  for (let i = 0; i < items.length; i += safeSize) {
    out.push(items.slice(i, i + safeSize));
  }
  return out;
}

export function buildGallerySaveSummaryText(
  savedCount: number,
  failedCount: number,
  canceled: boolean
): string {
  if (savedCount > 0 && failedCount <= 0) {
    return savedCount === 1
      ? '已保存至系统图库，可直接发送和分享'
      : ('已保存 ' + String(savedCount) + ' 个缓存视频至系统图库');
  }
  if (savedCount > 0 && failedCount > 0) {
    return '已保存 ' + String(savedCount) + ' 个视频至图库，' + String(failedCount) + ' 个失败';
  }
  if (canceled) {
    return '已取消保存到系统图库';
  }
  return '保存到系统图库失败，请稍后重试';
}

export function formatGallerySavedBadge(savedToGallery?: boolean): string {
  return savedToGallery === true ? '已存图库' : '';
}
