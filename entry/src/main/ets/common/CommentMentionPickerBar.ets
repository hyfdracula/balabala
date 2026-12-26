import { BiliCommentApi } from '../core/api/BiliCommentApi';
import { BiliHttp } from '../core/net/BiliHttp';
import { CachedAvatarImage } from './CachedAvatarImage';
import {
  CommentMentionUser,
  extractUnresolvedAtNamesFromDraft,
  mergeAndFilterMentionCandidates,
  normalizeMentionUname,
  resolveCommentMentionColor,
  resolveCommentMentionSoftColor
} from './CommentMentionHelper';
import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

/**
 * 同步草稿内已选与本地/缓存精确命中的 @ 提及映射表，返回当前应蓝字高亮的用户名数组：
 * - 草稿清空时自动清空映射表；
 * - 用户手打完整 `@UP主名` 或缓存中已知的精确昵称时自动回填 `mid`，让输入框即时显蓝并确保发评携带 `at_name_to_mid`。
 */
export function syncDraftMentionNames(
  draft: string,
  selectedMap: Record<string, number>,
  localCandidates: CommentMentionUser[]
): string[] {
  if (draft.trim() === '' || draft.indexOf('@') < 0) {
    const oldKeys: string[] = Object.keys(selectedMap);
    for (let i = 0; i < oldKeys.length; i++) {
      selectedMap[oldKeys[i]] = 0;
    }
    return [];
  }
  const unresolved: string[] = extractUnresolvedAtNamesFromDraft(draft, selectedMap);
  for (let i = 0; i < unresolved.length; i++) {
    const name: string = unresolved[i];
    const low: string = name.toLowerCase();
    let matchedMid: number = 0;
    for (let j = 0; j < localCandidates.length; j++) {
      const cand: CommentMentionUser = localCandidates[j];
      if (cand.mid > 0 && (cand.uname === name || cand.uname.toLowerCase() === low)) {
        matchedMid = cand.mid;
        break;
      }
    }
    if (matchedMid <= 0) {
      matchedMid = BiliCommentApi.lookupCachedMentionMid(name);
    }
    if (matchedMid > 0) {
      selectedMap[name] = matchedMid;
    }
  }
  const activeNames: string[] = [];
  const allKeys: string[] = Object.keys(selectedMap);
  for (let i = 0; i < allKeys.length; i++) {
    const k: string = normalizeMentionUname(allKeys[i]);
    const mid: number = selectedMap[allKeys[i]];
    if (k !== '' && mid > 0 && draft.indexOf('@' + k) >= 0) {
      activeNames.push(k);
    }
  }
  return activeNames;
}

/**
 * 评论 / 回复输入区通用 `@ 提及用户` 联想选择面板：
 * - 兼容播放页主评论/楼中楼、Story 评论、动态评论、专栏评论与消息回复全端复用；
 * - 零延迟展示本帖 UP 主/评论作者，并异步拉取 B 站常用联系人/关注列表与全站用户实时检索；
 * - 适配浅色、深色、纯黑 OLED 与 Story 玻璃态，不抢占软键盘焦点，点击候选即刻插入蓝字 `@用户名 `。
 */
@Component
export struct CommentMentionPickerBar {
  @Prop @Watch('onQueryChange') query: string = '';
  @Prop @Watch('onLocalCandidatesChange') localCandidates: CommentMentionUser[] = [];
  @Prop idPrefix: string = 'cmt_mention';
  @Prop forceGlass: boolean = false;
  onPick: (user: CommentMentionUser) => void = () => {};
  onDismiss: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;

  @State private remoteUsers: CommentMentionUser[] = [];
  @State private loading: boolean = false;
  @State private displayUsers: CommentMentionUser[] = [];

  private searchTimer: number = -1;
  private reqSeq: number = 0;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.rebuildDisplayList();
    this.scheduleFetch(this.query, 0);
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.reqSeq += 1;
    this.clearSearchTimer();
  }

  private clearSearchTimer(): void {
    if (this.searchTimer >= 0) {
      clearTimeout(this.searchTimer);
      this.searchTimer = -1;
    }
  }

  private onQueryChange(): void {
    this.rebuildDisplayList();
    this.scheduleFetch(this.query, this.query.trim() === '' ? 0 : 220);
  }

  private onLocalCandidatesChange(): void {
    this.rebuildDisplayList();
  }

  private rebuildDisplayList(): void {
    this.displayUsers = mergeAndFilterMentionCandidates(this.localCandidates, this.remoteUsers, this.query, 20);
  }

  private scheduleFetch(rawQuery: string, delayMs: number): void {
    this.clearSearchTimer();
    const trimmed: string = rawQuery.trim();
    if (!BiliHttp.hasLoginCookie() && trimmed === '') {
      this.loading = false;
      this.remoteUsers = [];
      this.rebuildDisplayList();
      return;
    }
    const seq: number = ++this.reqSeq;
    const runFetch = (): void => {
      if (this.disposed || seq !== this.reqSeq) {
        return;
      }
      this.loading = true;
      void BiliCommentApi.searchMentionUsers(trimmed).then((users: CommentMentionUser[]) => {
        if (this.disposed || seq !== this.reqSeq) {
          return;
        }
        this.remoteUsers = users;
        this.loading = false;
        this.rebuildDisplayList();
      });
    };
    if (delayMs > 0) {
      this.searchTimer = setTimeout(() => {
        this.searchTimer = -1;
        runFetch();
      }, delayMs);
    } else {
      runFetch();
    }
  }

  private mentionAccent(): string {
    return resolveCommentMentionColor(this.themeDark, this.pal.accent);
  }

  private mentionAccentSoft(): string {
    return resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft);
  }

  private panelBg(): ResourceColor {
    if (this.forceGlass) {
      return this.themeDark ? '#26FFFFFF' : '#B8FFFFFF';
    }
    return this.pal.surface2;
  }

  private panelBorder(): BorderOptions {
    if (this.forceGlass) {
      return {
        width: 0.5,
        color: this.themeDark ? '#33FFFFFF' : '#CCFFFFFF'
      };
    }
    return {
      width: 0.5,
      color: this.pal.lineSoft
    };
  }

  private dimColor(): string {
    if (this.forceGlass) {
      return this.themeDark ? '#C8D0DC' : '#4E535B';
    }
    return this.pal.dim;
  }

  private dim2Color(): string {
    if (this.forceGlass) {
      return this.themeDark ? '#9BA4B4' : '#6B7280';
    }
    return this.pal.dim2;
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.at'))
          .fontSize(13)
          .fontColor([this.mentionAccent()])
        Text(this.query.trim() !== '' ? ('搜索用户：@' + this.query.trim()) : '选择要 @ 的用户（可继续输入昵称搜索）')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.dimColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (this.loading) {
          LoadingProgress()
            .width(14)
            .height(14)
            .color(this.mentionAccent())
        }
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.dim2Color()])
        }
        .id(this.idPrefix + '_close_btn')
        .width(24)
        .height(24)
        .borderRadius(12)
        .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#12000000')
        .onClick(() => {
          Haptics.tick();
          this.onDismiss();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.displayUsers.length === 0) {
        Row() {
          Text(this.loading
            ? '正在查找用户...'
            : (this.query.trim() !== '' ? '未找到匹配用户，可换个关键词试试' : '输入用户昵称即可搜索并 @ 提及'))
            .fontSize(12)
            .fontColor(this.dim2Color())
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .height(40)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      } else {
        Scroll() {
          Column({ space: 2 }) {
            ForEach(this.displayUsers, (u: CommentMentionUser) => {
              Row({ space: 8 }) {
                if (u.face !== '') {
                  CachedAvatarImage({
                    srcUrl: u.face,
                    avatarSize: 28,
                    officialVerify: u.officialVerify ?? -1
                  })
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.person_fill'))
                      .fontSize(14)
                      .fontColor([this.dim2Color()])
                  }
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(this.pal.surface3)
                }

                Column({ space: 1 }) {
                  Row({ space: 5 }) {
                    Text(u.uname)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    if (u.sourceTag !== undefined && u.sourceTag !== '') {
                      Text(u.sourceTag)
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.mentionAccent())
                        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor(this.mentionAccentSoft())
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (u.sign !== undefined && u.sign !== '') {
                    Text(u.sign)
                      .fontSize(10.5)
                      .fontColor(this.dim2Color())
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text('@TA')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.mentionAccent())
                  .flexShrink(0)
              }
              .id(this.idPrefix + '_item_' + u.mid)
              .accessibilityText('提及用户 ' + u.uname)
              .width('100%')
              .padding({ left: 6, right: 8, top: 6, bottom: 6 })
              .borderRadius(Tokens.rSm)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                Haptics.tick();
                BiliCommentApi.rememberMentionMid(u.uname, u.mid);
                this.onPick(u);
              })
            }, (u: CommentMentionUser) => String(u.mid) + '_' + u.uname + '_' + (u.sourceTag ?? '') + '_' + (this.themeDark ? 'd' : 'l') + '_' + String(this.accentRev))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 136 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .id(this.idPrefix + '_picker')
    .width('100%')
    .padding({ left: 10, right: 10, top: 8, bottom: 8 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.panelBg())
    .border(this.panelBorder())
  }
}
