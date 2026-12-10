/// Adler-32 (zlib) checksum, matching `zlib.adler32` over unsigned bytes.
int adler32(List<int> bytes) {
  const mod = 65521;
  var a = 1;
  var b = 0;
  var remaining = bytes.length;
  var offset = 0;
  while (remaining > 0) {
    // 5552 is the largest n such that 255*n*(n+1)/2 + (n+1)*(mod-1) fits
    // in 32 bits; taking the modulo per chunk keeps this fast for big blocks.
    final chunk = remaining > 5552 ? 5552 : remaining;
    for (var i = 0; i < chunk; i++) {
      a += bytes[offset + i];
      b += a;
    }
    a %= mod;
    b %= mod;
    offset += chunk;
    remaining -= chunk;
  }
  return ((b << 16) | a) & 0xffffffff;
}
