# Third-party notices

This project vendors or depends on the following components:

## MeCab 0.996

`packages/mecab_native/` vendors the MeCab C++ sources and Dart bindings from
the `mecab` Dart package 0.1.0 (https://github.com/gaumoe/mecab.dart), which in
turn includes MeCab by Taku Kudo / Nippon Telegraph and Telephone Corporation.

MeCab is distributed under the BSD 3-Clause license (or LGPL/GPL at your
option); see `packages/mecab_native/LICENSE`.

## RIPEMD-128 (Dart)

`lib/core/mdict/ripemd128.dart` is vendored from `mdict_flutter` 0.1.1
(https://github.com/stevennight/mdict_flutter), BSD-3-Clause. The original
copyright notice is retained at the top of the file.

## Dart / Flutter packages

- `sqlite3` (bundled SQLite): SQLite is in the public domain.
- `unorm_dart` (Unicode normalization): MIT, port of walling/unorm.
- `webview_flutter`, `provider`, `path_provider`, `crypto`, `html`, `archive`,
  `chinese_codec`, `android_libcpp_shared`: see their package licenses.

## Dictionaries and UniDic

No dictionaries or UniDic data are bundled with this project. Users must
import their own dictionary files and compiled UniDic distribution and comply
with their respective licenses.
