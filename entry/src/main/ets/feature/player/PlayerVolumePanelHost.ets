import { AVVolumePanel } from '@kit.AudioKit';

/**
 * 隔离在独立 `@Observed` + `@Component` 内的系统音量面板状态与宿主：
 * - 高频更新 `level` 仅局部刷新本 0x0 组件，避免触发 2 万行 `PlayerPage` 整树重排；
 * - 跟随播放页前台可见生命周期预热常驻，彻底消除 `AVVolumePanel` 跨进程 `UIExtension` 约 400~550ms 冷启动丢包窗；
 * - 离页/退后台时立刻卸载释放远端扩展会话。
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
