import 'package:flutter/material.dart';

import '../../data/models/home_models.dart';
import '../state/home_controller.dart';
import '../theme/app_theme.dart';

enum Mood { neutral, good, warning, danger }

Color moodColor(BuildContext context, Mood tone) {
  final theme = Theme.of(context);
  return switch (tone) {
    Mood.neutral => theme.colorScheme.onSurfaceVariant,
    Mood.good =>
      theme.brightness == Brightness.dark
          ? const Color(0xFFA9C2A2)
          : const Color(0xFF52735B),
    Mood.warning => theme.colorScheme.primary,
    Mood.danger => theme.colorScheme.error,
  };
}

extension DeviceIcon on HomeDevice {
  IconData get icon => switch (this) {
    HomeDevice.door => Icons.door_front_door_outlined,
    HomeDevice.garage => Icons.directions_car_outlined,
    HomeDevice.lighting => Icons.lightbulb_outline_rounded,
    HomeDevice.climate => Icons.thermostat_rounded,
    HomeDevice.security => Icons.shield_outlined,
  };

  String get shortName => switch (this) {
    HomeDevice.door => 'Front door',
    HomeDevice.garage => 'Garage',
    HomeDevice.lighting => 'Lighting',
    HomeDevice.climate => 'Climate',
    HomeDevice.security => 'Security',
  };

  String? get photo => switch (this) {
    HomeDevice.door => 'entryway',
    HomeDevice.garage => 'garage',
    HomeDevice.lighting => 'lighting',
    _ => null,
  };
}

AppBar pageBar(
  BuildContext context,
  String title, {
  String? subtitle,
  Widget? action,
  bool back = true,
}) {
  return AppBar(
    automaticallyImplyLeading: false,
    leadingWidth: back ? 60 : 0,
    leading: back
        ? Padding(
            padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
            child: Center(
              child: RoundAction(
                icon: Icons.chevron_left_rounded,
                tooltip: 'Back',
                onPressed: () => Navigator.maybePop(context),
              ),
            ),
          )
        : null,
    titleSpacing: back ? 5 : 20,
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (subtitle != null)
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    ),
    actions: [
      if (action != null)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 20),
          child: Center(child: action),
        ),
    ],
  );
}

class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    icon: Icon(icon, size: 21),
    style: IconButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      minimumSize: const Size.square(40),
    ),
  );
}

class AtriumPage extends StatelessWidget {
  const AtriumPage({
    super.key,
    required this.children,
    this.storageKey,
    this.maxWidth = 680,
    this.top = 8,
  });
  final List<Widget> children;
  final String? storageKey;
  final double maxWidth;
  final double top;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      key: storageKey == null ? null : PageStorageKey(storageKey),
      padding: EdgeInsets.fromLTRB(20, top, 20, 20),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

class SurfacePanel extends StatelessWidget {
  const SurfacePanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.onTap,
    this.muted = false,
    this.radius = Space.radius,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool muted;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: colors.outlineVariant, width: .75),
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: shape,
        shadows: [
          if (!muted && theme.brightness == Brightness.light)
            const BoxShadow(
              color: Color(0x0A352315),
              blurRadius: 12,
              offset: Offset(0, 3),
            ),
        ],
      ),
      child: Material(
        color: muted ? colors.surfaceContainer : colors.surfaceContainerLow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.action, this.onTap});
  final String title;
  final String? action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 7),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (action != null)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: Text(
                action!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.onPhoto = false});
  final String text;
  final bool onPhoto;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: onPhoto
          ? const Color(0xFFFFEBD2)
          : Theme.of(context).colorScheme.primary,
      fontSize: 10,
      letterSpacing: 1.65,
      fontWeight: FontWeight.w800,
    ),
  );
}

class Intro extends StatelessWidget {
  const Intro(this.title, this.description, {super.key, this.kicker});
  final String title;
  final String description;
  final String? kicker;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (kicker != null) ...[Eyebrow(kicker!), const SizedBox(height: 5)],
        Text(title, style: Theme.of(context).textTheme.headlineMedium),
        if (description.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            description,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    ),
  );
}

class IconTile extends StatelessWidget {
  const IconTile(
    this.icon, {
    super.key,
    this.tone = Mood.warning,
    this.size = 38,
  });
  final IconData icon;
  final Mood tone;
  final double size;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = tone == Mood.warning
        ? colors.onPrimaryContainer
        : moodColor(context, tone);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tone == Mood.warning
            ? colors.primaryContainer
            : color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(size > 48 ? 20 : 11),
      ),
      child: SizedBox.square(
        dimension: size,
        child: Icon(icon, size: size * .54, color: color),
      ),
    );
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill(
    this.label, {
    super.key,
    this.tone = Mood.neutral,
    this.dot = false,
    this.onPhoto = false,
  });
  final String label;
  final Mood tone;
  final bool dot;
  final bool onPhoto;
  @override
  Widget build(BuildContext context) {
    final text = onPhoto ? const Color(0xFFFFF9F0) : moodColor(context, tone);
    final color = onPhoto && tone == Mood.good ? const Color(0xFFCBD6B8) : text;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: dot && !onPhoto ? 3 : 8,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: onPhoto
            ? const Color(0x660F0B07)
            : dot
            ? Colors.transparent
            : color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(18),
        border: onPhoto ? Border.all(color: const Color(0x42FFF4DF)) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Icon(Icons.circle, size: 6, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelSmall?.copyWith(color: text),
            ),
          ),
        ],
      ),
    );
  }
}

class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.tone = Mood.warning,
    this.action,
  });
  final IconData icon;
  final String title;
  final String? detail;
  final Mood tone;
  final Widget? action;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    muted: true,
    radius: 15,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 19, color: moodColor(context, tone)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              if (detail != null)
                Text(detail!, style: Theme.of(context).textTheme.bodySmall),
              ?action,
            ],
          ),
        ),
      ],
    ),
  );
}

class TileGroup extends StatelessWidget {
  const TileGroup(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    padding: EdgeInsets.zero,
    child: Column(
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i != 0) const Divider(),
          child,
        ],
      ],
    ),
  );
}

class DetailTile extends StatelessWidget {
  const DetailTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.tone = Mood.warning,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Mood tone;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          children: [
            IconTile(icon, size: 36, tone: tone),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 5),
              trailing!,
            ] else if (onTap != null)
              const Icon(Icons.chevron_right_rounded, size: 18),
          ],
        ),
      ),
    ),
  );
}

class MetricTile extends StatelessWidget {
  const MetricTile(
    this.label,
    this.value, {
    super.key,
    required this.icon,
    this.muted = false,
  });
  final String label;
  final String value;
  final IconData icon;
  final bool muted;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    muted: muted,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 5),
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.headlineSmall?.copyWith(fontSize: 23),
        ),
      ],
    ),
  );
}

class TwoUp extends StatelessWidget {
  const TwoUp(this.left, this.right, {super.key, this.gap = 9});
  final Widget left;
  final Widget right;
  final double gap;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(14) > 23) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          left,
          SizedBox(height: gap),
          right,
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: left),
        SizedBox(width: gap),
        Expanded(child: right),
      ],
    );
  }
}

class SegmentRow<T> extends StatelessWidget {
  const SegmentRow({
    super.key,
    required this.options,
    required this.selected,
    this.onChanged,
  });
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T>? onChanged;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final minimumHeight = MediaQuery.textScalerOf(context).scale(13) > 18
        ? 48.0
        : 42.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final option in options.entries)
              Expanded(
                child: Semantics(
                  selected: selected == option.key,
                  button: true,
                  child: Material(
                    color: selected == option.key
                        ? colors.surfaceContainerLow
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onChanged == null
                          ? null
                          : () => onChanged!(option.key),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: minimumHeight - 8,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 2,
                              vertical: 5,
                            ),
                            child: Text(
                              option.value,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12,
                                color: selected == option.key
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                                fontWeight: selected == option.key
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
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
  }
}

class LoadingDevices extends StatelessWidget {
  const LoadingDevices({super.key});
  @override
  Widget build(BuildContext context) => const Center(
    child: CircularProgressIndicator(semanticsLabel: 'Loading device readings'),
  );
}

class TelemetryGate extends StatelessWidget {
  const TelemetryGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    if (state.loadError ||
        (!state.usesFirebase && state.telemetry?.isEmpty == true)) {
      return AtriumPage(
        children: [
          FeedbackPanel(
            icon: Icons.sensors_off_rounded,
            title: state.loadError
                ? 'Device readings unavailable'
                : 'No devices found',
            detail: state.loadError
                ? 'Check your home access and try connecting again.'
                : 'Device readings will appear once available.',
            action: state.loadError
                ? TextButton(onPressed: state.retry, child: const Text('Retry'))
                : null,
          ),
        ],
      );
    }
    if (state.usesFirebase && !state.isConnected && state.telemetry == null) {
      return const AtriumPage(
        children: [
          FeedbackPanel(
            icon: Icons.cloud_off_outlined,
            title: 'Connecting to Firebase',
          ),
        ],
      );
    }
    return state.telemetry == null ? const LoadingDevices() : child;
  }
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: AppTheme.button(context),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Icon(
      Icons.home_outlined,
      color: Theme.of(context).colorScheme.onPrimary,
      size: 23,
    ),
  );
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key});
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: 'atrium',
      children: [
        TextSpan(
          text: '.',
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(
      context,
    ).textTheme.headlineSmall?.copyWith(letterSpacing: -1.25),
  );
}

class BrandRow extends StatelessWidget {
  const BrandRow({super.key});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BrandMark(),
      const SizedBox(width: 8),
      const Flexible(child: Wordmark()),
      const Spacer(),
      Text(
        'SMART HOME',
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(letterSpacing: 2),
      ),
    ],
  );
}

class PhotoHero extends StatelessWidget {
  const PhotoHero({
    super.key,
    required this.photo,
    required this.height,
    required this.child,
    this.alignment = Alignment.center,
    this.header,
    this.offline = false,
    this.radius = 23,
  });
  final String photo;
  final double height;
  final Widget child;
  final Alignment alignment;
  final Widget? header;
  final bool offline;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Stack(
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: Image.asset(
              'assets/$photo.jpg',
              alignment: alignment,
              fit: BoxFit.cover,
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x120C0805),
                  Color(0x070C0805),
                  Color(0xCA160F09),
                ],
                stops: [0, .33, 1],
              ),
            ),
          ),
        ),
        if (offline)
          Positioned.fill(
            child: ColoredBox(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0x573B352E)
                  : const Color(0x52D1C9BB),
            ),
          ),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: height),
          child: IntrinsicHeight(
            child: DefaultTextStyle(
              style: Theme.of(
                context,
              ).textTheme.bodyMedium!.copyWith(color: const Color(0xFFFFF7EB)),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [?header, const Spacer(), child],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class PhotoTitle extends StatelessWidget {
  const PhotoTitle(this.title, {super.key, this.size = 34});
  final String title;
  final double size;
  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(context).textTheme.displaySmall?.copyWith(
      color: const Color(0xFFFFFAF1),
      fontSize: size,
    ),
  );
}

class AvatarBadge extends StatelessWidget {
  const AvatarBadge(this.name, {super.key, this.size = 44});
  final String name;
  final double size;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: colors.primaryContainer,
      foregroundColor: colors.onPrimaryContainer,
      child: Text(
        initials.isEmpty ? 'A' : initials,
        style: TextStyle(fontSize: size * .31, fontWeight: FontWeight.w800),
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String detail,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        scrollable: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}

String formattedTime(BuildContext context, DateTime time) {
  final local = time.toLocal();
  final material = MaterialLocalizations.of(context);
  return '${material.formatShortDate(local)} · ${material.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
