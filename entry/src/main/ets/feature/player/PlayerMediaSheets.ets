import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  FansMedalItem,
  FavFolderItem,
  LiveQualityOption,
  OfflineCacheFolder,
  OfflineCacheItem,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoViewPoint,
  WhisperSessionItem
} from '../../common/Types';
import { isHdrQuality, liveQualityLabelOf, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { OfflineCacheManager, OfflineQueueTaskSnapshot } from '../../core/storage/OfflineCacheManager';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { SPEED_LIST } from './PlayerModels';

/** 播放页下载与离线缓存浮层（对齐 PiliPro：支持选 P / 选合集单集缓存、缓存全部、直达查看缓存与文件夹归档） */
@Component
export struct PlayerDownloadSheetView {
  @Prop downloadQn: number = 80;
  @Prop cacheFolders: OfflineCacheFolder[] = [];
  @Prop selectedFolderId: string = '';
  @Prop newCacheFolderDraft: string = '';
  @Prop hasMultiParts: boolean = false;
  @Prop hasSeasonEpisodes: boolean = false;
  @Prop isBangumi: boolean = false;
  @Prop videoTitle: string = '';
  @Prop videoCover: string = '';
  @Prop videoDurationSec: number = 0;
  @Prop seasonTitle: string = '';
  @Prop currentBvid: string = '';
  @Prop currentCid: number = 0;
  @Prop currentPartIdx: number = 0;
  @Prop currentSeasonEpIdx: number = 0;
  @Prop pages: VideoPagePart[] = [];
  @Prop seasonEpisodes: VideoSeasonEpisode[] = [];

  isCurrentSeasonEpFn: (ep: VideoSeasonEpisode) => boolean = () => false;

  onClose: () => void = () => {};
  onSelectQn: (qn: number) => void = () => {};
  onSelectFolder: (id: string) => void = () => {};
  onSaveSystemFolder: () => void = () => {};
  onCacheCurrent: () => void = () => {};
  onCachePart: (pt: VideoPagePart, idx: number) => void = () => {};
  onCacheSeasonEp: (ep: VideoSeasonEpisode, idx: number) => void = () => {};
  onCacheAllParts: () => void = () => {};
  onCacheAllSeasonEps: () => void = () => {};
  onFolderDraftChange: (v: string) => void = () => {};
  onCreateFolder: () => void = () => {};
  onOpenViewCache: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('mineAssetsTick') @Watch('onSyncStorage') mineAssetsTick: number = 0;
  @StorageLink('offlineQueueTick') @Watch('onSyncStorage') offlineQueueTick: number = 0;

  @State private activeKind: string = ''; // '' | 'parts' | 'season'
  @State private folderPickerOpen: boolean = false;
  @State private cachedItems: OfflineCacheItem[] = [];
  @State private queueTasks: OfflineQueueTaskSnapshot[] = [];

  aboutToAppear(): void {
    this.syncCacheState();
  }

  private onSyncStorage(): void {
    this.syncCacheState();
  }

  private syncCacheState(): void {
    this.cachedItems = PrefsStore.loadOfflineCaches();
    this.queueTasks = OfflineCacheManager.tasksSnapshot();
  }

  private resolvedKind(): string {
    if (this.activeKind === 'parts' && this.hasMultiParts) {
      return 'parts';
    }
    if (this.activeKind === 'season' && this.hasSeasonEpisodes) {
      return 'season';
    }
    if (this.hasMultiParts) {
      return 'parts';
    }
    if (this.hasSeasonEpisodes) {
      return 'season';
    }
    return 'single';
  }

  private selectedFolderName(): string {
    if (this.selectedFolderId === '') {
      return '默认未归档';
    }
    for (let i = 0; i < this.cacheFolders.length; i++) {
      if (this.cacheFolders[i].id === this.selectedFolderId) {
        return this.cacheFolders[i].name;
      }
    }
    return '默认未归档';
  }

  private findCached(bvid: string, cid: number): OfflineCacheItem | null {
    for (let i = 0; i < this.cachedItems.length; i++) {
      const it: OfflineCacheItem = this.cachedItems[i];
      if (it.bvid === bvid && it.cid === cid) {
        return it;
      }
    }
    return null;
  }

  private findTask(bvid: string, cid: number): OfflineQueueTaskSnapshot | null {
    for (let i = 0; i < this.queueTasks.length; i++) {
      const t: OfflineQueueTaskSnapshot = this.queueTasks[i];
      if (t.bvid === bvid && t.cid === cid) {
        return t;
      }
    }
    return null;
  }

  private safeEpBvid(ep: VideoSeasonEpisode): string {
    return ep.bvid !== '' ? ep.bvid : ('ep' + String(ep.epId ?? 0));
  }

  private taskIsDownloading(bvid: string, cid: number): boolean {
    const t: OfflineQueueTaskSnapshot | null = this.findTask(bvid, cid);
    return t !== null && t.status === 'downloading';
  }

  private taskProgress(bvid: string, cid: number): number {
    const t: OfflineQueueTaskSnapshot | null = this.findTask(bvid, cid);
    return t !== null ? t.progress : 0;
  }

  private taskStatusLabel(bvid: string, cid: number): string {
    const t: OfflineQueueTaskSnapshot | null = this.findTask(bvid, cid);
    if (t === null) {
      return '';
    }
    return t.status === 'downloading' ? ('缓存中 ' + String(t.progress) + '%') : '排队中';
  }

  private cachedSizeLabel(bvid: string, cid: number): string {
    const it: OfflineCacheItem | null = this.findCached(bvid, cid);
    return it !== null ? ('已缓存 · ' + Format.bytes(it.sizeBytes)) : '已缓存';
  }

  private countPartsCached(): number {
    let n: number = 0;
    for (let i = 0; i < this.pages.length; i++) {
      if (this.findCached(this.currentBvid, this.pages[i].cid) !== null) {
        n += 1;
      }
    }
    return n;
  }

  private countPartsRemaining(): number {
    let n: number = 0;
    for (let i = 0; i < this.pages.length; i++) {
      const cid: number = this.pages[i].cid;
      if (this.findCached(this.currentBvid, cid) === null && this.findTask(this.currentBvid, cid) === null) {
        n += 1;
      }
    }
    return n;
  }

  private countPartsQueued(): number {
    let n: number = 0;
    for (let i = 0; i < this.pages.length; i++) {
      if (this.findTask(this.currentBvid, this.pages[i].cid) !== null) {
        n += 1;
      }
    }
    return n;
  }

  private countSeasonCached(): number {
    let n: number = 0;
    for (let i = 0; i < this.seasonEpisodes.length; i++) {
      const ep: VideoSeasonEpisode = this.seasonEpisodes[i];
      const safeBvid: string = ep.bvid !== '' ? ep.bvid : ((ep.epId ?? 0) > 0 ? ('ep' + String(ep.epId ?? 0)) : '');
      if (safeBvid !== '' && ep.cid > 0 && this.findCached(safeBvid, ep.cid) !== null) {
        n += 1;
      }
    }
    return n;
  }

  private countSeasonRemaining(): number {
    let n: number = 0;
    for (let i = 0; i < this.seasonEpisodes.length; i++) {
      const ep: VideoSeasonEpisode = this.seasonEpisodes[i];
      const safeBvid: string = ep.bvid !== '' ? ep.bvid : ((ep.epId ?? 0) > 0 ? ('ep' + String(ep.epId ?? 0)) : '');
      const cached: boolean = safeBvid !== '' && ep.cid > 0 && this.findCached(safeBvid, ep.cid) !== null;
      const queued: boolean = this.findTask(ep.bvid, ep.cid) !== null;
      if (!cached && !queued) {
        n += 1;
      }
    }
    return n;
  }

  private countSeasonQueued(): number {
    let n: number = 0;
    for (let i = 0; i < this.seasonEpisodes.length; i++) {
      const ep: VideoSeasonEpisode = this.seasonEpisodes[i];
      if (this.findTask(ep.bvid, ep.cid) !== null) {
        n += 1;
      }
    }
    return n;
  }

  private deleteCachedDirect(bvid: string, cid: number, label: string): void {
    Haptics.soft();
    this.cachedItems = PrefsStore.deleteOfflineCache(bvid, cid);
    Toast.ok('已删除缓存：' + label);
  }

  @Builder
  folderPickerSection(compact: boolean) {
    Column({ space: 8 }) {
      Scroll() {
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(16)
              .fontColor([this.selectedFolderId === '' ? Tokens.accent : Tokens.dim])
            Text('默认未归档')
              .fontSize(Tokens.fsFoot)
              .fontWeight(this.selectedFolderId === '' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedFolderId === '' ? Tokens.accent : Tokens.fg)
              .layoutWeight(1)
            if (this.selectedFolderId === '') {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(14)
                .fontColor([Tokens.accent])
            }
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.selectedFolderId === '' ? Tokens.accentTintCard : Tokens.surface2)
          .border({ width: this.selectedFolderId === '' ? 1 : 0, color: Tokens.accentTintBorder })
          .onClick(() => {
            Haptics.tick();
            this.onSelectFolder('');
            if (compact) {
              this.folderPickerOpen = false;
            }
          })

          ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.folder_fill'))
                .fontSize(16)
                .fontColor([this.selectedFolderId === f.id ? Tokens.accent : Tokens.dim])
              Text(f.name)
                .fontSize(Tokens.fsFoot)
                .fontWeight(this.selectedFolderId === f.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.selectedFolderId === f.id ? Tokens.accent : Tokens.fg)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.selectedFolderId === f.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(14)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.selectedFolderId === f.id ? Tokens.accentTintCard : Tokens.surface2)
            .border({ width: this.selectedFolderId === f.id ? 1 : 0, color: Tokens.accentTintBorder })
            .onClick(() => {
              Haptics.tick();
              this.onSelectFolder(f.id);
              if (compact) {
                this.folderPickerOpen = false;
              }
            })
          }, (f: OfflineCacheFolder) => 'dlf_' + f.id + '_' + (this.selectedFolderId === f.id ? '1' : '0'))
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: compact ? 136 : 190 })
      .scrollBar(BarState.Off)

      Row({ space: 8 }) {
        TextInput({ text: this.newCacheFolderDraft, placeholder: '新建离线文件夹名称...' })
          .layoutWeight(1)
          .height(36)
          .fontSize(12.5)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 10, right: 10 })
          .onChange((v: string) => {
            this.onFolderDraftChange(v);
          })
        Text('+ 新建')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          .onClick(() => {
            this.onCreateFolder();
          })
      }
      .width('100%')
    }
    .width('100%')
  }

  build() {
    Column({ space: 0 }) {
      // 1. 顶部标题与画质 / 目标文件夹工具栏（对齐 PiliPro 紧凑直观布局）
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Row({ space: 6 }) {
              Text('离线缓存')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              if (this.queueTasks.length > 0) {
                Text('队列 ' + String(this.queueTasks.length))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accent)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
              } else if (this.resolvedKind() === 'parts' && this.countPartsCached() > 0) {
                Text('已缓存 ' + String(this.countPartsCached()) + '/' + String(this.pages.length))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.ok)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
              } else if (this.resolvedKind() === 'season' && this.countSeasonCached() > 0) {
                Text('已缓存 ' + String(this.countSeasonCached()) + '/' + String(this.seasonEpisodes.length))
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.ok)
                  .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
              }
            }
            .alignItems(VerticalAlign.Center)

            Text(this.resolvedKind() === 'parts'
              ? ('共 ' + String(this.pages.length) + ' P · 点击任意分 P 立即加入缓存队列')
              : (this.resolvedKind() === 'season'
                ? ((this.seasonTitle !== '' ? this.seasonTitle : (this.isBangumi ? '番剧正片' : '视频合集')) +
                  ' · 共 ' + String(this.seasonEpisodes.length) + ' 集')
                : '选择清晰度与保存位置，支持后台顺序缓存'))
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([Tokens.dim])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onClose();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 画质选择行
        Row({ space: 6 }) {
          Text('画质')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
          ForEach([80, 64, 32, 16], (qn: number) => {
            Text(qn === 80 ? '1080P' : (qn === 64 ? '720P' : (qn === 32 ? '480P' : '360P')))
              .fontSize(11.5)
              .fontWeight(this.downloadQn === qn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.downloadQn === qn ? Tokens.accentInk : Tokens.dim)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.downloadQn === qn
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tick();
                this.onSelectQn(qn);
              })
          }, (qn: number) => 'dqn_' + qn + '_' + (this.downloadQn === qn ? '1' : '0') + '_' + this.accentRev)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 目标文件夹 & 系统导出快捷工具行
        Row({ space: 8 }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.folder_fill'))
              .fontSize(13.5)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            Text('存至：' + this.selectedFolderName())
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 160 })
            if (this.resolvedKind() !== 'single') {
              SymbolGlyph(this.folderPickerOpen ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                .fontSize(11.5)
                .fontColor([Tokens.dim2])
            }
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            if (this.resolvedKind() !== 'single') {
              Haptics.tick();
              this.folderPickerOpen = !this.folderPickerOpen;
            }
          })

          Blank()

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.arrow_down_circle'))
              .fontSize(13.5)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            Text('导出到系统 (.mp4)')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onSaveSystemFolder();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.resolvedKind() !== 'single' && this.folderPickerOpen) {
          Column() {
            this.folderPickerSection(true)
          }
          .width('100%')
          .padding(10)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface)
          .border({ width: 0.8, color: Tokens.line })
        }

        // 同时拥有分 P 与所属合集时提供切换标签
        if (this.hasMultiParts && this.hasSeasonEpisodes) {
          Row({ space: 8 }) {
            Text('视频分P (' + String(this.pages.length) + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.resolvedKind() === 'parts' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.resolvedKind() === 'parts' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.resolvedKind() === 'parts' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.activeKind = 'parts';
              })
            Text((this.isBangumi ? '正片剧集' : '所属合集') + ' (' + String(this.seasonEpisodes.length) + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.resolvedKind() === 'season' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.resolvedKind() === 'season' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.resolvedKind() === 'season' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.activeKind = 'season';
              })
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 18, bottom: 10 })

      // 2. 主内容区：多 P 列表 / 合集剧集列表 / 单 P 详情与文件夹
      if (this.resolvedKind() === 'parts' && this.pages.length > 0) {
        List({ space: 8, initialIndex: Math.max(0, this.currentPartIdx - 1) }) {
          ForEach(this.pages, (pt: VideoPagePart, ptIdx: number) => {
            ListItem() {
              Column({ space: 0 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    if ((pt.firstFrame ?? '') !== '' || this.videoCover !== '') {
                      Image((pt.firstFrame ?? '') !== '' ? (pt.firstFrame ?? '') : this.videoCover)
                        .width('100%')
                        .height('100%')
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface3)
                    } else {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(20)
                          .fontColor([Tokens.dim2])
                      }
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Tokens.surface3)
                    }

                    if (this.themeDark && this.darkCoverDim) {
                      Row()
                        .width('100%')
                        .height('100%')
                        .backgroundColor('#38000000')
                        .hitTestBehavior(HitTestMode.None)
                    }

                    Text('P' + String(pt.page > 0 ? pt.page : (ptIdx + 1)))
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(pt.cid === this.currentCid ? Tokens.accentInk : '#FFFFFF')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(pt.cid === this.currentCid ? Tokens.accent : '#99000000')
                      .position({ x: 4, y: 4 })
                      .hitTestBehavior(HitTestMode.None)

                    if (pt.duration > 0) {
                      Text(Format.duration(pt.duration))
                        .fontSize(9.5)
                        .fontColor('#FFFFFF')
                        .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor('#8C000000')
                        .margin({ right: 4, bottom: 4 })
                        .hitTestBehavior(HitTestMode.None)
                    }
                  }
                  .width(96)
                  .height(56)
                  .borderRadius(Tokens.rSm)
                  .clip(true)
                  .backgroundColor(Tokens.surface3)
                  .flexShrink(0)

                  Column({ space: 4 }) {
                    Text(pt.part !== '' ? pt.part : ('第 ' + String(pt.page > 0 ? pt.page : (ptIdx + 1)) + ' P'))
                      .fontSize(Tokens.fsFoot)
                      .lineHeight(18)
                      .fontWeight(pt.cid === this.currentCid ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')

                    Row({ space: 6 }) {
                      if (pt.cid === this.currentCid) {
                        Text('播放中')
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                      }
                      if (this.findTask(this.currentBvid, pt.cid) !== null) {
                        Text(this.taskStatusLabel(this.currentBvid, pt.cid))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.taskIsDownloading(this.currentBvid, pt.cid)
                            ? Tokens.accent
                            : Tokens.warn)
                      } else if (this.findCached(this.currentBvid, pt.cid) !== null) {
                        Text(this.cachedSizeLabel(this.currentBvid, pt.cid))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.ok)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      } else {
                        Text('点击加入缓存')
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .height(56)
                  .justifyContent(FlexAlign.SpaceBetween)
                  .alignItems(HorizontalAlign.Start)

                  // 右侧状态动作按钮：取消下载 / 删除已缓存 P / 立即缓存
                  if (this.findTask(this.currentBvid, pt.cid) !== null) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(13)
                        .fontColor([Tokens.err])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .backgroundColor(Tokens.surface)
                    .flexShrink(0)
                    .accessibilityText('取消缓存')
                    .onClick(() => {
                      OfflineCacheManager.cancelTask(this.currentBvid, pt.cid);
                    })
                  } else if (this.findCached(this.currentBvid, pt.cid) !== null) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(14)
                        .fontColor([Tokens.dim])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .backgroundColor(Tokens.surface)
                    .flexShrink(0)
                    .accessibilityText('删除此分P缓存')
                    .onClick(() => {
                      const label: string = 'P' + String(pt.page > 0 ? pt.page : (ptIdx + 1));
                      this.deleteCachedDirect(this.currentBvid, pt.cid, label);
                    })
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                        .fontSize(18)
                        .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                    }
                    .width(30)
                    .height(30)
                    .flexShrink(0)
                  }
                }
                .width('100%')
                .padding({ left: 8, right: 10, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)

                if (this.taskIsDownloading(this.currentBvid, pt.cid)) {
                  Row() {
                    Row()
                      .width(String(Math.max(4, this.taskProgress(this.currentBvid, pt.cid))) + '%')
                      .height(2.5)
                      .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  }
                  .width('100%')
                  .height(2.5)
                  .backgroundColor(Tokens.surface3)
                }
              }
              .width('100%')
              .borderRadius(Tokens.rMd)
              .clip(true)
              .backgroundColor(pt.cid === this.currentCid ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: pt.cid === this.currentCid ? 1 : 0, color: Tokens.accentTintBorder })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                if (this.findTask(this.currentBvid, pt.cid) !== null) {
                  Toast.info('正在缓存队列中，可点击右侧 × 取消');
                  return;
                }
                if (this.findCached(this.currentBvid, pt.cid) !== null) {
                  Toast.info('该分 P 已缓存，可点右侧垃圾桶删除或点底部「查看缓存」统一管理');
                  return;
                }
                this.onCachePart(pt, ptIdx);
              })
            }
          }, (pt: VideoPagePart, ptIdx: number) => 'dlpt_' + ptIdx + '_' + pt.cid)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else if (this.resolvedKind() === 'season' && this.seasonEpisodes.length > 0) {
        List({ space: 8, initialIndex: Math.max(0, this.currentSeasonEpIdx - 1) }) {
          ForEach(this.seasonEpisodes, (ep: VideoSeasonEpisode, epIdx: number) => {
            ListItem() {
              Column({ space: 0 }) {
                Row({ space: 10 }) {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    if (ep.cover !== '' || this.videoCover !== '') {
                      Image(ep.cover !== '' ? ep.cover : this.videoCover)
                        .width('100%')
                        .height('100%')
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface3)
                    } else {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(20)
                          .fontColor([Tokens.dim2])
                      }
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Tokens.surface3)
                    }

                    if (this.themeDark && this.darkCoverDim) {
                      Row()
                        .width('100%')
                        .height('100%')
                        .backgroundColor('#38000000')
                        .hitTestBehavior(HitTestMode.None)
                    }

                    Text(String(epIdx + 1))
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.isCurrentSeasonEpFn(ep) ? Tokens.accentInk : '#FFFFFF')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(5)
                      .backgroundColor(this.isCurrentSeasonEpFn(ep) ? Tokens.accent : '#99000000')
                      .position({ x: 4, y: 4 })
                      .hitTestBehavior(HitTestMode.None)

                    if (ChargeContentLabel.isEpisodeChargeOnly(ep)) {
                      ChargeCoverBadge({ compact: true })
                        .position({ right: 4, top: 4 })
                    } else if (ep.badge !== undefined && ep.badge !== '') {
                      Text(ep.badge)
                        .fontSize(9)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor(Tokens.accent)
                        .position({ right: 4, top: 4 })
                        .hitTestBehavior(HitTestMode.None)
                    }

                    if (ep.duration > 0) {
                      Text(Format.duration(ep.duration))
                        .fontSize(9.5)
                        .fontColor('#FFFFFF')
                        .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor('#8C000000')
                        .margin({ right: 4, bottom: 4 })
                        .hitTestBehavior(HitTestMode.None)
                    }
                  }
                  .width(104)
                  .height(60)
                  .borderRadius(Tokens.rSm)
                  .clip(true)
                  .backgroundColor(Tokens.surface3)
                  .flexShrink(0)

                  Column({ space: 4 }) {
                    Text(ep.title)
                      .fontSize(Tokens.fsFoot)
                      .lineHeight(18)
                      .fontWeight(this.isCurrentSeasonEpFn(ep) ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.isCurrentSeasonEpFn(ep) ? Tokens.accent : Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')

                    Row({ space: 6 }) {
                      if (this.isCurrentSeasonEpFn(ep)) {
                        Text('播放中')
                          .fontSize(10)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                      }
                      if (this.findTask(ep.bvid, ep.cid) !== null) {
                        Text(this.taskStatusLabel(ep.bvid, ep.cid))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.taskIsDownloading(ep.bvid, ep.cid)
                            ? Tokens.accent
                            : Tokens.warn)
                      } else if (this.findCached(this.safeEpBvid(ep), ep.cid) !== null) {
                        Text(this.cachedSizeLabel(this.safeEpBvid(ep), ep.cid))
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.ok)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      } else {
                        Text('第 ' + String(epIdx + 1) + ' 集 · 点击缓存')
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .height(60)
                  .justifyContent(FlexAlign.SpaceBetween)
                  .alignItems(HorizontalAlign.Start)

                  if (this.findTask(ep.bvid, ep.cid) !== null) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(13)
                        .fontColor([Tokens.err])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .backgroundColor(Tokens.surface)
                    .flexShrink(0)
                    .accessibilityText('取消缓存')
                    .onClick(() => {
                      OfflineCacheManager.cancelTask(ep.bvid, ep.cid);
                    })
                  } else if (this.findCached(ep.bvid !== '' ? ep.bvid : ('ep' + String(ep.epId ?? 0)), ep.cid) !== null) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(14)
                        .fontColor([Tokens.dim])
                    }
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .backgroundColor(Tokens.surface)
                    .flexShrink(0)
                    .accessibilityText('删除此集缓存')
                    .onClick(() => {
                      const safeBvid: string = ep.bvid !== '' ? ep.bvid : ('ep' + String(ep.epId ?? 0));
                      this.deleteCachedDirect(safeBvid, ep.cid, ep.title);
                    })
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                        .fontSize(18)
                        .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                    }
                    .width(30)
                    .height(30)
                    .flexShrink(0)
                  }
                }
                .width('100%')
                .padding({ left: 8, right: 10, top: 8, bottom: 8 })
                .alignItems(VerticalAlign.Center)

                if (this.taskIsDownloading(ep.bvid, ep.cid)) {
                  Row() {
                    Row()
                      .width(String(Math.max(4, this.taskProgress(ep.bvid, ep.cid))) + '%')
                      .height(2.5)
                      .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  }
                  .width('100%')
                  .height(2.5)
                  .backgroundColor(Tokens.surface3)
                }
              }
              .width('100%')
              .borderRadius(Tokens.rMd)
              .clip(true)
              .backgroundColor(this.isCurrentSeasonEpFn(ep) ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: this.isCurrentSeasonEpFn(ep) ? 1 : 0, color: Tokens.accentTintBorder })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                const safeBvid: string = ep.bvid !== '' ? ep.bvid : ('ep' + String(ep.epId ?? 0));
                if (this.findTask(ep.bvid, ep.cid) !== null) {
                  Toast.info('正在缓存队列中，可点击右侧 × 取消');
                  return;
                }
                if (this.findCached(safeBvid, ep.cid) !== null) {
                  Toast.info('该集已缓存，可点右侧垃圾桶删除或点底部「查看缓存」统一管理');
                  return;
                }
                this.onCacheSeasonEp(ep, epIdx);
              })
            }
          }, (ep: VideoSeasonEpisode, epIdx: number) => 'dlep_' + epIdx + '_' + ep.bvid + '_' + ep.cid)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 10 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else {
        // 单 P 视频：展示当前视频状态卡片 + 离线文件夹选择列表
        Scroll() {
          Column({ space: 10 }) {
            Column({ space: 0 }) {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (this.videoCover !== '') {
                    Image(this.videoCover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface3)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(20)
                        .fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Tokens.surface3)
                  }
                  if (this.videoDurationSec > 0) {
                    Text(Format.duration(this.videoDurationSec))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 4 })
                  }
                }
                .width(104)
                .height(60)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(this.videoTitle !== '' ? this.videoTitle : '当前视频')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  if (this.findTask(this.currentBvid, this.currentCid) !== null) {
                    Text(this.taskStatusLabel(this.currentBvid, this.currentCid))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  } else if (this.findCached(this.currentBvid, this.currentCid) !== null) {
                    Text(this.cachedSizeLabel(this.currentBvid, this.currentCid))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.ok)
                  } else {
                    Text('未缓存 · 点击下方按钮立即缓存')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .height(60)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)

                if (this.findTask(this.currentBvid, this.currentCid) !== null) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(13)
                      .fontColor([Tokens.err])
                  }
                  .width(30)
                  .height(30)
                  .borderRadius(15)
                  .backgroundColor(Tokens.surface)
                  .onClick(() => {
                    OfflineCacheManager.cancelTask(this.currentBvid, this.currentCid);
                  })
                } else if (this.findCached(this.currentBvid, this.currentCid) !== null) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.trash'))
                      .fontSize(14)
                      .fontColor([Tokens.dim])
                  }
                  .width(30)
                  .height(30)
                  .borderRadius(15)
                  .backgroundColor(Tokens.surface)
                  .onClick(() => {
                    this.deleteCachedDirect(this.currentBvid, this.currentCid, this.videoTitle);
                  })
                }
              }
              .width('100%')
              .padding({ left: 8, right: 10, top: 8, bottom: 8 })
              .alignItems(VerticalAlign.Center)

              if (this.taskIsDownloading(this.currentBvid, this.currentCid)) {
                Row() {
                  Row()
                    .width(String(Math.max(4, this.taskProgress(this.currentBvid, this.currentCid))) + '%')
                    .height(2.5)
                    .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                }
                .width('100%')
                .height(2.5)
                .backgroundColor(Tokens.surface3)
              }
            }
            .width('100%')
            .borderRadius(Tokens.rMd)
            .clip(true)
            .backgroundColor(Tokens.surface2)

            Text('选择应用内离线文件夹（支持离线播放与连播）')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ top: 2 })

            this.folderPickerSection(false)
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })
        }
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
      }

      // 3. 底部固定双操作栏（精确对齐 PiliPro：缓存全部 | 查看缓存）
      Row() {
        // 左侧：缓存全部 / 取消队列 / 缓存当前视频
        Row({ space: 6 }) {
          if (this.resolvedKind() === 'parts') {
            if (this.countPartsRemaining() > 0) {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(16)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              Text(this.countPartsRemaining() < this.pages.length
                ? ('缓存其余 (' + String(this.countPartsRemaining()) + ')')
                : ('缓存全部 (' + String(this.pages.length) + ')'))
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            } else if (this.countPartsQueued() > 0) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(15)
                .fontColor([Tokens.err])
              Text('取消队列 (' + String(this.countPartsQueued()) + ')')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.err)
            } else {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(16)
                .fontColor([Tokens.ok])
              Text('已全部缓存')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.ok)
            }
          } else if (this.resolvedKind() === 'season') {
            if (this.countSeasonRemaining() > 0) {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(16)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              Text(this.countSeasonRemaining() < this.seasonEpisodes.length
                ? ('缓存其余 (' + String(this.countSeasonRemaining()) + ')')
                : ('缓存全部 (' + String(this.seasonEpisodes.length) + ')'))
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            } else if (this.countSeasonQueued() > 0) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(15)
                .fontColor([Tokens.err])
              Text('取消队列 (' + String(this.countSeasonQueued()) + ')')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.err)
            } else {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(16)
                .fontColor([Tokens.ok])
              Text('已全部缓存')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.ok)
            }
          } else {
            if (this.findTask(this.currentBvid, this.currentCid) !== null) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(15)
                .fontColor([Tokens.err])
              Text('取消缓存 (' + String(this.taskProgress(this.currentBvid, this.currentCid)) + '%)')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.err)
            } else if (this.findCached(this.currentBvid, this.currentCid) !== null) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(15)
                .fontColor([Tokens.fg])
              Text('重新缓存')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(16)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              Text('缓存当前视频')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            }
          }
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          const kind: string = this.resolvedKind();
          if (kind === 'parts') {
            if (this.countPartsRemaining() > 0) {
              this.onCacheAllParts();
            } else if (this.countPartsQueued() > 0) {
              OfflineCacheManager.cancelAll();
            } else {
              Toast.info('全部视频分 P 均已缓存');
            }
          } else if (kind === 'season') {
            if (this.countSeasonRemaining() > 0) {
              this.onCacheAllSeasonEps();
            } else if (this.countSeasonQueued() > 0) {
              OfflineCacheManager.cancelAll();
            } else {
              Toast.info('全部合集剧集均已缓存');
            }
          } else {
            if (this.findTask(this.currentBvid, this.currentCid) !== null) {
              OfflineCacheManager.cancelTask(this.currentBvid, this.currentCid);
            } else {
              this.onCacheCurrent();
            }
          }
        })

        Row()
          .width(0.8)
          .height(22)
          .backgroundColor(Tokens.line)

        // 右侧：查看缓存（直达离线缓存管理页，查看进度与删除合集中无用 P）
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(15)
            .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          Text('查看缓存')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          if (this.cachedItems.length > 0 || this.queueTasks.length > 0) {
            Text(this.queueTasks.length > 0
              ? (String(this.cachedItems.length) + '+' + String(this.queueTasks.length))
              : String(this.cachedItems.length))
              .fontSize(10.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
          }
        }
        .layoutWeight(1)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tap();
          this.onOpenViewCache();
        })
      }
      .width('100%')
      .padding({ left: 8, right: 8, bottom: Math.max(12, this.bottomInset) })
      .backgroundColor(Tokens.surface)
      .border({ width: { top: 0.8 }, color: Tokens.line })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}

/** 播放页清晰度切换浮层（直播 + 点播 HDR / 杜比 / 大会员标识） */
@Component
export struct PlayerQualitySheetView {
  @Prop isLive: boolean = false;
  @Prop liveOptions: LiveQualityOption[] = [];
  @Prop currentLiveQn: number = 150;
  @Prop acceptQuality: number[] = [80, 64, 32, 16];
  @Prop currentQuality: number = 80;
  @Prop hasDashVideos: boolean = false;

  hasTrackForQnFn: (qn: number) => boolean = () => true;
  onSelectLiveQn: (qn: number) => void = () => {};
  onSelectVodQn: (qn: number) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 8 }) {
      if (this.isLive) {
        ForEach(
          this.liveOptions,
          (opt: LiveQualityOption) => {
            Row({ space: 6 }) {
              Text(opt.desc !== '' ? opt.desc : liveQualityLabelOf(opt.qn))
                .fontSize(Tokens.fsBody)
                .fontWeight(this.currentLiveQn === opt.qn ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentLiveQn === opt.qn ? Tokens.accent : Tokens.fg)
              Blank()
              if (this.currentLiveQn === opt.qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.currentLiveQn === opt.qn ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.onSelectLiveQn(opt.qn);
            })
          },
          (opt: LiveQualityOption) => 'lqn_' + String(opt.qn) + '_' + (this.currentLiveQn === opt.qn ? '1' : '0')
        )
      } else {
        ForEach(
          this.acceptQuality.length > 0 ? this.acceptQuality : [80, 64, 32, 16],
          (qn: number) => {
            Row({ space: 6 }) {
              Text(qualityLabelOf(qn))
                .fontSize(Tokens.fsBody)
                .fontWeight(this.currentQuality === qn ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentQuality === qn ? Tokens.accent : Tokens.fg)
              if (isHdrQuality(qn)) {
                Text(qn === 126 ? 'Dolby' : 'HDR')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.currentQuality === qn ? Tokens.accent : '#D97706')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.currentQuality === qn ? Tokens.surface : '#24F59E0B')
              }
              if (qn === 126 && !SafeArea.isDisplayDolbyVisionSupported()) {
                Text('自动降级')
                  .fontSize(10)
                  .fontColor(Tokens.dim)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              } else if (qn === 125 && !SafeArea.isDisplayHdrSupported()) {
                Text('SDR映射')
                  .fontSize(10)
                  .fontColor(Tokens.dim)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              if (qn >= 112 && this.hasDashVideos && !this.hasTrackForQnFn(qn)) {
                Text('大会员')
                  .fontSize(10)
                  .fontColor(Tokens.dim)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              Blank()
              if (this.currentQuality === qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.currentQuality === qn ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.onSelectVodQn(qn);
            })
          },
          (qn: number) => String(qn) + '_' + (this.currentQuality === qn ? '1' : '0')
        )
      }
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}

/** 播放页倍速选择浮层 */
@Component
export struct PlayerSpeedSheetView {
  @Prop playbackSpeed: number = 1.0;
  onSelectSpeed: (sp: number) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(SPEED_LIST, (sp: number) => {
          Text(sp + 'x')
            .fontSize(Tokens.fsBody)
            .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.playbackSpeed === sp ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.playbackSpeed === sp ? Tokens.accent : Tokens.surface2)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.onSelectSpeed(sp);
            })
        }, (sp: number) => String(sp) + '_' + (this.playbackSpeed === sp ? '1' : '0'))
      }
      .width('100%')
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}

/** 播放页时间戳笔记浮层 */
@Component
export struct PlayerNoteSheetView {
  @Prop currentMs: number = 0;
  @Prop noteDraft: string = '';
  onDraftChange: (v: string) => void = () => {};
  onSave: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('记一条视频笔记')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('当前时间 ' + Format.durationMs(this.currentMs))
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
      }
      .width('100%')

      TextArea({ text: this.noteDraft, placeholder: '记录这一刻的重点、灵感或书签...' })
        .width('100%')
        .height(100)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.onDraftChange(v);
        })

      Text('保存笔记')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          this.onSave();
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }
}

export interface FavSelectionDiff {
  addIds: number[];
  delIds: number[];
}

export function computeFavDiff(initialIds: number[], selectedIds: number[]): FavSelectionDiff {
  const addIds: number[] = [];
  const delIds: number[] = [];
  for (let i = 0; i < selectedIds.length; i++) {
    const id: number = selectedIds[i];
    if (id > 0 && initialIds.indexOf(id) < 0 && addIds.indexOf(id) < 0) {
      addIds.push(id);
    }
  }
  for (let i = 0; i < initialIds.length; i++) {
    const id: number = initialIds[i];
    if (id > 0 && selectedIds.indexOf(id) < 0 && delIds.indexOf(id) < 0) {
      delIds.push(id);
    }
  }
  return { addIds: addIds, delIds: delIds };
}

export function buildFavCommitToast(folders: FavFolderItem[], addIds: number[], delIds: number[]): string {
  const findTitle = (id: number): string => {
    for (let i = 0; i < folders.length; i++) {
      if (folders[i].id === id && folders[i].title !== '') {
        return folders[i].title;
      }
    }
    return '收藏夹';
  };
  if (addIds.length > 0 && delIds.length === 0) {
    if (addIds.length === 1) {
      return '已收藏至「' + findTitle(addIds[0]) + '」';
    }
    return '已收藏至 ' + String(addIds.length) + ' 个收藏夹';
  }
  if (addIds.length === 0 && delIds.length > 0) {
    if (delIds.length === 1) {
      return '已从「' + findTitle(delIds[0]) + '」移出';
    }
    return '已从 ' + String(delIds.length) + ' 个收藏夹移出';
  }
  if (addIds.length > 0 && delIds.length > 0) {
    return '已更新收藏夹（加入 ' + String(addIds.length) + ' 个，移出 ' + String(delIds.length) + ' 个）';
  }
  return '';
}

export function mergeFavFolderCovers(incoming: FavFolderItem[], cached: FavFolderItem[]): FavFolderItem[] {
  const out: FavFolderItem[] = [];
  for (let i = 0; i < incoming.length; i++) {
    const src: FavFolderItem = incoming[i];
    let cover: string = src.cover;
    if (cover === '' && src.mediaCount > 0) {
      for (let j = 0; j < cached.length; j++) {
        if (cached[j].id === src.id && cached[j].cover !== '') {
          cover = cached[j].cover;
          break;
        }
      }
    }
    out.push({
      id: src.id,
      fid: src.fid,
      mid: src.mid,
      title: src.title,
      mediaCount: src.mediaCount,
      cover: cover,
      intro: src.intro,
      favState: src.favState
    });
  }
  return out;
}

export function applyFavDeltaToFolders(
  folders: FavFolderItem[],
  addIds: number[],
  delIds: number[]
): FavFolderItem[] {
  const out: FavFolderItem[] = [];
  for (let i = 0; i < folders.length; i++) {
    const src: FavFolderItem = folders[i];
    let count: number = src.mediaCount;
    let state: number | undefined = src.favState;
    if (addIds.indexOf(src.id) >= 0) {
      count += 1;
      state = 1;
    } else if (delIds.indexOf(src.id) >= 0) {
      count = Math.max(0, count - 1);
      state = 0;
    }
    out.push({
      id: src.id,
      fid: src.fid,
      mid: src.mid,
      title: src.title,
      mediaCount: count,
      cover: src.cover,
      intro: src.intro,
      favState: state
    });
  }
  return out;
}

@Component
struct PlayerFavFolderRow {
  folderId: number = 0;
  fallbackFolder: FavFolderItem = {
    id: 0,
    fid: 0,
    mid: 0,
    title: '',
    mediaCount: 0,
    cover: '',
    intro: ''
  };
  onToggle: (f: FavFolderItem) => void = () => {};

  @Consume('favPickFolders') folders: FavFolderItem[];
  @Consume('favPickSel') selectedIds: number[];
  @Consume('favPickInit') initialIds: number[];
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private liveFolder(): FavFolderItem {
    for (let i = 0; i < this.folders.length; i++) {
      if (this.folders[i].id === this.folderId) {
        return this.folders[i];
      }
    }
    return this.fallbackFolder;
  }

  private isSelected(): boolean {
    return this.selectedIds.indexOf(this.folderId) >= 0;
  }

  private wasInitial(): boolean {
    return this.initialIds.indexOf(this.folderId) >= 0;
  }

  build() {
    Row({ space: 10 }) {
      if (this.liveFolder().cover !== '') {
        Image(this.liveFolder().cover)
          .width(56)
          .height(36)
          .borderRadius(6)
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface3)
          .flexShrink(0)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(17)
            .fontColor([this.isSelected() && this.accentRev >= 0 ? Tokens.accent : Tokens.dim])
        }
        .width(56)
        .height(36)
        .borderRadius(6)
        .backgroundColor(this.isSelected() ? Tokens.accentSoft : Tokens.surface3)
        .flexShrink(0)
      }

      Column({ space: 2 }) {
        Text(this.liveFolder().title)
          .fontSize(Tokens.fsBody)
          .fontWeight(this.isSelected() ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.isSelected() && this.accentRev >= 0 ? Tokens.accent : Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 6 }) {
          Text(this.liveFolder().mediaCount + ' 个内容')
            .fontSize(11.5)
            .fontColor(Tokens.dim)
          if (this.wasInitial() && this.isSelected()) {
            Text('已在此夹')
              .fontSize(10.5)
              .fontColor(Tokens.dim)
          } else if (!this.wasInitial() && this.isSelected()) {
            Text('待加入')
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          } else if (this.wasInitial() && !this.isSelected()) {
            Text('将移出')
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.err)
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Stack({ alignContent: Alignment.Center }) {
        if (this.isSelected()) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(13)
            .fontColor([Tokens.accentInk])
        }
      }
      .width(24)
      .height(24)
      .borderRadius(12)
      .backgroundColor(this.isSelected() && this.accentRev >= 0 ? Tokens.accent : (this.themeDark ? Tokens.surface3 : Tokens.surface))
      .border({ width: 1.2, color: this.isSelected() ? Tokens.accent : Tokens.line })
      .flexShrink(0)
    }
    .width('100%')
    .padding({ left: 10, right: 12, top: 10, bottom: 10 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.isSelected() ? Tokens.accentTintCard : Tokens.surface2)
    .border({ width: this.isSelected() ? 1 : 0, color: Tokens.accentTintBorder })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.onToggle(this.liveFolder());
    })
  }
}

/** 播放页收藏夹多选浮层（支持连续勾选多个收藏夹，点完成或下滑返回自动提交） */
@Component
export struct PlayerFavPickSheetView {
  @Prop @Watch('onFoldersChange') favFolders: FavFolderItem[] = [];
  @Prop @Watch('onSelectedIdsChange') selectedIds: number[] = [];
  @Prop @Watch('onInitialIdsChange') initialIds: number[] = [];
  @Prop loading: boolean = false;
  @Prop submitting: boolean = false;
  @Prop loadError: boolean = false;
  @Prop loadErrorMsg: string = '';
  @Prop listMaxHeight: number = 340;
  onToggleFolder: (f: FavFolderItem) => void = () => {};
  onConfirm: () => void = () => {};
  onRetry: () => void = () => {};

  @Provide('favPickFolders') providedFolders: FavFolderItem[] = [];
  @Provide('favPickSel') providedSelectedIds: number[] = [];
  @Provide('favPickInit') providedInitialIds: number[] = [];
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  aboutToAppear(): void {
    this.providedFolders = this.favFolders.slice();
    this.providedSelectedIds = this.selectedIds.slice();
    this.providedInitialIds = this.initialIds.slice();
  }

  private onFoldersChange(): void {
    this.providedFolders = this.favFolders.slice();
  }

  private onSelectedIdsChange(): void {
    this.providedSelectedIds = this.selectedIds.slice();
  }

  private onInitialIdsChange(): void {
    this.providedInitialIds = this.initialIds.slice();
  }

  private currentDiff(): FavSelectionDiff {
    return computeFavDiff(this.initialIds, this.selectedIds);
  }

  private hasChanges(): boolean {
    const diff: FavSelectionDiff = this.currentDiff();
    return diff.addIds.length > 0 || diff.delIds.length > 0;
  }

  private confirmButtonLabel(): string {
    if (this.submitting) {
      return '保存中...';
    }
    const diff: FavSelectionDiff = this.currentDiff();
    if (diff.addIds.length === 0 && diff.delIds.length === 0) {
      return '完成';
    }
    if (diff.addIds.length > 0 && diff.delIds.length === 0) {
      return '完成（加入 ' + String(diff.addIds.length) + ' 个收藏夹）';
    }
    if (diff.addIds.length === 0 && diff.delIds.length > 0) {
      return '完成（移出 ' + String(diff.delIds.length) + ' 个收藏夹）';
    }
    return '完成（+' + String(diff.addIds.length) + ' / -' + String(diff.delIds.length) + '）';
  }

  build() {
    Column({ space: 10 }) {
      // 顶部下拉指示把手：明确提示支持下拉返回并自动保存
      Row()
        .width(36)
        .height(4)
        .borderRadius(2)
        .backgroundColor(this.themeDark ? '#47FFFFFF' : '#260F172A')
        .margin({ top: 2, bottom: 2 })

      Column({ space: 3 }) {
        Row({ space: 8 }) {
          Text('收藏到收藏夹')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themeDark ? Tokens.fg : Tokens.fg)
          Blank()
          if (!this.loading && this.favFolders.length > 0) {
            Text(this.selectedIds.length > 0 ? ('已选 ' + String(this.selectedIds.length) + ' 个') : '可多选')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.hasChanges() && this.accentRev >= 0 ? Tokens.accent : Tokens.dim)
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.hasChanges() ? Tokens.accentSoft : Tokens.surface2)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('支持连续勾选多个收藏夹，点完成或下滑返回自动保存')
          .fontSize(11.5)
          .fontColor(Tokens.dim)
          .width('100%')
      }
      .width('100%')

      if (this.loading) {
        Row({ space: 8 }) {
          LoadingProgress()
            .width(22)
            .height(22)
            .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          Text('正在加载收藏夹...')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim)
        }
        .width('100%')
        .height(84)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      } else if (this.loadError) {
        Column({ space: 10 }) {
          Text(this.loadErrorMsg !== '' ? this.loadErrorMsg : '收藏夹加载失败，请检查网络')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim)
            .textAlign(TextAlign.Center)
          Text('重新加载')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .padding({ left: 16, right: 16, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              this.onRetry();
            })
        }
        .width('100%')
        .padding({ top: 18, bottom: 18 })
        .alignItems(HorizontalAlign.Center)
      } else if (this.favFolders.length === 0) {
        Text('暂无可用收藏夹，请确认账号登录状态或先新建收藏夹')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim)
          .width('100%')
          .textAlign(TextAlign.Center)
          .padding({ top: 20, bottom: 20 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(
              this.favFolders,
              (f: FavFolderItem) => {
                PlayerFavFolderRow({
                  folderId: f.id,
                  fallbackFolder: f,
                  onToggle: (target: FavFolderItem) => {
                    this.onToggleFolder(target);
                  }
                })
              },
              (f: FavFolderItem) => String(f.id)
            )
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: this.listMaxHeight })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.PARENT_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })

        Row({ space: 6 }) {
          if (this.submitting) {
            LoadingProgress()
              .width(16)
              .height(16)
              .color(Tokens.accentInk)
          }
          Text(this.confirmButtonLabel())
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.hasChanges() ? Tokens.accentInk : Tokens.fg)
        }
        .width('100%')
        .height(42)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.hasChanges() && this.accentRev >= 0 ? Tokens.accent : Tokens.surface2)
        .opacity(this.submitting ? 0.72 : 1)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          if (!this.submitting) {
            this.onConfirm();
          }
        })
      }
    }
    .width('100%')
    .height('auto')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 18, right: 18, top: 8, bottom: Math.max(20, this.bottomInset + 12) })
  }
}

/** 播放页直播粉丝勋章切换浮层 */
@Component
export struct PlayerFansMedalSheetView {
  @Prop fansMedals: FansMedalItem[] = [];
  onWearMedal: (medalId: number, medalName: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('直播粉丝勋章（佩戴 / 卸下）')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('卸下当前')
          .fontSize(11.5)
          .fontColor(Tokens.err)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.onWearMedal(0, '');
          })
      }
      .width('100%')

      if (this.fansMedals.length === 0) {
        Text('暂无可用粉丝勋章，或请先登录 B 站账号')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .padding({ top: 20, bottom: 20 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.fansMedals, (m: FansMedalItem) => {
              Row({ space: 10 }) {
                Text(m.medalName + ' Lv.' + m.level)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(m.colorHex)
                Text(m.targetName !== '' ? m.targetName : ('主播 ' + m.targetUid))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(m.isWearing ? '已佩戴' : '佩戴')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(m.isWearing ? Tokens.accent : Tokens.accentInk)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(m.isWearing ? Tokens.accentSoft : Tokens.accent)
              }
              .width('100%')
              .padding(10)
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.onWearMedal(m.medalId, m.medalName);
              })
            }, (m: FansMedalItem) => String(m.medalId))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 360 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }
}

interface OrderedSeasonEpisode {
  ep: VideoSeasonEpisode;
  origIdx: number;
}

/** 播放页分 P / 合集 / 番剧正片 / 章节分段三合一选集浮层（支持按下预热流与正序/倒序切换） */
@Component
export struct PlayerEpisodeListSheetView {
  @Prop activeKind: string = 'parts'; // 'parts' | 'season' | 'chapters'
  @Prop tabCount: number = 1;
  @Prop hasMultiParts: boolean = false;
  @Prop hasSeasonEpisodes: boolean = false;
  @Prop hasChapters: boolean = false;
  @Prop isBangumi: boolean = false;
  @Prop videoTitle: string = '';
  @Prop seasonTitle: string = '';
  @Prop currentBvid: string = '';
  @Prop currentCid: number = 0;
  @Prop currentQuality: number = 80;
  @Prop currentPartIdx: number = 0;
  @Prop currentSeasonEpIdx: number = 0;
  @Prop activeChapterIdx: number = -1;
  @Prop pages: VideoPagePart[] = [];
  @Prop seasonEpisodes: VideoSeasonEpisode[] = [];
  @Prop viewPoints: VideoViewPoint[] = [];
  @Prop @Watch('onSortOrderChange') episodeSortDesc: boolean = false;

  chapterRangeLabelFn: (vp: VideoViewPoint, idx: number) => string = () => '';
  isCurrentSeasonEpFn: (ep: VideoSeasonEpisode) => boolean = () => false;

  onClose: () => void = () => {};
  onSelectKind: (kind: string) => void = () => {};
  onSelectChapter: (vp: VideoViewPoint) => void = () => {};
  onSelectPart: (pt: VideoPagePart) => void = () => {};
  onSelectSeasonEp: (ep: VideoSeasonEpisode) => void = () => {};
  onToggleEpisodeSort: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private seasonListScroller: ListScroller = new ListScroller();

  private onSortOrderChange(): void {
    try {
      this.seasonListScroller.scrollToIndex(0, false);
    } catch (_e) {
    }
  }

  private orderedSeasonEpisodes(): OrderedSeasonEpisode[] {
    const out: OrderedSeasonEpisode[] = [];
    const total: number = this.seasonEpisodes.length;
    if (this.episodeSortDesc) {
      for (let i = total - 1; i >= 0; i--) {
        out.push({ ep: this.seasonEpisodes[i], origIdx: i });
      }
    } else {
      for (let i = 0; i < total; i++) {
        out.push({ ep: this.seasonEpisodes[i], origIdx: i });
      }
    }
    return out;
  }

  private seasonInitialIndex(): number {
    const total: number = this.seasonEpisodes.length;
    if (total <= 1) {
      return 0;
    }
    const displayIdx: number = this.episodeSortDesc
      ? Math.max(0, total - 1 - this.currentSeasonEpIdx)
      : Math.max(0, this.currentSeasonEpIdx);
    return Math.max(0, displayIdx - 1);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.activeKind === 'chapters'
              ? '章节'
              : (this.activeKind === 'parts'
                ? '分P'
                : (this.isBangumi ? '正片' : '合集')))
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
              .backgroundColor(Tokens.accent)
            Text(this.activeKind === 'chapters'
              ? (this.videoTitle !== '' ? this.videoTitle : '视频章节分段')
              : (this.activeKind === 'parts'
                ? (this.videoTitle !== '' ? this.videoTitle : '分 P 选集')
                : (this.seasonTitle !== '' ? this.seasonTitle : '视频合集')))
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          if (this.activeKind === 'chapters') {
            Text('共 ' + this.viewPoints.length + ' 个章节' +
              (this.activeChapterIdx >= 0 ? (' · 当前第 ' + (this.activeChapterIdx + 1) + ' 节') : '') +
              ' · 点击直达进度')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.activeKind === 'parts' && this.pages.length > 0) {
            Text('当前播放 P' + (this.currentPartIdx + 1) + ' / ' + this.pages.length + ' · 切 P 从头起播')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.seasonEpisodes.length > 0) {
            Text('当前播放第 ' + (this.currentSeasonEpIdx + 1) + ' / ' + this.seasonEpisodes.length + ' 集')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (this.activeKind === 'season' && this.seasonEpisodes.length > 1) {
          Row({ space: 4 }) {
            SymbolGlyph(this.episodeSortDesc ? $r('sys.symbol.text_and_arrow_up') : $r('sys.symbol.text_and_arrow_down'))
              .fontSize(13)
              .fontColor([this.episodeSortDesc ? Tokens.accent : Tokens.fg])
            Text(this.episodeSortDesc ? '倒序' : '正序')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.episodeSortDesc ? Tokens.accent : Tokens.fg)
          }
          .height(32)
          .padding({ left: 10, right: 11 })
          .borderRadius(16)
          .backgroundColor(this.episodeSortDesc ? Tokens.accentSoft : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onToggleEpisodeSort();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      if (this.tabCount > 1) {
        Row({ space: 8 }) {
          if (this.hasMultiParts) {
            Text('视频分P (' + this.pages.length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'parts' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'parts' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'parts' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('parts');
              })
          }
          if (this.hasSeasonEpisodes) {
            Text('所属合集 (' + this.seasonEpisodes.length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'season' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'season' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'season' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('season');
              })
          }
          if (this.hasChapters) {
            Text('章节分段 (' + this.viewPoints.length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.activeKind === 'chapters' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activeKind === 'chapters' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activeKind === 'chapters' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectKind('chapters');
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }

      if (this.activeKind === 'chapters' && this.viewPoints.length > 0) {
        List({ space: 8 }) {
          ForEach(this.viewPoints, (vp: VideoViewPoint, vIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                if (vp.imgUrl !== '') {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    Image(vp.imgUrl)
                      .width(88)
                      .height(50)
                      .borderRadius(Tokens.rSm)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface3)
                    Text(Format.duration(vp.fromSec))
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(4)
                      .backgroundColor('#B3000000')
                      .margin({ right: 4, bottom: 4 })
                  }
                  .width(88)
                  .height(50)
                  .flexShrink(0)
                } else {
                  Text(Format.duration(vp.fromSec))
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(vIdx === this.activeChapterIdx ? Tokens.accentInk : Tokens.accent)
                    .textAlign(TextAlign.Center)
                    .constraintSize({ minWidth: 48 })
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.accentSoft)
                    .flexShrink(0)
                }

                Column({ space: 3 }) {
                  Text(String(vIdx + 1) + '. ' + vp.content)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(vIdx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.chapterRangeLabelFn(vp, vIdx))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (vIdx === this.activeChapterIdx) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: vIdx === this.activeChapterIdx ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.onSelectChapter(vp);
              })
            }
          }, (vp: VideoViewPoint, vIdx: number) => 'csheet_' + vIdx + '_' + vp.fromSec + '_' + (vIdx === this.activeChapterIdx ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else if (this.activeKind === 'parts' && this.pages.length > 0) {
        List({ space: 8 }) {
          ForEach(this.pages, (pt: VideoPagePart, ptIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Text('P' + String(pt.page > 0 ? pt.page : (ptIdx + 1)))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(pt.cid === this.currentCid ? Tokens.accentInk : Tokens.dim)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ minWidth: 32 })
                  .height(26)
                  .padding({ left: 6, right: 6 })
                  .borderRadius(13)
                  .backgroundColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.surface2)

                Column({ space: 3 }) {
                  Text(pt.part !== '' ? pt.part : ('第 ' + String(pt.page > 0 ? pt.page : (ptIdx + 1)) + ' P'))
                    .fontSize(Tokens.fsBody)
                    .fontWeight(pt.cid === this.currentCid ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (pt.duration > 0) {
                    Text(Format.duration(pt.duration))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (pt.cid === this.currentCid) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(pt.cid === this.currentCid ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: pt.cid === this.currentCid ? 1 : 0, color: Tokens.accentTintBorder })
              .onTouch((ev: TouchEvent) => {
                if (pt.cid !== this.currentCid && this.currentBvid !== '') {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(this.currentBvid, pt.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(this.currentBvid, pt.cid);
                  }
                }
              })
              .onClick(() => {
                this.onSelectPart(pt);
              })
            }
          }, (pt: VideoPagePart, ptIdx: number) => 'psheet_' + ptIdx + '_' + pt.cid + '_' + (pt.cid === this.currentCid ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else if (this.seasonEpisodes.length > 0) {
        List({ space: 8, initialIndex: this.seasonInitialIndex(), scroller: this.seasonListScroller }) {
          ForEach(this.orderedSeasonEpisodes(), (entry: OrderedSeasonEpisode) => {
            ListItem() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (entry.ep.cover !== '') {
                    Image(entry.ep.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(22)
                        .fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Tokens.surface)
                  }

                  if (entry.ep.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (entry.ep.duration > 0) {
                    Row()
                      .width('100%')
                      .height(24)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(entry.ep.duration))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 4 })
                      .hitTestBehavior(HitTestMode.None)
                  }

                  Text(String(entry.origIdx + 1))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accentInk : '#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accent : '#99000000')
                    .position({ x: 4, y: 4 })
                    .hitTestBehavior(HitTestMode.None)

                  if (ChargeContentLabel.isEpisodeChargeOnly(entry.ep)) {
                    ChargeCoverBadge({ compact: true })
                      .position({ right: 4, top: 4 })
                  } else if (entry.ep.badge !== undefined && entry.ep.badge !== '') {
                    Text(entry.ep.badge)
                      .fontSize(9)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor(Tokens.accent)
                      .position({ right: 4, top: 4 })
                      .hitTestBehavior(HitTestMode.None)
                  }
                }
                .width(108)
                .height(66)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .backgroundColor(Tokens.surface)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(entry.ep.title)
                    .fontSize(Tokens.fsBody)
                    .lineHeight(19)
                    .fontWeight(this.isCurrentSeasonEpFn(entry.ep) ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  Row({ space: 6 }) {
                    if (this.isCurrentSeasonEpFn(entry.ep)) {
                      Text('播放中')
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    if (entry.ep.viewCount !== undefined && entry.ep.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(11)
                          .fontColor([Tokens.dim2])
                        Text(Format.count(entry.ep.viewCount))
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                      .alignItems(VerticalAlign.Center)
                    } else if (!this.isCurrentSeasonEpFn(entry.ep)) {
                      Text('第 ' + String(entry.origIdx + 1) + ' 集')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .height(66)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 8, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.isCurrentSeasonEpFn(entry.ep) ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: this.isCurrentSeasonEpFn(entry.ep) ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .onTouch((ev: TouchEvent) => {
                if (!this.isCurrentSeasonEpFn(entry.ep) && entry.ep.bvid !== '' && entry.ep.cid > 0 && !this.isBangumi) {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(entry.ep.bvid, entry.ep.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(entry.ep.bvid, entry.ep.cid);
                  }
                }
              })
              .onClick(() => {
                this.onSelectSeasonEp(entry.ep);
              })
            }
          }, (entry: OrderedSeasonEpisode) => 'esheet_' + (this.episodeSortDesc ? 'd_' : 'a_') + entry.origIdx + '_' + entry.ep.bvid + '_' + entry.ep.cid + '_' + (this.isCurrentSeasonEpFn(entry.ep) ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}

/** 播放页官方风格视频转发与分享浮层（视频卡片预览 + 转发至 B 站动态视频卡片 + 私信转发视频卡片 + 鸿蒙系统富媒体卡片分享/快捷复制） */
@Component
export struct PlayerShareSheetView {
  @Prop title: string = '';
  @Prop cover: string = '';
  @Prop ownerName: string = '';
  @Prop bvid: string = '';
  @Prop durationSec: number = 0;
  @Prop shareCount: number = 0;
  @Prop isBangumi: boolean = false;
  @Prop isLive: boolean = false;
  @Prop loggedIn: boolean = false;
  @Prop shareDraft: string = '';
  @Prop busy: boolean = false;
  @Prop contactsLoading: boolean = false;
  @Prop whisperContacts: WhisperSessionItem[] = [];
  @Prop selectedContactMid: number = 0;
  @Prop bottomInset: number = 20;

  onDraftChange: (v: string) => void = () => {};
  onRepostDynamic: () => void = () => {};
  onSelectContact: (mid: number) => void = () => {};
  onSendWhisperCard: (s: WhisperSessionItem) => void = () => {};
  onSystemShare: () => void = () => {};
  onCopyLink: () => void = () => {};
  onCopyTitleAndLink: () => void = () => {};
  onCopyBvid: () => void = () => {};
  onOpenLogin: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private selectedContact(): WhisperSessionItem | null {
    if (this.selectedContactMid <= 0) {
      return null;
    }
    for (let i = 0; i < this.whisperContacts.length; i++) {
      if (this.whisperContacts[i].talkerId === this.selectedContactMid) {
        return this.whisperContacts[i];
      }
    }
    return null;
  }

  build() {
    Column({ space: 14 }) {
      // 1. 顶部视频内容卡片预览（所见即所得还原官方转发卡片形态）
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.BottomEnd }) {
          if (this.cover !== '') {
            Image(this.cover)
              .width(104)
              .height(64)
              .borderRadius(Tokens.rSm)
              .objectFit(ImageFit.Cover)
              .backgroundColor(Tokens.surface3)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_video'))
                .fontSize(22)
                .fontColor([Tokens.dim])
            }
            .width(104)
            .height(64)
            .borderRadius(Tokens.rSm)
            .backgroundColor(Tokens.surface3)
          }
          if (this.durationSec > 0 && !this.isLive) {
            Text(Format.duration(this.durationSec))
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
              .borderRadius(4)
              .backgroundColor('#B3000000')
              .margin({ right: 4, bottom: 4 })
          }
        }
        .width(104)
        .height(64)
        .flexShrink(0)

        Column({ space: 4 }) {
          Text(this.title !== '' ? this.title : this.bvid)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .lineHeight(18)
            .width('100%')
          Row({ space: 6 }) {
            if (this.ownerName !== '') {
              Text(this.ownerName)
                .fontSize(11)
                .fontColor(Tokens.dim)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: 120 })
            }
            if (this.bvid !== '' && !this.isLive) {
              Text(this.bvid)
                .fontSize(10.5)
                .fontColor(Tokens.dim)
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .justifyContent(FlexAlign.SpaceBetween)
        .height(64)
      }
      .width('100%')
      .padding(10)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)
      .border({ width: 0.5, color: Tokens.line })
      .alignItems(VerticalAlign.Center)

      // 2. 转发至 B 站动态（以官方视频卡片形式发布动态，非纯链接）
      if (!this.isLive) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
              .fontSize(14)
              .fontColor([Tokens.accent])
            Text('转发到 B 站动态（附带视频卡片）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            if (this.shareCount > 0) {
              Text(Format.count(this.shareCount) + ' 次转发')
                .fontSize(11)
                .fontColor(Tokens.dim)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.loggedIn) {
            TextArea({ text: this.shareDraft, placeholder: '说说你对这个视频的看法（留空将直接以视频卡片转发）...' })
              .width('100%')
              .height(72)
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rMd)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .onChange((v: string) => {
                this.onDraftChange(v);
              })

            Row({ space: 8 }) {
              Text(this.busy ? '转发中...' : '立即转发到动态')
                .id('player_share_repost_dyn_btn')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 10, bottom: 10 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .opacity(this.busy ? 0.65 : 1)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  if (!this.busy) {
                    this.onRepostDynamic();
                  }
                })
            }
            .width('100%')
          } else {
            Row({ space: 10 }) {
              Text('登录 B 站账号即可一键以视频卡片转发到动态或好友私信')
                .fontSize(11.5)
                .fontColor(Tokens.dim)
                .layoutWeight(1)
              Text('去登录')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accentInk)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.onOpenLogin();
                })
            }
            .width('100%')
            .padding({ left: 12, right: 10, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
      }

      // 3. 转发给最近 B 站好友（发送官方视频卡片私信 msg_type=7）
      if (!this.isLive && this.loggedIn) {
        Column({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(14)
              .fontColor([Tokens.fg])
            Text('转发给最近私信好友（视频卡片）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            if (this.contactsLoading) {
              LoadingProgress().width(14).height(14).color(Tokens.accent)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.whisperContacts.length > 0) {
            Scroll() {
              Row({ space: 12 }) {
                ForEach(this.whisperContacts.slice(0, 12), (s: WhisperSessionItem) => {
                  Column({ space: 4 }) {
                    Stack({ alignContent: Alignment.BottomEnd }) {
                      if (s.face !== '') {
                        Image(s.face)
                          .width(44)
                          .height(44)
                          .borderRadius(22)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(Tokens.surface2)
                          .border({
                            width: this.selectedContactMid === s.talkerId ? 2 : 0.5,
                            color: this.selectedContactMid === s.talkerId ? Tokens.accent : Tokens.line
                          })
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.person_fill'))
                            .fontSize(20)
                            .fontColor([Tokens.dim])
                        }
                        .width(44)
                        .height(44)
                        .borderRadius(22)
                        .backgroundColor(Tokens.surface2)
                        .border({
                          width: this.selectedContactMid === s.talkerId ? 2 : 0.5,
                          color: this.selectedContactMid === s.talkerId ? Tokens.accent : Tokens.line
                        })
                      }
                      if (this.selectedContactMid === s.talkerId) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.checkmark'))
                            .fontSize(9)
                            .fontColor([Tokens.accentInk])
                        }
                        .width(16)
                        .height(16)
                        .borderRadius(8)
                        .backgroundColor(Tokens.accent)
                      }
                    }
                    .width(44)
                    .height(44)

                    Text(PrefsStore.formatUpName(s.talkerId, s.uname))
                      .fontSize(10.5)
                      .fontWeight(this.selectedContactMid === s.talkerId ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.selectedContactMid === s.talkerId ? Tokens.accent : Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width(56)
                      .textAlign(TextAlign.Center)
                  }
                  .width(56)
                  .alignItems(HorizontalAlign.Center)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    Haptics.tick();
                    this.onSelectContact(this.selectedContactMid === s.talkerId ? 0 : s.talkerId);
                  })
                }, (s: WhisperSessionItem) => 'swc_' + String(s.talkerId) + '_' + (this.selectedContactMid === s.talkerId ? '1' : '0'))
              }
              .padding({ top: 2, bottom: 2 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            if (this.selectedContact() !== null) {
              Row() {
                Text(this.busy
                  ? '发送中...'
                  : ('发送视频卡片给 ' + PrefsStore.formatUpName(this.selectedContact()!.talkerId, this.selectedContact()!.uname)))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .border({ width: 0.8, color: Tokens.accentTintBorder })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    const target: WhisperSessionItem | null = this.selectedContact();
                    if (!this.busy && target !== null) {
                      this.onSendWhisperCard(target);
                    }
                  })
              }
              .width('100%')
            }
          } else if (!this.contactsLoading) {
            Text('暂无最近私信好友')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .width('100%')
          }
        }
        .width('100%')
      }

      // 4. 站外系统卡片分享与快捷复制
      Column({ space: 8 }) {
        Text('站外分享与快捷复制')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .width('100%')

        Row({ space: 8 }) {
          Column({ space: 5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.paperplane_fill'))
                .fontSize(18)
                .fontColor([Tokens.accent])
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor(Tokens.accentSoft)
            Text('系统分享')
              .fontSize(11)
              .fontColor(Tokens.fg)
              .maxLines(1)
          }
          .id('player_share_system_btn')
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
          .onClick(() => {
            this.onSystemShare();
          })

          Column({ space: 5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.link'))
                .fontSize(18)
                .fontColor([Tokens.fg])
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor(Tokens.surface2)
            Text('复制链接')
              .fontSize(11)
              .fontColor(Tokens.fg)
              .maxLines(1)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
          .onClick(() => {
            this.onCopyLink();
          })

          Column({ space: 5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.doc_plaintext'))
                .fontSize(18)
                .fontColor([Tokens.fg])
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor(Tokens.surface2)
            Text('标题+链接')
              .fontSize(11)
              .fontColor(Tokens.fg)
              .maxLines(1)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
          .onClick(() => {
            this.onCopyTitleAndLink();
          })

          if (!this.isLive && this.bvid !== '') {
            Column({ space: 5 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.play_square'))
                  .fontSize(18)
                  .fontColor([Tokens.fg])
              }
              .width(42)
              .height(42)
              .borderRadius(21)
              .backgroundColor(Tokens.surface2)
              Text('复制BV号')
                .fontSize(11)
                .fontColor(Tokens.fg)
                .maxLines(1)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
            .onClick(() => {
              this.onCopyBvid();
            })
          }
        }
        .width('100%')
      }
      .width('100%')
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}
