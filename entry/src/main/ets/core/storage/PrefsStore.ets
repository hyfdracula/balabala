import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { AiSummaryItem, OfflineCacheItem, SavedAccountEntry, VideoCardItem, VideoNoteItem } from '../../common/Types';
import { Haptics } from '../../common/Haptics';
import { MOTION_CLASSIC, MOTION_VIVID } from '../../common/Motion';
import { THEME_AUTO } from '../../common/Theme';
import { defaultSponsorActions } from '../api/SponsorBlockApi';

const STORE_NAME: string = 'balabala_cfg';
const SETTINGS_JSON_KEY: string = 'app_settings_v2';

export interface BlockedUpEntry {
  mid: number;
  name: string;
}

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
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedZones: string[];
  onlyZones: string[];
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
    onlyUps: [],
    blockedKeywords: [],
    onlyKeywords: [],
    blockedZones: [],
    onlyZones: [],
    activeProfileId: '',
    savedProfiles: []
  };
}

export interface AppSettings {
  // 外观
  themeMode: string; // 'auto' | 'light' | 'dark'
  accentId: string;
  hdsOn: boolean;
  materialQuality: string; // 'exquisite' | 'soft' | 'smooth'
  motionMode: string; // 'vivid' | 'classic'
  itemEnterAnim: string; // 'scale' | 'glow' | 'float'
  homeLayout: string; // 'list' | 'grid2' | 'grid3' | 'large'
  homeColumns: number; // 1 | 2 | 3
  dockWidth: string; // 'auto' | 'standard' | 'compact' | 'mini'
  dockLayout: string; // 'center' | 'split'
  dockAutoHide: boolean;
  haptics: boolean;
  likeHaptics: boolean;
  tripleHoldHaptics: boolean;
  appIcon: string; // '' (默认) | 'tv_pink' (小电视)

  // 播放行为与窗口接续
  bgPlay: boolean;
  autoPlayOnEnter: boolean;
  storyAutoVertical: boolean;
  cellularWarn: boolean;
  dataSaverReadMode: boolean;
  defaultVideoTab: string; // 'intro' | 'comments' | 'related' | 'ai'
  infoPanelTabs: string[]; // subset & order of ['comments', 'related', 'ai']
  autoRotatePlayer: boolean;
  exitFullscreenOnComplete: boolean;
  lockAspectRatio: boolean;
  savedAspectRatio: string; // 'fit' | 'fill' | 'stretch'
  autoPlayNext: boolean;
  autoPip: boolean;
  reduceMotion: boolean;
  appContinueOn: boolean;

  // 画质、引擎与线路
  defaultQuality: number; // 兼容旧字段（同步 wifiQuality）
  wifiQuality: number; // 120 | 116 | 112 | 80 | 64 | 32
  cellularQuality: number; // 116 | 80 | 64 | 32 | 16
  storyQuality: number; // 80 | 64 | 32 | 16
  guest1080p: boolean;
  autoDowngradeStutter: boolean;
  smoothPriority: string; // 'auto' | 'on' | 'off'
  playerEngine: string; // 'auto' | 'dash_mpd' | 'direct_mp4'
  cdnNode: string; // 'auto' | 'mcdn' | 'ali' | 'tx' | 'hw' | 'bd'
  audioIgnoreCdn: boolean;
  biliDirectTraffic: boolean;

  // 手势操控
  gesturePreset: string; // 'bili' | 'youtube' | 'minimal' | 'custom'
  doubleTapAction: string; // 'play_pause' | 'seek_10' | 'none'
  slideSeekOn: boolean;
  slideSeekRange: string; // 'full' | '60' | '90' | '180'
  verticalGestureMode: string; // 'left_bright_right_vol' | 'left_vol_right_bright' | 'off'
  leftSlideBrightness: boolean;
  rightSlideVolume: boolean;
  centerPlayBtn: boolean;
  hiddenBottomProgress: boolean;
  longPressBoostOn: boolean;
  longPressSpeed: number; // 1.5 | 2.0 | 3.0
  longPressDelayMs: number; // 300 | 500 | 800
  pinchZoomOn: boolean;
  pinchZoomMode: string; // 'free' | 'piliplus'
  smartGripOn: boolean;

  // 空降助手
  sponsorBlockOn: boolean;
  sponsorAutoSkip: boolean;
  sponsorActions: Record<string, string>;

  // 首页与筛选
  useAppRcmd: boolean;
  rcmdUseSearchHistory: boolean;
  enterAutoRefresh: boolean;
  immersiveCoverOn: boolean;
  immersiveCoverAutoPlay: boolean;
  storyEntryOn: boolean;
  swapSearchStoryBtn: boolean;
  homeFilter: HomeFilterConfig;

  // 动态与评论
  dynShowUpBar: boolean;
  blockGoodsDyn: boolean;
  blockGoodsComment: boolean;

  // 搜索与过滤
  hideSearchDiscover: boolean;
  hideSearchHot: boolean;
  searchBtnDirect: boolean;

  // AI 总结与转写模型
  aiSummaryOn: boolean;
  aiProvider: string; // 'deepseek' | 'bailian' | 'siliconflow' | 'zhipu' | 'custom'
  aiBaseUrl: string;
  aiModel: string;
  aiApiKey: string;
  asrEnabled: boolean;
  asrProvider: string; // 'siliconflow' | 'openai' | 'bailian' | 'custom'
  asrBaseUrl: string;
  asrModel: string;
  asrApiKey: string;

  // 通用（不含云空间）
  openBiliLinks: boolean;
  wifiOnlyDownload: boolean;
  defaultCacheQuality: number; // 0 不指定 | 80 | 64 | 32
  showVipBadge: boolean;

  // 弹幕（对齐 PiliPlus 完整弹幕过滤与合并）
  danmakuOn: boolean;
  danmakuOpacity: number;
  danmakuFontScale: number;
  danmakuArea: number;
  danmakuSpeed: number;
  danmakuBlockScroll: boolean;
  danmakuBlockTop: boolean;
  danmakuBlockBottom: boolean;
  danmakuBlockColor: boolean;
  danmakuMergeDup: boolean;
  danmakuBlockedWords: string[];

  // 字幕、播放循环与隐私（对齐 PiliPlus）
  subtitleOn: boolean;
  subtitleFontSize: number;
  playLoopMode: string; // 'pause' | 'single' | 'list' | 'reverse'
  incognitoMode: boolean; // 无痕模式：播放视频不上报历史记录与心跳
  guestRcmdMode: boolean; // 游客推荐模式：首页推荐视为未登录拉取
  skipBangumiOpEd: boolean; // 自动跳过番剧片头片尾
}

export function defaultAppSettings(): AppSettings {
  const s: AppSettings = {
    themeMode: THEME_AUTO,
    accentId: 'pink',
    hdsOn: true,
    materialQuality: 'exquisite',
    motionMode: MOTION_VIVID,
    itemEnterAnim: 'scale',
    homeLayout: 'grid2',
    homeColumns: 2,
    dockWidth: 'auto',
    dockLayout: 'center',
    dockAutoHide: false,
    haptics: true,
    likeHaptics: true,
    tripleHoldHaptics: true,
    appIcon: '',

    bgPlay: true,
    autoPlayOnEnter: true,
    storyAutoVertical: true,
    cellularWarn: false,
    dataSaverReadMode: false,
    defaultVideoTab: 'intro',
    infoPanelTabs: ['comments', 'ai'],
    autoRotatePlayer: false,
    exitFullscreenOnComplete: false,
    lockAspectRatio: false,
    savedAspectRatio: 'fit',
    autoPlayNext: true,
    autoPip: false,
    reduceMotion: false,
    appContinueOn: true,

    defaultQuality: 80,
    wifiQuality: 120,
    cellularQuality: 80,
    storyQuality: 32,
    guest1080p: true,
    autoDowngradeStutter: true,
    smoothPriority: 'auto',
    playerEngine: 'auto',
    cdnNode: 'auto',
    audioIgnoreCdn: false,
    biliDirectTraffic: false,

    gesturePreset: 'bili',
    doubleTapAction: 'play_pause',
    slideSeekOn: true,
    slideSeekRange: 'full',
    verticalGestureMode: 'left_bright_right_vol',
    leftSlideBrightness: true,
    rightSlideVolume: true,
    centerPlayBtn: true,
    hiddenBottomProgress: true,
    longPressBoostOn: true,
    longPressSpeed: 2.0,
    longPressDelayMs: 500,
    pinchZoomOn: true,
    pinchZoomMode: 'free',
    smartGripOn: false,

    sponsorBlockOn: true,
    sponsorAutoSkip: true,
    sponsorActions: defaultSponsorActions(),

    useAppRcmd: false,
    rcmdUseSearchHistory: true,
    enterAutoRefresh: false,
    immersiveCoverOn: false,
    immersiveCoverAutoPlay: false,
    storyEntryOn: false,
    swapSearchStoryBtn: false,
    homeFilter: defaultHomeFilterConfig(),

    dynShowUpBar: true,
    blockGoodsDyn: false,
    blockGoodsComment: false,

    hideSearchDiscover: false,
    hideSearchHot: false,
    searchBtnDirect: false,

    aiSummaryOn: true,
    aiProvider: 'deepseek',
    aiBaseUrl: 'https://api.deepseek.com',
    aiModel: 'deepseek-chat',
    aiApiKey: '',
    asrEnabled: false,
    asrProvider: 'siliconflow',
    asrBaseUrl: 'https://api.siliconflow.cn/v1',
    asrModel: 'FunAudioLLM/SenseVoiceSmall',
    asrApiKey: '',

    openBiliLinks: true,
    wifiOnlyDownload: true,
    defaultCacheQuality: 0,
    showVipBadge: true,

    danmakuOn: true,
    danmakuOpacity: 0.85,
    danmakuFontScale: 1.0,
    danmakuArea: 0.5,
    danmakuSpeed: 1.0,
    danmakuBlockScroll: false,
    danmakuBlockTop: false,
    danmakuBlockBottom: false,
    danmakuBlockColor: false,
    danmakuMergeDup: true,
    danmakuBlockedWords: [],

    subtitleOn: true,
    subtitleFontSize: 14,
    playLoopMode: 'list',
    incognitoMode: false,
    guestRcmdMode: false,
    skipBangumiOpEd: true
  };
  return s;
}

export function applyGesturePresetTo(cfg: AppSettings, preset: string): void {
  cfg.gesturePreset = preset;
  if (preset === 'bili') {
    cfg.doubleTapAction = 'play_pause';
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = 'full';
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 500;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'free';
  } else if (preset === 'youtube') {
    cfg.doubleTapAction = 'seek_10';
    cfg.slideSeekOn = true;
    cfg.slideSeekRange = '90';
    cfg.verticalGestureMode = 'left_bright_right_vol';
    cfg.leftSlideBrightness = true;
    cfg.rightSlideVolume = true;
    cfg.centerPlayBtn = true;
    cfg.hiddenBottomProgress = true;
    cfg.longPressBoostOn = true;
    cfg.longPressSpeed = 2.0;
    cfg.longPressDelayMs = 300;
    cfg.pinchZoomOn = true;
    cfg.pinchZoomMode = 'piliplus';
  } else if (preset === 'minimal') {
    cfg.doubleTapAction = 'play_pause';
    cfg.slideSeekOn = false;
    cfg.verticalGestureMode = 'off';
    cfg.leftSlideBrightness = false;
    cfg.rightSlideVolume = false;
    cfg.centerPlayBtn = false;
    cfg.hiddenBottomProgress = false;
    cfg.longPressBoostOn = false;
    cfg.pinchZoomOn = false;
  }
}

/**
 * 持久化存储中心（@ohos.data.preferences）：
 * 统一管理设置项、登录凭据 Cookie、首页冷启动快照、搜索历史、断点续播、屏蔽词、AI 总结、视频笔记与离线缓存索引。
 */
export class PrefsStore {
  private static pref: preferences.Preferences | null = null;
  private static cachedSettings: AppSettings = defaultAppSettings();

  static init(ctx: common.UIAbilityContext): void {
    try {
      PrefsStore.pref = preferences.getPreferencesSync(ctx, { name: STORE_NAME });
      PrefsStore.cachedSettings = PrefsStore.loadSettingsFromDisk();
    } catch (_e) {
      PrefsStore.pref = null;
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
        out.accentId = mergeStr('accentId', def.accentId);
        out.materialQuality = mergeStr('materialQuality', def.materialQuality);
        out.hdsOn = out.materialQuality !== 'smooth' && mergeBool('hdsOn', def.hdsOn);
        out.reduceMotion = mergeBool('reduceMotion', def.reduceMotion);
        out.motionMode = out.reduceMotion ? MOTION_CLASSIC : mergeStr('motionMode', def.motionMode);
        out.itemEnterAnim = mergeStr('itemEnterAnim', def.itemEnterAnim);
        out.homeLayout = mergeStr('homeLayout', def.homeLayout);
        out.homeColumns = out.homeLayout === 'grid3' ? 3 : (out.homeLayout === 'grid2' ? 2 : 1);
        out.dockWidth = mergeStr('dockWidth', def.dockWidth);
        out.dockLayout = mergeStr('dockLayout', def.dockLayout);
        out.dockAutoHide = mergeBool('dockAutoHide', def.dockAutoHide);
        out.haptics = mergeBool('haptics', def.haptics);
        out.likeHaptics = mergeBool('likeHaptics', def.likeHaptics);
        out.tripleHoldHaptics = mergeBool('tripleHoldHaptics', def.tripleHoldHaptics);
        out.appIcon = mergeStr('appIcon', def.appIcon);

        out.bgPlay = mergeBool('bgPlay', def.bgPlay);
        out.autoPlayOnEnter = mergeBool('autoPlayOnEnter', def.autoPlayOnEnter);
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
        out.exitFullscreenOnComplete = mergeBool('exitFullscreenOnComplete', def.exitFullscreenOnComplete);
        out.lockAspectRatio = mergeBool('lockAspectRatio', def.lockAspectRatio);
        out.savedAspectRatio = mergeStr('savedAspectRatio', def.savedAspectRatio);
        out.autoPlayNext = mergeBool('autoPlayNext', def.autoPlayNext);
        out.autoPip = mergeBool('autoPip', def.autoPip);
        out.appContinueOn = mergeBool('appContinueOn', def.appContinueOn);

        out.wifiQuality = mergeNum('wifiQuality', def.wifiQuality);
        out.defaultQuality = mergeNum('defaultQuality', out.wifiQuality);
        out.cellularQuality = mergeNum('cellularQuality', def.cellularQuality);
        out.storyQuality = mergeNum('storyQuality', def.storyQuality);
        out.guest1080p = mergeBool('guest1080p', def.guest1080p);
        out.autoDowngradeStutter = mergeBool('autoDowngradeStutter', def.autoDowngradeStutter);
        out.smoothPriority = mergeStr('smoothPriority', def.smoothPriority);
        out.playerEngine = mergeStr('playerEngine', def.playerEngine);
        out.cdnNode = mergeStr('cdnNode', def.cdnNode);
        out.audioIgnoreCdn = mergeBool('audioIgnoreCdn', def.audioIgnoreCdn);
        out.biliDirectTraffic = mergeBool('biliDirectTraffic', def.biliDirectTraffic);

        out.gesturePreset = mergeStr('gesturePreset', def.gesturePreset);
        out.doubleTapAction = mergeStr('doubleTapAction', def.doubleTapAction);
        out.slideSeekOn = mergeBool('slideSeekOn', def.slideSeekOn);
        out.slideSeekRange = mergeStr('slideSeekRange', def.slideSeekRange);
        out.verticalGestureMode = mergeStr('verticalGestureMode', def.verticalGestureMode);
        out.leftSlideBrightness = mergeBool('leftSlideBrightness', def.leftSlideBrightness);
        out.rightSlideVolume = mergeBool('rightSlideVolume', def.rightSlideVolume);
        out.centerPlayBtn = mergeBool('centerPlayBtn', def.centerPlayBtn);
        out.hiddenBottomProgress = mergeBool('hiddenBottomProgress', def.hiddenBottomProgress);
        out.longPressBoostOn = mergeBool('longPressBoostOn', def.longPressBoostOn);
        out.longPressSpeed = mergeNum('longPressSpeed', def.longPressSpeed);
        out.longPressDelayMs = mergeNum('longPressDelayMs', def.longPressDelayMs);
        out.pinchZoomOn = mergeBool('pinchZoomOn', def.pinchZoomOn);
        out.pinchZoomMode = mergeStr('pinchZoomMode', def.pinchZoomMode);
        out.smartGripOn = mergeBool('smartGripOn', def.smartGripOn);

        out.sponsorBlockOn = mergeBool('sponsorBlockOn', def.sponsorBlockOn);
        out.sponsorAutoSkip = mergeBool('sponsorAutoSkip', def.sponsorAutoSkip);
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
        out.rcmdUseSearchHistory = mergeBool('rcmdUseSearchHistory', def.rcmdUseSearchHistory);
        out.enterAutoRefresh = mergeBool('enterAutoRefresh', def.enterAutoRefresh);
        out.immersiveCoverOn = mergeBool('immersiveCoverOn', def.immersiveCoverOn);
        out.immersiveCoverAutoPlay = mergeBool('immersiveCoverAutoPlay', def.immersiveCoverAutoPlay);
        out.storyEntryOn = mergeBool('storyEntryOn', def.storyEntryOn);
        out.swapSearchStoryBtn = mergeBool('swapSearchStoryBtn', def.swapSearchStoryBtn);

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
            onlyUps: Array.isArray(fObj.onlyUps) ? fObj.onlyUps : [],
            blockedKeywords: Array.isArray(fObj.blockedKeywords) ? fObj.blockedKeywords : [],
            onlyKeywords: Array.isArray(fObj.onlyKeywords) ? fObj.onlyKeywords : [],
            blockedZones: Array.isArray(fObj.blockedZones) ? fObj.blockedZones : [],
            onlyZones: Array.isArray(fObj.onlyZones) ? fObj.onlyZones : [],
            activeProfileId: typeof fObj.activeProfileId === 'string' ? fObj.activeProfileId : '',
            savedProfiles: Array.isArray(fObj.savedProfiles) ? fObj.savedProfiles : []
          };
        }

        out.dynShowUpBar = mergeBool('dynShowUpBar', def.dynShowUpBar);
        out.blockGoodsDyn = mergeBool('blockGoodsDyn', def.blockGoodsDyn);
        out.blockGoodsComment = mergeBool('blockGoodsComment', def.blockGoodsComment);

        out.hideSearchDiscover = mergeBool('hideSearchDiscover', def.hideSearchDiscover);
        out.hideSearchHot = mergeBool('hideSearchHot', def.hideSearchHot);
        out.searchBtnDirect = mergeBool('searchBtnDirect', def.searchBtnDirect);

        out.aiSummaryOn = mergeBool('aiSummaryOn', def.aiSummaryOn);
        out.aiProvider = mergeStr('aiProvider', def.aiProvider);
        out.aiBaseUrl = mergeStr('aiBaseUrl', def.aiBaseUrl);
        out.aiModel = mergeStr('aiModel', def.aiModel);
        out.aiApiKey = mergeStr('aiApiKey', def.aiApiKey);
        out.asrEnabled = mergeBool('asrEnabled', def.asrEnabled);
        out.asrProvider = mergeStr('asrProvider', def.asrProvider);
        out.asrBaseUrl = mergeStr('asrBaseUrl', def.asrBaseUrl);
        out.asrModel = mergeStr('asrModel', def.asrModel);
        out.asrApiKey = mergeStr('asrApiKey', def.asrApiKey);

        out.openBiliLinks = mergeBool('openBiliLinks', def.openBiliLinks);
        out.wifiOnlyDownload = mergeBool('wifiOnlyDownload', def.wifiOnlyDownload);
        out.defaultCacheQuality = mergeNum('defaultCacheQuality', def.defaultCacheQuality);
        out.showVipBadge = mergeBool('showVipBadge', def.showVipBadge);

        out.danmakuOn = mergeBool('danmakuOn', def.danmakuOn);
        out.danmakuOpacity = mergeNum('danmakuOpacity', def.danmakuOpacity);
        out.danmakuFontScale = mergeNum('danmakuFontScale', def.danmakuFontScale);
        out.danmakuArea = mergeNum('danmakuArea', def.danmakuArea);
        out.danmakuSpeed = mergeNum('danmakuSpeed', def.danmakuSpeed);
        out.danmakuBlockScroll = mergeBool('danmakuBlockScroll', def.danmakuBlockScroll);
        out.danmakuBlockTop = mergeBool('danmakuBlockTop', def.danmakuBlockTop);
        out.danmakuBlockBottom = mergeBool('danmakuBlockBottom', def.danmakuBlockBottom);
        out.danmakuBlockColor = mergeBool('danmakuBlockColor', def.danmakuBlockColor);
        out.danmakuMergeDup = mergeBool('danmakuMergeDup', def.danmakuMergeDup);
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

        out.subtitleOn = mergeBool('subtitleOn', def.subtitleOn);
        out.subtitleFontSize = mergeNum('subtitleFontSize', def.subtitleFontSize);
        out.playLoopMode = mergeStr('playLoopMode', def.playLoopMode);
        out.incognitoMode = mergeBool('incognitoMode', def.incognitoMode);
        out.guestRcmdMode = mergeBool('guestRcmdMode', def.guestRcmdMode);
        out.skipBangumiOpEd = mergeBool('skipBangumiOpEd', def.skipBangumiOpEd);
        return out;
      } catch (_e) {
      }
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

  static saveSettings(next: AppSettings): void {
    next.hdsOn = next.materialQuality !== 'smooth';
    next.homeColumns = next.homeLayout === 'grid3' ? 3 : (next.homeLayout === 'grid2' ? 2 : 1);
    next.defaultQuality = next.wifiQuality;
    next.motionMode = next.reduceMotion ? MOTION_CLASSIC : next.motionMode;
    PrefsStore.cachedSettings = next;
    PrefsStore.putStr(SETTINGS_JSON_KEY, JSON.stringify(next));
    PrefsStore.syncRuntimeAppStorage(next);
  }

  /** 将全部影响全局 UI 的设置实时广播至 AppStorage，免重启秒生效 */
  static syncRuntimeAppStorage(cfg: AppSettings): void {
    Haptics.enabled = cfg.haptics;
    AppStorage.setOrCreate('hdsOn', cfg.hdsOn);
    AppStorage.setOrCreate('materialQuality', cfg.materialQuality);
    AppStorage.setOrCreate('motionMode', cfg.motionMode);
    AppStorage.setOrCreate('itemEnterAnim', cfg.itemEnterAnim);
    AppStorage.setOrCreate('homeLayout', cfg.homeLayout);
    AppStorage.setOrCreate('homeColumns', cfg.homeColumns);
    AppStorage.setOrCreate('dockWidth', cfg.dockWidth);
    AppStorage.setOrCreate('dockLayout', cfg.dockLayout);
    AppStorage.setOrCreate('dockAutoHide', cfg.dockAutoHide);
    AppStorage.setOrCreate('storyEntryOn', cfg.storyEntryOn);
    AppStorage.setOrCreate('swapSearchStoryBtn', cfg.swapSearchStoryBtn);
    AppStorage.setOrCreate('immersiveCoverOn', cfg.immersiveCoverOn);
    AppStorage.setOrCreate('immersiveCoverAutoPlay', cfg.immersiveCoverAutoPlay);
    AppStorage.setOrCreate('dynShowUpBar', cfg.dynShowUpBar);
    AppStorage.setOrCreate('showVipBadge', cfg.showVipBadge);
    AppStorage.setOrCreate('settingsRev', Date.now());
  }

  // ===================== Cookie & WBI =====================

  static loadCookiesMap(): Map<string, string> {
    const map: Map<string, string> = new Map<string, string>();
    const raw: string = PrefsStore.getStr('bili_cookies', '');
    if (raw === '') {
      return map;
    }
    try {
      const obj = JSON.parse(raw) as Record<string, string>;
      const keys: string[] = Object.keys(obj);
      for (let i = 0; i < keys.length; i++) {
        const k: string = keys[i];
        const v: string = obj[k];
        if (typeof v === 'string' && v !== '') {
          map.set(k, v);
        }
      }
    } catch (_e) {
    }
    return map;
  }

  static saveCookiesMap(map: Map<string, string>): void {
    const obj: Record<string, string> = {};
    map.forEach((v: string, k: string) => {
      if (v !== '') {
        obj[k] = v;
      }
    });
    PrefsStore.putStr('bili_cookies', JSON.stringify(obj));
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

  static loadHomeSnapshot(): VideoCardItem[] {
    const raw: string = PrefsStore.getStr('home_rcmd_snap', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as VideoCardItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static saveHomeSnapshot(items: VideoCardItem[]): void {
    const trimmed: VideoCardItem[] = items.slice(0, 24);
    PrefsStore.putStr('home_rcmd_snap', JSON.stringify(trimmed));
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

  // ===================== 本地断点续播 =====================

  static loadProgressSec(bvid: string): number {
    const raw: string = PrefsStore.getStr('watch_progress', '');
    if (raw === '' || bvid === '') {
      return 0;
    }
    try {
      const map = JSON.parse(raw) as Record<string, number>;
      const v: number | undefined = map[bvid];
      return v !== undefined && Number.isFinite(v) ? v : 0;
    } catch (_e) {
      return 0;
    }
  }

  static saveProgressSec(bvid: string, sec: number): void {
    if (bvid === '' || !Number.isFinite(sec)) {
      return;
    }
    const raw: string = PrefsStore.getStr('watch_progress', '');
    let map: Record<string, number> = {};
    if (raw !== '') {
      try {
        map = JSON.parse(raw) as Record<string, number>;
      } catch (_e) {
        map = {};
      }
    }
    const cleanSec: number = Math.max(0, Math.floor(sec));
    map[bvid] = cleanSec;
    const keys: string[] = Object.keys(map);
    if (keys.length > 200) {
      const trimmed: Record<string, number> = {};
      for (let i = keys.length - 150; i < keys.length; i++) {
        trimmed[keys[i]] = map[keys[i]];
      }
      map = trimmed;
    }
    PrefsStore.putStr('watch_progress', JSON.stringify(map));

    // 同步更新本地「继续观看」列表中对应视频的进度条
    const hist: VideoCardItem[] = PrefsStore.loadLocalHistory();
    let histChanged: boolean = false;
    for (let i = 0; i < hist.length; i++) {
      if (hist[i].bvid === bvid) {
        hist[i].progressSec = cleanSec;
        histChanged = true;
        break;
      }
    }
    if (histChanged) {
      PrefsStore.putStr('local_history', JSON.stringify(hist));
    }
  }

  // ===================== 本地观看历史兜底（游客模式也有继续观看） =====================

  static loadLocalHistory(): VideoCardItem[] {
    const raw: string = PrefsStore.getStr('local_history', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as VideoCardItem[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
  }

  static pushLocalHistory(item: VideoCardItem): void {
    if (PrefsStore.settings().incognitoMode) {
      return;
    }
    const list: VideoCardItem[] = PrefsStore.loadLocalHistory();
    const next: VideoCardItem[] = [item];
    for (let i = 0; i < list.length && next.length < 40; i++) {
      if (list[i].bvid !== item.bvid) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr('local_history', JSON.stringify(next));
  }

  static deleteLocalHistoryItem(bvid: string): void {
    const next: VideoCardItem[] = PrefsStore.loadLocalHistory().filter((v: VideoCardItem) => v.bvid !== bvid);
    PrefsStore.putStr('local_history', JSON.stringify(next));
  }

  static clearLocalHistory(): void {
    PrefsStore.putStr('local_history', '[]');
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

  static deleteOfflineCache(bvid: string, cid: number): OfflineCacheItem[] {
    const list: OfflineCacheItem[] = PrefsStore.loadOfflineCaches()
      .filter((c: OfflineCacheItem) => !(c.bvid === bvid && c.cid === cid));
    PrefsStore.putStr('offline_caches', JSON.stringify(list));
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    return list;
  }

  // ===================== 多账号保存与配置 JSON 导入导出 =====================

  static loadSavedAccounts(): SavedAccountEntry[] {
    const raw: string = PrefsStore.getStr('saved_accounts_v1', '');
    if (raw === '') {
      return [];
    }
    try {
      const arr = JSON.parse(raw) as SavedAccountEntry[];
      return Array.isArray(arr) ? arr : [];
    } catch (_e) {
      return [];
    }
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
    PrefsStore.putStr('saved_accounts_v1', JSON.stringify(next));
    return next;
  }

  static removeAccountEntry(mid: number): SavedAccountEntry[] {
    const next: SavedAccountEntry[] = PrefsStore.loadSavedAccounts().filter((a: SavedAccountEntry) => a.mid !== mid);
    PrefsStore.putStr('saved_accounts_v1', JSON.stringify(next));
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
      PrefsStore.putStr(SETTINGS_JSON_KEY, clean);
      PrefsStore.cachedSettings = PrefsStore.loadSettingsFromDisk();
      PrefsStore.syncRuntimeAppStorage(PrefsStore.cachedSettings);
      return true;
    } catch (_e) {
      return false;
    }
  }
}
