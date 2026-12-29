import { image } from '@kit.ImageKit';

export const SURFACE_SNAP_DEFAULT_MAX_DIM_PX: number = 720;

/** 安全释放 PixelMap，屏蔽重复释放或跨上下文异常。 */
export function releaseSurfaceSnapSafely(pm: image.PixelMap | null | undefined): void {
  if (pm === null || pm === undefined) {
    return;
  }
  try {
    void pm.release().catch(() => {});
  } catch (_e) {
  }
}

/**
 * 带超时上限的异步 Surface 实时帧捕获并等比降采样（默认 <=720px）：
 * - 供播放页一镜到底退场柔溶（prepareHeroPopVisualsAsync）与页内返回上一视频滑出（popVideoHistory）共用；
 * - 避免主线程同步回读或上传 8~33MB 原图纹理导致动画第 0 帧掉帧；超限或过期自动回收 PixelMap 零泄漏。
 */
export async function captureDownscaledSurfaceSnapAsync(
  surfaceId: string,
  deadlineMs: number,
  isStillValid: () => boolean,
  maxDimPx: number = SURFACE_SNAP_DEFAULT_MAX_DIM_PX
): Promise<image.PixelMap | null> {
  if (surfaceId === '' || deadlineMs <= 0 || !isStillValid()) {
    return null;
  }
  let settled: boolean = false;
  let timerId: number = -1;
  const safeMaxDim: number = Number.isFinite(maxDimPx) && maxDimPx >= 120 ? Math.floor(maxDimPx) : SURFACE_SNAP_DEFAULT_MAX_DIM_PX;

  const snapTask: Promise<image.PixelMap | null> = image.createPixelMapFromSurface(surfaceId)
    .then(async (pm: image.PixelMap): Promise<image.PixelMap | null> => {
      if (settled || !isStillValid()) {
        releaseSurfaceSnapSafely(pm);
        return null;
      }
      try {
        const info: image.ImageInfo = pm.getImageInfoSync();
        const maxDim: number = Math.max(info.size.width, info.size.height);
        if (maxDim > safeMaxDim) {
          const ratio: number = safeMaxDim / maxDim;
          await pm.scale(ratio, ratio);
        }
      } catch (_sc) {
      }
      if (settled || !isStillValid()) {
        releaseSurfaceSnapSafely(pm);
        return null;
      }
      return pm;
    })
    .catch((): image.PixelMap | null => null);

  const timeoutTask: Promise<image.PixelMap | null> = new Promise<image.PixelMap | null>((resolve) => {
    timerId = setTimeout(() => {
      timerId = -1;
      resolve(null);
    }, deadlineMs);
  });

  const captured: image.PixelMap | null = await Promise.race([snapTask, timeoutTask]);
  settled = true;
  if (timerId >= 0) {
    clearTimeout(timerId);
    timerId = -1;
  }
  if (!isStillValid()) {
    releaseSurfaceSnapSafely(captured);
    return null;
  }
  return captured;
}
