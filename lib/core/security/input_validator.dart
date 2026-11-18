import 'dart:convert';
import 'dart:io';

/// Security-focused input validation for network messages
class InputValidator {
  static const int _maxMessageSize = 64 * 1024; // 64KB max message
  static const int _maxFieldLength = 1024; // 1KB max per field
  static const int _maxFileNameLength = 255;
  static const int _maxFileSize = 100 * 1024 * 1024 * 1024; // 100GB max file size
  static const int _maxBatchTotal = 1000;

  /// Validate and sanitize a control message from network
  static Map<String, dynamic>? validateControlMessage(String rawMessage) {
    if (rawMessage.length > _maxMessageSize) {
      return null; // Reject oversized messages
    }

    try {
      final json = jsonDecode(rawMessage) as Map<String, dynamic>;
      
      // Validate required 'type' field
      final type = json['type'];
      if (type == null || type is! String || type.isEmpty) {
        return null;
      }

      // Validate known message types
      final allowedTypes = {
        'DISCONNECT', 'PAUSE_TRANSFER', 'RESUME_TRANSFER', 
        'CANCEL_TRANSFER', 'SESSION_FILES', 'PING', 'PONG',
        'HELLO_PC', 'OK', 'REJECTED', 'START_FROM', 'OFFER_FILE', 'CHUNK',
        'REQUEST_RETRY', 'RETRY_TRANSFER', 'FILE_ACK', 'FILE_ERR'
      };
      if (!allowedTypes.contains(type)) {
        return null; // Reject unknown message types
      }

      // Validate optional 'id' field
      final id = json['id'];
      if (id != null && (id is! String || id.length > _maxFieldLength)) {
        return null;
      }

      // Validate optional 'token' field
      final token = json['token'];
      if (token != null && (token is! String || token.length > _maxFieldLength)) {
        return null;
      }

      // Type-specific validation
      switch (type) {
        case 'SESSION_FILES':
          return _validateSessionFiles(json);
        case 'OFFER_FILE':
          return _validateOfferFile(json);
        case 'START_FROM':
          return _validateStartFrom(json);
        case 'CHUNK':
          return _validateChunk(json);
        case 'HELLO_PC':
          return _validateHelloPc(json);
        case 'OK':
          return _validateOk(json);
        case 'FILE_ACK':
          return _validateFileAck(json);
        case 'FILE_ERR':
          return _validateFileErr(json);
      }

      return json; // Valid message
    } catch (_) {
      return null; // Invalid JSON or structure
    }
  }

  static Map<String, dynamic>? _validateSessionFiles(Map<String, dynamic> json) {
    final files = json['files'];
    if (files == null || files is! List) return null;
    if (files.length > _maxBatchTotal) return null;

    for (final f in files) {
      if (f is! Map<String, dynamic>) return null;
      
      final id = f['id'];
      final name = f['name'];
      final size = f['size'];
      final batchIndex = f['batch_index'];
      final batchTotal = f['batch_total'];

      if (id == null || id is! String || id.length > _maxFieldLength) return null;
      if (name == null || name is! String || name.length > _maxFileNameLength) return null;
      if (size == null || size is! int || size < 0 || size > _maxFileSize) return null;
      if (batchIndex == null || batchIndex is! int || batchIndex < 1) return null;
      if (batchTotal == null || batchTotal is! int || batchTotal < 1 || batchTotal > _maxBatchTotal) return null;
    }
    return json;
  }

  static Map<String, dynamic>? _validateOfferFile(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    final size = json['size'];
    final chunks = json['chunks'];
    final batchIndex = json['batch_index'];
    final batchTotal = json['batch_total'];
    final chunkSize = json['chunk_size'];

    if (id == null || id is! String || id.length > _maxFieldLength) return null;
    if (name == null || name is! String || name.length > _maxFileNameLength) return null;
    if (size == null || size is! int || size < 0 || size > _maxFileSize) return null;
    if (chunks == null || chunks is! int || (size == 0 ? chunks < 0 : chunks < 1) || chunks > 1000000) return null;
    if (batchIndex == null || batchIndex is! int || batchIndex < 1) return null;
    if (batchTotal == null || batchTotal is! int || batchTotal < 1 || batchTotal > _maxBatchTotal) return null;
    if (chunkSize != null && (chunkSize is! int || chunkSize < 1024 || chunkSize > 64 * 1024 * 1024)) return null;

    return json;
  }

  static Map<String, dynamic>? _validateStartFrom(Map<String, dynamic> json) {
    final index = json['index'];
    final chunkSize = json['chunk_size'];
    
    if (index == null || index is! int || index < 0) return null;
    if (chunkSize != null && (chunkSize is! int || chunkSize < 1024 || chunkSize > 64 * 1024 * 1024)) return null;

    return json;
  }

  static Map<String, dynamic>? _validateChunk(Map<String, dynamic> json) {
    final index = json['index'];
    final size = json['size'];
    final crc32 = json['crc32'];
    final token = json['token'];

    if (index == null || index is! int || index < 0) return null;
    if (size == null || size is! int || size < 0 || size > 64 * 1024 * 1024) return null;
    if (crc32 != null && (crc32 is! int || crc32 < 0)) return null;
    if (token != null && (token is! String || token.length > _maxFieldLength)) return null;

    return json;
  }

  static Map<String, dynamic>? _validateHelloPc(Map<String, dynamic> json) {
    final deviceId = json['device_id'];
    final deviceName = json['device_name'];
    final protocolVersion = json['protocol_version'];
    final chunkSize = json['chunk_size'];
    final parallelStreams = json['parallel_streams'];

    if (deviceId == null || deviceId is! String || deviceId.length > _maxFieldLength) return null;
    if (deviceName == null || deviceName is! String || deviceName.length > _maxFieldLength) return null;
    if (protocolVersion != null && (protocolVersion is! int || protocolVersion < 1)) return null;
    if (chunkSize != null && (chunkSize is! int || chunkSize < 1024 || chunkSize > 64 * 1024 * 1024)) return null;
    if (parallelStreams != null && (parallelStreams is! int || parallelStreams < 1 || parallelStreams > 16)) return null;

    return json;
  }

  static Map<String, dynamic>? _validateOk(Map<String, dynamic> json) {
    final token = json['token'];
    final protocolVersion = json['protocol_version'];
    final chunkSize = json['chunk_size'];
    final parallelStreams = json['parallel_streams'];

    if (token == null || token is! String || token.length > _maxFieldLength) return null;
    if (protocolVersion != null && (protocolVersion is! int || protocolVersion < 1)) return null;
    if (chunkSize != null && (chunkSize is! int || chunkSize < 1024 || chunkSize > 64 * 1024 * 1024)) return null;
    if (parallelStreams != null && (parallelStreams is! int || parallelStreams < 1 || parallelStreams > 16)) return null;

    return json;
  }

  static Map<String, dynamic>? _validateFileAck(Map<String, dynamic> json) {
    final id = json['id'];
    final ok = json['ok'];
    if (id == null || id is! String || id.length > _maxFieldLength) return null;
    if (ok == null || ok is! bool) return null;
    return json;
  }

  static Map<String, dynamic>? _validateFileErr(Map<String, dynamic> json) {
    final id = json['id'];
    if (id == null || id is! String || id.length > _maxFieldLength) return null;
    return json;
  }

  /// Sanitize filename to prevent path traversal
  static String sanitizeFileName(String fileName) {
    // Strip path traversal sequences recursively
    var sanitized = fileName;
    while (sanitized.contains('..')) {
      sanitized = sanitized.replaceAll('..', '');
    }
    sanitized = sanitized.replaceAll(RegExp(r'[/\\]'), '_');
    // Remove control characters
    sanitized = sanitized.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    // Limit length
    if (sanitized.length > _maxFileNameLength) {
      sanitized = sanitized.substring(0, _maxFileNameLength);
    }
    return sanitized;
  }

  /// Validate file path is within allowed directory
  static bool isPathSafe(String basePath, String targetPath) {
    try {
      final base = Directory(basePath).absolute.path;
      final target = File(targetPath).absolute.path;
      return target.startsWith(base);
    } catch (_) {
      return false;
    }
  }
}
