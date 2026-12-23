import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/backend_models.dart';
import '../models/macro_models.dart';
import 'input_service.dart';

class MacroEngine extends ChangeNotifier {
  final InputService _inputService;

  bool _running = false;
  bool _cancelRequested = false;
  String? _activeMacroId;
  int _currentRound = 0;
  int _totalRounds = 0;
  int _currentStepIndex = -1;
  int _totalSteps = 0;
  String _statusMessage = 'جاهز للتشغيل';

  MacroEngine(this._inputService);

  bool get running => _running;
  String? get activeMacroId => _activeMacroId;
  int get currentRound => _currentRound;
  int get totalRounds => _totalRounds;
  int get currentStepIndex => _currentStepIndex;
  int get totalSteps => _totalSteps;
  String get statusMessage => _statusMessage;

  void stop() {
    if (!_running) return;
    _cancelRequested = true;
    _statusMessage = 'جاري الإيقاف...';
    notifyListeners();
  }

  Future<void> run(MacroSequence macro) async {
    if (_running || macro.steps.isEmpty) return;

    _running = true;
    _cancelRequested = false;
    _activeMacroId = macro.id;
    _totalRounds = macro.repeatCount; // 0 means infinite
    _totalSteps = macro.steps.length;
    _currentRound = 0;
    _currentStepIndex = -1;
    _statusMessage = 'تشغيل: ${macro.name}';
    notifyListeners();

    final speed = macro.speedMultiplier.clamp(0.25, 4.0);

    try {
      while (!_cancelRequested) {
        _currentRound++;
        for (int i = 0; i < macro.steps.length; i++) {
          if (_cancelRequested) break;
          final step = macro.steps[i];
          _currentStepIndex = i;
          _statusMessage =
              'جولة $_currentRound${_totalRounds > 0 ? '/$_totalRounds' : ' (∞)'} · خطوة ${i + 1}/${macro.steps.length}: ${step.summaryAr}';
          notifyListeners();

          final scaledDuration = (step.durationMs / speed).round().clamp(10, 60000);
          if (step.type == MacroStepType.delay) {
            await _interruptibleDelay(scaledDuration);
            continue;
          }

          final res = await _executeStep(step, scaledDuration);
          if (!res.ok) {
            _statusMessage = 'توقف بسبب خطأ: ${res.error}';
            _cancelRequested = true;
            break;
          }
          await _interruptibleDelay(40);
        }

        if (_totalRounds > 0 && _currentRound >= _totalRounds) {
          break;
        }
      }

      if (!_statusMessage.startsWith('توقف بسبب خطأ')) {
        _statusMessage = _cancelRequested ? 'تم إيقاف الماكرو' : 'اكتمل تشغيل الماكرو بنجاح';
      }
    } finally {
      _running = false;
      _activeMacroId = null;
      _currentStepIndex = -1;
      notifyListeners();
    }
  }

  Future<ActionResult> _executeStep(MacroStep step, int scaledDurationMs) {
    switch (step.type) {
      case MacroStepType.tap:
        return _inputService.tap(step.x, step.y);
      case MacroStepType.doubleTap:
        return _inputService.doubleTap(step.x, step.y);
      case MacroStepType.longPress:
        return _inputService.longPress(step.x, step.y, durationMs: scaledDurationMs);
      case MacroStepType.swipe:
        return _inputService.swipe(
          step.x,
          step.y,
          step.x2,
          step.y2,
          durationMs: scaledDurationMs,
        );
      case MacroStepType.keyEvent:
        return _inputService.keyEvent(step.keyCode);
      case MacroStepType.text:
        return _inputService.sendText(step.text);
      case MacroStepType.delay:
        return Future.value(const ActionResult(ok: true));
    }
  }

  Future<void> _interruptibleDelay(int totalMs) async {
    int remaining = totalMs;
    while (remaining > 0 && !_cancelRequested) {
      final chunk = remaining > 50 ? 50 : remaining;
      await Future<void>.delayed(Duration(milliseconds: chunk));
      remaining -= chunk;
    }
  }
}
