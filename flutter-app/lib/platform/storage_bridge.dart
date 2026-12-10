import 'package:flutter/services.dart';

class StorageEntry {
  const StorageEntry({
    required this.name,
    required this.uri,
    required this.isDir,
    required this.size,
    required this.path,
  });

  final String name;
  final String uri;
  final bool isDir;
  final int size;
  final String path;
}

class CopiedFile {
  const CopiedFile(this.name, this.path);
  final String name;
  final String path;
}

class StorageBridge {
  const StorageBridge();

  static const MethodChannel _channel = MethodChannel(
    'com.touitsu.app/storage',
  );

  Future<bool> isAllFilesAccess() async {
    try {
      return await _channel.invokeMethod<bool>('isAllFilesAccess') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openAllFilesSettings() async {
    try {
      await _channel.invokeMethod<void>('openAllFilesSettings');
    } on MissingPluginException {
      // Host/test; nothing to open.
    } on PlatformException {
      // The user can still grant it from system settings.
    }
  }

  Future<void> requestLegacyStorage() async {
    try {
      await _channel.invokeMethod<void>('requestLegacyStorage');
    } on MissingPluginException {
      // Host/test.
    } on PlatformException {
      // Ignore; the caller re-checks access.
    }
  }

  Future<List<String>> storageRoots() async {
    try {
      final roots = await _channel.invokeListMethod<String>('storageRoots');
      return roots ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<String?> pickTree() async {
    try {
      return await _channel.invokeMethod<String>('pickTree');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<List<StorageEntry>> listTree(String uri) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'listTree',
        {'uri': uri},
      );
      if (raw == null) return const [];
      return [
        for (final item in raw)
          if (item['error'] == null)
            StorageEntry(
              name: '${item['name'] ?? ''}',
              uri: '${item['uri'] ?? ''}',
              isDir: item['isDir'] == true,
              size: (item['size'] as num?)?.toInt() ?? 0,
              path: '${item['path'] ?? ''}',
            ),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<List<CopiedFile>> copyDocuments(
    List<String> uris,
    String destDir,
  ) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'copyDocuments',
        {'uris': uris, 'dest': destDir},
      );
      return _copied(raw);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<List<CopiedFile>> copyTree(String uri, String destDir) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'copyTree',
        {'uri': uri, 'dest': destDir},
      );
      return _copied(raw);
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  Future<String?> saveFile(
    String name,
    String mime,
    Uint8List bytes,
  ) async {
    try {
      return await _channel.invokeMethod<String>('saveFile', {
        'name': name,
        'mime': mime,
        'bytes': bytes,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  List<CopiedFile> _copied(List<Map<Object?, Object?>>? raw) {
    if (raw == null) return const [];
    return [
      for (final item in raw)
        CopiedFile('${item['name'] ?? ''}', '${item['path'] ?? ''}'),
    ];
  }
}
