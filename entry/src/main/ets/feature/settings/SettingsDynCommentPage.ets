import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  commentSendImmersiveSubtitle,
  commentSendImmersiveToast
} from '../../common/CommentSendGlassPolicy';
import {
  commentWordSearchSubtitle,
  commentWordSearchToastFeedback
} from '../../core/comment/CommentWordSearchPolicy';
import {
  dynDetailTopBarAutoHideSubtitle,
  dynDetailTopBarAutoHideToast
} from '../../common/SubPageTopBarPolicy';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  DYN_SWIPE_DAMPED,
  DYN_SWIPE_DIRECT,
  DYN_SWIPE_FOLLOW,
  DYN_SWIPE_SWIPER,
  DynamicSwipeMode,
  dynamicSwipeModeShortLabel,
  dynamicSwipeModeSubtitle,
  dynamicSwipeModeToastFeedback,
  normalizeDynamicSwipeMode
} from '../dynamic/DynamicSwipePolicy';
import { DafeiyuRuleEngine } from '../../core/filter/DafeiyuRuleEngine';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import {
  DYN_LOTTERY_FILTER_ALL,
  DYN_LOTTERY_FILTER_OFF,
  DYN_LOTTERY_FILTER_RESULT_ONLY,
  DynLotteryFilterMode,
  dynLotteryFilterShortLabel,
  dynLotteryFilterSubtitle,
  dynLotteryFilterToastFeedback,
  normalizeDynLotteryFilterMode
} from '../../core/filter/DynamicLotteryRules';
import {
  commentSubPreviewSettingValueText,
  normalizeCommentSubPreviewCount,
  normalizeSubReplySortMode,
  resolveEffectiveSubReplySort,
  SUB_REPLY_SORT_TIME_ASC,
  SUB_REPLY_SORT_TIME_DESC,
  subReplySortSettingValueText
} from '../../core/comment/CommentThreadHelpers';
import {
  CommentCardSpacingMode,
  commentCardSpacingLabel,
  normalizeCommentCardSpacing
} from '../../core/comment/CommentSpacingPolicy';
import {
  COMMENT_COPY_OPTIONS,
  CommentCopyMode,
  commentCopyModeShortLabel,
  commentCopyModeSubtitle,
  commentCopyModeToastFeedback,
  normalizeCommentCopyMode
} from '../../core/comment/CommentCopyPolicy';
import {
  MAIN_COMMENT_INPUT_OPTIONS,
  MainCommentInputMode,
  mainCommentInputModeShortLabel,
  mainCommentInputModeSubtitle,
  mainCommentInputModeToastFeedback,
  normalizeMainCommentInputMode
} from '../../core/comment/MainCommentInputPolicy';
import {
  normalizeSubReplyInputMode,
  SUB_REPLY_INPUT_OPTIONS,
  SubReplyInputMode,
  subReplyInputModeShortLabel,
  subReplyInputModeSubtitle,
  subReplyInputModeToastFeedback
} from '../../core/comment/SubReplyInputPolicy';
import {
  subReplyShowRootSubtitle,
  subReplyShowRootToastFeedback
} from '../../core/comment/SubReplyRootPolicy';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  PlayerInfoBoxStyle,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleShortLabel,
  playerInfoBoxStyleToastText
} from '../player/PlayerInfoBoxStylePolicy';
import { CommentSpacingSheet } from './CommentSpacingSheet';
import { PlayerInfoBoxStyleSheet } from './PlayerInfoBoxStyleSheet';
import {
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';
import {
  UnifiedRuleRowItem,
  buildUnifiedRuleRows,
  filterUnifiedRuleRows,
  formatListCountLabel,
  resolveListSheetMaxHeightVp,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView
} from './UpListWidgets';

const REPLY_LEVEL_OPTS: PickOption[] = [
  { id: '0', label: '不限（LV0+）', desc: '不过滤低等级评论账号' },
  { id: '1', label: 'LV1 及以上', desc: '过滤 LV0 未激活账号评论' },
  { id: '2', label: 'LV2 及以上', desc: '过滤 LV0-LV1 小号评论' },
  { id: '3', label: 'LV3 及以上', desc: '过滤 LV0-LV2 低等级评论' },
  { id: '4', label: 'LV4 及以上', desc: '仅展示 LV4+ 活跃用户评论' },
  { id: '5', label: 'LV5 及以上', desc: '仅展示 LV5-LV6 资深用户评论' },
  { id: '6', label: '仅 LV6 硬核', desc: '仅展示 LV6 用户评论' }
];

const SUB_REPLY_SORT_OPTS: PickOption[] = [
  { id: '0', label: '跟随默认', desc: '使用 B 站默认楼中楼排序' },
  { id: '3', label: '按热度优先', desc: '优先展示高赞回复' },
  { id: '2', label: '按时间最新（降序）', desc: '最新回复置顶，保留原有时间倒序排列' },
  { id: '1', label: '按时间最早（升序）', desc: '最早回复置顶，按讨论时间先后正序阅读' }
];

const COMMENT_SORT_OPTS: PickOption[] = [
  { id: '3', label: '按热度排序', desc: '默认优先展示高赞与热门讨论（推荐）' },
  { id: '2', label: '按时间排序', desc: '默认按最新发布时间倒序查看评论' }
];

const COMMENT_FOLD_OPTS: PickOption[] = [
  { id: '0', label: '不折叠', desc: '长评论始终完整展开显示' },
  { id: '4', label: '4 行折叠', desc: '超过 4 行显示「展开全文」' },
  { id: '6', label: '6 行折叠（默认）', desc: '超过 6 行显示「展开全文」，防超长评论卡屏' },
  { id: '8', label: '8 行折叠', desc: '超过 8 行显示「展开全文」' },
  { id: '10', label: '10 行折叠', desc: '超过 10 行显示「展开全文」' }
];

const COMMENT_SUB_PREVIEW_OPTS: PickOption[] = [
  { id: '0', label: '关闭（仅显示入口）', desc: '外层评论仅保留回复条数入口，沿用原有紧凑布局' },
  { id: '2', label: '预览 2 条（默认）', desc: '在外层评论列表直接预览前 2 条楼中楼摘要，点击进入全部回复' },
  { id: '3', label: '预览 3 条', desc: '在外层评论列表最多预览 3 条楼中楼摘要，展示更多讨论上下文' }
];

const COMMENT_COPY_MODE_OPTS: PickOption[] = COMMENT_COPY_OPTIONS.map((opt): PickOption => ({
  id: opt.id,
  label: opt.label,
  desc: opt.desc
}));

const MAIN_COMMENT_INPUT_MODE_OPTS: PickOption[] = MAIN_COMMENT_INPUT_OPTIONS.map((opt): PickOption => ({
  id: opt.id,
  label: opt.label,
  desc: opt.desc
}));

const SUB_REPLY_INPUT_MODE_OPTS: PickOption[] = SUB_REPLY_INPUT_OPTIONS.map((opt): PickOption => ({
  id: opt.id,
  label: opt.label,
  desc: opt.desc
}));

const DYN_LOTTERY_FILTER_OPTS: PickOption[] = [
  {
    id: DYN_LOTTERY_FILTER_OFF,
    label: '关闭（默认）',
    desc: '不过滤任何抽奖相关动态，保留原有动态流体验'
  },
  {
    id: DYN_LOTTERY_FILTER_RESULT_ONLY,
    label: '仅屏蔽开奖 / 中奖结果通知',
    desc: '仅隐藏「恭喜@xxx中奖，已私信通知」与开奖公告、中奖名单，保留游戏官号附带互动抽奖的新角色/版本发布动态'
  },
  {
    id: DYN_LOTTERY_FILTER_ALL,
    label: '屏蔽全部抽奖动态（含互动抽奖 / 预约有奖）',
    desc: '同时隐藏全部开奖通知、互动抽奖、预约有奖、充电抽奖与转发抽奖动态（含转发的原动态）'
  }
];

const DYN_SWIPE_MODE_OPTS: PickOption[] = [
  {
    id: DYN_SWIPE_DIRECT,
    label: '去阻尼直接切换（默认）',
    desc: '1:1 轻滑过阈值立即切换至相邻 UP，无需松手确认，保留边界提示'
  },
  {
    id: DYN_SWIPE_DAMPED,
    label: '阻尼预览与松手切换',
    desc: '保留弹性阻尼与边缘「上一位/下一位」液态玻璃浮标，松手切换、拉回取消'
  },
  {
    id: DYN_SWIPE_FOLLOW,
    label: '卡片跟手接续滑动（官方风格）',
    desc: '相邻 UP 动态卡片左右紧贴接续，1:1 随手指平滑切换，无震感与吸附回弹'
  },
  {
    id: DYN_SWIPE_SWIPER,
    label: '原生无阻滑屏（同首页手感）',
    desc: '采用与首页推荐/热门相同的原生滑屏分页，零起手阻滞、预挂载相邻 UP 动态并保留各自滚动位置'
  }
];

function findOpt(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return opts.length > 0 ? opts[0].label : '不限';
}

/**
 * 动态与评论二级页：
 * - 动态流过滤 / 评论区显示与交互 / 常规评论过滤（单一入口跳转「打击大肥鱼 Pro」，彻底移除重叠项）/ 评论区通用豁免；
 * - 评论区 4 项通用豁免作为单一真相源，对关键词/等级过滤与打击大肥鱼 Pro 联合生效。
 */
@Component
export struct SettingsDynCommentPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_dyn_comment');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private sheetOpen: boolean = false;
  @State private sheetKind: string = ''; // 'dynSwipeMode' | 'dynKws' | 'replyKws' | 'minLevel' | 'subSort' | 'subPreview' | 'commentSpacing' | 'commentCopyMode' | 'subReplyInputMode' | 'cmtSort' | 'foldLines'
  @State private kwDraft: string = '';
  @State private kwSearchOpen: boolean = false;
  @State private kwSearchQuery: string = '';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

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
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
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

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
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

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private openSheet(kind: string): void {
    this.sheetKind = kind;
    this.kwDraft = '';
    this.kwSearchOpen = false;
    this.kwSearchQuery = '';
    this.sheetOpen = true;
  }

  private activeKwRowsAll(): UnifiedRuleRowItem[] {
    return buildUnifiedRuleRows(
      this.sheetKind === 'dynKws' ? this.cfg.dynBlockedKeywords : this.cfg.replyBlockedKeywords,
      this.sheetKind === 'dynKws' ? 'dyn_kw' : 'reply_kw'
    );
  }

  private activeKwRowsFiltered(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.activeKwRowsAll(), this.kwSearchQuery);
  }

  private addKw(): void {
    const val: string = this.kwDraft.trim();
    if (val === '') {
      return;
    }
    this.save((c: AppSettings) => {
      if (this.sheetKind === 'dynKws') {
        if (c.dynBlockedKeywords.indexOf(val) < 0) {
          c.dynBlockedKeywords = c.dynBlockedKeywords.concat([val]);
        }
      } else {
        if (c.replyBlockedKeywords.indexOf(val) < 0) {
          c.replyBlockedKeywords = c.replyBlockedKeywords.concat([val]);
        }
      }
    });
    this.kwDraft = '';
    Haptics.tick();
  }

  private removeKwByText(text: string): void {
    this.save((c: AppSettings) => {
      if (this.sheetKind === 'dynKws') {
        c.dynBlockedKeywords = c.dynBlockedKeywords.filter((k: string) => k.trim() !== text);
      } else {
        c.replyBlockedKeywords = c.replyBlockedKeywords.filter((k: string) => k.trim() !== text);
      }
    });
    Haptics.soft();
  }

  @Builder
  sheetCardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  private activeDynSwipeMode(): DynamicSwipeMode {
    return normalizeDynamicSwipeMode(this.cfg.dynSwipeMode, this.cfg.dynSwipeDirectSwitch);
  }

  private activeDynLotteryFilterMode(): DynLotteryFilterMode {
    return normalizeDynLotteryFilterMode(this.cfg.dynLotteryFilterMode);
  }

  @Builder
  dynCommentSheet() {
    if (this.sheetKind === 'dynLotteryFilter') {
      OptionSheetContent({
        title: '屏蔽抽奖通知动态',
        options: DYN_LOTTERY_FILTER_OPTS,
        selectedId: this.activeDynLotteryFilterMode(),
        onPick: (id: string) => {
          const nextMode: DynLotteryFilterMode = normalizeDynLotteryFilterMode(id);
          this.save((c: AppSettings) => { c.dynLotteryFilterMode = nextMode; });
          this.sheetOpen = false;
          Toast.info(dynLotteryFilterToastFeedback(nextMode));
        }
      })
        .id('settings_block_lottery_dyn_sheet')
    } else if (this.sheetKind === 'dynSwipeMode') {
      OptionSheetContent({
        title: '动态左右滑切换 UP 方式',
        options: DYN_SWIPE_MODE_OPTS,
        selectedId: this.activeDynSwipeMode(),
        onPick: (id: string) => {
          const nextMode: DynamicSwipeMode = normalizeDynamicSwipeMode(id, true);
          this.save((c: AppSettings) => {
            c.dynSwipeMode = nextMode;
            c.dynSwipeDirectSwitch = nextMode === DYN_SWIPE_DIRECT;
          });
          this.sheetOpen = false;
          Toast.info(dynamicSwipeModeToastFeedback(nextMode));
        }
      })
        .id('settings_dyn_swipe_mode_sheet')
    } else if (this.sheetKind === 'minLevel') {
      OptionSheetContent({
        title: '评论用户最低等级',
        options: REPLY_LEVEL_OPTS,
        selectedId: String(this.cfg.replyMinLevel),
        onPick: (id: string) => {
          const lv: number = Number(id);
          this.save((c: AppSettings) => { c.replyMinLevel = Number.isFinite(lv) ? lv : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'cmtSort') {
      OptionSheetContent({
        title: '评论区默认排序',
        options: COMMENT_SORT_OPTS,
        selectedId: String(this.cfg.defaultCommentSort),
        onPick: (id: string) => {
          const m: number = Number(id);
          this.save((c: AppSettings) => { c.defaultCommentSort = m === 2 ? 2 : 3; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'foldLines') {
      OptionSheetContent({
        title: '评论默认折叠行数',
        options: COMMENT_FOLD_OPTS,
        selectedId: String(this.cfg.commentFoldLines),
        onPick: (id: string) => {
          const n: number = Number(id);
          this.save((c: AppSettings) => { c.commentFoldLines = Number.isFinite(n) && n >= 0 ? n : 6; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'subPreview') {
      OptionSheetContent({
        title: '楼中楼外层预览',
        options: COMMENT_SUB_PREVIEW_OPTS,
        selectedId: String(normalizeCommentSubPreviewCount(this.cfg.commentSubPreviewCount)),
        onPick: (id: string) => {
          const n: number = normalizeCommentSubPreviewCount(Number(id));
          this.save((c: AppSettings) => { c.commentSubPreviewCount = n; });
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'infoBoxStyle') {
      PlayerInfoBoxStyleSheet({
        selectedStyle: normalizePlayerInfoBoxStyle(this.cfg.playerInfoBoxStyle),
        onSelect: (style: PlayerInfoBoxStyle) => {
          const normalized: PlayerInfoBoxStyle = normalizePlayerInfoBoxStyle(style);
          this.save((c: AppSettings) => { c.playerInfoBoxStyle = normalized; });
          Toast.ok(playerInfoBoxStyleToastText(normalized));
        }
      })
    } else if (this.sheetKind === 'commentSpacing') {
      CommentSpacingSheet({
        selectedMode: normalizeCommentCardSpacing(this.cfg.commentCardSpacing),
        onSelect: (mode: CommentCardSpacingMode) => {
          const normalized: CommentCardSpacingMode = normalizeCommentCardSpacing(mode);
          this.save((c: AppSettings) => { c.commentCardSpacing = normalized; });
        }
      })
    } else if (this.sheetKind === 'commentCopyMode') {
      OptionSheetContent({
        title: '评论长按复制',
        options: COMMENT_COPY_MODE_OPTS,
        selectedId: normalizeCommentCopyMode(this.cfg.commentCopyMode),
        onPick: (id: string) => {
          const nextMode: CommentCopyMode = normalizeCommentCopyMode(id);
          this.save((c: AppSettings) => { c.commentCopyMode = nextMode; });
          this.sheetOpen = false;
          Toast.info(commentCopyModeToastFeedback(nextMode));
        }
      })
        .id('settings_comment_copy_mode_sheet')
    } else if (this.sheetKind === 'mainCommentInputMode') {
      OptionSheetContent({
        title: '主评论发评入口样式',
        options: MAIN_COMMENT_INPUT_MODE_OPTS,
        selectedId: normalizeMainCommentInputMode(this.cfg.mainCommentInputMode),
        onPick: (id: string) => {
          const nextMode: MainCommentInputMode = normalizeMainCommentInputMode(id);
          this.save((c: AppSettings) => { c.mainCommentInputMode = nextMode; });
          this.sheetOpen = false;
          Toast.info(mainCommentInputModeToastFeedback(nextMode));
        }
      })
        .id('settings_main_comment_input_mode_sheet')
    } else if (this.sheetKind === 'subReplyInputMode') {
      OptionSheetContent({
        title: '楼中楼回复栏样式',
        options: SUB_REPLY_INPUT_MODE_OPTS,
        selectedId: normalizeSubReplyInputMode(this.cfg.subReplyInputMode),
        onPick: (id: string) => {
          const nextMode: SubReplyInputMode = normalizeSubReplyInputMode(id);
          this.save((c: AppSettings) => { c.subReplyInputMode = nextMode; });
          this.sheetOpen = false;
          Toast.info(subReplyInputModeToastFeedback(nextMode));
        }
      })
        .id('settings_sub_reply_input_mode_sheet')
    } else if (this.sheetKind === 'subSort') {
      OptionSheetContent({
        title: '楼中楼默认排序',
        options: SUB_REPLY_SORT_OPTS,
        selectedId: String(resolveEffectiveSubReplySort(this.cfg.subReplySortMode, this.cfg.subReplyTimeAsc)),
        onPick: (id: string) => {
          const m: number = normalizeSubReplySortMode(Number(id));
          this.save((c: AppSettings) => {
            c.subReplySortMode = m;
            if (m === SUB_REPLY_SORT_TIME_ASC) {
              c.subReplyTimeAsc = true;
            } else if (m === SUB_REPLY_SORT_TIME_DESC) {
              c.subReplyTimeAsc = false;
            }
          });
          this.sheetOpen = false;
        }
      })
    } else {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.sheetKind === 'dynKws' ? '动态屏蔽词（支持 /正则/）' : '评论屏蔽词（支持 /正则/）')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (shouldShowListSearchToggle(this.activeKwRowsAll().length, this.kwSearchOpen)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.kwSearchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('dyn_comment_kw_search_toggle')
            .accessibilityText('搜索屏蔽词')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.kwSearchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.kwSearchOpen = !this.kwSearchOpen;
              if (!this.kwSearchOpen) {
                this.kwSearchQuery = '';
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.kwSearchOpen) {
          UnifiedListSearchBar({
            query: this.kwSearchQuery,
            placeholder: '搜索已添加的屏蔽词或正则...',
            inputId: 'dyn_comment_kw_search_input',
            onQueryChange: (v: string) => { this.kwSearchQuery = v; },
            onClear: () => { this.kwSearchQuery = ''; }
          })
        } else {
          Row({ space: 8 }) {
            TextInput({ text: this.kwDraft, placeholder: '输入关键词或 /正则表达式/...' })
              .layoutWeight(1)
              .height(40)
              .fontSize(Tokens.fsFoot)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.kwDraft = v; })
              .onSubmit(() => { this.addKw(); })

            Text('添加')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => { this.addKw(); })
          }
          .width('100%')
        }

        Column() {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.doc_text_badge_nosign'))
              .fontSize(17)
              .fontColor([this.pal.accent])
              .flexShrink(0)
            Text(this.sheetKind === 'dynKws' ? '已添加动态屏蔽词' : '已添加评论屏蔽词')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .layoutWeight(1)
            Text(formatListCountLabel(
              this.activeKwRowsFiltered().length,
              this.activeKwRowsAll().length,
              '条',
              this.kwSearchQuery
            ))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.activeKwRowsAll().length === 0) {
            this.sheetCardDivider()
            Text('暂无屏蔽规则，可输入普通关键词或 /广告|推广/i 格式的正则表达式')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .lineHeight(18)
              .width('100%')
              .padding(14)
          } else if (this.activeKwRowsFiltered().length === 0) {
            this.sheetCardDivider()
            Text('未找到匹配「' + this.kwSearchQuery.trim() + '」的屏蔽规则')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .width('100%')
              .padding(14)
          } else {
            Scroll() {
              Column() {
                ForEach(this.activeKwRowsFiltered(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.sheetCardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      inSheet: true,
                      actionLabel: '移除',
                      removeBtnId: 'dyn_cmt_rule_remove_' + row.text,
                      onRemove: () => { this.removeKwByText(row.text); }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({
              maxHeight: resolveListSheetMaxHeightVp(this.winHeightVp, false, this.kwSearchOpen)
            })
            .align(Alignment.Top)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
          }
        }
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '动态与评论',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 1. 动态流交互与过滤
              SettingsGroupTitle({
                label: '动态流交互与过滤',
                entered: this.entered,
                distanceVp: this.cardDist('g_dyn', 0)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dyn', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.person_2'),
                  title: '显示 UP 列表',
                  subtitle: '在动态页顶部显示直播、全部动态与关注的 UP 列表',
                  isOn: this.cfg.dynShowUpBar,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.dynShowUpBar = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_left_arrow_right'),
                  title: '动态左右滑切换 UP 方式',
                  subtitle: dynamicSwipeModeSubtitle(this.activeDynSwipeMode()),
                  valueText: dynamicSwipeModeShortLabel(this.activeDynSwipeMode()),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onTap: () => { this.openSheet('dynSwipeMode'); }
                })
                  .id('settings_dyn_swipe_mode_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.chevron_up'),
                  title: '动态详情页上滑隐藏顶栏',
                  subtitle: dynDetailTopBarAutoHideSubtitle(this.cfg.dynDetailTopBarAutoHide),
                  isOn: this.cfg.dynDetailTopBarAutoHide,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.dynDetailTopBarAutoHide = v; });
                    Toast.info(dynDetailTopBarAutoHideToast(v));
                  }
                })
                  .id('settings_dyn_detail_topbar_autohide_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bag'),
                  title: '屏蔽带货动态',
                  subtitle: '隐藏附带商品卡片或商品链接节点的动态（含转发的原动态）',
                  isOn: this.cfg.blockGoodsDyn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockGoodsDyn = v; }); }
                })
                  .id('settings_block_goods_dyn_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.nosign'),
                  title: '屏蔽口令 / 密令软广动态',
                  subtitle: '识别并隐藏纯文本淘口令、外卖/闪购密令与电商推广短链动态（含转发）',
                  isOn: this.cfg.blockSoftAdDyn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockSoftAdDyn = v; }); }
                })
                  .id('settings_block_soft_ad_dyn_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_shield'),
                  title: '屏蔽充电专属动态',
                  subtitle: '隐藏仅充电/包月专属可见的动态与视频动态',
                  isOn: this.cfg.blockChargeDyn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockChargeDyn = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.dot_video_slash'),
                  title: '隐藏动态中的视频投稿',
                  subtitle: '在「全部」动态流中仅看图文/转发/专栏，屏蔽视频投稿动态',
                  isOn: this.cfg.blockDynVideo,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockDynVideo = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bell_slash'),
                  title: '隐藏动态中的直播通知',
                  subtitle: '不在动态信息流中显示 UP 开播通知与直播卡片，顶部「正在直播」栏与头像直播标识仍保留',
                  isOn: this.cfg.blockDynLive,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockDynLive = v; }); }
                })
                  .id('settings_block_dyn_live_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.gift'),
                  title: '屏蔽抽奖通知动态',
                  subtitle: dynLotteryFilterSubtitle(this.activeDynLotteryFilterMode()),
                  valueText: dynLotteryFilterShortLabel(this.activeDynLotteryFilterMode()),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onTap: () => { this.openSheet('dynLotteryFilter'); }
                })
                  .id('settings_block_lottery_dyn_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.doc_text_badge_nosign'),
                  title: '动态屏蔽关键词 / 正则',
                  valueText: this.cfg.dynBlockedKeywords.length > 0 ? (this.cfg.dynBlockedKeywords.length + ' 条') : '',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dyn', 40),
                  onTap: () => { this.openSheet('dynKws'); }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dyn_filter', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dyn', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_dyn')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_dyn', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_dyn', n);
                this.recordAnchor('dyn_filter', n);
              })

              // 2. 评论区显示与交互
              SettingsGroupTitle({
                label: '评论区显示与交互',
                entered: this.entered,
                distanceVp: this.cardDist('g_cmt_ui', 180)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_cmt_ui', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.sort'),
                  title: '评论区默认排序',
                  valueText: findOpt(COMMENT_SORT_OPTS, String(this.cfg.defaultCommentSort)),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('cmtSort'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.text_bubble_left_2'),
                  title: '楼中楼外层预览',
                  subtitle: '在视频、动态、专栏与竖屏连刷评论列表直接预览部分楼中楼回复',
                  valueText: commentSubPreviewSettingValueText(this.cfg.commentSubPreviewCount),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('subPreview'); }
                })
                  .id('settings_sub_reply_preview_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '卡片与信息区样式',
                  subtitle: '选择圆角卡片式（默认）或全局官方方形接续式（首页、动态、我的、设置、播放页简介与评论同步生效）',
                  valueText: playerInfoBoxStyleShortLabel(this.cfg.playerInfoBoxStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('infoBoxStyle'); }
                })
                  .id('settings_comment_info_box_style_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '评论信息框间距',
                  subtitle: '自由调节评论卡片上下左右留白与条目间距（覆盖视频、竖屏连刷、动态与专栏及楼中楼）',
                  valueText: commentCardSpacingLabel(this.cfg.commentCardSpacing),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('commentSpacing'); }
                })
                  .id('settings_comment_card_spacing_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.doc_text'),
                  title: '评论长按复制',
                  subtitle: commentCopyModeSubtitle(this.cfg.commentCopyMode),
                  valueText: commentCopyModeShortLabel(this.cfg.commentCopyMode),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('commentCopyMode'); }
                })
                  .id('settings_comment_copy_mode_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.magnifyingglass'),
                  title: '评论区关键词点击搜索',
                  subtitle: commentWordSearchSubtitle(this.cfg.commentWordSearch),
                  isOn: this.cfg.commentWordSearch,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.commentWordSearch = v; });
                    Toast.info(commentWordSearchToastFeedback(v));
                  }
                })
                  .id('settings_comment_word_search_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.message_on_message'),
                  title: '楼中楼默认排序',
                  valueText: subReplySortSettingValueText(this.cfg.subReplySortMode, this.cfg.subReplyTimeAsc),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('subSort'); }
                })
                  .id('settings_sub_reply_sort_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.clock'),
                  title: '楼中楼按时间升序（最早回复置顶）',
                  subtitle: '关闭时楼中楼「按时间」保持最新在前（降序）；开启后默认最早回复置顶（升序），面板内也可随时切换',
                  isOn: this.cfg.subReplyTimeAsc,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.subReplyTimeAsc = v;
                      if (c.subReplySortMode === SUB_REPLY_SORT_TIME_DESC && v) {
                        c.subReplySortMode = SUB_REPLY_SORT_TIME_ASC;
                      } else if (c.subReplySortMode === SUB_REPLY_SORT_TIME_ASC && !v) {
                        c.subReplySortMode = SUB_REPLY_SORT_TIME_DESC;
                      }
                    });
                  }
                })
                  .id('settings_sub_reply_time_asc_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.eye'),
                  title: '未登录查看全部评论',
                  subtitle: '未登录时走客户端评论接口拉取完整评论与楼中楼，登录后自动切换账号接口',
                  isOn: this.cfg.guestFullComments,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.guestFullComments = v; }); }
                })
                  .id('settings_guest_full_comments_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '评论默认折叠行数',
                  subtitle: '长评论超过指定行数自动折叠，可点击展开全文',
                  valueText: findOpt(COMMENT_FOLD_OPTS, String(this.cfg.commentFoldLines)),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('foldLines'); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.text_bubble_left_2'),
                  title: '评论详情显示楼主原评论',
                  subtitle: subReplyShowRootSubtitle(this.cfg.subReplyShowRoot),
                  isOn: this.cfg.subReplyShowRoot,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.subReplyShowRoot = v; });
                    Toast.info(subReplyShowRootToastFeedback(v));
                  }
                })
                  .id('settings_sub_reply_show_root_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.square_and_pencil'),
                  title: '主评论发评入口样式',
                  subtitle: mainCommentInputModeSubtitle(this.cfg.mainCommentInputMode),
                  valueText: mainCommentInputModeShortLabel(this.cfg.mainCommentInputMode),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('mainCommentInputMode'); }
                })
                  .id('settings_main_comment_input_mode_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.square_and_pencil'),
                  title: '楼中楼回复栏样式',
                  subtitle: subReplyInputModeSubtitle(this.cfg.subReplyInputMode),
                  valueText: subReplyInputModeShortLabel(this.cfg.subReplyInputMode),
                  showArrow: true,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onTap: () => { this.openSheet('subReplyInputMode'); }
                })
                  .id('settings_sub_reply_input_mode_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.paperplane_fill'),
                  title: '评论区发送按钮沉浸光感',
                  subtitle: commentSendImmersiveSubtitle(this.hdsOn && this.cfg.materialQuality !== 'smooth', this.cfg.glassCommentOn),
                  isOn: this.cfg.commentSendImmersive,
                  showNewBadge: isSettingNewBadgeActive('comment_send_immersive', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_dc_comment_send_immersive',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => {
                    Mat.invalidate();
                    this.save((c: AppSettings) => { c.commentSendImmersive = v; });
                    const globalGlass: boolean = this.hdsOn && this.cfg.materialQuality !== 'smooth';
                    const msg: string = commentSendImmersiveToast(v, globalGlass, this.cfg.glassCommentOn);
                    if (v) {
                      Toast.info(msg);
                    } else {
                      Toast.ok(msg);
                    }
                  }
                })
                  .id('settings_comment_send_immersive_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.hand_thumbsup'),
                  title: '点赞与点踩按钮互换位置',
                  subtitle: '将点踩按钮放在点赞左侧，适配不同单手习惯',
                  isOn: this.cfg.swapCommentLikeDislike,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.swapCommentLikeDislike = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.paperplane'),
                  title: '评论回车键直接发送',
                  subtitle: '关闭时软键盘回车键插入换行（推荐）；开启后按回车键直接发送评论与回复',
                  isOn: this.cfg.commentEnterToSend,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.commentEnterToSend = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.ellipsis_message_slash'),
                  title: '隐藏视频评论区',
                  subtitle: '开启后播放页自动隐藏评论入口，专注看视频',
                  isOn: this.cfg.hideVideoComments,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hideVideoComments = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.film'),
                  title: '隐藏番剧评论区',
                  subtitle: '开启后番剧/影视播放页不展示评论区',
                  isOn: this.cfg.hideBangumiComments,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ui', 220),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.hideBangumiComments = v; }); }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'comment_ui', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_cmt_ui', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_cmt_ui')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_cmt_ui', 220), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_cmt_ui', n);
                this.recordAnchor('comment_ui', n);
              })

              // 3. 评论区过滤（大肥鱼 / AI 评论净化统一归口至「打击大肥鱼 Pro」，避免双处重复维护）
              SettingsGroupTitle({
                label: '评论区过滤',
                entered: this.entered,
                distanceVp: this.cardDist('g_cmt_flt', 380)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_cmt_flt', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.AI_shield'),
                  title: '打击大肥鱼 Pro（AI 与规则评论净化）',
                  subtitle: '大肥鱼四档规则、智能评分灵敏度、头像采样、完全隐藏与浮窗均在此统一配置',
                  valueText: DafeiyuRuleEngine.shortStatusLabel(this.cfg),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onTap: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.bag'),
                  title: '屏蔽带货评论',
                  subtitle: '隐藏评论区官方商品与商业短链推广评论（含楼中楼）',
                  isOn: this.cfg.blockGoodsComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockGoodsComment = v; }); }
                })
                  .id('settings_block_goods_comment_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.nosign'),
                  title: '屏蔽口令 / 密令软广评论',
                  subtitle: '识别并隐藏淘口令、外卖/闪购密令与电商推广短链评论（含 UP 主置顶与楼中楼）',
                  isOn: this.cfg.blockSoftAdComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockSoftAdComment = v; }); }
                })
                  .id('settings_block_soft_ad_comment_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.at'),
                  title: '屏蔽纯 @ 人的水评',
                  subtitle: '隐藏只包含 @好友 而无实质内容的评论',
                  isOn: this.cfg.blockAtOnlyComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.blockAtOnlyComment = v; }); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.person_shield'),
                  title: '评论用户最低等级',
                  subtitle: '过滤低等级小号与水军评论（含楼中楼）',
                  valueText: findOpt(REPLY_LEVEL_OPTS, String(this.cfg.replyMinLevel)),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onTap: () => { this.openSheet('minLevel'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.doc_text_badge_nosign'),
                  title: '评论屏蔽关键词 / 正则',
                  valueText: this.cfg.replyBlockedKeywords.length > 0 ? (this.cfg.replyBlockedKeywords.length + ' 条') : '',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_flt', 420),
                  onTap: () => { this.openSheet('replyKws'); }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'comment_filter', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_cmt_flt', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_cmt_flt')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_cmt_flt', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_cmt_flt', n);
                this.recordAnchor('comment_filter', n);
              })

              // 4. 评论区通用豁免（单一真相源，同时对常规评论过滤与打击大肥鱼 Pro 生效）
              SettingsGroupTitle({
                label: '评论区通用豁免（同时作用于大肥鱼与关键词过滤）',
                entered: this.entered,
                distanceVp: this.cardDist('g_cmt_ex', 560)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_cmt_ex', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.pin'),
                  title: '保留 UP 主置顶评论',
                  subtitle: '置顶评论免受关键词、低等级与大肥鱼过滤',
                  isOn: this.cfg.exemptTopComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ex', 600),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptTopComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.person_badge_checkmark'),
                  title: '豁免 UP 主本人评论',
                  isOn: this.cfg.exemptUpOwnerComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ex', 600),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpOwnerComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.hand_thumbsup_fill'),
                  title: '豁免 UP 主点赞的评论',
                  isOn: this.cfg.exemptUpLikedComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ex', 600),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpLikedComment = v; }); }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrowshape_turn_up_left'),
                  title: '豁免 UP 主回复的评论',
                  isOn: this.cfg.exemptUpRepliedComment,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_cmt_ex', 600),
                  onChanged: (v: boolean) => { this.save((c: AppSettings) => { c.exemptUpRepliedComment = v; }); }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'comment_exempt', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_cmt_ex', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_cmt_ex')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_cmt_ex', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_cmt_ex', n);
                this.recordAnchor('comment_exempt', n);
              })

              Text('所有过滤规则均支持普通子串与 /正则表达式/i 匹配，在下次加载或下拉刷新时生效，共享 UP 白名单自动豁免。')
                .fontSize(12)
                .fontColor(Tokens.dim2)
                .lineHeight(18)
                .width('100%')
                .padding({ left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })

              SettingsBottomSpacer()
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
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.dynCommentSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.sheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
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
