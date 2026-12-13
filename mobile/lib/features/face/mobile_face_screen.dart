import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/firebase/firebase_home_repository.dart';

/// Debug-only hardware demo. A client face result is never trusted by Firebase.
const faceDemoUnlockEnabled = kDebugMode &&
    bool.fromEnvironment('ATRIUM_FACE_DEMO_UNLOCK', defaultValue: false);

bool get mobileFaceSupported =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

String? localFaceScope(HomeController home) {
  final repository = home.connectedHome;
  return repository is FirebaseHomeRepository ? repository.localFaceScope : null;
}

/// A positive local result must still be recent, scoped to the same account,
/// foreground, independently authorized and explicitly requested for demo use.
bool faceDemoMaySend({
  required bool enabled,
  required bool sameSession,
  required bool foreground,
  required bool canSend,
  required bool explicitUnlock,
  required Duration age,
  required Map<String, dynamic> result,
}) {
  final similarity = result['similarity'];
  final id = result['id'];
  return enabled && sameSession && foreground && canSend && explicitUnlock &&
      age < const Duration(seconds: 5) && !age.isNegative &&
      result['status'] == 'matched' && id is String && id.isNotEmpty &&
      similarity is num && similarity.isFinite && similarity >= 0.50 && similarity <= 1;
}

void openMobileFace(BuildContext context, HomeController home) {
  final scope = localFaceScope(home);
  if (!mobileFaceSupported || scope == null) {
    showMessage(context, 'Face recognition requires Android and a signed-in Firebase account.');
    return;
  }
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => MobileFaceScreen(home: home, scope: scope),
  ));
}

class MobileFaceScreen extends StatefulWidget {
  const MobileFaceScreen({super.key, required this.home, required this.scope});
  final HomeController home;
  final String scope;

  @override
  State<MobileFaceScreen> createState() => _MobileFaceScreenState();
}

class _MobileFaceScreenState extends State<MobileFaceScreen> {
  static const _channel = MethodChannel('atrium/mobile_face');
  List<Map<String, dynamic>> _people = const [];
  bool _busy = true;
  String _message = 'Loading local profiles…';
  bool _error = false;

  bool get _sameAccount => localFaceScope(widget.home) == widget.scope;
  Map<String, Object> get _args => {'scope': widget.scope};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _notice(String message, {bool error = false}) {
    if (!mounted) return;
    setState(() { _message = message; _error = error; });
  }

  Future<void> _refresh() async {
    final rows = await _channel.invokeListMethod<Object?>('list', _args);
    if (!mounted || !_sameAccount) return;
    setState(() {
      _people = (rows ?? const []).whereType<Map>().map(
        (row) => Map<String, dynamic>.from(row),
      ).toList();
    });
  }

  Future<void> _load() async {
    try {
      if (!_sameAccount) throw StateError('Account changed');
      await _refresh();
      _notice('Face templates stay encrypted on this phone.');
    } catch (_) {
      _notice('Could not read local profiles. Sign in again or delete local face data.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _enroll() async {
    if (_busy || !_sameAccount || !widget.home.isConnected) return;
    final name = await showDialog<String>(context: context, builder: (_) => const _EnrollmentDialog());
    if (!mounted || name == null || !_sameAccount || !widget.home.isConnected) return;
    setState(() => _busy = true);
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>('enroll', {
        ..._args, 'name': name, 'consent': true,
      });
      if (!mounted || !_sameAccount) return;
      _notice(result?['message'] as String? ?? 'Enrollment cancelled.', error: result?['status'] != 'enrolled');
      await _refresh();
    } on PlatformException catch (e) {
      _notice(e.message ?? 'Enrollment failed.', error: true);
    } catch (_) {
      _notice('Enrollment unavailable.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete([Map<String, dynamic>? person]) async {
    if (_busy || !_sameAccount) return;
    final approved = await confirm(context,
      title: person == null ? 'Delete all local face data?' : 'Revoke local face access?',
      detail: person == null ? 'Erase encrypted templates and their local encryption key.' : 'Remove ${person['name']} from recognition on this phone.',
      action: 'Delete',
    );
    if (!mounted || !approved || !_sameAccount) return;
    setState(() => _busy = true);
    try {
      await _channel.invokeMethod<void>(person == null ? 'clear' : 'remove', {
        ..._args, if (person != null) 'id': person['id'],
      });
      await _refresh();
      _notice('Local face data deleted.');
    } catch (_) {
      _notice('Could not delete local face data.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Face recognition')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.home,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Smart door · on-device AI', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('YuNet + SFace. Front camera, CPU inference and encrypted local templates. Face matching only: photos or screens may match. No anti-spoof protection.'),
            const SizedBox(height: 12),
            if (_busy) const LinearProgressIndicator(),
            Text(_message, style: TextStyle(color: _error ? Theme.of(context).colorScheme.error : null)),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy || !_sameAccount || !widget.home.isConnected ? null : _enroll,
              icon: const Icon(Icons.person_add_alt_1), label: const Text('Enroll a person'),
            ),
            const SizedBox(height: 12),
            const Text('To authorize an unlock, use Unlock on the Smart Door screen. Enrolled faces are checked locally on this phone.'),
            const SizedBox(height: 20),
            Text('Enrolled on this account and phone (${_people.length}/20)', style: Theme.of(context).textTheme.titleMedium),
            if (_people.isEmpty) const Text('No enrolled faces.'),
            for (final person in _people)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text('${person['name']}'),
                trailing: IconButton(tooltip: 'Revoke ${person['name']}', onPressed: _busy ? null : () => _delete(person), icon: const Icon(Icons.delete_outline)),
              ),
            const SizedBox(height: 12),
            TextButton(onPressed: _busy || !_sameAccount ? null : () => _delete(), child: const Text('Delete all local face data')),
            const SizedBox(height: 12),
            const Text('No photos, embeddings or match results are uploaded. Enrollment does not create a Firebase user or change account permissions. Delete profiles before lending or transferring this phone.'),
          ],
        ),
      ),
    ),
  );
}

class _EnrollmentDialog extends StatefulWidget {
  const _EnrollmentDialog();
  @override
  State<_EnrollmentDialog> createState() => _EnrollmentDialogState();
}

class _EnrollmentDialogState extends State<_EnrollmentDialog> {
  final _name = TextEditingController();
  bool _consent = false;
  @override
  void dispose() { _name.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Consent and enrollment'),
    content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('Use a consenting adult participant. A 128-number biometric template is saved only on this phone. You can revoke it later.'),
      TextField(controller: _name, maxLength: 40, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Name or demo alias')),
      CheckboxListTile(value: _consent, onChanged: (value) => setState(() => _consent = value ?? false), title: const Text('The participant consents to local biometric enrollment.')),
    ])),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: !_consent || _name.text.trim().isEmpty ? null : () => Navigator.pop(context, _name.text.trim()), child: const Text('Open camera')),
    ],
  );
}
