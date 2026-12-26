import { common, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../common/AppCtx';
import {
  extractSafeHomeSnapshotCard,
  resolveRuntimeBundleName,
  SafeHomeSnapshotCard
} from '../common/StartupResiliencePolicy';
import { VideoCardItem } from '../common/Types';
import { PrefsStore } from '../core/storage/PrefsStore';
import { SearchHotItem } from '../feature/search/SearchHotRules';
import { WidgetDataStore } from './WidgetDataStore';
import { WidgetNetFetcher } from './WidgetNetFetcher';
import {
  buildOpenFormManagerSpec,
  createEmptyWidgetSnapshot,
  normalizeWidgetCoverUrl,
  normalizeWidgetDataSource,
  normalizeWidgetDimension,
  normalizeWidgetFormName,
  selectWidgetVideosForOffset,
  visibleVideoCountForDimension,
  WIDGET_DATA_SOURCE_POPULAR,
  WIDGET_DIM_2X4,
  WIDGET_FORM_QUICK,
  WIDGET_FORM_RCMD,
  WIDGET_MAX_HOT_ITEMS,
  WIDGET_MAX_POOL_VIDEOS,
  WidgetDataSource,
  WidgetFormManagerSpec,
  WidgetFormRecord,
  WidgetHotItem,
  WidgetSnapshot,
  WidgetVideoItem
} from './WidgetProtocol';

const TAG: string = 'BalaWidgetSync';
const DOMAIN: number = 0x0000;
const SYNC_THROTTLE_MS: number = 1200;

export interface PublishedWidgetSummary {
  totalCount: number;
  rcmdCount: number;
  quickCount: number;
  records: WidgetFormRecord[];
}

export interface OpenFormManagerResult {
  ok: boolean;
  message: string;
}

/**
 * 主应用侧桌面卡片同步桥接器（运行于 UIAbility 进程）：
 * - 将首页推荐流（已过 HomeFilterEngine 过滤）与搜索页实时热搜静默写入共享沙箱快照，
 *   并通过 `formProvider.getPublishedRunningFormInfos` + `formProvider.updateForm` 主动刷新所有已加桌卡片；
 * - 封装 API 18+ `formProvider.openFormManager` 应用内一键拉起系统卡片加桌预览页；
 * - 全程带节流与异常兜底，不阻塞主线程，不影响首页滑动与播放器性能。
 */
export class WidgetSyncBridge {
  private static hostCtx: common.Context | null = null;
  private static syncTimer: number = -1;
  private static syncInFlight: boolean = false;
  private static pendingHomeVideos: VideoCardItem[] | null = null;
  private static pendingHotItems: SearchHotItem[] | null = null;
  private static lastPushAtMs: number = 0;

  static init(ctx: common.Context): void {
    try {
      WidgetSyncBridge.hostCtx = ctx;
      const mode: WidgetDataSource = normalizeWidgetDataSource(PrefsStore.settings().widgetDataSource);
      WidgetDataStore.saveDataSourcePref(ctx, mode);
      PrefsStore.setHomeSnapshotSyncHook((items: VideoCardItem[]) => {
        WidgetSyncBridge.scheduleSyncHomeVideos(items);
      });
      const existingSnap: WidgetSnapshot = WidgetDataStore.loadSnapshot(ctx);
      if (existingSnap.videos.length === 0) {
        const homeSnap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
        if (homeSnap.length > 0 && mode !== WIDGET_DATA_SOURCE_POPULAR) {
          WidgetSyncBridge.scheduleSyncHomeVideos(homeSnap);
        }
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'init failed code=%{public}d msg=%{public}s', err.code ?? -1, err.message ?? '');
    }
  }

  static dispose(): void {
    if (WidgetSyncBridge.syncTimer >= 0) {
      clearTimeout(WidgetSyncBridge.syncTimer);
      WidgetSyncBridge.syncTimer = -1;
    }
    WidgetSyncBridge.pendingHomeVideos = null;
    WidgetSyncBridge.pendingHotItems = null;
    WidgetSyncBridge.hostCtx = null;
    PrefsStore.setHomeSnapshotSyncHook(null);
  }

  static onDataSourceChanged(mode: WidgetDataSource): void {
    const ctx: common.Context | null = WidgetSyncBridge.hostCtx;
    if (ctx === null) {
      return;
    }
    const cleanMode: WidgetDataSource = normalizeWidgetDataSource(mode);
    WidgetDataStore.saveDataSourcePref(ctx, cleanMode);
    if (cleanMode === WIDGET_DATA_SOURCE_POPULAR) {
      void WidgetSyncBridge.refreshAllPublishedWidgets(true);
    } else {
      const homeSnap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
      if (homeSnap.length > 0) {
        WidgetSyncBridge.scheduleSyncHomeVideos(homeSnap);
      } else {
        void WidgetSyncBridge.refreshAllPublishedWidgets(false);
      }
    }
  }

  static scheduleSyncHomeVideos(items: VideoCardItem[]): void {
    if (WidgetSyncBridge.hostCtx === null || items.length === 0) {
      return;
    }
    const prefMode: WidgetDataSource = normalizeWidgetDataSource(PrefsStore.settings().widgetDataSource);
    if (prefMode === WIDGET_DATA_SOURCE_POPULAR) {
      return;
    }
    WidgetSyncBridge.pendingHomeVideos = items.slice(0, WIDGET_MAX_POOL_VIDEOS);
    WidgetSyncBridge.armDebouncedFlush();
  }

  static scheduleSyncHotSearch(items: SearchHotItem[]): void {
    if (WidgetSyncBridge.hostCtx === null || items.length === 0) {
      return;
    }
    WidgetSyncBridge.pendingHotItems = items.slice(0, WIDGET_MAX_HOT_ITEMS);
    WidgetSyncBridge.armDebouncedFlush();
  }

  private static armDebouncedFlush(): void {
    if (WidgetSyncBridge.syncTimer >= 0) {
      return;
    }
    const elapsed: number = Date.now() - WidgetSyncBridge.lastPushAtMs;
    const delay: number = elapsed >= SYNC_THROTTLE_MS ? 220 : (SYNC_THROTTLE_MS - elapsed);
    WidgetSyncBridge.syncTimer = setTimeout(() => {
      WidgetSyncBridge.syncTimer = -1;
      void WidgetSyncBridge.flushPendingSync();
    }, delay);
  }

  private static convertHomeVideos(items: VideoCardItem[]): WidgetVideoItem[] {
    const out: WidgetVideoItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < items.length && out.length < WIDGET_MAX_POOL_VIDEOS; i++) {
      const safe: SafeHomeSnapshotCard | null = extractSafeHomeSnapshotCard(items[i] as Object);
      if (safe === null || seen.has(safe.bvid)) {
        continue;
      }
      seen.add(safe.bvid);
      out.push({
        bvid: safe.bvid,
        aid: safe.aid,
        cid: safe.cid,
        title: safe.title,
        ownerName: safe.ownerName,
        coverUrl: normalizeWidgetCoverUrl(safe.cover),
        viewCount: safe.viewCount,
        durationSec: safe.duration,
        badge: safe.badgeText !== '' ? safe.badgeText : safe.tname
      });
    }
    return out;
  }

  private static convertHotItems(items: SearchHotItem[]): WidgetHotItem[] {
    const out: WidgetHotItem[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < items.length && out.length < WIDGET_MAX_HOT_ITEMS; i++) {
      const it: SearchHotItem | undefined | null = items[i];
      if (it === null || it === undefined) {
        continue;
      }
      const rawKw: string = typeof it.keyword === 'string' ? it.keyword.trim() : '';
      const rawShow: string = typeof it.showName === 'string' ? it.showName.trim() : '';
      const rawIcon: string = typeof it.icon === 'string' ? it.icon.toLowerCase() : '';
      const kw: string = rawKw !== '' ? rawKw : rawShow;
      const show: string = rawShow !== '' ? rawShow : kw;
      if (kw === '' || seen.has(kw)) {
        continue;
      }
      seen.add(kw);
      let badge: string = '';
      if (rawIcon.indexOf('hot') >= 0) {
        badge = '热';
      } else if (rawIcon.indexOf('new') >= 0) {
        badge = '新';
      } else if (out.length < 2) {
        badge = '热';
      }
      out.push({
        keyword: kw,
        showName: show,
        badge: badge
      });
    }
    return out;
  }

  private static async flushPendingSync(): Promise<void> {
    const ctx: common.Context | null = WidgetSyncBridge.hostCtx;
    if (ctx === null || WidgetSyncBridge.syncInFlight) {
      return;
    }
    const homeRaw: VideoCardItem[] | null = WidgetSyncBridge.pendingHomeVideos;
    const hotRaw: SearchHotItem[] | null = WidgetSyncBridge.pendingHotItems;
    WidgetSyncBridge.pendingHomeVideos = null;
    WidgetSyncBridge.pendingHotItems = null;
    if (homeRaw === null && hotRaw === null) {
      return;
    }

    WidgetSyncBridge.syncInFlight = true;
    try {
      const cur: WidgetSnapshot = WidgetDataStore.loadSnapshot(ctx);
      let nextVideos: WidgetVideoItem[] = cur.videos;
      let nextSource: WidgetDataSource = cur.sourceMode;
      let videosChanged: boolean = false;
      if (homeRaw !== null) {
        const converted: WidgetVideoItem[] = WidgetSyncBridge.convertHomeVideos(homeRaw);
        if (converted.length > 0) {
          nextVideos = converted;
          nextSource = 'auto';
          videosChanged = true;
        }
      }
      let nextHots: WidgetHotItem[] = cur.hotItems;
      let hotsChanged: boolean = false;
      if (hotRaw !== null) {
        const convertedHots: WidgetHotItem[] = WidgetSyncBridge.convertHotItems(hotRaw);
        if (convertedHots.length > 0) {
          nextHots = convertedHots;
          hotsChanged = true;
        }
      }

      if (!videosChanged && !hotsChanged) {
        return;
      }

      const nextSnap: WidgetSnapshot = {
        version: cur.version,
        updatedAtMs: Date.now(),
        sourceMode: nextSource,
        videos: nextVideos,
        hotItems: nextHots
      };
      WidgetDataStore.saveSnapshot(ctx, nextSnap);
      WidgetSyncBridge.lastPushAtMs = Date.now();

      const summary: PublishedWidgetSummary = await WidgetSyncBridge.listPublishedWidgets();
      if (summary.totalCount === 0) {
        // 即使尚未加桌，预拉首张缩略图确保用户在系统卡片管理页首次预览即带实图
        if (videosChanged && nextVideos.length > 0) {
          await WidgetNetFetcher.downloadCoversForVideos(ctx, nextVideos, 3);
        }
        return;
      }

      if (videosChanged && summary.rcmdCount > 0 && nextVideos.length > 0) {
        await WidgetNetFetcher.downloadCoversForVideos(ctx, nextVideos, 3);
      }

      for (let i = 0; i < summary.records.length; i++) {
        const rec: WidgetFormRecord = summary.records[i];
        if (rec.formName === WIDGET_FORM_RCMD && videosChanged) {
          await WidgetDataStore.pushFormUpdate(ctx, rec.formId, WIDGET_FORM_RCMD, rec.dimension, nextSnap, 0, false);
        } else if (rec.formName === WIDGET_FORM_QUICK && hotsChanged) {
          await WidgetDataStore.pushFormUpdate(ctx, rec.formId, WIDGET_FORM_QUICK, rec.dimension, nextSnap, 0, false);
        }
      }
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'flushPendingSync err code=%{public}d msg=%{public}s', err.code ?? -1, err.message ?? '');
    } finally {
      WidgetSyncBridge.syncInFlight = false;
      if (WidgetSyncBridge.pendingHomeVideos !== null || WidgetSyncBridge.pendingHotItems !== null) {
        WidgetSyncBridge.armDebouncedFlush();
      }
    }
  }

  static async listPublishedWidgets(): Promise<PublishedWidgetSummary> {
    const ctx: common.Context | null = WidgetSyncBridge.hostCtx;
    if (ctx === null) {
      return { totalCount: 0, rcmdCount: 0, quickCount: 0, records: [] };
    }
    const storedMap: Map<string, WidgetFormRecord> = new Map<string, WidgetFormRecord>();
    const stored: WidgetFormRecord[] = WidgetDataStore.loadFormRecords(ctx);
    for (let i = 0; i < stored.length; i++) {
      storedMap.set(stored[i].formId, stored[i]);
    }

    let records: WidgetFormRecord[] = [];
    try {
      const running: formInfo.RunningFormInfo[] = await formProvider.getPublishedRunningFormInfos();
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < running.length; i++) {
        const info: formInfo.RunningFormInfo = running[i];
        const fid: string = String(info.formId ?? '').trim();
        if (fid === '' || seen.has(fid)) {
          continue;
        }
        seen.add(fid);
        const prev: WidgetFormRecord | undefined = storedMap.get(fid);
        records.push({
          formId: fid,
          formName: normalizeWidgetFormName(info.formName),
          dimension: normalizeWidgetDimension(info.dimension, prev !== undefined ? prev.dimension : WIDGET_DIM_2X4),
          pageOffset: prev !== undefined ? prev.pageOffset : 0,
          updatedAtMs: prev !== undefined ? prev.updatedAtMs : Date.now()
        });
      }
      WidgetDataStore.saveFormRecords(ctx, records);
    } catch (_e) {
      records = stored;
    }

    let rcmdCount: number = 0;
    let quickCount: number = 0;
    for (let i = 0; i < records.length; i++) {
      if (records[i].formName === WIDGET_FORM_QUICK) {
        quickCount += 1;
      } else {
        rcmdCount += 1;
      }
    }
    return {
      totalCount: records.length,
      rcmdCount: rcmdCount,
      quickCount: quickCount,
      records: records
    };
  }

  static loadPreviewSnapshot(): WidgetSnapshot {
    const ctx: common.Context | null = WidgetSyncBridge.hostCtx;
    if (ctx === null) {
      return createEmptyWidgetSnapshot();
    }
    return WidgetDataStore.loadSnapshot(ctx);
  }

  /**
   * 立即刷新本地快照并推送至所有已加桌卡片（供设置页「立即刷新桌面卡片」与数据源切换使用）。
   */
  static async refreshAllPublishedWidgets(forceNetwork: boolean): Promise<number> {
    const ctx: common.Context | null = WidgetSyncBridge.hostCtx;
    if (ctx === null) {
      return 0;
    }
    const prefMode: WidgetDataSource = normalizeWidgetDataSource(PrefsStore.settings().widgetDataSource);
    WidgetDataStore.saveDataSourcePref(ctx, prefMode);

    let snap: WidgetSnapshot = WidgetDataStore.loadSnapshot(ctx);
    let nextVideos: WidgetVideoItem[] = snap.videos;
    let nextSource: WidgetDataSource = prefMode;

    if (prefMode === WIDGET_DATA_SOURCE_POPULAR) {
      const pop: WidgetVideoItem[] = await WidgetNetFetcher.fetchPopularVideos();
      if (pop.length > 0) {
        nextVideos = pop;
      }
    } else if (forceNetwork || nextVideos.length === 0) {
      const homeSnap: VideoCardItem[] = PrefsStore.loadHomeSnapshot();
      const fromHome: WidgetVideoItem[] = WidgetSyncBridge.convertHomeVideos(homeSnap);
      if (fromHome.length > 0 && !forceNetwork) {
        nextVideos = fromHome;
        nextSource = 'auto';
      } else {
        const pop: WidgetVideoItem[] = await WidgetNetFetcher.fetchPopularVideos();
        if (pop.length > 0) {
          nextVideos = pop;
          nextSource = fromHome.length > 0 ? 'auto' : 'popular';
        } else if (fromHome.length > 0) {
          nextVideos = fromHome;
          nextSource = 'auto';
        }
      }
    }

    let nextHots: WidgetHotItem[] = snap.hotItems;
    if (forceNetwork || nextHots.length === 0) {
      const hots: WidgetHotItem[] = await WidgetNetFetcher.fetchHotSearch();
      if (hots.length > 0) {
        nextHots = hots;
      }
    }

    snap = {
      version: snap.version,
      updatedAtMs: Date.now(),
      sourceMode: nextSource,
      videos: nextVideos,
      hotItems: nextHots
    };
    WidgetDataStore.saveSnapshot(ctx, snap);

    if (nextVideos.length > 0) {
      await WidgetNetFetcher.downloadCoversForVideos(ctx, nextVideos, 3);
    }

    const summary: PublishedWidgetSummary = await WidgetSyncBridge.listPublishedWidgets();
    let updatedCount: number = 0;
    for (let i = 0; i < summary.records.length; i++) {
      const rec: WidgetFormRecord = summary.records[i];
      if (rec.formName === WIDGET_FORM_RCMD && nextVideos.length > 0) {
        const visible: WidgetVideoItem[] = selectWidgetVideosForOffset(
          nextVideos,
          0,
          visibleVideoCountForDimension(rec.dimension)
        );
        await WidgetNetFetcher.downloadCoversForVideos(ctx, visible, visible.length);
      }
      const ok: boolean = await WidgetDataStore.pushFormUpdate(
        ctx,
        rec.formId,
        rec.formName,
        rec.dimension,
        snap,
        0,
        false
      );
      if (ok) {
        updatedCount += 1;
      }
    }
    return updatedCount;
  }

  /** 调用鸿蒙 Form Kit API 18+ `openFormManager` 一键拉起系统卡片加桌预览页 */
  static openSystemFormManager(formName: string, dimensionStr: string): OpenFormManagerResult {
    const runtimeBundle: string = resolveRuntimeBundleName(AppCtx.bundleName());
    const spec: WidgetFormManagerSpec = buildOpenFormManagerSpec(formName, dimensionStr, runtimeBundle);
    const want: Want = {
      bundleName: spec.bundleName,
      abilityName: spec.abilityName,
      parameters: {
        'ohos.extra.param.key.form_dimension': spec.dimensionCode,
        'ohos.extra.param.key.form_name': spec.formName,
        'ohos.extra.param.key.module_name': spec.moduleName
      }
    };
    try {
      formProvider.openFormManager(want);
      return { ok: true, message: '已打开系统卡片管理页' };
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(
        DOMAIN,
        TAG,
        'openFormManager failed code=%{public}d msg=%{public}s',
        err.code ?? -1,
        err.message ?? ''
      );
      return {
        ok: false,
        message: '请返回桌面长按 BalaBala 图标 -> 服务卡片 添加到桌面'
      };
    }
  }
}
