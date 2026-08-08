import 'package:flutter/material.dart';

/// Lightweight inline Markdown → Flutter span converter for chat text that
/// may come back from the LLM with **bold**, *italic*, or (occasionally)
/// _italic_/__bold__ markers. Deliberately not a full Markdown package —
/// challenge and story messages are a line or two of chat/narration, not
/// documents — just enough that a raw `*`/`_` from the model never reaches
/// the screen. Any leftover unpaired marker (e.g. the model forgot to close
/// an asterisk) is stripped in the final pass rather than shown literally.
List<InlineSpan> parseInlineMarkdown(String text, TextStyle baseStyle) {
  final spans = <InlineSpan>[];
  final pattern = RegExp(r'\*\*([^\*]+)\*\*|\*([^\*]+)\*|__([^_]+)__|_([^_]+)_');
  int last = 0;

  for (final match in pattern.allMatches(text)) {
    if (match.start > last) {
      spans.add(TextSpan(text: text.substring(last, match.start), style: baseStyle));
    }
    final bold = match.group(1) ?? match.group(3);
    final italic = match.group(2) ?? match.group(4);
    if (bold != null) {
      spans.add(TextSpan(text: bold, style: baseStyle.copyWith(fontWeight: FontWeight.w800)));
    } else if (italic != null) {
      spans.add(TextSpan(text: italic, style: baseStyle.copyWith(fontStyle: FontStyle.italic)));
    }
    last = match.end;
  }
  if (last < text.length) {
    spans.add(TextSpan(text: text.substring(last), style: baseStyle));
  }
  if (spans.isEmpty) {
    spans.add(TextSpan(text: text, style: baseStyle));
  }

  // Strip any stray, unpaired formatting characters left in the plain
  // segments (matched bold/italic segments can't contain them by
  // construction) so nothing raw ever slips through.
  return spans.map((s) {
    if (s is TextSpan && s.text != null) {
      return TextSpan(text: s.text!.replaceAll(RegExp(r'[*_`]+'), ''), style: s.style);
    }
    return s;
  }).toList();
}

/// Drop-in replacement for `Text(...)` wherever the string might contain
/// LLM-generated Markdown that needs to render as real formatting instead
/// of literal `*`/`_` characters.
class MarkdownText extends StatelessWidget {
  final String text;
  final TextStyle style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  const MarkdownText(
    this.text, {
    super.key,
    required this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    return RichText(
      textAlign: textAlign ?? TextAlign.start,
      maxLines: maxLines,
      overflow: overflow ?? TextOverflow.clip,
      text: TextSpan(children: parseInlineMarkdown(text, style)),
    );
  }
}
