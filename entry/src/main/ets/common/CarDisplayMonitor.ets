import { common } from '@kit.AbilityKit';
import { smartMobilityCommon } from '@kit.CarKit';
import { DiagLog } from './DiagLog';
import {
  CAR_AUTO_LARGE_SCREEN_DEFAULT,
  CarDisplayState,
  CarMobilitySignal,
  CarMobilitySignalSnapshot,
  CarMobilitySource,
  emptyCarMobilitySignalSnapshot,
  inactiveCarDisplayState,
  isSmartMobilityPhoneDesktopMirror,
  normalizeCarAutoLargeScreen,
  parseSmartMobilityDisplayId
} from './CarDisplayPolicy';
import { StorageKeys } from './StorageKeys';

/**
 * 车机超级桌面 / HUAWEI HiCar / 车机流转运行期感知桥接器：
 * - 统一封装 `@kit.CarKit` `smartMobilityCommon` 订阅与初始态查询，严格在 `canIUse` 门控与 try/catch 之后才访问
 *   任何 `smartMobilityCommon` 枚举与接口（避免 2in1 或无 CarService 能力设备在模块顶层求值崩溃）；
 * - 无 Car Kit 能力或模拟器 801/201 场景静默降级，不影响多屏 `displayId` 兜底识别，零冷启动阻塞；
 * - 与 `EntryAbility.onDestroy()` 成对 `off('smartMobilityStatus')` 注销，确保零监听泄漏。
 */
export class CarDisplayMonitor {
  private static initialized: boolean = false;
  private static listening: boolean = false;
  private static awarenessRef: smartMobilityCommon.SmartMobilityAwareness | null = null;
  private static monitoredTypes: smartMobilityCommon.SmartMobilityType[] = [];
  private static onChangeCb: (() => void) | null = null;
  private static configDisplayId: number = -1;
  private static signals: CarMobilitySignalSnapshot = emptyCarMobilitySignalSnapshot();
  private static lastState: CarDisplayState = inactiveCarDisplayState();

  private static readonly handleStatusUpdate: (info: smartMobilityCommon.SmartMobilityInfo) => void =
    (info: smartMobilityCommon.SmartMobilityInfo): void => {
      if (info === undefined || info === null) {
        return;
      }
      const changed: boolean = CarDisplayMonitor.applySmartMobilityInfo(info);
      if (changed) {
        DiagLog.record(
          'CAR',
          'status type=' + String(info.type) +
            ' running=' + (info.status === smartMobilityCommon.SmartMobilityStatus.RUNNING ? '1' : '0') +
            ' disp=' + String(parseSmartMobilityDisplayId(info.data))
        );
        CarDisplayMonitor.notifyChanged();
      }
    };

  private static buildSignalFromInfo(info: smartMobilityCommon.SmartMobilityInfo): CarMobilitySignal {
    const running: boolean = info.status === smartMobilityCommon.SmartMobilityStatus.RUNNING;
    return {
      running: running,
      displayId: running ? parseSmartMobilityDisplayId(info.data) : -1,
      isPhoneDesktop: running && isSmartMobilityPhoneDesktopMirror(info.data)
    };
  }

  private static signalEquals(a: CarMobilitySignal, b: CarMobilitySignal): boolean {
    return a.running === b.running &&
      a.displayId === b.displayId &&
      a.isPhoneDesktop === b.isPhoneDesktop;
  }

  private static applySmartMobilityInfo(info: smartMobilityCommon.SmartMobilityInfo): boolean {
    const nextSig: CarMobilitySignal = CarDisplayMonitor.buildSignalFromInfo(info);
    if (info.type === smartMobilityCommon.SmartMobilityType.SUPER_LAUNCHER) {
      if (CarDisplayMonitor.signalEquals(CarDisplayMonitor.signals.superLauncher, nextSig)) {
        return false;
      }
      CarDisplayMonitor.signals.superLauncher = nextSig;
      return true;
    }
    if (info.type === smartMobilityCommon.SmartMobilityType.HICAR) {
      if (CarDisplayMonitor.signalEquals(CarDisplayMonitor.signals.hicar, nextSig)) {
        return false;
      }
      CarDisplayMonitor.signals.hicar = nextSig;
      return true;
    }
    if (info.type === smartMobilityCommon.SmartMobilityType.CAR_HOP) {
      if (CarDisplayMonitor.signalEquals(CarDisplayMonitor.signals.carHop, nextSig)) {
        return false;
      }
      CarDisplayMonitor.signals.carHop = nextSig;
      return true;
    }
    return false;
  }

  private static notifyChanged(): void {
    const cb: (() => void) | null = CarDisplayMonitor.onChangeCb;
    if (cb !== null) {
      try {
        cb();
      } catch (_e) {
      }
    }
  }

  private static probeSmartMobilityAll(): boolean {
    const awareness: smartMobilityCommon.SmartMobilityAwareness | null = CarDisplayMonitor.awarenessRef;
    if (awareness === null || CarDisplayMonitor.monitoredTypes.length === 0) {
      return false;
    }
    let anyChanged: boolean = false;
    for (let i = 0; i < CarDisplayMonitor.monitoredTypes.length; i++) {
      try {
        const info: smartMobilityCommon.SmartMobilityInfo = awareness.getSmartMobilityStatus(CarDisplayMonitor.monitoredTypes[i]);
        if (info !== undefined && info !== null && CarDisplayMonitor.applySmartMobilityInfo(info)) {
          anyChanged = true;
        }
      } catch (_e) {
      }
    }
    return anyChanged;
  }

  static init(ctx: common.UIAbilityContext | null, onChange: (() => void) | null): void {
    CarDisplayMonitor.onChangeCb = onChange;
    if (ctx !== null && ctx.config !== undefined && typeof ctx.config.displayId === 'number' && ctx.config.displayId >= 0) {
      CarDisplayMonitor.configDisplayId = Math.floor(ctx.config.displayId);
    }
    if (AppStorage.get<boolean>(StorageKeys.CAR_LARGE_SCREEN_ACTIVE) === undefined) {
      AppStorage.setOrCreate(StorageKeys.CAR_LARGE_SCREEN_ACTIVE, false);
    }
    if (AppStorage.get<string>(StorageKeys.CAR_MOBILITY_SOURCE) === undefined) {
      AppStorage.setOrCreate(StorageKeys.CAR_MOBILITY_SOURCE, 'none');
    }
    if (CarDisplayMonitor.initialized) {
      CarDisplayMonitor.probeSmartMobilityAll();
      return;
    }
    CarDisplayMonitor.initialized = true;
    try {
      if (!canIUse('SystemCapability.CarService.DistributedEngine')) {
        return;
      }
    } catch (_ce) {
      return;
    }
    try {
      const types: smartMobilityCommon.SmartMobilityType[] = [
        smartMobilityCommon.SmartMobilityType.SUPER_LAUNCHER,
        smartMobilityCommon.SmartMobilityType.HICAR,
        smartMobilityCommon.SmartMobilityType.CAR_HOP
      ];
      const awareness: smartMobilityCommon.SmartMobilityAwareness = smartMobilityCommon.getSmartMobilityAwareness();
      CarDisplayMonitor.monitoredTypes = types;
      CarDisplayMonitor.awarenessRef = awareness;
      CarDisplayMonitor.probeSmartMobilityAll();
      if (!CarDisplayMonitor.listening) {
        awareness.on('smartMobilityStatus', types, CarDisplayMonitor.handleStatusUpdate);
        CarDisplayMonitor.listening = true;
      }
    } catch (err) {
      CarDisplayMonitor.monitoredTypes = [];
      CarDisplayMonitor.awarenessRef = null;
      CarDisplayMonitor.listening = false;
      DiagLog.record('CAR', 'smartMobility unavailable fallback=displayId err=' + String(err));
    }
  }

  static setOnChangeCallback(onChange: (() => void) | null): void {
    CarDisplayMonitor.onChangeCb = onChange;
  }

  /** 由 EntryAbility.onConfigurationUpdate / onForeground 同步当前 Ability 所在屏幕 ID，返回是否发生变化 */
  static updateConfigDisplayId(displayId: number | undefined): boolean {
    if (typeof displayId !== 'number' || !Number.isFinite(displayId) || displayId < 0) {
      return false;
    }
    const normalized: number = Math.floor(displayId);
    const changed: boolean = CarDisplayMonitor.configDisplayId !== normalized;
    CarDisplayMonitor.configDisplayId = normalized;
    return changed;
  }

  static getConfigDisplayId(): number {
    return CarDisplayMonitor.configDisplayId;
  }

  /** 前台恢复或设置切换时主动同步一次 Car Kit 状态快照 */
  static pollMobilityStatus(notifyIfChanged: boolean = false): boolean {
    const changed: boolean = CarDisplayMonitor.probeSmartMobilityAll();
    if (changed && notifyIfChanged) {
      CarDisplayMonitor.notifyChanged();
    }
    return changed;
  }

  static isAutoLargeScreenEnabled(): boolean {
    const stored: boolean | undefined = AppStorage.get<boolean>(StorageKeys.CAR_AUTO_LARGE_SCREEN);
    if (stored === undefined) {
      return CAR_AUTO_LARGE_SCREEN_DEFAULT;
    }
    return normalizeCarAutoLargeScreen(stored);
  }

  static getSignalSnapshot(): CarMobilitySignalSnapshot {
    return {
      superLauncher: {
        running: CarDisplayMonitor.signals.superLauncher.running,
        displayId: CarDisplayMonitor.signals.superLauncher.displayId,
        isPhoneDesktop: CarDisplayMonitor.signals.superLauncher.isPhoneDesktop
      },
      hicar: {
        running: CarDisplayMonitor.signals.hicar.running,
        displayId: CarDisplayMonitor.signals.hicar.displayId,
        isPhoneDesktop: CarDisplayMonitor.signals.hicar.isPhoneDesktop
      },
      carHop: {
        running: CarDisplayMonitor.signals.carHop.running,
        displayId: CarDisplayMonitor.signals.carHop.displayId,
        isPhoneDesktop: CarDisplayMonitor.signals.carHop.isPhoneDesktop
      }
    };
  }

  static publishState(next: CarDisplayState): boolean {
    const prev: CarDisplayState = CarDisplayMonitor.lastState;
    const changed: boolean = prev.active !== next.active ||
      prev.source !== next.source ||
      prev.matchedDisplayId !== next.matchedDisplayId;
    CarDisplayMonitor.lastState = next;
    if (AppStorage.get<boolean>(StorageKeys.CAR_LARGE_SCREEN_ACTIVE) !== next.active) {
      AppStorage.setOrCreate(StorageKeys.CAR_LARGE_SCREEN_ACTIVE, next.active);
    }
    if (AppStorage.get<string>(StorageKeys.CAR_MOBILITY_SOURCE) !== next.source) {
      AppStorage.setOrCreate(StorageKeys.CAR_MOBILITY_SOURCE, next.source);
    }
    if (changed) {
      DiagLog.record(
        'CAR',
        'largeScreen=' + (next.active ? '1' : '0') +
          ' src=' + next.source +
          ' disp=' + String(next.matchedDisplayId) +
          ' expand=' + (next.shouldRequestLandscapeWindow ? '1' : '0')
      );
    }
    return changed;
  }

  static currentState(): CarDisplayState {
    return CarDisplayMonitor.lastState;
  }

  static currentSource(): CarMobilitySource {
    return CarDisplayMonitor.lastState.source;
  }

  static dispose(): void {
    if (CarDisplayMonitor.awarenessRef !== null && CarDisplayMonitor.listening) {
      try {
        CarDisplayMonitor.awarenessRef.off('smartMobilityStatus', CarDisplayMonitor.monitoredTypes, CarDisplayMonitor.handleStatusUpdate);
      } catch (_e) {
      }
    }
    CarDisplayMonitor.listening = false;
    CarDisplayMonitor.awarenessRef = null;
    CarDisplayMonitor.monitoredTypes = [];
    CarDisplayMonitor.initialized = false;
    CarDisplayMonitor.onChangeCb = null;
    CarDisplayMonitor.configDisplayId = -1;
    CarDisplayMonitor.signals = emptyCarMobilitySignalSnapshot();
    CarDisplayMonitor.lastState = inactiveCarDisplayState();
    AppStorage.setOrCreate(StorageKeys.CAR_LARGE_SCREEN_ACTIVE, false);
    AppStorage.setOrCreate(StorageKeys.CAR_MOBILITY_SOURCE, 'none');
  }
}
