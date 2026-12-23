import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/backend_models.dart';

class InputService extends ChangeNotifier {
  static const _methodChannel = MethodChannel('mouse_macro/input');
  static const _eventChannel = EventChannel('mouse_macro/events');

  EnvironmentStatus _status = const EnvironmentStatus();
  BridgePingResult? _lastBridgePing;
  StreamSubscription<dynamic>? _eventSub;
  String _lastLog = 'جاهز للفحص';
  bool _busy = false;

  EnvironmentStatus get status => _status;
  BridgePingResult? get lastBridgePing => _lastBridgePing;
  String get lastLog => _lastLog;
  bool get busy => _busy;
  bool get bridgeConnected => _lastBridgePing?.ok == true;
  bool get isReady => _status.isReady(bridgeConnected: bridgeConnected);

  String get activeModeSummary {
    switch (_status.activeMode) {
      case ConnectionMode.root:
        return _status.rootAvailable ? 'Root متصل' : 'Root غير متوفر';
      case ConnectionMode.shizuku:
        if (_status.shizukuRunning && _status.shizukuGranted) {
          return 'Shizuku متصل';
        }
        if (_status.shizukuRunning) return 'Shizuku بانتظار الإذن';
        return _status.shizukuInstalled
            ? 'Shizuku مثبّت لكنه متوقف'
            : 'Shizuku غير مثبّت';
      case ConnectionMode.wireless:
        return bridgeConnected
            ? 'لاسلكي متصل (${_lastBridgePing!.latencyMs}ms)'
            : _status.server.running
                ? 'خادم الهاتف يعمل (${_status.server.port})'
                : 'وضع لاسلكي (اضبط الجسر أو الخادم)';
      case ConnectionMode.pc:
        return bridgeConnected
            ? 'البيسي متصل (${_lastBridgePing!.latencyMs}ms)'
            : 'البيسي غير متصل';
      case ConnectionMode.demo:
        return 'وضع التجربة (محاكاة داخلية)';
      case ConnectionMode.auto:
        if (_status.rootAvailable) return 'تلقائي ← Root';
        if (_status.shizukuRunning && _status.shizukuGranted) {
          return 'تلقائي ← Shizuku';
        }
        if (bridgeConnected) {
          return 'تلقائي ← جسر لاسلكي/PC';
        }
        return 'لا يوجد وضع نشط';
    }
  }

  Future<void> init() async {
    _eventSub = _eventChannel.receiveBroadcastStream().listen((event) {
      if (event is String) {
        _lastLog = 'حدث نظام: $event';
        if (event.startsWith('shizuku_') || event.startsWith('server_')) {
          detectEnvironment();
        } else {
          notifyListeners();
        }
      }
    }, onError: (_) {});
    await detectEnvironment();
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    super.dispose();
  }

  Future<void> detectEnvironment() async {
    _busy = true;
    notifyListeners();
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('detect');
      if (raw is Map) {
        _status = EnvironmentStatus.fromMap(raw);
        _lastLog = 'تم فحص البيئة · الشاشة ${_status.screenWidth}×${_status.screenHeight}';
      }
    } catch (e) {
      _lastLog = 'تعذّر الفحص: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> setMode(ConnectionMode mode) async {
    try {
      await _methodChannel.invokeMethod('setMode', {'mode': mode.id});
      _status = _status.copyWith(activeMode: mode);
      _lastLog = 'تم التبديل إلى: ${mode.labelAr}';
      notifyListeners();
    } catch (e) {
      _lastLog = 'تعذّر تغيير الوضع: $e';
      notifyListeners();
    }
  }

  Future<void> requestShizukuPermission() async {
    try {
      final ok = await _methodChannel.invokeMethod<bool>('requestShizukuPermission');
      _lastLog = ok == true
          ? 'تم إرسال طلب إذن Shizuku'
          : 'شغّل تطبيق Shizuku أولاً';
      notifyListeners();
    } catch (e) {
      _lastLog = 'خطأ Shizuku: $e';
      notifyListeners();
    }
  }

  Future<bool> openShizukuApp() async {
    try {
      return await _methodChannel.invokeMethod<bool>('openShizukuApp') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> configureBridge(String url, String token) async {
    try {
      final res = await _methodChannel.invokeMethod<dynamic>('configureBridge', {
        'url': url.trim(),
        'token': token.trim(),
      });
      if (res is Map) {
        _status = _status.copyWith(bridgeConfig: BridgeConfig.fromMap(res));
      }
      _lastLog = 'تم حفظ إعدادات الجسر: $url';
      notifyListeners();
    } catch (e) {
      _lastLog = 'فشل حفظ الإعدادات: $e';
      notifyListeners();
    }
  }

  Future<BridgePingResult> pingBridge({String? url, String? token}) async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('pingBridge', {
        if (url != null) 'url': url.trim(),
        if (token != null) 'token': token.trim(),
      });
      final ping = BridgePingResult.fromMap(raw is Map ? raw : null);
      _lastBridgePing = ping;
      _lastLog = ping.ok
          ? 'تم الاتصال بالجسر بنجاح (${ping.latencyMs}ms)'
          : 'فشل الاتصال بالجسر: ${ping.error}';
      notifyListeners();
      return ping;
    } catch (e) {
      final ping = BridgePingResult(ok: false, error: e.toString());
      _lastBridgePing = ping;
      _lastLog = 'خطأ أثناء فحص الجسر: $e';
      notifyListeners();
      return ping;
    }
  }

  Future<bool> startServer({int port = 8080}) async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('startServer', {
        'port': port,
      });
      if (raw is Map) {
        final ok = (raw['ok'] as bool?) ?? false;
        final statusMap = raw['status'] as Map?;
        if (statusMap != null) {
          _status = _status.copyWith(server: RemoteServerStatus.fromMap(statusMap));
        }
        _lastLog = ok
            ? 'خادم التحكم اللاسلكي يعمل على المنفذ ${_status.server.port}'
            : 'تعذّر تشغيل الخادم: ${raw['error']}';
        notifyListeners();
        return ok;
      }
      return false;
    } catch (e) {
      _lastLog = 'خطأ تشغيل الخادم: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> stopServer() async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('stopServer');
      if (raw is Map) {
        _status = _status.copyWith(server: RemoteServerStatus.fromMap(raw));
      }
      _lastLog = 'تم إيقاف خادم التحكم اللاسلكي';
      notifyListeners();
    } catch (e) {
      _lastLog = 'خطأ إيقاف الخادم: $e';
      notifyListeners();
    }
  }

  Future<String> regeneratePin() async {
    try {
      final pin = await _methodChannel.invokeMethod<String>('regeneratePin') ?? '';
      await detectEnvironment();
      _lastLog = 'تم توليد رمز PIN جديد';
      notifyListeners();
      return pin;
    } catch (_) {
      return '';
    }
  }

  Future<void> requestOverlayPermission() async {
    try {
      await _methodChannel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> toggleOverlay(bool enable) async {
    try {
      final raw = await _methodChannel.invokeMethod<dynamic>('toggleOverlay', {
        'enable': enable,
      });
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{'running': false, 'needsPermission': false};
      final running = (map['running'] as bool?) ?? false;
      _status = _status.copyWith(overlayRunning: running);
      _lastLog = running
          ? 'تم تفعيل الزر العائم فوق التطبيقات'
          : (map['needsPermission'] == true
              ? 'يجب منح إذن العرض فوق التطبيقات أولاً'
              : 'تم إيقاف الزر العائم');
      notifyListeners();
      return map;
    } catch (e) {
      _lastLog = 'خطأ في الزر العائم: $e';
      notifyListeners();
      return {'running': false, 'needsPermission': false};
    }
  }

  Future<String> loadFile(String name) async {
    try {
      return await _methodChannel.invokeMethod<String>('loadFile', {'name': name}) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> saveFile(String name, String content) async {
    try {
      await _methodChannel.invokeMethod('saveFile', {
        'name': name,
        'content': content,
      });
    } catch (_) {}
  }

  Future<ActionResult> execute(String method, Map<String, dynamic> args) async {
    if (_status.activeMode == ConnectionMode.demo) {
      _lastLog = '[محاكاة] $method $args';
      notifyListeners();
      return const ActionResult(ok: true, latencyMs: 1, output: 'demo');
    }

    try {
      final raw = await _methodChannel.invokeMethod<dynamic>(method, args);
      final map = raw is Map ? raw : const {};
      final latency = (map['latencyMs'] as num?)?.toInt() ?? 0;
      _lastLog = '✓ $method (${latency}ms)';
      notifyListeners();
      return ActionResult(
        ok: true,
        latencyMs: latency,
        output: (map['output'] as String?) ?? '',
      );
    } on PlatformException catch (e) {
      final msg = e.message ?? e.code;
      _lastLog = '✗ $method: $msg';
      notifyListeners();
      return ActionResult(ok: false, error: msg);
    } catch (e) {
      _lastLog = '✗ $method: $e';
      notifyListeners();
      return ActionResult(ok: false, error: e.toString());
    }
  }

  Future<ActionResult> tap(int x, int y) => execute('tap', {'x': x, 'y': y});
  Future<ActionResult> doubleTap(int x, int y) => execute('doubleTap', {'x': x, 'y': y});
  Future<ActionResult> longPress(int x, int y, {int durationMs = 600}) =>
      execute('longPress', {'x': x, 'y': y, 'duration': durationMs});
  Future<ActionResult> swipe(int x1, int y1, int x2, int y2, {int durationMs = 300}) =>
      execute('swipe', {'x1': x1, 'y1': y1, 'x2': x2, 'y2': y2, 'duration': durationMs});
  Future<ActionResult> scroll(int x, int y, int dy, {int durationMs = 180}) =>
      execute('scroll', {'x': x, 'y': y, 'dy': dy, 'duration': durationMs});
  Future<ActionResult> keyEvent(int keyCode) => execute('keyEvent', {'keyCode': keyCode});
  Future<ActionResult> keyCombo(List<int> keys) => execute('keyCombo', {'keys': keys});
  Future<ActionResult> sendText(String text) => execute('text', {'text': text});
  Future<ActionResult> expandNotifications() => execute('notifications', {});
  Future<ActionResult> expandQuickSettings() => execute('quickSettings', {});
}
