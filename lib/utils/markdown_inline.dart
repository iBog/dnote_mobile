import 'package:flutter/material.dart';

/// Converts a single line of inline Markdown into rich [InlineSpan]s for a
/// one-line list preview.
///
/// Supports `**bold**`, `*italic*`, `` `code` ``, `~~strike~~` and
/// `[text](url)`. Leading block markers (`#`, `>`, `-`, `*`, `1.`) are
/// stripped so a note's first line previews cleanly. Text is capped at
/// [maxMarkdownPreviewChars] characters.
///
/// Styled spans carry only a style *delta* so they inherit the surrounding
/// `DefaultTextStyle` (e.g. the `ListTile` title style) instead of overriding
/// the font size and family.
const int maxMarkdownPreviewChars = 100;

List<InlineSpan> markdownInlineSpans(String text, {Color? linkColor}) {
  var line = text.trimLeft();
  if (line.length > maxMarkdownPreviewChars) {
    line = line.substring(0, maxMarkdownPreviewChars);
  }

  final heading = RegExp(r'^#{1,6}\s+').firstMatch(line);
  if (heading != null) {
    return [
      TextSpan(
        text: line.substring(heading.end),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ];
  }

  final block = RegExp(r'^>\s+|^[-+*]\s+|^\d+\.\s+').firstMatch(line);
  if (block != null) {
    line = line.substring(block.end);
  }

  return _parseInline(line, linkColor);
}

final _inlinePattern = RegExp(
  r'(\*\*[^*]+\*\*|__[^_]+__|\*[^*]+\*|_[^_]+_|~~[^~]+~~|`[^`]+`|\[[^\]]+\]\([^)]*\))',
);

List<InlineSpan> _parseInline(String text, Color? linkColor) {
  final spans = <InlineSpan>[];
  var cursor = 0;
  for (final match in _inlinePattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    spans.add(_spanFor(text.substring(match.start, match.end), linkColor));
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  return spans;
}

TextSpan _spanFor(String token, Color? linkColor) {
  if (token.startsWith('**') && token.endsWith('**') && token.length >= 4) {
    return TextSpan(
      text: token.substring(2, token.length - 2),
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
  }
  if (token.startsWith('__') && token.endsWith('__') && token.length >= 4) {
    return TextSpan(
      text: token.substring(2, token.length - 2),
      style: const TextStyle(fontWeight: FontWeight.bold),
    );
  }
  if (token.startsWith('~~') && token.endsWith('~~') && token.length >= 4) {
    return TextSpan(
      text: token.substring(2, token.length - 2),
      style: const TextStyle(decoration: TextDecoration.lineThrough),
    );
  }
  if (token.startsWith('`') && token.endsWith('`') && token.length >= 2) {
    return TextSpan(
      text: token.substring(1, token.length - 1),
      style: const TextStyle(fontFamily: 'monospace'),
    );
  }
  if (token.startsWith('*') && token.endsWith('*') && token.length >= 2) {
    return TextSpan(
      text: token.substring(1, token.length - 1),
      style: const TextStyle(fontStyle: FontStyle.italic),
    );
  }
  if (token.startsWith('_') && token.endsWith('_') && token.length >= 2) {
    return TextSpan(
      text: token.substring(1, token.length - 1),
      style: const TextStyle(fontStyle: FontStyle.italic),
    );
  }
  if (token.startsWith('[') && token.endsWith(')')) {
    final close = token.lastIndexOf('](');
    if (close != -1) {
      return TextSpan(
        text: token.substring(1, close),
        style: TextStyle(
          color: linkColor,
          decoration: TextDecoration.underline,
        ),
      );
    }
  }
  return TextSpan(text: token);
}
