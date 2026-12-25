import { AVVolumePanel } from '@kit.AudioKit';

/**
 * 隔离在独立 `@Observed` + `@Component` 内的系统音量面板状态与宿主：
 * - 高频更新 `level` 仅局部刷新本 0x0 组件，避免触发 2 万行 `PlayerPage` 整树重排；
 * - 鸿蒙 `AVVolumePanel({ volumeParameter: { position: { x: -1, y: -1 } } })` 挂载期间，
 *   系统 `AVVolumeExtension` 会经 `KeySubscriberHandler` 接管物理音量键并以 `updateUi=0` 下发，
 *   导致系统原生侧边音量条（`SCBVolumePanel`）完全不出现；因此仅在右滑调音量或键盘调音量期间按需挂载，
 *   同步确认后即卸载归还物理音量键原生面板，配合中段自愈推齐与单调流内增益保证滑动跟手。
 */
@Observed
export class PlayerVolumePanelModel {
  mounted: boolean = false;
  level: number = 7;

  mountAt(level: number): void {
    this.level = level;
    if (!this.mounted) {
      this.mounted = true;
    }
  }

  setLevel(level: number): void {
    if (this.level !== level) {
      this.level = level;
    }
  }

  unmount(): void {
    if (this.mounted) {
      this.mounted = false;
    }
  }
}

@Component
export struct PlayerVolumePanelHost {
  @ObjectLink model: PlayerVolumePanelModel;

  build() {
    if (this.model.mounted) {
      AVVolumePanel({
        volumeLevel: this.model.level,
        volumeParameter: {
          position: { x: -1, y: -1 }
        }
      })
        .width(0)
        .height(0)
        .hitTestBehavior(HitTestMode.None)
    }
  }
}
