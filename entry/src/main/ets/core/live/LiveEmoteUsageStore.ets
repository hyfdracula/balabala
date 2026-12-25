import { LiveDanmakuEmote, LiveEmoteItem } from '../../common/Types';
import { BiliHttp } from '../net/BiliHttp';
import { PrefsStore } from '../storage/PrefsStore';
import { LiveEmoteApi } from './LiveEmoteApi';
import {
  extractLiveInlineUsageKeysFromMessage,
  LIVE_EMOTE_USAGE_MAX_ENTRIES,
  LiveEmoteUsageEntry,
  recordLiveEmoteUsageEntries,
  resolveLiveEmoteUsageKey
} from './LiveEmoteUsageHelpers';

const PICKER_DEDUP_WINDOW_MS: number = 30 * 1000;

/**
 * 直播间常用表情使用记忆管理器（按账号身份桶隔离并经 `PrefsStore` 落盘）：
 * - 统一收口点选行内小表情、发送含行内表情的直播弹幕、发送直发贴纸/房间/收藏集表情的频次记录；
 * - 内置 30 秒短时去重窗口，避免在表情面板点选小表情插入后紧接着点击“发射”被双倍计权；
 * - 维护全局 `revision` 供 `LiveEmotePickerBar` 精准按需刷新，避免面板打开期间网格原地跳位引发连点误触。
 */
export class LiveEmoteUsageStore {
  private static loadedIdentity: string = '';
  private static entries: LiveEmoteUsageEntry[] = [];
  private static revision: number = 0;
  private static recentInlinePickMs: Map<string, number> = new Map<string, number>();

  private static currentIdentity(): string {
    return BiliHttp.authIdentityTag();
  }

  private static ensureLoaded(): string {
    const id: string = LiveEmoteUsageStore.currentIdentity();
    if (LiveEmoteUsageStore.loadedIdentity !== id) {
      LiveEmoteUsageStore.loadedIdentity = id;
      LiveEmoteUsageStore.entries = PrefsStore.loadLiveEmoteUsage(id);
      LiveEmoteUsageStore.recentInlinePickMs.clear();
    }
    return id;
  }

  private static pruneRecentPickMarks(nowMs: number): void {
    const expired: string[] = [];
    LiveEmoteUsageStore.recentInlinePickMs.forEach((ts: number, k: string) => {
      if (nowMs - ts > PICKER_DEDUP_WINDOW_MS) {
        expired.push(k);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      LiveEmoteUsageStore.recentInlinePickMs.delete(expired[i]);
    }
  }

  private static commitKeys(keys: string[], nowMs: number): void {
    if (keys.length === 0) {
      return;
    }
    const id: string = LiveEmoteUsageStore.ensureLoaded();
    const next: LiveEmoteUsageEntry[] = recordLiveEmoteUsageEntries(
      LiveEmoteUsageStore.entries,
      keys,
      nowMs,
      LIVE_EMOTE_USAGE_MAX_ENTRIES
    );
    LiveEmoteUsageStore.entries = next;
    LiveEmoteUsageStore.revision += 1;
    PrefsStore.saveLiveEmoteUsage(id, next);
  }

  static getRevision(): number {
    LiveEmoteUsageStore.ensureLoaded();
    return LiveEmoteUsageStore.revision;
  }

  static getEntries(): LiveEmoteUsageEntry[] {
    LiveEmoteUsageStore.ensureLoaded();
    return LiveEmoteUsageStore.entries.slice();
  }

  /** 在表情面板点选行内小表情插入输入框时立即记录，并标记 30s 防重窗口 */
  static recordInlinePick(item: LiveEmoteItem): void {
    const key: string = resolveLiveEmoteUsageKey(item);
    if (key === '') {
      return;
    }
    const nowMs: number = Date.now();
    LiveEmoteUsageStore.ensureLoaded();
    LiveEmoteUsageStore.pruneRecentPickMarks(nowMs);
    LiveEmoteUsageStore.recentInlinePickMs.set(key, nowMs);
    LiveEmoteUsageStore.commitKeys([key], nowMs);
  }

  /** 贴纸/官方大表情/房间专属/收藏集表情发送成功后记录 */
  static recordStickerUse(item: LiveEmoteItem): void {
    const key: string = resolveLiveEmoteUsageKey(item);
    if (key === '') {
      return;
    }
    LiveEmoteUsageStore.commitKeys([key], Date.now());
  }

  /** 普通/行内弹幕发送成功后补记其中手工输入或历史草稿包含的合法行内小表情（自动跳过 30s 内已由面板点选记过的项） */
  static recordSentMessageInlineEmotes(
    roomId: number,
    message: string,
    responseInlineEmotes?: Record<string, LiveDanmakuEmote>
  ): void {
    const nowMs: number = Date.now();
    LiveEmoteUsageStore.ensureLoaded();
    LiveEmoteUsageStore.pruneRecentPickMarks(nowMs);
    const roomUrls: Record<string, string> | undefined = LiveEmoteApi.getRoomInlineUrls(roomId);
    const extracted: string[] = extractLiveInlineUsageKeysFromMessage(message, roomUrls, responseInlineEmotes);
    if (extracted.length === 0) {
      return;
    }
    const toRecord: string[] = [];
    for (let i = 0; i < extracted.length; i++) {
      const k: string = extracted[i];
      const pickedAt: number | undefined = LiveEmoteUsageStore.recentInlinePickMs.get(k);
      if (pickedAt !== undefined && (nowMs - pickedAt) <= PICKER_DEDUP_WINDOW_MS) {
        LiveEmoteUsageStore.recentInlinePickMs.delete(k);
        continue;
      }
      toRecord.push(k);
    }
    if (toRecord.length > 0) {
      LiveEmoteUsageStore.commitKeys(toRecord, nowMs);
    }
  }

  /** 清空当前账号的直播常用表情记忆 */
  static clearCurrentAccount(): void {
    const id: string = LiveEmoteUsageStore.ensureLoaded();
    LiveEmoteUsageStore.entries = [];
    LiveEmoteUsageStore.recentInlinePickMs.clear();
    LiveEmoteUsageStore.revision += 1;
    PrefsStore.clearLiveEmoteUsage(id);
  }
}
