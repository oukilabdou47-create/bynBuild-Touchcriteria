import 'dart:convert';

enum MacroStepType {
  tap,
  doubleTap,
  longPress,
  swipe,
  keyEvent,
  text,
  delay;

  String get labelAr {
    switch (this) {
      case MacroStepType.tap:
        return 'نقر';
      case MacroStepType.doubleTap:
        return 'نقر مزدوج';
      case MacroStepType.longPress:
        return 'ضغط مطول';
      case MacroStepType.swipe:
        return 'تمرير / سحب';
      case MacroStepType.keyEvent:
        return 'زر نظام';
      case MacroStepType.text:
        return 'كتابة نص';
      case MacroStepType.delay:
        return 'انتظار';
    }
  }

  static MacroStepType fromName(String? value) {
    return MacroStepType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => MacroStepType.tap,
    );
  }
}

class MacroStep {
  final String id;
  final MacroStepType type;
  final int x;
  final int y;
  final int x2;
  final int y2;
  final int durationMs;
  final int keyCode;
  final String text;

  const MacroStep({
    required this.id,
    required this.type,
    this.x = 540,
    this.y = 1000,
    this.x2 = 540,
    this.y2 = 400,
    this.durationMs = 300,
    this.keyCode = 4,
    this.text = '',
  });

  String get summaryAr {
    switch (type) {
      case MacroStepType.tap:
        return 'نقر ($x, $y)';
      case MacroStepType.doubleTap:
        return 'نقر مزدوج ($x, $y)';
      case MacroStepType.longPress:
        return 'ضغط مطول ($x, $y) · ${durationMs}ms';
      case MacroStepType.swipe:
        return 'تمرير ($x,$y) ← ($x2,$y2) · ${durationMs}ms';
      case MacroStepType.keyEvent:
        return 'زر: ${_keyLabel(keyCode)} ($keyCode)';
      case MacroStepType.text:
        return 'نص: "$text"';
      case MacroStepType.delay:
        return 'انتظار ${durationMs}ms';
    }
  }

  static String _keyLabel(int code) {
    switch (code) {
      case 4:
        return 'رجوع';
      case 3:
        return 'الرئيسية';
      case 187:
        return 'الأخيرة';
      case 24:
        return 'صوت+';
      case 25:
        return 'صوت-';
      case 26:
        return 'طاقة';
      case 66:
        return 'Enter';
      case 67:
        return 'حذف';
      default:
        return 'Key';
    }
  }

  MacroStep copyWith({
    String? id,
    MacroStepType? type,
    int? x,
    int? y,
    int? x2,
    int? y2,
    int? durationMs,
    int? keyCode,
    String? text,
  }) {
    return MacroStep(
      id: id ?? this.id,
      type: type ?? this.type,
      x: x ?? this.x,
      y: y ?? this.y,
      x2: x2 ?? this.x2,
      y2: y2 ?? this.y2,
      durationMs: durationMs ?? this.durationMs,
      keyCode: keyCode ?? this.keyCode,
      text: text ?? this.text,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'x': x,
        'y': y,
        'x2': x2,
        'y2': y2,
        'durationMs': durationMs,
        'keyCode': keyCode,
        'text': text,
      };

  factory MacroStep.fromJson(Map<String, dynamic> json) {
    return MacroStep(
      id: (json['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      type: MacroStepType.fromName(json['type'] as String?),
      x: (json['x'] as num?)?.toInt() ?? 540,
      y: (json['y'] as num?)?.toInt() ?? 1000,
      x2: (json['x2'] as num?)?.toInt() ?? 540,
      y2: (json['y2'] as num?)?.toInt() ?? 400,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 300,
      keyCode: (json['keyCode'] as num?)?.toInt() ?? 4,
      text: (json['text'] as String?) ?? '',
    );
  }
}

class MacroSequence {
  final String id;
  final String name;
  final List<MacroStep> steps;
  final int repeatCount;
  final double speedMultiplier;

  const MacroSequence({
    required this.id,
    required this.name,
    required this.steps,
    this.repeatCount = 1,
    this.speedMultiplier = 1.0,
  });

  MacroSequence copyWith({
    String? id,
    String? name,
    List<MacroStep>? steps,
    int? repeatCount,
    double? speedMultiplier,
  }) {
    return MacroSequence(
      id: id ?? this.id,
      name: name ?? this.name,
      steps: steps ?? this.steps,
      repeatCount: repeatCount ?? this.repeatCount,
      speedMultiplier: speedMultiplier ?? this.speedMultiplier,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'steps': steps.map((s) => s.toJson()).toList(),
        'repeatCount': repeatCount,
        'speedMultiplier': speedMultiplier,
      };

  factory MacroSequence.fromJson(Map<String, dynamic> json) {
    final rawSteps = json['steps'];
    final parsedSteps = rawSteps is List
        ? rawSteps
            .whereType<Map>()
            .map((e) => MacroStep.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <MacroStep>[];
    return MacroSequence(
      id: (json['id'] as String?) ??
          DateTime.now().microsecondsSinceEpoch.toString(),
      name: (json['name'] as String?) ?? 'ماكرو جديد',
      steps: parsedSteps,
      repeatCount: ((json['repeatCount'] as num?)?.toInt() ?? 1).clamp(0, 999),
      speedMultiplier:
          ((json['speedMultiplier'] as num?)?.toDouble() ?? 1.0).clamp(0.25, 4.0),
    );
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}
