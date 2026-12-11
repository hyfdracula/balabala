import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { CommentItem } from '../../common/Types';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';
import { md5Hex } from '../net/Md5';
import { NetUtil } from '../net/NetUtil';

const AVATAR_CACHE_SUBDIR: string = 'avatar_cache';
const MAX_CACHED_AVATARS: number = 600;
const PRUNE_TARGET_AVATARS: number = 480;
const MIN_AVATAR_BYTES: number = 64;
const MAX_AVATAR_BYTES: number = 2 * 1024 * 1024;
const PREFETCH_CONCURRENCY: number = 6;
const URL_HASH_CACHE_LIMIT: number = 800;

function isValidHttpUrl(url: string): boolean {
  return url.startsWith('https://') || url.startsWith('http://');
}

function sniffAvatarExt(buf: ArrayBuffer, contentType: string): string {
  const bytes: Uint8Array = new Uint8Array(buf);
  if (bytes.length < 4) {
    return '';
  }
  if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return 'jpg';
  }
  if (bytes.length >= 8 &&
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
    bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A) {
    return 'png';
  }
  if (bytes.length >= 12 &&
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return 'webp';
  }
  if (bytes.length >= 6 &&
    bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38 &&
    (bytes[4] === 0x37 || bytes[4] === 0x39) && bytes[5] === 0x61) {
    return 'gif';
  }
  if (bytes.length >= 12 &&
    bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const brand: string = String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]).toLowerCase();
    if (brand === 'avif' || brand === 'avis') {
      return 'avif';
    }
    if (brand === 'heic' || brand === 'heix' || brand === 'hevc' || brand === 'mif1' || brand === 'msf1') {
      return 'heic';
    }
  }
  const ct: string = contentType.toLowerCase();
  if (ct.indexOf('text/') >= 0 || ct.indexOf('application/json') >= 0 || ct.indexOf('html') >= 0) {
    return '';
  }
  if (ct.indexOf('image/webp') >= 0) {
    return 'webp';
  }
  if (ct.indexOf('image/jpeg') >= 0 || ct.indexOf('image/jpg') >= 0) {
    return 'jpg';
  }
  if (ct.indexOf('image/png') >= 0) {
    return 'png';
  }
  return '';
}

/**
 * 评论区与用户小头像轻量本地磁盘预取缓存：
 * - 复用 BiliHttp RCP 长连接池以受控并发批量预取评论头像（每张 1~4 KB）并持久化到 cacheDir/avatar_cache；
 * - 命中时 O(1) 同步返回 file:// 本地 URI，消除 ArkUI Image 冷建连慢加载与灰圈等待；
 * - 内置去重在途表与 600 张上限 LRU 淘汰，并接入统一清缓存钩子。
 */
export class AvatarCache {
  private static cacheDirPath: string = '';
  private static initialized: boolean = false;
  private static hookRegistered: boolean = false;
  private static hashToFileName: Map<string, string> = new Map<string, string>();
  private static urlToHashCache: Map<string, string> = new Map<string, string>();
  private static urlToUriCache: Map<string, string> = new Map<string, string>();
  private static inflightDownloads: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static generation: number = 0;

  private static hashUrl(url: string): string {
    const cached: string | undefined = AvatarCache.urlToHashCache.get(url);
    if (cached !== undefined) {
      return cached;
    }
    const h: string = md5Hex(url);
    if (AvatarCache.urlToHashCache.size > URL_HASH_CACHE_LIMIT) {
      AvatarCache.urlToHashCache.clear();
    }
    AvatarCache.urlToHashCache.set(url, h);
    return h;
  }

  static init(ctx: common.UIAbilityContext): void {
    AvatarCache.cacheDirPath = ctx.cacheDir + '/' + AVATAR_CACHE_SUBDIR;
    if (!AvatarCache.hookRegistered) {
      AvatarCache.hookRegistered = true;
      NetUtil.registerCacheClearHook(() => {
        AvatarCache.clearAll();
      });
    }
    AvatarCache.scanDiskFiles();
    AvatarCache.initialized = true;
  }

  private static ensureInitialized(): boolean {
    if (AvatarCache.initialized && AvatarCache.cacheDirPath !== '') {
      return true;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return false;
    }
    AvatarCache.init(ctx);
    return true;
  }

  private static ensureDirExists(): boolean {
    if (!AvatarCache.ensureInitialized()) {
      return false;
    }
    try {
      if (!fileIo.accessSync(AvatarCache.cacheDirPath)) {
        fileIo.mkdirSync(AvatarCache.cacheDirPath, true);
      }
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static scanDiskFiles(): void {
    AvatarCache.hashToFileName.clear();
    AvatarCache.urlToUriCache.clear();
    if (AvatarCache.cacheDirPath === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(AvatarCache.cacheDirPath)) {
        return;
      }
      const entries: string[] = fileIo.listFileSync(AvatarCache.cacheDirPath);
      for (let i = 0; i < entries.length; i++) {
        const name: string = entries[i];
        const full: string = AvatarCache.cacheDirPath + '/' + name;
        if (name.endsWith('.tmp')) {
          try {
            fileIo.unlinkSync(full);
          } catch (_ue) {
          }
          continue;
        }
        const dotIdx: number = name.lastIndexOf('.');
        if (dotIdx === 32) {
          const hash: string = name.substring(0, 32);
          AvatarCache.hashToFileName.set(hash, name);
        }
      }
      AvatarCache.pruneIfOverLimit();
    } catch (_e) {
    }
  }

  private static touchLru(hash: string, fileName: string): void {
    AvatarCache.hashToFileName.delete(hash);
    AvatarCache.hashToFileName.set(hash, fileName);
  }

  private static pruneIfOverLimit(): void {
    if (AvatarCache.hashToFileName.size <= MAX_CACHED_AVATARS || AvatarCache.cacheDirPath === '') {
      return;
    }
    const toRemove: string[] = [];
    const needDrop: number = AvatarCache.hashToFileName.size - PRUNE_TARGET_AVATARS;
    let dropped: number = 0;
    const keys = AvatarCache.hashToFileName.keys();
    let step: IteratorResult<string> = keys.next();
    while (!step.done && dropped < needDrop) {
      toRemove.push(step.value);
      dropped += 1;
      step = keys.next();
    }
    for (let i = 0; i < toRemove.length; i++) {
      const h: string = toRemove[i];
      const fname: string | undefined = AvatarCache.hashToFileName.get(h);
      AvatarCache.hashToFileName.delete(h);
      if (fname !== undefined) {
        try {
          fileIo.unlinkSync(AvatarCache.cacheDirPath + '/' + fname);
        } catch (_e) {
        }
      }
    }
    AvatarCache.urlToUriCache.clear();
  }

  /** O(1) 同步查询已缓存本地 file:// URI，未命中返回空串 */
  static resolveLocal(remoteUrl: string): string {
    if (remoteUrl === '' || !isValidHttpUrl(remoteUrl) || !AvatarCache.ensureInitialized()) {
      return '';
    }
    const cachedUri: string | undefined = AvatarCache.urlToUriCache.get(remoteUrl);
    if (cachedUri !== undefined) {
      return cachedUri;
    }
    const hash: string = AvatarCache.hashUrl(remoteUrl);
    const fileName: string | undefined = AvatarCache.hashToFileName.get(hash);
    if (fileName === undefined) {
      return '';
    }
    try {
      const uri: string = fileUri.getUriFromPath(AvatarCache.cacheDirPath + '/' + fileName);
      AvatarCache.touchLru(hash, fileName);
      if (AvatarCache.urlToUriCache.size > URL_HASH_CACHE_LIMIT) {
        AvatarCache.urlToUriCache.clear();
      }
      AvatarCache.urlToUriCache.set(remoteUrl, uri);
      return uri;
    } catch (_e) {
      return '';
    }
  }

  /** 确保单张头像下载并落盘，复用在途请求避免重复下载；成功返回本地 file:// URI，失败返回空串 */
  static async ensure(remoteUrl: string): Promise<string> {
    if (remoteUrl === '' || !isValidHttpUrl(remoteUrl)) {
      return '';
    }
    const existing: string = AvatarCache.resolveLocal(remoteUrl);
    if (existing !== '') {
      return existing;
    }
    if (!AvatarCache.ensureDirExists()) {
      return '';
    }
    const hash: string = AvatarCache.hashUrl(remoteUrl);
    const inflight: Promise<string> | undefined = AvatarCache.inflightDownloads.get(hash);
    if (inflight !== undefined) {
      return inflight;
    }
    const expectedGen: number = AvatarCache.generation;
    const task: Promise<string> = (async (): Promise<string> => {
      let file: fileIo.File | null = null;
      let tmpPath: string = '';
      try {
        const res: HttpBytesResult = await BiliHttp.getBytes(remoteUrl, {
          '__guest__': '1',
          'accept': 'image/webp,image/png,image/jpeg,image/*,*/*;q=0.8'
        });
        if (expectedGen !== AvatarCache.generation || !res.ok || res.data === null) {
          return '';
        }
        const byteLen: number = res.data.byteLength;
        if (byteLen < MIN_AVATAR_BYTES || byteLen > MAX_AVATAR_BYTES) {
          return '';
        }
        const ext: string = sniffAvatarExt(res.data, res.headers['content-type'] ?? '');
        if (ext === '') {
          return '';
        }
        if (!AvatarCache.ensureDirExists() || expectedGen !== AvatarCache.generation) {
          return '';
        }
        const fileName: string = hash + '.' + ext;
        const finalPath: string = AvatarCache.cacheDirPath + '/' + fileName;
        tmpPath = finalPath + '.' + String(Date.now()) + '.tmp';
        file = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
        await fileIo.write(file.fd, res.data);
        await fileIo.close(file.fd);
        file = null;
        if (expectedGen !== AvatarCache.generation) {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_ue) {
          }
          return '';
        }
        await fileIo.rename(tmpPath, finalPath);
        tmpPath = '';
        AvatarCache.touchLru(hash, fileName);
        AvatarCache.pruneIfOverLimit();
        try {
          const uri: string = fileUri.getUriFromPath(finalPath);
          AvatarCache.urlToUriCache.set(remoteUrl, uri);
          return uri;
        } catch (_fe) {
          return '';
        }
      } catch (_e) {
        if (file !== null) {
          try {
            await fileIo.close(file.fd);
          } catch (_ce) {
          }
        }
        if (tmpPath !== '') {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_ue) {
          }
        }
        return '';
      } finally {
        AvatarCache.inflightDownloads.delete(hash);
      }
    })();
    AvatarCache.inflightDownloads.set(hash, task);
    return task;
  }

  /** 以受控并发后台预热一组头像链接 */
  static prefetchUrls(urls: string[], maxCount: number = 24): void {
    if (urls.length === 0 || !AvatarCache.ensureInitialized()) {
      return;
    }
    const unique: string[] = [];
    const seen: Set<string> = new Set<string>();
    const limit: number = Math.max(1, maxCount);
    for (let i = 0; i < urls.length && unique.length < limit; i++) {
      const u: string = urls[i];
      if (!isValidHttpUrl(u) || seen.has(u)) {
        continue;
      }
      seen.add(u);
      if (AvatarCache.resolveLocal(u) !== '') {
        continue;
      }
      unique.push(u);
    }
    if (unique.length === 0) {
      return;
    }
    const gen: number = AvatarCache.generation;
    let cursor: number = 0;
    const workerCount: number = Math.min(PREFETCH_CONCURRENCY, unique.length);
    for (let w = 0; w < workerCount; w++) {
      void (async (): Promise<void> => {
        while (cursor < unique.length && gen === AvatarCache.generation) {
          const idx: number = cursor;
          cursor += 1;
          await AvatarCache.ensure(unique[idx]);
        }
      })();
    }
  }

  /** 评论分页或楼中楼返回后立即后台预取用户头像（同时顺带预热前几条预览子回复头像） */
  static prefetchComments(items: CommentItem[], maxCount: number = 24): void {
    if (items.length === 0) {
      return;
    }
    const urls: string[] = [];
    for (let i = 0; i < items.length && urls.length < maxCount; i++) {
      const c: CommentItem = items[i];
      if (c.avatar !== '') {
        urls.push(c.avatar);
      }
    }
    for (let i = 0; i < items.length && urls.length < maxCount; i++) {
      const subs: CommentItem[] = items[i].subReplies;
      for (let j = 0; j < subs.length && urls.length < maxCount; j++) {
        if (subs[j].avatar !== '') {
          urls.push(subs[j].avatar);
        }
      }
    }
    AvatarCache.prefetchUrls(urls, maxCount);
  }

  static invalidate(remoteUrl: string): void {
    if (remoteUrl === '') {
      return;
    }
    AvatarCache.urlToUriCache.delete(remoteUrl);
    const hash: string = AvatarCache.hashUrl(remoteUrl);
    const fileName: string | undefined = AvatarCache.hashToFileName.get(hash);
    if (fileName !== undefined) {
      AvatarCache.hashToFileName.delete(hash);
      if (AvatarCache.cacheDirPath !== '') {
        try {
          fileIo.unlinkSync(AvatarCache.cacheDirPath + '/' + fileName);
        } catch (_e) {
        }
      }
    }
  }

  static clearAll(): void {
    AvatarCache.generation += 1;
    AvatarCache.hashToFileName.clear();
    AvatarCache.urlToHashCache.clear();
    AvatarCache.urlToUriCache.clear();
    AvatarCache.inflightDownloads.clear();
    if (AvatarCache.cacheDirPath === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(AvatarCache.cacheDirPath)) {
        return;
      }
      const entries: string[] = fileIo.listFileSync(AvatarCache.cacheDirPath);
      for (let i = 0; i < entries.length; i++) {
        try {
          fileIo.unlinkSync(AvatarCache.cacheDirPath + '/' + entries[i]);
        } catch (_ue) {
        }
      }
    } catch (_e) {
    }
  }
}
