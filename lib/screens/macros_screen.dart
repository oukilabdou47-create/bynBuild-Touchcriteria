import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/macro_models.dart';
import '../services/input_service.dart';
import '../services/macro_engine.dart';
import '../services/macro_storage.dart';

class MacrosScreen extends StatefulWidget {
  final InputService inputService;
  final MacroEngine macroEngine;
  final MacroStorage macroStorage;

  const MacrosScreen({
    super.key,
    required this.inputService,
    required this.macroEngine,
    required this.macroStorage,
  });

  @override
  State<MacrosScreen> createState() => _MacrosScreenState();
}

class _MacrosScreenState extends State<MacrosScreen> {
  List<MacroSequence> _macros = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await widget.macroStorage.loadMacros();
    if (!mounted) return;
    setState(() {
      _macros = loaded;
      _loading = false;
    });
  }

  Future<void> _save() async {
    await widget.macroStorage.saveMacros(_macros);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _createOrEditMacro({MacroSequence? existing}) async {
    final result = await showModalBottomSheet<MacroSequence>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MacroEditorSheet(
        existing: existing,
        screenWidth: widget.inputService.status.screenWidth,
        screenHeight: widget.inputService.status.screenHeight,
      ),
    );
    if (result == null) return;
    setState(() {
      final idx = _macros.indexWhere((m) => m.id == result.id);
      if (idx >= 0) {
        _macros[idx] = result;
      } else {
        _macros.add(result);
      }
    });
    await _save();
    _snack('تم حفظ الماكرو "${result.name}"');
  }

  Future<void> _importMacro() async {
    final ctrl = TextEditingController();
    final jsonStr = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('استيراد ماكرو (JSON)'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: 'الصق كود JSON هنا...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('استيراد'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (jsonStr == null || jsonStr.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map) {
        final macro = MacroSequence.fromJson(
          Map<String, dynamic>.from(decoded),
        ).copyWith(id: DateTime.now().microsecondsSinceEpoch.toString());
        setState(() => _macros.add(macro));
        await _save();
        _snack('تم استيراد "${macro.name}"');
      } else {
        _snack('صيغة JSON غير صحيحة');
      }
    } catch (e) {
      _snack('خطأ في قراءة JSON: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.macroEngine,
      builder: (context, _) {
        final eng = widget.macroEngine;
        final scheme = Theme.of(context).colorScheme;

        if (_loading) {
          return const Center(child: CircularProgressIndicator());
        }

        return Column(
          children: [
            if (eng.running)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        eng.statusMessage,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: scheme.onPrimaryContainer),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: eng.stop,
                      icon: const Icon(Icons.stop, size: 18),
                      label: const Text('إيقاف'),
                    ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _createOrEditMacro(),
                      icon: const Icon(Icons.add),
                      label: const Text('ماكرو جديد'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _importMacro,
                    icon: const Icon(Icons.file_download),
                    label: const Text('استيراد'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _macros.isEmpty
                  ? const Center(child: Text('لا توجد ماكروهات بعد'))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: _macros.length,
                      itemBuilder: (context, index) {
                        final macro = _macros[index];
                        final isThisRunning =
                            eng.running && eng.activeMacroId == macro.id;
                        return Card(
                          elevation: 0,
                          color: scheme.surfaceContainer,
                          margin: const EdgeInsets.only(bottom: 10),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: isThisRunning
                                  ? scheme.primary
                                  : scheme.outlineVariant.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            macro.name,
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.bold,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${macro.steps.length} خطوة · تكرار: ${macro.repeatCount == 0 ? '∞' : macro.repeatCount} · سرعة: ${macro.speedMultiplier}×',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    FilledButton.icon(
                                      onPressed: isThisRunning
                                          ? eng.stop
                                          : (eng.running
                                              ? null
                                              : () => eng.run(macro)),
                                      icon: Icon(
                                        isThisRunning
                                            ? Icons.stop
                                            : Icons.play_arrow,
                                      ),
                                      label: Text(
                                        isThisRunning ? 'إيقاف' : 'تشغيل',
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: macro.steps
                                      .take(4)
                                      .map(
                                        (s) => Chip(
                                          label: Text(
                                            s.summaryAr,
                                            style: const TextStyle(fontSize: 11),
                                          ),
                                          visualDensity: VisualDensity.compact,
                                        ),
                                      )
                                      .toList(),
                                ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () async {
                                        await Clipboard.setData(
                                          ClipboardData(
                                            text: macro.toPrettyJson(),
                                          ),
                                        );
                                        _snack('تم نسخ JSON للماكرو');
                                      },
                                      icon: const Icon(Icons.copy, size: 16),
                                      label: const Text('تصدير'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () =>
                                          _createOrEditMacro(existing: macro),
                                      icon: const Icon(Icons.edit, size: 16),
                                      label: const Text('تعديل'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () async {
                                        setState(() => _macros.removeAt(index));
                                        await _save();
                                      },
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        color: Colors.redAccent,
                                      ),
                                      label: const Text(
                                        'حذف',
                                        style:
                                            TextStyle(color: Colors.redAccent),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _MacroEditorSheet extends StatefulWidget {
  final MacroSequence? existing;
  final int screenWidth;
  final int screenHeight;

  const _MacroEditorSheet({
    this.existing,
    required this.screenWidth,
    required this.screenHeight,
  });

  @override
  State<_MacroEditorSheet> createState() => _MacroEditorSheetState();
}

class _MacroEditorSheetState extends State<_MacroEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _repeatCtrl;
  late double _speed;
  late List<MacroStep> _steps;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? 'ماكرو جديد');
    _repeatCtrl = TextEditingController(
      text: (widget.existing?.repeatCount ?? 1).toString(),
    );
    _speed = widget.existing?.speedMultiplier ?? 1.0;
    _steps = List<MacroStep>.from(widget.existing?.steps ?? []);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _repeatCtrl.dispose();
    super.dispose();
  }

  Future<void> _addStep() async {
    final step = await showDialog<MacroStep>(
      context: context,
      builder: (_) => _StepDialog(
        defaultX: widget.screenWidth ~/ 2,
        defaultY: widget.screenHeight ~/ 2,
      ),
    );
    if (step != null) {
      setState(() => _steps.add(step));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.existing == null ? 'إنشاء ماكرو جديد' : 'تعديل الماكرو',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'اسم الماكرو',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _repeatCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'التكرار (0 = ∞)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('السرعة: ${_speed.toStringAsFixed(1)}×'),
                      Slider(
                        value: _speed,
                        min: 0.5,
                        max: 3.0,
                        divisions: 10,
                        onChanged: (v) => setState(() => _speed = v),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('الخطوات (${_steps.length})'),
                TextButton.icon(
                  onPressed: _addStep,
                  icon: const Icon(Icons.add),
                  label: const Text('إضافة خطوة'),
                ),
              ],
            ),
            if (_steps.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'أضف خطوة واحدة على الأقل (نقر، تمرير، انتظار، أو زر نظام).',
                  textAlign: TextAlign.center,
                ),
              )
            else
              ..._steps.asMap().entries.map((entry) {
                final idx = entry.key;
                final s = entry.value;
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 12,
                    child: Text('${idx + 1}', style: const TextStyle(fontSize: 11)),
                  ),
                  title: Text(s.summaryAr),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    onPressed: () => setState(() => _steps.removeAt(idx)),
                  ),
                );
              }),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _steps.isEmpty
                  ? null
                  : () {
                      final repeat =
                          (int.tryParse(_repeatCtrl.text.trim()) ?? 1)
                              .clamp(0, 999);
                      final macro = MacroSequence(
                        id: widget.existing?.id ??
                            DateTime.now().microsecondsSinceEpoch.toString(),
                        name: _nameCtrl.text.trim().isEmpty
                            ? 'ماكرو جديد'
                            : _nameCtrl.text.trim(),
                        steps: _steps,
                        repeatCount: repeat,
                        speedMultiplier: _speed,
                      );
                      Navigator.pop(context, macro);
                    },
              icon: const Icon(Icons.save),
              label: const Text('حفظ الماكرو'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepDialog extends StatefulWidget {
  final int defaultX;
  final int defaultY;

  const _StepDialog({required this.defaultX, required this.defaultY});

  @override
  State<_StepDialog> createState() => _StepDialogState();
}

class _StepDialogState extends State<_StepDialog> {
  MacroStepType _type = MacroStepType.tap;
  late final TextEditingController _xCtrl;
  late final TextEditingController _yCtrl;
  late final TextEditingController _x2Ctrl;
  late final TextEditingController _y2Ctrl;
  final _durCtrl = TextEditingController(text: '300');
  final _keyCtrl = TextEditingController(text: '4');
  final _txtCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _xCtrl = TextEditingController(text: widget.defaultX.toString());
    _yCtrl = TextEditingController(text: widget.defaultY.toString());
    _x2Ctrl = TextEditingController(text: widget.defaultX.toString());
    _y2Ctrl = TextEditingController(
      text: (widget.defaultY - 400).clamp(0, 10000).toString(),
    );
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    _x2Ctrl.dispose();
    _y2Ctrl.dispose();
    _durCtrl.dispose();
    _keyCtrl.dispose();
    _txtCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needsCoords = _type == MacroStepType.tap ||
        _type == MacroStepType.doubleTap ||
        _type == MacroStepType.longPress ||
        _type == MacroStepType.swipe;
    final needsEndCoords = _type == MacroStepType.swipe;
    final needsDuration = _type == MacroStepType.longPress ||
        _type == MacroStepType.swipe ||
        _type == MacroStepType.delay;

    return AlertDialog(
      title: const Text('إضافة خطوة'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<MacroStepType>(
              initialValue: _type,
              decoration: const InputDecoration(
                labelText: 'نوع الخطوة',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: MacroStepType.values
                  .map(
                    (t) => DropdownMenuItem(value: t, child: Text(t.labelAr)),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _type = v);
              },
            ),
            const SizedBox(height: 10),
            if (needsCoords)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _xCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'X',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _yCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Y',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            if (needsEndCoords) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _x2Ctrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'X2',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _y2Ctrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Y2',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (needsDuration) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _durCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'المدة (ms)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            if (_type == MacroStepType.keyEvent) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _keyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'KeyCode (مثال: 4 رجوع، 3 رئيسية)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            if (_type == MacroStepType.text) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _txtCtrl,
                decoration: const InputDecoration(
                  labelText: 'النص',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () {
            final step = MacroStep(
              id: DateTime.now().microsecondsSinceEpoch.toString(),
              type: _type,
              x: int.tryParse(_xCtrl.text.trim()) ?? widget.defaultX,
              y: int.tryParse(_yCtrl.text.trim()) ?? widget.defaultY,
              x2: int.tryParse(_x2Ctrl.text.trim()) ?? widget.defaultX,
              y2: int.tryParse(_y2Ctrl.text.trim()) ?? widget.defaultY,
              durationMs: int.tryParse(_durCtrl.text.trim()) ?? 300,
              keyCode: int.tryParse(_keyCtrl.text.trim()) ?? 4,
              text: _txtCtrl.text,
            );
            Navigator.pop(context, step);
          },
          child: const Text('إضافة'),
        ),
      ],
    );
  }
}
