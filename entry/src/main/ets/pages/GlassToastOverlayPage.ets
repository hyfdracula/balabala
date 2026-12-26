import { GlassToastPillView } from '../common/GlassToastHost';

/**
 * 顶层非聚焦、非触控 Toast 子窗承载页：
 * 由 GlassToastHost 在展示轻提示期间动态创建加载，退场后立刻销毁，保证位于全部 bindSheet 与 bindContentCover 之上。
 */
@Entry
@Component
struct GlassToastOverlayPage {
  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      GlassToastPillView({ inTopSubWindow: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.None)
  }
}
