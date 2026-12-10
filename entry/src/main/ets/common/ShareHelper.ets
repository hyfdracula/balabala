import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { systemShare } from '@kit.ShareKit';
import { AppCtx } from './AppCtx';
import { Format } from './Format';
import { Toast } from './Toast';

/**
 * 鸿蒙原生系统富媒体卡片分享封装（Share Kit）：
 * - 以 HYPERLINK UTD 携带标题、UP 主简介、封面压缩缩略图与 B 站原链唤起系统分享面板；
 * - 缩略图拉取限时 1.5s，超时或受限时无阻塞退化为无图链接卡片，系统面板异常时回退复制富文案。
 */
export class ShareHelper {
  private static async fetchThumbnailBytes(coverUrl: string): Promise<Uint8Array | undefined> {
    const cleanUrl: string = coverUrl.trim();
    if (cleanUrl === '' || (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      return undefined;
    }
    // 优先请求 B 站小尺寸缩略图，兼顾秒开与 ShareKit 缩略图体积上限
    const sizedUrl: string = cleanUrl.indexOf('@') >= 0
      ? cleanUrl
      : (cleanUrl + '@320w_200h_1c.jpg');
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(sizedUrl, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 1500,
        readTimeout: 1500,
        header: {
          'Referer': 'https://www.bilibili.com/',
          'User-Agent': 'Mozilla/5.0 (HarmonyOS) AppleWebKit/537.36'
        }
      });
      if (resp.responseCode !== 200 || !(resp.result instanceof ArrayBuffer)) {
        return undefined;
      }
      const rawBuf: ArrayBuffer = resp.result;
      if (rawBuf.byteLength <= 0) {
        return undefined;
      }
      let imgSrc: image.ImageSource | null = null;
      let packer: image.ImagePacker | null = null;
      try {
        imgSrc = image.createImageSource(rawBuf);
        packer = image.createImagePacker();
        const packed: ArrayBuffer = await packer.packToData(imgSrc, {
          format: 'image/jpeg',
          quality: 35
        });
        if (packed.byteLength > 0 && packed.byteLength <= 32768) {
          return new Uint8Array(packed);
        }
        const smaller: ArrayBuffer = await packer.packToData(imgSrc, {
          format: 'image/jpeg',
          quality: 18
        });
        if (smaller.byteLength > 0 && smaller.byteLength <= 32768) {
          return new Uint8Array(smaller);
        }
      } catch (_ie) {
        if (rawBuf.byteLength <= 32768) {
          return new Uint8Array(rawBuf);
        }
      } finally {
        if (packer !== null) {
          try {
            await packer.release();
          } catch (_pe) {
          }
        }
        if (imgSrc !== null) {
          try {
            await imgSrc.release();
          } catch (_se) {
          }
        }
      }
      return undefined;
    } catch (_e) {
      return undefined;
    } finally {
      try {
        req.destroy();
      } catch (_de) {
      }
    }
  }

  static async shareVideoCard(
    title: string,
    ownerName: string,
    url: string,
    coverUrl: string
  ): Promise<boolean> {
    const cleanUrl: string = url.trim();
    if (cleanUrl === '') {
      return false;
    }
    const cleanTitle: string = title.trim() !== '' ? title.trim() : cleanUrl;
    const descText: string = ownerName.trim() !== ''
      ? ('UP主：' + ownerName.trim() + ' · 哔哩哔哩')
      : '哔哩哔哩视频';
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      if (Format.copyText('【' + cleanTitle + '】' + cleanUrl)) {
        Toast.ok('已复制视频分享卡片文案');
      }
      return false;
    }
    try {
      const thumb: Uint8Array | undefined = await ShareHelper.fetchThumbnailBytes(coverUrl);
      const record: systemShare.SharedRecord = {
        utd: utd.UniformDataType.HYPERLINK,
        content: cleanUrl,
        title: cleanTitle,
        description: descText
      };
      if (thumb !== undefined && thumb.byteLength > 0) {
        record.thumbnail = thumb;
      }
      const shareData: systemShare.SharedData = new systemShare.SharedData(record);
      const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
      await controller.show(ctx, {
        previewMode: systemShare.SharePreviewMode.DEFAULT,
        selectionMode: systemShare.SelectionMode.SINGLE
      });
      return true;
    } catch (_e) {
      if (Format.copyText('【' + cleanTitle + '】' + cleanUrl)) {
        Toast.ok('系统分享暂不可用，已复制标题与链接');
      }
      return false;
    }
  }
}
