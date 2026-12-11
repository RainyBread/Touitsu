/// Base class for dictionary-container failures. Callers isolate one broken
/// dictionary instead of failing the whole search.
class MdictException implements Exception {
  MdictException(this.message);
  final String message;

  @override
  String toString() => 'MdictException: $message';
}

/// A container uses a compression/encryption feature this build does not
/// implement (LZO, Salsa20, DRM/password, xxhash UUID keys).
class MdictUnsupportedException extends MdictException {
  MdictUnsupportedException(super.message);
}

/// The file is truncated/corrupt or fails an integrity check.
class MdictFormatException extends MdictException {
  MdictFormatException(super.message);
}
