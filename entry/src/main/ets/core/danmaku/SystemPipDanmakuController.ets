import { BuilderNode, FrameNode, NodeController, UIContext } from '@kit.ArkUI';
import { DiagLog } from '../../common/DiagLog';
import { DanmakuItem } from '../../common/Types';
import { PrefsStore } from '../storage/PrefsStore';
import { DanmakuHitBridge, DanmakuOverlay } from './DanmakuOverlay';
import { shouldFreezeDanmakuDuringBuffering } from './DanmakuPinRules';
import {
  DanmakuPrefsSnapshot,
  danmakuEffectiveArea,
  danmakuPrefsEqual,
  danmakuPrefsFromSettings
} from './DanmakuPrefsModel';
import {
  resolvePipDanmakuTopMargin,
  shouldRunSystemPipDanmakuOverlay
} from './PipDanmakuRules';

class SystemPipDanmakuParams {
  isLive: boolean;
  isPlaying: boolean;
  buffering: boolean;
  dmEnabled: boolean;
  seekRevision: number;
  prefs: DanmakuPrefsSnapshot;
  hitBridge: DanmakuHitBridge;

  constructor(
    isLive: boolean,
    isPlaying: boolean,
    buffering: boolean,
    dmEnabled: boolean,
    seekRevision: number,
    prefs: DanmakuPrefsSnapshot,
    hitBridge: DanmakuHitBridge
  ) {
    this.isLive = isLive;
    this.isPlaying = isPlaying;
    this.buffering = buffering;
    this.dmEnabled = dmEnabled;
    this.seekRevision = seekRevision;
    this.prefs = prefs;
    this.hitBridge = hitBridge;
  }
}

@Builder
function buildSystemPipDanmakuOverlay(params: SystemPipDanmakuParams): void {
  Stack() {
    if (params.dmEnabled) {
      DanmakuOverlay({
        isLive: params.isLive,
        isPlaying: params.isPlaying,
        pausedForTransition: shouldFreezeDanmakuDuringBuffering(params.isLive, params.buffering),
        allowInBackground: true,
        compactPipMode: true,
        dmEnabled: params.dmEnabled,
        seekRevision: params.seekRevision,
        opacityLevel: params.prefs.opacity,
        fontScale: params.prefs.fontScale,
        displayArea: danmakuEffectiveArea(params.prefs, params.isLive),
        speedScale: params.prefs.speed,
        lineHeightScale: params.prefs.lineHeight,
        strokeStyle: params.prefs.strokeStyle,
        strokeWidth: params.prefs.strokeWidth,
        fontWeightMode: params.prefs.fontWeight,
        fontFamily: params.prefs.fontFamily,
        topMargin: resolvePipDanmakuTopMargin(params.prefs.topMargin),
        bottomAvoid: 4,
        densityMode: params.prefs.density,
        minWeight: params.prefs.minWeight,
        adaptiveSize: params.prefs.adaptiveSize,
        uniformWhite: params.prefs.uniformWhite,
        liveShowUser: params.prefs.liveShowUser,
        blockScroll: params.prefs.blockScroll,
        blockTop: params.prefs.blockTop,
        blockBottom: params.prefs.blockBottom,
        blockColor: params.prefs.blockColor,
        mergeDup: params.prefs.mergeDup,
        mergeScaleOn: params.prefs.mergeScaleOn,
        mergeThreshold: params.prefs.mergeThreshold,
        mergeRate: params.prefs.mergeRate,
        blockedWords: params.prefs.blockedWords,
        blockedHashes: params.prefs.blockedHashes,
        hitBridge: params.hitBridge
      })
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.None)
    }
  }
  .width('100%')
  .height('100%')
  .backgroundColor(Color.Transparent)
  .hitTestBehavior(HitTestMode.None)
}

/**
 * HarmonyOS 系统画中画（PiPWindow）自定义弹幕叠加层控制器：
 * - 通过 PiPConfiguration.customUIController（NodeController + BuilderNode）在系统画中画 XComponent 上方叠加原生弹幕层；
 * - 持有独立 DanmakuHitBridge，绝不覆盖主播放页 DanmakuOverlay 的回调与点击命中测试；
 * - 每次系统画中画开启时基于最新 PiP UIContext 重建 BuilderNode，关闭/销毁时立即 dispose 防内存与 DisplaySync 泄漏。
 */
export class SystemPipDanmakuController extends NodeController {
  private readonly bridge: DanmakuHitBridge = new DanmakuHitBridge();
  private readonly wrappedBuilder: WrappedBuilder<[SystemPipDanmakuParams]> =
    wrapBuilder<[SystemPipDanmakuParams]>(buildSystemPipDanmakuOverlay);

  private builderNode: BuilderNode<[SystemPipDanmakuParams]> | null = null;
  private pipUiContext: UIContext | null = null;
  private isLive: boolean = false;
  private isPlaying: boolean = false;
  private isBuffering: boolean = false;
  private dmEnabled: boolean = false;
  private pipVisible: boolean = true;
  private seekRevision: number = 0;
  private prefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(PrefsStore.settings());

  getBridge(): DanmakuHitBridge {
    return this.bridge;
  }

  private effectiveEnabled(): boolean {
    return shouldRunSystemPipDanmakuOverlay(this.dmEnabled, this.pipVisible);
  }

  private buildParams(): SystemPipDanmakuParams {
    return new SystemPipDanmakuParams(
      this.isLive,
      this.isPlaying,
      this.isBuffering,
      this.effectiveEnabled(),
      this.seekRevision,
      this.prefs,
      this.bridge
    );
  }

  private disposeNodeOnly(): void {
    const oldNode: BuilderNode<[SystemPipDanmakuParams]> | null = this.builderNode;
    const oldUi: UIContext | null = this.pipUiContext;
    this.builderNode = null;
    this.pipUiContext = null;
    if (oldNode === null) {
      return;
    }
    const doDispose = (): void => {
      try {
        oldNode.dispose();
      } catch (_de) {
      }
    };
    if (oldUi !== null) {
      try {
        oldUi.runScopedTask(doDispose);
        return;
      } catch (_se) {
      }
    }
    doDispose();
  }

  private pushParamsUpdate(): void {
    const node: BuilderNode<[SystemPipDanmakuParams]> | null = this.builderNode;
    if (node === null) {
      return;
    }
    const nextParams: SystemPipDanmakuParams = this.buildParams();
    const doUpdate = (): void => {
      if (this.builderNode !== node) {
        return;
      }
      try {
        node.update(nextParams);
      } catch (_ue) {
      }
    };
    if (this.pipUiContext !== null) {
      try {
        this.pipUiContext.runScopedTask(doUpdate);
        return;
      } catch (_se) {
      }
    }
    doUpdate();
  }

  makeNode(uiContext: UIContext): FrameNode | null {
    if (uiContext === undefined || uiContext === null) {
      return null;
    }
    // 每次画中画窗口拉起都会创建全新独立 UIContext，先彻底释放上一轮节点防跨窗口失效或泄漏
    this.disposeNodeOnly();
    this.pipUiContext = uiContext;
    const node: BuilderNode<[SystemPipDanmakuParams]> = new BuilderNode<[SystemPipDanmakuParams]>(uiContext);
    try {
      node.build(this.wrappedBuilder, this.buildParams());
      this.builderNode = node;
      DiagLog.record(
        'DM',
        'pip_custom_ui makeNode live=' + (this.isLive ? '1' : '0') +
          ' on=' + (this.effectiveEnabled() ? '1' : '0') +
          ' play=' + (this.isPlaying ? '1' : '0')
      );
      return node.getFrameNode();
    } catch (_be) {
      try {
        node.dispose();
      } catch (_de) {
      }
      this.pipUiContext = null;
      return null;
    }
  }

  aboutToDisappear(): void {
    this.disposeNodeOnly();
  }

  configure(
    isLive: boolean,
    dmEnabled: boolean,
    isPlaying: boolean,
    prefs: DanmakuPrefsSnapshot,
    isBuffering: boolean = false
  ): void {
    const prevEff: boolean = this.effectiveEnabled();
    const changed: boolean = this.isLive !== isLive ||
      this.dmEnabled !== dmEnabled ||
      this.isPlaying !== isPlaying ||
      this.isBuffering !== isBuffering ||
      !danmakuPrefsEqual(this.prefs, prefs);
    this.isLive = isLive;
    this.dmEnabled = dmEnabled;
    this.isPlaying = isPlaying;
    this.isBuffering = isBuffering;
    this.prefs = prefs;
    if (changed || prevEff !== this.effectiveEnabled()) {
      this.pushParamsUpdate();
    }
  }

  setPlaying(playing: boolean): void {
    if (this.isPlaying === playing) {
      return;
    }
    this.isPlaying = playing;
    this.pushParamsUpdate();
  }

  setBuffering(buffering: boolean): void {
    if (this.isBuffering === buffering) {
      return;
    }
    this.isBuffering = buffering;
    this.pushParamsUpdate();
  }

  setEnabled(enabled: boolean): void {
    if (this.dmEnabled === enabled) {
      return;
    }
    this.dmEnabled = enabled;
    this.pushParamsUpdate();
  }

  setPipVisible(visible: boolean): void {
    if (this.pipVisible === visible) {
      return;
    }
    this.pipVisible = visible;
    this.pushParamsUpdate();
  }

  setPrefs(prefs: DanmakuPrefsSnapshot): void {
    if (danmakuPrefsEqual(this.prefs, prefs)) {
      return;
    }
    this.prefs = prefs;
    this.pushParamsUpdate();
  }

  setItems(items: DanmakuItem[]): void {
    this.bridge.setItems(items);
  }

  setTimeMs(ms: number): void {
    this.bridge.setTimeMs(ms);
  }

  setPlaybackSpeed(speed: number): void {
    this.bridge.setPlaybackSpeed(speed);
  }

  pushLive(item: DanmakuItem): void {
    this.bridge.pushLive(item);
  }

  pushLocal(item: DanmakuItem): void {
    this.bridge.pushLocal(item);
  }

  clearLive(): void {
    this.bridge.clearLive();
  }

  notifySeek(targetMs?: number): void {
    if (targetMs !== undefined) {
      this.bridge.setTimeMs(targetMs);
    }
    this.seekRevision += 1;
    this.pushParamsUpdate();
  }

  onPipStopped(): void {
    this.pipVisible = true;
    this.disposeNodeOnly();
  }

  dispose(): void {
    this.dmEnabled = false;
    this.isPlaying = false;
    this.isBuffering = false;
    this.pipVisible = true;
    this.disposeNodeOnly();
    this.bridge.clearLive();
    this.bridge.setItems([]);
  }
}
