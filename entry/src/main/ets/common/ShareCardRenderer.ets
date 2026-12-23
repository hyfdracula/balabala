import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { QrMatrix, encodeQrMatrix } from './QrCodeMatrix';
import {
  ShareCardCopyModel,
  ShareCropRect,
  ShareSquareThumbPlan,
  computeCenterCropRect,
  computeSquareThumbnailPlan,
  wrapCardTitleLines
} from './ShareCardRules';

const CARD_WIDTH: number = 760;
const CARD_HEIGHT: number = 740;
const COVER_HEIGHT: number = 428;
const SAFE_PAD_X: number = 38;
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
 * 离屏绘制高清视频封面分享卡片（760x740 近 1:1 比例 JPEG，16:9 封面 + 标题 + UP主 + BV号 + 矢量二维码）：
 * - 近 1:1 比例与 38px 两侧安全边距确保在 ShareKit DETAIL 预览及微信/QQ 聊天气泡内均无左右裁切；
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

      // 1. 卡片底色
      ctx.fillStyle = '#FFFFFF';
      ctx.fillRect(0, 0, CARD_WIDTH, CARD_HEIGHT);

      // 2. 顶部 16:9 封面区域（居中裁切铺满，防拉伸变形）
      if (coverPixelMap !== null) {
        try {
          const info: image.ImageInfo = await coverPixelMap.getImageInfo();
          const srcW: number = info.size.width;
          const srcH: number = info.size.height;
          const crop: ShareCropRect = computeCenterCropRect(srcW, srcH, CARD_WIDTH, COVER_HEIGHT);
          ctx.drawImage(
            coverPixelMap,
            crop.sx,
            crop.sy,
            crop.sw,
            crop.sh,
            0,
            0,
            CARD_WIDTH,
            COVER_HEIGHT
          );
        } catch (_drawErr) {
          ShareCardRenderer.drawCoverFallback(ctx);
        }
      } else {
        ShareCardRenderer.drawCoverFallback(ctx);
      }

      // 3. 封面底部暗色渐变护底，保证时长角标清晰可读
      const scrim: CanvasGradient = ctx.createLinearGradient(0, COVER_HEIGHT - 120, 0, COVER_HEIGHT);
      scrim.addColorStop(0, 'rgba(0, 0, 0, 0)');
      scrim.addColorStop(1, 'rgba(0, 0, 0, 0.45)');
      ctx.fillStyle = scrim;
      ctx.fillRect(0, COVER_HEIGHT - 120, CARD_WIDTH, 120);

      // 4. 左上角品牌/分区胶囊（哔哩哔哩 / 番剧 / 直播）
      ctx.font = 'bold 21px sans-serif';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'middle';
      const badgeW: number = Math.ceil(measureTextWidthSafe(ctx, copy.badgeLabel)) + 30;
      const badgeH: number = 38;
      traceRoundRect(ctx, SAFE_PAD_X, 26, badgeW, badgeH, 19);
      ctx.fillStyle = '#FB7299';
      ctx.fill();
      ctx.fillStyle = '#FFFFFF';
      ctx.fillText(copy.badgeLabel, SAFE_PAD_X + 15, 26 + badgeH * 0.5 + 1);

      // 5. 右下角时长胶囊
      if (copy.durationBadge !== '') {
        ctx.font = '600 20px sans-serif';
        const durW: number = Math.ceil(measureTextWidthSafe(ctx, copy.durationBadge)) + 24;
        const durH: number = 34;
        const durX: number = CARD_WIDTH - SAFE_PAD_X - durW;
        const durY: number = COVER_HEIGHT - 22 - durH;
        traceRoundRect(ctx, durX, durY, durW, durH, 10);
        ctx.fillStyle = 'rgba(0, 0, 0, 0.68)';
        ctx.fill();
        ctx.fillStyle = '#FFFFFF';
        ctx.fillText(copy.durationBadge, durX + 12, durY + durH * 0.5 + 1);
      }

      // 6. 封面与信息区分隔细线
      ctx.fillStyle = '#ECEEF1';
      ctx.fillRect(0, COVER_HEIGHT, CARD_WIDTH, 1);

      // 7. 左下信息列（保留 38px 安全边距，兼容系统预览与社交端圆角裁切）
      const qrBoxSize: number = 192;
      const qrBoxX: number = CARD_WIDTH - SAFE_PAD_X - qrBoxSize;
      const qrBoxY: number = COVER_HEIGHT + 34;

      const leftX: number = SAFE_PAD_X;
      const leftMaxW: number = qrBoxX - leftX - 24;
      ctx.font = 'bold 30px sans-serif';
      ctx.fillStyle = '#18191C';
      ctx.textAlign = 'left';
      ctx.textBaseline = 'top';
      const titleLines: string[] = wrapTextByMeasure(ctx, copy.cleanTitle, leftMaxW, 2);
      const titleTop: number = COVER_HEIGHT + 38;
      const lineStep: number = 42;
      for (let i = 0; i < titleLines.length; i++) {
        ctx.fillText(titleLines[i], leftX, titleTop + i * lineStep);
      }

      const ownerY: number = titleLines.length > 1 ? (COVER_HEIGHT + 142) : (COVER_HEIGHT + 104);
      ctx.font = 'normal 22px sans-serif';
      ctx.fillStyle = '#61666D';
      const ownerStr: string = truncateSingleLine(ctx, copy.ownerLine, leftMaxW);
      ctx.fillText(ownerStr, leftX, ownerY);

      // 底部元信息胶囊（BV号 / ep号）+ 扫码提示
      const metaY: number = CARD_HEIGHT - 74;
      ctx.font = '500 19px sans-serif';
      ctx.textBaseline = 'middle';
      const codeStr: string = truncateSingleLine(ctx, copy.metaCode, 200);
      const codeW: number = Math.ceil(measureTextWidthSafe(ctx, codeStr)) + 24;
      const codeH: number = 34;
      traceRoundRect(ctx, leftX, metaY, codeW, codeH, 10);
      ctx.fillStyle = '#F2F3F5';
      ctx.fill();
      ctx.fillStyle = '#4E5969';
      ctx.fillText(codeStr, leftX + 12, metaY + codeH * 0.5 + 1);

      const hintX: number = leftX + codeW + 12;
      const hintMaxW: number = Math.max(80, leftX + leftMaxW - hintX);
      ctx.font = 'normal 18px sans-serif';
      ctx.fillStyle = '#9499A0';
      const hintText: string = truncateSingleLine(
        ctx,
        hasRealQr ? '长按识别右侧二维码' : '打开 B 站搜索编号观看',
        hintMaxW
      );
      ctx.fillText(hintText, hintX, metaY + codeH * 0.5 + 1);

      // 8. 右下二维码区域（192x192 白色圆角边框 + 矢量锐利二维码 + 底部提示）
      traceRoundRect(ctx, qrBoxX, qrBoxY, qrBoxSize, qrBoxSize, 16);
      ctx.fillStyle = '#FFFFFF';
      ctx.fill();
      ctx.strokeStyle = '#E5E7EB';
      ctx.lineWidth = 2;
      ctx.stroke();

      if (qrMatrix !== null) {
        drawQrMatrixVector(ctx, qrMatrix, qrBoxX, qrBoxY, qrBoxSize);
      } else if (fallbackQrPm !== null) {
        const pad: number = 12;
        const qrDraw: number = qrBoxSize - pad * 2;
        ctx.drawImage(fallbackQrPm, qrBoxX + pad, qrBoxY + pad, qrDraw, qrDraw);
      } else {
        ctx.font = 'bold 20px sans-serif';
        ctx.fillStyle = '#61666D';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('BalaBala', qrBoxX + qrBoxSize * 0.5, qrBoxY + qrBoxSize * 0.5 - 12);
        ctx.font = 'normal 17px sans-serif';
        ctx.fillStyle = '#9499A0';
        ctx.fillText(
          truncateSingleLine(ctx, copy.metaCode, qrBoxSize - 20),
          qrBoxX + qrBoxSize * 0.5,
          qrBoxY + qrBoxSize * 0.5 + 16
        );
      }

      ctx.font = 'normal 18px sans-serif';
      ctx.fillStyle = '#61666D';
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(
        hasRealQr ? '长按扫码观看' : '哔哩哔哩视频',
        qrBoxX + qrBoxSize * 0.5,
        qrBoxY + qrBoxSize + 28
      );

      // 9. 导出高清晰 JPEG
      outPm = ctx.getPixelMap(0, 0, CARD_WIDTH, CARD_HEIGHT);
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
