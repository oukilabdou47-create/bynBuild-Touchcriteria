import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/backend_models.dart';
import '../services/input_service.dart';

class ConnectionScreen extends StatefulWidget {
  final InputService inputService;

  const ConnectionScreen({super.key, required this.inputService});

  @override
  State<ConnectionScreen> createState() => _ConnectionScreenState();
}

class _ConnectionScreenState extends State<ConnectionScreen> {
  final _bridgeUrlCtrl = TextEditingController();
  final _bridgeTokenCtrl = TextEditingController();
  final _serverPortCtrl = TextEditingController(text: '8080');
  bool _syncedControllers = false;
  bool _pinging = false;

  @override
  void dispose() {
    _bridgeUrlCtrl.dispose();
    _bridgeTokenCtrl.dispose();
    _serverPortCtrl.dispose();
    super.dispose();
  }

  void _syncBridgeFields(EnvironmentStatus status) {
    if (!_syncedControllers && status.bridgeConfig.url.isNotEmpty) {
      _bridgeUrlCtrl.text = status.bridgeConfig.url;
      _bridgeTokenCtrl.text = status.bridgeConfig.token;
      _syncedControllers = true;
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    _snack('تم نسخ $label');
  }

  Future<void> _saveAndPingBridge() async {
    setState(() => _pinging = true);
    final url = _bridgeUrlCtrl.text.trim();
    final token = _bridgeTokenCtrl.text.trim();
    await widget.inputService.configureBridge(url, token);
    final res = await widget.inputService.pingBridge(url: url, token: token);
    if (mounted) {
      setState(() => _pinging = false);
      _snack(
        res.ok
            ? 'اتصل الجسر بنجاح (${res.latencyMs}ms)${res.device.isNotEmpty ? ' · ${res.device}' : ''}'
            : 'فشل الاتصال: ${res.error}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.inputService,
      builder: (context, _) {
        final svc = widget.inputService;
        final st = svc.status;
        _syncBridgeFields(st);
        final scheme = Theme.of(context).colorScheme;
        final ready = svc.isReady;

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            _StatusBanner(
              ready: ready,
              busy: svc.busy,
              title: svc.activeModeSummary,
              subtitle:
                  'الشاشة: ${st.screenWidth}×${st.screenHeight} · ${svc.lastLog}',
              onRefresh: svc.detectEnvironment,
            ),
            const SizedBox(height: 16),
            Text(
              'وضع الاتصال والتنفيذ',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ConnectionMode.values.map((mode) {
                final selected = st.activeMode == mode;
                return ChoiceChip(
                  label: Text(mode.labelAr),
                  selected: selected,
                  onSelected: (_) => svc.setMode(mode),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            _SectionCard(
              icon: Icons.security,
              title: 'Root (صلاحية الروت)',
              badge: st.rootAvailable ? 'متاح' : 'غير متاح',
              badgeColor: st.rootAvailable ? Colors.green : Colors.grey,
              children: [
                Text(
                  st.rootAvailable
                      ? 'تم اكتشاف صلاحية Root بنجاح (uid=0). يمكنك استخدام وضع Root أو التلقائي مباشرة.'
                      : 'لا توجد صلاحية Root على هذا الجهاز. استخدم Shizuku أو اللاسلكي أو جسر البيسي.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.tonalIcon(
                    onPressed: st.rootAvailable
                        ? () => svc.setMode(ConnectionMode.root)
                        : svc.detectEnvironment,
                    icon: Icon(st.rootAvailable ? Icons.check : Icons.refresh),
                    label: Text(
                      st.rootAvailable ? 'تفعيل وضع Root' : 'إعادة فحص Root',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SectionCard(
              icon: Icons.developer_mode,
              title: 'Shizuku (بدون روت)',
              badge: st.shizukuRunning && st.shizukuGranted
                  ? 'جاهز'
                  : st.shizukuRunning
                      ? 'بانتظار الإذن'
                      : 'متوقف',
              badgeColor: st.shizukuRunning && st.shizukuGranted
                  ? Colors.green
                  : st.shizukuRunning
                      ? Colors.orange
                      : Colors.grey,
              children: [
                Text(
                  st.shizukuRunning && st.shizukuGranted
                      ? 'خدمة Shizuku تعمل ومصرح لها بتنفيذ أوامر اللمس والمفاتيح.'
                      : st.shizukuRunning
                          ? 'Shizuku يعمل الآن، اضغط لطلب الإذن.'
                          : st.shizukuInstalled
                              ? 'تطبيق Shizuku مثبّت لكنه متوقف. افتحه وابدأ التشغيل عبر تصحيح الأخطاء اللاسلكي.'
                              : 'تطبيق Shizuku غير مثبّت. يمكنك استخدام اللاسلكي أو جسر البيسي بدلاً منه.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (st.shizukuInstalled)
                      OutlinedButton.icon(
                        onPressed: () async {
                          final ok = await svc.openShizukuApp();
                          if (!ok) _snack('تعذّر فتح تطبيق Shizuku');
                        },
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('فتح Shizuku'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await svc.requestShizukuPermission();
                        await svc.detectEnvironment();
                      },
                      icon: const Icon(Icons.verified_user),
                      label: const Text('طلب الإذن / تحديث'),
                    ),
                    if (st.shizukuRunning && st.shizukuGranted)
                      FilledButton.icon(
                        onPressed: () => svc.setMode(ConnectionMode.shizuku),
                        icon: const Icon(Icons.bolt),
                        label: const Text('استخدام Shizuku'),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SectionCard(
              icon: Icons.wifi,
              title: 'الوضع اللاسلكي (Wi-Fi / Wireless ADB)',
              badge: st.server.running ? 'الخادم يعمل' : 'متوقف',
              badgeColor: st.server.running ? Colors.green : Colors.blueGrey,
              children: [
                Text(
                  'شغّل خادم الهاتف للتحكم به لاسلكياً من أي متصفح كمبيوتر أو هاتف آخر على نفس شبكة Wi-Fi (يتطلب Root أو Shizuku للتنفيذ المحلي).',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _serverPortCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'المنفذ',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () async {
                          if (st.server.running) {
                            await svc.stopServer();
                          } else {
                            final port =
                                int.tryParse(_serverPortCtrl.text.trim()) ??
                                    8080;
                            final ok = await svc.startServer(port: port);
                            _snack(
                              ok
                                  ? 'تم تشغيل خادم التحكم اللاسلكي'
                                  : svc.lastLog,
                            );
                          }
                        },
                        icon: Icon(
                          st.server.running ? Icons.stop : Icons.play_arrow,
                        ),
                        label: Text(
                          st.server.running ? 'إيقاف الخادم' : 'تشغيل الخادم',
                        ),
                      ),
                    ),
                  ],
                ),
                if (st.server.running) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                'PIN: ${st.server.pin}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  letterSpacing: 2,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'نسخ PIN',
                              onPressed: () => _copy(st.server.pin, 'PIN'),
                              icon: const Icon(Icons.copy, size: 18),
                            ),
                            IconButton(
                              tooltip: 'توليد رمز جديد',
                              onPressed: svc.regeneratePin,
                              icon: const Icon(Icons.refresh, size: 18),
                            ),
                          ],
                        ),
                        if (st.server.localIps.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          ...st.server.localIps.map((ip) {
                            final url = 'http://$ip:${st.server.port}';
                            return Row(
                              children: [
                                Expanded(
                                  child: SelectableText(
                                    url,
                                    style: TextStyle(color: scheme.primary),
                                  ),
                                ),
                                IconButton(
                                  onPressed: () => _copy(url, 'الرابط'),
                                  icon: const Icon(Icons.copy, size: 16),
                                ),
                              ],
                            );
                          }),
                        ],
                        Text(
                          'الطلبات المنفذة: ${st.server.handledRequests}${st.server.lastClient.isNotEmpty ? ' · آخر جهاز: ${st.server.lastClient}' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _CopyableCommand(
                  label: 'أمر تفعيل ADB اللاسلكي (من الكمبيوتر):',
                  command: 'adb tcpip 5555 && adb connect ${st.localIps.isNotEmpty ? st.localIps.first : 'PHONE_IP'}:5555',
                  onCopy: () => _copy(
                    'adb tcpip 5555 && adb connect ${st.localIps.isNotEmpty ? st.localIps.first : 'PHONE_IP'}:5555',
                    'أمر ADB',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SectionCard(
              icon: Icons.computer,
              title: 'البيسي وجسر ADB (USB أو Wi-Fi)',
              badge: svc.bridgeConnected ? 'متصل' : 'غير متصل',
              badgeColor: svc.bridgeConnected ? Colors.green : Colors.blueGrey,
              children: [
                Text(
                  'يعمل حتى بدون Root أو Shizuku! شغّل السكربت pc_bridge/bridge.py على الكمبيوتر ثم اضبط الرابط والرمز أدناه.',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _bridgeUrlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رابط الجسر (مثال: http://127.0.0.1:8765)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.link),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _bridgeTokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'رمز المصادقة (Token)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.key),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _pinging ? null : _saveAndPingBridge,
                      icon: _pinging
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cable),
                      label: const Text('حفظ واختبار الاتصال'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        _bridgeUrlCtrl.text = 'http://127.0.0.1:8765';
                        _snack('تم ضبط رابط USB (تأكد من تشغيل adb reverse)');
                      },
                      icon: const Icon(Icons.usb),
                      label: const Text('رابط USB'),
                    ),
                    if (svc.bridgeConnected)
                      FilledButton.tonal(
                        onPressed: () => svc.setMode(ConnectionMode.pc),
                        child: const Text('تفعيل وضع البيسي'),
                      ),
                  ],
                ),
                if (svc.lastBridgePing != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    svc.lastBridgePing!.ok
                        ? 'متصل · زمن الاستجابة: ${svc.lastBridgePing!.latencyMs}ms · الجهاز: ${svc.lastBridgePing!.device}'
                        : 'آخر خطأ: ${svc.lastBridgePing!.error}',
                    style: TextStyle(
                      fontSize: 12,
                      color: svc.lastBridgePing!.ok ? Colors.green : Colors.orange,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                _CopyableCommand(
                  label: 'ربط USB من الكمبيوتر:',
                  command: 'adb reverse tcp:8765 tcp:8765 && python pc_bridge/bridge.py',
                  onCopy: () => _copy(
                    'adb reverse tcp:8765 tcp:8765 && python pc_bridge/bridge.py',
                    'أمر تشغيل الجسر',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SectionCard(
              icon: Icons.picture_in_picture_alt,
              title: 'الأزرار العائمة فوق التطبيقات',
              badge: st.overlayRunning ? 'نشط' : 'مغلق',
              badgeColor: st.overlayRunning ? Colors.green : Colors.grey,
              children: [
                Text(
                  'يعرض شريط تحكم صغير عائم وقابل للسحب فوق أي تطبيق أو لعبة (رجوع، الرئيسية، العودة للتطبيق).',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!st.canDrawOverlays)
                      OutlinedButton.icon(
                        onPressed: () async {
                          await svc.requestOverlayPermission();
                          _snack('امنح إذن العرض فوق التطبيقات ثم عد للتطبيق');
                        },
                        icon: const Icon(Icons.settings),
                        label: const Text('منح الإذن'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final res = await svc.toggleOverlay(!st.overlayRunning);
                        if (res['needsPermission'] == true) {
                          _snack('يجب منح إذن العرض فوق التطبيقات أولاً');
                        }
                      },
                      icon: Icon(
                        st.overlayRunning ? Icons.close : Icons.layers,
                      ),
                      label: Text(
                        st.overlayRunning ? 'إيقاف الزر العائم' : 'تشغيل الزر العائم',
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            _SectionCard(
              icon: Icons.science,
              title: 'اختبارات سريعة',
              badge: ready ? 'جاهز' : 'معطل',
              badgeColor: ready ? Colors.green : Colors.orange,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: ready
                          ? () async {
                              final r = await svc.tap(
                                st.screenWidth ~/ 2,
                                st.screenHeight ~/ 2,
                              );
                              _snack(r.ok ? 'تم النقر بالمنتصف (${r.latencyMs}ms)' : 'فشل: ${r.error}');
                            }
                          : null,
                      icon: const Icon(Icons.touch_app),
                      label: const Text('نقر بالمنتصف'),
                    ),
                    FilledButton.icon(
                      onPressed: ready
                          ? () async {
                              final x = st.screenWidth ~/ 2;
                              final r = await svc.swipe(
                                x,
                                (st.screenHeight * 0.72).round(),
                                x,
                                (st.screenHeight * 0.28).round(),
                                durationMs: 300,
                              );
                              _snack(r.ok ? 'تم التمرير (${r.latencyMs}ms)' : 'فشل: ${r.error}');
                            }
                          : null,
                      icon: const Icon(Icons.swipe),
                      label: const Text('اختبار التمرير'),
                    ),
                    FilledButton.icon(
                      onPressed: ready
                          ? () async {
                              final r = await svc.keyEvent(4);
                              _snack(r.ok ? 'تم إرسال زر الرجوع' : 'فشل: ${r.error}');
                            }
                          : null,
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('زر الرجوع'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final bool ready;
  final bool busy;
  final String title;
  final String subtitle;
  final VoidCallback onRefresh;

  const _StatusBanner({
    required this.ready,
    required this.busy,
    required this.title,
    required this.subtitle,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = ready ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.20),
            scheme.surfaceContainerHighest,
          ],
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(
            ready ? Icons.check_circle : Icons.warning_amber_rounded,
            size: 40,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'إعادة الفحص',
            onPressed: busy ? null : onRefresh,
            icon: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String badge;
  final Color badgeColor;
  final List<Widget> children;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.badge,
    required this.badgeColor,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context)
                        .textTheme
                        .titleSmall
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: badgeColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _CopyableCommand extends StatelessWidget {
  final String label;
  final String command;
  final VoidCallback onCopy;

  const _CopyableCommand({
    required this.label,
    required this.command,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 2),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    command,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'نسخ الأمر',
            onPressed: onCopy,
            icon: const Icon(Icons.copy, size: 18),
          ),
        ],
      ),
    );
  }
}
