import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import {
  AccountProfile,
  AiChatMessage,
  AiSummaryItem,
  AudioQueueSnapshot,
  AudioTrackItem,
  LocalAudioPlaylist,
  OfflineCacheFolder,
  OfflineCacheItem,
  SavedAccountEntry,
  VideoCardItem,
  VideoNoteItem
} from '../../common/Types';
import {
  DisplayScale,
  FONT_SCALE_DEFAULT,
  UI_SCALE_DEFAULT,
  normalizeFontScale,
  normalizeUiScale
} from '../../common/DisplayScale';
import {
  DEFAULT_DOCK_BOTTOM_SLOTS,
  DEFAULT_DOCK_CAPSULE_ITEMS,
  DEFAULT_DOCK_SLOT_ORDER,
  DEFAULT_DOCK_TOP_ITEMS,
  DOCK_ALIGN_DEFAULT,
  DOCK_CUSTOM_VERSION_CURRENT,
  DOCK_LABEL_MODE_DEFAULT,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_STORY_POS_DEFAULT,
  DockCustomSnapshot,
  NormalizedDockLayout,
  isDockItemPlacedAnywhere,
  migrateLegacyDockToV2,
  normalizeDockBarAlign,
  normalizeDockCapsuleItems,
  normalizeDockLabelMode,
  normalizeDockLayoutV2,
  normalizeDockSearchPos,
  normalizeDockSlotOrder,
  normalizeDockStoryPos
} from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import {
  DOCK_GLASS_STRENGTH_DEFAULT,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  isValidTopBarMaskStyle,
  normalizeDockGlassStrength,
  normalizeTopBarMaskStyle
} from '../../common/Mat';
import { MOTION_CLASSIC, MOTION_VIVID, Motion } from '../../common/Motion';
import { THEME_AUTO } from '../../common/Theme';
import {
  DEFAULT_SPONSOR_SERVER,
  SponsorBlockApi,
  defaultSponsorActions,
  generateSponsorUserId,
  isValidSponsorUserId,
  migrateLegacySponsorServer,
  normalizeSponsorServer
} from '../api/SponsorBlockApi';

export { TopBarMaskStyle, TOP_BAR_MASK_DEFAULT, normalizeTopBarMaskStyle } from '../../common/Mat';

const STORE_NAME: string = 'balabala_cfg';
const AUTH_STORE_NAME: string = 'balabala_auth';
const AUTH_BACKUP_FILE: string = 'bili_auth_v1.json';
const SETTINGS_JSON_KEY: string = 'app_settings_v2';

export const DEFAULT_SIMPLE_SETTINGS_ITEMS: string[] = [
  'appearance',
  'app_icon',
  'play_settings',
  'danmaku',
  'incognito',
  'open_bili_links',
  'wifi_download',
  'exit_confirm',
  'clear_cache',
  'about',
  'feedback',
  'qq_group'
];

export const ALL_SIMPLE_SETTINGS_ITEMS: string[] = [
  'appearance', 'advanced_visual', 'app_icon',
  'play_settings', 'danmaku', 'gesture', 'sponsor',
  'home_feed', 'dyn_comment', 'search_prefs',
  'ai_summary', 'ai_content_label',
  'home_filter', 'dafeiyu', 'blacklist',
  'webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wifi_download',
  'cache_quality', 'quick_fav', 'exit_confirm', 'clear_cache',
  'about', 'feedback', 'qq_group'
];

const LEGACY_SIMPLE_HOME_IDS: string[] = [
  'rcmd_source', 'rcmd_reason', 'guest_rcmd', 'rcmd_search_hist',
  'enter_auto_refresh', 'keep_old_rcmd', 'tap_tab_refresh',
  'immersive_cover', 'immersive_autoplay', 'story_entry', 'swap_search_story', 'listen_entry'
];

const LEGACY_SIMPLE_SEARCH_IDS: string[] = [
  'hide_search_discover', 'hide_search_hot', 'search_direct', 'record_search_hist', 'show_search_suggest'
];

const LEGACY_SIMPLE_MINE_PREF_IDS: string[] = [
  'mine_wl_preview', 'hide_message_entry', 'show_vip_badge'
];

function normalizeSimpleSettingId(rawId: string): string {
  if (rawId === 'search_result_immersive') {
    return 'advanced_visual';
  }
  if (rawId === 'asr_model') {
    return 'ai_summary';
  }
  if (LEGACY_SIMPLE_HOME_IDS.indexOf(rawId) >= 0) {
    return 'home_feed';
  }
  if (LEGACY_SIMPLE_SEARCH_IDS.indexOf(rawId) >= 0) {
    return 'search_prefs';
  }
  if (LEGACY_SIMPLE_MINE_PREF_IDS.indexOf(rawId) >= 0) {
    return 'mine_modules';
  }
  return rawId;
}

export const DEFAULT_SIMPLE_MINE_ITEMS: string[] = [
  'mine_profile',
  'mine_message',
  'mine_history',
  'mine_offline',
  'mine_ai',
  'mine_notes',
  'mine_watch_later',
  'mine_favorites'
];

export const ALL_SIMPLE_MINE_ITEMS: string[] = [
  'mine_profile',
  'mine_message',
  'mine_history',
  'mine_offline',
  'mine_ai',
  'mine_notes',
  'mine_watch_later',
  'mine_favorites'
];

export const DEFAULT_MINE_MODULES: string[] = [
  'watch_later',
  'favorites'
];

export const ALL_MINE_MODULES: string[] = [
  'watch_later',
  'favorites',
  'history',
  'bangumi',
  'offline',
  'ai_summary',
  'notes'
];

interface AuthBackupPayload {
  cookies: Record<string, string>;
  explicitLogout: boolean;
  savedAccounts?: SavedAccountEntry[];
  cachedProfile?: AccountProfile;
  refreshToken?: string;
}

export interface BlockedUpEntry {
  mid: number;
  name: string;
}

export type RecentFeedScope = 'story' | 'rcmd';

interface RecentSeenEntry {
  k: string;
  t: number;
}

interface RecentSeenPayload {
  id: string;
  story: RecentSeenEntry[];
  rcmd: RecentSeenEntry[];
}

const RECENT_FEED_SEEN_KEY: string = 'recent_feed_seen_v1';
const MAX_RECENT_SEEN_STORY: number = 400;
const MAX_RECENT_SEEN_RCMD: number = 400;
const RECENT_SEEN_STORY_TTL_SEC: number = 24 * 60 * 60;
const RECENT_SEEN_RCMD_TTL_SEC: number = 12 * 60 * 60;

export interface HomeFilterProfile {
  id: string;
  name: string;
  strictMode: boolean;
  presetTier: string;
  minViews: number;
  minLikeRatePct: number;
  minDurationSec: number;
  maxDurationSec: number;
  maxPubAgeDays: number;
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedZones: string[];
  onlyZones: string[];
}

export interface HomeFilterConfig {
  enabled: boolean;
  strictMode: boolean;
  presetTier: string; // 'off' | 'light' | 'sift' | 'strict' | 'custom'
  minViews: number;
  minLikeRatePct: number;
  minDurationSec: number;
  maxDurationSec: number;
  maxPubAgeDays: number;
  blockedUps: BlockedUpEntry[];
  whitelistUps: BlockedUpEntry[]; // PiliNara 共享 UP 白名单（免受关键词与质量阈值过滤）
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedZones: string[];
  onlyZones: string[];
  applyToHot: boolean;
  applyToRank: boolean;
  applyToRelated: boolean;
  applyToSearch: boolean;
  blockChargeOnly: boolean;
  exemptFollowedUps: boolean;
  activeProfileId: string;
  savedProfiles: HomeFilterProfile[];
}

export function defaultHomeFilterConfig(): HomeFilterConfig {
  return {
    enabled: false,
    strictMode: false,
    presetTier: 'off',
    minViews: 0,
    minLikeRatePct: 0,
    minDurationSec: 0,
    maxDurationSec: 0,
    maxPubAgeDays: 0,
    blockedUps: [],
    whitelistUps: [],
    onlyUps: [],
    blockedKeywords: [],
    onlyKeywords: [],
    blockedZones: [],
    onlyZones: [],
    applyToHot: true,
    applyToRank: true,
    applyToRelated: true,
    applyToSearch: false,
    blockChargeOnly: false,
    exemptFollowedUps: false,
    activeProfileId: '',
    savedProfiles: []
  };
}

export interface AppSettings extends DockCustomSnapshot {
  // 外观
  themeMode: string; // 'auto' | 'light' | 'dark'
  pureBlackDark: boolean; // AMOLED 纯黑深色模式（对齐 PiliNara）
  accentId: string;
  fontScale: number; // 0 跟随系统 | 0.80~1.50 独立字体缩放倍率
  uiScale: number; // 0 跟随系统 | 0.75~1.25 界面显示缩放倍率
  hdsOn: boolean;
  materialQuality: string; // 'exquisite' | 'soft' | 'smooth'
  dockGlassStrength: number; // 0~100 全局沉浸光感强度（兼容沿用 dockGlassStrength 键名；默认 80，≥60 开启随底色自动变深反色，<60 切换固定高对比磨砂）
  motionMode: string; // 'vivid' | 'classic'
  longTakeTransitionOn: boolean; // 一镜到底共享元素转场（视频卡片进播放页 / 搜索键弹出搜索页 / 图片全屏查看，关闭则保留原默认转场）
  itemEnterAnim: string; // 'scale' | 'glow' | 'float' | 'off'
  homeLayout: string; // 'list' | 'grid2' | 'grid3' | 'large'
  homeColumns: number; // 1 | 2 | 3
  topBarWidth: string; // 'fill' | 'standard' | 'compact' | 'mini'
  topBarAutoHide: boolean; // 首页与动态顶部悬浮栏上滑自动隐藏
  dockWidth: string; // 'auto' | 'standard' | 'compact' | 'mini'
  dockLayout: string; // 'center' | 'split'
  dockAutoHide: boolean;
  dockCustomOn: boolean; // 导航栏自定义总开关（默认关闭，保持原有布局与交互）
  dockSearchPos: string; // 'dock_orb' | 'top_bar' | 'both' | 'dock_tab' | 'hidden'
  dockStoryPos: string; // 'hidden' | 'dock_orb' | 'dock_tab'
  dockBarAlign: string; // 'center' | 'right' | 'left' | 'split'
  dockCapsuleItems: string[]; // 主导航胶囊内按键显隐与从左到右顺序
  dockSlotOrder: string[]; // 旧版底栏浮岛（capsule / story / search）顺序（向后兼容派生）
  dockCustomSmartGrip: boolean; // 自定义导航栏启用时是否随智感握姿左右镜像
  dockCustomVersion: number; // 0=旧版，2=高自由度自由槽位编排模型
  dockBottomSlots: string[]; // 底栏自由槽位序列（capsule / orb:<id> / spacer:<n>）
  dockTopItems: string[]; // 顶栏自定义扩展槽位序列（最多 3 项）
  dockLabelMode: string; // 主胶囊按键显示模式：'icon_text' | 'icon_only'
  defaultStartTab: number; // 0 首页 | 1 动态 | 2 我的（对齐 PiliNara）
  defaultHomeTab: string; // 'rcmd' | 'hot' | 'bangumi' | 'rank' | 'live'
  upSpaceDefaultTab: string; // 'videos' | 'dynamics'
  backExitDirect: boolean; // 主页任意 tab 按返回直接退出（关闭则先回首页）
  homeSwipeMode: string; // 'off' | 'normal' | 'anti' | 'strong'（首页横滑防误触阈值）
  keepOldRcmdOnRefresh: boolean; // 下拉刷新保留上次首页推荐
  tapCurrentTabRefresh: boolean; // 重复点击当前底栏回顶并刷新
  darkCoverDim: boolean; // 深色模式封面压暗护眼
  topBarMaskStyle: TopBarMaskStyle; // 顶部栏遮罩样式（none / gradient / dense_fog / compact_glass / feathered / sticky_frosted）
  topBarGlassMask: boolean; // 兼容派生字段：topBarMaskStyle !== 'none'
  topBarGlassMaskMigratedV2: boolean; // 一次性确保旧版本遗留值回落为默认关闭
  upSpaceImmersive: boolean; // 用户主页与账号主页光感效果，强度与全局统一（默认关闭，开启增加渲染功耗）
  playerPanelImmersive: boolean; // 播放页信息区按钮与右下发布键沉浸光感实时反射（可选，默认关闭，开启增加额外功耗）
  playerControlsImmersive: boolean; // 播放界面控制按钮（播放页 & Story 竖屏连刷）沉浸光感（默认关闭即原始黑色模糊，开启增加额外功耗）
  haptics: boolean;
  likeHaptics: boolean;
  tripleHoldHaptics: boolean;
  appIcon: string; // '' (默认) | 'dark_bala' | 'tv_pink' | 'ico_<style>_<bg>'

  // 播放行为与窗口接续
  bgPlay: boolean;
  autoResumeOnForeground: boolean; // 未开后台播放时，切后台自动暂停，切回前台自动续播
  autoPlayOnEnter: boolean;
  autoPlayWifiOnly: boolean; // 仅 Wi-Fi 自动播放（对齐 PiliNara）
  storyAutoVertical: boolean;
  cellularWarn: boolean;
  dataSaverReadMode: boolean;
  defaultVideoTab: string; // 'intro' | 'comments' | 'related' | 'ai'
  infoPanelTabs: string[]; // subset & order of ['comments', 'related', 'ai']
  autoRotatePlayer: boolean;
  autoRotatePlayerMigratedV2: boolean; // 一次性将历史未生效的默认 false 迁移为默认开启横屏自动全屏
  autoRotateIgnoreSysLock: boolean; // 忽略系统旋转锁定，通过重力感应随横竖屏自动进退全屏
  autoRotateLargeScreenFullscreen: boolean; // 平板/折叠屏展开态也支持横置旋转自动全屏（关闭保留现有左右分栏效果）
  playerBottomDualColumn: boolean; // 折叠屏/大屏展开态视频下方启用双栏排版：左简介与推荐、右评论区（默认关闭）
  autoRotateReturnComments: boolean; // 旋转竖置退出全屏时自动切换至评论区（关闭保留原详情页签）
  autoSystemPipOnBackground: boolean; // 视频播放时退至后台自动触发系统画中画浮窗
  autoFullscreenOnEnter: boolean; // 进入视频页自动全屏
  fullscreenOrientation: string; // 'auto' | 'landscape' | 'portrait'
  exitFullscreenOnComplete: boolean;
  defaultExpandDesc: boolean; // 默认展开视频简介
  showRelatedVideos: boolean; // 视频页显示相关推荐
  showFullscreenLockBtn: boolean; // 全屏显示锁屏按钮
  fullscreenClockMode: string; // 'off' | 'controls_only' | 'always'（全屏状态信息显示时机，默认关闭保持现有界面）
  fullscreenClockShowTime: boolean; // 全屏状态信息：显示系统时间（默认 true）
  fullscreenClockShowBattery: boolean; // 全屏状态信息：显示电池电量（默认 false）
  fullscreenClockShowNetwork: boolean; // 全屏状态信息：显示网络状态（默认 false）
  showOnlineWatching: boolean; // 显示同时在看人数
  extendControlsDuration: boolean; // 延长播放控件显示时间（12s）
  defaultPlaybackSpeed: number; // 0.5 | 0.75 | 1.0 | 1.25 | 1.5 | 2.0
  doubleTapSeekSec: number; // 5 | 10 | 15 | 30
  inAppPipEnabled: boolean; // 启用应用内悬浮小窗入口
  lockAspectRatio: boolean;
  savedAspectRatio: string; // 兼容旧字段（同步横屏视频默认画面比例）
  landscapeAspectRatio: string; // 横屏视频默认画面比例：'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  portraitAspectRatio: string; // 竖屏视频默认画面比例：'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  autoPlayNext: boolean;
  autoPip: boolean;
  reduceMotion: boolean;
  appContinueOn: boolean;

  // 画质、音质、引擎与线路
  defaultQuality: number; // 兼容旧字段（同步 wifiQuality）
  wifiQuality: number; // 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64 | 32
  fullscreenQuality: number; // 0 跟随默认 | 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64（竖屏/全屏独立默认画质）
  hdrPlayEnabled: boolean; // HDR 高动态范围播放（广色域 + 峰值提亮 + Wi-Fi 优先 HDR 真彩）
  cellularQuality: number; // 127 | 126 | 125 | 120 | 116 | 112 | 80 | 64 | 32 | 16
  storyQuality: number; // 0 跟随默认 | 120 | 116 | 112 | 80 | 64 | 32 | 16
  storyQualityMigratedV2: boolean; // 一次性将历史默认 480P(32) 迁移至跟随全局清晰度(0)
  wifiAudioQuality: number; // 30280 (最高/192K) | 30232 (132K) | 30216 (64K)
  cellularAudioQuality: number; // 30280 | 30232 | 30216
  liveQuality: number; // 10000 原画 | 400 蓝光 | 250 超清 | 150 高清 | 80 流畅
  preferVideoCodec: string; // 'auto' | 'avc' | 'hevc' | 'av1'
  videoCodecAutoMigratedV2: boolean; // 一次性将历史默认 'avc' 迁移至智能 'auto'（4K/HDR 优先 HEVC，1080P 及以下优先 AVC）
  bufferDurationSec: number; // 3 | 5 | 8 | 15
  smartFastStart: boolean; // 低清秒开→无缝自动升清（DASH 多码率自适应起播）
  guest1080p: boolean;
  autoDowngradeStutter: boolean;
  smoothPriority: string; // 'auto' | 'on' | 'off'
  playerEngine: string; // 'auto' | 'dash_mpd' | 'direct_mp4'
  cdnNode: string; // 'auto' | 'mcdn' | 'ali' | 'tx' | 'hw' | 'bd' | 'custom'
  customCdnHost: string; // 自定义 CDN 域名（PiliNara cdn_node_store）
  audioIgnoreCdn: boolean;
  biliDirectTraffic: boolean;
  btrEnabled: boolean; // BTR 多线程多节点并发分片加速（参考 Bilibili-Thread-Ripper）
  btrThreads: number; // 0 自动 | 2 | 4 | 6 | 8
  btrChunkSizeKb: number; // 512 | 1024 | 2048
  btrMultiCdn: boolean; // 并发分片跨多健康 CDN 节点轮转调度
  speedResetPerVideo: boolean; // 切视频重置为 1.0x
  fullscreenRightLock: boolean; // 全屏右侧也显示锁屏钮
  longPressSlideUpLock: boolean; // 长按倍速上滑锁定（PiliNara speed_lock_arrows）
  speedLockPillAutoHide: boolean; // 锁定倍速后顶部「锁定 x · 恢复」按钮 1 秒内自动隐藏（默认关闭保持常驻）
  speedLockUnlockMode: string; // 'long_press' | 'slide_up' | 'slide_down'（锁定倍速后的取消手势，默认保持原长按取消）
  sponsorSeekAutoSkip: boolean; // 手动拖动落入空降片段时自动跳过

  // 手势操控
  gesturePreset: string; // 'bili' | 'piliplus' | 'pilinara' | 'bilipai' | 'biliyou' | 'youtube' | 'onehand' | 'speed3x' | 'minimal' | 'custom'
  doubleTapAction: string; // 'play_pause' | 'seek_10' | 'none'
  doubleTapSilentPause: boolean; // 双击暂停/续播时不呼出控制栏、侧边按钮与中央暂停键
  doubleTapStackSeek: boolean; // 连续双击累加快进/快退（-10s -> -20s -> -30s）
  slideSeekOn: boolean;
  slideSeekRange: string; // 'full' | '60' | '90' | '180'
  slideSeekCancelUp: boolean; // 横滑调节进度时上滑取消跳转
  verticalGestureMode: string; // 'left_bright_right_vol' | 'left_vol_right_bright' | 'off'
  leftSlideBrightness: boolean;
  rightSlideVolume: boolean;
  centerSwipeFullscreen: string; // 'up_enter' | 'down_enter_up_exit' | 'down_enter' | 'off'
  swipeFullscreenOnRelease: boolean; // PiliNara 松手触发全屏切换（拉回取消）
  centerPlayBtn: boolean;
  hiddenBottomProgress: boolean;
  hidePlayerProgressBar: boolean; // 隐藏播放进度条（含底部常驻细进度线与控制栏进度条，仍支持横滑调进度）
  portraitFsProgressPos: string; // 'bottom' | 'safe'（竖屏全屏隐藏控条时细进度线位置：贴紧最底边 / 避让底部安全区）
  playerControlBarStyle: string; // 'clean' | 'classic'（播放页控制栏样式：简洁顶栏 / 经典顶栏原样式）
  longPressBoostOn: boolean;
  longPressSpeed: number; // 1.5 | 2.0 | 3.0
  longPressDelayMs: number; // 300 | 350 | 450 | 500 | 800
  longPressSlideSpeed: boolean; // 长按倍速时左右滑动切换 0.5x~3.0x
  pinchZoomOn: boolean;
  pinchZoomMode: string; // 'free' | 'piliplus'
  smartGripOn: boolean;
  smartGripInvertVert: boolean; // 智感握姿自动将大拇指侧映射为音量滑动

  // 空降助手
  sponsorBlockOn: boolean;
  sponsorAutoSkip: boolean;
  sponsorBlockServer: string;
  sponsorUserId: string;
  sponsorActions: Record<string, string>;

  // 首页与筛选
  useAppRcmd: boolean;
  rcmdSourceMode: string; // 'web' | 'app' | 'merge' (PiliNara App+Web 混合推荐)
  showRcmdReason: boolean; // 显示视频推荐理由角标
  showAiContentLabel: boolean; // 显示 AI 内容辨识标签（官方含AI生成标识 + 卡片/动态/竖屏标签）
  rcmdUseSearchHistory: boolean;
  enterAutoRefresh: boolean;
  immersiveCoverOn: boolean;
  immersiveCoverAutoPlay: boolean;
  storyEntryOn: boolean;
  swapSearchStoryBtn: boolean;
  listenEntryOn: boolean; // 底栏独立「听」音频入口（融合 BiliMusic 纯音频体验）
  audioQualityPref: number; // 0 跟随默认音质 | 30251 Hi-Res | 30250 杜比 | 30280 192K | 30232 132K | 30216 64K
  autoStoryForPortraitVideo: boolean; // 兼容旧字段（已与 storyAutoVertical 合并同步）
  storyDanmakuOn: boolean; // Story 竖屏连刷弹幕开关
  storyTwoFingerImmersive: boolean; // Story 模式双指长按切换纯净沉浸（默认关闭保持现有行为，开启后与顶部沉浸按钮并存）
  storyHideImmersiveBtn: boolean; // Story 模式隐藏右上角沉浸按钮（需开启双指长按切换沉浸后可用，默认保留原按钮）
  storyCommentExpandMode: string; // 'auto' | 'full' | 'half'（Story 评论区是否铺满记忆）
  homeFilter: HomeFilterConfig;

  // 动态与评论（全面对齐 PiliNara dynamics_setting / reply_setting）
  dynLayout: string; // '' (自动: 平板多列/手机大卡) | 'list' | 'grid2' | 'grid3' | 'large'
  dynShowUpBar: boolean;
  dynSwipeDirectSwitch: boolean; // 动态页左右滑动切 UP 主去阻尼直接切换（关闭保留阻尼预览与松手切换）
  blockGoodsDyn: boolean;
  blockChargeDyn: boolean;
  blockDynVideo: boolean;
  dynBlockedKeywords: string[];
  blockGoodsComment: boolean;
  replyMinLevel: number; // 0-6，过滤低于该等级用户的评论
  replyBlockedKeywords: string[];
  exemptUpOwnerComment: boolean;
  exemptUpLikedComment: boolean;
  exemptUpRepliedComment: boolean;
  exemptTopComment: boolean; // 保留 UP 主置顶评论
  blockAtOnlyComment: boolean; // 屏蔽仅包含 @ 人的水评
  commentFoldLines: number; // 评论默认折叠行数（0 不折叠 | 4 | 6 | 8 | 10）
  subReplyShowRoot: boolean; // 楼中楼弹窗是否显示楼主原消息（默认关闭）
  defaultCommentSort: number; // 3 按热度 | 2 按时间
  hideVideoComments: boolean; // 隐藏视频评论区
  hideBangumiComments: boolean; // 隐藏番剧评论区
  swapCommentLikeDislike: boolean; // 评论点赞/点踩互换位置
  commentEnterToSend: boolean; // 评论输入框回车键行为：false 换行（默认），true 直接发送
  subReplySortMode: number; // 0 跟随主评论 | 3 按热度 | 2 按时间
  aiCommentFilterMode: string; // 'off' | 'fold' | 'tag' | 'hide'（大肥鱼 / AI 评论净化模式，默认 'fold'）
  aiCommentEngine: string; // 'smart' (智能综合评分) | 'dafeiyu' (大肥鱼规则 Pro) | 'both' (双引擎联合)
  aiCommentThreshold: number; // 离线评分阈值：宽松 68 | 均衡 55 | 严格 42
  aiCommentAvatarScan: boolean; // 灰区评论后台异步头像鲸鱼蓝检测（默认开启）
  dafeiyuTier: string; // 'cup' (小杯) | 'standard' (标准) | 'kill' (杀戮) | 'atonly' (只屏蔽 @)
  dafeiyuSubMode: string; // 'only' (只处理楼中楼) | 'whole' (整楼处理) | 'none' (不管楼中楼)
  dafeiyuWords: string[]; // 自定义大肥鱼屏蔽词（含鱼/鲸简繁通吃，全档位生效）
  dafeiyuNames: string[]; // 自定义大肥鱼屏蔽用户名（仅看昵称，全档位生效）
  dafeiyuShowCount: boolean; // 评论区顶部显示大肥鱼净化统计与快捷切换条

  // UP 本地备注（对齐 PiliNara UpRemarks）
  upRemarks: Record<string, string>;
  remarkReplaceName: boolean; // 开启后全局用备注替代原 UP 昵称

  // WebDAV 云同步（对齐 PiliNara WebDAV）
  webDavUrl: string;
  webDavUser: string;
  webDavPass: string;
  webDavFileName: string;
  webDavLastSyncAt: number;

  // 我的页自定义
  mineShowWatchLaterPreview: boolean;
  mineCardOrder: string[]; // ['bento', 'history', 'watch_later', 'favorites']
  mineModules: string[]; // subset & order of ALL_MINE_MODULES（默认 ['watch_later', 'favorites']）

  // 搜索与过滤
  hideSearchDiscover: boolean;
  hideSearchHot: boolean;
  searchBtnDirect: boolean;
  recordSearchHistory: boolean; // 记录搜索历史
  showSearchSuggest: boolean; // 显示搜索建议
  searchResultImmersive: boolean; // 搜索结果二级界面沉浸玻璃视觉效果（默认关闭，开启可能增加一定功耗）
  quickFavDefault: boolean; // 点按收藏直接快速收藏至默认收藏夹
  hideMessageEntry: boolean; // 隐藏我的页消息中心入口（降低社交干扰）

  // AI 总结与转写模型
  aiSummaryOn: boolean;
  aiAutoGenerate: boolean; // 进入「AI 总结」页签时是否自动发起总结请求（默认关闭，手动点击生成以避免消耗 Token）
  aiPreferOfficial: boolean; // 有 B 站官方 AI 总结时优先免费使用官方，无官方总结时再调用自定义 API
  aiProvider: string; // 'deepseek' | 'bailian' | 'siliconflow' | 'zhipu' | 'custom'
  aiBaseUrl: string;
  aiModel: string;
  aiApiKey: string;
  asrEnabled: boolean;
  asrAlwaysForAi: boolean; // 未开启画面 CC/AI 字幕时，AI 总结与字幕问答仍自动读取官方字幕或调用语音转写
  asrProvider: string; // 'siliconflow' | 'openai' | 'bailian' | 'custom'
  asrBaseUrl: string;
  asrModel: string;
  asrApiKey: string;

  // 通用（不含云空间）
  openBiliLinks: boolean;
  exitConfirmDialog: boolean; // 退出应用时弹出二次确认弹框（默认开启，关闭则按返回直接退出）
  wifiOnlyDownload: boolean;
  defaultCacheQuality: number; // 0 不指定 | 80 | 64 | 32
  showVipBadge: boolean;
  simpleSettingsMode: boolean; // 简洁模式：隐藏未勾选的界面入口，不影响已配置好的功能参数
  simpleSettingsVisibleIds: string[]; // 简洁模式下设置页显示的条目 ID 列表
  simpleMineVisibleIds: string[]; // 简洁模式下「我的」页显示的模块 ID 列表

  // 弹幕（全面对齐并超越 PiliNara：高清样式、自适应字号、Pakku 合并缩放、智能分级与直播专属定制）
  danmakuOn: boolean;
  danmakuOpacity: number;
  danmakuFontScale: number; // 0.5–1.6，默认 0.90
  danmakuArea: number; // 0.17–1.0（1/6、1/4、1/3、半屏、3/4、满屏）
  danmakuSpeed: number; // 0.5–2.0
  danmakuLineHeight: number; // 弹幕行高倍率（1.05–2.0，默认 1.28）
  danmakuStrokeStyle: string; // 'outline' | 'shadow' | 'both' | 'none'
  danmakuStrokeWidth: number; // 描边/阴影强度（0.5–3.0，默认 1.4）
  danmakuFontWeight: string; // 'normal' | 'medium' | 'bold'
  danmakuTopMargin: number; // 顶部起始边距（0–48 vp，默认 2）
  danmakuDensity: string; // 'sparse' | 'balanced' | 'dense' | 'unlimited'
  danmakuMinWeight: number; // 智能权重屏蔽等级（0 关闭 ~ 10 严格）
  danmakuAdaptiveSize: boolean; // 小窗/全屏/平板自适应基准字号
  danmakuUniformWhite: boolean; // 强制统一纯白弹幕（保留内容、减少色彩干扰）
  danmakuBottomAvoidSub: boolean; // 底部弹幕自动避让字幕与底栏
  danmakuLiveShowUser: boolean; // 直播飘屏显示发送者昵称
  danmakuLiveArea: number; // 直播飘屏独立显示区域（0 跟随全局 | 0.17..1.0）
  danmakuLiveChatFontSize: number; // 直播聊天流字号（11–18 vp，默认 13）
  danmakuLiveShowMedal: boolean; // 直播聊天流显示粉丝牌
  danmakuLiveShowScBanner: boolean; // 直播全屏浮显醒目留言 SC 横幅
  danmakuClickEnabled: boolean; // 点击画面弹幕弹出复制/屏蔽操作条
  danmakuHighEnergyMode: string; // 'off' | 'official' | 'auto' | 'gaussian'
  pipHideDanmaku: boolean; // 小窗播放不加载弹幕
  danmakuBlockScroll: boolean;
  danmakuBlockTop: boolean;
  danmakuBlockBottom: boolean;
  danmakuBlockColor: boolean;
  danmakuMergeDup: boolean;
  danmakuMergeScaleOn: boolean; // Pakku 合并后按重复次数动态放大字号
  danmakuMergeThreshold: number; // 触发字号放大的最少合并条数（默认 2）
  danmakuMergeRate: number; // 合并放大步进系数（默认 0.15）
  danmakuGaussianCurve: boolean; // 无官方高能曲线时按弹幕密度本地生成高斯高能进度条
  danmakuBlockedWords: string[];
  danmakuBlockedHashes: string[]; // 点选弹幕屏蔽发送者 midHash / live_uid 列表

  // 字幕、双语样式、播放循环与 AI 问答（对齐 PiliNara）
  subtitleOn: boolean;
  subtitlePref: string; // 'zh' | 'zh_fallback' | 'first' | 'manual'
  subtitleFontSize: number;
  secondarySubFontSize: number;
  secondarySubOpacity: number;
  subtitleSpacing: number;
  playLoopMode: string; // 'pause' | 'single' | 'list' | 'reverse' | 'random'
  incognitoMode: boolean; // 无痕模式：播放视频不上报历史记录与心跳
  guestRcmdMode: boolean; // 游客推荐模式：首页推荐视为未登录拉取
  skipBangumiOpEd: boolean; // 自动跳过番剧片头片尾
  aiThinkingEffort: string; // 'auto' | 'low' | 'medium' | 'high'
  aiPromptPresets: string[];
}

export function defaultAppSettings(): AppSettings {
  const s: AppSettings = {
    themeMode: THEME_AUTO,
    pureBlackDark: false,
    accentId: 'pink',
    fontScale: FONT_SCALE_DEFAULT,
    uiScale: UI_SCALE_DEFAULT,
    hdsOn: true,
    materialQuality: 'exquisite',
    dockGlassStrength: DOCK_GLASS_STRENGTH_DEFAULT,
    motionMode: MOTION_VIVID,
    longTakeTransitionOn: true,
    itemEnterAnim: 'scale',
    homeLayout: 'grid2',
    homeColumns: 2,
    topBarWidth: 'standard',
    topBarAutoHide: false,
    dockWidth: 'auto',
    dockLayout: 'center',
    dockAutoHide: false,
    dockCustomOn: false,
    dockSearchPos: DOCK_SEARCH_POS_DEFAULT,
    dockStoryPos: DOCK_STORY_POS_DEFAULT,
    dockBarAlign: DOCK_ALIGN_DEFAULT,
    dockCapsuleItems: DEFAULT_DOCK_CAPSULE_ITEMS.slice(),
    dockSlotOrder: DEFAULT_DOCK_SLOT_ORDER.slice(),
    dockCustomSmartGrip: false,
    dockCustomVersion: DOCK_CUSTOM_VERSION_CURRENT,
    dockBottomSlots: DEFAULT_DOCK_BOTTOM_SLOTS.slice(),
    dockTopItems: DEFAULT_DOCK_TOP_ITEMS.slice(),
    dockLabelMode: DOCK_LABEL_MODE_DEFAULT,
    defaultStartTab: 0,
    defaultHomeTab: 'rcmd',
    upSpaceDefaultTab: 'videos',
    backExitDirect: false,
    homeSwipeMode: 'anti',
    keepOldRcmdOnRefresh: false,
    tapCurrentTabRefresh: false,
    darkCoverDim: false,
    topBarMaskStyle: TOP_BAR_MASK_DEFAULT,
    topBarGlassMask: false,
    topBarGlassMaskMigratedV2: true,
    upSpaceImmersive: false,
    playerPanelImmersive: false,
    playerControlsImmersive: false,
    haptics: true,
    likeHaptics: true,
    tripleHoldHaptics: true,
    appIcon: '',

    bgPlay: true,
    autoResumeOnForeground: true,
    autoPlayOnEnter: true,
    autoPlayWifiOnly: false,
    storyAutoVertical: true,
    cellularWarn: false,
    dataSaverReadMode: false,
    defaultVideoTab: 'intro',
    infoPanelTabs: ['comments', 'ai'],
    autoRotatePlayer: true,
    autoRotatePlayerMigratedV2: true,
    autoRotateIgnoreSysLock: false,
    autoRotateLargeScreenFullscreen: false,
    playerBottomDualColumn: false,
    autoRotateReturnComments: false,
    autoSystemPipOnBackground: false,
    autoFullscreenOnEnter: false,
    fullscreenOrientation: 'auto',
    exitFullscreenOnComplete: false,
    defaultExpandDesc: false,
    showRelatedVideos: true,
    showFullscreenLockBtn: true,
    fullscreenClockMode: 'off',
    fullscreenClockShowTime: true,
    fullscreenClockShowBattery: false,
    fullscreenClockShowNetwork: false,
    showOnlineWatching: true,
    extendControlsDuration: false,
    defaultPlaybackSpeed: 1.0,
    doubleTapSeekSec: 10,
    inAppPipEnabled: true,
    lockAspectRatio: false,
    savedAspectRatio: 'fit',
    landscapeAspectRatio: 'fit',
    portraitAspectRatio: 'fit',
    autoPlayNext: true,
    autoPip: false,
    reduceMotion: false,
    appContinueOn: true,

    defaultQuality: 80,
    wifiQuality: 120,
    fullscreenQuality: 0,
    hdrPlayEnabled: true,
    cellularQuality: 80,
    storyQuality: 0,
    storyQualityMigratedV2: true,
    wifiAudioQuality: 30280,
    cellularAudioQuality: 30232,
    liveQuality: 150,
    preferVideoCodec: 'auto',
    videoCodecAutoMigratedV2: true,
    bufferDurationSec: 5,
    smartFastStart: true,
    guest1080p: true,
    autoDowngradeStutter: true,
    smoothPriority: 'auto',
    playerEngine: 'auto',
    cdnNode: 'auto',
    customCdnHost: '',
    audioIgnoreCdn: false,
    biliDirectTraffic: false,
    btrEnabled: false,
    btrThreads: 0,
    btrChunkSizeKb: 1024,
    btrMultiCdn: true,
    speedResetPerVideo: true,
    fullscreenRightLock: false,
    longPressSlideUpLock: true,
    speedLockPillAutoHide: false,
    speedLockUnlockMode: 'long_press',
    sponsorSeekAutoSkip: true,

    gesturePreset: 'bili',
    doubleTapAction: 'play_pause',
    doubleTapSilentPause: false,
    doubleTapStackSeek: true,
    slideSeekOn: true,
    slideSeekRange: 'full',
    slideSeekCancelUp: true,
    verticalGestureMode: 'left_bright_right_vol',
    leftSlideBrightness: true,
    rightSlideVolume: true,
    centerSwipeFullscreen: 'up_enter',
    swipeFullscreenOnRelease: true,
    centerPlayBtn: true,
    hiddenBottomProgress: true,
    hidePlayerProgressBar: false,
    portraitFsProgressPos: 'bottom',
    playerControlBarStyle: 'clean',
    longPressBoostOn: true,
    longPressSpeed: 2.0,
    longPressDelayMs: 500,
    longPressSlideSpeed: true,
    pinchZoomOn: true,
    pinchZoomMode: 'free',
    smartGripOn: false,
    smartGripInvertVert: false,

    sponsorBlockOn: true,
    sponsorAutoSkip: true,
    sponsorBlockServer: DEFAULT_SPONSOR_SERVER,
    sponsorUserId: '',
    sponsorActions: defaultSponsorActions(),

    useAppRcmd: false,
    rcmdSourceMode: 'web',
    showRcmdReason: true,
    showAiContentLabel: true,
    rcmdUseSearchHistory: true,
    enterAutoRefresh: false,
    immersiveCoverOn: false,
    immersiveCoverAutoPlay: false,
    storyEntryOn: false,
    swapSearchStoryBtn: false,
    listenEntryOn: true,
    audioQualityPref: 0,
    autoStoryForPortraitVideo: true,
    storyDanmakuOn: false,
    storyTwoFingerImmersive: false,
    storyHideImmersiveBtn: false,
    storyCommentExpandMode: 'auto',
    homeFilter: defaultHomeFilterConfig(),

    dynLayout: '',
    dynShowUpBar: true,
    dynSwipeDirectSwitch: true,
    blockGoodsDyn: false,
    blockChargeDyn: false,
    blockDynVideo: false,
    dynBlockedKeywords: [],
    blockGoodsComment: false,
    replyMinLevel: 0,
    replyBlockedKeywords: [],
    exemptUpOwnerComment: true,
    exemptUpLikedComment: true,
    exemptUpRepliedComment: false,
    exemptTopComment: true,
    blockAtOnlyComment: false,
    commentFoldLines: 6,
    subReplyShowRoot: false,
    defaultCommentSort: 3,
    hideVideoComments: false,
    hideBangumiComments: false,
    swapCommentLikeDislike: false,
    commentEnterToSend: false,
    subReplySortMode: 0,
    aiCommentFilterMode: 'fold',
    aiCommentEngine: 'smart',
    aiCommentThreshold: 55,
    aiCommentAvatarScan: true,
    dafeiyuTier: 'standard',
    dafeiyuSubMode: 'only',
    dafeiyuWords: [],
    dafeiyuNames: [],
    dafeiyuShowCount: false,

    upRemarks: {},
    remarkReplaceName: false,

    webDavUrl: '',
    webDavUser: '',
    webDavPass: '',
    webDavFileName: 'balabala_backup.json',
    webDavLastSyncAt: 0,

    mineShowWatchLaterPreview: true,
    mineCardOrder: ['bento', 'history', 'watch_later', 'favorites'],
    mineModules: DEFAULT_MINE_MODULES.slice(),

    hideSearchDiscover: false,
    hideSearchHot: false,
    searchBtnDirect: false,
    recordSearchHistory: true,
    showSearchSuggest: true,
    searchResultImmersive: false,
    quickFavDefault: false,
    hideMessageEntry: false,

    aiSummaryOn: true,
    aiAutoGenerate: false,
    aiPreferOfficial: true,
    aiProvider: 'deepseek',
    aiBaseUrl: 'https://api.deepseek.com',
    aiModel: 'deepseek-chat',
    aiApiKey: '',
    asrEnabled: false,
    asrAlwaysForAi: true,
    asrProvider: 'siliconflow',
    asrBaseUrl: 'https://api.siliconflow.cn/v1',
    asrModel: 'FunAudioLLM/SenseVoiceSmall',
    asrApiKey: '',

    openBiliLinks: true,
    exitConfirmDialog: true,
    wifiOnlyDownload: true,
    defaultCacheQuality: 0,
    showVipBadge: true,
    simpleSettingsMode: false,
    simpleSettingsVisibleIds: DEFAULT_SIMPLE_SETTINGS_ITEMS.slice(),
    simpleMineVisibleIds: DEFAULT_SIMPLE_MINE_ITEMS.slice(),

    danmakuOn: true,
    danmakuOpacity: 0.85,
    danmakuFontScale: 0.9,
    danmakuArea: 0.35,
    danmakuSpeed: 1.0,
    danmakuLineHeight: 1.28,
    danmakuStrokeStyle: 'outline',
    danmakuStrokeWidth: 1.4,
    danmakuFontWeight: 'medium',
    danmakuTopMargin: 2,
    danmakuDensity: 'balanced',
    danmakuMinWeight: 0,
    danmakuAdaptiveSize: true,
    danmakuUniformWhite: false,
    danmakuBottomAvoidSub: true,
    danmakuLiveShowUser: false,
    danmakuLiveArea: 0,
    danmakuLiveChatFontSize: 13,
    danmakuLiveShowMedal: true,
    danmakuLiveShowScBanner: true,
    danmakuClickEnabled: true,
    danmakuHighEnergyMode: 'off',
    pipHideDanmaku: true,
    danmakuBlockScroll: false,
    danmakuBlockTop: false,
    danmakuBlockBottom: false,
    danmakuBlockColor: false,
    danmakuMergeDup: true,
    danmakuMergeScaleOn: true,
    danmakuMergeThreshold: 2,
    danmakuMergeRate: 0.15,
    danmakuGaussianCurve: false,
    danmakuBlockedWords: [],
    danmakuBlockedHashes: [],

    subtitleOn: true,
    subtitlePref: 'zh',
    subtitleFontSize: 14,
    secondarySubFontSize: 12,
    secondarySubOpacity: 0.85,
    subtitleSpacing: 4,
    playLoopMode: 'list',
    incognitoMode: false,
    guestRcmdMode: false,
    skipBangumiOpEd: true,
    aiThinkingEffort: 'auto',
    aiPromptPresets: [
      '用 3 句话总结这个视频的核心结论',
      '按时间轴列出视频里的关键要点 [mm:ss]',
      '通俗易懂地解释视频中提到的专业术语',
      '这个视频有哪些值得注意的细节或争议点？'
    ]
  };
  return s;
}

export function applyDanmakuPresetTo(cfg: AppSettings, preset: string): void {
  if (preset === 'minimal') {
    cfg.danmakuFontScale = 0.75;
    cfg.danmakuOpacity = 0.72;
    cfg.danmakuArea = 0.25;
    cfg.danmakuSpeed = 1.0;
    cfg.danmakuLineHeight = 1.2;
    cfg.danmakuStrokeStyle = 'shadow';
    cfg.danmakuStrokeWidth = 1.2;
    cfg.danmakuFontWeight = 'normal';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'sparse';
    cfg.danmakuUniformWhite = true;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  } else if (preset === 'lively') {
    cfg.danmakuFontScale = 1.05;
    cfg.danmakuOpacity = 0.95;
    cfg.danmakuArea = 0.75;
    cfg.danmakuSpeed = 1.1;
    cfg.danmakuLineHeight = 1.25;
    cfg.danmakuStrokeStyle = 'both';
    cfg.danmakuStrokeWidth = 1.6;
    cfg.danmakuFontWeight = 'bold';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'dense';
    cfg.danmakuUniformWhite = false;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  } else {
    // 'clean' / 默认标准清爽
    cfg.danmakuFontScale = 0.9;
    cfg.danmakuOpacity = 0.85;
    cfg.danmakuArea = 0.35;
    cfg.danmakuSpeed = 1.0;
    cfg.danmakuLineHeight = 1.28;
    cfg.danmakuStrokeStyle = 'outline';
    cfg.danmakuStrokeWidth = 1.4;
    cfg.danmakuFontWeight = 'medium';
    cfg.danmakuTopMargin = 2;
    cfg.danmakuDensity = 'balanced';
    cfg.danmakuUniformWhite = false;
    cfg.danmakuAdaptiveSize = true;
    cfg.danmakuBottomAvoidSub = true;
  }
}

export function detectDanmakuPreset(cfg: AppSettings): string {
  const eq = (a: number, b: number): boolean => Math.abs(a - b) < 0.015;
  if (
    eq(cfg.danmakuFontScale, 0.75) &&
    eq(cfg.danmakuOpacity, 0.72) &&
    eq(cfg.danmakuArea, 0.25) &&
    eq(cfg.danmakuSpeed, 1.0) &&
    eq(cfg.danmakuLineHeight, 1.2) &&
    cfg.danmakuStrokeStyle === 'shadow' &&
    eq(cfg.danmakuStrokeWidth, 1.2) &&
    cfg.danmakuFontWeight === 'normal' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'sparse' &&
    cfg.danmakuUniformWhite === true &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'minimal';
  }
  if (
    eq(cfg.danmakuFontScale, 1.05) &&
    eq(cfg.danmakuOpacity, 0.95) &&
    eq(cfg.danmakuArea, 0.75) &&
    eq(cfg.danmakuSpeed, 1.1) &&
    eq(cfg.danmakuLineHeight, 1.25) &&
    cfg.danmakuStrokeStyle === 'both' &&
    eq(cfg.danmakuStrokeWidth, 1.6) &&
    cfg.danmakuFontWeight === 'bold' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'dense' &&
    cfg.danmakuUniformWhite === false &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'lively';
  }
  if (
    eq(cfg.danmakuFontScale, 0.9) &&
    eq(cfg.danmakuOpacity, 0.85) &&
    eq(cfg.danmakuArea, 0.35) &&
    eq(cfg.danmakuSpeed, 1.0) &&
    eq(cfg.danmakuLineHeight, 1.28) &&
    cfg.danmakuStrokeStyle === 'outline' &&
    eq(cfg.danmakuStrokeWidth, 1.4) &&
    cfg.danmakuFontWeight === 'medium' &&
    cfg.danmakuTopMargin === 2 &&
    cfg.danmakuDensity === 'balanced' &&
    cfg.danmakuUniformWhite === false &&
    cfg.danmakuAdaptiveSize === true &&
    cfg.danmakuBottomAvoidSub === true
  ) {
    return 'clean';
  }
  return '';
}

export function resetDanmakuDefaultsTo(cfg: AppSettings): void {
  const def: AppSettings = defaultAppSettings();
  cfg.danmakuOn = def.danmakuOn;
  cfg.danmakuOpacity = def.danmakuOpacity;
  cfg.danmakuFontScale = def.danmakuFontScale;
  cfg.danmakuArea = def.danmakuArea;
  cfg.danmakuSpeed = def.danmakuSpeed;
  cfg.danmakuLineHeight = def.danmakuLineHeight;
  cfg.danmakuStrokeStyle = def.danmakuStrokeStyle;
  cfg.danmakuStrokeWidth = def.danmakuStrokeWidth;
  cfg.danmakuFontWeight = def.danmakuFontWeight;
  cfg.danmakuTopMargin = def.danmakuTopMargin;
  cfg.danmakuDensity = def.danmakuDensity;
  cfg.danmakuMinWeight = def.danmakuMinWeight;
  cfg.danmakuAdaptiveSize = def.danmakuAdaptiveSize;
  cfg.danmakuUniformWhite = def.danmakuUniformWhite;
  cfg.danmakuBottomAvoidSub = def.danmakuBottomAvoidSub;
  cfg.danmakuLiveShowUser = def.danmakuLiveShowUser;
  cfg.danmakuLiveArea = def.danmakuLiveArea;
  cfg.danmakuLiveChatFontSize = def.danmakuLiveChatFontSize;
  cfg.danmakuLiveShowMedal = def.danmakuLiveShowMedal;
  cfg.danmakuLiveShowScBanner = def.danmakuLiveShowScBanner;
  cfg.danmakuBlockScroll = def.danmakuBlockScroll;
  cfg.danmakuBlockTop = def.danmakuBlockTop;
  cfg.danmakuBlockBottom = def.danmakuBlockBottom;
  cfg.danmakuBlockColor = def.danmakuBlockColor;
  cfg.danmakuMergeDup = def.danmakuMergeDup;
  cfg.danmakuMergeScaleOn = def.danmakuMergeScaleOn;
  cfg.danmakuMergeThreshold = def.danmakuMergeThreshold;
  cfg.danmakuMergeRate = def.danmakuMergeRate;
}

export function gesturePresetDisplayName(preset: string): string {
  if (preset === 'piliplus') {
    return 'PiliPlus 全能';
  }
  if (preset === 'pilinara') {
    return 'PiliNara 防误触精修';
  }
  if (preset === 'bilipai') {
    return 'BiliPai 现代跟手';
  }
  if (preset === 'biliyou') {
    return 'BiliYou 精准长视频';
  }
  if (preset === 'youtube') {
    return 'YouTube 风格';
  }
  if (preset === 'onehand') {
    return '单手智感握持';
  }
  if (preset === 'speed3x') {
    return '极速刷片 3x';
  }
  if (preset === 'minimal') {
    return '极简防误触';
  }
  if (preset === 'custom') {
    return '自定义';
  }
  return 'Bilibili 经典';
}

export function applyGesturePresetTo(cfg: AppSettings, preset: string): void {
  cfg.gesturePreset = preset;
  if (preset === 'bili') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = 'full';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 500;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'piliplus') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'down_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 400;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'pilinara') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 450;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'bilipai') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = false;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 350;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'biliyou') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '60';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'off';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 450;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = false;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'youtube') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = false;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 300;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'onehand') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 10;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 350;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripOn = true;
    cfg.smartGripInvertVert = true;
  } else if (preset === 'speed3x') {
    cfg.doubleTapAction = 'seek_10';
    cfg.doubleTapSeekSec = 15;
    cfg.doubleTapStackSeek = true;
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.slideSeekCancelUp = true;
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerSwipeFullscreen = 'up_enter';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 3.0;
    cfg.longPressDelayMs = 300;
    cfg.longPressSlideUpLock = true;
    cfg.longPressSlideSpeed = true;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
    cfg.smartGripInvertVert = false;
  } else if (preset === 'minimal') {
    cfg.doubleTapAction = 'play_pause';
    cfg.doubleTapStackSeek = false;
    cfg.slideSeekOn = false;
    cfg.slideSeekCancelUp = false;
    cfg.verticalGestureMode = 'off';
    cfg.leftSlideBrightness = false;
    cfg.rightSlideVolume = false;
    cfg.centerSwipeFullscreen = 'off';
    cfg.swipeFullscreenOnRelease = true;
    cfg.centerPlayBtn = false;
    cfg.hiddenBottomProgress = false;
    cfg.longPressBoostOn = false;
    cfg.longPressSlideUpLock = false;
    cfg.longPressSlideSpeed = false;
    cfg.pinchZoomOn = false;
    cfg.smartGripInvertVert = false;
  }
}

/**
 * 持久化存储中心（@ohos.data.preferences）：
 * 统一管理设置项、登录凭据 Cookie、首页冷启动快照、搜索历史、断点续播、屏蔽词、AI 总结、视频笔记与离线缓存索引。
 */
export class PrefsStore {
  private static pref: preferences.Preferences | null = null;
  private static authPref: preferences.Preferences | null = null;
  private static authBackupPath: string = '';
  private static ready: boolean = false;
  private static cachedSettings: AppSettings = defaultAppSettings();
  private static lastSettingsRev: number = 0;
  private static cachedDislikedKeys: string[] | null = null;
  private static cachedDislikedSet: Set<string> | null = null;
  private static cachedHomeSnap: VideoCardItem[] | null = null;
  private static cachedHomeSnapCtx: string = '';
  private static cachedProgressMap: Record<string, number> | null = null;
  private static progressFlushTimer: number = -1;
  private static cachedLocalHistory: VideoCardItem[] | null = null;
  private static localHistoryFlushTimer: number = -1;
  private static recentSeenLoaded: boolean = false;
  private static recentSeenIdentity: string = '';
  private static recentSeenStory: Map<string, number> = new Map<string, number>();
  private static recentSeenRcmd: Map<string, number> = new Map<string, number>();
  private static recentSeenFlushTimer: number = -1;

  static isInitialized(): boolean {
    return PrefsStore.ready;
  }

  static init(ctx: common.UIAbilityContext): void {
    try {
      if (ctx.filesDir !== undefined && ctx.filesDir !== '') {
        PrefsStore.authBackupPath = ctx.filesDir + '/' + AUTH_BACKUP_FILE;
      }
    } catch (_fe) {
    }
    try {
      PrefsStore.authPref = preferences.getPreferencesSync(ctx, { name: AUTH_STORE_NAME });
    } catch (_ae) {
      PrefsStore.authPref = null;
    }
    try {
      PrefsStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      PrefsStore.cachedSettings = PrefsStore.loadSettingsFromDisk();
      SponsorBlockApi.setServerUrl(PrefsStore.cachedSettings.sponsorBlockServer);
    } catch (_e) {
      PrefsStore.pref = null;
    }
    PrefsStore.cachedProgressMap = null;
    PrefsStore.cachedLocalHistory = null;
    PrefsStore.ready = PrefsStore.authPref !== null || PrefsStore.pref !== null || PrefsStore.authBackupPath !== '';
  }

  private static getAuthStr(key: string, fallback: string): string {
    if (PrefsStore.authPref !== null) {
      try {
        const v = PrefsStore.authPref.getSync(key, fallback);
        if (typeof v === 'string') {
          return v;
        }
      } catch (_e) {
      }
    }
    return fallback;
  }

  private static putAuthStr(key: string, val: string): void {
    if (PrefsStore.authPref === null) {
      return;
    }
    try {
      PrefsStore.authPref.putSync(key, val);
      try {
        PrefsStore.authPref.flushSync();
      } catch (_fs) {
        void PrefsStore.authPref.flush();
      }
    } catch (_e) {
    }
  }

  private static readAuthBackupFile(): AuthBackupPayload | null {
    if (PrefsStore.authBackupPath === '') {
      return null;
    }
    try {
      if (!fileIo.accessSync(PrefsStore.authBackupPath)) {
        return null;
      }
      const raw: string = fileIo.readTextSync(PrefsStore.authBackupPath);
      if (raw.trim() === '') {
        return null;
      }
      const parsed = JSON.parse(raw) as AuthBackupPayload;
      if (parsed === null || typeof parsed !== 'object') {
        return null;
      }
      return parsed;
    } catch (_e) {
      return null;
    }
  }

  private static writeAuthBackupFile(
    cookiesObj: Record<string, string>,
    explicitLogout: boolean,
    savedAccounts?: SavedAccountEntry[],
    cachedProfile?: AccountProfile | null,
    refreshToken?: string
  ): void {
    if (PrefsStore.authBackupPath === '') {
      return;
    }
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const resolvedProfile: AccountProfile | undefined = cachedProfile === null
      ? undefined
      : (cachedProfile !== undefined ? cachedProfile : (existing !== null ? existing.cachedProfile : undefined));
    const payload: AuthBackupPayload = {
      cookies: cookiesObj,
      explicitLogout: explicitLogout,
      savedAccounts: savedAccounts !== undefined ? savedAccounts : (existing !== null ? existing.savedAccounts : undefined),
      cachedProfile: resolvedProfile,
      refreshToken: refreshToken !== undefined ? refreshToken : (existing !== null ? existing.refreshToken : undefined)
    };
    const tmpPath: string = PrefsStore.authBackupPath + '.tmp';
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(file.fd, JSON.stringify(payload));
      try {
        fileIo.fsyncSync(file.fd);
      } catch (_sy) {
      }
      fileIo.closeSync(file.fd);
      file = null;
      fileIo.renameSync(tmpPath, PrefsStore.authBackupPath);
    } catch (_e) {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
    }
  }

  private static parseCookiesJsonInto(raw: string, map: Map<string, string>): void {
    if (raw.trim() === '') {
      return;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, string>;
      if (obj === null || typeof obj !== 'object') {
        return;
      }
      const keys: string[] = Object.keys(obj);
      for (let i = 0; i < keys.length; i++) {
        const k: string = keys[i];
        const v: string = obj[k];
        if (typeof v === 'string' && v !== '') {
          map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
        }
      }
    } catch (_e) {
    }
  }

  private static parseCookieHeaderInto(raw: string, map: Map<string, string>): void {
    const parts: string[] = raw.split(';');
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq > 0) {
        const k: string = p.substring(0, eq).trim();
        const v: string = p.substring(eq + 1).trim();
        if (k !== '' && v !== '') {
          map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
        }
      }
    }
  }

  private static getStr(key: string, fallback: string): string {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      return typeof v === 'string' ? v : fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static flushPrefSync(): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.flushSync();
    } catch (_fs) {
      try {
        void PrefsStore.pref.flush();
      } catch (_fa) {
      }
    }
  }

  private static putStr(key: string, val: string): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static getBool(key: string, fallback: boolean): boolean {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      return typeof v === 'boolean' ? v : fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static putBool(key: string, val: boolean): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static getNum(key: string, fallback: number): number {
    if (PrefsStore.pref === null) {
      return fallback;
    }
    try {
      const v = PrefsStore.pref.getSync(key, fallback);
      if (typeof v === 'number' && Number.isFinite(v)) {
        return v;
      }
      return fallback;
    } catch (_e) {
      return fallback;
    }
  }

  private static putNum(key: string, val: number): void {
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync(key, val);
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  private static loadSettingsFromDisk(): AppSettings {
    const def: AppSettings = defaultAppSettings();
    const rawJson: string = PrefsStore.getStr(SETTINGS_JSON_KEY, '');
    if (rawJson !== '') {
      try {
        const parsed = JSON.parse(rawJson) as Record<string, Object>;
        const out: AppSettings = defaultAppSettings();
        const mergeStr = (k: string, fb: string): string => {
          const v = parsed[k];
          return typeof v === 'string' ? v : fb;
        };
        const mergeBool = (k: string, fb: boolean): boolean => {
          const v = parsed[k];
          return typeof v === 'boolean' ? v : fb;
        };
        const mergeNum = (k: string, fb: number): number => {
          const v = parsed[k];
          return typeof v === 'number' && Number.isFinite(v) ? v : fb;
        };

        out.themeMode = mergeStr('themeMode', def.themeMode);
        out.pureBlackDark = mergeBool('pureBlackDark', def.pureBlackDark);
        out.accentId = mergeStr('accentId', def.accentId);
        out.fontScale = normalizeFontScale(mergeNum('fontScale', def.fontScale));
        out.uiScale = normalizeUiScale(mergeNum('uiScale', def.uiScale));
        out.materialQuality = mergeStr('materialQuality', def.materialQuality);
        out.hdsOn = out.materialQuality !== 'smooth' && mergeBool('hdsOn', def.hdsOn);
        out.dockGlassStrength = normalizeDockGlassStrength(mergeNum('dockGlassStrength', def.dockGlassStrength));
        out.reduceMotion = mergeBool('reduceMotion', def.reduceMotion);
        out.motionMode = out.reduceMotion ? MOTION_CLASSIC : mergeStr('motionMode', def.motionMode);
        out.reduceMotion = out.motionMode === MOTION_CLASSIC;
        out.longTakeTransitionOn = mergeBool('longTakeTransitionOn', def.longTakeTransitionOn);
        out.itemEnterAnim = Motion.normalizeItemEnterAnim(mergeStr('itemEnterAnim', def.itemEnterAnim));
        out.homeLayout = mergeStr('homeLayout', def.homeLayout);
        out.homeColumns = out.homeLayout === 'grid3' ? 3 : (out.homeLayout === 'grid2' ? 2 : 1);
        const rawTopBarW: string = mergeStr('topBarWidth', def.topBarWidth);
        out.topBarWidth = (rawTopBarW === 'fill' || rawTopBarW === 'standard' || rawTopBarW === 'compact' || rawTopBarW === 'mini')
          ? rawTopBarW
          : def.topBarWidth;
        out.topBarAutoHide = mergeBool('topBarAutoHide', def.topBarAutoHide);
        out.dockWidth = mergeStr('dockWidth', def.dockWidth);
        out.dockLayout = mergeStr('dockLayout', def.dockLayout);
        out.dockAutoHide = mergeBool('dockAutoHide', def.dockAutoHide);
        out.defaultStartTab = Math.max(0, Math.min(3, Math.floor(mergeNum('defaultStartTab', def.defaultStartTab))));
        out.defaultHomeTab = mergeStr('defaultHomeTab', def.defaultHomeTab);
        out.upSpaceDefaultTab = mergeStr('upSpaceDefaultTab', def.upSpaceDefaultTab);
        out.backExitDirect = mergeBool('backExitDirect', def.backExitDirect);
        out.homeSwipeMode = mergeStr('homeSwipeMode', def.homeSwipeMode);
        out.keepOldRcmdOnRefresh = mergeBool('keepOldRcmdOnRefresh', def.keepOldRcmdOnRefresh);
        out.tapCurrentTabRefresh = mergeBool('tapCurrentTabRefresh', def.tapCurrentTabRefresh);
        out.darkCoverDim = mergeBool('darkCoverDim', def.darkCoverDim);
        out.topBarGlassMask = mergeBool('topBarGlassMask', def.topBarGlassMask);
        out.topBarGlassMaskMigratedV2 = mergeBool('topBarGlassMaskMigratedV2', false);
        if (!out.topBarGlassMaskMigratedV2) {
          out.topBarGlassMask = false;
          out.topBarGlassMaskMigratedV2 = true;
        }
        const rawMaskStyle: Object | undefined = parsed['topBarMaskStyle'];
        if (typeof rawMaskStyle === 'string' && isValidTopBarMaskStyle(rawMaskStyle)) {
          out.topBarMaskStyle = normalizeTopBarMaskStyle(rawMaskStyle);
          out.topBarGlassMask = out.topBarMaskStyle !== 'none';
          out.topBarGlassMaskMigratedV2 = true;
        } else {
          out.topBarMaskStyle = out.topBarGlassMask ? 'feathered' : TOP_BAR_MASK_DEFAULT;
          out.topBarGlassMask = out.topBarMaskStyle !== 'none';
        }
        out.upSpaceImmersive = mergeBool('upSpaceImmersive', def.upSpaceImmersive);
        out.playerPanelImmersive = mergeBool('playerPanelImmersive', def.playerPanelImmersive);
        out.playerControlsImmersive = mergeBool('playerControlsImmersive', def.playerControlsImmersive);
        out.haptics = mergeBool('haptics', def.haptics);
        out.likeHaptics = mergeBool('likeHaptics', def.likeHaptics);
        out.tripleHoldHaptics = mergeBool('tripleHoldHaptics', def.tripleHoldHaptics);
        out.appIcon = mergeStr('appIcon', def.appIcon);

        out.bgPlay = mergeBool('bgPlay', def.bgPlay);
        out.autoResumeOnForeground = mergeBool('autoResumeOnForeground', def.autoResumeOnForeground);
        out.autoPlayOnEnter = mergeBool('autoPlayOnEnter', def.autoPlayOnEnter);
        out.autoPlayWifiOnly = mergeBool('autoPlayWifiOnly', def.autoPlayWifiOnly);
        out.storyAutoVertical = mergeBool('storyAutoVertical', def.storyAutoVertical);
        out.cellularWarn = mergeBool('cellularWarn', def.cellularWarn);
        out.dataSaverReadMode = mergeBool('dataSaverReadMode', def.dataSaverReadMode);
        out.defaultVideoTab = mergeStr('defaultVideoTab', def.defaultVideoTab);
        const rawTabs = parsed['infoPanelTabs'];
        if (Array.isArray(rawTabs)) {
          const cleanTabs: string[] = [];
          for (let i = 0; i < rawTabs.length; i++) {
            const t: string = String(rawTabs[i] ?? '');
            if ((t === 'comments' || t === 'related' || t === 'ai') && cleanTabs.indexOf(t) < 0) {
              cleanTabs.push(t);
            }
          }
          out.infoPanelTabs = cleanTabs;
        }
        out.autoRotatePlayer = mergeBool('autoRotatePlayer', def.autoRotatePlayer);
        out.autoRotatePlayerMigratedV2 = mergeBool('autoRotatePlayerMigratedV2', false);
        if (!out.autoRotatePlayerMigratedV2) {
          if (!out.autoRotatePlayer) {
            out.autoRotatePlayer = true;
          }
          out.autoRotatePlayerMigratedV2 = true;
        }
        out.autoRotateIgnoreSysLock = mergeBool('autoRotateIgnoreSysLock', def.autoRotateIgnoreSysLock);
        out.autoRotateLargeScreenFullscreen = mergeBool(
          'autoRotateLargeScreenFullscreen',
          def.autoRotateLargeScreenFullscreen
        );
        out.playerBottomDualColumn = mergeBool('playerBottomDualColumn', def.playerBottomDualColumn);
        out.autoRotateReturnComments = mergeBool('autoRotateReturnComments', def.autoRotateReturnComments);
        out.autoSystemPipOnBackground = mergeBool('autoSystemPipOnBackground', def.autoSystemPipOnBackground);
        out.autoFullscreenOnEnter = mergeBool('autoFullscreenOnEnter', def.autoFullscreenOnEnter);
        out.fullscreenOrientation = mergeStr('fullscreenOrientation', def.fullscreenOrientation);
        out.exitFullscreenOnComplete = mergeBool('exitFullscreenOnComplete', def.exitFullscreenOnComplete);
        out.defaultExpandDesc = mergeBool('defaultExpandDesc', def.defaultExpandDesc);
        out.showRelatedVideos = mergeBool('showRelatedVideos', def.showRelatedVideos);
        out.showFullscreenLockBtn = mergeBool('showFullscreenLockBtn', def.showFullscreenLockBtn);
        const rawFsClockMode: string = mergeStr('fullscreenClockMode', def.fullscreenClockMode);
        out.fullscreenClockMode = (rawFsClockMode === 'controls_only' || rawFsClockMode === 'always')
          ? rawFsClockMode
          : 'off';
        out.fullscreenClockShowTime = mergeBool('fullscreenClockShowTime', def.fullscreenClockShowTime);
        out.fullscreenClockShowBattery = mergeBool('fullscreenClockShowBattery', def.fullscreenClockShowBattery);
        out.fullscreenClockShowNetwork = mergeBool('fullscreenClockShowNetwork', def.fullscreenClockShowNetwork);
        if (!out.fullscreenClockShowTime && !out.fullscreenClockShowBattery && !out.fullscreenClockShowNetwork) {
          out.fullscreenClockShowTime = true;
        }
        out.showOnlineWatching = mergeBool('showOnlineWatching', def.showOnlineWatching);
        out.extendControlsDuration = mergeBool('extendControlsDuration', def.extendControlsDuration);
        out.defaultPlaybackSpeed = mergeNum('defaultPlaybackSpeed', def.defaultPlaybackSpeed);
        out.doubleTapSeekSec = Math.max(5, Math.min(60, Math.floor(mergeNum('doubleTapSeekSec', def.doubleTapSeekSec))));
        out.inAppPipEnabled = mergeBool('inAppPipEnabled', def.inAppPipEnabled);
        out.lockAspectRatio = mergeBool('lockAspectRatio', def.lockAspectRatio);
        const validAspect = (v: string, fb: string): string => {
          return (v === 'fit' || v === 'fill' || v === 'stretch' || v === '16:9' || v === '4:3' || v === '1:1') ? v : fb;
        };
        const legacyAspect: string = validAspect(mergeStr('savedAspectRatio', def.savedAspectRatio), def.savedAspectRatio);
        out.savedAspectRatio = legacyAspect;
        out.landscapeAspectRatio = validAspect(mergeStr('landscapeAspectRatio', legacyAspect), legacyAspect);
        out.portraitAspectRatio = validAspect(mergeStr('portraitAspectRatio', legacyAspect), legacyAspect);
        out.autoPlayNext = mergeBool('autoPlayNext', def.autoPlayNext);
        out.autoPip = mergeBool('autoPip', def.autoPip);
        out.appContinueOn = mergeBool('appContinueOn', def.appContinueOn);

        out.wifiQuality = mergeNum('wifiQuality', def.wifiQuality);
        out.fullscreenQuality = mergeNum('fullscreenQuality', def.fullscreenQuality);
        out.hdrPlayEnabled = mergeBool('hdrPlayEnabled', def.hdrPlayEnabled);
        out.defaultQuality = mergeNum('defaultQuality', out.wifiQuality);
        out.cellularQuality = mergeNum('cellularQuality', def.cellularQuality);
        out.storyQuality = mergeNum('storyQuality', def.storyQuality);
        out.storyQualityMigratedV2 = mergeBool('storyQualityMigratedV2', false);
        if (!out.storyQualityMigratedV2) {
          if (out.storyQuality === 32) {
            out.storyQuality = 0;
          }
          out.storyQualityMigratedV2 = true;
        }
        out.wifiAudioQuality = mergeNum('wifiAudioQuality', def.wifiAudioQuality);
        out.cellularAudioQuality = mergeNum('cellularAudioQuality', def.cellularAudioQuality);
        out.liveQuality = mergeNum('liveQuality', def.liveQuality);
        const rawCodec: string = mergeStr('preferVideoCodec', def.preferVideoCodec);
        out.preferVideoCodec = (rawCodec === 'auto' || rawCodec === 'avc' || rawCodec === 'hevc' || rawCodec === 'av1')
          ? rawCodec
          : def.preferVideoCodec;
        out.videoCodecAutoMigratedV2 = mergeBool('videoCodecAutoMigratedV2', false);
        if (!out.videoCodecAutoMigratedV2) {
          if (out.preferVideoCodec === 'avc') {
            out.preferVideoCodec = 'auto';
          }
          out.videoCodecAutoMigratedV2 = true;
        }
        out.bufferDurationSec = Math.max(2, Math.min(20, Math.floor(mergeNum('bufferDurationSec', def.bufferDurationSec))));
        out.smartFastStart = mergeBool('smartFastStart', def.smartFastStart);
        out.guest1080p = mergeBool('guest1080p', def.guest1080p);
        out.autoDowngradeStutter = mergeBool('autoDowngradeStutter', def.autoDowngradeStutter);
        out.smoothPriority = mergeStr('smoothPriority', def.smoothPriority);
        out.playerEngine = mergeStr('playerEngine', def.playerEngine);
        out.cdnNode = mergeStr('cdnNode', def.cdnNode);
        out.customCdnHost = mergeStr('customCdnHost', def.customCdnHost);
        out.audioIgnoreCdn = mergeBool('audioIgnoreCdn', def.audioIgnoreCdn);
        out.biliDirectTraffic = mergeBool('biliDirectTraffic', def.biliDirectTraffic);
        out.btrEnabled = mergeBool('btrEnabled', def.btrEnabled);
        const rawBtrThreads: number = Math.floor(mergeNum('btrThreads', def.btrThreads));
        out.btrThreads = rawBtrThreads === 0 ? 0 : Math.max(2, Math.min(8, rawBtrThreads));
        const rawBtrChunk: number = Math.floor(mergeNum('btrChunkSizeKb', def.btrChunkSizeKb));
        out.btrChunkSizeKb = rawBtrChunk <= 512 ? 512 : (rawBtrChunk >= 2048 ? 2048 : 1024);
        out.btrMultiCdn = mergeBool('btrMultiCdn', def.btrMultiCdn);
        out.speedResetPerVideo = mergeBool('speedResetPerVideo', def.speedResetPerVideo);
        out.fullscreenRightLock = mergeBool('fullscreenRightLock', def.fullscreenRightLock);
        out.longPressSlideUpLock = mergeBool('longPressSlideUpLock', def.longPressSlideUpLock);
        out.speedLockPillAutoHide = mergeBool('speedLockPillAutoHide', def.speedLockPillAutoHide);
        const rawSpeedUnlock: string = mergeStr('speedLockUnlockMode', def.speedLockUnlockMode);
        out.speedLockUnlockMode = (rawSpeedUnlock === 'slide_up' || rawSpeedUnlock === 'slide_down')
          ? rawSpeedUnlock
          : 'long_press';
        out.sponsorSeekAutoSkip = mergeBool('sponsorSeekAutoSkip', def.sponsorSeekAutoSkip);

        out.gesturePreset = mergeStr('gesturePreset', def.gesturePreset);
        out.doubleTapAction = mergeStr('doubleTapAction', def.doubleTapAction);
        out.doubleTapSilentPause = mergeBool('doubleTapSilentPause', def.doubleTapSilentPause);
        out.doubleTapStackSeek = mergeBool('doubleTapStackSeek', def.doubleTapStackSeek);
        out.slideSeekOn = mergeBool('slideSeekOn', def.slideSeekOn);
        out.slideSeekRange = mergeStr('slideSeekRange', def.slideSeekRange);
        out.slideSeekCancelUp = mergeBool('slideSeekCancelUp', def.slideSeekCancelUp);
        out.verticalGestureMode = mergeStr('verticalGestureMode', def.verticalGestureMode);
        out.leftSlideBrightness = mergeBool('leftSlideBrightness', def.leftSlideBrightness);
        out.rightSlideVolume = mergeBool('rightSlideVolume', def.rightSlideVolume);
        out.centerSwipeFullscreen = mergeStr('centerSwipeFullscreen', def.centerSwipeFullscreen);
        out.swipeFullscreenOnRelease = mergeBool('swipeFullscreenOnRelease', def.swipeFullscreenOnRelease);
        out.centerPlayBtn = mergeBool('centerPlayBtn', def.centerPlayBtn);
        out.hiddenBottomProgress = mergeBool('hiddenBottomProgress', def.hiddenBottomProgress);
        out.hidePlayerProgressBar = mergeBool('hidePlayerProgressBar', def.hidePlayerProgressBar);
        const rawPortraitFsProgPos: string = mergeStr('portraitFsProgressPos', def.portraitFsProgressPos);
        out.portraitFsProgressPos = rawPortraitFsProgPos === 'safe' ? 'safe' : 'bottom';
        const rawCtrlBarStyle: string = mergeStr('playerControlBarStyle', def.playerControlBarStyle);
        out.playerControlBarStyle = rawCtrlBarStyle === 'classic' ? 'classic' : 'clean';
        out.longPressBoostOn = mergeBool('longPressBoostOn', def.longPressBoostOn);
        out.longPressSpeed = mergeNum('longPressSpeed', def.longPressSpeed);
        out.longPressDelayMs = mergeNum('longPressDelayMs', def.longPressDelayMs);
        out.longPressSlideSpeed = mergeBool('longPressSlideSpeed', def.longPressSlideSpeed);
        out.pinchZoomOn = mergeBool('pinchZoomOn', def.pinchZoomOn);
        out.pinchZoomMode = mergeStr('pinchZoomMode', def.pinchZoomMode);
        out.smartGripOn = mergeBool('smartGripOn', def.smartGripOn);
        out.smartGripInvertVert = mergeBool('smartGripInvertVert', def.smartGripInvertVert);

        out.sponsorBlockOn = mergeBool('sponsorBlockOn', def.sponsorBlockOn);
        out.sponsorAutoSkip = mergeBool('sponsorAutoSkip', def.sponsorAutoSkip);
        out.sponsorBlockServer = migrateLegacySponsorServer(mergeStr('sponsorBlockServer', def.sponsorBlockServer));
        out.sponsorUserId = mergeStr('sponsorUserId', def.sponsorUserId).trim();
        const rawSb = parsed['sponsorActions'];
        if (rawSb !== undefined && rawSb !== null && typeof rawSb === 'object') {
          const sbObj = rawSb as Record<string, string>;
          const mergedSb: Record<string, string> = defaultSponsorActions();
          const ks: string[] = Object.keys(sbObj);
          for (let i = 0; i < ks.length; i++) {
            if (typeof sbObj[ks[i]] === 'string') {
              mergedSb[ks[i]] = sbObj[ks[i]];
            }
          }
          out.sponsorActions = mergedSb;
        }

        out.useAppRcmd = mergeBool('useAppRcmd', def.useAppRcmd);
        const rawRcmdMode: string = mergeStr('rcmdSourceMode', '');
        if (rawRcmdMode === 'web' || rawRcmdMode === 'app' || rawRcmdMode === 'merge') {
          out.rcmdSourceMode = rawRcmdMode;
        } else {
          out.rcmdSourceMode = out.useAppRcmd ? 'app' : 'web';
        }
        out.useAppRcmd = out.rcmdSourceMode === 'app';
        out.showRcmdReason = mergeBool('showRcmdReason', def.showRcmdReason);
        out.showAiContentLabel = mergeBool('showAiContentLabel', def.showAiContentLabel);
        out.rcmdUseSearchHistory = mergeBool('rcmdUseSearchHistory', def.rcmdUseSearchHistory);
        out.enterAutoRefresh = mergeBool('enterAutoRefresh', def.enterAutoRefresh);
        out.immersiveCoverOn = mergeBool('immersiveCoverOn', def.immersiveCoverOn);
        out.immersiveCoverAutoPlay = mergeBool('immersiveCoverAutoPlay', def.immersiveCoverAutoPlay);
        out.storyEntryOn = mergeBool('storyEntryOn', def.storyEntryOn);
        out.swapSearchStoryBtn = mergeBool('swapSearchStoryBtn', def.swapSearchStoryBtn);
        out.listenEntryOn = mergeBool('listenEntryOn', def.listenEntryOn);
        out.dockCustomOn = mergeBool('dockCustomOn', def.dockCustomOn);
        out.dockSearchPos = normalizeDockSearchPos(mergeStr('dockSearchPos', def.dockSearchPos));
        const hasDockStoryPos: boolean = typeof parsed['dockStoryPos'] === 'string';
        out.dockStoryPos = hasDockStoryPos
          ? normalizeDockStoryPos(mergeStr('dockStoryPos', def.dockStoryPos))
          : (out.storyEntryOn ? 'dock_orb' : 'hidden');
        const hasDockBarAlign: boolean = typeof parsed['dockBarAlign'] === 'string';
        out.dockBarAlign = hasDockBarAlign
          ? normalizeDockBarAlign(mergeStr('dockBarAlign', def.dockBarAlign))
          : (out.dockLayout === 'split' ? 'split' : 'center');
        const rawDockCapsule = parsed['dockCapsuleItems'];
        const rawCapIds: string[] = [];
        const hasRawCapArr: boolean = Array.isArray(rawDockCapsule);
        if (hasRawCapArr) {
          for (let i = 0; i < (rawDockCapsule as Object[]).length; i++) {
            rawCapIds.push(String((rawDockCapsule as Object[])[i] ?? ''));
          }
        }
        const rawDockSlots = parsed['dockSlotOrder'];
        if (Array.isArray(rawDockSlots)) {
          const slotIds: string[] = [];
          for (let i = 0; i < rawDockSlots.length; i++) {
            slotIds.push(String(rawDockSlots[i] ?? ''));
          }
          out.dockSlotOrder = normalizeDockSlotOrder(slotIds);
        } else {
          out.dockSlotOrder = out.swapSearchStoryBtn
            ? ['capsule', 'search', 'story']
            : DEFAULT_DOCK_SLOT_ORDER.slice();
        }
        out.dockCustomSmartGrip = mergeBool('dockCustomSmartGrip', def.dockCustomSmartGrip);

        const savedDockVer: number = Math.floor(mergeNum('dockCustomVersion', 0));
        const rawBottomSlots = parsed['dockBottomSlots'];
        const rawTopItems = parsed['dockTopItems'];
        let dockNorm: NormalizedDockLayout;
        if (savedDockVer >= DOCK_CUSTOM_VERSION_CURRENT && Array.isArray(rawBottomSlots)) {
          const bSlots: string[] = [];
          for (let i = 0; i < rawBottomSlots.length; i++) {
            bSlots.push(String(rawBottomSlots[i] ?? ''));
          }
          const tItems: string[] = [];
          if (Array.isArray(rawTopItems)) {
            for (let i = 0; i < rawTopItems.length; i++) {
              tItems.push(String(rawTopItems[i] ?? ''));
            }
          }
          const capSource: string[] = hasRawCapArr
            ? rawCapIds
            : (out.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine']);
          dockNorm = normalizeDockLayoutV2(
            capSource,
            bSlots,
            tItems,
            normalizeDockLabelMode(mergeStr('dockLabelMode', def.dockLabelMode)),
            out.dockBarAlign
          );
        } else {
          const legacyCaps: string[] = hasRawCapArr
            ? rawCapIds
            : (out.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine']);
          dockNorm = migrateLegacyDockToV2(
            legacyCaps,
            out.dockSlotOrder,
            out.dockSearchPos,
            out.dockStoryPos,
            out.dockBarAlign
          );
        }
        out.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
        out.dockCapsuleItems = dockNorm.capsuleItems;
        out.dockBottomSlots = dockNorm.bottomSlots;
        out.dockTopItems = dockNorm.topItems;
        out.dockLabelMode = dockNorm.labelMode;
        out.dockBarAlign = dockNorm.barAlign;
        out.dockSearchPos = dockNorm.searchPos;
        out.dockStoryPos = dockNorm.storyPos;
        out.dockSlotOrder = dockNorm.slotOrder;
        if (out.dockCustomOn) {
          out.listenEntryOn = isDockItemPlacedAnywhere('listen', out.dockCapsuleItems, out.dockBottomSlots, out.dockTopItems);
          out.storyEntryOn = isDockItemPlacedAnywhere('story', out.dockCapsuleItems, out.dockBottomSlots, out.dockTopItems);
        }
        out.audioQualityPref = Math.max(0, Math.floor(mergeNum('audioQualityPref', def.audioQualityPref)));
        // 统一「竖屏视频直进 Story 沉浸刷」与「Story 视频自动竖屏连刷」为单一配置源 storyAutoVertical，
        // 兼容旧版两处独立配置：若旧版仅存 autoStoryForPortraitVideo 或曾单独开启过该项，则平滑继承并双向同步。
        const hasStoryAutoKey: boolean = typeof parsed['storyAutoVertical'] === 'boolean';
        const hasLegacyPortraitKey: boolean = typeof parsed['autoStoryForPortraitVideo'] === 'boolean';
        const legacyPortraitVal: boolean = mergeBool('autoStoryForPortraitVideo', false);
        if (!hasStoryAutoKey && hasLegacyPortraitKey) {
          out.storyAutoVertical = legacyPortraitVal;
        } else if (hasStoryAutoKey && hasLegacyPortraitKey && !out.storyAutoVertical && legacyPortraitVal) {
          out.storyAutoVertical = true;
        }
        out.autoStoryForPortraitVideo = out.storyAutoVertical;
        out.storyDanmakuOn = mergeBool('storyDanmakuOn', def.storyDanmakuOn);
        out.storyTwoFingerImmersive = mergeBool('storyTwoFingerImmersive', def.storyTwoFingerImmersive);
        out.storyHideImmersiveBtn = out.storyTwoFingerImmersive
          ? mergeBool('storyHideImmersiveBtn', def.storyHideImmersiveBtn)
          : false;
        const rawStoryCmtExp: string = mergeStr('storyCommentExpandMode', def.storyCommentExpandMode);
        out.storyCommentExpandMode = (rawStoryCmtExp === 'full' || rawStoryCmtExp === 'half')
          ? rawStoryCmtExp
          : 'auto';

        const rawFilter = parsed['homeFilter'];
        if (rawFilter !== undefined && rawFilter !== null && typeof rawFilter === 'object') {
          const fObj = rawFilter as HomeFilterConfig;
          const fd: HomeFilterConfig = defaultHomeFilterConfig();
          out.homeFilter = {
            enabled: typeof fObj.enabled === 'boolean' ? fObj.enabled : fd.enabled,
            strictMode: typeof fObj.strictMode === 'boolean' ? fObj.strictMode : fd.strictMode,
            presetTier: typeof fObj.presetTier === 'string' ? fObj.presetTier : fd.presetTier,
            minViews: typeof fObj.minViews === 'number' ? fObj.minViews : fd.minViews,
            minLikeRatePct: typeof fObj.minLikeRatePct === 'number' ? fObj.minLikeRatePct : fd.minLikeRatePct,
            minDurationSec: typeof fObj.minDurationSec === 'number' ? fObj.minDurationSec : fd.minDurationSec,
            maxDurationSec: typeof fObj.maxDurationSec === 'number' ? fObj.maxDurationSec : fd.maxDurationSec,
            maxPubAgeDays: typeof fObj.maxPubAgeDays === 'number' ? fObj.maxPubAgeDays : fd.maxPubAgeDays,
            blockedUps: Array.isArray(fObj.blockedUps) ? fObj.blockedUps : [],
            whitelistUps: Array.isArray(fObj.whitelistUps) ? fObj.whitelistUps : [],
            onlyUps: Array.isArray(fObj.onlyUps) ? fObj.onlyUps : [],
            blockedKeywords: Array.isArray(fObj.blockedKeywords) ? fObj.blockedKeywords : [],
            onlyKeywords: Array.isArray(fObj.onlyKeywords) ? fObj.onlyKeywords : [],
            blockedZones: Array.isArray(fObj.blockedZones) ? fObj.blockedZones : [],
            onlyZones: Array.isArray(fObj.onlyZones) ? fObj.onlyZones : [],
            applyToHot: typeof fObj.applyToHot === 'boolean' ? fObj.applyToHot : fd.applyToHot,
            applyToRank: typeof fObj.applyToRank === 'boolean' ? fObj.applyToRank : fd.applyToRank,
            applyToRelated: typeof fObj.applyToRelated === 'boolean' ? fObj.applyToRelated : fd.applyToRelated,
            applyToSearch: typeof fObj.applyToSearch === 'boolean' ? fObj.applyToSearch : fd.applyToSearch,
            blockChargeOnly: typeof fObj.blockChargeOnly === 'boolean' ? fObj.blockChargeOnly : fd.blockChargeOnly,
            exemptFollowedUps: typeof fObj.exemptFollowedUps === 'boolean' ? fObj.exemptFollowedUps : fd.exemptFollowedUps,
            activeProfileId: typeof fObj.activeProfileId === 'string' ? fObj.activeProfileId : '',
            savedProfiles: Array.isArray(fObj.savedProfiles) ? fObj.savedProfiles : []
          };
        }

        const rawDynLayout: string = mergeStr('dynLayout', def.dynLayout);
        out.dynLayout = (rawDynLayout === 'list' || rawDynLayout === 'grid2' || rawDynLayout === 'grid3' || rawDynLayout === 'large')
          ? rawDynLayout
          : '';
        out.dynShowUpBar = mergeBool('dynShowUpBar', def.dynShowUpBar);
        out.dynSwipeDirectSwitch = mergeBool('dynSwipeDirectSwitch', def.dynSwipeDirectSwitch);
        out.blockGoodsDyn = mergeBool('blockGoodsDyn', def.blockGoodsDyn);
        out.blockChargeDyn = mergeBool('blockChargeDyn', def.blockChargeDyn);
        out.blockDynVideo = mergeBool('blockDynVideo', def.blockDynVideo);
        const rawDynKws = parsed['dynBlockedKeywords'];
        if (Array.isArray(rawDynKws)) {
          const cleanDyn: string[] = [];
          for (let i = 0; i < rawDynKws.length; i++) {
            const s: string = String(rawDynKws[i] ?? '').trim();
            if (s !== '' && cleanDyn.indexOf(s) < 0) {
              cleanDyn.push(s);
            }
          }
          out.dynBlockedKeywords = cleanDyn;
        }
        out.blockGoodsComment = mergeBool('blockGoodsComment', def.blockGoodsComment);
        out.replyMinLevel = Math.max(0, Math.min(6, Math.floor(mergeNum('replyMinLevel', def.replyMinLevel))));
        const rawReplyKws = parsed['replyBlockedKeywords'];
        if (Array.isArray(rawReplyKws)) {
          const cleanRep: string[] = [];
          for (let i = 0; i < rawReplyKws.length; i++) {
            const s: string = String(rawReplyKws[i] ?? '').trim();
            if (s !== '' && cleanRep.indexOf(s) < 0) {
              cleanRep.push(s);
            }
          }
          out.replyBlockedKeywords = cleanRep;
        }
        out.exemptUpOwnerComment = mergeBool('exemptUpOwnerComment', def.exemptUpOwnerComment);
        out.exemptUpLikedComment = mergeBool('exemptUpLikedComment', def.exemptUpLikedComment);
        out.exemptUpRepliedComment = mergeBool('exemptUpRepliedComment', def.exemptUpRepliedComment);
        out.exemptTopComment = mergeBool('exemptTopComment', def.exemptTopComment);
        out.blockAtOnlyComment = mergeBool('blockAtOnlyComment', def.blockAtOnlyComment);
        out.commentFoldLines = Math.max(0, Math.min(20, Math.floor(mergeNum('commentFoldLines', def.commentFoldLines))));
        out.subReplyShowRoot = mergeBool('subReplyShowRoot', def.subReplyShowRoot);
        out.defaultCommentSort = mergeNum('defaultCommentSort', def.defaultCommentSort);
        out.hideVideoComments = mergeBool('hideVideoComments', def.hideVideoComments);
        out.hideBangumiComments = mergeBool('hideBangumiComments', def.hideBangumiComments);
        out.swapCommentLikeDislike = mergeBool('swapCommentLikeDislike', def.swapCommentLikeDislike);
        out.commentEnterToSend = mergeBool('commentEnterToSend', def.commentEnterToSend);
        out.subReplySortMode = mergeNum('subReplySortMode', def.subReplySortMode);
        const rawAiCmtMode: string = mergeStr('aiCommentFilterMode', def.aiCommentFilterMode);
        out.aiCommentFilterMode = (rawAiCmtMode === 'off' || rawAiCmtMode === 'fold' || rawAiCmtMode === 'tag' || rawAiCmtMode === 'hide')
          ? rawAiCmtMode
          : def.aiCommentFilterMode;
        const rawAiEngine: string = mergeStr('aiCommentEngine', def.aiCommentEngine);
        out.aiCommentEngine = (rawAiEngine === 'smart' || rawAiEngine === 'dafeiyu' || rawAiEngine === 'both')
          ? rawAiEngine
          : def.aiCommentEngine;
        out.aiCommentThreshold = Math.max(20, Math.min(95, Math.round(mergeNum('aiCommentThreshold', def.aiCommentThreshold))));
        out.aiCommentAvatarScan = mergeBool('aiCommentAvatarScan', def.aiCommentAvatarScan);
        const rawDfyTier: string = mergeStr('dafeiyuTier', def.dafeiyuTier);
        out.dafeiyuTier = (rawDfyTier === 'cup' || rawDfyTier === 'standard' || rawDfyTier === 'kill' || rawDfyTier === 'atonly')
          ? rawDfyTier
          : def.dafeiyuTier;
        const rawDfySub: string = mergeStr('dafeiyuSubMode', def.dafeiyuSubMode);
        out.dafeiyuSubMode = (rawDfySub === 'only' || rawDfySub === 'whole' || rawDfySub === 'none')
          ? rawDfySub
          : def.dafeiyuSubMode;
        const rawDfyWords = parsed['dafeiyuWords'];
        if (Array.isArray(rawDfyWords)) {
          const cleanDfyWords: string[] = [];
          const seenW: Set<string> = new Set<string>();
          for (let i = 0; i < rawDfyWords.length && cleanDfyWords.length < 1000; i++) {
            const w: string = String(rawDfyWords[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
            const lw: string = w.toLowerCase();
            if (w !== '' && !seenW.has(lw)) {
              seenW.add(lw);
              cleanDfyWords.push(w);
            }
          }
          out.dafeiyuWords = cleanDfyWords;
        }
        const rawDfyNames = parsed['dafeiyuNames'];
        if (Array.isArray(rawDfyNames)) {
          const cleanDfyNames: string[] = [];
          const seenN: Set<string> = new Set<string>();
          for (let i = 0; i < rawDfyNames.length && cleanDfyNames.length < 1000; i++) {
            const n: string = String(rawDfyNames[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
            const ln: string = n.toLowerCase();
            if (n !== '' && !seenN.has(ln)) {
              seenN.add(ln);
              cleanDfyNames.push(n);
            }
          }
          out.dafeiyuNames = cleanDfyNames;
        }
        out.dafeiyuShowCount = mergeBool('dafeiyuShowCount', def.dafeiyuShowCount);
        let needPersistDafeiyuBannerOff: boolean = false;
        if (!PrefsStore.getBool('migrated_dafeiyu_banner_off_v1', false)) {
          out.dafeiyuShowCount = false;
          needPersistDafeiyuBannerOff = true;
        }

        const rawRemarks = parsed['upRemarks'];
        if (rawRemarks !== undefined && rawRemarks !== null && typeof rawRemarks === 'object' && !Array.isArray(rawRemarks)) {
          const rmObj = rawRemarks as Record<string, string>;
          const cleanRm: Record<string, string> = {};
          const rks: string[] = Object.keys(rmObj);
          for (let i = 0; i < rks.length; i++) {
            const rv: string = typeof rmObj[rks[i]] === 'string' ? rmObj[rks[i]].trim() : '';
            if (rv !== '') {
              cleanRm[rks[i]] = rv;
            }
          }
          out.upRemarks = cleanRm;
        }
        out.remarkReplaceName = mergeBool('remarkReplaceName', def.remarkReplaceName);

        out.webDavUrl = mergeStr('webDavUrl', def.webDavUrl);
        out.webDavUser = mergeStr('webDavUser', def.webDavUser);
        out.webDavPass = mergeStr('webDavPass', def.webDavPass);
        out.webDavFileName = mergeStr('webDavFileName', def.webDavFileName);
        out.webDavLastSyncAt = mergeNum('webDavLastSyncAt', def.webDavLastSyncAt);

        out.mineShowWatchLaterPreview = mergeBool('mineShowWatchLaterPreview', def.mineShowWatchLaterPreview);
        const rawMineOrder = parsed['mineCardOrder'];
        if (Array.isArray(rawMineOrder)) {
          const validOrder: string[] = [];
          const allowed: string[] = ['bento', 'history', 'watch_later', 'favorites'];
          for (let i = 0; i < rawMineOrder.length; i++) {
            const k: string = String(rawMineOrder[i] ?? '');
            if (allowed.indexOf(k) >= 0 && validOrder.indexOf(k) < 0) {
              validOrder.push(k);
            }
          }
          for (let i = 0; i < allowed.length; i++) {
            if (validOrder.indexOf(allowed[i]) < 0) {
              validOrder.push(allowed[i]);
            }
          }
          out.mineCardOrder = validOrder;
        }
        const rawMineModules = parsed['mineModules'];
        if (Array.isArray(rawMineModules)) {
          const cleanMods: string[] = [];
          for (let i = 0; i < rawMineModules.length; i++) {
            const mId: string = String(rawMineModules[i] ?? '').trim();
            if (mId !== '' && ALL_MINE_MODULES.indexOf(mId) >= 0 && cleanMods.indexOf(mId) < 0) {
              cleanMods.push(mId);
            }
          }
          out.mineModules = cleanMods;
        }

        out.hideSearchDiscover = mergeBool('hideSearchDiscover', def.hideSearchDiscover);
        out.hideSearchHot = mergeBool('hideSearchHot', def.hideSearchHot);
        out.searchBtnDirect = mergeBool('searchBtnDirect', def.searchBtnDirect);
        out.recordSearchHistory = mergeBool('recordSearchHistory', def.recordSearchHistory);
        out.showSearchSuggest = mergeBool('showSearchSuggest', def.showSearchSuggest);
        out.searchResultImmersive = mergeBool('searchResultImmersive', def.searchResultImmersive);
        out.quickFavDefault = mergeBool('quickFavDefault', def.quickFavDefault);
        out.hideMessageEntry = mergeBool('hideMessageEntry', def.hideMessageEntry);

        out.aiSummaryOn = mergeBool('aiSummaryOn', def.aiSummaryOn);
        out.aiAutoGenerate = mergeBool('aiAutoGenerate', def.aiAutoGenerate);
        out.aiPreferOfficial = mergeBool('aiPreferOfficial', def.aiPreferOfficial);
        out.aiProvider = mergeStr('aiProvider', def.aiProvider);
        out.aiBaseUrl = mergeStr('aiBaseUrl', def.aiBaseUrl);
        out.aiModel = mergeStr('aiModel', def.aiModel);
        out.aiApiKey = mergeStr('aiApiKey', def.aiApiKey);
        out.asrEnabled = mergeBool('asrEnabled', def.asrEnabled);
        out.asrAlwaysForAi = mergeBool('asrAlwaysForAi', def.asrAlwaysForAi);
        out.asrProvider = mergeStr('asrProvider', def.asrProvider);
        out.asrBaseUrl = mergeStr('asrBaseUrl', def.asrBaseUrl);
        out.asrModel = mergeStr('asrModel', def.asrModel);
        out.asrApiKey = mergeStr('asrApiKey', def.asrApiKey);

        out.openBiliLinks = mergeBool('openBiliLinks', def.openBiliLinks);
        out.exitConfirmDialog = mergeBool('exitConfirmDialog', def.exitConfirmDialog);
        out.wifiOnlyDownload = mergeBool('wifiOnlyDownload', def.wifiOnlyDownload);
        out.defaultCacheQuality = mergeNum('defaultCacheQuality', def.defaultCacheQuality);
        out.showVipBadge = mergeBool('showVipBadge', def.showVipBadge);
        out.simpleSettingsMode = mergeBool('simpleSettingsMode', def.simpleSettingsMode);
        const rawSimpleSettings = parsed['simpleSettingsVisibleIds'];
        if (Array.isArray(rawSimpleSettings)) {
          const cleanIds: string[] = [];
          for (let i = 0; i < rawSimpleSettings.length; i++) {
            const rawIdStr: string = String(rawSimpleSettings[i] ?? '').trim();
            const idStr: string = normalizeSimpleSettingId(rawIdStr);
            if (idStr !== '' && ALL_SIMPLE_SETTINGS_ITEMS.indexOf(idStr) >= 0 && cleanIds.indexOf(idStr) < 0) {
              cleanIds.push(idStr);
            }
          }
          out.simpleSettingsVisibleIds = cleanIds;
        }
        const rawSimpleMine = parsed['simpleMineVisibleIds'];
        if (Array.isArray(rawSimpleMine)) {
          const cleanMine: string[] = [];
          for (let i = 0; i < rawSimpleMine.length; i++) {
            const idStr: string = String(rawSimpleMine[i] ?? '').trim();
            if (idStr !== '' && ALL_SIMPLE_MINE_ITEMS.indexOf(idStr) >= 0 && cleanMine.indexOf(idStr) < 0) {
              cleanMine.push(idStr);
            }
          }
          out.simpleMineVisibleIds = cleanMine;
        }

        out.danmakuOn = mergeBool('danmakuOn', def.danmakuOn);
        out.danmakuOpacity = Math.max(0.15, Math.min(1.0, mergeNum('danmakuOpacity', def.danmakuOpacity)));
        out.danmakuFontScale = Math.max(0.5, Math.min(1.6, mergeNum('danmakuFontScale', def.danmakuFontScale)));
        out.danmakuArea = Math.max(0.15, Math.min(1.0, mergeNum('danmakuArea', def.danmakuArea)));
        out.danmakuSpeed = Math.max(0.5, Math.min(2.0, mergeNum('danmakuSpeed', def.danmakuSpeed)));
        out.danmakuLineHeight = Math.max(1.05, Math.min(2.2, mergeNum('danmakuLineHeight', def.danmakuLineHeight)));
        const rawStrokeStyle: string = mergeStr('danmakuStrokeStyle', def.danmakuStrokeStyle);
        out.danmakuStrokeStyle = (rawStrokeStyle === 'outline' || rawStrokeStyle === 'shadow' ||
          rawStrokeStyle === 'both' || rawStrokeStyle === 'none') ? rawStrokeStyle : def.danmakuStrokeStyle;
        out.danmakuStrokeWidth = Math.max(0.5, Math.min(3.0, mergeNum('danmakuStrokeWidth', def.danmakuStrokeWidth)));
        const rawWeight: string = mergeStr('danmakuFontWeight', def.danmakuFontWeight);
        out.danmakuFontWeight = (rawWeight === 'normal' || rawWeight === 'medium' || rawWeight === 'bold')
          ? rawWeight : def.danmakuFontWeight;
        out.danmakuTopMargin = Math.max(0, Math.min(48, Math.round(mergeNum('danmakuTopMargin', def.danmakuTopMargin))));
        const rawDensity: string = mergeStr('danmakuDensity', def.danmakuDensity);
        out.danmakuDensity = (rawDensity === 'sparse' || rawDensity === 'balanced' ||
          rawDensity === 'dense' || rawDensity === 'unlimited') ? rawDensity : def.danmakuDensity;
        out.danmakuMinWeight = Math.max(0, Math.min(10, Math.floor(mergeNum('danmakuMinWeight', def.danmakuMinWeight))));
        out.danmakuAdaptiveSize = mergeBool('danmakuAdaptiveSize', def.danmakuAdaptiveSize);
        out.danmakuUniformWhite = mergeBool('danmakuUniformWhite', def.danmakuUniformWhite);
        out.danmakuBottomAvoidSub = mergeBool('danmakuBottomAvoidSub', def.danmakuBottomAvoidSub);
        out.danmakuLiveShowUser = mergeBool('danmakuLiveShowUser', def.danmakuLiveShowUser);
        const rawLiveArea: number = mergeNum('danmakuLiveArea', def.danmakuLiveArea);
        out.danmakuLiveArea = rawLiveArea <= 0 ? 0 : Math.max(0.15, Math.min(1.0, rawLiveArea));
        out.danmakuLiveChatFontSize = Math.max(11, Math.min(18, Math.round(mergeNum('danmakuLiveChatFontSize', def.danmakuLiveChatFontSize))));
        out.danmakuLiveShowMedal = mergeBool('danmakuLiveShowMedal', def.danmakuLiveShowMedal);
        out.danmakuLiveShowScBanner = mergeBool('danmakuLiveShowScBanner', def.danmakuLiveShowScBanner);
        out.danmakuClickEnabled = mergeBool('danmakuClickEnabled', def.danmakuClickEnabled);
        out.danmakuHighEnergyMode = mergeStr('danmakuHighEnergyMode', def.danmakuHighEnergyMode);
        out.pipHideDanmaku = mergeBool('pipHideDanmaku', def.pipHideDanmaku);
        out.danmakuBlockScroll = mergeBool('danmakuBlockScroll', def.danmakuBlockScroll);
        out.danmakuBlockTop = mergeBool('danmakuBlockTop', def.danmakuBlockTop);
        out.danmakuBlockBottom = mergeBool('danmakuBlockBottom', def.danmakuBlockBottom);
        out.danmakuBlockColor = mergeBool('danmakuBlockColor', def.danmakuBlockColor);
        out.danmakuMergeDup = mergeBool('danmakuMergeDup', def.danmakuMergeDup);
        out.danmakuMergeScaleOn = mergeBool('danmakuMergeScaleOn', def.danmakuMergeScaleOn);
        out.danmakuMergeThreshold = Math.max(2, Math.min(20, Math.floor(mergeNum('danmakuMergeThreshold', def.danmakuMergeThreshold))));
        out.danmakuMergeRate = Math.max(0.05, Math.min(0.6, mergeNum('danmakuMergeRate', def.danmakuMergeRate)));
        out.danmakuGaussianCurve = mergeBool('danmakuGaussianCurve', def.danmakuGaussianCurve);
        const rawDmWords = parsed['danmakuBlockedWords'];
        if (Array.isArray(rawDmWords)) {
          const cleanWords: string[] = [];
          for (let i = 0; i < rawDmWords.length; i++) {
            const w: string = String(rawDmWords[i] ?? '').trim();
            if (w !== '' && cleanWords.indexOf(w) < 0) {
              cleanWords.push(w);
            }
          }
          out.danmakuBlockedWords = cleanWords;
        }
        const rawDmHashes = parsed['danmakuBlockedHashes'];
        if (Array.isArray(rawDmHashes)) {
          const cleanHashes: string[] = [];
          for (let i = 0; i < rawDmHashes.length; i++) {
            const h: string = String(rawDmHashes[i] ?? '').trim();
            if (h !== '' && cleanHashes.indexOf(h) < 0) {
              cleanHashes.push(h);
            }
          }
          out.danmakuBlockedHashes = cleanHashes;
        }

        out.subtitleOn = mergeBool('subtitleOn', def.subtitleOn);
        out.subtitlePref = mergeStr('subtitlePref', def.subtitlePref);
        out.subtitleFontSize = mergeNum('subtitleFontSize', def.subtitleFontSize);
        out.secondarySubFontSize = mergeNum('secondarySubFontSize', def.secondarySubFontSize);
        out.secondarySubOpacity = mergeNum('secondarySubOpacity', def.secondarySubOpacity);
        out.subtitleSpacing = mergeNum('subtitleSpacing', def.subtitleSpacing);
        out.playLoopMode = mergeStr('playLoopMode', def.playLoopMode);
        out.incognitoMode = mergeBool('incognitoMode', def.incognitoMode);
        out.guestRcmdMode = mergeBool('guestRcmdMode', def.guestRcmdMode);
        out.skipBangumiOpEd = mergeBool('skipBangumiOpEd', def.skipBangumiOpEd);
        out.aiThinkingEffort = mergeStr('aiThinkingEffort', def.aiThinkingEffort);
        const rawPresets = parsed['aiPromptPresets'];
        if (Array.isArray(rawPresets) && rawPresets.length > 0) {
          const cleanP: string[] = [];
          for (let i = 0; i < rawPresets.length; i++) {
            const ps: string = String(rawPresets[i] ?? '').trim();
            if (ps !== '') {
              cleanP.push(ps);
            }
          }
          if (cleanP.length > 0) {
            out.aiPromptPresets = cleanP;
          }
        }
        if (needPersistDafeiyuBannerOff) {
          PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
          PrefsStore.putStr(SETTINGS_JSON_KEY, JSON.stringify(out));
          PrefsStore.flushPrefSync();
        }
        return out;
      } catch (_e) {
      }
    }

    // 新装首次启动标记迁移完成，避免用户后续手动开启浮窗在下次重启被误重置
    if (!PrefsStore.getBool('migrated_dafeiyu_banner_off_v1', false)) {
      PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
    }

    // 兼容旧版单键迁移
    const legacyCols: number = PrefsStore.getNum('homeColumns', def.homeColumns);
    def.homeColumns = legacyCols === 1 ? 1 : (legacyCols === 3 ? 3 : 2);
    def.homeLayout = def.homeColumns === 1 ? 'list' : (def.homeColumns === 3 ? 'grid3' : 'grid2');
    def.themeMode = PrefsStore.getStr('themeMode', def.themeMode);
    def.accentId = PrefsStore.getStr('accentId', def.accentId);
    def.hdsOn = PrefsStore.getBool('hdsOn', def.hdsOn);
    def.materialQuality = def.hdsOn ? 'exquisite' : 'smooth';
    def.motionMode = PrefsStore.getStr('motionMode', def.motionMode);
    def.haptics = PrefsStore.getBool('haptics', def.haptics);
    return def;
  }

  static settings(): AppSettings {
    return PrefsStore.cachedSettings;
  }

  /** 确保已生成并持久化 ≥30 字符的空降助手私人用户 ID（首次提交/投票/查看时按需初始化） */
  static ensureSponsorUserId(): string {
    const cur: string = PrefsStore.cachedSettings.sponsorUserId.trim();
    if (isValidSponsorUserId(cur)) {
      return cur;
    }
    const gen: string = generateSponsorUserId();
    const s: AppSettings = PrefsStore.settings();
    s.sponsorUserId = gen;
    PrefsStore.saveSettings(s);
    return gen;
  }

  static saveSettings(next: AppSettings): void {
    next.hdsOn = next.materialQuality !== 'smooth';
    next.dockGlassStrength = normalizeDockGlassStrength(next.dockGlassStrength);
    const dockNorm: NormalizedDockLayout = next.dockCustomVersion >= DOCK_CUSTOM_VERSION_CURRENT
      ? normalizeDockLayoutV2(
        next.dockCapsuleItems,
        next.dockBottomSlots,
        next.dockTopItems,
        next.dockLabelMode,
        next.dockBarAlign
      )
      : migrateLegacyDockToV2(
        next.dockCapsuleItems,
        next.dockSlotOrder,
        next.dockSearchPos,
        next.dockStoryPos,
        next.dockBarAlign
      );
    next.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
    next.dockCapsuleItems = dockNorm.capsuleItems;
    next.dockBottomSlots = dockNorm.bottomSlots;
    next.dockTopItems = dockNorm.topItems;
    next.dockLabelMode = dockNorm.labelMode;
    next.dockBarAlign = dockNorm.barAlign;
    next.dockSearchPos = dockNorm.searchPos;
    next.dockStoryPos = dockNorm.storyPos;
    next.dockSlotOrder = dockNorm.slotOrder;
    if (next.dockCustomOn) {
      next.listenEntryOn = isDockItemPlacedAnywhere('listen', next.dockCapsuleItems, next.dockBottomSlots, next.dockTopItems);
      next.storyEntryOn = isDockItemPlacedAnywhere('story', next.dockCapsuleItems, next.dockBottomSlots, next.dockTopItems);
      if (next.dockBarAlign === 'center' || next.dockBarAlign === 'split') {
        next.dockLayout = next.dockBarAlign;
      }
    }
    next.fontScale = normalizeFontScale(next.fontScale);
    next.uiScale = normalizeUiScale(next.uiScale);
    next.homeColumns = next.homeLayout === 'grid3' ? 3 : (next.homeLayout === 'grid2' ? 2 : 1);
    next.defaultQuality = next.wifiQuality;
    next.reduceMotion = next.motionMode === MOTION_CLASSIC;
    next.autoStoryForPortraitVideo = next.storyAutoVertical;
    if (!next.storyTwoFingerImmersive) {
      next.storyHideImmersiveBtn = false;
    }
    if (next.speedLockUnlockMode !== 'slide_up' && next.speedLockUnlockMode !== 'slide_down') {
      next.speedLockUnlockMode = 'long_press';
    }
    if (next.fullscreenClockMode !== 'controls_only' && next.fullscreenClockMode !== 'always') {
      next.fullscreenClockMode = 'off';
    }
    if (!next.fullscreenClockShowTime && !next.fullscreenClockShowBattery && !next.fullscreenClockShowNetwork) {
      next.fullscreenClockShowTime = true;
    }
    next.itemEnterAnim = Motion.normalizeItemEnterAnim(next.itemEnterAnim);
    next.topBarMaskStyle = normalizeTopBarMaskStyle(next.topBarMaskStyle);
    next.topBarGlassMask = next.topBarMaskStyle !== 'none';
    next.topBarGlassMaskMigratedV2 = true;
    next.sponsorBlockServer = normalizeSponsorServer(next.sponsorBlockServer);
    next.sponsorUserId = next.sponsorUserId.trim();
    SponsorBlockApi.setServerUrl(next.sponsorBlockServer);
    const serialized: string = JSON.stringify(next);
    // 生成全新对象引用，确保所有页面 `@State cfg = PrefsStore.settings()` 严格触发 ArkUI 状态刷新
    try {
      PrefsStore.cachedSettings = JSON.parse(serialized) as AppSettings;
    } catch (_e) {
      PrefsStore.cachedSettings = next;
    }
    PrefsStore.putBool('migrated_dafeiyu_banner_off_v1', true);
    PrefsStore.putStr(SETTINGS_JSON_KEY, serialized);
    PrefsStore.flushPrefSync();
    PrefsStore.syncRuntimeAppStorage(PrefsStore.cachedSettings);
  }

  static setCommentEnterToSend(sendOnEnter: boolean): void {
    const s: AppSettings = PrefsStore.settings();
    if (s.commentEnterToSend === sendOnEnter) {
      AppStorage.setOrCreate('commentEnterToSend', sendOnEnter);
      return;
    }
    s.commentEnterToSend = sendOnEnter;
    PrefsStore.saveSettings(s);
  }

  /** 将全部影响全局 UI 的设置实时广播至 AppStorage，免重启秒生效 */
  static syncRuntimeAppStorage(cfg: AppSettings): void {
    Haptics.enabled = cfg.haptics;
    DisplayScale.syncFromSettings(cfg.fontScale, cfg.uiScale);
    AppStorage.setOrCreate('fontScale', cfg.fontScale);
    AppStorage.setOrCreate('uiScale', cfg.uiScale);
    AppStorage.setOrCreate('hdsOn', cfg.hdsOn);
    AppStorage.setOrCreate('materialQuality', cfg.materialQuality);
    AppStorage.setOrCreate('dockGlassStrength', normalizeDockGlassStrength(cfg.dockGlassStrength));
    AppStorage.setOrCreate('motionMode', cfg.motionMode);
    AppStorage.setOrCreate('longTakeTransitionOn', cfg.longTakeTransitionOn);
    AppStorage.setOrCreate('itemEnterAnim', Motion.normalizeItemEnterAnim(cfg.itemEnterAnim));
    AppStorage.setOrCreate('homeLayout', cfg.homeLayout);
    AppStorage.setOrCreate('homeColumns', cfg.homeColumns);
    AppStorage.setOrCreate('homeSwipeMode', cfg.homeSwipeMode);
    AppStorage.setOrCreate('topBarWidth', cfg.topBarWidth);
    AppStorage.setOrCreate('topBarAutoHide', cfg.topBarAutoHide);
    if (!cfg.topBarAutoHide) {
      AppStorage.setOrCreate('topBarHidden', false);
    }
    AppStorage.setOrCreate('dockWidth', cfg.dockWidth);
    AppStorage.setOrCreate('dockLayout', cfg.dockLayout);
    AppStorage.setOrCreate('dockAutoHide', cfg.dockAutoHide);
    const dockNorm: NormalizedDockLayout = normalizeDockLayoutV2(
      cfg.dockCapsuleItems,
      cfg.dockBottomSlots,
      cfg.dockTopItems,
      cfg.dockLabelMode,
      cfg.dockBarAlign
    );
    AppStorage.setOrCreate('dockCustomOn', cfg.dockCustomOn);
    AppStorage.setOrCreate('dockSearchPos', dockNorm.searchPos);
    AppStorage.setOrCreate('dockStoryPos', dockNorm.storyPos);
    AppStorage.setOrCreate('dockBarAlign', dockNorm.barAlign);
    AppStorage.setOrCreate('dockCapsuleItemsKey', dockNorm.capsuleItems.join(','));
    AppStorage.setOrCreate('dockSlotOrderKey', dockNorm.slotOrder.join(','));
    AppStorage.setOrCreate('dockBottomSlotsKey', dockNorm.bottomSlots.join(','));
    AppStorage.setOrCreate('dockTopItemsKey', dockNorm.topItems.join(','));
    AppStorage.setOrCreate('dockLabelMode', dockNorm.labelMode);
    AppStorage.setOrCreate('dockCustomSmartGrip', cfg.dockCustomSmartGrip);
    if (!cfg.dockAutoHide) {
      AppStorage.setOrCreate('dockHidden', false);
    }
    AppStorage.setOrCreate('storyEntryOn', cfg.storyEntryOn);
    AppStorage.setOrCreate('swapSearchStoryBtn', cfg.swapSearchStoryBtn);
    AppStorage.setOrCreate('listenEntryOn', cfg.listenEntryOn);
    AppStorage.setOrCreate('audioQualityPref', cfg.audioQualityPref);
    AppStorage.setOrCreate('immersiveCoverOn', cfg.immersiveCoverOn);
    AppStorage.setOrCreate('immersiveCoverAutoPlay', cfg.immersiveCoverAutoPlay);
    AppStorage.setOrCreate('dynLayout', cfg.dynLayout);
    AppStorage.setOrCreate('dynShowUpBar', cfg.dynShowUpBar);
    AppStorage.setOrCreate('dynSwipeDirectSwitch', cfg.dynSwipeDirectSwitch);
    AppStorage.setOrCreate('showVipBadge', cfg.showVipBadge);
    AppStorage.setOrCreate('simpleSettingsMode', cfg.simpleSettingsMode);
    AppStorage.setOrCreate('simpleMineShowMessage', cfg.simpleMineVisibleIds.indexOf('mine_message') >= 0);
    AppStorage.setOrCreate('showRcmdReason', cfg.showRcmdReason);
    AppStorage.setOrCreate('showAiContentLabel', cfg.showAiContentLabel);
    AppStorage.setOrCreate('pureBlackDark', cfg.pureBlackDark);
    AppStorage.setOrCreate('darkCoverDim', cfg.darkCoverDim);
    const resolvedMaskStyle: TopBarMaskStyle = normalizeTopBarMaskStyle(cfg.topBarMaskStyle);
    AppStorage.setOrCreate('topBarMaskStyle', resolvedMaskStyle);
    AppStorage.setOrCreate('topBarGlassMask', resolvedMaskStyle !== 'none');
    AppStorage.setOrCreate('upSpaceImmersive', cfg.upSpaceImmersive);
    AppStorage.setOrCreate('playerPanelImmersive', cfg.playerPanelImmersive);
    AppStorage.setOrCreate('playerControlsImmersive', cfg.playerControlsImmersive);
    AppStorage.setOrCreate('playerBottomDualColumn', cfg.playerBottomDualColumn);
    AppStorage.setOrCreate('centerPlayBtn', cfg.centerPlayBtn);
    AppStorage.setOrCreate('doubleTapSilentPause', cfg.doubleTapSilentPause);
    AppStorage.setOrCreate('hiddenBottomProgress', cfg.hiddenBottomProgress);
    AppStorage.setOrCreate('hidePlayerProgressBar', cfg.hidePlayerProgressBar);
    AppStorage.setOrCreate('portraitFsProgressPos', cfg.portraitFsProgressPos === 'safe' ? 'safe' : 'bottom');
    AppStorage.setOrCreate('playerControlBarStyle', cfg.playerControlBarStyle === 'classic' ? 'classic' : 'clean');
    AppStorage.setOrCreate(
      'fullscreenClockMode',
      (cfg.fullscreenClockMode === 'controls_only' || cfg.fullscreenClockMode === 'always') ? cfg.fullscreenClockMode : 'off'
    );
    const fsShowTime: boolean = (!cfg.fullscreenClockShowTime && !cfg.fullscreenClockShowBattery && !cfg.fullscreenClockShowNetwork)
      ? true
      : cfg.fullscreenClockShowTime;
    AppStorage.setOrCreate('fullscreenClockShowTime', fsShowTime);
    AppStorage.setOrCreate('fullscreenClockShowBattery', cfg.fullscreenClockShowBattery);
    AppStorage.setOrCreate('fullscreenClockShowNetwork', cfg.fullscreenClockShowNetwork);
    AppStorage.setOrCreate('hideSearchDiscover', cfg.hideSearchDiscover);
    AppStorage.setOrCreate('hideSearchHot', cfg.hideSearchHot);
    AppStorage.setOrCreate('autoStoryForPortraitVideo', cfg.storyAutoVertical);
    AppStorage.setOrCreate('storyAutoVertical', cfg.storyAutoVertical);
    AppStorage.setOrCreate('storyTwoFingerImmersive', cfg.storyTwoFingerImmersive);
    AppStorage.setOrCreate('storyHideImmersiveBtn', cfg.storyTwoFingerImmersive && cfg.storyHideImmersiveBtn);
    AppStorage.setOrCreate('hideMessageEntry', cfg.hideMessageEntry);
    AppStorage.setOrCreate('searchResultImmersive', cfg.searchResultImmersive);
    AppStorage.setOrCreate('aiCommentFilterMode', cfg.aiCommentFilterMode);
    AppStorage.setOrCreate('aiCommentEngine', cfg.aiCommentEngine);
    AppStorage.setOrCreate('aiCommentThreshold', cfg.aiCommentThreshold);
    AppStorage.setOrCreate('aiCommentAvatarScan', cfg.aiCommentAvatarScan);
    AppStorage.setOrCreate('dafeiyuTier', cfg.dafeiyuTier);
    AppStorage.setOrCreate('dafeiyuSubMode', cfg.dafeiyuSubMode);
    AppStorage.setOrCreate('dafeiyuShowCount', cfg.dafeiyuShowCount);
    AppStorage.setOrCreate('commentEnterToSend', cfg.commentEnterToSend);
    const nextRev: number = Math.max(Date.now(), PrefsStore.lastSettingsRev + 1);
    PrefsStore.lastSettingsRev = nextRev;
    AppStorage.setOrCreate('upRemarkRev', nextRev);
    AppStorage.setOrCreate('settingsRev', nextRev);
  }

  // ===================== Cookie & WBI =====================

  static isExplicitLogout(): boolean {
    const flag: string = PrefsStore.getAuthStr('auth_logged_out', '');
    if (flag === '1') {
      return true;
    }
    if (flag === '0') {
      return false;
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    return bak !== null && bak.explicitLogout === true;
  }

  static markExplicitLogout(flag: boolean): void {
    PrefsStore.putAuthStr('auth_logged_out', flag ? '1' : '0');
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const rawCookies: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    const cookiesObj: Record<string, string> = {};
    const keys: string[] = Object.keys(rawCookies);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (flag && (k === 'SESSDATA' || k === 'bili_jct' || k === 'DedeUserID' || k === 'DedeUserID__ckMd5' || k === 'sid')) {
        continue;
      }
      cookiesObj[k] = rawCookies[k];
    }
    if (flag) {
      PrefsStore.putAuthStr('cached_profile_v1', '');
      PrefsStore.putAuthStr('bili_refresh_token', '');
      PrefsStore.writeAuthBackupFile(cookiesObj, true, undefined, null, '');
    } else {
      PrefsStore.writeAuthBackupFile(cookiesObj, false);
    }
  }

  static loadCookiesMap(): Map<string, string> {
    const map: Map<string, string> = new Map<string, string>();
    let recoveredFromFallback: boolean = false;
    const explicitOut: boolean = PrefsStore.isExplicitLogout();

    // 1. 优先读取独立隔离的认证库（避免受业务缓存高频异步 flush 干扰）
    const authRaw: string = PrefsStore.getAuthStr('bili_cookies', '');
    PrefsStore.parseCookiesJsonInto(authRaw, map);

    // 2. 兜底读取原子落盘备份文件 bili_auth_v1.json
    const hasSess = (): boolean => {
      const s: string | undefined = map.get('SESSDATA');
      return s !== undefined && s.trim() !== '' && s.trim().toLowerCase() !== 'deleted';
    };
    if (!hasSess()) {
      const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
      if (bak !== null && bak.cookies !== undefined && typeof bak.cookies === 'object') {
        const ks: string[] = Object.keys(bak.cookies);
        for (let i = 0; i < ks.length; i++) {
          const k: string = ks[i];
          const v: string = bak.cookies[k];
          if (typeof v === 'string' && v !== '') {
            if (!explicitOut || (k !== 'SESSDATA' && k !== 'bili_jct' && k !== 'DedeUserID' && k !== 'DedeUserID__ckMd5')) {
              map.set(k, k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v);
            }
          }
        }
        if (hasSess()) {
          recoveredFromFallback = true;
        }
      }
    }

    // 3. 兼容老版本 balabala_cfg 中的 bili_cookies（无缝迁移升级）
    if (!hasSess()) {
      const legacyRaw: string = PrefsStore.getStr('bili_cookies', '');
      const legacyMap: Map<string, string> = new Map<string, string>();
      PrefsStore.parseCookiesJsonInto(legacyRaw, legacyMap);
      legacyMap.forEach((v: string, k: string) => {
        if (!map.has(k) || map.get(k) === '') {
          if (!explicitOut || (k !== 'SESSDATA' && k !== 'bili_jct' && k !== 'DedeUserID' && k !== 'DedeUserID__ckMd5')) {
            map.set(k, v);
          }
        }
      });
      if (hasSess()) {
        recoveredFromFallback = true;
      }
    }

    // 4. 非主动退出场景下，若主凭据异常丢失但已保存账号列表完整，自动静默恢复最近账号
    if (!hasSess() && !explicitOut) {
      const saved: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
      if (saved.length > 0 && saved[0].cookieStr !== '') {
        PrefsStore.parseCookieHeaderInto(saved[0].cookieStr, map);
        if (hasSess()) {
          recoveredFromFallback = true;
        }
      }
    }

    // 检查是否需要把历史含原始逗号的 SESSDATA 规范化或回写至独立认证库
    const curSess: string | undefined = map.get('SESSDATA');
    if (curSess !== undefined && authRaw.indexOf(',') >= 0 && curSess.indexOf('%2C') >= 0) {
      recoveredFromFallback = true;
    }
    if (recoveredFromFallback || (authRaw === '' && map.size > 0)) {
      PrefsStore.saveCookiesMap(map);
    }
    return map;
  }

  static saveCookiesMap(map: Map<string, string>): void {
    const obj: Record<string, string> = {};
    let hasSess: boolean = false;
    map.forEach((v: string, k: string) => {
      if (v !== '') {
        const cleanVal: string = k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v;
        obj[k] = cleanVal;
        if (k === 'SESSDATA' && cleanVal.trim() !== '' && cleanVal.trim().toLowerCase() !== 'deleted') {
          hasSess = true;
        }
      }
    });
    const json: string = JSON.stringify(obj);
    if (hasSess) {
      PrefsStore.putAuthStr('auth_logged_out', '0');
    }
    PrefsStore.putAuthStr('bili_cookies', json);
    PrefsStore.writeAuthBackupFile(obj, hasSess ? false : PrefsStore.isExplicitLogout());
    PrefsStore.putStr('bili_cookies', json);
  }

  static loadCachedProfile(): AccountProfile | null {
    let raw: string = PrefsStore.getAuthStr('cached_profile_v1', '');
    if (raw !== '') {
      try {
        const p = JSON.parse(raw) as AccountProfile;
        if (p !== null && typeof p === 'object' && p.isLogin === true && p.mid > 0) {
          return p;
        }
      } catch (_e) {
      }
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (bak !== null && bak.cachedProfile !== undefined && bak.cachedProfile.isLogin === true && bak.cachedProfile.mid > 0) {
      return bak.cachedProfile;
    }
    return null;
  }

  static saveCachedProfile(profile: AccountProfile): void {
    if (!profile.isLogin || profile.mid <= 0) {
      return;
    }
    PrefsStore.putAuthStr('cached_profile_v1', JSON.stringify(profile));
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, false, undefined, profile);
  }

  static clearCachedProfile(): void {
    PrefsStore.putAuthStr('cached_profile_v1', '');
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (existing !== null) {
      const cookiesObj: Record<string, string> = existing.cookies !== undefined ? existing.cookies : {};
      PrefsStore.writeAuthBackupFile(cookiesObj, existing.explicitLogout === true, undefined, null);
    }
  }

  static saveRefreshToken(token: string): void {
    const clean: string = token.trim();
    if (clean === '') {
      return;
    }
    PrefsStore.putAuthStr('bili_refresh_token', clean);
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, false, undefined, undefined, clean);
  }

  static loadRefreshToken(): string {
    const v: string = PrefsStore.getAuthStr('bili_refresh_token', '');
    if (v !== '') {
      return v;
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    return bak !== null && typeof bak.refreshToken === 'string' ? bak.refreshToken : '';
  }

  static loadAppAccessKey(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    if (savedMid !== String(mid)) {
      return '';
    }
    return PrefsStore.getAuthStr('bili_app_ak', '').trim();
  }

  static loadAppAccessKeyIssuer(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const savedMid: string = PrefsStore.getAuthStr('bili_app_ak_mid', '');
    if (savedMid !== String(mid)) {
      return '';
    }
    return PrefsStore.getAuthStr('bili_app_ak_appkey', '').trim();
  }

  static saveAppAccessKey(mid: number, accessKey: string, issuerAppKey: string = ''): void {
    const clean: string = accessKey.trim();
    if (mid <= 0 || clean === '') {
      return;
    }
    PrefsStore.putAuthStr('bili_app_ak_mid', String(mid));
    PrefsStore.putAuthStr('bili_app_ak', clean);
    PrefsStore.putAuthStr('bili_app_ak_appkey', issuerAppKey.trim());
  }

  static clearAppAccessKey(): void {
    PrefsStore.putAuthStr('bili_app_ak_mid', '');
    PrefsStore.putAuthStr('bili_app_ak', '');
    PrefsStore.putAuthStr('bili_app_ak_appkey', '');
  }

  static loadAppBuvid(): string {
    return PrefsStore.getStr('bili_app_buvid_v1', '').trim();
  }

  static saveAppBuvid(buvid: string): void {
    const clean: string = buvid.trim();
    if (clean !== '') {
      PrefsStore.putStr('bili_app_buvid_v1', clean);
    }
  }

  static loadWbiKey(): string {
    const dayStr: string = PrefsStore.getStr('wbi_day', '');
    const today: string = new Date().toDateString();
    if (dayStr !== today) {
      return '';
    }
    return PrefsStore.getStr('wbi_mixin', '');
  }

  static saveWbiKey(mixin: string): void {
    PrefsStore.putStr('wbi_day', new Date().toDateString());
    PrefsStore.putStr('wbi_mixin', mixin);
  }

  // ===================== 首页冷启动快照 =====================

  static loadHomeSnapshot(expectedContextKey?: string): VideoCardItem[] {
    const savedCtx: string = PrefsStore.cachedHomeSnap !== null
      ? PrefsStore.cachedHomeSnapCtx
      : PrefsStore.getStr('home_rcmd_snap_ctx', '');
    if (expectedContextKey !== undefined && expectedContextKey !== '') {
      if (savedCtx !== expectedContextKey) {
        return [];
      }
    }
    if (PrefsStore.cachedHomeSnap !== null) {
      return PrefsStore.cachedHomeSnap.slice();
    }
    const raw: string = PrefsStore.getStr('home_rcmd_snap', '');
    if (raw === '') {
      PrefsStore.cachedHomeSnap = [];
      PrefsStore.cachedHomeSnapCtx = savedCtx;
      return [];
    }
    try {
      const arr = JSON.parse(raw) as VideoCardItem[];
      const out: VideoCardItem[] = Array.isArray(arr) ? arr : [];
      PrefsStore.cachedHomeSnap = out;
      PrefsStore.cachedHomeSnapCtx = savedCtx;
      return out.slice();
    } catch (_e) {
      return [];
    }
  }

  static saveHomeSnapshot(items: VideoCardItem[], contextKey?: string): void {
    const trimmed: VideoCardItem[] = items.slice(0, 24);
    const nextCtx: string = trimmed.length === 0
      ? ''
      : (contextKey !== undefined ? contextKey : PrefsStore.cachedHomeSnapCtx);
    PrefsStore.cachedHomeSnap = trimmed;
    PrefsStore.cachedHomeSnapCtx = nextCtx;
    if (PrefsStore.pref === null) {
      return;
    }
    try {
      PrefsStore.pref.putSync('home_rcmd_snap', JSON.stringify(trimmed));
      if (trimmed.length === 0 || contextKey !== undefined) {
        PrefsStore.pref.putSync('home_rcmd_snap_ctx', nextCtx);
      }
      // 异步落盘，避免首页下拉刷新/上滑预拉取期间在 UI 主线程执行阻塞式 flushSync
      void PrefsStore.pref.flush();
    } catch (_e) {
    }
  }

  // ===================== 搜索历史与屏蔽 =====================

  static loadSearchHistory(): string[] {
    const raw: string = PrefsStore.getStr('search_history', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as string[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static addSearchHistory(keyword: string): string[] {
    const kw: string = keyword.trim();
    const list: string[] = PrefsStore.loadSearchHistory();
    if (kw === '') {
      return list;
    }
    const next: string[] = [kw];
    for (let i = 0; i < list.length && next.length < 16; i++) {
      if (list[i] !== kw) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('search_history', JSON.stringify(next));
    return next;
  }

  static clearSearchHistory(): void {
    PrefsStore.putStr('search_history', '[]');
  }

  static loadBlockedMids(): number[] {
    const raw: string = PrefsStore.getStr('blocked_mids', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as number[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static addBlockedMid(mid: number): void {
    if (mid <= 0) {
      return;
    }
    const list: number[] = PrefsStore.loadBlockedMids();
    if (list.indexOf(mid) < 0) {
      list.push(mid);
      PrefsStore.putStr('blocked_mids', JSON.stringify(list));
    }
  }

  static saveBlockedMids(list: number[]): void {
    PrefsStore.putStr('blocked_mids', JSON.stringify(list));
  }

  static removeBlockedMid(mid: number): void {
    const next: number[] = PrefsStore.loadBlockedMids().filter((m: number) => m !== mid);
    PrefsStore.saveBlockedMids(next);
  }

  static loadBlockedKeywords(): string[] {
    const raw: string = PrefsStore.getStr('blocked_keywords', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as string[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveBlockedKeywords(list: string[]): void {
    PrefsStore.putStr('blocked_keywords', JSON.stringify(list));
  }

  static videoFeedbackKey(item: VideoCardItem): string {
    if (item.isLive) {
      return item.roomId > 0 ? ('live_' + String(item.roomId)) : '';
    }
    if (item.bvid !== '') {
      return item.bvid;
    }
    if (item.aid > 0) {
      return 'aid_' + String(item.aid);
    }
    return '';
  }

  private static ensureDislikedCache(): void {
    if (PrefsStore.cachedDislikedKeys !== null && PrefsStore.cachedDislikedSet !== null) {
      return;
    }
    const keys: string[] = [];
    const set: Set<string> = new Set<string>();
    const raw: string = PrefsStore.getStr('disliked_video_keys_v1', '');
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as string[];
        if (Array.isArray(arr)) {
          for (let i = 0; i < arr.length && keys.length < 500; i++) {
            const k: string = typeof arr[i] === 'string' ? arr[i].trim() : '';
            if (k !== '' && !set.has(k)) {
              set.add(k);
              keys.push(k);
            }
          }
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedDislikedKeys = keys;
    PrefsStore.cachedDislikedSet = set;
  }

  static loadDislikedVideoKeys(): string[] {
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedKeys !== null ? PrefsStore.cachedDislikedKeys.slice() : [];
  }

  static dislikedVideoCount(): number {
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedSet !== null ? PrefsStore.cachedDislikedSet.size : 0;
  }

  static isDislikedVideo(item: VideoCardItem): boolean {
    const key: string = PrefsStore.videoFeedbackKey(item);
    if (key === '') {
      return false;
    }
    PrefsStore.ensureDislikedCache();
    return PrefsStore.cachedDislikedSet !== null && PrefsStore.cachedDislikedSet.has(key);
  }

  static addDislikedVideo(item: VideoCardItem): void {
    const key: string = PrefsStore.videoFeedbackKey(item);
    if (key === '') {
      return;
    }
    PrefsStore.ensureDislikedCache();
    const list: string[] = PrefsStore.cachedDislikedKeys !== null ? PrefsStore.cachedDislikedKeys : [];
    const next: string[] = [key];
    for (let i = 0; i < list.length && next.length < 500; i++) {
      if (list[i] !== key) {
        next.push(list[i]);
      }
    }
    PrefsStore.cachedDislikedKeys = next;
    PrefsStore.cachedDislikedSet = new Set<string>(next);
    PrefsStore.putStr('disliked_video_keys_v1', JSON.stringify(next));
    AppStorage.setOrCreate('dislikedVideosTick', Date.now());
  }

  static clearDislikedVideos(): void {
    PrefsStore.cachedDislikedKeys = [];
    PrefsStore.cachedDislikedSet = new Set<string>();
    PrefsStore.putStr('disliked_video_keys_v1', '[]');
    AppStorage.setOrCreate('dislikedVideosTick', Date.now());
  }

  private static pruneRecentSeenMap(
    map: Map<string, number>,
    ttlSec: number,
    maxSize: number,
    nowSec: number
  ): boolean {
    let mutated: boolean = false;
    const minTs: number = nowSec - ttlSec;
    const expired: string[] = [];
    map.forEach((ts: number, k: string) => {
      if (!Number.isFinite(ts) || ts < minTs) {
        expired.push(k);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      map.delete(expired[i]);
      mutated = true;
    }
    if (map.size > maxSize) {
      const overflow: number = map.size - maxSize;
      const toDrop: string[] = [];
      map.forEach((_ts: number, k: string) => {
        if (toDrop.length < overflow) {
          toDrop.push(k);
        }
      });
      for (let i = 0; i < toDrop.length; i++) {
        map.delete(toDrop[i]);
        mutated = true;
      }
    }
    return mutated;
  }

  private static ensureRecentSeenLoaded(identity: string): void {
    const normId: string = PrefsStore.settings().guestRcmdMode ? 'guest' : identity.trim();
    if (!PrefsStore.recentSeenLoaded) {
      PrefsStore.recentSeenLoaded = true;
      PrefsStore.recentSeenStory.clear();
      PrefsStore.recentSeenRcmd.clear();
      const raw: string = PrefsStore.getStr(RECENT_FEED_SEEN_KEY, '');
      if (raw !== '') {
        try {
          const parsed = JSON.parse(raw) as RecentSeenPayload;
          if (parsed !== null && typeof parsed === 'object') {
            const savedId: string = typeof parsed.id === 'string' ? parsed.id.trim() : '';
            PrefsStore.recentSeenIdentity = savedId;
            const nowSec: number = Math.floor(Date.now() / 1000);
            if (Array.isArray(parsed.story)) {
              for (let i = 0; i < parsed.story.length; i++) {
                const e: RecentSeenEntry = parsed.story[i];
                if (e !== null && typeof e === 'object' && typeof e.k === 'string' && e.k.trim() !== '' &&
                  typeof e.t === 'number' && Number.isFinite(e.t)) {
                  PrefsStore.recentSeenStory.set(e.k.trim(), Math.floor(e.t));
                }
              }
            }
            if (Array.isArray(parsed.rcmd)) {
              for (let i = 0; i < parsed.rcmd.length; i++) {
                const e: RecentSeenEntry = parsed.rcmd[i];
                if (e !== null && typeof e === 'object' && typeof e.k === 'string' && e.k.trim() !== '' &&
                  typeof e.t === 'number' && Number.isFinite(e.t)) {
                  PrefsStore.recentSeenRcmd.set(e.k.trim(), Math.floor(e.t));
                }
              }
            }
            PrefsStore.pruneRecentSeenMap(PrefsStore.recentSeenStory, RECENT_SEEN_STORY_TTL_SEC, MAX_RECENT_SEEN_STORY, nowSec);
            PrefsStore.pruneRecentSeenMap(PrefsStore.recentSeenRcmd, RECENT_SEEN_RCMD_TTL_SEC, MAX_RECENT_SEEN_RCMD, nowSec);
          }
        } catch (_e) {
          PrefsStore.recentSeenStory.clear();
          PrefsStore.recentSeenRcmd.clear();
        }
      }
    }
    if (normId !== '') {
      if (PrefsStore.recentSeenIdentity !== '' && PrefsStore.recentSeenIdentity !== normId) {
        PrefsStore.recentSeenStory.clear();
        PrefsStore.recentSeenRcmd.clear();
        PrefsStore.recentSeenIdentity = normId;
        PrefsStore.schedulePersistRecentSeen();
      } else if (PrefsStore.recentSeenIdentity === '') {
        PrefsStore.recentSeenIdentity = normId;
      }
    }
  }

  private static schedulePersistRecentSeen(): void {
    if (PrefsStore.pref === null) {
      return;
    }
    if (PrefsStore.recentSeenFlushTimer >= 0) {
      clearTimeout(PrefsStore.recentSeenFlushTimer);
    }
    PrefsStore.recentSeenFlushTimer = setTimeout(() => {
      PrefsStore.recentSeenFlushTimer = -1;
      if (PrefsStore.pref === null) {
        return;
      }
      const storyArr: RecentSeenEntry[] = [];
      PrefsStore.recentSeenStory.forEach((ts: number, k: string) => {
        storyArr.push({ k: k, t: ts });
      });
      const rcmdArr: RecentSeenEntry[] = [];
      PrefsStore.recentSeenRcmd.forEach((ts: number, k: string) => {
        rcmdArr.push({ k: k, t: ts });
      });
      const payload: RecentSeenPayload = {
        id: PrefsStore.recentSeenIdentity,
        story: storyArr,
        rcmd: rcmdArr
      };
      try {
        PrefsStore.pref.putSync(RECENT_FEED_SEEN_KEY, JSON.stringify(payload));
        void PrefsStore.pref.flush();
      } catch (_e) {
      }
    }, 800);
  }

  /** 读取指定推荐流（story / rcmd）在当前账号下的近期已展示/已看去重键集合 */
  static getRecentSeenKeys(scope: RecentFeedScope, identity: string): Set<string> {
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    const ttl: number = scope === 'story' ? RECENT_SEEN_STORY_TTL_SEC : RECENT_SEEN_RCMD_TTL_SEC;
    const maxSize: number = scope === 'story' ? MAX_RECENT_SEEN_STORY : MAX_RECENT_SEEN_RCMD;
    PrefsStore.pruneRecentSeenMap(map, ttl, maxSize, nowSec);
    const out: Set<string> = new Set<string>();
    map.forEach((_ts: number, k: string) => {
      out.add(k);
    });
    return out;
  }

  /** 读取单条视频在指定推荐流中的最近曝光时间戳（秒，未命中返回 0） */
  static getRecentSeenTimestamp(scope: RecentFeedScope, identity: string, key: string): number {
    const clean: string = key.trim();
    if (clean === '') {
      return 0;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    return map.get(clean) ?? 0;
  }

  /** 记录已曝光或已消费的推荐视频键（按账号隔离、自动 TTL 淘汰与异步节流落盘） */
  static markRecentSeen(
    scope: RecentFeedScope,
    identity: string,
    keys: string[],
    persist: boolean = true
  ): void {
    if (keys.length === 0) {
      return;
    }
    PrefsStore.ensureRecentSeenLoaded(identity);
    const nowSec: number = Math.floor(Date.now() / 1000);
    const map: Map<string, number> = scope === 'story' ? PrefsStore.recentSeenStory : PrefsStore.recentSeenRcmd;
    const ttl: number = scope === 'story' ? RECENT_SEEN_STORY_TTL_SEC : RECENT_SEEN_RCMD_TTL_SEC;
    const maxSize: number = scope === 'story' ? MAX_RECENT_SEEN_STORY : MAX_RECENT_SEEN_RCMD;
    let changed: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const clean: string = keys[i].trim();
      if (clean === '') {
        continue;
      }
      if (map.has(clean)) {
        map.delete(clean);
      }
      map.set(clean, nowSec);
      changed = true;
    }
    if (changed) {
      PrefsStore.pruneRecentSeenMap(map, ttl, maxSize, nowSec);
      if (persist) {
        PrefsStore.schedulePersistRecentSeen();
      }
    }
  }

  /** 记录已播放视频：同时写入 Story 与首页推荐去重表，避免刚看完的视频立刻重复推送 */
  static markVideoWatched(identity: string, key: string, persist: boolean = true): void {
    const clean: string = key.trim();
    if (clean === '') {
      return;
    }
    PrefsStore.markRecentSeen('story', identity, [clean], persist);
    PrefsStore.markRecentSeen('rcmd', identity, [clean], persist);
  }

  /** 清空近期推荐曝光去重表（供「清除缓存」或手动重置调用） */
  static clearRecentSeen(): void {
    if (PrefsStore.recentSeenFlushTimer >= 0) {
      clearTimeout(PrefsStore.recentSeenFlushTimer);
      PrefsStore.recentSeenFlushTimer = -1;
    }
    PrefsStore.recentSeenLoaded = true;
    PrefsStore.recentSeenStory.clear();
    PrefsStore.recentSeenRcmd.clear();
    if (PrefsStore.pref !== null) {
      try {
        PrefsStore.pref.putSync(RECENT_FEED_SEEN_KEY, '');
        void PrefsStore.pref.flush();
      } catch (_e) {
      }
    }
  }

  static addBlockedZone(zone: string): boolean {
    const clean: string = zone.trim();
    if (clean === '') {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const low: string = clean.toLowerCase();
    for (let i = 0; i < cfg.homeFilter.blockedZones.length; i++) {
      if (cfg.homeFilter.blockedZones[i].trim().toLowerCase() === low) {
        return false;
      }
    }
    cfg.homeFilter.blockedZones.push(clean);
    PrefsStore.saveSettings(cfg);
    return true;
  }

  // ===================== 本地断点续播 =====================

  private static getProgressMapCache(): Record<string, number> {
    if (PrefsStore.cachedProgressMap !== null) {
      return PrefsStore.cachedProgressMap;
    }
    const raw: string = PrefsStore.getStr('watch_progress', '');
    if (raw !== '') {
      try {
        const parsed = JSON.parse(raw) as Record<string, number>;
        if (parsed !== null && typeof parsed === 'object') {
          PrefsStore.cachedProgressMap = parsed;
          return parsed;
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedProgressMap = {};
    return PrefsStore.cachedProgressMap;
  }

  private static scheduleFlushProgressMap(): void {
    if (PrefsStore.progressFlushTimer >= 0) {
      clearTimeout(PrefsStore.progressFlushTimer);
    }
    PrefsStore.progressFlushTimer = setTimeout(() => {
      PrefsStore.progressFlushTimer = -1;
      if (PrefsStore.cachedProgressMap !== null) {
        try {
          PrefsStore.putStr('watch_progress', JSON.stringify(PrefsStore.cachedProgressMap));
        } catch (_e) {
        }
      }
    }, 180);
  }

  private static getLocalHistoryCache(): VideoCardItem[] {
    if (PrefsStore.cachedLocalHistory !== null) {
      return PrefsStore.cachedLocalHistory;
    }
    const raw: string = PrefsStore.getStr('local_history', '');
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as VideoCardItem[];
        if (Array.isArray(arr)) {
          PrefsStore.cachedLocalHistory = arr;
          return arr;
        }
      } catch (_e) {
      }
    }
    PrefsStore.cachedLocalHistory = [];
    return PrefsStore.cachedLocalHistory;
  }

  private static flushLocalHistoryImmediate(): void {
    if (PrefsStore.localHistoryFlushTimer >= 0) {
      clearTimeout(PrefsStore.localHistoryFlushTimer);
      PrefsStore.localHistoryFlushTimer = -1;
    }
    if (PrefsStore.cachedLocalHistory !== null) {
      try {
        PrefsStore.putStr('local_history', JSON.stringify(PrefsStore.cachedLocalHistory));
      } catch (_e) {
      }
    }
  }

  private static scheduleFlushLocalHistory(): void {
    if (PrefsStore.localHistoryFlushTimer >= 0) {
      clearTimeout(PrefsStore.localHistoryFlushTimer);
    }
    PrefsStore.localHistoryFlushTimer = setTimeout(() => {
      PrefsStore.localHistoryFlushTimer = -1;
      if (PrefsStore.cachedLocalHistory !== null) {
        try {
          PrefsStore.putStr('local_history', JSON.stringify(PrefsStore.cachedLocalHistory));
        } catch (_e) {
        }
      }
    }, 180);
  }

  static loadProgressSec(bvid: string, cid: number = 0): number {
    if (bvid === '') {
      return 0;
    }
    const map: Record<string, number> = PrefsStore.getProgressMapCache();
    if (cid > 0) {
      const partVal: number | undefined = map[bvid + ':' + String(cid)];
      if (partVal !== undefined && Number.isFinite(partVal)) {
        return partVal;
      }
      // 多分 P 视频：若上次记录的是其他分 P，严禁将其进度串用到当前分 P
      const lastCidVal: number | undefined = map['__cid_' + bvid];
      if (lastCidVal !== undefined && Number.isFinite(lastCidVal) && lastCidVal > 0 && lastCidVal !== cid) {
        return 0;
      }
    }
    const v: number | undefined = map[bvid];
    return v !== undefined && Number.isFinite(v) ? v : 0;
  }

  static saveProgressSec(bvid: string, sec: number, cid: number = 0): void {
    if (bvid === '' || !Number.isFinite(sec)) {
      return;
    }
    let map: Record<string, number> = PrefsStore.getProgressMapCache();
    const cleanSec: number = Math.max(0, Math.floor(sec));
    map[bvid] = cleanSec;
    if (cid > 0) {
      map[bvid + ':' + String(cid)] = cleanSec;
      map['__cid_' + bvid] = Math.floor(cid);
    }
    const keys: string[] = Object.keys(map);
    if (keys.length > 360) {
      const trimmed: Record<string, number> = {};
      for (let i = keys.length - 260; i < keys.length; i++) {
        trimmed[keys[i]] = map[keys[i]];
      }
      map = trimmed;
      PrefsStore.cachedProgressMap = trimmed;
    }
    // 内存态立即生效，磁盘序列化错峰落盘，避免退场/切视频首帧主线程同步 JSON 序列化掉帧
    PrefsStore.scheduleFlushProgressMap();

    // 同步更新本地「继续观看」列表中对应视频的进度条
    const hist: VideoCardItem[] = PrefsStore.getLocalHistoryCache();
    let histChanged: boolean = false;
    for (let i = 0; i < hist.length; i++) {
      if (hist[i].bvid === bvid) {
        hist[i].progressSec = cleanSec;
        if (cid > 0) {
          hist[i].cid = Math.floor(cid);
        }
        histChanged = true;
        break;
      }
    }
    if (histChanged) {
      PrefsStore.scheduleFlushLocalHistory();
    }
  }

  // ===================== 番剧 / 合集选集排序偏好 =====================

  static loadBangumiEpisodeSortDesc(): boolean {
    return PrefsStore.getBool('episode_sort_desc', false);
  }

  static saveBangumiEpisodeSortDesc(desc: boolean): void {
    PrefsStore.putBool('episode_sort_desc', desc);
  }

  // ===================== 本地观看历史兜底（游客模式也有继续观看） =====================

  static loadLocalHistory(): VideoCardItem[] {
    return PrefsStore.getLocalHistoryCache().slice();
  }

  private static sameHistoryIdentity(a: VideoCardItem, b: VideoCardItem): boolean {
    if (a.isLive || b.isLive) {
      return a.isLive === b.isLive && a.roomId > 0 && a.roomId === b.roomId;
    }
    if (a.isBangumi === true && b.isBangumi === true) {
      const aSid: number = a.seasonId ?? 0;
      const bSid: number = b.seasonId ?? 0;
      if (aSid > 0 && bSid > 0) {
        return aSid === bSid;
      }
      const aEp: number = a.epId ?? 0;
      const bEp: number = b.epId ?? 0;
      if (aEp > 0 && bEp > 0) {
        return aEp === bEp;
      }
    }
    return a.bvid !== '' && a.bvid === b.bvid;
  }

  static pushLocalHistory(item: VideoCardItem): void {
    if (PrefsStore.settings().incognitoMode) {
      return;
    }
    if (item.isLive && item.roomId <= 0) {
      return;
    }
    const hasBangumiId: boolean = item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
    if (!item.isLive && item.bvid === '' && !hasBangumiId) {
      return;
    }
    const list: VideoCardItem[] = PrefsStore.getLocalHistoryCache();
    const next: VideoCardItem[] = [item];
    for (let i = 0; i < list.length && next.length < 60; i++) {
      if (!PrefsStore.sameHistoryIdentity(list[i], item)) {
        next.push(list[i]);
      }
    }
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.scheduleFlushLocalHistory();
  }

  static deleteLocalHistoryEntry(item: VideoCardItem): void {
    const next: VideoCardItem[] = PrefsStore.getLocalHistoryCache()
      .filter((v: VideoCardItem) => !PrefsStore.sameHistoryIdentity(v, item));
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.flushLocalHistoryImmediate();
  }

  static deleteLocalHistoryItem(bvid: string): void {
    if (bvid === '') {
      return;
    }
    const next: VideoCardItem[] = PrefsStore.getLocalHistoryCache()
      .filter((v: VideoCardItem) => v.isLive || v.bvid !== bvid);
    PrefsStore.cachedLocalHistory = next;
    PrefsStore.flushLocalHistoryImmediate();
  }

  static clearLocalHistory(): void {
    PrefsStore.cachedLocalHistory = [];
    PrefsStore.flushLocalHistoryImmediate();
  }

  // ===================== AI 总结 / 视频笔记 / 离线缓存索引 =====================

  static loadAiSummaries(): AiSummaryItem[] {
    const raw: string = PrefsStore.getStr('ai_summaries', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AiSummaryItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveAiSummary(item: AiSummaryItem): AiSummaryItem[] {
    const list: AiSummaryItem[] = PrefsStore.loadAiSummaries();
    const next: AiSummaryItem[] = [item];
    for (let i = 0; i < list.length && next.length < 60; i++) {
      if (list[i].bvid !== item.bvid) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('ai_summaries', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  static deleteAiSummary(bvid: string): AiSummaryItem[] {
    const cleanBvid: string = bvid.trim();
    const list: AiSummaryItem[] = PrefsStore.loadAiSummaries().filter((it: AiSummaryItem) => it.bvid !== cleanBvid);
    PrefsStore.putStr('ai_summaries', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  static loadNotes(): VideoNoteItem[] {
    const raw: string = PrefsStore.getStr('video_notes', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as VideoNoteItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveNote(note: VideoNoteItem): VideoNoteItem[] {
    const list: VideoNoteItem[] = PrefsStore.loadNotes();
    const next: VideoNoteItem[] = [note];
    for (let i = 0; i < list.length && next.length < 120; i++) {
      if (list[i].id !== note.id) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('video_notes', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  static deleteNote(id: string): VideoNoteItem[] {
    const list: VideoNoteItem[] = PrefsStore.loadNotes().filter((n: VideoNoteItem) => n.id !== id);
    PrefsStore.putStr('video_notes', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  static loadOfflineCaches(): OfflineCacheItem[] {
    const raw: string = PrefsStore.getStr('offline_caches', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as OfflineCacheItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveOfflineCache(item: OfflineCacheItem): OfflineCacheItem[] {
    const list: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const next: OfflineCacheItem[] = [item];
    for (let i = 0; i < list.length; i++) {
      if (!(list[i].bvid === item.bvid && list[i].cid === item.cid)) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(next));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return next;
  }

  private static unlinkOfflineCacheFileSafe(path: string): void {
    if (path === '') {
      return;
    }
    try {
      fileIo.unlinkSync(path);
    } catch (_e) {
    }
    try {
      fileIo.unlinkSync(path + '.part');
    } catch (_pe) {
    }
  }

  static deleteOfflineCache(bvid: string, cid: number): OfflineCacheItem[] {
    const key: string = bvid + '_' + String(cid);
    return PrefsStore.deleteOfflineCaches([key]);
  }

  static deleteOfflineCaches(keys: string[]): OfflineCacheItem[] {
    const keySet: Set<string> = new Set<string>(keys);
    const prev: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const list: OfflineCacheItem[] = [];
    const removedPaths: string[] = [];
    const keptPaths: Set<string> = new Set<string>();
    for (let i = 0; i < prev.length; i++) {
      const item: OfflineCacheItem = prev[i];
      const k: string = item.bvid + '_' + String(item.cid);
      if (keySet.has(k)) {
        if (item.filePath !== '') {
          removedPaths.push(item.filePath);
        }
      } else {
        list.push(item);
        if (item.filePath !== '') {
          keptPaths.add(item.filePath);
        }
      }
    }
    for (let i = 0; i < removedPaths.length; i++) {
      if (!keptPaths.has(removedPaths[i])) {
        PrefsStore.unlinkOfflineCacheFileSafe(removedPaths[i]);
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  // ===================== 多账号保存与配置 JSON 导入导出 =====================

  static loadSavedAccounts(): SavedAccountEntry[] {
    let raw: string = PrefsStore.getAuthStr('saved_accounts_v1', '');
    if (raw === '') {
      raw = PrefsStore.getStr('saved_accounts_v1', '');
      if (raw !== '') {
        PrefsStore.putAuthStr('saved_accounts_v1', raw);
      }
    }
    if (raw !== '') {
      try {
        const arr = JSON.parse(raw) as SavedAccountEntry[];
        if (Array.isArray(arr) && arr.length > 0) {
          return arr;
        }
      } catch (_e) {
      }
    }
    const bak: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    if (bak !== null && Array.isArray(bak.savedAccounts) && bak.savedAccounts.length > 0) {
      return bak.savedAccounts;
    }
    return [];
  }

  static saveAccountEntry(entry: SavedAccountEntry): SavedAccountEntry[] {
    if (entry.mid <= 0 || entry.cookieStr === '') {
      return PrefsStore.loadSavedAccounts();
    }
    const list: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    const next: SavedAccountEntry[] = [entry];
    for (let i = 0; i < list.length && next.length < 8; i++) {
      if (list[i].mid !== entry.mid) {
        next.push(list[i]);
      }
    }
    const json: string = JSON.stringify(next);
    PrefsStore.putAuthStr('saved_accounts_v1', json);
    PrefsStore.putStr('saved_accounts_v1', json);
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, PrefsStore.isExplicitLogout(), next);
    return next;
  }

  static removeAccountEntry(mid: number): SavedAccountEntry[] {
    const next: SavedAccountEntry[] = PrefsStore.loadSavedAccounts().filter((a: SavedAccountEntry) => a.mid !== mid);
    const json: string = JSON.stringify(next);
    PrefsStore.putAuthStr('saved_accounts_v1', json);
    PrefsStore.putStr('saved_accounts_v1', json);
    const existing: AuthBackupPayload | null = PrefsStore.readAuthBackupFile();
    const cookiesObj: Record<string, string> = existing !== null && existing.cookies !== undefined ? existing.cookies : {};
    PrefsStore.writeAuthBackupFile(cookiesObj, PrefsStore.isExplicitLogout(), next);
    return next;
  }

  static exportSettingsJson(): string {
    return JSON.stringify(PrefsStore.settings(), null, 2);
  }

  static importSettingsJson(raw: string): boolean {
    const clean: string = raw.trim();
    if (clean === '') {
      return false;
    }
    try {
      const parsed = JSON.parse(clean) as Record<string, Object>;
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
        return false;
      }
      // 支持完整备份包格式（含 blockedMids / blockedKeywords）或纯 AppSettings JSON
      if (parsed['settings'] !== undefined && typeof parsed['settings'] === 'object') {
        const innerJson: string = JSON.stringify(parsed['settings']);
        PrefsStore.putStr(SETTINGS_JSON_KEY, innerJson);
        if (Array.isArray(parsed['blockedMids'])) {
          PrefsStore.saveBlockedMids(parsed['blockedMids'] as number[]);
        }
        if (Array.isArray(parsed['blockedKeywords'])) {
          PrefsStore.saveBlockedKeywords(parsed['blockedKeywords'] as string[]);
        }
      } else {
        PrefsStore.putStr(SETTINGS_JSON_KEY, clean);
      }
      PrefsStore.cachedSettings = PrefsStore.loadSettingsFromDisk();
      PrefsStore.syncRuntimeAppStorage(PrefsStore.cachedSettings);
      return true;
    } catch (_e) {
      return false;
    }
  }

  /** 导出完整云同步备份包（含设置、全局屏蔽规则、本地黑名单、白名单、UP 备注、弹幕屏蔽词；剔除敏感 API Key 与 WebDAV 密码） */
  static exportCloudBackupJson(includeSecrets: boolean = false): string {
    const src: AppSettings = PrefsStore.settings();
    const cloned = JSON.parse(JSON.stringify(src)) as AppSettings;
    if (!includeSecrets) {
      cloned.aiApiKey = '';
      cloned.asrApiKey = '';
      cloned.webDavPass = '';
    }
    const bundle: Record<string, Object> = {};
    bundle['schema'] = 'balabala_backup_v1';
    bundle['exportedAt'] = Date.now();
    bundle['settings'] = cloned as Object;
    bundle['blockedMids'] = PrefsStore.loadBlockedMids() as Object;
    bundle['blockedKeywords'] = PrefsStore.loadBlockedKeywords() as Object;
    return JSON.stringify(bundle, null, 2);
  }

  /** 导出独立屏蔽过滤规则包（对齐 PiliNara 规则分享与迁移） */
  static exportFilterRulesJson(): string {
    const cfg: AppSettings = PrefsStore.settings();
    const bundle: Record<string, Object> = {};
    bundle['schema'] = 'balabala_filter_rules_v1';
    bundle['homeFilter'] = cfg.homeFilter as Object;
    bundle['dynBlockedKeywords'] = cfg.dynBlockedKeywords as Object;
    bundle['replyBlockedKeywords'] = cfg.replyBlockedKeywords as Object;
    bundle['replyMinLevel'] = cfg.replyMinLevel as Object;
    bundle['blockGoodsDyn'] = cfg.blockGoodsDyn as Object;
    bundle['blockChargeDyn'] = cfg.blockChargeDyn as Object;
    bundle['blockDynVideo'] = cfg.blockDynVideo as Object;
    bundle['blockGoodsComment'] = cfg.blockGoodsComment as Object;
    bundle['aiCommentFilterMode'] = cfg.aiCommentFilterMode as Object;
    bundle['aiCommentEngine'] = cfg.aiCommentEngine as Object;
    bundle['aiCommentThreshold'] = cfg.aiCommentThreshold as Object;
    bundle['aiCommentAvatarScan'] = cfg.aiCommentAvatarScan as Object;
    bundle['dafeiyuTier'] = cfg.dafeiyuTier as Object;
    bundle['dafeiyuSubMode'] = cfg.dafeiyuSubMode as Object;
    bundle['dafeiyuWords'] = cfg.dafeiyuWords as Object;
    bundle['dafeiyuNames'] = cfg.dafeiyuNames as Object;
    bundle['dafeiyuShowCount'] = cfg.dafeiyuShowCount as Object;
    bundle['danmakuBlockedWords'] = cfg.danmakuBlockedWords as Object;
    bundle['blockedMids'] = PrefsStore.loadBlockedMids() as Object;
    bundle['upRemarks'] = cfg.upRemarks as Object;
    return JSON.stringify(bundle, null, 2);
  }

  static importFilterRulesJson(raw: string): boolean {
    const clean: string = raw.trim();
    if (clean === '') {
      return false;
    }
    try {
      const obj = JSON.parse(clean) as Record<string, Object>;
      if (obj === null || typeof obj !== 'object' || Array.isArray(obj)) {
        return false;
      }
      const cfg: AppSettings = PrefsStore.settings();
      if (obj['homeFilter'] !== undefined && typeof obj['homeFilter'] === 'object') {
        const hf = obj['homeFilter'] as HomeFilterConfig;
        if (Array.isArray(hf.blockedKeywords)) {
          cfg.homeFilter.blockedKeywords = hf.blockedKeywords;
        }
        if (Array.isArray(hf.onlyKeywords)) {
          cfg.homeFilter.onlyKeywords = hf.onlyKeywords;
        }
        if (Array.isArray(hf.blockedUps)) {
          cfg.homeFilter.blockedUps = hf.blockedUps;
        }
        if (Array.isArray(hf.whitelistUps)) {
          cfg.homeFilter.whitelistUps = hf.whitelistUps;
        }
        if (Array.isArray(hf.blockedZones)) {
          cfg.homeFilter.blockedZones = hf.blockedZones;
        }
        if (Array.isArray(hf.onlyZones)) {
          cfg.homeFilter.onlyZones = hf.onlyZones;
        }
        if (typeof hf.enabled === 'boolean') {
          cfg.homeFilter.enabled = hf.enabled;
        }
      }
      if (Array.isArray(obj['dynBlockedKeywords'])) {
        cfg.dynBlockedKeywords = obj['dynBlockedKeywords'] as string[];
      }
      if (Array.isArray(obj['replyBlockedKeywords'])) {
        cfg.replyBlockedKeywords = obj['replyBlockedKeywords'] as string[];
      }
      if (typeof obj['replyMinLevel'] === 'number') {
        cfg.replyMinLevel = Math.max(0, Math.min(6, Math.floor(obj['replyMinLevel'] as number)));
      }
      if (typeof obj['blockGoodsDyn'] === 'boolean') {
        cfg.blockGoodsDyn = obj['blockGoodsDyn'] as boolean;
      }
      if (typeof obj['blockChargeDyn'] === 'boolean') {
        cfg.blockChargeDyn = obj['blockChargeDyn'] as boolean;
      }
      if (typeof obj['blockDynVideo'] === 'boolean') {
        cfg.blockDynVideo = obj['blockDynVideo'] as boolean;
      }
      if (typeof obj['blockGoodsComment'] === 'boolean') {
        cfg.blockGoodsComment = obj['blockGoodsComment'] as boolean;
      }
      if (typeof obj['aiCommentFilterMode'] === 'string') {
        const aiMode: string = obj['aiCommentFilterMode'] as string;
        if (aiMode === 'off' || aiMode === 'fold' || aiMode === 'hide' || aiMode === 'tag') {
          cfg.aiCommentFilterMode = aiMode;
        }
      }
      if (typeof obj['aiCommentEngine'] === 'string') {
        const aiEng: string = obj['aiCommentEngine'] as string;
        if (aiEng === 'smart' || aiEng === 'dafeiyu' || aiEng === 'both') {
          cfg.aiCommentEngine = aiEng;
        }
      }
      if (typeof obj['aiCommentThreshold'] === 'number' && Number.isFinite(obj['aiCommentThreshold'] as number)) {
        cfg.aiCommentThreshold = Math.max(20, Math.min(95, Math.round(obj['aiCommentThreshold'] as number)));
      }
      if (typeof obj['aiCommentAvatarScan'] === 'boolean') {
        cfg.aiCommentAvatarScan = obj['aiCommentAvatarScan'] as boolean;
      }
      if (typeof obj['dafeiyuTier'] === 'string') {
        const dt: string = obj['dafeiyuTier'] as string;
        if (dt === 'cup' || dt === 'standard' || dt === 'kill' || dt === 'atonly') {
          cfg.dafeiyuTier = dt;
        }
      }
      if (typeof obj['dafeiyuSubMode'] === 'string') {
        const ds: string = obj['dafeiyuSubMode'] as string;
        if (ds === 'only' || ds === 'whole' || ds === 'none') {
          cfg.dafeiyuSubMode = ds;
        }
      }
      if (Array.isArray(obj['dafeiyuWords'])) {
        const rawW = obj['dafeiyuWords'] as Object[];
        const cleanW: string[] = [];
        const seenW: Set<string> = new Set<string>();
        for (let i = 0; i < rawW.length && cleanW.length < 1000; i++) {
          const w: string = String(rawW[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
          const lw: string = w.toLowerCase();
          if (w !== '' && !seenW.has(lw)) {
            seenW.add(lw);
            cleanW.push(w);
          }
        }
        cfg.dafeiyuWords = cleanW;
      }
      if (Array.isArray(obj['dafeiyuNames'])) {
        const rawN = obj['dafeiyuNames'] as Object[];
        const cleanN: string[] = [];
        const seenN: Set<string> = new Set<string>();
        for (let i = 0; i < rawN.length && cleanN.length < 1000; i++) {
          const n: string = String(rawN[i] ?? '').trim().replace(/\s+/g, ' ').slice(0, 24);
          const ln: string = n.toLowerCase();
          if (n !== '' && !seenN.has(ln)) {
            seenN.add(ln);
            cleanN.push(n);
          }
        }
        cfg.dafeiyuNames = cleanN;
      }
      if (typeof obj['dafeiyuShowCount'] === 'boolean') {
        cfg.dafeiyuShowCount = obj['dafeiyuShowCount'] as boolean;
      }
      if (Array.isArray(obj['danmakuBlockedWords'])) {
        cfg.danmakuBlockedWords = obj['danmakuBlockedWords'] as string[];
      }
      if (Array.isArray(obj['blockedMids'])) {
        PrefsStore.saveBlockedMids(obj['blockedMids'] as number[]);
      }
      if (obj['upRemarks'] !== undefined && typeof obj['upRemarks'] === 'object' && !Array.isArray(obj['upRemarks'])) {
        const rm = obj['upRemarks'] as Record<string, string>;
        const ks: string[] = Object.keys(rm);
        for (let i = 0; i < ks.length; i++) {
          if (typeof rm[ks[i]] === 'string' && rm[ks[i]].trim() !== '') {
            cfg.upRemarks[ks[i]] = rm[ks[i]].trim();
          }
        }
      }
      PrefsStore.saveSettings(cfg);
      return true;
    } catch (_e) {
      return false;
    }
  }

  // ===================== UP 本地备注 / 共享白名单 / 本地无限黑名单 / 已关注缓存 =====================

  static getUpRemark(mid: number): string {
    if (mid <= 0) {
      return '';
    }
    const v: string | undefined = PrefsStore.settings().upRemarks[String(mid)];
    return v !== undefined ? v.trim() : '';
  }

  static setUpRemark(mid: number, remark: string): void {
    if (mid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const clean: string = remark.trim();
    const nextMap: Record<string, string> = {};
    const ks: string[] = Object.keys(cfg.upRemarks);
    const key: string = String(mid);
    for (let i = 0; i < ks.length; i++) {
      if (ks[i] !== key) {
        nextMap[ks[i]] = cfg.upRemarks[ks[i]];
      }
    }
    if (clean !== '') {
      nextMap[key] = clean;
    }
    cfg.upRemarks = nextMap;
    PrefsStore.saveSettings(cfg);
  }

  static formatUpName(mid: number, origName: string): string {
    if (mid <= 0) {
      return origName;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const rm: string | undefined = cfg.upRemarks[String(mid)];
    if (rm === undefined || rm.trim() === '') {
      return origName;
    }
    const clean: string = rm.trim();
    if (cfg.remarkReplaceName) {
      return clean;
    }
    if (origName === '') {
      return clean;
    }
    return origName + ' (' + clean + ')';
  }

  static isWhitelistedUp(mid: number): boolean {
    if (mid <= 0) {
      return false;
    }
    const list: BlockedUpEntry[] = PrefsStore.settings().homeFilter.whitelistUps;
    for (let i = 0; i < list.length; i++) {
      if (list[i].mid === mid) {
        return true;
      }
    }
    return false;
  }

  static toggleWhitelistUp(mid: number, name: string): boolean {
    if (mid <= 0) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const list: BlockedUpEntry[] = cfg.homeFilter.whitelistUps;
    const next: BlockedUpEntry[] = [];
    let existed: boolean = false;
    for (let i = 0; i < list.length; i++) {
      if (list[i].mid === mid) {
        existed = true;
      } else {
        next.push(list[i]);
      }
    }
    if (!existed) {
      next.push({ mid: mid, name: name });
    }
    cfg.homeFilter.whitelistUps = next;
    PrefsStore.saveSettings(cfg);
    return !existed;
  }

  static isBlockedUp(mid: number): boolean {
    if (mid <= 0) {
      return false;
    }
    if (PrefsStore.loadBlockedMids().indexOf(mid) >= 0) {
      return true;
    }
    const ups: BlockedUpEntry[] = PrefsStore.settings().homeFilter.blockedUps;
    for (let i = 0; i < ups.length; i++) {
      if (ups[i].mid === mid) {
        return true;
      }
    }
    return false;
  }

  static addLocalBlockedUp(mid: number, name: string): void {
    if (mid <= 0 && name.trim() === '') {
      return;
    }
    if (mid > 0) {
      PrefsStore.addBlockedMid(mid);
    }
    const cfg: AppSettings = PrefsStore.settings();
    let exists: boolean = false;
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      if ((mid > 0 && cfg.homeFilter.blockedUps[i].mid === mid) ||
        (mid <= 0 && cfg.homeFilter.blockedUps[i].name === name.trim())) {
        exists = true;
        break;
      }
    }
    if (!exists) {
      cfg.homeFilter.blockedUps.push({ mid: mid, name: name.trim() });
      PrefsStore.saveSettings(cfg);
    }
  }

  static removeLocalBlockedUp(mid: number): void {
    if (mid <= 0) {
      return;
    }
    PrefsStore.removeBlockedMid(mid);
    const cfg: AppSettings = PrefsStore.settings();
    const next: BlockedUpEntry[] = [];
    for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
      if (cfg.homeFilter.blockedUps[i].mid !== mid) {
        next.push(cfg.homeFilter.blockedUps[i]);
      }
    }
    cfg.homeFilter.blockedUps = next;
    PrefsStore.saveSettings(cfg);
  }

  static loadFollowedMids(): number[] {
    const raw: string = PrefsStore.getStr('followed_mids_cache', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as number[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveFollowedMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    const existing: number[] = PrefsStore.loadFollowedMids();
    const merged: number[] = [];
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < mids.length; i++) {
      if (mids[i] > 0 && !seen.has(mids[i])) {
        seen.add(mids[i]);
        merged.push(mids[i]);
      }
    }
    for (let i = 0; i < existing.length && merged.length < 800; i++) {
      if (existing[i] > 0 && !seen.has(existing[i])) {
        seen.add(existing[i]);
        merged.push(existing[i]);
      }
    }
    PrefsStore.putStr('followed_mids_cache', JSON.stringify(merged));
  }

  // ===================== 离线缓存文件夹 & AI 字幕多轮对话持久化（对齐 PiliNara） =====================

  static loadCacheFolders(): OfflineCacheFolder[] {
    const raw: string = PrefsStore.getStr('offline_cache_folders', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as OfflineCacheFolder[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveCacheFolders(folders: OfflineCacheFolder[]): void {
    PrefsStore.putStr('offline_cache_folders', JSON.stringify(folders));
  }

  static createCacheFolder(name: string): OfflineCacheFolder[] {
    const clean: string = name.trim();
    const list: OfflineCacheFolder[] = PrefsStore.loadCacheFolders();
    if (clean === '') {
      return list;
    }
    list.push({ id: 'cf_' + Date.now(), name: clean, createdAt: Date.now() });
    PrefsStore.saveCacheFolders(list);
    return list;
  }

  static deleteCacheFolder(folderId: string): OfflineCacheFolder[] {
    const list: OfflineCacheFolder[] = PrefsStore.loadCacheFolders().filter((f: OfflineCacheFolder) => f.id !== folderId);
    PrefsStore.saveCacheFolders(list);
    // 将原属该文件夹的缓存项归位至根目录
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    let changed: boolean = false;
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].folderId === folderId) {
        caches[i].folderId = '';
        changed = true;
      }
    }
    if (changed) {
      PrefsStore.putStr('offline_caches', JSON.stringify(caches));
    }
    return list;
  }

  static moveOfflineCacheToFolder(bvid: string, cid: number, folderId: string): OfflineCacheItem[] {
    const caches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    for (let i = 0; i < caches.length; i++) {
      if (caches[i].bvid === bvid && caches[i].cid === cid) {
        caches[i].folderId = folderId;
        break;
      }
    }
    PrefsStore.putStr('offline_caches', JSON.stringify(caches));
    return caches;
  }

  static loadAiChatHistory(bvid: string): AiChatMessage[] {
    if (bvid === '') {
      return [];
    }
    const raw: string = PrefsStore.getStr('ai_chat_' + bvid, '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AiChatMessage[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveAiChatHistory(bvid: string, msgs: AiChatMessage[]): void {
    if (bvid === '') {
      return;
    }
    const trimmed: AiChatMessage[] = msgs.length > 40 ? msgs.slice(msgs.length - 40) : msgs;
    PrefsStore.putStr('ai_chat_' + bvid, JSON.stringify(trimmed));
  }

  static clearAiChatHistory(bvid: string): void {
    if (bvid === '') {
      return;
    }
    PrefsStore.putStr('ai_chat_' + bvid, '[]');
  }

  static loadAiGuardOffensesRaw(): string {
    return PrefsStore.getStr('ai_guard_offense_lru_v1', '');
  }

  static saveAiGuardOffensesRaw(raw: string): void {
    PrefsStore.putStr('ai_guard_offense_lru_v1', raw);
  }

  static loadBigImgQuality(): string {
    const raw: string = PrefsStore.getStr('big_img_quality_v1', 'orig');
    if (raw === 'orig' || raw === 'hd' || raw === 'std') {
      return raw;
    }
    return 'orig';
  }

  static saveBigImgQuality(quality: string): void {
    const safe: string = (quality === 'orig' || quality === 'hd' || quality === 'std') ? quality : 'orig';
    PrefsStore.putStr('big_img_quality_v1', safe);
  }

  // ===================== 独立「听」模块：本地自建歌单、最近收听与播放队列快照 =====================

  static loadLocalAudioPlaylists(): LocalAudioPlaylist[] {
    const raw: string = PrefsStore.getStr('listen_local_playlists_v1', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as LocalAudioPlaylist[];
      if (!Array.isArray(arr)) {
        return [];
      }
      const out: LocalAudioPlaylist[] = [];
      for (let i = 0; i < arr.length; i++) {
        const pl: LocalAudioPlaylist = arr[i];
        if (pl !== null && typeof pl === 'object' && typeof pl.id === 'string' && pl.id !== '') {
          out.push({
            id: pl.id,
            name: typeof pl.name === 'string' && pl.name.trim() !== '' ? pl.name.trim() : '我的歌单',
            cover: typeof pl.cover === 'string' ? pl.cover : '',
            createdAt: typeof pl.createdAt === 'number' ? pl.createdAt : 0,
            updatedAt: typeof pl.updatedAt === 'number' ? pl.updatedAt : 0,
            tracks: Array.isArray(pl.tracks) ? pl.tracks : []
          });
        }
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  static saveLocalAudioPlaylists(list: LocalAudioPlaylist[]): void {
    const trimmed: LocalAudioPlaylist[] = list.length > 40 ? list.slice(0, 40) : list;
    PrefsStore.putStr('listen_local_playlists_v1', JSON.stringify(trimmed));
  }

  static createLocalAudioPlaylist(name: string): LocalAudioPlaylist[] {
    const clean: string = name.trim();
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    if (clean === '') {
      return list;
    }
    const now: number = Date.now();
    list.unshift({
      id: 'apl_' + String(now),
      name: clean.slice(0, 32),
      cover: '',
      createdAt: now,
      updatedAt: now,
      tracks: []
    });
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static deleteLocalAudioPlaylist(playlistId: string): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists()
      .filter((p: LocalAudioPlaylist) => p.id !== playlistId);
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static addTrackToLocalAudioPlaylist(playlistId: string, track: AudioTrackItem): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === playlistId) {
        const tracks: AudioTrackItem[] = list[i].tracks;
        let exists: boolean = false;
        for (let j = 0; j < tracks.length; j++) {
          if (tracks[j].key === track.key) {
            exists = true;
            break;
          }
        }
        if (!exists) {
          tracks.unshift(track);
          if (tracks.length > 300) {
            tracks.splice(300);
          }
          if (list[i].cover === '' && track.cover !== '') {
            list[i].cover = track.cover;
          }
          list[i].updatedAt = Date.now();
        }
        break;
      }
    }
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static removeTrackFromLocalAudioPlaylist(playlistId: string, trackKey: string): LocalAudioPlaylist[] {
    const list: LocalAudioPlaylist[] = PrefsStore.loadLocalAudioPlaylists();
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === playlistId) {
        list[i].tracks = list[i].tracks.filter((t: AudioTrackItem) => t.key !== trackKey);
        list[i].cover = list[i].tracks.length > 0 ? list[i].tracks[0].cover : '';
        list[i].updatedAt = Date.now();
        break;
      }
    }
    PrefsStore.saveLocalAudioPlaylists(list);
    return list;
  }

  static loadRecentAudioTracks(): AudioTrackItem[] {
    const raw: string = PrefsStore.getStr('listen_recent_tracks_v1', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as AudioTrackItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static recordRecentAudioTrack(track: AudioTrackItem): void {
    if (PrefsStore.settings().incognitoMode || track.key === '') {
      return;
    }
    const list: AudioTrackItem[] = PrefsStore.loadRecentAudioTracks()
      .filter((t: AudioTrackItem) => t.key !== track.key);
    list.unshift(track);
    if (list.length > 60) {
      list.splice(60);
    }
    PrefsStore.putStr('listen_recent_tracks_v1', JSON.stringify(list));
  }

  static clearRecentAudioTracks(): void {
    PrefsStore.putStr('listen_recent_tracks_v1', '[]');
  }

  static loadAudioQueueSnapshot(): AudioQueueSnapshot | null {
    const raw: string = PrefsStore.getStr('listen_queue_snap_v1', '');
    if (raw === '') {
      return null;
    }
    try {
      const snap = JSON.parse(raw) as AudioQueueSnapshot;
      if (snap === null || typeof snap !== 'object' || !Array.isArray(snap.queue) || snap.queue.length === 0) {
        return null;
      }
      return {
        queue: snap.queue,
        index: typeof snap.index === 'number' ? Math.max(0, Math.min(snap.queue.length - 1, Math.floor(snap.index))) : 0,
        positionMs: typeof snap.positionMs === 'number' && snap.positionMs > 0 ? Math.floor(snap.positionMs) : 0,
        loopMode: (snap.loopMode === 'single' || snap.loopMode === 'random' || snap.loopMode === 'list') ? snap.loopMode : 'list',
        speed: typeof snap.speed === 'number' && snap.speed >= 0.5 && snap.speed <= 2.0 ? snap.speed : 1.0
      };
    } catch (_e) {
      return null;
    }
  }

  static saveAudioQueueSnapshot(snap: AudioQueueSnapshot | null): void {
    if (snap === null || snap.queue.length === 0) {
      PrefsStore.putStr('listen_queue_snap_v1', '');
      return;
    }
    const cappedQueue: AudioTrackItem[] = snap.queue.length > 100 ? snap.queue.slice(0, 100) : snap.queue;
    const clampedIdx: number = Math.max(0, Math.min(cappedQueue.length - 1, snap.index));
    const cleanSnap: AudioQueueSnapshot = {
      queue: cappedQueue,
      index: clampedIdx,
      positionMs: Math.max(0, Math.floor(snap.positionMs)),
      loopMode: snap.loopMode,
      speed: snap.speed
    };
    PrefsStore.putStr('listen_queue_snap_v1', JSON.stringify(cleanSnap));
  }
}
