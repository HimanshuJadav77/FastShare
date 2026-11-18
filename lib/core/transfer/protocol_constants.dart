class ProtocolConstants {
  static const int version = 2;
  static const int chunkSize = 4 * 1024 * 1024;
  static const int parallelStreamsAndroid = 2;
  static const int parallelStreamsDesktop = 4;
  static const int dataPort = 45557;
  static const int controlPort = 45556;
  static const int discoveryPort = 45555;
  static const int broadcastIntervalSeconds = 1;
  static const int heartbeatIntervalSeconds = 3;
  static const int heartbeatMaxFailures = 2;
  static const int flushEveryBytes = 16 * 1024 * 1024;
  static const int receiverPauseThreshold = 64 * 1024 * 1024;
  static const String capabilityResume = 'resume';
  static const String capabilityCrc32 = 'crc32';
  static const String capabilityParallel = 'parallel';
}
