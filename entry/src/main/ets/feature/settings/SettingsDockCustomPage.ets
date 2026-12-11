import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  DEFAULT_DOCK_CAPSULE_ITEMS,
  DEFAULT_DOCK_SLOT_ORDER,
  DOCK_ALIGN_DEFAULT,
  DOCK_PRIMARY_IDS,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_STORY_POS_DEFAULT,
  detectDockPresetId,
  dockButtonLabel,
  dockSlotLabel,
  isDockPrimaryId,
  normalizeDockCapsuleItems,
  normalizeDockSlotOrder
} from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  PickOption,
  SettingsBannerCard,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsReorderToggleRow,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

interface DockPresetItem {
  id: string;
  title: string;
  desc: string;
  symbol: Resource;
}

const DOCK_PRESETS: DockPresetItem[] = [
  {
    id: 'default',
    title: '经典默认',
    desc: '左导航胶囊 + 右搜索圆钮（居中，保留原版交互）',
    symbol: $r('sys.symbol.rectangle_split_2x1')
  },
  {
    id: 'right_hand',
    title: '右手单手',
    desc: '搜索放左侧、导航胶囊放右侧分开排布，右手拇指直达导航',
    symbol: $r('sys.symbol.hand_point_up_tap')
  },
  {
    id: 'top_search',
    title: '顶部搜索',
    desc: '搜索键移至顶栏右上角，底栏仅保留居中导航胶囊',
    symbol: $r('sys.symbol.magnifyingglass')
  },
  {
    id: 'right_top_search',
    title: '顶搜 + 导航靠右',
    desc: '搜索移至顶栏，底部导航整体靠右贴边，单手操作最轻松',
    symbol: $r('sys.symbol.arrow_right_circle')
  }
];

const SEARCH_POS_OPTIONS: PickOption[] = [
  { id: 'dock_orb', label: '底栏圆钮' },
  { id: 'top_bar', label: '移至顶栏' },
  { id: 'both', label: '顶栏+底栏' },
  { id: 'dock_tab', label: '并入胶囊' },
  { id: 'hidden', label: '隐藏' }
];

const STORY_POS_OPTIONS: PickOption[] = [
  { id: 'hidden', label: '隐藏' },
  { id: 'dock_orb', label: '底栏圆钮' },
  { id: 'dock_tab', label: '并入胶囊' }
];

const ALIGN_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中' },
  { id: 'right', label: '靠右' },
  { id: 'left', label: '靠左' },
  { id: 'split', label: '左右分开' }
];

/**
 * 导航栏自定义二级页：
 * - 总开关默认关闭，100% 保留原有默认交互与视觉；
 * - 提供「经典默认 / 右手单手 / 顶部搜索 / 顶搜+靠右」四套快捷预设与实时可视化预览；
 * - 开启自定义后可完全编排搜索/Story 位置、底栏对齐、底栏浮岛顺序及主胶囊内全部按键显隐与排序。
 */
@Component
export struct SettingsDockCustomPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private resetToDefault(): void {
    this.save((c: AppSettings) => {
      c.dockCustomOn = false;
      c.dockSearchPos = DOCK_SEARCH_POS_DEFAULT;
      c.dockStoryPos = c.storyEntryOn ? 'dock_orb' : DOCK_STORY_POS_DEFAULT;
      c.dockBarAlign = c.dockLayout === 'split' ? 'split' : DOCK_ALIGN_DEFAULT;
      c.dockCapsuleItems = c.listenEntryOn
        ? DEFAULT_DOCK_CAPSULE_ITEMS.slice()
        : ['home', 'dynamic', 'mine'];
      c.dockSlotOrder = c.swapSearchStoryBtn
        ? ['capsule', 'search', 'story']
        : DEFAULT_DOCK_SLOT_ORDER.slice();
      c.dockCustomSmartGrip = false;
    });
    Toast.ok('已恢复默认导航栏布局');
  }

  private applyPreset(presetId: string): void {
    Haptics.tick();
    if (presetId === 'default') {
      this.resetToDefault();
      return;
    }
    this.save((c: AppSettings) => {
      c.dockCustomOn = true;
      const baseItems: string[] = c.dockCapsuleItems.filter((x: string) => isDockPrimaryId(x));
      if (baseItems.length === 0) {
        baseItems.push('home', 'dynamic');
        if (c.listenEntryOn) {
          baseItems.push('listen');
        }
        baseItems.push('mine');
      }
      if (presetId === 'right_hand') {
        c.dockSearchPos = 'dock_orb';
        c.dockBarAlign = 'split';
        c.dockSlotOrder = ['search', 'story', 'capsule'];
        c.dockCapsuleItems = normalizeDockCapsuleItems(baseItems, c.dockSearchPos, c.dockStoryPos);
      } else if (presetId === 'top_search') {
        c.dockSearchPos = 'top_bar';
        c.dockBarAlign = 'center';
        c.dockSlotOrder = DEFAULT_DOCK_SLOT_ORDER.slice();
        c.dockCapsuleItems = normalizeDockCapsuleItems(baseItems, c.dockSearchPos, c.dockStoryPos);
      } else if (presetId === 'right_top_search') {
        c.dockSearchPos = 'top_bar';
        c.dockBarAlign = 'right';
        c.dockSlotOrder = DEFAULT_DOCK_SLOT_ORDER.slice();
        c.dockCapsuleItems = normalizeDockCapsuleItems(baseItems, c.dockSearchPos, c.dockStoryPos);
      }
    });
    if (presetId === 'right_hand') {
      Toast.ok('已切换「右手单手」：搜索在左、导航靠右');
    } else if (presetId === 'top_search') {
      Toast.ok('已切换「顶部搜索」：搜索移至顶栏');
    } else if (presetId === 'right_top_search') {
      Toast.ok('已切换「顶搜 + 导航靠右」');
    }
  }

  private currentPresetId(): string {
    return detectDockPresetId(this.cfg);
  }

  private previewTopHasSearch(): boolean {
    return this.cfg.dockCustomOn && (this.cfg.dockSearchPos === 'top_bar' || this.cfg.dockSearchPos === 'both');
  }

  private previewTopHasFallbackSettings(): boolean {
    return this.cfg.dockCustomOn && this.cfg.dockCapsuleItems.indexOf('mine') < 0;
  }

  private previewCapsuleItems(): string[] {
    if (!this.cfg.dockCustomOn) {
      return this.cfg.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine'];
    }
    return normalizeDockCapsuleItems(this.cfg.dockCapsuleItems, this.cfg.dockSearchPos, this.cfg.dockStoryPos);
  }

  private previewDockAlign(): string {
    if (!this.cfg.dockCustomOn) {
      return this.cfg.dockLayout === 'split' ? 'split' : 'center';
    }
    return this.cfg.dockBarAlign;
  }

  private previewDockSlots(): string[] {
    if (!this.cfg.dockCustomOn) {
      if (this.cfg.storyEntryOn) {
        return this.cfg.swapSearchStoryBtn ? ['capsule', 'search', 'story'] : ['capsule', 'story', 'search'];
      }
      return ['capsule', 'search'];
    }
    const order: string[] = normalizeDockSlotOrder(this.cfg.dockSlotOrder);
    const showSearch: boolean = this.cfg.dockSearchPos === 'dock_orb' || this.cfg.dockSearchPos === 'both';
    const showStory: boolean = this.cfg.dockStoryPos === 'dock_orb';
    const out: string[] = [];
    for (let i = 0; i < order.length; i++) {
      const s: string = order[i];
      if (s === 'capsule' || (s === 'search' && showSearch) || (s === 'story' && showStory)) {
        out.push(s);
      }
    }
    if (out.indexOf('capsule') < 0) {
      out.unshift('capsule');
    }
    return out;
  }

  private shouldInsertPreviewSpacer(slots: string[], idx: number, align: string): boolean {
    if (align !== 'split' || slots.length < 2 || idx >= slots.length - 1) {
      return false;
    }
    if (slots.length === 2) {
      return idx === 0;
    }
    if (slots[0] === 'capsule') {
      return idx === 0;
    }
    if (slots[2] === 'capsule') {
      return idx === 1;
    }
    return true;
  }

  private previewItemSymbol(id: string): Resource {
    if (id === 'home') {
      return $r('sys.symbol.house_fill');
    }
    if (id === 'dynamic') {
      return $r('sys.symbol.bolt');
    }
    if (id === 'listen') {
      return $r('sys.symbol.headphones');
    }
    if (id === 'mine') {
      return $r('sys.symbol.person');
    }
    if (id === 'story') {
      return $r('sys.symbol.play_circle_fill');
    }
    return $r('sys.symbol.magnifyingglass');
  }

  private visibleSlotOrderList(): string[] {
    return this.previewDockSlots();
  }

  private moveVisibleSlot(slotId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const visible: string[] = this.visibleSlotOrderList();
      const idx: number = visible.indexOf(slotId);
      const target: number = idx + delta;
      if (idx < 0 || target < 0 || target >= visible.length) {
        return;
      }
      const nextVis: string[] = visible.slice();
      const tmp: string = nextVis[idx];
      nextVis[idx] = nextVis[target];
      nextVis[target] = tmp;
      const full: string[] = nextVis.slice();
      const existing: string[] = normalizeDockSlotOrder(c.dockSlotOrder);
      for (let i = 0; i < existing.length; i++) {
        if (full.indexOf(existing[i]) < 0) {
          full.push(existing[i]);
        }
      }
      c.dockSlotOrder = normalizeDockSlotOrder(full);
    });
  }

  private orderedCapsuleEditorIds(): string[] {
    const enabled: string[] = normalizeDockCapsuleItems(
      this.cfg.dockCapsuleItems,
      this.cfg.dockSearchPos,
      this.cfg.dockStoryPos
    );
    const out: string[] = enabled.slice();
    for (let i = 0; i < DOCK_PRIMARY_IDS.length; i++) {
      const id: string = DOCK_PRIMARY_IDS[i];
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    return out;
  }

  private capsuleItemSubtitle(id: string): string {
    if (id === 'search') {
      return '已设为「并入胶囊」，可自由排序，关闭则隐藏搜索入口';
    }
    if (id === 'story') {
      return '已设为「并入胶囊」，可自由排序，关闭则隐藏 Story 入口';
    }
    if (id === 'mine') {
      return this.cfg.dockCapsuleItems.indexOf('mine') >= 0
        ? '个人中心、收藏与设置入口'
        : '已隐藏 · 顶栏右上角已自动保留「设置」按钮';
    }
    if (id === 'listen') {
      return '独立音频空间（与「首页与推荐 → 独立听入口」双向同步）';
    }
    if (id === 'home') {
      return '首页推荐、热门、番剧、排行与直播';
    }
    if (id === 'dynamic') {
      return '关注 UP 主最新动态与专栏';
    }
    return '';
  }

  private setCapsuleItemEnabled(itemId: string, enable: boolean): void {
    if (itemId === 'search') {
      if (!enable) {
        this.save((c: AppSettings) => {
          c.dockSearchPos = 'hidden';
          c.dockCapsuleItems = c.dockCapsuleItems.filter((x: string) => x !== 'search');
        });
        Toast.info('已隐藏搜索入口，可随时在上方重新开启');
      }
      return;
    }
    if (itemId === 'story') {
      if (!enable) {
        this.save((c: AppSettings) => {
          c.dockStoryPos = 'hidden';
          c.storyEntryOn = false;
          c.dockCapsuleItems = c.dockCapsuleItems.filter((x: string) => x !== 'story');
        });
        Toast.info('已隐藏 Story 入口');
      }
      return;
    }

    if (!enable) {
      let primaryLeft: number = 0;
      for (let i = 0; i < this.cfg.dockCapsuleItems.length; i++) {
        const cur: string = this.cfg.dockCapsuleItems[i];
        if (cur !== itemId && isDockPrimaryId(cur)) {
          primaryLeft += 1;
        }
      }
      if (primaryLeft === 0) {
        Toast.info('至少保留 1 个主内容页签');
        return;
      }
    }

    this.save((c: AppSettings) => {
      const next: string[] = c.dockCapsuleItems.filter((x: string) => x !== itemId);
      if (enable) {
        next.push(itemId);
      }
      c.dockCapsuleItems = normalizeDockCapsuleItems(next, c.dockSearchPos, c.dockStoryPos);
    });
    if (itemId === 'mine' && !enable) {
      Toast.info('已隐藏「我的」页签，顶栏右上角已自动补充设置按钮');
    }
  }

  private moveCapsuleItem(itemId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = normalizeDockCapsuleItems(
        c.dockCapsuleItems,
        c.dockSearchPos,
        c.dockStoryPos
      );
      const idx: number = next.indexOf(itemId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.dockCapsuleItems = next;
      }
    });
  }

  private chipSelectedValue(fieldKey: string): string {
    if (fieldKey === 'searchPos') {
      return this.cfg.dockSearchPos;
    }
    if (fieldKey === 'storyPos') {
      return this.cfg.dockStoryPos;
    }
    return this.cfg.dockBarAlign;
  }

  @Builder
  previewSlotAt(idx: number) {
    if (idx < this.previewDockSlots().length) {
      if (this.previewDockSlots()[idx] === 'capsule') {
        Row({ space: 2 }) {
          ForEach(this.previewCapsuleItems(), (id: string) => {
            Column({ space: 1 }) {
              SymbolGlyph(this.previewItemSymbol(id))
                .fontSize(12)
                .maxFontScale(1.1)
                .fontColor([this.previewCapsuleItems().indexOf(id) === 0 ? Tokens.accent : Tokens.fg])
              Text(dockButtonLabel(id))
                .fontSize(8.5)
                .maxFontScale(1.1)
                .maxLines(1)
                .fontWeight(this.previewCapsuleItems().indexOf(id) === 0 ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.previewCapsuleItems().indexOf(id) === 0 ? Tokens.accent : Tokens.dim)
            }
            .padding({ left: 7, right: 7, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.previewCapsuleItems().indexOf(id) === 0 ? Tokens.accentSoft : Color.Transparent)
            .alignItems(HorizontalAlign.Center)
            .justifyContent(FlexAlign.Center)
          }, (id: string) => 'prev_cap_' + id + '_' + String(this.previewCapsuleItems().indexOf(id)))
        }
        .height(34)
        .padding({ left: 4, right: 4 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border({ width: 0.8, color: Tokens.line })
        .alignItems(VerticalAlign.Center)
      } else if (this.previewDockSlots()[idx] === 'search') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(13)
            .maxFontScale(1.1)
            .fontColor([Tokens.fg])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border({ width: 0.8, color: Tokens.line })
      } else if (this.previewDockSlots()[idx] === 'story') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.play_circle_fill'))
            .fontSize(14)
            .maxFontScale(1.1)
            .fontColor([Tokens.accent])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border({ width: 0.8, color: Tokens.line })
      }
    }
  }

  @Builder
  livePreviewCard() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('实时效果预览')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)
        if (this.cfg.dockCustomOn) {
          Text('恢复默认')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              this.resetToDefault();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 模拟屏幕容器：上顶栏 + 下底栏
      Column({ space: 14 }) {
        // 顶栏预览
        Row({ space: 6 }) {
          Row({ space: 8 }) {
            Text('推荐')
              .fontSize(10)
              .maxFontScale(1.1)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accent)
            Text('热门')
              .fontSize(10)
              .maxFontScale(1.1)
              .fontColor(Tokens.dim2)
            Text('番剧')
              .fontSize(10)
              .maxFontScale(1.1)
              .fontColor(Tokens.dim2)
          }
          .height(26)
          .padding({ left: 10, right: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border({ width: 0.6, color: Tokens.line })
          .alignItems(VerticalAlign.Center)

          Blank()

          Row({ space: 5 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
                .fontSize(11)
                .fontColor([Tokens.dim])
            }
            .width(26)
            .height(26)
            .borderRadius(13)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border({ width: 0.6, color: Tokens.line })

            if (this.previewTopHasSearch()) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(11)
                  .fontColor([Tokens.accent])
              }
              .width(26)
              .height(26)
              .borderRadius(13)
              .backgroundColor(Tokens.accentSoft)
              .border({ width: 0.8, color: Tokens.accent })
            }

            if (this.previewTopHasFallbackSettings()) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(11)
                  .fontColor([Tokens.accent])
              }
              .width(26)
              .height(26)
              .borderRadius(13)
              .backgroundColor(Tokens.accentSoft)
              .border({ width: 0.8, color: Tokens.accent })
            }
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 中间内容占位示意
        Row({ space: 8 }) {
          Row()
            .layoutWeight(1)
            .height(24)
            .borderRadius(Tokens.rSm)
            .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
          Row()
            .layoutWeight(1)
            .height(24)
            .borderRadius(Tokens.rSm)
            .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
        }
        .width('100%')

        // 底栏预览
        Row({ space: 6 }) {
          this.previewSlotAt(0)
          if (this.shouldInsertPreviewSpacer(this.previewDockSlots(), 0, this.previewDockAlign())) {
            Blank()
          }
          this.previewSlotAt(1)
          if (this.shouldInsertPreviewSpacer(this.previewDockSlots(), 1, this.previewDockAlign())) {
            Blank()
          }
          this.previewSlotAt(2)
        }
        .width('100%')
        .justifyContent(
          this.previewDockAlign() === 'right'
            ? FlexAlign.End
            : (this.previewDockAlign() === 'left' ? FlexAlign.Start : FlexAlign.Center)
        )
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .border({ width: 0.6, color: Tokens.line })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .borderRadius(Tokens.rLg)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'dock_custom'))
  }

  @Builder
  chipSelectorRow(fieldKey: string, title: string, subtitle: string, options: PickOption[], onPick: (id: string) => void) {
    Column({ space: 8 }) {
      Column({ space: 2 }) {
        Text(title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        if (subtitle !== '') {
          Text(subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(options, (opt: PickOption) => {
          Text(opt.label)
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.chipSelectedValue(fieldKey) === opt.id ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.chipSelectedValue(fieldKey) === opt.id ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .margin({ right: 8, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipSelectedValue(fieldKey) === opt.id ? Tokens.accent : Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              if (this.chipSelectedValue(fieldKey) === opt.id) {
                return;
              }
              Haptics.tick();
              onPick(opt.id);
            })
        }, (opt: PickOption) => fieldKey + '_' + opt.id)
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 7 })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '导航栏自定义',
      topInset: this.topInset,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 1. 实时效果预览卡
            this.livePreviewCard()

            // 2. 总开关
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '启用自定义导航栏',
                subtitle: this.cfg.dockCustomOn
                  ? '已开启自定义模式，所有调整实时生效；关闭后立即恢复默认布局'
                  : '默认关闭并保持原有底栏布局，开启后可自由调整搜索位置与全部按键',
                isOn: this.cfg.dockCustomOn,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => {
                    c.dockCustomOn = v;
                  });
                  Toast.ok(v ? '已开启自定义导航栏' : '已关闭自定义，恢复默认导航栏');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            // 3. 快捷方案
            SettingsGroupTitle({ label: '单手与常用预设（一键应用）' })
            Column() {
              ForEach(DOCK_PRESETS, (item: DockPresetItem, idx: number) => {
                if (idx > 0) {
                  SettingsDivider()
                }
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph(item.symbol)
                      .fontSize(17)
                      .fontColor([this.currentPresetId() === item.id ? Tokens.accentInk : Tokens.accent])
                  }
                  .width(34)
                  .height(34)
                  .borderRadius(17)
                  .backgroundColor(this.currentPresetId() === item.id ? Tokens.accent : Tokens.accentSoft)

                  Column({ space: 2 }) {
                    Text(item.title)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.currentPresetId() === item.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.currentPresetId() === item.id ? Tokens.accent : Tokens.fg)
                    Text(item.desc)
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .lineHeight(16)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.currentPresetId() === item.id) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(17)
                      .fontColor([Tokens.accent])
                      .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                  }
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 12, bottom: 12 })
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => {
                  this.applyPreset(item.id);
                })
              }, (item: DockPresetItem) => 'preset_' + item.id)
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            if (this.cfg.dockCustomOn) {
              // 4. 搜索与 Story 位置
              SettingsGroupTitle({ label: '搜索与快捷入口位置' })
              Column() {
                this.chipSelectorRow(
                  'searchPos',
                  '搜索按钮位置',
                  '支持保留底部圆钮、移至顶栏右上角、顶底共存、并入导航胶囊自由排序或隐藏',
                  SEARCH_POS_OPTIONS,
                  (id: string) => {
                    this.save((c: AppSettings) => {
                      c.dockSearchPos = id;
                      c.dockCapsuleItems = normalizeDockCapsuleItems(c.dockCapsuleItems, id, c.dockStoryPos);
                    });
                  }
                )
                SettingsDivider()
                this.chipSelectorRow(
                  'storyPos',
                  'Story 竖屏连刷入口',
                  '与「首页与推荐 → Story 快捷入口」双向同步',
                  STORY_POS_OPTIONS,
                  (id: string) => {
                    this.save((c: AppSettings) => {
                      c.dockStoryPos = id;
                      c.storyEntryOn = id !== 'hidden';
                      c.dockCapsuleItems = normalizeDockCapsuleItems(c.dockCapsuleItems, c.dockSearchPos, id);
                    });
                  }
                )
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              // 5. 底栏对齐与浮岛顺序
              SettingsGroupTitle({ label: '底栏对齐与浮岛顺序' })
              Column() {
                this.chipSelectorRow(
                  'align',
                  '底栏整体对齐',
                  '可将导航胶囊整体靠右/靠左单手操作，或与搜索圆钮左右分开',
                  ALIGN_OPTIONS,
                  (id: string) => {
                    this.save((c: AppSettings) => {
                      c.dockBarAlign = id;
                    });
                  }
                )

                if (this.visibleSlotOrderList().length > 1) {
                  SettingsDivider()
                  Column({ space: 2 }) {
                    Text('底栏浮岛从左到右顺序')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .width('100%')
                    Text('点击上下箭头即可调换「主导航胶囊」与「搜索 / Story 圆钮」的左右位置')
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .lineHeight(16)
                      .width('100%')
                  }
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 10, bottom: 4 })

                  ForEach(this.visibleSlotOrderList(), (slotId: string) => {
                    if (this.visibleSlotOrderList().indexOf(slotId) > 0) {
                      SettingsDivider()
                    }
                    Row({ space: 8 }) {
                      Text(String(this.visibleSlotOrderList().indexOf(slotId) + 1))
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.accent)
                        .width(22)
                        .height(22)
                        .textAlign(TextAlign.Center)
                        .borderRadius(11)
                        .backgroundColor(Tokens.accentSoft)

                      Text(dockSlotLabel(slotId))
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                        .layoutWeight(1)

                      SymbolGlyph($r('sys.symbol.chevron_up'))
                        .fontSize(16)
                        .fontColor([this.visibleSlotOrderList().indexOf(slotId) > 0 ? Tokens.dim : Tokens.line])
                        .padding(6)
                        .onClick(() => {
                          if (this.visibleSlotOrderList().indexOf(slotId) > 0) {
                            Haptics.tick();
                            this.moveVisibleSlot(slotId, -1);
                          }
                        })
                      SymbolGlyph($r('sys.symbol.chevron_down'))
                        .fontSize(16)
                        .fontColor([this.visibleSlotOrderList().indexOf(slotId) < this.visibleSlotOrderList().length - 1 ? Tokens.dim : Tokens.line])
                        .padding(6)
                        .onClick(() => {
                          if (this.visibleSlotOrderList().indexOf(slotId) < this.visibleSlotOrderList().length - 1) {
                            Haptics.tick();
                            this.moveVisibleSlot(slotId, 1);
                          }
                        })
                    }
                    .width('100%')
                    .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                    .alignItems(VerticalAlign.Center)
                  }, (slotId: string) => 'slot_' + slotId + '_' + String(this.visibleSlotOrderList().indexOf(slotId)))
                }

                if (this.cfg.smartGripOn) {
                  SettingsDivider()
                  SettingsToggleRow({
                    title: '智感握姿自动镜像自定义布局',
                    subtitle: '关闭则严格固定你的自定义排布；开启后左手握持时自动左右镜像底栏',
                    isOn: this.cfg.dockCustomSmartGrip,
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockCustomSmartGrip = v;
                      });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              // 6. 主导航胶囊全部按键自定义
              SettingsGroupTitle({ label: '主导航胶囊按键（从左到右排序与显隐）' })
              if (this.cfg.dockCapsuleItems.indexOf('mine') < 0) {
                SettingsBannerCard({
                  icon: $r('sys.symbol.gearshape'),
                  title: '已自动开启顶栏设置兜底',
                  subtitle: '当前已隐藏底栏「我的」页签，首页、动态与听页顶栏右上角已自动补充「设置」入口，随时可回来调整。'
                })
              }
              Column() {
                ForEach(this.orderedCapsuleEditorIds(), (itemId: string) => {
                  if (this.orderedCapsuleEditorIds().indexOf(itemId) > 0) {
                    SettingsDivider()
                  }
                  SettingsReorderToggleRow({
                    title: dockButtonLabel(itemId),
                    subtitle: this.capsuleItemSubtitle(itemId),
                    isOn: this.cfg.dockCapsuleItems.indexOf(itemId) >= 0,
                    showMoveArrows: this.cfg.dockCapsuleItems.indexOf(itemId) >= 0 && this.cfg.dockCapsuleItems.length > 1,
                    canMoveUp: this.cfg.dockCapsuleItems.indexOf(itemId) > 0,
                    canMoveDown: this.cfg.dockCapsuleItems.indexOf(itemId) >= 0 &&
                      this.cfg.dockCapsuleItems.indexOf(itemId) < this.cfg.dockCapsuleItems.length - 1,
                    onMoveUp: () => {
                      this.moveCapsuleItem(itemId, -1);
                    },
                    onMoveDown: () => {
                      this.moveCapsuleItem(itemId, 1);
                    },
                    onChanged: (val: boolean) => {
                      this.setCapsuleItemEnabled(itemId, val);
                    }
                  })
                }, (itemId: string) => 'dock_btn_' + itemId)
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)
            }

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
