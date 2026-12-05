import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  UpSpaceRouteParam,
  UploadedDynPic
} from '../../common/Types';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

interface ArticleBlock {
  kind: string; // 'text' | 'heading' | 'image'
  text: string;
  imageUrl: string;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

function decodeHtmlText(raw: string): string {
  return raw
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .trim();
}

/**
 * 原生 B 站专栏 / Opus 图文阅读页（对齐 PiliNara 专栏阅读器）：
 * - 同时支持 `cv` 传统专栏与新版 `opus` 富文本图文动态；
 * - 原生排版段落、小标题、高清插图（点击一镜到底查看大图）；
 * - 内置作者关注栏、点赞、全文评论区与带 B 站表情的评论发布。
 */
@Component
export struct ArticleDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: ArticleDetailRouteParam = { id: '' };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onGlobalSettingsRev') settingsRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;

  @State private title: string = '';
  @State private cover: string = '';
  @State private authorName: string = '';
  @State private authorMid: number = 0;
  @State private authorFace: string = '';
  @State private pubTimeText: string = '';
  @State private likeCount: number = 0;
  @State private liked: boolean = false;
  @State private blocks: ArticleBlock[] = [];
  @State private loading: boolean = true;
  @State private errorMsg: string = '';
  @State private commentOid: string = '';
  @State private commentType: number = 12; // 12=专栏 11=图文 17=动态
  @State private commentSortMode: number = 3; // 3=按热度 2=按时间
  @State private commentsLoading: boolean = false;
  @State private comments: CommentItem[] = [];
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private emoteOpen: boolean = false;
  @State private unfoldedAiCommentIds: string[] = [];
  private pageDisposed: boolean = false;
  private commentReqSeq: number = 0;
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private readonly aiScopeKey: string = 'article_cmt_' + String(Date.now());

  aboutToAppear(): void {
    this.title = this.param.title ?? '';
    this.cover = this.param.cover ?? '';
    this.authorName = this.param.authorName ?? '';
    this.authorMid = this.param.authorMid ?? 0;
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    void this.loadArticle();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    AiCommentGuard.invalidateScope(this.aiScopeKey);
  }

  private onGlobalSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    if (nextSig === this.lastAiConfigSig) {
      return;
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.unfoldedAiCommentIds = [];
    if (prevMode === 'hide' && this.commentOid !== '') {
      void this.loadArticleComments(this.commentSortMode);
      return;
    }
    if (this.comments.length > 0) {
      this.comments = HomeFilterEngine.reapplyCommentFilter(this.comments, this.authorMid, false);
      this.scheduleArticleAvatarScan(this.comments, true);
    }
  }

  private async loadArticleComments(mode?: number): Promise<void> {
    const targetOid: string = this.commentOid.trim();
    const targetType: number = this.commentType;
    const targetSort: number = mode !== undefined ? (mode === 2 ? 2 : 3) : this.commentSortMode;
    const reqSeq: number = ++this.commentReqSeq;
    this.unfoldedAiCommentIds = [];
    AiCommentGuard.invalidateScope(this.aiScopeKey);
    if (targetOid === '' || targetOid === '0') {
      this.comments = [];
      this.commentsLoading = false;
      return;
    }
    this.commentsLoading = true;
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(
        targetOid,
        targetType,
        1,
        targetSort,
        this.authorMid
      );
      if (this.pageDisposed || reqSeq !== this.commentReqSeq || this.commentOid.trim() !== targetOid) {
        return;
      }
      this.comments = list;
      this.commentsLoading = false;
      this.scheduleArticleAvatarScan(list, true);
    } catch (_e) {
      if (!this.pageDisposed && reqSeq === this.commentReqSeq) {
        this.commentsLoading = false;
      }
    }
  }

  private switchCommentSort(mode: number): void {
    const nextMode: number = mode === 2 ? 2 : 3;
    if (this.commentSortMode === nextMode) {
      return;
    }
    Haptics.tick();
    this.commentSortMode = nextMode;
    void this.loadArticleComments(nextMode);
  }

  private isAiUnfolded(rpid: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(rpid) >= 0;
  }

  private unfoldAiComment(rpid: string): void {
    if (this.unfoldedAiCommentIds.indexOf(rpid) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([rpid]);
    }
  }

  private isAiFolded(c: CommentItem): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(c.rpid));
  }

  private blockArticleAiCommentUser(c: CommentItem): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    AiCommentGuard.notifyBlockedMidsInScope(this.commentOid, this.commentType, [c.mid]);
    this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
    Toast.ok('已拉黑该用户并移除评论');
  }

  private batchBlockArticleAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
  }

  private scheduleArticleAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiScopeKey,
      list,
      this.authorMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.comments, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.comments = next;
        }
      },
      resetScope
    );
  }

  private async loadArticle(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    const cleanId: string = this.param.id.replace(/^cv/i, '').trim();
    if (cleanId === '') {
      this.errorMsg = '无效的专栏或图文 ID';
      this.loading = false;
      return;
    }

    let ok: boolean = false;
    if (this.param.isOpus === true || cleanId.length >= 12) {
      ok = await this.loadOpusDetail(cleanId);
    }
    if (!ok) {
      ok = await this.loadCvArticle(cleanId);
    }
    if (!ok && this.blocks.length === 0) {
      this.errorMsg = '未能解析专栏正文（可能需要登录或专栏已删除）';
    }
    this.loading = false;

    if (this.commentOid !== '') {
      await this.loadArticleComments(this.commentSortMode);
    }
  }

  private async loadOpusDetail(opusId: string): Promise<boolean> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/opus/detail',
      { 'id': opusId, 'timezone_offset': '-480', 'features': 'itemOpusStyle,opusBigCover' }
    );
    if (!res.ok || res.raw === null) {
      return false;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const item: Record<string, Object> | null = data !== null ? asObj(data['item']) : null;
    if (item === null) {
      return false;
    }
    const basic: Record<string, Object> | null = asObj(item['basic']);
    if (basic !== null) {
      this.commentOid = asStr(basic['comment_id_str']);
      this.commentType = asNum(basic['comment_type'], 11);
      if (this.title === '') {
        this.title = asStr(basic['title']);
      }
    }
    const modules = item['modules'];
    const parsed: ArticleBlock[] = [];
    if (Array.isArray(modules)) {
      for (let i = 0; i < modules.length; i++) {
        const mod: Record<string, Object> | null = asObj(modules[i] as Object);
        if (mod === null) {
          continue;
        }
        const mType: string = asStr(mod['module_type']);
        if (mType === 'MODULE_TYPE_TITLE') {
          const mt: Record<string, Object> | null = asObj(mod['module_title']);
          if (mt !== null && asStr(mt['text']) !== '') {
            this.title = asStr(mt['text']);
          }
        } else if (mType === 'MODULE_TYPE_AUTHOR') {
          const ma: Record<string, Object> | null = asObj(mod['module_author']);
          if (ma !== null) {
            this.authorName = asStr(ma['name']);
            this.authorMid = asNum(ma['mid']);
            this.authorFace = Format.imgUrl(asStr(ma['face']), 120);
            this.pubTimeText = asStr(ma['pub_time']);
          }
        } else if (mType === 'MODULE_TYPE_TOP') {
          const mtop: Record<string, Object> | null = asObj(mod['module_top']);
          const disp: Record<string, Object> | null = mtop !== null ? asObj(mtop['display']) : null;
          const album: Record<string, Object> | null = disp !== null ? asObj(disp['album']) : null;
          const pics = album !== null ? album['pics'] : undefined;
          if (Array.isArray(pics)) {
            for (let pi = 0; pi < pics.length; pi++) {
              const po: Record<string, Object> | null = asObj(pics[pi] as Object);
              const u: string = po !== null ? Format.imgUrl(asStr(po['url']), 960) : '';
              if (u !== '') {
                if (this.cover === '') {
                  this.cover = u;
                }
                parsed.push({ kind: 'image', text: '', imageUrl: u });
              }
            }
          }
        } else if (mType === 'MODULE_TYPE_CONTENT') {
          const mc: Record<string, Object> | null = asObj(mod['module_content']);
          const paras = mc !== null ? mc['paragraphs'] : undefined;
          if (Array.isArray(paras)) {
            for (let pi = 0; pi < paras.length; pi++) {
              const pObj: Record<string, Object> | null = asObj(paras[pi] as Object);
              if (pObj === null) {
                continue;
              }
              const paraType: number = asNum(pObj['para_type'], 1);
              if (paraType === 2) {
                const picObj: Record<string, Object> | null = asObj(pObj['pic']);
                const pics = picObj !== null ? picObj['pics'] : undefined;
                if (Array.isArray(pics)) {
                  for (let k = 0; k < pics.length; k++) {
                    const po: Record<string, Object> | null = asObj(pics[k] as Object);
                    const u: string = po !== null ? Format.imgUrl(asStr(po['url']), 960) : '';
                    if (u !== '') {
                      parsed.push({ kind: 'image', text: '', imageUrl: u });
                    }
                  }
                }
              } else {
                const txtObj: Record<string, Object> | null = asObj(pObj['text']);
                const nodes = txtObj !== null ? txtObj['nodes'] : undefined;
                let line: string = '';
                if (Array.isArray(nodes)) {
                  for (let k = 0; k < nodes.length; k++) {
                    const no: Record<string, Object> | null = asObj(nodes[k] as Object);
                    if (no === null) {
                      continue;
                    }
                    const word: Record<string, Object> | null = asObj(no['word']);
                    const rich: Record<string, Object> | null = asObj(no['rich']);
                    if (word !== null) {
                      line += asStr(word['words']);
                    } else if (rich !== null) {
                      line += asStr(rich['text']);
                    }
                  }
                }
                if (line.trim() !== '') {
                  parsed.push({ kind: paraType === 3 ? 'heading' : 'text', text: line.trim(), imageUrl: '' });
                }
              }
            }
          }
        } else if (mType === 'MODULE_TYPE_STAT') {
          const ms: Record<string, Object> | null = asObj(mod['module_stat']);
          const lk: Record<string, Object> | null = ms !== null ? asObj(ms['like']) : null;
          if (lk !== null) {
            this.likeCount = asNum(lk['count']);
            this.liked = lk['status'] === true;
          }
        }
      }
    }
    this.blocks = parsed;
    return parsed.length > 0 || this.title !== '';
  }

  private async loadCvArticle(cvId: string): Promise<boolean> {
    const infoRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/article/viewinfo',
      { 'id': cvId }
    );
    if (infoRes.ok && infoRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(infoRes.raw['data']);
      if (d !== null) {
        this.title = asStr(d['title']) !== '' ? asStr(d['title']) : this.title;
        this.authorName = asStr(d['author_name']);
        this.authorMid = asNum(d['mid']);
        const cov: string = Format.imgUrl(asStr(d['banner_url']), 960);
        if (cov !== '') {
          this.cover = cov;
        }
        const stats: Record<string, Object> | null = asObj(d['stats']);
        if (stats !== null) {
          this.likeCount = asNum(stats['like']);
        }
        this.commentOid = cvId;
        this.commentType = 12;
      }
    }

    // 拉取专栏 HTML 正文并轻量解析段落与图片
    const html: string = await BiliHttp.getText('https://www.bilibili.com/read/cv' + cvId);
    if (html !== '') {
      const parsed: ArticleBlock[] = [];
      const tokenRe: RegExp = /<(h[1-3]|p|figure)[^>]*>([\s\S]*?)<\/\1>|<img[^>]+(?:data-src|src)=["']([^"']+)["'][^>]*>/gi;
      let m: RegExpExecArray | null = tokenRe.exec(html);
      while (m !== null && parsed.length < 160) {
        if (m[3] !== undefined && m[3] !== '') {
          const imgUrl: string = Format.imgUrl(m[3], 960);
          if (imgUrl.indexOf('hdslb.com') >= 0 && imgUrl.indexOf('face') < 0) {
            parsed.push({ kind: 'image', text: '', imageUrl: imgUrl });
          }
        } else if (m[1] !== undefined) {
          const tag: string = m[1].toLowerCase();
          const inner: string = m[2] ?? '';
          const imgIn = inner.match(/(?:data-src|src)=["']([^"']+)["']/i);
          if (imgIn !== null && imgIn.length > 1) {
            const imgUrl: string = Format.imgUrl(imgIn[1], 960);
            if (imgUrl.indexOf('hdslb.com') >= 0) {
              parsed.push({ kind: 'image', text: '', imageUrl: imgUrl });
            }
          }
          const plain: string = decodeHtmlText(inner);
          if (plain.length >= 2) {
            parsed.push({
              kind: tag.startsWith('h') ? 'heading' : 'text',
              text: plain,
              imageUrl: ''
            });
          }
        }
        m = tokenRe.exec(html);
      }
      if (parsed.length > 0) {
        this.blocks = parsed;
        return true;
      }
    }
    return this.title !== '';
  }

  private async pickArticleCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private submitComment(): void {
    const txt: string = this.commentDraft.trim();
    if ((txt === '' && this.commentPics.length === 0) || this.commentOid === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(this.commentOid, this.commentType, txt, '', '', pics).then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        this.emoteOpen = false;
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图评论已发表' : '评论已发表');
        this.commentSortMode = 2;
        void this.loadArticleComments(2);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发表评论失败');
      }
    });
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '专栏',
      subtitle: '',
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Column() {
        if (this.loading) {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            LoadingProgress().width(32).height(32).color(Tokens.accent)
            Text('正在排版专栏正文...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.errorMsg !== '' && this.blocks.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.doc_plaintext'),
              title: this.errorMsg,
              actionLabel: '重新加载',
              onAction: () => { void this.loadArticle(); }
            })
          }
          .layoutWeight(1)
          .width('100%')
        } else {
          Scroll() {
            Column({ space: 14 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
              if (this.title !== '') {
                Text(this.title)
                  .fontSize(21)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                  .lineHeight(30)
                  .width('100%')
              }

              // 作者信息条
              if (this.authorName !== '') {
                Row({ space: 10 }) {
                  if (this.authorFace !== '') {
                    Image(this.authorFace)
                      .width(36)
                      .height(36)
                      .borderRadius(18)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                  }
                  Column({ space: 2 }) {
                    Text(PrefsStore.formatUpName(this.authorMid, this.authorName))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    if (this.pubTimeText !== '' || this.likeCount > 0) {
                      Text(this.pubTimeText + (this.likeCount > 0 ? (' · ' + Format.count(this.likeCount) + ' 赞') : ''))
                        .fontSize(11.5)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.authorMid > 0) {
                    Text('看主页')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        Haptics.tap();
                        const up: UpSpaceRouteParam = { mid: this.authorMid, name: this.authorName, face: this.authorFace };
                        this.stack.pushPathByName('up_space', up);
                      })
                  }
                }
                .width('100%')
                .padding(10)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
              }

              if (this.cover !== '' && this.blocks.length === 0) {
                Image(this.cover)
                  .id('hl_art_cover_' + this.param.id)
                  .width('100%')
                  .borderRadius(Tokens.rCard)
                  .objectFit(ImageFit.Cover)
                  .onClick(() => {
                    Haptics.tap();
                    HeroTransition.openBigImage(
                      this.getUIContext(),
                      this.cover,
                      'hl_art_cover_' + this.param.id,
                      Tokens.rCard
                    );
                  })
              }

              // 正文块渲染
              ForEach(this.blocks, (blk: ArticleBlock, idx: number) => {
                if (blk.kind === 'image' && blk.imageUrl !== '') {
                  Image(blk.imageUrl)
                    .id('hl_art_img_' + this.param.id + '_' + idx)
                    .width('100%')
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Contain)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      Haptics.tap();
                      HeroTransition.openBigImage(
                        this.getUIContext(),
                        blk.imageUrl,
                        'hl_art_img_' + this.param.id + '_' + idx,
                        Tokens.rMd
                      );
                    })
                } else if (blk.kind === 'heading') {
                  Text(blk.text)
                    .fontSize(17)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                    .lineHeight(25)
                    .width('100%')
                    .padding({ top: 6 })
                } else {
                  RichEmoteText({
                    content: blk.text,
                    fontSizeVal: 15,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 25
                  })
                }
              }, (_b: ArticleBlock, idx: number) => 'ab_' + idx)

              // 评论区
              if (this.commentOid !== '') {
                Column({ space: 10 }) {
                  Row({ space: 8 }) {
                    Row({ space: 6 }) {
                      Text(this.commentsLoading && this.comments.length === 0
                        ? '评论'
                        : ('评论 (' + this.comments.length + ')'))
                        .fontSize(Tokens.fsSub)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                      if (this.commentsLoading && this.comments.length > 0) {
                        LoadingProgress()
                          .width(14)
                          .height(14)
                          .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                      }
                    }
                    .alignItems(VerticalAlign.Center)
                    Blank()
                    Row({ space: 6 }) {
                      Text('按热度')
                        .fontSize(11.5)
                        .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.commentSortMode === 3
                          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                          : Tokens.dim2)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.commentSortMode === 3
                          ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                          : Tokens.surface2)
                        .onClick(() => { this.switchCommentSort(3); })
                      Text('按时间')
                        .fontSize(11.5)
                        .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.commentSortMode === 2
                          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                          : Tokens.dim2)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.commentSortMode === 2
                          ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                          : Tokens.surface2)
                        .onClick(() => { this.switchCommentSort(2); })
                    }
                    .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  .padding({ top: 8 })

                  DafeiyuCommentBanner({
                    oid: this.commentOid,
                    commentType: this.commentType,
                    inSheet: false,
                    onBatchBlock: (mids: number[]) => { this.batchBlockArticleAiMids(mids); },
                    onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                  })

                  if (this.commentsLoading && this.comments.length === 0) {
                    Column() {
                      LoadingProgress().width(28).height(28).color(Tokens.accent)
                    }
                    .width('100%')
                    .padding({ top: 32, bottom: 32 })
                    .alignItems(HorizontalAlign.Center)
                  } else if (this.comments.length === 0) {
                    EmptyStateView({
                      symbol: $r('sys.symbol.message'),
                      title: '暂无评论',
                      desc: '发一条友善的评论吧'
                    })
                  } else {
                  Column({ space: 10 }) {
                  ForEach(this.comments, (c: CommentItem) => {
                    if (this.isAiFolded(c)) {
                      AiCommentFoldBar({
                        reason: c.aiBotReason ?? '',
                        score: c.aiBotScore ?? 0,
                        isRuleHit: c.aiBotRuleHit === true,
                        canBlock: c.mid > 0,
                        onExpand: () => { this.unfoldAiComment(c.rpid); },
                        onBlock: () => { this.blockArticleAiCommentUser(c); }
                      })
                    } else {
                    Row({ space: 10 }) {
                      Image(c.avatar)
                        .width(32)
                        .height(32)
                        .borderRadius(16)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Column({ space: 4 }) {
                        Row({ space: 6 }) {
                          Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                            Text(PrefsStore.formatUpName(c.mid, c.uname))
                              .fontSize(Tokens.fsCaption)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Tokens.dim)
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .flexShrink(1)
                            if (c.isUpOwner || (this.authorMid > 0 && c.mid > 0 && c.mid === this.authorMid)) {
                              Text('UP')
                                .fontSize(9.5)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                .borderRadius(4)
                                .backgroundColor(Tokens.accent)
                                .margin({ left: 5 })
                                .flexShrink(0)
                            }
                            if (c.level > 0) {
                              Text('LV' + c.level)
                                .fontSize(9)
                                .fontWeight(FontWeight.Bold)
                                .fontColor('#FFFFFF')
                                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                .borderRadius(4)
                                .backgroundColor(Tokens.levelBg)
                                .margin({ left: 5 })
                                .flexShrink(0)
                            }
                            if (c.isTop) {
                              Text('置顶')
                                .fontSize(9.5)
                                .fontColor(Tokens.accent)
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .borderRadius(4)
                                .backgroundColor(Tokens.accentSoft)
                                .margin({ left: 5 })
                                .flexShrink(0)
                            }
                            if (c.upLiked === true) {
                              Text('UP赞过')
                                .fontSize(9.5)
                                .fontColor(Tokens.accent)
                                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                .borderRadius(4)
                                .backgroundColor(Tokens.accentSoft)
                                .margin({ left: 5 })
                                .flexShrink(0)
                            }
                          }
                          .layoutWeight(1)
                          Text(Format.relativeTime(c.ctime))
                            .fontSize(10.5)
                            .fontColor(Tokens.dim2)
                            .maxLines(1)
                            .flexShrink(0)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                        RichEmoteText({
                          content: c.content,
                          fontSizeVal: Tokens.fsBody,
                          fontColorVal: Tokens.fg,
                          lineHeightVal: 20
                        })
                        if (c.images !== undefined && c.images.length > 0) {
                          CommentImageStrip({
                            images: c.images,
                            thumbSize: 76,
                            keyPrefix: 'art_ci_' + c.rpid
                          })
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .padding(10)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .alignItems(VerticalAlign.Top)
                    }
                  }, (c: CommentItem) => c.rpid + '_' + ((c.isUpOwner || (this.authorMid > 0 && c.mid > 0 && c.mid === this.authorMid)) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.isAiFolded(c) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))
                  }
                  .width('100%')
                  .opacity(this.commentsLoading ? 0.45 : 1)
                  }
                }
                .width('100%')
              }

              Blank().height(this.bottomInset + 20)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 6 })
          }
          .layoutWeight(1)
          .width('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)

          if (this.commentOid !== '') {
            Column({ space: 8 }) {
              CommentPicStrip({
                pics: this.commentPics,
                uploading: this.commentUploading,
                onRemove: (idx: number) => {
                  const next: UploadedDynPic[] = this.commentPics.slice();
                  next.splice(idx, 1);
                  this.commentPics = next;
                },
                onAddMore: () => {
                  void this.pickArticleCommentPics();
                }
              })
              if (this.emoteOpen) {
                EmotePickerBar({
                  onPick: (tok: string) => {
                    this.commentDraft = this.commentDraft + tok;
                  }
                })
              }
              Row({ space: 8 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.face_smiling'))
                    .fontSize(18)
                    .fontColor([this.emoteOpen ? Tokens.accent : Tokens.dim])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(Tokens.surface2)
                .onClick(() => {
                  Haptics.tick();
                  this.emoteOpen = !this.emoteOpen;
                })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.picture_on_square'))
                    .fontSize(17)
                    .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
                .onClick(() => {
                  Haptics.tap();
                  void this.pickArticleCommentPics();
                })

                TextInput({ text: this.commentDraft, placeholder: '发表友善专栏评论...' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rPill)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.commentDraft = v; })
                  .onSubmit(() => { this.submitComment(); })

                Text('发送')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { this.submitComment(); })
              }
              .width('100%')
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 8, bottom: this.bottomInset + 10 })
            .backgroundColor(Tokens.bg)
            .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
          }
        }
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
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      return false;
    })
  }
}
