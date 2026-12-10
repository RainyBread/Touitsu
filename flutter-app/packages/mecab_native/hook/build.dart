// ignore_for_file: depend_on_referenced_packages

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    // Touitsu targets Android. The bundled MeCab tree uses the Windows
    // WPATH_FORCE path code on _WIN32 and does not compile with MSVC, so on
    // host builds we skip the native asset entirely. Host tests use golden
    // morpheme data instead of a live tagger; Android integration tests cover
    // the real native path.
    if (input.config.code.targetOS != OS.android) {
      return;
    }
    await CBuilder.library(
      name: 'mecab_native',
      assetName: 'src/mecab.dart',
      sources: [
        'native/mecab/mecab/src/char_property.cpp',
        'native/mecab/mecab/src/connector.cpp',
        'native/mecab/mecab/src/context_id.cpp',
        'native/mecab/mecab/src/dictionary.cpp',
        'native/mecab/mecab/src/iconv_utils.cpp',
        'native/mecab/mecab/src/libmecab.cpp',
        'native/mecab/mecab/src/nbest_generator.cpp',
        'native/mecab/mecab/src/param.cpp',
        'native/mecab/mecab/src/string_buffer.cpp',
        'native/mecab/mecab/src/tagger.cpp',
        'native/mecab/mecab/src/tokenizer.cpp',
        'native/mecab/mecab/src/utils.cpp',
        'native/mecab/mecab/src/viterbi.cpp',
        'native/mecab/mecab/src/writer.cpp',
        'native/mecab/mecab/src/feature_index.cpp',
        'native/mecab/mecab/src/dictionary_rewriter.cpp',
        'native/mecab/mecab/src/dictionary_compiler.cpp',
        'native/mecab/mecab/src/dictionary_generator.cpp',
        'native/mecab/mecab/src/learner.cpp',
        'native/mecab/mecab/src/learner_tagger.cpp',
        'native/mecab/mecab/src/lbfgs.cpp',
      ],
      includes: [
        'native', // config.h + dart_ffi.cpp
        'native/mecab/mecab/src',
      ],
      // MeCab's learner/LBFGS path uses exp(); Android's libc does not
      // export it, so the shared library must link libm explicitly.
      libraries: ['m'],
      defines: {'HAVE_CONFIG_H': null},
      flags: ['-std=c++11', '-w'],
      language: Language.cpp,
      // Avoid depending on libc++_shared.so: static C++ runtime keeps the
      // Flutter APK self-contained and removes a fragile NDK path lookup.
      cppLinkStdLib: 'c++_static',
    ).run(input: input, output: output);
  });
}
