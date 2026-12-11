import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/models/morpheme.dart';
import 'package:touitsu/ui/pitch/pitch_strip.dart';
import 'package:touitsu/ui/theme/tokens.dart';

const Morpheme _yousu = Morpheme(
  surface: '用事',
  lemma: '用事',
  pos1: '名詞',
  pos2: '普通名詞',
  cType: '*',
  cForm: '*',
  pron: 'ヨージ',
  kana: 'ヨウジ',
  pronBase: 'ヨージ',
  kanaBase: 'ヨウジ',
  nucleus: 0,
  accent: '0',
  punct: false,
  lForm: 'ヨウジ',
);

void main() {
  testWidgets('query pitch strip renders every mora, including ー', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: PitchWord(morpheme: _yousu, palette: TouitsuPalette.light),
          ),
        ),
      ),
    );
    expect(find.text('ヨ'), findsOneWidget);
    expect(find.text('ー'), findsOneWidget);
    expect(find.text('ジ'), findsOneWidget);
    expect(find.text('用事・平板型 [0]'), findsOneWidget);
  });
}
