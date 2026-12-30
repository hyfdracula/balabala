import { UIContext } from '@kit.ArkUI';
import { BiliDynamicApi } from '../core/api/BiliDynamicApi';
import { BiliHttp } from '../core/net/BiliHttp';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { AppCtx } from './AppCtx';
import { IncomingLinkPayload, mergeShortlinkModifiers, ParsedBiliLink } from './BiliLinkParser';
import { isPlainHttpWebUrl, LinkOpenPlan, planLinkOpen } from './CommentLinkHelper';
import {
  isValidDirectImageUrl,
  normalizeRichPictureUrl,
  parseViewPictureRidFromUrl
} from './DynamicRichPictureHelper';
import { Format } from './Format';
import { Haptics } from './Haptics';
import { HeroTransition } from './HeroTransition';
import { pushFreshPlayerRoute } from './NavRouteHelper';
import { Toast } from './Toast';
import {
  ArticleDetailRouteParam,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  PlayerRouteParam,
  SearchRouteParam,
  UpSpaceRouteParam,
  WebRouteParam
} from './Types';

export interface InAppLinkOpenOptions {
  stack: NavPathStack;
  rawUrl: string;
  titleHint?: string;
  linkKind?: string;
  searchKeyword?: string;
  picUrls?: string[];
  picRid?: string;
  uiContext?: UIContext | null;
  isPlayerOrStoryTop?: boolean;
  onBeforeNavigate?: (resolvedKind?: string) => void;
  onInPlaceVideo?: (link: ParsedBiliLink, titleHint: string) => boolean;
  onInPlaceBangumi?: (link: ParsedBiliLink, titleHint: string) => boolean;
  onDecorateUpSpace?: (up: UpSpaceRouteParam) => void;
}

/**
 * 评论区 / 站内链接统一跳转调度器：
 * - 支持视频（BV/av + 分P/空降时间）、番剧（ep/ss）、直播间、UP 空间、专栏（cv）、图文（opus）、动态（t.bilibili.com/dynamic）；
 * - 支持 b23.tv / b22.top / acg.tv / bili2233.cn 等官方短链自动追踪重定向后再路由，若落到普通网页则交由系统默认浏览器打开；
 * - 其余明文 http/https 链接（含 B 站非原生网页如 /toy/ 与第三方外链）统一用系统默认浏览器打开，不拉起内置浏览器；
 * - 在播放页/短视频页内跨模式跳转播放器时自动经由 Index 根路由接管，避免双播放器冲突。
 */
export class BiliLinkNavigator {
  private static navSeq: number = 0;

  private static async openInSystemBrowser(targetUrl: string): Promise<void> {
    const clean: string = targetUrl.trim();
    if (!isPlainHttpWebUrl(clean)) {
      Toast.info('暂不支持跳转该链接');
      return;
    }
    const opened: boolean = await AppCtx.openSystemUrl(clean);
    if (!opened) {
      Format.copyText(clean);
      Toast.info('未能拉起系统浏览器，已复制链接');
    }
  }

  private static openWordSearch(opts: InAppLinkOpenOptions, keyword: string): void {
    const cleanKw: string = keyword.trim();
    if (cleanKw === '') {
      Toast.info('未识别到有效搜索关键词');
      return;
    }
    Haptics.tap();
    if (opts.onBeforeNavigate !== undefined) {
      opts.onBeforeNavigate();
    }
    HeroTransition.clearPendingSearchSource();
    const searchParam: SearchRouteParam = { initialKeyword: cleanKw };
    opts.stack.pushPathByName('search', searchParam);
  }

  private static dispatchViaRootIncoming(link: ParsedBiliLink): void {
    const payload: IncomingLinkPayload = {
      seq: ++BiliLinkNavigator.navSeq,
      ts: Date.now(),
      link: link
    };
    AppStorage.setOrCreate('incomingLinkReq', JSON.stringify(payload));
  }

  static buildSeedDynamic(dynId: string, titleHint: string): DynamicFeedItem {
    return {
      id: dynId,
      type: '',
      authorMid: 0,
      authorName: '',
      authorFace: '',
      pubTime: '',
      pubAction: '',
      text: titleHint,
      images: [],
      videoBvid: '',
      videoAid: 0,
      videoTitle: '',
      videoCover: '',
      videoDurationText: '',
      videoPlayText: '',
      likeCount: 0,
      commentCount: 0,
      forwardCount: 0,
      isLiked: false,
      commentOid: '',
      commentType: 17,
      origAuthorName: '',
      origText: '',
      origVideoBvid: '',
      origVideoTitle: '',
      origVideoCover: ''
    };
  }

  static async open(opts: InAppLinkOpenOptions): Promise<void> {
    const cleanUrl: string = opts.rawUrl.trim();
    const hasViewPicTarget: boolean = opts.linkKind === 'view_picture' &&
      ((opts.picUrls !== undefined && opts.picUrls.length > 0) ||
        (opts.picRid !== undefined && opts.picRid.trim() !== ''));
    if (cleanUrl === '' && !hasViewPicTarget) {
      return;
    }
    const seq: number = ++BiliLinkNavigator.navSeq;
    const titleHint: string = (opts.titleHint ?? '').trim();

    const initialPlan: LinkOpenPlan = planLinkOpen(cleanUrl, opts.linkKind);
    if (initialPlan.mode === 'view_picture' || opts.linkKind === 'view_picture') {
      const directUrls: string[] = [];
      if (opts.picUrls !== undefined && opts.picUrls.length > 0) {
        for (let i = 0; i < opts.picUrls.length; i++) {
          const norm: string = normalizeRichPictureUrl(opts.picUrls[i]);
          if (norm !== '' && directUrls.indexOf(norm) < 0) {
            directUrls.push(norm);
          }
        }
      }
      if (directUrls.length === 0 && isValidDirectImageUrl(cleanUrl)) {
        const single: string = normalizeRichPictureUrl(cleanUrl);
        if (single !== '') {
          directUrls.push(single);
        }
      }
      if (directUrls.length > 0) {
        Haptics.tap();
        if (opts.onBeforeNavigate !== undefined) {
          opts.onBeforeNavigate('view_picture');
        }
        HeroTransition.openBigImageGallery(opts.uiContext ?? null, directUrls, 0, [], 8);
        return;
      }
      const rid: string = (opts.picRid !== undefined && opts.picRid.trim() !== '')
        ? opts.picRid.trim()
        : parseViewPictureRidFromUrl(cleanUrl);
      if (rid === '') {
        Toast.info('暂未获取到图片');
        return;
      }
      Haptics.tap();
      const cachedPics: string[] | null = BiliDynamicApi.getCachedDynamicRichPics(rid);
      let resolvedPics: string[] = cachedPics !== null ? cachedPics : [];
      if (resolvedPics.length === 0) {
        Toast.info('正在加载图片...');
        resolvedPics = await BiliDynamicApi.fetchDynamicRichPics(rid);
        if (seq !== BiliLinkNavigator.navSeq) {
          return;
        }
      }
      if (resolvedPics.length === 0) {
        Toast.info('暂未获取到图片');
        return;
      }
      if (opts.onBeforeNavigate !== undefined) {
        opts.onBeforeNavigate('view_picture');
      }
      HeroTransition.openBigImageGallery(opts.uiContext ?? null, resolvedPics, 0, [], 8);
      return;
    }
    if (initialPlan.mode === 'word_search') {
      const kw: string = (initialPlan.searchKeyword !== undefined && initialPlan.searchKeyword.trim() !== '')
        ? initialPlan.searchKeyword.trim()
        : ((opts.searchKeyword ?? '').trim() !== '' ? (opts.searchKeyword ?? '').trim() : titleHint);
      BiliLinkNavigator.openWordSearch(opts, kw);
      return;
    }
    if (initialPlan.mode === 'system_browser') {
      Haptics.tap();
      await BiliLinkNavigator.openInSystemBrowser(initialPlan.url);
      return;
    }
    let parsed: ParsedBiliLink | null = initialPlan.parsed;
    if (initialPlan.mode !== 'bili' || parsed === null) {
      Toast.info('暂不支持跳转该链接');
      return;
    }

    if (parsed.kind === 'shortlink' && parsed.shortUrl !== '') {
      Haptics.tap();
      Toast.info('正在解析链接...');
      const outerShort: ParsedBiliLink = parsed;
      const firstShort: string = parsed.shortUrl;
      let resolved: string = await BiliHttp.resolveRedirectUrl(firstShort);
      if (seq !== BiliLinkNavigator.navSeq) {
        return;
      }
      if (resolved === '') {
        Toast.err('短链解析失败，请稍后重试');
        return;
      }
      let resolvedPlan: LinkOpenPlan = planLinkOpen(resolved);
      if (resolvedPlan.mode === 'bili' && resolvedPlan.parsed !== null &&
        resolvedPlan.parsed.kind === 'shortlink' &&
        resolvedPlan.parsed.shortUrl !== '' && resolvedPlan.parsed.shortUrl !== firstShort) {
        const chainedResolved: string = await BiliHttp.resolveRedirectUrl(resolvedPlan.parsed.shortUrl);
        if (seq !== BiliLinkNavigator.navSeq) {
          return;
        }
        if (chainedResolved !== '') {
          resolved = chainedResolved;
          resolvedPlan = planLinkOpen(resolved);
        }
      }
      if (resolvedPlan.mode === 'word_search') {
        const kw: string = (resolvedPlan.searchKeyword !== undefined && resolvedPlan.searchKeyword.trim() !== '')
          ? resolvedPlan.searchKeyword.trim()
          : ((opts.searchKeyword ?? '').trim() !== '' ? (opts.searchKeyword ?? '').trim() : titleHint);
        BiliLinkNavigator.openWordSearch(opts, kw);
        return;
      }
      if (resolvedPlan.mode === 'system_browser') {
        await BiliLinkNavigator.openInSystemBrowser(resolvedPlan.url);
        return;
      }
      parsed = resolvedPlan.parsed;
      if (resolvedPlan.mode !== 'bili' || parsed === null || parsed.kind === 'shortlink') {
        if (isPlainHttpWebUrl(resolved)) {
          await BiliLinkNavigator.openInSystemBrowser(resolved);
          return;
        }
        Toast.info('暂不支持跳转该外部链接');
        return;
      }
      parsed = mergeShortlinkModifiers(parsed, outerShort);
    } else {
      Haptics.tap();
    }

    if (opts.onBeforeNavigate !== undefined) {
      opts.onBeforeNavigate(parsed.kind);
    }

    const fromPlayer: boolean = opts.isPlayerOrStoryTop === true;

    if (parsed.kind === 'video' && parsed.bvid !== '') {
      if (opts.onInPlaceVideo !== undefined && opts.onInPlaceVideo(parsed, titleHint)) {
        return;
      }
      if (fromPlayer) {
        BiliLinkNavigator.dispatchViaRootIncoming(parsed);
        return;
      }
      HeroTransition.clearPendingPlayerSource();
      const safeCid: number = Number.isFinite(parsed.cid) && parsed.cid > 0 ? Math.floor(parsed.cid) : 0;
      const safePage: number = Number.isFinite(parsed.pageIndex) && parsed.pageIndex > 1 ? Math.floor(parsed.pageIndex) : 0;
      const safeStart: number = Number.isFinite(parsed.startMs) && parsed.startMs > 0 ? Math.floor(parsed.startMs) : 0;
      if (safeCid > 0 || safePage <= 1) {
        PlayPreloadCache.warmVideo(parsed.bvid, safeCid);
      }
      const p: PlayerRouteParam = {
        bvid: parsed.bvid,
        aid: parsed.aid > 0 ? parsed.aid : 0,
        cid: safeCid,
        title: titleHint !== '' ? titleHint : parsed.bvid,
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        startMs: safeStart > 0 ? safeStart : undefined,
        pageIndex: safePage > 1 ? safePage : undefined
      };
      pushFreshPlayerRoute(opts.stack, p);
      return;
    }

    if (parsed.kind === 'bangumi' && (parsed.epId > 0 || parsed.seasonId > 0)) {
      if (opts.onInPlaceBangumi !== undefined && opts.onInPlaceBangumi(parsed, titleHint)) {
        return;
      }
      if (fromPlayer) {
        BiliLinkNavigator.dispatchViaRootIncoming(parsed);
        return;
      }
      HeroTransition.clearPendingPlayerSource();
      const safeSid: number = parsed.seasonId > 0 ? Math.floor(parsed.seasonId) : 0;
      const safeEp: number = parsed.epId > 0 ? Math.floor(parsed.epId) : 0;
      const safeStart: number = Number.isFinite(parsed.startMs) && parsed.startMs > 0 ? Math.floor(parsed.startMs) : 0;
      PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
      const p: PlayerRouteParam = {
        bvid: '',
        aid: 0,
        cid: 0,
        title: titleHint !== '' ? titleHint : (safeEp > 0 ? ('番剧 ep' + safeEp) : ('番剧 ss' + safeSid)),
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        startMs: safeStart > 0 ? safeStart : undefined,
        isBangumi: true,
        seasonId: safeSid > 0 ? safeSid : undefined,
        epId: safeEp > 0 ? safeEp : undefined
      };
      pushFreshPlayerRoute(opts.stack, p);
      return;
    }

    if (parsed.kind === 'live' && parsed.roomId > 0) {
      if (fromPlayer) {
        BiliLinkNavigator.dispatchViaRootIncoming(parsed);
        return;
      }
      HeroTransition.clearPendingPlayerSource();
      const rid: number = Math.floor(parsed.roomId);
      const p: PlayerRouteParam = {
        bvid: '',
        aid: rid,
        cid: rid,
        title: titleHint !== '' ? titleHint : ('直播间 ' + rid),
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        isLive: true,
        roomId: rid
      };
      pushFreshPlayerRoute(opts.stack, p);
      return;
    }

    if (parsed.kind === 'space' && parsed.mid > 0) {
      const cleanName: string = titleHint.startsWith('@') ? titleHint.substring(1).trim() : titleHint;
      const upParam: UpSpaceRouteParam = {
        mid: Math.floor(parsed.mid),
        name: cleanName !== '' ? cleanName : ('UID ' + Math.floor(parsed.mid)),
        face: ''
      };
      if (opts.onDecorateUpSpace !== undefined) {
        opts.onDecorateUpSpace(upParam);
      }
      opts.stack.pushPathByName('up_space', upParam);
      return;
    }

    if ((parsed.kind === 'article' || parsed.kind === 'opus') && parsed.articleId !== '') {
      const artParam: ArticleDetailRouteParam = {
        id: parsed.articleId,
        isOpus: parsed.kind === 'opus',
        title: titleHint !== '' ? titleHint : undefined
      };
      opts.stack.pushPathByName('article_detail', artParam);
      return;
    }

    const dynId: string = (parsed.dynamicId ?? '').trim();
    if (parsed.kind === 'dynamic' && dynId !== '') {
      const dp: DynamicDetailRouteParam = {
        item: BiliLinkNavigator.buildSeedDynamic(dynId, titleHint)
      };
      opts.stack.pushPathByName('dynamic_detail', dp);
      return;
    }

    if (parsed.kind === 'lottery' || parsed.kind === 'upower_qa' || parsed.kind === 'upower' ||
      parsed.kind === 'music_detail') {
      const targetUrl: string = (parsed.webUrl !== undefined && parsed.webUrl !== '') ? parsed.webUrl : cleanUrl;
      const defaultTitle: string = parsed.kind === 'lottery'
        ? '互动抽奖'
        : (parsed.kind === 'music_detail'
          ? '音乐详情'
          : (parsed.kind === 'upower_qa'
            ? ((parsed.qaId !== undefined && parsed.qaId !== '') ? '充电专属问答详情' : '充电专属问答')
            : '充电专属'));
      const resolvedTitle: string = (titleHint !== '' && titleHint !== '网页链接' && !/^https?:\/\//i.test(titleHint))
        ? titleHint
        : defaultTitle;
      const webParam: WebRouteParam = {
        url: targetUrl,
        title: resolvedTitle,
        upMid: parsed.mid > 0 ? Math.floor(parsed.mid) : undefined,
        qaId: (parsed.qaId !== undefined && parsed.qaId !== '') ? parsed.qaId : undefined
      };
      opts.stack.pushPathByName('web_view', webParam);
      return;
    }

    Toast.info('暂不支持跳转该链接');
  }
}
