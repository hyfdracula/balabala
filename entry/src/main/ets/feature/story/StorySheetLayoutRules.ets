/**
 * Story 竖屏连刷工具类半模态抽屉（更多操作 / 清晰度与全景 / 弹幕设置 / 字幕 / 空降助手）跨形态布局纯函数：
 * - 宽屏横屏（w >= 600 && w > h）：采用 SheetType.SIDE 右侧全高抽屉，原生 SheetScroll 单层滚动；
 * - 直板手机竖屏（含 105%+ 显示比例缩放）、阔折叠/分屏短视口、窄横屏、折叠屏展开竖屏与平板竖屏：
 *   统一采用 SheetType.BOTTOM + 明确受控数值高度，杜绝 SheetSize.FIT_CONTENT 满屏顶格或宽屏竖态漏回 FIT_CONTENT，
 *   并与单层 Column(.height('auto')) 内容协同交由 bindSheet 内置 SheetScroll 顺滑垂直滚动。
 */

export interface StoryToolSheetLayoutSpec {
  preferSide: boolean;
  useFitContent: boolean;
  heightVp: number;
  sideWidthVp: number;
  showDragBar: boolean;
}

export const STORY_TOOL_SHEET_DEFAULT_MAX_VP: number = 540;
export const STORY_TOOL_SHEET_DEFAULT_RATIO: number = 0.66;
export const STORY_MORE_SHEET_MAX_VP: number = 640;
export const STORY_MORE_SHEET_RATIO: number = 0.72;
export const STORY_QUALITY_SHEET_MAX_VP: number = 560;
export const STORY_QUALITY_SHEET_RATIO: number = 0.68;

export function resolveStoryToolSheetLayout(
  viewportW: number,
  viewportH: number,
  scrollablePanel: boolean,
  portraitMaxVp: number = STORY_TOOL_SHEET_DEFAULT_MAX_VP,
  portraitRatio: number = STORY_TOOL_SHEET_DEFAULT_RATIO,
  preferDragBar: boolean = false
): StoryToolSheetLayoutSpec {
  const w: number = Number.isFinite(viewportW) && viewportW > 100 ? Math.round(viewportW) : 390;
  const h: number = Number.isFinite(viewportH) && viewportH > 100 ? Math.round(viewportH) : 844;
  if (!scrollablePanel) {
    return {
      preferSide: false,
      useFitContent: true,
      heightVp: 0,
      sideWidthVp: 0,
      showDragBar: preferDragBar
    };
  }
  if (w >= 600 && w > h) {
    return {
      preferSide: true,
      useFitContent: false,
      heightVp: 0,
      sideWidthVp: Math.max(320, Math.min(400, Math.round(w * 0.52))),
      showDragBar: false
    };
  }
  const safeMaxVp: number = Number.isFinite(portraitMaxVp) && portraitMaxVp >= 260
    ? Math.round(portraitMaxVp)
    : STORY_TOOL_SHEET_DEFAULT_MAX_VP;
  const safeRatio: number = Number.isFinite(portraitRatio)
    ? Math.max(0.4, Math.min(0.88, portraitRatio))
    : STORY_TOOL_SHEET_DEFAULT_RATIO;
  const maxSafeH: number = Math.max(220, h - 24);
  const rawH: number = (h < 460 || (w < 600 && w > h))
    ? Math.max(220, Math.round(h * 0.86))
    : Math.max(260, Math.min(safeMaxVp, Math.round(h * safeRatio)));
  const clampedH: number = Math.min(maxSafeH, rawH);
  return {
    preferSide: false,
    useFitContent: false,
    heightVp: clampedH,
    sideWidthVp: 0,
    showDragBar: preferDragBar
  };
}
