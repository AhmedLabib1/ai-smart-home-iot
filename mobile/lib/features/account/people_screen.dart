import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';
import '../../data/services/home_repository.dart';
import '../face/mobile_face_screen.dart';
import 'settings_screen.dart' show FieldLabel;

void openPeople(BuildContext context) {
  final home = HomeScope.of(context);
  if (home.usesFirebase && mobileFaceSupported && localFaceScope(home) != null) {
    openMobileFace(context, home);
    return;
  }
  final people = home.people;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => people == null
          ? Scaffold(
              appBar: pageBar(context, 'Authorized people'),
              body: const AtriumPage(
                children: [
                  FeedbackPanel(
                    icon: Icons.group_outlined,
                    title: 'Enrollment service unavailable',
                    detail:
                        'Door enrollment requires the home’s face-access service.',
                  ),
                ],
              ),
            )
          : PeopleScreen(repository: people),
    ),
  );
}

class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key, required this.repository});
  final PeopleRepository repository;
  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  late Future<List<AuthorizedPerson>> _people = widget.repository.listPeople();
  bool _busy = false;
  void _refresh() {
    final result = widget.repository.listPeople();
    setState(() {
      _people = result;
    });
  }

  Future<void> _add() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AddPersonScreen(repository: widget.repository),
      ),
    );
    if (mounted && added == true) _refresh();
  }

  Future<void> _remove(AuthorizedPerson person) async {
    if (!await confirm(
          context,
          title: 'Revoke access?',
          detail: 'Remove ${person.name} from the local demo access list.',
          action: 'Revoke',
        ) ||
        !mounted) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.repository.revokePerson(person.id);
      if (mounted) _refresh();
    } catch (_) {
      if (mounted) showMessage(context, 'Could not revoke access. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(
      context,
      'Authorized people',
      subtitle: 'Demo administrator',
    ),
    body: AtriumPage(
      children: [
        const Intro(
          'People with access',
          'Manage fictional demo profiles.',
          kicker: 'ACCESS MANAGEMENT',
        ),
        FutureBuilder<List<AuthorizedPerson>>(
          future: _people,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return FeedbackPanel(
                icon: Icons.error_outline,
                title: 'Access list unavailable',
                action: TextButton(
                  onPressed: _refresh,
                  child: const Text('Retry'),
                ),
              );
            }
            final list = snapshot.data ?? const [];
            if (list.isEmpty) {
              return const FeedbackPanel(
                icon: Icons.people_outline,
                title: 'No authorized people',
                detail: 'Add a fictional profile for the demo.',
              );
            }
            return TileGroup([
              for (final person in list)
                DetailTile(
                  icon: Icons.person_outline,
                  title: person.name,
                  subtitle:
                      '${person.role.label} · Enrolled ${MaterialLocalizations.of(context).formatShortDate(person.created)}',
                  trailing: PopupMenuButton<String>(
                    tooltip: 'Manage ${person.name}',
                    enabled: !_busy,
                    icon: const Icon(Icons.more_horiz_rounded),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'revoke',
                        child: Text('Revoke ${person.name}'),
                      ),
                    ],
                    onSelected: (_) => _remove(person),
                  ),
                ),
            ]);
          },
        ),
        const SizedBox(height: 11),
        FilledButton.icon(
          onPressed: _busy ? null : _add,
          icon: const Icon(Icons.add_rounded),
          label: const Text('Add person'),
        ),
        const SectionHeading('Privacy & consent'),
        const FeedbackPanel(
          icon: Icons.shield_outlined,
          title: 'Local mock records',
          detail:
              'Profiles contain fictional metadata only. Photos and biometric templates are outside this demo.',
        ),
        const SizedBox(height: 9),
        TileGroup([
          DetailTile(
            icon: Icons.info_outline,
            title: 'Enrollment policy',
            subtitle: 'Consent is required before adding a person',
            onTap: () => showDialog<void>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: const Text('Enrollment policy'),
                content: const Text(
                  'Use fictional names. Acknowledge consent before saving a demo profile. You can revoke profiles from the list.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          ),
        ]),
      ],
    ),
  );
}

class AddPersonScreen extends StatefulWidget {
  const AddPersonScreen({super.key, required this.repository});
  final PeopleRepository repository;
  @override
  State<AddPersonScreen> createState() => _AddPersonScreenState();
}

class _AddPersonScreenState extends State<AddPersonScreen> {
  final _name = TextEditingController();
  PersonRole _role = PersonRole.resident;
  bool _consent = false;
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.addPerson(_name.text, _role, consent: _consent);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FormatException
              ? error.message
              : 'Enrollment could not be saved.';
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, 'Add person', subtitle: 'Authorized people'),
    body: AtriumPage(
      children: [
        const Intro(
          'Invite a new person.',
          'Create a fictional profile for the demo.',
          kicker: 'DEMO ENROLLMENT',
        ),
        SurfacePanel(
          muted: true,
          child: Column(
            children: [
              Icon(
                Icons.person_outline_rounded,
                size: 54,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 5),
              Text(
                'Generic avatar',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const FieldLabel('Display name'),
        TextField(
          controller: _name,
          maxLength: 80,
          enabled: !_busy,
          decoration: const InputDecoration(
            hintText: 'Enter a fictional name',
            counterText: '',
            prefixIcon: Icon(Icons.person_outline),
          ),
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 10),
        const FieldLabel('Role'),
        DropdownButtonFormField<PersonRole>(
          initialValue: _role,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.groups_outlined),
          ),
          items: [
            for (final role in PersonRole.values)
              DropdownMenuItem(value: role, child: Text(role.label)),
          ],
          onChanged: _busy
              ? null
              : (value) {
                  if (value != null) setState(() => _role = value);
                },
        ),
        const SectionHeading('Consent'),
        TileGroup([
          DetailTile(
            icon: Icons.shield_outlined,
            title: 'Consent acknowledged',
            subtitle: 'I confirm this fictional profile is for the demo',
            trailing: Semantics(
              label: 'Consent acknowledged',
              child: Switch(
                value: _consent,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _consent = value),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 9),
        const FeedbackPanel(
          icon: Icons.no_photography_outlined,
          title: 'Face enrollment is unavailable',
          detail:
              'This demo saves profile metadata only. Camera capture and biometric storage are unavailable.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          FeedbackPanel(
            icon: Icons.error_outline,
            title: _error!,
            tone: Mood.danger,
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: !_consent || _busy || _name.text.trim().isEmpty
              ? null
              : _save,
          icon: const Icon(Icons.add_rounded),
          label: Text(_busy ? 'Saving…' : 'Add demo person'),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}
