import { AVCastPicker, AVCastPickerStyle } from '@kit.AVSessionKit';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { CastManager, CastStateSnapshot } from '../../core/cast/CastManager';
import { CastDevice } from '../../core/cast/DlnaCastClient';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SeekHapticTracker } from './PlayerGestureEngine';
import { playerClampSliderValueMs, shouldAcceptSimpleSliderEnd } from './PlayerSliderClockRules';
import { SystemCastPickerCardView } from './PlayerWidgets';

const EMPTY_CAST_STATE: CastStateSnapshot = {
  scanning: false,
  connectingDeviceId: '',
  devices: [],
  activeDeviceName: '',
  protocol: 'none',
  supportsDanmaku: false,
  playing: false,
  positionSec: 0,
  durationSec: 0,
  volume: 50,
  danmakuOn: true,
  statusText: '',
  lanIp: ''
};

/** 播放页投屏面板（DLNA / 云视听小电视 NVA / 华为系统 AVCastPicker / 手动 IP 添加） */
@Component
export struct PlayerCastSheetView {
  @Prop castState: CastStateSnapshot = EMPTY_CAST_STATE;
  @Prop castSessionReady: boolean = false;
  @Prop castManualIp: string = '';
  onManualIpChange: (v: string) => void = () => {};
  onExitRemoteCast: () => void = () => {};
  onSelectDevice: (dev: CastDevice) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private castSliderDragging: boolean = false;
  private readonly castSeekHaptics: SeekHapticTracker = new SeekHapticTracker();

  aboutToDisappear(): void {
    this.castSeekHaptics.reset();
  }

  @Builder
  private systemPickerCardBuilder() {
    SystemCastPickerCardView()
  }

  build() {
    Column({ space: 14 }) {
      // 1. 正在投屏时的遥控面板（播放/暂停/进度/音量/云视听小电视弹幕/断开）
      if (this.castState.protocol !== 'none' && this.castState.activeDeviceName !== '') {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.TV_tv_fill'))
              .fontSize(20)
              .fontColor([Tokens.accent])
            Column({ space: 2 }) {
              Text(this.castState.activeDeviceName)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.castState.statusText)
                .fontSize(11)
                .fontColor(Tokens.accent)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text('退出投屏')
              .id('cast_exit_btn')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.err)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                this.onExitRemoteCast();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.castState.durationSec > 0) {
            Row({ space: 8 }) {
              Text(Format.duration(this.castState.positionSec))
                .fontSize(11)
                .fontColor(Tokens.dim2)
              Slider({
                value: playerClampSliderValueMs(this.castState.positionSec, this.castState.durationSec, 1),
                min: 0,
                max: Math.max(1, this.castState.durationSec),
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .onChange((val: number, mode: SliderChangeMode) => {
                  const durMs: number = Math.max(0, this.castState.durationSec * 1000);
                  const valMs: number = Math.max(0, val * 1000);
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    if (mode === SliderChangeMode.Begin || !this.castSliderDragging) {
                      this.castSeekHaptics.begin(valMs, durMs, durMs);
                    } else {
                      const seekCfg: AppSettings = PrefsStore.settings();
                      if (this.castSeekHaptics.update(valMs, Date.now(), seekCfg.haptics, seekCfg.seekHaptics)) {
                        Haptics.tick();
                      }
                    }
                    this.castSliderDragging = true;
                  } else {
                    const wasDragging: boolean = this.castSliderDragging;
                    this.castSliderDragging = false;
                    this.castSeekHaptics.reset();
                    if (mode === SliderChangeMode.End && !shouldAcceptSimpleSliderEnd(wasDragging)) {
                      return;
                    }
                    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      void CastManager.shared().seekToSec(val);
                    }
                  }
                })
              Text(Format.duration(this.castState.durationSec))
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          Row({ space: 8 }) {
            Text(this.castState.playing ? '暂停' : '播放')
              .id('cast_play_pause_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .padding({ top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                Haptics.tap();
                void CastManager.shared().togglePlayPause();
              })

            Text('音量 -')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                Haptics.tick();
                void CastManager.shared().adjustVolume(-10);
              })

            Text('音量 +')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                Haptics.tick();
                void CastManager.shared().adjustVolume(10);
              })

            if (this.castState.supportsDanmaku || this.castState.protocol === 'nirvana' || this.castState.protocol === 'nva') {
              Text(this.castState.danmakuOn ? '弹幕开' : '弹幕关')
                .id('cast_danmaku_toggle_btn')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.castState.danmakuOn ? Tokens.accent : Tokens.dim)
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.castState.danmakuOn ? Tokens.accentSoft : Tokens.surface)
                .onClick(() => {
                  Haptics.tick();
                  void CastManager.shared().toggleTvDanmaku();
                })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.accentTintCard)
        .border({ width: 1, color: Tokens.accentTintBorder })
      }

      // 2. 华为系统投播入口
      if (this.castSessionReady) {
        AVCastPicker({
          sessionType: 'video',
          pickerStyle: AVCastPickerStyle.STYLE_PANEL,
          normalColor: Tokens.accent,
          activeColor: Tokens.accent,
          customPicker: () => this.systemPickerCardBuilder()
        })
          .width('100%')
          .height(60)
      } else {
        Row() {
          SystemCastPickerCardView()
        }
        .width('100%')
        .height(60)
        .opacity(0.75)
      }

      // 3. 局域网设备列表（自动识别云视听小电视 + 标准 DLNA 电视）
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('局域网设备')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          if (this.castState.lanIp !== '') {
            Text('本机 ' + this.castState.lanIp)
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          Blank()
          Text(this.castState.scanning ? '扫描中...' : '刷新')
            .id('cast_scan_refresh_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tap();
              void CastManager.shared().scanDevices();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('云视听小电视请在下方选择，自动走官方通道并支持弹幕')
          .id('cast_bilitv_hint')
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .width('100%')

        if (this.castState.scanning && this.castState.devices.length === 0) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(Tokens.accent)
            Text('正在搜索电视设备...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
          }
          .width('100%')
          .padding({ top: 14, bottom: 14 })
          .justifyContent(FlexAlign.Center)
        } else if (this.castState.devices.length === 0) {
          Text(this.castState.statusText !== '' ? this.castState.statusText : '未发现设备，请确保手机与电视在同一 Wi-Fi')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .width('100%')
            .padding({ top: 8, bottom: 8 })
        } else {
          if (this.castState.protocol === 'none' && this.castState.statusText !== '') {
            Text(this.castState.statusText)
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ bottom: 2 })
          }
          ForEach(this.castState.devices, (dev: CastDevice) => {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.TV_tv'))
                  .fontSize(18)
                  .fontColor([dev.isBiliTv ? Tokens.accent : Tokens.fg])
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor(dev.isBiliTv ? Tokens.accentSoft : Tokens.surface)

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(dev.name)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(dev.hasNirvanaService === true ? '官方通道 · 弹幕' : (dev.isBiliTv ? '云视听小电视' : 'DLNA'))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(dev.isBiliTv ? Tokens.accentInk : Tokens.dim)
                    .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(dev.isBiliTv ? Tokens.accent : Tokens.surface)
                }
                Text(dev.host + (dev.hasNirvanaService === true
                  ? ' · 云视听小电视'
                  : (dev.modelName !== '' ? (' · ' + dev.modelName) : '')))
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.castState.connectingDeviceId === dev.id ? '连接中...' : '投屏')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              this.onSelectDevice(dev);
            })
          }, (dev: CastDevice) => dev.id + '_' + dev.host + '_' +
            (dev.hasNirvanaService === true ? 'n' : (dev.isBiliTv ? 'b' : 'd')) + '_' +
            (this.castState.connectingDeviceId === dev.id ? '1' : '0'))
        }
      }
      .width('100%')

      // 4. 手动输入电视 IP + 复制投屏诊断日志
      Row({ space: 8 }) {
        TextInput({ text: this.castManualIp, placeholder: '输入电视 IP（如 192.168.1.8 或 IP:端口）' })
          .id('cast_manual_ip_input')
          .layoutWeight(1)
          .height(36)
          .fontSize(12.5)
          .placeholderFont({ size: 12 })
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.onManualIpChange(v); })
        Text('添加')
          .id('cast_manual_ip_add_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            const ip: string = this.castManualIp.trim();
            if (ip === '') {
              return;
            }
            Haptics.tap();
            void CastManager.shared().addManualDevice(ip).then(() => {
              this.onManualIpChange('');
              Toast.ok('已添加设备，点击即可投屏');
            });
          })
      }
      .width('100%')

      Row() {
        Text('复制投屏诊断日志')
          .id('cast_copy_diag_btn')
          .fontSize(11.5)
          .fontColor(Tokens.dim2)
          .padding({ top: 4, bottom: 4 })
          .onClick(() => {
            const logs: string = CastManager.shared().getDiagnosticLogs();
            if (Format.copyText(logs !== '' ? logs : '暂无投屏日志')) {
              Haptics.tick();
              Toast.ok('已复制投屏诊断日志');
            }
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}
