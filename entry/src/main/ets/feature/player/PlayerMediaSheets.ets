import { BiliCoinIcon } from '../../common/BiliCoinIcon';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { FansMedalItem, FavFolderItem, LiveQualityOption } from '../../common/Types';
import { isHdrQuality, liveQualityLabelOf, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { SPEED_LIST } from './PlayerModels';

export { PlayerDownloadSheetView } from './PlayerDownloadSheet';
export { PlayerEpisodeListSheetView, PlayerShareSheetView } from './PlayerEpisodeShareSheets';

/** 播放页清晰度切换浮层（直播 + 点播 HDR / 杜比 / 大会员标识） */
@Component
export struct PlayerQualitySheetView {
  @Prop isLive: boolean = false;
  @Prop liveOptions: LiveQualityOption[] = [];
  @Prop currentLiveQn: number = 150;
  @Prop acceptQuality: number[] = [80, 64, 32, 16];
  @Prop currentQuality: number = 80;
  @Prop hasDashVideos: boolean = false;
  @Prop isPlayingOffline: boolean = false;
  @Prop offlineQualityLabel: string = '';
  @Prop dvBadgeText: string = '';

  hasTrackForQnFn: (qn: number) => boolean = () => true;
  onSelectLiveQn: (qn: number) => void = () => {};
  onSelectVodQn: (qn: number) => void = () => {};
  onSelectOffline: () => void = () => {};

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
        if (this.isPlayingOffline) {
          Row({ space: 6 }) {
            Text(this.offlineQualityLabel !== ''
              ? ('本地离线缓存 · ' + this.offlineQualityLabel)
              : '本地离线缓存')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
            Text('当前播放')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.ok)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#1F10B981')
            Blank()
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([Tokens.accent])
          }
          .id('player_quality_offline_row')
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            this.onSelectOffline();
          })
        }
        ForEach(
          this.acceptQuality.length > 0 ? this.acceptQuality : [80, 64, 32, 16],
          (qn: number) => {
            Row({ space: 6 }) {
              Text(qualityLabelOf(qn))
                .fontSize(Tokens.fsBody)
                .fontWeight(!this.isPlayingOffline && this.currentQuality === qn ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(!this.isPlayingOffline && this.currentQuality === qn ? Tokens.accent : Tokens.fg)
              if (isHdrQuality(qn)) {
                Text(qn === 126 ? 'Dolby' : 'HDR')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(!this.isPlayingOffline && this.currentQuality === qn ? Tokens.accent : '#D97706')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(!this.isPlayingOffline && this.currentQuality === qn ? Tokens.surface : '#24F59E0B')
              }
              if (qn === 126 && this.dvBadgeText !== '') {
                Text(this.dvBadgeText)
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
              if (!this.isPlayingOffline && this.currentQuality === qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .id('player_quality_row_' + String(qn))
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(!this.isPlayingOffline && this.currentQuality === qn ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.onSelectVodQn(qn);
            })
          },
          (qn: number) => String(qn) + '_' + (!this.isPlayingOffline && this.currentQuality === qn ? '1' : '0') + '_' + (qn === 126 ? this.dvBadgeText : '')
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
      attr: src.attr,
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
      attr: src.attr,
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

/** 播放页投币数量选择面板（支持 1 币 / 2 币与同时点赞选项，防小窗/紧凑布局误触直接扣币） */
@Component
export struct PlayerCoinSheetView {
  @Prop @Watch('syncSelectedCoinQuota') coinedCount: number = 0;
  @Prop @Watch('syncSelectedCoinQuota') maxCoinAllowed: number = 2;
  @Prop coinPending: boolean = false;
  @Prop alreadyLiked: boolean = false;
  @Prop confirmButtonId: string = 'player_coin_confirm_btn';
  @Prop showQuickCoinHint: boolean = true;
  onConfirmCoin: (count: number, selectLike: boolean) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  @State private selectedCoins: number = 1;
  @State private selectLike: boolean = true;

  aboutToAppear(): void {
    const rem: number = this.remainingCoins();
    this.selectedCoins = rem >= 2 ? 2 : 1;
    this.selectLike = true;
  }

  private syncSelectedCoinQuota(): void {
    const rem: number = this.remainingCoins();
    if (rem < 2 && this.selectedCoins > 1) {
      this.selectedCoins = 1;
    }
  }

  private remainingCoins(): number {
    const cap: number = this.maxCoinAllowed >= 2 ? 2 : 1;
    return Math.max(0, cap - Math.max(0, this.coinedCount));
  }

  private isTwoCoinsAvailable(): boolean {
    return this.remainingCoins() >= 2;
  }

  private isCoinAmountEnabled(amount: number): boolean {
    return amount <= 1 || this.isTwoCoinsAvailable();
  }

  private coinAmountSubtitle(amount: number): string {
    if (amount <= 1) {
      return '给 UP 主加个油';
    }
    if (this.isTwoCoinsAvailable()) {
      return '强烈推荐给更多人';
    }
    return this.coinedCount > 0 ? '剩余额度 1 币' : '转载上限 1 币';
  }

  @Builder
  coinOptionCard(amount: number) {
    Column({ space: 8 }) {
      Row({ space: 4 }) {
        BiliCoinIcon({
          filled: this.isCoinAmountEnabled(amount) && this.selectedCoins === amount,
          iconSize: 24,
          tintColor: this.isCoinAmountEnabled(amount)
            ? (this.selectedCoins === amount ? this.pal.accent : this.pal.fg)
            : this.pal.dim2
        })
        if (amount === 2) {
          BiliCoinIcon({
            filled: this.isCoinAmountEnabled(amount) && this.selectedCoins === amount,
            iconSize: 24,
            tintColor: this.isCoinAmountEnabled(amount)
              ? (this.selectedCoins === amount ? this.pal.accent : this.pal.fg)
              : this.pal.dim2
          })
        }
      }
      .justifyContent(FlexAlign.Center)

      Text('投 ' + String(amount) + ' 个币')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.isCoinAmountEnabled(amount)
          ? (this.selectedCoins === amount ? this.pal.accent : this.pal.fg)
          : this.pal.dim2)
        .maxLines(1)

      Text(this.coinAmountSubtitle(amount))
        .fontSize(11)
        .fontColor(this.isCoinAmountEnabled(amount) ? this.pal.dim : this.pal.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .padding({ left: 12, right: 12, top: 16, bottom: 14 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.isCoinAmountEnabled(amount) && this.selectedCoins === amount ? this.pal.accentSoft : this.pal.surface2)
    .border({
      width: this.isCoinAmountEnabled(amount) && this.selectedCoins === amount ? 1.5 : 0.8,
      color: this.isCoinAmountEnabled(amount) && this.selectedCoins === amount ? this.pal.accent : this.pal.line
    })
    .opacity(this.isCoinAmountEnabled(amount) ? 1 : 0.5)
    .clickEffect(this.isCoinAmountEnabled(amount) ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : undefined)
    .onClick(() => {
      if (!this.isCoinAmountEnabled(amount)) {
        return;
      }
      Haptics.tick();
      this.selectedCoins = amount;
    })
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 8 }) {
        Text(this.remainingCoins() <= 0
          ? ('已投满 ' + String(Math.max(1, this.coinedCount)) + ' 枚硬币')
          : (this.coinedCount > 0
            ? ('已投 ' + String(this.coinedCount) + ' 币，还可再投 ' + String(this.remainingCoins()) + ' 币')
            : (this.maxCoinAllowed >= 2 ? '原创视频最多可投 2 枚硬币' : '转载视频最多可投 1 枚硬币')))
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')

      if (this.remainingCoins() > 0) {
        Row({ space: 12 }) {
          this.coinOptionCard(1)
          this.coinOptionCard(2)
        }
        .width('100%')

        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.selectLike) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(12)
                .fontColor([this.pal.accentInk])
            }
          }
          .width(18)
          .height(18)
          .borderRadius(5)
          .backgroundColor(this.selectLike ? this.pal.accent : Color.Transparent)
          .border({ width: 1.2, color: this.selectLike ? this.pal.accent : this.pal.dim2 })

          Text(this.alreadyLiked ? '保持点赞状态' : '投币时同时点赞')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
          Blank()
          if (this.showQuickCoinHint) {
            Text('长按投币按钮可直投 1 币')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
        }
        .width('100%')
        .padding({ left: 4, right: 4, top: 2, bottom: 2 })
        .onClick(() => {
          Haptics.tick();
          this.selectLike = !this.selectLike;
        })

        Row() {
          Text(this.coinPending
            ? '投币中...'
            : ('确认投 ' + String(this.isTwoCoinsAvailable() ? this.selectedCoins : 1) + ' 枚硬币'))
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .textAlign(TextAlign.Center)
            .width('100%')
        }
        .width('100%')
        .height(44)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accent)
        .id(this.confirmButtonId)
        .opacity(this.coinPending ? 0.65 : 1)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          if (this.coinPending) {
            return;
          }
          const finalCount: number = this.isTwoCoinsAvailable() ? this.selectedCoins : 1;
          this.onConfirmCoin(finalCount, this.selectLike);
        })
      } else {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(20)
            .fontColor([this.pal.accent])
          Text('感谢支持！该视频已达到投币上限')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.fg)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 14, bottom: 14 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.pal.surface2)
      }
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}
