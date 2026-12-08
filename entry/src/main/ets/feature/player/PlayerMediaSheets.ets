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
  VideoPagePart,
  VideoSeasonEpisode,
  VideoViewPoint
} from '../../common/Types';
import { isHdrQuality, liveQualityLabelOf, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { SPEED_LIST } from './PlayerModels';

/** 播放页下载与离线缓存文件夹浮层 */
@Component
export struct PlayerDownloadSheetView {
  @Prop downloadQn: number = 80;
  @Prop cacheFolders: OfflineCacheFolder[] = [];
  @Prop newCacheFolderDraft: string = '';

  onSelectQn: (qn: number) => void = () => {};
  onSaveSystemFolder: () => void = () => {};
  onCacheToFolder: (id: string, name: string) => void = () => {};
  onFolderDraftChange: (v: string) => void = () => {};
  onCreateFolder: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 12 }) {
      Text('选择下载位置与文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Row({ space: 6 }) {
        Text('清晰度')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
        ForEach([80, 64, 32, 16], (qn: number) => {
          Text(qn === 80 ? '1080P' : (qn === 64 ? '720P' : (qn === 32 ? '480P' : '360P')))
            .fontSize(11.5)
            .fontWeight(this.downloadQn === qn ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.downloadQn === qn ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.downloadQn === qn ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.onSelectQn(qn);
            })
        }, (qn: number) => 'dqn_' + qn + '_' + (this.downloadQn === qn ? '1' : '0'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(20)
            .fontColor([Tokens.accentInk])
        }
        .width(40)
        .height(40)
        .borderRadius(12)
        .backgroundColor(Tokens.accent)

        Column({ space: 2 }) {
          Text('选择系统文件夹保存 (.mp4)')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('打开系统文件管理器，自由选择保存目录与文件名')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([Tokens.accent])
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.accentSoft)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        this.onSaveSystemFolder();
      })

      Text('缓存至应用内离线文件夹（支持离线播放）')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .width('100%')
        .padding({ top: 2 })

      Scroll() {
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(17)
              .fontColor([Tokens.dim])
            Text('默认离线文件夹（未归档）')
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .layoutWeight(1)
            Text('缓存到此')
              .fontSize(11.5)
              .fontColor(Tokens.accent)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 11, bottom: 11 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            this.onCacheToFolder('', '默认未归档');
          })

          ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.folder_fill'))
                .fontSize(17)
                .fontColor([Tokens.accent])
              Text(f.name)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('缓存到此')
                .fontSize(11.5)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.onCacheToFolder(f.id, f.name);
            })
          }, (f: OfflineCacheFolder) => 'dlf_' + f.id)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 220 })
      .scrollBar(BarState.Off)

      Row({ space: 8 }) {
        TextInput({ text: this.newCacheFolderDraft, placeholder: '新建离线文件夹名称...' })
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.onFolderDraftChange(v); })
        Text('+ 新建')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.onCreateFolder();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 26 })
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
                  .fontColor(Tokens.dim2)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              } else if (qn === 125 && !SafeArea.isDisplayHdrSupported()) {
                Text('SDR映射')
                  .fontSize(10)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              if (qn >= 112 && this.hasDashVideos && !this.hasTrackForQnFn(qn)) {
                Text('大会员')
                  .fontSize(10)
                  .fontColor(Tokens.dim2)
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

/** 播放页收藏夹选择浮层 */
@Component
export struct PlayerFavPickSheetView {
  @Prop favFolders: FavFolderItem[] = [];
  onSelectFolder: (f: FavFolderItem) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Text('收藏到收藏夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      ForEach(this.favFolders, (f: FavFolderItem) => {
        Row({ space: 10 }) {
          if (f.cover !== '') {
            Image(f.cover)
              .width(56)
              .height(36)
              .borderRadius(6)
              .objectFit(ImageFit.Cover)
          }
          Column({ space: 2 }) {
            Text(f.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text(f.mediaCount + ' 个内容')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('加入')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
        }
        .width('100%')
        .padding(10)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.onSelectFolder(f);
        })
      }, (f: FavFolderItem) => String(f.id))
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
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

/** 播放页分 P / 合集 / 番剧正片 / 章节分段三合一选集浮层（支持按下预热流） */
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

  chapterRangeLabelFn: (vp: VideoViewPoint, idx: number) => string = () => '';
  isCurrentSeasonEpFn: (ep: VideoSeasonEpisode) => boolean = () => false;

  onClose: () => void = () => {};
  onSelectKind: (kind: string) => void = () => {};
  onSelectChapter: (vp: VideoViewPoint) => void = () => {};
  onSelectPart: (pt: VideoPagePart) => void = () => {};
  onSelectSeasonEp: (ep: VideoSeasonEpisode) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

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
        List({ space: 8, initialIndex: Math.max(0, this.currentSeasonEpIdx - 1) }) {
          ForEach(this.seasonEpisodes, (ep: VideoSeasonEpisode, epIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (ep.cover !== '') {
                    Image(ep.cover)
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

                  if (ep.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (ep.duration > 0) {
                    Row()
                      .width('100%')
                      .height(24)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(ep.duration))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 4 })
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

                  if (ep.badge !== undefined && ep.badge !== '') {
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
                }
                .width(108)
                .height(66)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .backgroundColor(Tokens.surface)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(ep.title)
                    .fontSize(Tokens.fsBody)
                    .lineHeight(19)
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
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    if (ep.viewCount !== undefined && ep.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(11)
                          .fontColor([Tokens.dim2])
                        Text(Format.count(ep.viewCount))
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                      .alignItems(VerticalAlign.Center)
                    } else if (!this.isCurrentSeasonEpFn(ep)) {
                      Text('第 ' + String(epIdx + 1) + ' 集')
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
              .backgroundColor(this.isCurrentSeasonEpFn(ep) ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: this.isCurrentSeasonEpFn(ep) ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .onTouch((ev: TouchEvent) => {
                if (!this.isCurrentSeasonEpFn(ep) && ep.bvid !== '' && ep.cid > 0 && !this.isBangumi) {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(ep.bvid, ep.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(ep.bvid, ep.cid);
                  }
                }
              })
              .onClick(() => {
                this.onSelectSeasonEp(ep);
              })
            }
          }, (ep: VideoSeasonEpisode, epIdx: number) => 'esheet_' + epIdx + '_' + ep.bvid + '_' + ep.cid + '_' + (this.isCurrentSeasonEpFn(ep) ? '1' : '0'))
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
