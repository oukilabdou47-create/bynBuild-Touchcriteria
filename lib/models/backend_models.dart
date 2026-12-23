enum ConnectionMode {
  auto,
  root,
  shizuku,
  wireless,
  pc,
  demo;

  String get id => name;

  String get labelAr {
    switch (this) {
      case ConnectionMode.auto:
        return 'تلقائي';
      case ConnectionMode.root:
        return 'Root';
      case ConnectionMode.shizuku:
        return 'Shizuku';
      case ConnectionMode.wireless:
        return 'لاسلكي (Wi-Fi / ADB)';
      case ConnectionMode.pc:
        return 'البيسي (USB / Bridge)';
      case ConnectionMode.demo:
        return 'وضع التجربة';
    }
  }

  String get shortLabelAr {
    switch (this) {
      case ConnectionMode.auto:
        return 'تلقائي';
      case ConnectionMode.root:
        return 'Root';
      case ConnectionMode.shizuku:
        return 'Shizuku';
      case ConnectionMode.wireless:
        return 'لاسلكي';
      case ConnectionMode.pc:
        return 'PC';
      case ConnectionMode.demo:
        return 'تجربة';
    }
  }

  static ConnectionMode fromId(String? id) {
    return ConnectionMode.values.firstWhere(
      (e) => e.name == id,
      orElse: () => ConnectionMode.auto,
    );
  }
}

class BridgeConfig {
  final String url;
  final String token;

  const BridgeConfig({required this.url, required this.token});

  factory BridgeConfig.fromMap(Map<dynamic, dynamic>? map) {
    return BridgeConfig(
      url: (map?['url'] as String?) ?? 'http://127.0.0.1:8765',
      token: (map?['token'] as String?) ?? '',
    );
  }
}

class BridgePingResult {
  final bool ok;
  final int latencyMs;
  final String device;
  final String mode;
  final String error;

  const BridgePingResult({
    required this.ok,
    this.latencyMs = 0,
    this.device = '',
    this.mode = '',
    this.error = '',
  });

  factory BridgePingResult.fromMap(Map<dynamic, dynamic>? map) {
    return BridgePingResult(
      ok: (map?['ok'] as bool?) ?? false,
      latencyMs: (map?['latencyMs'] as num?)?.toInt() ?? 0,
      device: (map?['device'] as String?) ?? '',
      mode: (map?['mode'] as String?) ?? '',
      error: (map?['error'] as String?) ?? '',
    );
  }
}

class RemoteServerStatus {
  final bool running;
  final int port;
  final String pin;
  final String lastClient;
  final int handledRequests;
  final List<String> localIps;

  const RemoteServerStatus({
    this.running = false,
    this.port = 8080,
    this.pin = '',
    this.lastClient = '',
    this.handledRequests = 0,
    this.localIps = const [],
  });

  factory RemoteServerStatus.fromMap(Map<dynamic, dynamic>? map) {
    final rawIps = map?['localIps'];
    final ips = rawIps is List
        ? rawIps.map((e) => e.toString()).toList()
        : const <String>[];
    return RemoteServerStatus(
      running: (map?['running'] as bool?) ?? false,
      port: (map?['port'] as num?)?.toInt() ?? 8080,
      pin: (map?['pin'] as String?) ?? '',
      lastClient: (map?['lastClient'] as String?) ?? '',
      handledRequests: (map?['handledRequests'] as num?)?.toInt() ?? 0,
      localIps: ips,
    );
  }
}

class EnvironmentStatus {
  final bool rootAvailable;
  final bool shizukuInstalled;
  final bool shizukuRunning;
  final bool shizukuGranted;
  final String detectedLocalMode;
  final ConnectionMode activeMode;
  final BridgeConfig bridgeConfig;
  final RemoteServerStatus server;
  final int screenWidth;
  final int screenHeight;
  final List<String> localIps;
  final bool overlayRunning;
  final bool canDrawOverlays;

  const EnvironmentStatus({
    this.rootAvailable = false,
    this.shizukuInstalled = false,
    this.shizukuRunning = false,
    this.shizukuGranted = false,
    this.detectedLocalMode = 'none',
    this.activeMode = ConnectionMode.auto,
    this.bridgeConfig = const BridgeConfig(
      url: 'http://127.0.0.1:8765',
      token: '',
    ),
    this.server = const RemoteServerStatus(),
    this.screenWidth = 1080,
    this.screenHeight = 2400,
    this.localIps = const [],
    this.overlayRunning = false,
    this.canDrawOverlays = false,
  });

  factory EnvironmentStatus.fromMap(Map<dynamic, dynamic> map) {
    final rawIps = map['localIps'];
    final ips = rawIps is List
        ? rawIps.map((e) => e.toString()).toList()
        : const <String>[];
    return EnvironmentStatus(
      rootAvailable: (map['rootAvailable'] as bool?) ?? false,
      shizukuInstalled: (map['shizukuInstalled'] as bool?) ?? false,
      shizukuRunning: (map['shizukuRunning'] as bool?) ?? false,
      shizukuGranted: (map['shizukuGranted'] as bool?) ?? false,
      detectedLocalMode: (map['detectedLocalMode'] as String?) ?? 'none',
      activeMode: ConnectionMode.fromId(map['activeMode'] as String?),
      bridgeConfig: BridgeConfig.fromMap(map['bridgeConfig'] as Map?),
      server: RemoteServerStatus.fromMap(map['server'] as Map?),
      screenWidth: (map['screenWidth'] as num?)?.toInt() ?? 1080,
      screenHeight: (map['screenHeight'] as num?)?.toInt() ?? 2400,
      localIps: ips,
      overlayRunning: (map['overlayRunning'] as bool?) ?? false,
      canDrawOverlays: (map['canDrawOverlays'] as bool?) ?? false,
    );
  }

  EnvironmentStatus copyWith({
    ConnectionMode? activeMode,
    BridgeConfig? bridgeConfig,
    RemoteServerStatus? server,
    bool? overlayRunning,
    bool? canDrawOverlays,
  }) {
    return EnvironmentStatus(
      rootAvailable: rootAvailable,
      shizukuInstalled: shizukuInstalled,
      shizukuRunning: shizukuRunning,
      shizukuGranted: shizukuGranted,
      detectedLocalMode: detectedLocalMode,
      activeMode: activeMode ?? this.activeMode,
      bridgeConfig: bridgeConfig ?? this.bridgeConfig,
      server: server ?? this.server,
      screenWidth: screenWidth,
      screenHeight: screenHeight,
      localIps: localIps,
      overlayRunning: overlayRunning ?? this.overlayRunning,
      canDrawOverlays: canDrawOverlays ?? this.canDrawOverlays,
    );
  }

  bool get isLocalReady => rootAvailable || (shizukuRunning && shizukuGranted);

  bool isReady({bool bridgeConnected = false}) {
    switch (activeMode) {
      case ConnectionMode.root:
        return rootAvailable;
      case ConnectionMode.shizuku:
        return shizukuRunning && shizukuGranted;
      case ConnectionMode.wireless:
      case ConnectionMode.pc:
        return bridgeConnected || bridgeConfig.url.isNotEmpty;
      case ConnectionMode.demo:
        return true;
      case ConnectionMode.auto:
        return isLocalReady || bridgeConnected;
    }
  }
}

class ActionResult {
  final bool ok;
  final int latencyMs;
  final String output;
  final String error;

  const ActionResult({
    required this.ok,
    this.latencyMs = 0,
    this.output = '',
    this.error = '',
  });
}
