import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { systemShare } from '@kit.ShareKit';
import { DiagLog } from './DiagLog';
import { StorageKeys } from './StorageKeys';
import { OfflineCacheItem } from './Types';
import {
  buildGallerySaveSummaryText,
  buildOfflineCacheKey,
  chunkGalleryItems,
  GALLERY_BATCH_MAX_PER_DIALOG,
  GalleryItemRef,
  isGalleryInvalidCharErrorUri,
  isValidGalleryAssetUri,
  sanitizeGalleryVideoTitle
} from './VideoGalleryRules';

export interface VideoGalleryTarget extends GalleryItemRef {
  ownerName?: string;
}

export interface VideoGallerySaveResult {
  ok: boolean;
  canceled: boolean;
  authFailed: boolean;
  deferredBackground: boolean;
  savedCount: number;
  failedCount: number;
  savedKeys: string[];
  assetUri: string;
  message: string;
}

function extractErrCode(err: Object): number {
  const rec: Record<string, Object> = err as Record<string, Object>;
  const raw: Object | undefined = rec['code'];
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    return raw;
  }
  return 0;
}

function isPermissionDeniedCode(code: number): boolean {
  return code === 201 || code === 13900012;
}

/**
 * 离线缓存视频保存至系统图库 & 系统 Share Kit 分享视频文件工具：
 * - 零受限权限（无需 ohos.permission.WRITE_IMAGEVIDEO）：
 *   1. 主路径配合鸿蒙原生安全控件 SaveButton 的 1 分钟临时授权调用 photoAccessHelper.createAsset(VIDEO, 'mp4') 直接落盘；
 *   2. 兜底/自动同步/批量保存路径走 photoAccessHelper.showAssetsCreationDialog 系统单次授权弹窗，支持 1~100 条批量写入；
 * - 文件复制走异步 fileIo.copyFile(srcFd, dstFd)，写入已打开 fd 不受 1 分钟授权时窗限制，适配大体积 1080P 视频；
 * - 同时提供 Share Kit 本地 MP4 文件直享能力，方便一键发送到微信/QQ/华为分享等外部应用。
 */
export class VideoGalleryHelper {
  static targetFromCacheItem(item: OfflineCacheItem): VideoGalleryTarget {
    return {
      bvid: item.bvid,
      cid: item.cid,
      title: item.title,
      filePath: item.filePath,
      partTitle: item.partTitle,
      partIndex: item.partIndex,
      savedToGallery: item.savedToGallery,
      ownerName: item.ownerName
    };
  }

  static isLocalVideoReady(filePath: string): boolean {
    const clean: string = filePath.trim();
    if (clean === '') {
      return false;
    }
    try {
      if (!fileIo.accessSync(clean)) {
        return false;
      }
      const st: fileIo.Stat = fileIo.statSync(clean);
      return st.size > 0;
    } catch (_e) {
      return false;
    }
  }

  private static async copyLocalFileToUri(localPath: string, destUri: string): Promise<boolean> {
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    try {
      srcFile = await fileIo.open(localPath, fileIo.OpenMode.READ_ONLY);
      dstFile = await fileIo.open(destUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.copyFile(srcFile.fd, dstFile.fd);
      return true;
    } catch (err) {
      DiagLog.record('APP', 'VID_GALLERY copy fail err=' + String(err));
      return false;
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_ce) {
        }
      }
      if (dstFile !== null) {
        try {
          await fileIo.close(dstFile.fd);
        } catch (_ce) {
        }
      }
    }
  }

  /**
   * 配合 SaveButton 临时授权将单个本地已缓存 MP4 直接保存至系统图库（首次授权后免弹窗）。
   * 若临时授权已过期或被系统拦截，返回 authFailed=true 供调用方无缝降级至 showAssetsCreationDialog。
   */
  static async saveLocalVideoAfterSecurityClick(
    context: common.UIAbilityContext,
    target: VideoGalleryTarget
  ): Promise<VideoGallerySaveResult> {
    if (!VideoGalleryHelper.isLocalVideoReady(target.filePath)) {
      return {
        ok: false,
        canceled: false,
        authFailed: false,
        deferredBackground: false,
        savedCount: 0,
        failedCount: 1,
        savedKeys: [],
        assetUri: '',
        message: '本地缓存视频文件不存在，请重新缓存'
      };
    }

    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const safeTitle: string = sanitizeGalleryVideoTitle(
      target.title,
      target.bvid,
      target.partTitle,
      target.partIndex
    );
    let assetUri: string = '';
    try {
      assetUri = await helper.createAsset(
        photoAccessHelper.PhotoType.VIDEO,
        'mp4',
        { title: safeTitle }
      );
    } catch (firstErr) {
      const code: number = extractErrCode(firstErr as Object);
      if (isPermissionDeniedCode(code)) {
        DiagLog.record('APP', 'VID_GALLERY createAsset perm denied code=' + String(code));
        return {
          ok: false,
          canceled: false,
          authFailed: true,
          deferredBackground: false,
          savedCount: 0,
          failedCount: 1,
          savedKeys: [],
          assetUri: '',
          message: '图库临时授权已过期'
        };
      }
      DiagLog.record('APP', 'VID_GALLERY createAsset retry without title err=' + String(firstErr));
      try {
        assetUri = await helper.createAsset(photoAccessHelper.PhotoType.VIDEO, 'mp4');
      } catch (secondErr) {
        const secondCode: number = extractErrCode(secondErr as Object);
        DiagLog.record('APP', 'VID_GALLERY createAsset fallback fail code=' + String(secondCode) + ' err=' + String(secondErr));
        return {
          ok: false,
          canceled: false,
          authFailed: isPermissionDeniedCode(secondCode),
          deferredBackground: false,
          savedCount: 0,
          failedCount: 1,
          savedKeys: [],
          assetUri: '',
          message: '创建图库视频条目失败，请重试'
        };
      }
    }

    if (!isValidGalleryAssetUri(assetUri)) {
      return {
        ok: false,
        canceled: false,
        authFailed: false,
        deferredBackground: false,
        savedCount: 0,
        failedCount: 1,
        savedKeys: [],
        assetUri: '',
        message: '创建图库视频条目失败，请重试'
      };
    }

    const copied: boolean = await VideoGalleryHelper.copyLocalFileToUri(target.filePath, assetUri);
    if (!copied) {
      return {
        ok: false,
        canceled: false,
        authFailed: false,
        deferredBackground: false,
        savedCount: 0,
        failedCount: 1,
        savedKeys: [],
        assetUri: assetUri,
        message: '写入图库视频失败，请重试'
      };
    }

    const key: string = buildOfflineCacheKey(target.bvid, target.cid);
    DiagLog.record('APP', 'VID_GALLERY save ok key=' + key);
    return {
      ok: true,
      canceled: false,
      authFailed: false,
      deferredBackground: false,
      savedCount: 1,
      failedCount: 0,
      savedKeys: [key],
      assetUri: assetUri,
      message: buildGallerySaveSummaryText(1, 0, false)
    };
  }

  /**
   * 通过系统媒体库创建弹窗（showAssetsCreationDialog）批量或单条保存本地缓存 MP4 至系统图库：
   * - 无需受限权限，一次弹窗可最多授权保存 100 个视频；
   * - 后台状态下不弹窗，返回 deferredBackground=true 由调用方留待回前台自动补弹。
   */
  static async saveLocalVideosWithDialog(
    context: common.UIAbilityContext,
    targets: VideoGalleryTarget[]
  ): Promise<VideoGallerySaveResult> {
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return {
        ok: false,
        canceled: false,
        authFailed: false,
        deferredBackground: true,
        savedCount: 0,
        failedCount: 0,
        savedKeys: [],
        assetUri: '',
        message: ''
      };
    }

    const readyTargets: VideoGalleryTarget[] = [];
    for (let i = 0; i < targets.length; i++) {
      if (VideoGalleryHelper.isLocalVideoReady(targets[i].filePath)) {
        readyTargets.push(targets[i]);
      }
    }
    if (readyTargets.length === 0) {
      return {
        ok: false,
        canceled: false,
        authFailed: false,
        deferredBackground: false,
        savedCount: 0,
        failedCount: targets.length > 0 ? targets.length : 1,
        savedKeys: [],
        assetUri: '',
        message: '未找到可保存的本地缓存视频文件'
      };
    }

    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const chunks: VideoGalleryTarget[][] = chunkGalleryItems(readyTargets, GALLERY_BATCH_MAX_PER_DIALOG);
    let savedCount: number = 0;
    let failedCount: number = targets.length - readyTargets.length;
    let canceled: boolean = false;
    let lastUri: string = '';
    const savedKeys: string[] = [];

    for (let cIdx = 0; cIdx < chunks.length; cIdx++) {
      const chunk: VideoGalleryTarget[] = chunks[cIdx];
      const srcUris: Array<string> = [];
      const configs: Array<photoAccessHelper.PhotoCreationConfig> = [];
      const configsNoTitle: Array<photoAccessHelper.PhotoCreationConfig> = [];
      for (let i = 0; i < chunk.length; i++) {
        const t: VideoGalleryTarget = chunk[i];
        srcUris.push(fileUri.getUriFromPath(t.filePath));
        configs.push({
          title: sanitizeGalleryVideoTitle(t.title, t.bvid, t.partTitle, t.partIndex),
          fileNameExtension: 'mp4',
          photoType: photoAccessHelper.PhotoType.VIDEO,
          subtype: photoAccessHelper.PhotoSubtype.DEFAULT
        });
        configsNoTitle.push({
          fileNameExtension: 'mp4',
          photoType: photoAccessHelper.PhotoType.VIDEO,
          subtype: photoAccessHelper.PhotoSubtype.DEFAULT
        });
      }

      let desUris: Array<string> = [];
      try {
        desUris = await helper.showAssetsCreationDialog(srcUris, configs);
      } catch (dialogErr) {
        DiagLog.record('APP', 'VID_GALLERY dialog err=' + String(dialogErr));
        failedCount += chunk.length;
        continue;
      }

      if (!Array.isArray(desUris) || desUris.length === 0) {
        canceled = true;
        break;
      }

      let allInvalidChar: boolean = true;
      for (let i = 0; i < desUris.length; i++) {
        if (!isGalleryInvalidCharErrorUri(desUris[i])) {
          allInvalidChar = false;
          break;
        }
      }
      if (allInvalidChar) {
        DiagLog.record('APP', 'VID_GALLERY dialog -3006 retry without title');
        try {
          desUris = await helper.showAssetsCreationDialog(srcUris, configsNoTitle);
        } catch (retryErr) {
          DiagLog.record('APP', 'VID_GALLERY dialog retry err=' + String(retryErr));
          failedCount += chunk.length;
          continue;
        }
        if (!Array.isArray(desUris) || desUris.length === 0) {
          canceled = true;
          break;
        }
      }

      for (let i = 0; i < chunk.length; i++) {
        const destUri: string = i < desUris.length ? desUris[i] : '';
        if (!isValidGalleryAssetUri(destUri)) {
          failedCount += 1;
          DiagLog.record('APP', 'VID_GALLERY invalid destUri=' + destUri);
          continue;
        }
        const copied: boolean = await VideoGalleryHelper.copyLocalFileToUri(chunk[i].filePath, destUri);
        if (copied) {
          savedCount += 1;
          lastUri = destUri;
          savedKeys.push(buildOfflineCacheKey(chunk[i].bvid, chunk[i].cid));
        } else {
          failedCount += 1;
        }
      }
    }

    const ok: boolean = savedCount > 0;
    return {
      ok: ok,
      canceled: !ok && canceled,
      authFailed: false,
      deferredBackground: false,
      savedCount: savedCount,
      failedCount: failedCount,
      savedKeys: savedKeys,
      assetUri: lastUri,
      message: buildGallerySaveSummaryText(savedCount, failedCount, !ok && canceled)
    };
  }

  /**
   * 结合 SaveButton 点击回调与自动降级弹窗的统一单条保存入口：
   * - CANCELED_BY_USER 时尊重用户取消，不再二次弹窗；
   * - SUCCESS 时优先走免弹窗 createAsset，若遇系统拦截/授权失效则自动降级走 showAssetsCreationDialog；
   * - 其他安全控件异常同样自动降级至 showAssetsCreationDialog。
   */
  static async saveSingleFromSaveButton(
    context: common.UIAbilityContext,
    target: VideoGalleryTarget,
    result: SaveButtonOnClickResult,
    error?: BusinessError<void>
  ): Promise<VideoGallerySaveResult> {
    if (result === SaveButtonOnClickResult.CANCELED_BY_USER) {
      return {
        ok: false,
        canceled: true,
        authFailed: false,
        deferredBackground: false,
        savedCount: 0,
        failedCount: 0,
        savedKeys: [],
        assetUri: '',
        message: buildGallerySaveSummaryText(0, 0, true)
      };
    }

    if (result === SaveButtonOnClickResult.SUCCESS) {
      const directRes: VideoGallerySaveResult =
        await VideoGalleryHelper.saveLocalVideoAfterSecurityClick(context, target);
      if (directRes.ok || !directRes.authFailed) {
        return directRes;
      }
    } else {
      DiagLog.record(
        'APP',
        'VID_GALLERY SaveButton fallback result=' + String(result) +
          ' code=' + String(error !== undefined ? error.code : '') +
          ' msg=' + String(error !== undefined ? error.message : '')
      );
    }
    return await VideoGalleryHelper.saveLocalVideosWithDialog(context, [target]);
  }

  /**
   * 调用鸿蒙系统 Share Kit 直接分享本地已缓存 MP4 视频文件（支持微信 / QQ / 华为分享等目标应用）。
   */
  static async shareLocalVideoFile(
    context: common.UIAbilityContext,
    filePath: string,
    title: string,
    ownerName: string
  ): Promise<boolean> {
    if (!VideoGalleryHelper.isLocalVideoReady(filePath)) {
      return false;
    }
    const shareUri: string = fileUri.getUriFromPath(filePath);
    const cleanTitle: string = title.trim() !== '' ? title.trim() : '哔哩哔哩缓存视频';
    const descText: string = ownerName.trim() !== ''
      ? ('UP主：' + ownerName.trim() + ' · BalaBala 离线缓存')
      : 'BalaBala 离线缓存视频';

    const utdCandidates: string[] = [
      utd.UniformDataType.MPEG4,
      utd.UniformDataType.VIDEO,
      utd.UniformDataType.FILE
    ];
    for (let i = 0; i < utdCandidates.length; i++) {
      try {
        const record: systemShare.SharedRecord = {
          utd: utdCandidates[i],
          uri: shareUri,
          title: cleanTitle,
          label: 'VIDEO',
          description: descText
        };
        const shareData: systemShare.SharedData = new systemShare.SharedData(record);
        const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
        await controller.show(context, {
          previewMode: systemShare.SharePreviewMode.DEFAULT,
          selectionMode: systemShare.SelectionMode.SINGLE
        });
        return true;
      } catch (err) {
        DiagLog.record('APP', 'VID_SHARE fail utd=' + utdCandidates[i] + ' err=' + String(err));
      }
    }
    return false;
  }
}
