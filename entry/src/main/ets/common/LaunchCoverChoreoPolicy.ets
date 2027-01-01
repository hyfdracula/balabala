/**
 * 冷启动「灵动封面汇聚」三段式一镜到底转场纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级单测）：
 * - Stage 1（品牌唤醒）：承接系统启动窗，居中展示当前生效桌面图标（支持 70 款应用内分层图标与系统主题图标）与柔和呼吸光晕；
 * - Stage 2（扇形跃出）：0ms 直读 HomeRcmdCache 本地已缓存的视频封面，按当前视口形态与单列/多列布局自适应张数，从小电视图标后错峰弹簧扇形弹出；
 * - Stage 3（磁吸落位）：中心图标原地缩小柔和消散、背景遮罩渐隐露出首页液态玻璃顶底栏与卡片骨架，各封面沿不交叉轨迹旋转回正（0°）并 1:1 严丝合缝落入首页真实封面槽位；
 * - 全量适配：单列大封面（large）、单列/双列长条（list）、手机双列/三列（grid2/grid3）、折叠屏与平板 3~5 列自适应网格、可选顶部沉浸轮播大横幅（hero）及圆角卡片式/官方接续式双皮肤。
 */
import {
  resolveFeedColumns,
  resolveHomeLargeMaxWidth,
  resolveListColumns,
  resolvePagePad
} from './Adaptive';
import { computeGridSlotWithDivider, GridSlotWithDivider } from './HomeRefreshPolicy';
import {
  isLaunchSplashDisabled
} from './LaunchSplashPolicy';
import {
  HOME_COVER_ASPECT_DEFAULT,
  resolveHomeCoverHeight,
  resolveHomeListCoverTopOffset,
  resolveHomeListCoverWidth
} from '../feature/home/HomeCoverAspectPolicy';
import {
  HomeFeedCardBoxLayout,
  PLAYER_INFO_BOX_STYLE_DEFAULT,
  resolveHomeFeedCardBoxLayout
} from '../feature/player/PlayerInfoBoxStylePolicy';
export {
  LAUNCH_SPLASH_COVER_CHOREO_DEFAULT,
  normalizeLaunchSplashCoverChoreo
} from './LaunchSplashPolicy';

export const MIN_LAUNCH_CHOREO_COVERS: number = 2;
export const MAX_LAUNCH_CHOREO_COVERS: number = 20;

export interface LaunchCoverChoreoGateInput {
  coverChoreoEnabled: boolean;
  iconMode: string;
  motionMode: string;
  reduceMotion: boolean;
  isPreview: boolean;
  shellTab: number;
  activeHomeTab: string;
  availableCoverCount: number;
}

export interface LaunchCoverTargetInput {
  winWidthVp: number;
  winHeightVp: number;
  topInsetVp: number;
  layoutMode: string;
  infoBoxStyle: string;
  coverAspectRatio: string;
  fontScale: number;
  hasSubBar: boolean;
  immersiveCoverOn: boolean;
  totalItemCount: number;
  dividerAfterCount: number;
  coverMarginOverrideVp?: number;
}

export type LaunchCoverSlotKind = 'hero' | 'grid';

export interface LaunchCoverTargetSlot {
  /** 对应 HomeFeedCanvas this.items 数组中的真实下标（含 hero 偏移） */
  itemIndex: number;
  slotKind: LaunchCoverSlotKind;
  col: number;
  row: number;
  cols: number;
  /** 封面在全屏窗口坐标系下的精确左上角与宽高（vp） */
  x: number;
  y: number;
  w: number;
  h: number;
  /** 落位态有效可见圆角（融合外层卡片裁切与内层封面圆角） */
  topRadius: number;
  bottomRadius: number;
}

export interface LaunchCoverFanPose {
  slotIndex: number;
  itemIndex: number;
  /** Stage 2 扇形展开态封面中心点全屏坐标（vp） */
  fanCx: number;
  fanCy: number;
  /** 相对于落位尺寸 slot.w / slot.h 的等比缩放系数（确保全程纯 GPU scale 零重排） */
  fanScale: number;
  /** Stage 2 微倾角（度），Stage 3 归零 */
  fanAngleDeg: number;
  /** 扇形弹出与磁吸归位的错峰序号（基于距图标的径向波纹层 0..5，保障满屏 15~20 张卡依然利落同步） */
  staggerOrder: number;
  /** Stage 2 悬浮态四边统一圆角（vp） */
  fanRadiusVp: number;
  /** 仅前排焦距层挂载高斯阴影，避免 15~20 张同时运动触发过多离屏填充 */
  showShadow: boolean;
  /** 悬浮态叠加层级（前排焦距高于外环卡片） */
  zOrder: number;
}

export interface LaunchCoverFanPlan {
  iconStartCx: number;
  iconStartCy: number;
  iconFanCx: number;
  iconFanCy: number;
  iconFanScale: number;
  iconExitScale: number;
  glowCenterY: number;
  glowDiameterVp: number;
  poses: LaunchCoverFanPose[];
}

export interface LaunchCoverChoreoTiming {
  /** Stage 1 品牌图标呼吸驻留时长（ms，随后触发扇形跃出） */
  stage1HoldMs: number;
  /** Stage 2 扇形跃出并悬浮展示时长（ms，链式计时自 phase=1 触发刻起算，杜绝冷启动首帧阻塞吃掉扇面展开！） */
  stage2HoldMs: number;
  /** Stage 2 单张封面错峰弹出间隔（ms） */
  fanStaggerMs: number;
  /** Stage 2 -> Stage 3 磁吸归位相对参考时刻（ms） */
  snapStartMs: number;
  /** Stage 3 磁吸飞行至底层显形交接的持续时长（ms，链式计时自 phase=2 触发刻起算） */
  snapSettleMs: number;
  /** Stage 3 单张封面磁吸飞行错峰间隔（ms） */
  snapStaggerMs: number;
  /** Stage 3 中心图标原地缩小消散时长（ms） */
  iconDissolveMs: number;
  /** Stage 3 背景遮罩渐隐时长（ms） */
  backdropFadeMs: number;
  /** Stage 4 底层真实卡片封面显形交接参考时刻（ms） */
  handoffRevealMs: number;
  /** 覆盖层整体完成卸载参考时刻（ms） */
  finishMs: number;
  /** 防卡死硬看门狗超时（ms） */
  hardTimeoutMs: number;
}

function clampNum(v: number, lo: number, hi: number): number {
  if (v < lo) {
    return lo;
  }
  if (v > hi) {
    return hi;
  }
  return v;
}

/** 判定当前冷启动或设置预览是否满足「灵动封面汇聚」执行条件（不满足时无缝回退极简图标开屏） */
export function shouldRunLaunchCoverChoreo(input: LaunchCoverChoreoGateInput): boolean {
  if (!input.coverChoreoEnabled) {
    return false;
  }
  if (isLaunchSplashDisabled(input.iconMode)) {
    return false;
  }
  if (input.reduceMotion || input.motionMode === 'off') {
    return false;
  }
  if (!input.isPreview) {
    if (input.shellTab !== 0) {
      return false;
    }
    if (input.activeHomeTab !== 'rcmd') {
      return false;
    }
  }
  return input.availableCoverCount >= MIN_LAUNCH_CHOREO_COVERS;
}

/** 计算与 HomeFeedCanvas('rcmd') 首屏静止态（scrollY=0）1:1 像素对齐的封面落点槽位序列 */
export function computeLaunchCoverTargetSlots(input: LaunchCoverTargetInput): LaunchCoverTargetSlot[] {
  const safeWinW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 160 ? input.winWidthVp : 390;
  const safeWinH: number = Number.isFinite(input.winHeightVp) && input.winHeightVp > 200 ? input.winHeightVp : 844;
  const safeTopInset: number = Number.isFinite(input.topInsetVp) && input.topInsetVp >= 0 ? input.topInsetVp : 38;
  const layout: string = (input.layoutMode === 'list' || input.layoutMode === 'large' || input.layoutMode === 'grid3')
    ? input.layoutMode
    : 'grid2';
  const boxStyle: string = input.infoBoxStyle !== '' ? input.infoBoxStyle : PLAYER_INFO_BOX_STYLE_DEFAULT;
  const aspect: string = input.coverAspectRatio !== '' ? input.coverAspectRatio : HOME_COVER_ASPECT_DEFAULT;
  const fsMul: number = Number.isFinite(input.fontScale) && input.fontScale > 1.0
    ? Math.min(1.75, input.fontScale)
    : 1.0;
  const totalCount: number = Number.isFinite(input.totalItemCount) && input.totalItemCount > 0
    ? Math.floor(input.totalItemCount)
    : 0;
  if (totalCount < MIN_LAUNCH_CHOREO_COVERS) {
    return [];
  }

  const basePad: number = resolvePagePad(safeWinW);
  const listCols: number = layout === 'list' ? resolveListColumns(safeWinW) : 1;
  const rawMarginOverride: number = input.coverMarginOverrideVp !== undefined && input.coverMarginOverrideVp !== null &&
    Number.isFinite(input.coverMarginOverrideVp) ? input.coverMarginOverrideVp : -1;
  const marginOverride: number = rawMarginOverride >= 0 ? Math.min(64, rawMarginOverride) : -1;
  const box: HomeFeedCardBoxLayout = resolveHomeFeedCardBoxLayout(
    boxStyle,
    layout,
    safeWinW,
    basePad,
    listCols,
    marginOverride
  );
  const feedW: number = Math.max(240, safeWinW - box.outerPadH * 2);

  // 与 FloatingBarSpec.contentTopPad(topInset, doubleRow) + Column({ space: 10 }) 严格一致
  const contentTopPad: number = safeTopInset + (input.hasSubBar ? 94 : 56);
  const firstBlockTopY: number = contentTopPad + 10;

  const heroCount: number = (input.immersiveCoverOn && totalCount >= 4)
    ? (totalCount >= 7 ? 5 : 3)
    : 0;
  const out: LaunchCoverTargetSlot[] = [];

  if (heroCount > 0) {
    const heroDisplayCount: number = (safeWinW >= 600 && heroCount >= 2) ? 2 : 1;
    const heroGap: number = heroDisplayCount === 2 ? 10 : 0;
    const heroW: number = (safeWinW - basePad * 2 - heroGap * (heroDisplayCount - 1)) / heroDisplayCount;
    for (let hIdx = 0; hIdx < heroDisplayCount && hIdx < totalCount; hIdx++) {
      out.push({
        itemIndex: hIdx,
        slotKind: 'hero',
        col: hIdx,
        row: 0,
        cols: heroDisplayCount,
        x: basePad + hIdx * (heroW + heroGap),
        y: firstBlockTopY,
        w: heroW,
        h: 210,
        topRadius: box.heroBannerRadius,
        bottomRadius: box.heroBannerRadius
      });
    }
  }

  const gridOriginY: number = firstBlockTopY + (heroCount > 0 ? 220 : 0);
  const gridTotal: number = Math.max(0, totalCount - heroCount);
  if (gridTotal === 0) {
    return out.length >= MIN_LAUNCH_CHOREO_COVERS ? out : [];
  }

  const dividerAfter: number = Number.isFinite(input.dividerAfterCount) && input.dividerAfterCount > 0
    ? Math.floor(input.dividerAfterCount)
    : 0;

  let cols: number = 2;
  if (layout === 'large') {
    cols = 1;
  } else if (layout === 'list') {
    cols = listCols;
  } else {
    cols = resolveFeedColumns(safeWinW, layout === 'grid3' ? 3 : 2);
  }

  // 覆盖首屏直至屏幕底沿（含底部导航栏下方微露的半行卡片），确保双列/三列/大屏全部首屏视频无遗漏
  let desiredGridRows: number = 7;
  if (layout === 'large') {
    desiredGridRows = heroCount > 0 ? 3 : 4;
  } else if (layout === 'list') {
    desiredGridRows = heroCount > 0 ? 6 : 8;
  } else {
    desiredGridRows = heroCount > 0 ? 6 : 7;
  }

  const rowOffset: number = heroCount > 0 ? 1 : 0;
  let acceptedRows: number = 0;

  for (let r = 0; r < desiredGridRows; r++) {
    const rowStartIdx: number = r * cols;
    if (rowStartIdx >= gridTotal) {
      break;
    }
    if (out.length + cols > MAX_LAUNCH_CHOREO_COVERS && out.length >= MIN_LAUNCH_CHOREO_COVERS) {
      break;
    }

    const rowSlots: LaunchCoverTargetSlot[] = [];
    let rowVisible: boolean = true;

    for (let c = 0; c < cols; c++) {
      const gIdx: number = rowStartIdx + c;
      if (gIdx >= gridTotal || out.length + rowSlots.length >= MAX_LAUNCH_CHOREO_COVERS) {
        break;
      }

      if (layout === 'list') {
        const cardW: number = cols > 1 ? (feedW - box.gapX * (cols - 1)) / cols : feedW;
        const coverH: number = resolveHomeCoverHeight(cardW, 'list', aspect);
        const baseInfoH: number = Math.round(92 * (1 + (fsMul - 1) * 0.82));
        const infoH: number = Math.max(coverH, baseInfoH);
        const cardH: number = infoH + 20;
        const slot: GridSlotWithDivider = computeGridSlotWithDivider(gIdx, cols, cardH, box.gapY, dividerAfter);
        const cardX: number = box.outerPadH + slot.col * (cardW + box.gapX);
        const cardY: number = gridOriginY + slot.y;
        const covX: number = cardX + box.listPadH;
        const covY: number = cardY + box.listPadV + resolveHomeListCoverTopOffset(infoH, coverH);
        const covW: number = resolveHomeListCoverWidth(cardW);
        if (covY >= safeWinH - 8 && (out.length > 0 || acceptedRows >= 2)) {
          rowVisible = false;
          break;
        }
        rowSlots.push({
          itemIndex: heroCount + gIdx,
          slotKind: 'grid',
          col: slot.col,
          row: r + rowOffset,
          cols: cols,
          x: covX,
          y: covY,
          w: covW,
          h: coverH,
          topRadius: box.coverTopRadius,
          bottomRadius: box.coverBottomRadius
        });
      } else if (layout === 'large') {
        const cap: number = resolveHomeLargeMaxWidth(safeWinW);
        const cardW: number = cap > 0 ? Math.min(feedW, cap) : feedW;
        const relX: number = Math.max(0, Math.round((feedW - cardW) / 2));
        const coverH: number = resolveHomeCoverHeight(cardW, 'large', aspect);
        const infoH: number = Math.round(84 * (1 + (fsMul - 1) * 0.85));
        const cardH: number = coverH + infoH;
        const slot: GridSlotWithDivider = computeGridSlotWithDivider(gIdx, 1, cardH, box.gapY, dividerAfter);
        const covX: number = box.outerPadH + relX;
        const covY: number = gridOriginY + slot.y;
        if (covY >= safeWinH - 8 && (out.length > 0 || acceptedRows >= 2)) {
          rowVisible = false;
          break;
        }
        const topR: number = box.showCardChrome ? Math.max(box.cardRadius, box.coverTopRadius) : box.coverTopRadius;
        rowSlots.push({
          itemIndex: heroCount + gIdx,
          slotKind: 'grid',
          col: 0,
          row: r + rowOffset,
          cols: 1,
          x: covX,
          y: covY,
          w: cardW,
          h: coverH,
          topRadius: topR,
          bottomRadius: box.coverBottomRadius
        });
      } else {
        const isGrid3: boolean = layout === 'grid3';
        const cardW: number = (feedW - box.gapX * (cols - 1)) / cols;
        const coverH: number = resolveHomeCoverHeight(cardW, isGrid3 ? 'grid3' : 'grid2', aspect);
        const baseInfoH: number = isGrid3 ? 62 : 78;
        const infoH: number = Math.round(baseInfoH * (1 + (fsMul - 1) * 0.94));
        const cardH: number = coverH + infoH;
        const slot: GridSlotWithDivider = computeGridSlotWithDivider(gIdx, cols, cardH, box.gapY, dividerAfter);
        const covX: number = box.outerPadH + slot.col * (cardW + box.gapX);
        const covY: number = gridOriginY + slot.y;
        if (covY >= safeWinH - 8 && (out.length > 0 || acceptedRows >= 1)) {
          rowVisible = false;
          break;
        }
        const topR: number = box.showCardChrome ? Math.max(box.cardRadius, box.coverTopRadius) : box.coverTopRadius;
        rowSlots.push({
          itemIndex: heroCount + gIdx,
          slotKind: 'grid',
          col: slot.col,
          row: r + rowOffset,
          cols: cols,
          x: covX,
          y: covY,
          w: cardW,
          h: coverH,
          topRadius: topR,
          bottomRadius: box.coverBottomRadius
        });
      }
    }

    if (!rowVisible || rowSlots.length === 0) {
      break;
    }
    // 多列模式下，若已至少收集到一整行且最后一行残缺不全，舍弃残缺尾行以保持对称美感
    if (cols >= 2 && rowSlots.length < cols && out.length >= MIN_LAUNCH_CHOREO_COVERS) {
      break;
    }
    for (let k = 0; k < rowSlots.length; k++) {
      out.push(rowSlots[k]);
    }
    acceptedRows += 1;
  }

  return out.length >= MIN_LAUNCH_CHOREO_COVERS ? out : [];
}

/** 当实际命中的本地缓存封面少于理想槽位数时，按多列整行优先裁剪目标槽位 */
export function trimLaunchCoverSlotsToReadyCount(
  slots: LaunchCoverTargetSlot[],
  readyCount: number,
  contentBottomVp?: number
): LaunchCoverTargetSlot[] {
  let cap: number = Math.min(slots.length, Math.max(0, Math.floor(readyCount)));
  // 全屏动画层没有列表的裁剪边界，仅交接能完整落入视口的封面，避免落位时穿过底栏再突然截断。
  if (contentBottomVp !== undefined && Number.isFinite(contentBottomVp)) {
    for (let i = 0; i < cap; i++) {
      if (slots[i].y + slots[i].h > contentBottomVp) {
        cap = i;
        break;
      }
    }
  }
  if (cap < MIN_LAUNCH_CHOREO_COVERS) {
    return [];
  }
  if (cap === slots.length) {
    return slots.slice();
  }
  let heroPrefix: number = 0;
  for (let i = 0; i < cap; i++) {
    if (slots[i].slotKind === 'hero') {
      heroPrefix += 1;
    } else {
      break;
    }
  }
  const rem: number = cap - heroPrefix;
  if (rem <= 0) {
    return slots.slice(0, cap);
  }
  const gridCols: number = slots[heroPrefix].cols;
  if (gridCols >= 2 && rem >= gridCols) {
    const cleanGridCount: number = Math.floor(rem / gridCols) * gridCols;
    if (heroPrefix + cleanGridCount >= MIN_LAUNCH_CHOREO_COVERS) {
      return slots.slice(0, heroPrefix + cleanGridCount);
    }
  }
  return slots.slice(0, cap);
}

interface FanNormalizedAnchor {
  nx: number; // -1..+1 左右相对偏移
  ny: number; // 0..1 扇冠上下层相对位置（0 最高，1 最靠近图标双肩）
  angleDeg: number;
}

function buildPortraitCrownAnchors(count: number, layoutMode: string): FanNormalizedAnchor[] {
  if (count <= 2) {
    return [
      { nx: -0.56, ny: 0.42, angleDeg: -7.5 },
      { nx: 0.56, ny: 0.42, angleDeg: 7.5 }
    ];
  }
  if (count === 3) {
    if (layoutMode === 'large' || layoutMode === 'list') {
      // 单列纵向流（大封面 / 长条）：自上而下错落 S 型扇面，归位时零交叉直落 0/1/2 行
      return [
        { nx: -0.18, ny: 0.04, angleDeg: -4.5 },
        { nx: 0.52, ny: 0.48, angleDeg: 7.5 },
        { nx: -0.48, ny: 0.92, angleDeg: -8.5 }
      ];
    }
    return [
      { nx: -0.74, ny: 0.56, angleDeg: -12.0 },
      { nx: 0.0, ny: 0.08, angleDeg: 0.0 },
      { nx: 0.74, ny: 0.56, angleDeg: 12.0 }
    ];
  }
  if (count === 4) {
    if (layoutMode === 'list') {
      return [
        { nx: -0.34, ny: 0.05, angleDeg: -5.5 },
        { nx: 0.46, ny: 0.34, angleDeg: 7.0 },
        { nx: -0.54, ny: 0.66, angleDeg: -10.0 },
        { nx: 0.38, ny: 0.95, angleDeg: 9.0 }
      ];
    }
    return [
      { nx: -0.46, ny: 0.14, angleDeg: -5.5 },
      { nx: 0.46, ny: 0.14, angleDeg: 5.5 },
      { nx: -0.82, ny: 0.82, angleDeg: -13.5 },
      { nx: 0.82, ny: 0.82, angleDeg: 13.5 }
    ];
  }
  if (count === 5) {
    return [
      { nx: 0.0, ny: 0.02, angleDeg: 0.0 },
      { nx: -0.66, ny: 0.42, angleDeg: -9.5 },
      { nx: 0.66, ny: 0.42, angleDeg: 9.5 },
      { nx: -0.86, ny: 0.92, angleDeg: -15.0 },
      { nx: 0.86, ny: 0.92, angleDeg: 15.0 }
    ];
  }
  if (count === 6) {
    // 严格复刻定稿预览图双层皇冠扇形，且三排均保留呼吸间隙（避免顶排两张右上角徽章互挡），与 3x2 / 2x3 拓扑单调对齐
    return [
      { nx: -0.58, ny: 0.04, angleDeg: -5.5 },
      { nx: 0.58, ny: 0.04, angleDeg: 5.5 },
      { nx: -0.80, ny: 0.48, angleDeg: -10.5 },
      { nx: 0.80, ny: 0.48, angleDeg: 10.5 },
      { nx: -0.92, ny: 0.96, angleDeg: -15.5 },
      { nx: 0.92, ny: 0.96, angleDeg: 15.5 }
    ];
  }
  if (count === 7) {
    return [
      { nx: 0.0, ny: 0.0, angleDeg: 0.0 },
      { nx: -0.56, ny: 0.22, angleDeg: -6.5 },
      { nx: 0.56, ny: 0.22, angleDeg: 6.5 },
      { nx: -0.82, ny: 0.58, angleDeg: -11.5 },
      { nx: 0.82, ny: 0.58, angleDeg: 11.5 },
      { nx: -0.92, ny: 0.96, angleDeg: -15.5 },
      { nx: 0.92, ny: 0.96, angleDeg: 15.5 }
    ];
  }
  // count === 8（如 4 列平板竖屏 / 大折叠 2×4）
  return [
    { nx: -0.86, ny: 0.22, angleDeg: -12.0 },
    { nx: -0.29, ny: 0.02, angleDeg: -4.0 },
    { nx: 0.29, ny: 0.02, angleDeg: 4.0 },
    { nx: 0.86, ny: 0.22, angleDeg: 12.0 },
    { nx: -0.94, ny: 0.88, angleDeg: -16.0 },
    { nx: -0.34, ny: 0.62, angleDeg: -5.5 },
    { nx: 0.34, ny: 0.62, angleDeg: 5.5 },
    { nx: 0.94, ny: 0.88, angleDeg: 16.0 }
  ];
}

function buildWidePanoramicAnchors(count: number): FanNormalizedAnchor[] {
  if (count <= 5) {
    const out: FanNormalizedAnchor[] = [];
    for (let i = 0; i < count; i++) {
      const t: number = count === 1 ? 0 : (i / (count - 1)) * 2 - 1; // -1..+1
      out.push({
        nx: t * 0.88,
        ny: (t * t) * 0.72,
        angleDeg: t * 14.0
      });
    }
    return out;
  }
  // 6..8 张宽屏双层全景弧面（上排 ceil(count/2)，下排 floor(count/2)）
  const topN: number = Math.ceil(count / 2);
  const botN: number = count - topN;
  const out: FanNormalizedAnchor[] = [];
  for (let i = 0; i < topN; i++) {
    const t: number = topN === 1 ? 0 : (i / (topN - 1)) * 2 - 1;
    out.push({
      nx: t * 0.84,
      ny: 0.04 + (t * t) * 0.26,
      angleDeg: t * 11.5
    });
  }
  for (let j = 0; j < botN; j++) {
    const t: number = botN === 1 ? 0 : (j / (botN - 1)) * 2 - 1;
    out.push({
      nx: t * 0.94,
      ny: 0.56 + (t * t) * 0.40,
      angleDeg: t * 15.5
    });
  }
  return out;
}

/** 按原始行组聚合槽位（保留 hero 与 grid 各自整行关系），确保上下双区轨道编排零飞行交叉 */
function groupSlotsByRow(slots: LaunchCoverTargetSlot[]): LaunchCoverTargetSlot[][] {
  const rows: LaunchCoverTargetSlot[][] = [];
  let lastRowKey: string = '';
  for (let i = 0; i < slots.length; i++) {
    const s: LaunchCoverTargetSlot = slots[i];
    const key: string = s.slotKind + '_' + String(s.row);
    if (rows.length === 0 || key !== lastRowKey) {
      rows.push([s]);
      lastRowKey = key;
    } else {
      rows[rows.length - 1].push(s);
    }
  }
  return rows;
}

/** 计算单行卡片在上下轨道弧面中的排布坐标（自动适配单列/2列/3列/4列/5列及卡片宽高比，保证不叠不越界） */
function layoutOrbitalBandRows(
  bandRows: LaunchCoverTargetSlot[][],
  isUpperBand: boolean,
  winWidthVp: number,
  winHeightVp: number,
  topInsetVp: number,
  bandTopY: number,
  bandBottomY: number,
  shortEdge: number,
  outPoses: Map<number, LaunchCoverFanPose>,
  slotIndexMap: Map<LaunchCoverTargetSlot, number>
): void {
  const rowCount: number = bandRows.length;
  if (rowCount === 0) {
    return;
  }
  const safeTop: number = topInsetVp;
  const safeBottom: number = winHeightVp - 18;
  const bandH: number = Math.max(48, bandBottomY - bandTopY);
  const centerX: number = winWidthVp * 0.5;
  const sidePad: number = winWidthVp >= 600 ? 22 : 14;
  const usableW: number = Math.max(120, winWidthVp - sidePad * 2);

  // 为每行预估不重叠的等比缩放上限（同时满足水平列距与纵向行距）
  const baseRowGap: number = rowCount >= 3 ? 12 : 18;
  const maxRowH: number = Math.max(36, (bandH - baseRowGap * Math.max(0, rowCount - 1)) / rowCount);

  const rowScales: number[] = [];
  const rowVisHeights: number[] = [];
  let totalStackH: number = 0;
  for (let r = 0; r < rowCount; r++) {
    const rSlots: LaunchCoverTargetSlot[] = bandRows[r];
    const m: number = rSlots.length;
    const minGapX: number = m >= 4 ? 10 : (m === 3 ? 12 : 16);
    const maxCardWByWidth: number = Math.max(42, (usableW - minGapX * Math.max(0, m - 1)) / m);
    const refW: number = Math.max(48, rSlots[0].w);
    const refH: number = Math.max(32, rSlots[0].h);
    const preferredCardW: number = m === 1
      ? clampNum(winWidthVp * 0.44, 120, 236)
      : (m === 2
        ? clampNum(winWidthVp * 0.36, 102, 196)
        : (m === 3
          ? clampNum(winWidthVp * 0.275, 86, 168)
          : clampNum(maxCardWByWidth * 0.90, 68, 152)));
    const targetW: number = Math.min(maxCardWByWidth * 0.94, preferredCardW);
    const scaleByW: number = targetW / refW;
    const scaleByH: number = (maxRowH * 0.96) / refH;
    // 越靠外环略微收小一点点营造景深呼吸感
    const depthIdx: number = isUpperBand ? (rowCount - 1 - r) : r;
    const depthMul: number = rowCount >= 3 ? (depthIdx === 0 ? 1.0 : (depthIdx === 1 ? 0.95 : 0.90)) : 1.0;
    const sc: number = Number(clampNum(Math.min(scaleByW, scaleByH) * depthMul, 0.28, 1.02).toFixed(4));
    rowScales.push(sc);
    const vh: number = refH * sc;
    rowVisHeights.push(vh);
    totalStackH += vh;
  }

  // 在上下轨道内按实际高度均匀分布行间距，并向中心图标留出柔和弧度
  const gapY: number = rowCount > 1
    ? clampNum((bandH - totalStackH) / (rowCount + 0.6), 8, 28)
    : 0;
  const occupiedH: number = totalStackH + gapY * Math.max(0, rowCount - 1);
  // 上轨略靠下贴近图标上方形成皇冠，下轨略靠上贴近图标下方形成对称翼环
  const startY: number = isUpperBand
    ? clampNum(bandBottomY - occupiedH - gapY * 0.25, bandTopY, bandBottomY - occupiedH)
    : clampNum(bandTopY + gapY * 0.25, bandTopY, Math.max(bandTopY, bandBottomY - occupiedH));

  let cursorY: number = startY;
  for (let r = 0; r < rowCount; r++) {
    const rSlots: LaunchCoverTargetSlot[] = bandRows[r];
    const m: number = rSlots.length;
    const sc: number = rowScales[r];
    const vh: number = rowVisHeights[r];
    const baseCy: number = cursorY + vh * 0.5;
    // 距中心图标的行波纹序：最贴近图标的行先弹出/先回收（0, 1, 2...）
    const radialStep: number = isUpperBand ? (rowCount - 1 - r) : r;

    // 水平按列对称展开（带轻微边缘内收避免贴死屏幕边缘）
    const vw: number = rSlots[0].w * sc;
    const halfSafeX: number = Math.max(12, vw * 0.52 + 8);
    const availSpanHalf: number = Math.max(0, winWidthVp * 0.5 - halfSafeX);
    // 靠近外环的行略微收拢一点营造真实环形包裹轮廓
    const arcPinch: number = rowCount >= 3 ? (radialStep === rowCount - 1 ? 0.88 : (radialStep === 0 ? 0.98 : 0.94)) : (radialStep === 1 ? 0.90 : 0.96);
    const rowHalfSpan: number = Math.min(availSpanHalf, availSpanHalf * arcPinch);

    for (let c = 0; c < m; c++) {
      const slot: LaunchCoverTargetSlot = rSlots[c];
      const slotIndex: number = slotIndexMap.get(slot) ?? 0;
      const t: number = m === 1 ? 0 : (c / (m - 1)) * 2 - 1; // -1..+1
      const rawCx: number = m === 1
        ? centerX + ((r % 2 === 0 ? -1 : 1) * Math.min(28, winWidthVp * 0.08))
        : (centerX + t * rowHalfSpan);
      // 柔和弧形偏移：上轨外侧微下弯拥抱图标，下轨外侧微上翘拥抱图标
      const archLift: number = m > 1
        ? (t * t) * Math.min(12, vh * 0.22) * (isUpperBand ? 1 : -1)
        : 0;
      const rawCy: number = baseCy + archLift;
      const cardScale: number = Number(clampNum(
        sc * (slot.slotKind === 'hero' ? 1.0 : 1.0),
        0.28,
        1.02
      ).toFixed(4));
      const visW: number = slot.w * cardScale;
      const visH: number = slot.h * cardScale;
      const edgePadX: number = Math.max(10, Math.round(visW * 0.53));
      const edgePadY: number = Math.max(10, Math.round(visH * 0.54));

      const safeCx: number = Math.round(clampNum(rawCx, edgePadX, Math.max(edgePadX, winWidthVp - edgePadX)));
      const safeCy: number = Math.round(clampNum(
        rawCy,
        safeTop + edgePadY,
        Math.max(safeTop + edgePadY, safeBottom - edgePadY)
      ));
      const maxTilt: number = rowCount >= 3 ? 9.5 : 11.5;
      const angleDeg: number = m === 1
        ? ((r % 2 === 0 ? -1 : 1) * 4.5)
        : Number((t * maxTilt * (isUpperBand ? 1 : -0.85)).toFixed(1));
      const isFocalRow: boolean = radialStep === 0 || (isUpperBand && rowCount <= 2);

      outPoses.set(slotIndex, {
        slotIndex: slotIndex,
        itemIndex: slot.itemIndex,
        fanCx: safeCx,
        fanCy: safeCy,
        fanScale: cardScale,
        fanAngleDeg: angleDeg,
        staggerOrder: Math.min(4, radialStep),
        fanRadiusVp: shortEdge <= 350 ? 8 : (rowCount >= 3 ? 9 : 11),
        showShadow: isFocalRow,
        zOrder: isFocalRow ? (12 + (m - Math.abs(c - (m - 1) * 0.5))) : (4 + Math.max(0, 4 - radialStep))
      });
    }
    cursorY += vh + gapY;
  }
}

/** 计算 Stage 2 扇形跃出星座几何与中心图标呼吸位置：
 * - <= 6 张（大封面 / 紧凑单列 / 少行数）：保留经典「双层皇冠扇面」悬浮于微下沉品牌图标上方；
 * - >= 7 张（双列 4 行 8 张 / 三列 5~6 行 15~18 张 / 平板 4~5 列 12~20 张）：自动切换为围绕居中品牌图标的「上下对称环形星座」，
 *   100% 覆盖首屏全部可见视频且零重叠、零飞行轨迹交叉！
 */
export function computeLaunchCoverFanPlan(
  slots: LaunchCoverTargetSlot[],
  winWidthVp: number,
  winHeightVp: number,
  topInsetVp: number,
  iconSizeVp: number,
  layoutMode: string
): LaunchCoverFanPlan {
  const safeW: number = Number.isFinite(winWidthVp) && winWidthVp > 160 ? winWidthVp : 390;
  const safeH: number = Number.isFinite(winHeightVp) && winHeightVp > 200 ? winHeightVp : 844;
  const safeTop: number = Number.isFinite(topInsetVp) && topInsetVp >= 0 ? topInsetVp : 36;
  const safeIcon: number = Number.isFinite(iconSizeVp) && iconSizeVp > 40 ? iconSizeVp : 96;

  const iconStartCx: number = safeW / 2;
  const iconStartCy: number = safeH / 2;
  const isLandscapeOrWide: boolean = safeW > safeH * 1.06;
  const shortEdge: number = Math.min(safeW, safeH);
  const count: number = slots.length;

  if (count === 0) {
    return {
      iconStartCx: iconStartCx,
      iconStartCy: iconStartCy,
      iconFanCx: iconStartCx,
      iconFanCy: iconStartCy,
      iconFanScale: 1.0,
      iconExitScale: 0.42,
      glowCenterY: iconStartCy,
      glowDiameterVp: Math.round(shortEdge * 0.85),
      poses: []
    };
  }

  // 满屏多行模式（>= 7 张）：中心图标稳坐正中，上下轨道对称环抱覆盖 100% 首屏视频
  if (count >= 7) {
    const iconFanScale: number = 0.88;
    const iconHalfH: number = safeIcon * iconFanScale * 0.5;
    const iconCenterClear: number = iconHalfH + (isLandscapeOrWide ? 18 : 26);

    const rows: LaunchCoverTargetSlot[][] = groupSlotsByRow(slots);
    const totalRows: number = rows.length;
    const upperRowCount: number = Math.max(1, Math.floor(totalRows / 2));
    const upperRows: LaunchCoverTargetSlot[][] = rows.slice(0, upperRowCount);
    const lowerRows: LaunchCoverTargetSlot[][] = rows.slice(upperRowCount);

    // 根据上下行数比例微调中心图标纵坐标，让 5 行（上 2 下 3）等奇数行排布也保持完美视觉留白
    const rowBalance: number = lowerRows.length - upperRows.length;
    const shiftUpVp: number = rowBalance > 0
      ? Math.round(clampNum((safeH - safeTop) * 0.045, 16, 42))
      : 0;
    const iconFanCy: number = Math.round(clampNum(
      iconStartCy - shiftUpVp,
      safeTop + safeIcon * 1.6,
      safeH - safeIcon * 1.6
    ));

    const slotIndexMap: Map<LaunchCoverTargetSlot, number> = new Map<LaunchCoverTargetSlot, number>();
    for (let i = 0; i < count; i++) {
      slotIndexMap.set(slots[i], i);
    }

    const poseMap: Map<number, LaunchCoverFanPose> = new Map<number, LaunchCoverFanPose>();
    const upperTopY: number = safeTop + (isLandscapeOrWide ? 16 : 24);
    const upperBottomY: number = Math.max(upperTopY + 56, iconFanCy - iconCenterClear);
    const lowerTopY: number = Math.min(safeH - 72, iconFanCy + iconCenterClear);
    const lowerBottomY: number = Math.max(lowerTopY + 56, safeH - (isLandscapeOrWide ? 18 : 30));

    layoutOrbitalBandRows(
      upperRows, true, safeW, safeH, safeTop,
      upperTopY, upperBottomY, shortEdge, poseMap, slotIndexMap
    );
    layoutOrbitalBandRows(
      lowerRows, false, safeW, safeH, safeTop,
      lowerTopY, lowerBottomY, shortEdge, poseMap, slotIndexMap
    );

    const poses: LaunchCoverFanPose[] = [];
    for (let i = 0; i < count; i++) {
      const p: LaunchCoverFanPose | undefined = poseMap.get(i);
      if (p !== undefined) {
        poses.push(p);
      }
    }

    return {
      iconStartCx: iconStartCx,
      iconStartCy: iconStartCy,
      iconFanCx: iconStartCx,
      iconFanCy: iconFanCy,
      iconFanScale: iconFanScale,
      iconExitScale: 0.42,
      glowCenterY: iconFanCy,
      glowDiameterVp: Math.round(clampNum(shortEdge * 0.98, 280, 560)),
      poses: poses
    };
  }

  // <= 6 张（大封面 / 紧凑单列 / 少行数）：保留已验证的双层皇冠扇面悬浮于品牌图标上方
  const shiftDownVp: number = isLandscapeOrWide
    ? Math.round(clampNum(safeH * 0.14, 34, 78))
    : Math.round(clampNum(safeH * 0.092, 42, 86));
  const iconFanCx: number = iconStartCx;
  const iconFanCy: number = clampNum(
    iconStartCy + shiftDownVp,
    safeTop + safeIcon,
    safeH - safeIcon * 0.85 - 24
  );

  const anchors: FanNormalizedAnchor[] = (isLandscapeOrWide || slots[0].cols >= 4)
    ? buildWidePanoramicAnchors(count)
    : buildPortraitCrownAnchors(count, layoutMode);

  let desiredCardW: number = clampNum(safeW * 0.30, 102, 210);
  if (layoutMode === 'large' && count <= 3) {
    desiredCardW = clampNum(safeW * 0.48, 148, 256);
  } else if (isLandscapeOrWide) {
    desiredCardW = clampNum(safeW / Math.max(4.4, count * 0.82), 110, 216);
  } else if (shortEdge <= 350) {
    desiredCardW = clampNum(safeW * 0.28, 86, 118);
  }

  const stageTopY: number = safeTop + (isLandscapeOrWide ? 28 : Math.max(42, Math.round(safeH * 0.14)));
  const stageBottomY: number = Math.max(
    stageTopY + 56,
    iconFanCy - safeIcon * (isLandscapeOrWide ? 0.62 : 0.78)
  );
  const maxSpanX: number = Math.max(72, safeW * 0.5 - desiredCardW * 0.56 - 14);

  const poses: LaunchCoverFanPose[] = [];
  for (let i = 0; i < count; i++) {
    const slot: LaunchCoverTargetSlot = slots[i];
    const anc: FanNormalizedAnchor = anchors[i < anchors.length ? i : (anchors.length - 1)];

    const cardTargetW: number = (slot.slotKind === 'hero' && count >= 4)
      ? Math.min(safeW * 0.46, desiredCardW * 1.18)
      : desiredCardW;
    const rawScale: number = cardTargetW / Math.max(48, slot.w);
    const fanScale: number = Number(clampNum(rawScale, 0.30, 1.08).toFixed(4));

    const visW: number = slot.w * fanScale;
    const visH: number = slot.h * fanScale;
    const edgePadX: number = Math.max(12, Math.round(visW * 0.54));
    const edgePadY: number = Math.max(12, Math.round(visH * 0.56));

    const rawCx: number = iconStartCx + anc.nx * maxSpanX;
    const rawCy: number = stageTopY + anc.ny * Math.max(24, stageBottomY - stageTopY);

    const safeCx: number = Math.round(clampNum(rawCx, edgePadX, Math.max(edgePadX, safeW - edgePadX)));
    const safeCy: number = Math.round(clampNum(
      rawCy,
      safeTop + edgePadY,
      Math.max(safeTop + edgePadY, safeH - edgePadY - 16)
    ));

    poses.push({
      slotIndex: i,
      itemIndex: slot.itemIndex,
      fanCx: safeCx,
      fanCy: safeCy,
      fanScale: fanScale,
      fanAngleDeg: anc.angleDeg,
      staggerOrder: Math.min(5, i),
      fanRadiusVp: shortEdge <= 350 ? 9 : 11,
      showShadow: true,
      zOrder: 10 + i
    });
  }

  const midFanY: number = poses.length > 0
    ? Math.round((poses[0].fanCy + iconFanCy) * 0.5)
    : iconStartCy;

  return {
    iconStartCx: iconStartCx,
    iconStartCy: iconStartCy,
    iconFanCx: iconFanCx,
    iconFanCy: iconFanCy,
    iconFanScale: 0.90,
    iconExitScale: 0.42,
    glowCenterY: midFanY,
    glowDiameterVp: Math.round(clampNum(shortEdge * 0.96, 260, 560)),
    poses: poses
  };
}

/** 计算三段式开屏转场时序（响应全局动画速度 fast / balanced / elegant 与预览态） */
export function computeLaunchCoverChoreoTiming(
  animationSpeed: string,
  isPreview: boolean = false
): LaunchCoverChoreoTiming {
  let mul: number = 1.0;
  if (animationSpeed === 'fast') {
    mul = 0.78;
  } else if (animationSpeed === 'elegant') {
    mul = 1.20;
  }
  const previewBoost: number = isPreview ? 1.08 : 1.0;
  const k: number = mul * previewBoost;

  const stage1HoldMs: number = Math.round(140 * k);
  const fanStaggerMs: number = Math.max(16, Math.round(28 * mul));
  const stage2HoldMs: number = Math.round(460 * k);
  const snapStartMs: number = stage1HoldMs + stage2HoldMs;
  const snapStaggerMs: number = Math.max(10, Math.round(16 * mul));
  // 留足 380ms 归位曲线 + 最大波纹延迟（4 * 16ms）+ 46ms 收敛余量，杜绝外环卡片未落完就显形底图产生微重影
  const snapSettleMs: number = Math.round(490 * k);
  const iconDissolveMs: number = Math.round(260 * mul);
  const backdropFadeMs: number = Math.round(330 * mul);
  const handoffRevealMs: number = snapStartMs + snapSettleMs;
  const finishMs: number = handoffRevealMs + Math.round(64 * mul);

  return {
    stage1HoldMs: stage1HoldMs,
    stage2HoldMs: stage2HoldMs,
    fanStaggerMs: fanStaggerMs,
    snapStartMs: snapStartMs,
    snapSettleMs: snapSettleMs,
    snapStaggerMs: snapStaggerMs,
    iconDissolveMs: iconDissolveMs,
    backdropFadeMs: backdropFadeMs,
    handoffRevealMs: handoffRevealMs,
    finishMs: finishMs,
    hardTimeoutMs: finishMs + 2200
  };
}
