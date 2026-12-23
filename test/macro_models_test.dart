import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:mouse_macro/models/backend_models.dart';
import 'package:mouse_macro/models/macro_models.dart';

void main() {
  group('MacroStep & MacroSequence serialization', () {
    test('round-trips all step types cleanly through JSON', () {
      const sequence = MacroSequence(
        id: 'seq_1',
        name: 'اختبار كامل',
        repeatCount: 5,
        speedMultiplier: 1.5,
        steps: [
          MacroStep(id: '1', type: MacroStepType.tap, x: 120, y: 340),
          MacroStep(id: '2', type: MacroStepType.doubleTap, x: 500, y: 800),
          MacroStep(
            id: '3',
            type: MacroStepType.longPress,
            x: 300,
            y: 400,
            durationMs: 750,
          ),
          MacroStep(
            id: '4',
            type: MacroStepType.swipe,
            x: 100,
            y: 1200,
            x2: 100,
            y2: 300,
            durationMs: 350,
          ),
          MacroStep(id: '5', type: MacroStepType.keyEvent, keyCode: 4),
          MacroStep(id: '6', type: MacroStepType.text, text: 'hello world'),
          MacroStep(id: '7', type: MacroStepType.delay, durationMs: 900),
        ],
      );

      final decoded = MacroSequence.fromJson(
        jsonDecode(sequence.toPrettyJson()) as Map<String, dynamic>,
      );

      expect(decoded.id, 'seq_1');
      expect(decoded.name, 'اختبار كامل');
      expect(decoded.repeatCount, 5);
      expect(decoded.speedMultiplier, 1.5);
      expect(decoded.steps.length, 7);
      expect(decoded.steps[0].type, MacroStepType.tap);
      expect(decoded.steps[3].x2, 100);
      expect(decoded.steps[3].y2, 300);
      expect(decoded.steps[5].text, 'hello world');
      expect(decoded.steps[6].durationMs, 900);
    });

    test('clamps out-of-range repeat and speed values', () {
      final decoded = MacroSequence.fromJson({
        'id': 'x',
        'name': 'clamp',
        'repeatCount': 5000,
        'speedMultiplier': 99.0,
        'steps': [],
      });
      expect(decoded.repeatCount, 999);
      expect(decoded.speedMultiplier, 4.0);
    });
  });

  group('ConnectionMode & EnvironmentStatus', () {
    test('parses modes and readiness properly', () {
      expect(ConnectionMode.fromId('root'), ConnectionMode.root);
      expect(ConnectionMode.fromId('shizuku'), ConnectionMode.shizuku);
      expect(ConnectionMode.fromId('wireless'), ConnectionMode.wireless);
      expect(ConnectionMode.fromId('pc'), ConnectionMode.pc);
      expect(ConnectionMode.fromId('unknown'), ConnectionMode.auto);

      const status = EnvironmentStatus(
        rootAvailable: false,
        shizukuRunning: true,
        shizukuGranted: true,
        activeMode: ConnectionMode.auto,
      );
      expect(status.isLocalReady, isTrue);
      expect(status.isReady(), isTrue);

      final demoStatus = status.copyWith(activeMode: ConnectionMode.demo);
      expect(demoStatus.isReady(), isTrue);
    });
  });
}
