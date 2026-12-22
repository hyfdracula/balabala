import { FavFolderItem } from '../../common/Types';

/**
 * 自建收藏夹属性位解析、删除权限判定、错误处理与短时防回弹抑制缓存
 * （零 HarmonyOS SDK 依赖，供 BiliFavoriteApi / FavoritesPage / FavDetailPage / MineTabPage / ListenTabPage 与 Node 单测共用）。
 *
 * B 站收藏夹 attr 位掩码约定：
 * - Bit 0 (attr & 1): 0 = 公开, 1 = 私密
 * - Bit 1 (attr & 2): 0 = 默认收藏夹（系统保护，不可重命名/删除）, 1 = 用户自建收藏夹（如常见值 22 / 23）
 */

export const API_PATH_FAV_FOLDER_ADD: string = '/x/v3/fav/folder/add';
export const API_PATH_FAV_FOLDER_EDIT: string = '/x/v3/fav/folder/edit';
export const API_PATH_FAV_FOLDER_DEL: string = '/x/v3/fav/folder/del';

/** 确认删除收藏夹后的本地防回弹抑制窗口（15 秒），抵消 B 站主从同步短暂延迟 */
export const FAV_FOLDER_DELETE_GUARD_MS: number = 15000;

export interface FavFolderActionResult {
  ok: boolean;
  code: number;
  alreadyDeleted: boolean;
  message: string;
}

/** 从收藏夹 attr 位掩码解析是否为私密收藏夹（Bit 0 === 1） */
export function isPrivateFavFolderAttr(attr?: number): boolean {
  if (attr === undefined || !Number.isFinite(attr) || attr < 0) {
    return false;
  }
  return (Math.floor(attr) & 1) === 1;
}

/** 从收藏夹 attr 位掩码解析是否为系统默认收藏夹（Bit 1 === 0） */
export function isDefaultFavFolderAttr(attr?: number): boolean {
  if (attr === undefined || !Number.isFinite(attr) || attr < 0) {
    return false;
  }
  return (Math.floor(attr) & 2) === 0;
}

/**
 * 判断收藏夹是否为系统默认收藏夹：
 * - 优先以服务端 attr 位掩码（Bit 1 === 0）为准，正确兼容被设为私密的默认收藏夹（attr=1）；
 * - 仅当旧入口未携带 attr 时，保守以标题「默认收藏夹」兜底，避免误暴露删除操作。
 */
export function isDefaultFavFolder(attr?: number, title?: string): boolean {
  if (attr !== undefined && Number.isFinite(attr) && attr >= 0) {
    return isDefaultFavFolderAttr(attr);
  }
  return (title ?? '').trim() === '默认收藏夹';
}

/** 判断指定收藏夹是否允许用户执行删除（仅本人创建的非默认收藏夹允许删除） */
export function canDeleteFavFolder(
  id: number,
  attr?: number,
  title?: string,
  readOnly: boolean = false
): boolean {
  if (readOnly) {
    return false;
  }
  const cleanId: number = Number.isFinite(id) ? Math.floor(id) : 0;
  if (cleanId <= 0) {
    return false;
  }
  return !isDefaultFavFolder(attr, title);
}

/** 名义类型便捷包装（满足 ArkTS 严格模式零 structural typing） */
export function canDeleteFavFolderItem(folder: FavFolderItem, readOnly: boolean = false): boolean {
  return canDeleteFavFolder(folder.id, folder.attr, folder.title, readOnly);
}

/** 编辑收藏夹私密开关后按位更新 attr（保留其余属性位，缺失时默认为自建夹基准值 22） */
export function applyFavFolderPrivacyBit(attr: number | undefined, isPrivate: boolean): number {
  const base: number = (attr !== undefined && Number.isFinite(attr) && attr >= 0) ? Math.floor(attr) : 22;
  return isPrivate ? (base | 1) : (base & ~1);
}

/** 判断 /x/v3/fav/folder/del 的非零响应是否属于「收藏夹已不存在」的幂等成功 */
export function isFavFolderDeleteIdempotent(code: number, message: string): boolean {
  if (code === -101 || code === -111 || code === -352 || code === -400 || code === -403 || code === -412) {
    return false;
  }
  const msg: string = message.trim();
  if (msg.indexOf('默认') >= 0) {
    return false;
  }
  if (code === 11010) {
    return true;
  }
  return msg.indexOf('收藏夹不存在') >= 0 || msg.indexOf('已删除') >= 0 || msg.indexOf('已被删除') >= 0;
}

/** 将收藏夹删除接口错误码映射为用户可读中文提示 */
export function mapFavFolderDeleteErrorMessage(code: number, statusCode: number, rawMessage: string): string {
  if (code === -101) {
    return '登录状态已过期，请重新登录';
  }
  if (code === -111) {
    return '登录校验失效，请重新登录';
  }
  if (code === -352 || code === -412 || statusCode === 412) {
    return '请求触发风控校验，请稍后重试';
  }
  const clean: string = rawMessage.trim();
  if (clean.indexOf('默认') >= 0 || code === 11005) {
    return '默认收藏夹不支持删除';
  }
  if (clean !== '') {
    return clean;
  }
  return '删除收藏夹失败，请稍后重试';
}

/** 从本地收藏夹列表中移除指定 mediaId */
export function removeFavFolderById(folders: FavFolderItem[], mediaId: number): FavFolderItem[] {
  const target: number = Number.isFinite(mediaId) ? Math.floor(mediaId) : 0;
  if (target <= 0 || folders.length === 0) {
    return folders.slice();
  }
  const out: FavFolderItem[] = [];
  for (let i = 0; i < folders.length; i++) {
    if (folders[i].id !== target) {
      out.push(folders[i]);
    }
  }
  return out;
}

/** 生成删除收藏夹的二次确认弹窗正文 */
export function buildDeleteFavFolderConfirmMessage(title: string, mediaCount: number): string {
  const cleanTitle: string = title.trim() !== '' ? title.trim() : '该收藏夹';
  const count: number = Number.isFinite(mediaCount) && mediaCount > 0 ? Math.floor(mediaCount) : 0;
  if (count > 0) {
    return '确定要删除「' + cleanTitle + '」吗？夹内 ' + String(count) + ' 个收藏记录将一并移除且无法恢复。';
  }
  return '确定要删除「' + cleanTitle + '」吗？删除后无法恢复。';
}

/**
 * 按账号隔离的「刚删除收藏夹」短时防回弹缓存：
 * 避免调用 /x/v3/fav/folder/del 成功后立刻刷新列表时，因 B 站主从同步延迟导致已删收藏夹短暂复现。
 */
export class DeletedFavFolderGuard {
  private readonly deletedAtMap: Map<string, Map<number, number>> = new Map<string, Map<number, number>>();
  private readonly ttlMs: number;

  constructor(ttlMs: number = FAV_FOLDER_DELETE_GUARD_MS) {
    this.ttlMs = Math.max(1000, Math.floor(ttlMs));
  }

  private normalizeTag(authTag: string): string {
    const clean: string = authTag.trim();
    return clean !== '' ? clean : 'default';
  }

  markDeleted(authTag: string, mediaId: number, nowMs: number = Date.now()): void {
    const id: number = Number.isFinite(mediaId) ? Math.floor(mediaId) : 0;
    if (id <= 0) {
      return;
    }
    const key: string = this.normalizeTag(authTag);
    let bucket: Map<number, number> | undefined = this.deletedAtMap.get(key);
    if (bucket === undefined) {
      bucket = new Map<number, number>();
      this.deletedAtMap.set(key, bucket);
    }
    bucket.set(id, nowMs);
  }

  isRecentlyDeleted(authTag: string, mediaId: number, nowMs: number = Date.now()): boolean {
    const id: number = Number.isFinite(mediaId) ? Math.floor(mediaId) : 0;
    if (id <= 0) {
      return false;
    }
    const key: string = this.normalizeTag(authTag);
    const bucket: Map<number, number> | undefined = this.deletedAtMap.get(key);
    if (bucket === undefined) {
      return false;
    }
    const ts: number | undefined = bucket.get(id);
    if (ts === undefined) {
      return false;
    }
    if (nowMs < ts || (nowMs - ts) >= this.ttlMs) {
      bucket.delete(id);
      if (bucket.size === 0) {
        this.deletedAtMap.delete(key);
      }
      return false;
    }
    return true;
  }

  filterFolders(authTag: string, folders: FavFolderItem[], nowMs: number = Date.now()): FavFolderItem[] {
    if (folders.length === 0) {
      return [];
    }
    const key: string = this.normalizeTag(authTag);
    const bucket: Map<number, number> | undefined = this.deletedAtMap.get(key);
    if (bucket === undefined || bucket.size === 0) {
      return folders.slice();
    }
    const out: FavFolderItem[] = [];
    for (let i = 0; i < folders.length; i++) {
      if (!this.isRecentlyDeleted(key, folders[i].id, nowMs)) {
        out.push(folders[i]);
      }
    }
    return out;
  }

  clear(authTag?: string): void {
    if (authTag === undefined) {
      this.deletedAtMap.clear();
      return;
    }
    this.deletedAtMap.delete(this.normalizeTag(authTag));
  }
}

export const sharedDeletedFavFolderGuard: DeletedFavFolderGuard = new DeletedFavFolderGuard();
