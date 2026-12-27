import {
  AiOutlinePart,
  CommentItem,
  LiveDanmakuMsg,
  LiveSuperChatMsg,
  OfflineCacheFolder,
  OfflineCacheItem,
  SubtitleCue,
  VideoBgmTrack,
  VideoCardItem,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoStaffMember,
  VideoViewPoint
} from '../../common/Types';
import { UpCollectionItem } from '../../core/api/BiliUserApi';

/**
 * 播放页信息区与选集/下载浮层的零拷贝共享数据容器（零 SDK 依赖，可单测）：
 * - ArkUI V1 的 `@Prop` 接收数组参数时每次父组件刷新都会对全量数组做递归深拷贝（600+ 集合集、长评论列表或
 *   上千条 AI 字幕时间轴会在横竖屏旋转同步事务内造成数十毫秒主线程阻塞并连带触发 `@Watch` 与 `LazyForEach` 全量重载）；
 * - 改为父子间直接引用传递本容器 + 原始 `number` 版本号 `@Prop` 触发增量更新，所有未变更数组在旋转、
 *   切控条、点赞与进度推进期间严格 O(1) 指针比对、零深拷贝、零重载。
 */
export class PlayerPanelDataStore {
  pages: VideoPagePart[] = [];
  seasonEpisodes: VideoSeasonEpisode[] = [];
  related: VideoCardItem[] = [];
  playlistItems: VideoCardItem[] = [];
  offlineCaches: OfflineCacheItem[] = [];
  offlineCacheFolders: OfflineCacheFolder[] = [];
  comments: CommentItem[] = [];
  expandedCommentIds: string[] = [];
  unfoldedAiCommentIds: string[] = [];
  viewPoints: VideoViewPoint[] = [];
  ownerCollections: UpCollectionItem[] = [];
  videoTags: string[] = [];
  videoBgmTracks: VideoBgmTrack[] = [];
  aiSummaryOutline: AiOutlinePart[] = [];
  subtitleCues: SubtitleCue[] = [];
  staff: VideoStaffMember[] = [];

  pagesDataRev: number = 0;
  seasonDataRev: number = 0;
  relatedDataRev: number = 0;
  playlistDataRev: number = 0;
  offlineCachesRev: number = 0;
  commentsDataRev: number = 0;
  metaDataRev: number = 0;
  viewPointsDataRev: number = 0;
  aiDataRev: number = 0;
  staffDataRev: number = 0;
  seasonHasCover: boolean = false;

  private cidToPartIdx: Map<number, number> = new Map<number, number>();
  private seasonCidToIdx: Map<number, number> = new Map<number, number>();
  private seasonBvidToIdx: Map<string, number> = new Map<string, number>();

  syncPages(next: VideoPagePart[]): number {
    if (this.pages === next) {
      return this.pagesDataRev;
    }
    if (this.pages.length === 0 && next.length === 0) {
      this.pages = next;
      return this.pagesDataRev;
    }
    this.pages = next;
    this.cidToPartIdx.clear();
    for (let i = 0; i < next.length; i++) {
      const cid: number = next[i].cid;
      if (cid > 0 && !this.cidToPartIdx.has(cid)) {
        this.cidToPartIdx.set(cid, i);
      }
    }
    this.pagesDataRev += 1;
    return this.pagesDataRev;
  }

  resolveCurrentPartIdx(currentCid: number, hasMultiParts: boolean): number {
    if (!hasMultiParts || this.pages.length === 0) {
      return -1;
    }
    const found: number | undefined = this.cidToPartIdx.get(currentCid);
    if (found !== undefined) {
      return found;
    }
    return 0;
  }

  syncSeasonEpisodes(next: VideoSeasonEpisode[]): number {
    if (this.seasonEpisodes === next) {
      return this.seasonDataRev;
    }
    if (this.seasonEpisodes.length === 0 && next.length === 0) {
      this.seasonEpisodes = next;
      return this.seasonDataRev;
    }
    this.seasonEpisodes = next;
    this.seasonCidToIdx.clear();
    this.seasonBvidToIdx.clear();
    let hasCover: boolean = false;
    for (let i = 0; i < next.length; i++) {
      const ep: VideoSeasonEpisode = next[i];
      if (!hasCover && ep.cover !== '') {
        hasCover = true;
      }
      if (ep.cid > 0 && !this.seasonCidToIdx.has(ep.cid)) {
        this.seasonCidToIdx.set(ep.cid, i);
      }
      if (ep.bvid !== '' && !this.seasonBvidToIdx.has(ep.bvid)) {
        this.seasonBvidToIdx.set(ep.bvid, i);
      }
    }
    this.seasonHasCover = hasCover;
    this.seasonDataRev += 1;
    return this.seasonDataRev;
  }

  resolveCurrentSeasonEpIdx(currentBvid: string, currentCid: number): number {
    if (this.seasonEpisodes.length === 0) {
      return 0;
    }
    if (currentCid > 0) {
      const byCid: number | undefined = this.seasonCidToIdx.get(currentCid);
      if (byCid !== undefined) {
        return byCid;
      }
    }
    if (currentBvid !== '') {
      const byBvid: number | undefined = this.seasonBvidToIdx.get(currentBvid);
      if (byBvid !== undefined) {
        return byBvid;
      }
    }
    return 0;
  }

  syncRelated(next: VideoCardItem[]): number {
    if (this.related === next) {
      return this.relatedDataRev;
    }
    if (this.related.length === 0 && next.length === 0) {
      this.related = next;
      return this.relatedDataRev;
    }
    this.related = next;
    this.relatedDataRev += 1;
    return this.relatedDataRev;
  }

  syncPlaylistItems(next: VideoCardItem[]): number {
    if (this.playlistItems === next) {
      return this.playlistDataRev;
    }
    if (this.playlistItems.length === 0 && next.length === 0) {
      this.playlistItems = next;
      return this.playlistDataRev;
    }
    this.playlistItems = next;
    this.playlistDataRev += 1;
    return this.playlistDataRev;
  }

  syncOfflineCaches(nextCaches: OfflineCacheItem[], nextFolders: OfflineCacheFolder[]): number {
    const sameCaches: boolean = this.offlineCaches === nextCaches ||
      (this.offlineCaches.length === 0 && nextCaches.length === 0);
    const sameFolders: boolean = this.offlineCacheFolders === nextFolders ||
      (this.offlineCacheFolders.length === 0 && nextFolders.length === 0);
    this.offlineCaches = nextCaches;
    this.offlineCacheFolders = nextFolders;
    if (sameCaches && sameFolders) {
      return this.offlineCachesRev;
    }
    this.offlineCachesRev += 1;
    return this.offlineCachesRev;
  }

  syncComments(
    nextComments: CommentItem[],
    nextExpandedIds: string[],
    nextUnfoldedIds: string[]
  ): number {
    const sameComments: boolean = this.comments === nextComments ||
      (this.comments.length === 0 && nextComments.length === 0);
    const sameExpanded: boolean = this.expandedCommentIds === nextExpandedIds ||
      (this.expandedCommentIds.length === 0 && nextExpandedIds.length === 0);
    const sameUnfolded: boolean = this.unfoldedAiCommentIds === nextUnfoldedIds ||
      (this.unfoldedAiCommentIds.length === 0 && nextUnfoldedIds.length === 0);
    this.comments = nextComments;
    this.expandedCommentIds = nextExpandedIds;
    this.unfoldedAiCommentIds = nextUnfoldedIds;
    if (sameComments && sameExpanded && sameUnfolded) {
      return this.commentsDataRev;
    }
    this.commentsDataRev += 1;
    return this.commentsDataRev;
  }

  syncMeta(
    nextViewPoints: VideoViewPoint[],
    nextCollections: UpCollectionItem[],
    nextTags: string[],
    nextBgmTracks?: VideoBgmTrack[]
  ): number {
    const sameVp: boolean = this.viewPoints === nextViewPoints ||
      (this.viewPoints.length === 0 && nextViewPoints.length === 0);
    const sameCol: boolean = this.ownerCollections === nextCollections ||
      (this.ownerCollections.length === 0 && nextCollections.length === 0);
    const sameTags: boolean = this.videoTags === nextTags ||
      (this.videoTags.length === 0 && nextTags.length === 0);
    const resolvedBgm: VideoBgmTrack[] = nextBgmTracks !== undefined ? nextBgmTracks : this.videoBgmTracks;
    const sameBgm: boolean = this.videoBgmTracks === resolvedBgm ||
      (this.videoBgmTracks.length === 0 && resolvedBgm.length === 0);
    this.viewPoints = nextViewPoints;
    this.ownerCollections = nextCollections;
    this.videoTags = nextTags;
    this.videoBgmTracks = resolvedBgm;
    if (!sameVp) {
      this.viewPointsDataRev += 1;
    }
    if (sameVp && sameCol && sameTags && sameBgm) {
      return this.metaDataRev;
    }
    this.metaDataRev += 1;
    return this.metaDataRev;
  }

  syncAiData(
    nextOutline: AiOutlinePart[],
    nextSubtitleCues: SubtitleCue[]
  ): number {
    const sameOutline: boolean = this.aiSummaryOutline === nextOutline ||
      (this.aiSummaryOutline.length === 0 && nextOutline.length === 0);
    const sameCues: boolean = this.subtitleCues === nextSubtitleCues ||
      (this.subtitleCues.length === 0 && nextSubtitleCues.length === 0);
    this.aiSummaryOutline = nextOutline;
    this.subtitleCues = nextSubtitleCues;
    if (sameOutline && sameCues) {
      return this.aiDataRev;
    }
    this.aiDataRev += 1;
    return this.aiDataRev;
  }

  syncStaff(next: VideoStaffMember[]): number {
    if (this.staff === next) {
      return this.staffDataRev;
    }
    if (this.staff.length === 0 && next.length === 0) {
      this.staff = next;
      return this.staffDataRev;
    }
    this.staff = next;
    this.staffDataRev += 1;
    return this.staffDataRev;
  }

  /** 退出播放页时清空所有共享数组与索引 Map 引用，便于 ArkTS 及时回收重型视频详情/合集/推荐/评论快照 */
  clear(): void {
    this.pages = [];
    this.seasonEpisodes = [];
    this.related = [];
    this.playlistItems = [];
    this.offlineCaches = [];
    this.offlineCacheFolders = [];
    this.comments = [];
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.viewPoints = [];
    this.ownerCollections = [];
    this.videoTags = [];
    this.videoBgmTracks = [];
    this.aiSummaryOutline = [];
    this.subtitleCues = [];
    this.staff = [];
    this.seasonHasCover = false;
    this.cidToPartIdx.clear();
    this.seasonCidToIdx.clear();
    this.seasonBvidToIdx.clear();
  }
}

/**
 * 直播间互动面板零拷贝共享数据容器（零 SDK 依赖，可单测）：
 * - 消除 `LivePlayerPage -> PlayerLivePanelView` 每次刷新或横竖屏切换时 `@Prop` 对 180 条实时弹幕与 SC 数组的深拷贝。
 */
export class LivePanelDataStore {
  liveDanmakus: LiveDanmakuMsg[] = [];
  liveSuperChats: LiveSuperChatMsg[] = [];

  liveDanmakuRev: number = 0;
  liveScRev: number = 0;

  syncLiveDanmakus(next: LiveDanmakuMsg[]): number {
    if (this.liveDanmakus === next) {
      return this.liveDanmakuRev;
    }
    if (this.liveDanmakus.length === 0 && next.length === 0) {
      this.liveDanmakus = next;
      return this.liveDanmakuRev;
    }
    this.liveDanmakus = next;
    this.liveDanmakuRev += 1;
    return this.liveDanmakuRev;
  }

  syncLiveSuperChats(next: LiveSuperChatMsg[]): number {
    if (this.liveSuperChats === next) {
      return this.liveScRev;
    }
    if (this.liveSuperChats.length === 0 && next.length === 0) {
      this.liveSuperChats = next;
      return this.liveScRev;
    }
    this.liveSuperChats = next;
    this.liveScRev += 1;
    return this.liveScRev;
  }

  /** 退出直播间时清空共享弹幕与 SC 数组引用，对称释放长会话常驻内存 */
  clear(): void {
    this.liveDanmakus = [];
    this.liveSuperChats = [];
  }
}
