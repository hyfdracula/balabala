import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  buildQuickCardPayload,
  buildRcmdCardPayload,
  createEmptyWidgetSnapshot,
  normalizeWidgetDataSource,
  normalizeWidgetDimension,
  normalizeWidgetFormName,
  sanitizeWidgetSnapshot,
  selectWidgetVideosForOffset,
  visibleVideoCountForDimension,
  WIDGET_DATA_SOURCE_DEFAULT,
  WIDGET_DIM_2X4,
  WIDGET_FORM_QUICK,
  WidgetDataSource,
  WidgetFormRecord,
  WidgetSnapshot,
  WidgetVideoItem
} from './WidgetProtocol';

const TAG: string = 'BalaWidgetStore';
const DOMAIN: number = 0x0000;

const DATA_SUBDIR: string = 'widget_data';
const COVER_SUBDIR: string = 'widget_covers';
const SNAPSHOT_FILE: string = 'snapshot_v1.json';
const FORMS_FILE: string = 'forms_v1.json';
const PREFS_FILE: string = 'widget_prefs_v1.json';
const MAX_CACHED_COVERS: number = 36;

export interface BuiltFormBinding {
  bindingData: formBindingData.FormBindingData;
  openFiles: fileIo.File[];
}

interface WidgetPrefsDisk {
  dataSource: WidgetDataSource;
}

/**
 * 桌面卡片跨进程沙箱数据桥接层（严禁引入 media / audio / camera / backgroundTaskManager / PrefsStore / BiliHttp）：
 * - 统一基于 `context.getApplicationContext()` 解析应用级共享沙箱路径（主进程 UIAbility 与卡片进程 FormExtensionAbility 共享读写）；
 * - 原子落盘卡片推荐/热搜快照、已加桌卡片元数据表与卡片数据源偏好；
 * - 封装 `formImages` 内存图片 FD 打开、卡片更新推送与安全关闭，规避 FD 泄漏与 memory:// 同 key 不刷新坑。
 */
export class WidgetDataStore {
  private static coverTokenSeq: number = 0;

  private static resolveAppCtx(ctx: common.Context): common.ApplicationContext {
    try {
      return ctx.getApplicationContext();
    } catch (_e) {
      return ctx as common.ApplicationContext;
    }
  }

  static dataDir(ctx: common.Context): string {
    return WidgetDataStore.resolveAppCtx(ctx).filesDir + '/' + DATA_SUBDIR;
  }

  static coverDir(ctx: common.Context): string {
    return WidgetDataStore.resolveAppCtx(ctx).cacheDir + '/' + COVER_SUBDIR;
  }

  static ensureDir(dirPath: string): boolean {
    if (dirPath === '') {
      return false;
    }
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
      return true;
    } catch (_e) {
      return false;
    }
  }

  private static writeTextAtomic(filePath: string, text: string): boolean {
    const tmpPath: string = filePath + '.' + String(Date.now()) + '.tmp';
    let f: fileIo.File | null = null;
    try {
      f = fileIo.openSync(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(f.fd, text);
      fileIo.closeSync(f);
      f = null;
      fileIo.renameSync(tmpPath, filePath);
      return true;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'writeTextAtomic failed path=%{public}s code=%{public}d', filePath, err.code ?? -1);
      if (f !== null) {
        try {
          fileIo.closeSync(f);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
      return false;
    }
  }

  private static readTextSafe(filePath: string): string {
    try {
      if (!fileIo.accessSync(filePath)) {
        return '';
      }
      return fileIo.readTextSync(filePath);
    } catch (_e) {
      return '';
    }
  }

  static loadDataSourcePref(ctx: common.Context): WidgetDataSource {
    const p: string = WidgetDataStore.dataDir(ctx) + '/' + PREFS_FILE;
    const raw: string = WidgetDataStore.readTextSafe(p);
    if (raw === '') {
      return WIDGET_DATA_SOURCE_DEFAULT;
    }
    try {
      const parsed = JSON.parse(raw) as WidgetPrefsDisk;
      if (parsed !== null && typeof parsed === 'object') {
        return normalizeWidgetDataSource(parsed.dataSource);
      }
    } catch (_e) {
    }
    return WIDGET_DATA_SOURCE_DEFAULT;
  }

  static saveDataSourcePref(ctx: common.Context, mode: WidgetDataSource): void {
    const dir: string = WidgetDataStore.dataDir(ctx);
    if (!WidgetDataStore.ensureDir(dir)) {
      return;
    }
    const payload: WidgetPrefsDisk = {
      dataSource: normalizeWidgetDataSource(mode)
    };
    WidgetDataStore.writeTextAtomic(dir + '/' + PREFS_FILE, JSON.stringify(payload));
  }

  static loadSnapshot(ctx: common.Context): WidgetSnapshot {
    const p: string = WidgetDataStore.dataDir(ctx) + '/' + SNAPSHOT_FILE;
    const raw: string = WidgetDataStore.readTextSafe(p);
    if (raw === '') {
      return createEmptyWidgetSnapshot(WidgetDataStore.loadDataSourcePref(ctx));
    }
    return sanitizeWidgetSnapshot(raw);
  }

  static saveSnapshot(ctx: common.Context, snapshot: WidgetSnapshot): boolean {
    const dir: string = WidgetDataStore.dataDir(ctx);
    if (!WidgetDataStore.ensureDir(dir)) {
      return false;
    }
    return WidgetDataStore.writeTextAtomic(dir + '/' + SNAPSHOT_FILE, JSON.stringify(snapshot));
  }

  static loadFormRecords(ctx: common.Context): WidgetFormRecord[] {
    const p: string = WidgetDataStore.dataDir(ctx) + '/' + FORMS_FILE;
    const raw: string = WidgetDataStore.readTextSafe(p);
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as Object[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: WidgetFormRecord[] = [];
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < arr.length; i++) {
        const it = arr[i] as Record<string, Object>;
        if (it === null || typeof it !== 'object') {
          continue;
        }
        const formId: string = typeof it['formId'] === 'string' ? (it['formId'] as string).trim() : '';
        if (formId === '' || seen.has(formId)) {
          continue;
        }
        seen.add(formId);
        const formName: string = normalizeWidgetFormName(it['formName']);
        const dimension: string = normalizeWidgetDimension(it['dimension'], WIDGET_DIM_2X4);
        const offsetNum: number = typeof it['pageOffset'] === 'number' && Number.isFinite(it['pageOffset'] as number)
          ? Math.max(0, Math.floor(it['pageOffset'] as number))
          : 0;
        const updatedAtMs: number = typeof it['updatedAtMs'] === 'number' && Number.isFinite(it['updatedAtMs'] as number)
          ? Math.max(0, Math.floor(it['updatedAtMs'] as number))
          : 0;
        out.push({
          formId: formId,
          formName: formName,
          dimension: dimension,
          pageOffset: offsetNum,
          updatedAtMs: updatedAtMs
        });
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  static saveFormRecords(ctx: common.Context, records: WidgetFormRecord[]): void {
    const dir: string = WidgetDataStore.dataDir(ctx);
    if (!WidgetDataStore.ensureDir(dir)) {
      return;
    }
    WidgetDataStore.writeTextAtomic(dir + '/' + FORMS_FILE, JSON.stringify(records));
  }

  static upsertFormRecord(ctx: common.Context, record: WidgetFormRecord): WidgetFormRecord[] {
    const list: WidgetFormRecord[] = WidgetDataStore.loadFormRecords(ctx);
    const next: WidgetFormRecord[] = [];
    let replaced: boolean = false;
    for (let i = 0; i < list.length; i++) {
      if (list[i].formId === record.formId) {
        next.push(record);
        replaced = true;
      } else {
        next.push(list[i]);
      }
    }
    if (!replaced) {
      next.push(record);
    }
    WidgetDataStore.saveFormRecords(ctx, next);
    return next;
  }

  static findFormRecord(ctx: common.Context, formId: string): WidgetFormRecord | null {
    const list: WidgetFormRecord[] = WidgetDataStore.loadFormRecords(ctx);
    for (let i = 0; i < list.length; i++) {
      if (list[i].formId === formId) {
        return list[i];
      }
    }
    return null;
  }

  static removeFormRecord(ctx: common.Context, formId: string): void {
    const list: WidgetFormRecord[] = WidgetDataStore.loadFormRecords(ctx);
    const next: WidgetFormRecord[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].formId !== formId) {
        next.push(list[i]);
      }
    }
    if (next.length !== list.length) {
      WidgetDataStore.saveFormRecords(ctx, next);
    }
  }

  static coverFilePath(ctx: common.Context, bvid: string): string {
    const clean: string = bvid.replace(/[^0-9A-Za-z]/g, '');
    if (clean === '') {
      return '';
    }
    return WidgetDataStore.coverDir(ctx) + '/' + clean + '.jpg';
  }

  static hasCachedCover(ctx: common.Context, bvid: string): boolean {
    const p: string = WidgetDataStore.coverFilePath(ctx, bvid);
    if (p === '') {
      return false;
    }
    try {
      if (!fileIo.accessSync(p)) {
        return false;
      }
      const st: fileIo.Stat = fileIo.statSync(p);
      return st.size >= 256;
    } catch (_e) {
      return false;
    }
  }

  static pruneCovers(ctx: common.Context, keepBvids: Set<string>): void {
    const dir: string = WidgetDataStore.coverDir(ctx);
    try {
      if (!fileIo.accessSync(dir)) {
        return;
      }
      const names: string[] = fileIo.listFileSync(dir);
      if (names.length <= MAX_CACHED_COVERS) {
        return;
      }
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        const bvid: string = name.endsWith('.jpg') ? name.substring(0, name.length - 4) : '';
        if (name.endsWith('.tmp') || (bvid !== '' && !keepBvids.has(bvid))) {
          try {
            fileIo.unlinkSync(dir + '/' + name);
          } catch (_ue) {
          }
        }
      }
    } catch (_e) {
    }
  }

  static closeFilesSafe(files: fileIo.File[]): void {
    for (let i = 0; i < files.length; i++) {
      try {
        fileIo.closeSync(files[i]);
      } catch (_e) {
      }
    }
  }

  /**
   * 构造 FormBindingData 并附带可用本地封面 FD（通过 `formImages` 映射至 `memory://`）。
   * 每次调用生成唯一图片 token，满足 ArkTS 卡片 memory:// 必须更换 key 才会刷新画面之约定。
   */
  static buildFormBinding(
    ctx: common.Context,
    formName: string,
    dimension: string,
    snapshot: WidgetSnapshot,
    pageOffset: number,
    refreshing: boolean
  ): BuiltFormBinding {
    const safeName: string = normalizeWidgetFormName(formName);
    const safeDim: string = normalizeWidgetDimension(dimension, WIDGET_DIM_2X4);
    const openFiles: fileIo.File[] = [];

    if (safeName === WIDGET_FORM_QUICK) {
      const quickPayload: Record<string, Object> = buildQuickCardPayload(
        safeDim,
        snapshot.hotItems,
        snapshot.updatedAtMs,
        refreshing
      );
      return {
        bindingData: formBindingData.createFormBindingData(quickPayload),
        openFiles: openFiles
      };
    }

    const visibleCount: number = visibleVideoCountForDimension(safeDim);
    const picked: WidgetVideoItem[] = selectWidgetVideosForOffset(snapshot.videos, pageOffset, visibleCount);
    const coverKeyByBvid: Record<string, string> = {};
    const formImages: Record<string, number> = {};
    let imageCount: number = 0;

    for (let i = 0; i < picked.length; i++) {
      const v: WidgetVideoItem = picked[i];
      const coverPath: string = WidgetDataStore.coverFilePath(ctx, v.bvid);
      if (coverPath === '') {
        continue;
      }
      try {
        if (fileIo.accessSync(coverPath)) {
          const st: fileIo.Stat = fileIo.statSync(coverPath);
          if (st.size >= 256) {
            const f: fileIo.File = fileIo.openSync(coverPath, fileIo.OpenMode.READ_ONLY);
            openFiles.push(f);
            WidgetDataStore.coverTokenSeq += 1;
            const key: string = 'wc_' + v.bvid + '_' + String(Date.now() % 1000000) + '_' + String(WidgetDataStore.coverTokenSeq);
            formImages[key] = f.fd;
            coverKeyByBvid[v.bvid] = key;
            imageCount += 1;
          }
        }
      } catch (_e) {
      }
    }

    const payload: Record<string, Object> = buildRcmdCardPayload(
      safeDim,
      picked,
      coverKeyByBvid,
      snapshot.updatedAtMs,
      refreshing,
      snapshot.sourceMode
    );
    if (imageCount > 0) {
      payload['formImages'] = formImages;
    }

    return {
      bindingData: formBindingData.createFormBindingData(payload),
      openFiles: openFiles
    };
  }

  /** 向指定卡片推送绑定数据，并在 IPC 完成后于 finally 中确保关闭全部图片 FD */
  static async pushFormUpdate(
    ctx: common.Context,
    formId: string,
    formName: string,
    dimension: string,
    snapshot: WidgetSnapshot,
    pageOffset: number,
    refreshing: boolean
  ): Promise<boolean> {
    if (formId === '') {
      return false;
    }
    const built: BuiltFormBinding = WidgetDataStore.buildFormBinding(
      ctx,
      formName,
      dimension,
      snapshot,
      pageOffset,
      refreshing
    );
    try {
      await formProvider.updateForm(formId, built.bindingData);
      return true;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(
        DOMAIN,
        TAG,
        'updateForm failed formId=%{public}s code=%{public}d msg=%{public}s',
        formId,
        err.code ?? -1,
        err.message ?? ''
      );
      if (err.code === 16501001) {
        WidgetDataStore.removeFormRecord(ctx, formId);
      }
      return false;
    } finally {
      WidgetDataStore.closeFilesSafe(built.openFiles);
    }
  }
}
