import { ChargeContentLabel, ChargeCoverBadge } from '../../common/ChargeContentLabel';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  OfflineCacheFolder,
  OfflineCacheItem,
  VideoPagePart,
  VideoSeasonEpisode
} from '../../common/Types';
import { OfflineCacheManager, OfflineQueueTaskSnapshot } from '../../core/storage/OfflineCacheManager';
import { PrefsStore } from '../../core/storage/PrefsStore';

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
