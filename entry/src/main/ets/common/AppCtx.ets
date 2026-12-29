import { AbilityConstant, bundleManager, common, Want } from '@kit.AbilityKit';
import { display, promptAction, UIContext, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { DisplayScale } from './DisplayScale';

/**
 * 全局 Ability 与 UI 上下文桥接中心（API 26）：
 * 统一提供 UIAbilityContext、UIContext、主窗口、弹窗确认、系统浏览器跳转与 px/vp 换算。
 */
export class AppCtx {
  private static abilityCtx: common.UIAbilityContext | null = null;
  private static uiCtx: UIContext | null = null;
  private static mainWin: window.Window | null = null;
  private static winStage: window.WindowStage | null = null;
  private static cachedBundleName: string = '';
  private static cachedVersionName: string = '';

  static bindAbility(ctx: common.UIAbilityContext): void {
    AppCtx.abilityCtx = ctx;
    if (ctx.abilityInfo !== undefined && ctx.abilityInfo.bundleName !== '') {
      AppCtx.cachedBundleName = ctx.abilityInfo.bundleName;
    }
  }

  static bindWindowStage(stage: window.WindowStage): void {
    AppCtx.winStage = stage;
  }

  static clearWindowStage(): void {
    AppCtx.winStage = null;
  }

  static windowStageOrNull(): window.WindowStage | null {
    return AppCtx.winStage;
  }

  static bindWindow(win: window.Window): void {
    AppCtx.mainWin = win;
    try {
      const ui: UIContext = win.getUIContext();
      if (ui !== undefined && ui !== null) {
        AppCtx.uiCtx = ui;
      }
    } catch (_e) {
    }
  }

  static bindUi(ui: UIContext): void {
    AppCtx.uiCtx = ui;
  }

  static clearWindow(): void {
    AppCtx.mainWin = null;
    AppCtx.uiCtx = null;
  }

  static windowOrNull(): window.Window | null {
    return AppCtx.mainWin;
  }

  static ability(): common.UIAbilityContext {
    if (AppCtx.abilityCtx === null) {
      throw new Error('AppCtx.abilityCtx not initialized');
    }
    return AppCtx.abilityCtx;
  }

  static abilityOrNull(): common.UIAbilityContext | null {
    return AppCtx.abilityCtx;
  }

  /** 同步鸿蒙系统任务级跨设备应用接续开关状态（EntryAbility 启动/接续与设置页实时切换共用） */
  static syncMissionContinueState(enabled: boolean): void {
    const ctx: common.UIAbilityContext | null = AppCtx.abilityCtx;
    if (ctx === null) {
      return;
    }
    const state: AbilityConstant.ContinueState = enabled
      ? AbilityConstant.ContinueState.ACTIVE
      : AbilityConstant.ContinueState.INACTIVE;
    try {
      void ctx.setMissionContinueState(state).catch((_err: BusinessError) => {
      });
    } catch (_e) {
    }
  }

  static ui(): UIContext | null {
    if (AppCtx.uiCtx !== null) {
      return AppCtx.uiCtx;
    }
    if (AppCtx.mainWin !== null) {
      try {
        const ui: UIContext = AppCtx.mainWin.getUIContext();
        if (ui !== undefined && ui !== null) {
          AppCtx.uiCtx = ui;
          return ui;
        }
      } catch (_e) {
      }
    }
    return null;
  }

  static bundleName(): string {
    if (AppCtx.cachedBundleName !== '') {
      return AppCtx.cachedBundleName;
    }
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.name !== '') {
        AppCtx.cachedBundleName = info.name;
        return AppCtx.cachedBundleName;
      }
    } catch (_e) {
    }
    return 'com.balabala.app';
  }

  /** 读取并缓存运行期应用版本号（如 '1.8.16'），零重复同步 IPC，供设置页新功能微标窗口期判断复用 */
  static appVersion(): string {
    if (AppCtx.cachedVersionName !== '') {
      return AppCtx.cachedVersionName;
    }
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName !== undefined && info.versionName !== '') {
        AppCtx.cachedVersionName = info.versionName;
        return AppCtx.cachedVersionName;
      }
    } catch (_e) {
    }
    return '';
  }

  static abilityName(): string {
    if (AppCtx.abilityCtx !== null && AppCtx.abilityCtx.abilityInfo !== undefined &&
      AppCtx.abilityCtx.abilityInfo.name !== '') {
      return AppCtx.abilityCtx.abilityInfo.name;
    }
    return 'EntryAbility';
  }

  static px2vp(px: number): number {
    if (!Number.isFinite(px) || px <= 0) {
      return 0;
    }
    const ui: UIContext | null = AppCtx.ui();
    if (ui !== null) {
      try {
        const v: number = ui.px2vp(px);
        if (Number.isFinite(v) && v > 0) {
          return v;
        }
      } catch (_e) {
      }
    }
    const customD: number = DisplayScale.activeCustomDensity();
    if (customD > 0) {
      return px / customD;
    }
    try {
      let d: display.Display | null = null;
      if (AppCtx.mainWin !== null) {
        try {
          const props: window.WindowProperties = AppCtx.mainWin.getWindowProperties();
          if (typeof props.displayId === 'number' && props.displayId >= 0) {
            d = display.getDisplayByIdSync(props.displayId);
          }
        } catch (_wd) {
        }
      }
      if (d === null) {
        d = display.getDefaultDisplaySync();
      }
      if (d !== undefined && d !== null && d.densityPixels > 0) {
        return px / d.densityPixels;
      }
    } catch (_e) {
    }
    return px / 3.25;
  }

  static showToast(message: string, duration: number = 1800): void {
    const ui: UIContext | null = AppCtx.ui();
    if (ui === null) {
      return;
    }
    try {
      ui.getPromptAction().showToast({
        message: message,
        duration: duration,
        showMode: promptAction.ToastShowMode.TOP_MOST
      });
    } catch (_e) {
      try {
        ui.getPromptAction().showToast({ message: message, duration: duration });
      } catch (_e2) {
      }
    }
  }

  static confirm(
    title: string,
    message: string,
    confirmText: string,
    onConfirm: () => void,
    destructive: boolean = false,
    cancelText: string = '取消'
  ): void {
    const ui: UIContext | null = AppCtx.ui();
    if (ui === null) {
      return;
    }
    const btnColor: string = destructive ? '#EF4444' : '#FB7299';
    const options: promptAction.ShowDialogOptions = {
      title: title,
      message: message,
      buttons: [
        { text: cancelText, color: '#6B7486' },
        { text: confirmText, color: btnColor }
      ]
    };
    ui.getPromptAction().showDialog(options).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        onConfirm();
      }
    }).catch((_e: BusinessError) => {
    });
  }

  /** 三按钮选择弹窗（兼容已打开的 bindSheet 宿主页，规避双层半模态冲突） */
  static choose(
    title: string,
    message: string,
    primaryText: string,
    onPrimary: () => void,
    secondaryText: string,
    onSecondary: () => void,
    primaryDestructive: boolean = false,
    cancelText: string = '取消'
  ): void {
    const ui: UIContext | null = AppCtx.ui();
    if (ui === null) {
      return;
    }
    const primaryColor: string = primaryDestructive ? '#EF4444' : '#FB7299';
    const options: promptAction.ShowDialogOptions = {
      title: title,
      message: message,
      buttons: [
        { text: cancelText, color: '#6B7486' },
        { text: secondaryText, color: '#FB7299' },
        { text: primaryText, color: primaryColor }
      ]
    };
    ui.getPromptAction().showDialog(options).then((res: promptAction.ShowDialogSuccessResponse) => {
      if (res.index === 1) {
        onSecondary();
      } else if (res.index === 2) {
        onPrimary();
      }
    }).catch((_e: BusinessError) => {
    });
  }

  static async openSystemUrl(url: string): Promise<boolean> {
    const clean: string = url.trim();
    if (AppCtx.abilityCtx === null || clean === '') {
      return false;
    }
    const want: Want = {
      action: 'ohos.want.action.viewData',
      entities: ['entity.system.browsable'],
      uri: clean
    };
    try {
      await AppCtx.abilityCtx.startAbility(want);
      return true;
    } catch (_e) {
      if (/^https?:\/\//i.test(clean)) {
        try {
          await AppCtx.abilityCtx.openLink(clean, { appLinkingOnly: false });
          return true;
        } catch (_e2) {
        }
      }
      return false;
    }
  }

  /** 跳转系统设置 -> 指定应用信息页（注：HarmonyOS NEXT 非默认浏览器/文件类应用信息页无「默认打开」入口） */
  static async openSystemAppSettings(targetBundle?: string): Promise<boolean> {
    if (AppCtx.abilityCtx === null) {
      return false;
    }
    const pkg: string = (targetBundle !== undefined && targetBundle.trim() !== '')
      ? targetBundle.trim()
      : AppCtx.bundleName();
    const want: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'application_info_entry',
      parameters: {
        pushParams: pkg
      }
    };
    try {
      await AppCtx.abilityCtx.startAbility(want);
      return true;
    } catch (_e) {
      return false;
    }
  }

  /** 跳转系统设置 -> 「应用和元服务」总列表（便于查看或管理已安装的 B 站官方客户端及其他应用） */
  static async openSystemAppsSettings(): Promise<boolean> {
    if (AppCtx.abilityCtx === null) {
      return false;
    }
    const appsWant: Want = {
      bundleName: 'com.huawei.hmos.settings',
      abilityName: 'com.huawei.hmos.settings.MainAbility',
      uri: 'application_and_service_settings'
    };
    try {
      await AppCtx.abilityCtx.startAbility(appsWant);
      return true;
    } catch (_e) {
      const rootWant: Want = {
        bundleName: 'com.huawei.hmos.settings',
        abilityName: 'com.huawei.hmos.settings.MainAbility'
      };
      try {
        await AppCtx.abilityCtx.startAbility(rootWant);
        return true;
      } catch (_re) {
        return false;
      }
    }
  }
}
