import 'dart:convert';
import 'dart:typed_data';
import 'package:fastshare/core/utilities/crc32.dart';

/// Binary frame protocol for FastShare
/// Replaces JSON headers with compact binary format for better performance
///
/// Frame Format:
/// +--------+--------+--------+--------+--------+--------+--------+--------+
/// | Magic  | Version| Type   | Flags  | Length | Stream | Seq    | CRC32  |
/// | (2B)   | (1B)   | (1B)   | (1B)   | (4B)   | (2B)   | (4B)   | (4B)   |
/// +--------+--------+--------+--------+--------+--------+--------+--------+
/// |                    Payload (variable)                       |
/// +-------------------------------------------------------------+
///
/// Total header size: 19 bytes
/// Magic: 0xF5F5 (FastShare)
/// Version: 1

class BinaryProtocol {
  static const int magic = 0xF5F5;
  static const int version = 1;
  static const int headerSize = 19;

  // Frame types
  static const int typeHello = 0x01;
  static const int typeOfferFile = 0x02;
  static const int typeStartFrom = 0x03;
  static const int typeChunk = 0x04;
  static const int typePause = 0x05;
  static const int typeResume = 0x06;
  static const int typeCancel = 0x07;
  static const int typeSessionFiles = 0x08;
  static const int typePing = 0x09;
  static const int typePong = 0x0A;
  static const int typeDisconnect = 0x0B;
  static const int typeAck = 0x0C;
  static const int typeError = 0xFF;

  // Flags
  static const int flagCompressed = 0x01;
  static const int flagEncrypted = 0x02;
  static const int flagLastChunk = 0x04;

  /// Encode a HELLO frame
  static Uint8List encodeHello({
    required String deviceId,
    required String deviceName,
    required int protocolVersion,
    required int chunkSize,
    required int parallelStreams,
    required List<String> capabilities,
  }) {
    final payload = _encodeHelloPayload(
      deviceId, deviceName, protocolVersion, chunkSize, parallelStreams, capabilities);
    return _buildFrame(typeHello, 0, payload, 0, 0);
  }

  /// Encode an OFFER_FILE frame
  static Uint8List encodeOfferFile({
    required String fileId,
    required String fileName,
    required int fileSize,
    required int chunkCount,
    required int chunkSize,
    required int batchIndex,
    required int batchTotal,
    required String sessionToken,
  }) {
    final payload = _encodeOfferFilePayload(
      fileId, fileName, fileSize, chunkCount, chunkSize, batchIndex, batchTotal, sessionToken);
    return _buildFrame(typeOfferFile, 0, payload, 0, 0);
  }

  /// Encode a START_FROM frame
  static Uint8List encodeStartFrom({
    required int startChunk,
    required int chunkSize,
  }) {
    final payload = _encodeStartFromPayload(startChunk, chunkSize);
    return _buildFrame(typeStartFrom, 0, payload, 0, 0);
  }

  /// Encode a CHUNK frame
  static Uint8List encodeChunk({
    required String fileId,
    required int chunkIndex,
    required int chunkSize,
    required int crc32,
    required String sessionToken,
    required Uint8List payloadData,
    required bool isLastChunk,
    required int streamId,
    required int sequence,
  }) {
    final flags = isLastChunk ? flagLastChunk : 0;
    final header = _buildFrame(typeChunk, flags, payloadData, streamId, sequence);
    
    // Prepend chunk-specific header (fileId, chunkIndex, crc32, token)
    final chunkHeader = _encodeChunkHeader(fileId, chunkIndex, crc32, sessionToken);
    final result = Uint8List(header.length + chunkHeader.length + payloadData.length);
    result.setRange(0, header.length, header);
    result.setRange(header.length, header.length + chunkHeader.length, chunkHeader);
    result.setRange(header.length + chunkHeader.length, result.length, payloadData);
    return result;
  }

  /// Encode a CONTROL frame (PAUSE/RESUME/CANCEL)
  static Uint8List encodeControl(int type, String fileId, String sessionToken) {
    final payload = _encodeControlPayload(fileId, sessionToken);
    return _buildFrame(type, 0, payload, 0, 0);
  }

  /// Encode SESSION_FILES frame
  static Uint8List encodeSessionFiles({
    required List<SessionFileInfo> files,
    required String sessionToken,
  }) {
    final payload = _encodeSessionFilesPayload(files, sessionToken);
    return _buildFrame(typeSessionFiles, 0, payload, 0, 0);
  }

  /// Encode PING frame
  static Uint8List encodePing() {
    return _buildFrame(typePing, 0, Uint8List(0), 0, 0);
  }

  /// Encode PONG frame
  static Uint8List encodePong() {
    return _buildFrame(typePong, 0, Uint8List(0), 0, 0);
  }

  /// Encode DISCONNECT frame
  static Uint8List encodeDisconnect() {
    return _buildFrame(typeDisconnect, 0, Uint8List(0), 0, 0);
  }

  /// Encode ACK frame
  static Uint8List encodeAck(int originalType, int sequence) {
    return _buildFrame(typeAck, 0, Uint8List(0), 0, sequence);
  }

  /// Encode ERROR frame
  static Uint8List encodeError(int originalType, String message, int sequence) {
    final payload = _encodeString(message);
    return _buildFrame(typeError, 0, payload, 0, sequence);
  }

  /// Build frame header
  static Uint8List _buildFrame(int type, int flags, Uint8List payload, int streamId, int sequence) {
    final frame = Uint8List(headerSize + payload.length);
    final view = ByteData.view(frame.buffer);
    
    view.setUint16(0, magic, Endian.big);
    view.setUint8(2, version);
    view.setUint8(3, type);
    view.setUint8(4, flags);
    view.setUint32(5, payload.length, Endian.big);
    view.setUint16(9, streamId, Endian.big);
    view.setUint32(11, sequence, Endian.big);
    view.setUint32(15, _crc32(payload), Endian.big);
    
    frame.setRange(headerSize, headerSize + payload.length, payload);
    return frame;
  }

  static Uint8List _encodeHelloPayload(
    String deviceId, String deviceName, int protocolVersion, 
    int chunkSize, int parallelStreams, List<String> capabilities) {
    
    final data = <int>[];
    data.addAll(_encodeString(deviceId));
    data.addAll(_encodeString(deviceName));
    data.addAll(_encodeVarInt(protocolVersion));
    data.addAll(_encodeVarInt(chunkSize));
    data.addAll(_encodeVarInt(parallelStreams));
    data.addAll(_encodeVarInt(capabilities.length));
    for (final cap in capabilities) {
      data.addAll(_encodeString(cap));
    }
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeOfferFilePayload(
    String fileId, String fileName, int fileSize, int chunkCount,
    int chunkSize, int batchIndex, int batchTotal, String sessionToken) {
    
    final data = <int>[];
    data.addAll(_encodeString(fileId));
    data.addAll(_encodeString(fileName));
    data.addAll(_encodeVarInt(fileSize));
    data.addAll(_encodeVarInt(chunkCount));
    data.addAll(_encodeVarInt(chunkSize));
    data.addAll(_encodeVarInt(batchIndex));
    data.addAll(_encodeVarInt(batchTotal));
    data.addAll(_encodeString(sessionToken));
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeStartFromPayload(int startChunk, int chunkSize) {
    final data = <int>[];
    data.addAll(_encodeVarInt(startChunk));
    data.addAll(_encodeVarInt(chunkSize));
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeChunkHeader(String fileId, int chunkIndex, int crc32, String sessionToken) {
    final data = <int>[];
    data.addAll(_encodeString(fileId));
    data.addAll(_encodeVarInt(chunkIndex));
    data.addAll(_encodeVarInt(crc32));
    data.addAll(_encodeString(sessionToken));
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeControlPayload(String fileId, String sessionToken) {
    final data = <int>[];
    data.addAll(_encodeString(fileId));
    data.addAll(_encodeString(sessionToken));
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeSessionFilesPayload(List<SessionFileInfo> files, String sessionToken) {
    final data = <int>[];
    data.addAll(_encodeVarInt(files.length));
    for (final f in files) {
      data.addAll(_encodeString(f.id));
      data.addAll(_encodeString(f.name));
      data.addAll(_encodeVarInt(f.size));
      data.addAll(_encodeVarInt(f.batchIndex));
      data.addAll(_encodeVarInt(f.batchTotal));
    }
    data.addAll(_encodeString(sessionToken));
    return Uint8List.fromList(data);
  }

  static Uint8List _encodeString(String s) {
    final bytes = utf8.encode(s);
    final data = <int>[];
    data.addAll(_encodeVarInt(bytes.length));
    data.addAll(bytes);
    return Uint8List.fromList(data);
  }

  static List<int> _encodeVarInt(int value) {
    final bytes = <int>[];
    while (value >= 0x80) {
      bytes.add((value & 0x7F) | 0x80);
      value >>= 7;
    }
    bytes.add(value);
    return bytes;
  }

  static int _crc32(Uint8List data) {
    return Crc32.compute(data);
  }
}

/// Decode binary frames
class BinaryDecoder {
  static const int headerSize = BinaryProtocol.headerSize;

  static BinaryFrame? decode(Uint8List data) {
    if (data.length < headerSize) return null;
    
    final view = ByteData.view(data.buffer, data.offsetInBytes, headerSize);
    
    final magic = view.getUint16(0, Endian.big);
    if (magic != BinaryProtocol.magic) return null;
    
    final version = view.getUint8(2);
    if (version != BinaryProtocol.version) return null;
    
    final type = view.getUint8(3);
    final flags = view.getUint8(4);
    final length = view.getUint32(5, Endian.big);
    final streamId = view.getUint16(9, Endian.big);
    final sequence = view.getUint32(11, Endian.big);
    final crc32 = view.getUint32(15, Endian.big);
    
    if (data.length < headerSize + length) return null;
    
    final payload = Uint8List.view(data.buffer, data.offsetInBytes + headerSize, length);
    
    // Verify CRC32
    if (BinaryProtocol._crc32(payload) != crc32) return null;
    
    return BinaryFrame(
      type: type,
      flags: flags,
      streamId: streamId,
      sequence: sequence,
      payload: payload,
    );
  }
}

class BinaryFrame {
  final int type;
  final int flags;
  final int streamId;
  final int sequence;
  final Uint8List payload;

  BinaryFrame({
    required this.type,
    required this.flags,
    required this.streamId,
    required this.sequence,
    required this.payload,
  });

  bool get isCompressed => (flags & BinaryProtocol.flagCompressed) != 0;
  bool get isEncrypted => (flags & BinaryProtocol.flagEncrypted) != 0;
  bool get isLastChunk => (flags & BinaryProtocol.flagLastChunk) != 0;
}

class SessionFileInfo {
  final String id;
  final String name;
  final int size;
  final int batchIndex;
  final int batchTotal;

  SessionFileInfo({
    required this.id,
    required this.name,
    required this.size,
    required this.batchIndex,
    required this.batchTotal,
  });
}
