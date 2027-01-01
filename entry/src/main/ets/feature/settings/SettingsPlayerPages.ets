import {
  Adaptive,
  normalizeDualSplitRatio,
  normalizeWideSplitRatio,
  resolvePagePad,
  resolveReadingMaxWidth
} from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import {
  formatLockNonPlayerPortraitSubtitle,
  formatLockNonPlayerPortraitTitle,
  formatLockNonPlayerPortraitToast
} from '../../common/AppOrientationPolicy';
import { CarDisplayMonitor } from '../../common/CarDisplayMonitor';
import {
  CarMobilitySource,
  carAutoLargeScreenSubtitle,
  carAutoLargeScreenToast
} from '../../common/CarDisplayPolicy';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import {
  formatPipControlsSummary,
  PipControlsPresetId,
  resolvePipControlsPresetId,
  resolvePipSeekStepSec
} from '../../common/InAppPipHelpers';
import {
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  playerGlassTierShortLabel
} from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SafeArea } from '../../common/SafeArea';
import { StoryRailSettingsSheet } from './StoryRailSettingsSheet';
import { SettingsSimpleModeExpandBar } from './SettingsModeSwitcherCard';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import { SleepTimerSheetView } from '../../common/SleepTimerSheet';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import {
  CDN_PRESET_NODES,
  CdnNodeSpec,
  CdnSpeedResult,
  CompactNetworkKind,
  CompactNetworkStatus,
  NetUtil,
  OperatorWallInfo
} from '../../core/net/NetUtil';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import {
  LIVE_AUDIO_BOOST_OPTIONS,
  liveAudioBoostShortLabel,
  liveAudioBoostToastText,
  normalizeLiveAudioBoostMode
} from '../../core/player/LiveAudioLoudnessRules';
import { formatSleepStatusSummary } from '../../core/player/SleepTimerRules';
import {
  DOLBY_VISION_MODE_COMPAT,
  DOLBY_VISION_MODE_DOWNGRADE,
  DOLBY_VISION_MODE_UNLOCK_ALL,
  dolbyVisionModeShortLabel,
  dolbyVisionModeSummarySubtitle,
  normalizeDolbyVisionMode
} from '../../core/player/DolbyVisionPolicy';
import {
  AI_HDR_PROBE_TIER_COMPAT_FALLBACK,
  AI_HDR_PROBE_TIER_EXACT,
  subscribeColorCapabilityChange,
  getAiHdrProbeTier,
  getCachedSystemAiHdrEnabled,
  getVpeSdr2HdrProbeTier,
  hasAnySdrColorHardwareSupport,
  isNativeSystemAiHdrConfirmedReady,
  VPE_PROBE_TIER_EXACT,
  isSdrColorModeSelectable,
  isSystemAiHdrProbeDone,
  isVpeSdr2HdrHardwareSupported,
  normalizeSdrFullColorMode,
  probeSystemAiHdrEnabled,
  SDR_FULL_COLOR_AI_HDR,
  SDR_FULL_COLOR_OFF,
  SDR_FULL_COLOR_VPE_BT2020,
  SdrColorCapabilities,
  sdrColorAiHdrProbeStatusText,
  sdrColorModeUnavailableReason,
  sdrColorOptionBadge,
  sdrColorSysAiHdrStatusText,
  sdrColorVpeProbeStatusText,
  sdrFullColorSettingsValueText,
  sdrFullColorShortLabel,
  shouldProbeSystemAiHdr
} from '../../core/player/VideoColorController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { formatDanmakuPositionSummary } from '../../core/danmaku/DanmakuTopAvoidRules';
import { storyImmersiveTriggerSummary } from '../story/StoryTapModePolicy';
import {
  formatLandscapeFsFillKeepFitSubtitle,
  formatNonFsFillAdaptiveSubtitle
} from '../player/PlayerAspectFillRules';
import {
  batterySymbolOf,
  CompactBatteryStatus,
  formatNowClockText,
  fullscreenStatusItemsSummary,
  networkSymbolOf,
  readCompactBatteryStatus
} from '../player/PlayerModels';
import {
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode,
  subtitleCtrlBtnModeShortLabel,
  subtitleCtrlBtnTapModeShortLabel,
  subtitleStyleSummaryText
} from '../player/PlayerSubtitleSheet';
import {
  FsStatusQuickSide,
  applyFsStatusQuickSide,
  clonePlayerControlLayout,
  fsStatusQuickSideShortLabel,
  playerLayoutSummaryText,
  resolveFsStatusQuickSide
} from '../player/PlayerControlLayout';
import { PlayerActionBarSheetHost } from '../player/PlayerActionBar';
import {
  PlayerActionBarConfig,
  clonePlayerActionBarConfig,
  isPlayerActionBarTripleHidden,
  normalizePlayerActionBarConfig,
  playerActionBarSummaryText,
  setPlayerActionBarTripleHidden
} from '../player/PlayerActionBarConfig';
import {
  BgListenToggleConflictResult,
  PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
  PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE,
  formatVodBgListenSettingsSubtitle,
  normalizePlayerAudioQuickTarget,
  playerAudioQuickTargetShortLabel,
  playerResolveBgListenToggleConflicts
} from '../player/PlayerAudioModeRules';
import {
  PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP,
  PLAYER_SUB_ROUTE_PLAY_PAUSE,
  PlayerSubRoutePlayMode,
  normalizePlayerSubRoutePlayMode,
  playerSubRoutePlayModeOptionMetas,
  playerSubRoutePlayModeShortLabel,
  playerSubRoutePlayModeSubtitle,
  playerSubRoutePlayModeToast
} from '../player/PlayerSubRoutePlayPolicy';
import {
  PlayerInfoBoxStyle,
  formatPlayerPanelTopRoundedSubtitle,
  formatPlayerPanelTopRoundedToast,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleShortLabel,
  playerInfoBoxStyleToastText
} from '../player/PlayerInfoBoxStylePolicy';
import { PlayerInfoBoxStyleSheet } from './PlayerInfoBoxStyleSheet';
import {
  normalizeStoryCompleteMode,
  storyCompleteModeSummary,
  storyResolveModeForPortraitFsNoAutoNextToggle
} from '../story/StoryFeedRules';
import {
  storyCardHeroStatusSubtitle,
  storyCardHeroToggleToast
} from '../story/StoryCardHeroPolicy';
import {
  formatIntroCollapseChaptersSubtitle,
  formatIntroCollapseChaptersToast
} from '../player/PlayerIntroChapterHelpers';
import {
  formatIntroCollapseChipsSubtitle,
  formatIntroCollapseChipsToast,
  formatIntroShowVideoTagsSubtitle,
  formatIntroShowVideoTagsToast,
  formatIntroWrapChipsSubtitle,
  formatIntroWrapChipsToast
} from '../player/PlayerIntroChipLayoutHelpers';
import {
  PLAYER_PANEL_LAYOUT_AUTO,
  PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
  PLAYER_PANEL_LAYOUT_SINGLE,
  PlayerPanelLayoutMode,
  normalizePlayerPanelLayoutMode,
  playerPanelLayoutModeShortLabel,
  playerPanelLayoutModeSubtitle,
  playerPanelLayoutModeToast,
  playerPanelLayoutModeToLegacyBool
} from '../player/PlayerPanelLayoutPolicy';
import {
  formatOfflinePlayExpandListSubtitle,
  formatOfflinePlayExpandListToast
} from '../player/PlayerOfflineListPolicy';
import {
  formatPlayerHideStatusBarSubtitle,
  formatPlayerHideStatusBarToast
} from '../player/PlayerStatusBarPolicy';
import {
  formatAutoPlayOnEnterSubtitle,
  formatPlayerShowCoverSubtitle,
  formatPlayerShowCoverToast
} from '../player/PlayerCoverDisplayPolicy';
import {
  formatLiveAutoPlaySettingsSubtitle,
  formatLiveBgListenSettingsSubtitle,
  formatLiveBgPlaySettingsSubtitle
} from '../live/LiveBgListenRules';
import { SettingsGesturePage } from './SettingsGesturePage';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import { formatCenterSwipeFsShortLabel } from './SettingsSearchRules';
import { SettingsSponsorPage } from './SettingsSponsorPage';
import {
  OptionSheetContent,
  PickOption,
  qualityShortName,
  SettingsBottomSpacer,
  SettingsChipSelectorRow,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsReorderToggleRow,
  SettingsSplitToggleRow,
  SettingsSwitch,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';

export { SettingsGesturePage, SettingsSponsorPage };

const ALL_PANEL_TAB_IDS: string[] = ['comments', 'related', 'ai'];
const DEFAULT_PANEL_TAB_IDS: string[] = ['comments', 'ai'];

const WIFI_QN_OPTS: PickOption[] = [
  { id: '127', label: '8K 超高清', desc: '超高分辨率（需大会员与高规格硬解）' },
  { id: '126', label: '杜比视界', desc: '杜比视界高动态画质（自动解锁兼容 Profile 8，无兼容层 Profile 5 安全降级 HDR 真彩 / 4K）' },
  { id: '125', label: 'HDR 真彩', desc: '10bit 高动态范围广色域（需大会员与 HDR 屏幕）' },
  { id: '120', label: '4K', desc: '超高清（需登录与大会员支持）' },
  { id: '116', label: '1080P60', desc: '高帧率流畅画质' },
  { id: '112', label: '1080P+', desc: '高码率高清画质' },
  { id: '80', label: '1080P', desc: '标准高清画质' },
  { id: '64', label: '720P', desc: '均衡省流画质' },
  { id: '32', label: '480P', desc: '快速起播画质' }
];

const CELL_QN_OPTS: PickOption[] = [
  { id: '127', label: '8K 超高清', desc: '超高分辨率（需大会员与高规格硬解，耗流量较高）' },
  { id: '126', label: '杜比视界', desc: '杜比视界高动态画质（自动解锁兼容 Profile 8，无兼容层 Profile 5 安全降级 HDR 真彩 / 4K）' },
  { id: '125', label: 'HDR 真彩', desc: '10bit 高动态范围广色域（需大会员与 HDR 屏幕）' },
  { id: '120', label: '4K', desc: '超高清（需登录与大会员支持）' },
  { id: '116', label: '1080P60', desc: '高帧率流畅画质' },
  { id: '112', label: '1080P+', desc: '高码率高清画质' },
  { id: '80', label: '1080P', desc: '标准高清画质' },
  { id: '64', label: '720P', desc: '均衡省流画质' },
  { id: '32', label: '480P', desc: '省流快速起播' },
  { id: '16', label: '360P', desc: '极速省流画质' }
];

const STORY_QN_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认画质', desc: '按 Wi-Fi / 移动网络默认清晰度自动适配（推荐）' },
  { id: '120', label: '4K', desc: '超清画质（需大会员）' },
  { id: '116', label: '1080P60', desc: '高帧率清晰画质' },
  { id: '112', label: '1080P+', desc: '1080P 高码率' },
  { id: '80', label: '1080P', desc: '高清画质' },
  { id: '64', label: '720P', desc: '标清平衡' },
  { id: '32', label: '480P', desc: '省流快速起播' },
  { id: '16', label: '360P' }
];

const DEFAULT_TAB_OPTS: PickOption[] = [
  { id: 'intro', label: '简介' },
  { id: 'comments', label: '评论' },
  { id: 'related', label: '推荐' },
  { id: 'ai', label: 'AI总结' }
];

const WIDE_SPLIT_RATIO_OPTS: PickOption[] = [
  { id: '0', label: '自动 · 对齐官方（68% : 32%）', desc: '三折叠展开态与平板推荐默认，右栏约占三分之一并自动适配超宽屏' },
  { id: '0.58', label: '宽评论区（58% : 42%）', desc: '保留旧版均衡宽评论区比例，方便同时浏览更多简介与评论' },
  { id: '0.63', label: '适中（63% : 37%）', desc: '兼顾较大视频画面与宽裕评论宽度' },
  { id: '0.72', label: '大画面（72% : 28%）', desc: '进一步放大播放舞台，右栏以紧凑模式呈现' },
  { id: '0.75', label: '极致画面（75% : 25%）', desc: '适合超宽屏大画幅观影，右栏保持最小可读宽度' }
];

const DUAL_SPLIT_RATIO_OPTS: PickOption[] = [
  { id: '0', label: '默认（48% : 52%）', desc: '左简介与推荐 48%、右评论区 52%，保持原有默认双栏比例' },
  { id: '0.38', label: '大评论区（38% : 62%）', desc: '大幅拓宽右侧评论区，适合边看视频边深度刷评论' },
  { id: '0.42', label: '宽评论区（42% : 58%）', desc: '适度加宽评论区，兼顾左侧简介与相关推荐可读性' },
  { id: '0.52', label: '均衡（52% : 48%）', desc: '简介与评论区接近等宽展示' },
  { id: '0.58', label: '宽简介区（58% : 42%）', desc: '加宽左侧简介与相关推荐，右侧评论区紧凑展示' }
];

const PLAYER_PANEL_LAYOUT_MODE_OPTS: PickOption[] = [
  { id: PLAYER_PANEL_LAYOUT_AUTO, label: playerPanelLayoutModeShortLabel(PLAYER_PANEL_LAYOUT_AUTO) },
  { id: PLAYER_PANEL_LAYOUT_BOTTOM_DUAL, label: playerPanelLayoutModeShortLabel(PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) },
  { id: PLAYER_PANEL_LAYOUT_SINGLE, label: playerPanelLayoutModeShortLabel(PLAYER_PANEL_LAYOUT_SINGLE) }
];

const ASPECT_MODE_OPTS: PickOption[] = [
  { id: 'fit', label: '适应（原比例无拉伸）', desc: '按视频真实分辨率完整显示，严禁变形（推荐）' },
  { id: 'fill', label: '填充（等比裁切满屏）', desc: '保持原比例放大铺满屏幕；非全屏横屏自适应视窗，横屏全屏默认保持原比例不裁切（可在下方开关调整）' },
  { id: 'stretch', label: '拉伸（强行铺满）', desc: '无视原比例强制拉伸填满画面（仅同朝向全屏生效，防跨朝向变形）' },
  { id: '16:9', label: '强制 16:9', desc: '按 16:9 宽屏比例显示' },
  { id: '4:3', label: '强制 4:3', desc: '按 4:3 传统画幅显示' },
  { id: '1:1', label: '强制 1:1', desc: '按 1:1 方形画幅显示' }
];

const FULLSCREEN_QN_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认画质', desc: '横屏全屏时保持与竖屏相同的清晰度' },
  { id: '127', label: '8K 超高清', desc: '进入全屏自动切至 8K 超高清' },
  { id: '126', label: '杜比视界', desc: '进入全屏自动切至杜比视界（兼容 Profile 8 直出，Profile 5 降级 HDR 真彩 / 4K）' },
  { id: '125', label: 'HDR 真彩', desc: '进入全屏自动切至 HDR 真彩' },
  { id: '120', label: '4K', desc: '进入全屏自动切至 4K 超清' },
  { id: '116', label: '1080P60', desc: '进入全屏自动切至 1080P 60帧' },
  { id: '112', label: '1080P+', desc: '进入全屏自动切至 1080P 高码率' },
  { id: '80', label: '1080P', desc: '进入全屏自动切至 1080P 高清' },
  { id: '64', label: '720P' }
];

const LOOP_MODE_OPTS: PickOption[] = [
  { id: 'pause', label: '播完暂停', desc: '当前视频结束后停止播放' },
  { id: 'single', label: '单集循环', desc: '重复循环播放当前视频' },
  { id: 'list', label: '顺序播放', desc: '按顺序播放当前分 P / 合集 / 播放列表，播完最后一集自动暂停（非合集单视频按自动连播推荐开关决定）' },
  { id: 'list_loop', label: '列表循环', desc: '循环播放当前分 P / 合集 / 播放列表，播完最后一集自动回到第一集，不跳出到相关推荐' },
  { id: 'reverse', label: '倒序连播', desc: '按倒序依次播放上一集，播完第 1 集后自动暂停' },
  { id: 'random', label: '随机连播', desc: '在当前分 P / 合集 / 播放列表中随机挑选下一集' }
];

const STORY_COMPLETE_MODE_OPTS: PickOption[] = [
  { id: 'follow', label: '跟随播放设置（推荐）', desc: '与播放页一致，随「播完循环模式」和「播完自动连播」联动生效' },
  { id: 'next', label: '自动连播下一条', desc: '当前 Story 视频播完后自动滑至下一条推荐' },
  { id: 'single', label: '单集循环', desc: '当前 Story 视频播完后原地循环重播，不自动切下一条' },
  { id: 'pause', label: '播完暂停', desc: '当前 Story 视频播完后停在末尾，需手动点击重播或上滑切换' }
];

const SMOOTH_OPTS: PickOption[] = [
  { id: 'auto', label: '自动', desc: '按设备与网络自动平衡' },
  { id: 'on', label: '开启', desc: '收紧缓冲、起播最高 720P，极致省流流畅' },
  { id: 'off', label: '关闭', desc: '始终优先高画质与长预缓冲' }
];

const DOLBY_VISION_MODE_OPTS: PickOption[] = [
  {
    id: DOLBY_VISION_MODE_COMPAT,
    label: '智能解锁（推荐）',
    desc: '自动解锁带 HLG / HDR10 兼容基础层的杜比视界（Profile 8）直接硬解不降级 4K；仅对无兼容层的 Profile 5 安全降级 HDR 真彩 / 4K SDR 防紫绿偏色'
  },
  {
    id: DOLBY_VISION_MODE_UNLOCK_ALL,
    label: '全部解锁（含 Profile 5）',
    desc: '对齐 PiliPlus：所有杜比视界画质均直接解锁播放，不前置降级 4K（未获杜比授权设备播放少数 Profile 5 片源可能偏色，若解码报错仍自动兜底）'
  },
  {
    id: DOLBY_VISION_MODE_DOWNGRADE,
    label: '始终降级（旧版兼容）',
    desc: '保持原有保守行为，所有杜比视界片源均自动降级至 HDR 真彩或 4K SDR'
  }
];

const ENGINE_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（推荐）', desc: '原生 AVPlayer 内核硬解 DASH（支持 HDR Vivid / HDR10 / HLG），失败自动回退 MP4' },
  { id: 'dash_mpd', label: 'AVPlayer DASH 统一时钟', desc: '原生 AVPlayer 本机回环 MPD 硬解音画分离流（支持 HDR Vivid / HDR10 / HLG）' },
  { id: 'direct_mp4', label: '直链兼容（MP4 / HLS）', desc: '原生 AVPlayer 单流 MP4 直链，弱网兼容性最佳' }
];

const CDN_OPTS: PickOption[] = [
  { id: 'auto', label: '自动', desc: '智能规避限速 PCDN/MCDN，优先国内官方 UPOS' },
  { id: 'tf_hw', label: '免流华为云 (tf_hw)', desc: '优先走 upos-tf-all-hw.bilivideo.com 官方免流节点' },
  { id: 'tf_tx', label: '免流腾讯云 (tf_tx)', desc: '优先走 upos-tf-all-tx.bilivideo.com 官方免流节点' },
  { id: 'ali', label: '阿里云 CDN (ali)', desc: '优先走 upos-sz-mirrorali 节点' },
  { id: 'tx', label: '腾讯云 CDN (tx)', desc: '优先走 upos-sz-mirrorcos 节点' },
  { id: 'hw', label: '华为云 CDN (hw)', desc: '优先走 upos-sz-mirrorhw 节点' },
  { id: 'bd', label: '百度云 CDN (bd)', desc: '优先走 upos-sz-mirrorbd 节点' },
  { id: 'akamai', label: '海外 Akamai', desc: '跨境/海外优先节点（不走国内免流）' },
  { id: 'mcdn', label: 'MCDN 原始节点', desc: '保留 B 站原始返回线路（常含 PCDN）' },
  { id: 'custom', label: '自定义 CDN 域名', desc: '手动填写任意 upos/镜像主机名' }
];

interface DirectTrafficProbeNode {
  id: string;
  label: string;
  host: string;
}

const DIRECT_TRAFFIC_PROBE_NODES: DirectTrafficProbeNode[] = [
  { id: 'tf_hw', label: '免流华为云专域', host: 'upos-tf-all-hw.bilivideo.com' },
  { id: 'tf_tx', label: '免流腾讯云专域', host: 'upos-tf-all-tx.bilivideo.com' },
  { id: 'proxy_tf', label: '官方免流代理域', host: 'proxy-tf-all-ws.bilivideo.com' }
];

const DEFAULT_SPEED_OPTS: PickOption[] = [
  { id: '0.5', label: '0.5x' },
  { id: '0.75', label: '0.75x' },
  { id: '1', label: '1.0x（默认）' },
  { id: '1.25', label: '1.25x' },
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2.0x' }
];

const FS_ORIENT_OPTS: PickOption[] = [
  { id: 'auto', label: '按视频比例自动（默认）', desc: '横屏视频自动横置，竖屏视频保持竖屏铺满' },
  { id: 'landscape', label: '始终横屏全屏', desc: '进入全屏一律旋转为横屏' },
  { id: 'portrait', label: '保持竖屏全屏', desc: '进入全屏不强制横屏旋转' }
];

const AUDIO_QN_OPTS: PickOption[] = [
  { id: '30280', label: '192K / 最高音质（推荐）', desc: '优先匹配高码率音轨（含 Hi-Res/杜比回退）' },
  { id: '30232', label: '132K 均衡音质', desc: '清晰与省流兼顾' },
  { id: '30216', label: '64K 省流音质', desc: '流量环境极省流' }
];

const LIVE_QN_OPTS: PickOption[] = [
  { id: '10000', label: '原画', desc: '最高码率直播源' },
  { id: '400', label: '蓝光', desc: '高清蓝光直播源' },
  { id: '250', label: '超清', desc: '超清直播画质' },
  { id: '150', label: '高清（默认）', desc: '起播最快、稳定流畅' },
  { id: '80', label: '流畅', desc: '弱网省流优先' }
];

const LIVE_AUDIO_BOOST_OPTS: PickOption[] = LIVE_AUDIO_BOOST_OPTIONS.map((o): PickOption => ({
  id: o.id,
  label: o.label,
  desc: o.desc
}));

const CODEC_OPTS: PickOption[] = [
  { id: 'auto', label: '自动（推荐）', desc: '4K / HDR 自动优先 H.265 降码率防卡顿，1080P 及以下优先 H.264 极速硬解' },
  { id: 'avc', label: 'H.264 / AVC', desc: '兼容度最高（4K 码率约为 HEVC 的 2~3 倍，更吃带宽）' },
  { id: 'hevc', label: 'H.265 / HEVC', desc: '全清晰度优先高压缩硬解，同等画质更省带宽与流量' },
  { id: 'av1', label: 'AV1', desc: '新一代高压缩编码（需设备硬解支持）' }
];

const BUFFER_DUR_OPTS: PickOption[] = [
  { id: '3', label: '3 秒（秒开省流）' },
  { id: '5', label: '5 秒（默认均衡）' },
  { id: '8', label: '8 秒（弱网抗抖）' },
  { id: '15', label: '15 秒（超长缓冲）' }
];

const BTR_THREAD_OPTS: PickOption[] = [
  { id: '0', label: '自动（推荐）', desc: 'Wi-Fi 默认 4 线程（高码率 6 线程），移动网络自动收敛至 2 线程' },
  { id: '2', label: '2 线程（轻载省流）', desc: '双连接并行，低功耗低流量冗余' },
  { id: '4', label: '4 线程（均衡加速）', desc: '4 路并发分片，主流 1080P / 4K 流畅加速' },
  { id: '6', label: '6 线程（高速抢带）', desc: '适合海外、高码率 4K / 8K 或单节点限速网络' },
  { id: '8', label: '8 线程（满速并发）', desc: '极限多路并发拉流，建议在高速 Wi-Fi 下开启' }
];

const BTR_CHUNK_OPTS: PickOption[] = [
  { id: '512', label: '512 KB（极速响应）', desc: '分片更细、首包与拖进度响应更快，适合弱网高丢包环境' },
  { id: '1024', label: '1 MB（均衡推荐）', desc: '兼顾首帧响应与并发吞吐效率，适合大多数网络环境' },
  { id: '2048', label: '2 MB（高带宽吞吐）', desc: '减少请求频次，适合高带宽 Wi-Fi 播放 4K / 8K 长视频' }
];

const PORTRAIT_FS_PROGRESS_POS_OPTS: PickOption[] = [
  { id: 'bottom', label: '贴紧屏幕最底边（默认）', desc: '竖屏全屏隐藏控件时，细进度线贴紧屏幕最底沿（与横屏全屏一致）' },
  { id: 'safe', label: '避让底部安全区（原样式）', desc: '竖屏全屏隐藏控件时，细进度线上移避开底部手势区与屏幕圆角' }
];

const PLAYER_CTRL_BAR_STYLE_OPTS: PickOption[] = [
  { id: 'clean', label: '简洁顶栏（默认）', desc: '全屏与宽屏顶栏仅保留返回、长标题与「更多」，弹幕开关与发弹幕合并至底栏，倍速/清晰度置底栏并收纳进「更多」' },
  { id: 'classic', label: '经典顶栏（原样式）', desc: '保留原版视频顶栏全部弹幕、画质、倍速、比例与投屏快捷按钮' }
];

const PLAYER_SUBTITLE_BTN_MODE_OPTS: PickOption[] = [
  { id: 'all', label: '全部画面显示（含竖屏半屏，默认）', desc: '竖屏半屏、横屏全屏与平板分栏均直接展示 AI 字幕控件按钮，无需进入「更多」二级菜单' },
  { id: 'fullscreen', label: '仅全屏与宽屏显示', desc: '仅在全屏与宽屏分栏展示 AI 字幕按钮，竖屏半屏保持精简顶栏' },
  { id: 'has_sub', label: '仅含字幕 / 可转写视频显示', desc: '仅当视频包含官方字幕轨或已配置语音转写 API 时显示按钮（竖屏与全屏均生效）' },
  { id: 'off', label: '隐藏控件按钮', desc: '不在播放控件栏展示字幕按钮，仅通过「更多」工具箱切换字幕' }
];

const PLAYER_SUBTITLE_BTN_TAP_OPTS: PickOption[] = [
  { id: 'toggle', label: '单击一键开关（长按选轨与样式，默认）', desc: '点击播放控件 AI 字幕按钮直接开/关当前视频字幕（无官方轨时自动打开面板），长按进入选轨与样式' },
  { id: 'menu', label: '单击打开字幕面板（长按一键开关）', desc: '点击弹出字幕轨与样式面板，长按控件按钮可一键开/关字幕' }
];

const PLAYER_AUDIO_QUICK_TARGET_OPTS: PickOption[] = [
  {
    id: PLAYER_AUDIO_QUICK_TARGET_IN_PLAYER,
    label: '留在本页听视频（默认）',
    desc: '轻点顶栏耳机钮仅拉取纯音频流并关闭画面，可继续浏览下方评论与简介；长按一键转全屏听音乐页'
  },
  {
    id: PLAYER_AUDIO_QUICK_TARGET_MUSIC_PAGE,
    label: '一键转听音乐页',
    desc: '轻点顶栏耳机钮携当前进度与合集/分 P 队列直达全屏听音乐页（大封面、滚动歌词、音质与定时关闭）；长按留在页内听视频'
  }
];

const PLAYER_SUB_ROUTE_PLAY_OPTS: PickOption[] = playerSubRoutePlayModeOptionMetas().map((m): PickOption => ({
  id: m.id,
  label: m.label,
  desc: m.desc
}));

const PLAYER_PROGRESS_BAR_MODE_OPTS: PickOption[] = [
  { id: 'always', label: '常显底部细条（默认）', desc: '隐藏播放控件与 Story 纯净模式时底边保留进度条，唤出控制栏时显示完整进度条' },
  { id: 'controls_only', label: '仅唤出控条显示', desc: '观看画面隐藏控件与 Story 纯净模式时不显示底部进度条，轻点唤出控制栏后可查看与拖动' },
  { id: 'hidden', label: '完全隐藏播放进度条', desc: '观看与唤出控制栏时均隐藏播放进度条与进度时间（全屏画面更纯净，仍支持横滑调进度）' }
];

const FULLSCREEN_CLOCK_MODE_OPTS: PickOption[] = [
  { id: 'off', label: '关闭（默认）', desc: '保持现有全屏界面，不额外显示状态信息' },
  { id: 'controls_only', label: '仅唤出控制栏时显示', desc: '全屏轻点唤出顶部控制栏时，在所选位置（默认右上角，可切至左上角）显示已选状态信息' },
  { id: 'always', label: '全屏常驻显示', desc: '唤出控制栏时融入顶栏，隐藏控制栏或锁屏时在所选角落安全区轻透常驻' }
];

const SDR_FULL_COLOR_OPTS: PickOption[] = [
  {
    id: SDR_FULL_COLOR_OFF,
    label: '关闭（默认）',
    desc: '保持现有原生 SDR 渲染行为，不改变亮度与色域，零额外耗电'
  },
  {
    id: SDR_FULL_COLOR_AI_HDR,
    label: '系统 AI-HDR（原生轻量）',
    desc: '优先使用系统 AI-HDR 提亮，支持 4K。系统通道未激活时，符合条件的视频会尝试 VPE 增强。'
  },
  {
    id: SDR_FULL_COLOR_VPE_BT2020,
    label: 'VPE 硬件 BT.2020 HLG（真转换）',
    desc: '通过硬件将 SDR 视频转换为 BT.2020。分辨率超限或转换失败时尝试系统 AI-HDR，若不可用则保持原生 SDR。'
  }
];

function optLabel(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return opts.length > 0 ? opts[0].label : '';
}

function panelTabLabel(id: string): string {
  if (id === 'comments') {
    return '评论';
  }
  if (id === 'related') {
    return '推荐';
  }
  if (id === 'ai') {
    return 'AI 总结';
  }
  return '简介';
}

function panelTabIcon(id: string): Resource {
  if (id === 'comments') {
    return $r('sys.symbol.ellipsis_message');
  }
  if (id === 'related') {
    return $r('sys.symbol.square_grid_2x2');
  }
  if (id === 'ai') {
    return $r('sys.symbol.wand_and_stars');
  }
  return $r('sys.symbol.doc_text');
}

function cdnNodeIcon(id: string): Resource {
  if (id === 'auto') {
    return $r('sys.symbol.wand_and_stars');
  }
  if (id === 'custom') {
    return $r('sys.symbol.gearshape');
  }
  if (id.startsWith('tf_') || id === 'proxy_tf') {
    return $r('sys.symbol.signal_5g');
  }
  if (id === 'akamai') {
    return $r('sys.symbol.link');
  }
  return $r('sys.symbol.cloud');
}

/**
 * 播放设置二级页（完整覆盖播放行为、画面全屏与详情页、窗口与接续、画质、引擎与线路）。
 */
@Component
export struct SettingsPlayerPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_player');
  @Prop anchorId: string = '';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('smartGripStatus') smartGripStatus: string = '';
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;
  @StorageLink(StorageKeys.CAR_LARGE_SCREEN_ACTIVE) carLargeScreenActive: boolean = false;
  @StorageLink(StorageKeys.CAR_MOBILITY_SOURCE) carMobilitySource: string = 'none';
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private actionBarSheetOpen: boolean = false;
  @State private cdnTesting: boolean = false;
  @State private cdnResults: Record<string, CdnSpeedResult> = {};
  @State private customCdnDraft: string = PrefsStore.settings().customCdnHost;
  @State private netKindLabel: string = NetUtil.getNetworkKindLabel();
  @State private netCellular: boolean = NetUtil.isCellular();
  @State private netVpn: boolean = NetUtil.isVpnActive();
  @State private dtTesting: boolean = false;
  @State private dtResults: Record<string, CdnSpeedResult> = {};
  @State private opWallInfo: OperatorWallInfo | null = null;
  @State private opWallLoading: boolean = false;
  @State private highlightAnchor: string = '';
  @State private fsPreviewTime: string = formatNowClockText();
  @State private fsPreviewBatAvailable: boolean = false;
  @State private fsPreviewBatSoc: number = 100;
  @State private fsPreviewBatCharging: boolean = false;
  @State private fsPreviewNetKind: CompactNetworkKind = 'wifi';
  @State private fsPreviewNetLabel: string = 'Wi-Fi';
  @State private displayHdrLabels: string[] = SafeArea.getSupportedHdrFormatLabels();
  @State private displayColorSpaceLabels: string[] = SafeArea.getSupportedColorSpaceLabels();
  @State private aiHdrDisplaySupported: boolean = SafeArea.isDisplayAiHdrSupported();
  @State private aiHdrProbeTier: number = 0;
  @State private aiHdrSupported: boolean = false;
  @State private vpeHardwareSupported: boolean = false;
  @State private vpeProbeTier: number = 0;
  @State private sysAiHdrDone: boolean = false;
  @State private sysAiHdrEnabled: boolean | null = null;
  @State private entered: boolean = true;
  @State private headerScrolled: boolean = false;

  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private opWallSeq: number = 0;
  private anchorScrolled: boolean = false;
  private behaviorCardY: number = -1;
  private liveBehaviorRowY: number = -1;
  private showControlsOnAutoPlayRowY: number = -1;
  private playerShowCoverRowY: number = -1;
  private largeScreenDirectFsRowY: number = -1;
  private storyAutoVerticalRowY: number = -1;
  private storyAutoAllRowY: number = -1;
  private storyRailRowY: number = -1;
  private storyCardHeroRowY: number = -1;
  private storyQuickSwipeRowY: number = -1;
  private storyCompleteModeRowY: number = -1;
  private sleepTimerRowY: number = -1;
  private portraitFsNoAutoNextRowY: number = -1;
  private pauseAutoNextCommentsRowY: number = -1;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private pageDisposed: boolean = false;
  private aiHdrSubscribed: boolean = false;
  private aiHdrUnsub: () => void = () => {};

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.syncFromStore();
    this.refreshNetworkStatus();
    this.refreshSdrColorCapabilities(false);
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.wave.cancelEnter();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
    this.aiHdrUnsub();
    this.aiHdrUnsub = () => {};
    this.aiHdrSubscribed = false;
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private currentSdrColorCaps(): SdrColorCapabilities {
    return {
      aiHdrSupported: this.aiHdrSupported,
      vpeHardwareSupported: this.vpeHardwareSupported
    };
  }

  private syncResolvedAiHdrTier(): void {
    this.sysAiHdrEnabled = getCachedSystemAiHdrEnabled();
    this.sysAiHdrDone = isSystemAiHdrProbeDone();
    this.aiHdrProbeTier = getAiHdrProbeTier(false);
    this.aiHdrSupported = this.aiHdrProbeTier >= AI_HDR_PROBE_TIER_COMPAT_FALLBACK;
  }

  private refreshSdrColorCapabilities(forceRefreshVpe: boolean = false): void {
    this.displayHdrLabels = SafeArea.getSupportedHdrFormatLabels();
    this.displayColorSpaceLabels = SafeArea.getSupportedColorSpaceLabels();
    this.aiHdrDisplaySupported = SafeArea.isDisplayAiHdrSupported();
    this.vpeProbeTier = getVpeSdr2HdrProbeTier(forceRefreshVpe);
    this.vpeHardwareSupported = isVpeSdr2HdrHardwareSupported(false);
    this.syncResolvedAiHdrTier();
    const canProbeSysAiHdr: boolean = shouldProbeSystemAiHdr(
      this.aiHdrDisplaySupported,
      this.displayHdrLabels.length > 0,
      this.displayColorSpaceLabels.indexOf('BT.2020') >= 0,
      this.vpeProbeTier
    );
    if (!canProbeSysAiHdr) {
      this.sysAiHdrEnabled = null;
      return;
    }
    if (!this.aiHdrSubscribed) {
      this.aiHdrSubscribed = true;
      this.aiHdrUnsub = subscribeColorCapabilityChange(() => {
        if (!this.pageDisposed) {
          this.syncResolvedAiHdrTier();
        }
      });
    }
    void probeSystemAiHdrEnabled(forceRefreshVpe);
  }

  private sdrColorHardwareSummary(): string {
    const parts: string[] = [];
    if (this.displayColorSpaceLabels.indexOf('BT.2020') >= 0) {
      parts.push('屏幕色域：BT.2020');
    }
    const aiHdrSummary: string = this.aiHdrProbeTier >= AI_HDR_PROBE_TIER_EXACT
      ? '支持'
      : (this.aiHdrSupported ? '兼容放行' : '不支持');
    parts.push('系统 AI-HDR：' + aiHdrSummary);
    if (this.aiHdrSupported && this.sysAiHdrEnabled !== null) {
      parts.push('系统全彩：' + (this.sysAiHdrEnabled ? '已开启' : '未开启'));
    }
    const vpeSummary: string = this.vpeProbeTier >= VPE_PROBE_TIER_EXACT
      ? '支持' : (this.vpeHardwareSupported ? '兼容尝试' : '不支持');
    parts.push('VPE BT.2020：' + vpeSummary);
    return parts.join(' · ');
  }

  private sdrFullColorValueText(): string {
    return sdrFullColorSettingsValueText(this.cfg.sdrFullColorMode, this.currentSdrColorCaps());
  }

  private sdrFullColorRowSubtitle(): string {
    const mode: string = normalizeSdrFullColorMode(this.cfg.sdrFullColorMode);
    const caps: SdrColorCapabilities = this.currentSdrColorCaps();
    const hw: string = this.sdrColorHardwareSummary();
    if (!hasAnySdrColorHardwareSupport(caps)) {
      if (mode !== SDR_FULL_COLOR_OFF) {
        return '已同步「' + sdrFullColorShortLabel(mode) + '」，但当前设备不支持硬件全彩管线，已自动回退原生 SDR（原生 HDR 视频不受影响）；' + hw;
      }
      return '需屏幕支持 VIDEO_AIHDR 或系统开放 VPE SDR2HDR 硬件管线，当前设备暂不支持（原生 HDR 视频不受影响）；' + hw;
    }
    if (mode === SDR_FULL_COLOR_OFF) {
      return '适配类全彩视频观感（可选系统 AI-HDR / 硬件 VPE BT.2020，默认关闭不改原画）；' + hw;
    }
    if (!isSdrColorModeSelectable(mode, caps)) {
      return '已选「' + sdrFullColorShortLabel(mode) + '」但当前设备不支持该管线，播放时将自动回退；' + hw;
    }
    const scopes: string[] = ['播放页/直播'];
    if (this.cfg.sdrFullColorStory) {
      scopes.push('Story');
    }
    if (this.cfg.sdrFullColorPip) {
      scopes.push('小窗');
    }
    if (mode === SDR_FULL_COLOR_AI_HDR && !this.sysAiHdrDone && !this.aiHdrDisplaySupported) {
      return '已选择系统 AI-HDR，正在确认系统状态 · ' + hw;
    }
    if (mode === SDR_FULL_COLOR_AI_HDR && !isNativeSystemAiHdrConfirmedReady(
      this.aiHdrDisplaySupported,
      this.sysAiHdrEnabled,
      this.displayHdrLabels.length > 0,
      this.displayColorSpaceLabels.indexOf('BT.2020') >= 0,
      this.sysAiHdrDone
    )) {
      const bridgeNote: string = this.vpeHardwareSupported
        ? '系统通道未激活，符合条件的视频会尝试 VPE 增强'
        : '系统侧未激活，请在系统显示设置中打开画质增强';
      return '已选择「系统 AI-HDR」（' + bridgeNote + '）· 范围：' + scopes.join(' / ') + '；' + hw;
    }
    return '已选择「' + sdrFullColorShortLabel(mode) + '」· 范围：' + scopes.join(' / ') + '（原生 HDR 视频仍优先原生管线，运行时会增加耗电）；' + hw;
  }

  private syncFromStore(): void {
    const next: AppSettings = PrefsStore.settings();
    this.cfg = next;
    this.lastRev = this.settingsRev;
    this.customCdnDraft = next.customCdnHost;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private toggleHideTripleActionButton(hide: boolean): void {
    this.save((c: AppSettings) => {
      const nextBar: PlayerActionBarConfig = clonePlayerActionBarConfig(normalizePlayerActionBarConfig(c.playerActionBar));
      nextBar.items = setPlayerActionBarTripleHidden(nextBar.items, hide);
      c.playerActionBar = nextBar;
    });
    Toast.ok(hide
      ? '已隐藏详情页与工具箱的独立「一键三连」按钮（长按「点赞」仍可三连）'
      : '已恢复显示独立「一键三连」按钮');
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private tryScrollStoryQuickSwipeAnchor(): void {
    if (this.anchorScrolled || this.behaviorCardY < 0) {
      return;
    }
    let rowY: number = -1;
    if (this.anchorId === 'live_behavior' && this.liveBehaviorRowY >= 0) {
      rowY = this.liveBehaviorRowY;
    } else if (this.anchorId === 'show_controls_on_auto_play' && this.showControlsOnAutoPlayRowY >= 0) {
      rowY = this.showControlsOnAutoPlayRowY;
    } else if (this.anchorId === 'player_show_cover' && this.playerShowCoverRowY >= 0) {
      rowY = this.playerShowCoverRowY;
    } else if (this.anchorId === 'large_screen_direct_fs' && this.largeScreenDirectFsRowY >= 0) {
      rowY = this.largeScreenDirectFsRowY;
    } else if (this.anchorId === 'story_auto_vertical' && this.storyAutoVerticalRowY >= 0) {
      rowY = this.storyAutoVerticalRowY;
    } else if (this.anchorId === 'story_auto_all' && this.storyAutoAllRowY >= 0) {
      rowY = this.storyAutoAllRowY;
    } else if (this.anchorId === 'story_rail_layout' && this.storyRailRowY >= 0) {
      rowY = this.storyRailRowY;
    } else if (this.anchorId === 'story_card_hero' && this.storyCardHeroRowY >= 0) {
      rowY = this.storyCardHeroRowY;
    } else if (this.anchorId === 'story_quick_swipe' && this.storyQuickSwipeRowY >= 0) {
      rowY = this.storyQuickSwipeRowY;
    } else if (this.anchorId === 'story_complete_mode' && this.storyCompleteModeRowY >= 0) {
      rowY = this.storyCompleteModeRowY;
    } else if (this.anchorId === 'sleep_timer' && this.sleepTimerRowY >= 0) {
      rowY = this.sleepTimerRowY;
    } else if (this.anchorId === 'portrait_fs_no_auto_next_related' && this.portraitFsNoAutoNextRowY >= 0) {
      rowY = this.portraitFsNoAutoNextRowY;
    } else if (this.anchorId === 'pause_auto_next_comments' && this.pauseAutoNextCommentsRowY >= 0) {
      rowY = this.pauseAutoNextCommentsRowY;
    }
    if (rowY >= 0) {
      this.anchorScrolled = true;
      const absY: number = this.behaviorCardY + rowY;
      const targetY: number = Math.max(0, absY - FloatingBarSpec.contentTopPad(this.topInset, false) - 24);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private progressBarModeId(): string {
    if (this.cfg.hidePlayerProgressBar) {
      return 'hidden';
    }
    return this.cfg.hiddenBottomProgress ? 'always' : 'controls_only';
  }

  private progressBarModeValueText(): string {
    const mode: string = this.progressBarModeId();
    if (mode === 'hidden') {
      return '完全隐藏';
    }
    if (mode === 'controls_only') {
      return '仅控条显示';
    }
    return '常显底部细条';
  }

  private fullscreenClockModeId(): string {
    if (this.cfg.fullscreenClockMode === 'controls_only' || this.cfg.fullscreenClockMode === 'always') {
      return this.cfg.fullscreenClockMode;
    }
    return 'off';
  }

  private fsStatusShowTime(): boolean {
    if (!this.cfg.fullscreenClockShowTime && !this.cfg.fullscreenClockShowBattery && !this.cfg.fullscreenClockShowNetwork) {
      return true;
    }
    return this.cfg.fullscreenClockShowTime;
  }

  private fsStatusQuickSide(): FsStatusQuickSide {
    return resolveFsStatusQuickSide(this.cfg.playerLayout);
  }

  private setFsStatusQuickSide(side: 'top_right' | 'top_left'): void {
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.playerLayout = applyFsStatusQuickSide(c.playerLayout, side);
    });
  }

  private toggleFsStatusTopLeft(toLeft: boolean): void {
    this.setFsStatusQuickSide(toLeft ? 'top_left' : 'top_right');
    Toast.ok(toLeft
      ? '已将全屏时间与状态切至左上角'
      : '已恢复全屏时间与状态在右上角显示');
  }

  private fullscreenClockModeValueText(): string {
    const mode: string = this.fullscreenClockModeId();
    if (mode === 'off') {
      return '关闭';
    }
    const showTime: boolean = this.fsStatusShowTime();
    const showBat: boolean = this.cfg.fullscreenClockShowBattery;
    const showNet: boolean = this.cfg.fullscreenClockShowNetwork;
    const items: string = (showTime && showBat && showNet)
      ? '全部3项'
      : fullscreenStatusItemsSummary(showTime, showBat, showNet);
    const side: FsStatusQuickSide = this.fsStatusQuickSide();
    const sideSuffix: string = side === 'top_right' ? '' : (' · ' + fsStatusQuickSideShortLabel(side));
    return (mode === 'always' ? '常驻 · ' : '仅控条 · ') + items + sideSuffix;
  }

  private refreshFsStatusPreview(): void {
    this.fsPreviewTime = formatNowClockText();
    const bat: CompactBatteryStatus = readCompactBatteryStatus();
    this.fsPreviewBatAvailable = bat.available;
    this.fsPreviewBatSoc = bat.soc;
    this.fsPreviewBatCharging = bat.charging;
    const net: CompactNetworkStatus = NetUtil.getCompactNetworkStatus();
    this.fsPreviewNetKind = net.kind;
    this.fsPreviewNetLabel = net.label;
  }

  private toggleFsStatusItem(item: 'time' | 'battery' | 'network'): void {
    const curTime: boolean = this.fsStatusShowTime();
    const curBat: boolean = this.cfg.fullscreenClockShowBattery;
    const curNet: boolean = this.cfg.fullscreenClockShowNetwork;
    let nextTime: boolean = curTime;
    let nextBat: boolean = curBat;
    let nextNet: boolean = curNet;
    if (item === 'time') {
      nextTime = !curTime;
    } else if (item === 'battery') {
      nextBat = !curBat;
    } else {
      nextNet = !curNet;
    }
    if (!nextTime && !nextBat && !nextNet) {
      Haptics.tick();
      Toast.info('至少保留一项显示内容，如需隐藏请选择「关闭」');
      return;
    }
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.fullscreenClockShowTime = nextTime;
      c.fullscreenClockShowBattery = nextBat;
      c.fullscreenClockShowNetwork = nextNet;
    });
  }

  @Builder
  private fsStatusPreviewPill() {
    Row({ space: 5 }) {
      if (this.fsStatusShowTime()) {
        Row({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(11.5)
            .fontColor(['#D9FFFFFF'])
          Text(this.fsPreviewTime)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
        }
        .alignItems(VerticalAlign.Center)
      }
      if (this.fsStatusShowTime() && (this.cfg.fullscreenClockShowNetwork || this.cfg.fullscreenClockShowBattery)) {
        Row().width(1).height(9.5).borderRadius(0.5).backgroundColor('#40FFFFFF')
      }
      if (this.cfg.fullscreenClockShowNetwork) {
        Row({ space: 3 }) {
          SymbolGlyph(networkSymbolOf(this.fsPreviewNetKind))
            .fontSize(11.5)
            .fontColor([this.fsPreviewNetKind === 'none' ? '#FBBF24' : '#D9FFFFFF'])
          Text(this.fsPreviewNetLabel)
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
        }
        .alignItems(VerticalAlign.Center)
      }
      if (this.cfg.fullscreenClockShowNetwork && this.cfg.fullscreenClockShowBattery) {
        Row().width(1).height(9.5).borderRadius(0.5).backgroundColor('#40FFFFFF')
      }
      if (this.cfg.fullscreenClockShowBattery) {
        Row({ space: 3 }) {
          SymbolGlyph(batterySymbolOf(this.fsPreviewBatAvailable, this.fsPreviewBatSoc, this.fsPreviewBatCharging))
            .fontSize(12.5)
            .fontColor([this.fsPreviewBatCharging
              ? '#34D399'
              : ((this.fsPreviewBatAvailable && this.fsPreviewBatSoc <= 20) ? '#FF6B6B' : '#D9FFFFFF')])
          Text(this.fsPreviewBatAvailable ? (this.fsPreviewBatSoc + '%') : '--%')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .padding({ left: 9, right: 9, top: 4, bottom: 4 })
    .borderRadius(Tokens.rPill)
    .backgroundColor('#66000000')
    .border({ width: 0.5, color: '#2EFFFFFF' })
    .alignItems(VerticalAlign.Center)
  }

  private storyImmersiveTriggerSummary(): string {
    return storyImmersiveTriggerSummary(
      this.cfg.storyTapMode,
      this.cfg.storyTwoFingerImmersive,
      this.cfg.storyHideImmersiveBtn
    );
  }

  private pipControlsValueText(): string {
    return formatPipControlsSummary(
      this.cfg.inAppPipShowSeekBtns,
      this.cfg.inAppPipShowEpisodeBtns,
      this.cfg.inAppPipShowTimeInfo
    );
  }

  private pipControlsPresetId(): PipControlsPresetId {
    return resolvePipControlsPresetId(
      this.cfg.inAppPipShowSeekBtns,
      this.cfg.inAppPipShowEpisodeBtns,
      this.cfg.inAppPipShowTimeInfo
    );
  }

  private applyPipControlsPreset(showSeek: boolean, showEp: boolean, showTime: boolean): void {
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.inAppPipShowSeekBtns = showSeek;
      c.inAppPipShowEpisodeBtns = showEp;
      c.inAppPipShowTimeInfo = showTime;
    });
  }

  private pipPreviewRewindSymbol(): Resource {
    const sec: number = resolvePipSeekStepSec(this.cfg.doubleTapSeekSec);
    if (sec >= 30) {
      return $r('sys.symbol.gobackward_30');
    }
    if (sec >= 15) {
      return $r('sys.symbol.gobackward_15');
    }
    return $r('sys.symbol.gobackward_10');
  }

  private pipPreviewForwardSymbol(): Resource {
    const sec: number = resolvePipSeekStepSec(this.cfg.doubleTapSeekSec);
    if (sec >= 30) {
      return $r('sys.symbol.goforward_30');
    }
    if (sec >= 15) {
      return $r('sys.symbol.goforward_15');
    }
    return $r('sys.symbol.goforward_10');
  }

  private refreshNetworkStatus(): void {
    this.netKindLabel = NetUtil.getNetworkKindLabel();
    this.netCellular = NetUtil.isCellular();
    this.netVpn = NetUtil.isVpnActive();
  }

  private cloneSpeedMap(src: Record<string, CdnSpeedResult>): Record<string, CdnSpeedResult> {
    const next: Record<string, CdnSpeedResult> = {};
    const keys: string[] = Object.keys(src);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = src[keys[i]];
    }
    return next;
  }

  private async refreshOperatorWallInfo(): Promise<void> {
    const seq: number = ++this.opWallSeq;
    this.opWallLoading = true;
    const info: OperatorWallInfo = await NetUtil.probeOperatorWallInfo();
    if (seq !== this.opWallSeq) {
      return;
    }
    this.opWallInfo = info;
    this.opWallLoading = false;
  }

  private operatorWallStatusText(): string {
    if (this.opWallLoading) {
      return '检测中...';
    }
    if (this.opWallInfo === null) {
      return '待检测';
    }
    return this.opWallInfo.operatorLabel;
  }

  private operatorWallStatusColor(): string {
    if (this.opWallLoading || this.opWallInfo === null) {
      return Tokens.dim2;
    }
    if (this.opWallInfo.isFreeFlowCarrier) {
      return Tokens.ok;
    }
    return this.opWallInfo.ok ? Tokens.warn : Tokens.err;
  }

  private directTrafficSubtitle(): string {
    if (!this.cfg.biliDirectTraffic) {
      return '移动数据下拦截 PCDN/海外节点，优先官方免流专域（点左侧查看说明与检测）';
    }
    if (this.netVpn) {
      return '已开启 · 检测到 VPN/代理，当前不会走运营商免流（点左侧查看详情）';
    }
    if (this.netCellular) {
      return '已生效（移动数据）· 优先官方免流专域并过滤 PCDN（点左侧测速与说明）';
    }
    return '已开启（当前 ' + this.netKindLabel + '，切至移动数据自动生效 · 点左侧测速与说明）';
  }

  private directTrafficBadgeText(): string {
    if (!this.cfg.biliDirectTraffic) {
      return '未开启';
    }
    if (this.netVpn) {
      return '代理阻断中';
    }
    if (this.netCellular) {
      return '蜂窝已生效';
    }
    return '待切移动数据';
  }

  private directTrafficBadgeColor(): string {
    if (!this.cfg.biliDirectTraffic) {
      return Tokens.dim2;
    }
    if (this.netVpn) {
      return Tokens.err;
    }
    if (this.netCellular) {
      return Tokens.ok;
    }
    return Tokens.accent;
  }

  private toggleDirectTraffic(v: boolean): void {
    this.save((c: AppSettings) => { c.biliDirectTraffic = v; });
    this.refreshNetworkStatus();
    if (v) {
      if (this.netVpn) {
        Toast.info('已开启定向流量支持，但检测到 VPN/代理，关闭代理后免流才会生效');
      } else if (this.netCellular) {
        Toast.ok('已开启 B 站定向流量支持，移动数据下已切换官方免流专域');
      } else {
        Toast.ok('已开启 B 站定向流量支持，切至移动数据后自动生效');
      }
    } else {
      Toast.info('已关闭 B 站定向流量支持');
    }
  }

  private async runDirectTrafficProbe(): Promise<void> {
    if (this.dtTesting) {
      return;
    }
    this.refreshNetworkStatus();
    this.dtTesting = true;
    this.dtResults = {};
    Haptics.tap();
    const wallTask: Promise<void> = this.refreshOperatorWallInfo();
    const tasks: Array<Promise<void>> = [];
    for (let i = 0; i < DIRECT_TRAFFIC_PROBE_NODES.length; i++) {
      const node: DirectTrafficProbeNode = DIRECT_TRAFFIC_PROBE_NODES[i];
      tasks.push(
        NetUtil.testCdnNode(node.id, node.host).then((res: CdnSpeedResult) => {
          const nextMap: Record<string, CdnSpeedResult> = this.cloneSpeedMap(this.dtResults);
          nextMap[res.nodeId] = res;
          this.dtResults = nextMap;
        })
      );
    }
    tasks.push(wallTask);
    await Promise.all(tasks);
    this.dtTesting = false;
    Haptics.success();
    Toast.ok('官方免流专域与网段检测完成');
  }

  private async runCdnSpeedTest(): Promise<void> {
    if (this.cdnTesting) {
      return;
    }
    this.cdnTesting = true;
    this.cdnResults = {};
    Haptics.tap();
    const tasks: Array<Promise<void>> = [];
    for (let i = 0; i < CDN_PRESET_NODES.length; i++) {
      const node: CdnNodeSpec = CDN_PRESET_NODES[i];
      const host: string = node.id === 'custom' ? this.customCdnDraft.trim() : node.host;
      if (host !== '') {
        tasks.push(
          NetUtil.testCdnNode(node.id, host).then((res: CdnSpeedResult) => {
            const nextMap: Record<string, CdnSpeedResult> = this.cloneSpeedMap(this.cdnResults);
            nextMap[res.nodeId] = res;
            this.cdnResults = nextMap;
          })
        );
      }
    }
    await Promise.all(tasks);
    this.cdnTesting = false;
    Haptics.success();
    Toast.ok('CDN 节点延迟测速完成');
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private openSheet(k: string): void {
    if (k === 'fullscreenClockMode') {
      this.refreshFsStatusPreview();
    }
    this.sheetKind = k;
    this.sheetOpen = true;
  }

  private orderedPanelTabIds(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.cfg.infoPanelTabs.length; i++) {
      const id: string = this.cfg.infoPanelTabs[i];
      if (ALL_PANEL_TAB_IDS.indexOf(id) >= 0 && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    for (let i = 0; i < ALL_PANEL_TAB_IDS.length; i++) {
      const id: string = ALL_PANEL_TAB_IDS[i];
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    return out;
  }

  private isPanelTabEffectivelyOn(tabId: string): boolean {
    if (this.cfg.infoPanelTabs.indexOf(tabId) < 0) {
      return false;
    }
    if (tabId === 'ai' && !this.cfg.aiSummaryOn) {
      return false;
    }
    return true;
  }

  private panelTabSubtitle(tabId: string): string {
    if (tabId === 'ai' && !this.cfg.aiSummaryOn) {
      return 'AI 总结总开关已关闭 · 开启此项将同步启用 AI 总结';
    }
    if (tabId === 'comments' && (this.cfg.hideVideoComments || this.cfg.hideBangumiComments)) {
      return '当前已在「动态与评论」开启隐藏评论区，对应类型视频将不显示评论标签';
    }
    return '';
  }

  private panelTabsSummaryText(): string {
    const labels: string[] = ['简介'];
    for (let i = 0; i < this.cfg.infoPanelTabs.length; i++) {
      const id: string = this.cfg.infoPanelTabs[i];
      if (id === 'ai' && !this.cfg.aiSummaryOn) {
        continue;
      }
      if (id === 'comments' || id === 'related' || id === 'ai') {
        labels.push(panelTabLabel(id));
      }
    }
    return labels.join(' / ');
  }

  private wideSplitRatioSummaryText(): string {
    const r: number = normalizeWideSplitRatio(this.cfg.playerWideSplitRatio);
    if (r <= 0) {
      return '默认（对齐官方）';
    }
    const leftPct: number = Math.round(r * 100);
    return leftPct + '% : ' + (100 - leftPct) + '%';
  }

  private wideSplitRatioSelectedId(): string {
    const r: number = normalizeWideSplitRatio(this.cfg.playerWideSplitRatio);
    if (r <= 0) {
      return '0';
    }
    for (let i = 1; i < WIDE_SPLIT_RATIO_OPTS.length; i++) {
      const optVal: number = Number(WIDE_SPLIT_RATIO_OPTS[i].id);
      if (Math.abs(optVal - r) <= 0.005) {
        return WIDE_SPLIT_RATIO_OPTS[i].id;
      }
    }
    return '';
  }

  private dualSplitRatioSummaryText(): string {
    const r: number = normalizeDualSplitRatio(this.cfg.playerDualSplitRatio);
    if (r <= 0) {
      return '默认（48:52）';
    }
    const leftPct: number = Math.round(r * 100);
    return leftPct + '% : ' + (100 - leftPct) + '%';
  }

  private dualSplitRatioSelectedId(): string {
    const r: number = normalizeDualSplitRatio(this.cfg.playerDualSplitRatio);
    if (r <= 0) {
      return '0';
    }
    for (let i = 1; i < DUAL_SPLIT_RATIO_OPTS.length; i++) {
      const optVal: number = Number(DUAL_SPLIT_RATIO_OPTS[i].id);
      if (Math.abs(optVal - r) <= 0.005) {
        return DUAL_SPLIT_RATIO_OPTS[i].id;
      }
    }
    return '';
  }

  private setPanelTabEnabled(tabId: string, enable: boolean): void {
    let syncedAiOn: boolean = false;
    this.save((c: AppSettings) => {
      const next: string[] = c.infoPanelTabs.filter((x: string) => x !== tabId);
      if (enable) {
        next.push(tabId);
        if (tabId === 'ai' && !c.aiSummaryOn) {
          c.aiSummaryOn = true;
          syncedAiOn = true;
        }
      } else if (c.defaultVideoTab === tabId) {
        c.defaultVideoTab = 'intro';
      }
      c.infoPanelTabs = next;
    });
    if (syncedAiOn) {
      Toast.ok('已开启「AI 总结」标签并同步启用 AI 总结功能');
    }
  }

  private movePanelTab(tabId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.infoPanelTabs.slice();
      const idx: number = next.indexOf(tabId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.infoPanelTabs = next;
      }
    });
  }

  @Builder
  playerSheet() {
    if (this.sheetKind === 'storyRail') {
      StoryRailSettingsSheet({
        draft: this.cfg.storyRailLayout,
        onChange: (raw: string) => { this.save((c: AppSettings) => { c.storyRailLayout = raw; }); },
        onClose: () => { this.sheetOpen = false; }
      })
    } else if (this.sheetKind === 'panelTabs') {
      Column({ space: 10 }) {
        Row() {
          Text('信息面板标签页')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('恢复默认')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => {
                c.infoPanelTabs = DEFAULT_PANEL_TAB_IDS.slice();
                c.aiSummaryOn = true;
              });
              Toast.ok('已恢复默认标签顺序（简介 / 评论 / AI 总结）');
            })
        }
        .width('100%')

        Text('「简介」常驻首位；可自定义显示以下标签并点击上下箭头调整先后顺序：')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .width('100%')

        ForEach(this.orderedPanelTabIds(), (tabId: string) => {
          SettingsReorderToggleRow({
            icon: panelTabIcon(tabId),
            title: panelTabLabel(tabId),
            subtitle: this.panelTabSubtitle(tabId),
            isOn: this.isPanelTabEffectivelyOn(tabId),
            showMoveArrows: this.cfg.infoPanelTabs.indexOf(tabId) >= 0 && this.cfg.infoPanelTabs.length > 1,
            canMoveUp: this.cfg.infoPanelTabs.indexOf(tabId) > 0,
            canMoveDown: this.cfg.infoPanelTabs.indexOf(tabId) >= 0 &&
              this.cfg.infoPanelTabs.indexOf(tabId) < this.cfg.infoPanelTabs.length - 1,
            pillSurface: true,
            entered: this.entered,
            cardDelay: 0,
            onMoveUp: () => { this.movePanelTab(tabId, -1); },
            onMoveDown: () => { this.movePanelTab(tabId, 1); },
            onChanged: (val: boolean) => { this.setPanelTabEnabled(tabId, val); }
          })
        }, (tabId: string) => 'ptab_stable_' + tabId)

        if (!this.cfg.aiSummaryOn) {
          Row({ space: 8 }) {
            Text('AI 总结总开关当前已关闭，前往 AI 总结页可配置接口与模型。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .layoutWeight(1)
            Text('去配置')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                this.sheetOpen = false;
                this.stack.pushPathByName('settings_ai', null);
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .alignItems(VerticalAlign.Center)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'portraitFsProgressPos') {
      OptionSheetContent({
        title: '竖屏全屏进度条位置',
        options: PORTRAIT_FS_PROGRESS_POS_OPTS,
        selectedId: this.cfg.portraitFsProgressPos === 'safe' ? 'safe' : 'bottom',
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.portraitFsProgressPos = id === 'safe' ? 'safe' : 'bottom'; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'aspectLandscape') {
      OptionSheetContent({
        title: '横屏视频默认画面比例',
        options: ASPECT_MODE_OPTS,
        selectedId: this.cfg.landscapeAspectRatio,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.landscapeAspectRatio = id;
            c.savedAspectRatio = id;
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'aspectPortrait') {
      OptionSheetContent({
        title: '竖屏视频默认画面比例',
        options: ASPECT_MODE_OPTS,
        selectedId: this.cfg.portraitAspectRatio,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.portraitAspectRatio = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'loopMode') {
      OptionSheetContent({
        title: '播完循环模式',
        options: LOOP_MODE_OPTS,
        selectedId: this.cfg.playLoopMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playLoopMode = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'storyCompleteMode') {
      OptionSheetContent({
        title: 'Story 播完行为',
        options: STORY_COMPLETE_MODE_OPTS,
        selectedId: normalizeStoryCompleteMode(this.cfg.storyCompleteMode),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.storyCompleteMode = normalizeStoryCompleteMode(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'sleepTimer') {
      SleepTimerSheetView({
        isLive: false,
        isAudioContext: false,
        bottomInset: this.bottomInset,
        showHeader: true,
        idPrefix: 'settings_sleep_sheet',
        onDismiss: () => {
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'wideSplitRatio') {
      OptionSheetContent({
        title: '大屏分栏视频区比例',
        options: WIDE_SPLIT_RATIO_OPTS,
        selectedId: this.wideSplitRatioSelectedId(),
        onPick: (id: string) => {
          const nextRatio: number = normalizeWideSplitRatio(Number(id));
          this.save((c: AppSettings) => { c.playerWideSplitRatio = nextRatio; });
          this.sheetOpen = false;
          Toast.ok(nextRatio <= 0 ? '已恢复对齐官方默认分栏比例' : ('已设为 ' + Math.round(nextRatio * 100) + '% : ' + (100 - Math.round(nextRatio * 100)) + '%'));
        }
      })
    } else if (this.sheetKind === 'dualSplitRatio') {
      OptionSheetContent({
        title: '下方双栏评论区比例',
        options: DUAL_SPLIT_RATIO_OPTS,
        selectedId: this.dualSplitRatioSelectedId(),
        onPick: (id: string) => {
          const nextRatio: number = normalizeDualSplitRatio(Number(id));
          this.save((c: AppSettings) => { c.playerDualSplitRatio = nextRatio; });
          this.sheetOpen = false;
          Toast.ok(nextRatio <= 0 ? '已恢复默认双栏比例（48% : 52%）' : ('已设为 ' + Math.round(nextRatio * 100) + '% : ' + (100 - Math.round(nextRatio * 100)) + '%'));
        }
      })
    } else if (this.sheetKind === 'infoBoxStyle') {
      PlayerInfoBoxStyleSheet({
        selectedStyle: normalizePlayerInfoBoxStyle(this.cfg.playerInfoBoxStyle),
        onSelect: (style: PlayerInfoBoxStyle) => {
          const normalized: PlayerInfoBoxStyle = normalizePlayerInfoBoxStyle(style);
          this.save((c: AppSettings) => { c.playerInfoBoxStyle = normalized; });
          Toast.ok(playerInfoBoxStyleToastText(normalized));
        }
      })
    } else if (this.sheetKind === 'defaultTab') {
      OptionSheetContent({
        title: '进入视频页默认页面',
        options: DEFAULT_TAB_OPTS,
        selectedId: this.cfg.defaultVideoTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.defaultVideoTab = id;
            if (id === 'comments' || id === 'related' || id === 'ai') {
              const tabs: string[] = c.infoPanelTabs.slice();
              if (tabs.indexOf(id) < 0) {
                tabs.push(id);
                c.infoPanelTabs = tabs;
              }
              if (id === 'ai' && !c.aiSummaryOn) {
                c.aiSummaryOn = true;
              }
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'wifiQn') {
      OptionSheetContent({
        title: 'Wi-Fi 默认分辨率',
        options: WIFI_QN_OPTS,
        selectedId: String(this.cfg.wifiQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.wifiQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'fsQn') {
      OptionSheetContent({
        title: '全屏独立默认分辨率',
        options: FULLSCREEN_QN_OPTS,
        selectedId: String(this.cfg.fullscreenQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.fullscreenQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cellQn') {
      OptionSheetContent({
        title: '流量默认分辨率',
        options: CELL_QN_OPTS,
        selectedId: String(this.cfg.cellularQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.cellularQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'storyQn') {
      OptionSheetContent({
        title: 'Story 模式分辨率',
        options: STORY_QN_OPTS,
        selectedId: String(this.cfg.storyQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.storyQuality = Number(id);
            c.storyQualityMigratedV2 = true;
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'smooth') {
      OptionSheetContent({
        title: '流畅优先',
        options: SMOOTH_OPTS,
        selectedId: this.cfg.smoothPriority,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.smoothPriority = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'engine') {
      OptionSheetContent({
        title: '播放引擎',
        options: ENGINE_OPTS,
        selectedId: this.cfg.playerEngine,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerEngine = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'defSpeed') {
      OptionSheetContent({
        title: '默认播放倍速',
        options: DEFAULT_SPEED_OPTS,
        selectedId: String(this.cfg.defaultPlaybackSpeed),
        onPick: (id: string) => {
          const sp: number = Number(id);
          this.save((c: AppSettings) => { c.defaultPlaybackSpeed = Number.isFinite(sp) && sp > 0 ? sp : 1.0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'fsOrient') {
      OptionSheetContent({
        title: '默认全屏方向',
        options: FS_ORIENT_OPTS,
        selectedId: this.cfg.fullscreenOrientation,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.fullscreenOrientation = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'ctrlBarStyle') {
      Column({ space: 10 }) {
        OptionSheetContent({
          title: '视频控制栏布局',
          options: PLAYER_CTRL_BAR_STYLE_OPTS,
          selectedId: this.cfg.playerControlBarStyle === 'classic' ? 'classic' : 'clean',
          onPick: (id: string) => {
            this.save((c: AppSettings) => { c.playerControlBarStyle = id === 'classic' ? 'classic' : 'clean'; });
            this.sheetOpen = false;
          }
        })
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(15)
            .fontColor([Tokens.accent])
          Text('进一步自定义顶栏距顶、底栏、锁屏键与按钮位置')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([Tokens.accent])
        }
        .id('settings_player_open_layout_from_sheet')
        .width('100%')
        .padding({ left: 14, right: 12, top: 10, bottom: 10 })
        .margin({ left: 16, right: 16, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.accentSoft)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          Haptics.tap();
          this.sheetOpen = false;
          this.stack.pushPathByName('settings_player_layout', null);
        })
      }
      .width('100%')
    } else if (this.sheetKind === 'subtitleBtnMode') {
      OptionSheetContent({
        title: '播放控件显示 AI 字幕按钮',
        options: PLAYER_SUBTITLE_BTN_MODE_OPTS,
        selectedId: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            const nextMode: string = normalizeSubtitleBtnMode(id);
            c.playerSubtitleBtnMode = nextMode;
            if (nextMode !== 'off' && c.playerLayout.subtitleBtnPos === 'hidden') {
              c.playerLayout = clonePlayerControlLayout(c.playerLayout);
              c.playerLayout.subtitleBtnPos = 'auto';
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subtitleBtnTapMode') {
      OptionSheetContent({
        title: 'AI 字幕按钮点击方式',
        options: PLAYER_SUBTITLE_BTN_TAP_OPTS,
        selectedId: normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerSubtitleBtnTapMode = normalizeSubtitleBtnTapMode(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'audioQuickTarget') {
      OptionSheetContent({
        title: '听音乐快捷按钮默认模式',
        options: PLAYER_AUDIO_QUICK_TARGET_OPTS,
        selectedId: normalizePlayerAudioQuickTarget(this.cfg.playerAudioQuickTarget),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.playerAudioQuickTarget = normalizePlayerAudioQuickTarget(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'progressBarMode') {
      OptionSheetContent({
        title: '播放进度条显示',
        options: PLAYER_PROGRESS_BAR_MODE_OPTS,
        selectedId: this.progressBarModeId(),
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            if (id === 'hidden') {
              c.hidePlayerProgressBar = true;
              c.hiddenBottomProgress = false;
            } else if (id === 'controls_only') {
              c.hidePlayerProgressBar = false;
              c.hiddenBottomProgress = false;
            } else {
              c.hidePlayerProgressBar = false;
              c.hiddenBottomProgress = true;
            }
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'fullscreenClockMode') {
      Column({ space: 12 }) {
        Row() {
          Text('全屏显示时间与状态')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('完成')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tick();
              this.sheetOpen = false;
            })
        }
        .width('100%')

        Scroll() {
          Column({ space: 12 }) {
            // 实时效果预览条（随所选方位在深色全屏顶栏左 / 右实时切换对齐）
            Row({ space: 8 }) {
              if (this.fullscreenClockModeId() === 'off') {
                Text('全屏预览')
                  .fontSize(11.5)
                  .fontColor('#B3FFFFFF')
                Blank()
                Text('已关闭（保持原全屏界面）')
                  .fontSize(12)
                  .fontColor('#8CFFFFFF')
              } else if (this.fsStatusQuickSide() === 'top_left') {
                this.fsStatusPreviewPill()
                Blank()
                Text('全屏预览 · 左上角')
                  .fontSize(11.5)
                  .fontColor('#B3FFFFFF')
              } else {
                Text('全屏预览 · ' + fsStatusQuickSideShortLabel(this.fsStatusQuickSide()))
                  .fontSize(11.5)
                  .fontColor('#B3FFFFFF')
                Blank()
                this.fsStatusPreviewPill()
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor('#181B22')
            .alignItems(VerticalAlign.Center)

            // 一、显示时机（单选）
            Column({ space: 8 }) {
              Text('显示时机')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .width('100%')
                .padding({ left: 2 })

              ForEach(FULLSCREEN_CLOCK_MODE_OPTS, (opt: PickOption) => {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(opt.label)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.fullscreenClockModeId() === opt.id ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.fullscreenClockModeId() === opt.id ? Tokens.accent : Tokens.fg)
                    if (opt.desc !== undefined && opt.desc !== '') {
                      Text(opt.desc)
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.fullscreenClockModeId() === opt.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(17)
                      .fontColor([Tokens.accent])
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 11, bottom: 11 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.fullscreenClockModeId() === opt.id ? Tokens.accentSoft : Tokens.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  Haptics.tick();
                  const nextMode: string = (opt.id === 'controls_only' || opt.id === 'always') ? opt.id : 'off';
                  this.save((c: AppSettings) => { c.fullscreenClockMode = nextMode; });
                })
              }, (opt: PickOption) => 'fscm_' + opt.id + '_' + (this.fullscreenClockModeId() === opt.id ? '1' : '0'))
            }
            .width('100%')

            // 二、显示内容（三项可自由组合多选）
            Column({ space: 8 }) {
              Row() {
                Text('显示内容（可自由组合）')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
                Blank()
                Text(fullscreenStatusItemsSummary(
                  this.fsStatusShowTime(),
                  this.cfg.fullscreenClockShowBattery,
                  this.cfg.fullscreenClockShowNetwork
                ))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .width('100%')
              .padding({ left: 2, right: 2 })

              Row({ space: 8 }) {
                // 1. 系统时间
                Column({ space: 6 }) {
                  Row() {
                    SymbolGlyph($r('sys.symbol.clock'))
                      .fontSize(16)
                      .fontColor([this.fsStatusShowTime() ? Tokens.accent : Tokens.dim])
                    Blank()
                    SymbolGlyph(this.fsStatusShowTime()
                      ? $r('sys.symbol.checkmark_circle_fill')
                      : $r('sys.symbol.circle'))
                      .fontSize(15)
                      .fontColor([this.fsStatusShowTime() ? Tokens.accent : Tokens.dim2])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text('系统时间')
                    .fontSize(13)
                    .fontWeight(this.fsStatusShowTime() ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.fsStatusShowTime() ? Tokens.accent : Tokens.fg)
                    .width('100%')
                  Text(this.fsPreviewTime)
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .id('fs_status_item_time')
                .layoutWeight(1)
                .padding({ left: 11, right: 11, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.fsStatusShowTime() ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: this.fsStatusShowTime() ? 1.2 : 0.5,
                  color: this.fsStatusShowTime() ? Tokens.accent : Tokens.lineSoft
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  this.toggleFsStatusItem('time');
                })

                // 2. 电池电量
                Column({ space: 6 }) {
                  Row() {
                    SymbolGlyph(batterySymbolOf(this.fsPreviewBatAvailable, this.fsPreviewBatSoc, this.fsPreviewBatCharging))
                      .fontSize(17)
                      .fontColor([this.cfg.fullscreenClockShowBattery ? Tokens.accent : Tokens.dim])
                    Blank()
                    SymbolGlyph(this.cfg.fullscreenClockShowBattery
                      ? $r('sys.symbol.checkmark_circle_fill')
                      : $r('sys.symbol.circle'))
                      .fontSize(15)
                      .fontColor([this.cfg.fullscreenClockShowBattery ? Tokens.accent : Tokens.dim2])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text('电池电量')
                    .fontSize(13)
                    .fontWeight(this.cfg.fullscreenClockShowBattery ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.cfg.fullscreenClockShowBattery ? Tokens.accent : Tokens.fg)
                    .width('100%')
                  Text(this.fsPreviewBatAvailable
                    ? (this.fsPreviewBatSoc + '%' + (this.fsPreviewBatCharging ? ' 充电' : ''))
                    : '电量百分比')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .id('fs_status_item_battery')
                .layoutWeight(1)
                .padding({ left: 11, right: 11, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.cfg.fullscreenClockShowBattery ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: this.cfg.fullscreenClockShowBattery ? 1.2 : 0.5,
                  color: this.cfg.fullscreenClockShowBattery ? Tokens.accent : Tokens.lineSoft
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  this.toggleFsStatusItem('battery');
                })

                // 3. 网络状态
                Column({ space: 6 }) {
                  Row() {
                    SymbolGlyph(networkSymbolOf(this.fsPreviewNetKind))
                      .fontSize(16)
                      .fontColor([this.cfg.fullscreenClockShowNetwork ? Tokens.accent : Tokens.dim])
                    Blank()
                    SymbolGlyph(this.cfg.fullscreenClockShowNetwork
                      ? $r('sys.symbol.checkmark_circle_fill')
                      : $r('sys.symbol.circle'))
                      .fontSize(15)
                      .fontColor([this.cfg.fullscreenClockShowNetwork ? Tokens.accent : Tokens.dim2])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text('网络状态')
                    .fontSize(13)
                    .fontWeight(this.cfg.fullscreenClockShowNetwork ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.cfg.fullscreenClockShowNetwork ? Tokens.accent : Tokens.fg)
                    .width('100%')
                  Text(this.fsPreviewNetLabel)
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .id('fs_status_item_network')
                .layoutWeight(1)
                .padding({ left: 11, right: 11, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.cfg.fullscreenClockShowNetwork ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: this.cfg.fullscreenClockShowNetwork ? 1.2 : 0.5,
                  color: this.cfg.fullscreenClockShowNetwork ? Tokens.accent : Tokens.lineSoft
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  this.toggleFsStatusItem('network');
                })
              }
              .width('100%')
              .opacity(this.fullscreenClockModeId() === 'off' ? 0.72 : 1)
            }
            .width('100%')

            // 三、显示位置（保留右上角默认行为，支持一键切换左上角；更细位置仍可在播放界面按键大小与位置页微调）
            Column({ space: 8 }) {
              Row() {
                Text('显示位置')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
                Blank()
                Text(this.fsStatusQuickSide() === 'top_left'
                  ? '左上角'
                  : (this.fsStatusQuickSide() === 'custom' ? '自定义位置' : '右上角（默认）'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .width('100%')
              .padding({ left: 2, right: 2 })

              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Row() {
                    Text('右上角（默认）')
                      .fontSize(13)
                      .fontWeight(this.fsStatusQuickSide() === 'top_right' ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.fsStatusQuickSide() === 'top_right' ? Tokens.accent : Tokens.fg)
                      .layoutWeight(1)
                    SymbolGlyph(this.fsStatusQuickSide() === 'top_right'
                      ? $r('sys.symbol.checkmark_circle_fill')
                      : $r('sys.symbol.circle'))
                      .fontSize(15)
                      .fontColor([this.fsStatusQuickSide() === 'top_right' ? Tokens.accent : Tokens.dim2])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text('顶栏右侧 / 常驻右上角')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .id('fs_status_side_top_right')
                .layoutWeight(1)
                .padding({ left: 11, right: 11, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.fsStatusQuickSide() === 'top_right' ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: this.fsStatusQuickSide() === 'top_right' ? 1.2 : 0.5,
                  color: this.fsStatusQuickSide() === 'top_right' ? Tokens.accent : Tokens.lineSoft
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  this.setFsStatusQuickSide('top_right');
                })

                Column({ space: 4 }) {
                  Row() {
                    Text('左上角')
                      .fontSize(13)
                      .fontWeight(this.fsStatusQuickSide() === 'top_left' ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.fsStatusQuickSide() === 'top_left' ? Tokens.accent : Tokens.fg)
                      .layoutWeight(1)
                    SymbolGlyph(this.fsStatusQuickSide() === 'top_left'
                      ? $r('sys.symbol.checkmark_circle_fill')
                      : $r('sys.symbol.circle'))
                      .fontSize(15)
                      .fontColor([this.fsStatusQuickSide() === 'top_left' ? Tokens.accent : Tokens.dim2])
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Text('顶栏左侧 / 常驻左上角')
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .id('fs_status_side_top_left')
                .layoutWeight(1)
                .padding({ left: 11, right: 11, top: 10, bottom: 10 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.fsStatusQuickSide() === 'top_left' ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: this.fsStatusQuickSide() === 'top_left' ? 1.2 : 0.5,
                  color: this.fsStatusQuickSide() === 'top_left' ? Tokens.accent : Tokens.lineSoft
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  this.setFsStatusQuickSide('top_left');
                })
              }
              .width('100%')
              .opacity(this.fullscreenClockModeId() === 'off' ? 0.72 : 1)

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                  .fontSize(13)
                  .fontColor([Tokens.dim])
                Text(this.fsStatusQuickSide() === 'custom'
                  ? '当前为自定义底角/二行位置，点此精细微调'
                  : '更多四角与距边微调 → 播放界面按键大小与位置')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
              }
              .id('fs_status_open_layout_custom')
              .width('100%')
              .padding({ left: 11, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                Haptics.tick();
                this.sheetOpen = false;
                this.stack.pushPathByName('settings_player_layout', null);
              })
            }
            .width('100%')
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 540 })
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'playerSubRoutePlayMode') {
      OptionSheetContent({
        title: '跳页进入其他页面时',
        options: PLAYER_SUB_ROUTE_PLAY_OPTS,
        selectedId: normalizePlayerSubRoutePlayMode(this.cfg.playerSubRoutePlayMode),
        onPick: (id: string) => {
          const nextMode: PlayerSubRoutePlayMode = normalizePlayerSubRoutePlayMode(id);
          const autoEnabledPip: boolean = nextMode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP && !this.cfg.inAppPipEnabled;
          this.save((c: AppSettings) => {
            c.playerSubRoutePlayMode = nextMode;
            if (autoEnabledPip) {
              c.inAppPipEnabled = true;
            }
          });
          this.sheetOpen = false;
          Toast.ok(playerSubRoutePlayModeToast(nextMode, autoEnabledPip));
        }
      })
    } else if (this.sheetKind === 'inAppPipControls') {
      Column({ space: 12 }) {
        Row() {
          Text('小窗播控按钮')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('完成')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tick();
              this.sheetOpen = false;
            })
        }
        .width('100%')

        Scroll() {
          Column({ space: 12 }) {
            // 实时小窗效果预览
            Column({ space: 6 }) {
              Column() {
                Row({ space: 4 }) {
                  Text('小窗画面预览')
                    .fontSize(10)
                    .fontColor('#E6FFFFFF')
                    .maxLines(1)
                    .layoutWeight(1)
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                      .fontSize(11)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .backgroundColor('#59FFFFFF')

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(11)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .backgroundColor('#59FFFFFF')
                }
                .width('100%')
                .padding({ left: 8, right: 6, top: 6 })
                .alignItems(VerticalAlign.Center)

                Blank()

                Row({ space: (this.cfg.inAppPipShowSeekBtns && this.cfg.inAppPipShowEpisodeBtns) ? 8 : 12 }) {
                  if (this.cfg.inAppPipShowEpisodeBtns) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.backward_end_fill'))
                        .fontSize(13)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor('#4DFFFFFF')
                  }
                  if (this.cfg.inAppPipShowSeekBtns) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.pipPreviewRewindSymbol())
                        .fontSize(13)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor('#4DFFFFFF')
                  }
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.pause_fill'))
                      .fontSize(17)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor('#66FFFFFF')
                  if (this.cfg.inAppPipShowSeekBtns) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.pipPreviewForwardSymbol())
                        .fontSize(13)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor('#4DFFFFFF')
                  }
                  if (this.cfg.inAppPipShowEpisodeBtns) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.forward_end_fill'))
                        .fontSize(13)
                        .fontColor(['#FFFFFF'])
                    }
                    .width(26)
                    .height(26)
                    .borderRadius(13)
                    .backgroundColor('#4DFFFFFF')
                  }
                }
                .alignItems(VerticalAlign.Center)
                .justifyContent(FlexAlign.Center)

                Blank()

                if (this.cfg.inAppPipShowTimeInfo) {
                  Row() {
                    Text('01:24 / 12:30')
                      .fontSize(9.5)
                      .fontColor('#E6FFFFFF')
                    Blank()
                    Text('P2/5')
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#D9FFFFFF')
                  }
                  .width('100%')
                  .padding({ left: 8, right: 8, bottom: 3 })
                }

                Stack({ alignContent: Alignment.Start }) {
                  Row().width('100%').height(2.5).backgroundColor('#4DFFFFFF')
                  Row().width('42%').height(2.5).backgroundColor(Tokens.accent)
                }
                .width('100%')
                .height(2.5)
              }
              .width(244)
              .height(134)
              .borderRadius(14)
              .backgroundColor('#14171F')
              .border({ width: 1, color: '#3DFFFFFF' })
              .clip(true)

              Text('点播小窗实时生效（直播小窗始终仅保留暂停与刷新）')
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .padding({ top: 10, bottom: 10, left: 12, right: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(HorizontalAlign.Center)

            // 一、快捷方案
            Column({ space: 8 }) {
              Row() {
                Text('快捷方案')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
                Blank()
                Text(this.pipControlsValueText())
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .width('100%')
              .padding({ left: 2, right: 2 })

              Row({ space: 6 }) {
                Text('仅播放暂停')
                  .id('pip_ctrl_preset_minimal')
                  .fontSize(12)
                  .fontWeight(this.pipControlsPresetId() === 'minimal' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.pipControlsPresetId() === 'minimal' ? Tokens.accent : Tokens.fg)
                  .textAlign(TextAlign.Center)
                  .maxLines(1)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 4, right: 4 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pipControlsPresetId() === 'minimal' ? Tokens.accentSoft : Tokens.surface2)
                  .border({
                    width: this.pipControlsPresetId() === 'minimal' ? 1.2 : 0.5,
                    color: this.pipControlsPresetId() === 'minimal' ? Tokens.accent : Tokens.lineSoft
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { this.applyPipControlsPreset(false, false, false); })

                Text('仅快进快退')
                  .id('pip_ctrl_preset_seek')
                  .fontSize(12)
                  .fontWeight(this.pipControlsPresetId() === 'seek_only' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.pipControlsPresetId() === 'seek_only' ? Tokens.accent : Tokens.fg)
                  .textAlign(TextAlign.Center)
                  .maxLines(1)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 4, right: 4 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pipControlsPresetId() === 'seek_only' ? Tokens.accentSoft : Tokens.surface2)
                  .border({
                    width: this.pipControlsPresetId() === 'seek_only' ? 1.2 : 0.5,
                    color: this.pipControlsPresetId() === 'seek_only' ? Tokens.accent : Tokens.lineSoft
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { this.applyPipControlsPreset(true, false, true); })

                Text('仅上下集')
                  .id('pip_ctrl_preset_episode')
                  .fontSize(12)
                  .fontWeight(this.pipControlsPresetId() === 'episode_only' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.pipControlsPresetId() === 'episode_only' ? Tokens.accent : Tokens.fg)
                  .textAlign(TextAlign.Center)
                  .maxLines(1)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 4, right: 4 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pipControlsPresetId() === 'episode_only' ? Tokens.accentSoft : Tokens.surface2)
                  .border({
                    width: this.pipControlsPresetId() === 'episode_only' ? 1.2 : 0.5,
                    color: this.pipControlsPresetId() === 'episode_only' ? Tokens.accent : Tokens.lineSoft
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { this.applyPipControlsPreset(false, true, true); })

                Text('全部显示')
                  .id('pip_ctrl_preset_all')
                  .fontSize(12)
                  .fontWeight(this.pipControlsPresetId() === 'all' ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.pipControlsPresetId() === 'all' ? Tokens.accent : Tokens.fg)
                  .textAlign(TextAlign.Center)
                  .maxLines(1)
                  .layoutWeight(1)
                  .padding({ top: 8, bottom: 8, left: 4, right: 4 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pipControlsPresetId() === 'all' ? Tokens.accentSoft : Tokens.surface2)
                  .border({
                    width: this.pipControlsPresetId() === 'all' ? 1.2 : 0.5,
                    color: this.pipControlsPresetId() === 'all' ? Tokens.accent : Tokens.lineSoft
                  })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => { this.applyPipControlsPreset(true, true, true); })
              }
              .width('100%')
            }
            .width('100%')

            // 二、按项自由开关（支持全部关闭保持极简，或任意组合）
            Column({ space: 6 }) {
              Text('按项自由选择显示（可全部关闭）')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .width('100%')
                .padding({ left: 2 })

              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.goforward_10'),
                  title: '快进 / 快退按钮',
                  subtitle: '显示 \u00B1' + String(resolvePipSeekStepSec(this.cfg.doubleTapSeekSec)) + 's 快退与快进按钮（步长跟随手势双击设置）',
                  isOn: this.cfg.inAppPipShowSeekBtns,
                  entered: this.entered,
                  cardDelay: 0,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.inAppPipShowSeekBtns = v; });
                  }
                })
                  .id('pip_ctrl_toggle_seek')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.forward_end_fill'),
                  title: '上一集 / 下一集按钮',
                  subtitle: '在小窗内切换播放列表、分 P、合集/番剧或推荐连播',
                  isOn: this.cfg.inAppPipShowEpisodeBtns,
                  entered: this.entered,
                  cardDelay: 0,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.inAppPipShowEpisodeBtns = v; });
                  }
                })
                  .id('pip_ctrl_toggle_episode')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.clock'),
                  title: '底部时间与集数信息',
                  subtitle: '在底部细进度条上方显示当前时间、总时长与分 P / 集数',
                  isOn: this.cfg.inAppPipShowTimeInfo,
                  entered: this.entered,
                  cardDelay: 0,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.inAppPipShowTimeInfo = v; });
                  }
                })
                  .id('pip_ctrl_toggle_time')
              }
              .width('100%')
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .clip(true)
            }
            .width('100%')
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 540 })
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .id('settings_pip_controls_sheet')
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'sdrFullColor') {
      Column({ space: 12 }) {
        Row() {
          Text('SDR 全彩视频增强')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text(this.sdrFullColorValueText())
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === SDR_FULL_COLOR_OFF ||
              !hasAnySdrColorHardwareSupport(this.currentSdrColorCaps()) ? Tokens.dim : Tokens.accent)
        }
        .width('100%')

        Scroll() {
          Column({ space: 12 }) {
            // 当前设备无可用硬件全彩管线时，置顶给出清晰说明，杜绝误以为按钮损坏
            if (!hasAnySdrColorHardwareSupport(this.currentSdrColorCaps())) {
              Column({ space: 8 }) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.info_circle'))
                    .fontSize(14)
                    .fontColor([Tokens.accent])
                  Text('当前设备暂不支持 SDR 硬件全彩增强')
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .layoutWeight(1)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text('系统 AI-HDR 的可用性取决于设备和系统画质增强开关。VPE 能否转换还取决于当前视频格式。原生 HDR 视频优先使用原有画质。')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .lineHeight(16.5)
                  .width('100%')
                if (normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) !== SDR_FULL_COLOR_OFF) {
                  Row({ space: 8 }) {
                    Text('检测到跨设备同步的「' + sdrFullColorShortLabel(this.cfg.sdrFullColorMode) + '」配置，当前播放自动回退原生 SDR')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .layoutWeight(1)
                    Text('恢复关闭')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        Haptics.tick();
                        this.save((c: AppSettings) => { c.sdrFullColorMode = SDR_FULL_COLOR_OFF; });
                        Toast.ok('已恢复为关闭（原生 SDR）');
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
              }
              .id('sdr_color_unsupported_banner')
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.accentSoft)
              .border({ width: 0.5, color: Tokens.accent })
            }

            // 实时设备硬件与系统能力探测卡片
            Column({ space: 5 }) {
              Text('当前设备能力探测')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .width('100%')
              Text('- 原生 HDR 屏幕能力：' + (this.displayHdrLabels.length > 0
                ? this.displayHdrLabels.join(' / ')
                : '当前屏幕未检测到硬件 HDR'))
                .fontSize(11.5)
                .fontColor(this.displayHdrLabels.length > 0 ? Tokens.ok : Tokens.dim2)
                .width('100%')
              Text('- 屏幕广色域能力：' + (this.displayColorSpaceLabels.length > 0
                ? this.displayColorSpaceLabels.join(' / ')
                : '未检测到广色域信息'))
                .fontSize(11.5)
                .fontColor(this.displayColorSpaceLabels.indexOf('BT.2020') >= 0 ||
                  this.displayColorSpaceLabels.indexOf('Display P3') >= 0 ? Tokens.ok : Tokens.dim2)
                .width('100%')
              Text('- 屏幕 AI-HDR（VIDEO_AIHDR）：' +
                sdrColorAiHdrProbeStatusText(this.aiHdrDisplaySupported, this.sysAiHdrEnabled, this.aiHdrProbeTier))
                .fontSize(11.5)
                .fontColor(this.aiHdrSupported ? Tokens.ok : Tokens.dim2)
                .width('100%')
              Text('- 系统级 AI-HDR 开关：' +
                sdrColorSysAiHdrStatusText(
                  this.aiHdrSupported,
                  this.aiHdrDisplaySupported,
                  this.sysAiHdrEnabled,
                  this.aiHdrProbeTier,
                  this.sysAiHdrDone
                ))
                .fontSize(11.5)
                .fontColor(this.aiHdrSupported && this.sysAiHdrEnabled === true ? Tokens.ok : Tokens.dim2)
                .width('100%')
              Text('- 硬件 VPE 色彩空间转换（BT.709 到 BT.2020 HLG）：' +
                sdrColorVpeProbeStatusText(this.vpeHardwareSupported, this.vpeProbeTier))
                .fontSize(11.5)
                .fontColor(this.vpeHardwareSupported ? Tokens.ok : Tokens.dim2)
                .width('100%')
            }
            .id('sdr_color_probe_card')
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .border({ width: 0.5, color: Tokens.lineSoft })

            // 3 种增强方案选择
            Column({ space: 8 }) {
              Text('增强方案')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.dim)
                .width('100%')
                .padding({ left: 2 })
              ForEach(SDR_FULL_COLOR_OPTS, (opt: PickOption) => {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Row({ space: 6 }) {
                      Text(opt.label)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id ? FontWeight.Bold : FontWeight.Medium)
                        .fontColor(normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id &&
                          isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? Tokens.accent : Tokens.fg)
                      if (sdrColorOptionBadge(opt.id, this.currentSdrColorCaps(), this.cfg.sdrFullColorMode) !== '') {
                        Text(sdrColorOptionBadge(opt.id, this.currentSdrColorCaps(), this.cfg.sdrFullColorMode))
                          .fontSize(10)
                          .fontColor(Tokens.dim2)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.surface)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    if (opt.desc !== undefined && opt.desc !== '') {
                      Text(opt.desc)
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                        .lineHeight(16.5)
                        .width('100%')
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id) {
                    SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                      .fontSize(18)
                      .fontColor([isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? Tokens.accent : Tokens.dim2])
                  } else {
                    SymbolGlyph($r('sys.symbol.circle'))
                      .fontSize(18)
                      .fontColor([Tokens.dim2])
                  }
                }
                .id('sdr_color_opt_' + opt.id)
                .width('100%')
                .padding({ left: 13, right: 13, top: 11, bottom: 11 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id &&
                  isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? Tokens.accentSoft : Tokens.surface2)
                .border({
                  width: normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id &&
                    isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? 1.2 : 0.5,
                  color: normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === opt.id &&
                    isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? Tokens.accent : Tokens.lineSoft
                })
                .opacity(isSdrColorModeSelectable(opt.id, this.currentSdrColorCaps()) ? 1.0 : 0.58)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => {
                  Haptics.tick();
                  const caps: SdrColorCapabilities = this.currentSdrColorCaps();
                  if (!isSdrColorModeSelectable(opt.id, caps)) {
                    Toast.info(sdrColorModeUnavailableReason(opt.id, caps));
                    return;
                  }
                  this.save((c: AppSettings) => { c.sdrFullColorMode = opt.id; });
                })
              }, (opt: PickOption) => opt.id)
            }
            .width('100%')

            // 生效场景范围（Story 竖屏连刷与小窗独立开关）
            Column({ space: 8 }) {
              Row() {
                Text('同步生效场景')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
                Blank()
                Text(!hasAnySdrColorHardwareSupport(this.currentSdrColorCaps())
                  ? '当前设备未开放硬件全彩管线'
                  : (normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === SDR_FULL_COLOR_OFF
                    ? '启用方案后生效'
                    : '点播与直播播放页始终生效'))
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ left: 2, right: 2 })

              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait'),
                  title: 'Story 竖屏连刷同步启用',
                  subtitle: '开启后在 Story 上下滑连刷页对当前活跃 SDR 视频同步应用所选全彩方案',
                  isOn: this.cfg.sdrFullColorStory,
                  disabled: normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === SDR_FULL_COLOR_OFF ||
                    !hasAnySdrColorHardwareSupport(this.currentSdrColorCaps()),
                  entered: this.entered,
                  cardDelay: 0,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.sdrFullColorStory = v; });
                  }
                })
                  .id('sdr_color_story_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.smal_window_playback'),
                  title: '应用内悬浮小窗同步启用',
                  subtitle: '开启后切入应用内悬浮小窗时保持所选全彩增强（关闭可降低小窗功耗）',
                  isOn: this.cfg.sdrFullColorPip,
                  disabled: normalizeSdrFullColorMode(this.cfg.sdrFullColorMode) === SDR_FULL_COLOR_OFF ||
                    !hasAnySdrColorHardwareSupport(this.currentSdrColorCaps()),
                  entered: this.entered,
                  cardDelay: 0,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.sdrFullColorPip = v; });
                  }
                })
                  .id('sdr_color_pip_toggle')
              }
              .width('100%')
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .border({ width: 0.5, color: Tokens.lineSoft })
              .clip(true)
            }
            .width('100%')

            Text('说明：原生 HDR / HDR Vivid 视频始终优先走原生 HDR 管线；360° 全景视频、纯音频模式不叠加全彩增强。开启全彩增强会增加一定电量消耗，可随时在播放页「更多」面板切换。')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .lineHeight(16)
              .width('100%')
              .padding({ left: 2, right: 2, bottom: 4 })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 540 })
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'dolbyVisionMode') {
      OptionSheetContent({
        title: '杜比视界播放策略',
        options: DOLBY_VISION_MODE_OPTS,
        selectedId: normalizeDolbyVisionMode(this.cfg.dolbyVisionMode),
        onPick: (id: string) => {
          const nextMode: string = normalizeDolbyVisionMode(id);
          this.save((c: AppSettings) => { c.dolbyVisionMode = nextMode; });
          this.sheetOpen = false;
          Toast.ok('杜比视界策略已切换为：' + dolbyVisionModeShortLabel(nextMode));
        }
      })
    } else if (this.sheetKind === 'wifiAudio') {
      OptionSheetContent({
        title: 'Wi-Fi 默认音质',
        options: AUDIO_QN_OPTS,
        selectedId: String(this.cfg.wifiAudioQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.wifiAudioQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cellAudio') {
      OptionSheetContent({
        title: '流量默认音质',
        options: AUDIO_QN_OPTS,
        selectedId: String(this.cfg.cellularAudioQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.cellularAudioQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'liveQn') {
      OptionSheetContent({
        title: '直播默认画质',
        options: LIVE_QN_OPTS,
        selectedId: String(this.cfg.liveQuality),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.liveQuality = Number(id); });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'liveAudioBoost') {
      OptionSheetContent({
        title: '直播音量增强',
        options: LIVE_AUDIO_BOOST_OPTS,
        selectedId: normalizeLiveAudioBoostMode(this.cfg.liveAudioBoostMode),
        onPick: (id: string) => {
          const nextMode: string = normalizeLiveAudioBoostMode(id);
          this.save((c: AppSettings) => { c.liveAudioBoostMode = nextMode; });
          AvPlayerController.syncLiveAudioBoostSetting();
          this.sheetOpen = false;
          Toast.ok(liveAudioBoostToastText(nextMode));
        }
      })
    } else if (this.sheetKind === 'codec') {
      OptionSheetContent({
        title: '首选视频编码格式',
        options: CODEC_OPTS,
        selectedId: this.cfg.preferVideoCodec,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.preferVideoCodec = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'bufDur') {
      OptionSheetContent({
        title: '播放器预缓冲时长',
        options: BUFFER_DUR_OPTS,
        selectedId: String(this.cfg.bufferDurationSec),
        onPick: (id: string) => {
          const sec: number = Number(id);
          this.save((c: AppSettings) => { c.bufferDurationSec = Number.isFinite(sec) ? sec : 5; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'btrThreads') {
      OptionSheetContent({
        title: 'BTR 并发线程数',
        options: BTR_THREAD_OPTS,
        selectedId: String(this.cfg.btrThreads),
        onPick: (id: string) => {
          const n: number = Number(id);
          this.save((c: AppSettings) => { c.btrThreads = Number.isFinite(n) ? n : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'btrChunk') {
      OptionSheetContent({
        title: 'BTR 分片大小',
        options: BTR_CHUNK_OPTS,
        selectedId: String(this.cfg.btrChunkSizeKb),
        onPick: (id: string) => {
          const kb: number = Number(id);
          this.save((c: AppSettings) => { c.btrChunkSizeKb = Number.isFinite(kb) ? kb : 1024; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'directTraffic') {
      Scroll() {
        Column({ space: 10 }) {
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('B站定向流量支持')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Text('移动数据免流专域调度与网络环境检测')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)

            SettingsSwitch({
              isOn: this.cfg.biliDirectTraffic,
              onChanged: (val: boolean) => {
                this.toggleDirectTraffic(val);
              }
            })
          }
          .width('100%')

          // 当前网络环境实时状态卡片
          Column({ space: 8 }) {
            Row() {
              Text('当前网络')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.netKindLabel)
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
            }
            .width('100%')

            Row() {
              Text('VPN / 代理通道')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.netVpn ? '已开启（会阻断免流）' : '未检测到')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.netVpn ? Tokens.err : Tokens.ok)
            }
            .width('100%')

            Row() {
              Text('B站免流网关')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.operatorWallStatusText())
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.operatorWallStatusColor())
            }
            .width('100%')

            if (this.opWallInfo !== null && this.opWallInfo.regionText !== '') {
              Row({ space: 8 }) {
                Text('当前出口归属')
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
                Text(this.opWallInfo.regionText)
                  .fontSize(12)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .textAlign(TextAlign.End)
                  .layoutWeight(1)
              }
              .width('100%')
            }

            Row() {
              Text('定向免流优化')
                .fontSize(12.5)
                .fontColor(Tokens.dim2)
              Blank()
              Text(this.directTrafficBadgeText())
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.directTrafficBadgeColor())
                .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface)
            }
            .width('100%')
          }
          .width('100%')
          .padding(11)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)

          // 官方免流专域连通测速
          Column({ space: 7 }) {
            Row() {
              Text('官方免流专域连通检测')
                .fontSize(13)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Blank()
              Text(this.dtTesting ? '检测中...' : '一键检测')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
                .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.dtTesting ? Tokens.dim2 : Tokens.accent)
                .onClick(() => { void this.runDirectTrafficProbe(); })
            }
            .width('100%')

            ForEach(DIRECT_TRAFFIC_PROBE_NODES, (node: DirectTrafficProbeNode) => {
              Row({ space: 8 }) {
                VividSpinIcon({
                  symbol: cdnNodeIcon(node.id),
                  entered: this.entered,
                  cardDelay: 0,
                  glyphSize: 20,
                  slotSize: 22
                })
                Column({ space: 2 }) {
                  Text(node.label)
                    .fontSize(12.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Text(node.host)
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text(this.dtResults[node.id] !== undefined
                  ? this.dtResults[node.id].statusText
                  : (this.dtTesting ? '检测中...' : '待检测'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.dtResults[node.id] !== undefined
                    ? (this.dtResults[node.id].ok ? Tokens.ok : Tokens.err)
                    : Tokens.dim2)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 7, bottom: 7 })
              .borderRadius(10)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
            }, (node: DirectTrafficProbeNode) => node.id + '_' + (this.dtTesting ? '1' : '0') + '_' + (this.dtResults[node.id]?.statusText ?? ''))
          }
          .width('100%')

          // 免流原理与边界说明
          Column({ space: 5 }) {
            Text('支持说明与注意事项')
              .fontSize(13)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .width('100%')
            Text('1. 已实现优化：移动数据下自动拦截不免流的 PCDN / MCDN / 裸 IP 与海外节点，优先调度 B 站官方免流专域（upos-tf-all-hw / tx）与国内官方 UPOS 镜像（*.bilivideo.com），覆盖点播视频、音轨、番剧、直播与离线缓存。')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .lineHeight(16.5)
              .width('100%')
            Text('2. 使用前提：须使用含 B 站定向流量包的 SIM 卡上网，并关闭 VPN / 代理与手机热点共享；切换 Wi-Fi 时自动按常规线路播放。')
              .fontSize(11.5)
              .fontColor(Tokens.dim)
              .lineHeight(16.5)
              .width('100%')
            Text('3. 计费边界：系统不向应用开放运营商零计费回执，最终是否扣除定向流量以运营商白名单和营业厅账单为准；空降助手、自定义 AI 总结与 WebDAV 等外站文本请求不在免流范围内。')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .lineHeight(16.5)
              .width('100%')
          }
          .width('100%')
          .padding(11)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 8, bottom: 22 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 680 })
      .scrollBar(BarState.Off)
    } else {
      // PiliNara CDN 线路选择 + 实时节点测速 + 自定义域名输入面板
      Scroll() {
        Column({ space: 10 }) {
          Row() {
            Text('播放线路（CDN 测速）')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Blank()
            Text(this.cdnTesting ? '测速中...' : '一键全节点测速')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.cdnTesting ? Tokens.dim2 : Tokens.accent)
              .onClick(() => { void this.runCdnSpeedTest(); })
          }
          .width('100%')

          Row({ space: 8 }) {
            TextInput({ text: this.customCdnDraft, placeholder: '自定义 CDN 域名（如 upos-sz-mirror08c.bilivideo.com）' })
              .layoutWeight(1)
              .height(38)
              .fontSize(12)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(10)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => {
                this.customCdnDraft = v;
                this.save((c: AppSettings) => { c.customCdnHost = v.trim(); });
              })
          }
          .width('100%')

          ForEach(CDN_PRESET_NODES, (node: CdnNodeSpec) => {
            Row({ space: 10 }) {
              VividSpinIcon({
                symbol: cdnNodeIcon(node.id),
                entered: this.entered,
                cardDelay: 0,
                glyphSize: 20,
                slotSize: 22
              })
              Column({ space: 2 }) {
                Text(node.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.cdnNode === node.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.cdnNode === node.id ? Tokens.accent : Tokens.fg)
                Text(node.desc)
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.cdnResults[node.id] !== undefined) {
                Text(this.cdnResults[node.id].statusText)
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.cdnResults[node.id].ok ? Tokens.ok : Tokens.err)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              } else if (this.cdnTesting && (node.host !== '' || (node.id === 'custom' && this.customCdnDraft.trim() !== ''))) {
                Text('测速中...')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }

              if (this.cfg.cdnNode === node.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.cdnNode === node.id ? Tokens.accentSoft : Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => { c.cdnNode = node.id; });
              this.sheetOpen = false;
            })
          }, (node: CdnNodeSpec) => node.id + '_' + (this.cfg.cdnNode === node.id ? 's' : 'n') + '_' + (this.cdnTesting ? '1' : '0') + '_' + (this.cdnResults[node.id]?.statusText ?? ''))
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 520 })
      .scrollBar(BarState.Off)
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '播放设置',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack() {
      Scroll(this.scroller) {
        Column() {
        Column({ space: 10 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          // 1. 播放行为
            SettingsGroupTitle({
              label: '播放行为',
              entered: this.entered,
              distanceVp: this.cardDist('g_behavior', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_behavior', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.headphones'),
                title: '后台播放',
                subtitle: '视频、番剧与竖屏连刷切至后台时继续播放（直播在下方「直播后台播放」独立控制）',
                isOn: this.cfg.bgPlay,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.bgPlay = v; });
                  AvPlayerController.syncBackgroundPlaySetting();
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_arrow_triangle_2_circlepath'),
                title: '切回前台自动续播',
                subtitle: (this.cfg.bgPlay && this.cfg.liveBgPlay)
                  ? '视频与直播均已开启后台播放；任一关闭后，退后台自动暂停、切回前台按此开关自动续播'
                  : (this.cfg.bgPlay
                    ? '直播已关闭后台播放，切回前台时按此开关决定直播是否自动续播'
                    : (this.cfg.liveBgPlay
                      ? '视频已关闭后台播放，切回前台时按此开关决定视频是否自动续播'
                      : '未开启后台播放时，切后台自动暂停，切回前台自动恢复播放')),
                isOn: this.cfg.autoResumeOnForeground,
                disabled: this.cfg.bgPlay && this.cfg.liveBgPlay,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.autoResumeOnForeground = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.dual_view_PIP'),
                title: '退至后台自动开启系统画中画',
                subtitle: '视频与直播播放中（含应用内悬浮小窗）切回桌面或切换应用时自动拉起系统画中画浮窗（需在系统「设置 → 系统 → 智慧多窗 → 自动启动画中画」中允许）',
                isOn: this.cfg.autoSystemPipOnBackground,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  const hasVodBgListen: boolean = v && this.cfg.autoBgListenOnLeave;
                  const hasLiveBgListen: boolean = v && this.cfg.liveAutoBgListenOnLeave;
                  this.save((c: AppSettings) => { c.autoSystemPipOnBackground = v; });
                  if (!v) {
                    AvPlayerController.disarmAnyAutoPiPNow();
                    AvPlayerController.syncBackgroundPlaySetting();
                  } else if (hasVodBgListen && hasLiveBgListen) {
                    Toast.info(this.cfg.bgPlay
                      ? '已开启退后台自动画中画：视频优先画中画并支持息屏转听视频，直播因开启后台听直播将优先纯音频续听'
                      : '已开启退后台自动画中画：视频优先画中画（未开后台播放且未拉起时暂停待命），直播因开启后台听直播将优先纯音频续听');
                  } else if (hasVodBgListen) {
                    Toast.info(this.cfg.bgPlay
                      ? '已开启退后台自动画中画：上滑优先画中画，息屏或系统未允许时自动转后台听视频'
                      : '已开启退后台自动画中画：上滑优先画中画，未开后台播放且未拉起时暂停挂起，可手动播控续听');
                  } else if (hasLiveBgListen) {
                    Toast.info('已开启退后台自动画中画：视频生效；直播因已开启「后台听直播模式」将优先纯音频续听');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.headphones'),
                title: '后台听视频模式',
                subtitle: formatVodBgListenSettingsSubtitle(this.cfg.bgPlay, this.cfg.autoSystemPipOnBackground),
                isOn: this.cfg.autoBgListenOnLeave,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  const conflict: BgListenToggleConflictResult = playerResolveBgListenToggleConflicts(
                    v,
                    this.cfg.autoPip,
                    this.cfg.autoSystemPipOnBackground
                  );
                  this.save((c: AppSettings) => {
                    c.autoBgListenOnLeave = v;
                    if (conflict.clearAutoPip) {
                      c.autoPip = false;
                    }
                    if (conflict.clearAutoSystemPip) {
                      c.autoSystemPipOnBackground = false;
                    }
                  });
                  if (conflict.clearAutoSystemPip) {
                    AvPlayerController.disarmAnyAutoPiPNow();
                  }
                  AvPlayerController.syncBackgroundPlaySetting();
                  if (conflict.toastMessage !== '') {
                    Toast.info(conflict.toastMessage);
                  }
                }
              })
              .id('settings_player_auto_bg_listen')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.headphones'),
                title: '播放页顶栏显示听音乐快捷按钮',
                subtitle: '默认关闭保持顶栏简洁；开启后在视频与竖屏顶栏展示耳机圆钮，轻点即可切换纯音频/听音乐（长按临时切换另一落点）',
                isOn: this.cfg.playerQuickAudioBtn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerQuickAudioBtn = v; });
                }
              })
              .id('settings_player_quick_audio_btn')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.music_fill'),
                title: '听音乐快捷按钮默认模式',
                subtitle: '默认留在本页纯音频「听视频」（可边听边刷评论）；可改设一键直达全屏「听音乐」页（大封面、歌词与队列）',
                valueText: playerAudioQuickTargetShortLabel(this.cfg.playerAudioQuickTarget),
                showArrow: false,
                disabled: !this.cfg.playerQuickAudioBtn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onTap: () => { this.openSheet('audioQuickTarget'); }
              })
              .id('settings_player_audio_quick_target')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.clock_arrow_2_circlepath'),
                title: '记住仅音频（听视频）播放模式',
                subtitle: '默认关闭（每次新打开视频恢复有画面播放）；开启后切集或重新进入视频页自动延续上次「听视频」纯音频省流状态',
                isOn: this.cfg.rememberAudioOnlyMode,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.rememberAudioOnlyMode = v; });
                }
              })
              .id('settings_player_remember_audio_only')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_circle_fill'),
                title: '进入视频页自动播放',
                subtitle: this.cfg.playerShowCover
                  ? '关闭后进入视频、番剧或离线缓存默认停留在封面，单击播放画面任意处即可开始播放（直播间在下方独立控制）'
                  : formatAutoPlayOnEnterSubtitle(false),
                isOn: this.cfg.autoPlayOnEnter,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayOnEnter = v; }); }
              })
                .id('settings_player_auto_play_on_enter')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.full_screen_tv'),
                title: '大屏模式点击视频直接全屏',
                subtitle: '适用于平板、展开的折叠屏、2in1 和车机上的视频与直播。多窗、直达评论和纯音频时不生效。',
                isOn: this.cfg.largeScreenDirectFullscreen,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.largeScreenDirectFullscreen = v; });
                  Toast.ok(v ? '已开启大屏模式点击视频直接全屏' : '已关闭大屏直接全屏');
                }
              })
                .id('settings_player_large_screen_direct_fullscreen_toggle')
                .backgroundColor(this.highlightAnchor === 'large_screen_direct_fs' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.largeScreenDirectFsRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.dot_radiowaves_left_and_right'),
                  title: '进入直播间自动播放',
                  subtitle: formatLiveAutoPlaySettingsSubtitle(),
                  isOn: this.cfg.liveAutoPlayOnEnter,
                  showNewBadge: isSettingNewBadgeActive('live_playback_behavior', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_live_auto_play',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.liveAutoPlayOnEnter = v; }); }
                })
                  .id('settings_player_live_auto_play_on_enter')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.dot_radiowaves_left_and_right'),
                  title: '直播后台播放',
                  subtitle: formatLiveBgPlaySettingsSubtitle(this.cfg.liveBgPlay),
                  isOn: this.cfg.liveBgPlay,
                  showNewBadge: isSettingNewBadgeActive('live_playback_behavior', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_live_bg_play',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.liveBgPlay = v; });
                    AvPlayerController.syncBackgroundPlaySetting();
                  }
                })
                  .id('settings_player_live_bg_play')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.headphones'),
                  title: '后台听直播模式',
                  subtitle: formatLiveBgListenSettingsSubtitle(this.cfg.liveBgPlay, this.cfg.autoSystemPipOnBackground),
                  isOn: this.cfg.liveAutoBgListenOnLeave,
                  showNewBadge: isSettingNewBadgeActive('live_playback_behavior', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_live_auto_bg_listen',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.liveAutoBgListenOnLeave = v; });
                    AvPlayerController.syncBackgroundPlaySetting();
                    if (v && this.cfg.autoSystemPipOnBackground) {
                      Toast.info('已开启后台听直播模式：直播退后台将优先切入纯音频听直播（不影响视频自动系统画中画）');
                    }
                  }
                })
                  .id('settings_player_live_auto_bg_listen')
              }
              .width('100%')
              .backgroundColor(this.highlightAnchor === 'live_behavior' ? Tokens.accentSoft : Color.Transparent)
              .onAreaChange((_o: Area, n: Area) => {
                const rowY: number = Number(n.position.y);
                if (Number.isFinite(rowY) && rowY >= 0) {
                  this.liveBehaviorRowY = rowY;
                  this.tryScrollStoryQuickSwipeAnchor();
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.uiwindow_split_2x1_fill'),
                title: '自动播放时弹出播放控件',
                subtitle: '开启后（默认）进入视频、切集或直播起播时短暂显示控制栏；关闭后自动起播与手动起播均不主动弹出或滞留控制栏，点按画面随时呼出（播中暂停、流量拦截或报错时仍自动显示）',
                isOn: this.cfg.showControlsOnAutoPlay,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showControlsOnAutoPlay = v; });
                  Toast.ok(v ? '已开启自动播放时弹出播放控件' : '已关闭起播自动弹出控件，自动与手动起播均保持纯净画面');
                }
              })
                .id('settings_player_show_controls_on_autoplay')
                .backgroundColor(this.highlightAnchor === 'show_controls_on_auto_play' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.showControlsOnAutoPlayRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.picture_on_square'),
                title: '播放页显示封面',
                subtitle: formatPlayerShowCoverSubtitle(this.simpleSettingsMode),
                isOn: this.cfg.playerShowCover,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerShowCover = v; });
                  Toast.ok(formatPlayerShowCoverToast(v, false));
                }
              })
                .id('settings_player_show_cover_toggle')
                .backgroundColor(this.highlightAnchor === 'player_show_cover' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.playerShowCoverRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.sun_max'),
                title: '播放时保持屏幕常亮',
                subtitle: '视频、竖屏连刷、直播与悬浮小窗播放期间防止自动息屏（纯音频听视频与暂停时自动释放省电）',
                isOn: this.cfg.keepScreenOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.keepScreenOn = v; });
                  Toast.ok(v ? '已开启播放时保持屏幕常亮' : '已关闭播放常亮，将按系统时间息屏');
                }
              })
              .id('settings_player_keep_screen_on_toggle')
              SettingsDivider()
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.timer'),
                  title: '定时关闭播放',
                  subtitle: '设定倒计时或播完当前内容后自动停止，支持视频、竖屏连刷、直播、小窗与听音乐全站通用',
                  valueText: formatSleepStatusSummary(this.sleepModeMin, this.sleepRemainSec, false),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('sleepTimer'); }
                })
                  .id('settings_player_sleep_timer_row')
              }
              .width('100%')
              .borderRadius(Tokens.rCard)
              .backgroundColor(this.highlightAnchor === 'sleep_timer' ? Tokens.accentSoft : Color.Transparent)
              .onAreaChange((_o: Area, n: Area) => {
                const y: number = Number(n.position.y);
                if (Number.isFinite(y) && y >= 0) {
                  this.sleepTimerRowY = y;
                  this.tryScrollStoryQuickSwipeAnchor();
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.info_circle'),
                title: '播放时显示提示信息',
                subtitle: '开启后（默认）在播放页、竖屏连刷、直播与小窗显示续播、连播、空降跳过、倍速、画质、弹幕与字幕等轻提示；关闭后观影更纯净，仅保留报错与互动操作反馈',
                isOn: this.cfg.playerToastHintsOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerToastHintsOn = v; });
                  Toast.ok(v ? '已开启播放时提示信息' : '已关闭播放提示，仅保留报错与互动反馈');
                }
              })
              .id('settings_player_toast_hints_toggle')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.wifi'),
                  title: '仅 Wi-Fi 自动播放',
                  subtitle: '开启后蜂窝移动网络下进入视频页仅展示封面，手动点击再起播',
                  isOn: this.cfg.autoPlayWifiOnly,
                  disabled: !this.cfg.autoPlayOnEnter,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayWifiOnly = v; }); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.gauge_with_dots_needle_33percent'),
                title: '默认播放倍速',
                subtitle: '进入视频页时默认应用的初始播放倍速',
                valueText: this.cfg.defaultPlaybackSpeed + 'x',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onTap: () => { this.openSheet('defSpeed'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                title: '竖屏模式（竖屏视频自动进 Story 连刷）',
                subtitle: this.cfg.storyAutoAllVideos
                  ? '已开启下方「所有视频默认进竖屏模式」，横竖屏普通视频均直接进入'
                  : '关闭后打开竖屏视频将保持普通播放页；开启则自动进入上下滑沉浸连刷（平板/折叠展开态自动分栏）',
                isOn: this.cfg.storyAutoVertical,
                disabled: this.cfg.storyAutoAllVideos,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storyAutoVertical = v; }); }
              })
                .id('settings_story_auto_vertical')
                .backgroundColor(this.highlightAnchor === 'story_auto_vertical' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyAutoVerticalRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_round_rectangle_fill'),
                title: '所有视频默认进竖屏模式（不限比例 Story 连刷）',
                subtitle: '开启后点击普通视频无论横屏或竖屏比例均默认进入竖屏连刷 Story 模式；直播、番剧、离线缓存与点选「详情」不受影响',
                isOn: this.cfg.storyAutoAllVideos,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storyAutoAllVideos = v; }); }
              })
                .id('settings_story_auto_all_videos')
                .backgroundColor(this.highlightAnchor === 'story_auto_all' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyAutoAllRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '竖屏互动栏自定义',
                subtitle: '调整侧栏按钮的顺序、常驻、折叠、隐藏、文字和左右位置',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onTap: () => { this.openSheet('storyRail'); }
              })
                .id('settings_story_rail_layout')
                .backgroundColor(this.highlightAnchor === 'story_rail_layout' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyRailRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '竖屏视频封面展开过渡',
                subtitle: storyCardHeroStatusSubtitle(this.cfg.longTakeTransitionOn, this.cfg.storyCardHeroTransition),
                isOn: this.cfg.storyCardHeroTransition,
                disabled: !this.cfg.longTakeTransitionOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.storyCardHeroTransition = v; });
                  Toast.ok(storyCardHeroToggleToast(this.cfg.longTakeTransitionOn, v));
                }
              })
                .id('settings_story_card_hero_transition')
                .backgroundColor(this.highlightAnchor === 'story_card_hero' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyCardHeroRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              if (this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                  title: '横屏视频顶栏「竖屏刷」按钮',
                  subtitle: '普通播放横屏视频时在画面顶栏显示「竖屏刷」快捷按钮（关闭后仍可下拉或从工具箱进入）',
                  isOn: this.cfg.playerLandscapeStoryBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.playerLandscapeStoryBtn = v; }); }
                })
                .id('settings_player_landscape_story_btn_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '竖屏横屏视频全屏按钮',
                  subtitle: '在 Story 竖屏连刷与播放页竖屏全屏观看横屏视频时，于画面下方显示「全屏播放 / 横屏全屏」按钮（默认开启）',
                  isOn: this.cfg.verticalLandscapeFsBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.verticalLandscapeFsBtn = v; }); }
                })
                .id('settings_vertical_landscape_fs_btn_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: '横竖屏全屏切换按钮',
                  subtitle: '开启后在播放页全屏控制栏显示横/竖屏全屏切换按钮（默认关闭）',
                  isOn: this.cfg.playerFsOrientSwitchBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.playerFsOrientSwitchBtn = v; }); }
                })
                .id('settings_player_fs_orient_switch_btn_simple')
              }
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.clock_arrow_2_circlepath'),
                title: 'Story 快划上报观看进度',
                subtitle: '正常观看竖屏流（满 1 秒）默认保存观看历史；开启本项后，1 秒内直接划过的视频也会上报进度并写入历史以加强服务端去重（默认关闭，仅本地去重）',
                isOn: this.cfg.storyReportQuickSwipe,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.storyReportQuickSwipe = v; }); }
              })
                .id('settings_story_report_quick_swipe')
                .backgroundColor(this.highlightAnchor === 'story_quick_swipe' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyQuickSwipeRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.repeat'),
                title: 'Story 播完行为',
                subtitle: '控制 Story 竖屏视频播完后自动连播、单集循环或暂停；默认跟随下方播完循环与自动连播设置',
                valueText: storyCompleteModeSummary(
                  this.cfg.storyCompleteMode,
                  this.cfg.playLoopMode,
                  this.cfg.autoPlayNext,
                  this.cfg.portraitFsNoAutoNextRelated
                ),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onTap: () => { this.openSheet('storyCompleteMode'); }
              })
                .id('settings_story_complete_mode')
                .backgroundColor(this.highlightAnchor === 'story_complete_mode' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.storyCompleteModeRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_raised_fingers_spread'),
                title: 'Story 纯净沉浸手势',
                subtitle: '前往「手势操控」切换单击进退纯净 / 双击暂停、双指长按切换沉浸，或按需隐藏右上角眼睛按钮',
                valueText: this.storyImmersiveTriggerSummary(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onTap: () => {
                  this.stack.pushPathByName('settings_gesture', makeSettingsAnchorParam('story_gesture'));
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.exclamationmark_triangle'),
                title: '流量播放提醒',
                subtitle: '移动数据下打开视频先确认再加载，不自动预载',
                isOn: this.cfg.cellularWarn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.cellularWarn = v; }); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.doc_plaintext'),
                  title: '省流量阅读模式',
                  subtitle: '移动数据下进入视频页不加载视频与弹幕，评论、字幕、AI总结可正常浏览',
                  isOn: this.cfg.dataSaverReadMode,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.dataSaverReadMode = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.repeat'),
                  title: '播完循环模式',
                  subtitle: '播完暂停 / 单集循环 / 顺序播放 / 列表循环 / 倒序 / 随机',
                  valueText: optLabel(LOOP_MODE_OPTS, this.cfg.playLoopMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('loopMode'); }
                })
                  .id('settings_play_loop_mode_row')
              }
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.forward_end_fill'),
                title: '播完自动连播',
                subtitle: '非合集视频结束后倒计时自动播放下一个相关推荐（同时控制 Story 默认自动连播）',
                isOn: this.cfg.autoPlayNext,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoPlayNext = v; }); }
              })
                .id('settings_auto_play_next_toggle')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                title: '竖屏全屏播完不自动连播推荐',
                subtitle: '在 Story 竖屏连刷与播放页竖屏全屏中，播完停在当前视频，不自动跳转播放其他推荐视频（分 P / 合集与单集循环不受影响）',
                isOn: this.cfg.portraitFsNoAutoNextRelated,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.portraitFsNoAutoNextRelated = v;
                    c.storyCompleteMode = storyResolveModeForPortraitFsNoAutoNextToggle(c.storyCompleteMode, v);
                  });
                }
              })
                .id('settings_portrait_fs_no_auto_next_related_toggle')
                .backgroundColor(this.highlightAnchor === 'portrait_fs_no_auto_next_related' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.portraitFsNoAutoNextRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.message_fill'),
                title: '阅读评论时暂缓自动连播',
                subtitle: '正在浏览评论区、楼中楼或发评论时，视频播完不自动切走，避免阅读被打断',
                isOn: this.cfg.pauseAutoNextOnComments,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.pauseAutoNextOnComments = v; }); }
              })
                .id('settings_pause_auto_next_on_comments_toggle')
                .backgroundColor(this.highlightAnchor === 'pause_auto_next_comments' ? Tokens.accentSoft : Color.Transparent)
                .onAreaChange((_o: Area, n: Area) => {
                  const rowY: number = Number(n.position.y);
                  if (Number.isFinite(rowY) && rowY >= 0) {
                    this.pauseAutoNextCommentsRowY = rowY;
                    this.tryScrollStoryQuickSwipeAnchor();
                  }
                })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.hand_thumbsdown'),
                title: '标记不感兴趣后立即切下一个',
                subtitle: '在播放页与 Story 标记不感兴趣后自动切至下一条推荐；关闭则仅记录反馈并留在当前视频',
                isOn: this.cfg.notInterestedAutoNext,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_behavior', 40),
                onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.notInterestedAutoNext = v; }); }
              })
                .id('settings_not_interested_auto_next_toggle')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_counterclockwise'),
                  title: '切换视频重置倍速为 1.0x',
                  subtitle: '切换新视频自动恢复原速',
                  isOn: this.cfg.speedResetPerVideo,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.speedResetPerVideo = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.fast_forward'),
                  title: '自动跳过番剧片头/片尾',
                  subtitle: '搭配空降助手在番剧与正片中自动略过 OP / ED',
                  isOn: this.cfg.skipBangumiOpEd,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.skipBangumiOpEd = v; }); }
                })
              } else {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.adapt_window_width'),
                  title: '播放进度条显示',
                  subtitle: '可隐藏底部常驻细进度线，或观看与唤出控制栏时一并隐藏播放进度条',
                  valueText: this.progressBarModeValueText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('progressBarMode'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.clock'),
                  title: '全屏显示时间与状态',
                  subtitle: '可选仅唤出控制栏或全屏常驻，支持右上角/左上角显示及时间、电量、网络自由组合（默认关闭）',
                  valueText: this.fullscreenClockModeValueText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('fullscreenClockMode'); }
                })
                .id('settings_fs_clock_row_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_top'),
                  title: '全屏时间与状态显示在左上角',
                  subtitle: this.fullscreenClockModeId() === 'off'
                    ? '默认显示在右上角；先在上方开启「全屏显示时间与状态」即可切至左上角'
                    : '默认关闭（保持右上角原位置）；开启后将时间、电量与网络移至顶栏左上角与常驻左上角',
                  isOn: this.fsStatusQuickSide() === 'top_left',
                  disabled: this.fullscreenClockModeId() === 'off',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.toggleFsStatusTopLeft(v);
                  }
                })
                .id('settings_fs_clock_left_toggle_simple')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '播放界面按键大小与位置',
                  subtitle: '自定义半屏/全屏独立按键大小（65%~125%，覆盖横屏/竖屏全屏与直播）、无底框极简播放、顶底栏贴边、锁屏键与按钮栏位',
                  valueText: playerLayoutSummaryText(this.cfg.playerLayout, this.cfg.playerControlBarStyle),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => {
                    this.stack.pushPathByName('settings_player_layout', null);
                  }
                })
                .id('settings_player_layout_entry_simple')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hand_thumbsup'),
                  title: '详情页三连互动栏',
                  subtitle: '自定义点赞 / 投币 / 收藏 / 三连 / 转发 / 稍后再看的显示项、排序、间距与三连防误触',
                  valueText: playerActionBarSummaryText(this.cfg.playerActionBar),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => {
                    this.actionBarSheetOpen = true;
                  }
                })
                .id('settings_action_bar_entry_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_fill'),
                  title: '隐藏详情页一键三连按钮',
                  subtitle: '隐藏视频详情页与工具箱的独立「三连」按钮，避免点收藏时误触（长按「点赞」仍可三连）',
                  isOn: isPlayerActionBarTripleHidden(this.cfg.playerActionBar),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.toggleHideTripleActionButton(v);
                  }
                })
                .id('settings_hide_triple_btn_toggle_simple')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '卡片与信息区样式',
                  subtitle: '选择圆角卡片式（默认）或全局官方方形接续式：首页、动态、我的、设置与播放页简介/评论/推荐同步生效',
                  valueText: playerInfoBoxStyleShortLabel(this.cfg.playerInfoBoxStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('infoBoxStyle'); }
                })
                .id('settings_player_info_box_style_row_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_round_rectangle'),
                  title: '详情页信息面板顶部圆角',
                  subtitle: formatPlayerPanelTopRoundedSubtitle(true),
                  isOn: this.cfg.playerPanelTopRounded,
                  showNewBadge: isSettingNewBadgeActive('player_panel_top_rounded', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_player_panel_top_rounded_simple',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerPanelTopRounded = v; });
                    Toast.ok(formatPlayerPanelTopRoundedToast(v));
                  }
                })
                .id('settings_player_panel_top_rounded_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_stack'),
                  title: '详情页合集显示视频预览',
                  subtitle: '默认在简介页展开合集视频预览条；关闭后改为官方精简横条，点击再展开选集，减少左滑进评论区误滑合集',
                  isOn: this.cfg.playerSeasonShowPreview,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerSeasonShowPreview = v; });
                    Toast.ok(v ? '已开启详情页合集视频预览' : '已切换为官方精简合集横条');
                  }
                })
                .id('settings_player_season_preview_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.music_fill'),
                  title: '详情页显示「发现视频音乐」',
                  subtitle: '默认关闭保持简洁简介页；开启后在合集与标签之间展示识别配乐入口，支持查看曲目详情与同款配乐视频',
                  isOn: this.cfg.showVideoBgmEntry,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showVideoBgmEntry = v; });
                    Toast.ok(v ? '已开启详情页「发现视频音乐」' : '已关闭详情页「发现视频音乐」');
                  }
                })
                .id('settings_show_video_bgm_entry_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '详情页默认收起视频章节',
                  subtitle: formatIntroCollapseChaptersSubtitle(this.cfg.playerIntroCollapseChapters, true),
                  isOn: this.cfg.playerIntroCollapseChapters,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroCollapseChapters = v; });
                    Toast.ok(formatIntroCollapseChaptersToast(v));
                  }
                })
                .id('settings_player_intro_collapse_chapters_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet_square'),
                  title: '详情页默认收起合集·系列与标签',
                  subtitle: formatIntroCollapseChipsSubtitle(this.cfg.playerIntroCollapseChips, true),
                  isOn: this.cfg.playerIntroCollapseChips,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroCollapseChips = v; });
                    Toast.ok(formatIntroCollapseChipsToast(v));
                  }
                })
                .id('settings_player_intro_collapse_chips_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.square_stack_3d'),
                  title: '详情页合集·系列与标签换行显示',
                  subtitle: formatIntroWrapChipsSubtitle(this.cfg.playerIntroWrapChips, true),
                  isOn: this.cfg.playerIntroWrapChips,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroWrapChips = v; });
                    Toast.ok(formatIntroWrapChipsToast(v));
                  }
                })
                .id('settings_player_intro_wrap_chips_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bookmark'),
                  title: '详情页显示视频标签',
                  subtitle: formatIntroShowVideoTagsSubtitle(this.cfg.showVideoTags, true),
                  isOn: this.cfg.showVideoTags,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showVideoTags = v; });
                    Toast.ok(formatIntroShowVideoTagsToast(v));
                  }
                })
                .id('settings_show_video_tags_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '竖屏视频下拉放大视频区域',
                  subtitle: '观看竖屏视频时，拖动顶缘拉手或下拉信息区可平滑放大至满宽（左右顶边），继续下拉可进入 Story，上滑恢复 16:9（默认开启）',
                  isOn: this.cfg.portraitVideoPullExpand,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.portraitVideoPullExpand = v; });
                    Toast.ok(v ? '已开启竖屏视频下拉放大视频区域' : '已关闭竖屏视频下拉放大');
                  }
                })
                .id('settings_portrait_video_pull_expand_toggle_simple')
                if (this.cfg.portraitVideoPullExpand) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                    title: '竖屏视频默认展开半屏',
                    subtitle: '进入竖屏视频播放页时默认直接展开至半屏高度（对齐官方），关闭后保持 16:9 初始高度按需下拉展开',
                    isOn: this.cfg.portraitVideoDefaultExpand,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_behavior', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.portraitVideoDefaultExpand = v; });
                      Toast.ok(v ? '已开启竖屏视频默认展开半屏' : '已关闭默认展开半屏，恢复 16:9 初始高度');
                    }
                  })
                  .id('settings_portrait_video_default_expand_toggle_simple')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_height'),
                  title: '评论区上下滑动收起/展开视频',
                  subtitle: '视频暂停时在评论区上下滑动可跟手缩小收起或放大恢复视频区域（默认开启；关闭后仅保留手动「收起/展开视频」按钮）',
                  isOn: this.cfg.playerCommentSwipeCollapse,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerCommentSwipeCollapse = v; });
                    Toast.ok(v ? '已开启评论区上下滑动收起/展开视频' : '已关闭评论区上下滑动改变视频大小');
                  }
                })
                  .id('settings_player_comment_swipe_collapse_toggle_simple')
                if (this.cfg.playerCommentSwipeCollapse) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.uiwindow_split_1x2'),
                    title: '滑动松手支持半展开停靠',
                    subtitle: '暂停态评论区慢滑松手后可平滑停靠在半展开位置（对齐官方手感，快滑仍可一键收起/展开；关闭后恢复仅全展开/全收起两态吸附）',
                    isOn: this.cfg.playerCommentSwipeFreeDock,
                    showNewBadge: isSettingNewBadgeActive('comment_swipe_free_dock', AppCtx.appVersion()),
                    newBadgeId: 'settings_new_badge_player_comment_swipe_free_dock_simple',
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_behavior', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.playerCommentSwipeFreeDock = v; });
                      Toast.ok(v ? '已开启暂停态半展开停靠' : '已切换为全展开/全收起两态吸附');
                    }
                  })
                    .id('settings_player_comment_swipe_free_dock_toggle_simple')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '非全屏填充自适应视窗',
                  subtitle: formatNonFsFillAdaptiveSubtitle(this.cfg.playerNonFsFillAdaptive, true),
                  isOn: this.cfg.playerNonFsFillAdaptive,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerNonFsFillAdaptive = v; });
                    Toast.ok(v ? '已开启非全屏横屏填充自适应与竖屏防裁切' : '已关闭非全屏填充自适应，恢复固定 16:9 视窗');
                  }
                })
                .id('settings_nonfs_fill_adaptive_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.full_screen_tv'),
                  title: '横屏填充全屏保持原比例',
                  subtitle: formatLandscapeFsFillKeepFitSubtitle(this.cfg.playerLandscapeFsFillKeepFit, true),
                  isOn: this.cfg.playerLandscapeFsFillKeepFit,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerLandscapeFsFillKeepFit = v; });
                    Toast.ok(v ? '已开启横屏填充全屏保持原比例不裁切' : '已关闭全屏防裁切，横屏填充全屏将裁切铺满');
                  }
                })
                .id('settings_landscape_fs_fill_keep_fit_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '离线播放下方展开全部离线视频',
                  subtitle: formatOfflinePlayExpandListSubtitle(true),
                  isOn: this.cfg.offlinePlayExpandList,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.offlinePlayExpandList = v; });
                    Toast.ok(formatOfflinePlayExpandListToast(v));
                  }
                })
                .id('settings_offline_play_expand_list_toggle_simple')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.AI_subtitles'),
                  title: '播放控件显示 AI 字幕按钮',
                  subtitle: '默认在竖屏半屏与全屏直接展示 AI 字幕控件按钮，可按需切至仅全屏/仅可用时/隐藏',
                  valueText: subtitleCtrlBtnModeShortLabel(this.cfg.playerSubtitleBtnMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('subtitleBtnMode'); }
                })
                .id('settings_player_subtitle_btn_mode_simple')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hand_tap'),
                  title: 'AI 字幕按钮点击方式',
                  subtitle: '默认单击直接一键开关字幕（长按选轨与样式），也可切回单击打开面板',
                  valueText: subtitleCtrlBtnTapModeShortLabel(this.cfg.playerSubtitleBtnTapMode),
                  showArrow: false,
                  disabled: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === 'off',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onTap: () => { this.openSheet('subtitleBtnTapMode'); }
                })
                .id('settings_player_subtitle_btn_tap_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.pause_circle'),
                  title: '暂停时显示中央暂停图标',
                  subtitle: '默认在画面中央显示暂停/播放图标；关闭后暂停画面中央保持无遮挡（普通播放页与 Story 竖屏同步生效）',
                  isOn: this.cfg.centerPlayBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.centerPlayBtn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.lock_fill'),
                  title: '全屏显示锁屏按钮',
                  subtitle: '全屏状态下显示防误触锁定按钮（视频工具箱「更多」中亦可随时一键锁屏）',
                  isOn: this.cfg.showFullscreenLockBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showFullscreenLockBtn = v; }); }
                })
                .id('settings_player_lock_btn_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '全屏右侧也显示锁屏按钮',
                  subtitle: '全屏时在屏幕左右两侧同时展示防误触锁屏键，方便单手操作',
                  isOn: this.cfg.fullscreenRightLock,
                  disabled: !this.cfg.showFullscreenLockBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.fullscreenRightLock = v; }); }
                })
                .id('settings_player_right_lock_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_height'),
                  title: '播放页隐藏顶部状态栏',
                  subtitle: formatPlayerHideStatusBarSubtitle(true),
                  isOn: this.cfg.playerHideStatusBar,
                  showNewBadge: isSettingNewBadgeActive('player_hide_status_bar', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_player_hide_status_bar_simple',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerHideStatusBar = v; });
                    Toast.ok(formatPlayerHideStatusBarToast(v, false));
                  }
                })
                .id('settings_player_hide_status_bar_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: formatLockNonPlayerPortraitTitle(),
                  subtitle: formatLockNonPlayerPortraitSubtitle(true),
                  isOn: this.cfg.lockNonPlayerPortrait,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.lockNonPlayerPortrait = v; });
                    Toast.ok(formatLockNonPlayerPortraitToast(v));
                  }
                })
                .id('settings_player_lock_non_player_portrait_toggle_simple')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.a_360_rotation'),
                  title: '全屏内旋转',
                  subtitle: '手机全屏时忽略系统旋转锁定，转回竖屏仍保持全屏。不影响非全屏播放和直播。',
                  isOn: this.cfg.fullscreenAutoRotate,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_behavior', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.fullscreenAutoRotate = v; }); }
                })
                .id('settings_player_fullscreen_auto_rotate_simple')
              }
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(
              this.playerInfoBoxStyle,
              this.hdsOn,
              this.highlightAnchor === 'behavior' ||
                this.highlightAnchor === 'show_controls_on_auto_play' ||
                this.highlightAnchor === 'player_show_cover' ||
                this.highlightAnchor === 'story_auto_vertical' ||
                this.highlightAnchor === 'story_auto_all' ||
                this.highlightAnchor === 'story_rail_layout' ||
                this.highlightAnchor === 'story_card_hero' ||
                this.highlightAnchor === 'story_quick_swipe' ||
                this.highlightAnchor === 'story_complete_mode' ||
                this.highlightAnchor === 'portrait_fs_no_auto_next_related' ||
                this.highlightAnchor === 'pause_auto_next_comments' ||
                this.highlightAnchor === 'large_screen_direct_fs' ||
                (this.simpleSettingsMode && (this.highlightAnchor === 'panel_tabs' ||
                  this.highlightAnchor === 'action_bar' ||
                  this.highlightAnchor === 'info_box_style' ||
                  this.highlightAnchor === 'panel_top_rounded' ||
                  this.highlightAnchor === 'season_preview' ||
                  this.highlightAnchor === 'video_bgm' ||
                  this.highlightAnchor === 'intro_collapse_chapters' ||
                  this.highlightAnchor === 'intro_collapse_chips' ||
                  this.highlightAnchor === 'intro_wrap_chips' ||
                  this.highlightAnchor === 'show_video_tags' ||
                  this.highlightAnchor === 'offline_play_list' ||
                  this.highlightAnchor === 'hide_status_bar' ||
                  this.highlightAnchor === 'lock_non_player_portrait' ||
                  this.highlightAnchor === 'screen_panel')),
              this.winWidthVp
            ))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_behavior', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_behavior')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_behavior', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_behavior', n);
              this.recordAnchor('behavior', n);
              const cardY: number = Number(n.position.y);
              if (Number.isFinite(cardY) && cardY >= 0) {
                this.behaviorCardY = cardY;
                this.tryScrollStoryQuickSwipeAnchor();
              }
              if (this.simpleSettingsMode) {
                this.recordAnchor('panel_tabs', n);
                this.recordAnchor('action_bar', n);
                this.recordAnchor('info_box_style', n);
                this.recordAnchor('panel_top_rounded', n);
                this.recordAnchor('season_preview', n);
                this.recordAnchor('video_bgm', n);
                this.recordAnchor('intro_collapse_chapters', n);
                this.recordAnchor('intro_collapse_chips', n);
                this.recordAnchor('intro_wrap_chips', n);
                this.recordAnchor('show_video_tags', n);
                this.recordAnchor('offline_play_list', n);
                this.recordAnchor('hide_status_bar', n);
                this.recordAnchor('lock_non_player_portrait', n);
                this.recordAnchor('screen_panel', n);
              }
            })

            if (!this.simpleSettingsMode) {
              // 2. 画面、全屏与详情页
              SettingsGroupTitle({
                label: '画面与全屏',
                entered: this.entered,
                distanceVp: this.cardDist('g_screen', 200)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_screen', n); })

              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '进入视频页自动全屏',
                  isOn: this.cfg.autoFullscreenOnEnter,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoFullscreenOnEnter = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_height'),
                  title: '播放页隐藏顶部状态栏',
                  subtitle: formatPlayerHideStatusBarSubtitle(false),
                  isOn: this.cfg.playerHideStatusBar,
                  showNewBadge: isSettingNewBadgeActive('player_hide_status_bar', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_player_hide_status_bar',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerHideStatusBar = v; });
                    Toast.ok(formatPlayerHideStatusBarToast(v, false));
                  }
                })
                .id('settings_player_hide_status_bar_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: '默认全屏方向',
                  valueText: optLabel(FS_ORIENT_OPTS, this.cfg.fullscreenOrientation),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('fsOrient'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '中区上滑 / 下拉进退全屏',
                  subtitle: '前往「手势操控」切换下拉进全屏、上滑进全屏或关闭中区竖滑手势',
                  valueText: formatCenterSwipeFsShortLabel(this.cfg.centerSwipeFullscreen),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => {
                    this.stack.pushPathByName('settings_gesture', makeSettingsAnchorParam('center_swipe_fs'));
                  }
                })
                .id('settings_player_center_swipe_fs_link')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                  title: '横屏视频顶栏「竖屏刷」按钮',
                  subtitle: '普通播放横屏视频时在画面顶栏显示「竖屏刷」快捷按钮（关闭后仍可下拉或从更多工具箱进入）',
                  isOn: this.cfg.playerLandscapeStoryBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.playerLandscapeStoryBtn = v; }); }
                })
                .id('settings_player_landscape_story_btn')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '竖屏横屏视频全屏按钮',
                  subtitle: '在 Story 竖屏连刷与播放页竖屏全屏观看横屏视频时，于画面下方显示「全屏播放 / 横屏全屏」按钮（默认开启）',
                  isOn: this.cfg.verticalLandscapeFsBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.verticalLandscapeFsBtn = v; }); }
                })
                .id('settings_vertical_landscape_fs_btn')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                  title: '横竖屏全屏切换按钮',
                  subtitle: '开启后在播放页全屏底栏显示横/竖屏全屏切换按钮（默认关闭，保持原有底栏布局）',
                  isOn: this.cfg.playerFsOrientSwitchBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.playerFsOrientSwitchBtn = v; }); }
                })
                .id('settings_player_fs_orient_switch_btn')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: formatLockNonPlayerPortraitTitle(),
                  subtitle: formatLockNonPlayerPortraitSubtitle(false),
                  isOn: this.cfg.lockNonPlayerPortrait,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.lockNonPlayerPortrait = v; });
                    Toast.ok(formatLockNonPlayerPortraitToast(v));
                  }
                })
                .id('settings_player_lock_non_player_portrait_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.a_360_rotation'),
                  title: '横屏视频旋转自动全屏',
                  subtitle: '播放横屏视频或直播时，横置自动全屏，竖置默认退出全屏。只想手动进入全屏可关闭此项。',
                  isOn: this.cfg.autoRotatePlayer,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotatePlayer = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.lock_open'),
                  title: '忽略系统旋转锁定（重力感应）',
                  subtitle: '系统锁定竖屏时，横置也会自动进入全屏。侧躺时不想自动进入可关闭此项。',
                  isOn: this.cfg.autoRotateIgnoreSysLock,
                  disabled: !this.cfg.autoRotatePlayer,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateIgnoreSysLock = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: '全屏内旋转',
                  subtitle: '手机和折叠外屏全屏播放时，忽略系统旋转锁定，横竖切换或翻转 180 度都保持全屏。不影响非全屏播放和直播。',
                  isOn: this.cfg.fullscreenAutoRotate,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.fullscreenAutoRotate = v; }); }
                })
                .id('settings_player_fullscreen_auto_rotate')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.full_screen_tv'),
                  title: '大屏 / 折叠屏展开态也旋转自动全屏',
                  subtitle: '关闭保留平板与折叠屏展开态横屏左右分栏效果；开启后横置自动全屏、竖置退出全屏',
                  isOn: this.cfg.autoRotateLargeScreenFullscreen,
                  disabled: !this.cfg.autoRotatePlayer,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateLargeScreenFullscreen = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.ellipsis_message'),
                  title: '旋转退出全屏自动切至评论区',
                  subtitle: '开启后旋转竖屏退出全屏直接切至评论区，关闭则保留退出前所在详情页签',
                  isOn: this.cfg.autoRotateReturnComments,
                  disabled: !this.cfg.autoRotatePlayer,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoRotateReturnComments = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_down_right_and_arrow_up_left'),
                  title: '全屏播完自动退出全屏',
                  isOn: this.cfg.exitFullscreenOnComplete,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exitFullscreenOnComplete = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.lock_fill'),
                  title: '全屏显示锁屏按钮',
                  subtitle: '全屏状态下显示防误触锁定按钮（视频工具箱「更多」中亦可随时一键锁屏）',
                  isOn: this.cfg.showFullscreenLockBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showFullscreenLockBtn = v; }); }
                })
                .id('settings_player_lock_btn_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '全屏右侧也显示锁屏按钮',
                  subtitle: '全屏时在屏幕左右两侧同时展示防误触锁屏键，方便单手操作',
                  isOn: this.cfg.fullscreenRightLock,
                  disabled: !this.cfg.showFullscreenLockBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.fullscreenRightLock = v; }); }
                })
                .id('settings_player_right_lock_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.clock'),
                  title: '全屏显示时间与状态',
                  subtitle: '可选仅唤出控制栏或全屏常驻，支持右上角/左上角显示及时间、电量、网络自由组合（默认关闭保持原界面）',
                  valueText: this.fullscreenClockModeValueText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('fullscreenClockMode'); }
                })
                .id('settings_fs_clock_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_top'),
                  title: '全屏时间与状态显示在左上角',
                  subtitle: this.fullscreenClockModeId() === 'off'
                    ? '默认显示在右上角；先在上方开启「全屏显示时间与状态」即可切至左上角'
                    : '默认关闭（保持右上角原位置）；开启后将时间、电量与网络移至顶栏左上角与常驻左上角',
                  isOn: this.fsStatusQuickSide() === 'top_left',
                  disabled: this.fullscreenClockModeId() === 'off',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => {
                    this.toggleFsStatusTopLeft(v);
                  }
                })
                .id('settings_fs_clock_left_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.uiwindow_split_2x1_fill'),
                  title: '视频控制栏布局',
                  subtitle: '选择简洁顶栏（长标题+收纳进更多）或经典原样式',
                  valueText: this.cfg.playerControlBarStyle === 'classic' ? '经典顶栏' : '简洁顶栏',
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('ctrlBarStyle'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '播放界面按键大小与位置',
                  subtitle: '自定义半屏/全屏独立按键大小（65%~125%，覆盖横屏/竖屏全屏与直播）、无底框极简播放、顶栏上移、底栏、锁屏键与按钮分配',
                  valueText: playerLayoutSummaryText(this.cfg.playerLayout, this.cfg.playerControlBarStyle),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => {
                    this.stack.pushPathByName('settings_player_layout', null);
                  }
                })
                .id('settings_player_layout_entry')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.AI_subtitles'),
                  title: '播放控件显示 AI 字幕按钮',
                  subtitle: '默认在竖屏半屏、全屏与宽屏均展示 AI 字幕控件按钮，支持按需改至仅全屏/仅可用时/隐藏',
                  valueText: subtitleCtrlBtnModeShortLabel(this.cfg.playerSubtitleBtnMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('subtitleBtnMode'); }
                })
                .id('settings_player_subtitle_btn_mode')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hand_tap'),
                  title: 'AI 字幕按钮点击方式',
                  subtitle: '默认单击直接一键开关当前视频字幕，长按弹出选轨与样式面板；可切回单击打开面板',
                  valueText: subtitleCtrlBtnTapModeShortLabel(this.cfg.playerSubtitleBtnTapMode),
                  showArrow: false,
                  disabled: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode) === 'off',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('subtitleBtnTapMode'); }
                })
                .id('settings_player_subtitle_btn_tap')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.ellipsis_message_fill'),
                  title: '弹幕显示位置与样式设置',
                  subtitle: '前往「弹幕与字幕」调节显示区域、顶部边距、避让顶栏、字号与屏蔽词',
                  valueText: formatDanmakuPositionSummary(this.cfg.danmakuOn, this.cfg.danmakuArea, this.cfg.danmakuAvoidTopControls),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => {
                    this.stack.pushPathByName('settings_danmaku', makeSettingsAnchorParam('dm_display'));
                  }
                })
                .id('settings_player_danmaku_entry')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.AI_text_tv'),
                  title: 'AI 字幕位置与样式自定义',
                  subtitle: '前往「弹幕与字幕」调节横屏距底位置、字号、颜色、底框、描边与风格预设',
                  valueText: subtitleStyleSummaryText(this.cfg),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => {
                    this.stack.pushPathByName('settings_danmaku', makeSettingsAnchorParam('subtitle'));
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.pause_circle'),
                  title: '暂停时显示中央暂停图标',
                  subtitle: '暂停时在画面中央显示大播放图标（普通播放页与 Story 竖屏同步生效）；关闭后画面中央保持无遮挡',
                  isOn: this.cfg.centerPlayBtn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.centerPlayBtn = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.adapt_window_width'),
                  title: '播放进度条显示',
                  subtitle: '可隐藏底部常驻细进度线，或观看与唤出控制栏时一并隐藏播放进度条',
                  valueText: this.progressBarModeValueText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('progressBarMode'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.align_bottom'),
                  title: '竖屏全屏进度条位置',
                  subtitle: this.cfg.hidePlayerProgressBar || !this.cfg.hiddenBottomProgress
                    ? '仅在「常显底部细条」模式下生效'
                    : '隐藏控件时，选择贴紧屏幕最底边或避让底部安全区',
                  valueText: this.cfg.portraitFsProgressPos === 'safe' ? '避让安全区' : '贴紧最底边',
                  showArrow: false,
                  disabled: this.cfg.hidePlayerProgressBar || !this.cfg.hiddenBottomProgress,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('portraitFsProgressPos'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.waveform'),
                  title: '高能进度条曲线',
                  subtitle: this.cfg.hidePlayerProgressBar
                    ? '当前已完全隐藏播放进度条，恢复进度条后高能曲线生效'
                    : '前往「弹幕与字幕」调整官方看点曲线或本地高斯密度曲线',
                  valueText: this.cfg.hidePlayerProgressBar
                    ? '已随进度条隐藏'
                    : (this.cfg.danmakuHighEnergyMode === 'off' ? '已关闭' : '已开启'),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => {
                    this.stack.pushPathByName('settings_danmaku', makeSettingsAnchorParam('dm_display'));
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.timer'),
                  title: '延长播放控件显示时间',
                  subtitle: '控制条自动隐藏时间由 3.6 秒延长至 12 秒，从容点按',
                  isOn: this.cfg.extendControlsDuration,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.extendControlsDuration = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '横屏视频默认画面比例',
                  subtitle: '横屏及方形视频默认显示比例（适应 / 填充 / 拉伸 / 16:9 / 4:3 / 1:1）',
                  valueText: optLabel(ASPECT_MODE_OPTS, this.cfg.landscapeAspectRatio),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('aspectLandscape'); }
                })
                .id('settings_aspect_landscape_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_portrait'),
                  title: '竖屏视频默认画面比例',
                  subtitle: '竖屏视频默认显示比例（普通播放页与 Story 竖屏连刷独立生效）',
                  valueText: optLabel(ASPECT_MODE_OPTS, this.cfg.portraitAspectRatio),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onTap: () => { this.openSheet('aspectPortrait'); }
                })
                .id('settings_aspect_portrait_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_width'),
                  title: '非全屏填充自适应视窗',
                  subtitle: formatNonFsFillAdaptiveSubtitle(this.cfg.playerNonFsFillAdaptive, false),
                  isOn: this.cfg.playerNonFsFillAdaptive,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerNonFsFillAdaptive = v; });
                    Toast.ok(v ? '已开启非全屏横屏填充自适应与竖屏防裁切' : '已关闭非全屏填充自适应，恢复固定 16:9 视窗');
                  }
                })
                .id('settings_nonfs_fill_adaptive_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.full_screen_tv'),
                  title: '横屏填充全屏保持原比例',
                  subtitle: formatLandscapeFsFillKeepFitSubtitle(this.cfg.playerLandscapeFsFillKeepFit, false),
                  isOn: this.cfg.playerLandscapeFsFillKeepFit,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerLandscapeFsFillKeepFit = v; });
                    Toast.ok(v ? '已开启横屏填充全屏保持原比例不裁切' : '已关闭全屏防裁切，横屏填充全屏将裁切铺满');
                  }
                })
                .id('settings_landscape_fs_fill_keep_fit_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.lock_shield'),
                  title: '锁定画面比例',
                  subtitle: '开启后在播放页切换「画面比例」将按横/竖屏分别记住并沿用；关闭时新视频仍按上方默认比例开始',
                  isOn: this.cfg.lockAspectRatio,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_screen', 240),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.lockAspectRatio = v; }); }
                })
                .id('settings_lock_aspect_toggle')
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(
                this.playerInfoBoxStyle,
                this.hdsOn,
                this.highlightAnchor === 'screen_panel' ||
                  this.highlightAnchor === 'hide_status_bar' ||
                  this.highlightAnchor === 'lock_non_player_portrait',
                this.winWidthVp
              ))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_screen', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_screen')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_screen', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_screen', n);
                this.recordAnchor('screen_panel', n);
                this.recordAnchor('hide_status_bar', n);
                this.recordAnchor('lock_non_player_portrait', n);
              })

              SettingsGroupTitle({
                label: '详情页与信息面板',
                entered: this.entered,
                distanceVp: this.cardDist('g_panel', 360)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_panel', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.doc_text'),
                  title: '进入视频页默认页面',
                  subtitle: '打开视频详情页时停留的标签页（简介 / 评论 / 推荐 / AI总结）',
                  valueText: optLabel(DEFAULT_TAB_OPTS, this.cfg.defaultVideoTab),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.openSheet('defaultTab'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '信息面板标签页',
                  subtitle: '评论 / 推荐 / AI总结 的显示与顺序（简介常驻首位，与 AI 总结总开关双向联动）',
                  valueText: this.panelTabsSummaryText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.openSheet('panelTabs'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hand_thumbsup'),
                  title: '详情页三连互动栏',
                  subtitle: '自定义点赞 / 投币 / 收藏 / 三连 / 转发 / 稍后再看的显示项、顺序、间距与独立三连长按防误触',
                  valueText: playerActionBarSummaryText(this.cfg.playerActionBar),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.actionBarSheetOpen = true; }
                })
                  .id('settings_action_bar_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_fill'),
                  title: '隐藏详情页一键三连按钮',
                  subtitle: '隐藏视频详情页与播放工具箱中的独立「三连」按钮，防止点收藏时误触扣币（长按「点赞」仍可一键三连）',
                  isOn: isPlayerActionBarTripleHidden(this.cfg.playerActionBar),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.toggleHideTripleActionButton(v);
                  }
                })
                  .id('settings_hide_triple_btn_toggle')
                SettingsDivider()
                SettingsChipSelectorRow({
                  icon: $r('sys.symbol.uiwindow_split_1x2'),
                  title: '大屏 / 折叠屏播放页布局',
                  subtitle: playerPanelLayoutModeSubtitle(
                    normalizePlayerPanelLayoutMode(this.cfg.playerPanelLayoutMode, this.cfg.playerBottomDualColumn)
                  ),
                  options: PLAYER_PANEL_LAYOUT_MODE_OPTS,
                  selectedId: normalizePlayerPanelLayoutMode(this.cfg.playerPanelLayoutMode, this.cfg.playerBottomDualColumn),
                  idPrefix: 'settings_panel_layout_mode',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onPick: (id: string) => {
                    const nextMode: PlayerPanelLayoutMode = normalizePlayerPanelLayoutMode(id, false);
                    this.save((c: AppSettings) => {
                      c.playerPanelLayoutMode = nextMode;
                      c.playerBottomDualColumn = playerPanelLayoutModeToLegacyBool(nextMode);
                    });
                    Toast.ok(playerPanelLayoutModeToast(nextMode));
                  }
                })
                  .id('settings_player_panel_layout_mode')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '左右滑动调节评论区大小',
                  subtitle: '开启后在左右分栏与下方双栏交界处显示拖拽手柄，按住左右滑动实时调节评论区宽度，双击恢复默认（默认关闭，保持原有静态分栏）',
                  isOn: this.cfg.playerSplitDragResizeOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerSplitDragResizeOn = v; });
                    Toast.ok(v ? '已开启左右滑动调节评论区大小' : '已关闭拖拽调节手柄，恢复静态分栏');
                  }
                })
                  .id('settings_split_drag_resize_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '竖屏视频下拉放大视频区域',
                  subtitle: '在普通播放页观看竖屏/方形视频时，拖动顶缘拉手或下拉信息区可平滑放大至满宽（左右顶边），继续下拉可直入 Story，上滑恢复 16:9（默认开启）',
                  isOn: this.cfg.portraitVideoPullExpand,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.portraitVideoPullExpand = v; });
                    Toast.ok(v ? '已开启竖屏视频下拉放大视频区域' : '已关闭竖屏视频下拉放大');
                  }
                })
                  .id('settings_portrait_video_pull_expand_toggle')
                if (this.cfg.portraitVideoPullExpand) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                    title: '竖屏视频默认展开半屏',
                    subtitle: '进入竖屏/方形视频普通播放页时默认直接展开至半屏高度（对齐官方体验），关闭后保持既有 16:9 初始高度按需下拉展开',
                    isOn: this.cfg.portraitVideoDefaultExpand,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_panel', 400),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.portraitVideoDefaultExpand = v; });
                      Toast.ok(v ? '已开启竖屏视频默认展开半屏' : '已关闭默认展开半屏，恢复 16:9 初始高度');
                    }
                  })
                    .id('settings_portrait_video_default_expand_toggle')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.adapt_window_height'),
                  title: '评论区上下滑动收起/展开视频',
                  subtitle: '视频暂停时在评论区上滑可跟手缩小收起视频，下滑至顶部自动放大恢复（默认开启；关闭后仅保留手动「收起/展开视频」按钮，避免上下滑改变视频大小）',
                  isOn: this.cfg.playerCommentSwipeCollapse,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerCommentSwipeCollapse = v; });
                    Toast.ok(v ? '已开启评论区上下滑动收起/展开视频' : '已关闭评论区上下滑动改变视频大小（保留手动收起按钮）');
                  }
                })
                  .id('settings_player_comment_swipe_collapse_toggle')
                if (this.cfg.playerCommentSwipeCollapse) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.uiwindow_split_1x2'),
                    title: '滑动松手支持半展开停靠',
                    subtitle: '视频暂停时在评论区慢滑松手后允许停靠半展开位置并平滑过渡（对齐官方客户端手感，快滑仍可一键全收起或全展开；关闭后恢复仅全展开/全收起两态吸附）',
                    isOn: this.cfg.playerCommentSwipeFreeDock,
                    showNewBadge: isSettingNewBadgeActive('comment_swipe_free_dock', AppCtx.appVersion()),
                    newBadgeId: 'settings_new_badge_player_comment_swipe_free_dock',
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_panel', 400),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.playerCommentSwipeFreeDock = v; });
                      Toast.ok(v ? '已开启暂停态半展开停靠' : '已切换为全展开/全收起两态吸附');
                    }
                  })
                    .id('settings_player_comment_swipe_free_dock_toggle')
                }
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '大屏分栏视频区比例',
                  subtitle: '三折叠展开态、平板与 PC 宽横屏左右分栏时视频与评论区宽度占比（自动适配与仅宽屏分栏模式下生效；开启上方拖拽开关后，也可在播放页直接左右拖动调节）',
                  valueText: this.wideSplitRatioSummaryText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.openSheet('wideSplitRatio'); }
                })
                  .id('settings_wide_split_ratio_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.uiwindow_split_1x2'),
                  title: '下方双栏评论区比例',
                  subtitle: '折叠屏、平板与 PC 下方双栏时左简介与右评论宽度占比（自动适配中宽视口或优先下方双栏时生效；开启上方拖拽开关后，也可在播放页直接左右拖动调节）',
                  valueText: this.dualSplitRatioSummaryText(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.openSheet('dualSplitRatio'); }
                })
                  .id('settings_dual_split_ratio_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.sun_max'),
                  title: '播放页光感与高级视觉',
                  subtitle: '播放画面控制按钮样式、信息区沉浸光感、通透反色档次、发弹幕与评论发送按钮光感已统一收纳至「高级视觉与光感」',
                  valueText: ((this.cfg.playerControlsImmersive && this.cfg.playerPanelImmersive && this.cfg.danmakuComposeImmersive && this.cfg.commentSendImmersive)
                    ? '播放区光感全开'
                    : ((this.cfg.playerControlsImmersive ? 1 : 0) + (this.cfg.playerPanelImmersive ? 1 : 0) + (this.cfg.danmakuComposeImmersive ? 1 : 0) + (this.cfg.commentSendImmersive ? 1 : 0) > 1
                      ? ('已开 ' + ((this.cfg.playerControlsImmersive ? 1 : 0) + (this.cfg.playerPanelImmersive ? 1 : 0) + (this.cfg.danmakuComposeImmersive ? 1 : 0) + (this.cfg.commentSendImmersive ? 1 : 0)) + ' 项光感')
                      : (this.cfg.playerControlsImmersive
                        ? '画面按钮光感'
                        : (this.cfg.playerPanelImmersive
                          ? '信息区光感'
                          : (this.cfg.danmakuComposeImmersive
                            ? '发弹幕玻璃'
                            : (this.cfg.commentSendImmersive ? '评论按钮光感' : '原始黑色模糊')))))) +
                    (this.cfg.playerGlassTier !== PLAYER_GLASS_TIER_DEFAULT
                      ? (' · ' + playerGlassTierShortLabel(this.cfg.playerGlassTier))
                      : ''),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => {
                    this.stack.pushPathByName('settings_advanced_visual', null);
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.doc_plaintext'),
                  title: '默认展开视频简介',
                  isOn: this.cfg.defaultExpandDesc,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.defaultExpandDesc = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '卡片与信息区样式',
                  subtitle: '选择圆角卡片式（默认）或全局官方方形接续式（首页、动态、我的、设置、播放页简介三连/选集/分段/章节/合集与评论同步生效）',
                  valueText: playerInfoBoxStyleShortLabel(this.cfg.playerInfoBoxStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onTap: () => { this.openSheet('infoBoxStyle'); }
                })
                  .id('settings_player_info_box_style_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_round_rectangle'),
                  title: '详情页信息面板顶部圆角',
                  subtitle: formatPlayerPanelTopRoundedSubtitle(false),
                  isOn: this.cfg.playerPanelTopRounded,
                  showNewBadge: isSettingNewBadgeActive('player_panel_top_rounded', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_player_panel_top_rounded',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerPanelTopRounded = v; });
                    Toast.ok(formatPlayerPanelTopRoundedToast(v));
                  }
                })
                  .id('settings_player_panel_top_rounded_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_stack'),
                  title: '详情页合集显示视频预览',
                  subtitle: '默认在简介页直接展开合集视频横向预览；关闭后改为官方精简横条，点击再展开完整选集列表，减少左滑进评论区时误滑合集',
                  isOn: this.cfg.playerSeasonShowPreview,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerSeasonShowPreview = v; });
                    Toast.ok(v ? '已开启详情页合集视频预览' : '已切换为官方精简合集横条');
                  }
                })
                  .id('settings_player_season_preview_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.music_fill'),
                  title: '详情页显示「发现视频音乐」',
                  subtitle: '默认关闭保持简洁简介页；开启后在合集与标签之间展示识别配乐入口，点击查看曲目详情、搜索原曲与同款配乐视频',
                  isOn: this.cfg.showVideoBgmEntry,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showVideoBgmEntry = v; });
                    Toast.ok(v ? '已开启详情页「发现视频音乐」' : '已关闭详情页「发现视频音乐」');
                  }
                })
                  .id('settings_show_video_bgm_entry_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '详情页默认收起视频章节',
                  subtitle: formatIntroCollapseChaptersSubtitle(this.cfg.playerIntroCollapseChapters, false),
                  isOn: this.cfg.playerIntroCollapseChapters,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroCollapseChapters = v; });
                    Toast.ok(formatIntroCollapseChaptersToast(v));
                  }
                })
                  .id('settings_player_intro_collapse_chapters_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet_square'),
                  title: '详情页默认收起合集·系列与标签',
                  subtitle: formatIntroCollapseChipsSubtitle(this.cfg.playerIntroCollapseChips, false),
                  isOn: this.cfg.playerIntroCollapseChips,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroCollapseChips = v; });
                    Toast.ok(formatIntroCollapseChipsToast(v));
                  }
                })
                  .id('settings_player_intro_collapse_chips_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.square_stack_3d'),
                  title: '详情页合集·系列与标签换行显示',
                  subtitle: formatIntroWrapChipsSubtitle(this.cfg.playerIntroWrapChips, false),
                  isOn: this.cfg.playerIntroWrapChips,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.playerIntroWrapChips = v; });
                    Toast.ok(formatIntroWrapChipsToast(v));
                  }
                })
                  .id('settings_player_intro_wrap_chips_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bookmark'),
                  title: '详情页显示视频标签',
                  subtitle: formatIntroShowVideoTagsSubtitle(this.cfg.showVideoTags, false),
                  isOn: this.cfg.showVideoTags,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showVideoTags = v; });
                    Toast.ok(formatIntroShowVideoTagsToast(v));
                  }
                })
                  .id('settings_show_video_tags_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.square_grid_2x2'),
                  title: '视频页显示相关推荐',
                  subtitle: '关闭后隐藏简介页底部的相关视频列表，专注当前内容',
                  isOn: this.cfg.showRelatedVideos,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showRelatedVideos = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '离线播放下方展开全部离线视频',
                  subtitle: formatOfflinePlayExpandListSubtitle(false),
                  isOn: this.cfg.offlinePlayExpandList,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.offlinePlayExpandList = v; });
                    Toast.ok(formatOfflinePlayExpandListToast(v));
                  }
                })
                  .id('settings_offline_play_expand_list_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.person_2'),
                  title: '显示同时在看人数',
                  isOn: this.cfg.showOnlineWatching,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_panel', 400),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.showOnlineWatching = v; }); }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(
                this.playerInfoBoxStyle,
                this.hdsOn,
                this.highlightAnchor === 'panel_tabs' ||
                  this.highlightAnchor === 'action_bar' ||
                  this.highlightAnchor === 'info_box_style' ||
                  this.highlightAnchor === 'panel_top_rounded' ||
                  this.highlightAnchor === 'season_preview' ||
                  this.highlightAnchor === 'video_bgm' ||
                  this.highlightAnchor === 'intro_collapse_chapters' ||
                  this.highlightAnchor === 'intro_collapse_chips' ||
                  this.highlightAnchor === 'intro_wrap_chips' ||
                  this.highlightAnchor === 'show_video_tags' ||
                  this.highlightAnchor === 'offline_play_list',
                this.winWidthVp
              ))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_panel', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_panel')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_panel', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_panel', n);
                this.recordAnchor('panel_tabs', n);
                this.recordAnchor('action_bar', n);
                this.recordAnchor('info_box_style', n);
                this.recordAnchor('panel_top_rounded', n);
                this.recordAnchor('season_preview', n);
                this.recordAnchor('video_bgm', n);
                this.recordAnchor('intro_collapse_chapters', n);
                this.recordAnchor('intro_collapse_chips', n);
                this.recordAnchor('intro_wrap_chips', n);
                this.recordAnchor('show_video_tags', n);
                this.recordAnchor('offline_play_list', n);
              })
            }

            // 3. 窗口与接续（简洁模式下保留「返回自动小窗」）
            SettingsGroupTitle({
              label: this.simpleSettingsMode ? '小窗' : '窗口与接续',
              entered: this.entered,
              distanceVp: this.cardDist('g_pip', 520)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_pip', n); })

            Column() {
              if (!this.simpleSettingsMode) {
                SettingsToggleRow({
                  icon: $r('sys.symbol.smal_window_playback'),
                  title: '启用应用内悬浮小窗',
                  subtitle: '在播放页与直播间提供可拖曳缩放的应用内小窗入口',
                  isOn: this.cfg.inAppPipEnabled,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_pip', 560),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.inAppPipEnabled = v;
                      if (!v) {
                        c.autoPip = false;
                        if (c.playerSubRoutePlayMode === PLAYER_SUB_ROUTE_PLAY_IN_APP_PIP) {
                          c.playerSubRoutePlayMode = PLAYER_SUB_ROUTE_PLAY_PAUSE;
                        }
                      }
                    });
                  }
                })
                SettingsDivider()
              }
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_on_rectangle'),
                title: '返回自动小窗',
                subtitle: (!this.simpleSettingsMode && !this.cfg.inAppPipEnabled)
                  ? '需先开启上方「启用应用内悬浮小窗」'
                  : '播放中返回时自动切入应用内悬浮小窗',
                isOn: this.cfg.inAppPipEnabled && this.cfg.autoPip,
                disabled: !this.simpleSettingsMode && !this.cfg.inAppPipEnabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_pip', 560),
                onChanged: (v: boolean) => {
                  const hadAutoBgListen: boolean = v && this.cfg.autoBgListenOnLeave;
                  this.save((c: AppSettings) => {
                    c.autoPip = v;
                    if (v) {
                      c.inAppPipEnabled = true;
                      if (c.autoBgListenOnLeave) {
                        c.autoBgListenOnLeave = false;
                      }
                    }
                  });
                  if (hadAutoBgListen) {
                    AvPlayerController.syncBackgroundPlaySetting();
                    Toast.info('已开启返回自动小窗，并自动关闭「后台听视频模式」避免冲突');
                  }
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.dual_view_PIP'),
                title: '跳页进入其他页面时',
                subtitle: playerSubRoutePlayModeSubtitle(
                  this.cfg.playerSubRoutePlayMode,
                  this.cfg.inAppPipEnabled
                ),
                valueText: playerSubRoutePlayModeShortLabel(
                  this.cfg.playerSubRoutePlayMode,
                  this.cfg.inAppPipEnabled
                ),
                showArrow: false,
                showNewBadge: isSettingNewBadgeActive('player_sub_route_play', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_player_sub_route_play',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_pip', 560),
                onTap: () => {
                  this.openSheet('playerSubRoutePlayMode');
                }
              })
                .id('settings_player_sub_route_play_mode')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.play_round_rectangle'),
                title: '小窗播控按钮',
                subtitle: (!this.simpleSettingsMode && !this.cfg.inAppPipEnabled)
                  ? '需先开启上方「启用应用内悬浮小窗」'
                  : '自由选择显示快进/快退、上/下一集与底部时间，或全部关闭保持极简',
                valueText: this.pipControlsValueText(),
                showArrow: false,
                disabled: !this.simpleSettingsMode && !this.cfg.inAppPipEnabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_pip', 560),
                onTap: () => {
                  if (!this.cfg.inAppPipEnabled) {
                    this.save((c: AppSettings) => { c.inAppPipEnabled = true; });
                  }
                  this.openSheet('inAppPipControls');
                }
              })
                .id('settings_pip_controls_row')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.Interconnection_ic_multiscreen_collaboration'),
                  title: '应用接续',
                  subtitle: '跨设备接续播放（手机 / 平板 / 车机流转），接续后从断点续播',
                  isOn: this.cfg.appContinueOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_pip', 560),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.appContinueOn = v; });
                    AppCtx.syncMissionContinueState(v);
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.car_fill'),
                  title: '流转到车机自动切换大屏模式',
                  subtitle: carAutoLargeScreenSubtitle(
                    this.cfg.carAutoLargeScreen,
                    this.carLargeScreenActive,
                    this.carMobilitySource as CarMobilitySource
                  ),
                  isOn: this.cfg.carAutoLargeScreen,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_pip', 560),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.carAutoLargeScreen = v; });
                    CarDisplayMonitor.pollMobilityStatus(false);
                    SafeArea.refreshCarDisplayState(v);
                    Adaptive.refreshFromWindow(true, true);
                    Toast.ok(carAutoLargeScreenToast(v));
                  }
                })
                  .id('settings_car_auto_large_screen_toggle')
              }
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'window_pip', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_pip', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_pip')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_pip', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_pip', n);
              this.recordAnchor('window_pip', n);
            })

            // 4. 画质
            SettingsGroupTitle({
              label: '画质',
              entered: this.entered,
              distanceVp: this.cardDist('g_quality', 680)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_quality', n); })

            Column() {
              if (!this.simpleSettingsMode) {
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_fill'),
                  title: '极速首帧预热（推荐）',
                  subtitle: '点击视频即预热目标画质首分片，开播直接呈现清晰原画，避免低清切高清模糊与卡顿',
                  isOn: this.cfg.smartFastStart,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.smartFastStart = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.hdr'),
                  title: 'HDR 高动态范围播放（含 HDR Vivid）',
                  subtitle: SafeArea.getSupportedHdrFormatLabels().length > 0
                    ? ('原生 AVPlayer 内核支持 HDR Vivid / HDR10 / HLG；当前屏幕支持 ' + SafeArea.getSupportedHdrFormatLabels().join(' / ') + '，Wi-Fi 4K 及以上优先 HDR 真彩与兼容层杜比视界（Profile 8）并开启广色域与峰值提亮')
                    : '原生 AVPlayer 内核支持 HDR Vivid / HDR10 / HLG；当前屏幕未检测到硬件 HDR，开启时仍可手动选择 HDR 真彩 / 兼容层杜比视界并由系统映射为 SDR',
                  isOn: this.cfg.hdrPlayEnabled,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hdrPlayEnabled = v; }); }
                })
                SettingsDivider()
              }
              SettingsLinkRow({
                icon: $r('sys.symbol.hd_square_fill'),
                title: '杜比视界播放策略',
                subtitle: dolbyVisionModeSummarySubtitle(
                  this.cfg.dolbyVisionMode,
                  SafeArea.isDisplayDolbyVisionSupported()
                ),
                valueText: dolbyVisionModeShortLabel(this.cfg.dolbyVisionMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => { this.openSheet('dolbyVisionMode'); }
              })
                .id('settings_dolby_vision_mode_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.paintpalette'),
                title: 'SDR 全彩视频增强（类全彩视频）',
                subtitle: this.sdrFullColorRowSubtitle(),
                valueText: this.sdrFullColorValueText(),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => {
                  this.refreshSdrColorCapabilities(true);
                  this.openSheet('sdrFullColor');
                }
              })
                .id('settings_sdr_full_color_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.wifi'),
                title: 'Wi-Fi 默认分辨率',
                valueText: qualityShortName(this.cfg.wifiQuality),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => { this.openSheet('wifiQn'); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hd_square_fill'),
                  title: '全屏独立默认分辨率',
                  subtitle: '横屏全屏播放时自动切换的清晰度',
                  valueText: this.cfg.fullscreenQuality > 0 ? qualityShortName(this.cfg.fullscreenQuality) : '跟随默认',
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('fsQn'); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.signal'),
                title: '流量默认分辨率',
                valueText: qualityShortName(this.cfg.cellularQuality),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => { this.openSheet('cellQn'); }
              })
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.resolution_video'),
                  title: 'Story 模式分辨率',
                  subtitle: '竖屏连刷页起播与预取优先请求的清晰度档位',
                  valueText: this.cfg.storyQuality > 0 ? qualityShortName(this.cfg.storyQuality) : '跟随默认',
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('storyQn'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hi_waveform_2_square_fill'),
                  title: 'Wi-Fi 默认音质',
                  valueText: optLabel(AUDIO_QN_OPTS, String(this.cfg.wifiAudioQuality)),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('wifiAudio'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.waveform_headphones'),
                  title: '流量默认音质',
                  valueText: optLabel(AUDIO_QN_OPTS, String(this.cfg.cellularAudioQuality)),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('cellAudio'); }
                })
              }
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.dot_radiowaves_left_and_right'),
                title: '直播默认画质',
                valueText: optLabel(LIVE_QN_OPTS, String(this.cfg.liveQuality)),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => { this.openSheet('liveQn'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.speaker_wave_2'),
                title: '直播音量增强',
                subtitle: '自动补偿 B 站直播推流偏小响度并实时防爆音，也可切回原声或固定增益（覆盖直播间、小窗与听直播）',
                valueText: liveAudioBoostShortLabel(this.cfg.liveAudioBoostMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 720),
                onTap: () => { this.openSheet('liveAudioBoost'); }
              })
                .id('settings_player_live_audio_boost')
              if (!this.simpleSettingsMode) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.efficient_video_format'),
                  title: '首选视频编码格式',
                  subtitle: '默认自动（4K / HDR 优先 HEVC 防卡顿，常规清晰度优先 AVC），也可手动指定',
                  valueText: optLabel(CODEC_OPTS, this.cfg.preferVideoCodec),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('codec'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hourglass'),
                  title: '播放器预缓冲时长',
                  subtitle: '弱网可调大至 8–15 秒',
                  valueText: this.cfg.bufferDurationSec + ' 秒',
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('bufDur'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.hd_plus_rectangle'),
                  title: '免登录1080P',
                  subtitle: '未登录时请求 1080P 试看清晰度（try_look），登录后走账号权限',
                  isOn: this.cfg.guest1080p,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.guest1080p = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_2_circlepath'),
                  title: '卡顿自动降清晰度',
                  subtitle: '连续卡顿时自动切换到更低的清晰度',
                  isOn: this.cfg.autoDowngradeStutter,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.autoDowngradeStutter = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.bolt_circle'),
                  title: '流畅优先',
                  subtitle: '低端设备自动优化：停用预抓帧、收紧缓冲、起播最高 720P',
                  valueText: optLabel(SMOOTH_OPTS, this.cfg.smoothPriority),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_quality', 720),
                  onTap: () => { this.openSheet('smooth'); }
                })
              }
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'quality', this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_quality', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_quality')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_quality', 720), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_quality', n);
              this.recordAnchor('quality', n);
            })

            if (!this.simpleSettingsMode) {
              // 4. 引擎与线路
              SettingsGroupTitle({
                label: '引擎与线路',
                entered: this.entered,
                distanceVp: this.cardDist('g_engine', 840)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_engine', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.gearshape'),
                  title: '播放引擎',
                  subtitle: '鸿蒙原生 AVPlayer 内核（支持 HDR Vivid / HDR10 / HLG 硬解，DASH 统一时钟 / 直链兼容 / 自动）',
                  valueText: optLabel(ENGINE_OPTS, this.cfg.playerEngine),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_engine', 880),
                  onTap: () => { this.openSheet('engine'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.link'),
                  title: '播放线路',
                  valueText: optLabel(CDN_OPTS, this.cfg.cdnNode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_engine', 880),
                  onTap: () => { this.openSheet('cdn'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_2_fill'),
                  title: 'BTR 视频加载加速（多线程分片）',
                  subtitle: '开启后全清晰度启用多节点并发预取；Wi-Fi 下 4K / 高码率及倍速播放默认已自动开启轻量多节点加速',
                  isOn: this.cfg.btrEnabled,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_engine', 880),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.btrEnabled = v; });
                    if (v && this.cfg.playerEngine === 'direct_mp4') {
                      Toast.info('当前为直链兼容引擎，切回「自动」或「DASH」后 BTR 加速将生效');
                    }
                  }
                })
                if (this.cfg.btrEnabled) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.square_stack_3d'),
                    title: 'BTR 并发线程数',
                    subtitle: '控制同时并发拉取视频分片的连接数量（移动网络自动收敛防耗流）',
                    valueText: optLabel(BTR_THREAD_OPTS, String(this.cfg.btrThreads)),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_engine', 880),
                    onTap: () => { this.openSheet('btrThreads'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.rectangle_split_3x1'),
                    title: 'BTR 分片大小',
                    subtitle: '单路并发请求的分块字节长度，越小响应越快、越大吞吐越高',
                    valueText: optLabel(BTR_CHUNK_OPTS, String(this.cfg.btrChunkSizeKb)),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_engine', 880),
                    onTap: () => { this.openSheet('btrChunk'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.cloud_and_arrow_down'),
                    title: 'BTR 多节点并发调度',
                    subtitle: '将并发分片轮转分发至多个健康 CDN 镜像节点，规避单节点拥塞与限速',
                    isOn: this.cfg.btrMultiCdn,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_engine', 880),
                    onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.btrMultiCdn = v; }); }
                  })
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.music_note_radiowaves_left_and_right'),
                  title: '音频不跟随 CDN 设置',
                  isOn: this.cfg.audioIgnoreCdn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_engine', 880),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.audioIgnoreCdn = v; }); }
                })
                SettingsDivider()
                SettingsSplitToggleRow({
                  icon: $r('sys.symbol.signal_5g'),
                  title: 'B站定向流量支持',
                  subtitle: this.directTrafficSubtitle(),
                  isOn: this.cfg.biliDirectTraffic,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_engine', 880),
                  onTap: () => {
                    this.refreshNetworkStatus();
                    this.openSheet('directTraffic');
                    void this.refreshOperatorWallInfo();
                  },
                  onChanged: (v: boolean) => {
                    this.toggleDirectTraffic(v);
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'engine_cdn', this.winWidthVp))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_engine', 880), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_engine')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_engine', 880), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_engine', n);
                this.recordAnchor('engine_cdn', n);
              })
            }

            if (this.simpleSettingsMode) {
              SettingsSimpleModeExpandBar({
                hintText: '当前处于简洁模式，已隐藏全屏排版、编码、缓冲与线路等进阶项',
                playerInfoBoxStyle: this.playerInfoBoxStyle,
                winWidthVp: this.winWidthVp,
                onSwitchFullMode: () => {
                  this.simpleSettingsMode = false;
                  this.save((c: AppSettings) => {
                    c.simpleSettingsMode = false;
                  });
                  Toast.ok('已切换至完整模式，展开全部播放设置');
                }
              })
                .id('player_expand_full_mode_bar')
            }

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .onScrollStop(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .edgeEffect(EdgeEffect.Spring)
      .backgroundColor(Tokens.bg)
      .bindSheet($$this.sheetOpen, this.playerSheet(), Mat.sheetOpts(this.hdsOn,
        this.sheetKind === 'storyRail' ? '88%' : SheetSize.FIT_CONTENT, () => {
        this.sheetOpen = false;
      }))

      PlayerActionBarSheetHost({
        open: $actionBarSheetOpen,
        hdsOn: this.hdsOn,
        showMoreSettingsLink: false,
        buildSheetOpts: () => Mat.sheetOpts(this.hdsOn, '78%', () => {
          this.actionBarSheetOpen = false;
        })
      })
      }
      .width('100%')
      .height('100%')
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
      this.refreshNetworkStatus();
      this.refreshSdrColorCapabilities(false);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
