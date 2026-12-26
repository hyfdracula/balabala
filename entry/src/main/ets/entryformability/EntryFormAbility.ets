import { Configuration, Want } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  advanceWidgetPageOffset,
  isWidgetSnapshotStale,
  normalizeWidgetDimension,
  normalizeWidgetFormName,
  parseWidgetFormEventMessage,
  selectWidgetVideosForOffset,
  visibleVideoCountForDimension,
  WIDGET_DIM_2X4,
  WIDGET_FORM_QUICK,
  WIDGET_FORM_RCMD,
  WIDGET_MSG_NEXT_RCMD,
  WIDGET_MSG_REFRESH_HOT,
  WIDGET_MSG_REFRESH_RCMD,
  WidgetDataSource,
  WidgetFormRecord,
  WidgetHotItem,
  WidgetMessageCommand,
  WidgetSnapshot,
  WidgetVideoItem
} from '../widget/WidgetProtocol';
import { BuiltFormBinding, WidgetDataStore } from '../widget/WidgetDataStore';
import { WidgetNetFetcher } from '../widget/WidgetNetFetcher';

const TAG: string = 'EntryFormAbility';
const DOMAIN: number = 0x0000;

/**
 * BalaBala 鸿蒙桌面小卡片扩展能力（FormExtensionAbility）：
 * - 独立运行于卡片扩展进程，严格不引用 media/audio/camera/backgroundTaskManager 及主应用重型模块；
 * - onAddForm 立即从共享沙箱快照同步返回首帧数据与可用本地封面 FD，零白屏且支持卡片管理页预览；
 * - 若快照为空、已过期或可见封面未缓存，立即在后台异步拉取 B 站热门/热搜与轻量缩略图并回推 updateForm；
 * - 支持「换一换」原地秒切缓存池、30~60 分钟周期刷新、网络恢复条件刷新与 2x2/2x4/4x4 拖拽调尺寸实时重排。
 */
export default class EntryFormAbility extends FormExtensionAbility {
  private addFormHeldFiles: fileIo.File[] = [];
  private heldCleanupTimer: number = -1;

  private releaseAddFormHeldFiles(): void {
    if (this.heldCleanupTimer >= 0) {
      clearTimeout(this.heldCleanupTimer);
      this.heldCleanupTimer = -1;
    }
    if (this.addFormHeldFiles.length > 0) {
      const files: fileIo.File[] = this.addFormHeldFiles;
      this.addFormHeldFiles = [];
      WidgetDataStore.closeFilesSafe(files);
    }
  }

  private holdAddFormFiles(files: fileIo.File[]): void {
    if (files.length === 0) {
      return;
    }
    for (let i = 0; i < files.length; i++) {
      this.addFormHeldFiles.push(files[i]);
    }
    if (this.heldCleanupTimer >= 0) {
      clearTimeout(this.heldCleanupTimer);
    }
    // 卡片进程存活窗口约 10s；3s 后延迟释放 onAddForm 传递的 FD 防止多预览卡片累积泄漏
    this.heldCleanupTimer = setTimeout(() => {
      this.heldCleanupTimer = -1;
      this.releaseAddFormHeldFiles();
    }, 3000);
  }

  private extractParamStr(want: Want, key: string): string {
    if (want.parameters === undefined) {
      return '';
    }
    const v: Object | undefined = want.parameters[key];
    if (typeof v === 'string') {
      return v.trim();
    }
    if (typeof v === 'number' && Number.isFinite(v)) {
      return String(v);
    }
    return '';
  }

  private isTemporaryWant(want: Want): boolean {
    if (want.parameters === undefined) {
      return false;
    }
    const v: Object | undefined = want.parameters[formInfo.FormParam.TEMPORARY_KEY];
    return v === true || v === 1 || v === 'true';
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    try {
      const formId: string = this.extractParamStr(want, formInfo.FormParam.IDENTITY_KEY);
      const formName: string = normalizeWidgetFormName(
        want.parameters !== undefined ? want.parameters[formInfo.FormParam.NAME_KEY] : undefined
      );
      const dimension: string = normalizeWidgetDimension(
        want.parameters !== undefined ? want.parameters[formInfo.FormParam.DIMENSION_KEY] : undefined,
        WIDGET_DIM_2X4
      );
      const isTemp: boolean = this.isTemporaryWant(want);

      hilog.info(
        DOMAIN,
        TAG,
        'onAddForm formId=%{public}s name=%{public}s dim=%{public}s temp=%{public}s',
        formId,
        formName,
        dimension,
        String(isTemp)
      );

      const existing: WidgetFormRecord | null = formId !== '' ? WidgetDataStore.findFormRecord(this.context, formId) : null;
      const offset: number = existing !== null ? existing.pageOffset : 0;
      if (formId !== '' && !isTemp) {
        WidgetDataStore.upsertFormRecord(this.context, {
          formId: formId,
          formName: formName,
          dimension: dimension,
          pageOffset: offset,
          updatedAtMs: Date.now()
        });
      }

      const snap: WidgetSnapshot = WidgetDataStore.loadSnapshot(this.context);
      const built: BuiltFormBinding = WidgetDataStore.buildFormBinding(
        this.context,
        formName,
        dimension,
        snap,
        offset,
        false
      );
      this.holdAddFormFiles(built.openFiles);

      // 若本地快照为空/已过期，或当前可见视频尚无本地封面，异步补拉并回推 updateForm
      if (formId !== '') {
        const needsRefresh: boolean = this.shouldHydrateAsync(formName, dimension, snap, offset);
        if (needsRefresh) {
          void this.refreshFormAsync(formId, formName, dimension, offset, false);
        }
      }
      return built.bindingData;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'onAddForm fallback err code=%{public}d msg=%{public}s', err.code ?? -1, err.message ?? '');
      return formBindingData.createFormBindingData({});
    }
  }

  private shouldHydrateAsync(formName: string, dimension: string, snap: WidgetSnapshot, offset: number): boolean {
    const now: number = Date.now();
    if (formName === WIDGET_FORM_QUICK) {
      return snap.hotItems.length === 0 || isWidgetSnapshotStale(snap.updatedAtMs, now);
    }
    if (snap.videos.length === 0 || isWidgetSnapshotStale(snap.updatedAtMs, now)) {
      return true;
    }
    const visible: WidgetVideoItem[] = selectWidgetVideosForOffset(
      snap.videos,
      offset,
      visibleVideoCountForDimension(dimension)
    );
    for (let i = 0; i < visible.length; i++) {
      if (visible[i].coverUrl !== '' && !WidgetDataStore.hasCachedCover(this.context, visible[i].bvid)) {
        return true;
      }
    }
    return false;
  }

  onCastToNormalForm(formId: string): void {
    hilog.info(DOMAIN, TAG, 'onCastToNormalForm formId=%{public}s', formId);
    if (formId === '') {
      return;
    }
    const rec: WidgetFormRecord | null = WidgetDataStore.findFormRecord(this.context, formId);
    if (rec === null) {
      void this.resolveAndPersistRunningForm(formId);
    }
  }

  private async resolveAndPersistRunningForm(formId: string): Promise<WidgetFormRecord> {
    const existing: WidgetFormRecord | null = WidgetDataStore.findFormRecord(this.context, formId);
    if (existing !== null) {
      return existing;
    }
    let formName: string = WIDGET_FORM_RCMD;
    let dimension: string = WIDGET_DIM_2X4;
    try {
      const running: formInfo.RunningFormInfo = await formProvider.getPublishedRunningFormInfoById(formId);
      formName = normalizeWidgetFormName(running.formName);
      dimension = normalizeWidgetDimension(running.dimension, WIDGET_DIM_2X4);
    } catch (_e) {
    }
    const created: WidgetFormRecord = {
      formId: formId,
      formName: formName,
      dimension: dimension,
      pageOffset: 0,
      updatedAtMs: Date.now()
    };
    WidgetDataStore.upsertFormRecord(this.context, created);
    return created;
  }

  onUpdateForm(formId: string, _wantParams?: Record<string, Object>): void {
    hilog.info(DOMAIN, TAG, 'onUpdateForm formId=%{public}s', formId);
    if (formId === '') {
      return;
    }
    void this.handlePeriodicUpdate(formId);
  }

  private async handlePeriodicUpdate(formId: string): Promise<void> {
    const rec: WidgetFormRecord = await this.resolveAndPersistRunningForm(formId);
    await this.refreshFormAsync(formId, rec.formName, rec.dimension, rec.pageOffset, true);
  }

  onFormEvent(formId: string, message: string): void {
    hilog.info(DOMAIN, TAG, 'onFormEvent formId=%{public}s msg=%{public}s', formId, message);
    if (formId === '') {
      return;
    }
    const cmd: WidgetMessageCommand | null = parseWidgetFormEventMessage(message);
    if (cmd === null) {
      return;
    }
    void this.handleFormEventAsync(formId, cmd);
  }

  private async handleFormEventAsync(formId: string, cmd: WidgetMessageCommand): Promise<void> {
    const rec: WidgetFormRecord = await this.resolveAndPersistRunningForm(formId);
    const snap: WidgetSnapshot = WidgetDataStore.loadSnapshot(this.context);

    if (cmd.action === WIDGET_MSG_REFRESH_HOT) {
      await WidgetDataStore.pushFormUpdate(this.context, formId, WIDGET_FORM_QUICK, rec.dimension, snap, 0, true);
      await this.refreshFormAsync(formId, WIDGET_FORM_QUICK, rec.dimension, 0, true);
      return;
    }

    if (cmd.action === WIDGET_MSG_NEXT_RCMD || cmd.action === WIDGET_MSG_REFRESH_RCMD) {
      const step: number = visibleVideoCountForDimension(rec.dimension);
      const nextOffset: number = snap.videos.length > step
        ? advanceWidgetPageOffset(rec.pageOffset, snap.videos.length, step)
        : 0;
      const updatedRec: WidgetFormRecord = {
        formId: formId,
        formName: rec.formName,
        dimension: rec.dimension,
        pageOffset: nextOffset,
        updatedAtMs: Date.now()
      };
      WidgetDataStore.upsertFormRecord(this.context, updatedRec);

      const wrappedAround: boolean = snap.videos.length > 0 && nextOffset < rec.pageOffset;
      const shouldNetFetch: boolean =
        cmd.action === WIDGET_MSG_REFRESH_RCMD ||
        snap.videos.length === 0 ||
        wrappedAround ||
        isWidgetSnapshotStale(snap.updatedAtMs, Date.now());

      if (snap.videos.length > 0 && !shouldNetFetch) {
        const picked: WidgetVideoItem[] = selectWidgetVideosForOffset(snap.videos, nextOffset, step);
        let missingCover: boolean = false;
        for (let i = 0; i < picked.length; i++) {
          if (picked[i].coverUrl !== '' && !WidgetDataStore.hasCachedCover(this.context, picked[i].bvid)) {
            missingCover = true;
            break;
          }
        }
        // 先立即推送文案切换，保证点按「换一换」毫秒级响应
        await WidgetDataStore.pushFormUpdate(
          this.context,
          formId,
          WIDGET_FORM_RCMD,
          rec.dimension,
          snap,
          nextOffset,
          missingCover
        );
        if (missingCover) {
          await WidgetNetFetcher.downloadCoversForVideos(this.context, picked, step);
          await WidgetDataStore.pushFormUpdate(
            this.context,
            formId,
            WIDGET_FORM_RCMD,
            rec.dimension,
            snap,
            nextOffset,
            false
          );
        }
        return;
      }

      await WidgetDataStore.pushFormUpdate(this.context, formId, WIDGET_FORM_RCMD, rec.dimension, snap, nextOffset, true);
      await this.refreshFormAsync(formId, WIDGET_FORM_RCMD, rec.dimension, nextOffset, true);
    }
  }

  private async refreshFormAsync(
    formId: string,
    formName: string,
    dimension: string,
    pageOffset: number,
    forceFetch: boolean
  ): Promise<void> {
    const prefSource: WidgetDataSource = WidgetDataStore.loadDataSourcePref(this.context);
    let snap: WidgetSnapshot = WidgetDataStore.loadSnapshot(this.context);
    const now: number = Date.now();

    try {
      if (formName === WIDGET_FORM_QUICK) {
        if (forceFetch || snap.hotItems.length === 0 || isWidgetSnapshotStale(snap.updatedAtMs, now)) {
          const freshHots: WidgetHotItem[] = await WidgetNetFetcher.fetchHotSearch();
          if (freshHots.length > 0) {
            snap = {
              version: snap.version,
              updatedAtMs: Date.now(),
              sourceMode: snap.sourceMode,
              videos: snap.videos,
              hotItems: freshHots
            };
            WidgetDataStore.saveSnapshot(this.context, snap);
          }
        }
        await WidgetDataStore.pushFormUpdate(this.context, formId, WIDGET_FORM_QUICK, dimension, snap, 0, false);
        return;
      }

      const needFetchVideos: boolean =
        snap.videos.length === 0 ||
        (forceFetch && (prefSource === 'popular' || isWidgetSnapshotStale(snap.updatedAtMs, now)));
      if (needFetchVideos) {
        const freshVideos: WidgetVideoItem[] = await WidgetNetFetcher.fetchPopularVideos();
        if (freshVideos.length > 0) {
          snap = {
            version: snap.version,
            updatedAtMs: Date.now(),
            sourceMode: prefSource === 'popular' ? 'popular' : (snap.videos.length > 0 ? snap.sourceMode : 'popular'),
            videos: freshVideos,
            hotItems: snap.hotItems
          };
          WidgetDataStore.saveSnapshot(this.context, snap);
          const keep: Set<string> = new Set<string>();
          for (let i = 0; i < freshVideos.length; i++) {
            keep.add(freshVideos[i].bvid);
          }
          WidgetDataStore.pruneCovers(this.context, keep);
        }
      }

      const visibleCount: number = visibleVideoCountForDimension(dimension);
      const picked: WidgetVideoItem[] = selectWidgetVideosForOffset(snap.videos, pageOffset, visibleCount);
      if (picked.length > 0) {
        await WidgetNetFetcher.downloadCoversForVideos(this.context, picked, visibleCount);
      }
      await WidgetDataStore.pushFormUpdate(this.context, formId, WIDGET_FORM_RCMD, dimension, snap, pageOffset, false);
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'refreshFormAsync err code=%{public}d msg=%{public}s', err.code ?? -1, err.message ?? '');
      await WidgetDataStore.pushFormUpdate(this.context, formId, formName, dimension, snap, pageOffset, false);
    }
  }

  onSizeChanged(formId: string, newDimension: formInfo.FormDimension, _newRect: formInfo.Rect): void {
    const dimStr: string = normalizeWidgetDimension(newDimension, WIDGET_DIM_2X4);
    hilog.info(DOMAIN, TAG, 'onSizeChanged formId=%{public}s dim=%{public}s', formId, dimStr);
    if (formId === '') {
      return;
    }
    void this.handleSizeChangedAsync(formId, dimStr);
  }

  private async handleSizeChangedAsync(formId: string, newDimStr: string): Promise<void> {
    const rec: WidgetFormRecord = await this.resolveAndPersistRunningForm(formId);
    const updated: WidgetFormRecord = {
      formId: formId,
      formName: rec.formName,
      dimension: newDimStr,
      pageOffset: rec.pageOffset,
      updatedAtMs: Date.now()
    };
    WidgetDataStore.upsertFormRecord(this.context, updated);
    const snap: WidgetSnapshot = WidgetDataStore.loadSnapshot(this.context);
    if (rec.formName === WIDGET_FORM_RCMD && snap.videos.length > 0) {
      const visibleCount: number = visibleVideoCountForDimension(newDimStr);
      const picked: WidgetVideoItem[] = selectWidgetVideosForOffset(snap.videos, rec.pageOffset, visibleCount);
      await WidgetNetFetcher.downloadCoversForVideos(this.context, picked, visibleCount);
    }
    await WidgetDataStore.pushFormUpdate(this.context, formId, rec.formName, newDimStr, snap, rec.pageOffset, false);
  }

  onRemoveForm(formId: string): void {
    hilog.info(DOMAIN, TAG, 'onRemoveForm formId=%{public}s', formId);
    if (formId !== '') {
      WidgetDataStore.removeFormRecord(this.context, formId);
    }
  }

  onConfigurationUpdate(_newConfig: Configuration): void {
  }

  onAcquireFormState(_want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  onStop(): void {
    this.releaseAddFormHeldFiles();
  }
}
