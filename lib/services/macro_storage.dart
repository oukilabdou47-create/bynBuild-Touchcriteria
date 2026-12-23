import 'dart:convert';
import '../models/macro_models.dart';
import 'input_service.dart';

class MacroStorage {
  static const _fileName = 'macros.json';
  final InputService _inputService;

  MacroStorage(this._inputService);

  Future<List<MacroSequence>> loadMacros() async {
    final raw = await _inputService.loadFile(_fileName);
    if (raw.trim().isEmpty) {
      return defaultMacros();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => MacroSequence.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return defaultMacros();
  }

  Future<void> saveMacros(List<MacroSequence> macros) async {
    final jsonList = macros.map((m) => m.toJson()).toList();
    await _inputService.saveFile(_fileName, jsonEncode(jsonList));
  }

  List<MacroSequence> defaultMacros() {
    return const [
      MacroSequence(
        id: 'sample_scroll_feed',
        name: 'تمرير تلقائي للأسفل',
        repeatCount: 3,
        speedMultiplier: 1.0,
        steps: [
          MacroStep(
            id: 's1',
            type: MacroStepType.swipe,
            x: 540,
            y: 1700,
            x2: 540,
            y2: 600,
            durationMs: 320,
          ),
          MacroStep(id: 's2', type: MacroStepType.delay, durationMs: 1200),
        ],
      ),
      MacroSequence(
        id: 'sample_double_click',
        name: 'نقر مزدوج سريع',
        repeatCount: 1,
        speedMultiplier: 1.0,
        steps: [
          MacroStep(id: 'd1', type: MacroStepType.doubleTap, x: 540, y: 1200),
          MacroStep(id: 'd2', type: MacroStepType.delay, durationMs: 500),
        ],
      ),
    ];
  }
}
