import 'dart:typed_data';

class Crc32 {
  static final Uint32List _table = _generateTable();

  static Uint32List _generateTable() {
    final table = Uint32List(256);
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int k = 0; k < 8; k++) {
        if ((c & 1) != 0) {
          c = 0xEDB88320 ^ (c >>> 1);
        } else {
          c = c >>> 1;
        }
      }
      table[i] = c;
    }
    return table;
  }

  static int compute(List<int> bytes) {
    int crc = 0xFFFFFFFF;
    if (bytes is Uint8List) {
      final u8 = bytes;
      final len = u8.length;
      for (int i = 0; i < len; i++) {
        final index = (crc ^ u8[i]) & 0xFF;
        crc = _table[index] ^ (crc >>> 1);
      }
    } else {
      final len = bytes.length;
      for (int i = 0; i < len; i++) {
        final index = (crc ^ bytes[i]) & 0xFF;
        crc = _table[index] ^ (crc >>> 1);
      }
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
