import { Callback } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { curves } from '@kit.ArkUI';

/**
 * 鸿蒙原生「智感握姿」硬件感知管理器（基于 @kit.MultimodalAwarenessKit）：
 * - 实时订阅 holdingHandChanged（API 20+ 握持手）与 operatingHandChanged（API 15+ 操作手）双通道；
 * - 左手握持 / 操作时全局广播 smartGripSide = 'left'，右手时广播 'right'；
 * - 兼容不支持传感器的机型与模拟器（捕获 801 优雅降级，零崩溃）；
 * - 遵循华为官方 bpta-smart-reach 侧边绕行过渡曲线 interpolatingSpring(0, 1, 170, 17)。
 */
export class SmartGrip {
  private static enabled: boolean = false;
  private static holdingSubscribed: boolean = false;
  private static operatingSubscribed: boolean = false;

  private static holdingCb: Callback<motion.HoldingHandStatus> = (status: motion.HoldingHandStatus) => {
    if (!SmartGrip.enabled) {
      return;
    }
    if (status === motion.HoldingHandStatus.LEFT_HAND_HELD) {
      SmartGrip.applySide('left', '已实时感知：左手握持');
    } else if (status === motion.HoldingHandStatus.RIGHT_HAND_HELD) {
      SmartGrip.applySide('right', '已实时感知：右手握持');
    } else if (status === motion.HoldingHandStatus.BOTH_HANDS_HELD) {
      AppStorage.setOrCreate('smartGripStatus', '已实时感知：双手握持（保持当前侧）');
    }
  };

  private static operatingCb: Callback<motion.OperatingHandStatus> = (status: motion.OperatingHandStatus) => {
    if (!SmartGrip.enabled) {
      return;
    }
    if (status === motion.OperatingHandStatus.LEFT_HAND_OPERATED) {
      SmartGrip.applySide('left', '已实时感知：左手操作');
    } else if (status === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) {
      SmartGrip.applySide('right', '已实时感知：右手操作');
    }
  };

  private static applySide(side: string, desc: string): void {
    AppStorage.setOrCreate('smartGripSide', side);
    AppStorage.setOrCreate('smartGripStatus', desc);
  }

  static init(enable: boolean): void {
    AppStorage.setOrCreate('smartGripOn', enable);
    if (AppStorage.get<string>('smartGripSide') === undefined) {
      AppStorage.setOrCreate('smartGripSide', 'right');
    }
    SmartGrip.setEnabled(enable);
  }

  static setEnabled(enable: boolean): void {
    SmartGrip.enabled = enable;
    AppStorage.setOrCreate('smartGripOn', enable);
    if (!enable) {
      SmartGrip.unsubscribeAll();
      AppStorage.setOrCreate('smartGripSide', 'right');
      AppStorage.setOrCreate('smartGripStatus', '已关闭（悬浮按钮固定在右侧）');
      return;
    }

    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      AppStorage.setOrCreate('smartGripStatus', '当前设备暂不支持智感握姿硬件传感器');
      return;
    }

    let anySubscribed: boolean = false;
    // 1. 优先订阅 API 20+ 握持手状态（holdingHandChanged）
    if (!SmartGrip.holdingSubscribed) {
      try {
        motion.on('holdingHandChanged', SmartGrip.holdingCb);
        SmartGrip.holdingSubscribed = true;
        anySubscribed = true;
      } catch (_he) {
        SmartGrip.holdingSubscribed = false;
      }
    } else {
      anySubscribed = true;
    }

    // 2. 同步订阅 API 15+ 操作手状态（operatingHandChanged）并读取最近操作手
    if (!SmartGrip.operatingSubscribed) {
      try {
        motion.on('operatingHandChanged', SmartGrip.operatingCb);
        SmartGrip.operatingSubscribed = true;
        anySubscribed = true;
      } catch (_oe) {
        SmartGrip.operatingSubscribed = false;
      }
    } else {
      anySubscribed = true;
    }

    let gotInitial: boolean = false;
    try {
      const recent: motion.OperatingHandStatus = motion.getRecentOperatingHandStatus();
      if (recent === motion.OperatingHandStatus.LEFT_HAND_OPERATED) {
        SmartGrip.applySide('left', '已实时感知：左手操作');
        gotInitial = true;
      } else if (recent === motion.OperatingHandStatus.RIGHT_HAND_OPERATED) {
        SmartGrip.applySide('right', '已实时感知：右手操作');
        gotInitial = true;
      }
    } catch (_re) {
    }

    if (!gotInitial) {
      AppStorage.setOrCreate(
        'smartGripStatus',
        anySubscribed ? '已开启：正在实时感知左右手握持姿态' : '当前设备暂不支持硬件握姿感应'
      );
    }
  }

  private static unsubscribeAll(): void {
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      SmartGrip.holdingSubscribed = false;
      SmartGrip.operatingSubscribed = false;
      return;
    }
    if (SmartGrip.holdingSubscribed) {
      try {
        motion.off('holdingHandChanged', SmartGrip.holdingCb);
      } catch (_e) {
      }
      SmartGrip.holdingSubscribed = false;
    }
    if (SmartGrip.operatingSubscribed) {
      try {
        motion.off('operatingHandChanged', SmartGrip.operatingCb);
      } catch (_e) {
      }
      SmartGrip.operatingSubscribed = false;
    }
  }

  static dispose(): void {
    SmartGrip.enabled = false;
    SmartGrip.unsubscribeAll();
  }

  static isLeft(smartGripOn: boolean, smartGripSide: string): boolean {
    return smartGripOn && smartGripSide === 'left';
  }

  /** 华为官方智感握姿侧边绕行切换动画（沿当前侧滑出、从对侧滑入） */
  static edgeTransition(isLeft: boolean): TransitionEffect {
    return TransitionEffect.move(isLeft ? TransitionEdge.START : TransitionEdge.END)
      .animation({ curve: curves.interpolatingSpring(0, 1, 170, 17) });
  }
}
