import { text } from '@kit.ArkGraphics2D';
import { UIContext } from '@kit.ArkUI';
import { RichTextSegment } from './CommentLinkHelper';

export interface RichTextOverflowMeasureInput {
  uiContext: UIContext;
  segments: RichTextSegment[];
  prefixText: string;
  prefixBold: boolean;
  prefixStrongBold: boolean;
  fontSizeVal: number;
  halfLeadingVal: boolean;
  widthVp: number;
  foldLines: number;
}

/**
 * 基于鸿蒙原生 `@kit.ArkGraphics2D` `text.ParagraphBuilder` 的富文本真实排版溢出测算：
 * - 仅在第一层 `LayoutManager.getLineCount() === foldLines` 精确边界态（或布局未就绪兜底）时调用，
 *   与 ArkUI `Text` 共享底层 Rosen/SkParagraph 排版引擎与系统全局字体集合；
 * - 严格按 `RichEmoteText` 实际渲染规则还原普通文本、`link_text` / `mention_text` / `time_text`（Medium 字重）、
 *   内联表情 `ImageSpan`（vp 占位 + 左右 1.5vp 边距）及链接图标 `SymbolSpan`（fp 占位）；
 * - 施加 +0.5px 亚像素容差抵消 `px -> vp -> px` 浮点往返误差，杜绝刚好贴边完结的第 N 行误判溢出。
 */
export function measureRichTextExceedsMaxLines(input: RichTextOverflowMeasureInput): boolean {
  const foldLines: number = Math.floor(input.foldLines);
  if (foldLines <= 0 || !Number.isFinite(input.widthVp) || input.widthVp <= 1) {
    return false;
  }
  if (input.prefixText === '' && input.segments.length === 0) {
    return false;
  }
  try {
    const widthPx: number = input.uiContext.vp2px(input.widthVp);
    const baseFontPx: number = input.uiContext.fp2px(input.fontSizeVal);
    if (!Number.isFinite(widthPx) || widthPx <= 1 || !Number.isFinite(baseFontPx) || baseFontPx <= 0) {
      return false;
    }

    const baseStyle: text.TextStyle = {
      fontSize: baseFontPx,
      fontWeight: text.FontWeight.W400,
      halfLeading: input.halfLeadingVal,
      ellipsis: '\u2026',
      ellipsisMode: text.EllipsisMode.END
    };
    const paraStyle: text.ParagraphStyle = {
      textStyle: baseStyle,
      align: text.TextAlign.START,
      maxLines: foldLines,
      wordBreak: text.WordBreak.BREAK_WORD,
      breakStrategy: text.BreakStrategy.GREEDY
    };

    const fc: text.FontCollection = text.FontCollection.getGlobalInstance();
    const builder: text.ParagraphBuilder = new text.ParagraphBuilder(paraStyle, fc);

    if (input.prefixText !== '') {
      const prefixWeight: text.FontWeight = input.prefixStrongBold
        ? text.FontWeight.W700
        : (input.prefixBold ? text.FontWeight.W500 : text.FontWeight.W400);
      builder.pushStyle({
        fontSize: baseFontPx,
        fontWeight: prefixWeight,
        halfLeading: input.halfLeadingVal
      });
      builder.addText(input.prefixText);
      builder.popStyle();
    }

    const mediumStyle: text.TextStyle = {
      fontSize: baseFontPx,
      fontWeight: text.FontWeight.W500,
      halfLeading: input.halfLeadingVal
    };
    const iconFp: number = Math.max(12, input.fontSizeVal - 0.5);
    const iconPx: number = input.uiContext.fp2px(iconFp);
    const wordSearchIconFp: number = Math.max(10.5, input.fontSizeVal - 2);
    const wordSearchIconPx: number = input.uiContext.fp2px(wordSearchIconFp);

    for (let i = 0; i < input.segments.length; i++) {
      const seg: RichTextSegment = input.segments[i];
      if (seg.segKind === 'emote' && seg.url !== '') {
        const emoteVp: number = seg.large ? (input.fontSizeVal + 14) : (input.fontSizeVal + 6);
        const emoteWpx: number = input.uiContext.vp2px(emoteVp + 3);
        const emoteHpx: number = input.uiContext.vp2px(emoteVp);
        builder.addPlaceholder({
          width: emoteWpx,
          height: emoteHpx,
          align: text.PlaceholderAlignment.CENTER_OF_ROW_BOX,
          baseline: text.TextBaseline.IDEOGRAPHIC,
          baselineOffset: 0
        });
      } else if (seg.segKind === 'link_icon') {
        const curIconPx: number = seg.linkKind === 'word_search' ? wordSearchIconPx : iconPx;
        builder.addPlaceholder({
          width: curIconPx,
          height: curIconPx,
          align: text.PlaceholderAlignment.CENTER_OF_ROW_BOX,
          baseline: text.TextBaseline.IDEOGRAPHIC,
          baselineOffset: 0
        });
      } else if (seg.segKind === 'link_text' || seg.segKind === 'mention_text' || seg.segKind === 'time_text') {
        if (seg.text !== '') {
          builder.pushStyle(mediumStyle);
          builder.addText(seg.text);
          builder.popStyle();
        }
      } else if (seg.text !== '') {
        builder.addText(seg.text);
      }
    }

    const para: text.Paragraph = builder.build();
    para.layoutSync(widthPx + 0.5);
    return para.didExceedMaxLines() || para.getLineCount() > foldLines;
  } catch (_e) {
    return false;
  }
}
