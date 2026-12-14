import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Tokens } from '../../common/Tokens';
import { AI_SUB_TABS, COMMENT_SORT_TABS } from './PlayerModels';

/** 面板头部第二行显示哪一组操作：评论排序栏 / AI 子页签 / 无。 */
export type PanelHeaderSecondRow = 'comments' | 'ai' | 'none';

/**
 * 计算悬浮头部第二行：
 * - 评论页仅在排序栏吸顶时显示（随列表滚动时由评论列表首项承载，避免重复两套排序栏）；
 * - 双栏模式下以右栏当前页签为准。
 */
export function panelHeaderSecondRow(
  dualColumn: boolean,
  dualRightTab: string,
  activeTab: string,
  scrollableCommentSortBar: boolean
): PanelHeaderSecondRow {
  const tab: string = dualColumn ? dualRightTab : activeTab;
  if (tab === 'comments' && !scrollableCommentSortBar) {
    return 'comments';
  }
  if (tab === 'ai') {
    return 'ai';
  }
  return 'none';
}

/** 评论排序分段的 id 映射为接口排序模式（'2' 按时间，其余按热度 3）。 */
export function panelHeaderSortModeOf(id: string): number {
  return id === '2' ? 2 : 3;
}

/** 悬浮光感胶囊：统一材质 / 阴影 / 描边 / 点击反馈，消除头部 9 处重复样式链。 */
@Component
struct PanelGlassChip {
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = 0;
  @Prop chipId: string = '';
  @Prop chipW: number = -1;
  @Prop chipH: number = 36;
  @Prop padH: number = 0;
  @Prop a11y: string = '';
  onTap: () => void = () => {};
  @BuilderParam content: () => void;

  build() {
    Row() {
      this.content()
    }
    .id(this.chipId)
    .width(this.chipW > 0 ? this.chipW : undefined)
    .height(this.chipH)
    .padding({ left: this.padH, right: this.padH })
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength))
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.a11y)
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 播放页信息区悬浮沉浸光感顶栏（挂载于局部 Navigation.title 作用域内）：
 * - 第一行：单栏为完整分页胶囊；下方双栏时左 48%「简介」胶囊、右 52%「评论/AI」胶囊 + 下载/发弹幕；
 * - 第二行：评论排序 + 收起视频/记笔记（吸顶时），或 AI 子页签 + 重新总结；
 * - 透明留白区域全透传触摸，下方内容区无缝穿透顶栏滚动。
 */
@Component
export struct PlayerPanelFloatingHeader {
  // 材质与主题
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = false;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = 0;
  @Prop topBarGlassMask: boolean = false;
  // 布局
  @Prop dualColumn: boolean = false;
  @Prop wideSplit: boolean = false;
  @Prop topInset: number = 0;
  @Prop headerTopPad: number = 0;
  @Prop isLive: boolean = false;
  // 第一行
  @Prop panelTabs: SegmentOption[] = [];
  @Prop activeTab: string = '';
  @Prop scrollPanelTabs: boolean = false;
  @Prop compactPanelTabs: boolean = false;
  @Prop collapseSingleDanmakuLabel: boolean = false;
  @Prop dualRightTabs: SegmentOption[] = [];
  @Prop dualRightTab: string = '';
  @Prop scrollDualRightTabs: boolean = false;
  @Prop compactDualRightTabs: boolean = false;
  @Prop showDualRightDanmakuLabel: boolean = true;
  @Prop showRelatedHint: boolean = false;
  @Prop caching: boolean = false;
  // 第二行
  @Prop secondRow: string = 'none';
  @Prop commentSortMode: number = 3;
  @Prop canToggleCollapse: boolean = false;
  @Prop collapsedActive: boolean = false;
  @Prop compactActionLabels: boolean = false;
  @Prop compactPanelHeight: boolean = false;
  @Prop aiSubMode: string = 'summary';
  @Prop showResummarize: boolean = false;

  onIntroTap: () => void = () => {};
  onSelectPanelTab: (id: string) => void = () => {};
  onSelectDualRightTab: (id: string) => void = () => {};
  onDownload: () => void = () => {};
  onSendDanmaku: () => void = () => {};
  onSelectSort: (mode: number) => void = () => {};
  onToggleCollapse: () => void = () => {};
  onNote: () => void = () => {};
  onWriteComment: () => void = () => {};
  onSelectAiSub: (id: string) => void = () => {};
  onResummarize: () => void = () => {};

  private fg(): ResourceColor {
    return Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength);
  }

  private icon(): ResourceColor {
    return Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength);
  }

  @Builder
  private downloadAndDanmakuChips(showDanmakuLabel: boolean) {
    Row({ space: 6 }) {
      PanelGlassChip({
        hdsOn: this.hdsOn,
        themeDark: this.themeDark,
        materialQuality: this.materialQuality,
        glassStrength: this.glassStrength,
        chipId: 'player_panel_download_chip',
        chipW: 36,
        a11y: '下载缓存',
        onTap: () => {
          this.onDownload();
        }
      }) {
        if (this.caching) {
          LoadingProgress().width(15).height(15).color(Tokens.accent)
        } else {
          SymbolGlyph($r('sys.symbol.arrow_down_circle'))
            .fontSize(17)
            .maxFontScale(1.15)
            .fontColor([this.icon()])
        }
      }

      PanelGlassChip({
        hdsOn: this.hdsOn,
        themeDark: this.themeDark,
        materialQuality: this.materialQuality,
        glassStrength: this.glassStrength,
        chipId: 'player_panel_danmaku_chip',
        chipW: showDanmakuLabel ? -1 : 36,
        padH: showDanmakuLabel ? 11 : 0,
        a11y: '发送弹幕',
        onTap: () => {
          Haptics.tap();
          this.onSendDanmaku();
        }
      }) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.message'))
            .fontSize(14)
            .maxFontScale(1.15)
            .fontColor([this.icon()])
          if (showDanmakuLabel) {
            Text('发弹幕')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private firstRowDual() {
    Row() {
      Row() {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_intro_chip',
          padH: 12,
          a11y: '回到简介顶部',
          onTap: () => {
            Haptics.tick();
            this.onIntroTap();
          }
        }) {
          Row({ space: 5 }) {
            Row()
              .width(3)
              .height(12)
              .borderRadius(1.5)
              .backgroundColor(Tokens.accent)
            Text('简介')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.fg())
              .maxLines(1)
            if (this.showRelatedHint) {
              Text('· 推荐')
                .fontSize(11)
                .maxFontScale(1.15)
                .fontColor(Tokens.dim2)
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .layoutWeight(48)
      .padding({ right: 8 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)

      Row({ space: 6 }) {
        Row() {
          SlidingSegment({
            options: this.dualRightTabs,
            selected: this.dualRightTab,
            compact: true,
            floatingGlass: true,
            inMaterialScope: true,
            scrollable: this.scrollDualRightTabs,
            sizePreset: this.compactDualRightTabs ? 'compact' : '',
            onSelect: (id: string) => {
              this.onSelectDualRightTab(id);
            }
          })
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .hitTestBehavior(HitTestMode.Transparent)

        this.downloadAndDanmakuChips(this.showDualRightDanmakuLabel)
      }
      .layoutWeight(52)
      .padding({ left: 10 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private firstRowSingle() {
    Row({ space: 6 }) {
      Row() {
        SlidingSegment({
          options: this.panelTabs,
          selected: this.activeTab,
          compact: true,
          floatingGlass: true,
          inMaterialScope: true,
          scrollable: this.scrollPanelTabs,
          sizePreset: this.compactPanelTabs ? 'compact' : '',
          onSelect: (id: string) => {
            this.onSelectPanelTab(id);
          }
        })
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .hitTestBehavior(HitTestMode.Transparent)

      if (!this.isLive) {
        this.downloadAndDanmakuChips(!this.collapseSingleDanmakuLabel)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private commentActionChips() {
    Row({ space: 6 }) {
      if (this.canToggleCollapse) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_toggle_video_btn',
          chipW: this.compactActionLabels ? 33 : -1,
          chipH: 33,
          padH: this.compactActionLabels ? 0 : 10,
          a11y: this.collapsedActive ? '展开视频窗口' : '收起视频增大评论区',
          onTap: () => {
            Haptics.tap();
            this.onToggleCollapse();
          }
        }) {
          Row({ space: 4 }) {
            SymbolGlyph(this.collapsedActive ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
              .fontSize(13)
              .maxFontScale(1.15)
              .fontColor([this.collapsedActive ? Tokens.accent : this.icon()])
            if (!this.compactActionLabels) {
              Text(this.collapsedActive ? '展开视频' : '收起视频')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.collapsedActive ? Tokens.accent : this.fg())
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }

      if (!this.isLive) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_note_chip',
          chipW: this.compactActionLabels ? 33 : -1,
          chipH: 33,
          padH: this.compactActionLabels ? 0 : 10,
          a11y: '记笔记',
          onTap: () => {
            Haptics.tap();
            this.onNote();
          }
        }) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(13.5)
              .maxFontScale(1.15)
              .fontColor([this.icon()])
            if (!this.compactActionLabels) {
              Text('记笔记')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.fg())
                .maxLines(1)
            }
          }
          .alignItems(VerticalAlign.Center)
        }
      }

      if (this.compactPanelHeight) {
        PanelGlassChip({
          hdsOn: this.hdsOn,
          themeDark: this.themeDark,
          materialQuality: this.materialQuality,
          glassStrength: this.glassStrength,
          chipId: 'player_panel_write_comment_chip',
          chipH: 33,
          padH: 10,
          a11y: '写评论',
          onTap: () => {
            Haptics.tap();
            this.onWriteComment();
          }
        }) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([this.icon()])
            Text('写评论')
              .fontSize(11.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
        }
      }
    }
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private secondRowComments() {
    Row() {
      if (this.dualColumn) {
        Blank()
          .layoutWeight(48)
          .hitTestBehavior(HitTestMode.None)
      }
      Row({ space: 8 }) {
        SlidingSegment({
          options: COMMENT_SORT_TABS,
          selected: String(this.commentSortMode),
          compact: true,
          floatingGlass: true,
          inMaterialScope: true,
          sizePreset: 'compact',
          onSelect: (id: string) => {
            const mode: number = panelHeaderSortModeOf(id);
            if (this.commentSortMode !== mode) {
              this.onSelectSort(mode);
            }
          }
        })

        Blank()
          .hitTestBehavior(HitTestMode.None)

        if (!this.isLive || this.compactPanelHeight) {
          this.commentActionChips()
        }
      }
      .layoutWeight(this.dualColumn ? 52 : 1)
      .padding(this.dualColumn ? { left: 10 } : 0)
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private secondRowAi() {
    Row() {
      if (this.dualColumn) {
        Blank()
          .layoutWeight(48)
          .hitTestBehavior(HitTestMode.None)
      }
      Row({ space: 8 }) {
        SlidingSegment({
          options: AI_SUB_TABS,
          selected: this.aiSubMode,
          compact: true,
          floatingGlass: true,
          inMaterialScope: true,
          sizePreset: 'compact',
          onSelect: (id: string) => {
            this.onSelectAiSub(id);
          }
        })

        Blank()
          .hitTestBehavior(HitTestMode.None)

        if (this.showResummarize) {
          PanelGlassChip({
            hdsOn: this.hdsOn,
            themeDark: this.themeDark,
            materialQuality: this.materialQuality,
            glassStrength: this.glassStrength,
            chipId: 'player_panel_resummarize_chip',
            chipH: 33,
            padH: 12,
            a11y: '重新总结',
            onTap: () => {
              Haptics.tap();
              this.onResummarize();
            }
          }) {
            Text('重新总结')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.fg())
              .maxLines(1)
          }
        }
      }
      .layoutWeight(this.dualColumn ? 52 : 1)
      .padding(this.dualColumn ? { left: 10 } : 0)
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.wideSplit && !this.themeDark && !this.topBarGlassMask) {
        Row()
          .width('100%')
          .height(this.topInset)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [['#1A000000', 0.0], ['#00000000', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        if (this.dualColumn) {
          this.firstRowDual()
        } else {
          this.firstRowSingle()
        }

        if (this.secondRow === 'comments') {
          this.secondRowComments()
        } else if (this.secondRow === 'ai') {
          this.secondRowAi()
        }
      }
      .width('100%')
      .padding({
        left: (this.wideSplit && this.compactPanelTabs) ? 10 : Tokens.pagePad,
        right: (this.wideSplit && this.compactPanelTabs) ? 10 : Tokens.pagePad,
        top: this.headerTopPad,
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

/** 下方双栏顶栏（非沉浸模式）：左 48% 简介与推荐标题胶囊，右 52% 评论/AI 切换与缓存/发弹幕。 */
@Component
export struct PlayerDualBottomHeader {
  @Prop showRelatedHint: boolean = false;
  @Prop compactDualLeft: boolean = false;
  @Prop compactDualRight: boolean = false;
  @Prop tightHeight: boolean = false;
  @Prop dualRightTabs: SegmentOption[] = [];
  @Prop dualRightTab: string = '';
  @Prop scrollDualRightTabs: boolean = false;
  @Prop compactDualRightTabs: boolean = false;
  @Prop showDanmakuLabel: boolean = true;
  @Prop caching: boolean = false;

  onIntroTap: () => void = () => {};
  onSelectDualRightTab: (id: string) => void = () => {};
  onDownload: () => void = () => {};
  onSendDanmaku: () => void = () => {};

  build() {
    Row() {
      Row({ space: 6 }) {
        Row({ space: 5 }) {
          Row()
            .width(3)
            .height(12)
            .borderRadius(1.5)
            .backgroundColor(Tokens.accent)
          Text('简介')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
          if (this.showRelatedHint) {
            Text('· 相关推荐')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
          }
        }
        .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.onIntroTap();
        })
      }
      .layoutWeight(48)
      .padding({
        left: this.compactDualLeft ? 10 : Tokens.pagePad,
        right: 8,
        top: this.tightHeight ? 6 : 10,
        bottom: this.tightHeight ? 5 : 8
      })
      .alignItems(VerticalAlign.Center)

      Row()
        .width(0.5)
        .height(22)
        .backgroundColor(Tokens.lineSoft)

      Row({ space: 6 }) {
        Row() {
          SlidingSegment({
            options: this.dualRightTabs,
            selected: this.dualRightTab,
            compact: true,
            scrollable: this.scrollDualRightTabs,
            sizePreset: this.compactDualRightTabs ? 'compact' : '',
            onSelect: (id: string) => {
              this.onSelectDualRightTab(id);
            }
          })
        }
        .layoutWeight(1)

        Row({ space: 6 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.caching) {
              LoadingProgress().width(14).height(14).color(Tokens.accent)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                .fontSize(15)
                .fontColor([Tokens.accent])
            }
          }
          .width(28)
          .height(28)
          .borderRadius(14)
          .backgroundColor(Tokens.accentSoft)
          .accessibilityText('离线缓存')
          .onClick(() => {
            this.onDownload();
          })

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(14)
              .fontColor([Tokens.accent])
            if (this.showDanmakuLabel) {
              Text('发弹幕')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .maxLines(1)
            }
          }
          .width(this.showDanmakuLabel ? undefined : 28)
          .height(this.showDanmakuLabel ? undefined : 28)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .padding(this.showDanmakuLabel
            ? { left: 10, right: 10, top: 6, bottom: 6 }
            : { left: 0, right: 0, top: 0, bottom: 0 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .accessibilityText('发送弹幕')
          .onClick(() => {
            Haptics.tap();
            this.onSendDanmaku();
          })
        }
        .flexShrink(0)
      }
      .layoutWeight(52)
      .padding({
        left: this.compactDualRight ? 10 : Tokens.pagePad,
        right: this.compactDualRight ? 10 : Tokens.pagePad,
        top: this.tightHeight ? 6 : 10,
        bottom: this.tightHeight ? 5 : 8
      })
      .alignItems(VerticalAlign.Center)
    }
    .id('player_dual_bottom_header')
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })
  }
}
