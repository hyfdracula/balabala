export type GravityOrientation = 'portrait' | 'portrait_inverted' | 'landscape' | 'landscape_inverted';

/** 手机自然竖屏坐标系。平放、无效样本及两个方向之间的过渡区不触发旋转。 */
export function detectGravityOrientation(gx: number, gy: number, gz: number): GravityOrientation | '' {
  if (!Number.isFinite(gx) || !Number.isFinite(gy) || !Number.isFinite(gz) ||
    (gx === 0 && gy === 0) || (gx * gx + gy * gy) * 3 < gz * gz) {
    return '';
  }
  const rawDeg: number = 90 - Math.round(Math.atan2(gy, -gx) / Math.PI * 180);
  const deg: number = ((rawDeg % 360) + 360) % 360;
  if (deg <= 30 || deg >= 330) { return 'portrait'; }
  if (deg >= 60 && deg <= 120) { return 'landscape_inverted'; }
  if (deg >= 150 && deg <= 210) { return 'portrait_inverted'; }
  if (deg >= 240 && deg <= 300) { return 'landscape'; }
  return '';
}
