import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  DEFAULT_DOCK_CAPSULE_ITEMS,
  DEFAULT_DOCK_SLOT_ORDER,
  DOCK_ACTION_IDS,
  DOCK_ACTIVE_BG_DEFAULT,
  DOCK_ALIGN_DEFAULT,
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_BOTTOM_OFFSET_MAX,
  DOCK_BOTTOM_OFFSET_MIN,
  DOCK_BOTTOM_OFFSET_PRESETS,
  DOCK_CUSTOM_VERSION_CURRENT,
  DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  DOCK_LABEL_MODE_DEFAULT,
  DOCK_LABEL_MODE_ICON_ONLY,
  DOCK_MAX_BOTTOM_ORBS,
  DOCK_MAX_BOTTOM_ORBS_NO_CAPSULE,
  DOCK_MAX_BOTTOM_TOTAL_ITEMS,
  DOCK_MAX_CAPSULE_ITEMS,
  DOCK_MAX_SPACERS,
  DOCK_MAX_TOP_ITEMS,
  DOCK_PRIMARY_IDS,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_SYSTEM_DEFAULT_HEIGHT_VP,
  DOCK_STORY_POS_DEFAULT,
  DOCK_WIDTH_DEFAULT,
  DockBottomOffsetPreset,
  allocateSpacerToken,
  buildDefaultDockBottomSlots,
  countDockBottomOrbs,
  countDockSpacers,
  countPlacedPrimaryTabs,
  detectDockPresetId,
  dockAlwaysShowSubtitle,
  dockAlwaysShowToast,
  dockBottomOffsetBadge,
  dockButtonLabel,
  dockItemSymbol,
  dockItemTitle,
  dockOrbItemId,
  hasDockSpacer,
  isDockOrbToken,
  isDockPrimaryId,
  isDockSpacerToken,
  isDockStyleTweaksDefault,
  makeDockOrbToken,
  needsFallbackTopSettings,
  normalizeDockBottomOffset,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockCompactViewport,
  shouldAccentDockItemIcon,
  shouldInsertDockSplitPreviewSpacer,
  shouldShowDockActiveBg
} from '../../common/DockConfig';
import {
  DOCK_DYNAMIC_BADGE_COUNT,
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DOCK_DYNAMIC_BADGE_DOT,
  DOCK_DYNAMIC_BADGE_OFF,
  dockDynamicBadgeModeDesc,
  normalizeDockDynamicBadgeMode
} from '../../common/DynamicUnreadPolicy';
import {
  TABLET_NAV_MODE_BOTTOM,
  TABLET_NAV_MODE_DEFAULT,
  TABLET_NAV_MODE_SIDE_LEFT,
  TABLET_NAV_MODE_SIDE_RIGHT,
  TabletNavMode,
  normalizeTabletNavMode,
  tabletNavModeDesc,
  tabletNavModeToast
} from '../../common/TabletNavPolicy';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  HomeTabId,
  homeTabLabel,
  normalizeHomeTabs,
  summarizeHomeTabs
} from '../home/HomeTabsConfig';
import { HomeTabsCustomSheet } from '../home/HomeTabsCustomSheet';
import {
  DockDynamicPreviewBadge,
  PickOption,
  SettingsBannerCard,
  SettingsChipSelectorRow,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsReactiveChipBg,
  settingsReactiveChipFg,
  settingsReactiveOptionLabelColor,
  settingsReactiveToken,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

interface DockPresetItem {
  id: string;
  title: string;
  desc: string;
  symbol: Resource;
}

interface ZoneRect {
  x: number;
  y: number;
  w: number;
  h: number;
  scrollY: number;
}

const DOCK_PRESETS: DockPresetItem[] = [
  {
    id: 'default',
    title: '经典默认',
    desc: '左胶囊 + 右搜索圆钮，100% 保留原版',
    symbol: $r('sys.symbol.rectangle_split_2x1')
  },
  {
    id: 'right_hand',
    title: '右手单手',
    desc: '搜索在左、导航胶囊靠右分开排布',
    symbol: $r('sys.symbol.hand_point_up_tap')
  },
  {
    id: 'top_search',
    title: '顶部搜索',
    desc: '搜索上移顶栏，底栏纯净居中胶囊',
    symbol: $r('sys.symbol.magnifyingglass')
  },
  {
    id: 'right_top_search',
    title: '顶搜靠右',
    desc: '搜索上移顶栏，底栏导航整体靠右',
    symbol: $r('sys.symbol.arrow_right_circle')
  }
];

const LABEL_MODE_OPTIONS: PickOption[] = [
  { id: DOCK_LABEL_MODE_DEFAULT, label: '图标 + 文字' },
  { id: DOCK_LABEL_MODE_ICON_ONLY, label: '仅图标极简态' }
];

const DOCK_WIDTH_OPTIONS: PickOption[] = [
  { id: 'auto', label: '自适应' },
  { id: 'standard', label: '标准' },
  { id: 'compact', label: '紧凑' },
  { id: 'mini', label: '迷你' }
];

const ALIGN_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中' },
  { id: 'right', label: '靠右' },
  { id: 'left', label: '靠左' },
  { id: 'split', label: '左右分开' }
];

const DYNAMIC_BADGE_OPTIONS: PickOption[] = [
  { id: DOCK_DYNAMIC_BADGE_OFF, label: '关闭' },
  { id: DOCK_DYNAMIC_BADGE_COUNT, label: '数字角标' },
  { id: DOCK_DYNAMIC_BADGE_DOT, label: '精简红点' }
];

const TABLET_NAV_CHIP_OPTIONS: PickOption[] = [
  { id: TABLET_NAV_MODE_BOTTOM, label: '底部悬浮' },
  { id: TABLET_NAV_MODE_SIDE_LEFT, label: '可收起左栏' },
  { id: TABLET_NAV_MODE_SIDE_RIGHT, label: '可收起右栏' }
];

const ADD_TARGET_OPTIONS: PickOption[] = [
  { id: 'capsule', label: '主胶囊' },
  { id: 'orb', label: '独立圆钮' },
  { id: 'top', label: '顶栏' }
];

/**
 * 导航栏高自由度可视化编排页：
 * - 总开关默认关闭，100% 保留原有默认体验；
 * - 开启后提供「顶栏槽位区 + 底栏编排区」所见即所得自由拖拽画布，支持直接拖拽排序、跨区拆合、
 *   角标 × 快速移除、点选一键拆合形态（主胶囊 / 独立圆钮 / 顶栏）与快捷微调；
 * - 下方「可用组件库（托盘）」开放 13 个核心/快捷入口与弹性空白间隔（spacer），支持点击快加与长按拖入；
 * - 支持主胶囊「图标+文字 / 仅图标极简态」切换，保留 4 套快捷模板与一键恢复默认。
 */
@Component
export struct SettingsDockCustomPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_dock_custom');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('effectiveUiScale') effectiveUiScale: number = 1.0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private dockOffsetDraft: number = normalizeDockBottomOffset(PrefsStore.settings().dockBottomOffsetVp);
  @State private highlightAnchor: string = '';
  @State private entered: boolean = true;
  @State private homeTabsSheetOpen: boolean = false;

  // 点选态（用于在画布底部展示一键拆合形态与微调条）
  @State private selectedZone: string = ''; // '' | 'capsule' | 'orb' | 'top' | 'spacer' | 'capsule_shell'
  @State private selectedId: string = '';

  // 组件库点击快加的目标位置
  @State private addTarget: string = 'capsule'; // 'capsule' | 'orb' | 'top'

  // 实时拖拽跟手状态（拖拽期间在 draft 上 120fps 实时让位，松手后一次落盘）
  @State private dragActive: boolean = false;
  @State private dragSource: string = ''; // 'capsule' | 'bottom_slot' | 'top_item' | 'tray'
  @State private dragItemId: string = ''; // itemId or 'spacer' or 'capsule'
  @State private dragSlotToken: string = ''; // bottom slot token if dragSource === 'bottom_slot'
  @State private dragGhostX: number = 0;
  @State private dragGhostY: number = 0;
  @State private dragHoverZone: string = ''; // '' | 'top' | 'capsule' | 'bottom' | 'remove'
  @State private dragHintText: string = '';

  @State private draftCapsuleItems: string[] = [];
  @State private draftBottomSlots: string[] = [];
  @State private draftTopItems: string[] = [];

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private scrollY: number = 0;
  private rootOriginX: number = 0;
  private rootOriginY: number = 0;
  private dragStartGlobalX: number = 0;
  private dragStartGlobalY: number = 0;
  private dragLastGlobalX: number = 0;
  private dragLastGlobalY: number = 0;
  private lastLiveSwapAt: number = 0;

  private zoneRects: Map<string, ZoneRect> = new Map<string, ZoneRect>();
  private itemRects: Map<string, ZoneRect> = new Map<string, ZoneRect>();

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
    if (this.dockOffsetDraft !== this.cfg.dockBottomOffsetVp) {
      this.commitDockOffset(this.dockOffsetDraft);
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY, this.animationSpeed);
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.dockOffsetDraft = normalizeDockBottomOffset(this.cfg.dockBottomOffsetVp);
    this.lastRev = this.settingsRev;
    this.validateSelection();
  }

  private tweakChipBg(selected: boolean): string {
    return settingsReactiveChipBg(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private tweakChipFg(selected: boolean, dimInactive: boolean = false): string {
    return settingsReactiveChipFg(selected, this.themeDark, this.pureBlackDark, this.accentRev, dimInactive);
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
    s.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
    this.validateSelection();
  }

  private animateSnap(fn: () => void): void {
    try {
      this.getUIContext().animateTo(Motion.flagshipSnappy(0, this.animationSpeed), fn);
    } catch (_e) {
      fn();
    }
  }

  private validateSelection(): void {
    if (this.selectedZone === '' || this.selectedId === '') {
      return;
    }
    if (!this.cfg.dockCustomOn) {
      this.selectedZone = '';
      this.selectedId = '';
      return;
    }
    if (this.selectedZone === 'capsule') {
      if (this.cfg.dockBottomSlots.indexOf('capsule') < 0 || this.cfg.dockCapsuleItems.indexOf(this.selectedId) < 0) {
        this.selectedZone = '';
        this.selectedId = '';
      }
    } else if (this.selectedZone === 'orb') {
      if (this.cfg.dockBottomSlots.indexOf(makeDockOrbToken(this.selectedId)) < 0) {
        this.selectedZone = '';
        this.selectedId = '';
      }
    } else if (this.selectedZone === 'top') {
      if (this.cfg.dockTopItems.indexOf(this.selectedId) < 0) {
        this.selectedZone = '';
        this.selectedId = '';
      }
    } else if (this.selectedZone === 'spacer') {
      if (this.cfg.dockBottomSlots.indexOf(this.selectedId) < 0) {
        this.selectedZone = '';
        this.selectedId = '';
      }
    } else if (this.selectedZone === 'capsule_shell') {
      if (this.cfg.dockBottomSlots.indexOf('capsule') < 0 || this.cfg.dockCapsuleItems.length === 0) {
        this.selectedZone = '';
        this.selectedId = '';
      }
    }
  }

  private recordZone(key: string, area: Area): void {
    const gx: number = Number(area.globalPosition.x);
    const gy: number = Number(area.globalPosition.y);
    const w: number = Number(area.width);
    const h: number = Number(area.height);
    if (!Number.isFinite(gx) || !Number.isFinite(gy) || !Number.isFinite(w) || !Number.isFinite(h)) {
      return;
    }
    this.zoneRects.set(key, { x: gx, y: gy, w: w, h: h, scrollY: this.scrollY });
  }

  private recordItemRect(key: string, area: Area): void {
    const gx: number = Number(area.globalPosition.x);
    const gy: number = Number(area.globalPosition.y);
    const w: number = Number(area.width);
    const h: number = Number(area.height);
    if (!Number.isFinite(gx) || !Number.isFinite(gy) || !Number.isFinite(w) || !Number.isFinite(h)) {
      return;
    }
    this.itemRects.set(key, { x: gx, y: gy, w: w, h: h, scrollY: this.scrollY });
  }

  private liveRect(raw: ZoneRect | undefined): ZoneRect | undefined {
    if (raw === undefined) {
      return undefined;
    }
    return {
      x: raw.x,
      y: raw.y - (this.scrollY - raw.scrollY),
      w: raw.w,
      h: raw.h,
      scrollY: this.scrollY
    };
  }

  private pointInRect(gx: number, gy: number, rect: ZoneRect | undefined, padX: number = 0, padY: number = 0): boolean {
    if (rect === undefined) {
      return false;
    }
    return gx >= rect.x - padX && gx <= rect.x + rect.w + padX &&
      gy >= rect.y - padY && gy <= rect.y + rect.h + padY;
  }

  // ===================== 当前画布显示数据（拖拽时读取 draft，常态读取 cfg） =====================

  private displayCapsuleItems(): string[] {
    if (!this.cfg.dockCustomOn) {
      return this.cfg.listenEntryOn ? ['home', 'dynamic', 'listen', 'mine'] : ['home', 'dynamic', 'mine'];
    }
    return this.dragActive ? this.draftCapsuleItems : this.cfg.dockCapsuleItems;
  }

  private displayBottomSlots(): string[] {
    if (!this.cfg.dockCustomOn) {
      return buildDefaultDockBottomSlots(this.cfg.storyEntryOn, this.cfg.swapSearchStoryBtn);
    }
    return this.dragActive ? this.draftBottomSlots : this.cfg.dockBottomSlots;
  }

  private displayTopItems(): string[] {
    if (!this.cfg.dockCustomOn) {
      return [];
    }
    return this.dragActive ? this.draftTopItems : this.cfg.dockTopItems;
  }

  private displayNeedsFallbackSettings(): boolean {
    if (!this.cfg.dockCustomOn) {
      return false;
    }
    return needsFallbackTopSettings(
      true,
      this.displayCapsuleItems().join(','),
      this.displayBottomSlots().join(','),
      this.displayTopItems().join(',')
    );
  }

  private displayDockAlign(): string {
    if (!this.cfg.dockCustomOn) {
      return this.cfg.dockLayout === 'split' ? 'split' : 'center';
    }
    return this.cfg.dockBarAlign;
  }

  private displayIconOnly(): boolean {
    if (this.cfg.dockWidth === 'mini') {
      return true;
    }
    return this.cfg.dockCustomOn && this.cfg.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY;
  }

  private firstPrimaryItemId(): string {
    const caps: string[] = this.displayCapsuleItems();
    for (let i = 0; i < caps.length; i++) {
      if (isDockPrimaryId(caps[i])) {
        return caps[i];
      }
    }
    const slots: string[] = this.displayBottomSlots();
    for (let i = 0; i < slots.length; i++) {
      if (isDockOrbToken(slots[i]) && isDockPrimaryId(dockOrbItemId(slots[i]))) {
        return dockOrbItemId(slots[i]);
      }
    }
    return 'home';
  }

  private isBottomTight(): boolean {
    if (!this.cfg.dockCustomOn) {
      return false;
    }
    const caps: string[] = this.displayCapsuleItems();
    const slots: string[] = this.displayBottomSlots();
    const hasCap: boolean = slots.indexOf('capsule') >= 0 && caps.length > 0;
    const orbCount: number = countDockBottomOrbs(slots);
    const total: number = (hasCap ? caps.length : 0) + orbCount;
    return total >= 7 || (hasCap && caps.length >= 5 && orbCount >= 2);
  }

  /** 预览画布底栏可用内宽，按当前浮岛数量自动缩放圆钮/胶囊尺寸，杜绝小屏画布右溢出 */
  private previewDockAvailW(): number {
    const readMax: number = resolveReadingMaxWidth(this.winWidthVp);
    const pageW: number = readMax > 0 ? Math.min(this.winWidthVp, readMax) : this.winWidthVp;
    return Math.max(240, pageW - resolvePagePad(this.winWidthVp) * 2 - 58);
  }

  private previewDockDensity(): number {
    const slots: string[] = this.displayBottomSlots();
    const hasCap: boolean = slots.indexOf('capsule') >= 0 && this.displayCapsuleItems().length > 0;
    const capCount: number = hasCap ? this.displayCapsuleItems().length : 0;
    const orbCount: number = countDockBottomOrbs(slots);
    const spCount: number = countDockSpacers(slots);
    const avail: number = this.previewDockAvailW();
    const baseNeed: number = (hasCap ? (18 + capCount * (this.displayIconOnly() ? 35 : 40)) : 0) +
      orbCount * 42 + spCount * 26 + Math.max(0, slots.length - 1) * 5;
    if (baseNeed <= avail) {
      return 0;
    }
    if (baseNeed <= avail + 34) {
      return 1;
    }
    return 2;
  }

  private previewOrbSize(): number {
    const baseHeight: number = this.currentDockHeightVp();
    const scaled: number = Math.max(30, Math.round(baseHeight * 41 / 58));
    const d: number = this.previewDockDensity();
    if (d >= 2) {
      return Math.min(33, scaled);
    }
    if (d === 1) {
      return Math.min(36, scaled);
    }
    return scaled;
  }

  private currentDockHeightVp(): number {
    const compact: boolean = resolveDockCompactViewport(
      this.winWidthVp,
      this.winHeightVp,
      this.effectiveUiScale,
      this.cfg.dockFollowSystemScale
    );
    return resolveDockBaseOrbSizeVp(this.cfg.dockWidth, compact, this.cfg.dockFollowSystemHeight);
  }

  private previewCapItemMinW(): number {
    const d: number = this.previewDockDensity();
    const capCount: number = this.displayCapsuleItems().length;
    if (this.displayIconOnly()) {
      if (d >= 2) {
        return 25;
      }
      if (d === 1 || capCount >= 5) {
        return 28;
      }
      return 34;
    }
    if (d >= 2) {
      return 27;
    }
    if (d === 1 || capCount >= 5) {
      return 31;
    }
    return 37;
  }

  private previewCapItemPadH(): number {
    const d: number = this.previewDockDensity();
    if (d >= 2) {
      return 2;
    }
    if (d === 1 || this.displayCapsuleItems().length >= 5) {
      return 3.5;
    }
    return 5.5;
  }

  private previewRowSpace(): number {
    const d: number = this.previewDockDensity();
    if (d >= 2) {
      return 3;
    }
    if (d === 1) {
      return 4;
    }
    return 5;
  }

  private previewGripWidth(): number {
    return this.previewDockDensity() >= 2 ? 11 : 15;
  }

  private previewSpacerMinW(): number {
    return this.previewDockDensity() >= 2 ? 18 : 24;
  }

  private canRemoveItem(zone: string, id: string): boolean {
    if (zone === 'spacer') {
      return true;
    }
    if (!isDockPrimaryId(id)) {
      return true;
    }
    const caps: string[] = this.cfg.dockCapsuleItems.slice();
    const slots: string[] = this.cfg.dockBottomSlots.slice();
    const tops: string[] = this.cfg.dockTopItems.slice();
    if (zone === 'capsule') {
      const nextCaps: string[] = caps.filter((x: string) => x !== id);
      return countPlacedPrimaryTabs(nextCaps, nextCaps.length > 0 ? slots : slots.filter((s: string) => s !== 'capsule'), tops) > 0;
    }
    if (zone === 'orb') {
      return countPlacedPrimaryTabs(caps, slots.filter((s: string) => s !== makeDockOrbToken(id)), tops) > 0;
    }
    if (zone === 'top') {
      return countPlacedPrimaryTabs(caps, slots, tops.filter((x: string) => x !== id)) > 0;
    }
    return true;
  }

  private shouldInsertSplitPreviewSpacer(slots: string[], slotToken: string): boolean {
    return shouldInsertDockSplitPreviewSpacer(slots, slotToken, this.displayDockAlign());
  }

  // ===================== 预设与恢复默认 =====================

  private resetToDefault(): void {
    this.selectedZone = '';
    this.selectedId = '';
    this.save((c: AppSettings) => {
      c.dockCustomOn = false;
      c.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
      c.dockSearchPos = DOCK_SEARCH_POS_DEFAULT;
      c.dockStoryPos = c.storyEntryOn ? 'dock_orb' : DOCK_STORY_POS_DEFAULT;
      c.dockBarAlign = DOCK_ALIGN_DEFAULT;
      c.dockLayout = 'center';
      c.dockWidth = DOCK_WIDTH_DEFAULT;
      c.dockLabelMode = DOCK_LABEL_MODE_DEFAULT;
      c.listenEntryOn = true;
      c.dockCapsuleItems = DEFAULT_DOCK_CAPSULE_ITEMS.slice();
      c.dockBottomSlots = buildDefaultDockBottomSlots(c.storyEntryOn, c.swapSearchStoryBtn);
      c.dockTopItems = [];
      c.dockSlotOrder = c.swapSearchStoryBtn
        ? ['capsule', 'search', 'story']
        : DEFAULT_DOCK_SLOT_ORDER.slice();
      c.dockCustomSmartGrip = false;
      c.tabletNavMode = TABLET_NAV_MODE_DEFAULT;
    });
    Toast.ok('已恢复默认导航栏布局');
  }

  private shouldShowDynamicPreviewBadge(zone: string, id: string): boolean {
    if (id !== 'dynamic') {
      return false;
    }
    if (normalizeDockDynamicBadgeMode(this.cfg.dockDynamicBadgeMode) === DOCK_DYNAMIC_BADGE_OFF) {
      return false;
    }
    if (this.cfg.dockCustomOn && !this.dragActive && this.canRemoveItem(zone, id)) {
      return false;
    }
    return true;
  }

  private isStyleTweaksDefault(): boolean {
    return isDockStyleTweaksDefault(
      this.cfg.dockLabelMode,
      this.cfg.dockWidth,
      this.cfg.dockBarAlign,
      this.cfg.dockAlwaysShow,
      this.cfg.dockCustomSmartGrip,
      this.cfg.dockActiveBg,
      this.cfg.dockBottomOffsetVp,
      this.cfg.dockDynamicBadgeMode,
      this.cfg.dockFollowSystemScale,
      this.cfg.dockFollowSystemHeight
    ) && normalizeTabletNavMode(this.cfg.tabletNavMode) === TABLET_NAV_MODE_DEFAULT;
  }

  private commitDockOffset(nextVal: number): void {
    const normalized: number = normalizeDockBottomOffset(nextVal);
    this.dockOffsetDraft = normalized;
    this.save((c: AppSettings) => {
      c.dockBottomOffsetVp = normalized;
    });
  }

  private resetStyleTweaksToDefault(): void {
    this.dockOffsetDraft = DOCK_BOTTOM_OFFSET_DEFAULT;
    this.save((c: AppSettings) => {
      c.dockLabelMode = DOCK_LABEL_MODE_DEFAULT;
      c.dockWidth = DOCK_WIDTH_DEFAULT;
      c.dockBarAlign = DOCK_ALIGN_DEFAULT;
      c.dockAlwaysShow = false;
      c.dockAutoHide = true;
      c.dockCustomSmartGrip = false;
      c.dockActiveBg = DOCK_ACTIVE_BG_DEFAULT;
      c.dockBottomOffsetVp = DOCK_BOTTOM_OFFSET_DEFAULT;
      c.dockFollowSystemScale = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT;
      c.dockFollowSystemHeight = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
      c.dockDynamicBadgeMode = DOCK_DYNAMIC_BADGE_DEFAULT;
      c.tabletNavMode = TABLET_NAV_MODE_DEFAULT;
    });
    AppStorage.setOrCreate('dockHidden', false);
    Toast.ok('已恢复视觉样式与交互微调默认项');
  }

  private applyPreset(presetId: string): void {
    Haptics.tick();
    if (presetId === 'default') {
      this.resetToDefault();
      return;
    }
    this.selectedZone = '';
    this.selectedId = '';
    this.save((c: AppSettings) => {
      c.dockCustomOn = true;
      c.dockCustomVersion = DOCK_CUSTOM_VERSION_CURRENT;
      c.dockLabelMode = DOCK_LABEL_MODE_DEFAULT;
      const basePrimary: string[] = [];
      for (let i = 0; i < c.dockCapsuleItems.length; i++) {
        if (isDockPrimaryId(c.dockCapsuleItems[i]) && basePrimary.indexOf(c.dockCapsuleItems[i]) < 0) {
          basePrimary.push(c.dockCapsuleItems[i]);
        }
      }
      if (basePrimary.length === 0) {
        basePrimary.push('home', 'dynamic');
        if (c.listenEntryOn) {
          basePrimary.push('listen');
        }
        basePrimary.push('mine');
      }
      const keepStoryOrb: boolean = c.storyEntryOn || c.dockBottomSlots.indexOf('orb:story') >= 0;
      c.dockCapsuleItems = basePrimary;
      if (presetId === 'right_hand') {
        c.dockBarAlign = 'split';
        c.dockTopItems = [];
        c.dockBottomSlots = keepStoryOrb
          ? ['orb:search', 'orb:story', 'capsule']
          : ['orb:search', 'capsule'];
      } else if (presetId === 'top_search') {
        c.dockBarAlign = 'center';
        c.dockTopItems = ['search'];
        c.dockBottomSlots = keepStoryOrb ? ['capsule', 'orb:story'] : ['capsule'];
      } else if (presetId === 'right_top_search') {
        c.dockBarAlign = 'right';
        c.dockTopItems = ['search'];
        c.dockBottomSlots = keepStoryOrb ? ['capsule', 'orb:story'] : ['capsule'];
      }
    });
    if (presetId === 'right_hand') {
      Toast.ok('已套用「右手单手」模板，可继续自由拖拽微调');
    } else if (presetId === 'top_search') {
      Toast.ok('已套用「顶部搜索」模板，可继续自由拖拽微调');
    } else if (presetId === 'right_top_search') {
      Toast.ok('已套用「顶搜靠右」模板，可继续自由拖拽微调');
    }
  }

  private currentPresetId(): string {
    return detectDockPresetId(this.cfg);
  }

  // ===================== 增删改查与跨形态一键切换 =====================

  private ensureCustomModeActive(): void {
    if (!this.cfg.dockCustomOn) {
      this.save((c: AppSettings) => {
        c.dockCustomOn = true;
      });
    }
  }

  private removeFromZone(zone: string, id: string): void {
    if (!this.canRemoveItem(zone, id)) {
      Haptics.warn();
      Toast.info('至少保留 1 个核心主页面（首页/动态/听/我的）');
      return;
    }
    Haptics.soft();
    const removedMine: boolean = id === 'mine';
    this.animateSnap(() => {
      this.save((c: AppSettings) => {
        if (zone === 'capsule') {
          c.dockCapsuleItems = c.dockCapsuleItems.filter((x: string) => x !== id);
          if (c.dockCapsuleItems.length === 0) {
            c.dockBottomSlots = c.dockBottomSlots.filter((s: string) => s !== 'capsule');
          }
        } else if (zone === 'orb') {
          c.dockBottomSlots = c.dockBottomSlots.filter((s: string) => s !== makeDockOrbToken(id));
        } else if (zone === 'top') {
          c.dockTopItems = c.dockTopItems.filter((x: string) => x !== id);
        } else if (zone === 'spacer') {
          c.dockBottomSlots = c.dockBottomSlots.filter((s: string) => s !== id);
        }
      });
    });
    if (this.selectedZone === zone && this.selectedId === id) {
      this.selectedZone = '';
      this.selectedId = '';
    }
    if (removedMine && this.displayNeedsFallbackSettings()) {
      Toast.info('已移除「我的」，顶栏已自动保留兜底设置入口');
    } else if (zone === 'spacer') {
      Toast.ok('已移除弹性空白间隔');
    } else {
      Toast.ok('已移除「' + dockItemTitle(id) + '」');
    }
  }

  private addOrMoveItemToTarget(itemId: string, targetZone: string, insertIdx: number = -1): boolean {
    this.ensureCustomModeActive();
    const caps: string[] = this.cfg.dockCapsuleItems.slice();
    const slots: string[] = this.cfg.dockBottomSlots.slice();
    const tops: string[] = this.cfg.dockTopItems.slice();

    if (targetZone === 'top') {
      if (tops.indexOf(itemId) >= 0) {
        this.selectedZone = 'top';
        this.selectedId = itemId;
        Toast.info('「' + dockItemTitle(itemId) + '」已在顶栏中');
        return false;
      }
      if (tops.length >= DOCK_MAX_TOP_ITEMS) {
        Haptics.warn();
        Toast.info('顶栏扩展槽位最多放 ' + String(DOCK_MAX_TOP_ITEMS) + ' 项，请先移除或调换');
        return false;
      }
      Haptics.tap();
      this.animateSnap(() => {
        this.save((c: AppSettings) => {
          c.dockCustomOn = true;
          const nextTop: string[] = c.dockTopItems.slice();
          if (insertIdx >= 0 && insertIdx <= nextTop.length) {
            nextTop.splice(insertIdx, 0, itemId);
          } else {
            nextTop.push(itemId);
          }
          c.dockTopItems = nextTop;
          // 除搜索外，从底栏移动过来时避免重复占位
          if (itemId !== 'search') {
            c.dockCapsuleItems = c.dockCapsuleItems.filter((x: string) => x !== itemId);
            if (c.dockCapsuleItems.length === 0) {
              c.dockBottomSlots = c.dockBottomSlots.filter((s: string) => s !== 'capsule');
            }
            c.dockBottomSlots = c.dockBottomSlots.filter((s: string) => s !== makeDockOrbToken(itemId));
          }
        });
      });
      this.selectedZone = 'top';
      this.selectedId = itemId;
      Toast.ok('已将「' + dockItemTitle(itemId) + '」加入顶栏');
      return true;
    }

    if (targetZone === 'capsule') {
      const alreadyInCap: boolean = slots.indexOf('capsule') >= 0 && caps.indexOf(itemId) >= 0;
      if (alreadyInCap) {
        this.selectedZone = 'capsule';
        this.selectedId = itemId;
        Toast.info('「' + dockItemTitle(itemId) + '」已在主胶囊中');
        return false;
      }
      const comingFromOrb: boolean = slots.indexOf(makeDockOrbToken(itemId)) >= 0;
      const currentOrbs: number = countDockBottomOrbs(slots) - (comingFromOrb ? 1 : 0);
      if (caps.length >= DOCK_MAX_CAPSULE_ITEMS) {
        Haptics.warn();
        Toast.info('主胶囊最多放置 ' + String(DOCK_MAX_CAPSULE_ITEMS) + ' 项，可拆为独立圆钮或放入顶栏');
        return false;
      }
      if (!comingFromOrb && caps.length + currentOrbs >= DOCK_MAX_BOTTOM_TOTAL_ITEMS) {
        Haptics.warn();
        Toast.info('底栏总入口已达上限（' + String(DOCK_MAX_BOTTOM_TOTAL_ITEMS) + ' 项），可移入顶栏或先精简');
        return false;
      }
      Haptics.tap();
      this.animateSnap(() => {
        this.save((c: AppSettings) => {
          c.dockCustomOn = true;
          const orbTok: string = makeDockOrbToken(itemId);
          const orbPos: number = c.dockBottomSlots.indexOf(orbTok);
          const nextSlots: string[] = c.dockBottomSlots.filter((s: string) => s !== orbTok);
          const nextCaps: string[] = c.dockCapsuleItems.filter((x: string) => x !== itemId);
          if (insertIdx >= 0 && insertIdx <= nextCaps.length) {
            nextCaps.splice(insertIdx, 0, itemId);
          } else {
            nextCaps.push(itemId);
          }
          if (nextSlots.indexOf('capsule') < 0) {
            if (orbPos >= 0 && orbPos <= nextSlots.length) {
              nextSlots.splice(orbPos, 0, 'capsule');
            } else {
              nextSlots.unshift('capsule');
            }
          }
          c.dockCapsuleItems = nextCaps;
          c.dockBottomSlots = nextSlots;
          if (itemId !== 'search') {
            c.dockTopItems = c.dockTopItems.filter((x: string) => x !== itemId);
          }
        });
      });
      this.selectedZone = 'capsule';
      this.selectedId = itemId;
      Toast.ok('已将「' + dockItemTitle(itemId) + '」并入主胶囊');
      return true;
    }

    // targetZone === 'orb'
    const orbTok: string = makeDockOrbToken(itemId);
    if (slots.indexOf(orbTok) >= 0) {
      this.selectedZone = 'orb';
      this.selectedId = itemId;
      Toast.info('「' + dockItemTitle(itemId) + '」已是独立圆钮');
      return false;
    }
    const comingFromCap: boolean = slots.indexOf('capsule') >= 0 && caps.indexOf(itemId) >= 0;
    const capAfter: number = comingFromCap ? Math.max(0, caps.length - 1) : caps.length;
    const maxOrbs: number = capAfter > 0 ? DOCK_MAX_BOTTOM_ORBS : DOCK_MAX_BOTTOM_ORBS_NO_CAPSULE;
    const curOrbs: number = countDockBottomOrbs(slots);
    if (curOrbs >= maxOrbs) {
      Haptics.warn();
      Toast.info('底栏独立圆钮最多放置 ' + String(maxOrbs) + ' 个，请先合并或移至顶栏');
      return false;
    }
    if (!comingFromCap && capAfter + curOrbs >= DOCK_MAX_BOTTOM_TOTAL_ITEMS) {
      Haptics.warn();
      Toast.info('底栏总入口已达上限（' + String(DOCK_MAX_BOTTOM_TOTAL_ITEMS) + ' 项），避免小屏溢出');
      return false;
    }
    Haptics.tap();
    this.animateSnap(() => {
      this.save((c: AppSettings) => {
        c.dockCustomOn = true;
        const nextCaps: string[] = c.dockCapsuleItems.filter((x: string) => x !== itemId);
        const capIdx: number = c.dockBottomSlots.indexOf('capsule');
        const nextSlots: string[] = c.dockBottomSlots.slice();
        if (nextCaps.length === 0 && capIdx >= 0) {
          nextSlots.splice(capIdx, 1, orbTok);
        } else if (insertIdx >= 0 && insertIdx <= nextSlots.length) {
          nextSlots.splice(insertIdx, 0, orbTok);
        } else {
          nextSlots.push(orbTok);
        }
        c.dockCapsuleItems = nextCaps;
        c.dockBottomSlots = nextSlots;
        if (itemId !== 'search') {
          c.dockTopItems = c.dockTopItems.filter((x: string) => x !== itemId);
        }
      });
    });
    this.selectedZone = 'orb';
    this.selectedId = itemId;
    Toast.ok('已将「' + dockItemTitle(itemId) + '」设为独立圆钮');
    return true;
  }

  private insertSpacerToBottom(insertIdx: number = -1): void {
    this.ensureCustomModeActive();
    const curCount: number = countDockSpacers(this.cfg.dockBottomSlots);
    if (curCount >= DOCK_MAX_SPACERS) {
      Haptics.warn();
      Toast.info('底栏最多插入 ' + String(DOCK_MAX_SPACERS) + ' 个弹性空白间隔');
      return;
    }
    Haptics.tap();
    let createdTok: string = '';
    this.animateSnap(() => {
      this.save((c: AppSettings) => {
        c.dockCustomOn = true;
        const nextSlots: string[] = c.dockBottomSlots.slice();
        createdTok = allocateSpacerToken(nextSlots);
        let pos: number = insertIdx;
        if (pos < 0 || pos > nextSlots.length) {
          // 默认插在第一个与第二个浮岛之间（例如胶囊与圆钮之间），直观拉开左右间距
          pos = nextSlots.length >= 2 ? 1 : nextSlots.length;
        }
        // 避免紧贴已有 spacer
        if (pos > 0 && isDockSpacerToken(nextSlots[pos - 1])) {
          pos = Math.min(nextSlots.length, pos + 1);
        }
        nextSlots.splice(pos, 0, createdTok);
        c.dockBottomSlots = nextSlots;
      });
    });
    if (createdTok !== '' && this.cfg.dockBottomSlots.indexOf(createdTok) >= 0) {
      this.selectedZone = 'spacer';
      this.selectedId = createdTok;
    }
    Toast.ok('已插入弹性空白间隔，可拖动调整位置');
  }

  private moveSelectedStep(delta: number): void {
    if (this.selectedZone === '' || this.selectedId === '') {
      return;
    }
    Haptics.tick();
    this.animateSnap(() => {
      this.save((c: AppSettings) => {
        if (this.selectedZone === 'capsule') {
          const list: string[] = c.dockCapsuleItems.slice();
          const idx: number = list.indexOf(this.selectedId);
          const target: number = idx + delta;
          if (idx >= 0 && target >= 0 && target < list.length) {
            const tmp: string = list[idx];
            list[idx] = list[target];
            list[target] = tmp;
            c.dockCapsuleItems = list;
          }
        } else if (this.selectedZone === 'top') {
          const list: string[] = c.dockTopItems.slice();
          const idx: number = list.indexOf(this.selectedId);
          const target: number = idx + delta;
          if (idx >= 0 && target >= 0 && target < list.length) {
            const tmp: string = list[idx];
            list[idx] = list[target];
            list[target] = tmp;
            c.dockTopItems = list;
          }
        } else {
          const tok: string = this.selectedZone === 'orb'
            ? makeDockOrbToken(this.selectedId)
            : (this.selectedZone === 'capsule_shell' ? 'capsule' : this.selectedId);
          const list: string[] = c.dockBottomSlots.slice();
          const idx: number = list.indexOf(tok);
          const target: number = idx + delta;
          if (idx >= 0 && target >= 0 && target < list.length) {
            const tmp: string = list[idx];
            list[idx] = list[target];
            list[target] = tmp;
            c.dockBottomSlots = list;
          }
        }
      });
    });
  }

  private canMoveSelected(delta: number): boolean {
    if (this.selectedZone === 'capsule') {
      const idx: number = this.cfg.dockCapsuleItems.indexOf(this.selectedId);
      return idx >= 0 && idx + delta >= 0 && idx + delta < this.cfg.dockCapsuleItems.length;
    }
    if (this.selectedZone === 'top') {
      const idx: number = this.cfg.dockTopItems.indexOf(this.selectedId);
      return idx >= 0 && idx + delta >= 0 && idx + delta < this.cfg.dockTopItems.length;
    }
    const tok: string = this.selectedZone === 'orb'
      ? makeDockOrbToken(this.selectedId)
      : (this.selectedZone === 'capsule_shell' ? 'capsule' : this.selectedId);
    const idx: number = this.cfg.dockBottomSlots.indexOf(tok);
    return idx >= 0 && idx + delta >= 0 && idx + delta < this.cfg.dockBottomSlots.length;
  }

  private itemPlacementBadge(id: string): string {
    const inCap: boolean = this.cfg.dockBottomSlots.indexOf('capsule') >= 0 && this.cfg.dockCapsuleItems.indexOf(id) >= 0;
    const inOrb: boolean = this.cfg.dockBottomSlots.indexOf(makeDockOrbToken(id)) >= 0;
    const inTop: boolean = this.cfg.dockTopItems.indexOf(id) >= 0;
    const count: number = (inCap ? 1 : 0) + (inOrb ? 1 : 0) + (inTop ? 1 : 0);
    if (count >= 2) {
      return '双栏';
    }
    if (inCap) {
      return '胶囊';
    }
    if (inOrb) {
      return '圆钮';
    }
    if (inTop) {
      return '顶栏';
    }
    return '';
  }

  // ===================== 统一跟手拖拽引擎（支持画布内实时弹簧让位 + 跨区拆合 + 拖回托盘删除 + 托盘拖入） =====================

  private resolveFingerGlobal(ev: GestureEvent, fallbackKey: string): [number, number] {
    if (ev.fingerList !== undefined && ev.fingerList.length > 0) {
      const f: FingerInfo = ev.fingerList[0];
      if (Number.isFinite(f.globalX) && Number.isFinite(f.globalY) && (f.globalX > 0 || f.globalY > 0)) {
        return [f.globalX, f.globalY];
      }
    }
    if (this.dragStartGlobalX > 0 || this.dragStartGlobalY > 0) {
      return [this.dragStartGlobalX + ev.offsetX, this.dragStartGlobalY + ev.offsetY];
    }
    const r: ZoneRect | undefined = this.liveRect(this.itemRects.get(fallbackKey));
    if (r !== undefined) {
      return [r.x + r.w * 0.5 + ev.offsetX, r.y + r.h * 0.5 + ev.offsetY];
    }
    return [this.winWidthVp * 0.5, 220];
  }

  private beginDrag(
    source: string,
    itemId: string,
    slotToken: string,
    rectKey: string,
    ev: GestureEvent
  ): void {
    if (!this.cfg.dockCustomOn) {
      this.ensureCustomModeActive();
    }
    const r: ZoneRect | undefined = this.liveRect(this.itemRects.get(rectKey));
    if (ev.fingerList !== undefined && ev.fingerList.length > 0 &&
      (ev.fingerList[0].globalX > 0 || ev.fingerList[0].globalY > 0)) {
      this.dragStartGlobalX = ev.fingerList[0].globalX;
      this.dragStartGlobalY = ev.fingerList[0].globalY;
    } else if (r !== undefined) {
      this.dragStartGlobalX = r.x + r.w * 0.5;
      this.dragStartGlobalY = r.y + r.h * 0.5;
    } else {
      this.dragStartGlobalX = this.winWidthVp * 0.5;
      this.dragStartGlobalY = 220;
    }
    this.dragLastGlobalX = this.dragStartGlobalX;
    this.dragLastGlobalY = this.dragStartGlobalY;
    this.draftCapsuleItems = this.cfg.dockCapsuleItems.slice();
    this.draftBottomSlots = this.cfg.dockBottomSlots.slice();
    this.draftTopItems = this.cfg.dockTopItems.slice();
    this.dragSource = source;
    this.dragItemId = itemId;
    this.dragSlotToken = slotToken;
    this.dragGhostX = this.dragStartGlobalX;
    this.dragGhostY = this.dragStartGlobalY;
    this.dragHoverZone = '';
    this.dragHintText = '拖动调整位置';
    this.lastLiveSwapAt = 0;
    this.dragActive = true;
    Haptics.tap();
  }

  private computeInsertIndexByX(keys: string[], gx: number): number {
    let idx: number = 0;
    for (let i = 0; i < keys.length; i++) {
      const r: ZoneRect | undefined = this.liveRect(this.itemRects.get(keys[i]));
      if (r !== undefined && gx > r.x + r.w * 0.5) {
        idx = i + 1;
      }
    }
    return idx;
  }

  private tryLiveSwapInList(list: string[], movedKey: string, rectPrefix: string, gx: number): boolean {
    const now: number = Date.now();
    if (now - this.lastLiveSwapAt < 100) {
      return false;
    }
    const curIdx: number = list.indexOf(movedKey);
    if (curIdx < 0 || list.length < 2) {
      return false;
    }
    let targetIdx: number = curIdx;
    for (let i = 0; i < list.length; i++) {
      if (i === curIdx) {
        continue;
      }
      const r: ZoneRect | undefined = this.liveRect(this.itemRects.get(rectPrefix + list[i]));
      if (r === undefined) {
        continue;
      }
      const center: number = r.x + r.w * 0.5;
      if (i < curIdx && gx < center - 4) {
        targetIdx = Math.min(targetIdx, i);
      } else if (i > curIdx && gx > center + 4) {
        targetIdx = Math.max(targetIdx, i);
      }
    }
    if (targetIdx !== curIdx) {
      this.lastLiveSwapAt = now;
      list.splice(curIdx, 1);
      list.splice(targetIdx, 0, movedKey);
      Haptics.tick();
      return true;
    }
    return false;
  }

  private updateDrag(ev: GestureEvent, rectKey: string): void {
    if (!this.dragActive) {
      return;
    }
    const pt: [number, number] = this.resolveFingerGlobal(ev, rectKey);
    const gx: number = pt[0];
    const gy: number = pt[1];
    this.dragLastGlobalX = gx;
    this.dragLastGlobalY = gy;
    this.dragGhostX = gx;
    this.dragGhostY = gy;

    const topRect: ZoneRect | undefined = this.liveRect(this.zoneRects.get('top'));
    const capRect: ZoneRect | undefined = this.liveRect(this.zoneRects.get('capsule'));
    const botRect: ZoneRect | undefined = this.liveRect(this.zoneRects.get('bottom'));
    const trayRect: ZoneRect | undefined = this.liveRect(this.zoneRects.get('tray'));

    const inTop: boolean = this.pointInRect(gx, gy, topRect, 24, 26);
    const inCap: boolean = this.pointInRect(gx, gy, capRect, 4, 16);
    const inBot: boolean = this.pointInRect(gx, gy, botRect, 20, 26);
    const inTray: boolean = trayRect !== undefined
      ? (gy >= trayRect.y - 6)
      : (botRect !== undefined && gy > botRect.y + botRect.h + 36);

    const isSpacerDrag: boolean = this.dragItemId === 'spacer' || isDockSpacerToken(this.dragSlotToken);
    const isCapsuleShellDrag: boolean = this.dragSource === 'bottom_slot' && this.dragSlotToken === 'capsule';

    // 1. 拖回组件托盘区域 -> 移除（托盘自身拖出时不显示移除）
    if (this.dragSource !== 'tray' && !isCapsuleShellDrag && inTray) {
      this.dragHoverZone = 'remove';
      this.dragHintText = isSpacerDrag ? '松手移除间隔' : ('松手移除「' + dockButtonLabel(this.dragItemId) + '」');
      return;
    }

    // 2. 顶栏区命中
    if (inTop && !isSpacerDrag && !isCapsuleShellDrag) {
      this.dragHoverZone = 'top';
      if (this.dragSource === 'top_item') {
        this.dragHintText = '顶栏内拖动排序';
        const nextTop: string[] = this.draftTopItems.slice();
        if (this.tryLiveSwapInList(nextTop, this.dragItemId, 'top:', gx)) {
          this.animateSnap(() => {
            this.draftTopItems = nextTop;
          });
        }
      } else {
        this.dragHintText = '松手移至顶栏';
      }
      return;
    }

    // 3. 主胶囊内部命中
    if (inCap && !isSpacerDrag && !isCapsuleShellDrag) {
      this.dragHoverZone = 'capsule';
      if (this.dragSource === 'capsule') {
        this.dragHintText = '主胶囊内排序';
        const nextCaps: string[] = this.draftCapsuleItems.slice();
        if (this.tryLiveSwapInList(nextCaps, this.dragItemId, 'cap:', gx)) {
          this.animateSnap(() => {
            this.draftCapsuleItems = nextCaps;
          });
        }
      } else {
        this.dragHintText = '松手并入主胶囊';
      }
      return;
    }

    // 4. 底栏浮岛槽位区命中
    if (inBot) {
      this.dragHoverZone = 'bottom';
      if (this.dragSource === 'bottom_slot') {
        this.dragHintText = isCapsuleShellDrag ? '拖动调整主胶囊位置' : '底栏浮岛拖动排序';
        const nextSlots: string[] = this.draftBottomSlots.slice();
        if (this.tryLiveSwapInList(nextSlots, this.dragSlotToken, 'slot:', gx)) {
          this.animateSnap(() => {
            this.draftBottomSlots = nextSlots;
          });
        }
      } else if (this.dragSource === 'capsule') {
        this.dragHintText = '松手拆为独立圆钮';
      } else if (isSpacerDrag) {
        this.dragHintText = '松手插入弹性间隔';
      } else {
        this.dragHintText = '松手设为独立圆钮';
      }
      return;
    }

    this.dragHoverZone = '';
    this.dragHintText = this.dragSource === 'tray' ? '拖到上方顶栏或底栏松手' : '拖动调整位置';
  }

  private finishDrag(cancelled: boolean): void {
    if (!this.dragActive) {
      return;
    }
    const source: string = this.dragSource;
    const itemId: string = this.dragItemId;
    const slotToken: string = this.dragSlotToken;
    const hover: string = this.dragHoverZone;
    const gx: number = this.dragLastGlobalX;
    const draftCaps: string[] = this.draftCapsuleItems.slice();
    const draftSlots: string[] = this.draftBottomSlots.slice();
    const draftTops: string[] = this.draftTopItems.slice();

    this.dragActive = false;
    this.dragSource = '';
    this.dragItemId = '';
    this.dragSlotToken = '';
    this.dragHoverZone = '';
    this.dragHintText = '';

    if (cancelled) {
      return;
    }

    // 1. 拖回托盘删除
    if (hover === 'remove' && source !== 'tray') {
      if (source === 'capsule') {
        this.removeFromZone('capsule', itemId);
      } else if (source === 'top_item') {
        this.removeFromZone('top', itemId);
      } else if (source === 'bottom_slot') {
        if (isDockSpacerToken(slotToken)) {
          this.removeFromZone('spacer', slotToken);
        } else if (isDockOrbToken(slotToken)) {
          this.removeFromZone('orb', dockOrbItemId(slotToken));
        }
      }
      return;
    }

    // 2. 从下方托盘拖入上方画布
    if (source === 'tray') {
      if (itemId === 'spacer') {
        if (hover === 'bottom' || hover === 'capsule') {
          const keys: string[] = draftSlots.map((s: string) => 'slot:' + s);
          const idx: number = this.computeInsertIndexByX(keys, gx);
          this.insertSpacerToBottom(idx);
        }
        return;
      }
      if (hover === 'top') {
        const keys: string[] = draftTops.map((t: string) => 'top:' + t);
        this.addOrMoveItemToTarget(itemId, 'top', this.computeInsertIndexByX(keys, gx));
      } else if (hover === 'capsule') {
        const keys: string[] = draftCaps.map((c: string) => 'cap:' + c);
        this.addOrMoveItemToTarget(itemId, 'capsule', this.computeInsertIndexByX(keys, gx));
      } else if (hover === 'bottom') {
        const keys: string[] = draftSlots.map((s: string) => 'slot:' + s);
        this.addOrMoveItemToTarget(itemId, 'orb', this.computeInsertIndexByX(keys, gx));
      }
      return;
    }

    // 3. 胶囊项拖拽结束：排序 / 拆为独立圆钮 / 移至顶栏
    if (source === 'capsule') {
      if (hover === 'top') {
        const keys: string[] = draftTops.map((t: string) => 'top:' + t);
        this.addOrMoveItemToTarget(itemId, 'top', this.computeInsertIndexByX(keys, gx));
        return;
      }
      if (hover === 'bottom') {
        const keys: string[] = draftSlots.map((s: string) => 'slot:' + s);
        this.addOrMoveItemToTarget(itemId, 'orb', this.computeInsertIndexByX(keys, gx));
        return;
      }
      // 胶囊内排序落盘
      if (draftCaps.join(',') !== this.cfg.dockCapsuleItems.join(',')) {
        Haptics.confirm();
        this.save((c: AppSettings) => {
          c.dockCapsuleItems = draftCaps;
        });
        this.selectedZone = 'capsule';
        this.selectedId = itemId;
      }
      return;
    }

    // 4. 底栏浮岛槽位拖拽结束：排序 / 圆钮并入主胶囊 / 圆钮移至顶栏
    if (source === 'bottom_slot') {
      if (isDockOrbToken(slotToken)) {
        const orbId: string = dockOrbItemId(slotToken);
        if (hover === 'capsule') {
          const keys: string[] = draftCaps.map((c: string) => 'cap:' + c);
          this.addOrMoveItemToTarget(orbId, 'capsule', this.computeInsertIndexByX(keys, gx));
          return;
        }
        if (hover === 'top') {
          const keys: string[] = draftTops.map((t: string) => 'top:' + t);
          this.addOrMoveItemToTarget(orbId, 'top', this.computeInsertIndexByX(keys, gx));
          return;
        }
      }
      if (draftSlots.join(',') !== this.cfg.dockBottomSlots.join(',')) {
        Haptics.confirm();
        this.save((c: AppSettings) => {
          c.dockBottomSlots = draftSlots;
        });
        if (slotToken === 'capsule') {
          this.selectedZone = 'capsule_shell';
          this.selectedId = 'capsule';
        } else if (isDockSpacerToken(slotToken)) {
          this.selectedZone = 'spacer';
          this.selectedId = slotToken;
        } else if (isDockOrbToken(slotToken)) {
          this.selectedZone = 'orb';
          this.selectedId = dockOrbItemId(slotToken);
        }
      }
      return;
    }

    // 5. 顶栏项拖拽结束：排序 / 移入主胶囊 / 设为独立圆钮
    if (source === 'top_item') {
      if (hover === 'capsule') {
        const keys: string[] = draftCaps.map((c: string) => 'cap:' + c);
        this.addOrMoveItemToTarget(itemId, 'capsule', this.computeInsertIndexByX(keys, gx));
        return;
      }
      if (hover === 'bottom') {
        const keys: string[] = draftSlots.map((s: string) => 'slot:' + s);
        this.addOrMoveItemToTarget(itemId, 'orb', this.computeInsertIndexByX(keys, gx));
        return;
      }
      if (draftTops.join(',') !== this.cfg.dockTopItems.join(',')) {
        Haptics.confirm();
        this.save((c: AppSettings) => {
          c.dockTopItems = draftTops;
        });
        this.selectedZone = 'top';
        this.selectedId = itemId;
      }
    }
  }

  // ===================== UI Builders =====================

  @Builder
  cornerDeleteBadge(zone: string, id: string) {
    if (this.cfg.dockCustomOn && !this.dragActive && this.canRemoveItem(zone, id)) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(8)
            .fontWeight(FontWeight.Bold)
            .fontColor(['#FFFFFF'])
        }
        .width(14)
        .height(14)
        .borderRadius(7)
        .backgroundColor(this.themeDark ? '#CCEF4444' : '#E6EF4444')
      }
      .width(18)
      .height(18)
      .offset({ x: 5, y: -5 })
      .zIndex(5)
      .onClick(() => {
        this.removeFromZone(zone, id);
      })
    }
  }

  @Builder
  canvasTopBarZone() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        Text('顶栏槽位区')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.dragHoverZone === 'top' ? Tokens.accent : Tokens.dim2)
        if (this.cfg.dockCustomOn) {
          Text(String(this.displayTopItems().length) + '/' + String(DOCK_MAX_TOP_ITEMS))
            .fontSize(10)
            .fontColor(Tokens.dim2)
        }
        Blank()
        if (this.dragHoverZone === 'top') {
          Text('松手放入顶栏')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accent)
        } else if (this.cfg.dockCustomOn && this.displayTopItems().length === 0) {
          Text('可拖入常用直达键')
            .fontSize(10)
            .fontColor(Tokens.dim2)
        }
      }
      .width('100%')

      Row({ space: 6 }) {
        // 左侧模拟频道胶囊（实时同步当前首页顶部频道标签，点按直接打开自定义弹窗）
        Row({ space: 6 }) {
          ForEach(normalizeHomeTabs(this.cfg.homeTabs).slice(0, 3), (tabId: HomeTabId, idx: number) => {
            Text(homeTabLabel(tabId))
              .fontSize(10)
              .maxFontScale(1.1)
              .maxLines(1)
              .fontWeight(idx === 0 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(idx === 0 ? Tokens.accent : Tokens.dim2)
          }, (tabId: HomeTabId) => 'dc_ht_prev_' + tabId)
          if (normalizeHomeTabs(this.cfg.homeTabs).length > 3) {
            Text('...')
              .fontSize(9.5)
              .fontColor(Tokens.dim2)
          }
        }
        .id('dock_custom_home_tabs_preview')
        .height(28)
        .padding({ left: 10, right: 10 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border({ width: 0.6, color: Tokens.line })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
        .onClick(() => {
          Haptics.tap();
          this.homeTabsSheetOpen = true;
        })

        Blank()

        // 右侧顶栏操作区（含固定切列钮 + 可自由拖拽增删的扩展圆钮）
        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
              .fontSize(11)
              .fontColor([Tokens.dim2])
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border({ width: 0.6, color: Tokens.lineSoft })
          .opacity(0.7)

          ForEach(this.displayTopItems(), (id: string) => {
            Stack({ alignContent: Alignment.TopEnd }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(dockItemSymbol(id, false))
                  .fontSize(13)
                  .fontColor([
                    (this.selectedZone === 'top' && this.selectedId === id) || shouldAccentDockItemIcon(id, false)
                      ? Tokens.accent
                      : Tokens.fg
                  ])
              }
              .width(32)
              .height(32)
              .borderRadius(16)
              .backgroundColor(
                this.selectedZone === 'top' && this.selectedId === id
                  ? Tokens.accentSoft
                  : Mat.cardBg(this.hdsOn)
              )
              .border({
                width: this.selectedZone === 'top' && this.selectedId === id ? 1.4 : 0.8,
                color: this.selectedZone === 'top' && this.selectedId === id ? Tokens.accent : Tokens.line
              })
              .onClick(() => {
                if (!this.cfg.dockCustomOn) {
                  return;
                }
                Haptics.tick();
                this.selectedZone = (this.selectedZone === 'top' && this.selectedId === id) ? '' : 'top';
                this.selectedId = this.selectedZone === 'top' ? id : '';
              })

              if (this.shouldShowDynamicPreviewBadge('top', id)) {
                DockDynamicPreviewBadge({
                  mode: this.cfg.dockDynamicBadgeMode,
                  dotSize: 6.5,
                  countFontSize: 7.5,
                  countMinWidth: 12,
                  countPadH: 3,
                  dotOffsetX: 1,
                  dotOffsetY: -1,
                  countOffsetX: 3,
                  countOffsetY: -3
                })
              }

              this.cornerDeleteBadge('top', id)
            }
            .width(32)
            .height(32)
            .opacity(this.dragActive && this.dragSource === 'top_item' && this.dragItemId === id ? 0.25 : 1)
            .scale({
              x: this.dragActive && this.dragSource === 'top_item' && this.dragItemId === id ? 0.86 : 1,
              y: this.dragActive && this.dragSource === 'top_item' && this.dragItemId === id ? 0.86 : 1
            })
            .animation(Motion.flagshipSnappy(0, this.animationSpeed))
            .onAreaChange((_o: Area, n: Area) => {
              this.recordItemRect('top:' + id, n);
            })
            .gesture(
              PanGesture({ direction: PanDirection.All, distance: 6 })
                .onActionStart((ev: GestureEvent) => {
                  if (!this.cfg.dockCustomOn) {
                    return;
                  }
                  this.beginDrag('top_item', id, '', 'top:' + id, ev);
                })
                .onActionUpdate((ev: GestureEvent) => {
                  this.updateDrag(ev, 'top:' + id);
                })
                .onActionEnd(() => {
                  this.finishDrag(false);
                })
                .onActionCancel(() => {
                  this.finishDrag(true);
                })
            )
          }, (id: string) => 'cv_top_' + id)

          // 防死锁兜底设置指示
          if (this.displayNeedsFallbackSettings()) {
            Stack({ alignContent: Alignment.TopEnd }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(12)
                  .fontColor([Tokens.accent])
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(Tokens.accentSoft)
              .border({ width: 1, style: BorderStyle.Dashed, color: Tokens.accent })

              Text('保')
                .fontSize(7.5)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 3, right: 3, top: 0.5, bottom: 0.5 })
                .borderRadius(6)
                .backgroundColor(Tokens.accent)
                .offset({ x: 3, y: -3 })
            }
            .width(30)
            .height(30)
            .onClick(() => {
              Haptics.tick();
              Toast.info('已移除「我的」且未添加「设置」，顶栏自动保留兜底设置入口');
            })
          }

          // 顶栏快速添加占位钮
          if (this.cfg.dockCustomOn && this.displayTopItems().length < DOCK_MAX_TOP_ITEMS) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(12)
                .fontColor([this.addTarget === 'top' ? Tokens.accent : Tokens.dim2])
            }
            .width(28)
            .height(28)
            .borderRadius(14)
            .backgroundColor(this.addTarget === 'top' ? Tokens.accentSoft : Color.Transparent)
            .border({
              width: 1,
              style: BorderStyle.Dashed,
              color: this.addTarget === 'top' ? Tokens.accent : Tokens.line
            })
            .onClick(() => {
              Haptics.tick();
              this.addTarget = 'top';
              Toast.info('已选中「顶栏」作为添加目标，点击下方组件即可加入');
            })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 6, bottom: 6 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(
        this.dragHoverZone === 'top'
          ? Tokens.accentSoft
          : (this.themeDark ? '#14FFFFFF' : '#0A0F172A')
      )
      .border({
        width: this.dragHoverZone === 'top' ? 1.4 : 0.6,
        style: this.dragHoverZone === 'top' ? BorderStyle.Dashed : BorderStyle.Solid,
        color: this.dragHoverZone === 'top' ? Tokens.accent : Tokens.lineSoft
      })
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .alignItems(VerticalAlign.Center)
      .onAreaChange((_o: Area, n: Area) => {
        this.recordZone('top', n);
      })
    }
    .width('100%')
  }

  @Builder
  canvasBottomSlotView(slotToken: string) {
    if (slotToken === 'capsule') {
      Row({ space: 2 }) {
        // 主胶囊整体拖动手柄（允许整体拖动胶囊与其他圆钮/间隔换位）
        if (this.cfg.dockCustomOn && this.displayBottomSlots().length > 1) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
              .fontSize(11)
              .fontColor([
                this.selectedZone === 'capsule_shell' ? Tokens.accent : Tokens.dim2
              ])
          }
          .width(this.previewGripWidth())
          .height(34)
          .borderRadius(7)
          .backgroundColor(this.selectedZone === 'capsule_shell' ? Tokens.accentSoft : Color.Transparent)
          .onClick(() => {
            Haptics.tick();
            this.selectedZone = this.selectedZone === 'capsule_shell' ? '' : 'capsule_shell';
            this.selectedId = this.selectedZone === 'capsule_shell' ? 'capsule' : '';
          })
          .gesture(
            PanGesture({ direction: PanDirection.All, distance: 6 })
              .onActionStart((ev: GestureEvent) => {
                this.beginDrag('bottom_slot', 'capsule', 'capsule', 'slot:capsule', ev);
              })
              .onActionUpdate((ev: GestureEvent) => {
                this.updateDrag(ev, 'slot:capsule');
              })
              .onActionEnd(() => {
                this.finishDrag(false);
              })
              .onActionCancel(() => {
                this.finishDrag(true);
              })
          )
        }

        ForEach(this.displayCapsuleItems(), (id: string) => {
          Stack({ alignContent: Alignment.TopEnd }) {
            Column({ space: this.displayIconOnly() ? 0 : 1 }) {
              SymbolGlyph(dockItemSymbol(id, id === this.firstPrimaryItemId()))
                .fontSize(
                  this.displayIconOnly()
                    ? (this.previewDockDensity() >= 2 ? 14 : 15.5)
                    : (this.previewDockDensity() >= 2 ? 11.5 : (this.displayCapsuleItems().length >= 5 ? 12.5 : 13.5))
                )
                .maxFontScale(1.1)
                .fontColor([
                  (this.selectedZone === 'capsule' && this.selectedId === id) ||
                    shouldAccentDockItemIcon(id, id === this.firstPrimaryItemId())
                    ? Tokens.accent
                    : Tokens.fg
                ])
              if (!this.displayIconOnly()) {
                Text(dockButtonLabel(id))
                  .fontSize(this.previewDockDensity() >= 2 ? 7.5 : (this.displayCapsuleItems().length >= 5 ? 8 : 8.5))
                  .maxFontScale(1.1)
                  .maxLines(1)
                  .fontWeight(id === this.firstPrimaryItemId() ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(
                    (this.selectedZone === 'capsule' && this.selectedId === id) || id === this.firstPrimaryItemId()
                      ? Tokens.accent
                      : Tokens.dim
                  )
              }
            }
            .height(this.previewDockDensity() >= 2 ? 34 : 38)
            .constraintSize({
              minWidth: this.previewCapItemMinW()
            })
            .padding({
              left: this.previewCapItemPadH(),
              right: this.previewCapItemPadH()
            })
            .borderRadius(Tokens.rPill)
            .backgroundColor(
              this.selectedZone === 'capsule' && this.selectedId === id
                ? Tokens.accentSoft
                : (shouldShowDockActiveBg(id === this.firstPrimaryItemId(), this.cfg.dockActiveBg)
                  ? Tokens.accentSoft
                  : Color.Transparent)
            )
            .border({
              width: this.selectedZone === 'capsule' && this.selectedId === id ? 1.3 : 0,
              color: this.selectedZone === 'capsule' && this.selectedId === id ? Tokens.accent : Color.Transparent
            })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              if (!this.cfg.dockCustomOn) {
                return;
              }
              Haptics.tick();
              this.selectedZone = (this.selectedZone === 'capsule' && this.selectedId === id) ? '' : 'capsule';
              this.selectedId = this.selectedZone === 'capsule' ? id : '';
            })

            if (this.shouldShowDynamicPreviewBadge('capsule', id)) {
              DockDynamicPreviewBadge({
                mode: this.cfg.dockDynamicBadgeMode,
                dotSize: 6,
                countFontSize: 7,
                countMinWidth: 11,
                countPadH: 2.5,
                dotOffsetX: -3,
                dotOffsetY: 3,
                countOffsetX: -2,
                countOffsetY: 1
              })
            }

            this.cornerDeleteBadge('capsule', id)
          }
          .opacity(this.dragActive && this.dragSource === 'capsule' && this.dragItemId === id ? 0.25 : 1)
          .scale({
            x: this.dragActive && this.dragSource === 'capsule' && this.dragItemId === id ? 0.86 : 1,
            y: this.dragActive && this.dragSource === 'capsule' && this.dragItemId === id ? 0.86 : 1
          })
          .animation(Motion.flagshipSnappy(0, this.animationSpeed))
          .onAreaChange((_o: Area, n: Area) => {
            this.recordItemRect('cap:' + id, n);
          })
          .gesture(
            PanGesture({ direction: PanDirection.All, distance: 6 })
              .onActionStart((ev: GestureEvent) => {
                if (!this.cfg.dockCustomOn) {
                  return;
                }
                this.beginDrag('capsule', id, '', 'cap:' + id, ev);
              })
              .onActionUpdate((ev: GestureEvent) => {
                this.updateDrag(ev, 'cap:' + id);
              })
              .onActionEnd(() => {
                this.finishDrag(false);
              })
              .onActionCancel(() => {
                this.finishDrag(true);
              })
          )
        }, (id: string) => 'cv_cap_' + id)
      }
      .height(this.previewDockDensity() >= 2 ? 40 : 44)
      .padding({ left: this.previewDockDensity() >= 2 ? 3 : 4, right: this.previewDockDensity() >= 2 ? 3 : 4 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.cardBg(this.hdsOn))
      .border({
        width: (this.dragHoverZone === 'capsule' || this.selectedZone === 'capsule_shell') ? 1.5 : 0.9,
        color: (this.dragHoverZone === 'capsule' || this.selectedZone === 'capsule_shell') ? Tokens.accent : Tokens.line
      })
      .opacity(this.dragActive && this.dragSource === 'bottom_slot' && this.dragSlotToken === 'capsule' ? 0.3 : 1)
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .alignItems(VerticalAlign.Center)
      .onAreaChange((_o: Area, n: Area) => {
        this.recordZone('capsule', n);
        this.recordItemRect('slot:capsule', n);
      })
    } else if (isDockOrbToken(slotToken)) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          if (
            !(this.selectedZone === 'orb' && this.selectedId === dockOrbItemId(slotToken)) &&
            shouldShowDockActiveBg(dockOrbItemId(slotToken) === this.firstPrimaryItemId(), this.cfg.dockActiveBg)
          ) {
            Row()
              .width(Math.max(18, this.previewOrbSize() - 8))
              .height(Math.max(18, this.previewOrbSize() - 8))
              .borderRadius(Math.max(9, (this.previewOrbSize() - 8) / 2))
              .backgroundColor(Tokens.accentSoft)
          }
          SymbolGlyph(dockItemSymbol(dockOrbItemId(slotToken), dockOrbItemId(slotToken) === this.firstPrimaryItemId()))
            .fontSize(this.previewOrbSize() <= 34 ? 13.5 : 15.5)
            .maxFontScale(1.1)
            .fontColor([
              (this.selectedZone === 'orb' && this.selectedId === dockOrbItemId(slotToken)) ||
                shouldAccentDockItemIcon(dockOrbItemId(slotToken), dockOrbItemId(slotToken) === this.firstPrimaryItemId())
                ? Tokens.accent
                : Tokens.fg
            ])
        }
        .width(this.previewOrbSize())
        .height(this.previewOrbSize())
        .borderRadius(this.previewOrbSize() / 2)
        .backgroundColor(
          this.selectedZone === 'orb' && this.selectedId === dockOrbItemId(slotToken)
            ? Tokens.accentSoft
            : Mat.cardBg(this.hdsOn)
        )
        .border({
          width: this.selectedZone === 'orb' && this.selectedId === dockOrbItemId(slotToken) ? 1.5 : 0.9,
          color: this.selectedZone === 'orb' && this.selectedId === dockOrbItemId(slotToken) ? Tokens.accent : Tokens.line
        })
        .onClick(() => {
          if (!this.cfg.dockCustomOn) {
            return;
          }
          const oid: string = dockOrbItemId(slotToken);
          Haptics.tick();
          this.selectedZone = (this.selectedZone === 'orb' && this.selectedId === oid) ? '' : 'orb';
          this.selectedId = this.selectedZone === 'orb' ? oid : '';
        })

        if (this.shouldShowDynamicPreviewBadge('orb', dockOrbItemId(slotToken))) {
          DockDynamicPreviewBadge({
            mode: this.cfg.dockDynamicBadgeMode,
            dotSize: 6.5,
            countFontSize: 7.5,
            countMinWidth: 12,
            countPadH: 3,
            dotOffsetX: 1,
            dotOffsetY: -1,
            countOffsetX: 2,
            countOffsetY: -2
          })
        }

        this.cornerDeleteBadge('orb', dockOrbItemId(slotToken))
      }
      .width(this.previewOrbSize())
      .height(this.previewOrbSize())
      .opacity(this.dragActive && this.dragSource === 'bottom_slot' && this.dragSlotToken === slotToken ? 0.25 : 1)
      .scale({
        x: this.dragActive && this.dragSource === 'bottom_slot' && this.dragSlotToken === slotToken ? 0.86 : 1,
        y: this.dragActive && this.dragSource === 'bottom_slot' && this.dragSlotToken === slotToken ? 0.86 : 1
      })
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .onAreaChange((_o: Area, n: Area) => {
        this.recordItemRect('slot:' + slotToken, n);
      })
      .gesture(
        PanGesture({ direction: PanDirection.All, distance: 6 })
          .onActionStart((ev: GestureEvent) => {
            if (!this.cfg.dockCustomOn) {
              return;
            }
            this.beginDrag('bottom_slot', dockOrbItemId(slotToken), slotToken, 'slot:' + slotToken, ev);
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.updateDrag(ev, 'slot:' + slotToken);
          })
          .onActionEnd(() => {
            this.finishDrag(false);
          })
          .onActionCancel(() => {
            this.finishDrag(true);
          })
      )
    } else if (isDockSpacerToken(slotToken)) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Row({ space: 2 }) {
          SymbolGlyph($r('sys.symbol.arrow_left_arrow_right'))
            .fontSize(11)
            .fontColor([this.selectedZone === 'spacer' && this.selectedId === slotToken ? Tokens.accent : Tokens.dim2])
        }
        .width('100%')
        .height(34)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(
          this.selectedZone === 'spacer' && this.selectedId === slotToken
            ? Tokens.accentSoft
            : (this.themeDark ? '#18FFFFFF' : '#100F172A')
        )
        .border({
          width: 1.1,
          style: BorderStyle.Dashed,
          color: this.selectedZone === 'spacer' && this.selectedId === slotToken ? Tokens.accent : Tokens.dim2
        })
        .onClick(() => {
          if (!this.cfg.dockCustomOn) {
            return;
          }
          Haptics.tick();
          this.selectedZone = (this.selectedZone === 'spacer' && this.selectedId === slotToken) ? '' : 'spacer';
          this.selectedId = this.selectedZone === 'spacer' ? slotToken : '';
        })

        this.cornerDeleteBadge('spacer', slotToken)
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: this.previewSpacerMinW() })
      .height(this.previewDockDensity() >= 2 ? 30 : 34)
      .opacity(this.dragActive && this.dragSource === 'bottom_slot' && this.dragSlotToken === slotToken ? 0.25 : 1)
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .onAreaChange((_o: Area, n: Area) => {
        this.recordItemRect('slot:' + slotToken, n);
      })
      .gesture(
        PanGesture({ direction: PanDirection.All, distance: 6 })
          .onActionStart((ev: GestureEvent) => {
            if (!this.cfg.dockCustomOn) {
              return;
            }
            this.beginDrag('bottom_slot', 'spacer', slotToken, 'slot:' + slotToken, ev);
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.updateDrag(ev, 'slot:' + slotToken);
          })
          .onActionEnd(() => {
            this.finishDrag(false);
          })
          .onActionCancel(() => {
            this.finishDrag(true);
          })
      )
    }
  }

  @Builder
  canvasBottomDockZone() {
    Column({ space: 5 }) {
      Row({ space: 6 }) {
        Text('底栏编排区')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(
            (this.dragHoverZone === 'bottom' || this.dragHoverZone === 'capsule') ? Tokens.accent : Tokens.dim2
          )
        if (this.cfg.dockCustomOn && this.displayIconOnly()) {
          Text('仅图标态')
            .fontSize(9.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 6, right: 6, top: 1, bottom: 1 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
        }
        Blank()
        if (this.dragHoverZone === 'capsule') {
          Text('松手并入主胶囊')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accent)
        } else if (this.dragHoverZone === 'bottom') {
          Text(this.dragItemId === 'spacer' ? '松手插入间隔' : '松手放入底栏')
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accent)
        } else if (this.isBottomTight() && !this.displayIconOnly()) {
          Text('较紧凑 · 建议切仅图标态')
            .fontSize(10)
            .fontColor('#F59E0B')
        } else if (hasDockSpacer(this.displayBottomSlots())) {
          Text('弹性间隔生效中')
            .fontSize(10)
            .fontColor(Tokens.dim2)
        }
      }
      .width('100%')

      Row({ space: this.previewRowSpace() }) {
        ForEach(this.displayBottomSlots(), (slotToken: string) => {
          this.canvasBottomSlotView(slotToken)
          if (this.shouldInsertSplitPreviewSpacer(this.displayBottomSlots(), slotToken)) {
            Blank()
          }
        }, (slotToken: string) => 'cv_bslot_' + slotToken)
      }
      .width('100%')
      .constraintSize({ minHeight: 54 })
      .padding({ left: 5, right: 5, top: 6, bottom: 6 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(
        this.dragHoverZone === 'bottom'
          ? Tokens.accentSoft
          : (this.themeDark ? '#14FFFFFF' : '#0A0F172A')
      )
      .border({
        width: this.dragHoverZone === 'bottom' ? 1.4 : 0.6,
        style: this.dragHoverZone === 'bottom' ? BorderStyle.Dashed : BorderStyle.Solid,
        color: this.dragHoverZone === 'bottom' ? Tokens.accent : Tokens.lineSoft
      })
      .justifyContent(
        hasDockSpacer(this.displayBottomSlots())
          ? FlexAlign.Start
          : (this.displayDockAlign() === 'right'
            ? FlexAlign.End
            : (this.displayDockAlign() === 'left' ? FlexAlign.Start : FlexAlign.Center))
      )
      .alignItems(VerticalAlign.Center)
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .onAreaChange((_o: Area, n: Area) => {
        this.recordZone('bottom', n);
      })
    }
    .width('100%')
  }

  @Builder
  selectedInspectorStrip() {
    if (this.cfg.dockCustomOn && this.selectedZone !== '' && this.selectedId !== '') {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          if (this.selectedZone === 'spacer') {
            SymbolGlyph($r('sys.symbol.arrow_left_arrow_right'))
              .fontSize(13)
              .fontColor([Tokens.accent])
            Text('弹性空白间隔')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('· 自动撑开左右间距')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          } else if (this.selectedZone === 'capsule_shell') {
            SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
              .fontSize(13)
              .fontColor([Tokens.accent])
            Text('主导航胶囊')
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('· 共 ' + String(this.cfg.dockCapsuleItems.length) + ' 项')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          } else {
            SymbolGlyph(dockItemSymbol(this.selectedId, false))
              .fontSize(14)
              .fontColor([Tokens.accent])
            Text(dockItemTitle(this.selectedId))
              .fontSize(12)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text(
              this.selectedZone === 'capsule'
                ? '· 主胶囊内'
                : (this.selectedZone === 'orb' ? '· 独立圆钮' : '· 顶栏扩展')
            )
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          Blank()
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([Tokens.dim2])
            .padding(4)
            .onClick(() => {
              this.selectedZone = '';
              this.selectedId = '';
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Flex({ wrap: FlexWrap.Wrap }) {
          if (this.selectedZone === 'capsule' || this.selectedZone === 'orb' || this.selectedZone === 'top') {
            Text('主胶囊内')
              .fontSize(11)
              .fontWeight(this.selectedZone === 'capsule' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedZone === 'capsule' ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .margin({ right: 6, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.selectedZone === 'capsule' ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                if (this.selectedZone !== 'capsule') {
                  this.addOrMoveItemToTarget(this.selectedId, 'capsule');
                }
              })

            Text('独立圆钮')
              .fontSize(11)
              .fontWeight(this.selectedZone === 'orb' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedZone === 'orb' ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .margin({ right: 6, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.selectedZone === 'orb' ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                if (this.selectedZone !== 'orb') {
                  this.addOrMoveItemToTarget(this.selectedId, 'orb');
                }
              })

            Text('移至顶栏')
              .fontSize(11)
              .fontWeight(this.selectedZone === 'top' ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.selectedZone === 'top' ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .margin({ right: 6, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.selectedZone === 'top' ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                if (this.selectedZone !== 'top') {
                  this.addOrMoveItemToTarget(this.selectedId, 'top');
                }
              })
          }

          if (this.selectedZone === 'capsule_shell') {
            Text(this.cfg.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY ? '切回图标+文字' : '切仅图标极简态')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .margin({ right: 6, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .onClick(() => {
                Haptics.tick();
                this.save((c: AppSettings) => {
                  c.dockLabelMode = c.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY
                    ? DOCK_LABEL_MODE_DEFAULT
                    : DOCK_LABEL_MODE_ICON_ONLY;
                });
              })
          }

          Text('← 左移')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.canMoveSelected(-1) ? Tokens.fg : Tokens.dim2)
            .opacity(this.canMoveSelected(-1) ? 1 : 0.45)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .margin({ right: 6, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              if (this.canMoveSelected(-1)) {
                this.moveSelectedStep(-1);
              }
            })

          Text('右移 →')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.canMoveSelected(1) ? Tokens.fg : Tokens.dim2)
            .opacity(this.canMoveSelected(1) ? 1 : 0.45)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .margin({ right: 6, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              if (this.canMoveSelected(1)) {
                this.moveSelectedStep(1);
              }
            })

          if (this.selectedZone !== 'capsule_shell') {
            Text('移除')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor('#EF4444')
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .margin({ bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.themeDark ? '#2BEF4444' : '#18EF4444')
              .onClick(() => {
                this.removeFromZone(this.selectedZone, this.selectedId);
              })
          }
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 6 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.themeDark ? '#18FFFFFF' : '#0A0F172A')
      .border({ width: 0.6, color: Tokens.line })
    } else if (this.cfg.dockCustomOn) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.hand_tap'))
          .fontSize(12)
          .fontColor([Tokens.dim2])
        Text('拖动排序或跨区拆合 · 点选切换形态 · 点角标 × 移除')
          .fontSize(10.5)
          .fontColor(Tokens.dim2)
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .padding({ left: 4, right: 4, top: 2 })
      .alignItems(VerticalAlign.Center)
    }
  }

  @Builder
  liveCanvasCard() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        VividSpinIcon({
          symbol: $r('sys.symbol.rectangle_split_2x1'),
          entered: this.entered,
          cardDelay: this.cardDelayOf('dc_c_canvas', 100),
          glyphSize: 20,
          slotSize: 22
        })
        Text(this.cfg.dockCustomOn ? '可视拖拽编排画布' : '实时效果预览')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        if (!this.cfg.dockCustomOn) {
          Text('默认态')
            .fontSize(10)
            .fontColor(Tokens.dim2)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
        }
        Blank()
        if (this.cfg.dockCustomOn) {
          Text('恢复默认')
            .id('dock_custom_reset_btn')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 9, right: 9, top: 3.5, bottom: 3.5 })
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

      // 模拟手机视口容器：上顶栏槽位 + 极简内容示意 + 下底栏编排区
      Column({ space: 8 }) {
        this.canvasTopBarZone()

        // 精简内容占位（兼顾空间感与画布+托盘同屏可见）
        Row({ space: 6 }) {
          Row()
            .layoutWeight(1)
            .height(14)
            .borderRadius(5)
            .backgroundColor(this.themeDark ? '#16FFFFFF' : '#0E0F172A')
          Row()
            .layoutWeight(1)
            .height(14)
            .borderRadius(5)
            .backgroundColor(this.themeDark ? '#16FFFFFF' : '#0E0F172A')
        }
        .width('100%')

        this.canvasBottomDockZone()

        // 模拟底部距屏底留白与手势条（随底栏位置高度偏移实时联动）
        Column() {
          Row()
            .width(72)
            .height(3.5)
            .borderRadius(2)
            .backgroundColor(this.themeDark ? '#58FFFFFF' : '#380F172A')
        }
        .width('100%')
        .padding({
          top: Math.max(2, Math.round(resolveDockBottomMarginVp(this.bottomInset, false, this.dockOffsetDraft) * 0.36)),
          bottom: 2
        })
        .alignItems(HorizontalAlign.Center)
        .animation(Motion.flagshipSnappy(0, this.animationSpeed))
        .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(Tokens.surface2)
      .border({ width: 0.6, color: Tokens.line })

      this.selectedInspectorStrip()
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark))
    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dock_custom', this.winWidthVp))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_c_canvas', 100), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('dc_c_canvas')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('dc_c_canvas', 100), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_c_canvas', n); })
  }

  @Builder
  trayItemChip(id: string) {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(dockItemSymbol(id, false))
            .fontSize(17)
            .maxFontScale(1.1)
            .fontColor([
              this.itemPlacementBadge(id) !== '' || shouldAccentDockItemIcon(id, false) ? Tokens.accent : Tokens.fg
            ])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.itemPlacementBadge(id) !== '' ? Tokens.accentSoft : Tokens.surface2)

        if (this.itemPlacementBadge(id) !== '') {
          Text(this.itemPlacementBadge(id))
            .fontSize(8)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
            .borderRadius(6)
            .backgroundColor(Tokens.accent)
            .offset({ x: 8, y: -3 })
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(8)
              .fontWeight(FontWeight.Bold)
              .fontColor([Tokens.accent])
          }
          .width(14)
          .height(14)
          .borderRadius(7)
          .backgroundColor(Tokens.accentSoft)
          .offset({ x: 5, y: -2 })
        }
      }
      .width(36)
      .height(34)

      Text(dockItemTitle(id))
        .fontSize(10.5)
        .maxFontScale(1.1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontWeight(this.itemPlacementBadge(id) !== '' ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.itemPlacementBadge(id) !== '' ? Tokens.accent : Tokens.fg)
    }
    .width('100%')
    .padding({ top: 7, bottom: 7, left: 4, right: 4 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.themeDark ? '#14FFFFFF' : '#080F172A')
    .border({
      width: 0.6,
      color: this.itemPlacementBadge(id) !== '' ? Tokens.accentSoft : Tokens.lineSoft
    })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onAreaChange((_o: Area, n: Area) => {
      this.recordItemRect('tray:' + id, n);
    })
    .onClick(() => {
      this.addOrMoveItemToTarget(id, this.addTarget);
    })
    .gesture(
      GestureGroup(
        GestureMode.Sequence,
        LongPressGesture({ repeat: false, duration: 160 }),
        PanGesture({ direction: PanDirection.All, distance: 2 })
          .onActionStart((ev: GestureEvent) => {
            this.beginDrag('tray', id, '', 'tray:' + id, ev);
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.updateDrag(ev, 'tray:' + id);
          })
          .onActionEnd(() => {
            this.finishDrag(false);
          })
          .onActionCancel(() => {
            this.finishDrag(true);
          })
      )
    )
  }

  @Builder
  componentTrayCard() {
    Column({ space: 10 }) {
      if (this.dragActive && this.dragSource !== 'tray' && this.dragSlotToken !== 'capsule') {
        // 拖拽已放置按钮时，托盘顶部显示直观的红色移除接收区
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(16)
            .fontColor([this.dragHoverZone === 'remove' ? '#FFFFFF' : '#EF4444'])
          Text(
            this.dragHoverZone === 'remove'
              ? (this.dragItemId === 'spacer' ? '松手即可移除弹性间隔' : ('松手即可移除「' + dockItemTitle(this.dragItemId) + '」'))
              : '拖到此处松手即可移除'
          )
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.dragHoverZone === 'remove' ? '#FFFFFF' : '#EF4444')
        }
        .width('100%')
        .height(42)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.dragHoverZone === 'remove' ? '#EF4444' : (this.themeDark ? '#2CEF4444' : '#1AEF4444'))
        .border({ width: 1.2, style: BorderStyle.Dashed, color: '#EF4444' })
        .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      } else {
        Row({ space: 8 }) {
          VividSpinIcon({
            symbol: $r('sys.symbol.square_grid_2x2'),
            entered: this.entered,
            cardDelay: this.cardDelayOf('dc_c_tray', 300),
            glyphSize: 20,
            slotSize: 22
          })
          Text('可用组件库')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Blank()
          Text('添加到:')
            .fontSize(10.5)
            .fontColor(Tokens.dim2)
          Row({ space: 4 }) {
            ForEach(ADD_TARGET_OPTIONS, (opt: PickOption) => {
              Text(opt.label)
                .fontSize(10.5)
                .fontWeight(this.addTarget === opt.id ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.tweakChipFg(this.addTarget === opt.id, true))
                .padding({ left: 8, right: 8, top: 3.5, bottom: 3.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.tweakChipBg(this.addTarget === opt.id))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(opt.label + (this.addTarget === opt.id ? '，已选中' : ''))
                .onClick(() => {
                  Haptics.tick();
                  this.addTarget = opt.id;
                })
            }, (opt: PickOption) => 'add_t_' + opt.id)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // 1. 核心主视图（4列等宽行，零嵌套滚动干扰）
      Text('核心主视图（至少保留 1 项）')
        .fontSize(11)
        .fontColor(Tokens.dim2)
        .width('100%')
      Row({ space: 7 }) {
        ForEach(DOCK_PRIMARY_IDS, (id: string) => {
          Column() {
            this.trayItemChip(id)
          }
          .layoutWeight(1)
        }, (id: string) => 'tray_p_' + id)
      }
      .width('100%')

      // 2. 快捷功能入口（3列×3行）
      Text('快捷功能入口（点按加入或长按拖入画布）')
        .fontSize(11)
        .fontColor(Tokens.dim2)
        .width('100%')
      Column({ space: 7 }) {
        ForEach([0, 3, 6], (rowStart: number) => {
          Row({ space: 7 }) {
            ForEach(DOCK_ACTION_IDS.slice(rowStart, rowStart + 3), (id: string) => {
              Column() {
                this.trayItemChip(id)
              }
              .layoutWeight(1)
            }, (id: string) => 'tray_a_' + id)
          }
          .width('100%')
        }, (rowStart: number) => 'tray_arow_' + String(rowStart))
      }
      .width('100%')

      // 3. 布局排版组件：弹性空白间隔（Spacer）
      Row({ space: 10 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_left_arrow_right'))
            .fontSize(15)
            .fontColor([Tokens.accent])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(Tokens.accentSoft)

        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('弹性空白间隔')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            Text('已插 ' + String(countDockSpacers(this.cfg.dockBottomSlots)) + '/' + String(DOCK_MAX_SPACERS))
              .fontSize(10)
              .fontColor(Tokens.dim2)
          }
          Text('插入任意浮岛之间自由撑开左右间距，支持长按拖入底栏')
            .fontSize(10.5)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text('+ 插入')
          .fontSize(11)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.themeDark ? '#14FFFFFF' : '#080F172A')
      .border({ width: 0.8, style: BorderStyle.Dashed, color: Tokens.line })
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onAreaChange((_o: Area, n: Area) => {
        this.recordItemRect('tray:spacer', n);
      })
      .onClick(() => {
        this.insertSpacerToBottom();
      })
      .gesture(
        GestureGroup(
          GestureMode.Sequence,
          LongPressGesture({ repeat: false, duration: 160 }),
          PanGesture({ direction: PanDirection.All, distance: 2 })
            .onActionStart((ev: GestureEvent) => {
              this.beginDrag('tray', 'spacer', '', 'tray:spacer', ev);
            })
            .onActionUpdate((ev: GestureEvent) => {
              this.updateDrag(ev, 'tray:spacer');
            })
            .onActionEnd(() => {
              this.finishDrag(false);
            })
            .onActionCancel(() => {
              this.finishDrag(true);
            })
        )
      )
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark))
    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_c_tray', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('dc_c_tray')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('dc_c_tray', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .onAreaChange((_o: Area, n: Area) => {
      this.wave.record('dc_c_tray', n);
      this.recordZone('tray', n);
    })
  }

  @Builder
  presetCardView(item: DockPresetItem) {
    Column({ space: 6 }) {
      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(item.symbol)
            .fontSize(15)
            .fontColor([settingsReactiveToken(
              this.currentPresetId() === item.id ? Tokens.accentInk : Tokens.accent,
              this.themeDark,
              this.pureBlackDark,
              this.accentRev
            )])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(settingsReactiveToken(
          this.currentPresetId() === item.id ? Tokens.accent : Tokens.accentSoft,
          this.themeDark,
          this.pureBlackDark,
          this.accentRev
        ))
        .animation(Motion.flagshipSnappy(0, this.animationSpeed))

        Text(item.title)
          .fontSize(Tokens.fsCaption)
          .fontWeight(this.currentPresetId() === item.id ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(settingsReactiveOptionLabelColor(
            this.currentPresetId() === item.id,
            this.themeDark,
            this.pureBlackDark,
            this.accentRev
          ))
          .layoutWeight(1)
          .maxLines(1)

        if (this.currentPresetId() === item.id) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(14)
            .fontColor([settingsReactiveToken(Tokens.accent, this.themeDark, this.pureBlackDark, this.accentRev)])
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(item.desc)
        .fontSize(10.5)
        .fontColor(Tokens.dim2)
        .lineHeight(14.5)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .layoutWeight(1)
    .padding({ left: 11, right: 11, top: 10, bottom: 10 })
    .borderRadius(Tokens.rLg)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border({
      width: this.currentPresetId() === item.id ? 1.2 : 0.6,
      color: settingsReactiveToken(
        this.currentPresetId() === item.id ? Tokens.accent : Tokens.line,
        this.themeDark,
        this.pureBlackDark,
        this.accentRev
      )
    })
    .animation(Motion.flagshipSnappy(0, this.animationSpeed))
    .accessibilityText(item.title + (this.currentPresetId() === item.id ? '，已选中' : ''))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      this.applyPreset(item.id);
    })
  }

  @Builder
  quickTemplatesSection() {
    SettingsGroupTitle({
      label: '快捷模板（一键起步，支持后续自由拖动改造）',
      entered: this.entered,
      distanceVp: this.cardDist('dc_g_tpl', 620)
    })
      .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_g_tpl', n); })
    Column({ space: 9 }) {
      Row({ space: 9 }) {
        this.presetCardView(DOCK_PRESETS[0])
        this.presetCardView(DOCK_PRESETS[1])
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row({ space: 9 }) {
        this.presetCardView(DOCK_PRESETS[2])
        this.presetCardView(DOCK_PRESETS[3])
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_c_tpl', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('dc_c_tpl')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('dc_c_tpl', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
      : null)
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_c_tpl', n); })
  }

  @Builder
  floatingDragGhost() {
    if (this.dragActive) {
      Column({ space: 4 }) {
        if (this.dragHintText !== '') {
          Text(this.dragHintText)
            .fontSize(10)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dragHoverZone === 'remove' ? '#EF4444' : Tokens.accent)
        }

        Row({ space: 5 }) {
          if (this.dragItemId === 'spacer') {
            SymbolGlyph($r('sys.symbol.arrow_left_arrow_right'))
              .fontSize(15)
              .fontColor([this.dragHoverZone === 'remove' ? '#EF4444' : Tokens.accent])
            Text('弹性间隔')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
          } else if (this.dragItemId === 'capsule') {
            SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
              .fontSize(15)
              .fontColor([Tokens.accent])
            Text('主导航胶囊')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
          } else {
            SymbolGlyph(dockItemSymbol(this.dragItemId, true))
              .fontSize(16)
              .fontColor([this.dragHoverZone === 'remove' ? '#EF4444' : Tokens.accent])
            Text(dockButtonLabel(this.dragItemId))
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
          }
        }
        .padding({ left: 13, right: 13, top: 8, bottom: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border({
          width: 1.5,
          color: this.dragHoverZone === 'remove' ? '#EF4444' : Tokens.accent
        })
        .shadow({
          radius: 18,
          color: this.themeDark ? '#88000000' : '#380F172A',
          offsetX: 0,
          offsetY: 6
        })
        .scale({ x: 1.08, y: 1.08 })
      }
      .alignItems(HorizontalAlign.Center)
      .position({
        x: Math.max(8, Math.min(this.winWidthVp - 110, this.dragGhostX - this.rootOriginX - 52)),
        y: Math.max(40, this.dragGhostY - this.rootOriginY - 56)
      })
      .zIndex(99)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  homeTabsSheet() {
    HomeTabsCustomSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      onClose: () => {
        this.homeTabsSheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '导航栏自定义',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 1. 总开关（默认关闭，100% 保留原有默认体验）
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '启用自定义导航栏',
                  subtitle: this.cfg.dockCustomOn
                    ? '已开启自由编排画布，关闭后立即还原原版默认导航栏'
                    : '默认关闭并保持原版导航栏，开启后可自由拖拽编排全部按键',
                  isOn: this.cfg.dockCustomOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('dc_c_master', 0),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.dockCustomOn = v;
                    });
                    if (!v) {
                      this.selectedZone = '';
                      this.selectedId = '';
                    }
                    Toast.ok(v ? '已开启自由拖拽导航栏编排' : '已关闭自定义，恢复默认导航栏');
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet_square'),
                  title: '首页顶部频道标签',
                  subtitle: '自定义首页左上角频道与官方分区标签（「推荐」必留，1~12 项）与左右顺序',
                  valueText: summarizeHomeTabs(this.cfg.homeTabs),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('dc_c_master', 0),
                  onTap: () => {
                    this.homeTabsSheetOpen = true;
                  }
                })
                  .id('dock_custom_home_tabs_row')
              }
              .id('dock_custom_master_card')
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_c_master', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('dc_c_master')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('dc_c_master', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_c_master', n); })

              // 2. 所见即所得交互式编排画布
              this.liveCanvasCard()

              if (this.cfg.dockCustomOn) {
                if (this.displayNeedsFallbackSettings()) {
                  SettingsBannerCard({
                    icon: $r('sys.symbol.gearshape'),
                    title: '已启用顶栏「设置」防死锁兜底',
                    subtitle: '当前未放置「我的」与「设置」入口，顶栏右上角已自动保留兜底设置圆钮，随时可返回调整。',
                    entered: this.entered,
                    distanceVp: this.cardDist('dc_b_safe', 240)
                  })
                    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_b_safe', n); })
                }

                // 3. 可用组件库（紧贴画布下方，支持同屏直接长按拖入画布或点击快加）
                this.componentTrayCard()

                // 4. 自由视觉样式微调
                Row({ space: 8 }) {
                  Text('视觉样式与交互微调')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim2)
                    .layoutWeight(1)
                  if (!this.isStyleTweaksDefault()) {
                    Text('恢复默认')
                      .id('dock_style_reset_btn')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ left: 9, right: 9, top: 3.5, bottom: 3.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tick();
                        this.resetStyleTweaksToDefault();
                      })
                  }
                }
                .width('100%')
                .padding({ left: 6, right: 2, top: 6, bottom: 2 })
                .alignItems(VerticalAlign.Center)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_g_tweaks', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_g_tweaks', n); })

                Column() {
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.textformat_size_square'),
                    selectedId: this.cfg.dockLabelMode,
                    idPrefix: 'dock_chip_lblmode',
                    title: '主胶囊按键显示模式',
                    subtitle: this.cfg.dockWidth === 'mini'
                      ? '当前底栏尺寸为「迷你」，主胶囊自动以仅图标态展示（切回其他尺寸后恢复）'
                      : '按钮较多时可切换「仅图标极简态」，保持底栏精致不拥挤',
                    options: LABEL_MODE_OPTIONS,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onPick: (id: string) => {
                      this.save((c: AppSettings) => {
                        c.dockLabelMode = id;
                      });
                    }
                  })
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.dot_grid_1x2'),
                    selectedId: this.cfg.dockWidth,
                    idPrefix: 'dock_chip_dockw',
                    title: '底栏尺寸档位',
                    subtitle: '兼容全局沉浸光感强度与窄屏自适应防溢出',
                    options: DOCK_WIDTH_OPTIONS,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onPick: (id: string) => {
                      this.save((c: AppSettings) => {
                        c.dockWidth = id;
                      });
                    }
                  })
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.arrow_left_arrow_right'),
                    selectedId: this.cfg.dockBarAlign,
                    idPrefix: 'dock_chip_align',
                    title: '底栏整体对齐（未插弹性间隔时生效）',
                    subtitle: hasDockSpacer(this.cfg.dockBottomSlots)
                      ? '当前底栏已含「弹性空白间隔」，正按间隔自动分布左右间距'
                      : '可整体靠右/靠左单手操作，或左右分开排布',
                    options: ALIGN_OPTIONS,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onPick: (id: string) => {
                      this.save((c: AppSettings) => {
                        c.dockBarAlign = id;
                      });
                    }
                  })
                  SettingsDivider()
                  Column({ space: 8 }) {
                    Row({ space: 10 }) {
                      VividSpinIcon({
                        symbol: $r('sys.symbol.align_bottom'),
                        entered: this.entered,
                        cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                        glyphSize: 22,
                        slotSize: 24
                      })
                      Column({ space: 2 }) {
                        Text('底部导航栏位置高度')
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        Text('当前距屏底 ' + String(resolveDockBottomMarginVp(this.bottomInset, false, this.dockOffsetDraft)) +
                          ' vp（系统安全区 ' + String(this.bottomInset) + ' vp，底栏高 ' + String(this.currentDockHeightVp()) +
                          ' vp），负值下移贴底、正值上移抬高')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                          .lineHeight(16)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      if (this.dockOffsetDraft !== DOCK_BOTTOM_OFFSET_DEFAULT) {
                        Text('默认')
                          .id('dock_custom_offset_reset_btn')
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 8, right: 8, top: 3.5, bottom: 3.5 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            Haptics.tick();
                            this.commitDockOffset(DOCK_BOTTOM_OFFSET_DEFAULT);
                          })
                      }
                      Text(dockBottomOffsetBadge(this.dockOffsetDraft))
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.accent)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Row({ space: 8 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.minus'))
                          .fontSize(14)
                          .maxFontScale(1.1)
                          .fontColor([Tokens.fg])
                      }
                      .id('dock_custom_offset_minus_btn')
                      .width(30)
                      .height(30)
                      .borderRadius(15)
                      .backgroundColor(Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tick();
                        this.commitDockOffset(this.dockOffsetDraft - 2);
                      })

                      Slider({
                        value: this.dockOffsetDraft,
                        min: DOCK_BOTTOM_OFFSET_MIN,
                        max: DOCK_BOTTOM_OFFSET_MAX,
                        step: 1,
                        style: SliderStyle.OutSet
                      })
                        .id('dock_custom_offset_slider')
                        .layoutWeight(1)
                        .selectedColor(Tokens.accent)
                        .blockColor('#FFFFFF')
                        .trackColor(Tokens.surface3)
                        .onChange((v: number, mode: SliderChangeMode) => {
                          const snapped: number = normalizeDockBottomOffset(v);
                          this.dockOffsetDraft = snapped;
                          if (mode !== SliderChangeMode.Begin && mode !== SliderChangeMode.Moving) {
                            Haptics.tick();
                            this.commitDockOffset(snapped);
                          }
                        })

                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.plus'))
                          .fontSize(14)
                          .maxFontScale(1.1)
                          .fontColor([Tokens.fg])
                      }
                      .id('dock_custom_offset_plus_btn')
                      .width(30)
                      .height(30)
                      .borderRadius(15)
                      .backgroundColor(Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tick();
                        this.commitDockOffset(this.dockOffsetDraft + 2);
                      })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    Flex({ wrap: FlexWrap.Wrap }) {
                      ForEach(DOCK_BOTTOM_OFFSET_PRESETS, (p: DockBottomOffsetPreset) => {
                        Text(p.label + ' ' + (p.offsetVp > 0 ? '+' + String(p.offsetVp) : String(p.offsetVp)) + 'vp')
                          .id('dock_custom_offset_preset_' + p.id)
                          .fontSize(11)
                          .maxFontScale(1.12)
                          .fontWeight(this.dockOffsetDraft === p.offsetVp ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(this.tweakChipFg(this.dockOffsetDraft === p.offsetVp))
                          .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
                          .margin({ right: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(this.tweakChipBg(this.dockOffsetDraft === p.offsetVp))
                          .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                          .accessibilityText(p.label + (this.dockOffsetDraft === p.offsetVp ? '，已选中' : ''))
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            Haptics.tick();
                            this.commitDockOffset(p.offsetVp);
                          })
                      }, (p: DockBottomOffsetPreset) => 'dock_c_off_p_' + p.id)
                    }
                    .width('100%')
                  }
                  .id('dock_custom_bottom_offset_row')
                  .width('100%')
                  .padding({ left: 14, right: 14, top: 11, bottom: 6 })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.aspectratio'),
                    title: '底栏完全跟随系统界面缩放',
                    subtitle: this.cfg.dockFollowSystemScale
                      ? '已开启：底栏高度、宽度、距底间距与图标严格按当前界面缩放（' + Math.round(this.effectiveUiScale * 100) + '%）等比联动'
                      : '开启后调大/调小系统界面缩放时底栏不再误触紧凑收缩，与其他应用保持统一',
                    isOn: this.cfg.dockFollowSystemScale,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockFollowSystemScale = v;
                      });
                    }
                  })
                    .id('dock_custom_follow_sys_scale_toggle')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                    title: '跟随系统高度',
                    subtitle: this.cfg.dockFollowSystemHeight
                      ? '已开启：底栏对齐系统悬浮式底部页签标准高度 ' + String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp'
                      : '关闭时保持当前 ' + String(this.currentDockHeightVp()) + ' vp；开启后统一对齐系统默认高度 ' +
                        String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp',
                    isOn: this.cfg.dockFollowSystemHeight,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockFollowSystemHeight = v;
                      });
                      Toast.ok(v ? '已开启跟随系统高度' : '已恢复自定义底栏高度');
                    }
                  })
                    .id('dock_custom_follow_sys_height_toggle')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.paintpalette'),
                    title: '底部导航栏选中底色',
                    subtitle: this.cfg.dockActiveBg
                      ? '选中底栏页签时叠加主题色柔和底色遮罩（关闭后仅保留实心图标与主题色高亮）'
                      : '已去除选中态底色遮罩，仅以实心图标与主题色高亮标识当前页签',
                    isOn: this.cfg.dockActiveBg,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockActiveBg = v;
                      });
                    }
                  })
                    .id('dock_custom_active_bg_toggle')
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.bolt_fill'),
                    selectedId: normalizeDockDynamicBadgeMode(this.cfg.dockDynamicBadgeMode),
                    idPrefix: 'dock_chip_dynbadge',
                    title: '动态标签新动态角标',
                    subtitle: dockDynamicBadgeModeDesc(this.cfg.dockDynamicBadgeMode),
                    options: DYNAMIC_BADGE_OPTIONS,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onPick: (id: string) => {
                      this.save((c: AppSettings) => {
                        c.dockDynamicBadgeMode = normalizeDockDynamicBadgeMode(id);
                      });
                    }
                  })
                    .id('dock_custom_dyn_badge_row')
                  SettingsDivider()
                  SettingsChipSelectorRow({
                    icon: $r('sys.symbol.uiwindow_split_1x2'),
                    selectedId: normalizeTabletNavMode(this.cfg.tabletNavMode),
                    idPrefix: 'dock_chip_tabletnav',
                    title: '平板 / 大屏导航栏形态',
                    subtitle: tabletNavModeDesc(this.cfg.tabletNavMode),
                    options: TABLET_NAV_CHIP_OPTIONS,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onPick: (id: string) => {
                      const nextMode: TabletNavMode = normalizeTabletNavMode(id);
                      this.save((c: AppSettings) => {
                        c.tabletNavMode = nextMode;
                      });
                      Toast.ok(tabletNavModeToast(nextMode));
                    }
                  })
                    .id('dock_custom_tablet_nav_row')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.align_bottom'),
                    title: '底部导航栏常驻显示',
                    subtitle: dockAlwaysShowSubtitle(this.cfg.dockAlwaysShow),
                    isOn: this.cfg.dockAlwaysShow,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockAlwaysShow = v;
                        c.dockAutoHide = !v;
                      });
                      if (v) {
                        AppStorage.setOrCreate('dockHidden', false);
                      }
                      Toast.ok(dockAlwaysShowToast(v));
                    }
                  })
                    .id('dock_custom_dock_always_show_toggle')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.hand_point_up_tap'),
                    title: '智感握姿自动左右镜像',
                    subtitle: this.cfg.smartGripOn
                      ? '开启后左手握持时自动镜像翻转底栏浮岛与弹性间隔顺序'
                      : '需先在「手势与交互」开启智感握姿，开启后自动随握姿镜像',
                    isOn: this.cfg.dockCustomSmartGrip,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('dc_c_tweaks', 460),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.dockCustomSmartGrip = v;
                      });
                    }
                  })
                }
                .id('dock_style_tweaks_card')
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('dc_c_tweaks', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('dc_c_tweaks')
                })
                .animation(this.useBloom() && this.entered
                  ? Motion.bloomTransformAnimByDist(this.cardDist('dc_c_tweaks', 460), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('dc_c_tweaks', n); })
              }

              // 5. 原有 4 套快捷模板（始终可用，作为快速起步模板）
              this.quickTemplatesSection()

              SettingsBottomSpacer({ baseExtraVp: 84 })
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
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
        .enableScrollInteraction(!this.dragActive)
        .onDidScroll(() => {
          try {
            const off = this.scroller.currentOffset();
            if (off !== undefined && Number.isFinite(off.yOffset)) {
              this.scrollY = off.yOffset;
              this.headerScrolled = FloatingBarSpec.titleScrolledAt(this.scrollY, this.headerScrolled);
            }
          } catch (_e) {
          }
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })

        // 浮层拖拽跟手幽灵预览
        this.floatingDragGhost()

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.homeTabsSheetOpen, this.homeTabsSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.homeTabsSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .onAreaChange((_o: Area, n: Area) => {
        const gx: number = Number(n.globalPosition.x);
        const gy: number = Number(n.globalPosition.y);
        if (Number.isFinite(gx)) {
          this.rootOriginX = gx;
        }
        if (Number.isFinite(gy)) {
          this.rootOriginY = gy;
        }
      })
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
