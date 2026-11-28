import 'package:flutter/material.dart';

/// Demo entry only. No real authentication or credentials.
class DemoLoginScreen extends StatelessWidget {
  const DemoLoginScreen({super.key, required this.onEnter});

  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.home_outlined,
                    size: 64,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'AI Smart Home',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text('Demo sign-in', textAlign: TextAlign.center),
                  const SizedBox(height: 4),
                  const Text(
                    'No live devices or real account.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  FilledButton(
                    key: const Key('enter-demo'),
                    onPressed: onEnter,
                    child: const Text('Enter demo'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
