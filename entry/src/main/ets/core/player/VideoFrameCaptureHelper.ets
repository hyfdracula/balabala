import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Haptics } from '../../common/Haptics';
import { ImageSaveHelper, ImageSaveResult } from '../../common/ImageSaveHelper';
import {
  IMAGE_SAVE_LOCATION_ASK_FOLDER,
  IMAGE_SAVE_LOCATION_DOWNLOAD_DIR,
  ImageSaveLocationMode,
  normalizeImageSaveLocationMode
} from '../../common/ImageSaveRules';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { isValidGalleryAssetUri } from '../../common/VideoGalleryRules';
import { PrefsStore } from '../storage/PrefsStore';
import {
  buildVideoScreenshotTitle,
  computeVideoFrameAspectPlan,
  formatVideoFrameResolution,
  resolveVideoFrameCaptureGuard,
  VideoFrameAspectPlan,
  VideoFrameCaptureGuardInput,
  VideoFrameCaptureGuardResult
} from './VideoFrameCaptureRules';

export interface VideoFrameCaptureRequest {
  surfaceId: string;
  fallbackSurfaceId?: string;
  videoW: number;
  videoH: number;
  videoMirrored: boolean;
  vrModeActive: boolean;
  title: string;
  mediaId: string;
  positionMs: number;
}

export interface EncodedVideoFrame {
  data: ArrayBuffer;
  ext: 'jpg' | 'png';
  width: number;
  height: number;
  title: string;
}

export interface VideoFrameSaveResult {
  ok: boolean;
  canceled: boolean;
  width: number;
  height: number;
  message: string;
}

/**
 * 跨播放页 / 直播间 / Story 共用的无弹幕视频帧截图编排选项：
 * - 统一处理前置校验、防重入锁、冻帧读取、失败文案、关闭工具箱 220ms 避让延迟及相册落盘提示；
 * - 避免在各宿主页面复制 80+ 行相同状态流转代码并保持 `PlayerPage.ets` / `LivePlayerPage.ets` / `StoryPage.ets` 精简。
 */
export interface VideoFrameCaptureFlowOptions {
  guard: VideoFrameCaptureGuardInput;
  request: VideoFrameCaptureRequest;
  isPageDisposed: () => boolean;
  setInFlight: (busy: boolean) => void;
  onBeforeCapture?: () => void;
  emptyFrameMessage: string;
  emptyFrameIsInfo?: boolean;
  dismissSheetBeforeSave?: boolean;
  onDismissSheet?: () => void;
  scheduleDelayedSave?: (delayMs: number, run: () => void) => void;
  onAfterComplete?: () => void;
}

interface PackedFramePayload {
  data: ArrayBuffer;
  ext: 'jpg' | 'png';
}

/**
 * 播放页无弹幕视频帧捕获与免受限权限写入系统相册工具：
 * - 直接从原生 XComponent / VPE / VR 渲染 Surface 读取当前帧，天然隔绝弹幕、字幕、控制栏与黑边；
 * - 依据视频原始分辨率（videoW x videoH）校正宏块对齐填充或拉伸表面比例，确保截图与原视频比例严格一致；
 * - 编码支持 HDR -> SDR 安全降级兜底，始终在 finally 中及时 release PixelMap 与 ImagePacker 防大内存驻留；
 * - 通过系统 `photoAccessHelper.showAssetsCreationDialog` 免受限权限写入系统相册，并清理沙箱临时文件。
 */
export class VideoFrameCaptureHelper {
  private static async readPixelMapFromSurfaceId(surfaceId: string): Promise<image.PixelMap | null> {
    const sid: string = surfaceId.trim();
    if (sid === '') {
      return null;
    }
    try {
      const pm: image.PixelMap = await image.createPixelMapFromSurface(sid);
      return pm;
    } catch (err) {
      DiagLog.record('CAPTURE', 'surface read fail sid=' + sid + ' err=' + String(err));
      return null;
    }
  }

  private static async readPixelMapWithTransientRetry(
    primarySid: string,
    fallbackSid: string
  ): Promise<image.PixelMap | null> {
    let pm: image.PixelMap | null = await VideoFrameCaptureHelper.readPixelMapFromSurfaceId(primarySid);
    if (pm !== null) {
      return pm;
    }
    if (fallbackSid !== '' && fallbackSid !== primarySid) {
      pm = await VideoFrameCaptureHelper.readPixelMapFromSurfaceId(fallbackSid);
      if (pm !== null) {
        return pm;
      }
    }
    // 清晰度切换/旋转重建 AVPlayer 后 Surface 缓冲区存在短暂空窗（GetLastFlushedBuffer=50002000），短暂等待一帧重试
    await new Promise<void>((resolve) => {
      setTimeout(() => {
        resolve();
      }, 220);
    });
    pm = await VideoFrameCaptureHelper.readPixelMapFromSurfaceId(primarySid);
    if (pm !== null) {
      return pm;
    }
    if (fallbackSid !== '' && fallbackSid !== primarySid) {
      return await VideoFrameCaptureHelper.readPixelMapFromSurfaceId(fallbackSid);
    }
    return null;
  }

  private static async encodePixelMap(pm: image.PixelMap, isHdr: boolean): Promise<PackedFramePayload | null> {
    let packer: image.ImagePacker | null = null;
    try {
      packer = image.createImagePacker();
      const autoOpts: image.PackingOption = {
        format: 'image/jpeg',
        quality: 96,
        desiredDynamicRange: image.PackingDynamicRange.AUTO
      };
      try {
        const autoBuf: ArrayBuffer = await packer.packToData(pm, autoOpts);
        if (autoBuf.byteLength > 0) {
          return { data: autoBuf, ext: 'jpg' };
        }
      } catch (autoErr) {
        DiagLog.record('CAPTURE', 'pack AUTO jpg fail err=' + String(autoErr));
      }

      if (isHdr) {
        try {
          await pm.toSdr();
        } catch (sdrErr) {
          DiagLog.record('CAPTURE', 'toSdr fallback err=' + String(sdrErr));
        }
      }

      const sdrOpts: image.PackingOption = {
        format: 'image/jpeg',
        quality: 96,
        desiredDynamicRange: image.PackingDynamicRange.SDR
      };
      try {
        const sdrBuf: ArrayBuffer = await packer.packToData(pm, sdrOpts);
        if (sdrBuf.byteLength > 0) {
          return { data: sdrBuf, ext: 'jpg' };
        }
      } catch (sdrPackErr) {
        DiagLog.record('CAPTURE', 'pack SDR jpg fail err=' + String(sdrPackErr));
      }

      const pngOpts: image.PackingOption = {
        format: 'image/png',
        quality: 100
      };
      const pngBuf: ArrayBuffer = await packer.packToData(pm, pngOpts);
      if (pngBuf.byteLength > 0) {
        return { data: pngBuf, ext: 'png' };
      }
      return null;
    } catch (err) {
      DiagLog.record('CAPTURE', 'encodePixelMap err=' + String(err));
      return null;
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (_e) {
        }
      }
    }
  }

  /**
   * 立即抓取当前渲染 Surface 视频帧，校正至原始视频比例并编码为二进制图片缓冲区。
   * 调用方可在触发点击瞬间先完成此步冻结当前帧，再收起浮层并调用 saveEncodedFrameToGallery 落盘。
   */
  static async captureFrameToBuffer(req: VideoFrameCaptureRequest): Promise<EncodedVideoFrame | null> {
    const fallbackSid: string = req.fallbackSurfaceId !== undefined ? req.fallbackSurfaceId.trim() : '';
    const pm: image.PixelMap | null = await VideoFrameCaptureHelper.readPixelMapWithTransientRetry(
      req.surfaceId,
      fallbackSid
    );
    if (pm === null) {
      return null;
    }

    try {
      const rawInfo: image.ImageInfo = pm.getImageInfoSync();
      const rawW: number = rawInfo.size.width;
      const rawH: number = rawInfo.size.height;
      const isHdr: boolean = rawInfo.isHdr === true;
      const plan: VideoFrameAspectPlan = computeVideoFrameAspectPlan(
        rawW,
        rawH,
        req.videoW,
        req.videoH,
        req.vrModeActive
      );

      DiagLog.record(
        'CAPTURE',
        'frame raw=' + String(rawW) + 'x' + String(rawH) +
          ' video=' + String(req.videoW) + 'x' + String(req.videoH) +
          ' hdr=' + (isHdr ? '1' : '0') +
          ' plan=' + plan.action + '->' + String(plan.targetW) + 'x' + String(plan.targetH)
      );

      if (plan.action === 'crop' && plan.cropW > 0 && plan.cropH > 0) {
        try {
          await pm.crop({
            x: 0,
            y: 0,
            size: { width: plan.cropW, height: plan.cropH }
          });
        } catch (cropErr) {
          DiagLog.record('CAPTURE', 'crop skip err=' + String(cropErr));
        }
      } else if (plan.action === 'scale' && (plan.scaleX !== 1 || plan.scaleY !== 1)) {
        try {
          await pm.scale(plan.scaleX, plan.scaleY);
        } catch (scaleErr) {
          DiagLog.record('CAPTURE', 'scale skip err=' + String(scaleErr));
        }
      }

      if (req.videoMirrored && !req.vrModeActive) {
        try {
          await pm.flip(true, false);
        } catch (flipErr) {
          DiagLog.record('CAPTURE', 'flip skip err=' + String(flipErr));
        }
      }

      let finalW: number = plan.targetW > 0 ? plan.targetW : rawW;
      let finalH: number = plan.targetH > 0 ? plan.targetH : rawH;
      try {
        const finalInfo: image.ImageInfo = pm.getImageInfoSync();
        if (finalInfo.size.width > 0 && finalInfo.size.height > 0) {
          finalW = finalInfo.size.width;
          finalH = finalInfo.size.height;
        }
      } catch (_ie) {
      }

      const packed: PackedFramePayload | null = await VideoFrameCaptureHelper.encodePixelMap(pm, isHdr);
      if (packed === null) {
        return null;
      }
      const title: string = buildVideoScreenshotTitle(req.title, req.mediaId, req.positionMs, Date.now());
      return {
        data: packed.data,
        ext: packed.ext,
        width: finalW,
        height: finalH,
        title: title
      };
    } catch (err) {
      DiagLog.record('CAPTURE', 'captureFrameToBuffer err=' + String(err));
      return null;
    } finally {
      try {
        await pm.release();
      } catch (_re) {
      }
    }
  }

  /**
   * 统一全流程编排：校验前置守卫 -> 冻帧编码 -> 可选先关半模态并延时 220ms 避开双弹窗冲突 -> 写入系统相册与反馈。
   */
  static async runCaptureFlow(opts: VideoFrameCaptureFlowOptions): Promise<void> {
    const guard: VideoFrameCaptureGuardResult = resolveVideoFrameCaptureGuard(opts.guard);
    if (!guard.canCapture) {
      if (!guard.silent && guard.reason !== '') {
        Toast.info(guard.reason);
      }
      return;
    }
    if (AppCtx.abilityOrNull() === null) {
      Toast.err('相册上下文未就绪，请稍后重试');
      return;
    }
    opts.setInFlight(true);
    if (opts.onBeforeCapture !== undefined) {
      opts.onBeforeCapture();
    }
    Haptics.tap();
    const encoded: EncodedVideoFrame | null = await VideoFrameCaptureHelper.captureFrameToBuffer(opts.request);
    if (opts.isPageDisposed()) {
      opts.setInFlight(false);
      return;
    }
    if (encoded === null) {
      opts.setInFlight(false);
      if (opts.emptyFrameIsInfo === true) {
        Toast.info(opts.emptyFrameMessage);
      } else {
        Toast.err(opts.emptyFrameMessage);
      }
      if (opts.onAfterComplete !== undefined) {
        opts.onAfterComplete();
      }
      return;
    }
    const finishSave = async (): Promise<void> => {
      try {
        const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
        if (ctx === null || opts.isPageDisposed()) {
          return;
        }
        const saveMode: ImageSaveLocationMode = normalizeImageSaveLocationMode(
          PrefsStore.settings().imageSaveLocation
        );
        const res: VideoFrameSaveResult = await VideoFrameCaptureHelper.saveEncodedFrame(ctx, encoded, saveMode);
        if (opts.isPageDisposed()) {
          return;
        }
        if (res.ok) {
          Haptics.success();
          Toast.ok(res.message);
        } else if (res.canceled) {
          Toast.playerInfo(res.message);
        } else {
          Toast.err(res.message);
        }
      } finally {
        opts.setInFlight(false);
        if (!opts.isPageDisposed() && opts.onAfterComplete !== undefined) {
          opts.onAfterComplete();
        }
      }
    };
    if (opts.dismissSheetBeforeSave === true && opts.onDismissSheet !== undefined && opts.scheduleDelayedSave !== undefined) {
      opts.onDismissSheet();
      opts.scheduleDelayedSave(220, () => {
        void finishSave();
      });
      return;
    }
    await finishSave();
  }

  /**
   * 按用户设置的「图片保存位置」分派无弹幕截图落盘方式：
   * - gallery（默认）：沿用系统媒体库弹窗写入相册；
   * - ask_folder：调用系统 DocumentViewPicker 自选保存文件夹与文件名；
   * - download_dir：写入鸿蒙零权限持久化下载目录 Download/<包名>/。
   */
  static async saveEncodedFrame(
    context: common.UIAbilityContext,
    frame: EncodedVideoFrame,
    mode: ImageSaveLocationMode
  ): Promise<VideoFrameSaveResult> {
    if (mode === IMAGE_SAVE_LOCATION_ASK_FOLDER || mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
      const suggestedName: string = frame.title + '.' + frame.ext;
      const saveRes: ImageSaveResult = mode === IMAGE_SAVE_LOCATION_ASK_FOLDER
        ? await ImageSaveHelper.saveBufferToDocumentPicker(context, frame.data, frame.ext, suggestedName)
        : await ImageSaveHelper.saveBufferToDownloadDir(context, frame.data, frame.ext, suggestedName);
      const resLabel: string = formatVideoFrameResolution(frame.width, frame.height);
      if (saveRes.ok) {
        const destPrefix: string = mode === IMAGE_SAVE_LOCATION_ASK_FOLDER
          ? '已保存无弹幕截图至所选文件夹'
          : '已保存无弹幕截图至下载目录';
        return {
          ok: true,
          canceled: false,
          width: frame.width,
          height: frame.height,
          message: resLabel !== '' ? (destPrefix + '（' + resLabel + '）') : destPrefix
        };
      }
      if (saveRes.canceled === true) {
        return {
          ok: false,
          canceled: true,
          width: frame.width,
          height: frame.height,
          message: '已取消保存截图'
        };
      }
      return {
        ok: false,
        canceled: false,
        width: frame.width,
        height: frame.height,
        message: saveRes.message !== '' ? saveRes.message : '保存截图失败，请稍后重试'
      };
    }
    return await VideoFrameCaptureHelper.saveEncodedFrameToGallery(context, frame);
  }

  /**
   * 将已编码的视频帧通过鸿蒙系统媒体库授权弹窗（showAssetsCreationDialog）写入系统相册（零受限权限）。
   */
  static async saveEncodedFrameToGallery(
    context: common.UIAbilityContext,
    frame: EncodedVideoFrame
  ): Promise<VideoFrameSaveResult> {
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return {
        ok: false,
        canceled: true,
        width: frame.width,
        height: frame.height,
        message: '应用已退至后台，已取消保存截图'
      };
    }

    const tempPath: string = context.cacheDir + '/bili_vshot_' + String(Date.now()) + '.' + frame.ext;
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    try {
      const tmpFile: fileIo.File = await fileIo.open(
        tempPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      try {
        await fileIo.write(tmpFile.fd, frame.data);
      } finally {
        try {
          await fileIo.close(tmpFile.fd);
        } catch (_ce) {
        }
      }

      const srcUri: string = fileUri.getUriFromPath(tempPath);
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
      const configsWithTitle: Array<photoAccessHelper.PhotoCreationConfig> = [
        {
          title: frame.title,
          fileNameExtension: frame.ext,
          photoType: photoAccessHelper.PhotoType.IMAGE,
          subtype: photoAccessHelper.PhotoSubtype.DEFAULT
        }
      ];
      let desUris: Array<string> = [];
      try {
        desUris = await helper.showAssetsCreationDialog([srcUri], configsWithTitle);
      } catch (dialogErr) {
        DiagLog.record('CAPTURE', 'dialog with title retry err=' + String(dialogErr));
        const fallbackConfigs: Array<photoAccessHelper.PhotoCreationConfig> = [
          {
            fileNameExtension: frame.ext,
            photoType: photoAccessHelper.PhotoType.IMAGE,
            subtype: photoAccessHelper.PhotoSubtype.DEFAULT
          }
        ];
        desUris = await helper.showAssetsCreationDialog([srcUri], fallbackConfigs);
      }

      if (desUris.length === 0 || !isValidGalleryAssetUri(desUris[0])) {
        return {
          ok: false,
          canceled: true,
          width: frame.width,
          height: frame.height,
          message: '已取消保存截图'
        };
      }

      srcFile = await fileIo.open(tempPath, fileIo.OpenMode.READ_ONLY);
      dstFile = await fileIo.open(desUris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.copyFile(srcFile.fd, dstFile.fd);

      const resLabel: string = formatVideoFrameResolution(frame.width, frame.height);
      DiagLog.record('CAPTURE', 'save ok size=' + resLabel + ' bytes=' + String(frame.data.byteLength));
      return {
        ok: true,
        canceled: false,
        width: frame.width,
        height: frame.height,
        message: resLabel !== ''
          ? ('已保存无弹幕截图至相册（' + resLabel + '）')
          : '已保存无弹幕截图至相册'
      };
    } catch (err) {
      DiagLog.record('CAPTURE', 'saveEncodedFrameToGallery err=' + String(err));
      return {
        ok: false,
        canceled: false,
        width: frame.width,
        height: frame.height,
        message: '保存截图失败，请稍后重试'
      };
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
}
