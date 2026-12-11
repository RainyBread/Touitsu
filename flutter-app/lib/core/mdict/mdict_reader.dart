import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'adler32.dart';
import 'mdict_block_codec.dart';
import 'mdict_exceptions.dart';
import 'mdict_header.dart';

class MdictKeySpan {
  const MdictKeySpan({
    required this.key,
    required this.index,
    required this.recordStart,
    required this.recordEnd,
  });

  final String key;
  final int index;
  final int recordStart;
  final int recordEnd;
}

class _RecordBlock {
  const _RecordBlock({
    required this.filePos,
    required this.compressedSize,
    required this.decompressedStart,
    required this.decompressedSize,
  });

  final int filePos;
  final int compressedSize;
  final int decompressedStart;
  final int decompressedSize;

  int get decompressedEnd => decompressedStart + decompressedSize;
}

/// Random-access MDX/MDD reader.
///
/// The runtime path opens with `readKeys: false`: only the header and record
/// block table are parsed, and records are fetched by the `rec_start/rec_end`
/// spans stored in the per-dictionary SQLite index. Index builders open with
/// `readKeys: true` to obtain the key list and spans.
class MdictReader {
  MdictReader(this.path) : isMdd = path.toLowerCase().endsWith('.mdd');

  final String path;
  final bool isMdd;

  RandomAccessFile? _raf;
  MdictHeaderInfo? _header;
  MdictBlockCodec? _codec;
  int _numberWidth = 8;
  int _recordBlockOffset = 0;
  final List<_RecordBlock> _recordBlocks = [];
  int _totalDecompressed = 0;
  final LinkedHashMap<int, Uint8List> _blockCache = LinkedHashMap();
  static const int _blockCacheSize = 24;

  List<MdictKeySpan>? _keys;
  List<MdictKeySpan>? _rawKeys;
  Map<String, List<MdictKeySpan>>? _keyMap;
  Map<String, List<MdictKeySpan>>? _resourceMap;

  bool get isOpen => _raf != null;
  MdictHeaderInfo get header {
    final header = _header;
    if (header == null) throw StateError('reader not open');
    return header;
  }

  int get length => _keys?.length ?? 0;
  List<MdictKeySpan> get keySpans {
    final keys = _keys;
    if (keys == null) throw StateError('opened without readKeys');
    return keys;
  }

  Future<void> open({bool readKeys = true, bool buildKeyMap = true}) async {
    if (_raf != null) return;
    final file = File(path);
    if (!await file.exists()) {
      throw MdictException('词典文件不存在：$path');
    }
    final raf = await file.open();
    _raf = raf;
    try {
      final header = readMdictHeader(raf, isMdd: isMdd);
      _header = header;
      _numberWidth = header.numberWidth;
      _codec = MdictBlockCodec(
        version: header.version,
        encrypt: header.encrypt,
      );
      if (header.version >= 3) {
        _readKeySectionV3(raf, readKeys: readKeys);
      } else {
        _readKeySectionV1V2(raf, readKeys: readKeys);
      }
      _buildRecordBlockTable(raf);
      if (readKeys) _finalizeKeys(buildKeyMap: buildKeyMap);
    } catch (_) {
      await raf.close();
      _raf = null;
      rethrow;
    }
  }

  Future<void> close() async {
    await _raf?.close();
    _raf = null;
    _keys = null;
    _keyMap = null;
    _resourceMap = null;
    _blockCache.clear();
  }

  MdictHeaderInfo info() => header;

  // ---------------------------------------------------------------- key section

  void _readKeySectionV1V2(RandomAccessFile raf, {required bool readKeys}) {
    final header = this.header;
    final codec = _codec!;
    final width = _numberWidth;
    final version = header.version;
    final countBytes = width * (version >= 2 ? 5 : 4);
    raf.setPositionSync(header.keyBlockOffset);
    final countBlock = raf.readSync(countBytes);
    if (countBlock.length < countBytes) {
      throw MdictFormatException('key 计数区被截断');
    }
    if ((header.encrypt & 0x01) != 0) {
      throw MdictUnsupportedException('不支持 Salsa20 加密的 key 计数区');
    }
    var offset = 0;
    final numKeyBlocks = readNumber(countBlock, offset, width);
    offset += width;
    final numEntries = readNumber(countBlock, offset, width);
    offset += width;
    if (version >= 2) offset += width; // key_block_info_decomp_size
    final keyBlockInfoSize = readNumber(countBlock, offset, width);
    offset += width;
    final keyBlockSize = readNumber(countBlock, offset, width);

    var keyInfoOffset = header.keyBlockOffset + countBytes;
    if (version >= 2) {
      final checksumBytes = raf.readSync(4);
      if (checksumBytes.length < 4) {
        throw MdictFormatException('key 计数区校验和缺失');
      }
      final expected = readUint32be(checksumBytes, 0);
      if (adler32(countBlock) != expected) {
        throw MdictFormatException('key 计数区校验失败');
      }
      keyInfoOffset += 4;
    }

    raf.setPositionSync(keyInfoOffset);
    final compressedInfo = raf.readSync(keyBlockInfoSize);
    if (compressedInfo.length < keyBlockInfoSize) {
      throw MdictFormatException('key block info 被截断');
    }
    final info = codec.decodeKeyBlockInfo(compressedInfo);
    final keyBlockInfos = _parseKeyBlockInfo(info, numKeyBlocks);
    final keyBlockStart = keyInfoOffset + keyBlockInfoSize;
    _recordBlockOffset = keyBlockStart + keyBlockSize;

    if (!readKeys) return;

    raf.setPositionSync(keyBlockStart);
    final keyBlockCompressed = raf.readSync(keyBlockSize);
    if (keyBlockCompressed.length < keyBlockSize) {
      throw MdictFormatException('key blocks 被截断');
    }
    final keys = <MdictKeySpan>[];
    var pos = 0;
    for (final (compressedSize, decompressedSize) in keyBlockInfos) {
      final block = Uint8List.sublistView(
        keyBlockCompressed,
        pos,
        pos + compressedSize,
      );
      pos += compressedSize;
      final decompressed = codec.decodeBlock(
        Uint8List.fromList(block),
        decompressedSize,
      );
      keys.addAll(_splitKeyBlock(decompressed));
    }
    if (keys.length != numEntries) {
      // Some malformed files disagree; keep the parsed keys but do not hide it.
      // The index will store what was actually parsed.
    }
    _rawKeys = keys;
  }

  void _readKeySectionV3(RandomAccessFile raf, {required bool readKeys}) {
    final header = this.header;
    final width = _numberWidth;
    var keyDataOffset = -1;
    raf.setPositionSync(header.keyBlockOffset);
    final fileLength = raf.lengthSync();
    while (raf.positionSync() + 4 <= fileLength) {
      final typeBytes = raf.readSync(4);
      if (typeBytes.length < 4) break;
      final type = readUint32be(typeBytes, 0);
      final sizeBytes = raf.readSync(width);
      if (sizeBytes.length < width) break;
      final size = readNumber(sizeBytes, 0, width);
      final blockOffset = raf.positionSync();
      switch (type) {
        case 0x01000000:
          _recordBlockOffset = blockOffset;
        case 0x03000000:
          keyDataOffset = blockOffset;
        case 0x02000000 || 0x04000000:
          break;
        default:
          throw MdictFormatException('未知 v3 块类型 0x${type.toRadixString(16)}');
      }
      raf.setPositionSync(blockOffset + size);
    }
    if (keyDataOffset < 0 || _recordBlockOffset == 0) {
      throw MdictFormatException('v3 缺少 key data 或 record data');
    }
    if (!readKeys) return;

    final codec = _codec!;
    raf.setPositionSync(keyDataOffset);
    final number = _readInt32(raf);
    _readNumberFromFile(raf, width); // total size (not needed)
    final keys = <MdictKeySpan>[];
    for (var i = 0; i < number; i++) {
      final decompressedSize = _readInt32(raf);
      final compressedSize = _readInt32(raf);
      final compressed = raf.readSync(compressedSize);
      if (compressed.length < compressedSize) {
        throw MdictFormatException('v3 key data 被截断');
      }
      final decompressed = codec.decodeBlock(compressed, decompressedSize);
      keys.addAll(_splitKeyBlock(decompressed));
    }
    _rawKeys = keys;
  }

  void _finalizeKeys({bool buildKeyMap = true}) {
    final raw = _rawKeys;
    if (raw == null) return;
    _keys = _withRecordEnds(raw);
    // The raw list is only needed to compute record ends; retaining both the
    // raw and finalized key lists doubled memory for no runtime benefit.
    _rawKeys = null;
    // Key-index builds only iterate `keySpans`. Building the per-key map on
    // top of that copies every key a third time.
    if (isMdd) {
      // MDD lookups use the resource map; the MDX key map is dead weight and
      // can be very large for audio dictionaries.
      _resourceMap = _buildResourceMap(_keys!);
    } else if (buildKeyMap) {
      _keyMap = _buildKeyMap(_keys!);
    }
  }

  List<(int, int)> _parseKeyBlockInfo(Uint8List data, int expectedBlocks) {
    final header = this.header;
    final width = _numberWidth;
    final version = header.version;
    final byteWidth = version >= 2 ? 2 : 1;
    final textTerm = version >= 2 ? 1 : 0;
    final info = <(int, int)>[];
    var i = 0;
    while (i < data.length) {
      if (i + width + byteWidth * 2 + width * 2 > data.length) break;
      i += width; // number of entries in this block
      final headSize = _readUint(data, i, byteWidth);
      i += byteWidth;
      i += header.encoding.isUtf16
          ? (headSize + textTerm) * 2
          : headSize + textTerm;
      if (i + byteWidth > data.length) break;
      final tailSize = _readUint(data, i, byteWidth);
      i += byteWidth;
      i += header.encoding.isUtf16
          ? (tailSize + textTerm) * 2
          : tailSize + textTerm;
      if (i + width * 2 > data.length) break;
      final compressedSize = readNumber(data, i, width);
      i += width;
      final decompressedSize = readNumber(data, i, width);
      i += width;
      info.add((compressedSize, decompressedSize));
    }
    if (info.length != expectedBlocks) {
      throw MdictFormatException(
        'key block 数量不符（期望 $expectedBlocks，实际 ${info.length}）',
      );
    }
    return info;
  }

  List<MdictKeySpan> _splitKeyBlock(Uint8List block) {
    final header = this.header;
    final width = _numberWidth;
    final utf16 = header.encoding.isUtf16;
    final textWidth = utf16 ? 2 : 1;
    final keys = <MdictKeySpan>[];
    var start = 0;
    while (start < block.length) {
      if (start + width > block.length) break;
      final recordStart = readNumber(block, start, width);
      var i = start + width;
      var keyEnd = -1;
      while (i + textWidth <= block.length) {
        if (utf16) {
          if (block[i] == 0 && block[i + 1] == 0) {
            keyEnd = i;
            break;
          }
        } else if (block[i] == 0) {
          keyEnd = i;
          break;
        }
        i += textWidth;
      }
      if (keyEnd < 0) keyEnd = block.length;
      final keyBytes = Uint8List.sublistView(block, start + width, keyEnd);
      final key = header.encoding.decode(keyBytes).trim();
      keys.add(
        MdictKeySpan(
          key: key,
          index: 0,
          recordStart: recordStart,
          recordEnd: 0,
        ),
      );
      start = keyEnd + textWidth;
    }
    return keys;
  }

  List<MdictKeySpan> _withRecordEnds(List<MdictKeySpan> raw) {
    final out = <MdictKeySpan>[];
    final duplicateCounts = <String, int>{};
    for (var i = 0; i < raw.length; i++) {
      final end = i + 1 < raw.length
          ? raw[i + 1].recordStart
          : _totalDecompressed;
      final duplicate = duplicateCounts[raw[i].key] ?? 0;
      duplicateCounts[raw[i].key] = duplicate + 1;
      out.add(
        MdictKeySpan(
          key: raw[i].key,
          index: duplicate,
          recordStart: raw[i].recordStart,
          recordEnd: end,
        ),
      );
    }
    return out;
  }

  Map<String, List<MdictKeySpan>> _buildKeyMap(List<MdictKeySpan> keys) {
    final map = <String, List<MdictKeySpan>>{};
    for (final span in keys) {
      (map[span.key] ??= <MdictKeySpan>[]).add(span);
    }
    return map;
  }

  Map<String, List<MdictKeySpan>> _buildResourceMap(List<MdictKeySpan> keys) {
    final map = <String, List<MdictKeySpan>>{};
    for (final span in keys) {
      final variants = <String>{
        span.key,
        span.key.replaceAll('/', '\\'),
        span.key.replaceAll('\\', '/'),
      };
      for (final variant in variants) {
        (map[variant] ??= <MdictKeySpan>[]).add(span);
        final lower = variant.toLowerCase();
        if (lower != variant) {
          (map[lower] ??= <MdictKeySpan>[]).add(span);
        }
      }
    }
    return map;
  }

  // ---------------------------------------------------------------- record section

  void _buildRecordBlockTable(RandomAccessFile raf) {
    final header = this.header;
    final width = _numberWidth;
    final version = header.version;
    raf.setPositionSync(_recordBlockOffset);
    final blocks = <_RecordBlock>[];
    if (version >= 3) {
      final numBlocks = _readInt32(raf);
      _readNumberFromFile(raf, width);
      final entries = <(int, int)>[];
      for (var i = 0; i < numBlocks; i++) {
        final decompressed = _readInt32(raf);
        final compressed = _readInt32(raf);
        entries.add((compressed, decompressed));
      }
      var pos = raf.positionSync();
      var cum = 0;
      for (final (compressed, decompressed) in entries) {
        blocks.add(
          _RecordBlock(
            filePos: pos,
            compressedSize: compressed,
            decompressedStart: cum,
            decompressedSize: decompressed,
          ),
        );
        pos += compressed;
        cum += decompressed;
      }
    } else {
      final numBlocks = _readNumberFromFile(raf, width);
      _readNumberFromFile(raf, width); // num entries
      final infoSize = _readNumberFromFile(raf, width);
      _readNumberFromFile(raf, width); // total block size
      final entries = <(int, int)>[];
      for (var i = 0; i < numBlocks; i++) {
        final compressed = _readNumberFromFile(raf, width);
        final decompressed = _readNumberFromFile(raf, width);
        entries.add((compressed, decompressed));
      }
      var pos = _recordBlockOffset + 4 * width + infoSize;
      var cum = 0;
      for (final (compressed, decompressed) in entries) {
        blocks.add(
          _RecordBlock(
            filePos: pos,
            compressedSize: compressed,
            decompressedStart: cum,
            decompressedSize: decompressed,
          ),
        );
        pos += compressed;
        cum += decompressed;
      }
    }
    _recordBlocks
      ..clear()
      ..addAll(blocks);
    _totalDecompressed = blocks.isEmpty
        ? 0
        : blocks.last.decompressedStart + blocks.last.decompressedSize;
  }

  Uint8List _readRecordBlock(int index) {
    final cached = _blockCache.remove(index);
    if (cached != null) {
      _blockCache[index] = cached;
      return cached;
    }
    final raf = _raf!;
    final block = _recordBlocks[index];
    raf.setPositionSync(block.filePos);
    final compressed = raf.readSync(block.compressedSize);
    if (compressed.length < block.compressedSize) {
      throw MdictFormatException('记录块被截断');
    }
    final decompressed = _codec!.decodeBlock(
      compressed,
      block.decompressedSize,
    );
    _blockCache[index] = decompressed;
    if (_blockCache.length > _blockCacheSize) {
      _blockCache.remove(_blockCache.keys.first);
    }
    return decompressed;
  }

  int _blockIndexFor(int decompressedStart) {
    var lo = 0;
    var hi = _recordBlocks.length - 1;
    var ans = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (_recordBlocks[mid].decompressedStart <= decompressedStart) {
        ans = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return ans;
  }

  /// Read one record payload by the offsets stored in the key index.
  Uint8List readRecord(int start, int end) {
    if (start < 0 || start >= _totalDecompressed) {
      throw RangeError('记录偏移越界：$start');
    }
    var safeEnd = end;
    if (safeEnd <= start || safeEnd > _totalDecompressed) {
      safeEnd = _totalDecompressed;
    }
    final index = _blockIndexFor(start);
    if (index < 0) throw RangeError('记录偏移越界：$start');
    final block = _recordBlocks[index];
    final data = _readRecordBlock(index);
    final from = start - block.decompressedStart;
    var to = safeEnd - block.decompressedStart;
    if (to > data.length) to = data.length;
    if (from < 0 || from >= data.length) {
      throw RangeError('记录偏移不在块内：$start');
    }
    return Uint8List.sublistView(data, from, to);
  }

  /// All payloads for an exact key (duplicate headwords preserved).
  List<Uint8List> getRaw(String key) {
    final spans = _keyMap?[key];
    if (spans == null || spans.isEmpty) return const [];
    return [
      for (final span in spans) readRecord(span.recordStart, span.recordEnd),
    ];
  }

  /// Decoded HTML/text payloads for an MDX key.
  List<String> getHtml(String key) {
    if (isMdd) throw MdictException('getHtml 不能用于 MDD');
    final encoding = header.encoding;
    return [
      for (final raw in getRaw(key))
        encoding.decode(raw).replaceAll('\x00', ''),
    ];
  }

  /// Resolve one resource from an MDD, tolerant of separators and ASCII case.
  Uint8List? getResource(String name) {
    if (!isMdd) throw MdictException('getResource 只能用于 MDD');
    final map = _resourceMap;
    if (map == null) return null;
    var normalized = name.replaceAll('/', '\\');
    normalized = normalized.replaceFirst(RegExp(r'^\\+'), '');
    final candidates = <String>[
      '\\$normalized',
      normalized,
      '\\$normalized'.toLowerCase(),
      normalized.toLowerCase(),
    ];
    for (final candidate in candidates) {
      final spans = map[candidate];
      if (spans != null && spans.isNotEmpty) {
        final span = spans.first;
        return readRecord(span.recordStart, span.recordEnd);
      }
    }
    return null;
  }

  String? title() => header.title;

  // ---------------------------------------------------------------- helpers

  int _readInt32(RandomAccessFile raf) {
    final bytes = raf.readSync(4);
    if (bytes.length < 4) throw MdictFormatException('读取 int32 失败');
    return readUint32be(bytes, 0);
  }

  int _readNumberFromFile(RandomAccessFile raf, int width) {
    final bytes = raf.readSync(width);
    if (bytes.length < width) throw MdictFormatException('读取数字失败');
    return readNumber(bytes, 0, width);
  }

  int _readUint(Uint8List data, int offset, int width) {
    if (width == 1) return data[offset];
    return (data[offset] << 8) | data[offset + 1];
  }
}
