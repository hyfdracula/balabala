import { sensor } from '@kit.SensorServiceKit';
import { display } from '@kit.ArkUI';
import vrRender, { VrSessionHandle } from 'libvr_render.so';
import { DiagLog } from '../../common/DiagLog';
import { SafeArea } from '../../common/SafeArea';

export const VR_PROJ_SPHERE: number = 0;
export const VR_PROJ_PLANET: number = 1;
export const VR_PROJ_DUAL_EYE: number = 2;

export const VR_FOV_DEFAULT: number = 80;
export const VR_FOV_MIN: number = 45;
export const VR_FOV_MAX: number = 115;

const RAD_TO_DEG: number = 180 / Math.PI;
const GYRO_DEADZONE_RAD: number = 0.004;
const PITCH_LIMIT_DEG: number = 85;

export function vrProjectionLabel(mode: number): string {
  if (mode === VR_PROJ_PLANET) {
    return '小行星';
  }
  if (mode === VR_PROJ_DUAL_EYE) {
    return '双目VR';
  }
  return '360°全景';
}

export function normalizeYawDeg(deg: number): number {
  let y: number = deg % 360;
  if (y > 180) {
    y -= 360;
  } else if (y < -180) {
    y += 360;
  }
  return y;
}

export function clampPitchDeg(deg: number): number {
  if (!Number.isFinite(deg)) {
    return 0;
  }
  return Math.max(-PITCH_LIMIT_DEG, Math.min(PITCH_LIMIT_DEG, deg));
}

export function clampFovDeg(deg: number): number {
  if (!Number.isFinite(deg)) {
    return VR_FOV_DEFAULT;
  }
  return Math.max(VR_FOV_MIN, Math.min(VR_FOV_MAX, deg));
}

/**
 * 360° 全景 / VR 视频渲染与交互控制器：
 * - 封装原生 OpenGL ES + OH_NativeImage 零拷贝渲染会话；
 * - 支持单指自由拖曳环顾 + 惯性阻尼滑行、双指捏合调节 FOV 视场角、平滑视角回正；
 * - 支持陀螺仪（优先 GYROSCOPE 屏幕局部角速度积分，兼容躺姿/横竖屏；缺省自动降级 ROTATION_VECTOR 四元数增量）；
 * - 支持 360° 全景球面、小行星、双目 VR 分屏三种投影模式与水平镜像。
 */
export class VrController {
  private sessionId: number = 0;
  private displaySurfaceId: string = '';
  private videoSurfaceId: string = '';
  private yawDeg: number = 0;
  private pitchDeg: number = 0;
  private rollDeg: number = 0;
  private fovDeg: number = VR_FOV_DEFAULT;
  private projectionMode: number = VR_PROJ_SPHERE;
  private mirrored: boolean = false;
  private paused: boolean = false;

  // 触控与惯性状态
  private isDragging: boolean = false;
  private pinchBaseFov: number = VR_FOV_DEFAULT;
  private inertiaTimer: number = -1;
  private inertiaVyaw: number = 0;
  private inertiaVpitch: number = 0;
  private recenterTimer: number = -1;

  // 陀螺仪传感器状态
  private gyroWanted: boolean = true;
  private gyroListening: boolean = false;
  private activeSensorKind: string = ''; // 'gyro' | 'rotvec' | ''
  private lastGyroNs: number = 0;
  private hasPrevQuat: boolean = false;
  private prevQx: number = 0;
  private prevQy: number = 0;
  private prevQz: number = 0;
  private prevQw: number = 1;
  private cachedDisplayRot: number = 0;
  private lastDisplayRotCheckMs: number = 0;
  private gyroCb: ((data: sensor.GyroscopeResponse) => void) | null = null;
  private rotVecCb: ((data: sensor.RotationVectorResponse) => void) | null = null;

  private onCameraUpdateCb: ((yaw: number, pitch: number, fov: number) => void) | null = null;

  setOnCameraUpdate(cb: ((yaw: number, pitch: number, fov: number) => void) | null): void {
    this.onCameraUpdateCb = cb;
  }

  isAttached(): boolean {
    return this.sessionId > 0 && this.videoSurfaceId !== '';
  }

  getVideoSurfaceId(): string {
    return this.videoSurfaceId;
  }

  getDisplaySurfaceId(): string {
    return this.displaySurfaceId;
  }

  getYawDeg(): number {
    return this.yawDeg;
  }

  getPitchDeg(): number {
    return this.pitchDeg;
  }

  getFovDeg(): number {
    return this.fovDeg;
  }

  getProjectionMode(): number {
    return this.projectionMode;
  }

  isGyroEnabled(): boolean {
    return this.gyroWanted;
  }

  isGyroActive(): boolean {
    return this.gyroListening;
  }

  /** 将 XComponent 的 displaySurfaceId 绑定到原生 OpenGL ES VR 渲染器，返回供 AVPlayer 渲染的 videoSurfaceId */
  attachDisplaySurface(displaySurfaceId: string, widthPx: number, heightPx: number): string {
    if (displaySurfaceId === '') {
      return '';
    }
    if (this.sessionId > 0 && this.displaySurfaceId === displaySurfaceId && this.videoSurfaceId !== '') {
      this.resize(widthPx, heightPx);
      return this.videoSurfaceId;
    }
    this.detach();
    const safeW: number = Math.max(64, Math.round(Number.isFinite(widthPx) ? widthPx : 1080));
    const safeH: number = Math.max(64, Math.round(Number.isFinite(heightPx) ? heightPx : 608));
    try {
      const handle: VrSessionHandle = vrRender.createSession(displaySurfaceId, safeW, safeH);
      if (handle.sessionId > 0 && handle.videoSurfaceId !== '') {
        this.sessionId = handle.sessionId;
        this.displaySurfaceId = displaySurfaceId;
        this.videoSurfaceId = handle.videoSurfaceId;
        this.paused = false;
        this.refreshDisplayRotation(true);
        this.pushCameraToNative();
        if (this.gyroWanted) {
          this.startGyroInternal();
        }
        DiagLog.record('VR', 'attach ok sid=' + String(this.sessionId) + ' size=' + String(safeW) + 'x' + String(safeH));
        return this.videoSurfaceId;
      }
      DiagLog.record('VR', 'attach failed empty handle');
    } catch (err) {
      DiagLog.record('VR', 'attach exception=' + String(err));
    }
    return '';
  }

  resize(widthPx: number, heightPx: number): void {
    this.refreshDisplayRotation(true);
    if (this.sessionId <= 0) {
      return;
    }
    const safeW: number = Math.max(64, Math.round(Number.isFinite(widthPx) ? widthPx : 0));
    const safeH: number = Math.max(64, Math.round(Number.isFinite(heightPx) ? heightPx : 0));
    if (safeW < 64 || safeH < 64) {
      return;
    }
    try {
      vrRender.resizeSession(this.sessionId, safeW, safeH);
    } catch (_e) {
    }
  }

  setPaused(paused: boolean): void {
    this.paused = paused;
    if (paused) {
      this.stopInertia();
      this.stopRecenterAnim();
      this.stopGyroInternal();
    } else if (this.sessionId > 0 && this.gyroWanted) {
      this.refreshDisplayRotation(true);
      this.startGyroInternal();
    }
    if (this.sessionId > 0) {
      try {
        vrRender.setPaused(this.sessionId, paused);
      } catch (_e) {
      }
    }
  }

  detach(): void {
    this.stopInertia();
    this.stopRecenterAnim();
    this.stopGyroInternal();
    const sid: number = this.sessionId;
    this.sessionId = 0;
    this.displaySurfaceId = '';
    this.videoSurfaceId = '';
    if (sid > 0) {
      try {
        vrRender.destroySession(sid);
        DiagLog.record('VR', 'detach ok sid=' + String(sid));
      } catch (err) {
        DiagLog.record('VR', 'detach err=' + String(err));
      }
    }
  }

  resetCameraState(keepProjection: boolean = false): void {
    this.stopInertia();
    this.stopRecenterAnim();
    this.yawDeg = 0;
    this.pitchDeg = 0;
    this.rollDeg = 0;
    this.fovDeg = VR_FOV_DEFAULT;
    if (!keepProjection) {
      this.projectionMode = VR_PROJ_SPHERE;
    }
    this.pushCameraToNative();
  }

  setProjectionMode(mode: number): void {
    const safe: number = (mode === VR_PROJ_PLANET || mode === VR_PROJ_DUAL_EYE) ? mode : VR_PROJ_SPHERE;
    this.projectionMode = safe;
    this.pushCameraToNative();
  }

  cycleProjectionMode(): number {
    const next: number = (this.projectionMode + 1) % 3;
    this.setProjectionMode(next);
    return next;
  }

  setMirrored(mirrored: boolean): void {
    if (this.mirrored !== mirrored) {
      this.mirrored = mirrored;
      this.pushCameraToNative();
    }
  }

  setGyroEnabled(enabled: boolean): boolean {
    this.gyroWanted = enabled;
    if (!enabled) {
      this.stopGyroInternal();
      return false;
    }
    if (this.sessionId > 0 && !this.paused) {
      return this.startGyroInternal();
    }
    return true;
  }

  /** 开始单指拖曳：中断惯性与回正动画 */
  onDragStart(): void {
    this.isDragging = true;
    this.stopInertia();
    this.stopRecenterAnim();
  }

  /** 按屏幕像素/vp增量旋转视角（与当前 FOV 比例 1:1 贴手跟滑） */
  onDragDelta(dxVp: number, dyVp: number, stageW: number, stageH: number, allowPitch: boolean = true): void {
    if (!Number.isFinite(dxVp) || !Number.isFinite(dyVp)) {
      return;
    }
    const refSpan: number = Math.max(240, Math.min(stageW > 1 ? stageW : 390, stageH > 1 ? stageH : 220));
    const degPerVp: number = (this.fovDeg / refSpan) * 1.15;
    this.yawDeg = normalizeYawDeg(this.yawDeg - dxVp * degPerVp);
    if (allowPitch) {
      this.pitchDeg = clampPitchDeg(this.pitchDeg + dyVp * degPerVp);
    }
    this.pushCameraToNative();
  }

  /** 抬手时启动平滑惯性阻尼滑行 */
  onDragEnd(vxVpPerSec: number, vyVpPerSec: number, stageW: number, stageH: number, allowPitch: boolean = true): void {
    this.isDragging = false;
    const refSpan: number = Math.max(240, Math.min(stageW > 1 ? stageW : 390, stageH > 1 ? stageH : 220));
    const degPerVp: number = (this.fovDeg / refSpan) * 1.15;
    // 转换为每 16ms 帧的角速度，并限制最大惯性速度避免眩晕
    const maxStep: number = 4.2;
    const rawVyaw: number = Number.isFinite(vxVpPerSec) ? (-vxVpPerSec * degPerVp * 0.016) : 0;
    const rawVpitch: number = (allowPitch && Number.isFinite(vyVpPerSec)) ? (vyVpPerSec * degPerVp * 0.016) : 0;
    this.inertiaVyaw = Math.max(-maxStep, Math.min(maxStep, rawVyaw));
    this.inertiaVpitch = Math.max(-maxStep, Math.min(maxStep, rawVpitch));
    if (Math.abs(this.inertiaVyaw) < 0.14 && Math.abs(this.inertiaVpitch) < 0.14) {
      this.inertiaVyaw = 0;
      this.inertiaVpitch = 0;
      return;
    }
    this.stopInertia();
    this.inertiaTimer = setInterval(() => {
      if (this.paused || this.isDragging || this.sessionId <= 0) {
        this.stopInertia();
        return;
      }
      this.yawDeg = normalizeYawDeg(this.yawDeg + this.inertiaVyaw);
      this.pitchDeg = clampPitchDeg(this.pitchDeg + this.inertiaVpitch);
      this.inertiaVyaw *= 0.90;
      this.inertiaVpitch *= 0.90;
      this.pushCameraToNative();
      if (Math.abs(this.inertiaVyaw) < 0.06 && Math.abs(this.inertiaVpitch) < 0.06) {
        this.stopInertia();
      }
    }, 16);
  }

  onDragCancel(): void {
    this.isDragging = false;
    this.stopInertia();
  }

  onPinchStart(): void {
    this.stopInertia();
    this.stopRecenterAnim();
    this.pinchBaseFov = this.fovDeg;
  }

  /** 双指捏合调节 3D 视场角（放大 = 缩小 FOV 拉近镜头；缩小 = 增大 FOV 广角视野） */
  onPinchUpdate(scale: number): number {
    if (!Number.isFinite(scale) || scale <= 0.05) {
      return this.fovDeg;
    }
    this.fovDeg = clampFovDeg(this.pinchBaseFov / scale);
    this.pushCameraToNative();
    return this.fovDeg;
  }

  /** 平滑缓动回正视角至正前方（最短路径收敛，零眩晕） */
  recenterAnimated(): void {
    this.stopInertia();
    this.stopRecenterAnim();
    const startYaw: number = normalizeYawDeg(this.yawDeg);
    const startPitch: number = this.pitchDeg;
    const startFov: number = this.fovDeg;
    if (Math.abs(startYaw) < 0.5 && Math.abs(startPitch) < 0.5 && Math.abs(startFov - VR_FOV_DEFAULT) < 0.5) {
      this.yawDeg = 0;
      this.pitchDeg = 0;
      this.fovDeg = VR_FOV_DEFAULT;
      this.pushCameraToNative();
      return;
    }
    const startTs: number = Date.now();
    const durMs: number = 280;
    this.recenterTimer = setInterval(() => {
      if (this.paused || this.isDragging || this.sessionId <= 0) {
        this.stopRecenterAnim();
        return;
      }
      const t: number = Math.min(1, (Date.now() - startTs) / durMs);
      const ease: number = 1 - Math.pow(1 - t, 3);
      this.yawDeg = normalizeYawDeg(startYaw * (1 - ease));
      this.pitchDeg = clampPitchDeg(startPitch * (1 - ease));
      this.fovDeg = clampFovDeg(startFov + (VR_FOV_DEFAULT - startFov) * ease);
      this.pushCameraToNative();
      if (t >= 1) {
        this.yawDeg = 0;
        this.pitchDeg = 0;
        this.fovDeg = VR_FOV_DEFAULT;
        this.pushCameraToNative();
        this.stopRecenterAnim();
      }
    }, 16);
  }

  private stopInertia(): void {
    if (this.inertiaTimer >= 0) {
      clearInterval(this.inertiaTimer);
      this.inertiaTimer = -1;
    }
    this.inertiaVyaw = 0;
    this.inertiaVpitch = 0;
  }

  private stopRecenterAnim(): void {
    if (this.recenterTimer >= 0) {
      clearInterval(this.recenterTimer);
      this.recenterTimer = -1;
    }
  }

  private pushCameraToNative(): void {
    if (this.sessionId > 0) {
      try {
        vrRender.setCamera(
          this.sessionId,
          this.yawDeg,
          this.pitchDeg,
          this.rollDeg,
          this.fovDeg,
          this.projectionMode,
          this.mirrored
        );
      } catch (_e) {
      }
    }
    if (this.onCameraUpdateCb !== null) {
      this.onCameraUpdateCb(this.yawDeg, this.pitchDeg, this.fovDeg);
    }
  }

  private refreshDisplayRotation(force: boolean = false): number {
    const now: number = Date.now();
    if (!force && (now - this.lastDisplayRotCheckMs) < 500) {
      return this.cachedDisplayRot;
    }
    this.lastDisplayRotCheckMs = now;
    try {
      const d: display.Display = SafeArea.currentWindowDisplay();
      const rot: number = d.rotation;
      if (rot === 0 || rot === 1 || rot === 2 || rot === 3) {
        this.cachedDisplayRot = rot;
      }
    } catch (_e) {
    }
    return this.cachedDisplayRot;
  }

  /** 将设备坐标系下的增量角位移 (rx, ry rad) 按屏幕当前旋转方向映射为镜头 (dYawDeg, dPitchDeg) */
  private applyDeviceAngularDelta(rxRad: number, ryRad: number): void {
    if (this.isDragging || this.paused || this.sessionId <= 0) {
      return;
    }
    const rot: number = this.refreshDisplayRotation(false);
    let dYawRad: number = 0;
    let dPitchRad: number = 0;
    if (rot === 1) {
      // 横屏（听筒在左，显示顺时针 90°）：screenUp = +X_hw, screenRight = -Y_hw
      dYawRad = -rxRad;
      dPitchRad = -ryRad;
    } else if (rot === 2) {
      // 倒置竖屏 180°：screenUp = -Y_hw, screenRight = -X_hw
      dYawRad = ryRad;
      dPitchRad = -rxRad;
    } else if (rot === 3) {
      // 反向横屏（听筒在右，显示顺时针 270°）：screenUp = -X_hw, screenRight = +Y_hw
      dYawRad = rxRad;
      dPitchRad = ryRad;
    } else {
      // 标准竖屏 0°：screenUp = +Y_hw, screenRight = +X_hw
      dYawRad = -ryRad;
      dPitchRad = rxRad;
    }
    if (Math.abs(dYawRad) < 0.00005 && Math.abs(dPitchRad) < 0.00005) {
      return;
    }
    this.stopRecenterAnim();
    this.yawDeg = normalizeYawDeg(this.yawDeg + dYawRad * RAD_TO_DEG);
    this.pitchDeg = clampPitchDeg(this.pitchDeg + dPitchRad * RAD_TO_DEG);
    this.pushCameraToNative();
  }

  private startGyroInternal(): boolean {
    if (this.gyroListening) {
      return true;
    }
    this.lastGyroNs = 0;
    this.hasPrevQuat = false;

    // 优先订阅 GYROSCOPE 屏幕局部角速度（无磁力计干扰、躺卧与任意握持姿态均自然直观）
    try {
      const cb = (data: sensor.GyroscopeResponse): void => {
        if (!this.gyroListening || this.paused) {
          return;
        }
        const ts: number = data.timestamp;
        if (this.lastGyroNs <= 0 || ts <= this.lastGyroNs) {
          this.lastGyroNs = ts;
          return;
        }
        const dtSec: number = (ts - this.lastGyroNs) * 1e-9;
        this.lastGyroNs = ts;
        if (dtSec <= 0 || dtSec > 0.12) {
          return;
        }
        const wx: number = Math.abs(data.x) > GYRO_DEADZONE_RAD ? data.x : 0;
        const wy: number = Math.abs(data.y) > GYRO_DEADZONE_RAD ? data.y : 0;
        if (wx === 0 && wy === 0) {
          return;
        }
        this.applyDeviceAngularDelta(wx * dtSec, wy * dtSec);
      };
      sensor.on(sensor.SensorId.GYROSCOPE, cb, { interval: 20000000 });
      this.gyroCb = cb;
      this.gyroListening = true;
      this.activeSensorKind = 'gyro';
      DiagLog.record('VR', 'gyro started (GYROSCOPE)');
      return true;
    } catch (err) {
      DiagLog.record('VR', 'GYROSCOPE unavailable, try ROTATION_VECTOR: ' + String(err));
    }

    // 降级订阅 ROTATION_VECTOR 四元数增量（兼容无独立陀螺仪权限或仅开放融合姿态传感器的机型）
    try {
      const rcb = (data: sensor.RotationVectorResponse): void => {
        if (!this.gyroListening || this.paused) {
          return;
        }
        const qx: number = data.x;
        const qy: number = data.y;
        const qz: number = data.z;
        const qw: number = data.w;
        const norm: number = Math.sqrt(qx * qx + qy * qy + qz * qz + qw * qw);
        if (!Number.isFinite(norm) || norm < 0.01) {
          return;
        }
        const nx: number = qx / norm;
        const ny: number = qy / norm;
        const nz: number = qz / norm;
        const nw: number = qw / norm;
        if (!this.hasPrevQuat) {
          this.prevQx = nx;
          this.prevQy = ny;
          this.prevQz = nz;
          this.prevQw = nw;
          this.hasPrevQuat = true;
          return;
        }
        // 设备局部坐标系下的相对增量四元数 q_local = conj(q_prev) * q_curr
        const dx: number = this.prevQw * nx - this.prevQx * nw - this.prevQy * nz + this.prevQz * ny;
        const dy: number = this.prevQw * ny + this.prevQx * nz - this.prevQy * nw - this.prevQz * nx;
        const dw: number = this.prevQw * nw + this.prevQx * nx + this.prevQy * ny + this.prevQz * nz;
        this.prevQx = nx;
        this.prevQy = ny;
        this.prevQz = nz;
        this.prevQw = nw;
        const sign: number = dw < 0 ? -1 : 1;
        const rxRad: number = 2 * dx * sign;
        const ryRad: number = 2 * dy * sign;
        if (Math.abs(rxRad) > 0.35 || Math.abs(ryRad) > 0.35) {
          return;
        }
        const fx: number = Math.abs(rxRad) > 0.0005 ? rxRad : 0;
        const fy: number = Math.abs(ryRad) > 0.0005 ? ryRad : 0;
        this.applyDeviceAngularDelta(fx, fy);
      };
      sensor.on(sensor.SensorId.ROTATION_VECTOR, rcb, { interval: 20000000 });
      this.rotVecCb = rcb;
      this.gyroListening = true;
      this.activeSensorKind = 'rotvec';
      DiagLog.record('VR', 'gyro started (ROTATION_VECTOR)');
      return true;
    } catch (err2) {
      DiagLog.record('VR', 'ROTATION_VECTOR unavailable: ' + String(err2));
    }

    this.gyroListening = false;
    this.activeSensorKind = '';
    return false;
  }

  private stopGyroInternal(): void {
    if (!this.gyroListening) {
      return;
    }
    const kind: string = this.activeSensorKind;
    this.gyroListening = false;
    this.activeSensorKind = '';
    this.lastGyroNs = 0;
    this.hasPrevQuat = false;
    if (kind === 'gyro' && this.gyroCb !== null) {
      try {
        sensor.off(sensor.SensorId.GYROSCOPE, this.gyroCb);
      } catch (_e) {
      }
      this.gyroCb = null;
    } else if (kind === 'rotvec' && this.rotVecCb !== null) {
      try {
        sensor.off(sensor.SensorId.ROTATION_VECTOR, this.rotVecCb);
      } catch (_e) {
      }
      this.rotVecCb = null;
    }
  }
}
