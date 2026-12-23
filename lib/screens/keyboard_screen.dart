import 'package:flutter/material.dart';
import '../services/input_service.dart';

class KeyboardScreen extends StatefulWidget {
  final InputService inputService;

  const KeyboardScreen({super.key, required this.inputService});

  @override
  State<KeyboardScreen> createState() => _KeyboardScreenState();
}

class _KeyboardScreenState extends State<KeyboardScreen> {
  final _textCtrl = TextEditingController();
  final _keyCodeCtrl = TextEditingController(text: '4');

  @override
  void dispose() {
    _textCtrl.dispose();
    _keyCodeCtrl.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(milliseconds: 1400)),
    );
  }

  Future<void> _sendKey(int code, String label) async {
    final res = await widget.inputService.keyEvent(code);
    if (!res.ok) _snack('فشل $label: ${res.error}');
  }

  Future<void> _sendCombo(List<int> keys, String label) async {
    final res = await widget.inputService.keyCombo(keys);
    _snack(res.ok ? 'تم إرسال $label' : 'فشل $label: ${res.error}');
  }

  Future<void> _sendText() async {
    final text = _textCtrl.text;
    if (text.isEmpty) return;
    final res = await widget.inputService.sendText(text);
    _snack(res.ok ? 'تم إرسال النص' : 'فشل: ${res.error}');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Card(
          elevation: 0,
          color: scheme.surfaceContainer,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'إرسال نص إلى الهاتف',
                  style: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(
                  'يدعم أمر input text في أندرويد الأحرف الإنجليزية والأرقام والرموز القياسية.',
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _textCtrl,
                        decoration: const InputDecoration(
                          hintText: 'اكتب نصاً للإرسال...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _sendText(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: _sendText,
                      icon: const Icon(Icons.send),
                      label: const Text('إرسال'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('أزرار النظام', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _keyBtn(Icons.arrow_back, 'رجوع', () => _sendKey(4, 'رجوع')),
            _keyBtn(Icons.home, 'الرئيسية', () => _sendKey(3, 'الرئيسية')),
            _keyBtn(Icons.apps, 'الأخيرة', () => _sendKey(187, 'الأخيرة')),
            _keyBtn(
              Icons.notifications,
              'الإشعارات',
              () => widget.inputService.expandNotifications(),
            ),
            _keyBtn(
              Icons.tune,
              'الإعدادات السريعة',
              () => widget.inputService.expandQuickSettings(),
            ),
            _keyBtn(Icons.power_settings_new, 'الطاقة', () => _sendKey(26, 'الطاقة')),
            _keyBtn(Icons.volume_up, 'صوت +', () => _sendKey(24, 'صوت +')),
            _keyBtn(Icons.volume_down, 'صوت -', () => _sendKey(25, 'صوت -')),
            _keyBtn(Icons.volume_off, 'كتم', () => _sendKey(164, 'كتم')),
            _keyBtn(Icons.play_arrow, 'تشغيل/إيقاف', () => _sendKey(85, 'تشغيل')),
          ],
        ),
        const SizedBox(height: 16),
        Text('أسهم التنقل (D-Pad)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Center(
          child: SizedBox(
            width: 240,
            child: Column(
              children: [
                FilledButton.tonal(
                  onPressed: () => _sendKey(19, 'أعلى'),
                  child: const Icon(Icons.keyboard_arrow_up),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    FilledButton.tonal(
                      onPressed: () => _sendKey(22, 'يمين'),
                      child: const Icon(Icons.keyboard_arrow_right),
                    ),
                    FilledButton(
                      onPressed: () => _sendKey(66, 'Enter'),
                      child: const Text('OK'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => _sendKey(21, 'يسار'),
                      child: const Icon(Icons.keyboard_arrow_left),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FilledButton.tonal(
                  onPressed: () => _sendKey(20, 'أسفل'),
                  child: const Icon(Icons.keyboard_arrow_down),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text('مفاتيح التحرير والاختصارات',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _keyBtn(Icons.keyboard_return, 'Enter', () => _sendKey(66, 'Enter')),
            _keyBtn(Icons.space_bar, 'Space', () => _sendKey(62, 'Space')),
            _keyBtn(Icons.backspace, 'حذف', () => _sendKey(67, 'حذف')),
            _keyBtn(Icons.keyboard_tab, 'Tab', () => _sendKey(61, 'Tab')),
            _keyBtn(Icons.close, 'Esc', () => _sendKey(111, 'Esc')),
            _keyBtn(Icons.select_all, 'Ctrl+A', () => _sendCombo([113, 29], 'Ctrl+A')),
            _keyBtn(Icons.copy, 'Ctrl+C', () => _sendCombo([113, 31], 'Ctrl+C')),
            _keyBtn(Icons.paste, 'Ctrl+V', () => _sendCombo([113, 50], 'Ctrl+V')),
            _keyBtn(Icons.undo, 'Ctrl+Z', () => _sendCombo([113, 54], 'Ctrl+Z')),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _keyCodeCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'KeyCode مخصص',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: () {
                final code = int.tryParse(_keyCodeCtrl.text.trim());
                if (code != null) {
                  _sendKey(code, 'Key $code');
                }
              },
              icon: const Icon(Icons.keyboard),
              label: const Text('إرسال'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _keyBtn(IconData icon, String label, VoidCallback onTap) {
    return FilledButton.tonalIcon(
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      label: Text(label),
    );
  }
}
