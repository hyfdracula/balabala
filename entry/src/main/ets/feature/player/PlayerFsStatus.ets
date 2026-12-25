import { BusinessError, commonEventManager } from '@kit.BasicServicesKit';
import { connection } from '@kit.NetworkKit';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { CompactNetworkKind, CompactNetworkStatus, NetUtil } from '../../core/net/NetUtil';
import {
  batterySymbolOf,
  CompactBatteryStatus,
  formatNowClockText,
  networkSymbolOf,
  readCompactBatteryStatus
} from './PlayerModels';

/** 全屏状态信息（时间 / 网络 / 电量）三项显示开关的最终生效结果。 */
export interface FsStatusItemFlags {
  time: boolean;
  battery: boolean;
  network: boolean;
}

export interface FsStatusTimerGate {
  mode: string;
  isFullscreen: boolean;
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  controlsVisible: boolean;
  screenLocked: boolean;
  videoCollapsedActive: boolean;
}

export interface FsStatusInlineInput {
  inTopBar: boolean;
  itemCount: number;
  cleanTitleBar: boolean;
  stageW: number;
  wideFullscreenBar: boolean;
}

/** 三项全部关闭时兜底只显示时间，避免出现空胶囊。 */
export function fsStatusResolveFlags(showTime: boolean, showBattery: boolean, showNetwork: boolean): FsStatusItemFlags {
  const allOff: boolean = !showTime && !showBattery && !showNetwork;
  return {
    time: allOff ? true : showTime,
    battery: showBattery,
    network: showNetwork
  };
}

export function fsStatusItemCount(flags: FsStatusItemFlags): number {
  return (flags.time ? 1 : 0) + (flags.network ? 1 : 0) + (flags.battery ? 1 : 0);
}

/** 仅全屏且非「关闭」模式时，才需要运行整分钟时钟与电量/网络监听。 */
export function fsStatusShouldRunTimer(gate: FsStatusTimerGate): boolean {
  if (gate.mode === 'off' || !gate.isFullscreen || gate.pageDisposed || !gate.pageActive || gate.appBackgrounded) {
    return false;
  }
  if (gate.mode === 'always') {
    return true;
  }
  return gate.controlsVisible && !gate.screenLocked && !gate.videoCollapsedActive;
}

/** 顶栏是否有足够宽度把状态胶囊放在「更多」左侧（否则回落到第二行，避免挤压按钮）。 */
export function fsStatusShowInlineInTopBar(input: FsStatusInlineInput): boolean {
  if (!input.inTopBar) {
    return false;
  }
  if (input.cleanTitleBar) {
    return input.itemCount <= 1 || input.stageW >= 520;
  }
  if (input.itemCount <= 1) {
    return input.wideFullscreenBar;
  }
  if (input.itemCount === 2) {
    return input.stageW >= 780;
  }
  return input.stageW >= 920;
}

/** 距离下一个整分钟的延迟（附加 50ms 余量，最少 120ms）。 */
export function fsStatusNextMinuteDelayMs(nowMs: number): number {
  return Math.max(120, 60000 - (nowMs % 60000) + 50);
}

/**
 * 全屏状态信息独立模型：自持时间文本、电量与网络快照，
 * 以及整分钟定时器、电量广播订阅、网络监听三类系统资源（统一由 `release()` 释放，杜绝泄漏）。
 */
@Observed
export class PlayerFsStatusModel {
  timeText: string = '';
  batteryAvailable: boolean = false;
  batterySoc: number = -1;
  batteryCharging: boolean = false;
  networkKind: CompactNetworkKind = 'none';
  networkLabel: string = '';

  private clockTimer: number = -1;
  private netRecheckTimer: number = -1;
  private batterySubscriber: commonEventManager.CommonEventSubscriber | null = null;
  private netConn: connection.NetConnection | null = null;
  /** 整分钟回调：由宿主重新评估最新显示条件后再次 `sync`（未设置时按上次条件自行刷新）。 */
  onMinuteTick: (() => void) | null = null;

  accessibilityText(flags: FsStatusItemFlags): string {
    const parts: string[] = [];
    if (flags.time) {
      parts.push('系统时间 ' + (this.timeText !== '' ? this.timeText : formatNowClockText()));
    }
    if (flags.network) {
      parts.push('网络 ' + (this.networkLabel !== '' ? this.networkLabel : '未知'));
    }
    if (flags.battery) {
      const batText: string = this.batteryAvailable
        ? (this.batterySoc + '%' + (this.batteryCharging ? ' 充电中' : ''))
        : '电量未知';
      parts.push('电量 ' + batText);
    }
    return parts.join('，');
  }

  refreshTimeText(): void {
    const next: string = formatNowClockText();
    if (this.timeText !== next) {
      this.timeText = next;
    }
  }

  refreshBattery(): void {
    const bat: CompactBatteryStatus = readCompactBatteryStatus();
    if (this.batteryAvailable !== bat.available) {
      this.batteryAvailable = bat.available;
    }
    if (this.batterySoc !== bat.soc) {
      this.batterySoc = bat.soc;
    }
    if (this.batteryCharging !== bat.charging) {
      this.batteryCharging = bat.charging;
    }
  }

  refreshNetwork(): void {
    const net: CompactNetworkStatus = NetUtil.getCompactNetworkStatus();
    if (this.networkKind !== net.kind) {
      this.networkKind = net.kind;
    }
    if (this.networkLabel !== net.label) {
      this.networkLabel = net.label;
    }
  }

  /**
   * 按当前开关与显示条件同步快照与系统资源：
   * - `enabled=false`（关闭模式或非全屏）立即释放全部资源；
   * - `shouldRun=false` 时仅刷新一次快照，不常驻监听。
   */
  sync(flags: FsStatusItemFlags, enabled: boolean, shouldRun: boolean, refreshNow: boolean): void {
    if (!enabled) {
      this.release();
      return;
    }
    if (flags.time && (refreshNow || this.timeText === '')) {
      this.refreshTimeText();
    }
    if (flags.battery && (refreshNow || (!this.batteryAvailable && this.batterySoc < 0))) {
      this.refreshBattery();
    }
    if (flags.network && (refreshNow || this.networkLabel === '')) {
      this.refreshNetwork();
    }
    if (!shouldRun) {
      this.release();
      return;
    }
    if (flags.battery) {
      this.ensureBatteryWatcher();
    } else {
      this.clearBatteryWatcher();
    }
    if (flags.network) {
      this.ensureNetworkWatcher();
    } else {
      this.clearNetworkWatcher();
    }
    this.clearClockTick();
    if (flags.time) {
      this.clockTimer = setTimeout(() => {
        this.clockTimer = -1;
        if (this.onMinuteTick !== null) {
          this.onMinuteTick();
        } else {
          this.sync(flags, enabled, shouldRun, true);
        }
      }, fsStatusNextMinuteDelayMs(Date.now()));
    }
  }

  /** 释放整分钟定时器、电量广播订阅与网络监听（切后台、隐藏页、退出全屏、销毁时调用）。 */
  release(): void {
    this.clearClockTick();
    this.clearBatteryWatcher();
    this.clearNetworkWatcher();
  }

  private clearClockTick(): void {
    if (this.clockTimer >= 0) {
      clearTimeout(this.clockTimer);
      this.clockTimer = -1;
    }
  }

  private clearBatteryWatcher(): void {
    if (this.batterySubscriber !== null) {
      const sub: commonEventManager.CommonEventSubscriber = this.batterySubscriber;
      this.batterySubscriber = null;
      try {
        commonEventManager.unsubscribe(sub, () => {});
      } catch (_e) {
      }
    }
  }

  private ensureBatteryWatcher(): void {
    if (this.batterySubscriber !== null) {
      return;
    }
    if (!canIUse('SystemCapability.PowerManager.BatteryManager.Core')) {
      return;
    }
    try {
      const subInfo: commonEventManager.CommonEventSubscribeInfo = {
        events: [
          commonEventManager.Support.COMMON_EVENT_BATTERY_CHANGED,
          commonEventManager.Support.COMMON_EVENT_POWER_CONNECTED,
          commonEventManager.Support.COMMON_EVENT_POWER_DISCONNECTED
        ]
      };
      const sub: commonEventManager.CommonEventSubscriber = commonEventManager.createSubscriberSync(subInfo);
      this.batterySubscriber = sub;
      commonEventManager.subscribe(sub, (_err: BusinessError, _data: commonEventManager.CommonEventData) => {
        if (this.batterySubscriber !== sub) {
          return;
        }
        this.refreshBattery();
      });
    } catch (_e) {
      this.batterySubscriber = null;
    }
  }

  private clearNetworkWatcher(): void {
    if (this.netRecheckTimer >= 0) {
      clearTimeout(this.netRecheckTimer);
      this.netRecheckTimer = -1;
    }
    if (this.netConn !== null) {
      const conn: connection.NetConnection = this.netConn;
      this.netConn = null;
      try {
        conn.unregister(() => {});
      } catch (_e) {
      }
    }
  }

  private scheduleNetRecheck(): void {
    if (this.netRecheckTimer >= 0) {
      clearTimeout(this.netRecheckTimer);
    }
    this.netRecheckTimer = setTimeout(() => {
      this.netRecheckTimer = -1;
      if (this.netConn !== null) {
        this.refreshNetwork();
      }
    }, 300);
  }

  private ensureNetworkWatcher(): void {
    if (this.netConn !== null) {
      return;
    }
    try {
      const conn: connection.NetConnection = connection.createNetConnection();
      this.netConn = conn;
      const onNetChanged = (): void => {
        if (this.netConn !== conn) {
          return;
        }
        this.refreshNetwork();
      };
      conn.on('netAvailable', (_h: connection.NetHandle) => {
        onNetChanged();
      });
      conn.on('netCapabilitiesChange', (_info: connection.NetCapabilityInfo) => {
        onNetChanged();
      });
      conn.on('netLost', (_h: connection.NetHandle) => {
        onNetChanged();
        this.scheduleNetRecheck();
      });
      conn.on('netUnavailable', () => {
        onNetChanged();
      });
      conn.register((_err: BusinessError) => {
        if (this.netConn !== conn) {
          try {
            conn.unregister(() => {});
          } catch (_ue) {
          }
          return;
        }
        this.refreshNetwork();
      });
    } catch (_e) {
      this.netConn = null;
    }
  }
}

/** 全屏顶栏状态胶囊（时间 / 网络 / 电量），跟随控制栏材质与光感作用域。 */
@Component
export struct PlayerFsClockTopBarPill {
  @ObjectLink status: PlayerFsStatusModel;
  @Prop showTime: boolean = true;
  @Prop showBattery: boolean = false;
  @Prop showNetwork: boolean = false;
  @Prop wideBar: boolean = false;
  @Prop singleItemFont: number = 12;
  @Prop pillPadV: number = 4;
  @Prop inScope: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop minimalChrome: boolean = false;
  @Prop controlScale: number = 1.0;
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  private flags(): FsStatusItemFlags {
    return { time: this.showTime, battery: this.showBattery, network: this.showNetwork };
  }

  private scaledDim(base: number, minVal: number, maxVal: number): number {
    if (!Number.isFinite(this.controlScale) || Math.abs(this.controlScale - 1.0) < 0.001) {
      return base;
    }
    const v: number = Math.round(base * this.controlScale * 2) / 2;
    return Math.max(minVal, Math.min(maxVal, v));
  }

  private itemFont(): number {
    return fsStatusItemCount(this.flags()) > 1
      ? this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16)
      : this.singleItemFont;
  }

  build() {
    Row({ space: this.scaledDim(this.wideBar ? 6 : 5, 3, 8) }) {
      if (this.showTime) {
        Row({ space: 3.5 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16))
            .fontColor([this.minimalChrome ? '#E6FFFFFF' : Mat.videoCtrlSubIcon(this.immersiveActive, this.inScope, this.materialQuality, '#D9FFFFFF', this.glassStrength, this.playerGlassTier, true)])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.timeText !== '' ? this.status.timeText : formatNowClockText())
            .fontSize(this.itemFont())
            .fontWeight(FontWeight.Medium)
            .fontColor(this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlFg(this.immersiveActive, this.inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }

      if (this.showTime && (this.showNetwork || this.showBattery)) {
        Row()
          .width(1)
          .height(this.scaledDim(this.wideBar ? 11 : 9.5, 8, 14))
          .borderRadius(0.5)
          .backgroundColor(Mat.videoCtrlDivider(this.immersiveActive, this.inScope, this.materialQuality))
          .flexShrink(0)
      }

      if (this.showNetwork) {
        Row({ space: 3 }) {
          SymbolGlyph(networkSymbolOf(this.status.networkKind))
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16))
            .fontColor([this.status.networkKind === 'none'
              ? '#FBBF24'
              : (this.minimalChrome ? '#E6FFFFFF' : Mat.videoCtrlSubIcon(this.immersiveActive, this.inScope, this.materialQuality, '#D9FFFFFF', this.glassStrength, this.playerGlassTier, true))])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.networkLabel !== '' ? this.status.networkLabel : '网络')
            .fontSize(this.itemFont())
            .fontWeight(FontWeight.Medium)
            .fontColor(this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlFg(this.immersiveActive, this.inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }

      if (this.showNetwork && this.showBattery) {
        Row()
          .width(1)
          .height(this.scaledDim(this.wideBar ? 11 : 9.5, 8, 14))
          .borderRadius(0.5)
          .backgroundColor(Mat.videoCtrlDivider(this.immersiveActive, this.inScope, this.materialQuality))
          .flexShrink(0)
      }

      if (this.showBattery) {
        Row({ space: 3 }) {
          SymbolGlyph(batterySymbolOf(this.status.batteryAvailable, this.status.batterySoc, this.status.batteryCharging))
            .fontSize(this.scaledDim(this.wideBar ? 14 : 13, 10, 17))
            .fontColor([this.status.batteryCharging
              ? '#34D399'
              : ((this.status.batteryAvailable && this.status.batterySoc <= 20)
                ? '#FF6B6B'
                : (this.minimalChrome ? '#E6FFFFFF' : Mat.videoCtrlSubIcon(this.immersiveActive, this.inScope, this.materialQuality, '#D9FFFFFF', this.glassStrength, this.playerGlassTier, true)))])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.batteryAvailable ? (this.status.batterySoc + '%') : '--%')
            .fontSize(this.itemFont())
            .fontWeight(FontWeight.Medium)
            .fontColor(this.minimalChrome ? '#FFFFFF' : Mat.videoCtrlFg(this.immersiveActive, this.inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
    }
    .id('player_fs_clock_topbar')
    .accessibilityText(this.status.accessibilityText(this.flags()))
    .padding({
      left: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.wideBar ? 10 : 8.5, 6, 13),
      right: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.wideBar ? 10 : 8.5, 6, 13),
      top: this.pillPadV,
      bottom: this.pillPadV
    })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.minimalChrome ? Color.Transparent : Mat.videoCtrlBg(this.immersiveActive, this.inScope, this.materialQuality, '#55000000'))
    .backgroundEffect(this.minimalChrome ? undefined : Mat.videoCtrlEffect(this.immersiveActive, this.inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(this.minimalChrome ? { width: 0, color: Color.Transparent } : Mat.videoCtrlBorder(this.immersiveActive, this.inScope, this.materialQuality, undefined, this.glassStrength))
    .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersiveActive, this.inScope, this.materialQuality))
    .systemMaterial(this.minimalChrome ? Mat.empty() : Mat.videoCtrl(this.immersiveActive, false, this.inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .hitTestBehavior(HitTestMode.None)
  }
}

/** 全屏常驻模式下隐藏控制栏 / 锁屏时右上角的轻透状态微胶囊（同步响应播放页按键缩放与极简外观）。 */
@Component
export struct PlayerFsClockFloatingBadge {
  @ObjectLink status: PlayerFsStatusModel;
  @Prop showTime: boolean = true;
  @Prop showBattery: boolean = false;
  @Prop showNetwork: boolean = false;
  @Prop wideBar: boolean = false;
  @Prop controlScale: number = 1.0;
  @Prop minimalChrome: boolean = false;

  private scaledDim(base: number, minVal: number, maxVal: number): number {
    if (!Number.isFinite(this.controlScale) || Math.abs(this.controlScale - 1.0) < 0.001) {
      return base;
    }
    const v: number = Math.round(base * this.controlScale * 2) / 2;
    return Math.max(minVal, Math.min(maxVal, v));
  }

  build() {
    Row({ space: this.scaledDim(this.wideBar ? 5.5 : 4.5, 3, 7.5) }) {
      if (this.showTime) {
        Row({ space: 3 }) {
          SymbolGlyph($r('sys.symbol.clock'))
            .fontSize(this.scaledDim(this.wideBar ? 12 : 11, 9, 15.5))
            .fontColor(['#D9FFFFFF'])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.timeText !== '' ? this.status.timeText : formatNowClockText())
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16.5))
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }

      if (this.showTime && (this.showNetwork || this.showBattery)) {
        Row()
          .width(1)
          .height(this.scaledDim(this.wideBar ? 10 : 8.5, 7, 13))
          .borderRadius(0.5)
          .backgroundColor('#38FFFFFF')
          .flexShrink(0)
      }

      if (this.showNetwork) {
        Row({ space: 3 }) {
          SymbolGlyph(networkSymbolOf(this.status.networkKind))
            .fontSize(this.scaledDim(this.wideBar ? 12 : 11, 9, 15.5))
            .fontColor([this.status.networkKind === 'none' ? '#FBBF24' : '#D9FFFFFF'])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.networkLabel !== '' ? this.status.networkLabel : '网络')
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16.5))
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }

      if (this.showNetwork && this.showBattery) {
        Row()
          .width(1)
          .height(this.scaledDim(this.wideBar ? 10 : 8.5, 7, 13))
          .borderRadius(0.5)
          .backgroundColor('#38FFFFFF')
          .flexShrink(0)
      }

      if (this.showBattery) {
        Row({ space: 3 }) {
          SymbolGlyph(batterySymbolOf(this.status.batteryAvailable, this.status.batterySoc, this.status.batteryCharging))
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16.5))
            .fontColor([this.status.batteryCharging
              ? '#34D399'
              : ((this.status.batteryAvailable && this.status.batterySoc <= 20) ? '#FF6B6B' : '#D9FFFFFF')])
            .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
            .flexShrink(0)
          Text(this.status.batteryAvailable ? (this.status.batterySoc + '%') : '--%')
            .fontSize(this.scaledDim(this.wideBar ? 13 : 12, 9.5, 16.5))
            .fontWeight(FontWeight.Medium)
            .fontColor('#F2FFFFFF')
            .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
      }
    }
    .id('player_fs_clock_floating')
    .accessibilityText(this.status.accessibilityText({
      time: this.showTime,
      battery: this.showBattery,
      network: this.showNetwork
    }))
    .padding({
      left: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.wideBar ? 9.5 : 8, 5.5, 13),
      right: this.minimalChrome ? this.scaledDim(4, 2.5, 6) : this.scaledDim(this.wideBar ? 9.5 : 8, 5.5, 13),
      top: this.minimalChrome ? this.scaledDim(2, 1, 3.5) : this.scaledDim(this.wideBar ? 4 : 3, 2, 6),
      bottom: this.minimalChrome ? this.scaledDim(2, 1, 3.5) : this.scaledDim(this.wideBar ? 4 : 3, 2, 6)
    })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.minimalChrome ? Color.Transparent : '#59000000')
    .border(this.minimalChrome ? { width: 0, color: Color.Transparent } : { width: 0.5, color: '#24FFFFFF' })
    .alignItems(VerticalAlign.Center)
  }
}
