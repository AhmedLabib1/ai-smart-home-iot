import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Phase V1: verify the pinned models on the actual Android CPU.
/// No camera access, biometric storage, Firebase writes or door control.
class FaceLabScreen extends StatefulWidget {
  const FaceLabScreen({super.key});

  @override
  State<FaceLabScreen> createState() => _FaceLabScreenState();
}

class _FaceLabScreenState extends State<FaceLabScreen> {
  static const _channel = MethodChannel('atrium/face_lab');
  bool _running = false;
  String? _error;
  Map<String, dynamic>? _report;

  Future<void> _run() async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _report = null;
    });
    try {
      final report = await _channel.invokeMapMethod<String, dynamic>('benchmark');
      if (!mounted) return;
      setState(() {
        _report = report;
        _error = report == null ? 'No benchmark results returned.' : null;
      });
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Benchmark failed.');
    } on MissingPluginException {
      if (mounted) {
        setState(() => _error = 'Rebuild the Android app to install the native runtime.');
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String _number(Object? value) =>
      value is num ? value.toStringAsFixed(2) : '—';

  @override
  Widget build(BuildContext context) {
    final report = _report;
    final rows = (report?['rows'] as List?) ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Face Recognition Lab')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('On-device CPU benchmark', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('YuNet · SFace\n'
                'FP32 models · 4 threads · 5 warmups + 20 timed runs per configuration.\n\n'
                'Synthetic tensors only. No camera, face data or door commands. '
                'XNNPACK may use the regular CPU provider for unsupported operators.'),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _running ? null : _run,
              icon: const Icon(Icons.speed),
              label: Text(_running ? 'Running…' : 'Run CPU benchmark'),
            ),
            if (_running) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('Loading models and measuring inference. Keep this screen open.'),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (report != null) ...[
              const SizedBox(height: 20),
              SelectableText('${report['device']}\n'
                  'ONNX Runtime ${report['runtime']}\n'
                  'ABI: ${report['abi']}\n'
                  'Available providers: ${report['providers']}'),
              const SizedBox(height: 12),
              for (final item in rows)
                if (item is Map)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${item['model']} · ${item['provider']}',
                              style: Theme.of(context).textTheme.titleMedium),
                          if (item['error'] != null)
                            SelectableText('Not measured: ${item['error']}')
                          else ...[
                            Text('Median: ${_number(item['medianMs'])} ms'),
                            Text('P95: ${_number(item['p95Ms'])} ms'),
                            Text('Session creation: ${_number(item['loadMs'])} ms'),
                            Text('App PSS: ${_number(item['pssMb'])} MB'),
                            Text('Input: ${item['input']}'),
                          ],
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 8),
              const Text('Times exclude camera, preprocessing and postprocessing. '
                  'PSS is process memory, not a model-only or peak measurement.'),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: report.toString()));
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Benchmark copied.')),
                  );
                },
                icon: const Icon(Icons.copy),
                label: const Text('Copy benchmark results'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
