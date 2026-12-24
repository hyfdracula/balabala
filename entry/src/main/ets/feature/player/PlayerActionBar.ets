import { BiliCoinIcon, resolveBiliCoinIconRes } from '../../common/BiliCoinIcon';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  formatWatchLaterAccessibility,
  formatWatchLaterActionLabel
} from '../../core/api/WatchLaterStateHelper';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  SettingsDivider,
  SettingsReorderToggleRow,
  SettingsToggleRow
} from '../settings/SettingsWidgets';
import {
  ACTION_BAR_COIN,
  ACTION_BAR_FAV,
  ACTION_BAR_LIKE,
  ACTION_BAR_SHARE,
  ACTION_BAR_TRIPLE,
  ACTION_BAR_WATCH_LATER,
  ALL_PLAYER_ACTION_BAR_ITEMS,
  PlayerActionBarConfig,
  PlayerActionBarItemId,
  PlayerActionBarLayoutPlan,
  PlayerActionBarPresetId,
  PlayerActionBarPresetSpec,
  PlayerActionBarSpacingMode,
  buildPlayerActionBarPreset,
  clonePlayerActionBarConfig,
  defaultPlayerActionBarConfig,
  detectPlayerActionBarPreset,
  isPlayerActionBarTripleHidden,
  movePlayerActionBarItem,
  normalizePlayerActionBarConfig,
  orderedPlayerActionBarItemIds,
  playerActionBarItemDesc,
  playerActionBarItemTitle,
  playerActionBarSpacingDesc,
  playerActionBarSpacingLabel,
  resolvePlayerActionBarLayout,
  setPlayerActionBarTripleHidden,
  togglePlayerActionBarItem
} from './PlayerActionBarConfig';
import {
  PlayerIntroSectionStyle,
  resolvePlayerIntroSectionStyle
} from './PlayerInfoBoxStylePolicy';

const ACTION_BAR_PRESET_IDS: PlayerActionBarPresetId[] = [
  'default',
  'anti_misclick',
  'classic_triple',
  'grid_large'
];

const ACTION_BAR_SPACING_MODES: PlayerActionBarSpacingMode[] = [
  'compact',
  'standard',
  'relaxed',
  'grid'
];

const TRIPLE_BTN_LONG_PRESS_HOLD_MS: number = 600;
const LIKE_TRIPLE_LONG_PRESS_HOLD_MS: number = 1350;

/**
 * 播放页可自定义「三连互动横栏」组件：
 * - 统一复用于视频详情简介页、全屏/竖屏播放工具箱与自定义面板实时预览；
 * - 严格按用户配置渲染显示项、顺序、间距/双行大热区排版与独立「三连」键长按防误触；
 * - 通过 onAreaChange 读取真实可用宽度并交由 resolvePlayerActionBarLayout 求解，自适应竖屏、系统小窗、折叠双栏与平板分栏。
 */
@Component
export struct PlayerActionBarView {
  @Prop idPrefix: string = 'player_intro';
  @Prop liked: boolean = false;
  @Prop coined: boolean = false;
  @Prop coinedCount: number = 0;
  @Prop coinCharging: boolean = false;
  @Prop faved: boolean = false;
  @Prop watchLater: boolean = false;
  @Prop tripleCharging: boolean = false;
  @Prop likeCount: number = 0;
  @Prop coinCount: number = 0;
  @Prop favoriteCount: number = 0;
  @Prop shareCount: number = 0;
  @Prop availableWidthVp: number = 358;
  @Prop isCompactSplit: boolean = false;
  @Prop embeddedInSheet: boolean = false;
  @Prop previewMode: boolean = false;
  @Prop previewRev: number = 0;
  @Prop previewConfig: PlayerActionBarConfig = defaultPlayerActionBarConfig();

  onStartTripleCharge: (holdMs: number) => void = () => {};
  onStopTripleCharge: () => void = () => {};
  onLike: () => void = () => {};
  onOpenCoinSheet: () => void = () => {};
  onStartCoinCharge: () => void = () => {};
  onStopCoinCharge: () => void = () => {};
  onOpenFavSheet: () => void = () => {};
  onLongPressFavSheet: () => void = () => {};
  onTriple: () => void = () => {};
  onOpenShareSheet: () => void = () => {};
  onAddWatchLater: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.PLAYER_ACTION_BAR_KEY) actionBarKey: string = '';
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  @State private measuredWidthVp: number = 0;
  @State private activeTripleSource: string = '';

  private lastLikeLongPressAt: number = 0;
  private lastCoinLongPressAt: number = 0;
  private lastFavLongPressAt: number = 0;
  private lastTripleLongPressAt: number = 0;

  private activeConfig(): PlayerActionBarConfig {
    if (this.previewMode) {
      return this.previewRev >= 0
        ? normalizePlayerActionBarConfig(this.previewConfig)
        : normalizePlayerActionBarConfig(this.previewConfig);
    }
    const keyGuard: string = this.actionBarKey;
    return keyGuard.length >= 0
      ? normalizePlayerActionBarConfig(PrefsStore.settings().playerActionBar)
      : defaultPlayerActionBarConfig();
  }

  private effectiveWidthVp(): number {
    if (this.previewMode) {
      return this.availableWidthVp > 120 ? this.availableWidthVp : 340;
    }
    if (this.measuredWidthVp > 120) {
      return this.measuredWidthVp;
    }
    return this.availableWidthVp > 120 ? this.availableWidthVp : (this.isCompactSplit ? 316 : 358);
  }

  private activePlan(): PlayerActionBarLayoutPlan {
    return resolvePlayerActionBarLayout(this.activeConfig(), this.effectiveWidthVp(), this.isCompactSplit);
  }

  private introSecStyle(): PlayerIntroSectionStyle {
    return resolvePlayerIntroSectionStyle(this.playerInfoBoxStyle);
  }

  private useFlatContinuousBar(): boolean {
    return !this.embeddedInSheet && this.introSecStyle().actionBarFlat;
  }

  private isLikeCharging(): boolean {
    return this.tripleCharging && this.activeTripleSource !== ACTION_BAR_TRIPLE;
  }

  private isTripleBtnCharging(): boolean {
    return this.tripleCharging && this.activeTripleSource === ACTION_BAR_TRIPLE;
  }

  private tileBg(charging: boolean, plan: PlayerActionBarLayoutPlan): ResourceColor {
    if (charging) {
      return this.pal.accentSoft;
    }
    if (plan.distinctTileBg) {
      if (this.useFlatContinuousBar()) {
        return Color.Transparent;
      }
      return this.embeddedInSheet ? this.pal.surface : this.pal.surface2;
    }
    return Color.Transparent;
  }

  private tileBorder(charging: boolean, plan: PlayerActionBarLayoutPlan): BorderOptions {
    if (charging) {
      return { width: 0.8, color: this.pal.accent };
    }
    if (plan.distinctTileBg) {
      return { width: this.useFlatContinuousBar() ? 0.75 : 0.5, color: this.useFlatContinuousBar() ? this.pal.line : this.pal.lineSoft };
    }
    return { width: 0, color: Color.Transparent };
  }

  private buttonAccessibility(id: PlayerActionBarItemId): string {
    if (id === ACTION_BAR_LIKE) {
      return '点赞';
    }
    if (id === ACTION_BAR_COIN) {
      return '投币';
    }
    if (id === ACTION_BAR_FAV) {
      return '收藏';
    }
    if (id === ACTION_BAR_TRIPLE) {
      return '一键三连';
    }
    if (id === ACTION_BAR_SHARE) {
      return '转发分享';
    }
    return formatWatchLaterAccessibility(this.watchLater);
  }

  private handlePreviewTap(id: PlayerActionBarItemId): void {
    Haptics.tick();
    const cfg: PlayerActionBarConfig = this.activeConfig();
    if (id === ACTION_BAR_TRIPLE && cfg.tripleLongPressOnly) {
      Toast.info('已开启防误触：实际使用时需长按「三连」才会扣币触发');
      return;
    }
    Toast.info('预览按钮：' + playerActionBarItemTitle(id));
  }

  @Builder
  private itemInner(id: PlayerActionBarItemId) {
    if (id === ACTION_BAR_LIKE) {
      SymbolGlyph(this.liked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
        .fontSize(this.activePlan().iconSizeVp)
        .maxFontScale(1.15)
        .fontColor([(this.liked || this.isLikeCharging()) ? this.pal.accent : this.pal.fg])
        .symbolEffect(Motion.replaceEffect(), this.liked ? 1 : 0)
      Text(this.isLikeCharging() ? '三连充能...' : (this.likeCount > 0 ? Format.count(this.likeCount) : '点赞'))
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor((this.liked || this.isLikeCharging()) ? this.pal.accent : this.pal.dim)
        .contentTransition((this.isLikeCharging() || this.previewMode) ? undefined : Motion.numTransitionIfPos(this.likeCount))
    } else if (id === ACTION_BAR_COIN) {
      BiliCoinIcon({
        filled: this.coined,
        iconSize: this.activePlan().iconSizeVp,
        tintColor: (this.coined || this.coinCharging) ? this.pal.accent : this.pal.fg
      })
      Text(this.coinCharging
        ? '长按投币...'
        : (this.coined
          ? (this.coinedCount >= 2 ? '已投2币' : '已投币')
          : (this.coinCount > 0 ? Format.count(this.coinCount) : '投币')))
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor((this.coined || this.coinCharging) ? this.pal.accent : this.pal.dim)
    } else if (id === ACTION_BAR_FAV) {
      SymbolGlyph(this.faved ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
        .fontSize(this.activePlan().iconSizeVp)
        .maxFontScale(1.15)
        .fontColor([this.faved ? this.pal.accent : this.pal.fg])
        .symbolEffect(Motion.replaceEffect(), this.faved ? 1 : 0)
      Text(this.faved ? '已收藏' : (this.favoriteCount > 0 ? Format.count(this.favoriteCount) : '收藏'))
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor(this.faved ? this.pal.accent : this.pal.dim)
    } else if (id === ACTION_BAR_TRIPLE) {
      SymbolGlyph($r('sys.symbol.bolt_fill'))
        .fontSize(this.activePlan().iconSizeVp)
        .maxFontScale(1.15)
        .fontColor([(this.isTripleBtnCharging() || (this.liked && this.coined && this.faved)) ? this.pal.accent : this.pal.fg])
      Text(this.isTripleBtnCharging()
        ? '长按三连...'
        : (this.activeConfig().tripleLongPressOnly ? '长按三连' : '三连'))
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .fontColor((this.isTripleBtnCharging() || (this.liked && this.coined && this.faved)) ? this.pal.accent : this.pal.dim)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    } else if (id === ACTION_BAR_SHARE) {
      SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
        .fontSize(this.activePlan().iconSizeVp)
        .maxFontScale(1.15)
        .fontColor([this.pal.fg])
      Text(this.shareCount > 0 ? Format.count(this.shareCount) : '转发')
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .fontColor(this.pal.dim)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    } else {
      SymbolGlyph(this.watchLater ? $r('sys.symbol.clock_fill') : $r('sys.symbol.clock'))
        .fontSize(this.activePlan().iconSizeVp)
        .maxFontScale(1.15)
        .fontColor([this.watchLater ? this.pal.accent : this.pal.fg])
        .symbolEffect(Motion.replaceEffect(), this.watchLater ? 1 : 0)
      Text(formatWatchLaterActionLabel(this.watchLater, this.activePlan().useShortLabels))
        .fontSize(this.activePlan().labelFontVp)
        .maxFontScale(1.15)
        .fontColor(this.watchLater ? this.pal.accent : this.pal.dim)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
  }

  private isItemCharging(id: PlayerActionBarItemId): boolean {
    if (id === ACTION_BAR_LIKE) {
      return this.isLikeCharging();
    }
    if (id === ACTION_BAR_COIN) {
      return this.coinCharging;
    }
    if (id === ACTION_BAR_TRIPLE) {
      return this.isTripleBtnCharging();
    }
    return false;
  }

  private triggerLongPressStart(id: PlayerActionBarItemId): void {
    if (this.previewMode) {
      Haptics.tick();
      if (id === ACTION_BAR_TRIPLE && this.activeConfig().tripleLongPressOnly) {
        Toast.ok('长按三连防误触已生效');
      }
      return;
    }
    if (id === ACTION_BAR_LIKE) {
      this.lastLikeLongPressAt = Date.now();
      this.activeTripleSource = ACTION_BAR_LIKE;
      this.onStartTripleCharge(LIKE_TRIPLE_LONG_PRESS_HOLD_MS);
    } else if (id === ACTION_BAR_COIN) {
      this.lastCoinLongPressAt = Date.now();
      this.onStartCoinCharge();
    } else if (id === ACTION_BAR_FAV) {
      this.lastFavLongPressAt = Date.now();
      this.onLongPressFavSheet();
    } else if (id === ACTION_BAR_TRIPLE && this.activeConfig().tripleLongPressOnly) {
      this.lastTripleLongPressAt = Date.now();
      this.activeTripleSource = ACTION_BAR_TRIPLE;
      this.onStartTripleCharge(TRIPLE_BTN_LONG_PRESS_HOLD_MS);
    }
  }

  private triggerLongPressEnd(id: PlayerActionBarItemId): void {
    if (this.previewMode) {
      return;
    }
    if (id === ACTION_BAR_LIKE) {
      this.lastLikeLongPressAt = Date.now();
      if (this.activeTripleSource === ACTION_BAR_LIKE) {
        this.activeTripleSource = '';
      }
      this.onStopTripleCharge();
    } else if (id === ACTION_BAR_COIN) {
      this.lastCoinLongPressAt = Date.now();
      this.onStopCoinCharge();
    } else if (id === ACTION_BAR_TRIPLE && this.activeConfig().tripleLongPressOnly) {
      this.lastTripleLongPressAt = Date.now();
      if (this.activeTripleSource === ACTION_BAR_TRIPLE) {
        this.activeTripleSource = '';
      }
      this.onStopTripleCharge();
    }
  }

  private triggerTap(id: PlayerActionBarItemId): void {
    if (this.previewMode) {
      this.handlePreviewTap(id);
      return;
    }
    if (id === ACTION_BAR_LIKE) {
      if (this.tripleCharging || Date.now() - this.lastLikeLongPressAt < 450) {
        return;
      }
      this.onLike();
    } else if (id === ACTION_BAR_COIN) {
      if (this.coinCharging || Date.now() - this.lastCoinLongPressAt < 450) {
        return;
      }
      this.onOpenCoinSheet();
    } else if (id === ACTION_BAR_FAV) {
      if (Date.now() - this.lastFavLongPressAt < 450) {
        return;
      }
      this.onOpenFavSheet();
    } else if (id === ACTION_BAR_TRIPLE) {
      if (this.tripleCharging || Date.now() - this.lastTripleLongPressAt < 450) {
        return;
      }
      if (this.activeConfig().tripleLongPressOnly) {
        Haptics.soft();
        Toast.info('已开启防误触，请长按「三连」触发一键三连');
        return;
      }
      this.onTriple();
    } else if (id === ACTION_BAR_SHARE) {
      this.onOpenShareSheet();
    } else {
      this.onAddWatchLater();
    }
  }

  @Builder
  private actionButton(id: PlayerActionBarItemId) {
    Column({ space: 4 }) {
      this.itemInner(id)
    }
    .id(this.idPrefix + '_' + id + '_btn')
    .accessibilityText(this.buttonAccessibility(id))
    .width(this.activePlan().fixedItemWidthVp > 0 ? this.activePlan().fixedItemWidthVp : undefined)
    .layoutWeight(this.activePlan().fixedItemWidthVp > 0 ? 0 : 1)
    .constraintSize({ minWidth: 0 })
    .padding({
      left: this.activePlan().itemPadHVp,
      right: this.activePlan().itemPadHVp,
      top: this.activePlan().itemPadVVp,
      bottom: this.activePlan().itemPadVVp
    })
    .borderRadius(this.introSecStyle().actionBarTileRadius)
    .backgroundColor(this.tileBg(this.isItemCharging(id), this.activePlan()))
    .border(this.tileBorder(this.isItemCharging(id), this.activePlan()))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .gesture(
      LongPressGesture({ repeat: false, duration: 350 })
        .onAction(() => {
          this.triggerLongPressStart(id);
        })
        .onActionEnd(() => {
          this.triggerLongPressEnd(id);
        })
        .onActionCancel(() => {
          this.triggerLongPressEnd(id);
        })
    )
    .onClick(() => {
      this.triggerTap(id);
    })
  }

  private rowItemIds(rowIdx: number): PlayerActionBarItemId[] {
    const plan: PlayerActionBarLayoutPlan = this.activePlan();
    if (rowIdx < 0 || rowIdx >= plan.rows.length) {
      return [];
    }
    return plan.rows[rowIdx].ids;
  }

  build() {
    if (this.activePlan().rows.length > 0) {
      Column({ space: this.activePlan().rowGapVp }) {
        Row({ space: this.activePlan().colGapVp }) {
          ForEach(this.rowItemIds(0), (itemId: PlayerActionBarItemId) => {
            this.actionButton(itemId)
          }, (itemId: PlayerActionBarItemId) => this.idPrefix + '_it_' + itemId)
        }
        .width('100%')
        .justifyContent(this.activePlan().fixedItemWidthVp > 0 ? FlexAlign.Center : FlexAlign.Start)
        .alignItems(VerticalAlign.Center)

        if (this.activePlan().rows.length > 1) {
          Row({ space: this.activePlan().colGapVp }) {
            ForEach(this.rowItemIds(1), (itemId: PlayerActionBarItemId) => {
              this.actionButton(itemId)
            }, (itemId: PlayerActionBarItemId) => this.idPrefix + '_it_' + itemId)
          }
          .width('100%')
          .justifyContent(this.activePlan().fixedItemWidthVp > 0 ? FlexAlign.Center : FlexAlign.Start)
          .alignItems(VerticalAlign.Center)
        }
      }
      .id(this.idPrefix + '_action_bar')
      .width('100%')
      .padding({
        left: this.useFlatContinuousBar() ? 0 : this.activePlan().outerPadHVp,
        right: this.useFlatContinuousBar() ? 0 : this.activePlan().outerPadHVp,
        top: this.useFlatContinuousBar() ? Math.max(2, this.activePlan().outerPadVVp - 2) : this.activePlan().outerPadVVp,
        bottom: this.useFlatContinuousBar() ? Math.max(8, this.activePlan().outerPadVVp + 2) : this.activePlan().outerPadVVp
      })
      .borderRadius(this.useFlatContinuousBar()
        ? this.introSecStyle().actionBarRadius
        : (this.embeddedInSheet && this.introSecStyle().continuous ? 6 : Tokens.rCard))
      .backgroundColor(this.useFlatContinuousBar()
        ? Color.Transparent
        : (this.embeddedInSheet ? this.pal.surface2 : Mat.cardBg(this.hdsOn, this.pal)))
      .border(this.useFlatContinuousBar()
        ? (this.introSecStyle().actionBarBottomDivider
          ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
          : { width: 0, color: Color.Transparent })
        : (this.embeddedInSheet ? { width: 0.5, color: this.pal.lineSoft } : Mat.cardBorder(this.hdsOn, this.pal)))
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        if (this.previewMode) {
          return;
        }
        const w: number = Number(newArea.width);
        if (Number.isFinite(w) && w > 120 && Math.abs(w - this.measuredWidthVp) >= 2) {
          this.measuredWidthVp = Math.round(w);
        }
      })
    }
  }
}

/**
 * 「自定义三连互动栏」半模态内容组件：
 * - 实时预览（支持一键切换标准宽 / 小窗窄宽两种视口模拟）、4 套场景预设、4 档间距与双行大热区、
 *   独立「三连」键改长按防误触开关、以及 6 项按钮的自由开关与上下排序；
 * - 统一复用于播放页（工具箱直达，兼容竖屏/小窗/分栏/全屏）与「播放设置 -> 详情页与信息面板」。
 */
@Component
export struct PlayerActionBarCustomizeContent {
  @Prop hdsOn: boolean = true;
  @Prop showMoreSettingsLink: boolean = false;
  onOpenMoreSettings: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 800;
  @StorageLink(StorageKeys.PLAYER_ACTION_BAR_KEY) @Watch('syncFromStore') actionBarKey: string = '';

  @State private cfg: PlayerActionBarConfig = normalizePlayerActionBarConfig(PrefsStore.settings().playerActionBar);
  @State private previewRev: number = 0;
  @State private previewNarrowMode: boolean = false;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    this.cfg = normalizePlayerActionBarConfig(PrefsStore.settings().playerActionBar);
    this.previewRev += 1;
  }

  private save(mutator: (ab: PlayerActionBarConfig) => void): void {
    const s: AppSettings = PrefsStore.settings();
    const nextBar: PlayerActionBarConfig = clonePlayerActionBarConfig(normalizePlayerActionBarConfig(s.playerActionBar));
    mutator(nextBar);
    s.playerActionBar = nextBar;
    PrefsStore.saveSettings(s);
    this.syncFromStore();
  }

  private applyPreset(pid: PlayerActionBarPresetId): void {
    const spec: PlayerActionBarPresetSpec = buildPlayerActionBarPreset(pid);
    Haptics.tick();
    this.save((ab: PlayerActionBarConfig) => {
      ab.items = spec.config.items.slice();
      ab.spacing = spec.config.spacing;
      ab.tripleLongPressOnly = spec.config.tripleLongPressOnly;
    });
    Toast.ok('已应用「' + spec.title + '」方案');
  }

  private resetDefault(): void {
    Haptics.soft();
    this.save((ab: PlayerActionBarConfig) => {
      const def: PlayerActionBarConfig = defaultPlayerActionBarConfig();
      ab.items = def.items.slice();
      ab.spacing = def.spacing;
      ab.tripleLongPressOnly = def.tripleLongPressOnly;
    });
    Toast.info('已恢复默认三连互动栏');
  }

  private setItemEnabled(id: PlayerActionBarItemId, enable: boolean): void {
    this.save((ab: PlayerActionBarConfig) => {
      if (id === ACTION_BAR_TRIPLE) {
        ab.items = setPlayerActionBarTripleHidden(ab.items, !enable);
      } else {
        ab.items = togglePlayerActionBarItem(ab.items, id, enable);
      }
    });
  }

  private setTripleHidden(hide: boolean): void {
    this.save((ab: PlayerActionBarConfig) => {
      ab.items = setPlayerActionBarTripleHidden(ab.items, hide);
    });
    Toast.ok(hide
      ? '已隐藏独立「一键三连」按钮（长按「点赞」仍可三连）'
      : '已恢复显示独立「一键三连」按钮');
  }

  private actionBarItemIcon(id: PlayerActionBarItemId): Resource | undefined {
    if (id === ACTION_BAR_LIKE) {
      return $r('sys.symbol.hand_thumbsup');
    }
    if (id === ACTION_BAR_COIN) {
      return undefined;
    }
    if (id === ACTION_BAR_FAV) {
      return $r('sys.symbol.star');
    }
    if (id === ACTION_BAR_TRIPLE) {
      return $r('sys.symbol.bolt_fill');
    }
    if (id === ACTION_BAR_SHARE) {
      return $r('sys.symbol.arrowshape_turn_up_right');
    }
    return $r('sys.symbol.clock');
  }

  private actionBarItemSvgIcon(id: PlayerActionBarItemId): Resource | undefined {
    return id === ACTION_BAR_COIN ? resolveBiliCoinIconRes(false) : undefined;
  }

  private shouldShowOrderedItemDivider(id: PlayerActionBarItemId): boolean {
    const ordered: PlayerActionBarItemId[] = orderedPlayerActionBarItemIds(this.cfg.items);
    return ordered.length > 0 && ordered[0] !== id;
  }

  private moveItem(id: PlayerActionBarItemId, delta: number): void {
    this.save((ab: PlayerActionBarConfig) => {
      ab.items = movePlayerActionBarItem(ab.items, id, delta);
    });
  }

  private previewWidthVp(): number {
    return this.previewNarrowMode ? 288 : 344;
  }

  private previewPlan(): PlayerActionBarLayoutPlan {
    return resolvePlayerActionBarLayout(this.cfg, this.previewWidthVp(), this.previewNarrowMode);
  }

  private pinPreviewAboveScroll(): boolean {
    return this.winHeightVp >= 540;
  }

  @Builder
  private livePreviewCard() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Text('实时效果预览')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Text(this.cfg.items.length > 0
          ? ('单键约 ' + Math.round(this.previewPlan().estimatedItemWidthVp) + 'vp · 间隔 ' + this.previewPlan().colGapVp + 'vp' +
            (this.previewPlan().autoWrapped ? '（窄屏已自动双行）' : ''))
          : '当前已隐藏全部互动按钮')
          .fontSize(10.5)
          .fontColor(this.pal.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Text(this.previewNarrowMode ? '小窗模拟' : '竖屏模拟')
          .id('action_bar_preview_width_toggle')
          .fontSize(10.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.previewNarrowMode ? this.pal.accent : this.pal.dim)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.previewNarrowMode ? this.pal.accentSoft : this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            this.previewNarrowMode = !this.previewNarrowMode;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.cfg.items.length === 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.eye_slash'))
            .fontSize(15)
            .fontColor([this.pal.dim2])
          Text('已隐藏全部按钮，详情页将收起此横栏；可在下方随时重新开启')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 14, bottom: 14 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
      } else {
        Row() {
          Column() {
            PlayerActionBarView({
              idPrefix: 'action_bar_preview',
              liked: true,
              coined: false,
              faved: false,
              likeCount: 12800,
              coinCount: 3420,
              favoriteCount: 5190,
              shareCount: 860,
              availableWidthVp: this.previewWidthVp(),
              isCompactSplit: this.previewNarrowMode,
              embeddedInSheet: true,
              previewMode: true,
              previewRev: this.previewRev,
              previewConfig: this.cfg
            })
          }
          .width(this.previewNarrowMode ? '84%' : '100%')
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 10, bottom: 10 })
    .borderRadius(Tokens.rLg)
    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
    .border(Mat.cardBorder(this.hdsOn, this.pal))
  }

  @Builder
  private presetAndSpacingControls() {
    Column({ space: 12 }) {
      // 1. 一键三连防误触（首屏直达：一键隐藏独立三连按钮或改为长按触发）
      Column({ space: 6 }) {
        Text('一键三连防误触')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim2)
          .padding({ left: 2 })

        Column() {
          SettingsToggleRow({
            icon: $r('sys.symbol.bolt_fill'),
            title: '隐藏独立「一键三连」按钮',
            subtitle: isPlayerActionBarTripleHidden(this.cfg)
              ? '已从视频详情页与工具箱隐藏独立「三连」按钮（长按「点赞」仍可随时一键三连），避免点收藏时误触'
              : '关闭详情页与工具箱中的独立「三连」按钮，保留其余互动按钮，避免点收藏时误触（长按「点赞」仍可三连）',
            isOn: isPlayerActionBarTripleHidden(this.cfg),
            onChanged: (v: boolean) => {
              this.setTripleHidden(v);
            }
          })
            .id('action_bar_hide_triple_toggle')
          SettingsDivider()
          SettingsToggleRow({
            icon: $r('sys.symbol.hand_tap'),
            title: '独立「三连」键改长按触发',
            subtitle: !isPlayerActionBarTripleHidden(this.cfg)
              ? '开启后轻点独立「三连」键仅提示不扣币，长按充能才执行一键三连'
              : '当前已隐藏独立「三连」键（长按「点赞」仍可随时一键三连）；开启本项将在重新显示后生效',
            isOn: this.cfg.tripleLongPressOnly,
            onChanged: (v: boolean) => {
              this.save((ab: PlayerActionBarConfig) => {
                ab.tripleLongPressOnly = v;
              });
            }
          })
            .id('action_bar_triple_lp_toggle')
        }
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
        .border(Mat.cardBorder(this.hdsOn, this.pal))
        .clip(true)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 2. 快捷方案预设（2x2 均衡栅格）
      Column({ space: 6 }) {
        Text('快捷防误触方案')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim2)
          .padding({ left: 2 })

        Column({ space: 8 }) {
          Row({ space: 8 }) {
            this.presetCard(ACTION_BAR_PRESET_IDS[0])
            this.presetCard(ACTION_BAR_PRESET_IDS[1])
          }
          .width('100%')
          Row({ space: 8 }) {
            this.presetCard(ACTION_BAR_PRESET_IDS[2])
            this.presetCard(ACTION_BAR_PRESET_IDS[3])
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 3. 布局间距与双行大热区
      Column({ space: 8 }) {
        Text('布局间距与排布')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim2)
          .padding({ left: 2 })

        Column({ space: 8 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(ACTION_BAR_SPACING_MODES, (mode: PlayerActionBarSpacingMode) => {
              Text(playerActionBarSpacingLabel(mode))
                .id('action_bar_spacing_' + mode)
                .fontSize(12)
                .fontWeight(this.cfg.spacing === mode ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.cfg.spacing === mode ? this.pal.accentInk : this.pal.fg)
                .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
                .margin({ right: 8, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.cfg.spacing === mode ? this.pal.accent : this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.save((ab: PlayerActionBarConfig) => {
                    ab.spacing = mode;
                  });
                })
            }, (mode: PlayerActionBarSpacingMode) => 'ab_sp_' + mode)
          }
          .width('100%')

          Text(playerActionBarSpacingDesc(this.cfg.spacing))
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16.5)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rLg)
        .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
        .border(Mat.cardBorder(this.hdsOn, this.pal))
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      // 4. 按钮显示项与顺序
      Column({ space: 6 }) {
        Row() {
          Text('按钮显示项与顺序')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim2)
            .padding({ left: 2 })
          Blank()
          Text('已启用 ' + this.cfg.items.length + ' / ' + ALL_PLAYER_ACTION_BAR_ITEMS.length)
            .fontSize(11)
            .fontColor(this.pal.dim2)
        }
        .width('100%')

        Column() {
          ForEach(orderedPlayerActionBarItemIds(this.cfg.items), (itemId: PlayerActionBarItemId) => {
            if (this.shouldShowOrderedItemDivider(itemId)) {
              SettingsDivider()
            }
            SettingsReorderToggleRow({
              icon: this.actionBarItemIcon(itemId),
              svgIcon: this.actionBarItemSvgIcon(itemId),
              title: playerActionBarItemTitle(itemId),
              subtitle: playerActionBarItemDesc(itemId),
              isOn: this.cfg.items.indexOf(itemId) >= 0,
              showMoveArrows: this.cfg.items.indexOf(itemId) >= 0 && this.cfg.items.length > 1,
              canMoveUp: this.cfg.items.indexOf(itemId) > 0,
              canMoveDown: this.cfg.items.indexOf(itemId) >= 0 &&
                this.cfg.items.indexOf(itemId) < this.cfg.items.length - 1,
              onMoveUp: () => {
                this.moveItem(itemId, -1);
              },
              onMoveDown: () => {
                this.moveItem(itemId, 1);
              },
              onChanged: (v: boolean) => {
                this.setItemEnabled(itemId, v);
              }
            })
              .id('action_bar_item_' + itemId)
          }, (itemId: PlayerActionBarItemId) => 'ab_item_stable_' + itemId)
        }
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
        .border(Mat.cardBorder(this.hdsOn, this.pal))
        .clip(true)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      if (this.showMoreSettingsLink) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(15)
            .fontColor([this.pal.dim])
          Text('前往「播放设置」查看更多详情页与信息面板配置')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([this.pal.dim2])
        }
        .id('action_bar_custom_more_settings_btn')
        .width('100%')
        .padding({ left: 14, right: 12, top: 12, bottom: 12 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          Haptics.tap();
          this.onOpenMoreSettings();
        })
      }

      Blank().height(18)
    }
    .width('100%')
  }

  @Builder
  private presetCard(pid: PlayerActionBarPresetId) {
    Column({ space: 3 }) {
      Row({ space: 4 }) {
        Text(buildPlayerActionBarPreset(pid).title)
          .fontSize(12.5)
          .fontWeight(detectPlayerActionBarPreset(this.cfg) === pid ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(detectPlayerActionBarPreset(this.cfg) === pid ? this.pal.accent : this.pal.fg)
          .maxLines(1)
          .layoutWeight(1)
        if (detectPlayerActionBarPreset(this.cfg) === pid) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(12.5)
            .fontColor([this.pal.accent])
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text(buildPlayerActionBarPreset(pid).desc)
        .fontSize(10.5)
        .fontColor(this.pal.dim2)
        .lineHeight(14.5)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
    }
    .id('action_bar_preset_' + pid)
    .layoutWeight(1)
    .padding({ left: 11, right: 10, top: 9, bottom: 9 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(detectPlayerActionBarPreset(this.cfg) === pid ? this.pal.accentSoft : Mat.cardBg(this.hdsOn, this.pal))
    .border({
      width: detectPlayerActionBarPreset(this.cfg) === pid ? 1 : 0.5,
      color: detectPlayerActionBarPreset(this.cfg) === pid ? this.pal.accent : this.pal.lineSoft
    })
    .alignItems(HorizontalAlign.Start)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      this.applyPreset(pid);
    })
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('自定义三连互动栏')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('增减按钮、调整顺序与间距，支持竖屏、小窗、分栏与工具箱同步生效')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .maxLines(2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('恢复默认')
          .id('action_bar_custom_reset_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.resetDefault();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.pinPreviewAboveScroll()) {
        this.livePreviewCard()
      }

      Scroll() {
        Column({ space: 12 }) {
          if (!this.pinPreviewAboveScroll()) {
            this.livePreviewCard()
          }
          this.presetAndSpacingControls()
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.PARENT_FIRST
      })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 10 })
  }
}

/**
 * 独立 0x0 锚点半模态宿主（封装 bindSheet 与内部 @Builder，避免宿主 PlayerPage / SettingsPlayerPage 新增 @Builder）。
 */
@Component
export struct PlayerActionBarSheetHost {
  @Link open: boolean;
  @Prop hdsOn: boolean = true;
  @Prop showMoreSettingsLink: boolean = false;
  buildSheetOpts: (open: boolean) => SheetOptions = () => ({});
  onOpenMoreSettings: () => void = () => {};

  @Builder
  private sheetBody() {
    PlayerActionBarCustomizeContent({
      hdsOn: this.hdsOn,
      showMoreSettingsLink: this.showMoreSettingsLink,
      onOpenMoreSettings: () => {
        this.onOpenMoreSettings();
      }
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts(this.open))
  }
}
