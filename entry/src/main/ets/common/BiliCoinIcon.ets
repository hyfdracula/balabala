/**
 * B 站官方「币」字硬币矢量图标统一入口与组件：
 * - 单一事实源：未投币/未选中态展示线框「币」圆环（`ic_bili_coin_outline`），已投币/选中态展示官方实心「币」硬币（`ic_bili_coin_fill`），
 *   与同栏 `hand_thumbsup` / `star` / `clock` 的「线框 -> 实心」视觉语言完全一致；
 * - SVG 采用纯填充闭合路径 + 双缠绕方向（外圈 CW、内镂空 CCW），在 HarmonyOS `fillColor` 下可随浅/深色与 8 套主题强调色即时变色；
 * - 显式禁用拖拽（`draggable(false)`）与穿透点击（`HitTestMode.None`）并开启 `syncLoad(true)`，防止拦截长按投币手势或切换状态时闪白。
 */

export const BILI_COIN_ICON_FILL_RES_NAME: string = 'app.media.ic_bili_coin_fill';
export const BILI_COIN_ICON_OUTLINE_RES_NAME: string = 'app.media.ic_bili_coin_outline';

/** 纯逻辑解析当前硬币图标对应的资源名（供单测与状态决策复用） */
export function resolveBiliCoinIconResName(filled: boolean): string {
  return filled ? BILI_COIN_ICON_FILL_RES_NAME : BILI_COIN_ICON_OUTLINE_RES_NAME;
}

/** 规范化硬币图标渲染尺寸（vp），兜底防非法/过小尺寸导致不可见 */
export function normalizeBiliCoinIconSizeVp(sizeVp: number): number {
  if (!Number.isFinite(sizeVp) || sizeVp <= 0) {
    return 21;
  }
  return Math.max(12, Math.min(64, sizeVp));
}

/** 获取官方 B 站硬币 SVG 资源（实心 / 线框） */
export function resolveBiliCoinIconRes(filled: boolean): Resource {
  return filled ? $r('app.media.ic_bili_coin_fill') : $r('app.media.ic_bili_coin_outline');
}

@Component
export struct BiliCoinIcon {
  @Prop filled: boolean = false;
  @Prop iconSize: number = 21;
  @Prop tintColor: ResourceColor = '#18181B';

  build() {
    Image(resolveBiliCoinIconRes(this.filled))
      .width(normalizeBiliCoinIconSizeVp(this.iconSize))
      .height(normalizeBiliCoinIconSizeVp(this.iconSize))
      .objectFit(ImageFit.Contain)
      .fillColor(this.tintColor)
      .draggable(false)
      .syncLoad(true)
      .hitTestBehavior(HitTestMode.None)
  }
}
