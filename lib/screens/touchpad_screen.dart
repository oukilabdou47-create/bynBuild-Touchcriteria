import 'package:flutter/material.dart';
import '../services/input_service.dart';

class TouchpadScreen extends StatefulWidget {
  final InputService inputService;

  const TouchpadScreen({super.key, required this.inputService});

  @override
  State<TouchpadScreen> createState() => _TouchpadScreenState();
}

class _TouchpadScreenState extends State<TouchpadScreen> {
  double _cursorX = 0.5;
  double _cursorY = 0.5;
  double _sensitivity = 1.4;
  bool _directSwipeMode = false;
  Offset? _dragStartNorm;
  Offset? _dragCurrentNorm;
  DateTime? _dragStartTime;
  String _lastEvent = 'حرّك إصبعك داخل اللوحة';

  int get _pxX =>
      (_cursorX * widget.inputService.status.screenWidth).round().clamp(
            0,
            widget.inputService.status.screenWidth,
          );

  int get _pxY =>
      (_cursorY * widget.inputService.status.screenHeight).round().clamp(
            0,
            widget.inputService.status.screenHeight,
          );

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1200)),
    );
  }

  Future<void> _sendTap() async {
    final x = _pxX;
    final y = _pxY;
    final res = await widget.inputService.tap(x, y);
    setState(() => _lastEvent = res.ok ? 'نقر ($x, $y)' : 'خطأ: ${res.error}');
    if (!res.ok) _snack(res.error);
  }

  Future<void> _sendDoubleTap() async {
    final x = _pxX;
    final y = _pxY;
    final res = await widget.inputService.doubleTap(x, y);
    setState(
      () => _lastEvent = res.ok ? 'نقر مزدوج ($x, $y)' : 'خطأ: ${res.error}',
    );
  }

  Future<void> _sendLongPress() async {
    final x = _pxX;
    final y = _pxY;
    final res = await widget.inputService.longPress(x, y, durationMs: 700);
    setState(
      () => _lastEvent = res.ok ? 'ضغط مطول ($x, $y)' : 'خطأ: ${res.error}',
    );
  }

  Future<void> _sendScroll(int dy) async {
    final res = await widget.inputService.scroll(_pxX, _pxY, dy, durationMs: 220);
    setState(
      () => _lastEvent = res.ok
          ? (dy < 0 ? 'تمرير للأعلى' : 'تمرير للأسفل')
          : 'خطأ: ${res.error}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.inputService,
      builder: (context, _) {
        final scheme = Theme.of(context).colorScheme;
        final st = widget.inputService.status;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'الإحداثيات: ($_pxX, $_pxY) / ${st.screenWidth}×${st.screenHeight}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  FilterChip(
                    label: Text(_directSwipeMode ? 'وضع السحب المباشر' : 'وضع المؤشر'),
                    selected: _directSwipeMode,
                    onSelected: (v) => setState(() => _directSwipeMode = v),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final w = constraints.maxWidth;
                    final h = constraints.maxHeight;
                    return GestureDetector(
                      onTapUp: (_) => _sendTap(),
                      onDoubleTap: _sendDoubleTap,
                      onLongPress: _sendLongPress,
                      onPanStart: (details) {
                        final norm = Offset(
                          (details.localPosition.dx / w).clamp(0.0, 1.0),
                          (details.localPosition.dy / h).clamp(0.0, 1.0),
                        );
                        setState(() {
                          _dragStartNorm = norm;
                          _dragCurrentNorm = norm;
                          _dragStartTime = DateTime.now();
                          if (_directSwipeMode) {
                            _cursorX = norm.dx;
                            _cursorY = norm.dy;
                          }
                        });
                      },
                      onPanUpdate: (details) {
                        setState(() {
                          if (_directSwipeMode) {
                            final norm = Offset(
                              (details.localPosition.dx / w).clamp(0.0, 1.0),
                              (details.localPosition.dy / h).clamp(0.0, 1.0),
                            );
                            _dragCurrentNorm = norm;
                            _cursorX = norm.dx;
                            _cursorY = norm.dy;
                          } else {
                            _cursorX = (_cursorX +
                                    (details.delta.dx / w) * _sensitivity)
                                .clamp(0.0, 1.0);
                            _cursorY = (_cursorY +
                                    (details.delta.dy / h) * _sensitivity)
                                .clamp(0.0, 1.0);
                          }
                        });
                      },
                      onPanEnd: (_) async {
                        if (_directSwipeMode &&
                            _dragStartNorm != null &&
                            _dragCurrentNorm != null) {
                          final x1 =
                              (_dragStartNorm!.dx * st.screenWidth).round();
                          final y1 =
                              (_dragStartNorm!.dy * st.screenHeight).round();
                          final x2 =
                              (_dragCurrentNorm!.dx * st.screenWidth).round();
                          final y2 =
                              (_dragCurrentNorm!.dy * st.screenHeight).round();
                          final dt = DateTime.now()
                              .difference(_dragStartTime ?? DateTime.now())
                              .inMilliseconds
                              .clamp(120, 2000);
                          final res = await widget.inputService.swipe(
                            x1,
                            y1,
                            x2,
                            y2,
                            durationMs: dt,
                          );
                          setState(() {
                            _lastEvent = res.ok
                                ? 'سحب ($x1,$y1) ← ($x2,$y2)'
                                : 'خطأ: ${res.error}';
                          });
                        }
                        setState(() {
                          _dragStartNorm = null;
                          _dragCurrentNorm = null;
                        });
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: scheme.primary.withValues(alpha: 0.45),
                            width: 1.5,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Center(
                              child: Text(
                                _lastEvent,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.7),
                                ),
                              ),
                            ),
                            Positioned(
                              left: (_cursorX * w) - 14,
                              top: (_cursorY * h) - 14,
                              child: IgnorePointer(
                                child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: scheme.primary.withValues(alpha: 0.25),
                                    border: Border.all(
                                      color: scheme.primary,
                                      width: 2,
                                    ),
                                  ),
                                  child: Center(
                                    child: Container(
                                      width: 6,
                                      height: 6,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('الحساسية'),
                  Expanded(
                    child: Slider(
                      value: _sensitivity,
                      min: 0.5,
                      max: 3.0,
                      divisions: 10,
                      label: '${_sensitivity.toStringAsFixed(1)}×',
                      onChanged: (v) => setState(() => _sensitivity = v),
                    ),
                  ),
                  Text('${_sensitivity.toStringAsFixed(1)}×'),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _sendTap,
                      icon: const Icon(Icons.touch_app),
                      label: const Text('نقر'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _sendDoubleTap,
                      icon: const Icon(Icons.ads_click),
                      label: const Text('مزدوج'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _sendLongPress,
                      icon: const Icon(Icons.pan_tool_alt),
                      label: const Text('مطوّل'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _sendScroll(520),
                      icon: const Icon(Icons.arrow_upward),
                      label: const Text('تمرير أعلى'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _sendScroll(-520),
                      icon: const Icon(Icons.arrow_downward),
                      label: const Text('تمرير أسفل'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => widget.inputService.keyEvent(4),
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('رجوع'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
