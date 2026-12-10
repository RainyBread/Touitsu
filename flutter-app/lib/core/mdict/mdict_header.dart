import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'adler32.dart';
import 'mdict_encoding.dart';
import 'mdict_exceptions.dart';

final RegExp _attributeRe = RegExp(r'(\w+)="(.*?)"', dotAll: true);

class MdictHeaderInfo {
  MdictHeaderInfo({
    required this.attributes,
    required this.encoding,
    required this.version,
    required this.numberWidth,
    required this.encrypt,
    required this.headerSize,
    required this.keyBlockOffset,
    required this.isMdd,
  });

  final Map<String, String> attributes;
  final MdictEncoding encoding;
  final double version;
  final int numberWidth;
  final int encrypt;
  final int headerSize;
  final int keyBlockOffset;
  final bool isMdd;

  String get title => attributes['Title']?.trim() ?? '';
  String get description => attributes['Description']?.trim() ?? '';
  bool get hasEncryptedKeyInfo => (encrypt & 0x02) != 0;
  bool get hasEncryptedRecordBlock => (encrypt & 0x01) != 0;
}

/// Parse the UTF-16/UTF-8 header prefix and leave [raf] at the key section.
MdictHeaderInfo readMdictHeader(RandomAccessFile raf, {required bool isMdd}) {
  raf.setPositionSync(0);
  final sizeBytes = raf.readSync(4);
  if (sizeBytes.length < 4) {
    throw MdictFormatException('文件过短，无法读取 MDict 头');
  }
  final headerSize = _uint32be(sizeBytes, 0);
  if (headerSize <= 0 || headerSize > 16 * 1024 * 1024) {
    throw MdictFormatException('MDict 头长度异常：$headerSize');
  }
  final headerBytes = raf.readSync(headerSize);
  if (headerBytes.length < headerSize) {
    throw MdictFormatException('MDict 头被截断');
  }
  final checksumBytes = raf.readSync(4);
  if (checksumBytes.length < 4) {
    throw MdictFormatException('MDict 头校验和缺失');
  }
  final expected = _uint32le(checksumBytes, 0);
  final actual = adler32(headerBytes);
  if (expected != actual) {
    throw MdictFormatException(
      'MDict 头校验失败（期望 ${expected.toRadixString(16)}，实际 ${actual.toRadixString(16)}）',
    );
  }

  final String headerText;
  if (headerBytes.length >= 2 &&
      headerBytes[headerBytes.length - 1] == 0 &&
      headerBytes[headerBytes.length - 2] == 0) {
    headerText = _utf16Le(headerBytes.sublist(0, headerBytes.length - 2));
  } else if (headerBytes.isNotEmpty) {
    headerText = utf8.decode(
      headerBytes.sublist(0, headerBytes.length - 1),
      allowMalformed: true,
    );
  } else {
    headerText = '';
  }

  final attributes = <String, String>{};
  for (final match in _attributeRe.allMatches(headerText)) {
    attributes[match.group(1)!] = _unescapeEntities(match.group(2)!);
  }
  final version =
      double.tryParse((attributes['GeneratedByEngineVersion'] ?? '').trim()) ??
          1.0;
  final numberWidth = version >= 2.0 ? 8 : 4;
  final encryptRaw = attributes['Encrypted'] ?? 'No';
  final encrypt = switch (encryptRaw.trim().toLowerCase()) {
    'yes' => 1,
    'no' || '' => 0,
    _ => int.tryParse(encryptRaw.trim()) ?? 0,
  };
  final encoding = MdictEncoding.fromHeader(
    attributes['Encoding'] ?? 'UTF-8',
    isMdd: isMdd,
    version: version,
  );
  return MdictHeaderInfo(
    attributes: attributes,
    encoding: encoding,
    version: version,
    numberWidth: numberWidth,
    encrypt: encrypt,
    headerSize: headerSize,
    keyBlockOffset: 4 + headerSize + 4,
    isMdd: isMdd,
  );
}

String _unescapeEntities(String value) {
  // Match readmdict's order: lt/gt/quot first, amp last, so double-escaped
  // entities are not expanded twice.
  return value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&');
}

String _utf16Le(List<int> bytes) {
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

int _uint32be(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

int _uint32le(Uint8List bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);
