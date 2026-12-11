import '../models/morpheme.dart';

/// Tokenization surface used by readings, selection trimming and recommend.
/// Tests use a fake implementation; the app uses [MecabTokenizer].
abstract interface class Tokenizer {
  List<Morpheme> tokenize(String text);
  String? readingFor(String word);
  List<String> shortUnits(String text);
  List<String> lemmas(String word);
}
