import { GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { VividSpinIcon } from '../../common/MotionWidgets';
import { Tokens } from '../../common/Tokens';

export interface PickOption {
  id: string;
  label: string;
  desc?: string;
}

/**
 * 设置类二级/三级页标题栏（带灵动档右 -> 左错峰横扫）：
 * - 搜索圆钮的 geometryTransition 严格挂在内层节点，与外层横扫 translate/opacity 完全隔离，杜绝切页坐标卡死。
 */
@Component
export struct SettingsHeader {
  @Prop title: string = '';
  @Prop topInset: number = 40;
  @Prop showSearch: boolean = false;
  @Prop searchGeoId: string = '';
  onBack: () => void = () => {};
  onSearchTap: () => void = () => {};

  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  build() {
    Row({ space: 10 }) {
      // 返回圆钮（-64vp, 160ms）
      Row() {
        GlassSymbolButton({
          symbol: $r('sys.symbol.chevron_left'),
          label: '返回',
          btnSize: 38,
          iconSize: 20,
          onTap: () => {
            this.onBack();
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

      // 标题（-110vp, 78ms）
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .layoutWeight(1)
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

      // 右侧搜索钮（外层承载横扫 -150vp @ 40ms，内层独立承载 geometryTransition）
      if (this.showSearch) {
        Row() {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.magnifyingglass'),
              label: '搜索设置',
              btnSize: 38,
              iconSize: 19,
              onTap: () => {
                this.onSearchTap();
              }
            })
          }
          .geometryTransition(this.searchGeoId !== '' ? Motion.geoId(this.searchGeoId) : '', { follow: false })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
      }
    }
    .width('100%')
    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct SettingsGroupTitle {
  @Prop label: string = '';
  @Prop entered: boolean = true;
  @Prop distanceVp: number = -1;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  private useBloom(): boolean {
    return this.distanceVp >= 0 && Motion.isFlagship(this.motionMode);
  }

  build() {
    Text(this.label)
      .fontSize(Tokens.fsCaption)
      .fontWeight(FontWeight.Medium)
      .fontColor(Tokens.dim2)
      .width('100%')
      .padding({ left: 6, top: 6, bottom: 2 })
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
        : null)
  }
}

@Component
export struct SettingsDivider {
  build() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(Tokens.lineSoft)
  }
}

/**
 * 带纯品牌色无底块 22vp 图标（二段式 180° 欠阻尼弹簧旋正）的跳转/选择行：
 * 灵动档下随宿主卡片空间距离延迟，先快速显形再沿 Z 轴 180° 旋正回弹。
 */
@Component
export struct SettingsLinkRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop showArrow: boolean = true;
  @Prop disabled: boolean = false;
  @Prop danger: boolean = false;
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        VividSpinIcon({
          symbol: this.icon,
          entered: this.entered,
          cardDelay: this.cardDelay,
          glyphSize: 22,
          slotSize: 24,
          danger: this.danger
        })
      }

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.danger ? Tokens.err : Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 4 }) {
        if (this.valueText !== '') {
          Text(this.valueText)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .maxLines(2)
            .textAlign(TextAlign.End)
            .constraintSize({ maxWidth: 132 })
        }
        if (this.showArrow) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .opacity(this.disabled ? 0.42 : 1.0)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      if (this.disabled) {
        return;
      }
      Haptics.tap();
      this.onTap();
    })
  }
}

/** 带纯品牌色无底块 22vp 图标（二段式 180° 旋正）的开关行 */
@Component
export struct SettingsToggleRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  onChanged: (on: boolean) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        VividSpinIcon({
          symbol: this.icon,
          entered: this.entered,
          cardDelay: this.cardDelay,
          glyphSize: 22,
          slotSize: 24,
          danger: false
        })
      }

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(Tokens.accent)
        .enabled(!this.disabled)
        .onChange((val: boolean) => {
          if (this.disabled) {
            return;
          }
          Haptics.toggle(val);
          this.onChanged(val);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .opacity(this.disabled ? 0.42 : 1.0)
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 锚点液态玻璃多选一下拉卡内容（用于 bindPopup + springSnappy 轻弹 + 勾选形变 + 刻度触感）。
 */
@Component
export struct AnchorPopupOptions {
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 4 }) {
      ForEach(this.options, (opt: PickOption) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedId === opt.id ? Tokens.accent : Tokens.fg)
            if (opt.desc !== undefined && opt.desc !== '') {
              Text(opt.desc)
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxLines(2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.selectedId === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([Tokens.accent])
              .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.selectedId === opt.id ? Tokens.accentSoft : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.onPick(opt.id);
        })
      }, (opt: PickOption) => opt.id)
    }
    .width(236)
    .padding(6)
  }
}

/** 通用底部单选列表半模态内容 */
@Component
export struct OptionSheetContent {
  @Prop title: string = '';
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  build() {
    Column({ space: 8 }) {
      Text(this.title)
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ left: 4, bottom: 6 })

      ForEach(this.options, (opt: PickOption) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedId === opt.id ? Tokens.accent : Tokens.fg)
            if (opt.desc !== undefined && opt.desc !== '') {
              Text(opt.desc)
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.selectedId === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(17)
              .fontColor([Tokens.accent])
              .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.selectedId === opt.id ? Tokens.accentSoft : Tokens.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tick();
          this.onPick(opt.id);
        })
      }, (opt: PickOption) => opt.id)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }
}

export function qualityShortName(qn: number): string {
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return '不指定';
}

export function cardContainerBg(hdsOn: boolean): string {
  return Mat.cardBg(hdsOn);
}
