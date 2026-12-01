import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Native "Order Verified" auto-clicker setup screen.
///
/// The native side (see native/ *.kt) runs an accessibility service + a
/// foreground poller. This screen only shows status and switches it on/off.
class AutoVerifyScreen extends StatefulWidget {
  const AutoVerifyScreen({super.key, required this.baseUrl});

  final String baseUrl;

  @override
  State<AutoVerifyScreen> createState() => _AutoVerifyScreenState();
}

class _AutoVerifyScreenState extends State<AutoVerifyScreen> with WidgetsBindingObserver {
  static const MethodChannel _channel = MethodChannel('app/verify');

  Map<String, dynamic> _status = <String, dynamic>{};
  final TextEditingController _order = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _order.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final res = await _channel.invokeMethod<Map<dynamic, dynamic>>('status');
      if (!mounted) return;
      setState(() => _status = Map<String, dynamic>.from(res ?? {}));
    } catch (e) {
      if (!mounted) return;
      setState(() => _message = 'Cannot read native status: $e');
    }
  }

  Future<void> _call(String method, {Map<String, dynamic>? args}) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final res = await _channel.invokeMethod<dynamic>(method, args);
      if (res is Map) {
        setState(() => _status = Map<String, dynamic>.from(res));
      }
    } on PlatformException catch (e) {
      setState(() => _message = e.message ?? e.code);
    } catch (e) {
      setState(() => _message = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
      _refresh();
    }
  }

  bool _flag(String key) => _status[key] == true;

  String _text(String key) {
    final value = _status[key];
    return value is String ? value : '';
  }

  List<String> get _logs {
    final value = _status['logs'];
    if (value is List) return value.map((e) => e.toString()).toList();
    return const <String>[];
  }

  @override
  Widget build(BuildContext context) {
    final accessibility = _flag('accessibility');
    final service = _flag('enabled');
    final cookie = _flag('cookie');
    final binance = _flag('binance');
    final battery = _flag('battery');
    final ready = accessibility && binance;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Binance Auto Verify'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _intro(ready),
            const SizedBox(height: 12),
            _statusCard(
              accessibility: accessibility,
              service: service,
              cookie: cookie,
              binance: binance,
              battery: battery,
            ),
            const SizedBox(height: 12),
            _setupCard(accessibility: accessibility, battery: battery),
            const SizedBox(height: 12),
            _switchCard(service: service, ready: ready),
            const SizedBox(height: 12),
            _testCard(),
            const SizedBox(height: 12),
            _logCard(),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _intro(bool ready) {
    return Card(
      color: const Color(0xFFEFF6FF),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bolt, color: Color(0xFF2563EB)),
                const SizedBox(width: 8),
                const Text(
                  'Press “Order Verified” automatically',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'When the shop queues an order, this phone opens the Binance app, '
              'presses “Order Verified” and then “Confirm”. You do not need to keep '
              'a PC on — just keep this phone connected to the internet.',
              style: TextStyle(fontSize: 13, height: 1.35),
            ),
            if (!ready) ...[
              const SizedBox(height: 8),
              const Text(
                'Finish the two setup steps below to switch it on.',
                style: TextStyle(fontSize: 12, color: Color(0xFFB45309)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusCard({
    required bool accessibility,
    required bool service,
    required bool cookie,
    required bool binance,
    required bool battery,
  }) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            _statusRow('Accessibility service', accessibility, 'Needed to press the button'),
            _statusRow('Binance app installed', binance, 'com.binance.dev'),
            _statusRow('Shop session', cookie, 'Login in the app first'),
            _statusRow('Battery optimisation off', battery, 'Recommended for 24/7'),
            _statusRow('Auto verify running', service, 'Background service'),
            if (_text('lastResult').isNotEmpty) ...[
              const Divider(height: 20),
              _infoRow('Last result', _text('lastResult')),
            ],
            if (_text('current').isNotEmpty) _infoRow('Current order', _text('current')),
          ],
        ),
      ),
    );
  }

  Widget _statusRow(String label, bool ok, String hint) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            ok ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 20,
            color: ok ? const Color(0xFF16A34A) : Colors.grey,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                Text(hint, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _setupCard({required bool accessibility, required bool battery}) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('1. Permissions', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            _actionTile(
              icon: Icons.accessibility_new,
              title: accessibility ? 'Accessibility is on' : 'Turn on Accessibility',
              subtitle: accessibility
                  ? 'Tap to review in Android settings'
                  : 'Settings → Installed apps → Exchange → Accessibility → Exchange Auto Verify',
              done: accessibility,
              onTap: () => _call('accessibilitySettings'),
            ),
            const SizedBox(height: 8),
            _actionTile(
              icon: Icons.battery_saver,
              title: battery ? 'Battery optimisation is off' : 'Allow background running',
              subtitle: 'Keeps the service alive when the screen is off',
              done: battery,
              onTap: () => _call('batterySettings'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool done,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _busy ? null : onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, color: const Color(0xFF2563EB)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(subtitle, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
                ],
              ),
            ),
            Icon(done ? Icons.chevron_right : Icons.arrow_forward_ios,
                size: done ? 22.0 : 14.0, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  Widget _switchCard({required bool service, required bool ready}) {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('2. Start the service', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(
              service
                  ? 'Running. Keep the phone charged and online.'
                  : 'Stopped. Start it after both permissions above are green.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _call('start', args: {'baseUrl': widget.baseUrl}),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(service ? 'Restart' : 'Start'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy || !service ? null : () => _call('stop'),
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  ),
                ),
              ],
            ),
            if (!ready) ...[
              const SizedBox(height: 8),
              Text(
                'Accessibility and the Binance app must be ready first.',
                style: TextStyle(fontSize: 11, color: Colors.orange.shade800),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _testCard() {
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Test with one order', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Paste a Binance order number. The app opens that order and tries to '
              'press Order Verified → Confirm, then reports what it saw.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _order,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      hintText: 'Order number',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          final order = _order.text.trim();
                          if (order.isEmpty) {
                            setState(() => _message = 'Enter an order number first.');
                            return;
                          }
                          _call('test', args: {'order': order});
                        },
                  child: const Text('Run test'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _logCard() {
    final logs = _logs;
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Activity log', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                TextButton(
                  onPressed: _busy ? null : () => _call('clearLogs'),
                  child: const Text('Clear'),
                ),
              ],
            ),
            if (logs.isEmpty)
              Text('Nothing yet.', style: TextStyle(fontSize: 12, color: Colors.grey.shade600))
            else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: SelectableText(
                  logs.join('\n'),
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    height: 1.45,
                    color: Color(0xFFE2E8F0),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
