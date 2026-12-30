import { Haptics } from './Haptics';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from './Mat';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette, Tokens } from './Tokens';
import { AiCommentGuard, CommentHitUser, ScopeCleanSnapshot } from '../core/filter/AiCommentGuard';
import { DafeiyuRuleEngine } from '../core/filter/DafeiyuRuleEngine';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import {
  isContinuousPlayerInfoBox,
  resolveCommentChipRadius
} from '../feature/player/PlayerInfoBoxStylePolicy';

interface QuickChoiceItem {
  id: string;
  label: string;
  desc: string;
}

const QUICK_MODE_ITEMS: QuickChoiceItem[] = [
  { id: 'fold', label: '折叠疑似', desc: '' },
  { id: 'tag', label: '仅标标签', desc: '' },
  { id: 'hide', label: '直接隐藏', desc: '' },
  { id: 'off', label: '关闭', desc: '' }
];

const QUICK_ENGINE_ITEMS: QuickChoiceItem[] = [
  { id: 'smart', label: '智能综合评分', desc: '多维特征打分 + 灰区鲸鱼蓝头像检测，偏防误伤' },
  { id: 'dafeiyu', label: '大肥鱼规则 Pro', desc: '小杯 / 标准 / 杀戮 / 只屏蔽 @ 四档直杀，简繁通吃' },
  { id: 'both', label: '双引擎联合', desc: '智能评分与大肥鱼规则同时生效，任一命中即拦截' }
];

const QUICK_TIER_ITEMS: QuickChoiceItem[] = [
  { id: 'cup', label: '小杯', desc: '' },
  { id: 'standard', label: '标准', desc: '' },
  { id: 'kill', label: '杀戮', desc: '' },
  { id: 'atonly', label: '只屏蔽 @', desc: '' }
];

const QUICK_SUB_ITEMS: QuickChoiceItem[] = [
  { id: 'only', label: '只处理楼中楼', desc: '' },
  { id: 'whole', label: '整楼处理', desc: '' },
  { id: 'none', label: '不管楼中楼', desc: '' }
];

const QUICK_TH_ITEMS: QuickChoiceItem[] = [
  { id: '68', label: '宽松 68', desc: '' },
  { id: '55', label: '均衡 55', desc: '' },
  { id: '42', label: '严格 42', desc: '' }
];

/**
 * 评论区顶部大肥鱼 Pro 净化统计条与快捷筛选面板：
 * - 单行低干扰展示当前已净化条数（含一级/楼中楼拆分）与生效引擎/档位；
 * - 常规页面（播放页/动态详情/专栏）点按弹出响应式半模态（平板/折叠屏居中，手机贴底）；
 * - 已位于半模态内的评论抽屉（动态 Tab / Story）采用原位折叠展开面板，彻底规避双层 bindSheet 冲突；
 * - 支持实时切换筛选系统、档位、楼中楼策略、处理方式，以及带二次确认的一键本地拉黑本页命中账号。
 */
@Component
export struct DafeiyuCommentBanner {
  @Prop oid: string = '';
  @Prop commentType: number = 1;
  @Prop inSheet: boolean = false;
  @Prop compact: boolean = false;
  @Prop floatingGlass: boolean = false;
  @Prop alwaysVisible: boolean = false;
  @Prop padH: number = 0;
  @Prop padTop: number = 0;
  @Prop padBottom: number = 0;
  @Prop @Watch('onExpandToggleTick') expandToggleTick: number = 0;
  onBatchBlock: (mids: number[]) => void = (_mids: number[]) => {};
  onOpenFullSettings: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentEngine') aiCommentEngine: string = PrefsStore.settings().aiCommentEngine;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('dafeiyuTier') dafeiyuTier: string = PrefsStore.settings().dafeiyuTier;
  @StorageLink('dafeiyuSubMode') dafeiyuSubMode: string = PrefsStore.settings().dafeiyuSubMode;
  @StorageLink('dafeiyuShowCount') dafeiyuShowCount: boolean = PrefsStore.settings().dafeiyuShowCount;
  @StorageLink('dafeiyuStatsTick') dafeiyuStatsTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private bannerChipRadius(): number {
    return this.floatingGlass ? Tokens.rPill : resolveCommentChipRadius(this.playerInfoBoxStyle);
  }

  @State private quickSheetOpen: boolean = false;
  @State private inlineExpanded: boolean = false;
  @State private confirmBatchBlock: boolean = false;

  private onExpandToggleTick(): void {
    if (this.expandToggleTick > 0) {
      this.confirmBatchBlock = false;
      if (this.inSheet) {
        this.inlineExpanded = !this.inlineExpanded;
      } else {
        this.quickSheetOpen = true;
      }
    }
  }

  private updateCfg(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    mutator(next);
    PrefsStore.saveSettings(next);
  }

  private currentSnapshot(): ScopeCleanSnapshot {
    // 读取 dafeiyuStatsTick 触发 ArkUI 依赖追踪
    const _tick: number = this.dafeiyuStatsTick;
    if (_tick < 0) {
      return { rootCount: 0, subCount: 0, totalCount: 0, unblockedUsers: [] };
    }
    return AiCommentGuard.getScopeSnapshot(this.oid, this.commentType);
  }

  private closeFloatingBanner(): void {
    Haptics.soft();
    this.confirmBatchBlock = false;
    this.inlineExpanded = false;
    this.quickSheetOpen = false;
    this.updateCfg((c: AppSettings) => { c.dafeiyuShowCount = false; });
    Toast.ok('已关闭净化浮窗（可在「打击大肥鱼 Pro」重新开启）');
  }

  private shouldShowBanner(): boolean {
    if (this.alwaysVisible) {
      return true;
    }
    if (this.aiCommentFilterMode === 'off') {
      return this.inlineExpanded;
    }
    return this.dafeiyuShowCount || this.inlineExpanded;
  }

  private modeShortLabel(): string {
    if (this.aiCommentFilterMode === 'off') {
      return '已关闭';
    }
    const modeTag: string = this.aiCommentFilterMode === 'hide'
      ? '隐藏'
      : (this.aiCommentFilterMode === 'tag' ? '标标签' : '折叠');
    const eng: string = DafeiyuRuleEngine.normalizeEngine(this.aiCommentEngine);
    if (eng === 'dafeiyu') {
      return '规则·' + DafeiyuRuleEngine.tierLabel(this.dafeiyuTier) + ' · ' + modeTag;
    }
    if (eng === 'both') {
      return '双引擎·' + DafeiyuRuleEngine.tierLabel(this.dafeiyuTier) + ' · ' + modeTag;
    }
    return '智能评分 · ' + modeTag;
  }

  private engineCompactTag(): string {
    const eng: string = DafeiyuRuleEngine.normalizeEngine(this.aiCommentEngine);
    if (eng === 'dafeiyu') {
      return '规则·' + DafeiyuRuleEngine.tierLabel(this.dafeiyuTier);
    }
    if (eng === 'both') {
      return '双引擎·' + DafeiyuRuleEngine.tierLabel(this.dafeiyuTier);
    }
    return '智能评分';
  }

  private bannerSummaryText(): string {
    const snap: ScopeCleanSnapshot = this.currentSnapshot();
    if (this.aiCommentFilterMode === 'off') {
      return '大肥鱼净化已关闭';
    }
    const tag: string = this.engineCompactTag();
    if (snap.totalCount > 0) {
      const detail: string = snap.subCount > 0
        ? ('（主 ' + snap.rootCount + ' · 楼 ' + snap.subCount + '）')
        : '';
      const verb: string = this.aiCommentFilterMode === 'tag' ? '已识别 ' : '已净化 ';
      return verb + snap.totalCount + ' 条' + detail + ' · ' + tag;
    }
    return '大肥鱼净化 · ' + this.modeShortLabel();
  }

  private executeBatchBlock(): void {
    const snap: ScopeCleanSnapshot = this.currentSnapshot();
    const users: CommentHitUser[] = snap.unblockedUsers;
    if (users.length === 0) {
      this.confirmBatchBlock = false;
      Toast.info('当前页暂无可拉黑的命中账号');
      return;
    }
    const mids: number[] = [];
    for (let i = 0; i < users.length; i++) {
      const u: CommentHitUser = users[i];
      if (u.mid > 0) {
        PrefsStore.addLocalBlockedUp(u.mid, u.uname);
        mids.push(u.mid);
      }
    }
    AiCommentGuard.notifyBlockedMidsInScope(this.oid, this.commentType, mids);
    this.confirmBatchBlock = false;
    Haptics.success();
    this.onBatchBlock(mids);
    Toast.ok('已将 ' + mids.length + ' 位命中账号加入本地黑名单');
  }

  private isCommentGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private quickSheetOpts(): SheetOptions {
    const _dark: boolean = this.themeDark;
    const _qual: string = this.materialQuality;
    const _cmtGlass: boolean = this.glassCommentOn;
    if (_dark && _qual === '__unused__' && !_cmtGlass) {
      return {};
    }
    const opts: SheetOptions = Mat.sheetOpts(this.isCommentGlassOn(), SheetSize.FIT_CONTENT, () => {
      this.quickSheetOpen = false;
      this.confirmBatchBlock = false;
    }, false, true, false, this.glassStrength, this.pal, GLASS_REGION_COMMENT);
    opts.preferType = SheetType.BOTTOM;
    return opts;
  }

  @Builder
  quickPanelContent(inModal: boolean) {
    Column({ space: 12 }) {
      if (inModal) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.funnel'))
            .fontSize(17)
            .fontColor([this.pal.accent])
          Text('大肥鱼 Pro 评论筛选')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .layoutWeight(1)
          Text(this.modeShortLabel())
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.aiCommentFilterMode === 'off' ? this.pal.dim2 : this.pal.accent)
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.aiCommentFilterMode === 'off' ? this.pal.surface2 : this.pal.accentSoft)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // 1. 处理方式
      Column({ space: 6 }) {
        Text('处理方式')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim2)
          .width('100%')
        Row({ space: 6 }) {
          ForEach(QUICK_MODE_ITEMS, (it: QuickChoiceItem) => {
            Text(it.label)
              .fontSize(12)
              .fontWeight(this.aiCommentFilterMode === it.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.aiCommentFilterMode === it.id ? this.pal.accentInk : this.pal.fg)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.aiCommentFilterMode === it.id ? this.pal.accent : this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tick();
                this.confirmBatchBlock = false;
                this.updateCfg((c: AppSettings) => { c.aiCommentFilterMode = it.id; });
              })
          }, (it: QuickChoiceItem) => 'qm_' + it.id + '_' + (this.aiCommentFilterMode === it.id ? '1' : '0'))
        }
        .width('100%')

        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('命中评论完全隐藏不显示')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
            Text('关闭时保留折叠灰条，开启后直接隐藏不占位')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.aiCommentFilterMode === 'hide' })
            .selectedColor(this.pal.accent)
            .onChange((v: boolean) => {
              const cur: string = this.aiCommentFilterMode;
              if (v && cur !== 'hide') {
                Haptics.tick();
                this.confirmBatchBlock = false;
                this.updateCfg((c: AppSettings) => { c.aiCommentFilterMode = 'hide'; });
              } else if (!v && cur === 'hide') {
                Haptics.tick();
                this.confirmBatchBlock = false;
                this.updateCfg((c: AppSettings) => { c.aiCommentFilterMode = 'fold'; });
              }
            })
        }
        .width('100%')
        .padding({ left: 10, right: 8, top: 8, bottom: 8 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')

      // 2. 筛选系统选择
      if (this.aiCommentFilterMode !== 'off') {
        Column({ space: 6 }) {
          Text('筛选系统（可自由切换）')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim2)
            .width('100%')

          Column({ space: 6 }) {
            ForEach(QUICK_ENGINE_ITEMS, (eng: QuickChoiceItem) => {
              Row({ space: 8 }) {
                Column({ space: 2 }) {
                  Text(eng.label)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(this.aiCommentEngine === eng.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.aiCommentEngine === eng.id ? this.pal.accent : this.pal.fg)
                  Text(eng.desc)
                    .fontSize(11)
                    .fontColor(this.pal.dim2)
                    .lineHeight(15)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.aiCommentEngine === eng.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(15)
                    .fontColor([this.pal.accent])
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.aiCommentEngine === eng.id ? this.pal.accentSoft : this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                Haptics.tick();
                this.confirmBatchBlock = false;
                this.updateCfg((c: AppSettings) => { c.aiCommentEngine = eng.id; });
              })
            }, (eng: QuickChoiceItem) => 'qe_' + eng.id + '_' + (this.aiCommentEngine === eng.id ? '1' : '0'))
          }
          .width('100%')
        }
        .width('100%')

        // 3. 大肥鱼规则 Pro 参数（档位 + 楼中楼）
        if (DafeiyuRuleEngine.usesDafeiyuEngine(this.aiCommentEngine)) {
          Column({ space: 6 }) {
            Text('大肥鱼屏蔽强度')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
              .width('100%')
            Row({ space: 6 }) {
              ForEach(QUICK_TIER_ITEMS, (t: QuickChoiceItem) => {
                Text(t.label)
                  .fontSize(12)
                  .fontWeight(this.dafeiyuTier === t.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.dafeiyuTier === t.id
                    ? (t.id === 'kill' ? '#FFFFFF' : this.pal.accentInk)
                    : (t.id === 'kill' ? this.pal.err : this.pal.fg))
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.dafeiyuTier === t.id
                    ? (t.id === 'kill' ? this.pal.err : this.pal.accent)
                    : this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.confirmBatchBlock = false;
                    this.updateCfg((c: AppSettings) => { c.dafeiyuTier = t.id; });
                  })
              }, (t: QuickChoiceItem) => 'qt_' + t.id + '_' + (this.dafeiyuTier === t.id ? '1' : '0'))
            }
            .width('100%')

            Text(DafeiyuRuleEngine.tierDesc(this.dafeiyuTier))
              .fontSize(11)
              .fontColor(this.dafeiyuTier === 'kill' ? this.pal.err : this.pal.dim2)
              .lineHeight(15)
              .width('100%')
          }
          .width('100%')

          Column({ space: 6 }) {
            Text('楼中楼策略')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
              .width('100%')
            Row({ space: 6 }) {
              ForEach(QUICK_SUB_ITEMS, (s: QuickChoiceItem) => {
                Text(s.label)
                  .fontSize(11.5)
                  .fontWeight(this.dafeiyuSubMode === s.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.dafeiyuSubMode === s.id ? this.pal.accent : this.pal.fg)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.dafeiyuSubMode === s.id ? this.pal.accentSoft : this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.confirmBatchBlock = false;
                    this.updateCfg((c: AppSettings) => { c.dafeiyuSubMode = s.id; });
                  })
              }, (s: QuickChoiceItem) => 'qs_' + s.id + '_' + (this.dafeiyuSubMode === s.id ? '1' : '0'))
            }
            .width('100%')
          }
          .width('100%')
        }

        // 4. 智能综合评分灵敏度
        if (DafeiyuRuleEngine.usesSmartEngine(this.aiCommentEngine)) {
          Column({ space: 6 }) {
            Text('智能评分灵敏度')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
              .width('100%')
            Row({ space: 6 }) {
              ForEach(QUICK_TH_ITEMS, (th: QuickChoiceItem) => {
                Text(th.label)
                  .fontSize(12)
                  .fontWeight(String(this.aiCommentThreshold) === th.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(String(this.aiCommentThreshold) === th.id ? this.pal.accent : this.pal.fg)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(String(this.aiCommentThreshold) === th.id ? this.pal.accentSoft : this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tick();
                    this.updateCfg((c: AppSettings) => { c.aiCommentThreshold = Number(th.id); });
                  })
              }, (th: QuickChoiceItem) => 'qth_' + th.id + '_' + (String(this.aiCommentThreshold) === th.id ? '1' : '0'))
            }
            .width('100%')
          }
          .width('100%')
        }

        // 5. 本页命中账号快捷本地拉黑（含二次确认防误触）
        if (this.currentSnapshot().unblockedUsers.length > 0) {
          Column({ space: 6 }) {
            if (!this.confirmBatchBlock) {
              Text('一键本地拉黑本页命中账号（' + this.currentSnapshot().unblockedUsers.length + ' 人）')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.err)
                .textAlign(TextAlign.Center)
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  Haptics.warn();
                  this.confirmBatchBlock = true;
                })
            } else {
              Text('规则过滤可能存在误判，确认将这 ' + this.currentSnapshot().unblockedUsers.length + ' 位账号加入本地黑名单？（批量操作为防风控仅写入本地，单个账号可在「设置 → 黑白名单」同步至 B 站或解除）')
                .fontSize(11)
                .fontColor(this.pal.err)
                .lineHeight(16)
                .width('100%')
              Row({ space: 8 }) {
                Text('取消')
                  .fontSize(12)
                  .fontColor(this.pal.dim)
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .onClick(() => {
                    this.confirmBatchBlock = false;
                  })
                Text('确认拉黑 ' + this.currentSnapshot().unblockedUsers.length + ' 人')
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .textAlign(TextAlign.Center)
                  .layoutWeight(1)
                  .padding({ top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.err)
                  .onClick(() => {
                    this.executeBatchBlock();
                  })
              }
              .width('100%')
            }
          }
          .width('100%')
        }
      }

      // 5.5 评论区净化浮窗快捷关闭开关（仅非工具箱内置态显示）
      if (!this.alwaysVisible) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('显示评论区净化浮窗')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
            Text('关闭后隐藏评论区顶部浮窗条，仍保持后台净化')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.dafeiyuShowCount })
            .selectedColor(this.pal.accent)
            .onChange((v: boolean) => {
              if (!v && this.dafeiyuShowCount) {
                this.closeFloatingBanner();
              } else if (v && !this.dafeiyuShowCount) {
                Haptics.tick();
                this.updateCfg((c: AppSettings) => { c.dafeiyuShowCount = true; });
              }
            })
        }
        .width('100%')
        .padding({ left: 10, right: 8, top: 8, bottom: 8 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)
      }

      // 6. 跳转完整设置页（自定义词、自定义用户名、豁免项）
      Row({ space: 4 }) {
        Text('自定义屏蔽词 / 用户名与全部设置')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .fontColor([this.pal.accent])
      }
      .width('100%')
      .padding({ left: 12, right: 10, top: 9, bottom: 9 })
      .borderRadius(Tokens.rMd)
      .backgroundColor(this.pal.accentSoft)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        Haptics.tap();
        this.quickSheetOpen = false;
        this.inlineExpanded = false;
        this.confirmBatchBlock = false;
        this.onOpenFullSettings();
      })
    }
    .width('100%')
    .padding(inModal
      ? { left: 18, right: 18, top: 8, bottom: 26 }
      : { left: 12, right: 12, top: 10, bottom: 10 })
  }

  @Builder
  quickSheetBuilder() {
    Scroll() {
      this.quickPanelContent(true)
    }
    .width('100%')
    .constraintSize({ maxHeight: 560 })
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }

  build() {
    Column() {
      if (this.shouldShowBanner()) {
        Column({ space: 6 }) {
          Row({ space: this.compact ? 5 : 6 }) {
            SymbolGlyph($r('sys.symbol.funnel'))
              .fontSize(13)
              .fontColor([this.aiCommentFilterMode === 'off'
                ? (this.floatingGlass ? Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode) : this.pal.dim2)
                : this.pal.accent])
              .flexShrink(0)

            Text(this.bannerSummaryText())
              .fontSize(this.compact ? 11.5 : 12)
              .fontColor(this.floatingGlass
                ? Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)
                : this.pal.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (this.aiCommentFilterMode !== 'off') {
              Text(this.aiCommentFilterMode === 'hide' ? '已隐藏' : '去隐藏')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.aiCommentFilterMode === 'hide'
                  ? this.pal.accentInk
                  : (this.floatingGlass ? Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode) : this.pal.dim))
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .borderRadius(this.bannerChipRadius())
                .backgroundColor(this.aiCommentFilterMode === 'hide'
                  ? this.pal.accent
                  : (this.floatingGlass ? (this.themeDark ? '#26FFFFFF' : '#16000000') : this.pal.surface))
                .flexShrink(0)
                .onClick(() => {
                  Haptics.tick();
                  const nextMode: string = this.aiCommentFilterMode === 'hide' ? 'fold' : 'hide';
                  this.updateCfg((c: AppSettings) => { c.aiCommentFilterMode = nextMode; });
                  Toast.ok(nextMode === 'hide' ? '已切换：命中评论完全隐藏不显示' : '已切换：命中评论折叠为灰条');
                })
            }

            Text(this.inSheet ? (this.inlineExpanded ? '收起' : '选项') : '筛选')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.floatingGlass
                ? Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)
                : this.pal.accent)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .borderRadius(this.bannerChipRadius())
              .backgroundColor(this.floatingGlass
                ? (this.themeDark ? '#26FFFFFF' : '#16000000')
                : this.pal.accentSoft)
              .flexShrink(0)

            if (!this.alwaysVisible) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(this.compact ? 11 : 12)
                  .fontColor([this.floatingGlass
                    ? Mat.floatingSubIcon(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)
                    : this.pal.dim2])
              }
              .width(this.compact ? 24 : 26)
              .height(this.compact ? 24 : 26)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.floatingGlass
                ? (this.themeDark ? '#1FFFFFFF' : '#12000000')
                : this.pal.surface)
              .flexShrink(0)
              .accessibilityText('关闭净化浮窗')
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                this.closeFloatingBanner();
              })
            }
          }
          .width('100%')
          .padding({
            left: this.compact ? 10 : 12,
            right: this.compact ? 6 : (this.floatingGlass ? 8 : 8),
            top: this.compact ? 5 : (this.floatingGlass ? 6 : 6),
            bottom: this.compact ? 5 : (this.floatingGlass ? 6 : 6)
          })
          .borderRadius(this.floatingGlass ? Tokens.rPill : (this.isContinuous() ? 4 : Tokens.rMd))
          .backgroundColor(this.floatingGlass
            ? Mat.floatingBg(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality)
            : this.pal.surface2)
          .backgroundEffect(this.floatingGlass
            ? Mat.floatingEffect(this.isCommentGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength)
            : undefined)
          .border(this.floatingGlass
            ? Mat.floatingBorder(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)
            : (this.isContinuous() ? { width: 0, color: Color.Transparent } : { width: 0.5, color: this.pal.lineSoft }))
          .shadow(this.floatingGlass
            ? Mat.floatingShadow(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality)
            : undefined)
          .systemMaterial(this.floatingGlass
            ? Mat.capsule(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)
            : Mat.empty())
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tick();
            this.confirmBatchBlock = false;
            if (this.inSheet) {
              this.inlineExpanded = !this.inlineExpanded;
            } else {
              this.quickSheetOpen = true;
            }
          })

          if (this.inSheet && this.inlineExpanded) {
            Column() {
              this.quickPanelContent(false)
            }
            .width('100%')
            .borderRadius(this.isContinuous() ? 6 : Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .clip(true)
          }
        }
        .width('100%')
        .padding({ left: this.padH, right: this.padH, top: this.padTop, bottom: this.padBottom })
      }

      // 仅在非半模态宿主页挂载独立 0x0 bindSheet 锚点，保持常驻以确保关闭浮窗时半模态退场动效完整
      if (!this.inSheet) {
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.quickSheetOpen, this.quickSheetBuilder(), this.quickSheetOpts())
      }
    }
    .width('100%')
  }
}
