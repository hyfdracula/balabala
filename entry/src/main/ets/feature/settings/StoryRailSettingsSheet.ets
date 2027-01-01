import { Tokens } from '../../common/Tokens';
import {
  STORY_RAIL_DEFAULT, StoryRailButton, StoryRailLayout, moveStoryRailButton, planStoryRail, readStoryRailLayout,
  storyRailHasCount, storyRailName, writeStoryRailLayout
} from '../story/StoryActionRailRules';

const RAIL_ROW_HEIGHT: number = 84;

@Component
export struct StoryRailSettingsSheet {
  draft: string = STORY_RAIL_DEFAULT;
  onChange: (raw: string) => void = () => {};
  onClose: () => void = () => {};
  @State private dragging: string = '';
  @State private offsetY: number = 0;

  @State private view: StoryRailLayout = readStoryRailLayout(STORY_RAIL_DEFAULT);

  aboutToAppear(): void {
    this.view = readStoryRailLayout(this.draft);
  }

  private save(layout: StoryRailLayout): void {
    const raw: string = writeStoryRailLayout(layout);
    if (raw === this.draft) { return; }
    this.draft = raw;
    this.view = layout;
    this.onChange(raw);
  }

  private select(group: string, value: string): void {
    const layout: StoryRailLayout = readStoryRailLayout(this.draft);
    if (group === 'mode') {
      layout.custom = value === 'custom';
    } else if (group === 'side') {
      layout.side = value;
    } else if (group === 'default') {
      layout.defaultExpanded = value === 'open';
    } else {
      for (let i = 0; i < layout.buttons.length; i++) {
        const b: StoryRailButton = layout.buttons[i];
        if (b.id !== group) { continue; }
        if (value === 'caption') {
          b.caption = b.caption === 'count' ? 'name' : b.caption === 'name' ? 'off' :
            (storyRailHasCount(b.id) ? 'count' : 'name');
        } else {
          b.placement = value;
        }
        break;
      }
    }
    this.save(layout);
  }

  private move(id: string, delta: number): void {
    const layout: StoryRailLayout = readStoryRailLayout(this.draft);
    moveStoryRailButton(layout, id, delta);
    this.save(layout);
  }

  private summary(): string {
    const layout: StoryRailLayout = this.view;
    if (!layout.custom) { return '六个按钮按原顺序常驻，位置跟随握姿。切回自定义可恢复你的配置。'; }
    const ids: string[] = planStoryRail(layout, false, true).ids;
    if (ids.length > 0) { return '常驻　' + ids.map((id: string): string => storyRailName(id)).join('、'); }
    return planStoryRail(layout, true, true).toggle ? '收起后只显示展开按钮' : '互动栏已隐藏，可在这里重新开启';
  }

  // 在控件属性内读取状态。Builder 的普通参数按值传递，外层选中态不会自动刷新。
  private selected(group: string, value: string, placement: string): boolean {
    if (group === 'mode') { return this.view.custom === (value === 'custom'); }
    if (group === 'side') { return this.view.side === value; }
    if (group === 'default') { return this.view.defaultExpanded === (value === 'open'); }
    return placement === value;
  }

  @Builder
  choice(group: string, value: string, title: string, placement: string) {
    Text(title)
      .id('story_rail_' + group + '_' + value)
      .height(34).layoutWeight(1).textAlign(TextAlign.Center)
      .fontSize(14).fontWeight(this.selected(group, value, placement) ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selected(group, value, placement) ? Tokens.accent : Tokens.dim)
      .backgroundColor(this.selected(group, value, placement) ? Tokens.accentSoft : Color.Transparent)
      .borderRadius(12)
      .accessibilityText((storyRailName(group) || '') + title + (this.selected(group, value, placement) ? '，已选' : ''))
      .onClick(() => { this.select(group, value); })
  }

  @Builder
  moveKey(id: string, up: boolean, available: boolean) {
    Row() {
      SymbolGlyph(up ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
        .fontSize(16).fontColor([Tokens.dim])
    }
    .id('story_rail_' + (up ? 'up_' : 'down_') + id)
    .width(36).height(36).justifyContent(FlexAlign.Center)
    .accessibilityText((up ? '上移' : '下移') + storyRailName(id))
    .enabled(available).opacity(available ? 1 : 0.25)
    .onClick(() => { this.move(id, up ? -1 : 1); })
  }

  @Builder
  buttonRow(b: StoryRailButton, index: number) {
    Row({ space: 4 }) {
      Column({ space: 3 }) {
        Row().width(16).height(2).backgroundColor(Tokens.dim2)
        Row().width(16).height(2).backgroundColor(Tokens.dim2)
        Row().width(16).height(2).backgroundColor(Tokens.dim2)
      }
      .id('story_rail_drag_' + b.id)
      .width(34).height(68).justifyContent(FlexAlign.Center)
      .accessibilityText('拖动排序' + storyRailName(b.id))
      .priorityGesture(PanGesture({ direction: PanDirection.Vertical, distance: 5 })
        .onActionStart(() => { this.dragging = b.id; this.offsetY = 0; })
        .onActionUpdate((ev: GestureEvent) => {
          this.offsetY = Math.max(-index * RAIL_ROW_HEIGHT, Math.min((5 - index) * RAIL_ROW_HEIGHT, ev.offsetY));
        })
        .onActionEnd(() => {
          const delta: number = Math.round(this.offsetY / RAIL_ROW_HEIGHT);
          this.dragging = '';
          this.offsetY = 0;
          this.move(b.id, delta);
        })
        .onActionCancel(() => { this.dragging = ''; this.offsetY = 0; }))
      Column({ space: 2 }) {
        Row({ space: 4 }) {
          Text(storyRailName(b.id)).fontSize(16).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Text(b.caption === 'count' ? '显示计数' : b.caption === 'name' ? '显示名称' : '仅图标')
            .id('story_rail_caption_' + b.id)
            .fontSize(12).fontColor(Tokens.accent).height(34).padding({ left: 6, right: 6 })
            .onClick(() => { this.select(b.id, 'caption'); })
          Blank()
          this.moveKey(b.id, true, index > 0)
          this.moveKey(b.id, false, index < 5)
        }.width('100%')
        Row() {
          this.choice(b.id, 'pin', '常驻', b.placement)
          this.choice(b.id, 'fold', '折叠', b.placement)
          this.choice(b.id, 'hide', '隐藏', b.placement)
        }.width('100%')
      }.layoutWeight(1)
    }
    .height(RAIL_ROW_HEIGHT).width('100%').padding({ right: 6 })
    .borderRadius(14).backgroundColor(this.dragging === b.id ? Tokens.surface : Tokens.surface2)
    .zIndex(this.dragging === b.id ? 1 : 0)
    .translate({ y: this.dragging === b.id ? this.offsetY : 0 })
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('竖屏互动栏自定义').fontSize(18).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
        Blank()
        Text('完成').id('story_rail_done').fontSize(16).fontColor(Tokens.accent)
          .height(40).padding({ left: 12, right: 8 }).onClick(() => { this.onClose(); })
      }.width('100%')
      Scroll() {
        Column({ space: 12 }) {
          Row() {
            this.choice('mode', 'custom', '自定义', '')
            this.choice('mode', 'classic', '经典六键', '')
          }.width('100%').padding(4).borderRadius(16).backgroundColor(Tokens.surface2)
          Text(this.summary()).width('100%').fontSize(13).fontColor(Tokens.dim)
          if (this.view.custom) {
            Row() {
              this.choice('side', 'auto', '跟随握姿', '')
              this.choice('side', 'left', '固定左侧', '')
              this.choice('side', 'right', '固定右侧', '')
            }.width('100%').padding(4).borderRadius(16).backgroundColor(Tokens.surface2)
            if (planStoryRail(this.view, false, true).toggle) {
              Row() {
                this.choice('default', 'closed', '默认收起', '')
                this.choice('default', 'open', '默认展开', '')
              }.width('100%').padding(4).borderRadius(16).backgroundColor(Tokens.surface2)
            }
            Text('拖动左侧手柄或点箭头排序。点名称旁的选项可切换计数、名称或仅图标。')
              .width('100%').fontSize(13).fontColor(Tokens.dim)
            Column() {
              ForEach(this.view.buttons, (button: StoryRailButton, index: number) => {
                this.buttonRow(button, index)
              }, (button: StoryRailButton, index: number): string =>
                button.id + '_' + button.placement + '_' + button.caption + '_' + index)
            }.width('100%')
          }
          Text('恢复默认').id('story_rail_reset').fontSize(15).fontColor(Tokens.accent)
            .height(44).width('100%').textAlign(TextAlign.Center)
            .onClick(() => { this.save(readStoryRailLayout(STORY_RAIL_DEFAULT)); })
        }.width('100%').padding({ bottom: 28 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
    }
    .id('story_rail_settings_sheet')
    .width('100%').height('100%').padding({ left: 16, right: 16, top: 8 })
  }
}
