import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { EmoteTokenSourceRegistry, normalizeEmoteSourceKey } from '../../common/EmoteInputCodec';
import { EmoteItem, LiveEmoteItem } from '../../common/Types';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';
import { md5Hex } from '../net/Md5';
import { NetUtil } from '../net/NetUtil';

const EMOTE_CACHE_SUBDIR: string = 'emote_cache';
const MAX_CACHED_EMOTES: number = 500;
const PRUNE_TARGET_EMOTES: number = 400;
const MIN_EMOTE_BYTES: number = 64;
const MAX_EMOTE_BYTES: number = 2 * 1024 * 1024;
const PREFETCH_CONCURRENCY: number = 6;
const HASH_CACHE_LIMIT: number = 1000;

function isValidHttpUrl(url: string): boolean {
  return url.startsWith('https://') || url.startsWith('http://');
}

function sniffEmoteExt(buf: ArrayBuffer, contentType: string): string {
  const bytes: Uint8Array = new Uint8Array(buf);
  if (bytes.length < 4) {
    return '';
  }
  if (bytes.length >= 8 &&
    bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
    bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A) {
    return 'png';
  }
  if (bytes.length >= 6 &&
    bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38 &&
    (bytes[4] === 0x37 || bytes[4] === 0x39) && bytes[5] === 0x61) {
    return 'gif';
  }
  if (bytes.length >= 12 &&
    bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return 'webp';
  }
  if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
    return 'jpg';
  }
  const ct: string = contentType.toLowerCase();
  if (ct.indexOf('text/') >= 0 || ct.indexOf('application/json') >= 0 || ct.indexOf('html') >= 0) {
    return '';
  }
  if (ct.indexOf('image/png') >= 0) {
    return 'png';
  }
  if (ct.indexOf('image/gif') >= 0) {
    return 'gif';
  }
  if (ct.indexOf('image/webp') >= 0) {
    return 'webp';
  }
  if (ct.indexOf('image/jpeg') >= 0 || ct.indexOf('image/jpg') >= 0) {
    return 'jpg';
  }
  return '';
}

/**
 * 富文本表情输入框专用本地磁盘图片缓存：
 * - ArkUI `RichEditorController.addImageSpan` 为同步 API，官方明确要求避免直接传入网络 URL 以防弱网阻塞 UI 线程；
 * - 本缓存复用 `BiliHttp` RCP 连接池预取表情面板可见项并持久化至 `cacheDir/emote_cache`，命中时 O(1) 同步返回
 *   `file://<bundleName>/...` 沙箱 URI；
 * - 内置 `EmoteTokenSourceRegistry` 双向索引，若极少数不同表情码共享同一 URL，则自动按 `token|url` 分片落盘保证 1:1 可逆。
 */
export class EmoteImageCache {
  private static cacheDirPath: string = '';
  private static initialized: boolean = false;
  private static hookRegistered: boolean = false;
  private static hashToFileName: Map<string, string> = new Map<string, string>();
  private static keyToHashCache: Map<string, string> = new Map<string, string>();
  private static keyToUriCache: Map<string, string> = new Map<string, string>();
  private static inflightDownloads: Map<string, Promise<string>> = new Map<string, Promise<string>>();
  private static registry: EmoteTokenSourceRegistry = new EmoteTokenSourceRegistry();
  private static generation: number = 0;

  private static hashKey(rawKey: string): string {
    const cached: string | undefined = EmoteImageCache.keyToHashCache.get(rawKey);
    if (cached !== undefined) {
      return cached;
    }
    const h: string = md5Hex(rawKey);
    if (EmoteImageCache.keyToHashCache.size > HASH_CACHE_LIMIT) {
      EmoteImageCache.keyToHashCache.clear();
    }
    EmoteImageCache.keyToHashCache.set(rawKey, h);
    return h;
  }

  private static resolveCacheKey(normUrl: string, token: string): string {
    if (token === '') {
      return normUrl;
    }
    const baseUri: string | undefined = EmoteImageCache.keyToUriCache.get(normUrl);
    if (baseUri !== undefined && EmoteImageCache.registry.hasDifferentTokenForSource(baseUri, token)) {
      return token + '|' + normUrl;
    }
    const baseHash: string = EmoteImageCache.hashKey(normUrl);
    const existingName: string | undefined = EmoteImageCache.hashToFileName.get(baseHash);
    if (existingName !== undefined && EmoteImageCache.cacheDirPath !== '') {
      try {
        const uri: string = fileUri.getUriFromPath(EmoteImageCache.cacheDirPath + '/' + existingName);
        if (EmoteImageCache.registry.hasDifferentTokenForSource(uri, token)) {
          return token + '|' + normUrl;
        }
      } catch (_e) {
      }
    }
    return normUrl;
  }

  static init(ctx: common.UIAbilityContext): void {
    EmoteImageCache.cacheDirPath = ctx.cacheDir + '/' + EMOTE_CACHE_SUBDIR;
    if (!EmoteImageCache.hookRegistered) {
      EmoteImageCache.hookRegistered = true;
      NetUtil.registerCacheClearHook(() => {
        EmoteImageCache.clearAll();
      });
    }
    EmoteImageCache.scanDiskFiles();
    EmoteImageCache.initialized = true;
  }

  private static ensureInitialized(): boolean {
    if (EmoteImageCache.initialized && EmoteImageCache.cacheDirPath !== '') {
      return true;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return false;
    }
    EmoteImageCache.init(ctx);
    return true;
  }

  private static ensureDirExists(): boolean {
    if (!EmoteImageCache.ensureInitialized()) {
      return false;
    }
    try {
      if (!fileIo.accessSync(EmoteImageCache.cacheDirPath)) {
        fileIo.mkdirSync(EmoteImageCache.cacheDirPath, true);
      }
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static scanDiskFiles(): void {
    EmoteImageCache.hashToFileName.clear();
    EmoteImageCache.keyToUriCache.clear();
    if (EmoteImageCache.cacheDirPath === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(EmoteImageCache.cacheDirPath)) {
        return;
      }
      const entries: string[] = fileIo.listFileSync(EmoteImageCache.cacheDirPath);
      for (let i = 0; i < entries.length; i++) {
        const name: string = entries[i];
        const full: string = EmoteImageCache.cacheDirPath + '/' + name;
        if (name.endsWith('.tmp')) {
          try {
            fileIo.unlinkSync(full);
          } catch (_ue) {
          }
          continue;
        }
        const dotIdx: number = name.lastIndexOf('.');
        if (dotIdx === 32) {
          EmoteImageCache.hashToFileName.set(name.substring(0, 32), name);
        }
      }
      EmoteImageCache.pruneIfOverLimit();
    } catch (_e) {
    }
  }

  private static touchLru(hash: string, fileName: string): void {
    EmoteImageCache.hashToFileName.delete(hash);
    EmoteImageCache.hashToFileName.set(hash, fileName);
  }

  private static pruneIfOverLimit(): void {
    if (EmoteImageCache.hashToFileName.size <= MAX_CACHED_EMOTES || EmoteImageCache.cacheDirPath === '') {
      return;
    }
    const toRemove: string[] = [];
    const needDrop: number = EmoteImageCache.hashToFileName.size - PRUNE_TARGET_EMOTES;
    let dropped: number = 0;
    const keys = EmoteImageCache.hashToFileName.keys();
    let step: IteratorResult<string> = keys.next();
    while (!step.done && dropped < needDrop) {
      toRemove.push(step.value);
      dropped += 1;
      step = keys.next();
    }
    for (let i = 0; i < toRemove.length; i++) {
      const h: string = toRemove[i];
      const fname: string | undefined = EmoteImageCache.hashToFileName.get(h);
      EmoteImageCache.hashToFileName.delete(h);
      if (fname !== undefined) {
        try {
          fileIo.unlinkSync(EmoteImageCache.cacheDirPath + '/' + fname);
        } catch (_e) {
        }
      }
    }
    EmoteImageCache.keyToUriCache.clear();
  }

  static registerTokenSource(token: string, source: string, remoteUrl?: string): void {
    EmoteImageCache.registry.register(token, source, remoteUrl);
  }

  static resolveTokenBySource(source: string, fallback?: (src: string) => string): string {
    return EmoteImageCache.registry.resolveToken(source, fallback);
  }

  /** O(1) 同步查询已落盘的 `file://` URI，未命中返回空串 */
  static resolveLocal(remoteUrl: string, token: string = ''): string {
    const normUrl: string = normalizeEmoteSourceKey(remoteUrl);
    if (normUrl === '' || !isValidHttpUrl(normUrl) || !EmoteImageCache.ensureInitialized()) {
      return '';
    }
    const cacheKey: string = EmoteImageCache.resolveCacheKey(normUrl, token);
    const cachedUri: string | undefined = EmoteImageCache.keyToUriCache.get(cacheKey);
    if (cachedUri !== undefined) {
      if (token !== '') {
        EmoteImageCache.registry.register(token, cachedUri, normUrl);
      }
      return cachedUri;
    }
    const hash: string = EmoteImageCache.hashKey(cacheKey);
    const fileName: string | undefined = EmoteImageCache.hashToFileName.get(hash);
    if (fileName === undefined) {
      return '';
    }
    try {
      const uri: string = fileUri.getUriFromPath(EmoteImageCache.cacheDirPath + '/' + fileName);
      EmoteImageCache.touchLru(hash, fileName);
      if (EmoteImageCache.keyToUriCache.size > HASH_CACHE_LIMIT) {
        EmoteImageCache.keyToUriCache.clear();
      }
      EmoteImageCache.keyToUriCache.set(cacheKey, uri);
      if (token !== '') {
        EmoteImageCache.registry.register(token, uri, normUrl);
      }
      return uri;
    } catch (_e) {
      return '';
    }
  }

  /** 确保单张表情图片落盘并返回本地 `file://` URI；失败返回空串 */
  static async ensure(remoteUrl: string, token: string = ''): Promise<string> {
    const normUrl: string = normalizeEmoteSourceKey(remoteUrl);
    if (normUrl === '' || !isValidHttpUrl(normUrl)) {
      return '';
    }
    const existing: string = EmoteImageCache.resolveLocal(normUrl, token);
    if (existing !== '') {
      return existing;
    }
    if (!EmoteImageCache.ensureDirExists()) {
      return '';
    }
    const cacheKey: string = EmoteImageCache.resolveCacheKey(normUrl, token);
    const hash: string = EmoteImageCache.hashKey(cacheKey);
    const inflight: Promise<string> | undefined = EmoteImageCache.inflightDownloads.get(hash);
    if (inflight !== undefined) {
      const uri: string = await inflight;
      if (uri !== '' && token !== '') {
        EmoteImageCache.registry.register(token, uri, normUrl);
      }
      return uri;
    }
    const expectedGen: number = EmoteImageCache.generation;
    const task: Promise<string> = (async (): Promise<string> => {
      let file: fileIo.File | null = null;
      let tmpPath: string = '';
      try {
        const res: HttpBytesResult = await BiliHttp.getBytes(normUrl, {
          '__guest__': '1',
          'accept': 'image/png,image/webp,image/gif,image/jpeg,image/*,*/*;q=0.8'
        });
        if (expectedGen !== EmoteImageCache.generation || !res.ok || res.data === null) {
          return '';
        }
        const byteLen: number = res.data.byteLength;
        if (byteLen < MIN_EMOTE_BYTES || byteLen > MAX_EMOTE_BYTES) {
          return '';
        }
        const ext: string = sniffEmoteExt(res.data, res.headers['content-type'] ?? '');
        if (ext === '') {
          return '';
        }
        if (!EmoteImageCache.ensureDirExists() || expectedGen !== EmoteImageCache.generation) {
          return '';
        }
        const fileName: string = hash + '.' + ext;
        const finalPath: string = EmoteImageCache.cacheDirPath + '/' + fileName;
        tmpPath = finalPath + '.' + String(Date.now()) + '.tmp';
        file = await fileIo.open(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
        await fileIo.write(file.fd, res.data);
        await fileIo.close(file.fd);
        file = null;
        if (expectedGen !== EmoteImageCache.generation) {
          try {
            fileIo.unlinkSync(tmpPath);
          } catch (_ue) {
          }
          return '';
        }
        await fileIo.rename(tmpPath, finalPath);
        tmpPath = '';
        EmoteImageCache.touchLru(hash, fileName);
        EmoteImageCache.pruneIfOverLimit();
        try {
          const uri: string = fileUri.getUriFromPath(finalPath);
          EmoteImageCache.keyToUriCache.set(cacheKey, uri);
          if (token !== '') {
            EmoteImageCache.registry.register(token, uri, normUrl);
          }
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
        EmoteImageCache.inflightDownloads.delete(hash);
      }
    })();
    EmoteImageCache.inflightDownloads.set(hash, task);
    return task;
  }

  /** 预热评论/私信表情面板当前分组表情图片到本地磁盘 */
  static prefetchEmotes(items: EmoteItem[], maxCount: number = 36): void {
    if (items.length === 0 || !EmoteImageCache.ensureInitialized()) {
      return;
    }
    const queue: EmoteItem[] = [];
    const seen: Set<string> = new Set<string>();
    const limit: number = Math.max(1, maxCount);
    for (let i = 0; i < items.length && queue.length < limit; i++) {
      const em: EmoteItem = items[i];
      const u: string = normalizeEmoteSourceKey(em.url);
      if (!isValidHttpUrl(u) || seen.has(em.text + '|' + u)) {
        continue;
      }
      seen.add(em.text + '|' + u);
      if (EmoteImageCache.resolveLocal(u, em.text) !== '') {
        continue;
      }
      queue.push(em);
    }
    if (queue.length === 0) {
      return;
    }
    const gen: number = EmoteImageCache.generation;
    let cursor: number = 0;
    const workers: number = Math.min(PREFETCH_CONCURRENCY, queue.length);
    for (let w = 0; w < workers; w++) {
      void (async (): Promise<void> => {
        while (cursor < queue.length && gen === EmoteImageCache.generation) {
          const idx: number = cursor;
          cursor += 1;
          const item: EmoteItem = queue[idx];
          await EmoteImageCache.ensure(item.url, item.text);
        }
      })();
    }
  }

  /** 预热直播间行内小表情图片到本地磁盘 */
  static prefetchLiveInlineEmotes(items: LiveEmoteItem[], maxCount: number = 36): void {
    if (items.length === 0 || !EmoteImageCache.ensureInitialized()) {
      return;
    }
    const converted: EmoteItem[] = [];
    for (let i = 0; i < items.length && converted.length < maxCount; i++) {
      const it: LiveEmoteItem = items[i];
      if (it.emoji !== '' && it.url !== '') {
        converted.push({ text: it.emoji, url: it.url, pkgName: '' });
      }
    }
    EmoteImageCache.prefetchEmotes(converted, maxCount);
  }

  static clearAll(): void {
    EmoteImageCache.generation += 1;
    EmoteImageCache.hashToFileName.clear();
    EmoteImageCache.keyToHashCache.clear();
    EmoteImageCache.keyToUriCache.clear();
    EmoteImageCache.inflightDownloads.clear();
    if (EmoteImageCache.cacheDirPath === '') {
      return;
    }
    try {
      if (!fileIo.accessSync(EmoteImageCache.cacheDirPath)) {
        return;
      }
      const entries: string[] = fileIo.listFileSync(EmoteImageCache.cacheDirPath);
      for (let i = 0; i < entries.length; i++) {
        try {
          fileIo.unlinkSync(EmoteImageCache.cacheDirPath + '/' + entries[i]);
        } catch (_ue) {
        }
      }
    } catch (_e) {
    }
  }
}
