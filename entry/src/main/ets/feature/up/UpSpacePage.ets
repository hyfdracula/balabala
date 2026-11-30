import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { PlayerRouteParam, RelationsRouteParam, UpSpaceRouteParam, VideoCardItem } from '../../common/Types';
import { BiliUserApi, UpSpaceInfo } from '../../core/api/BiliUserApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';

const UP_SORT_TABS: SegmentOption[] = [
  { id: 'pubdate', label: '最新' },
  { id: 'click', label: '最多播放' },
  { id: 'stow', label: '最多收藏' }
];

/**
 * UP 主空间页：资料头、关注/取关按钮与投稿视频列表。
 */
@Component
export struct UpSpacePage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: UpSpaceRouteParam = { mid: 0, name: '', face: '' };
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private info: UpSpaceInfo | null = null;
  @State private videos: VideoCardItem[] = [];
  @State private sortBy: string = 'pubdate';
  @State private searchKeyword: string = '';
  @State private loading: boolean = true;
  @State private followed: boolean = false;
  @State private blocked: boolean = false;
  private pageNum: number = 1;

  aboutToAppear(): void {
    this.blocked = PrefsStore.loadBlockedMids().indexOf(this.param.mid) >= 0;
    void this.loadAll();
  }

  private async loadAll(): Promise<void> {
    this.loading = true;
    const res = await Promise.all([
      BiliUserApi.fetchUpSpaceInfo(this.param.mid),
      BiliUserApi.fetchUpVideos(this.param.mid, 1, this.sortBy, this.searchKeyword)
    ]);
    this.info = res[0];
    if (res[0] !== null) {
      this.followed = res[0].isFollowed;
    }
    this.videos = res[1];
    this.pageNum = 2;
    this.loading = false;
  }

  private async loadVideos(reset: boolean): Promise<void> {
    if (reset) {
      this.pageNum = 1;
      this.loading = true;
    }
    const list: VideoCardItem[] = await BiliUserApi.fetchUpVideos(
      this.param.mid,
      this.pageNum,
      this.sortBy,
      this.searchKeyword
    );
    if (reset) {
      this.videos = list;
    } else {
      const merged: VideoCardItem[] = this.videos.slice();
      for (let i = 0; i < list.length; i++) {
        merged.push(list[i]);
      }
      this.videos = merged;
    }
    if (list.length > 0) {
      this.pageNum += 1;
    }
    this.loading = false;
  }

  private toggleFollow(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const next: boolean = !this.followed;
    void BiliUserApi.modifyRelation(this.param.mid, next).then((ok: boolean) => {
      if (ok) {
        this.followed = next;
        if (next) {
          Haptics.success();
          Toast.ok('已关注');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err('操作失败');
      }
    });
  }

  private toggleBlock(): void {
    if (this.param.mid <= 0) {
      return;
    }
    if (this.blocked) {
      PrefsStore.removeBlockedMid(this.param.mid);
      this.blocked = false;
      Haptics.soft();
      Toast.ok('已取消屏蔽该 UP 主');
    } else {
      PrefsStore.addBlockedMid(this.param.mid);
      this.blocked = true;
      Haptics.warn();
      Toast.ok('已屏蔽该 UP 主，首页推荐将自动过滤');
    }
  }

  private openRelations(mode: string): void {
    if (this.param.mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: RelationsRouteParam = {
      mid: this.param.mid,
      mode: mode,
      title: (this.info !== null && this.info.name !== '' ? this.info.name : this.param.name)
        + (mode === 'follower' ? ' 的粉丝' : ' 的关注')
    };
    this.stack.pushPathByName('relations', p);
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: this.info !== null && this.info.name !== '' ? this.info.name : this.param.name,
          subtitle: this.info !== null ? ('粉丝 ' + Format.count(this.info.follower)) : '',
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 12 }) {
            // 资料卡片
            Column({ space: 10 }) {
              Row({ space: 12 }) {
                Image(this.info !== null && this.info.face !== '' ? this.info.face : this.param.face)
                  .width(56)
                  .height(56)
                  .borderRadius(28)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)

                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(this.info !== null && this.info.name !== '' ? this.info.name : this.param.name)
                      .fontSize(Tokens.fsTitle)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.info !== null && this.info.level > 0) {
                      Text('LV' + this.info.level)
                        .fontSize(10)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.levelBg)
                    }
                  }

                  if (this.info !== null) {
                    Row({ space: 10 }) {
                      Text('关注 ' + Format.count(this.info.following))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .onClick(() => { this.openRelations('following'); })
                      Text('粉丝 ' + Format.count(this.info.follower))
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim2)
                        .onClick(() => { this.openRelations('follower'); })
                    }
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Row({ space: 6 }) {
                  Text(this.blocked ? '已屏蔽' : '屏蔽')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.blocked ? Tokens.err : Tokens.dim)
                    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.toggleBlock();
                    })

                  Text(this.followed ? '已关注' : '+ 关注')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.followed ? Tokens.dim : Tokens.accentInk)
                    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.followed ? Tokens.surface2 : Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.toggleFollow();
                    })
                }
              }
              .width('100%')

              if (this.info !== null && this.info.sign !== '') {
                Text(this.info.sign)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                  .lineHeight(19)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            // 空间内投稿搜索（对齐 PiliPlus）
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
              TextInput({ text: this.searchKeyword, placeholder: '搜索该 UP 主的投稿视频...' })
                .layoutWeight(1)
                .height(36)
                .fontSize(Tokens.fsFoot)
                .fontColor(Tokens.fg)
                .placeholderColor(Tokens.dim2)
                .backgroundColor(Color.Transparent)
                .onChange((v: string) => {
                  this.searchKeyword = v;
                })
                .onSubmit(() => {
                  void this.loadVideos(true);
                })
              if (this.searchKeyword !== '') {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
                  .padding(4)
                  .onClick(() => {
                    this.searchKeyword = '';
                    void this.loadVideos(true);
                  })
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Row() {
              Text('投稿视频')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Blank()
              SlidingSegment({
                options: UP_SORT_TABS,
                selected: this.sortBy,
                compact: true,
                onSelect: (id: string) => {
                  this.sortBy = id;
                  void this.loadVideos(true);
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.loading && this.videos.length === 0) {
              Column() {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
              }
              .width('100%')
              .padding({ top: 60, bottom: 60 })
              .alignItems(HorizontalAlign.Center)
            } else if (this.videos.length === 0) {
              EmptyStateView({ symbol: $r('sys.symbol.play_video'), title: '暂无投稿视频' })
            } else {
              Column({ space: 10 }) {
                ForEach(this.videos, (item: VideoCardItem) => {
                  VideoCardView({
                    item: item,
                    columns: 1,
                    entered: true,
                    onOpen: (v: VideoCardItem) => {
                      const p: PlayerRouteParam = {
                        bvid: v.bvid,
                        aid: v.aid,
                        cid: v.cid,
                        title: v.title,
                        cover: v.cover,
                        ownerName: v.ownerName,
                        ownerMid: v.ownerMid,
                        ownerFace: this.info !== null ? this.info.face : this.param.face,
                        duration: v.duration
                      };
                      this.stack.pushPathByName('player', p);
                    }
                  })
                }, (item: VideoCardItem) => item.id)

                Row() {
                  Text('加载更多投稿')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      void this.loadVideos(false);
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 6 })
              }
              .width('100%')
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 4 })
        }
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(Tokens.bg)
  }
}
