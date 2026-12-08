import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { SponsorSegment } from '../../common/Types';
import {
  SPONSOR_SUBMIT_CATEGORIES,
  SponsorCategoryMeta
} from '../../core/api/SponsorBlockApi';

function formatPreciseSec(sec: number): string {
  if (!Number.isFinite(sec) || sec < 0) {
    return '--:--';
  }
  const totalTenths: number = Math.round(sec * 10);
  const tenths: number = totalTenths % 10;
  const totalWhole: number = Math.floor(totalTenths / 10);
  const s: number = totalWhole % 60;
  const totalMin: number = Math.floor(totalWhole / 60);
  const m: number = totalMin % 60;
  const h: number = Math.floor(totalMin / 60);
  const sStr: string = (s < 10 ? '0' : '') + String(s) + '.' + String(tenths);
  const mStr: string = (m < 10 ? '0' : '') + String(m);
  if (h > 0) {
    return String(h) + ':' + mStr + ':' + sStr;
  }
  return mStr + ':' + sStr;
}

function parseTimeTextToSec(raw: string): number {
  const clean: string = raw.trim().replace(/：/g, ':');
  if (clean === '') {
    return -1;
  }
  if (clean.indexOf(':') < 0) {
    const n: number = Number(clean);
    return Number.isFinite(n) && n >= 0 ? Math.round(n * 10) / 10 : -1;
  }
  const parts: string[] = clean.split(':');
  if (parts.length === 2) {
    const m: number = Number(parts[0]);
    const s: number = Number(parts[1]);
    if (Number.isFinite(m) && Number.isFinite(s) && m >= 0 && s >= 0 && s < 60) {
      return Math.round((m * 60 + s) * 10) / 10;
    }
    return -1;
  }
  if (parts.length === 3) {
    const h: number = Number(parts[0]);
    const m: number = Number(parts[1]);
    const s: number = Number(parts[2]);
    if (Number.isFinite(h) && Number.isFinite(m) && Number.isFinite(s) && h >= 0 && m >= 0 && m < 60 && s >= 0 && s < 60) {
      return Math.round((h * 3600 + m * 60 + s) * 10) / 10;
    }
    return -1;
  }
  return -1;
}

/**
 * 播放页小电视空降助手浮层（支持自主标记起止时间提交片段、微调预览及对当前视频已有片段投票）。
 */
@Component
export struct PlayerSponsorSheetView {
  @Prop bvid: string = '';
  @Prop cid: number = 0;
  @Prop currentMs: number = 0;
  @Prop durationMs: number = 0;
  @Prop draftStartSec: number = -1;
  @Prop draftEndSec: number = -1;
  @Prop draftCategory: string = 'sponsor';
  @Prop draftActionType: string = 'skip';
  @Prop submitting: boolean = false;
  @Prop votingUuid: string = '';
  @Prop segments: SponsorSegment[] = [];

  onSetStartSec: (sec: number) => void = () => {};
  onSetEndSec: (sec: number) => void = () => {};
  onSelectCategory: (cat: string) => void = () => {};
  onSelectActionType: (act: string) => void = () => {};
  onClearDraft: () => void = () => {};
  onSubmit: () => void = () => {};
  onSeekToSec: (sec: number) => void = () => {};
  onVoteSegment: (uuid: string, voteType: number) => void = () => {};
  onKeepWatching: () => void = () => {};
  onOpenSettings: () => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private manualInputOpen: boolean = false;
  @State private manualStartText: string = '';
  @State private manualEndText: string = '';

  private currentSec(): number {
    return Math.round(Math.max(0, this.currentMs) / 100) / 10;
  }

  private durationSec(): number {
    return Math.max(0, this.durationMs / 1000);
  }

  private clampSec(sec: number): number {
    const dur: number = this.durationSec();
    const floored: number = Math.max(0, Math.round(sec * 10) / 10);
    return dur > 0 ? Math.min(Math.round(dur * 10) / 10, floored) : floored;
  }

  private adjustStart(delta: number): void {
    const base: number = this.draftStartSec >= 0 ? this.draftStartSec : this.currentSec();
    Haptics.tick();
    this.onSetStartSec(this.clampSec(base + delta));
  }

  private adjustEnd(delta: number): void {
    const base: number = this.draftEndSec >= 0 ? this.draftEndSec : this.currentSec();
    Haptics.tick();
    this.onSetEndSec(this.clampSec(base + delta));
  }

  private isRangeValid(): boolean {
    return this.draftStartSec >= 0 && this.draftEndSec >= 0 && (this.draftEndSec - this.draftStartSec) >= 0.5;
  }

  private rangeHintText(): string {
    if (this.draftStartSec < 0 && this.draftEndSec < 0) {
      return '请先在广告/片段开始处点「设为当前」，结束后再标记终点';
    }
    if (this.draftStartSec >= 0 && this.draftEndSec < 0) {
      return '已标记起点 ' + formatPreciseSec(this.draftStartSec) + '，可点「继续观看」待片段结束再标终点';
    }
    if (this.draftStartSec < 0 && this.draftEndSec >= 0) {
      return '已标记终点 ' + formatPreciseSec(this.draftEndSec) + '，请补充起点时间';
    }
    const span: number = Math.round((this.draftEndSec - this.draftStartSec) * 10) / 10;
    if (span < 0.5) {
      return '终点时间需晚于起点至少 0.5 秒';
    }
    return '待提交区间：' + formatPreciseSec(this.draftStartSec) + ' → ' + formatPreciseSec(this.draftEndSec) + '（共 ' + span.toFixed(1) + ' 秒）';
  }

  private applyManualInputs(): void {
    let applied: boolean = false;
    if (this.manualStartText.trim() !== '') {
      const s: number = parseTimeTextToSec(this.manualStartText);
      if (s < 0) {
        Toast.err('起点格式有误，支持如 01:23 或 83.5');
        return;
      }
      this.onSetStartSec(this.clampSec(s));
      applied = true;
    }
    if (this.manualEndText.trim() !== '') {
      const e: number = parseTimeTextToSec(this.manualEndText);
      if (e < 0) {
        Toast.err('终点格式有误，支持如 01:58 或 118.0');
        return;
      }
      this.onSetEndSec(this.clampSec(e));
      applied = true;
    }
    if (applied) {
      Haptics.tick();
      this.manualInputOpen = false;
      Toast.ok('已应用手动时间');
    } else {
      Toast.info('请填写起点或终点时间');
    }
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部进度与设置直达条
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.paperplane_fill'))
              .fontSize(15)
              .fontColor([Tokens.accent])
            Text('当前播放 ' + formatPreciseSec(this.currentSec()))
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            if (this.durationMs > 0) {
              Text('/ ' + formatPreciseSec(this.durationSec()))
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.gearshape'))
              .fontSize(12.5)
              .fontColor([Tokens.accent])
            Text('空降设置')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
          }
          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenSettings();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 起止时间打点双卡
        Row({ space: 10 }) {
          // 起点卡
          Column({ space: 8 }) {
            Row() {
              Text('片段起点')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
              Blank()
              if (this.draftStartSec >= 0) {
                Text('跳至预览')
                  .fontSize(11)
                  .fontColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.tick();
                    this.onSeekToSec(this.draftStartSec);
                  })
              }
            }
            .width('100%')

            Text(formatPreciseSec(this.draftStartSec))
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.draftStartSec >= 0 ? Tokens.fg : Tokens.dim2)
              .width('100%')

            Text('设为当前')
              .id('sponsor_set_start_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tap();
                this.onSetStartSec(this.currentSec());
              })

            Row({ space: 4 }) {
              Text('-1s')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustStart(-1); })
              Text('-0.5')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustStart(-0.5); })
              Text('+0.5')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustStart(0.5); })
              Text('+1s')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustStart(1); })
            }
            .width('100%')
          }
          .layoutWeight(1)
          .padding(11)
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)

          // 终点卡
          Column({ space: 8 }) {
            Row() {
              Text('片段终点')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
              Blank()
              if (this.draftEndSec >= 0) {
                Text('跳至预览')
                  .fontSize(11)
                  .fontColor(Tokens.accent)
                  .onClick(() => {
                    Haptics.tick();
                    this.onSeekToSec(this.draftEndSec);
                  })
              }
            }
            .width('100%')

            Text(formatPreciseSec(this.draftEndSec))
              .fontSize(19)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.draftEndSec >= 0 ? Tokens.fg : Tokens.dim2)
              .width('100%')

            Text('设为当前')
              .id('sponsor_set_end_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tap();
                this.onSetEndSec(this.currentSec());
              })

            Row({ space: 4 }) {
              Text('-1s')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustEnd(-1); })
              Text('-0.5')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustEnd(-0.5); })
              Text('+0.5')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustEnd(0.5); })
              Text('+1s')
                .fontSize(11)
                .fontColor(Tokens.dim)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 4, bottom: 4 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(Tokens.bg)
                .onClick(() => { this.adjustEnd(1); })
            }
            .width('100%')
          }
          .layoutWeight(1)
          .padding(11)
          .borderRadius(Tokens.rCard)
          .backgroundColor(Tokens.surface2)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')

        // 实时区间校验提示 + 手动输入折叠开关
        Row({ space: 8 }) {
          Text(this.rangeHintText())
            .fontSize(11.5)
            .fontColor(this.isRangeValid() ? Tokens.ok : Tokens.dim)
            .layoutWeight(1)
          Text(this.manualInputOpen ? '收起输入' : '手动输时间')
            .fontSize(11.5)
            .fontColor(Tokens.accent)
            .flexShrink(0)
            .onClick(() => {
              Haptics.tick();
              if (!this.manualInputOpen) {
                this.manualStartText = this.draftStartSec >= 0 ? formatPreciseSec(this.draftStartSec) : '';
                this.manualEndText = this.draftEndSec >= 0 ? formatPreciseSec(this.draftEndSec) : '';
              }
              this.manualInputOpen = !this.manualInputOpen;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.manualInputOpen) {
          Row({ space: 8 }) {
            TextInput({ text: this.manualStartText, placeholder: '起点 如 01:12' })
              .layoutWeight(1)
              .height(36)
              .fontSize(12.5)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rMd)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => { this.manualStartText = v; })
            TextInput({ text: this.manualEndText, placeholder: '终点 如 01:58' })
              .layoutWeight(1)
              .height(36)
              .fontSize(12.5)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rMd)
              .padding({ left: 10, right: 10 })
              .onChange((v: string) => { this.manualEndText = v; })
            Text('应用')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.accent)
              .flexShrink(0)
              .onClick(() => { this.applyManualInputs(); })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }

        // 片段类别选择
        Column({ space: 6 }) {
          Text('片段类别')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(SPONSOR_SUBMIT_CATEGORIES, (cat: SponsorCategoryMeta) => {
              Row({ space: 5 }) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(3.5)
                  .backgroundColor(this.draftCategory === cat.id ? Tokens.accentInk : cat.color)
                Text(cat.label)
                  .fontSize(12)
                  .fontWeight(this.draftCategory === cat.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.draftCategory === cat.id ? Tokens.accentInk : Tokens.fg)
              }
              .padding({ left: 10, right: 11, top: 6.5, bottom: 6.5 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.draftCategory === cat.id ? Tokens.accent : Tokens.surface2)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
              .onClick(() => {
                Haptics.tick();
                this.onSelectCategory(cat.id);
              })
            }, (cat: SponsorCategoryMeta) => 'sbcat_' + cat.id + '_' + (this.draftCategory === cat.id ? '1' : '0'))
          }
          .width('100%')
        }
        .width('100%')

        // 动作类型选择
        Row({ space: 8 }) {
          Text('触发动作')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          Row({ space: 6 }) {
            Text('跳过片段')
              .fontSize(12)
              .fontWeight(this.draftActionType === 'skip' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.draftActionType === 'skip' ? Tokens.accentInk : Tokens.dim)
              .padding({ left: 12, right: 12, top: 5.5, bottom: 5.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.draftActionType === 'skip' ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectActionType('skip');
              })
            Text('仅静音')
              .fontSize(12)
              .fontWeight(this.draftActionType === 'mute' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.draftActionType === 'mute' ? Tokens.accentInk : Tokens.dim)
              .padding({ left: 12, right: 12, top: 5.5, bottom: 5.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.draftActionType === 'mute' ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.onSelectActionType('mute');
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 提交 / 继续观看 / 清空 按钮行
        Row({ space: 8 }) {
          if (this.draftStartSec >= 0 || this.draftEndSec >= 0) {
            Text('清空')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .flexShrink(0)
              .onClick(() => {
                Haptics.soft();
                this.onClearDraft();
              })
          }

          if (this.draftStartSec >= 0 && this.draftEndSec < 0) {
            Text('继续观看去标终点')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 11, bottom: 11 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.onKeepWatching();
              })
          }

          Row({ space: 6 }) {
            if (this.submitting) {
              LoadingProgress().width(15).height(15).color(Tokens.accentInk)
            }
            Text(this.submitting ? '提交中...' : '提交至空降助手')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.isRangeValid() && !this.submitting ? Tokens.accentInk : Tokens.dim2)
          }
          .id('sponsor_submit_btn')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.isRangeValid() && !this.submitting ? Tokens.accent : Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            if (this.submitting) {
              return;
            }
            if (!this.isRangeValid()) {
              Toast.info('请先标记合法的起点与终点（至少 0.5 秒）');
              return;
            }
            this.onSubmit();
          })
        }
        .width('100%')

        // 当前视频已有社区片段列表 + 投票
        Column({ space: 8 }) {
          Row() {
            Text('当前视频社区片段（' + this.segments.length + '）')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Blank()
            Text(this.bvid)
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .width('100%')

          if (this.segments.length === 0) {
            Text('当前视频暂无已收录的空降片段，标记后点击上方按钮即可成为贡献者')
              .fontSize(12)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ left: 12, right: 12, top: 14, bottom: 14 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
          } else {
            ForEach(this.segments, (seg: SponsorSegment) => {
              Row({ space: 8 }) {
                Row()
                  .width(4)
                  .height(30)
                  .borderRadius(2)
                  .backgroundColor(seg.color)
                  .flexShrink(0)

                Column({ space: 2 }) {
                  Text(seg.label)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(formatPreciseSec(seg.startSec) + ' → ' + formatPreciseSec(seg.endSec))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .constraintSize({ minWidth: 0 })
                .alignItems(HorizontalAlign.Start)
                .onClick(() => {
                  Haptics.tick();
                  this.onSeekToSec(seg.startSec);
                })

                Text('赞')
                  .fontSize(11.5)
                  .fontColor(Tokens.ok)
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.bg)
                  .flexShrink(0)
                  .opacity(this.votingUuid === seg.uuid ? 0.5 : 1)
                  .onClick(() => {
                    if (this.votingUuid === '') {
                      this.onVoteSegment(seg.uuid, 1);
                    }
                  })

                Text('无效')
                  .fontSize(11.5)
                  .fontColor(Tokens.err)
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.bg)
                  .flexShrink(0)
                  .opacity(this.votingUuid === seg.uuid ? 0.5 : 1)
                  .onClick(() => {
                    if (this.votingUuid === '') {
                      this.onVoteSegment(seg.uuid, 0);
                    }
                  })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .alignItems(VerticalAlign.Center)
            }, (seg: SponsorSegment) => 'sbseg_' + seg.uuid + '_' + Math.round(seg.startSec * 10) + '_' + Math.round(seg.endSec * 10))
          }
        }
        .width('100%')
        .padding({ top: 4 })

        Blank().height(Math.max(12, this.bottomInset))
      }
      .width('100%')
      .padding({ left: 18, right: 18, top: 8, bottom: 16 })
    }
    .width('100%')
    .constraintSize({ maxHeight: '100%' })
    .scrollBar(BarState.Off)
    .backgroundColor(Tokens.bg)
  }
}
