import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/pitch/pitch_engine.dart';
import 'package:touitsu/ui/theme/tokens.dart';
import 'package:touitsu/ui/today/writing_reading.dart';

void main() {
  testWidgets('daily-card reading marks the nucleus and prints the number', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WritingReadingText(
            parts: [
              WritingPart('わいざつ', true, '1'),
              WritingPart('な', false, null),
            ],
            fallback: '',
          ),
        ),
      ),
    );
    expect(find.text('わいざつ[1]な'), findsOneWidget);
    final text = tester.widget<Text>(find.byType(Text));
    final span = text.textSpan! as TextSpan;
    final hit = span.children!
        .cast<TextSpan>()
        .where((child) => child.style?.color == TouitsuTokens.pitchHit)
        .map((child) => child.text)
        .join();
    expect(hit, 'わ');
  });

  testWidgets('falls back to plain kana while the tokenizer is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WritingReadingText(parts: [], fallback: 'きよめる'),
        ),
      ),
    );
    expect(find.text('きよめる'), findsOneWidget);
  });

  testWidgets('heiban keeps the written kana and [0] without a red mora', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: WritingReadingText(
            parts: [WritingPart('がっこう', true, '0')],
            fallback: '',
          ),
        ),
      ),
    );
    expect(find.text('がっこう[0]'), findsOneWidget);
    final text = tester.widget<Text>(find.byType(Text));
    final span = text.textSpan! as TextSpan;
    expect(
      span.children!.cast<TextSpan>().any(
        (child) => child.style?.color == TouitsuTokens.pitchHit,
      ),
      isFalse,
    );
  });
}
