import { hasBareWebLinkCandidate } from '../../common/CommentLinkHelper';
import { CommentJumpLink } from '../../common/Types';

/**
 * Pure rendering, virtualization, and media-layout rules for ArticleDetailPage (#729 x #723).
 *
 * Zero HarmonyOS SDK imports so every invariant is directly verifiable in Node unit tests.
 */

export interface ArticleBlock {
  kind: string; // 'text' | 'heading' | 'image'
  text: string;
  imageUrl: string;
  imgWidth: number;
  imgHeight: number;
  jumpLinks?: CommentJumpLink[];
}

export interface ArticleBlockRow {
  block: ArticleBlock;
  index: number;
  key: string;
  needsRichText: boolean;
  aspectRatio: number;
}

export interface ArticleImageDimensions {
  width: number;
  height: number;
}

export const ARTICLE_IMAGE_MIN_ASPECT_RATIO: number = 0.02;
export const ARTICLE_IMAGE_MAX_ASPECT_RATIO: number = 20;
export const ARTICLE_LIST_PRELOAD_TAIL_DEFAULT: number = 3;

const ARTICLE_RICH_URL_RE: RegExp =
  /(?:https?:\/\/|(?:bilibili|bili|balabala):\/\/|\/\/(?:[0-9A-Za-z-]+\.)+[A-Za-z]{2,24}|(?:[0-9A-Za-z-]+\.)*bilibili\.com\/|(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/)/i;
const ARTICLE_RICH_ID_RE: RegExp = /(?:BV1[0-9A-Za-z]{9}|av\d{4,12}|ep\d{3,10}|ss\d{3,10}|cv\d{3,10})/i;

/**
 * Determine whether an article prose paragraph requires RichEmoteText:
 * - Explicit structured rich-text jump links (including #723 `RICH_TEXT_NODE_TYPE_VIEW_PICTURE` "查看图片",
 *   `RICH_TEXT_NODE_TYPE_CV`, `@mention`, etc.);
 * - Inline `[emote]` tokens;
 * - Clickable Bilibili / http(s) / protocol-relative / qualified bare-domain links or bare BV/av/ep/ss/cv IDs.
 *
 * Plain paragraphs (~95%+ of column body text) return `false` so ArticleDetailPage can render
 * them as lightweight native `Text` nodes inside `@Reusable` ListItems instead of mounting a full
 * `RichEmoteText` subtree (7 `@StorageLink`s + `TextController` + `ForEach(Span)` + 3 RegExp passes).
 */
export function articleBlockNeedsRichText(text: string, jumpLinks?: CommentJumpLink[]): boolean {
  if (text === '') {
    return false;
  }
  if (jumpLinks !== undefined && jumpLinks.length > 0) {
    return true;
  }
  const openBracket: number = text.indexOf('[');
  if (openBracket >= 0 && text.indexOf(']', openBracket + 1) > openBracket + 1) {
    return true;
  }
  if (ARTICLE_RICH_URL_RE.test(text)) {
    return true;
  }
  if (ARTICLE_RICH_ID_RE.test(text)) {
    return true;
  }
  if (hasBareWebLinkCandidate(text)) {
    return true;
  }
  return false;
}

/**
 * Resolve a safe deterministic aspect ratio (`width / height`) for an article image block so ArkUI
 * reserves the exact layout height before async image decode completes, eliminating scroll-time
 * relayout jumps. Returns `0` when intrinsic dimensions are absent or out of sane bounds so the
 * caller falls back to natural intrinsic sizing without cropping.
 */
export function resolveArticleImageAspectRatio(width: number, height: number): number {
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
    return 0;
  }
  const ratio: number = width / height;
  if (!Number.isFinite(ratio) || ratio < ARTICLE_IMAGE_MIN_ASPECT_RATIO || ratio > ARTICLE_IMAGE_MAX_ASPECT_RATIO) {
    return 0;
  }
  return ratio;
}

function parsePositiveAttrNum(tag: string, re: RegExp): number {
  const m: RegExpMatchArray | null = tag.match(re);
  if (m === null || m.length < 2) {
    return 0;
  }
  const n: number = Number(m[1]);
  if (!Number.isFinite(n) || n <= 0) {
    return 0;
  }
  return Math.round(n);
}

/**
 * Extract optional `width` / `height` (or `data-width` / `data-height` / `data-size="WxH"`)
 * attributes from a classic CV article HTML `<img ...>` tag.
 */
export function extractHtmlImgDimensions(imgTag: string): ArticleImageDimensions {
  if (imgTag === '') {
    return { width: 0, height: 0 };
  }
  let w: number = parsePositiveAttrNum(imgTag, /\bdata-width\s*=\s*["']?(\d{1,5})(?:px)?["']?/i);
  let h: number = parsePositiveAttrNum(imgTag, /\bdata-height\s*=\s*["']?(\d{1,5})(?:px)?["']?/i);
  if (w <= 0) {
    w = parsePositiveAttrNum(imgTag, /(?:^|[\s<])width\s*=\s*["']?(\d{1,5})(?:px)?["']?/i);
  }
  if (h <= 0) {
    h = parsePositiveAttrNum(imgTag, /(?:^|[\s<])height\s*=\s*["']?(\d{1,5})(?:px)?["']?/i);
  }
  if (w > 0 && h > 0) {
    return { width: w, height: h };
  }
  const sizeMatch: RegExpMatchArray | null = imgTag.match(/\bdata-size\s*=\s*["']?(\d{1,5})\s*[xX\u00D7*]\s*(\d{1,5})["']?/);
  if (sizeMatch !== null && sizeMatch.length >= 3) {
    const sw: number = Number(sizeMatch[1]);
    const sh: number = Number(sizeMatch[2]);
    if (Number.isFinite(sw) && Number.isFinite(sh) && sw > 0 && sh > 0) {
      return { width: Math.round(sw), height: Math.round(sh) };
    }
  }
  return { width: 0, height: 0 };
}

/**
 * Build stable, pre-classified LazyForEach row models for ArticleDetailPage body blocks.
 */
export function buildArticleBlockRows(articleId: string, blocks: ArticleBlock[]): ArticleBlockRow[] {
  const safeId: string = articleId.trim();
  const rows: ArticleBlockRow[] = new Array<ArticleBlockRow>(blocks.length);
  for (let i = 0; i < blocks.length; i++) {
    const blk: ArticleBlock = blocks[i];
    const isImg: boolean = blk.kind === 'image' && blk.imageUrl !== '';
    const ratio: number = isImg ? resolveArticleImageAspectRatio(blk.imgWidth, blk.imgHeight) : 0;
    const rich: boolean = !isImg && blk.kind !== 'heading' && articleBlockNeedsRichText(blk.text, blk.jumpLinks);
    const variantTag: string = isImg
      ? (ratio > 0 ? 'imgr' : 'imga')
      : (blk.kind === 'heading' ? 'head' : (rich ? 'rich' : 'text'));
    rows[i] = {
      block: blk,
      index: i,
      key: 'ab_' + safeId + '_' + String(i) + '_' + variantTag,
      needsRichText: rich,
      aspectRatio: ratio
    };
  }
  return rows;
}

/**
 * Decide whether List.onScrollIndex should proactively fetch the next page of main comments.
 *
 * Flat List layout in ArticleDetailPage:
 * - [0]: Article header ListItem
 * - [1 .. blockCount]: LazyForEach(blockSource)
 * - [1 + blockCount]: Comment section header ListItem (when commentOid !== '')
 * - [2 + blockCount .. 1 + blockCount + commentCount]: LazyForEach(commentSource)
 * - [2 + blockCount + commentCount]: Pagination footer + bottom FAB spacer ListItem
 */
export function shouldTriggerArticleListPreload(
  endIndex: number,
  blockCount: number,
  commentCount: number,
  commentsLoading: boolean,
  commentLoadingMore: boolean,
  commentHasMore: boolean,
  commentClosed: boolean,
  preloadTailCount: number = ARTICLE_LIST_PRELOAD_TAIL_DEFAULT
): boolean {
  if (commentsLoading || commentLoadingMore || !commentHasMore || commentClosed) {
    return false;
  }
  const safeComments: number = Number.isFinite(commentCount) && commentCount > 0 ? Math.floor(commentCount) : 0;
  if (safeComments <= 0 || !Number.isFinite(endIndex)) {
    return false;
  }
  const safeBlocks: number = Number.isFinite(blockCount) && blockCount > 0 ? Math.floor(blockCount) : 0;
  const safeTail: number = Number.isFinite(preloadTailCount) && preloadTailCount >= 0
    ? Math.floor(preloadTailCount)
    : ARTICLE_LIST_PRELOAD_TAIL_DEFAULT;
  const lastCommentListIndex: number = 1 + safeBlocks + safeComments;
  const thresholdIndex: number = Math.max(1 + safeBlocks, lastCommentListIndex - safeTail);
  return endIndex >= thresholdIndex;
}
