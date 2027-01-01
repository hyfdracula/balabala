/**
 * 导航路由参数与核心通用领域模型定义。
 */
export interface CommentJumpTarget {
  oid: string;
  type: number;
  rootId: string;
  targetRpid: string;
  autoReply?: boolean;
  hintUserName?: string;
  hintContent?: string;
  hintUserMid?: number;
  hintUserAvatar?: string;
}

export type PlayerPlaylistKind = 'watch_later' | 'favorite' | 'collection' | 'offline' | 'custom';

export interface PlayerRouteParam {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  viewCount?: number;
  duration: number;
  geoId?: string;
  isLive?: boolean;
  roomId?: number;
  startMs?: number;
  startMsIsAutoResume?: boolean;
  pageIndex?: number;
  isBangumi?: boolean;
  seasonId?: number;
  epId?: number;
  bangumiFollowed?: boolean;
  playlist?: VideoCardItem[];
  playlistIndex?: number;
  playlistTitle?: string;
  playlistKind?: PlayerPlaylistKind;
  videoWidth?: number;
  videoHeight?: number;
  is360?: boolean;
  argueMsg?: string;
  argueLink?: string;
  isChargeOnly?: boolean;
  initialTab?: string;
  commentJump?: CommentJumpTarget;
  routeToken?: number;
  forcePlayerPage?: boolean;
  fromInAppPip?: boolean;
  fromBgListen?: boolean;
  bgListenWasPlaying?: boolean;
  forceVideoMode?: boolean;
  startLandscapeFullscreen?: boolean;
  fromStoryLandscapeFs?: boolean;
  fromStoryPage?: boolean;
  tname?: string;
  tid?: number;
  trackId?: string;
  localFilePath?: string;
  preferOffline?: boolean;
  offlineQualityLabel?: string;
  coverHostStackIndex?: number;
  coverHostMediaKey?: string;
}

export interface StoryRouteParam {
  initialItems?: VideoCardItem[];
  startIndex?: number;
  routeToken?: number;
  /** 从播放页切入 Story 时无缝接力续播的精确毫秒位置（>= 1000 生效） */
  initialResumeMs?: number;
  /** 是否由普通播放页进入（返回时将 Story 观看进度同步回播放页） */
  fromPlayerDetail?: boolean;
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
  initialTab?: string;
  initialCollectionId?: number;
  initialCollectionKind?: string;
  initialCollectionTitle?: string;
  preferLiveReplay?: boolean;
  playingBvid?: string;
  playingAid?: number;
}

export interface FavDetailRouteParam {
  mediaId: number;
  title: string;
  cover: string;
  mediaCount: number;
  intro?: string;
  attr?: number;
  readOnly?: boolean;
  collectionType?: number;
  upperMid?: number;
  upperName?: string;
}

export interface OfflineHubRouteParam {
  focusGroupKey?: string;
  focusBvid?: string;
}

export interface SearchRouteParam {
  initialKeyword?: string;
}

export interface RelationsRouteParam {
  mid: number;
  mode: string; // 'following' | 'follower'
  title: string;
}

export interface DynamicDetailRouteParam {
  item: DynamicFeedItem;
  focusComment?: boolean;
  commentJump?: CommentJumpTarget;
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
  replyCount?: number;
  favoriteCount?: number;
  duration: number;
  pubdate: number;
  tname: string;
  tags?: string[];
  badgeText: string;
  isLive: boolean;
  roomId: number;
  progressSec: number;
  width?: number;
  height?: number;
  isChargeOnly?: boolean;
  historyBusiness?: string;
  liveStatus?: number;
  isBangumi?: boolean;
  seasonId?: number;
  epId?: number;
  tid?: number;
  trackId?: string;
  is360?: boolean;
  argueMsg?: string;
  argueLink?: string;
  isAigc?: boolean;
  isFollowed?: boolean;
  localWatchedAtSec?: number;
  localFilePath?: string;
  preferOffline?: boolean;
  offlineQualityLabel?: string;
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
  officialVerify?: number;
  officialTitle?: string;
}

export interface FavFolderItem {
  id: number;
  fid: number;
  mid: number;
  title: string;
  mediaCount: number;
  cover: string;
  intro: string;
  attr?: number;
  favState?: number;
}

export interface DynamicUpItem {
  mid: number;
  uname: string;
  face: string;
  hasUpdate: boolean;
  isLive: boolean;
  roomId?: number;
  liveTitle?: string;
}

export interface DynamicLiveUpItem {
  mid: number;
  uname: string;
  face: string;
  roomId: number;
  title: string;
  cover: string;
}

export interface DynamicReserveInfo {
  rid: number;
  title: string;
  desc1: string;
  desc1Style: number;
  desc2: string;
  desc2Visible: boolean;
  desc3: string;
  desc3JumpUrl: string;
  reserveTotal: number;
  state: number;
  stype: number;
  upMid: number;
  jumpUrl: string;
  hasButton: boolean;
  btnType: number;
  btnStatus: number;
  btnCheckText: string;
  btnUncheckText: string;
  btnToast: string;
  btnDisable: boolean;
  btnJumpText: string;
  btnJumpUrl: string;
  dynId: string;
  fetchedAt: number;
  isLottery?: boolean;
}

export interface DynamicQaJumpInfo {
  url: string;
  title: string;
  subtitle?: string;
  mid?: number;
  qaId?: string;
}

export interface DynamicFeedItem {
  id: string;
  type: string;
  authorMid: number;
  authorName: string;
  authorFace: string;
  authorOfficialVerify?: number;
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
  videoDanmakuText?: string;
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
  isChargeOnly?: boolean;
  isLottery?: boolean;
  liveRoomId?: number;
  liveTitle?: string;
  liveCover?: string;
  liveArea?: string;
  liveStatus?: number;
  reserve?: DynamicReserveInfo;
  origReserve?: DynamicReserveInfo;
  origItem?: DynamicFeedItem;
  contentNotice?: string;
  contentNoticeLink?: string;
  isAigc?: boolean;
  jumpLinks?: CommentJumpLink[];
  upowerQa?: DynamicQaJumpInfo;
  pgcSeasonId?: number;
  pgcEpId?: number;
  pgcTitle?: string;
  pgcCover?: string;
  pgcBadge?: string;
  pgcJumpUrl?: string;
  isPgcAuthor?: boolean;
}

export interface CommentJumpLink {
  key: string;
  title: string;
  url: string;
  kind: string; // 'video' | 'bangumi' | 'course' | 'live' | 'space' | 'article' | 'opus' | 'dynamic' | 'lottery' | 'upower_qa' | 'upower' | 'music_detail' | 'shortlink' | 'web' | 'mention' | 'view_picture' | 'word_search'
  picUrls?: string[];
  picRid?: string;
  matchOccurrence?: number;
  searchKeyword?: string;
  matchOnce?: boolean;
  iconPosition?: number; // 0 = prefix, 1 = suffix (word_search default)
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
  images?: string[];
  jumpLinks?: CommentJumpLink[];
  isDisliked?: boolean;
  upLiked?: boolean;
  upReplied?: boolean;
  isCharged?: boolean;
  chargedDesc?: string;
  sign?: string;
  vipStatus?: number;
  officialVerify?: number;
  aiBotScore?: number;
  aiBotReason?: string;
  aiBotRuleHit?: boolean;
  rootRpid?: string;
  parentRpid?: string;
  dialogRpid?: string;
}

export interface VideoPagePart {
  cid: number;
  page: number;
  part: string;
  duration: number;
  firstFrame?: string;
}

export interface VideoSeasonEpisode {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  duration: number;
  viewCount?: number;
  epId?: number;
  badge?: string;
  isChargeOnly?: boolean;
}

export interface VideoViewPoint {
  fromSec: number;
  toSec: number;
  content: string;
  imgUrl: string;
}

/** 视频识别背景音乐（发现视频音乐）条目 */
export interface VideoBgmTrack {
  musicId: string;
  title: string;
  displayTitle: string;
  actor: string;
  coverUrl: string;
  jumpUrl: string;
}

export interface SubtitleTrackMeta {
  id: string;
  lan: string;
  lanDoc: string;
  url: string;
  /** B 站字幕轨道来源类型：0 = 人工 CC，1 = 官方 AI 生成 */
  subtitleType?: number;
  /** B 站 AI 字幕子类型：0 = 语音识别，1 = AI 翻译 */
  aiType?: number;
  /** B 站 AI 字幕状态：0 = 非 AI，1 = Exposure，2 = Assist */
  aiStatus?: number;
  /** 是否为 AI 生成字幕轨（官方 AI 字幕或本地 AI 语音转写） */
  isAi?: boolean;
}

export interface VideoShotInfo {
  pvData: string;
  imgXLen: number;
  imgYLen: number;
  imgXSize: number;
  imgYSize: number;
  images: string[];
  indexSec: number[];
}

export interface VideoHighEnergy {
  stepSec: number;
  events: number[];
  source?: string; // 'pbp' | 'gaussian'
  durationSec?: number;
}

export interface BangumiCardItem {
  seasonId: number;
  epId: number;
  title: string;
  cover: string;
  badge: string;
  indexShow: string;
  score: string;
  desc: string;
  seasonTypeName: string;
}

export interface RelationUserItem {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  isFollowed: boolean;
  isMutual?: boolean;
  officialVerify?: number;
  officialDesc?: string;
}

export interface SavedAccountEntry {
  mid: number;
  uname: string;
  face: string;
  cookieStr: string;
  updatedAt: number;
  appAccessKey?: string;
  appAccessKeyIssuer?: string;
  appRefreshToken?: string;
}

export interface LoginRouteParam {
  preferQrMode?: string;
}

export interface VideoStaffMember {
  mid: number;
  title: string;
  name: string;
  face: string;
  follower: number;
  officialType?: number;
  vipStatus?: number;
  vipType?: number;
  nicknameColor?: string;
  labelStyle?: number;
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
  tid?: number;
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
  width?: number;
  height?: number;
  rotate?: number;
  seasonId?: number;
  seasonTitle?: string;
  seasonEpisodes?: VideoSeasonEpisode[];
  seasonFavCount?: number;
  tags?: string[];
  isBangumi?: boolean;
  epId?: number;
  bangumiFollowed?: boolean;
  redirectUrl?: string;
  staffMids?: number[];
  staff?: VideoStaffMember[];
  is360?: boolean;
  argueMsg?: string;
  argueLink?: string;
  isAigc?: boolean;
  isChargeOnly?: boolean;
  isChargePreview?: boolean;
  isChargeQa?: boolean;
  copyright?: number;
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
  formatCodecs?: Record<number, string[]>;
}

export interface DanmakuItem {
  id: string;
  progressMs: number;
  mode: number;
  fontSize: number;
  colorHex: string;
  content: string;
  weight: number;
  senderHash?: string;
  senderName?: string;
  replyUname?: string;
  isSelf?: boolean;
  likeCount?: number;
  isLiked?: boolean;
  dmType?: number;
  stickerUrl?: string;
  stickerUnique?: string;
  stickerWidth?: number;
  stickerHeight?: number;
  inlineEmoteUrls?: Record<string, string>;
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
  source?: string; // 'official' | 'custom'
}

export interface AiOutlinePoint {
  content: string;
  timestamp?: number;
}

export interface AiOutlinePart {
  title: string;
  timestamp: number;
  points: string[];
  pointItems?: AiOutlinePoint[];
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
  folderId?: string;
  subtitleCuesJson?: string;
  partTitle?: string;
  partIndex?: number;
  groupKey?: string;
  groupTitle?: string;
  epId?: number;
  savedToGallery?: boolean;
  gallerySavedAt?: number;
}

export interface OfflineCacheFolder {
  id: string;
  name: string;
  createdAt: number;
}

export interface AiChatMessage {
  id: string;
  role: string; // 'user' | 'assistant'
  content: string;
  reasoning?: string;
  reasoningFallback?: boolean;
  extractedFromReasoning?: boolean;
  createdAt: number;
}

export interface MessageFeedItem {
  id: string;
  rawId?: string;
  kind: string;
  userName: string;
  userAvatar: string;
  userMid: number;
  summary: string;
  targetTitle: string;
  targetCover: string;
  bvid: string;
  timeSec: number;
  itemType?: string;
  businessId?: number;
  business?: string;
  subjectId?: string;
  rootId?: string;
  sourceId?: string;
  targetId?: string;
  itemId?: string;
  quotedContent?: string;
  uri?: string;
  nativeUri?: string;
  likeCounts?: number;
  isUnread?: boolean;
}

export interface MessageUnreadCounts {
  whisper: number;
  reply: number;
  at: number;
  like: number;
  sysMsg: number;
  total: number;
}

export interface MessageFeedPageResult {
  items: MessageFeedItem[];
  lastViewAt: number;
  latestCount: number;
}

export interface SearchUpItem {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  fans: number;
  videos: number;
  officialVerify?: number;
  officialDesc?: string;
  officialVerifyType?: number;
  officialVerifyDesc?: string;
  isLive?: boolean;
  roomId?: number;
  level?: number;
  isUpuser?: boolean;
}

export interface SearchArticleItem {
  id: string;
  isOpus?: boolean;
  title: string;
  summary: string;
  cover: string;
  categoryId: number;
  categoryName: string;
  authorMid: number;
  authorName: string;
  viewCount: number;
  likeCount: number;
  replyCount: number;
  pubTime: number;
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

export interface InAppPipPayload {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  duration: number;
  startMs: number;
  quality: number;
  isLive?: boolean;
  roomId?: number;
  isBangumi?: boolean;
  seasonId?: number;
  epId?: number;
  videoWidth?: number;
  videoHeight?: number;
  is360?: boolean;
  pages?: VideoPagePart[];
  seasonEpisodes?: VideoSeasonEpisode[];
  seasonTitle?: string;
  playlist?: VideoCardItem[];
  playlistIndex?: number;
  playlistTitle?: string;
  playlistKind?: PlayerPlaylistKind;
  related?: VideoCardItem[];
  history?: VideoCardItem[];
  playLoopMode?: string;
  localFilePath?: string;
  preferOffline?: boolean;
  offlineQualityLabel?: string;
  coverHostStackIndex?: number;
  coverHostMediaKey?: string;
}

export interface EmoteItem {
  text: string;
  url: string;
  pkgName: string;
}

export interface EmotePackage {
  id: number;
  name: string;
  url: string;
  emotes: EmoteItem[];
}

export interface LiveDanmakuEmote {
  url: string;
  emoticonUnique: string;
  emoji: string;
  width: number;
  height: number;
  isDynamic: boolean;
  inPlayerArea: number;
  bulgeDisplay: number;
}

export interface LiveEmoteItem {
  emoticonId: number;
  emoticonUnique: string;
  emoji: string;
  descript: string;
  url: string;
  width: number;
  height: number;
  perm: number;
  isDynamic: boolean;
  inPlayerArea: number;
  bulgeDisplay: number;
  unlockShowText: string;
  pkgId: number;
  pkgType: number;
  pkgName: string;
}

export interface LiveEmotePackage {
  pkgId: number;
  pkgName: string;
  pkgDescript: string;
  pkgType: number;
  pkgPerm: number;
  currentCover: string;
  unlockShowText: string;
  emoticons: LiveEmoteItem[];
}

export interface LiveReplyTarget {
  mid: number;
  uname: string;
  dmid: string;
  face?: string;
  isAnchor?: boolean;
  isSuperChat?: boolean;
}

export interface LiveDanmakuMsg {
  id: string;
  uname: string;
  uid: number;
  face?: string;
  content: string;
  colorHex: string;
  medalName: string;
  medalLevel: number;
  timeSec: number;
  mode?: number;
  fontSize?: number;
  isSelf?: boolean;
  dmType?: number;
  sticker?: LiveDanmakuEmote;
  inlineEmotes?: Record<string, LiveDanmakuEmote>;
  dmid?: string;
  replyMid?: number;
  replyUname?: string;
  replyUnameColor?: string;
  showReply?: boolean;
}

export interface LiveSuperChatMsg {
  id: string;
  uname: string;
  uid: number;
  face: string;
  price: number;
  message: string;
  bgColor: string;
  timeSec: number;
  expiresAtMs?: number;
}

export interface LiveQualityOption {
  qn: number;
  desc: string;
}

export interface LiveStreamCandidate {
  url: string;
  protocol: string;
  format: string;
  codec: string;
  qn: number;
  host: string;
}

export interface LivePlayInfo {
  roomId: number;
  liveStatus: number;
  currentQn: number;
  qualities: LiveQualityOption[];
  candidates: LiveStreamCandidate[];
  errorMsg: string;
  ownerMid?: number;
}

export interface FansMedalItem {
  medalId: number;
  medalName: string;
  level: number;
  targetName: string;
  targetUid: number;
  isWearing: boolean;
  colorHex: string;
}

export interface WhisperSessionItem {
  talkerId: number;
  sessionType?: number;
  uname: string;
  face: string;
  lastMsg: string;
  lastTimeSec: number;
  unreadCount: number;
  topTs?: number;
  maxSeqno?: string;
  systemMsgType?: number;
  isSystemAccount?: boolean;
}

export interface WhisperSubCardItem {
  aid: number;
  bvid: string;
  title: string;
  cover: string;
  url: string;
  pubDate: string;
  statPrimary: string;
  statSecondary: string;
}

export interface WhisperCardPayload {
  kind: string; // 'video_push' | 'video_list' | 'share' | 'image' | 'notice' | 'article' | 'live' | 'tip'
  badge: string;
  title: string;
  subtitle: string;
  cover: string;
  rawImageUrl?: string;
  bvid: string;
  aid: number;
  epId?: number;
  seasonId?: number;
  roomId?: number;
  articleId?: string;
  dynamicId?: string;
  url: string;
  author: string;
  authorMid?: number;
  durationSec?: number;
  viewCount?: number;
  danmakuCount?: number;
  imageWidth?: number;
  imageHeight?: number;
  source?: number;
  invalid?: boolean;
  isSystemTip?: boolean;
  subCards?: WhisperSubCardItem[];
}

export interface WhisperMessageItem {
  msgKey: string;
  senderUid: number;
  receiverId: number;
  content: string;
  timestamp: number;
  msgType: number;
  recalled: boolean;
  card?: WhisperCardPayload;
}

export interface WhisperChatRouteParam {
  talkerId: number;
  uname: string;
  face: string;
  sessionType?: number;
  maxSeqno?: string;
}

export interface ArticleDetailRouteParam {
  id: string;
  isOpus?: boolean;
  title?: string;
  cover?: string;
  authorName?: string;
  authorMid?: number;
  commentJump?: CommentJumpTarget;
}

export interface WebRouteParam {
  url: string;
  title?: string;
  upMid?: number;
  qaId?: string;
}

export interface FollowGroupItem {
  tagId: number;
  name: string;
  count: number;
}

export interface UploadedDynPic {
  imgSrc: string;
  imgWidth: number;
  imgHeight: number;
  imgSize: number;
  localUri: string;
}

/** 独立「听」模块单曲 / 音频条目模型（兼容普通 B 站稿件纯音频、分 P、合集、电台直播与本地离线缓存） */
export interface AudioTrackItem {
  key: string;
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  artist: string;
  artistMid: number;
  artistFace: string;
  cover: string;
  durationSec: number;
  partLabel?: string;
  isLive?: boolean;
  roomId?: number;
  isBangumi?: boolean;
  seasonId?: number;
  epId?: number;
  localFilePath?: string;
  sourceTag?: string;
}

/** 「听」模块本地自建歌单模型 */
export interface LocalAudioPlaylist {
  id: string;
  name: string;
  cover: string;
  createdAt: number;
  updatedAt: number;
  tracks: AudioTrackItem[];
}

/** 「听」模块 UP 主来源排序方式 */
export type ListenUpSourceSortOrder = 'pubdate' | 'click';

/** 「听」模块 UP 主听视频来源条目模型 */
export interface ListenUpSourceItem {
  mid: number;
  name: string;
  face: string;
  sign: string;
  fans: number;
  addedAt: number;
  lastPlayedAt: number;
  totalVideos: number;
  sortOrder: ListenUpSourceSortOrder;
}

/** 单个 UP 主在多来源混播中的分页游标 */
export interface AudioUpSourceCursor {
  mid: number;
  name: string;
  face: string;
  nextPage: number;
  lastAid: number;
  hasMore: boolean;
  totalCount: number;
}

/** 音频队列关联的 UP 主来源自动续播分页元数据（支持单 UP 与多 UP 混播跨页续播及冷启恢复） */
export interface AudioUpSourceContinuation {
  kind: 'up_single' | 'up_multi';
  mid: number;
  upName: string;
  upFace: string;
  order: ListenUpSourceSortOrder;
  nextPage: number;
  lastAid: number;
  hasMore: boolean;
  totalCount: number;
  multiCursors?: AudioUpSourceCursor[];
}

/** 音频队列持久化快照（冷启动恢复上次听单上下文） */
export interface AudioQueueSnapshot {
  queue: AudioTrackItem[];
  index: number;
  positionMs: number;
  loopMode: string;
  speed: number;
  videoReturnMode?: boolean;
  durationMs?: number;
  upSourceContinuation?: AudioUpSourceContinuation;
}
