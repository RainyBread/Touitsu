import 'dart:io';
import 'dart:typed_data';

import 'adler32.dart';
import 'mdict_exceptions.dart';
import 'ripemd128.dart';

int readUint32be(Uint8List bytes, int offset) =>
    (bytes[offset] << 24) |
    (bytes[offset + 1] << 16) |
    (bytes[offset + 2] << 8) |
    bytes[offset + 3];

int readUint32le(Uint8List bytes, int offset) =>
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24);

int readNumber(Uint8List bytes, int offset, int width) {
  if (width == 4) return readUint32be(bytes, offset);
  // Files are far below 2^53; avoid BigInt on the hot path.
  final hi = readUint32be(bytes, offset);
  final lo = readUint32be(bytes, offset + 4);
  return hi * 0x100000000 + lo;
}

/// MDict's fast XOR/nibble-swap decryption (encryption method 1).
Uint8List fastDecrypt(Uint8List data, Uint8List key) {
  final out = Uint8List(data.length);
  var previous = 0x36;
  for (var i = 0; i < data.length; i++) {
    final t = (((data[i] >> 4) | (data[i] << 4)) & 0xff) ^
        previous ^
        (i & 0xff) ^
        key[i % key.length];
    previous = data[i];
    out[i] = t & 0xff;
  }
  return out;
}

Uint8List _decompress(Uint8List data, int method) {
  switch (method) {
    case 0:
      return data;
    case 1:
      throw MdictUnsupportedException(
        '不支持 LZO 压缩的 MDX/MDD；可用官方工具重新导出为 zlib',
      );
    case 2:
      try {
        return Uint8List.fromList(ZLibCodec().decode(data));
      } on FormatException catch (error) {
        throw MdictFormatException('zlib 解压失败：$error');
      }
    default:
      throw MdictUnsupportedException('未知块压缩方式：$method');
  }
}

/// Decodes MDict key/record blocks (compression 0/2, encryption 0/1).
class MdictBlockCodec {
  MdictBlockCodec({
    required this.version,
    required this.encrypt,
    Uint8List? encryptedKey,
  }) : _encryptedKey = encryptedKey;

  final double version;
  final int encrypt;
  final Uint8List? _encryptedKey;

  Uint8List decodeBlock(Uint8List block, int decompressedSize) {
    if (block.length < 8) {
      throw MdictFormatException('块长度小于 8 字节');
    }
    final info = readUint32le(block, 0);
    final compression = info & 0xf;
    final encryption = (info >> 4) & 0xf;
    final encryptionSize = (info >> 8) & 0xff;
    final expectedAdler = readUint32be(block, 4);
    final payload = Uint8List.sublistView(block, 8);

    Uint8List decrypted;
    if (encryption == 0) {
      decrypted = payload;
    } else if (encryption == 1) {
      final key = _encryptedKey ??
          ripemd128(Uint8List.fromList(block.sublist(4, 8)));
      final size = encryptionSize.clamp(0, payload.length);
      final head = fastDecrypt(
        Uint8List.fromList(payload.sublist(0, size)),
        key,
      );
      decrypted = Uint8List(payload.length)
        ..setRange(0, size, head)
        ..setRange(size, payload.length, payload, size);
    } else if (encryption == 2) {
      throw MdictUnsupportedException('不支持 Salsa20 加密块（encryption=2）');
    } else {
      throw MdictUnsupportedException('未知块加密方式：$encryption');
    }

    if (version >= 3) {
      final actual = adler32(decrypted);
      if (actual != expectedAdler) {
        throw MdictFormatException('记录块校验失败（v3）');
      }
    }

    final decompressed = _decompress(decrypted, compression);
    if (version < 3) {
      final actual = adler32(decompressed);
      if (actual != expectedAdler) {
        throw MdictFormatException('记录块校验失败');
      }
    }
    if (decompressedSize > 0 && decompressed.length != decompressedSize) {
      throw MdictFormatException(
        '块解压长度不符（期望 $decompressedSize，实际 ${decompressed.length}）',
      );
    }
    return decompressed;
  }

  /// v2 key-block-info: magic + optional fast-XOR + zlib + adler32.
  Uint8List decodeKeyBlockInfo(Uint8List compressed) {
    if (version < 2) return compressed;
    if (compressed.length < 8) {
      throw MdictFormatException('key block info 过短');
    }
    if (compressed[0] != 0x02 ||
        compressed[1] != 0 ||
        compressed[2] != 0 ||
        compressed[3] != 0) {
      throw MdictFormatException('key block info magic 不是 02 00 00 00');
    }
    var data = compressed;
    if ((encrypt & 0x02) != 0) {
      // ripemd128(adler32_be_bytes + <L 0x3695>)
      final suffix = Uint8List.fromList([0x95, 0x36, 0x00, 0x00]);
      final key = ripemd128(
        Uint8List.fromList([...compressed.sublist(4, 8), ...suffix]),
      );
      final decrypted = fastDecrypt(
        Uint8List.fromList(compressed.sublist(8)),
        key,
      );
      data = Uint8List(compressed.length)
        ..setRange(0, 8, compressed)
        ..setRange(8, compressed.length, decrypted);
    }
    final Uint8List decompressed;
    try {
      decompressed = Uint8List.fromList(ZLibCodec().decode(data.sublist(8)));
    } on FormatException catch (error) {
      throw MdictFormatException('key block info 解压失败：$error');
    }
    final expected = readUint32be(data, 4);
    if (adler32(decompressed) != expected) {
      throw MdictFormatException('key block info 校验失败');
    }
    return decompressed;
  }
}
