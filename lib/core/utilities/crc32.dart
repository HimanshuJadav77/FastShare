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
    for (int i = 0; i < bytes.length; i++) {
      final index = (crc ^ bytes[i]) & 0xFF;
      crc = _table[index] ^ (crc >>> 1);
    }
    return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}
