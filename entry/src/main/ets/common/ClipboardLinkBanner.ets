import { BiliLinkNavigator } from './BiliLinkNavigator';
import { ClipboardAuthorizedReadResult, ClipboardLinkDetector } from './ClipboardLinkDetector';
import { resolveClipboardBannerBottomVp } from './ClipboardLinkRules';
import { DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT, DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT } from './DockConfig';
import { Haptics } from './Haptics';
import { isBottomAudioMiniBarOccupying } from './SafeAreaReservePolicy';
import { StorageKeys } from './StorageKeys';
import { TABLET_NAV_MODE_BOTTOM, isShellSideRailActive } from './TabletNavPolicy';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette, Tokens } from './Tokens';

/**
 * 首页底部剪贴板链接快捷直达悬浮条：
 * - 严格遵守鸿蒙安全控件 PasteButton 合规要求：外层使用实色高对比卡片（无 blur / scale / opacity<1 遮挡或变形），
 *   确保用户点按安全粘贴按钮 100% 通过系统临时剪贴板授权校验；
 * - 若系统已授予 READ_PASTEBOARD 并完成本地 B 站格式预校验（verifiedCandidate 非空），直接展示识别出的类型与摘要
 *   并提供「打开」直达按钮；零权限模式下展示安全「粘贴」控件并在点击授权后做严格本地 B 站格式校验；
 * - 适配直板手机、折叠屏、阔折叠与平板侧边导航栏，自动避让底栏与独立「听」底条。
 */
@Component
export struct ClipboardLinkBanner {
  @Prop changeCount: number = 0;
  @Prop verifiedCandidate: string = '';
  @Prop verifiedKindLabel: string = '';
  @Prop verifiedPreview: string = '';
  @Prop fromBiliOfficial: boolean = false;
  @Consume('stack') stack: NavPathStack;
  onDismiss: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('bottomInset') bottomInset: number = 0;
  @StorageLink('dockWidth') dockWidth: string = 'standard';
  @StorageLink(StorageKeys.SHELL_TAB) shellTab: number = 0;
  @StorageLink(StorageKeys.DOCK_ALWAYS_SHOW) dockAlwaysShow: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') dockHidden: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = 0;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_SCALE) dockFollowSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT) dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
  @StorageLink(StorageKeys.EFFECTIVE_UI_SCALE) effectiveUiScale: number = 1.0;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private bannerBottomVp(): number {
    return resolveClipboardBannerBottomVp({
      winWidthVp: this.winWidthVp,
      winHeightVp: this.winHeightVp,
      bottomInsetVp: this.bottomInset,
      dockBottomOffsetVp: this.dockBottomOffsetVp,
      dockWidth: this.dockWidth,
      dockAutoHide: this.dockAutoHide,
      dockHidden: this.dockHidden,
      dockAlwaysShow: this.dockAlwaysShow,
      shellTab: this.shellTab,
      sideRailActive: isShellSideRailActive(this.tabletNavMode, this.winWidthVp),
      audioBottomBarActive: isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode),
      effectiveUiScale: this.effectiveUiScale,
      dockFollowSystemScale: this.dockFollowSystemScale,
      dockFollowSystemHeight: this.dockFollowSystemHeight
    });
  }

  private bannerTitleText(): string {
    if (this.verifiedCandidate !== '') {
      const label: string = this.verifiedKindLabel !== '' ? this.verifiedKindLabel : '链接';
      return '检测到 B 站' + label;
    }
    if (this.fromBiliOfficial) {
      return '检测到哔哩哔哩剪贴板链接';
    }
    return '检测到剪贴板链接';
  }

  private bannerSubtitleText(): string {
    if (this.verifiedCandidate !== '') {
      return this.verifiedPreview !== ''
        ? (this.verifiedPreview + ' · 点右侧立即打开')
        : '点右侧立即打开 B 站内容';
    }
    if (this.fromBiliOfficial) {
      return '点粘贴本地校验后直达';
    }
    return '点粘贴校验 B 站 / BV / av';
  }

  private handleDirectOpenClick(): void {
    if (this.changeCount > 0) {
      ClipboardLinkDetector.markChangeCountHandled(this.changeCount);
    }
    const target: string = this.verifiedCandidate.trim();
    this.onDismiss();
    if (target === '') {
      return;
    }
    Haptics.success();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: target
    });
  }

  private async handlePasteClick(result: PasteButtonOnClickResult): Promise<void> {
    if (this.changeCount > 0) {
      ClipboardLinkDetector.markChangeCountHandled(this.changeCount);
    }
    if (result !== PasteButtonOnClickResult.SUCCESS) {
      Toast.info('未能读取剪贴板，请重试');
      return;
    }
    try {
      const readRes: ClipboardAuthorizedReadResult = await ClipboardLinkDetector.readAuthorizedMatch();
      this.onDismiss();
      if (!readRes.hasContent) {
        Toast.info('剪贴板为空，请先复制 B 站链接或 BV/av 号');
        return;
      }
      if (readRes.match === null) {
        Toast.info('当前剪贴板非 B 站链接（支持 bilibili.com/b23.tv/BV/av 号）');
        return;
      }
      Haptics.success();
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: readRes.match.candidate
      });
    } catch (_e) {
      this.onDismiss();
      Toast.err('读取剪贴板失败，请重试');
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 10 }) {
        Row() {
          SymbolGlyph($r('sys.symbol.link'))
            .fontSize(16)
            .fontColor([this.pal.accent])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.pal.accentSoft)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)

        Column({ space: 2 }) {
          Text(this.bannerTitleText())
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.bannerSubtitleText())
            .fontSize(11)
            .fontColor(this.pal.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.verifiedCandidate !== '') {
          Button('打开', { type: ButtonType.Capsule, stateEffect: true })
            .id('clipboard_link_banner_open')
            .height(34)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .backgroundColor(this.pal.accent)
            .padding({ left: 16, right: 16 })
            .onClick(() => {
              this.handleDirectOpenClick();
            })
        } else {
          PasteButton({
            icon: PasteIconStyle.LINES,
            text: PasteDescription.PASTE,
            buttonType: ButtonType.Capsule
          })
            .id('clipboard_link_banner_paste')
            .height(34)
            .iconSize(14)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .iconColor(this.pal.accentInk)
            .backgroundColor(this.pal.accent)
            .textIconSpace(5)
            .padding({ left: 13, right: 13, top: 6, bottom: 6 })
            .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
              void this.handlePasteClick(result);
            })
        }

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(13)
            .fontColor([this.pal.dim])
        }
        .id('clipboard_link_banner_close')
        .width(28)
        .height(28)
        .borderRadius(14)
        .backgroundColor(this.pal.surface2)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .onClick(() => {
          Haptics.tap();
          if (this.changeCount > 0) {
            ClipboardLinkDetector.markChangeCountHandled(this.changeCount);
          }
          this.onDismiss();
        })
      }
      .id('clipboard_link_banner')
      .width('100%')
      .constraintSize({ maxWidth: 440 })
      .padding({ left: 12, right: 10, top: 10, bottom: 10 })
      .borderRadius(22)
      .backgroundColor(this.pal.surface)
      .border({ width: 0.85, color: this.pal.line })
      .shadow({
        radius: 22,
        color: this.pal.isDark ? '#70000000' : '#240F172A',
        offsetX: 0,
        offsetY: 8
      })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Default)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14, bottom: this.bannerBottomVp() })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
