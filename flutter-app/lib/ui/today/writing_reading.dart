import 'package:flutter/material.dart';

import '../../core/pitch/pitch_engine.dart';
import '../theme/tokens.dart';

/// Build the `writingParts` line used by daily/explore cards: orthographic
/// kana with the accented mora in red and the accent number after each
/// content word. Mirrors the web `fillRecommendReading` DOM rendering.
List<InlineSpan> writingReadingSpans(
  List<WritingPart> parts, {
  Color hitColor = TouitsuTokens.pitchHit,
}) {
  final spans = <InlineSpan>[];
  for (final part in parts) {
    for (final mora in accentSegments(part.text, part.accent)) {
      spans.add(
        TextSpan(
          text: mora.text,
          style: mora.hit ? TextStyle(color: hitColor) : null,
        ),
      );
    }
    if (part.content && part.accent != null) {
      spans.add(TextSpan(text: '[${part.accent}]'));
    }
  }
  return spans;
}

/// Card reading line with a plain-kana fallback while MeCab is unavailable.
class WritingReadingText extends StatelessWidget {
  const WritingReadingText({
    super.key,
    required this.parts,
    required this.fallback,
    this.style,
    this.maxLines = 2,
    this.hitColor = TouitsuTokens.pitchHit,
  });

  final List<WritingPart> parts;
  final String fallback;
  final TextStyle? style;
  final int maxLines;
  final Color hitColor;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) {
      final text = fallback.trim();
      if (text.isEmpty) return const SizedBox.shrink();
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    return Text.rich(
      TextSpan(
        style: style,
        children: writingReadingSpans(parts, hitColor: hitColor),
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
