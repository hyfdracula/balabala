/**
 * 导航路由参数与核心通用领域模型定义。
 */
export interface PlayerRouteParam {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  duration: number;
  geoId?: string;
  isLive?: boolean;
  roomId?: number;
  startMs?: number;
}

export interface StoryRouteParam {
  initialItems?: VideoCardItem[];
  startIndex?: number;
}

export interface ActiveContinuePayload {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  duration: number;
  progressMs: number;
}

export interface UpSpaceRouteParam {
  mid: number;
  name: string;
  face: string;
}

export interface FavDetailRouteParam {
  mediaId: number;
  title: string;
  cover: string;
  mediaCount: number;
}

export interface SearchRouteParam {
  initialKeyword?: string;
}

export interface VideoCardItem {
  id: string;
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  viewCount: number;
  danmakuCount: number;
  likeCount: number;
  duration: number;
  pubdate: number;
  tname: string;
  badgeText: string;
  isLive: boolean;
  roomId: number;
  progressSec: number;
}

export interface AccountProfile {
  isLogin: boolean;
  mid: number;
  uname: string;
  face: string;
  level: number;
  currentExp: number;
  nextExp: number;
  coins: number;
  vipStatus: number;
  vipLabel: string;
  following: number;
  follower: number;
  dynamicCount: number;
}

export interface FavFolderItem {
  id: number;
  fid: number;
  mid: number;
  title: string;
  mediaCount: number;
  cover: string;
  intro: string;
}

export interface DynamicUpItem {
  mid: number;
  uname: string;
  face: string;
  hasUpdate: boolean;
  isLive: boolean;
}

export interface DynamicFeedItem {
  id: string;
  type: string;
  authorMid: number;
  authorName: string;
  authorFace: string;
  pubTime: string;
  pubAction: string;
  text: string;
  images: string[];
  videoBvid: string;
  videoAid: number;
  videoTitle: string;
  videoCover: string;
  videoDurationText: string;
  videoPlayText: string;
  likeCount: number;
  commentCount: number;
  forwardCount: number;
  isLiked: boolean;
  commentOid: string;
  commentType: number;
  origAuthorName: string;
  origText: string;
  origVideoBvid: string;
  origVideoTitle: string;
  origVideoCover: string;
  isGoods?: boolean;
}

export interface CommentItem {
  rpid: string;
  oid: string;
  type: number;
  mid: number;
  uname: string;
  avatar: string;
  level: number;
  content: string;
  likeCount: number;
  replyCount: number;
  isLiked: boolean;
  ctime: number;
  location: string;
  isTop: boolean;
  isUpOwner: boolean;
  subReplies: CommentItem[];
  isGoods?: boolean;
}

export interface VideoPagePart {
  cid: number;
  page: number;
  part: string;
  duration: number;
}

export interface VideoDetailModel {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  desc: string;
  cover: string;
  duration: number;
  pubdate: number;
  tname: string;
  ownerMid: number;
  ownerName: string;
  ownerFace: string;
  viewCount: number;
  danmakuCount: number;
  replyCount: number;
  favoriteCount: number;
  coinCount: number;
  shareCount: number;
  likeCount: number;
  pages: VideoPagePart[];
}

export interface VideoStreamTrack {
  id: number;
  label: string;
  baseUrl: string;
  backupUrls: string[];
  bandwidth: number;
  mimeType: string;
  codecs: string;
  width: number;
  height: number;
  frameRate: string;
  initRange: string;
  indexRange: string;
}

export interface PlayStreamBundle {
  quality: number;
  acceptQuality: number[];
  acceptDescription: string[];
  durationMs: number;
  dashVideos: VideoStreamTrack[];
  dashAudios: VideoStreamTrack[];
  durlFallbackUrl: string;
}

export interface DanmakuItem {
  id: string;
  progressMs: number;
  mode: number;
  fontSize: number;
  colorHex: string;
  content: string;
  weight: number;
}

export interface SponsorSegment {
  uuid: string;
  startSec: number;
  endSec: number;
  category: string;
  label: string;
  color: string;
  skipped: boolean;
}

export interface AiSummaryItem {
  bvid: string;
  title: string;
  cover: string;
  summary: string;
  outline: AiOutlinePart[];
  updatedAt: number;
}

export interface AiOutlinePart {
  title: string;
  timestamp: number;
  points: string[];
}

export interface VideoNoteItem {
  id: string;
  bvid: string;
  title: string;
  cover: string;
  timestampSec: number;
  content: string;
  updatedAt: number;
}

export interface OfflineCacheItem {
  bvid: string;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  qualityLabel: string;
  filePath: string;
  sizeBytes: number;
  durationSec: number;
  createdAt: number;
}

export interface MessageFeedItem {
  id: string;
  kind: string;
  userName: string;
  userAvatar: string;
  userMid: number;
  summary: string;
  targetTitle: string;
  targetCover: string;
  bvid: string;
  timeSec: number;
}

export interface SearchUpItem {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  fans: number;
  videos: number;
}

export interface SponsorServerStatus {
  ok: boolean;
  hostname: string;
  role: string;
  rttMs: number;
  processTimeMs: number;
  redisTimeMs: number;
  dbAvgReadMs: number;
  connections: number;
  loadAvg: string;
  uptimeHours: number;
  checkedAt: number;
  errorMsg: string;
}

export interface SubtitleCue {
  fromSec: number;
  toSec: number;
  content: string;
}
