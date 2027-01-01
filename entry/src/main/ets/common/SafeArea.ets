import preferences from '@ohos.data.preferences';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo, settings } from '@kit.BasicServicesKit';
import { display, KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { colorSpaceManager, hdrCapability } from '@kit.ArkGraphics2D';
import { videoProcessing } from '@kit.MediaKit';
import { sensor } from '@kit.SensorServiceKit';
import { AppCtx } from './AppCtx';
import {
  AppBaselineOrientationKind,
  LOCK_NON_PLAYER_PORTRAIT_DEFAULT,
  normalizeLockNonPlayerPortrait,
  resolveNonPlayerOrientationKind,
  shouldReconcileNonPlayerOrientation
} from './AppOrientationPolicy';
import { CarDisplayMonitor } from './CarDisplayMonitor';
import {
  CarDisplayState,
  evaluateCarDisplayState,
  inactiveCarDisplayState,
  resolveLargeScreenFormFactor,
  shouldAutoExpandCarWindow
} from './CarDisplayPolicy';
import { DiagLog } from './DiagLog';
import { DisplayScale } from './DisplayScale';
import { detectGravityOrientation, GravityOrientation } from './GravityOrientation';
import {
  FREE_WINDOW_DECOR_HEIGHT_VP,
  FreeWindowFullscreenAction,
  FreeWindowFullscreenTracker,
  FreeWindowInsetsResult,
  FreeWindowStatusCodes,
  PC_IMMERSIVE_TITLE_BAR_DEFAULT,
  clampFreeWindowDecorHeightVp,
  resolveFreeWindowInsetsVp,
  resolveFreeWindowMode,
  resolveTitleButtonRightReserveVp,
  shouldHideFreeWindowDecor
} from './FreeWindowPolicy';
import { KeepScreenOnCoordinator } from './KeepScreenOnGuard';
import {
  LandscapeMultiWindowCoordinator,
  LandscapeMultiWindowWindowState,
  resolveLandscapeMultiWindowTarget,
  shouldEnableLandscapeMultiWindow,
  shouldDeferLandscapeMultiWindowDisable,
  shouldForceLandscapeMultiWindowSync
} from './LandscapeMultiWindowGuard';
import {
  ScreenBrightnessResolveResult,
  WindowBrightnessTracker,
  clampWindowBrightnessLevel,
  resolveScreenBrightnessDetail
} from './ScreenBrightnessRules';
import { isMultiWindowStatusCode, WindowStatusCache } from './WindowStatusCache';
import {
  PREFS_FLUSH_BUSY_DEFER_MS,
  shouldDeferPrefsFlushForBusyUi
} from './ScrollPerfRules';
import { StorageKeys } from './StorageKeys';
import { extractDisplayColorSpaceLabels } from '../core/player/VideoColorRules';
import {
  SafeTopInsetResult,
  SystemBarVisibilityState,
  resolveRestoredTopInsetVp,
  resolveSafeTopInsets,
  resolveSystemBarVisibility
} from '../feature/player/PlayerStatusBarPolicy';

const INSET_PREF_STORE: string = 'balabala_cfg';
const GRAVITY_SAMPLE_INTERVAL_NS: number = 100000000; // 100ms (10Hz)
const GRAVITY_STABLE_DEBOUNCE_MS: number = 320;

export type DeviceGravityOrient = GravityOrientation;

/** 窗口坐标系（vp）下的单个物理挖孔矩形。 */
export interface CutoutRectVp {
  left: number;
  top: number;
  width: number;
  height: number;
}

/** 当前窗口四侧物理挖孔快照（vp，原点为当前窗口左上角；无挖孔侧宽高为 0）。 */
export interface WindowCutoutSnapshot {
  winW: number;
  winH: number;
  top: CutoutRectVp;
  right: CutoutRectVp;
  left: CutoutRectVp;
  bottom: CutoutRectVp;
}

export function emptyCutoutRect(): CutoutRectVp {
  return { left: 0, top: 0, width: 0, height: 0 };
}

function hasCutoutRect(r: CutoutRectVp): boolean {
  return Number.isFinite(r.width) && Number.isFinite(r.height) && r.width > 0 && r.height > 0;
}

function formatCutoutRect(r: CutoutRectVp): string {
  if (!hasCutoutRect(r)) {
    return '0,0,0,0';
  }
  const l: number = Number.isFinite(r.left) ? Math.max(0, Math.floor(r.left)) : 0;
  const t: number = Number.isFinite(r.top) ? Math.max(0, Math.floor(r.top)) : 0;
  const w: number = Math.max(0, Math.ceil(r.width));
  const h: number = Math.max(0, Math.ceil(r.height));
  return l + ',' + t + ',' + w + ',' + h;
}

function parseCutoutRectToken(tok: string): CutoutRectVp {
  const parts: string[] = tok.split(',');
  if (parts.length !== 4) {
    return emptyCutoutRect();
  }
  const l: number = Number(parts[0]);
  const t: number = Number(parts[1]);
  const w: number = Number(parts[2]);
  const h: number = Number(parts[3]);
  if (!Number.isFinite(l) || !Number.isFinite(t) || !Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
    return emptyCutoutRect();
  }
  return {
    left: Math.max(0, l),
    top: Math.max(0, t),
    width: w,
    height: h
  };
}

/** 序列化窗口物理挖孔快照为紧凑字符串，供 AppStorage 零抖动等值比对与跨页订阅；无挖孔返回空串。 */
export function serializeCutoutSnapshot(snap: WindowCutoutSnapshot): string {
  if (!Number.isFinite(snap.winW) || !Number.isFinite(snap.winH) || snap.winW <= 0 || snap.winH <= 0) {
    return '';
  }
  if (!hasCutoutRect(snap.top) && !hasCutoutRect(snap.right) &&
    !hasCutoutRect(snap.left) && !hasCutoutRect(snap.bottom)) {
    return '';
  }
  return Math.round(snap.winW) + ',' + Math.round(snap.winH) + '|' +
    formatCutoutRect(snap.top) + '|' +
    formatCutoutRect(snap.right) + '|' +
    formatCutoutRect(snap.left) + '|' +
    formatCutoutRect(snap.bottom);
}

/** 反序列化 AppStorage 中存储的窗口物理挖孔快照；空串或异常格式返回 null。 */
export function parseCutoutSnapshot(raw: string): WindowCutoutSnapshot | null {
  if (raw === undefined || raw === null || raw === '') {
    return null;
  }
  const segs: string[] = raw.split('|');
  if (segs.length !== 5) {
    return null;
  }
  const dims: string[] = segs[0].split(',');
  if (dims.length !== 2) {
    return null;
  }
  const winW: number = Number(dims[0]);
  const winH: number = Number(dims[1]);
  if (!Number.isFinite(winW) || !Number.isFinite(winH) || winW <= 0 || winH <= 0) {
    return null;
  }
  const top: CutoutRectVp = parseCutoutRectToken(segs[1]);
  const right: CutoutRectVp = parseCutoutRectToken(segs[2]);
  const left: CutoutRectVp = parseCutoutRectToken(segs[3]);
  const bottom: CutoutRectVp = parseCutoutRectToken(segs[4]);
  if (!hasCutoutRect(top) && !hasCutoutRect(right) && !hasCutoutRect(left) && !hasCutoutRect(bottom)) {
    return null;
  }
  return {
    winW: winW,
    winH: winH,
    top: top,
    right: right,
    left: left,
    bottom: bottom
  };
}

/**
 * 窗口安全区、系统栏前景色、全屏横屏播放控制与软键盘避让管理。
 */
export class SafeArea {
  private static mainWin: window.Window | null = null;
  private static avoidBound: boolean = false;
  private static rotationBound: boolean = false;
  private static freeWindowBound: boolean = false;
  private static titleBtnBound: boolean = false;
  private static readonly windowStatusCache: WindowStatusCache = new WindowStatusCache();
  private static readonly freeWinFsTracker: FreeWindowFullscreenTracker = new FreeWindowFullscreenTracker();
  private static freeWindowMode: boolean = false;
  private static pcImmersiveTitleBar: boolean = PC_IMMERSIVE_TITLE_BAR_DEFAULT;
  private static windowDecorHidden: boolean = false;
  private static lastTitleBtnRightVp: number = 0;
  private static lastTitleBtnWidthVp: number = 0;
  private static lastAppliedDecorVisible: number = -1;
  private static lastAppliedDecorDark: number = -1;
  private static freeWinFsExtExitTick: number = 0;
  private static hasPendingBar: boolean = false;
  private static lastDark: boolean = false;
  private static lastBg: string = '#F4F6F9';
  private static appThemeBg: string = '#F4F6F9';
  private static fullscreenActive: boolean = false;
  private static rotationInProgress: boolean = false;
  private static rotationGuardTimer: number = -1;
  private static pendingPostRotateExitRestore: boolean = false;
  private static pendingPostRotateOrient: window.Orientation | null = null;
  private static postRotateOrientTimer: number = -1;
  private static lastPersistedTop: number = -1;
  private static lastPersistedBot: number = -1;
  private static lastPersistedSysBar: number = -1;
  private static barApplied: boolean = false;
  private static appliedBarDark: boolean = false;
  private static appliedBarBg: string = '';
  private static darkTokenSeq: number = 0;
  private static activeDarkTokens: Set<string> = new Set<string>();
  private static immersiveBarTokens: Set<string> = new Set<string>();
  private static statusBarHiddenTokens: Set<string> = new Set<string>();
  private static wideGamutActive: boolean = false;
  private static wideGamutTokens: Set<string> = new Set<string>();
  private static readonly keepScreenOnCoord: KeepScreenOnCoordinator = new KeepScreenOnCoordinator();
  private static readonly landscapeMultiWinCoord: LandscapeMultiWindowCoordinator =
    new LandscapeMultiWindowCoordinator();
  private static landscapeMultiWinDeferredDisable: boolean = false;
  private static readonly brightnessTracker: WindowBrightnessTracker = new WindowBrightnessTracker();
  private static fullscreenReqSeq: number = 0;
  private static forcedLandscapeFromLargePortrait: boolean = false;
  private static playerPortraitLocked: boolean = false;
  private static playerScreenLocked: boolean = false;
  private static playerOrientationTokens: Set<string> = new Set<string>();
  private static storyOrientationTokens: Set<string> = new Set<string>();
  private static onPlayerScopeEmptyHook: (() => void) | null = null;
  private static onRotationFinishedHook: (() => void) | null = null;
  private static gravityOwnerToken: string = '';
  private static gravityCallback: ((orient: DeviceGravityOrient) => void) | null = null;
  private static gravitySensorMode: string = 'none'; // 'none' | 'gravity' | 'accel'
  private static gravityLastStable: string = ''; // '' | DeviceGravityOrient
  private static gravityPending: string = ''; // '' | DeviceGravityOrient
  private static gravityPendingSince: number = 0;
  private static accelFilterX: number = 0;
  private static accelFilterY: number = 0;
  private static accelFilterZ: number = 0;
  private static accelFilterReady: boolean = false;
  private static gravitySampleSeen: boolean = false;
  private static gravityFallbackTimer: number = -1;
  private static persistInsetsTimer: number = -1;
  private static persistInsetsDeferCount: number = 0;
  private static persistBusyChecker: (() => boolean) | null = null;
  private static pendingPersistTop: number = -1;
  private static pendingPersistBot: number = -1;
  private static pendingPersistSysBar: number = -1;
  private static settledInsetsTimer1: number = -1;
  private static settledInsetsTimer2: number = -1;
  private static lastRefreshHadValidSysTop: boolean = false;
  private static bottomLeftCornerVp: number = 0;
  private static bottomRightCornerVp: number = 0;
  private static lastCutoutBoundsVp: string = '';
  private static cutoutInitialized: boolean = false;
  private static cachedDeviceType: string = '';
  private static cachedFoldableReady: boolean = false;
  private static cachedFoldable: boolean = false;
  private static carDisplayEvaluated: boolean = false;
  private static carDisplayState: CarDisplayState = inactiveCarDisplayState();
  private static lastCarAutoExpandedDisplayId: number = -1;

  private static resolvedDeviceType(): string {
    if (SafeArea.cachedDeviceType !== '') {
      return SafeArea.cachedDeviceType;
    }
    try {
      const devType: string = deviceInfo.deviceType;
      if (devType !== '') {
        SafeArea.cachedDeviceType = devType;
        return devType;
      }
    } catch (_e) {
    }
    return '';
  }

  private static resolvedIsFoldable(): boolean {
    if (SafeArea.cachedFoldableReady) {
      return SafeArea.cachedFoldable;
    }
    try {
      SafeArea.cachedFoldable = display.isFoldable();
      SafeArea.cachedFoldableReady = true;
      return SafeArea.cachedFoldable;
    } catch (_e) {
      return false;
    }
  }

  private static clearPersistInsetsTimer(): void {
    if (SafeArea.persistInsetsTimer >= 0) {
      clearTimeout(SafeArea.persistInsetsTimer);
      SafeArea.persistInsetsTimer = -1;
    }
  }

  private static clearSettledInsetsTimers(): void {
    if (SafeArea.settledInsetsTimer1 >= 0) {
      clearTimeout(SafeArea.settledInsetsTimer1);
      SafeArea.settledInsetsTimer1 = -1;
    }
    if (SafeArea.settledInsetsTimer2 >= 0) {
      clearTimeout(SafeArea.settledInsetsTimer2);
      SafeArea.settledInsetsTimer2 = -1;
    }
  }

  private static clearGravityFallbackTimer(): void {
    if (SafeArea.gravityFallbackTimer >= 0) {
      clearTimeout(SafeArea.gravityFallbackTimer);
      SafeArea.gravityFallbackTimer = -1;
    }
  }

  private static processGravityVector(gx: number, gy: number, gz: number): void {
    SafeArea.gravitySampleSeen = true;
    SafeArea.clearGravityFallbackTimer();
    if (SafeArea.gravityCallback === null) {
      return;
    }
    const detected: DeviceGravityOrient | '' = detectGravityOrientation(gx, gy, gz);
    if (detected === '') {
      SafeArea.gravityPending = '';
      return;
    }
    if (detected === SafeArea.gravityLastStable) {
      SafeArea.gravityPending = '';
      return;
    }
    const now: number = Date.now();
    if (detected !== SafeArea.gravityPending) {
      SafeArea.gravityPending = detected;
      SafeArea.gravityPendingSince = now;
      return;
    }
    if (now - SafeArea.gravityPendingSince < GRAVITY_STABLE_DEBOUNCE_MS) {
      return;
    }
    SafeArea.gravityLastStable = detected;
    SafeArea.gravityPending = '';
    const cb: ((orient: DeviceGravityOrient) => void) | null = SafeArea.gravityCallback;
    if (cb !== null) {
      try {
        cb(detected);
      } catch (_e) {
      }
    }
  }

  private static readonly onGravityData: (data: sensor.GravityResponse) => void =
    (data: sensor.GravityResponse): void => {
      SafeArea.processGravityVector(data.x, data.y, data.z);
    };

  private static readonly onAccelData: (data: sensor.AccelerometerResponse) => void =
    (data: sensor.AccelerometerResponse): void => {
      if (!SafeArea.accelFilterReady) {
        SafeArea.accelFilterX = data.x;
        SafeArea.accelFilterY = data.y;
        SafeArea.accelFilterZ = data.z;
        SafeArea.accelFilterReady = true;
      } else {
        const alpha: number = 0.25;
        SafeArea.accelFilterX = SafeArea.accelFilterX + alpha * (data.x - SafeArea.accelFilterX);
        SafeArea.accelFilterY = SafeArea.accelFilterY + alpha * (data.y - SafeArea.accelFilterY);
        SafeArea.accelFilterZ = SafeArea.accelFilterZ + alpha * (data.z - SafeArea.accelFilterZ);
      }
      SafeArea.processGravityVector(SafeArea.accelFilterX, SafeArea.accelFilterY, SafeArea.accelFilterZ);
    };

  /**
   * 订阅重力传感器（缺省自动降级至加速度计低通滤波），用于全屏转向及「忽略系统旋转锁定」模式。
   * 按 token 归属管理，避免路由栈多个播放页叠加时互相误关监听。
   */
  static startGravityRotationWatch(token: string, onOrient: (orient: DeviceGravityOrient) => void): void {
    if (token === '') {
      return;
    }
    if (SafeArea.gravityOwnerToken === token && SafeArea.gravitySensorMode !== 'none') {
      SafeArea.gravityCallback = onOrient;
      return;
    }
    SafeArea.stopGravityRotationWatch();
    try {
      if (!canIUse('SystemCapability.Sensors.Sensor')) {
        return;
      }
    } catch (_ce) {
      return;
    }
    SafeArea.gravityOwnerToken = token;
    SafeArea.gravityCallback = onOrient;
    SafeArea.gravityLastStable = '';
    SafeArea.gravityPending = '';
    SafeArea.gravityPendingSince = 0;
    SafeArea.accelFilterReady = false;
    SafeArea.gravitySampleSeen = false;
    SafeArea.clearGravityFallbackTimer();

    const startAccelFallback = (): boolean => {
      try {
        sensor.on(sensor.SensorId.ACCELEROMETER, SafeArea.onAccelData, { interval: GRAVITY_SAMPLE_INTERVAL_NS });
        SafeArea.gravitySensorMode = 'accel';
        DiagLog.record('ROTATE', 'gravity watch active mode=accel');
        return true;
      } catch (ae) {
        DiagLog.record('ROTATE', 'accel sensor watch failed: ' + String(ae));
        return false;
      }
    };

    try {
      sensor.on(sensor.SensorId.GRAVITY, SafeArea.onGravityData, { interval: GRAVITY_SAMPLE_INTERVAL_NS });
      SafeArea.gravitySensorMode = 'gravity';
      DiagLog.record('ROTATE', 'gravity watch active mode=gravity');
      // 部分虚拟屏或机型订阅 GRAVITY 不报错但不吐数：1.5s 无样本自动降级加速度计
      const watchedToken: string = token;
      SafeArea.gravityFallbackTimer = setTimeout(() => {
        SafeArea.gravityFallbackTimer = -1;
        if (SafeArea.gravityOwnerToken !== watchedToken || SafeArea.gravitySensorMode !== 'gravity' || SafeArea.gravitySampleSeen) {
          return;
        }
        try {
          sensor.off(sensor.SensorId.GRAVITY, SafeArea.onGravityData);
        } catch (_e) {
        }
        SafeArea.gravitySensorMode = 'none';
        if (!startAccelFallback()) {
          SafeArea.gravityOwnerToken = '';
          SafeArea.gravityCallback = null;
        }
      }, 1500);
      return;
    } catch (_ge) {
    }
    if (startAccelFallback()) {
      return;
    }
    SafeArea.gravityOwnerToken = '';
    SafeArea.gravityCallback = null;
    SafeArea.gravitySensorMode = 'none';
  }

  static stopGravityRotationWatch(token: string = ''): void {
    if (token !== '' && SafeArea.gravityOwnerToken !== '' && SafeArea.gravityOwnerToken !== token) {
      return;
    }
    SafeArea.clearGravityFallbackTimer();
    if (SafeArea.gravitySensorMode === 'gravity') {
      try {
        sensor.off(sensor.SensorId.GRAVITY, SafeArea.onGravityData);
      } catch (_e) {
      }
    } else if (SafeArea.gravitySensorMode === 'accel') {
      try {
        sensor.off(sensor.SensorId.ACCELEROMETER, SafeArea.onAccelData);
      } catch (_e) {
      }
    }
    SafeArea.gravitySensorMode = 'none';
    SafeArea.gravityOwnerToken = '';
    SafeArea.gravityCallback = null;
    SafeArea.gravityLastStable = '';
    SafeArea.gravityPending = '';
    SafeArea.gravityPendingSince = 0;
    SafeArea.accelFilterReady = false;
    SafeArea.gravitySampleSeen = false;
  }

  /** 解锁屏幕或关闭弹窗后重置重力稳定态，使当前物理朝向可重新触发一次判定 */
  static resetGravityStableState(token: string = ''): void {
    if (token !== '' && SafeArea.gravityOwnerToken !== '' && SafeArea.gravityOwnerToken !== token) {
      return;
    }
    SafeArea.gravityLastStable = '';
    SafeArea.gravityPending = '';
    SafeArea.gravityPendingSince = 0;
  }

  static isCurrentDisplayLandscapeInverted(): boolean {
    try {
      const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      return disp.rotation === 1;
    } catch (_e) {
      return false;
    }
  }

  private static currentLandscapeUserOrientation(): window.Orientation {
    return SafeArea.isCurrentDisplayLandscapeInverted()
      ? window.Orientation.USER_ROTATION_LANDSCAPE_INVERTED
      : window.Orientation.USER_ROTATION_LANDSCAPE;
  }

  /** 只改变当前全屏窗口的方向，保留全屏会话、系统栏与播放器实例。 */
  static async rotateFullscreenPlayer(token: string, orient: DeviceGravityOrient): Promise<void> {
    const win: window.Window | null = SafeArea.mainWin;
    if (win === null || !SafeArea.fullscreenActive || SafeArea.playerScreenLocked ||
      SafeArea.gravityOwnerToken !== token || SafeArea.isLargeScreenFormFactor() || SafeArea.isMultiWindowMode(win)) {
      return;
    }
    // 自然横置入场时暂存的横屏方向不能在新的重力方向之后再次生效。
    SafeArea.clearPostRotateOrientTimer();
    SafeArea.pendingPostRotateOrient = null;
    const rotation: number = orient === 'portrait' ? 0 : orient === 'landscape_inverted' ? 1 :
      orient === 'portrait_inverted' ? 2 : 3;
    try {
      if (SafeArea.resolveCurrentWindowDisplay().rotation === rotation) {
        return;
      }
    } catch (_e) {
    }
    const target: window.Orientation = orient === 'portrait' ? window.Orientation.PORTRAIT :
      orient === 'portrait_inverted' ? window.Orientation.PORTRAIT_INVERTED :
        orient === 'landscape_inverted' ? window.Orientation.LANDSCAPE_INVERTED : window.Orientation.LANDSCAPE;
    await SafeArea.applyOrientationIfNeeded(win, target, true);
  }

  /** 横屏全屏状态下按物理朝向切换标准横屏（270°）与反向横屏（90°） */
  static async setLandscapeSide(inverted: boolean, allowLargeScreen: boolean = false): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isMultiWindowMode(win)) {
      return;
    }
    if (SafeArea.isLargeScreenFormFactor() && (!allowLargeScreen || SafeArea.isNearSquareWindow(win))) {
      return;
    }
    if (SafeArea.isCurrentDisplayLandscapeInverted() === inverted && SafeArea.isWindowLandscape(win)) {
      return;
    }
    SafeArea.clearPostRotateOrientTimer();
    SafeArea.pendingPostRotateOrient = null;
    const target: window.Orientation = inverted
      ? window.Orientation.USER_ROTATION_LANDSCAPE_INVERTED
      : window.Orientation.USER_ROTATION_LANDSCAPE;
    await SafeArea.applyOrientationIfNeeded(win, target, true);
  }

  /** 获取当前主窗口所在屏幕 ID（优先窗口属性，其次 Ability Configuration，最终回退默认屏 ID） */
  static currentWindowDisplayId(): number {
    if (SafeArea.mainWin !== null) {
      try {
        const props: window.WindowProperties = SafeArea.mainWin.getWindowProperties();
        if (typeof props.displayId === 'number' && Number.isFinite(props.displayId) && props.displayId >= 0) {
          return Math.floor(props.displayId);
        }
      } catch (_winIdErr) {
      }
    }
    const cfgId: number = CarDisplayMonitor.getConfigDisplayId();
    if (cfgId >= 0) {
      return cfgId;
    }
    try {
      const defDisp: display.Display = display.getDefaultDisplaySync();
      if (defDisp !== undefined && typeof defDisp.id === 'number' && defDisp.id >= 0) {
        return Math.floor(defDisp.id);
      }
    } catch (_defErr) {
    }
    return 0;
  }

  /** 优先解析主窗口当前所在物理/虚拟屏幕（兼容折叠屏内外屏与车机超级桌面/HiCar 扩展屏），失败回退默认屏 */
  private static resolveCurrentWindowDisplay(): display.Display {
    if (SafeArea.mainWin !== null) {
      try {
        const props: window.WindowProperties = SafeArea.mainWin.getWindowProperties();
        if (typeof props.displayId === 'number' && props.displayId >= 0) {
          return display.getDisplayByIdSync(props.displayId);
        }
      } catch (_winDispErr) {
      }
    }
    const cfgId: number = CarDisplayMonitor.getConfigDisplayId();
    if (cfgId >= 0) {
      try {
        return display.getDisplayByIdSync(cfgId);
      } catch (_cfgDispErr) {
      }
    }
    return display.getDefaultDisplaySync();
  }

  /** 对外公开当前主窗口所在屏幕实例（供弹幕刷新率、VR 陀螺仪朝向等跨模块统一对齐折叠屏与车机扩展屏） */
  static currentWindowDisplay(): display.Display {
    return SafeArea.resolveCurrentWindowDisplay();
  }

  /** 检测当前屏幕支持的视频 HDR 格式标签列表（按 HDR Vivid / HDR10 / HLG / AIHDR 排序去重，优先读取主窗口所在屏幕兼容折叠屏内外屏） */
  static getSupportedHdrFormatLabels(): string[] {
    const labels: string[] = [];
    try {
      const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      const collectFrom = (d: display.Display): void => {
        const formats: Array<hdrCapability.HDRFormat> = d.hdrFormats;
        if (!Array.isArray(formats)) {
          return;
        }
        let hasVivid: boolean = false;
        let hasHdr10: boolean = false;
        let hasHlg: boolean = false;
        let hasAiHdr: boolean = false;
        for (let i = 0; i < formats.length; i++) {
          const fmt: hdrCapability.HDRFormat = formats[i];
          if (fmt === hdrCapability.HDRFormat.VIDEO_HDR_VIVID) {
            hasVivid = true;
          } else if (fmt === hdrCapability.HDRFormat.VIDEO_HDR10) {
            hasHdr10 = true;
          } else if (fmt === hdrCapability.HDRFormat.VIDEO_HLG) {
            hasHlg = true;
          } else if (fmt === hdrCapability.HDRFormat.VIDEO_AIHDR || Number(fmt) === 8) {
            hasAiHdr = true;
          }
        }
        if (hasVivid && labels.indexOf('HDR Vivid') < 0) {
          labels.push('HDR Vivid');
        }
        if (hasHdr10 && labels.indexOf('HDR10') < 0) {
          labels.push('HDR10');
        }
        if (hasHlg && labels.indexOf('HLG') < 0) {
          labels.push('HLG');
        }
        if (hasAiHdr && labels.indexOf('AIHDR') < 0) {
          labels.push('AIHDR');
        }
      };
      collectFrom(disp);
      if (labels.length === 0) {
        try {
          const defDisp: display.Display = display.getDefaultDisplaySync();
          if (defDisp.id !== disp.id) {
            collectFrom(defDisp);
          }
        } catch (_defErr) {
        }
      }
    } catch (_e) {
    }
    return labels;
  }

  /** 检测当前屏幕是否支持视频 HDR（HLG / HDR10 / HDR Vivid / AIHDR），异常或虚拟屏安全回退 false */
  static isDisplayHdrSupported(): boolean {
    return SafeArea.getSupportedHdrFormatLabels().length > 0;
  }

  /** 检测当前屏幕支持的色域标签列表（BT.2020 / Display P3 / sRGB，优先读取主窗口所在屏幕兼容折叠屏内外屏） */
  static getSupportedColorSpaceLabels(): string[] {
    const rawCodes: number[] = [];
    try {
      const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      const collectFrom = (d: display.Display): void => {
        const spaces: Array<colorSpaceManager.ColorSpace> = d.colorSpaces;
        if (!Array.isArray(spaces)) {
          return;
        }
        for (let i = 0; i < spaces.length; i++) {
          const code: number = Number(spaces[i]);
          if (Number.isFinite(code) && rawCodes.indexOf(code) < 0) {
            rawCodes.push(code);
          }
        }
      };
      collectFrom(disp);
      if (rawCodes.length === 0) {
        try {
          const defDisp: display.Display = display.getDefaultDisplaySync();
          if (defDisp.id !== disp.id) {
            collectFrom(defDisp);
          }
        } catch (_defErr) {
        }
      }
    } catch (_e) {
    }
    return extractDisplayColorSpaceLabels(rawCodes);
  }

  /** 检测当前屏幕是否原生支持 BT.2020 广色域（含 BT2020_HLG / BT2020_PQ / DISPLAY_BT2020_SRGB 等） */
  static isDisplayBt2020Supported(): boolean {
    return SafeArea.getSupportedColorSpaceLabels().indexOf('BT.2020') >= 0;
  }

  /** 读取当前屏幕原始 HDRFormat 枚举数值列表（用于诊断日志，兼容折叠屏内外屏） */
  static getRawHdrFormatCodes(): number[] {
    const rawCodes: number[] = [];
    try {
      const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      const collectFrom = (d: display.Display): void => {
        const formats: Array<hdrCapability.HDRFormat> = d.hdrFormats;
        if (!Array.isArray(formats)) {
          return;
        }
        for (let i = 0; i < formats.length; i++) {
          const code: number = Number(formats[i]);
          if (Number.isFinite(code) && rawCodes.indexOf(code) < 0) {
            rawCodes.push(code);
          }
        }
      };
      collectFrom(disp);
      if (rawCodes.length === 0) {
        try {
          const defDisp: display.Display = display.getDefaultDisplaySync();
          if (defDisp.id !== disp.id) {
            collectFrom(defDisp);
          }
        } catch (_defErr) {
        }
      }
    } catch (_e) {
    }
    return rawCodes;
  }

  /** 检测当前屏幕是否支持鸿蒙系统视频 AI-HDR（对应 HDRFormat.VIDEO_AIHDR，用于 XComponent HdrType.AIHDR） */
  static isDisplayAiHdrSupported(): boolean {
    return SafeArea.getSupportedHdrFormatLabels().indexOf('AIHDR') >= 0;
  }

  // 播放期间查询与状态事件共用同一个处理器。最后一个宿主离开后释放引用。
  private static aiHdrStatusProcessor: videoProcessing.VideoProcessor | null = null;

  /**
   * 通过鸿蒙 API 26.0.0 MediaKit videoProcessing 只读探测系统级 AI-HDR 开关状态：
   * 返回 true/false；默认仅在屏幕上报 VIDEO_AIHDR 时探测，调用方通过 `allowCompatProbe=true`
   * （已确认具备硬件 HDR / BT.2020 或 VPE 引擎，如 Mate 90 Pro Max 7.0 ROM 未在 display.hdrFormats 上报 VIDEO_AIHDR 场景）
   * 可直接查询 MediaKit 实况；不支持该能力（错误码 801）或异常时安全返回 null，
   * 避免无 HDR / 无 VPE 的虚拟屏设备因底层返回 aiHdrEnabled=0 误报为「系统侧未开启」及产生无效 VPE 错误日志。
   */
  static async querySystemAiHdrEnabled(allowCompatProbe: boolean = false): Promise<boolean | null> {
    if (!allowCompatProbe) {
      if (!SafeArea.isDisplayAiHdrSupported()) {
        return null;
      }
    }
    try {
      const proc: videoProcessing.VideoProcessor = SafeArea.aiHdrStatusProcessor ?? videoProcessing.createVideoProcessor();
      if (proc === null || proc === undefined) {
        return null;
      }
      const status: videoProcessing.VideoProcessorStatus | undefined = await proc.getStatus();
      if (status !== undefined && status.aiHdr !== undefined && typeof status.aiHdr.enabled === 'boolean') {
        return status.aiHdr.enabled;
      }
    } catch (err) {
      DiagLog.record('COLOR', 'querySystemAiHdrEnabled err=' + String(err));
    }
    return null;
  }

  /** 订阅系统级 AI-HDR 状态变更（默认需屏幕上报 VIDEO_AIHDR，兼容探测场景传入 allowCompatProbe=true；系统不支持时静默返回空注销函数） */
  static subscribeSystemAiHdrStatus(cb: (enabled: boolean) => void, allowCompatProbe: boolean = false): () => void {
    if (!allowCompatProbe) {
      if (!SafeArea.isDisplayAiHdrSupported()) {
        return () => {};
      }
    }
    try {
      const proc: videoProcessing.VideoProcessor = videoProcessing.createVideoProcessor();
      if (proc === null || proc === undefined) {
        return () => {};
      }
      let active: boolean = true;
      const listener: videoProcessing.VideoProcessorStatusCallback = (status: videoProcessing.VideoProcessorStatus) => {
        if (active && status !== undefined && status.aiHdr !== undefined && typeof status.aiHdr.enabled === 'boolean') {
          cb(status.aiHdr.enabled);
        }
      };
      proc.onStatusChange(listener);
      SafeArea.aiHdrStatusProcessor = proc;
      return () => {
        active = false;
        if (SafeArea.aiHdrStatusProcessor === proc) {
          SafeArea.aiHdrStatusProcessor = null;
        }
        try {
          proc.offStatusChange(listener);
        } catch (_offErr) {
        }
      };
    } catch (err) {
      DiagLog.record('COLOR', 'subscribeSystemAiHdrStatus err=' + String(err));
      return () => {};
    }
  }

  /**
   * 检测当前设备与系统播放管线是否原生支持杜比视界 Profile 5 (IPTPQc2) 动态色彩重塑：
   * 鸿蒙 hdrCapability.HDRFormat 与 AVPlayer 仅支持 HLG / HDR10 / HDR Vivid / AIHDR，
   * 不含杜比视界 Profile 5 (IPTPQc2) 动态重塑管线；强行直出 Profile 5 会无报错但画面偏紫偏绿，
   * 因此原生 Profile 5 能力返回 false；具备标准 HLG/HDR10/SDR 基础层的 Profile 8 杜比视界与用户全部解锁策略
   * 由 `core/player/DolbyVisionPolicy.ets` 统一精细放行，仅无兼容层片源触发 126 -> 125 -> 120 安全降级。
   */
  static isDisplayDolbyVisionSupported(): boolean {
    return false;
  }

  static enterWideGamut(token: string): void {
    if (token !== '') {
      SafeArea.wideGamutTokens.add(token);
    }
    void SafeArea.syncWideGamutAsync();
  }

  static leaveWideGamut(token: string): void {
    if (token !== '') {
      SafeArea.wideGamutTokens.delete(token);
    }
    void SafeArea.syncWideGamutAsync();
  }

  private static async syncWideGamutAsync(): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const wantWide: boolean = SafeArea.wideGamutTokens.size > 0;
    if (wantWide === SafeArea.wideGamutActive) {
      return;
    }
    try {
      if (wantWide) {
        const supported: boolean = await SafeArea.mainWin.isWindowSupportWideGamut();
        if (!supported) {
          return;
        }
        await SafeArea.mainWin.setWindowColorSpace(window.ColorSpace.WIDE_GAMUT);
        SafeArea.wideGamutActive = true;
      } else {
        await SafeArea.mainWin.setWindowColorSpace(window.ColorSpace.DEFAULT);
        SafeArea.wideGamutActive = false;
      }
    } catch (_e) {
    }
  }

  static enterKeepScreenOn(token: string, force: boolean = false): void {
    SafeArea.keepScreenOnCoord.enter(token);
    void SafeArea.syncKeepScreenOnAsync(force);
  }

  static leaveKeepScreenOn(token: string, force: boolean = false): void {
    SafeArea.keepScreenOnCoord.leave(token);
    void SafeArea.syncKeepScreenOnAsync(force);
  }

  static async syncKeepScreenOnAsync(force: boolean = false): Promise<void> {
    const win: window.Window | null = SafeArea.mainWin;
    if (win === null) {
      return;
    }
    await SafeArea.keepScreenOnCoord.sync(async (wantOn: boolean): Promise<void> => {
      const liveWin: window.Window | null = SafeArea.mainWin;
      if (liveWin === null) {
        return;
      }
      await liveWin.setWindowKeepScreenOn(wantOn);
    }, force);
  }

  static newDarkToken(prefix: string): string {
    SafeArea.darkTokenSeq += 1;
    return prefix + '_' + SafeArea.darkTokenSeq;
  }

  static isInDarkSurface(): boolean {
    return SafeArea.activeDarkTokens.size > 0;
  }

  static shouldHideSystemBars(): boolean {
    return SafeArea.fullscreenActive || SafeArea.immersiveBarTokens.size > 0;
  }

  /** 是否应隐藏顶部系统状态栏（含全屏、纯净沉浸及播放页仅隐藏顶部状态栏） */
  static shouldHideStatusBar(): boolean {
    return SafeArea.shouldHideSystemBars() || SafeArea.statusBarHiddenTokens.size > 0;
  }

  /** 是否处于「仅隐藏顶部状态栏、保留底部导航手势条」的播放页非全屏状态 */
  static isStatusBarOnlyHidden(): boolean {
    return !SafeArea.shouldHideSystemBars() && SafeArea.statusBarHiddenTokens.size > 0;
  }

  /** 进入播放页仅隐藏顶部状态栏作用域（保留底部手势指示条，跨旋转/退全屏保持生效，离开播放页后自动恢复） */
  static enterStatusBarHidden(token: string): void {
    if (token !== '') {
      SafeArea.statusBarHiddenTokens.add(token);
    }
    if (AppStorage.get<boolean>('playerStatusBarHiddenActive') !== true) {
      AppStorage.setOrCreate('playerStatusBarHiddenActive', true);
    }
    if (SafeArea.mainWin !== null) {
      void SafeArea.syncActiveSystemBarVisibility(SafeArea.mainWin, false);
    }
  }

  /** 退出播放页仅隐藏顶部状态栏作用域：仅当本 token 确实处于隐藏态（或全量兜底清空）时才触发窗口 IPC 恢复顶部状态栏与安全区 */
  static leaveStatusBarHidden(token: string): void {
    const hadToken: boolean = token !== '' ? SafeArea.statusBarHiddenTokens.delete(token) : true;
    const statusOnlyActive: boolean = SafeArea.statusBarHiddenTokens.size > 0;
    if (AppStorage.get<boolean>('playerStatusBarHiddenActive') !== statusOnlyActive) {
      AppStorage.setOrCreate('playerStatusBarHiddenActive', statusOnlyActive);
    }
    const stillHideStatus: boolean = SafeArea.shouldHideStatusBar();
    if (!hadToken) {
      return;
    }
    if (SafeArea.mainWin !== null) {
      const win: window.Window = SafeArea.mainWin;
      SafeArea.syncFreeWindowDecorState(win, false);
      void SafeArea.syncActiveSystemBarVisibility(win, false).then(() => {
        if (!stillHideStatus && !SafeArea.shouldHideStatusBar() && SafeArea.mainWin === win) {
          SafeArea.refreshInsetsAfterStatusBarRestore(win);
          void SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
        }
      });
    }
  }

  /** 进入纯净沉浸系统栏隐藏作用域（如 Story 纯净沉浸模式）：彻底隐藏状态栏与手势条，跨横竖屏旋转保持生效 */
  static enterImmersiveBars(token: string): void {
    if (token !== '') {
      SafeArea.immersiveBarTokens.add(token);
    }
    if (AppStorage.get<boolean>('immersiveBarsActive') !== true) {
      AppStorage.setOrCreate('immersiveBarsActive', true);
    }
    if (SafeArea.mainWin !== null) {
      SafeArea.syncWindowBackground('#000000', false);
      SafeArea.syncFreeWindowDecorState(SafeArea.mainWin, false);
      void SafeArea.syncActiveSystemBarVisibility(SafeArea.mainWin, false);
    }
  }

  /** 退出纯净沉浸系统栏隐藏作用域：仅当本 token 确实处于隐藏态（或全量兜底清空）且无其余隐藏作用域时才恢复系统栏，避免普通退页触发冗余窗口 IPC */
  static leaveImmersiveBars(token: string): void {
    const hadToken: boolean = token !== '' ? SafeArea.immersiveBarTokens.delete(token) : true;
    const stillHiddenAll: boolean = SafeArea.shouldHideSystemBars();
    if (AppStorage.get<boolean>('immersiveBarsActive') !== (SafeArea.immersiveBarTokens.size > 0)) {
      AppStorage.setOrCreate('immersiveBarsActive', SafeArea.immersiveBarTokens.size > 0);
    }
    if (!hadToken && !stillHiddenAll) {
      return;
    }
    if (SafeArea.mainWin !== null) {
      SafeArea.syncFreeWindowDecorState(SafeArea.mainWin, false);
    }
    if (!stillHiddenAll && SafeArea.mainWin !== null) {
      const win: window.Window = SafeArea.mainWin;
      void SafeArea.syncActiveSystemBarVisibility(win, false).then(() => {
        if (!SafeArea.shouldHideStatusBar() && SafeArea.mainWin === win) {
          SafeArea.refreshInsetsAfterStatusBarRestore(win);
          void SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
        } else if (!SafeArea.shouldHideSystemBars() && SafeArea.mainWin === win) {
          SafeArea.refreshCutout(win);
        }
      });
    }
  }

  /** 旋转落定或回前台时补同步系统栏隐藏态（覆盖全屏、纯净沉浸与播放页仅隐藏顶部状态栏），防止系统重新拉出状态栏 */
  static syncImmersiveBarsNow(): void {
    if (SafeArea.mainWin !== null && SafeArea.shouldHideStatusBar()) {
      void SafeArea.syncActiveSystemBarVisibility(SafeArea.mainWin, false);
    }
  }

  static enterDarkSurface(token: string): void {
    if (token !== '') {
      SafeArea.activeDarkTokens.add(token);
    }
    SafeArea.syncSystemBar(true, '#000000', true);
  }

  static leaveDarkSurface(token: string, fallbackDark: boolean, fallbackBg: string): void {
    if (token !== '') {
      SafeArea.activeDarkTokens.delete(token);
    }
    if (SafeArea.activeDarkTokens.size > 0) {
      SafeArea.syncSystemBar(true, '#000000', true);
    } else {
      SafeArea.syncSystemBar(fallbackDark, fallbackBg, true);
    }
  }

  static preloadSavedInsets(ctx: common.UIAbilityContext): void {
    try {
      const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
      const topRaw: number = Number(p.getSync('lastTopInset', '0') as string);
      const botRaw: number = Number(p.getSync('lastBottomInset', '0') as string);
      const sysBarRaw: number = Number(p.getSync('lastSysStatusBar', '0') as string);
      if (Number.isFinite(topRaw) && topRaw >= 20 && topRaw <= 76) {
        AppStorage.setOrCreate('topInset', Math.ceil(topRaw));
      }
      if (Number.isFinite(sysBarRaw) && sysBarRaw >= 24 && sysBarRaw <= 56) {
        AppStorage.setOrCreate('sysStatusBarVp', Math.ceil(sysBarRaw));
      } else if (Number.isFinite(topRaw) && topRaw >= 20 && topRaw <= 76) {
        AppStorage.setOrCreate('sysStatusBarVp', Math.min(54, Math.max(24, Math.ceil(topRaw))));
      }
      if (Number.isFinite(botRaw) && botRaw >= 8 && botRaw <= 60) {
        AppStorage.setOrCreate('bottomInset', Math.ceil(botRaw));
      }
    } catch (_e) {
    }
  }

  static setPersistBusyChecker(checker: (() => boolean) | null): void {
    SafeArea.persistBusyChecker = checker;
  }

  private static isUiBusyForInsetPersist(): boolean {
    if (SafeArea.persistBusyChecker === null) {
      return false;
    }
    try {
      return SafeArea.persistBusyChecker();
    } catch (_e) {
      return false;
    }
  }

  private static schedulePersistInsetsFlush(delayMs: number): void {
    SafeArea.clearPersistInsetsTimer();
    // 延后落盘，避免横竖屏旋转帧或页面转场窗口在主线程同步调用 preferences.getPreferencesSync / putSync / flush 导致掉帧
    SafeArea.persistInsetsTimer = setTimeout(() => {
      SafeArea.persistInsetsTimer = -1;
      if (shouldDeferPrefsFlushForBusyUi(SafeArea.isUiBusyForInsetPersist(), SafeArea.persistInsetsDeferCount)) {
        SafeArea.persistInsetsDeferCount += 1;
        SafeArea.schedulePersistInsetsFlush(PREFS_FLUSH_BUSY_DEFER_MS);
        return;
      }
      SafeArea.persistInsetsDeferCount = 0;
      const saveTop: number = SafeArea.pendingPersistTop;
      const saveBot: number = SafeArea.pendingPersistBot;
      const saveSysBar: number = SafeArea.pendingPersistSysBar;
      if ((saveTop <= 0 && saveBot <= 0) ||
        (SafeArea.lastPersistedTop === saveTop && SafeArea.lastPersistedBot === saveBot && SafeArea.lastPersistedSysBar === saveSysBar)) {
        return;
      }
      try {
        const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
        if (ctx === null) {
          return;
        }
        const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
        const prevTop: string = p.getSync('lastTopInset', '') as string;
        const prevBot: string = p.getSync('lastBottomInset', '') as string;
        const prevSysBar: string = p.getSync('lastSysStatusBar', '') as string;
        const nextTop: string = String(saveTop);
        const nextBot: string = String(saveBot);
        const nextSysBar: string = String(saveSysBar);
        SafeArea.lastPersistedTop = saveTop;
        SafeArea.lastPersistedBot = saveBot;
        SafeArea.lastPersistedSysBar = saveSysBar;
        if (prevTop !== nextTop || prevBot !== nextBot || prevSysBar !== nextSysBar) {
          p.putSync('lastTopInset', nextTop);
          p.putSync('lastBottomInset', nextBot);
          if (saveSysBar >= 24 && saveSysBar <= 56) {
            p.putSync('lastSysStatusBar', nextSysBar);
          }
          void p.flush();
        }
      } catch (_e) {
      }
    }, delayMs);
  }

  private static persistInsets(topVp: number, bottomVp: number, sysBarVp: number): void {
    if ((SafeArea.lastPersistedTop === topVp && SafeArea.lastPersistedBot === bottomVp && SafeArea.lastPersistedSysBar === sysBarVp) ||
      (SafeArea.pendingPersistTop === topVp && SafeArea.pendingPersistBot === bottomVp && SafeArea.pendingPersistSysBar === sysBarVp)) {
      return;
    }
    SafeArea.pendingPersistTop = topVp;
    SafeArea.pendingPersistBot = bottomVp;
    SafeArea.pendingPersistSysBar = sysBarVp;
    SafeArea.persistInsetsDeferCount = 0;
    SafeArea.schedulePersistInsetsFlush(600);
  }

  private static clearRotationGuardTimer(): void {
    if (SafeArea.rotationGuardTimer >= 0) {
      clearTimeout(SafeArea.rotationGuardTimer);
      SafeArea.rotationGuardTimer = -1;
    }
  }

  private static clearPostRotateOrientTimer(): void {
    if (SafeArea.postRotateOrientTimer >= 0) {
      clearTimeout(SafeArea.postRotateOrientTimer);
      SafeArea.postRotateOrientTimer = -1;
    }
  }

  private static markRotationStarted(): void {
    SafeArea.rotationInProgress = true;
    if (AppStorage.get<boolean>('windowRotating') !== true) {
      AppStorage.setOrCreate('windowRotating', true);
    }
    SafeArea.clearRotationGuardTimer();
    SafeArea.clearPostRotateOrientTimer();
    if (SafeArea.isPlayerOrientationManaged() || SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) {
      SafeArea.syncWindowBackground('#000000', false);
    }
    SafeArea.rotationGuardTimer = setTimeout(() => {
      SafeArea.rotationGuardTimer = -1;
      SafeArea.markRotationFinished();
    }, 650);
  }

  private static markRotationFinished(): void {
    const wasRotating: boolean = SafeArea.rotationInProgress;
    SafeArea.rotationInProgress = false;
    SafeArea.clearRotationGuardTimer();
    if (wasRotating && SafeArea.onRotationFinishedHook !== null) {
      SafeArea.onRotationFinishedHook();
    }
    if (AppStorage.get<boolean>('windowRotating') !== false) {
      AppStorage.setOrCreate('windowRotating', false);
    }
    const win: window.Window | null = SafeArea.mainWin;
    if (win === null) {
      SafeArea.pendingPostRotateExitRestore = false;
      SafeArea.pendingPostRotateOrient = null;
      return;
    }
    if (SafeArea.pendingPostRotateExitRestore) {
      SafeArea.pendingPostRotateExitRestore = false;
      if (!SafeArea.shouldHideSystemBars()) {
        SafeArea.syncWindowBackground(SafeArea.isInDarkSurface() ? '#000000' : SafeArea.appThemeBg, false);
        SafeArea.refreshInsetsAfterStatusBarRestore(win);
        if (SafeArea.shouldHideStatusBar()) {
          void SafeArea.syncActiveSystemBarVisibility(win, false);
        } else {
          void SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
        }
      } else {
        SafeArea.syncWindowBackground('#000000', false);
        SafeArea.refreshCutout(win);
        SafeArea.scheduleSettledInsetsRefresh();
        void SafeArea.syncActiveSystemBarVisibility(win, false);
      }
    } else if (wasRotating && !SafeArea.shouldHideSystemBars()) {
      SafeArea.syncWindowBackground(SafeArea.isInDarkSurface() ? '#000000' : SafeArea.appThemeBg, false);
      SafeArea.refreshInsetsAfterStatusBarRestore(win);
      if (SafeArea.shouldHideStatusBar()) {
        void SafeArea.syncActiveSystemBarVisibility(win, false);
      }
    } else if (wasRotating && SafeArea.shouldHideSystemBars()) {
      SafeArea.syncWindowBackground('#000000', false);
      SafeArea.refreshScreenCorners(win);
      SafeArea.refreshCutout(win);
      SafeArea.scheduleSettledInsetsRefresh();
      void SafeArea.syncActiveSystemBarVisibility(win, false);
    }
    if (SafeArea.pendingPostRotateOrient !== null) {
      const target: window.Orientation = SafeArea.pendingPostRotateOrient;
      SafeArea.pendingPostRotateOrient = null;
      if (SafeArea.fullscreenActive && SafeArea.isPlayerOrientationManaged()) {
        void SafeArea.applyOrientationIfNeeded(win, target).catch(() => {});
      }
    }
  }

  private static readonly onRotationChange: (info: window.RotationChangeInfo) => window.RotationChangeResult | void =
    (info: window.RotationChangeInfo): window.RotationChangeResult | void => {
      if (info.type === window.RotationChangeType.WINDOW_WILL_ROTATE) {
        SafeArea.markRotationStarted();
        return {
          rectType: window.RectType.RELATIVE_TO_SCREEN,
          windowRect: info.displayRect
        };
      }
      if (info.type === window.RotationChangeType.WINDOW_DID_ROTATE) {
        SafeArea.markRotationFinished();
      }
      return undefined;
    };

  static isRotationInProgress(): boolean {
    return SafeArea.rotationInProgress;
  }

  static setPlayerScopeEmptyHook(fn: (() => void) | null): void {
    SafeArea.onPlayerScopeEmptyHook = fn;
  }

  static setRotationFinishedHook(fn: (() => void) | null): void {
    SafeArea.onRotationFinishedHook = fn;
  }

  private static freeWindowStatusCodes(): FreeWindowStatusCodes {
    return {
      fullScreen: window.WindowStatusType.FULL_SCREEN,
      maximize: window.WindowStatusType.MAXIMIZE,
      floating: window.WindowStatusType.FLOATING,
      splitScreen: window.WindowStatusType.SPLIT_SCREEN
    };
  }

  private static queryWindowStatusSafe(win: window.Window): number {
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        return win.getWindowStatus();
      }
    } catch (_e) {
    }
    return window.WindowStatusType.UNDEFINED;
  }

  private static queryApiFreeWindowMode(win: window.Window): boolean | null {
    try {
      if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
        const res: boolean = win.isInFreeWindowMode();
        if (typeof res === 'boolean') {
          return res;
        }
      }
    } catch (_e) {
    }
    return null;
  }

  static isInFreeWindowMode(): boolean {
    return SafeArea.freeWindowMode;
  }

  private static publishFreeWindowMode(inFree: boolean): boolean {
    const changed: boolean = SafeArea.freeWindowMode !== inFree;
    SafeArea.freeWindowMode = inFree;
    SafeArea.windowStatusCache.seedFreeWindowMode(inFree);
    if (AppStorage.get<boolean>(StorageKeys.FREE_WINDOW_MODE) !== inFree) {
      AppStorage.setOrCreate(StorageKeys.FREE_WINDOW_MODE, inFree);
    }
    DisplayScale.onFreeWindowModeChanged(inFree);
    return changed;
  }

  private static publishTitleButtonReserve(): void {
    const reserve: number = resolveTitleButtonRightReserveVp(
      SafeArea.freeWindowMode,
      SafeArea.windowDecorHidden,
      SafeArea.fullscreenActive,
      SafeArea.immersiveBarTokens.size > 0,
      SafeArea.lastTitleBtnRightVp,
      SafeArea.lastTitleBtnWidthVp
    );
    if (AppStorage.get<boolean>(StorageKeys.WINDOW_DECOR_HIDDEN) !== SafeArea.windowDecorHidden) {
      AppStorage.setOrCreate(StorageKeys.WINDOW_DECOR_HIDDEN, SafeArea.windowDecorHidden);
    }
    if (AppStorage.get<number>(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) !== reserve) {
      AppStorage.setOrCreate(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP, reserve);
    }
  }

  private static refreshTitleButtonRect(win: window.Window): void {
    if (!SafeArea.freeWindowMode) {
      SafeArea.lastTitleBtnRightVp = 0;
      SafeArea.lastTitleBtnWidthVp = 0;
      SafeArea.publishTitleButtonReserve();
      return;
    }
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        const rect: window.TitleButtonRect = win.getTitleButtonRect();
        if (rect !== undefined && rect !== null) {
          SafeArea.lastTitleBtnRightVp = Number.isFinite(rect.right) ? rect.right : 0;
          SafeArea.lastTitleBtnWidthVp = Number.isFinite(rect.width) ? rect.width : 0;
        }
      }
    } catch (_e) {
    }
    SafeArea.publishTitleButtonReserve();
  }

  private static syncFreeWindowDecorButtonTheme(win: window.Window, dark: boolean, force: boolean = false): void {
    if (!SafeArea.freeWindowMode) {
      return;
    }
    const targetDarkFlag: number = dark ? 1 : 0;
    if (!force && SafeArea.lastAppliedDecorDark === targetDarkFlag) {
      return;
    }
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        const style: window.DecorButtonStyle = {
          colorMode: dark
            ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
            : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        };
        win.setDecorButtonStyle(style);
        SafeArea.lastAppliedDecorDark = targetDarkFlag;
      }
    } catch (_e) {
    }
  }

  private static syncFreeWindowDecorState(win: window.Window, force: boolean = false): void {
    const wantHide: boolean = shouldHideFreeWindowDecor(
      SafeArea.freeWindowMode,
      SafeArea.pcImmersiveTitleBar,
      SafeArea.fullscreenActive,
      SafeArea.immersiveBarTokens.size > 0
    );
    const wantDecorVisible: boolean = !wantHide;
    SafeArea.windowDecorHidden = SafeArea.freeWindowMode && wantHide;
    if (SafeArea.freeWindowMode) {
      const targetVisFlag: number = wantDecorVisible ? 1 : 0;
      if (force || SafeArea.lastAppliedDecorVisible !== targetVisFlag) {
        try {
          if (canIUse('SystemCapability.Window.SessionManager')) {
            win.setWindowDecorVisible(wantDecorVisible);
            SafeArea.lastAppliedDecorVisible = targetVisFlag;
          }
        } catch (_e) {
        }
      }
      if (wantHide && !SafeArea.fullscreenActive && SafeArea.immersiveBarTokens.size === 0) {
        try {
          if (canIUse('SystemCapability.Window.SessionManager')) {
            win.setWindowDecorHeight(clampFreeWindowDecorHeightVp(FREE_WINDOW_DECOR_HEIGHT_VP));
            win.setWindowTitleMoveEnabled(true);
          }
        } catch (_e) {
        }
      }
      SafeArea.syncFreeWindowDecorButtonTheme(win, SafeArea.lastDark, force);
    } else {
      SafeArea.lastAppliedDecorVisible = -1;
      SafeArea.lastAppliedDecorDark = -1;
    }
    SafeArea.refreshTitleButtonRect(win);
  }

  private static readonly onFreeWindowModeChange: (inFreeWindow: boolean) => void =
    (inFreeWindow: boolean): void => {
      SafeArea.windowStatusCache.updateFreeWindowModeFromEvent(inFreeWindow === true);
      SafeArea.flushDeferredLandscapeMultiWindowDisableIfReady();
      SafeArea.reconcileNonPlayerOrientation(false);
      const changed: boolean = SafeArea.publishFreeWindowMode(inFreeWindow === true);
      if (SafeArea.mainWin === null) {
        return;
      }
      const win: window.Window = SafeArea.mainWin;
      if (!inFreeWindow) {
        SafeArea.freeWinFsTracker.reset();
      }
      SafeArea.syncFreeWindowDecorState(win, true);
      if (changed) {
        DiagLog.record('FREEWIN', 'mode=' + (inFreeWindow ? 'on' : 'off'));
        SafeArea.refreshInsets(win, true);
      }
    };

  private static readonly onTitleButtonRectChange: (rect: window.TitleButtonRect) => void =
    (rect: window.TitleButtonRect): void => {
      if (rect !== undefined && rect !== null) {
        SafeArea.lastTitleBtnRightVp = Number.isFinite(rect.right) ? rect.right : 0;
        SafeArea.lastTitleBtnWidthVp = Number.isFinite(rect.width) ? rect.width : 0;
      }
      SafeArea.publishTitleButtonReserve();
    };

  /** 设置电脑模式/自由窗口沉浸式标题栏开关并即时同步当前窗口装饰栏与三键避让宽度 */
  static setPcImmersiveTitleBarEnabled(enabled: boolean): void {
    const clean: boolean = enabled !== false;
    const changed: boolean = SafeArea.pcImmersiveTitleBar !== clean;
    SafeArea.pcImmersiveTitleBar = clean;
    if (AppStorage.get<boolean>(StorageKeys.PC_IMMERSIVE_TITLE_BAR) !== clean) {
      AppStorage.setOrCreate(StorageKeys.PC_IMMERSIVE_TITLE_BAR, clean);
    }
    if (SafeArea.mainWin !== null && (changed || SafeArea.freeWindowMode)) {
      SafeArea.syncFreeWindowDecorState(SafeArea.mainWin, true);
      if (SafeArea.freeWindowMode) {
        SafeArea.refreshInsets(SafeArea.mainWin, true);
      }
    }
  }

  /**
   * 必须在 `loadContent` 生效后调用：探测并订阅自由窗口模式、窗口三键矩形与沉浸式标题栏样式，
   * 同步刷新无状态栏零冗余顶距并联动 `DisplayScale` 应用电脑模式独立缩放。
   */
  static syncFreeWindowChromeAfterLoad(win?: window.Window): void {
    const targetWin: window.Window | null = win !== undefined ? win : SafeArea.mainWin;
    if (targetWin === null) {
      return;
    }
    const status: number = SafeArea.queryWindowStatusSafe(targetWin);
    const inFree: boolean = resolveFreeWindowMode(
      SafeArea.queryApiFreeWindowMode(targetWin),
      SafeArea.resolvedDeviceType(),
      status,
      window.WindowStatusType.MAXIMIZE
    );
    SafeArea.publishFreeWindowMode(inFree);
    if (!SafeArea.freeWindowBound) {
      try {
        if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
          targetWin.on('freeWindowModeChange', SafeArea.onFreeWindowModeChange);
          SafeArea.freeWindowBound = true;
          SafeArea.windowStatusCache.markFreeWindowEventBound(true);
        }
      } catch (_e) {
      }
    }
    if (!SafeArea.titleBtnBound) {
      try {
        if (canIUse('SystemCapability.Window.SessionManager')) {
          targetWin.on('windowTitleButtonRectChange', SafeArea.onTitleButtonRectChange);
          SafeArea.titleBtnBound = true;
        }
      } catch (_e) {
      }
    }
    SafeArea.syncFreeWindowDecorState(targetWin, true);
    if (inFree) {
      DiagLog.record('FREEWIN', 'init_chrome freeWin=1 status=' + String(status) +
        ' decorHidden=' + (SafeArea.windowDecorHidden ? '1' : '0') +
        ' btnRight=' + String(SafeArea.lastTitleBtnRightVp) + ' btnW=' + String(SafeArea.lastTitleBtnWidthVp));
      SafeArea.refreshInsets(targetWin, true);
    }
  }

  private static async applyFreeWindowFullscreenTransition(
    win: window.Window,
    enter: boolean
  ): Promise<void> {
    if (!SafeArea.freeWindowMode) {
      return;
    }
    const codes: FreeWindowStatusCodes = SafeArea.freeWindowStatusCodes();
    const curStatus: number = SafeArea.queryWindowStatusSafe(win);
    const action: FreeWindowFullscreenAction = enter
      ? SafeArea.freeWinFsTracker.planEnter(true, curStatus, codes)
      : SafeArea.freeWinFsTracker.planExit(true, curStatus, codes);

    if (enter) {
      SafeArea.syncFreeWindowDecorState(win, true);
    }
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        if (action === 'maximize_immersive') {
          await win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE);
        } else if (action === 'recover') {
          await win.recover();
        } else if (action === 'exit_immersive') {
          await win.maximize(window.MaximizePresentation.EXIT_IMMERSIVE);
        }
      }
    } catch (err) {
      DiagLog.record('FREEWIN', (enter ? 'fs_enter' : 'fs_exit') + ' err=' + String(err));
    }
    if (!enter) {
      SafeArea.syncFreeWindowDecorState(win, true);
    }
    DiagLog.record('FREEWIN', (enter ? 'fs_enter' : 'fs_exit') +
      ' status=' + String(curStatus) + ' act=' + action);
  }

  private static readonly onWindowStatusChange: (status: window.WindowStatusType) => void =
    (status: window.WindowStatusType): void => {
      SafeArea.windowStatusCache.updateFromEvent(isMultiWindowStatusCode(
        status,
        window.WindowStatusType.FLOATING,
        window.WindowStatusType.SPLIT_SCREEN,
        window.WindowStatusType.MAXIMIZE
      ));
      SafeArea.windowStatusCache.updateStatusFromEvent(
        status,
        window.WindowStatusType.FLOATING,
        window.WindowStatusType.SPLIT_SCREEN,
        window.WindowStatusType.MAXIMIZE
      );
      SafeArea.flushDeferredLandscapeMultiWindowDisableIfReady();
      const win: window.Window | null = SafeArea.mainWin;
      if (win === null) {
        return;
      }
      if (status === window.WindowStatusType.MAXIMIZE && !SafeArea.freeWindowMode) {
        SafeArea.publishFreeWindowMode(true);
        SafeArea.refreshInsets(win, true);
      }
      const externalExited: boolean = SafeArea.freeWinFsTracker.onExternalStatusChange(
        status,
        SafeArea.fullscreenActive,
        SafeArea.freeWindowMode,
        SafeArea.freeWindowStatusCodes()
      );
      if (externalExited) {
        SafeArea.freeWinFsExtExitTick += 1;
        AppStorage.setOrCreate(StorageKeys.FREE_WINDOW_FS_EXTERNAL_EXIT_TICK, SafeArea.freeWinFsExtExitTick);
        DiagLog.record('FREEWIN', 'external_fs_exit status=' + String(status));
      }
      if (SafeArea.freeWindowMode) {
        SafeArea.syncFreeWindowDecorState(win, false);
      }
      SafeArea.reconcileNonPlayerOrientation(false);
    };

  private static refreshWindowStatusCache(win: window.Window): boolean {
    try {
      if (!canIUse('SystemCapability.Window.SessionManager')) {
        if (win === SafeArea.mainWin) {
          SafeArea.windowStatusCache.seed(false);
        }
        return false;
      }
      const status: window.WindowStatusType = win.getWindowStatus();
      if (win === SafeArea.mainWin) {
        SafeArea.windowStatusCache.seedStatus(
          status,
          window.WindowStatusType.FLOATING,
          window.WindowStatusType.SPLIT_SCREEN,
          window.WindowStatusType.MAXIMIZE
        );
        return SafeArea.windowStatusCache.isMultiWindow();
      }
      return isMultiWindowStatusCode(
        status,
        window.WindowStatusType.FLOATING,
        window.WindowStatusType.SPLIT_SCREEN,
        window.WindowStatusType.MAXIMIZE
      );
    } catch (_e) {
      return false;
    }
  }

  private static refreshFreeWindowModeCache(win: window.Window): boolean {
    const freeWin: boolean = resolveFreeWindowMode(
      SafeArea.queryApiFreeWindowMode(win),
      SafeArea.resolvedDeviceType(),
      SafeArea.queryWindowStatusSafe(win),
      window.WindowStatusType.MAXIMIZE
    );
    if (win === SafeArea.mainWin) {
      SafeArea.windowStatusCache.seedFreeWindowMode(freeWin);
      SafeArea.publishFreeWindowMode(freeWin);
    }
    return freeWin;
  }

  private static readonly onAvoidChange: (opts: window.AvoidAreaOptions) => void =
    (opts: window.AvoidAreaOptions): void => {
      if (SafeArea.mainWin === null) {
        return;
      }
      if (SafeArea.rotationInProgress) {
        return;
      }
      // 物理挖孔区在全屏或播放页隐藏状态栏期间仍可能因折叠屏开合、旋转或窗口形态变化而迁移，需独立刷新挖孔快照而不触发全站 topInset 重排
      if (opts.type === window.AvoidAreaType.TYPE_CUTOUT) {
        SafeArea.refreshCutout(SafeArea.mainWin, opts.area);
        if (!SafeArea.shouldHideStatusBar()) {
          SafeArea.refreshInsets(SafeArea.mainWin);
        }
        return;
      }
      if (SafeArea.shouldHideStatusBar()) {
        return;
      }
      if (opts.type === window.AvoidAreaType.TYPE_SYSTEM ||
        opts.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
        SafeArea.refreshInsets(SafeArea.mainWin);
      }
    };

  private static pxToVpRaw(win: window.Window, px: number): number {
    if (!Number.isFinite(px) || px <= 0) {
      return 0;
    }
    try {
      const uiCtx: UIContext = win.getUIContext();
      if (uiCtx !== undefined && uiCtx !== null) {
        const v: number = uiCtx.px2vp(px);
        if (Number.isFinite(v) && v > 0) {
          return v;
        }
      }
    } catch (_e) {
    }
    const fallback: number = AppCtx.px2vp(px);
    return fallback > 0 ? fallback : (px / 3.25);
  }

  private static toVp(win: window.Window, px: number): number {
    if (px <= 0) {
      return 0;
    }
    const raw: number = SafeArea.pxToVpRaw(win, px);
    return raw > 0 ? Math.ceil(raw) : 0;
  }

  private static toCutoutRectVp(win: window.Window, rect: window.Rect | undefined): CutoutRectVp {
    if (rect === undefined || rect === null ||
      !Number.isFinite(rect.width) || !Number.isFinite(rect.height) ||
      rect.width <= 0 || rect.height <= 0) {
      return emptyCutoutRect();
    }
    const leftPx: number = Number.isFinite(rect.left) ? Math.max(0, rect.left) : 0;
    const topPx: number = Number.isFinite(rect.top) ? Math.max(0, rect.top) : 0;
    const rightPx: number = Math.max(leftPx, leftPx + rect.width);
    const bottomPx: number = Math.max(topPx, topPx + rect.height);
    const leftVp: number = Math.max(0, Math.floor(SafeArea.pxToVpRaw(win, leftPx)));
    const topVp: number = Math.max(0, Math.floor(SafeArea.pxToVpRaw(win, topPx)));
    const rightVp: number = Math.ceil(SafeArea.pxToVpRaw(win, rightPx));
    const bottomVp: number = Math.ceil(SafeArea.pxToVpRaw(win, bottomPx));
    return {
      left: leftVp,
      top: topVp,
      width: Math.max(0, rightVp - leftVp),
      height: Math.max(0, bottomVp - topVp)
    };
  }

  /** 刷新当前窗口坐标系下的物理挖孔快照（支持全屏态独立刷新，用于折叠屏全屏常驻状态信息避让摄像头开孔） */
  static refreshCutout(win?: window.Window, areaHint?: window.AvoidArea): void {
    const targetWin: window.Window | null = win !== undefined ? win : SafeArea.mainWin;
    if (targetWin === null) {
      return;
    }
    if (SafeArea.isWindowOffscreenTop(targetWin)) {
      return;
    }
    try {
      const area: window.AvoidArea = areaHint !== undefined
        ? areaHint
        : targetWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      let winW: number = 0;
      let winH: number = 0;
      try {
        const rect: window.Rect = targetWin.getWindowProperties().windowRect;
        if (rect !== undefined && rect.width > 0 && rect.height > 0) {
          winW = Math.round(SafeArea.pxToVpRaw(targetWin, rect.width));
          winH = Math.round(SafeArea.pxToVpRaw(targetWin, rect.height));
        }
      } catch (_we) {
      }
      if (winW <= 0 || winH <= 0) {
        winW = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 0;
        winH = AppStorage.get<number>('playerWinHeightVp') ?? AppStorage.get<number>('winHeightVp') ?? 0;
      }
      if (winW <= 0 || winH <= 0) {
        return;
      }
      const snap: WindowCutoutSnapshot = {
        winW: winW,
        winH: winH,
        top: area !== undefined ? SafeArea.toCutoutRectVp(targetWin, area.topRect) : emptyCutoutRect(),
        right: area !== undefined ? SafeArea.toCutoutRectVp(targetWin, area.rightRect) : emptyCutoutRect(),
        left: area !== undefined ? SafeArea.toCutoutRectVp(targetWin, area.leftRect) : emptyCutoutRect(),
        bottom: area !== undefined ? SafeArea.toCutoutRectVp(targetWin, area.bottomRect) : emptyCutoutRect()
      };
      const serialized: string = serializeCutoutSnapshot(snap);
      const changed: boolean = !SafeArea.cutoutInitialized || SafeArea.lastCutoutBoundsVp !== serialized;
      SafeArea.cutoutInitialized = true;
      SafeArea.lastCutoutBoundsVp = serialized;
      if (AppStorage.get<string>(StorageKeys.CUTOUT_BOUNDS_VP) !== serialized) {
        AppStorage.setOrCreate(StorageKeys.CUTOUT_BOUNDS_VP, serialized);
      }
      if (changed) {
        DiagLog.record('CUTOUT', 'bounds=' + (serialized !== '' ? serialized : 'none'));
      }
    } catch (_e) {
    }
  }

  static getCutoutBoundsVp(): string {
    if (!SafeArea.cutoutInitialized && SafeArea.mainWin !== null) {
      SafeArea.refreshCutout(SafeArea.mainWin);
    }
    const stored: string | undefined = AppStorage.get<string>(StorageKeys.CUTOUT_BOUNDS_VP);
    if (stored !== undefined) {
      return stored;
    }
    return SafeArea.lastCutoutBoundsVp;
  }

  /** 判定全屏主窗口是否处于系统画中画/切后台挂起的负 Y 离屏暂存位置（此时窗口坐标下的 topRect.top 会被整体平移放大） */
  private static isWindowOffscreenTop(win: window.Window): boolean {
    if (SafeArea.isMultiWindowMode(win)) {
      return false;
    }
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      if (rect !== undefined && Number.isFinite(rect.top) && rect.top < -4) {
        return true;
      }
    } catch (_e) {
    }
    return false;
  }

  private static cutoutTopPxOf(win: window.Window): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      if (area === undefined || area.topRect === undefined || area.topRect.height <= 0) {
        return 0;
      }
      const rectTop: number = area.topRect.top;
      if (rectTop < 0 || SafeArea.toVp(win, rectTop) > 32) {
        return 0;
      }
      return rectTop + area.topRect.height;
    } catch (_e) {
      return 0;
    }
  }

  private static bottomPxOf(win: window.Window, kind: window.AvoidAreaType): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(kind);
      if (area === undefined || area.bottomRect === undefined || area.bottomRect.height <= 0) {
        return 0;
      }
      return area.bottomRect.height;
    } catch (_e) {
      return 0;
    }
  }

  /** 画中画还原或前后台恢复后延迟补采一次落定后的安全区，确保主窗口归位到 y=0 后刷新正确值 */
  static scheduleSettledInsetsRefresh(): void {
    if (SafeArea.mainWin === null) {
      return;
    }
    SafeArea.clearSettledInsetsTimers();
    SafeArea.settledInsetsTimer1 = setTimeout(() => {
      SafeArea.settledInsetsTimer1 = -1;
      if (SafeArea.mainWin !== null && !SafeArea.rotationInProgress) {
        if (SafeArea.shouldHideStatusBar()) {
          SafeArea.refreshCutout(SafeArea.mainWin);
        } else {
          SafeArea.refreshInsets(SafeArea.mainWin);
        }
      }
    }, 180);
    SafeArea.settledInsetsTimer2 = setTimeout(() => {
      SafeArea.settledInsetsTimer2 = -1;
      if (SafeArea.mainWin !== null && !SafeArea.rotationInProgress) {
        if (SafeArea.shouldHideStatusBar()) {
          SafeArea.refreshCutout(SafeArea.mainWin);
        } else {
          SafeArea.refreshInsets(SafeArea.mainWin);
        }
      }
    }, 450);
  }

  /** 恢复状态栏可见后刷新安全区：若 SceneBoard 尚未回传 TYPE_SYSTEM 高度，补挂一次落定重采确保跨折叠/旋转不滞留旧值 */
  private static refreshInsetsAfterStatusBarRestore(win: window.Window): void {
    SafeArea.refreshInsets(win, true);
    if (!SafeArea.lastRefreshHadValidSysTop && !SafeArea.shouldHideStatusBar() && SafeArea.mainWin === win) {
      SafeArea.scheduleSettledInsetsRefresh();
    }
  }

  static refreshInsets(win: window.Window, forceWrite: boolean = false): void {
    // 全屏态/纯净沉浸/播放页隐藏状态栏或旋转在途时跳过避让区抖动回写，避免横竖屏旋转与隐藏顶栏期间触发全站 40+ topInset/bottomInset 订阅者无谓重排
    if (!forceWrite && (SafeArea.shouldHideStatusBar() || SafeArea.rotationInProgress)) {
      if (SafeArea.shouldHideStatusBar() && !SafeArea.rotationInProgress) {
        SafeArea.refreshCutout(win);
      }
      return;
    }
    // 系统画中画退后台/还原动画过渡中主窗口会被挂在负 Y 离屏位置，此时避让区坐标失真，延后待主窗口归位后再采
    if (SafeArea.isWindowOffscreenTop(win)) {
      SafeArea.scheduleSettledInsetsRefresh();
      return;
    }
    let sysTop: number = 0;
    try {
      const sysArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      if (sysArea !== undefined && sysArea.topRect !== undefined && sysArea.topRect.height > 0) {
        if (!SafeArea.isMultiWindowMode(win) && sysArea.topRect.top > 12) {
          SafeArea.scheduleSettledInsetsRefresh();
          return;
        }
        sysTop = sysArea.topRect.height;
      }
    } catch (_e) {
    }
    const cutTop: number = SafeArea.cutoutTopPxOf(win);
    const prevTop: number | undefined = AppStorage.get<number>('topInset');
    const prevSysBar: number | undefined = AppStorage.get<number>('sysStatusBarVp');
    const statusHiddenNow: boolean = SafeArea.shouldHideStatusBar();
    const isMultiWin: boolean = SafeArea.isMultiWindowMode(win);
    const sysTopVp: number = SafeArea.toVp(win, sysTop);
    const cutTopVp: number = SafeArea.toVp(win, cutTop);
    const topRes: SafeTopInsetResult = resolveSafeTopInsets({
      statusBarHidden: statusHiddenNow,
      sysTopVp: sysTopVp,
      cutoutTopVp: cutTopVp,
      prevTopInset: prevTop,
      prevSysStatusBarVp: prevSysBar,
      isMultiWindow: isMultiWin
    });
    SafeArea.lastRefreshHadValidSysTop = topRes.hasValidSysTop;
    const restoredTopVp: number = resolveRestoredTopInsetVp(
      statusHiddenNow,
      sysTop,
      cutTop,
      Math.max(sysTopVp, cutTopVp),
      topRes.topInsetVp,
      isMultiWin
    );
    const restoredSysBarVp: number = topRes.sysStatusBarVp;

    const sysBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const navBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const rawBot: number = SafeArea.toVp(win, Math.max(sysBot, navBot));
    const prevBot: number | undefined = AppStorage.get<number>('bottomInset');
    const safePrevBot: number = prevBot !== undefined && Number.isFinite(prevBot) && prevBot >= 8 && prevBot <= 60
      ? Math.ceil(prevBot)
      : 20;

    const resolvedInsets: FreeWindowInsetsResult = resolveFreeWindowInsetsVp(
      SafeArea.freeWindowMode,
      statusHiddenNow,
      Math.max(sysTopVp, cutTopVp),
      sysTopVp,
      rawBot,
      restoredTopVp,
      restoredSysBarVp,
      safePrevBot
    );
    const topVp: number = SafeArea.freeWindowMode ? resolvedInsets.topVp : restoredTopVp;
    const sysBarVp: number = SafeArea.freeWindowMode ? resolvedInsets.sysBarVp : restoredSysBarVp;
    const botVp: number = SafeArea.freeWindowMode
      ? resolvedInsets.botVp
      : (rawBot <= 0 ? safePrevBot : Math.min(60, Math.max(8, Math.ceil(rawBot))));

    if (!statusHiddenNow && prevTop !== topVp) {
      AppStorage.setOrCreate('topInset', topVp);
      DiagLog.record('INSET', 'top=' + String(topVp) + ' prev=' + String(prevTop ?? -1) +
        ' sysPx=' + String(sysTop) + ' cutPx=' + String(cutTop));
    }
    if (!statusHiddenNow && prevSysBar !== sysBarVp) {
      AppStorage.setOrCreate('sysStatusBarVp', sysBarVp);
    }
    if (prevBot !== botVp) {
      AppStorage.setOrCreate('bottomInset', botVp);
    }
    SafeArea.refreshScreenCorners(win, botVp);
    SafeArea.refreshCutout(win);
    if ((topRes.hasValidSysTop || rawBot > 0) && !statusHiddenNow && !SafeArea.rotationInProgress) {
      if (!SafeArea.freeWindowMode) {
        SafeArea.persistInsets(topVp, botVp, sysBarVp);
      }
    }
  }

  private static computeBottomCorners(win: window.Window, botVp: number): number[] {
    if (SafeArea.isMultiWindowMode(win)) {
      return [0, 0];
    }
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
        const corners: Array<display.RoundedCorner> = disp.getRoundedCorner();
        if (corners !== undefined && corners !== null && corners.length > 0) {
          let bl: number = 0;
          let br: number = 0;
          let maxAny: number = 0;
          for (let i = 0; i < corners.length; i++) {
            const c: display.RoundedCorner = corners[i];
            const rVp: number = c !== undefined && c !== null && Number.isFinite(c.radius) && c.radius > 0
              ? SafeArea.toVp(win, c.radius)
              : 0;
            if (rVp > maxAny) {
              maxAny = rVp;
            }
            if (c.type === display.CornerType.BOTTOM_LEFT) {
              bl = rVp;
            } else if (c.type === display.CornerType.BOTTOM_RIGHT) {
              br = rVp;
            }
          }
          if (bl > 0 || br > 0 || maxAny > 0) {
            return [
              Math.min(64, Math.max(0, bl > 0 ? bl : maxAny)),
              Math.min(64, Math.max(0, br > 0 ? br : maxAny))
            ];
          }
        }
      }
    } catch (_e) {
    }
    if (SafeArea.isLargeScreenFormFactor()) {
      return [18, 18];
    }
    const safeBot: number = Number.isFinite(botVp) && botVp > 0 ? botVp : 20;
    const est: number = Math.min(44, Math.max(32, Math.round(safeBot * 1.35)));
    return [est, est];
  }

  static refreshScreenCorners(win?: window.Window, botVpHint?: number): void {
    const targetWin: window.Window | null = win !== undefined ? win : SafeArea.mainWin;
    if (targetWin === null) {
      return;
    }
    const botVp: number = botVpHint !== undefined && Number.isFinite(botVpHint) && botVpHint > 0
      ? botVpHint
      : (AppStorage.get<number>('bottomInset') ?? 20);
    const pair: number[] = SafeArea.computeBottomCorners(targetWin, botVp);
    const bl: number = pair[0];
    const br: number = pair[1];
    SafeArea.bottomLeftCornerVp = bl;
    SafeArea.bottomRightCornerVp = br;
    if (AppStorage.get<number>('screenCornerBL') !== bl) {
      AppStorage.setOrCreate('screenCornerBL', bl);
    }
    if (AppStorage.get<number>('screenCornerBR') !== br) {
      AppStorage.setOrCreate('screenCornerBR', br);
    }
  }

  static getBottomCornerRadiusVp(isLeft: boolean): number {
    const cached: number = isLeft ? SafeArea.bottomLeftCornerVp : SafeArea.bottomRightCornerVp;
    if (cached > 0) {
      return cached;
    }
    const key: string = isLeft ? 'screenCornerBL' : 'screenCornerBR';
    const stored: number | undefined = AppStorage.get<number>(key);
    if (stored !== undefined && Number.isFinite(stored) && stored >= 0) {
      return stored;
    }
    if (SafeArea.mainWin !== null) {
      SafeArea.refreshScreenCorners(SafeArea.mainWin);
      return isLeft ? SafeArea.bottomLeftCornerVp : SafeArea.bottomRightCornerVp;
    }
    return SafeArea.isLargeScreenFormFactor() ? 18 : 34;
  }

  /** 根据底部圆角半径与距底边高度计算防裁切水平内缩距离（兼容连续曲率超椭圆圆角） */
  static cornerHorizontalInsetVp(cornerRadiusVp: number, distanceFromBottomVp: number): number {
    if (!Number.isFinite(cornerRadiusVp) || cornerRadiusVp <= 0) {
      return 0;
    }
    const h: number = Math.max(0, Number.isFinite(distanceFromBottomVp) ? distanceFromBottomVp : 0);
    if (h >= cornerRadiusVp) {
      return 0;
    }
    if (h <= 0.5) {
      return Math.ceil(cornerRadiusVp) + 2;
    }
    const dy: number = cornerRadiusVp - h;
    const circleInset: number = cornerRadiusVp - Math.sqrt(Math.max(0, cornerRadiusVp * cornerRadiusVp - dy * dy));
    return Math.min(Math.ceil(cornerRadiusVp) + 2, Math.ceil(circleInset * 1.15) + 2);
  }

  static refreshCurrentInsets(): void {
    if (SafeArea.mainWin !== null) {
      SafeArea.refreshInsets(SafeArea.mainWin);
    }
  }

  static isFullscreenActive(): boolean {
    return SafeArea.fullscreenActive;
  }

  /** 在 loadContent 生效后及全屏旋转前后同步窗口原生不透明底色，杜绝横竖屏旋转瞬间透出桌面壁纸 */
  static syncWindowBackground(bg: string = '', updateAppTheme: boolean = true): void {
    const clean: string = bg.trim();
    if (clean !== '' && updateAppTheme) {
      SafeArea.appThemeBg = clean;
    }
    const target: string = clean !== '' ? clean : SafeArea.appThemeBg;
    if (SafeArea.mainWin === null || target === '') {
      return;
    }
    try {
      SafeArea.mainWin.setWindowBackgroundColor(target);
    } catch (_e) {
    }
  }

  private static async applySystemBarVisibility(
    win: window.Window,
    hideStatusBar: boolean,
    hideNavigationIndicator: boolean,
    enableAnimation: boolean = false
  ): Promise<void> {
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        await Promise.all([
          win.setSpecificSystemBarEnabled('status', !hideStatusBar, enableAnimation).catch(() => {}),
          win.setSpecificSystemBarEnabled('navigation', false, false).catch(() => {}),
          win.setSpecificSystemBarEnabled('navigationIndicator', !hideNavigationIndicator, enableAnimation).catch(() => {})
        ]);
        return;
      }
    } catch (_e) {
    }
    try {
      await win.setWindowSystemBarEnable(hideStatusBar ? [] : ['status']);
    } catch (_e) {
    }
  }

  private static async syncActiveSystemBarVisibility(
    win: window.Window,
    enableAnimation: boolean = false
  ): Promise<void> {
    const vis: SystemBarVisibilityState = resolveSystemBarVisibility(
      SafeArea.fullscreenActive,
      SafeArea.immersiveBarTokens.size,
      SafeArea.statusBarHiddenTokens.size
    );
    await SafeArea.applySystemBarVisibility(win, vis.hideStatusBar, vis.hideNavigationIndicator, enableAnimation);
  }

  static attach(win: window.Window): void {
    if (SafeArea.mainWin !== null && SafeArea.mainWin !== win) {
      if (SafeArea.avoidBound) {
        try {
          SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
        } catch (_e) {
        }
        SafeArea.avoidBound = false;
      }
      if (SafeArea.rotationBound) {
        try {
          SafeArea.mainWin.off('rotationChange', SafeArea.onRotationChange);
        } catch (_e) {
        }
        SafeArea.rotationBound = false;
      }
      if (SafeArea.windowStatusCache.isEventBound()) {
        try {
          SafeArea.mainWin.off('windowStatusChange', SafeArea.onWindowStatusChange);
        } catch (_e) {
        }
      }
      if (SafeArea.freeWindowBound || SafeArea.windowStatusCache.isFreeWindowEventBound()) {
        try {
          SafeArea.mainWin.off('freeWindowModeChange', SafeArea.onFreeWindowModeChange);
        } catch (_e) {
        }
      }
      SafeArea.freeWindowBound = false;
      if (SafeArea.titleBtnBound) {
        try {
          SafeArea.mainWin.off('windowTitleButtonRectChange', SafeArea.onTitleButtonRectChange);
        } catch (_e) {
        }
        SafeArea.titleBtnBound = false;
      }
      SafeArea.windowStatusCache.reset();
      SafeArea.lastAppliedDecorVisible = -1;
      SafeArea.lastAppliedDecorDark = -1;
    }
    SafeArea.mainWin = win;
    SafeArea.refreshWindowStatusCache(win);
    SafeArea.refreshFreeWindowModeCache(win);
    if (!SafeArea.windowStatusCache.isEventBound()) {
      try {
        if (canIUse('SystemCapability.Window.SessionManager')) {
          win.on('windowStatusChange', SafeArea.onWindowStatusChange);
          SafeArea.windowStatusCache.markEventBound(true);
        }
      } catch (_e) {
      }
    }
    if (!SafeArea.freeWindowBound) {
      try {
        if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
          win.on('freeWindowModeChange', SafeArea.onFreeWindowModeChange);
          SafeArea.freeWindowBound = true;
          SafeArea.windowStatusCache.markFreeWindowEventBound(true);
        }
      } catch (_e) {
      }
    }
    SafeArea.keepScreenOnCoord.markWindowChanged();
    SafeArea.landscapeMultiWinCoord.markWindowChanged();
    SafeArea.brightnessTracker.reset();
    SafeArea.refreshInsets(win, true);
    if (!SafeArea.avoidBound) {
      try {
        win.on('avoidAreaChange', SafeArea.onAvoidChange);
        SafeArea.avoidBound = true;
      } catch (_e) {
      }
    }
    if (!SafeArea.rotationBound) {
      try {
        if (canIUse('SystemCapability.Window.SessionManager')) {
          win.on('rotationChange', SafeArea.onRotationChange);
          SafeArea.rotationBound = true;
        }
      } catch (_e) {
      }
    }
    if (SafeArea.hasPendingBar) {
      SafeArea.syncSystemBar(SafeArea.lastDark, SafeArea.lastBg);
    }
    SafeArea.syncWindowBackground((SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) ? '#000000' : SafeArea.appThemeBg, false);
    if (SafeArea.shouldHideStatusBar()) {
      void SafeArea.syncActiveSystemBarVisibility(win, false);
    }
    if (SafeArea.wideGamutTokens.size > 0) {
      void SafeArea.syncWideGamutAsync();
    }
    if (SafeArea.keepScreenOnCoord.wantOn()) {
      void SafeArea.syncKeepScreenOnAsync(true);
    }
    if (SafeArea.landscapeMultiWinCoord.wantEnabled()) {
      void SafeArea.syncLandscapeMultiWindowAsync(true);
    }
    SafeArea.reconcileNonPlayerOrientation(false);
  }

  static detach(): void {
    if (SafeArea.mainWin !== null) {
      if (SafeArea.avoidBound) {
        try {
          SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
        } catch (_e) {
        }
        SafeArea.avoidBound = false;
      }
      if (SafeArea.rotationBound) {
        try {
          SafeArea.mainWin.off('rotationChange', SafeArea.onRotationChange);
        } catch (_e) {
        }
        SafeArea.rotationBound = false;
      }
      if (SafeArea.windowStatusCache.isEventBound()) {
        try {
          SafeArea.mainWin.off('windowStatusChange', SafeArea.onWindowStatusChange);
        } catch (_e) {
        }
      }
      if (SafeArea.freeWindowBound || SafeArea.windowStatusCache.isFreeWindowEventBound()) {
        try {
          SafeArea.mainWin.off('freeWindowModeChange', SafeArea.onFreeWindowModeChange);
        } catch (_e) {
        }
      }
      SafeArea.freeWindowBound = false;
      if (SafeArea.titleBtnBound) {
        try {
          SafeArea.mainWin.off('windowTitleButtonRectChange', SafeArea.onTitleButtonRectChange);
        } catch (_e) {
        }
        SafeArea.titleBtnBound = false;
      }
    }
    SafeArea.windowStatusCache.reset();
    SafeArea.freeWinFsTracker.reset();
    SafeArea.freeWindowMode = false;
    SafeArea.windowDecorHidden = false;
    SafeArea.lastTitleBtnRightVp = 0;
    SafeArea.lastTitleBtnWidthVp = 0;
    SafeArea.lastAppliedDecorVisible = -1;
    SafeArea.lastAppliedDecorDark = -1;
    AppStorage.setOrCreate(StorageKeys.FREE_WINDOW_MODE, false);
    AppStorage.setOrCreate(StorageKeys.WINDOW_DECOR_HIDDEN, false);
    AppStorage.setOrCreate(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP, 0);
    SafeArea.clearRotationGuardTimer();
    SafeArea.clearPostRotateOrientTimer();
    SafeArea.rotationInProgress = false;
    AppStorage.setOrCreate('windowRotating', false);
    SafeArea.pendingPostRotateExitRestore = false;
    SafeArea.pendingPostRotateOrient = null;
    SafeArea.barApplied = false;
    SafeArea.fullscreenActive = false;
    SafeArea.immersiveBarTokens.clear();
    SafeArea.statusBarHiddenTokens.clear();
    AppStorage.setOrCreate('immersiveBarsActive', false);
    AppStorage.setOrCreate('playerStatusBarHiddenActive', false);
    AppStorage.setOrCreate('playerFullscreenActive', false);
    SafeArea.wideGamutActive = false;
    SafeArea.keepScreenOnCoord.reset();
    SafeArea.landscapeMultiWinCoord.reset();
    SafeArea.landscapeMultiWinDeferredDisable = false;
    SafeArea.brightnessTracker.reset();
    SafeArea.forcedLandscapeFromLargePortrait = false;
    SafeArea.playerPortraitLocked = false;
    SafeArea.playerScreenLocked = false;
    SafeArea.playerOrientationTokens.clear();
    SafeArea.storyOrientationTokens.clear();
    AppStorage.setOrCreate('playerRouteActive', false);
    SafeArea.clearPersistInsetsTimer();
    SafeArea.clearSettledInsetsTimers();
    SafeArea.lastRefreshHadValidSysTop = false;
    SafeArea.stopGravityRotationWatch();
    SafeArea.fullscreenReqSeq += 1;
    SafeArea.lastCutoutBoundsVp = '';
    SafeArea.cutoutInitialized = false;
    SafeArea.carDisplayEvaluated = false;
    SafeArea.carDisplayState = inactiveCarDisplayState();
    SafeArea.lastCarAutoExpandedDisplayId = -1;
    SafeArea.mainWin = null;
  }

  static syncSystemBar(dark: boolean, bg: string = '', force: boolean = false): void {
    void SafeArea.syncSystemBarAsync(dark, bg, force);
  }

  static async syncSystemBarAsync(dark: boolean, bg: string = '', force: boolean = false): Promise<void> {
    const effectiveDark: boolean = SafeArea.activeDarkTokens.size > 0 ? true : dark;
    const effectiveBg: string = SafeArea.activeDarkTokens.size > 0 ? '#000000' : bg;
    SafeArea.lastDark = effectiveDark;
    if (effectiveBg !== '') {
      SafeArea.lastBg = effectiveBg;
    }
    SafeArea.hasPendingBar = true;
    if (SafeArea.mainWin === null) {
      return;
    }
    if (!force && SafeArea.barApplied && SafeArea.appliedBarDark === effectiveDark && SafeArea.appliedBarBg === SafeArea.lastBg) {
      return;
    }
    SafeArea.barApplied = true;
    SafeArea.appliedBarDark = effectiveDark;
    SafeArea.appliedBarBg = SafeArea.lastBg;
    const contentColor: string = effectiveDark ? '#FFFFFF' : '#000000';
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      statusBarContentColor: contentColor,
      isStatusBarLightIcon: effectiveDark,
      navigationBarColor: '#00000000',
      navigationBarContentColor: contentColor,
      isNavigationBarLightIcon: effectiveDark
    };
    try {
      await SafeArea.mainWin.setWindowSystemBarProperties(props);
    } catch (_e) {
      SafeArea.barApplied = false;
    }
    SafeArea.syncFreeWindowDecorButtonTheme(SafeArea.mainWin, effectiveDark, force);
  }

  static enterPlayerOrientationScope(token: string): void {
    if (token !== '') {
      SafeArea.playerOrientationTokens.add(token);
    }
    if (AppStorage.get<boolean>('playerRouteActive') !== true) {
      AppStorage.setOrCreate('playerRouteActive', true);
    }
  }

  static leavePlayerOrientationScope(token: string): void {
    if (token !== '') {
      SafeArea.playerOrientationTokens.delete(token);
    }
    SafeArea.finalizeOrientationScopeState();
    SafeArea.reconcileNonPlayerOrientation(false);
  }

  /** 收口点播/直播/Story 方向作用域增删后的公共清理，避免两条生命周期重复维护状态 */
  private static finalizeOrientationScopeState(): void {
    const activeNow: boolean = SafeArea.isPlayerOrientationManaged();
    if (AppStorage.get<boolean>('playerRouteActive') !== activeNow) {
      AppStorage.setOrCreate('playerRouteActive', activeNow);
    }
    if (!activeNow) {
      if (SafeArea.landscapeMultiWinCoord.wantEnabled() || SafeArea.landscapeMultiWinCoord.isApplied()) {
        void SafeArea.syncLandscapeMultiWindow(false);
      }
      if (SafeArea.mainWin !== null && SafeArea.freeWinFsTracker.hasPendingRestore()) {
        void SafeArea.applyFreeWindowFullscreenTransition(SafeArea.mainWin, false);
      }
      if (SafeArea.onPlayerScopeEmptyHook !== null) {
        SafeArea.onPlayerScopeEmptyHook();
      }
    }
  }

  /** 登记 Story 竖屏连刷方向作用域：既延后后台视口重排，又受「非播放页与竖屏播放锁定竖屏」策略统一托管 */
  static enterStoryOrientationScope(token: string): void {
    if (token !== '') {
      SafeArea.storyOrientationTokens.add(token);
    }
    if (AppStorage.get<boolean>('playerRouteActive') !== true) {
      AppStorage.setOrCreate('playerRouteActive', true);
    }
    SafeArea.reconcileNonPlayerOrientation(false);
  }

  static leaveStoryOrientationScope(token: string): void {
    if (token !== '') {
      SafeArea.storyOrientationTokens.delete(token);
    }
    SafeArea.finalizeOrientationScopeState();
    SafeArea.reconcileNonPlayerOrientation(false);
  }

  static isPlayerOrientationManaged(): boolean {
    return SafeArea.playerOrientationTokens.size > 0 || SafeArea.storyOrientationTokens.size > 0;
  }

  static hasVideoPlayerOrientationScope(): boolean {
    return SafeArea.playerOrientationTokens.size > 0;
  }

  static isNonPlayerPortraitLockEnabled(): boolean {
    const stored: boolean | undefined = AppStorage.get<boolean>(StorageKeys.LOCK_NON_PLAYER_PORTRAIT);
    if (stored === undefined) {
      return LOCK_NON_PLAYER_PORTRAIT_DEFAULT;
    }
    return normalizeLockNonPlayerPortrait(stored);
  }

  private static resolveBaselineNonPlayerOrientation(win: window.Window): window.Orientation {
    const kind: AppBaselineOrientationKind = resolveNonPlayerOrientationKind({
      lockNonPlayerPortrait: SafeArea.isNonPlayerPortraitLockEnabled(),
      isLargeScreen: SafeArea.isLargeScreenFormFactor(),
      isMultiWindow: SafeArea.isMultiWindowMode(win)
    });
    return kind === 'portrait' ? window.Orientation.PORTRAIT : SafeArea.defaultAutoRotation();
  }

  private static defaultAutoRotation(): window.Orientation {
    try {
      if (canIUse('SystemCapability.Window.SessionManager')) {
        return window.Orientation.AUTO_ROTATION_UNSPECIFIED;
      }
    } catch (_e) {
    }
    return window.Orientation.AUTO_ROTATION_RESTRICTED;
  }

  private static isStaleOrientationPolicy(orient: window.Orientation): boolean {
    return orient !== window.Orientation.AUTO_ROTATION_UNSPECIFIED &&
      orient !== window.Orientation.AUTO_ROTATION_RESTRICTED &&
      orient !== window.Orientation.AUTO_ROTATION &&
      orient !== window.Orientation.UNSPECIFIED &&
      orient !== window.Orientation.FOLLOW_DESKTOP;
  }

  /** 判定当前硬件是否为折叠屏设备（不含直板手机、平板与 2in1；复用进程级缓存避免每帧跨 IPC 查询） */
  static isFoldableDevice(): boolean {
    return SafeArea.resolvedIsFoldable();
  }

  /** 判定当前设备是否为平板 / 2in1 / 车机终端形态（不含手机与各类折叠屏） */
  static isTabletOrDesktopDevice(): boolean {
    const devType: string = SafeArea.resolvedDeviceType();
    return devType === 'tablet' || devType === '2in1' || devType === 'car';
  }

  /** 判定当前窗口是否处于手机流转到车机（或原生车机）大屏模式 */
  static isCarLargeScreenActive(): boolean {
    if (!SafeArea.carDisplayEvaluated) {
      SafeArea.refreshCarDisplayState(false);
    }
    return SafeArea.carDisplayState.active;
  }

  private static clearStaleOrientationForCarLargeScreen(win: window.Window): void {
    let curOrient: window.Orientation = window.Orientation.UNSPECIFIED;
    try {
      curOrient = win.getPreferredOrientation();
    } catch (_e) {
      return;
    }
    if (!SafeArea.playerPortraitLocked && !SafeArea.playerScreenLocked && !SafeArea.isStaleOrientationPolicy(curOrient)) {
      return;
    }
    SafeArea.playerPortraitLocked = false;
    SafeArea.playerScreenLocked = false;
    SafeArea.forcedLandscapeFromLargePortrait = false;
    void SafeArea.applyOrientationIfNeeded(win, SafeArea.defaultAutoRotation(), true);
  }

  private static tryExpandCarLargeScreenWindow(win: window.Window): void {
    SafeArea.clearStaleOrientationForCarLargeScreen(win);
    try {
      if (!canIUse('SystemCapability.Window.SessionManager')) {
        return;
      }
      const status: window.WindowStatusType = win.getWindowStatus();
      if (status === window.WindowStatusType.FLOATING) {
        void SafeArea.syncLandscapeMultiWindow(true, false);
        void win.maximize(window.MaximizePresentation.ENTER_IMMERSIVE).catch(() => {});
      }
    } catch (_e) {
    }
  }

  /**
   * 实时评估当前主窗口的车机超级桌面 / HiCar / 外部大屏连接态，并在首次迁入车机屏时释放手机竖屏锁、
   * 按需请求车机大屏展开；流转回手机主屏时自动清理临时横向多窗状态。
   */
  static refreshCarDisplayState(allowWindowExpand: boolean = false): CarDisplayState {
    const wasActive: boolean = SafeArea.carDisplayState.active;
    const devType: string = SafeArea.resolvedDeviceType();
    const enabled: boolean = CarDisplayMonitor.isAutoLargeScreenEnabled();
    const winDisplayId: number = SafeArea.currentWindowDisplayId();
    let defaultDisplayId: number = 0;
    try {
      const defDisp: display.Display = display.getDefaultDisplaySync();
      if (defDisp !== undefined && typeof defDisp.id === 'number' && defDisp.id >= 0) {
        defaultDisplayId = Math.floor(defDisp.id);
      }
    } catch (_de) {
    }

    let dispWVp: number = 0;
    let dispHVp: number = 0;
    try {
      const curDisp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      const customD: number = DisplayScale.activeCustomDensity();
      const density: number = curDisp.densityPixels > 0 ? curDisp.densityPixels : (customD > 0 ? customD : 3.0);
      if (density > 0 && curDisp.width > 0 && curDisp.height > 0) {
        dispWVp = Math.round(curDisp.width / density);
        dispHVp = Math.round(curDisp.height / density);
      }
    } catch (_ce) {
    }

    let winWVp: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 0;
    let winHVp: number = AppStorage.get<number>('playerWinHeightVp') ?? AppStorage.get<number>('winHeightVp') ?? 0;
    const win: window.Window | null = SafeArea.mainWin;
    if (win !== null) {
      try {
        const rect: window.Rect = win.getWindowProperties().windowRect;
        if (rect !== undefined && rect.width > 0 && rect.height > 0) {
          const rw: number = Math.round(SafeArea.pxToVpRaw(win, rect.width));
          const rh: number = Math.round(SafeArea.pxToVpRaw(win, rect.height));
          if (rw > 0 && rh > 0) {
            winWVp = rw;
            winHVp = rh;
          }
        }
      } catch (_we) {
      }
    }

    const next: CarDisplayState = evaluateCarDisplayState({
      enabled: enabled,
      deviceType: devType,
      winDisplayId: winDisplayId,
      defaultDisplayId: defaultDisplayId,
      displayWidthVp: dispWVp,
      displayHeightVp: dispHVp,
      winWidthVp: winWVp,
      winHeightVp: winHVp,
      signals: CarDisplayMonitor.getSignalSnapshot()
    });

    SafeArea.carDisplayEvaluated = true;
    SafeArea.carDisplayState = next;
    CarDisplayMonitor.publishState(next);

    if (next.active) {
      if (win !== null) {
        SafeArea.clearStaleOrientationForCarLargeScreen(win);
        if (allowWindowExpand && shouldAutoExpandCarWindow(next, SafeArea.lastCarAutoExpandedDisplayId)) {
          SafeArea.lastCarAutoExpandedDisplayId = next.matchedDisplayId;
          SafeArea.tryExpandCarLargeScreenWindow(win);
        }
      }
    } else if (wasActive) {
      SafeArea.lastCarAutoExpandedDisplayId = -1;
      if (!SafeArea.fullscreenActive &&
        (SafeArea.landscapeMultiWinCoord.wantEnabled() || SafeArea.landscapeMultiWinCoord.isApplied())) {
        void SafeArea.syncLandscapeMultiWindow(false);
      }
      SafeArea.reconcileNonPlayerOrientation(false);
    }
    return next;
  }

  /** 判定当前是否为平板 / 2in1 / 车机 / 展开态大屏折叠机 / 手机流转车机大屏等自由横竖屏形态 */
  static isLargeScreenFormFactor(): boolean {
    const devType: string = SafeArea.resolvedDeviceType();
    const carActive: boolean = SafeArea.isCarLargeScreenActive();
    const foldable: boolean = SafeArea.resolvedIsFoldable();
    if (devType === 'tablet' || devType === '2in1' || devType === 'car' || carActive) {
      return true;
    }
    if (devType === 'phone' && !foldable) {
      return false;
    }
    let multiWin: boolean = false;
    let winShortEdgeVp: number = 0;
    let displayShortEdgeVp: number = 0;
    try {
      if (SafeArea.mainWin !== null) {
        multiWin = SafeArea.isMultiWindowMode(SafeArea.mainWin);
        if (!multiWin) {
          try {
            const rect: window.Rect = SafeArea.mainWin.getWindowProperties().windowRect;
            if (rect !== undefined && rect.width > 0 && rect.height > 0) {
              winShortEdgeVp = SafeArea.toVp(SafeArea.mainWin, Math.min(rect.width, rect.height));
            }
          } catch (_we) {
          }
        }
      }
      const disp: display.Display = SafeArea.resolveCurrentWindowDisplay();
      const customD: number = DisplayScale.activeCustomDensity();
      const density: number = customD > 0 ? customD : disp.densityPixels;
      if (density > 0 && disp.width > 0 && disp.height > 0) {
        displayShortEdgeVp = Math.min(disp.width, disp.height) / density;
      }
    } catch (_e) {
    }
    return resolveLargeScreenFormFactor({
      deviceType: devType,
      foldable: foldable,
      carDisplayActive: carActive,
      multiWindow: multiWin,
      winShortEdgeVp: winShortEdgeVp,
      displayShortEdgeVp: displayShortEdgeVp
    });
  }

  /** 判定当前主窗口是否为近似正方形屏（如双折叠方形内屏，长短边比 < 1.2，点击全屏不应强转 90°） */
  private static isNearSquareWindow(win: window.Window): boolean {
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      if (rect !== undefined && rect.width > 0 && rect.height > 0) {
        const longEdge: number = Math.max(rect.width, rect.height);
        const shortEdge: number = Math.min(rect.width, rect.height);
        return shortEdge > 0 && (longEdge / shortEdge) < 1.2;
      }
    } catch (_e) {
    }
    const w: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 0;
    const h: number = AppStorage.get<number>('playerWinHeightVp') ?? AppStorage.get<number>('winHeightVp') ?? 0;
    if (w > 0 && h > 0) {
      return (Math.max(w, h) / Math.min(w, h)) < 1.2;
    }
    return false;
  }

  static isCurrentNearSquare(): boolean {
    if (SafeArea.mainWin === null) {
      return false;
    }
    return SafeArea.isNearSquareWindow(SafeArea.mainWin);
  }

  /** 判定当前主窗口是否处于自由多窗 / 分屏 / 桌面最大化模式（优先读取事件驱动缓存，消除构建期同步 Binder IPC 风暴） */
  private static isMultiWindowMode(win: window.Window): boolean {
    if (SafeArea.windowStatusCache.canUseCached(win === SafeArea.mainWin)) {
      return SafeArea.windowStatusCache.isMultiWindow();
    }
    return SafeArea.refreshWindowStatusCache(win);
  }

  static isCurrentMultiWindow(): boolean {
    if (SafeArea.mainWin === null) {
      return false;
    }
    return SafeArea.isMultiWindowMode(SafeArea.mainWin);
  }

  /** 判断从竖屏手动进入横屏全屏时是否会触发系统旋转至横屏（供播放页等待 windowSizeChange 同步切态，消除旋转前黑屏跳变） */
  static willEnterLandscapeOnFullscreen(portraitVideo: boolean = false): boolean {
    if (SafeArea.mainWin === null || portraitVideo) {
      return false;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isMultiWindowMode(win)) {
      return false;
    }
    if (SafeArea.isWindowLandscape(win)) {
      return false;
    }
    if (SafeArea.isLargeScreenFormFactor()) {
      return !SafeArea.isNearSquareWindow(win);
    }
    return true;
  }

  /** 判断从横屏全屏手动退出时是否会触发系统旋转回竖屏（供播放页延迟展开竖屏详情区，避免横屏态先闪现详情页再旋转） */
  static willRestorePortraitOnExitFullscreen(): boolean {
    if (SafeArea.mainWin === null) {
      return false;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isMultiWindowMode(win)) {
      return false;
    }
    if (!SafeArea.isWindowLandscape(win)) {
      return false;
    }
    if (SafeArea.isLargeScreenFormFactor()) {
      return SafeArea.forcedLandscapeFromLargePortrait && SafeArea.isSystemRotationLocked();
    }
    return true;
  }

  private static isWindowLandscape(win: window.Window): boolean {
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      if (rect !== undefined && rect.width > 0 && rect.height > 0) {
        return rect.width > rect.height;
      }
    } catch (_e) {
    }
    const w: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 0;
    const h: number = AppStorage.get<number>('playerWinHeightVp') ?? AppStorage.get<number>('winHeightVp') ?? 0;
    return w > h && w > 0;
  }

  static isSystemRotationLocked(): boolean {
    try {
      const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
      if (ctx === null) {
        return false;
      }
      const val: string = settings.getValueSync(ctx, settings.general.ACCELEROMETER_ROTATION_STATUS, '1');
      return val === '0';
    } catch (_e) {
      return false;
    }
  }

  private static async applyOrientationIfNeeded(
    win: window.Window,
    target: window.Orientation,
    force: boolean = false
  ): Promise<void> {
    if (!force) {
      try {
        const cur: window.Orientation = win.getPreferredOrientation();
        if (target === window.Orientation.AUTO_ROTATION_UNSPECIFIED ||
          target === window.Orientation.AUTO_ROTATION_RESTRICTED) {
          if (cur === target) {
            return;
          }
        } else if (target === window.Orientation.PORTRAIT) {
          if (cur === window.Orientation.PORTRAIT && !SafeArea.isWindowLandscape(win)) {
            return;
          }
        }
      } catch (_e) {
      }
    }
    try {
      await win.setPreferredOrientation(target);
    } catch (_e) {
    }
  }

  /**
   * 同步鸿蒙智慧多窗横向小窗使能状态（需配合 module.json5 preferMultiWindowOrientation="landscape_auto"）：
   * - 直板机、折叠外屏与各设备全屏态横屏全屏播放时开启，支持全屏上滑直接以 16:9 横向小窗呈现；
   * - 平板与折叠屏展开态在已处于悬浮窗/分屏或自由多窗时，若此前未开启过横向小窗则不强切，避免退出全屏返回时
   *   被系统重置为最小悬浮窗比例（#807）；
   * - 已开启横向多窗后若当前处于悬浮窗/分屏/自由多窗（例如全屏播放上滑进入悬浮窗），退出全屏、离页或切 Story
   *   时不强发 disable，避免系统重置用户拖拽/缩放后的窗口尺寸，待窗口离开多窗态后再补发关闭（#852）；
   * - 退出全屏、竖屏视频全屏或离开播放页时按需关闭，恢复常规小窗。
   */
  static async syncLandscapeMultiWindow(enable: boolean, force: boolean = false): Promise<void> {
    if (!enable && SafeArea.landscapeMultiWinCoord.isEnabledOrDrainingEnable()) {
      const state: LandscapeMultiWindowWindowState = SafeArea.readLandscapeMultiWindowState();
      if (shouldDeferLandscapeMultiWindowDisable(state)) {
        SafeArea.landscapeMultiWinDeferredDisable = true;
        DiagLog.record(
          'MULTIWIN',
          'defer_off float=' + (state.isFloatingWindow ? '1' : '0') +
            ' split=' + (state.isSplitScreenWindow ? '1' : '0') +
            ' max=' + (state.isMaximizedWindow ? '1' : '0') +
            ' free=' + (state.isFreeWindowMode ? '1' : '0') +
            ' large=' + (state.isLargeScreen ? '1' : '0')
        );
        return;
      }
    }
    if (SafeArea.landscapeMultiWinDeferredDisable) {
      SafeArea.landscapeMultiWinDeferredDisable = false;
      DiagLog.record('MULTIWIN', 'deferred_off_settled');
    }
    SafeArea.landscapeMultiWinCoord.setDesired(enable);
    await SafeArea.syncLandscapeMultiWindowAsync(force);
  }

  private static readLandscapeMultiWindowState(): LandscapeMultiWindowWindowState {
    let isFloating: boolean = false;
    let isSplitScreen: boolean = false;
    let isMaximized: boolean = false;
    let isFreeWin: boolean = false;
    const win: window.Window | null = SafeArea.mainWin;
    if (win !== null) {
      if (SafeArea.windowStatusCache.needsFallbackRefresh()) {
        SafeArea.refreshWindowStatusCache(win);
      }
      if (SafeArea.windowStatusCache.needsFreeWindowFallbackRefresh()) {
        SafeArea.refreshFreeWindowModeCache(win);
      }
      isFloating = SafeArea.windowStatusCache.isFloating();
      isSplitScreen = SafeArea.windowStatusCache.isSplitScreen();
      isMaximized = SafeArea.windowStatusCache.isMaximized();
      isFreeWin = SafeArea.windowStatusCache.isFreeWindowMode();
    }
    return {
      isFloatingWindow: isFloating,
      isSplitScreenWindow: isSplitScreen,
      isMaximizedWindow: isMaximized,
      isFreeWindowMode: isFreeWin,
      isLargeScreen: SafeArea.isLargeScreenFormFactor()
    };
  }

  private static flushDeferredLandscapeMultiWindowDisableIfReady(): void {
    if (!SafeArea.landscapeMultiWinDeferredDisable) {
      return;
    }
    const state: LandscapeMultiWindowWindowState = SafeArea.readLandscapeMultiWindowState();
    if (shouldDeferLandscapeMultiWindowDisable(state)) {
      return;
    }
    void SafeArea.syncLandscapeMultiWindow(false).catch(() => {});
  }

  static async syncLandscapeMultiWindowForPlayer(
    isFullscreen: boolean,
    portraitFullscreen: boolean,
    force: boolean = false
  ): Promise<void> {
    const state: LandscapeMultiWindowWindowState = SafeArea.readLandscapeMultiWindowState();
    const currentlyEnabledOrPending: boolean = SafeArea.landscapeMultiWinCoord.isEnabledOrDrainingEnable();
    const baseEnable: boolean = shouldEnableLandscapeMultiWindow(isFullscreen, portraitFullscreen);
    const wantEnable: boolean = resolveLandscapeMultiWindowTarget({
      fullscreen: isFullscreen,
      portraitFullscreen: portraitFullscreen,
      isFloatingWindow: state.isFloatingWindow,
      isSplitScreenWindow: state.isSplitScreenWindow,
      isMaximizedWindow: state.isMaximizedWindow,
      isFreeWindowMode: state.isFreeWindowMode,
      isLargeScreen: state.isLargeScreen,
      currentlyEnabledOrPending: currentlyEnabledOrPending
    });
    if (baseEnable && !wantEnable) {
      DiagLog.record(
        'MULTIWIN',
        'preserve_ratio float=' + (state.isFloatingWindow ? '1' : '0') +
          ' split=' + (state.isSplitScreenWindow ? '1' : '0') +
          ' max=' + (state.isMaximizedWindow ? '1' : '0') +
          ' free=' + (state.isFreeWindowMode ? '1' : '0') +
          ' large=' + (state.isLargeScreen ? '1' : '0')
      );
    }
    const effectiveForce: boolean = shouldForceLandscapeMultiWindowSync(
      wantEnable,
      force,
      currentlyEnabledOrPending
    );
    await SafeArea.syncLandscapeMultiWindow(wantEnable, effectiveForce);
  }

  private static async syncLandscapeMultiWindowAsync(force: boolean = false): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    await SafeArea.landscapeMultiWinCoord.sync(async (wantEnable: boolean): Promise<boolean> => {
      const liveWin: window.Window | null = SafeArea.mainWin;
      if (liveWin === null) {
        return false;
      }
      try {
        if (!canIUse('SystemCapability.Window.SessionManager')) {
          return false;
        }
        if (wantEnable) {
          await liveWin.enableLandscapeMultiWindow();
        } else {
          await liveWin.disableLandscapeMultiWindow();
        }
        DiagLog.record('MULTIWIN', wantEnable ? 'landscape=on' : 'landscape=off');
        return true;
      } catch (err) {
        DiagLog.record('MULTIWIN', (wantEnable ? 'enable' : 'disable') + ' err=' + String(err));
        return false;
      }
    }, force);
  }

  /**
   * 同步非播放页与 Story 竖屏连刷页的基线窗口方向：
   * - 仅当无活跃点播/直播播放页作用域且非全屏态时生效，绝不打断横屏全屏或普通播放页的旋屏策略；
   * - 覆盖冷启动、前后台恢复、设置开关实时切换、折叠屏开合、车机流转返回及悬浮窗/分屏退出场景。
   */
  static reconcileNonPlayerOrientation(force: boolean = false): void {
    if (SafeArea.mainWin === null) {
      return;
    }
    if (!shouldReconcileNonPlayerOrientation(SafeArea.playerOrientationTokens.size, SafeArea.fullscreenActive)) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (!SafeArea.isPlayerOrientationManaged() &&
      (SafeArea.landscapeMultiWinCoord.wantEnabled() || SafeArea.landscapeMultiWinCoord.isApplied())) {
      void SafeArea.syncLandscapeMultiWindow(false);
    }
    const target: window.Orientation = SafeArea.resolveBaselineNonPlayerOrientation(win);
    if (target === window.Orientation.PORTRAIT) {
      SafeArea.playerPortraitLocked = false;
      SafeArea.playerScreenLocked = false;
      SafeArea.forcedLandscapeFromLargePortrait = false;
      void SafeArea.applyOrientationIfNeeded(win, window.Orientation.PORTRAIT, force);
      return;
    }
    let curOrient: window.Orientation = window.Orientation.UNSPECIFIED;
    try {
      curOrient = win.getPreferredOrientation();
    } catch (_e) {
    }
    const needRelease: boolean = force ||
      SafeArea.playerPortraitLocked ||
      SafeArea.playerScreenLocked ||
      SafeArea.isStaleOrientationPolicy(curOrient);
    SafeArea.playerPortraitLocked = false;
    SafeArea.playerScreenLocked = false;
    SafeArea.forcedLandscapeFromLargePortrait = false;
    if (needRelease) {
      void SafeArea.applyOrientationIfNeeded(win, target, force);
    }
  }

  /** 非播放页/Story 在折叠屏开合切换时重新对齐方向策略（展开内屏释放竖屏锁，折回外屏按需重新锁定） */
  static clearStaleOrientationOnFoldExpand(): void {
    SafeArea.reconcileNonPlayerOrientation(false);
  }

  /** 手机端播放页根据「横屏视频旋转自动全屏」开关与视频比例同步窗口旋转策略（仅影响直板机/折叠外屏非多窗态） */
  static async syncPlayerAutoRotatePolicy(
    enabled: boolean,
    isFullscreen: boolean,
    portraitVideo: boolean = false
  ): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isLargeScreenFormFactor() || SafeArea.isMultiWindowMode(win)) {
      let curOrient: window.Orientation = window.Orientation.UNSPECIFIED;
      try {
        curOrient = win.getPreferredOrientation();
      } catch (_e) {
      }
      const needRelease: boolean = SafeArea.playerPortraitLocked || curOrient === window.Orientation.PORTRAIT;
      SafeArea.playerPortraitLocked = false;
      if (needRelease) {
        await SafeArea.applyOrientationIfNeeded(win, SafeArea.defaultAutoRotation(), true);
      }
      return;
    }
    if (isFullscreen) {
      return;
    }
    const allowAutoRotate: boolean = enabled && !portraitVideo;
    if (!allowAutoRotate) {
      SafeArea.playerPortraitLocked = true;
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.PORTRAIT);
    } else {
      let needUnlockPortrait: boolean = SafeArea.playerPortraitLocked;
      if (!needUnlockPortrait) {
        try {
          const cur: window.Orientation = win.getPreferredOrientation();
          if (cur === window.Orientation.PORTRAIT ||
            cur === window.Orientation.LOCKED ||
            cur === window.Orientation.AUTO_ROTATION_PORTRAIT_RESTRICTED) {
            needUnlockPortrait = true;
          }
        } catch (_e) {
        }
      }
      SafeArea.playerPortraitLocked = false;
      if (needUnlockPortrait) {
        await SafeArea.applyOrientationIfNeeded(win, SafeArea.defaultAutoRotation());
      }
    }
  }

  /**
   * 离开播放页/直播间时退出全屏但保留当前屏幕朝向（不发 `USER_ROTATION_PORTRAIT` 强行旋竖）：
   * - 专用于直板机横放桌面/鼠标操作等自然横屏进入或自动旋转未锁定场景，恢复系统栏、主题底色并还原
   *   `AUTO_ROTATION_UNSPECIFIED` 受控自动旋转，彻底消除退视频瞬间强制竖屏且受系统惯性卡在竖屏的问题。
   */
  static async exitFullscreenPreserveOrientation(): Promise<void> {
    const hadLockedFlag: boolean = SafeArea.playerPortraitLocked || SafeArea.playerScreenLocked;
    SafeArea.playerPortraitLocked = false;
    SafeArea.playerScreenLocked = false;
    SafeArea.forcedLandscapeFromLargePortrait = false;
    SafeArea.fullscreenActive = false;
    SafeArea.clearPostRotateOrientTimer();
    SafeArea.pendingPostRotateOrient = null;
    SafeArea.pendingPostRotateExitRestore = false;
    if (AppStorage.get<boolean>('playerFullscreenActive') !== false) {
      AppStorage.setOrCreate('playerFullscreenActive', false);
    }
    if (SafeArea.mainWin === null) {
      SafeArea.landscapeMultiWinCoord.setDesired(false);
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    const reqSeq: number = ++SafeArea.fullscreenReqSeq;
    const isMultiWin: boolean = SafeArea.isMultiWindowMode(win);
    const baselineOrient: window.Orientation = SafeArea.resolveBaselineNonPlayerOrientation(win);
    let needOrientRestore: boolean = baselineOrient === window.Orientation.PORTRAIT || !isMultiWin || hadLockedFlag;
    if (!needOrientRestore) {
      try {
        needOrientRestore = SafeArea.isStaleOrientationPolicy(win.getPreferredOrientation());
      } catch (_e) {
      }
    }
    const tasks: Array<Promise<void>> = [
      SafeArea.syncLandscapeMultiWindow(false).catch(() => {}),
      SafeArea.applyFreeWindowFullscreenTransition(win, false).catch(() => {}),
      SafeArea.syncActiveSystemBarVisibility(win, true).catch(() => {})
    ];
    if (needOrientRestore) {
      tasks.unshift(SafeArea.applyOrientationIfNeeded(win, baselineOrient, false).catch(() => {}));
    }
    await Promise.all(tasks);
    if (reqSeq !== SafeArea.fullscreenReqSeq || SafeArea.mainWin !== win) {
      return;
    }
    await SafeArea.syncKeepScreenOnAsync(true);
    SafeArea.syncWindowBackground(SafeArea.appThemeBg, false);
    SafeArea.refreshInsetsAfterStatusBarRestore(win);
    if (!SafeArea.shouldHideStatusBar()) {
      await SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
    }
  }

  /** 离开播放页时释放手机端竖屏锁与外屏临时方向策略，并按当前全局基线策略回落为锁定竖屏或受控自动旋转 */
  static async releasePlayerPortraitLock(): Promise<void> {
    if (SafeArea.playerOrientationTokens.size > 0) {
      return;
    }
    const hadFlag: boolean = SafeArea.playerPortraitLocked || SafeArea.playerScreenLocked;
    SafeArea.playerPortraitLocked = false;
    SafeArea.playerScreenLocked = false;
    SafeArea.forcedLandscapeFromLargePortrait = false;
    if (SafeArea.mainWin === null) {
      SafeArea.landscapeMultiWinCoord.setDesired(false);
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    await SafeArea.syncLandscapeMultiWindow(false);
    const baselineOrient: window.Orientation = SafeArea.resolveBaselineNonPlayerOrientation(win);
    if (baselineOrient === window.Orientation.PORTRAIT) {
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.PORTRAIT);
      return;
    }
    let hasStaleOrient: boolean = hadFlag;
    if (!hasStaleOrient) {
      try {
        hasStaleOrient = SafeArea.isStaleOrientationPolicy(win.getPreferredOrientation());
      } catch (_e) {
      }
    }
    if (!hasStaleOrient) {
      return;
    }
    await SafeArea.applyOrientationIfNeeded(win, baselineOrient);
  }

  /** 全屏播放防误触锁屏：手机端锁屏时锁定当前屏幕方向，解锁后恢复受控自动旋转 */
  static async setPlayerScreenLockOrientation(locked: boolean, autoRotateEnabled: boolean = true, portraitFullscreen: boolean = false): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isLargeScreenFormFactor() || SafeArea.isMultiWindowMode(win)) {
      if (!locked) {
        let curOrient: window.Orientation = window.Orientation.UNSPECIFIED;
        try {
          curOrient = win.getPreferredOrientation();
        } catch (_e) {
        }
        const needUnlock: boolean = SafeArea.playerScreenLocked || curOrient === window.Orientation.LOCKED;
        SafeArea.playerScreenLocked = false;
        if (needUnlock) {
          await SafeArea.applyOrientationIfNeeded(win, SafeArea.defaultAutoRotation(), true);
        }
      }
      return;
    }
    if (locked) {
      SafeArea.playerScreenLocked = true;
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.LOCKED);
      return;
    }
    SafeArea.playerScreenLocked = false;
    if (portraitFullscreen) {
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.PORTRAIT);
    } else if (autoRotateEnabled) {
      // 统一恢复为当前横屏对应的 USER_ROTATION_LANDSCAPE*：
      // 解锁瞬间保持横屏不误弹回竖屏，同时仍支持后续随设备旋转自动退回竖屏
      await SafeArea.applyOrientationIfNeeded(win, SafeArea.currentLandscapeUserOrientation(), true);
    } else {
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED);
    }
  }

  /**
   * 折叠屏开合切换（外屏 <-> 内屏，如 Pura X Max / Mate X / Mate XT / Pura X）时重算播放页窗口旋转策略：
   * - 外屏全屏切至大屏展开态：立刻清除外屏残留的 USER_ROTATION_* / 仅横屏 / 仅竖屏 / 锁屏方向，切为全方向受控自由旋转；
   * - 大屏展开态折回外屏：按当前全屏态、视频横竖比与自动旋转开关重新对齐外屏方向策略，避免状态错位。
   */
  static async reconcilePlayerOrientationOnFoldChange(
    isFullscreen: boolean,
    portraitVideo: boolean = false,
    autoRotateEnabled: boolean = true,
    screenLocked: boolean = false
  ): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    const reqSeq: number = ++SafeArea.fullscreenReqSeq;
    const isLargeScreen: boolean = SafeArea.isLargeScreenFormFactor();
    const isMultiWin: boolean = SafeArea.isMultiWindowMode(win);

    let targetOrient: window.Orientation;
    let forceApply: boolean = false;
    if (isMultiWin || isLargeScreen) {
      SafeArea.playerPortraitLocked = false;
      SafeArea.playerScreenLocked = false;
      SafeArea.forcedLandscapeFromLargePortrait = false;
      targetOrient = SafeArea.defaultAutoRotation();
      forceApply = true;
    } else if (isFullscreen) {
      SafeArea.forcedLandscapeFromLargePortrait = false;
      SafeArea.playerPortraitLocked = false;
      if (screenLocked) {
        SafeArea.playerScreenLocked = true;
        targetOrient = window.Orientation.LOCKED;
      } else if (autoRotateEnabled && !portraitVideo) {
        SafeArea.playerScreenLocked = false;
        targetOrient = window.Orientation.USER_ROTATION_LANDSCAPE;
      } else {
        SafeArea.playerScreenLocked = false;
        targetOrient = portraitVideo
          ? window.Orientation.PORTRAIT
          : window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED;
      }
      forceApply = true;
    } else {
      SafeArea.forcedLandscapeFromLargePortrait = false;
      SafeArea.playerScreenLocked = false;
      if (!autoRotateEnabled || portraitVideo) {
        SafeArea.playerPortraitLocked = true;
        targetOrient = window.Orientation.PORTRAIT;
      } else {
        SafeArea.playerPortraitLocked = false;
        targetOrient = SafeArea.defaultAutoRotation();
        forceApply = true;
      }
    }

    SafeArea.fullscreenActive = isFullscreen;
    AppStorage.setOrCreate('playerFullscreenActive', isFullscreen);
    SafeArea.syncWindowBackground(isFullscreen ? '#000000' : SafeArea.appThemeBg, false);
    const foldTasks: Array<Promise<void>> = [
      SafeArea.applyOrientationIfNeeded(win, targetOrient, forceApply).catch(() => {}),
      SafeArea.syncLandscapeMultiWindowForPlayer(isFullscreen, portraitVideo, true).catch(() => {}),
      SafeArea.syncActiveSystemBarVisibility(win, false).catch(() => {})
    ];
    await Promise.all(foldTasks);
    if (reqSeq !== SafeArea.fullscreenReqSeq || SafeArea.mainWin !== win) {
      return;
    }
    await SafeArea.syncKeepScreenOnAsync(true);
    SafeArea.refreshCutout(win);
    if (!isFullscreen && reqSeq === SafeArea.fullscreenReqSeq && SafeArea.mainWin === win) {
      SafeArea.syncWindowBackground(SafeArea.appThemeBg, false);
      SafeArea.refreshInsetsAfterStatusBarRestore(win);
      if (!SafeArea.shouldHideStatusBar()) {
        await SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
      }
    }
  }

  /** 播放页全屏/窗口切换：隐藏/恢复状态栏，支持物理横竖屏无缝跟随与平板大屏自由旋转 */
  static async setFullscreenPlayer(
    fullscreen: boolean,
    portraitVideo: boolean = false,
    preserveOrientation: boolean = false,
    autoRotateEnabled: boolean = true,
    landscapeInverted: boolean = false
  ): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    const reqSeq: number = ++SafeArea.fullscreenReqSeq;
    const isLargeScreen: boolean = SafeArea.isLargeScreenFormFactor();
    const isMultiWin: boolean = SafeArea.isMultiWindowMode(win);
    const isCurrentlyLandscape: boolean = SafeArea.isWindowLandscape(win);

    let targetOrient: window.Orientation | null = null;
    let deferredOrientAlign: window.Orientation | null = null;
    if (!preserveOrientation) {
      if (fullscreen) {
        SafeArea.playerPortraitLocked = false;
        SafeArea.playerScreenLocked = false;
        if (isMultiWin) {
          SafeArea.forcedLandscapeFromLargePortrait = false;
        } else if (isLargeScreen) {
          if (isCurrentlyLandscape || SafeArea.isNearSquareWindow(win)) {
            // 平板 / 展开大屏当前已是横屏，或近方形双折内屏：保持自由旋转策略，避免竖屏视频或方形屏无谓强转
            SafeArea.forcedLandscapeFromLargePortrait = false;
            targetOrient = SafeArea.defaultAutoRotation();
          } else if (!portraitVideo) {
            // 平板 / 展开大屏当前竖屏播放横屏视频点击全屏：临时横置，记录以便旋转锁定时回正
            SafeArea.forcedLandscapeFromLargePortrait = true;
            targetOrient = landscapeInverted
              ? window.Orientation.USER_ROTATION_LANDSCAPE_INVERTED
              : window.Orientation.USER_ROTATION_LANDSCAPE;
          } else {
            SafeArea.forcedLandscapeFromLargePortrait = false;
            targetOrient = SafeArea.defaultAutoRotation();
          }
        } else {
          SafeArea.forcedLandscapeFromLargePortrait = false;
          if (portraitVideo) {
            // 竖屏视频全屏锁定竖屏，防止手机轻微倾斜误转成横屏黑边
            targetOrient = window.Orientation.PORTRAIT;
          } else if (autoRotateEnabled) {
            targetOrient = landscapeInverted
              ? window.Orientation.USER_ROTATION_LANDSCAPE_INVERTED
              : window.Orientation.USER_ROTATION_LANDSCAPE;
          } else {
            targetOrient = window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED;
          }
        }
      } else {
        const hadLockedFlag: boolean = SafeArea.playerPortraitLocked || SafeArea.playerScreenLocked;
        const shouldRestorePortraitOnLarge: boolean = SafeArea.forcedLandscapeFromLargePortrait;
        SafeArea.forcedLandscapeFromLargePortrait = false;
        SafeArea.playerScreenLocked = false;
        if (isMultiWin) {
          SafeArea.playerPortraitLocked = false;
          let needRestoreAuto: boolean = hadLockedFlag;
          if (!needRestoreAuto) {
            try {
              needRestoreAuto = SafeArea.isStaleOrientationPolicy(win.getPreferredOrientation());
            } catch (_e) {
            }
          }
          if (needRestoreAuto) {
            // 多窗模式仅在存在残留锁向策略时恢复受控自动旋转，避免悬浮窗/分屏退出全屏下发冗余方向 IPC
            targetOrient = SafeArea.defaultAutoRotation();
          }
        } else if (isLargeScreen) {
          SafeArea.playerPortraitLocked = false;
          if (shouldRestorePortraitOnLarge && SafeArea.isSystemRotationLocked()) {
            // 仅当进入全屏前平板原本竖屏、系统开启旋转锁定且进入全屏时被主动横置，才回正竖屏
            targetOrient = window.Orientation.USER_ROTATION_PORTRAIT;
          } else {
            // 恢复四向受控自由旋转策略，横屏平板与展开大屏切回窗口模式保持当前方向
            targetOrient = SafeArea.defaultAutoRotation();
          }
        } else if (!autoRotateEnabled || portraitVideo) {
          SafeArea.playerPortraitLocked = true;
          targetOrient = window.Orientation.PORTRAIT;
        } else {
          SafeArea.playerPortraitLocked = false;
          targetOrient = window.Orientation.USER_ROTATION_PORTRAIT;
        }
      }
    } else if (fullscreen) {
      SafeArea.playerPortraitLocked = false;
      SafeArea.playerScreenLocked = false;
      if (!isLargeScreen && !isMultiWin && !portraitVideo && autoRotateEnabled && isCurrentlyLandscape) {
        // 系统自然横屏触发自动全屏时，延后至本次旋转动画结束后再对齐 USER_ROTATION_LANDSCAPE*，
        // 避免旋转中段重复下发方向策略打断系统同步事务
        try {
          const rot: number = SafeArea.resolveCurrentWindowDisplay().rotation;
          if (rot === 1 || rot === 3) {
            const desired: window.Orientation = rot === 1
              ? window.Orientation.USER_ROTATION_LANDSCAPE_INVERTED
              : window.Orientation.USER_ROTATION_LANDSCAPE;
            if (win.getPreferredOrientation() !== desired) {
              deferredOrientAlign = desired;
            }
          }
        } catch (_e) {
        }
      }
    } else {
      SafeArea.playerScreenLocked = false;
    }

    const expectsRotation: boolean = !isMultiWin && targetOrient !== null && (
      (fullscreen && !portraitVideo && !isCurrentlyLandscape) ||
      (fullscreen && portraitVideo && isCurrentlyLandscape && targetOrient === window.Orientation.PORTRAIT) ||
      (!fullscreen && isCurrentlyLandscape &&
        (targetOrient === window.Orientation.PORTRAIT || targetOrient === window.Orientation.USER_ROTATION_PORTRAIT))
    );
    const keepBlackDuringRotation: boolean = fullscreen || expectsRotation || SafeArea.rotationInProgress;

    SafeArea.fullscreenActive = fullscreen;
    SafeArea.clearPostRotateOrientTimer();
    SafeArea.pendingPostRotateOrient = deferredOrientAlign;
    SafeArea.pendingPostRotateExitRestore = !fullscreen && (expectsRotation || SafeArea.rotationInProgress);
    SafeArea.syncWindowBackground(keepBlackDuringRotation ? '#000000' : SafeArea.appThemeBg, false);

    if (expectsRotation) {
      SafeArea.markRotationStarted();
    }

    // 优先派发窗口方向切换与横向小窗使能 IPC，再同步系统栏与 AppStorage 广播，避免首页宿主重排抢占旋转首帧
    const fsTasks: Array<Promise<void>> = [];
    if (targetOrient !== null) {
      fsTasks.push(SafeArea.applyOrientationIfNeeded(win, targetOrient).catch(() => {}));
    }
    fsTasks.push(
      SafeArea.syncLandscapeMultiWindowForPlayer(fullscreen, portraitVideo).catch(() => {})
    );
    fsTasks.push(
      SafeArea.applyFreeWindowFullscreenTransition(win, fullscreen).catch(() => {})
    );
    fsTasks.push(
      SafeArea.syncActiveSystemBarVisibility(win, !expectsRotation && !SafeArea.rotationInProgress).catch(() => {})
    );
    if (AppStorage.get<boolean>('playerFullscreenActive') !== fullscreen) {
      AppStorage.setOrCreate('playerFullscreenActive', fullscreen);
    }
    await Promise.all(fsTasks);
    if (reqSeq !== SafeArea.fullscreenReqSeq || SafeArea.mainWin !== win) {
      return;
    }
    await SafeArea.syncKeepScreenOnAsync(true);
    if (fullscreen && !SafeArea.rotationInProgress) {
      SafeArea.refreshCutout(win);
    }
    if (deferredOrientAlign !== null && !SafeArea.rotationInProgress) {
      const targetAlign: window.Orientation = deferredOrientAlign;
      SafeArea.postRotateOrientTimer = setTimeout(() => {
        SafeArea.postRotateOrientTimer = -1;
        if (SafeArea.pendingPostRotateOrient === targetAlign &&
          SafeArea.fullscreenActive &&
          SafeArea.mainWin === win) {
          SafeArea.pendingPostRotateOrient = null;
          void SafeArea.applyOrientationIfNeeded(win, targetAlign).catch(() => {});
        }
      }, 450);
    }
    if (!fullscreen && !SafeArea.pendingPostRotateExitRestore && reqSeq === SafeArea.fullscreenReqSeq && SafeArea.mainWin === win) {
      SafeArea.syncWindowBackground(SafeArea.appThemeBg, false);
      SafeArea.refreshInsetsAfterStatusBarRestore(win);
      if (!SafeArea.shouldHideStatusBar()) {
        await SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
      }
    }
  }

  static async setKeepScreenOn(on: boolean): Promise<void> {
    if (on) {
      SafeArea.enterKeepScreenOn('__legacy__');
    } else {
      SafeArea.leaveKeepScreenOn('__legacy__');
    }
    await SafeArea.syncKeepScreenOnAsync(false);
  }

  private static readSystemBrightnessSettingRaw(): string {
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      return '';
    }
    try {
      const shared: string = settings.getValueSync(
        ctx,
        settings.display.SCREEN_BRIGHTNESS_STATUS,
        '',
        settings.domainName.DEVICE_SHARED
      );
      if (shared.trim() !== '') {
        return shared;
      }
    } catch (_e) {
    }
    try {
      const defVal: string = settings.getValueSync(
        ctx,
        settings.display.SCREEN_BRIGHTNESS_STATUS,
        ''
      );
      if (defVal.trim() !== '') {
        return defVal;
      }
    } catch (_e) {
    }
    try {
      const userVal: string = settings.getValueSync(
        ctx,
        settings.display.SCREEN_BRIGHTNESS_STATUS,
        '',
        settings.domainName.USER_PROPERTY
      );
      if (userVal.trim() !== '') {
        return userVal;
      }
    } catch (_e) {
    }
    return '';
  }

  static getScreenBrightness(fallback: number = 0.5): number {
    const pendingReset: boolean = SafeArea.brightnessTracker.isPendingResetToSystem();
    const pendingCustom: number | null = SafeArea.brightnessTracker.getPendingCustom();
    let winBright: number = -1;
    let displayId: number = -1;
    if (SafeArea.mainWin !== null) {
      try {
        const props: window.WindowProperties = SafeArea.mainWin.getWindowProperties();
        if (typeof props.brightness === 'number') {
          winBright = props.brightness;
        }
        if (typeof props.displayId === 'number' && Number.isInteger(props.displayId) && props.displayId >= 0) {
          displayId = props.displayId;
        }
      } catch (_e) {
      }
    }

    // 快速路径：窗口存在有效自定义亮度（或刚写入在途）且未请求复位系统亮度，直接返回避免无谓系统查询
    if (!pendingReset) {
      if (pendingCustom !== null && Number.isFinite(pendingCustom) && pendingCustom >= 0 && pendingCustom <= 1) {
        return pendingCustom;
      }
      if (Number.isFinite(winBright) && winBright >= 0 && winBright <= 1) {
        return winBright;
      }
    }

    // 窗口亮度跟随系统（WindowProperties.brightness === -1）：优先查当前物理/扩展屏亮度条位置，次选系统设置库
    if (displayId < 0) {
      displayId = SafeArea.currentWindowDisplayId();
    }
    let dispPos: number | undefined = undefined;
    let dispNits: number | undefined = undefined;
    if (displayId >= 0) {
      try {
        if (canIUse('SystemCapability.Window.SessionManager')) {
          const info: display.BrightnessInfo = display.getBrightnessInfo(displayId);
          if (info !== undefined && info !== null) {
            dispPos = info.brightnessPosition;
            dispNits = info.sdrNits;
          }
        }
      } catch (_e) {
      }
    }

    let settingsRaw: string = '';
    if (dispPos === undefined || !Number.isFinite(dispPos) || dispPos <= 0 || dispPos > 1) {
      settingsRaw = SafeArea.readSystemBrightnessSettingRaw();
    }

    const resolved: ScreenBrightnessResolveResult = resolveScreenBrightnessDetail({
      windowBrightness: winBright,
      pendingCustomBrightness: pendingCustom,
      pendingResetToSystem: pendingReset,
      displayBrightnessPosition: dispPos,
      displaySdrNits: dispNits,
      settingsBrightnessRaw: settingsRaw,
      fallback: fallback
    });
    const detail: string = 'src=' + resolved.source +
      ' val=' + resolved.brightness.toFixed(3) +
      ' win=' + String(winBright) +
      ' dispId=' + String(displayId) +
      ' pos=' + String(dispPos) +
      ' nits=' + String(dispNits) +
      ' raw=' + settingsRaw;
    DiagLog.record('BRIGHTNESS', detail);
    hilog.info(0x0000, 'BalaBrightness', '%{public}s', detail);
    return resolved.brightness;
  }

  static async setScreenBrightness(level: number): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const clamped: number = clampWindowBrightnessLevel(level);
    const seq: number = SafeArea.brightnessTracker.beginSet(clamped);
    try {
      await SafeArea.mainWin.setWindowBrightness(clamped);
    } catch (e) {
      hilog.warn(0x0000, 'BalaBrightness', 'setWindowBrightness(%{public}s) failed: %{public}s',
        String(clamped), String(e));
    } finally {
      SafeArea.brightnessTracker.finishSet(seq);
    }
  }

  static setKeyboardResize(win: window.Window): void {
    try {
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_e) {
    }
  }
}
