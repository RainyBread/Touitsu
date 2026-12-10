import 'dart:convert';

import 'package:chinese_codec/chinese_codec.dart';

/// Text encoding used by an MDict body and its key list.
///
/// MDD keys are always UTF-16LE; MDX v2 may be UTF-8, GB18030/GBK or UTF-16;
/// MDX v3 is forced to UTF-8. GBK/GB2312 are promoted to GB18030 exactly like
/// the desktop reader.
class MdictEncoding {
  const MdictEncoding._(this.name, this._kind);

  final String name;
  final _EncodingKind _kind;

  bool get isUtf16 => _kind == _EncodingKind.utf16le;

  static MdictEncoding fromHeader(
    String raw, {
    required bool isMdd,
    required double version,
  }) {
    if (isMdd) return const MdictEncoding._('UTF-16', _EncodingKind.utf16le);
    if (version >= 3) return const MdictEncoding._('UTF-8', _EncodingKind.utf8);
    final name = (raw.trim().isEmpty ? 'UTF-8' : raw.trim()).toUpperCase();
    if (name == 'UTF-16' || name == 'UTF16' || name == 'UTF-16LE') {
      return const MdictEncoding._('UTF-16', _EncodingKind.utf16le);
    }
    if (name == 'GBK' || name == 'GB2312' || name == 'GB18030') {
      return const MdictEncoding._('GB18030', _EncodingKind.gb18030);
    }
    if (name == 'BIG5' || name == 'BIG5-HKSCS' || name == 'CP950') {
      return const MdictEncoding._('BIG5', _EncodingKind.big5);
    }
    return const MdictEncoding._('UTF-8', _EncodingKind.utf8);
  }

  String decode(List<int> bytes) {
    switch (_kind) {
      case _EncodingKind.utf8:
        return utf8.decode(bytes, allowMalformed: true);
      case _EncodingKind.utf16le:
        return _decodeUtf16Le(bytes);
      case _EncodingKind.gb18030:
        return const Gb18030Codec(allowInvalid: true).decode(bytes);
      case _EncodingKind.big5:
        return const Big5Codec(allowInvalid: true).decode(bytes);
    }
  }
}

enum _EncodingKind { utf8, utf16le, gb18030, big5 }

String _decodeUtf16Le(List<int> bytes) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    units.add(bytes[i] | (bytes[i + 1] << 8));
  }
  var text = String.fromCharCodes(units);
  if (text.isNotEmpty && text.codeUnitAt(0) == 0xfeff) {
    text = text.substring(1);
  }
  return text;
}
