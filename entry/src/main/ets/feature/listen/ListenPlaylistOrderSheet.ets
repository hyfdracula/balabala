import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsDivider, VividSpinIcon } from '../settings/SettingsWidgets';
import {
  DEFAULT_LISTEN_PLAYLIST_ORDER,
  DEFAULT_LISTEN_PLAYLIST_ORDER_KEY,
  LISTEN_PLAYLIST_SECTION_FAV,
  LISTEN_PLAYLIST_SECTION_LOCAL,
  LISTEN_PLAYLIST_SECTION_OFFLINE,
  LOCAL_FIRST_LISTEN_PLAYLIST_ORDER,
  ListenPlaylistSectionId,
  isDefaultListenPlaylistOrder,
  isLocalPlaylistPinnedTop,
  listenPlaylistSectionDesc,
  listenPlaylistSectionTitle,
  moveListenPlaylistSection,
  normalizeListenPlaylistOrder,
  parseListenPlaylistOrderKey
} from './ListenPlaylistOrderConfig';

export function listenPlaylistSectionIcon(id: ListenPlaylistSectionId): Resource {
  if (id === LISTEN_PLAYLIST_SECTION_LOCAL) {
    return $r('sys.symbol.music_note_list');
  }
  if (id === LISTEN_PLAYLIST_SECTION_FAV) {
    return $r('sys.symbol.star_fill');
  }
  return $r('sys.symbol.arrow_down_circle');
}

/**
 * 「听」歌单页板块排序单行组件：
 * - 左侧配备品牌色 VividSpinIcon、标题与位次胶囊；
 * - 右侧提供独立 32x32vp 上移 / 下移圆形热区，并暴露稳定测试 ID 与无障碍朗读标签；
 * - 全量绑定 StorageKeys.THEME_PALETTE 响应式调色板，切换深浅色实时同步不滞留旧色。
 */
@Component
export struct ListenPlaylistOrderRow {
  @Prop icon: Resource = $r('sys.symbol.music_note_list');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop rank: number = 1;
  @Prop canMoveUp: boolean = false;
  @Prop canMoveDown: boolean = false;
  @Prop upBtnId: string = '';
  @Prop downBtnId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;

  onMoveUp: () => void = () => {};
  onMoveDown: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 12 }) {
      VividSpinIcon({
        symbol: this.icon,
        entered: this.entered,
        cardDelay: this.cardDelay,
        glyphSize: 22,
        slotSize: 24,
        danger: false
      })

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)

          Text('第 ' + String(this.rank) + ' 位')
            .fontSize(10.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
        }
        .alignItems(VerticalAlign.Center)

        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([this.canMoveUp ? this.pal.fg : this.pal.dim2])
        }
        .id(this.upBtnId)
        .accessibilityText('上移 ' + this.title)
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.canMoveUp ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveUp ? 1.0 : 0.32)
        .enabled(this.canMoveUp)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          if (this.canMoveUp) {
            Haptics.tick();
            this.onMoveUp();
          }
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([this.canMoveDown ? this.pal.fg : this.pal.dim2])
        }
        .id(this.downBtnId)
        .accessibilityText('下移 ' + this.title)
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.canMoveDown ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveDown ? 1.0 : 0.32)
        .enabled(this.canMoveDown)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          if (this.canMoveDown) {
            Haptics.tick();
            this.onMoveDown();
          }
        })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 「听」歌单页板块排序半模态内容（供 ListenTabPage 与 SettingsHomeFeedPage 复用）：
 * - 顶部提供「默认（收藏夹在前）」与「自建歌单置顶」一键预设；
 * - 支持自由上下微调「本地自建歌单 / B 站收藏夹歌单 / 本地离线音频」顺序，B 站收藏夹内部始终保持原顺序；
 * - 不在 bindSheet 内嵌套无高度约束 Scroll，避免与系统 SheetScroll 冲突。
 */
@Component
export struct ListenPlaylistOrderSheetContent {
  @Prop bottomInset: number = 20;
  @Prop idPrefix: string = 'listen_playlist_order';
  @Prop showCounts: boolean = false;
  @Prop isLoggedIn: boolean = false;
  @Prop favFolderCount: number = 0;
  @Prop localPlaylistCount: number = 0;
  @Prop offlineCacheCount: number = 0;

  onClose: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.LISTEN_PLAYLIST_ORDER_KEY) @Watch('onOrderKeyChanged') orderKey: string =
    DEFAULT_LISTEN_PLAYLIST_ORDER_KEY;

  @State private order: ListenPlaylistSectionId[] = DEFAULT_LISTEN_PLAYLIST_ORDER.slice();

  aboutToAppear(): void {
    this.order = normalizeListenPlaylistOrder(PrefsStore.settings().listenPlaylistOrder);
  }

  private onOrderKeyChanged(): void {
    this.order = parseListenPlaylistOrderKey(this.orderKey);
  }

  private saveOrder(next: ListenPlaylistSectionId[]): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.listenPlaylistOrder = next;
    PrefsStore.saveSettings(cfg);
    this.order = next;
  }

  private moveSection(secId: ListenPlaylistSectionId, delta: number): void {
    const next: ListenPlaylistSectionId[] = moveListenPlaylistSection(this.order, secId, delta);
    this.saveOrder(next);
  }

  private applyPreset(localTop: boolean): void {
    Haptics.tick();
    const target: ListenPlaylistSectionId[] = localTop
      ? LOCAL_FIRST_LISTEN_PLAYLIST_ORDER.slice()
      : DEFAULT_LISTEN_PLAYLIST_ORDER.slice();
    this.saveOrder(target);
    Toast.ok(localTop ? '已将自建歌单置顶，B 站收藏夹排在下方' : '已恢复默认排序（B 站收藏夹在前）');
  }

  private resetDefault(): void {
    Haptics.tick();
    if (isDefaultListenPlaylistOrder(this.order)) {
      Toast.info('当前已是默认歌单板块顺序');
      return;
    }
    this.saveOrder(DEFAULT_LISTEN_PLAYLIST_ORDER.slice());
    Toast.ok('已恢复默认歌单板块顺序');
  }

  private rowSubtitle(secId: ListenPlaylistSectionId): string {
    if (!this.showCounts) {
      return listenPlaylistSectionDesc(secId);
    }
    if (secId === LISTEN_PLAYLIST_SECTION_LOCAL) {
      return this.localPlaylistCount > 0
        ? ('当前 ' + String(this.localPlaylistCount) + ' 个自建歌单')
        : '暂无自建歌单，新建后按此位置展示';
    }
    if (secId === LISTEN_PLAYLIST_SECTION_FAV) {
      if (!this.isLoggedIn) {
        return '登录后同步 B 站收藏夹，保持原有顺序';
      }
      return this.favFolderCount > 0
        ? ('当前 ' + String(this.favFolderCount) + ' 个收藏夹 · 保持 B 站原顺序')
        : '保持 B 站收藏夹原顺序整体展示';
    }
    return this.offlineCacheCount > 0
      ? ('当前 ' + String(this.offlineCacheCount) + ' 首离线音频')
      : '暂无离线音频，缓存后按此位置展示';
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('歌单板块排序')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('调整自建歌单与 B 站收藏夹的上下位置，收藏夹保持原顺序')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('恢复默认')
          .id(this.idPrefix + '_reset_btn')
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .opacity(isDefaultListenPlaylistOrder(this.order) ? 0.52 : 1.0)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.resetDefault();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 快捷预设行：自建歌单置顶 / 默认收藏夹在前
      Row({ space: 8 }) {
        Text('默认（收藏夹在前）')
          .id(this.idPrefix + '_preset_default')
          .fontSize(12.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(isDefaultListenPlaylistOrder(this.order) ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(isDefaultListenPlaylistOrder(this.order) ? this.pal.accentInk : this.pal.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 10, right: 10, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(isDefaultListenPlaylistOrder(this.order) ? this.pal.accent : this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.applyPreset(false);
          })

        Text('自建歌单置顶')
          .id(this.idPrefix + '_preset_local_top')
          .fontSize(12.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontWeight(isLocalPlaylistPinnedTop(this.order) ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(isLocalPlaylistPinnedTop(this.order) ? this.pal.accentInk : this.pal.fg)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .padding({ left: 10, right: 10, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(isLocalPlaylistPinnedTop(this.order) ? this.pal.accent : this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.applyPreset(true);
          })
      }
      .width('100%')

      Column() {
        ForEach(this.order, (secId: ListenPlaylistSectionId) => {
          if (this.order.indexOf(secId) > 0) {
            SettingsDivider()
          }
          ListenPlaylistOrderRow({
            icon: listenPlaylistSectionIcon(secId),
            title: listenPlaylistSectionTitle(secId),
            subtitle: this.rowSubtitle(secId),
            rank: this.order.indexOf(secId) + 1,
            canMoveUp: this.order.indexOf(secId) > 0,
            canMoveDown: this.order.indexOf(secId) >= 0 && this.order.indexOf(secId) < this.order.length - 1,
            upBtnId: this.idPrefix + '_up_' + secId,
            downBtnId: this.idPrefix + '_down_' + secId,
            entered: true,
            cardDelay: 0,
            onMoveUp: () => {
              this.moveSection(secId, -1);
            },
            onMoveDown: () => {
              this.moveSection(secId, 1);
            }
          })
            .id(this.idPrefix + '_row_' + secId)
        }, (secId: ListenPlaylistSectionId) => 'lpo_sheet_' + secId)
      }
      .width('100%')
      .borderRadius(Tokens.rLg)
      .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
      .border(Mat.cardBorder(this.hdsOn, this.pal))
      .clip(true)

      Text('完成')
        .id(this.idPrefix + '_done_btn')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.fg)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface3)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
    }
    .id(this.idPrefix + '_sheet_root')
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: 10,
      bottom: Math.max(20, this.bottomInset + 12)
    })
  }
}
