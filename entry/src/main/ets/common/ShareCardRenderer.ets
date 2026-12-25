import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { QrMatrix, encodeQrMatrix } from './QrCodeMatrix';
import {
  SHARE_POSTER_BADGE_MAX_TEXT_W,
  SHARE_POSTER_COVER_HEIGHT,
  SHARE_POSTER_DURATION_MAX_TEXT_W,
  SHARE_POSTER_HEIGHT,
  SHARE_POSTER_WIDTH,
  ShareCardCopyModel,
  ShareCropRect,
  SharePosterLayout,
  SharePosterRect,
  ShareSquareThumbPlan,
  computeCenterCropRect,
  computeSharePosterLayout,
  computeSquareThumbnailPlan,
  wrapCardTitleLines
} from './ShareCardRules';

const CARD_WIDTH: number = SHARE_POSTER_WIDTH;
const CARD_HEIGHT: number = SHARE_POSTER_HEIGHT;
const COVER_HEIGHT: number = SHARE_POSTER_COVER_HEIGHT;
const QR_GEN_SIZE: number = 240;

function traceRoundRect(
  ctx: OffscreenCanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
): void {
  const radius: number = Math.max(0, Math.min(r, w * 0.5, h * 0.5));
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.arcTo(x + w, y, x + w, y + h, radius);
  ctx.arcTo(x + w, y + h, x, y + h, radius);
  ctx.arcTo(x, y + h, x, y, radius);
  ctx.arcTo(x, y, x + w, y, radius);
  ctx.closePath();
}

function measureTextWidthSafe(ctx: OffscreenCanvasRenderingContext2D, text: string): number {
  try {
    const w: number = ctx.measureText(text).width;
    if (Number.isFinite(w) && w >= 0) {
      return w;
    }
  } catch (_e) {
  }
  return text.length * 16;
}

function wrapTextByMeasure(
  ctx: OffscreenCanvasRenderingContext2D,
  rawText: string,
  maxWidth: number,
  maxLines: number
): string[] {
  const clean: string = rawText.replace(/[\r\n\t]+/g, ' ').trim();
  if (clean === '') {
    return [];
  }
  const lines: string[] = [];
  let cur: string = '';
  for (let i = 0; i < clean.length; i++) {
    const ch: string = clean.charAt(i);
    const next: string = cur + ch;
    if (cur !== '' && measureTextWidthSafe(ctx, next) > maxWidth) {
      if (lines.length + 1 >= maxLines) {
        let trimmed: string = cur;
        while (trimmed.length > 0 && measureTextWidthSafe(ctx, trimmed.trimEnd() + '...') > maxWidth) {
          trimmed = trimmed.substring(0, trimmed.length - 1);
        }
        lines.push(trimmed.trimEnd() + '...');
        return lines;
      }
      lines.push(cur.trimEnd());
      cur = ch === ' ' ? '' : ch;
    } else {
      cur = next;
    }
  }
  if (cur !== '') {
    lines.push(cur.trimEnd());
  }
  if (lines.length === 0) {
    return wrapCardTitleLines(clean, 28, maxLines);
  }
  return lines;
}

function truncateSingleLine(
  ctx: OffscreenCanvasRenderingContext2D,
  rawText: string,
  maxWidth: number
): string {
  const clean: string = rawText.replace(/[\r\n\t]+/g, ' ').trim();
  if (clean === '') {
    return '';
  }
  if (measureTextWidthSafe(ctx, clean) <= maxWidth) {
    return clean;
  }
  let cut: string = clean;
  while (cut.length > 1 && measureTextWidthSafe(ctx, cut.trimEnd() + '...') > maxWidth) {
    cut = cut.substring(0, cut.length - 1);
  }
  return cut.trimEnd() + '...';
}

function drawQrMatrixVector(
  ctx: OffscreenCanvasRenderingContext2D,
  matrix: QrMatrix,
  boxX: number,
  boxY: number,
  boxSize: number
): void {
  // 留足至少 4 模块或 12px 静区，使用整数像素步长避免抗锯齿发虚，保证微信/QQ 长按秒识别
  const minQuiet: number = 12;
  const avail: number = Math.max(matrix.size, boxSize - minQuiet * 2);
  const cell: number = Math.max(1, Math.floor(avail / matrix.size));
  const drawnSize: number = cell * matrix.size;
  const startX: number = Math.floor(boxX + (boxSize - drawnSize) * 0.5);
  const startY: number = Math.floor(boxY + (boxSize - drawnSize) * 0.5);

  ctx.fillStyle = '#18191C';
  for (let r = 0; r < matrix.size; r++) {
    const rowOff: number = r * matrix.size;
    for (let c = 0; c < matrix.size; c++) {
      if (matrix.modules[rowOff + c] === 1) {
        ctx.fillRect(startX + c * cell, startY + r * cell, cell, cell);
      }
    }
  }
}

async function generateScanKitQrFallback(url: string): Promise<image.PixelMap | null> {
  const clean: string = url.trim();
  if (clean === '') {
    return null;
  }
  try {
    const opts: generateBarcode.CreateOptions = {
      scanType: scanCore.ScanType.QR_CODE,
      width: QR_GEN_SIZE,
      height: QR_GEN_SIZE,
      margin: 1,
      backgroundColor: 0xffffff,
      pixelMapColor: 0x18191c,
      level: generateBarcode.ErrorCorrectionLevel.LEVEL_M
    };
    return await generateBarcode.createBarcode(clean, opts);
  } catch (_e) {
    return null;
  }
}

/**
 * 离屏绘制高清视频封面分享卡片（760x740 近 1:1 比例 JPEG，洁净 16:9 封面 + 标题 + UP主 + 品牌/编号标签 + 矢量二维码）：
 * - 近 1:1 比例与 38px 两侧安全边距确保在 ShareKit DETAIL 预览及微信/QQ 聊天气泡内均无左右裁切；
 * - 品牌/分区标签（哔哩哔哩 / 番剧 / 直播）统一置于底部白色信息栏左下方，严禁覆盖视频封面画面及封面内嵌标题；
 * - 优先使用纯 ArkTS ISO-18004 QrCodeMatrix 整数像素矢量绘码（全机型与模拟器均 100% 锐利可识别），超长链接回退 ScanKit。
 */
export class ShareCardRenderer {
  static async renderVideoCardJpeg(
    copy: ShareCardCopyModel,
    coverPixelMap: image.PixelMap | null
  ): Promise<ArrayBuffer | undefined> {
    let fallbackQrPm: image.PixelMap | null = null;
    let outPm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const qrMatrix: QrMatrix | null = encodeQrMatrix(copy.cleanUrl);
      if (qrMatrix === null) {
        fallbackQrPm = await generateScanKitQrFallback(copy.cleanUrl);
      }
      const hasRealQr: boolean = qrMatrix !== null || fallbackQrPm !== null;

      const canvas: OffscreenCanvas = new OffscreenCanvas(CARD_WIDTH, CARD_HEIGHT, LengthMetricsUnit.PX);
      const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));

      // 预先测量文本并由纯几何规则统一计算全部元素坐标，保证封面零遮挡且底栏胶囊无碰撞
      const probeLayout: SharePosterLayout = computeSharePosterLayout({
        titleLineCount: 2,
        badgeTextWidth: 0,
        hasBadge: false,
        metaCodeTextWidth: 0,
        hasMetaCode: false,
        durationTextWidth: 0,
        hasDuration: false,
        hasRealQr: hasRealQr
      });

      ctx.font = 'bold 30px sans-serif';
      const titleLines: string[] = wrapTextByMeasure(ctx, copy.cleanTitle, probeLayout.leftMaxW, 2);

      ctx.font = '600 20px sans-serif';
      const rawDuration: string = copy.durationBadge.trim();
      const durationText: string = rawDuration !== ''
        ? truncateSingleLine(ctx, rawDuration, SHARE_POSTER_DURATION_MAX_TEXT_W)
        : '';
      const durationTextW: number = durationText !== '' ? measureTextWidthSafe(ctx, durationText) : 0;

      ctx.font = 'bold 19px sans-serif';
      const rawBadge: string = copy.badgeLabel.trim();
      const badgeText: string = rawBadge !== ''
        ? truncateSingleLine(ctx, rawBadge, SHARE_POSTER_BADGE_MAX_TEXT_W)
        : '';
      const badgeTextW: number = badgeText !== '' ? measureTextWidthSafe(ctx, badgeText) : 0;

      const badgeBoundLayout: SharePosterLayout = computeSharePosterLayout({
        titleLineCount: titleLines.length,
        badgeTextWidth: badgeTextW,
        hasBadge: badgeText !== '',
        metaCodeTextWidth: 0,
        hasMetaCode: true,
        durationTextWidth: durationTextW,
        hasDuration: durationText !== '',
        hasRealQr: hasRealQr
      });

      ctx.font = '500 19px sans-serif';
      const rawCode: string = copy.metaCode.trim();
      const codeText: string = (rawCode !== '' && badgeBoundLayout.metaCodeMaxTextW >= 32)
        ? truncateSingleLine(ctx, rawCode, badgeBoundLayout.metaCodeMaxTextW)
        : '';
      const codeTextW: number = codeText !== '' ? measureTextWidthSafe(ctx, codeText) : 0;

      const layout: SharePosterLayout = computeSharePosterLayout({
        titleLineCount: titleLines.length,
        badgeTextWidth: badgeTextW,
        hasBadge: badgeText !== '',
        metaCodeTextWidth: codeTextW,
        hasMetaCode: codeText !== '',
        durationTextWidth: durationTextW,
        hasDuration: durationText !== '',
        hasRealQr: hasRealQr
      });

      // 1. 卡片底色
      ctx.fillStyle = '#FFFFFF';
      ctx.fillRect(0, 0, layout.cardWidth, layout.cardHeight);

      // 2. 顶部 16:9 封面区域（居中裁切铺满，防拉伸变形，不叠放左上角品牌字样以免遮挡封面标题）
      if (coverPixelMap !== null) {
        try {
          const info: image.ImageInfo = await coverPixelMap.getImageInfo();
          const srcW: number = info.size.width;
          const srcH: number = info.size.height;
          const crop: ShareCropRect = computeCenterCropRect(
            srcW,
            srcH,
            layout.coverRect.w,
            layout.coverRect.h
          );
          ctx.drawImage(
            coverPixelMap,
            crop.sx,
            crop.sy,
            crop.sw,
            crop.sh,
            layout.coverRect.x,
            layout.coverRect.y,
            layout.coverRect.w,
            layout.coverRect.h
          );
        } catch (_drawErr) {
          ShareCardRenderer.drawCoverFallback(ctx);
        }
      } else {
        ShareCardRenderer.drawCoverFallback(ctx);
      }

      // 3. 仅在展示时长角标时铺设轻量底部暗色渐变护底，保证右下角时长可读且不压暗主体画面
      if (layout.scrimRect !== null) {
        const sr: SharePosterRect = layout.scrimRect;
        const scrim: CanvasGradient = ctx.createLinearGradient(0, sr.y, 0, sr.y + sr.h);
        scrim.addColorStop(0, 'rgba(0, 0, 0, 0)');
        scrim.addColorStop(1, 'rgba(0, 0, 0, 0.30)');
        ctx.fillStyle = scrim;
        ctx.fillRect(sr.x, sr.y, sr.w, sr.h);
      }

      // 4. 右下角时长胶囊
      if (layout.durationRect !== null && durationText !== '') {
        const dr: SharePosterRect = layout.durationRect;
        ctx.font = '600 20px sans-serif';
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        traceRoundRect(ctx, dr.x, dr.y, dr.w, dr.h, 10);
        ctx.fillStyle = 'rgba(0, 0, 0, 0.68)';
        ctx.fill();
        ctx.fillStyle = '#FFFFFF';
        ctx.fillText(durationText, dr.x + 12, dr.y + dr.h * 0.5 + 1);
      }

      // 5. 封面与信息区分隔细线
      ctx.fillStyle = '#ECEEF1';
      ctx.fillRect(0, layout.dividerY, layout.cardWidth, 1);

      // 6. 左下信息列（保留 38px 安全边距，兼容系统预览与社交端圆角裁切）
      ctx.font = 'bold 30px sans-serif';
      ctx.fillStyle = '#18191C';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'top';
      for (let i = 0; i < titleLines.length; i++) {
        ctx.fillText(titleLines[i], layout.leftX, layout.titleTop + i * layout.titleLineStep);
      }

      ctx.font = 'normal 22px sans-serif';
      ctx.fillStyle = '#61666D';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'top';
      const ownerStr: string = truncateSingleLine(ctx, copy.ownerLine, layout.leftMaxW);
      ctx.fillText(ownerStr, layout.leftX, layout.ownerY);

      // 7. 底部标签栏：左侧品牌/分区胶囊（哔哩哔哩 / 番剧 / 直播）+ 元信息胶囊（BV号 / ep号 / 房间号）
      if (layout.badgeRect !== null && badgeText !== '') {
        const br: SharePosterRect = layout.badgeRect;
        ctx.font = 'bold 19px sans-serif';
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        traceRoundRect(ctx, br.x + 0.5, br.y + 0.5, br.w - 1, br.h - 1, 10);
        ctx.fillStyle = '#FFF0F4';
        ctx.fill();
        ctx.strokeStyle = '#FFD1DF';
        ctx.lineWidth = 1;
        ctx.stroke();
        ctx.fillStyle = '#E04876';
        ctx.fillText(badgeText, br.x + 12, br.y + br.h * 0.5 + 1);
      }

      if (layout.metaCodeRect !== null && codeText !== '') {
        const mr: SharePosterRect = layout.metaCodeRect;
        ctx.font = '500 19px sans-serif';
        ctx.textAlign = 'left';
        ctx.textBaseline = 'middle';
        traceRoundRect(ctx, mr.x, mr.y, mr.w, mr.h, 10);
        ctx.fillStyle = '#F2F3F5';
        ctx.fill();
        ctx.fillStyle = '#4E5969';
        ctx.fillText(codeText, mr.x + 12, mr.y + mr.h * 0.5 + 1);
      }

      // 8. 右下二维码区域（192x192 白色圆角边框 + 矢量锐利二维码 + 与左底栏对齐的扫码提示）
      const qrBox: SharePosterRect = layout.qrBoxRect;
      traceRoundRect(ctx, qrBox.x, qrBox.y, qrBox.w, qrBox.h, 16);
      ctx.fillStyle = '#FFFFFF';
      ctx.fill();
      ctx.strokeStyle = '#E5E7EB';
      ctx.lineWidth = 2;
      ctx.stroke();

      if (qrMatrix !== null) {
        drawQrMatrixVector(ctx, qrMatrix, qrBox.x, qrBox.y, qrBox.w);
      } else if (fallbackQrPm !== null) {
        const pad: number = 12;
        const qrDraw: number = qrBox.w - pad * 2;
        ctx.drawImage(fallbackQrPm, qrBox.x + pad, qrBox.y + pad, qrDraw, qrDraw);
      } else {
        ctx.font = 'bold 20px sans-serif';
        ctx.fillStyle = '#61666D';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('BalaBala', qrBox.x + qrBox.w * 0.5, qrBox.y + qrBox.h * 0.5 - 12);
        ctx.font = 'normal 17px sans-serif';
        ctx.fillStyle = '#9499A0';
        ctx.fillText(
          truncateSingleLine(ctx, copy.metaCode, qrBox.w - 20),
          qrBox.x + qrBox.w * 0.5,
          qrBox.y + qrBox.h * 0.5 + 16
        );
      }

      ctx.font = 'normal 18px sans-serif';
      ctx.fillStyle = '#61666D';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(layout.qrCaptionText, layout.qrCaptionCenterX, layout.qrCaptionCenterY);

      // 9. 导出高清晰 JPEG
      outPm = ctx.getPixelMap(0, 0, layout.cardWidth, layout.cardHeight);
      packer = image.createImagePacker();
      const packed: ArrayBuffer = await packer.packToData(outPm, {
        format: 'image/jpeg',
        quality: 90
      });
      return packed.byteLength > 0 ? packed : undefined;
    } catch (_err) {
      return undefined;
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (_pe) {
        }
      }
      if (outPm !== null) {
        try {
          await outPm.release();
        } catch (_oe) {
        }
      }
      if (fallbackQrPm !== null) {
        try {
          await fallbackQrPm.release();
        } catch (_qe) {
        }
      }
    }
  }

  /**
   * 离屏居中裁切生成 1:1 方形视频封面缩略图 JPEG：
   * - 对齐 HarmonyOS ShareKit 链接模板推荐 1:1 缩略图规范及微信/QQ 链接卡片方形槽位；
   * - maxBytes > 0 时按画质阶梯压缩至上限内（适配 ShareKit 32KB 及微信 OpenSDK 64KB 约束）。
   */
  static async renderSquareThumbJpeg(
    coverPixelMap: image.PixelMap | null,
    maxEdge: number,
    qualities: number[],
    maxBytes: number
  ): Promise<ArrayBuffer | undefined> {
    if (coverPixelMap === null || qualities.length === 0) {
      return undefined;
    }
    let outPm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const info: image.ImageInfo = await coverPixelMap.getImageInfo();
      const plan: ShareSquareThumbPlan = computeSquareThumbnailPlan(
        info.size.width,
        info.size.height,
        maxEdge
      );
      const edge: number = plan.targetEdge;
      const canvas: OffscreenCanvas = new OffscreenCanvas(edge, edge, LengthMetricsUnit.PX);
      const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));
      ctx.fillStyle = '#181A20';
      ctx.fillRect(0, 0, edge, edge);
      ctx.drawImage(
        coverPixelMap,
        plan.crop.sx,
        plan.crop.sy,
        plan.crop.sw,
        plan.crop.sh,
        0,
        0,
        edge,
        edge
      );
      outPm = ctx.getPixelMap(0, 0, edge, edge);
      packer = image.createImagePacker();
      for (let i = 0; i < qualities.length; i++) {
        const packed: ArrayBuffer = await packer.packToData(outPm, {
          format: 'image/jpeg',
          quality: qualities[i]
        });
        if (packed.byteLength > 0 && (maxBytes <= 0 || packed.byteLength <= maxBytes)) {
          return packed;
        }
      }
      return undefined;
    } catch (_err) {
      return undefined;
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (_pe) {
        }
      }
      if (outPm !== null) {
        try {
          await outPm.release();
        } catch (_oe) {
        }
      }
    }
  }

  private static drawCoverFallback(ctx: OffscreenCanvasRenderingContext2D): void {
    const bg: CanvasGradient = ctx.createLinearGradient(0, 0, CARD_WIDTH, COVER_HEIGHT);
    bg.addColorStop(0, '#2B2F3A');
    bg.addColorStop(1, '#181A20');
    ctx.fillStyle = bg;
    ctx.fillRect(0, 0, CARD_WIDTH, COVER_HEIGHT);

    // 居中极简播放圆标
    const cx: number = CARD_WIDTH * 0.5;
    const cy: number = COVER_HEIGHT * 0.5;
    ctx.beginPath();
    ctx.arc(cx, cy, 46, 0, Math.PI * 2);
    ctx.fillStyle = 'rgba(255, 255, 255, 0.16)';
    ctx.fill();

    ctx.beginPath();
    ctx.moveTo(cx - 12, cy - 20);
    ctx.lineTo(cx + 22, cy);
    ctx.lineTo(cx - 12, cy + 20);
    ctx.closePath();
    ctx.fillStyle = '#FFFFFF';
    ctx.fill();
  }
}
