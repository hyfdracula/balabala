import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { DanmakuItem, LiveEmoteItem, LiveEmotePackage, LiveReplyTarget } from '../../common/Types';
import { DANMAKU_SEND_COLORS, DanmakuSendColor } from '../../core/danmaku/DanmakuSettingsPanel';
import { LiveEmoteApi } from '../../core/live/LiveEmoteApi';
import {
  extractTrailingLiveMentionQuery,
  filterLiveMentionCandidates
} from '../../core/live/LiveEmoteProtocol';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { LiveEmotePickerBar } from '../live/LiveEmotePickerBar';
import { LiveMentionPickerBar } from '../live/LiveMentionPickerBar';
import { dmDotColor } from './PlayerModels';

/** 播放页发射弹幕浮层（支持直播 / 点播弹幕位置、字号、色板与快捷跳转列表/设置，并支持高级视觉与光感玻璃材质适配） */
@Component
export struct PlayerDanmakuComposeSheetView {
  @Prop isLive: boolean = false;
  @Prop liveRoomId: number = 0;
  @Prop danmakuOn: boolean = true;
  @Prop dmSendMode: number = 1;
  @Prop dmSendFontSize: number = 25;
  @Prop dmSendColorDec: number = 16777215;
  @Prop dmDraft: string = '';
  @Prop liveReplyMid: number = 0;
  @Prop liveReplyUname: string = '';
  @Prop liveMentionCandidates: LiveReplyTarget[] = [];

  onOpenList: () => void = () => {};
  onOpenSettings: () => void = () => {};
  onToggleDanmaku: (on: boolean) => void = () => {};
  onSelectMode: (mode: number) => void = () => {};
  onSelectFontSize: (fs: number) => void = () => {};
  onSelectColor: (dec: number) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSend: () => void = () => {};
  onSendLiveSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => void = () => {};
  onLiveEmotesLoaded: () => void = () => {};
  onSelectLiveReply: (target: LiveReplyTarget, fromInlineQuery: boolean) => void = () => {};
  onClearLiveReply: () => void = () => {};
  onOpenLiveUserSpace: (target: LiveReplyTarget) => void = () => {};

  @State private liveEmotePickerOpen: boolean = false;
  @State private liveMentionPickerOpen: boolean = false;
  @State private liveEmoteLoadedRev: number = 0;
  private readonly dmInputCtrl: EmoteRichInputController = new EmoteRichInputController();

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('danmakuComposeImmersive') danmakuComposeImmersive: boolean = PrefsStore.settings().danmakuComposeImmersive;
  @StorageLink('playerWinHeightVp') winHeightVp: number = 844;

  private isGlassActive(): boolean {
    return this.glassStrength >= 0 && this.danmakuComposeImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private isCompactHeight(): boolean {
    return this.winHeightVp > 100 && this.winHeightVp <= 460;
  }

  private titleFg(): ResourceColor {
    if (this.isGlassActive()) {
      return this.themeDark ? '#F5F7FA' : '#12151C';
    }
    return Tokens.fg;
  }

  private chipFg(selected: boolean): ResourceColor {
    if (selected) {
      return Tokens.accentInk;
    }
    if (this.isGlassActive()) {
      return this.themeDark ? '#F0F3F8' : '#181B22';
    }
    return Tokens.fg;
  }

  private chipBg(selected: boolean): ResourceColor {
    if (selected) {
      return Tokens.accent;
    }
    if (this.isGlassActive()) {
      return this.themeDark ? '#540F141F' : '#85FFFFFF';
    }
    return Tokens.surface2;
  }

  private chipBorder(selected: boolean): BorderOptions {
    if (!this.isGlassActive() || selected) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.6,
      color: this.themeDark ? '#38FFFFFF' : '#240F172A'
    };
    return rim;
  }

  private accentChipBg(): ResourceColor {
    if (this.isGlassActive()) {
      return this.themeDark ? '#59121722' : '#A8FFFFFF';
    }
    return Tokens.accentSoft;
  }

  private accentChipBorder(): BorderOptions {
    if (!this.isGlassActive()) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.7,
      color: Tokens.accent
    };
    return rim;
  }

  private inputBg(): ResourceColor {
    if (this.isGlassActive()) {
      return this.themeDark ? '#660D121C' : '#96FFFFFF';
    }
    return Tokens.surface2;
  }

  private inputBorder(): BorderOptions {
    if (!this.isGlassActive()) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.8,
      color: this.themeDark ? '#42FFFFFF' : '#2B0F172A'
    };
    return rim;
  }

  private inputFg(): ResourceColor {
    if (this.isGlassActive()) {
      return this.themeDark ? '#F5F7FA' : '#12151C';
    }
    return Tokens.fg;
  }

  private inputPlaceholderFg(): ResourceColor {
    if (this.isGlassActive()) {
      return this.themeDark ? '#B0BAC9' : '#4B5260';
    }
    return this.pal.dim2;
  }

  private inlineLiveMentionCandidates(): LiveReplyTarget[] {
    if (!this.isLive || this.liveReplyMid > 0 || this.liveMentionPickerOpen || this.dmDraft.indexOf('@') < 0) {
      return [];
    }
    const q: string | null = extractTrailingLiveMentionQuery(this.dmDraft);
    if (q === null) {
      return [];
    }
    return filterLiveMentionCandidates(this.liveMentionCandidates, q, 8);
  }

  private resolvedPlaceholder(): string {
    if (this.isLive && this.liveReplyMid > 0 && this.liveReplyUname.trim() !== '') {
      return '回复 @' + this.liveReplyUname.trim() + '...';
    }
    return this.isLive ? '发条实时直播弹幕互动...' : '发条友善的弹幕见证当下...';
  }

  private colorDotBorder(selected: boolean): BorderOptions {
    if (selected) {
      const active: BorderOptions = { width: 2.2, color: Tokens.accent };
      return active;
    }
    const idle: BorderOptions = {
      width: this.isGlassActive() ? 0.9 : 0.8,
      color: this.isGlassActive()
        ? (this.themeDark ? '#70FFFFFF' : '#380F172A')
        : Tokens.line
    };
    return idle;
  }

  build() {
    Column({ space: this.isCompactHeight() ? 7 : 10 }) {
      Row({ space: 8 }) {
        Text(this.isLive ? '发送直播弹幕' : '发射弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.titleFg())
        Blank()
        if (!this.isLive) {
          Text('弹幕列表')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.chipFg(false))
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipBg(false))
            .border(this.chipBorder(false))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.onOpenList();
            })
        }
        Text('样式设置')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.accentChipBg())
          .border(this.accentChipBorder())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.onOpenSettings();
          })
        Toggle({ type: ToggleType.Switch, isOn: this.danmakuOn })
          .selectedColor(Tokens.accent)
          .onChange((on: boolean) => {
            this.onToggleDanmaku(on);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 6 }) {
        Text('滚动')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.chipFg(this.dmSendMode === 1))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.chipBg(this.dmSendMode === 1))
          .border(this.chipBorder(this.dmSendMode === 1))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.onSelectMode(1); })
        Text('顶部')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.chipFg(this.dmSendMode === 5))
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.chipBg(this.dmSendMode === 5))
          .border(this.chipBorder(this.dmSendMode === 5))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => { Haptics.tick(); this.onSelectMode(5); })
        if (!this.isLive) {
          Text('底部')
            .fontSize(11.5)
            .fontWeight(this.dmSendMode === 4 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.chipFg(this.dmSendMode === 4))
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipBg(this.dmSendMode === 4))
            .border(this.chipBorder(this.dmSendMode === 4))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => { Haptics.tick(); this.onSelectMode(4); })
          Blank()
          Text('小字')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 18 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.chipFg(this.dmSendFontSize === 18))
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipBg(this.dmSendFontSize === 18))
            .border(this.chipBorder(this.dmSendFontSize === 18))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => { Haptics.tick(); this.onSelectFontSize(18); })
          Text('标准')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 25 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.chipFg(this.dmSendFontSize === 25))
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.chipBg(this.dmSendFontSize === 25))
            .border(this.chipBorder(this.dmSendFontSize === 25))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => { Haptics.tick(); this.onSelectFontSize(25); })
        }
      }
      .width('100%')

      Row({ space: 8 }) {
        ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(22)
              .height(22)
              .borderRadius(11)
              .backgroundColor(clr.hex)
              .border(this.colorDotBorder(this.dmSendColorDec === clr.dec))
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .onClick(() => {
            Haptics.tick();
            this.onSelectColor(clr.dec);
          })
        }, (clr: DanmakuSendColor) => 'dmc_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0') + '_' + (this.isGlassActive() ? 'g1' : 'g0') + '_' + (this.themeDark ? 'd' : 'l'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      if (this.isLive && this.liveReplyMid > 0 && this.liveReplyUname !== '') {
        Row({ space: 6 }) {
          Row({ space: 4 }) {
            Text('回复')
              .fontSize(11)
              .fontColor(this.inputPlaceholderFg())
            Text('@' + this.liveReplyUname)
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 220 })
          }
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            Haptics.tap();
            this.onOpenLiveUserSpace({ mid: this.liveReplyMid, uname: this.liveReplyUname, dmid: '' });
          })

          Blank()

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(11.5)
              .fontColor([this.inputPlaceholderFg()])
          }
          .id('live_fs_reply_target_clear_btn')
          .accessibilityText('取消 @ 回复')
          .width(22)
          .height(22)
          .borderRadius(11)
          .onClick(() => {
            Haptics.soft();
            this.onClearLiveReply();
          })
        }
        .id('live_fs_reply_target_bar')
        .width('100%')
        .padding({ left: 10, right: 6, top: 4.5, bottom: 4.5 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.inputBg())
        .border(this.inputBorder())
        .alignItems(VerticalAlign.Center)
      } else if (this.inlineLiveMentionCandidates().length > 0) {
        LiveMentionPickerBar({
          candidates: this.inlineLiveMentionCandidates(),
          activeReplyMid: this.liveReplyMid,
          compact: this.isCompactHeight(),
          glassActive: this.isGlassActive(),
          mode: 'inline',
          onSelectMention: (target: LiveReplyTarget) => {
            this.onSelectLiveReply(target, true);
          }
        })
      }

      if (this.isLive && this.liveMentionPickerOpen) {
        LiveMentionPickerBar({
          candidates: this.liveMentionCandidates,
          activeReplyMid: this.liveReplyMid,
          compact: this.isCompactHeight(),
          glassActive: this.isGlassActive(),
          mode: 'panel',
          onSelectMention: (target: LiveReplyTarget) => {
            this.liveMentionPickerOpen = false;
            this.onSelectLiveReply(target, false);
          },
          onOpenUserSpace: (target: LiveReplyTarget) => {
            this.liveMentionPickerOpen = false;
            this.onOpenLiveUserSpace(target);
          },
          onClose: () => {
            this.liveMentionPickerOpen = false;
          }
        })
      }

      if (this.isLive && this.liveRoomId > 0 && this.liveEmotePickerOpen) {
        LiveEmotePickerBar({
          roomId: this.liveRoomId,
          compact: this.isCompactHeight(),
          glassActive: this.isGlassActive(),
          onPickInline: (tok: string) => {
            this.dmInputCtrl.insertEmote(tok);
          },
          onSendSticker: (item: LiveEmoteItem, pkg: LiveEmotePackage) => {
            this.onSendLiveSticker(item, pkg);
          },
          onLoaded: () => {
            this.liveEmoteLoadedRev += 1;
            this.onLiveEmotesLoaded();
          }
        })
      }

      Row({ space: 8 }) {
        if (this.isLive && this.liveRoomId > 0) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face_smiling'))
              .fontSize(18)
              .fontColor([this.liveEmotePickerOpen ? Tokens.accent : this.chipFg(false)])
          }
          .id('live_fs_compose_emote_btn')
          .accessibilityText('直播间表情')
          .width(this.isCompactHeight() ? 36 : 40)
          .height(this.isCompactHeight() ? 36 : 40)
          .borderRadius(20)
          .backgroundColor(this.inputBg())
          .border(this.inputBorder())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            if (!this.liveEmotePickerOpen) {
              this.dmInputCtrl.stopEditing();
              this.liveMentionPickerOpen = false;
            }
            this.liveEmotePickerOpen = !this.liveEmotePickerOpen;
          })

          Stack({ alignContent: Alignment.Center }) {
            Text('@')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor((this.liveMentionPickerOpen || this.liveReplyMid > 0) ? this.pal.accent : this.chipFg(false))
          }
          .id('live_fs_compose_at_btn')
          .accessibilityText('@ 直播间用户')
          .width(this.isCompactHeight() ? 36 : 40)
          .height(this.isCompactHeight() ? 36 : 40)
          .borderRadius(20)
          .backgroundColor(this.inputBg())
          .border(this.inputBorder())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            if (!this.liveMentionPickerOpen) {
              this.dmInputCtrl.stopEditing();
              this.liveEmotePickerOpen = false;
            }
            this.liveMentionPickerOpen = !this.liveMentionPickerOpen;
          })
        }
        EmoteRichInput({
          text: this.dmDraft,
          placeholder: this.resolvedPlaceholder(),
          inputId: this.isLive ? 'live_fs_dm_input' : 'vod_dm_compose_input',
          singleLineMode: true,
          fixedHeightVal: this.isCompactHeight() ? 36 : 40,
          fontSizeVal: Tokens.fsBody,
          fontColorVal: this.inputFg(),
          placeholderColorVal: this.inputPlaceholderFg(),
          bgColorVal: this.inputBg(),
          borderOpts: this.inputBorder(),
          borderRadiusVal: Tokens.rPill,
          padLeft: 14,
          padRight: 14,
          padTop: this.isCompactHeight() ? 8 : 10,
          padBottom: this.isCompactHeight() ? 8 : 10,
          enterKey: EnterKeyType.Send,
          enableEmoteImages: this.isLive,
          extraEmoteUrls: (this.isLive && this.liveRoomId > 0 && this.liveEmoteLoadedRev >= 0)
            ? (LiveEmoteApi.getRoomInlineUrls(this.liveRoomId) ?? {})
            : {},
          inputController: this.dmInputCtrl,
          onDraftChange: (v: string) => {
            this.onDraftChange(v);
          },
          onSubmitInput: () => {
            this.onSend();
          }
        })
          .layoutWeight(1)
        Text('发射')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: this.isCompactHeight() ? 8 : 10, bottom: this.isCompactHeight() ? 8 : 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.onSend();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({
      left: 18,
      right: 18,
      top: this.isCompactHeight() ? 10 : 8,
      bottom: this.isCompactHeight() ? 12 : 24
    })
  }
}

/** 播放页弹幕列表浮层（支持当前附近 / 全部时间切换、关键词搜索、时间轴跳转与点赞互动） */
@Component
export struct PlayerDanmakuListSheetView {
  @Prop totalCount: number = 0;
  @Prop visibleItems: DanmakuItem[] = [];
  @Prop dmListFilter: string = 'near';
  @Prop dmListQuery: string = '';
  @Prop dmListLoading: boolean = false;
  @Prop dmLikeRev: number = 0;

  canLikeFn: (dm: DanmakuItem) => boolean = () => false;
  isLikedFn: (dm: DanmakuItem) => boolean = () => false;
  likeCountFn: (dm: DanmakuItem) => number = () => 0;

  onOpenCompose: () => void = () => {};
  onSwitchFilter: (filter: string) => void = () => {};
  onQueryChange: (q: string) => void = () => {};
  onSeekToMs: (ms: number) => void = () => {};
  onToggleLike: (dm: DanmakuItem) => void = () => {};
  onScrollRange: (start: number, end: number) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private readonly searchFocusToken: string = KeyboardShortcuts.allocId('player_dm_list_search');

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, false);
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('弹幕列表')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('已加载 ' + String(this.totalCount) + ' 条 · 点按时间跳转，右侧可点赞互动')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('发弹幕')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onOpenCompose();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Row({ space: 4 }) {
          Text('当前附近')
            .id('player_dm_list_filter_near')
            .fontSize(11.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(this.dmListFilter === 'near' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'near' ? Tokens.accentInk : Tokens.dim)
            .height(32)
            .padding({ left: 10, right: 10 })
            .textAlign(TextAlign.Center)
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'near' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              this.onSwitchFilter('near');
            })
          Text('全部时间')
            .id('player_dm_list_filter_all')
            .fontSize(11.5)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(this.dmListFilter === 'all' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'all' ? Tokens.accentInk : Tokens.dim)
            .height(32)
            .padding({ left: 10, right: 10 })
            .textAlign(TextAlign.Center)
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'all' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              this.onSwitchFilter('all');
            })
        }
        .flexShrink(0)

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(13)
            .maxFontScale(1.15)
            .fontColor([Tokens.dim2])
            .flexShrink(0)
          TextInput({ text: this.dmListQuery, placeholder: '搜索弹幕...' })
            .id('player_dm_list_search_input')
            .accessibilityText('搜索弹幕')
            .layoutWeight(1)
            .height(32)
            .fontSize(Tokens.fsCaption)
            .placeholderFont({ size: Tokens.fsCaption })
            .maxFontScale(1.15)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .caretColor(Tokens.accent)
            .backgroundColor(Color.Transparent)
            .borderRadius(0)
            .padding({ left: 2, right: 2, top: 0, bottom: 0 })
            .enterKeyType(EnterKeyType.Search)
            .onFocus(() => {
              KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, true);
            })
            .onBlur(() => {
              KeyboardShortcuts.setTextInputFocused(this.searchFocusToken, false);
            })
            .onChange((v: string) => {
              this.onQueryChange(v);
            })
          if (this.dmListQuery !== '') {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(11)
                .maxFontScale(1.15)
                .fontColor([Tokens.dim2])
            }
            .id('player_dm_list_search_clear_btn')
            .accessibilityText('清空弹幕搜索')
            .width(22)
            .height(22)
            .borderRadius(11)
            .flexShrink(0)
            .onClick(() => {
              this.onQueryChange('');
            })
          }
        }
        .layoutWeight(1)
        .height(32)
        .padding({ left: 10, right: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.dmListLoading && this.totalCount === 0) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
          Text('正在加载弹幕列表...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.visibleItems.length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.message')).fontSize(28).fontColor([Tokens.dim2])
          Text(this.totalCount === 0 ? '当前视频暂无已加载弹幕' : '没有匹配的弹幕内容')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.visibleItems, (dm: DanmakuItem) => {
            ListItem() {
              Row({ space: 8 }) {
                Text(Format.durationMs(dm.progressMs))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .onClick(() => {
                    this.onSeekToMs(dm.progressMs);
                  })

                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(dmDotColor(dm.colorHex))
                  .flexShrink(0)

                Text(dm.content)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .onClick(() => {
                    if (Format.copyText(dm.content)) {
                      Haptics.soft();
                      Toast.ok('已复制弹幕内容');
                    }
                  })

                if (this.canLikeFn(dm)) {
                  Row({ space: 4 }) {
                    SymbolGlyph(this.isLikedFn(dm)
                      ? $r('sys.symbol.hand_thumbsup_fill')
                      : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(13.5)
                      .fontColor([this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim])
                    if (this.likeCountFn(dm) > 0) {
                      Text(Format.count(this.likeCountFn(dm)))
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim)
                    } else {
                      Text(this.isLikedFn(dm) ? '已赞' : '赞')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isLikedFn(dm) ? Tokens.accentInk : Tokens.dim)
                    }
                  }
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.isLikedFn(dm) ? Tokens.accent : Tokens.surface2)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.onToggleLike(dm);
                  })
                }
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(VerticalAlign.Center)
            }
          }, (dm: DanmakuItem, idx: number) => dm.id + '_' + String(dm.progressMs) + '_' + String(idx) + '_' + String(this.dmLikeRev))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .onScrollIndex((start: number, end: number) => {
          this.onScrollRange(start, end);
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset + 16 })
  }
}
