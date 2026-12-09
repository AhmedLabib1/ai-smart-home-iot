import 'package:flutter/material.dart';

import '../../data/mock_repositories/demo_auth_service.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/firebase_session.dart';
import '../widgets/home_widgets.dart';

class DemoLoginScreen extends StatefulWidget {
  const DemoLoginScreen({
    super.key,
    required this.auth,
    required this.onEnter,
    this.onEnterDemo,
    this.firebaseEnvironment,
    this.startupIssue,
  });
  final AuthService auth;
  final ValueChanged<String> onEnter;
  final VoidCallback? onEnterDemo;
  final FirebaseEnvironment? firebaseEnvironment;
  final String? startupIssue;
  @override
  State<DemoLoginScreen> createState() => _DemoLoginScreenState();
}

class _DemoLoginScreenState extends State<DemoLoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _signingIn = false;
  String? _error;

  Future<void> _login() async {
    if (_signingIn || !_form.currentState!.validate()) return;
    setState(() => _signingIn = true);
    try {
      final email = await widget.auth.signIn(
        _email.text.trim(),
        _password.text,
      );
      if (!mounted) return;
      if (email != null) {
        widget.onEnter(email);
      } else {
        setState(
          () => _error = switch (widget.firebaseEnvironment) {
            FirebaseEnvironment.cloud => 'Check your email and password.',
            FirebaseEnvironment.emulator =>
              'Those details do not match a Firebase Emulator account.',
            null => 'Those details do not match the local demo account.',
          },
        );
      }
    } on HomeAccessDenied {
      if (mounted) {
        setState(() => _error = 'This account is not approved for this home.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = switch (widget.firebaseEnvironment) {
            FirebaseEnvironment.cloud =>
              'Could not sign in to Firebase. Check the connection and try again.',
            FirebaseEnvironment.emulator =>
              'Could not sign in. Check that the Firebase Auth Emulator is running.',
            null => 'Sign-in is unavailable. Try again.',
          },
        );
      }
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final usingFirebase = widget.firebaseEnvironment != null;
    return Scaffold(
      appBar: AppBar(toolbarHeight: 0),
      body: SafeArea(
        child: AtriumPage(
          maxWidth: 440,
          top: 12,
          children: [
            const BrandRow(),
            const SizedBox(height: 12),
            const PhotoHero(
              photo: 'living_room',
              height: 270,
              alignment: Alignment(0, .08),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow('YOUR SPACE, SIMPLIFIED', onPhoto: true),
                  SizedBox(height: 5),
                  PhotoTitle('Home feels\ndifferent here.', size: 37),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Intro('Welcome home.', switch (widget.firebaseEnvironment) {
              FirebaseEnvironment.cloud =>
                'Sign in with your Atrium team account.',
              FirebaseEnvironment.emulator =>
                'Sign in with an account from the local Firebase Emulator.',
              null => 'Sign in to manage your home in one place.',
            }),
            if (widget.startupIssue case final issue?) ...[
              FeedbackPanel(icon: Icons.info_outline, title: issue),
              const SizedBox(height: 12),
            ],
            AutofillGroup(
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Email address', style: theme.textTheme.labelMedium),
                    const SizedBox(height: 5),
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(
                        hintText: switch (widget.firebaseEnvironment) {
                          FirebaseEnvironment.cloud => 'Your team email',
                          FirebaseEnvironment.emulator => 'Your emulator email',
                          null => DemoAuthService.email,
                        },
                        prefixIcon: const Icon(
                          Icons.mail_outline_rounded,
                          size: 19,
                        ),
                      ),
                      validator: (value) =>
                          RegExp(
                            r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                          ).hasMatch(value?.trim() ?? '')
                          ? null
                          : 'Enter a valid email address.',
                    ),
                    const SizedBox(height: 12),
                    Text('Password', style: theme.textTheme.labelMedium),
                    const SizedBox(height: 5),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: 'Enter your password',
                        prefixIcon: const Icon(
                          Icons.lock_outline_rounded,
                          size: 19,
                        ),
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                          ),
                        ),
                      ),
                      validator: (value) {
                        if (usingFirebase) {
                          return value == null || value.isEmpty
                              ? 'Enter your password.'
                              : null;
                        }
                        return (value?.length ?? 0) < 8
                            ? 'Enter at least 8 characters.'
                            : null;
                      },
                      onFieldSubmitted: (_) => _login(),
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
                    FilledButton.icon(
                      onPressed: _signingIn ? null : _login,
                      icon: const Icon(Icons.chevron_right_rounded, size: 19),
                      label: Text(_signingIn ? 'Signing in…' : 'Sign in'),
                    ),
                    const SizedBox(height: 9),
                    OutlinedButton(
                      onPressed: _signingIn
                          ? null
                          : widget.onEnterDemo ??
                                () => widget.onEnter(DemoAuthService.email),
                      child: const Text('Enter demo'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      usingFirebase
                          ? 'Enter demo opens the offline simulator.'
                          : 'Local demo · no real account security',
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                    if (!usingFirebase)
                      Text(
                        'Demo credentials · ${DemoAuthService.email} · ${DemoAuthService.password}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                        ),
                        textAlign: TextAlign.center,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
