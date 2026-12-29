import { bundleManager, common, CompletionHandler, OpenLinkOptions } from '@kit.AbilityKit';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { isImageSavePermissionDeniedCode, isValidPhotoAssetUri } from '../../common/ImageSaveRules';
import { encodeQrMatrix, QrMatrix } from '../../common/QrCodeMatrix';
import { StorageKeys } from '../../common/StorageKeys';
import { QrLoginMode } from '../../core/api/BiliAuthApi';
import {
  buildBiliExternalOpenUri,
  buildQrExportFileName,
  classifyExternalOpenFailureMessage,
  classifyExternalOpenSuccess,
  computeQrRenderBox,
  isSafeBiliQrAuthUrl,
  QR_LOGIN_EXPORT_QUIET_PX,
  QR_LOGIN_EXPORT_SIZE_PX,
  QrExternalOpenOutcome,
  QrExternalOpenStatus,
  QrRenderBox
} from './LoginQrAssistRules';

export interface QrSaveResult {
  ok: boolean;
  canceled: boolean;
  message: string;
}

interface RenderedQrPayload {
  data: ArrayBuffer;
  ext: 'png' | 'jpg';
}

function extractErrCode(err: Object): number {
  try {
    const rec: Record<string, Object> = err as Record<string, Object>;
    const raw: Object | undefined = rec['code'];
    if (typeof raw === 'number' && Number.isFinite(raw)) {
      return raw;
    }
  } catch (_e) {
  }
  return 0;
}

function formatAssistErr(err: Object): string {
  try {
    const rec: Record<string, Object> = err as Record<string, Object>;
    const code: string = rec['code'] !== undefined ? String(rec['code']) : '';
    const msg: string = rec['message'] !== undefined ? String(rec['message']) : '';
    if (code !== '' || msg !== '') {
      return (code !== '' ? ('code=' + code + ' ') : '') + msg;
    }
  } catch (_e) {
  }
  return String(err);
}

/**
 * 扫码登录辅助平台能力封装：
 * 1. 离屏矢量渲染 720x720 纯白静区高锐度登录二维码（优先纯 ArkTS ISO-18004 QrCodeMatrix，超长链自动降级 ScanKit）；
 * 2. 配合原生 SaveButton 安全控件零权限保存至系统图库（授权失效或受限时自动无缝回退 showAssetsCreationDialog）；
 * 3. 通过 `bilibili://browser?url=...` + `openLink` + `CompletionHandler` 拉起哔哩哔哩官方客户端或其他应用打开授权页，
 *    自动识别自回环与用户取消，并提供系统浏览器打开兜底。
 */
export class LoginQrAssistHelper {
  private static async generateScanKitFallback(url: string, sizePx: number): Promise<image.PixelMap | null> {
    try {
      const opts: generateBarcode.CreateOptions = {
        scanType: scanCore.ScanType.QR_CODE,
        width: sizePx,
        height: sizePx,
        margin: 2,
        backgroundColor: 0xffffff,
        pixelMapColor: 0x18191c,
        level: generateBarcode.ErrorCorrectionLevel.LEVEL_M
      };
      return await generateBarcode.createBarcode(url, opts);
    } catch (err) {
      DiagLog.record('AUTH', 'qr_scankit_fallback fail ' + formatAssistErr(err as Object));
      return null;
    }
  }

  /** 将登录授权 URL 离屏渲染为高锐度白底静区 PNG（失败时回退高质量 JPEG） */
  static async renderQrImageBuffer(qrUrl: string): Promise<RenderedQrPayload | null> {
    const clean: string = qrUrl.trim();
    if (!isSafeBiliQrAuthUrl(clean)) {
      return null;
    }
    let fallbackPm: image.PixelMap | null = null;
    let outPm: image.PixelMap | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      const edge: number = QR_LOGIN_EXPORT_SIZE_PX;
      const matrix: QrMatrix | null = encodeQrMatrix(clean);
      if (matrix === null) {
        const innerEdge: number = Math.max(240, edge - QR_LOGIN_EXPORT_QUIET_PX * 2);
        fallbackPm = await LoginQrAssistHelper.generateScanKitFallback(clean, innerEdge);
        if (fallbackPm === null) {
          return null;
        }
      }

      const canvas: OffscreenCanvas = new OffscreenCanvas(edge, edge, LengthMetricsUnit.PX);
      const ctx: OffscreenCanvasRenderingContext2D = canvas.getContext('2d', new RenderingContextSettings(true));
      ctx.fillStyle = '#FFFFFF';
      ctx.fillRect(0, 0, edge, edge);

      if (matrix !== null) {
        const box: QrRenderBox = computeQrRenderBox(matrix.size, edge, QR_LOGIN_EXPORT_QUIET_PX);
        ctx.fillStyle = '#18191C';
        for (let r = 0; r < matrix.size; r++) {
          const rowOff: number = r * matrix.size;
          for (let c = 0; c < matrix.size; c++) {
            if (matrix.modules[rowOff + c] === 1) {
              ctx.fillRect(box.offsetPx + c * box.cellPx, box.offsetPx + r * box.cellPx, box.cellPx, box.cellPx);
            }
          }
        }
      } else if (fallbackPm !== null) {
        const innerEdge: number = Math.max(240, edge - QR_LOGIN_EXPORT_QUIET_PX * 2);
        const pad: number = Math.floor((edge - innerEdge) * 0.5);
        ctx.drawImage(fallbackPm, pad, pad, innerEdge, innerEdge);
      }

      outPm = ctx.getPixelMap(0, 0, edge, edge);
      packer = image.createImagePacker();
      try {
        const pngBuf: ArrayBuffer = await packer.packToData(outPm, {
          format: 'image/png',
          quality: 100
        });
        if (pngBuf.byteLength > 0) {
          return { data: pngBuf, ext: 'png' };
        }
      } catch (pngErr) {
        DiagLog.record('AUTH', 'qr_pack_png fail ' + formatAssistErr(pngErr as Object));
      }

      const jpgBuf: ArrayBuffer = await packer.packToData(outPm, {
        format: 'image/jpeg',
        quality: 96
      });
      if (jpgBuf.byteLength > 0) {
        return { data: jpgBuf, ext: 'jpg' };
      }
      return null;
    } catch (err) {
      DiagLog.record('AUTH', 'qr_render fail ' + formatAssistErr(err as Object));
      return null;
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
      if (fallbackPm !== null) {
        try {
          await fallbackPm.release();
        } catch (_fe) {
        }
      }
    }
  }

  private static async writeBufferToAssetUri(targetUri: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.write(file.fd, data);
      return true;
    } catch (err) {
      DiagLog.record('AUTH', 'qr_save_write fail ' + formatAssistErr(err as Object));
      return false;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static async saveViaCreationDialog(
    ctx: common.UIAbilityContext,
    payload: RenderedQrPayload,
    fileTitle: string
  ): Promise<QrSaveResult> {
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return { ok: false, canceled: true, message: '应用已退至后台，已取消保存' };
    }
    const tempPath: string = ctx.cacheDir + '/' + fileTitle + '.' + payload.ext;
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    try {
      const tmpFile: fileIo.File = await fileIo.open(
        tempPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      try {
        await fileIo.write(tmpFile.fd, payload.data);
      } finally {
        try {
          await fileIo.close(tmpFile.fd);
        } catch (_ce) {
        }
      }

      const srcUri: string = fileUri.getUriFromPath(tempPath);
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(ctx);
      let desUris: Array<string> = [];
      try {
        const cfgWithTitle: Array<photoAccessHelper.PhotoCreationConfig> = [
          {
            title: fileTitle,
            fileNameExtension: payload.ext,
            photoType: photoAccessHelper.PhotoType.IMAGE,
            subtype: photoAccessHelper.PhotoSubtype.DEFAULT
          }
        ];
        desUris = await helper.showAssetsCreationDialog([srcUri], cfgWithTitle);
      } catch (_titleErr) {
        const cfgPlain: Array<photoAccessHelper.PhotoCreationConfig> = [
          {
            fileNameExtension: payload.ext,
            photoType: photoAccessHelper.PhotoType.IMAGE,
            subtype: photoAccessHelper.PhotoSubtype.DEFAULT
          }
        ];
        desUris = await helper.showAssetsCreationDialog([srcUri], cfgPlain);
      }

      if (desUris.length === 0 || !isValidPhotoAssetUri(desUris[0])) {
        return { ok: false, canceled: true, message: '已取消保存' };
      }
      srcFile = await fileIo.open(tempPath, fileIo.OpenMode.READ_ONLY);
      dstFile = await fileIo.open(desUris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.copyFile(srcFile.fd, dstFile.fd);
      DiagLog.record('AUTH', 'qr_save_dialog ok ext=' + payload.ext);
      return { ok: true, canceled: false, message: '二维码已保存至相册，可前往 B 站扫一扫识别' };
    } catch (err) {
      DiagLog.record('AUTH', 'qr_save_dialog fail ' + formatAssistErr(err as Object));
      return { ok: false, canceled: false, message: '保存二维码失败，请重试' };
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_e1) {
        }
      }
      if (dstFile !== null) {
        try {
          await fileIo.close(dstFile.fd);
        } catch (_e2) {
        }
      }
      try {
        fileIo.unlinkSync(tempPath);
      } catch (_e3) {
      }
    }
  }

  /** 配合 SaveButton 临时授权将登录二维码保存至系统图库（遇权限/控件受限自动降级系统相册授权弹窗） */
  static async saveQrToGallery(
    ctx: common.UIAbilityContext,
    saveResult: SaveButtonOnClickResult,
    saveErr: BusinessError<void> | undefined,
    qrUrl: string,
    mode: QrLoginMode,
    qrKey: string
  ): Promise<QrSaveResult> {
    if (saveResult === SaveButtonOnClickResult.CANCELED_BY_USER) {
      return { ok: false, canceled: true, message: '已取消保存' };
    }
    const payload: RenderedQrPayload | null = await LoginQrAssistHelper.renderQrImageBuffer(qrUrl);
    if (payload === null) {
      return { ok: false, canceled: false, message: '二维码图片生成失败，请刷新后重试' };
    }
    const fileTitle: string = buildQrExportFileName(mode, qrKey, Date.now());

    if (saveResult === SaveButtonOnClickResult.SUCCESS) {
      try {
        const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(ctx);
        let assetUri: string = '';
        try {
          assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, payload.ext, { title: fileTitle });
        } catch (firstErr) {
          const code: number = extractErrCode(firstErr as Object);
          if (isImageSavePermissionDeniedCode(code)) {
            DiagLog.record('AUTH', 'qr_save_createAsset perm_denied code=' + String(code));
            return await LoginQrAssistHelper.saveViaCreationDialog(ctx, payload, fileTitle);
          }
          assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, payload.ext);
        }
        if (isValidPhotoAssetUri(assetUri)) {
          const wrote: boolean = await LoginQrAssistHelper.writeBufferToAssetUri(assetUri, payload.data);
          if (wrote) {
            DiagLog.record('AUTH', 'qr_save_sec ok ext=' + payload.ext);
            return { ok: true, canceled: false, message: '二维码已保存至相册，可前往 B 站扫一扫识别' };
          }
        }
      } catch (secErr) {
        const code: number = extractErrCode(secErr as Object);
        DiagLog.record('AUTH', 'qr_save_sec fallback code=' + String(code) + ' ' + formatAssistErr(secErr as Object));
        return await LoginQrAssistHelper.saveViaCreationDialog(ctx, payload, fileTitle);
      }
    } else {
      DiagLog.record(
        'AUTH',
        'qr_save_btn fallback result=' + String(saveResult) +
          ' code=' + String(saveErr !== undefined ? saveErr.code : '') +
          ' msg=' + String(saveErr !== undefined ? saveErr.message : '')
      );
    }
    return await LoginQrAssistHelper.saveViaCreationDialog(ctx, payload, fileTitle);
  }

  /**
   * 通过 `bilibili://browser?url=...` 调用系统 Deep Linking 拉起哔哩哔哩官方客户端或其他应用打开授权页：
   * - 利用 API 20+ CompletionHandler 精确识别目标包名，区分「拉起外部客户端」「自回环命中 BalaBala」「用户取消选择」与「无可用应用」；
   * - 在 API 21+ 开启 hideFailureTipDialog，避免未安装时先弹生硬系统报错再弹应用内兜底弹窗。
   */
  static async openQrInOtherApp(
    ctx: common.UIAbilityContext,
    qrUrl: string,
    runtimeBundleName: string,
    onOutcome: (outcome: QrExternalOpenOutcome) => void
  ): Promise<boolean> {
    const biliUri: string = buildBiliExternalOpenUri(qrUrl);
    if (biliUri === '') {
      onOutcome({ status: 'unavailable', targetBundle: '', detail: 'invalid_qr_url' });
      return false;
    }

    let settled: boolean = false;
    const emitOnce = (outcome: QrExternalOpenOutcome): void => {
      if (settled) {
        return;
      }
      settled = true;
      onOutcome(outcome);
    };

    const handler: CompletionHandler = {
      onRequestSuccess: (elementName: bundleManager.ElementName, message: string): void => {
        const targetBundle: string =
          elementName !== undefined && elementName.bundleName !== undefined
            ? String(elementName.bundleName)
            : '';
        const status: QrExternalOpenStatus = classifyExternalOpenSuccess(targetBundle, runtimeBundleName);
        DiagLog.record('AUTH', 'qr_open_other success target=' + targetBundle + ' status=' + status);
        emitOnce({
          status: status,
          targetBundle: targetBundle,
          detail: message !== undefined ? String(message) : ''
        });
      },
      onRequestFailure: (elementName: bundleManager.ElementName, message: string): void => {
        const targetBundle: string =
          elementName !== undefined && elementName.bundleName !== undefined
            ? String(elementName.bundleName)
            : '';
        const detail: string = message !== undefined ? String(message) : '';
        const status: QrExternalOpenStatus = classifyExternalOpenFailureMessage(detail);
        DiagLog.record('AUTH', 'qr_open_other fail target=' + targetBundle + ' status=' + status + ' msg=' + detail);
        emitOnce({
          status: status,
          targetBundle: targetBundle,
          detail: detail
        });
      }
    };

    const opts: OpenLinkOptions = {
      appLinkingOnly: false,
      completionHandler: handler
    };
    if (deviceInfo.sdkApiVersion >= 21) {
      opts.hideFailureTipDialog = true;
    }

    try {
      await ctx.openLink(biliUri, opts);
      DiagLog.record('AUTH', 'qr_open_other dispatched');
      return true;
    } catch (err) {
      const detail: string = formatAssistErr(err as Object);
      DiagLog.record('AUTH', 'qr_open_other err ' + detail);
      emitOnce({ status: 'unavailable', targetBundle: '', detail: detail });
      return false;
    }
  }

  /** 兜底方案：在系统默认浏览器中直接打开官方 HTTPS 授权页（BalaBala 不注册 passport/account 域名，绝不自回环） */
  static async openQrInSystemBrowser(qrUrl: string): Promise<boolean> {
    const clean: string = qrUrl.trim();
    if (!isSafeBiliQrAuthUrl(clean)) {
      return false;
    }
    const opened: boolean = await AppCtx.openSystemUrl(clean);
    DiagLog.record('AUTH', 'qr_open_browser ok=' + (opened ? '1' : '0'));
    return opened;
  }
}
