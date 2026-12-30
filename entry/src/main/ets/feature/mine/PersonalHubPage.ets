import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import {
  EmptyStateView,
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  SubPageHeader,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import {
  isBottomAudioMiniBarOccupying,
  resolveSubPageBottomReserveVp
} from '../../common/SafeAreaReservePolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AiSummaryItem,
  OfflineCacheFolder,
  OfflineCacheItem,
  OfflineHubRouteParam,
  PlayerRouteParam,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import {
  VideoGalleryHelper,
  VideoGallerySaveResult,
  VideoGalleryTarget
} from '../../common/VideoGalleryHelper';
import { formatGallerySavedBadge } from '../../common/VideoGalleryRules';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { formatTransferSpeed } from '../../core/net/MediaDownloadRules';
import {
  buildPlayerRouteFromOfflineCache,
  buildVideoCardFromOfflineCache
} from '../../core/player/OfflinePlaybackRules';
import { OfflineCacheManager, OfflineQueueTaskSnapshot } from '../../core/storage/OfflineCacheManager';
import {
  BG_OFFLINE_DOWNLOAD_DEFAULT,
  formatBgOfflineDownloadToast,
  formatOfflineQueueBgBadge
} from '../../core/storage/OfflineDownloadBgRules';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { resolveVideoCardAutoResumeMs } from './MineNavHelper';
import { OfflineExportSheetView } from './OfflineExportSheet';

const OFFLINE_VIEW_TABS: SegmentOption[] = [
  { id: 'all', label: '全部缓存' },
  { id: 'folders', label: '文件夹' }
];

interface OfflineCacheGroup {
  key: string;
  title: string;
  cover: string;
  ownerName: string;
  totalBytes: number;
  items: OfflineCacheItem[];
  previewParts: string;
  isSeason: boolean;
}

@Component
struct OfflineQueueTaskRow {
  @Prop taskBvid: string = '';
  @Prop taskCid: number = 0;
  @Prop fallbackTask: OfflineQueueTaskSnapshot = {
    key: '',
    bvid: '',
    cid: 0,
    title: '',
    partTitle: '',
    partIndex: 0,
    groupKey: '',
    groupTitle: '',
    cover: '',
    qualityLabel: '',
    folderName: '',
    status: 'queued',
    progress: 0,
    writtenBytes: 0,
    totalBytes: 0,
    speedBytesPerSec: 0
  };
  onCancel: () => void = () => {};
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('offlineQueueTick') offlineQueueTick: number = 0;

  private liveTask(): OfflineQueueTaskSnapshot {
    if (this.offlineQueueTick >= 0) {
      const live: OfflineQueueTaskSnapshot | null = OfflineCacheManager.taskOf(this.taskBvid, this.taskCid);
      if (live !== null) {
        return live;
      }
    }
    return this.fallbackTask;
  }

  private subtitleText(task: OfflineQueueTaskSnapshot): string {
    if (task.status === 'muxing') {
      return '正在封装 MP4 · ' + task.qualityLabel + ' · ' + task.folderName;
    }
    if (task.status !== 'downloading') {
      return '排队等待 · ' + task.qualityLabel + ' · ' + task.folderName;
    }
    const speedTxt: string = formatTransferSpeed(task.speedBytesPerSec);
    const bytesTxt: string = task.totalBytes > 0
      ? (' · ' + Format.bytes(task.writtenBytes) + '/' + Format.bytes(task.totalBytes))
      : (task.writtenBytes > 0 ? (' · ' + Format.bytes(task.writtenBytes)) : '');
    const prefix: string = speedTxt !== ''
      ? (String(task.progress) + '% · ' + speedTxt)
      : ('缓存中 ' + String(task.progress) + '%');
    return prefix + bytesTxt + ' · ' + task.qualityLabel;
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(this.liveTask().partTitle !== '' ? this.liveTask().partTitle : this.liveTask().title)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.themeDark ? Tokens.fg : Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.subtitleText(this.liveTask()))
            .fontSize(11)
            .fontColor((this.liveTask().status === 'downloading' || this.liveTask().status === 'muxing')
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(13)
            .fontColor([Tokens.err])
        }
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(Tokens.surface2)
        .accessibilityText('取消缓存')
        .onClick(() => {
          this.onCancel();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.liveTask().status === 'downloading' || this.liveTask().status === 'muxing') {
        Row() {
          Row()
            .width(String(Math.max(4, this.liveTask().progress)) + '%')
            .height(3)
            .borderRadius(1.5)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        }
        .width('100%')
        .height(3)
        .borderRadius(1.5)
        .backgroundColor(Tokens.surface3)
      }
    }
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(Tokens.surface2)
  }
}

/** 个人资产页（AI 总结库 / 视频笔记库 / 离线缓存管理 + 合集分P分组与批量清理无用P，对齐 PiliPro） */
@Component
export struct PersonalHubPage {
  @Consume('stack') stack: NavPathStack;
  @Prop mode: string = 'ai'; // 'ai' | 'notes' | 'offline'
  @Prop offlineParam?: OfflineHubRouteParam = undefined;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('mineAssetsTick') @Watch('onOfflineSyncTick') mineAssetsTick: number = 0;
  @StorageLink('offlineQueueTick') @Watch('onOfflineQueueTick') offlineQueueTick: number = 0;
  @StorageLink(StorageKeys.OFFLINE_PENDING_GALLERY_COUNT) pendingGalleryCount: number = 0;
  @StorageLink(StorageKeys.BG_OFFLINE_DOWNLOAD) bgOfflineDownload: boolean = BG_OFFLINE_DOWNLOAD_DEFAULT;
  @StorageLink(StorageKeys.OFFLINE_BG_TASK_ACTIVE) offlineBgTaskActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private resolvedBottomOffset(baseExtraVp: number = 20): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      baseExtraVp,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  @State private summaries: AiSummaryItem[] = [];
  @State private notes: VideoNoteItem[] = [];
  @State private caches: OfflineCacheItem[] = [];
  @State private cacheFolders: OfflineCacheFolder[] = [];
  @State private queueTasks: OfflineQueueTaskSnapshot[] = [];
  @State private offlineTab: string = 'all'; // 'all' | 'folders'
  @State private activeFolderId: string = ''; // '' = 根目录/未归档列表，非空 = 正在查看指定文件夹
  @State private activeGroupKey: string = ''; // '' = 全部缓存根视图，非空 = 正在查看某多P/合集内分P列表
  @State private editMode: boolean = false;
  @State private selectedKeys: string[] = [];
  @State private newFolderDraft: string = '';
  @State private createFolderOpen: boolean = false;
  @State private movingCache: OfflineCacheItem | null = null;
  @State private moveSheetOpen: boolean = false;
  @State private exportingCache: OfflineCacheItem | null = null;
  @State private exportSheetOpen: boolean = false;
  @State private savingGallery: boolean = false;
  @State private sharingVideo: boolean = false;
  @State private batchSavingGallery: boolean = false;
  @State private hdrEntered: boolean = true;

  private sweepTimer: number = -1;
  private focusApplied: boolean = false;
  private pageDisposed: boolean = false;
  private aiListScroller: ListScroller = new ListScroller();
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('hub_ai', ['hub_notes', 'hub_offline']);

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.reload();
    this.applyInitialFocusIfNeeded();
    if (this.mode === 'offline' && Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private sameAiSummaryList(a: AiSummaryItem[], b: AiSummaryItem[]): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i].bvid !== b[i].bvid || a[i].updatedAt !== b[i].updatedAt) {
        return false;
      }
    }
    return true;
  }

  private onOfflineSyncTick(): void {
    if (this.mode === 'ai') {
      const fresh: AiSummaryItem[] = PrefsStore.loadAiSummaries();
      if (!this.sameAiSummaryList(this.summaries, fresh)) {
        this.summaries = fresh;
      }
    } else if (this.mode === 'offline') {
      this.caches = PrefsStore.loadOfflineCaches();
      this.queueTasks = OfflineCacheManager.tasksSnapshot();
      this.reconcileActiveGroupAndSelection();
    }
  }

  private sameQueueTaskList(a: OfflineQueueTaskSnapshot[], b: OfflineQueueTaskSnapshot[]): boolean {
    if (a.length !== b.length) {
      return false;
    }
    for (let i = 0; i < a.length; i++) {
      if (a[i].key !== b[i].key || a[i].status !== b[i].status ||
        a[i].qualityLabel !== b[i].qualityLabel || a[i].folderName !== b[i].folderName) {
        return false;
      }
    }
    return true;
  }

  private onOfflineQueueTick(): void {
    if (this.mode === 'offline') {
      const fresh: OfflineQueueTaskSnapshot[] = OfflineCacheManager.tasksSnapshot();
      if (!this.sameQueueTaskList(this.queueTasks, fresh)) {
        this.queueTasks = fresh;
      }
    }
  }

  private deleteAiSummaryItem(item: AiSummaryItem): void {
    Haptics.soft();
    try {
      this.aiListScroller.closeAllSwipeActions();
    } catch (_e) {
    }
    const nextList: AiSummaryItem[] = PrefsStore.deleteAiSummary(item.bvid);
    try {
      this.getUIContext().animateTo(Motion.fadeOpts(220, this.animationSpeed), () => {
        this.summaries = nextList;
      });
    } catch (_e) {
      this.summaries = nextList;
    }
    Toast.ok('已删除 AI 总结');
  }

  @Builder
  aiSummarySwipeEnd(item: AiSummaryItem) {
    Row() {
      Column({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(19)
          .fontColor(['#FFFFFF'])
        Text('删除')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
      }
      .width(74)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.themeDark ? Tokens.err : Tokens.err)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .accessibilityText('删除此条 AI 总结')
      .onClick(() => {
        this.deleteAiSummaryItem(item);
      })
    }
    .height('100%')
    .padding({ left: 10 })
    .alignItems(VerticalAlign.Center)
  }

  private reload(): void {
    this.summaries = PrefsStore.loadAiSummaries();
    this.notes = PrefsStore.loadNotes();
    this.caches = PrefsStore.loadOfflineCaches();
    this.cacheFolders = PrefsStore.loadCacheFolders();
    this.queueTasks = OfflineCacheManager.tasksSnapshot();
    this.reconcileActiveGroupAndSelection();
  }

  private resolveCacheGroupKey(c: OfflineCacheItem): string {
    const gk: string = (c.groupKey ?? '').trim();
    if (gk !== '') {
      return gk;
    }
    return 'bvid:' + c.bvid;
  }

  private cacheItemKey(c: OfflineCacheItem): string {
    return c.bvid + '_' + String(c.cid);
  }

  private isCacheSavedToGallery(bvid: string, cid: number): boolean {
    for (let i = 0; i < this.caches.length; i++) {
      const it: OfflineCacheItem = this.caches[i];
      if (it.bvid === bvid && it.cid === cid) {
        return it.savedToGallery === true;
      }
    }
    return false;
  }

  private sortGroupItems(items: OfflineCacheItem[]): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = items.slice();
    out.sort((a: OfflineCacheItem, b: OfflineCacheItem) => {
      const ia: number = a.partIndex ?? 0;
      const ib: number = b.partIndex ?? 0;
      if (ia > 0 && ib > 0 && ia !== ib) {
        return ia - ib;
      }
      return a.createdAt - b.createdAt;
    });
    return out;
  }

  private buildOfflineGroups(source: OfflineCacheItem[]): OfflineCacheGroup[] {
    const groupMap: Map<string, OfflineCacheItem[]> = new Map<string, OfflineCacheItem[]>();
    const order: string[] = [];
    for (let i = 0; i < source.length; i++) {
      const item: OfflineCacheItem = source[i];
      const gk: string = this.resolveCacheGroupKey(item);
      let arr: OfflineCacheItem[] | undefined = groupMap.get(gk);
      if (arr === undefined) {
        arr = [];
        groupMap.set(gk, arr);
        order.push(gk);
      }
      arr.push(item);
    }
    const groups: OfflineCacheGroup[] = [];
    for (let i = 0; i < order.length; i++) {
      const gk: string = order[i];
      const rawItems: OfflineCacheItem[] = groupMap.get(gk) ?? [];
      if (rawItems.length === 0) {
        continue;
      }
      const sorted: OfflineCacheItem[] = rawItems.length > 1 ? this.sortGroupItems(rawItems) : rawItems;
      let totalBytes: number = 0;
      let cover: string = '';
      let ownerName: string = '';
      let groupTitle: string = '';
      const partNames: string[] = [];
      for (let j = 0; j < sorted.length; j++) {
        const it: OfflineCacheItem = sorted[j];
        totalBytes += it.sizeBytes;
        if (cover === '' && it.cover !== '') {
          cover = it.cover;
        }
        if (ownerName === '' && it.ownerName !== '') {
          ownerName = it.ownerName;
        }
        if (groupTitle === '' && (it.groupTitle ?? '') !== '') {
          groupTitle = it.groupTitle ?? '';
        }
        if (partNames.length < 3) {
          const pName: string = (it.partTitle ?? '').trim() !== ''
            ? (it.partTitle ?? '').trim()
            : ((it.partIndex ?? 0) > 0 ? ('P' + String(it.partIndex)) : it.title);
          partNames.push(pName);
        }
      }
      if (groupTitle === '') {
        groupTitle = sorted[0].title;
      }
      const preview: string = partNames.join('、') + (sorted.length > 3 ? (' 等 ' + String(sorted.length) + ' 项') : '');
      groups.push({
        key: gk,
        title: groupTitle,
        cover: cover,
        ownerName: ownerName,
        totalBytes: totalBytes,
        items: sorted,
        previewParts: preview,
        isSeason: gk.indexOf('season:') === 0 || gk.indexOf('season_title:') === 0
      });
    }
    return groups;
  }

  private cachesInGroup(groupKey: string): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      if (this.resolveCacheGroupKey(this.caches[i]) === groupKey) {
        out.push(this.caches[i]);
      }
    }
    return this.sortGroupItems(out);
  }

  private activeGroupTitle(): string {
    if (this.activeGroupKey === '') {
      return '';
    }
    const items: OfflineCacheItem[] = this.cachesInGroup(this.activeGroupKey);
    if (items.length === 0) {
      return '合集分P';
    }
    for (let i = 0; i < items.length; i++) {
      const gt: string = (items[i].groupTitle ?? '').trim();
      if (gt !== '') {
        return gt;
      }
    }
    return items[0].title;
  }

  private applyInitialFocusIfNeeded(): void {
    if (this.focusApplied || this.mode !== 'offline' || this.offlineParam === undefined) {
      return;
    }
    this.focusApplied = true;
    const focusGk: string = (this.offlineParam.focusGroupKey ?? '').trim();
    const focusBvid: string = (this.offlineParam.focusBvid ?? '').trim();
    const candidateKeys: string[] = [];
    if (focusGk !== '') {
      candidateKeys.push(focusGk);
    }
    if (focusBvid !== '') {
      const bk: string = 'bvid:' + focusBvid;
      if (candidateKeys.indexOf(bk) < 0) {
        candidateKeys.push(bk);
      }
    }
    for (let i = 0; i < candidateKeys.length; i++) {
      const matched: OfflineCacheItem[] = this.cachesInGroup(candidateKeys[i]);
      if (matched.length >= 2) {
        this.offlineTab = 'all';
        this.activeFolderId = '';
        this.activeGroupKey = candidateKeys[i];
        return;
      }
    }
  }

  private reconcileActiveGroupAndSelection(): void {
    if (this.activeGroupKey !== '' && this.cachesInGroup(this.activeGroupKey).length === 0) {
      this.activeGroupKey = '';
      this.editMode = false;
      this.selectedKeys = [];
      return;
    }
    if (this.selectedKeys.length > 0) {
      const validKeys: Set<string> = new Set<string>();
      const curList: OfflineCacheItem[] = this.activeOfflineCaches();
      for (let i = 0; i < curList.length; i++) {
        validKeys.add(this.cacheItemKey(curList[i]));
      }
      const nextSel: string[] = [];
      for (let i = 0; i < this.selectedKeys.length; i++) {
        if (validKeys.has(this.selectedKeys[i])) {
          nextSel.push(this.selectedKeys[i]);
        }
      }
      this.selectedKeys = nextSel;
    }
  }

  private isKeySelected(key: string): boolean {
    return this.selectedKeys.indexOf(key) >= 0;
  }

  private toggleKeySelected(key: string): void {
    Haptics.tick();
    const idx: number = this.selectedKeys.indexOf(key);
    if (idx >= 0) {
      const next: string[] = [];
      for (let i = 0; i < this.selectedKeys.length; i++) {
        if (i !== idx) {
          next.push(this.selectedKeys[i]);
        }
      }
      this.selectedKeys = next;
    } else {
      const next: string[] = this.selectedKeys.slice();
      next.push(key);
      this.selectedKeys = next;
    }
  }

  private isAllVisibleSelected(): boolean {
    const list: OfflineCacheItem[] = this.activeOfflineCaches();
    return list.length > 0 && this.selectedKeys.length >= list.length;
  }

  private toggleSelectAllVisible(): void {
    Haptics.tick();
    const list: OfflineCacheItem[] = this.activeOfflineCaches();
    if (this.isAllVisibleSelected()) {
      this.selectedKeys = [];
    } else {
      const all: string[] = [];
      for (let i = 0; i < list.length; i++) {
        all.push(this.cacheItemKey(list[i]));
      }
      this.selectedKeys = all;
    }
  }

  private selectedTotalBytes(): number {
    if (this.selectedKeys.length === 0) {
      return 0;
    }
    const selSet: Set<string> = new Set<string>(this.selectedKeys);
    let total: number = 0;
    for (let i = 0; i < this.caches.length; i++) {
      if (selSet.has(this.cacheItemKey(this.caches[i]))) {
        total += this.caches[i].sizeBytes;
      }
    }
    return total;
  }

  private deleteSelectedCaches(): void {
    if (this.selectedKeys.length === 0) {
      Toast.info('请先勾选要删除的分 P');
      return;
    }
    const count: number = this.selectedKeys.length;
    const freedBytes: number = this.selectedTotalBytes();
    Haptics.soft();
    this.caches = PrefsStore.deleteOfflineCaches(this.selectedKeys);
    this.selectedKeys = [];
    this.reconcileActiveGroupAndSelection();
    if (this.activeOfflineCaches().length === 0) {
      this.editMode = false;
    }
    Toast.ok('已删除 ' + String(count) + ' 个缓存，释放 ' + Format.bytes(freedBytes));
  }

  private totalBytesOf(items: OfflineCacheItem[]): number {
    let total: number = 0;
    for (let i = 0; i < items.length; i++) {
      total += items[i].sizeBytes;
    }
    return total;
  }

  private displayTitleOf(c: OfflineCacheItem, inGroup: boolean): string {
    const pt: string = (c.partTitle ?? '').trim();
    if (inGroup && pt !== '') {
      return pt;
    }
    return c.title;
  }

  private cachesInFolder(folderId: string): OfflineCacheItem[] {
    const out: OfflineCacheItem[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      const fid: string = this.caches[i].folderId ?? '';
      if (fid === folderId) {
        out.push(this.caches[i]);
      }
    }
    return out;
  }

  private folderNameOf(folderId: string): string {
    if (folderId === '') {
      return '默认未归档';
    }
    for (let i = 0; i < this.cacheFolders.length; i++) {
      if (this.cacheFolders[i].id === folderId) {
        return this.cacheFolders[i].name;
      }
    }
    return '离线文件夹';
  }

  private async exportCacheToSystemFolder(c: OfflineCacheItem): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || c.filePath === '') {
      Toast.err('未找到本地缓存文件');
      return;
    }
    Haptics.tap();
    const cleaned: string = c.title.replace(/[\\/:*?"<>|\r\n\t]/g, '_').replace(/\s+/g, ' ').trim();
    const fileName: string = (cleaned !== '' ? cleaned.slice(0, 56) : c.bvid) + '_' + c.bvid + '.mp4';
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [fileName];
      saveOpts.fileSuffixChoices = ['MP4 视频|.mp4'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0 || uris[0] === '') {
        return;
      }
      const srcFd = fileIo.openSync(c.filePath, fileIo.OpenMode.READ_ONLY);
      const dstFd = fileIo.openSync(uris[0], fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.copyFileSync(srcFd.fd, dstFd.fd);
      fileIo.closeSync(srcFd.fd);
      fileIo.closeSync(dstFd.fd);
      Haptics.success();
      Toast.ok('已导出至所选系统文件夹');
    } catch (_e) {
      Toast.err('导出至系统文件夹失败');
    }
  }

  private async saveExportingCacheToGallery(result: SaveButtonOnClickResult, error?: BusinessError<void>): Promise<void> {
    if (this.savingGallery || this.exportingCache === null) {
      return;
    }
    const targetItem: OfflineCacheItem = this.exportingCache;
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('保存环境未就绪，请重试');
      return;
    }
    this.savingGallery = true;
    try {
      const res: VideoGallerySaveResult = await VideoGalleryHelper.saveSingleFromSaveButton(
        ctx,
        VideoGalleryHelper.targetFromCacheItem(targetItem),
        result,
        error
      );
      if (this.pageDisposed) {
        if (res.ok) {
          PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
        }
        return;
      }
      if (res.ok) {
        this.caches = PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
        if (this.exportingCache !== null &&
          this.exportingCache.bvid === targetItem.bvid &&
          this.exportingCache.cid === targetItem.cid) {
          this.exportingCache = {
            bvid: targetItem.bvid,
            cid: targetItem.cid,
            title: targetItem.title,
            cover: targetItem.cover,
            ownerName: targetItem.ownerName,
            qualityLabel: targetItem.qualityLabel,
            filePath: targetItem.filePath,
            sizeBytes: targetItem.sizeBytes,
            durationSec: targetItem.durationSec,
            createdAt: targetItem.createdAt,
            folderId: targetItem.folderId,
            subtitleCuesJson: targetItem.subtitleCuesJson,
            partTitle: targetItem.partTitle,
            partIndex: targetItem.partIndex,
            groupKey: targetItem.groupKey,
            groupTitle: targetItem.groupTitle,
            epId: targetItem.epId,
            savedToGallery: true,
            gallerySavedAt: Date.now()
          };
        }
        this.exportSheetOpen = false;
        Haptics.success();
        Toast.ok(res.message);
      } else if (res.canceled) {
        Toast.info(res.message);
      } else {
        Toast.err(res.message);
      }
    } finally {
      if (!this.pageDisposed) {
        this.savingGallery = false;
      }
    }
  }

  private async shareExportingCacheVideo(): Promise<void> {
    if (this.sharingVideo || this.exportingCache === null) {
      return;
    }
    const targetItem: OfflineCacheItem = this.exportingCache;
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('分享环境未就绪，请重试');
      return;
    }
    this.sharingVideo = true;
    try {
      const ok: boolean = await VideoGalleryHelper.shareLocalVideoFile(
        ctx,
        targetItem.filePath,
        targetItem.title,
        targetItem.ownerName
      );
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.exportSheetOpen = false;
      } else {
        Toast.err('系统分享暂不可用，可先保存到系统图库后发送');
      }
    } finally {
      if (!this.pageDisposed) {
        this.sharingVideo = false;
      }
    }
  }

  private async saveSelectedCachesToGallery(): Promise<void> {
    if (this.batchSavingGallery) {
      return;
    }
    if (this.selectedKeys.length === 0) {
      Toast.info('请先勾选要保存到图库的视频');
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      Toast.err('保存环境未就绪，请重试');
      return;
    }
    const selSet: Set<string> = new Set<string>(this.selectedKeys);
    const targets: VideoGalleryTarget[] = [];
    for (let i = 0; i < this.caches.length; i++) {
      const item: OfflineCacheItem = this.caches[i];
      if (selSet.has(this.cacheItemKey(item))) {
        targets.push(VideoGalleryHelper.targetFromCacheItem(item));
      }
    }
    if (targets.length === 0) {
      Toast.info('未找到可保存的已选缓存视频');
      return;
    }
    Haptics.tap();
    this.batchSavingGallery = true;
    try {
      const res: VideoGallerySaveResult = await VideoGalleryHelper.saveLocalVideosWithDialog(ctx, targets);
      if (this.pageDisposed) {
        if (res.ok) {
          PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
        }
        return;
      }
      if (res.ok) {
        this.caches = PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
        this.selectedKeys = [];
        this.editMode = false;
        Haptics.success();
        Toast.ok(res.message);
      } else if (res.canceled) {
        Toast.info(res.message);
      } else {
        Toast.err(res.message);
      }
    } finally {
      if (!this.pageDisposed) {
        this.batchSavingGallery = false;
      }
    }
  }

  @Builder
  exportCacheSheet() {
    OfflineExportSheetView({
      item: this.exportingCache,
      savingGallery: this.savingGallery,
      sharingVideo: this.sharingVideo,
      bottomInset: this.bottomInset,
      onClose: () => {
        this.exportSheetOpen = false;
      },
      onSaveToGallery: (result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
        void this.saveExportingCacheToGallery(result, error);
      },
      onShareVideoFile: () => {
        void this.shareExportingCacheVideo();
      },
      onExportSystemFolder: () => {
        const target: OfflineCacheItem | null = this.exportingCache;
        this.exportSheetOpen = false;
        if (target !== null) {
          void this.exportCacheToSystemFolder(target);
        }
      }
    })
  }

  private playCacheList(list: OfflineCacheItem[], startIdx: number): void {
    if (list.length === 0) {
      return;
    }
    const idx: number = Math.max(0, Math.min(list.length - 1, startIdx));
    const targetCard: VideoCardItem = buildVideoCardFromOfflineCache(list[idx]);
    const resumeStartMs: number | undefined = resolveVideoCardAutoResumeMs(targetCard);
    const routeParam: PlayerRouteParam | null = buildPlayerRouteFromOfflineCache(list, idx, resumeStartMs);
    if (routeParam !== null) {
      pushFreshPlayerRoute(this.stack, routeParam);
    }
  }

  @Builder
  createFolderSheet() {
    Column({ space: 12 }) {
      Text('新建离线缓存文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      TextInput({ text: this.newFolderDraft, placeholder: '输入文件夹名称（如：番剧、学习课程、音乐）' })
        .width('100%')
        .height(42)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .padding({ left: 12, right: 12 })
        .onChange((v: string) => { this.newFolderDraft = v; })
      Text('创建文件夹')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 11, bottom: 11 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          const name: string = this.newFolderDraft.trim();
          if (name === '') {
            Toast.info('请输入文件夹名称');
            return;
          }
          this.cacheFolders = PrefsStore.createCacheFolder(name);
          this.newFolderDraft = '';
          this.createFolderOpen = false;
          Haptics.success();
          Toast.ok('已创建文件夹「' + name + '」');
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  @Builder
  moveCacheSheet() {
    Column({ space: 10 }) {
      Text('归档至离线文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Row() {
        Text('默认未归档')
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
        Blank()
        if (this.movingCache !== null && (this.movingCache.folderId ?? '') === '') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .onClick(() => {
        if (this.movingCache !== null) {
          this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, '');
          this.moveSheetOpen = false;
          Haptics.tick();
          Toast.ok('已移出文件夹');
        }
      })

      ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
        Row() {
          SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([Tokens.accent]).margin({ right: 8 })
          Text(f.name)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
          if (this.movingCache !== null && this.movingCache.folderId === f.id) {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([Tokens.accent])
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          if (this.movingCache !== null) {
            this.caches = PrefsStore.moveOfflineCacheToFolder(this.movingCache.bvid, this.movingCache.cid, f.id);
            this.moveSheetOpen = false;
            Haptics.success();
            Toast.ok('已移入「' + f.name + '」');
          }
        })
      }, (f: OfflineCacheFolder) => f.id)
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 10, bottom: 26 })
  }

  private pageTitle(): string {
    if (this.mode === 'notes') {
      return '视频笔记';
    }
    if (this.mode === 'offline') {
      return '离线缓存';
    }
    return 'AI 总结';
  }

  private openByBvid(bvid: string, title: string, cover: string): void {
    HeroTransition.clearPendingPlayerSource();
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: 0,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: '',
      ownerMid: 0,
      ownerFace: '',
      duration: 0,
      forcePlayerPage: true
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private activeOfflineCaches(): OfflineCacheItem[] {
    if (this.offlineTab === 'folders' && this.activeFolderId !== '') {
      return this.cachesInFolder(this.activeFolderId);
    }
    if (this.offlineTab === 'all' && this.activeGroupKey !== '') {
      return this.cachesInGroup(this.activeGroupKey);
    }
    return this.caches;
  }

  private visibleQueueTasks(): OfflineQueueTaskSnapshot[] {
    if (this.offlineTab === 'folders') {
      return [];
    }
    if (this.activeGroupKey === '') {
      return this.queueTasks;
    }
    const out: OfflineQueueTaskSnapshot[] = [];
    for (let i = 0; i < this.queueTasks.length; i++) {
      const t: OfflineQueueTaskSnapshot = this.queueTasks[i];
      const gk: string = t.groupKey !== '' ? t.groupKey : ('bvid:' + t.bvid);
      if (gk === this.activeGroupKey) {
        out.push(t);
      }
    }
    return out;
  }

  private isGroupedRootView(): boolean {
    return this.offlineTab === 'all' && this.activeGroupKey === '' && !this.editMode;
  }

  private hasOfflineBackRow(): boolean {
    return (this.offlineTab === 'folders' && this.activeFolderId !== '') ||
      (this.offlineTab === 'all' && this.activeGroupKey !== '');
  }

  private hasOfflineRightAction(): boolean {
    return (this.offlineTab === 'folders' && this.activeFolderId === '') || this.activeOfflineCaches().length > 0;
  }

  private offlineTitleH(): number {
    return this.topInset + (this.hasOfflineBackRow() ? 150 : 108);
  }

  private offlineContentTopPad(): number {
    return this.topInset + (this.hasOfflineBackRow() ? 144 : 102);
  }

  private offlineTitlePillMaxW(): number {
    const showingDualPills: boolean = !this.editMode &&
      !(this.offlineTab === 'folders' && this.activeFolderId === '') &&
      this.activeOfflineCaches().length > 0;
    const rightReserve: number = showingDualPills ? 152 : (this.hasOfflineRightAction() ? 124 : 12);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(96, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  private handleOfflineBack(): boolean {
    if (this.mode !== 'offline') {
      return false;
    }
    if (this.exportSheetOpen) {
      this.exportSheetOpen = false;
      return true;
    }
    if (this.editMode) {
      Haptics.tick();
      this.editMode = false;
      this.selectedKeys = [];
      return true;
    }
    if (this.offlineTab === 'all' && this.activeGroupKey !== '') {
      Haptics.tick();
      this.activeGroupKey = '';
      return true;
    }
    if (this.offlineTab === 'folders' && this.activeFolderId !== '') {
      Haptics.tick();
      this.activeFolderId = '';
      return true;
    }
    return false;
  }

  @Builder
  offlineQueueSection() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        LoadingProgress()
          .width(15)
          .height(15)
          .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        Text('正在缓存 (' + String(this.visibleQueueTasks().length) + ')')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        Text('全部取消')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.err)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            OfflineCacheManager.cancelAll();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.cloud_and_arrow_down'))
          .fontSize(13)
          .fontColor([this.bgOfflineDownload ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent) : (this.themeDark ? Tokens.dim2 : Tokens.dim2)])
        Text(formatOfflineQueueBgBadge(this.bgOfflineDownload, this.offlineBgTaskActive))
          .fontSize(11)
          .fontColor(this.bgOfflineDownload ? (this.themeDark ? Tokens.dim : Tokens.dim) : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .id('offline_queue_bg_status_pill')
      .width('100%')
      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
      .borderRadius(Tokens.rSm)
      .backgroundColor(this.themeDark ? Tokens.surface2 : Tokens.surface2)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        if (!this.bgOfflineDownload) {
          Haptics.toggle(true);
          PrefsStore.setBgOfflineDownload(true);
          OfflineCacheManager.syncBackgroundDownloadSetting(true);
          Toast.info(formatBgOfflineDownloadToast(true));
        } else {
          Haptics.tick();
          Toast.info('后台离线缓存已开启，可直接切后台或息屏继续下载');
        }
      })

      ForEach(this.visibleQueueTasks(), (t: OfflineQueueTaskSnapshot) => {
        OfflineQueueTaskRow({
          taskBvid: t.bvid,
          taskCid: t.cid,
          fallbackTask: t,
          onCancel: () => {
            OfflineCacheManager.cancelTask(t.bvid, t.cid);
          }
        })
      }, (t: OfflineQueueTaskSnapshot) => 'q_' + t.key)
    }
    .width('100%')
    .padding(12)
    .margin({ bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
  }

  @Builder
  offlineListGroupHeader() {
    Column({ space: 0 }) {
      if (this.pendingGalleryCount > 0) {
        Row({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          Column({ space: 2 }) {
            Text('有 ' + String(this.pendingGalleryCount) + ' 个新缓存视频待保存至图库')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text('点击立即同步到系统图库，方便在其他应用中发送和分享')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('立即保存')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tap();
              void OfflineCacheManager.flushPendingGalleryExports();
            })
        }
        .id('offline_pending_gallery_banner')
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .margin({ bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))
        .alignItems(VerticalAlign.Center)
      }
      if (this.visibleQueueTasks().length > 0) {
        this.offlineQueueSection()
      }
      if (this.offlineTab === 'all' && this.activeGroupKey !== '' && this.activeOfflineCaches().length > 0) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text(this.activeGroupTitle())
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('已缓存 ' + String(this.activeOfflineCaches().length) + ' 个分 P · 共占用 ' +
              Format.bytes(this.totalBytesOf(this.activeOfflineCaches())))
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text(this.editMode ? '退出管理' : '批量删无用P')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.editMode ? Tokens.fg : Tokens.err)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.editMode ? Tokens.surface2 : '#1AE53945')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tick();
              this.editMode = !this.editMode;
              if (!this.editMode) {
                this.selectedKeys = [];
              }
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .margin({ bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
  }

  @Builder
  offlineCacheItemCard(c: OfflineCacheItem, cIdx: number, inGroup: boolean, playSource: OfflineCacheItem[]) {
    Row({ space: 8 }) {
      if (this.editMode) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.isKeySelected(this.cacheItemKey(c))) {
            SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
              .fontSize(22)
              .fontColor([Tokens.err])
          } else {
            Row()
              .width(20)
              .height(20)
              .borderRadius(10)
              .border({ width: 1.6, color: Tokens.dim2 })
          }
        }
        .width(26)
        .height(26)
        .flexShrink(0)
      }

      Stack({ alignContent: Alignment.BottomEnd }) {
        if (c.cover !== '') {
          Image(c.cover)
            .id('hl_off_' + c.bvid + '_' + c.cid)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.play_square'))
              .fontSize(20)
              .fontColor([Tokens.dim2])
          }
          .width('100%')
          .height('100%')
          .backgroundColor(Tokens.surface2)
        }

        if ((c.partIndex ?? 0) > 0 && inGroup) {
          Text('P' + String(c.partIndex))
            .fontSize(9.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
            .borderRadius(5)
            .backgroundColor('#99000000')
            .position({ x: 4, y: 4 })
            .hitTestBehavior(HitTestMode.None)
        }

        if (c.durationSec > 0) {
          Text(Format.duration(c.durationSec))
            .fontSize(9.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor('#FFFFFF')
            .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
            .borderRadius(4)
            .backgroundColor('#8C000000')
            .margin({ right: 4, bottom: 4 })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(this.editMode ? 96 : 102)
      .height(this.editMode ? 58 : 62)
      .borderRadius(Tokens.rMd)
      .clip(true)
      .backgroundColor(Tokens.surface2)
      .flexShrink(0)

      Column({ space: 4 }) {
        Text(this.displayTitleOf(c, inGroup))
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 4 }) {
          Text(
            c.qualityLabel + ' · ' + Format.bytes(c.sizeBytes) +
            ((c.folderId ?? '') !== '' ? (' · ' + this.folderNameOf(c.folderId ?? '')) : '')
          )
            .fontSize(10.5)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (formatGallerySavedBadge(this.isCacheSavedToGallery(c.bvid, c.cid)) !== '') {
            Text(formatGallerySavedBadge(true))
              .fontSize(9)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.ok)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 })
              .borderRadius(4)
              .backgroundColor('#1F10B981')
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (!this.editMode) {
        Row({ space: 0 }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .id('offline_item_export_btn_' + c.bvid + '_' + String(c.cid))
            .fontSize(15.5)
            .fontColor([this.isCacheSavedToGallery(c.bvid, c.cid) ? Tokens.ok : Tokens.dim])
            .padding(4.5)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('保存到系统图库或分享')
            .onClick(() => {
              Haptics.tap();
              this.exportingCache = c;
              this.exportSheetOpen = true;
            })

          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(15.5)
            .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            .padding(4.5)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('归档至文件夹')
            .onClick(() => {
              Haptics.tap();
              this.movingCache = c;
              this.moveSheetOpen = true;
            })

          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(15.5)
            .fontColor([Tokens.err])
            .padding(4.5)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('删除此缓存')
            .onClick(() => {
              const freed: string = Format.bytes(c.sizeBytes);
              Haptics.soft();
              this.caches = PrefsStore.deleteOfflineCache(c.bvid, c.cid);
              this.reconcileActiveGroupAndSelection();
              Toast.ok('已删除缓存，释放 ' + freed);
            })
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
    }
    .width('100%')
    .padding(10)
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.editMode && this.isKeySelected(this.cacheItemKey(c))
      ? Tokens.accentTintCard
      : Mat.cardBg(this.hdsOn))
    .border(this.editMode && this.isKeySelected(this.cacheItemKey(c))
      ? { width: 1, color: Tokens.accentTintBorder }
      : Mat.cardBorder(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      if (this.editMode) {
        this.toggleKeySelected(this.cacheItemKey(c));
        return;
      }
      Haptics.tap();
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        'hl_off_' + c.bvid + '_' + c.cid,
        Tokens.rMd,
        HeroTransition.playerMatchKey(c.bvid)
      );
      this.playCacheList(playSource, cIdx);
    })
  }

  @Builder
  offlineTopBar() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: this.offlineTitleH(),
          topInset: this.topInset,
          doubleRow: this.offlineTitleH() > this.topInset + FloatingBarSpec.SINGLE_H + 16,
          immersive: false
        })
          .zIndex(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        // 第一行：悬浮返回圆钮 + 离线缓存标题胶囊 + 右侧悬浮操作玻璃胶囊（新建文件夹 / 管理 / 连播）
        Row({ space: 10 }) {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 40,
              iconSize: 20,
              onTap: () => {
                if (!this.handleOfflineBack()) {
                  this.stack.pop();
                }
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

          Row() {
            FloatingTitlePill({
              title: '离线缓存',
              subtitle: '',
              maxWidthVp: this.offlineTitlePillMaxW()
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

          Blank()
            .hitTestBehavior(HitTestMode.None)

          if (this.offlineTab === 'folders' && this.activeFolderId === '') {
            Row() {
              FloatingTextPill({
                label: '新建文件夹',
                leadingSymbol: $r('sys.symbol.plus'),
                accentText: true,
                onTap: () => {
                  this.createFolderOpen = true;
                }
              })
            }
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          } else if (this.activeOfflineCaches().length > 0) {
            Row({ space: 6 }) {
              if (this.editMode) {
                FloatingTextPill({
                  label: '完成',
                  accentText: true,
                  onTap: () => {
                    Haptics.tick();
                    this.editMode = false;
                    this.selectedKeys = [];
                  }
                })
              } else {
                FloatingTextPill({
                  label: '管理',
                  accentText: false,
                  onTap: () => {
                    Haptics.tick();
                    this.editMode = true;
                    this.selectedKeys = [];
                  }
                })
                FloatingTextPill({
                  label: '连播',
                  leadingSymbol: $r('sys.symbol.play_fill'),
                  accentText: true,
                  onTap: () => {
                    HeroTransition.clearPendingPlayerSource();
                    Haptics.confirm();
                    this.playCacheList(this.activeOfflineCaches(), 0);
                  }
                })
              }
            }
            .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
            .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
            .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
            .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
          }
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .alignItems(VerticalAlign.Center)

        // 第二行：全部缓存 / 文件夹 悬浮液态玻璃分段胶囊（对齐首页与搜索页原生沉浸光感）
        Row() {
          SlidingSegment({
            options: OFFLINE_VIEW_TABS,
            selected: this.offlineTab,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            onSelect: (id: string) => {
              this.offlineTab = id;
              this.editMode = false;
              this.selectedKeys = [];
              if (id === 'all') {
                this.activeFolderId = '';
              } else {
                this.activeGroupKey = '';
              }
            }
          })
        }
        .width('100%')
        .hitTestBehavior(HitTestMode.Transparent)

        // 第三行（查看子文件夹 或 查看合集/多P分P列表时出现）：悬浮液态玻璃返回胶囊
        if (this.hasOfflineBackRow()) {
          Row() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(13)
                .maxFontScale(1.15)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              Text(this.offlineTab === 'folders'
                ? ('返回文件夹列表 · ' + this.folderNameOf(this.activeFolderId))
                : ('返回全部缓存 · ' + this.activeGroupTitle()))
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: Math.max(180, this.winWidthVp - resolvePagePad(this.winWidthVp) * 2 - 48) })
            }
            .height(34)
            .padding({ left: 12, right: 14 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, false, this.themeDark, this.materialQuality, this.glassStrength))
            .border(Mat.floatingBorder(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .shadow(Mat.floatingShadow(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.capsule(resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn), true, this.themeDark, this.materialQuality, this.glassStrength))
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              this.editMode = false;
              this.selectedKeys = [];
              if (this.offlineTab === 'folders') {
                this.activeFolderId = '';
              } else {
                this.activeGroupKey = '';
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
      .alignItems(HorizontalAlign.Start)
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp) + this.titleBtnRightReserveVp,
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  pageTopBar() {
    if (this.mode === 'offline') {
      this.offlineTopBar()
    } else {
      SubPageHeader({
        title: this.pageTitle(),
        onBack: () => {
          this.stack.pop();
        }
      })
    }
  }

  build() {
    NavDestination() {
      Column() {
        if (this.mode === 'ai') {
          if (this.summaries.length === 0) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.wand_and_stars'),
              title: '还没有 AI 总结记录',
              desc: '在视频播放页切换「AI 总结」即可一键生成并自动归档'
            })
          } else {
            List({ space: 10, scroller: this.aiListScroller }) {
              ListItem() {
                Row().width('100%').height(FloatingBarSpec.contentTopPad(this.topInset, false))
              }
              ForEach(this.summaries, (item: AiSummaryItem) => {
                ListItem() {
                  Column({ space: 8 }) {
                    Text(item.title)
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                    Text(item.summary)
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)
                      .maxLines(4)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    try {
                      this.aiListScroller.closeAllSwipeActions();
                    } catch (_e) {
                    }
                    this.openByBvid(item.bvid, item.title, item.cover);
                  })
                }
                .swipeAction({
                  end: {
                    builder: () => {
                      this.aiSummarySwipeEnd(item);
                    },
                    actionAreaDistance: 84,
                    onAction: () => {
                      this.deleteAiSummaryItem(item);
                    },
                    onEnterActionArea: () => {
                      Haptics.tick();
                    }
                  },
                  edgeEffect: SwipeEdgeEffect.Spring
                })
              }, (item: AiSummaryItem) => item.bvid)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), bottom: this.resolvedBottomOffset(20) })
            .scrollBar(BarState.Off)
          }
        } else if (this.mode === 'notes') {
          if (this.notes.length === 0) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.square_and_pencil'),
              title: '还没有视频笔记',
              desc: '在视频播放页评论区点击「记笔记」即可记录带时间戳的灵感'
            })
          } else {
            List({ space: 10 }) {
              ListItem() {
                Row().width('100%').height(FloatingBarSpec.contentTopPad(this.topInset, false))
              }
              ForEach(this.notes, (n: VideoNoteItem) => {
                ListItem() {
                  Column({ space: 6 }) {
                    Row() {
                      Text(n.title)
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(Format.duration(n.timestampSec))
                        .fontSize(11)
                        .fontColor(Tokens.accent)
                        .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    .width('100%')

                    Text(n.content)
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.dim)
                      .lineHeight(20)

                    Row() {
                      Blank()
                      Text('删除')
                        .fontSize(11.5)
                        .fontColor(Tokens.err)
                        .onClick(() => {
                          Haptics.soft();
                          this.notes = PrefsStore.deleteNote(n.id);
                          Toast.ok('已删除笔记');
                        })
                    }
                    .width('100%')
                  }
                  .width('100%')
                  .padding(14)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .alignItems(HorizontalAlign.Start)
                  .onClick(() => {
                    Haptics.tap();
                    this.openByBvid(n.bvid, n.title, n.cover);
                  })
                }
              }, (n: VideoNoteItem) => n.id)
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.resolvedBottomOffset(20) })
            .scrollBar(BarState.Off)
          }
        } else {
          // 离线缓存管理（内容全屏穿透顶栏羽化模糊与悬浮液态玻璃胶囊）
          Column() {
            if (this.offlineTab === 'folders' && this.activeFolderId === '') {
              List({ space: 10 }) {
                // 默认未归档文件夹
                ListItem() {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.folder_fill'))
                        .fontSize(22)
                        .fontColor([Tokens.dim])
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(12)
                    .backgroundColor(Tokens.surface2)

                    Column({ space: 3 }) {
                      Text('默认未归档')
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                      Text(this.cachesInFolder('').length + ' 个离线视频')
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
                  }
                  .width('100%')
                  .padding(12)
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(Mat.cardBg(this.hdsOn))
                  .border(Mat.cardBorder(this.hdsOn))
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    Haptics.tap();
                    this.offlineTab = 'all';
                  })
                }

                ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.folder_fill'))
                          .fontSize(22)
                          .fontColor([Tokens.accent])
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(12)
                      .backgroundColor(Tokens.accentSoft)

                      Column({ space: 3 }) {
                        Text(f.name)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        Text(this.cachesInFolder(f.id).length + ' 个离线视频')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([Tokens.dim2])
                        .padding(6)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                        .onClick(() => {
                          Haptics.soft();
                          this.cacheFolders = PrefsStore.deleteCacheFolder(f.id);
                          this.caches = PrefsStore.loadOfflineCaches();
                          Toast.ok('已删除文件夹，视频已保留在全部缓存');
                        })
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                    .onClick(() => {
                      Haptics.tap();
                      this.activeFolderId = f.id;
                    })
                  }
                }, (f: OfflineCacheFolder) => f.id + '_' + this.cachesInFolder(f.id).length)
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.resolvedBottomOffset(20))
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            } else if (this.activeOfflineCaches().length === 0 && this.visibleQueueTasks().length === 0) {
              Column() {
                EmptyStateView({
                  symbol: $r('sys.symbol.arrow_down_circle'),
                  title: this.activeFolderId !== '' ? '该文件夹暂无视频' : '暂无离线缓存',
                  desc: this.activeFolderId !== ''
                    ? '在「全部缓存」中点击视频右侧文件夹图标即可归档移入'
                    : '在视频播放页点击「缓存」即可选择分 P 离线保存'
                })
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ top: this.offlineContentTopPad() })
              .justifyContent(FlexAlign.Center)
            } else if (this.isGroupedRootView()) {
              List({ space: 10 }) {
                ListItemGroup({ header: () => { this.offlineListGroupHeader(); }, space: 10 }) {
                  ForEach(
                    this.buildOfflineGroups(this.caches),
                    (g: OfflineCacheGroup) => {
                      ListItem() {
                        if (g.items.length >= 2) {
                          // 多 P / 合集聚合卡片：点击进入按分 P 查看与删除无用 P
                          Row({ space: 10 }) {
                            Stack({ alignContent: Alignment.BottomEnd }) {
                              if (g.cover !== '') {
                                Image(g.cover)
                                  .width('100%')
                                  .height('100%')
                                  .objectFit(ImageFit.Cover)
                                  .backgroundColor(Tokens.surface2)
                              } else {
                                Stack({ alignContent: Alignment.Center }) {
                                  SymbolGlyph($r('sys.symbol.rectangle_stack'))
                                    .fontSize(22)
                                    .fontColor([Tokens.dim2])
                                }
                                .width('100%')
                                .height('100%')
                                .backgroundColor(Tokens.surface2)
                              }

                              Text(g.isSeason ? '合集' : '多P')
                                .fontSize(9.5)
                                .maxFontScale(1.15)
                                .maxLines(1)
                                .fontWeight(FontWeight.Bold)
                                .fontColor(Tokens.accentInk)
                                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                .borderRadius(5)
                                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                                .position({ x: 4, y: 4 })
                                .hitTestBehavior(HitTestMode.None)

                              Text('共 ' + String(g.items.length) + ' P')
                                .fontSize(9.5)
                                .maxFontScale(1.15)
                                .maxLines(1)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                .borderRadius(4)
                                .backgroundColor('#A6000000')
                                .margin({ right: 4, bottom: 4 })
                                .hitTestBehavior(HitTestMode.None)
                            }
                            .width(112)
                            .height(66)
                            .borderRadius(Tokens.rMd)
                            .clip(true)
                            .backgroundColor(Tokens.surface2)
                            .flexShrink(0)

                            Column({ space: 4 }) {
                              Text(g.title)
                                .fontSize(Tokens.fsFoot)
                                .fontWeight(FontWeight.Bold)
                                .fontColor(Tokens.fg)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              Text(String(g.items.length) + ' 个分P · ' + Format.bytes(g.totalBytes))
                                .fontSize(11)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                              Text('含：' + g.previewParts)
                                .fontSize(11)
                                .fontColor(Tokens.dim2)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }
                            .layoutWeight(1)
                            .alignItems(HorizontalAlign.Start)

                            Row({ space: 3 }) {
                              Text('管理分P')
                                .fontSize(11)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.dim)
                              SymbolGlyph($r('sys.symbol.chevron_right'))
                                .fontSize(13)
                                .fontColor([Tokens.dim2])
                            }
                            .padding({ left: 8, right: 6, top: 5, bottom: 5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.surface2)
                            .alignItems(VerticalAlign.Center)
                            .flexShrink(0)
                          }
                          .width('100%')
                          .padding(10)
                          .borderRadius(Tokens.rCard)
                          .backgroundColor(Mat.cardBg(this.hdsOn))
                          .border(Mat.cardBorder(this.hdsOn))
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                          .onClick(() => {
                            Haptics.tap();
                            this.activeGroupKey = g.key;
                          })
                        } else {
                          this.offlineCacheItemCard(g.items[0], this.caches.indexOf(g.items[0]), false, this.caches)
                        }
                      }
                    },
                    (g: OfflineCacheGroup) => 'og_' + g.key + '_' + String(g.items.length) + '_' + String(g.totalBytes) + '_' + (g.items.length > 0 ? (g.items[0].folderId ?? '') : '')
                  )
                }
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.resolvedBottomOffset(20))
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            } else {
              List({ space: 10 }) {
                ListItemGroup({ header: () => { this.offlineListGroupHeader(); }, space: 10 }) {
                  ForEach(
                    this.activeOfflineCaches(),
                    (c: OfflineCacheItem, cIdx: number) => {
                      ListItem() {
                        this.offlineCacheItemCard(c, cIdx, this.activeGroupKey !== '', this.activeOfflineCaches())
                      }
                    },
                    (c: OfflineCacheItem) => c.bvid + '_' + c.cid + '_' + (c.folderId ?? '') + '_' + (this.editMode ? 'e' : 'n') + '_' + (this.isKeySelected(this.cacheItemKey(c)) ? '1' : '0')
                  )
                }
              }
              .lanes(resolveListColumns(this.winWidthVp, 760), 10)
              .contentStartOffset(this.offlineContentTopPad())
              .contentEndOffset(this.editMode ? 16 : this.resolvedBottomOffset(20))
              .layoutWeight(1)
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
              .scrollBar(BarState.Off)
            }

            // 底部批量操作栏（管理模式：多选批量保存至图库或一键删除释放空间）
            if (this.editMode && this.activeOfflineCaches().length > 0) {
              Row({ space: 8 }) {
                Row({ space: 5 }) {
                  SymbolGlyph(this.isAllVisibleSelected()
                    ? $r('sys.symbol.checkmark_circle_fill')
                    : $r('sys.symbol.list_bullet'))
                    .fontSize(15)
                    .fontColor([this.isAllVisibleSelected() ? Tokens.accent : Tokens.fg])
                  Text(this.isAllVisibleSelected() ? '取消' : '全选')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                }
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.toggleSelectAllVisible();
                })

                Column({ space: 1 }) {
                  Text('已选 ' + String(this.selectedKeys.length) + ' 项')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  if (this.selectedKeys.length > 0) {
                    Text(Format.bytes(this.selectedTotalBytes()))
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(this.batchSavingGallery ? '保存中...' : '存至图库')
                  .id('offline_batch_save_gallery_btn')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.selectedKeys.length > 0
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Tokens.dim2)
                  .opacity(this.selectedKeys.length > 0 && !this.batchSavingGallery ? 1 : 0.55)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    void this.saveSelectedCachesToGallery();
                  })

                Text(this.selectedKeys.length > 0
                  ? ('删除 (' + String(this.selectedKeys.length) + ')')
                  : '删除')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 12, right: 12, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.selectedKeys.length > 0 ? Tokens.err : Tokens.dim2)
                  .opacity(this.selectedKeys.length > 0 ? 1 : 0.55)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    this.deleteSelectedCaches();
                  })
              }
              .width('100%')
              .padding({
                left: resolvePagePad(this.winWidthVp),
                right: resolvePagePad(this.winWidthVp),
                top: 10,
                bottom: Math.max(12, this.bottomInset)
              })
              .backgroundColor(Tokens.surface)
              .border({ width: { top: 0.8 }, color: Tokens.line })
              .alignItems(VerticalAlign.Center)
            }

            Row().width(0).height(0)
              .bindSheet($$this.createFolderOpen, this.createFolderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.createFolderOpen = false;
              }))
            Row().width(0).height(0)
              .bindSheet($$this.moveSheetOpen, this.moveCacheSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.moveSheetOpen = false;
              }))
            Row().width(0).height(0)
              .bindSheet($$this.exportSheetOpen, this.exportCacheSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
                this.exportSheetOpen = false;
              }))
          }
          .layoutWeight(1)
          .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      {
        builder: () => { this.pageTopBar(); },
        height: this.mode === 'offline' ? this.offlineTitleH() : FloatingBarSpec.titleH(this.topInset, false)
      },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onShown(() => {
      this.reload();
    })
    .onBackPressed(() => {
      return this.handleOfflineBack();
    })
  }
}
