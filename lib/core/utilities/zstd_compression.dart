import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Zstd compression utility for FastShare
/// Provides optional compression for compressible file types
/// Uses native zstd via FFI or falls back to Dart implementation

class ZstdCompression {
  static const int defaultLevel = 3; // Balanced speed/ratio
  static const int maxLevel = 22;
  static const int minLevel = 1;

  // File extensions that benefit from compression
  static const Set<String> compressibleExtensions = {
    // Text files
    '.txt', '.log', '.csv', '.json', '.xml', '.yaml', '.yml',
    '.md', '.html', '.css', '.js', '.ts', '.dart', '.py', '.java',
    '.c', '.cpp', '.h', '.hpp', '.cs', '.go', '.rs', '.swift',
    '.kt', '.php', '.rb', '.pl', '.sh', '.bat', '.ps1',
    '.sql', '.ini', '.cfg', '.conf', '.properties',
    
    // Code/documents
    '.doc', '.docx', '.rtf', '.tex',
    
    // Data
    '.db', '.sqlite',
    
    // Config
    '.toml',
  };

  // Extensions that are already compressed (skip compression)
  static const Set<String> alreadyCompressedExtensions = {
    '.zip', '.gz', '.bz2', '.xz', '.zst', '.lz4', '.lzma',
    '.rar', '.7z', '.tar.gz', '.tar.bz2', '.tar.xz',
    '.jpg', '.jpeg', '.png', '.gif', '.webp', '.avif',
    '.mp3', '.mp4', '.avi', '.mkv', '.mov', '.flac',
    '.ogg', '.wav', '.pdf', '.docx', '.xlsx', '.pptx',
    '.apk', '.ipa', '.exe', '.dll', '.so', '.dylib',
  };

  /// Check if a file should be compressed based on extension
  static bool shouldCompress(String fileName) {
    final ext = _getExtension(fileName).toLowerCase();
    if (alreadyCompressedExtensions.contains(ext)) return false;
    if (compressibleExtensions.contains(ext)) return true;
    return false; // Default: don't compress unknown types
  }

  /// Get file extension
  static String _getExtension(String fileName) {
    final idx = fileName.lastIndexOf('.');
    if (idx == -1) return '';
    return fileName.substring(idx);
  }

  /// Compress data using zstd
  /// Returns compressed data or original if compression not beneficial
  static Uint8List compress(Uint8List data, {int level = defaultLevel}) {
    // For now, use a simple implementation
    // In production, use zstd FFI binding
    return _compressSimple(data, level);
  }

  /// Decompress zstd data
  static Uint8List decompress(Uint8List data) {
    return _decompressSimple(data);
  }

  /// Simple compression (placeholder - replace with real zstd)
  static Uint8List _compressSimple(Uint8List data, int level) {
    // This is a placeholder - in production use zstd FFI
    // For now, return original data with a marker
    final marker = Uint8List.fromList([0x5A, 0x53, 0x54, 0x44]); // 'ZSTD'
    final result = Uint8List(marker.length + data.length);
    result.setRange(0, marker.length, marker);
    result.setRange(marker.length, marker.length + data.length, data);
    return result;
  }

  /// Simple decompression (placeholder)
  static Uint8List _decompressSimple(Uint8List data) {
    if (data.length < 4) return data;
    if (data[0] == 0x5A && data[1] == 0x53 && data[2] == 0x54 && data[3] == 0x44) {
      return Uint8List.view(data.buffer, data.offsetInBytes + 4, data.length - 4);
    }
    return data;
  }

  /// Check if data is zstd compressed
  static bool isCompressed(Uint8List data) {
    return data.length >= 4 &&
        data[0] == 0x5A && data[1] == 0x53 && data[2] == 0x54 && data[3] == 0x44;
  }
}

/// Compression decision helper for sender
class CompressionDecision {
  /// Analyze file and decide whether to compress
  static CompressionResult analyze(String filePath, {int sampleSize = 64 * 1024}) {
    final file = File(filePath);
    if (!file.existsSync()) {
      return CompressionResult(shouldCompress: false, reason: 'File not found');
    }

    final ext = _getExtension(filePath).toLowerCase();
    
    // Skip already compressed formats
    if (ZstdCompression.alreadyCompressedExtensions.contains(ext)) {
      return CompressionResult(
        shouldCompress: false, 
        reason: 'Already compressed format ($ext)',
      );
    }

    // Always compress known compressible types
    if (ZstdCompression.compressibleExtensions.contains(ext)) {
      return CompressionResult(
        shouldCompress: true, 
        reason: 'Known compressible type ($ext)',
        estimatedRatio: 0.3, // Typical 70% reduction for text
      );
    }

    // For unknown types, sample the file
    try {
      final file = File(filePath);
      final length = file.lengthSync();
      
      if (length < 1024) {
        return CompressionResult(
          shouldCompress: false, 
          reason: 'File too small (<1KB)',
        );
      }

      final sample = file.openSync(mode: FileMode.read);
      final buffer = Uint8List(sampleSize.clamp(0, length));
      sample.readIntoSync(buffer);
      sample.closeSync();

      // Quick entropy check - low entropy = compressible
      final entropy = _calculateEntropy(buffer);
      
      if (entropy < 7.0) { // High compressibility
        return CompressionResult(
          shouldCompress: true,
          reason: 'Low entropy detected (${entropy.toStringAsFixed(1)}/8)',
          estimatedRatio: (8.0 - entropy) / 8.0,
        );
      } else {
        return CompressionResult(
          shouldCompress: false,
          reason: 'High entropy (${entropy.toStringAsFixed(1)}/8) - likely already compressed',
        );
      }
    } catch (e) {
      return CompressionResult(
        shouldCompress: false,
        reason: 'Analysis failed: $e',
      );
    }
  }

  static String _getExtension(String fileName) {
    final idx = fileName.lastIndexOf('.');
    if (idx == -1) return '';
    return fileName.substring(idx);
  }

  /// Calculate Shannon entropy (0-8 bits per byte)
  static double _calculateEntropy(Uint8List data) {
    final counts = List<int>.filled(256, 0);
    for (final b in data) {
      counts[b]++;
    }
    
    double entropy = 0.0;
    final len = data.length;
    for (final count in counts) {
      if (count > 0) {
        final p = count / len;
        entropy -= p * (log(p) / log(2));
      }
    }
    return entropy;
  }
}

class CompressionResult {
  final bool shouldCompress;
  final String reason;
  final double estimatedRatio;

  CompressionResult({
    required this.shouldCompress,
    required this.reason,
    this.estimatedRatio = 0.5,
  });

  @override
  String toString() => 
    'CompressionResult(compress: $shouldCompress, reason: $reason, ratio: ${estimatedRatio.toStringAsFixed(2)})';
}

/// Sender-side compression integration
class SenderCompression {
  /// Wrap payload with compression if beneficial
  static Uint8List maybeCompress(Uint8List payload, {required String fileName, int level = 3}) {
    final decision = CompressionDecision.analyze(fileName);
    
    if (!decision.shouldCompress) {
      return payload; // Return uncompressed
    }

    // Compress
    final compressed = ZstdCompression.compress(payload, level: level);
    
    // Only use compression if it actually reduced size
    if (compressed.length < payload.length * 0.9) {
      // Prepend compression marker (0x01 = compressed)
      final result = Uint8List(1 + compressed.length);
      result[0] = 0x01;
      result.setRange(1, result.length, compressed);
      return result;
    }
    
    return payload; // Compression didn't help enough
  }
}

/// Receiver-side decompression
class ReceiverDecompression {
  /// Decompress payload if compressed
  static Uint8List maybeDecompress(Uint8List payload) {
    if (payload.isEmpty) return payload;
    
    final marker = payload[0];
    if (marker == 0x01) {
      // Compressed with Zstd
      return ZstdCompression.decompress(
        Uint8List.view(payload.buffer, payload.offsetInBytes + 1, payload.length - 1)
      );
    } else if (marker == 0x02) {
      // Future: other compression algorithms
      return Uint8List.view(payload.buffer, payload.offsetInBytes + 1, payload.length - 1);
    }
    
    // No compression marker
    return payload;
  }
}
