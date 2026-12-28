import 'package:flutter/material.dart';

/// The app icon.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    // The corners of the image are white instead of transparent.
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.23),
      child: Image.asset(
        'assets/landrop_icon.png',
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      ),
    );
  }
}

/// Title, subtitle and scrolling body shared by all pages.
class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.action,
  });

  final String title;
  final String subtitle;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 760;
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: wide
            ? const EdgeInsets.fromLTRB(32, 28, 32, 40)
            : const EdgeInsets.fromLTRB(16, 12, 16, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Text(title, style: theme.textTheme.headlineMedium),
                  ),
                  ?action,
                ],
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// A card with a heading, used for every settings and send section.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.icon, required this.children});

  final String? title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?) ...[
              Row(
                spacing: 10,
                children: [
                  if (icon != null)
                    Icon(icon, size: 20, color: theme.colorScheme.primary),
                  Expanded(
                    child: Text(title, style: theme.textTheme.titleLarge),
                  ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            ...children,
          ],
        ),
      ),
    );
  }
}

class EmptyCard extends StatelessWidget {
  const EmptyCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        child: Column(
          children: [
            IconTile(icon: icon, size: 64),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

/// An icon on a tinted rounded square. Cobalt by default; [incoming] uses the
/// cyan that marks everything other devices send to this one.
class IconTile extends StatelessWidget {
  const IconTile({
    super.key,
    required this.icon,
    this.size = 46,
    this.incoming = false,
    this.badge,
  });

  final IconData icon;
  final double size;
  final bool incoming;

  /// A dot in the corner, for example to show that a device is online.
  final Color? badge;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tile = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: incoming ? colors.secondaryContainer : colors.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(
        icon,
        size: size * 0.5,
        color: incoming
            ? colors.onSecondaryContainer
            : colors.onPrimaryContainer,
      ),
    );
    final badge = this.badge;
    if (badge == null) return tile;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(
              color: badge,
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.surfaceContainerLowest,
                width: 2.5,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A few options of which one is selected. Wraps when a language needs more
/// room than the window has.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, (String label, IconData? icon)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final MapEntry(key: value, value: (label, icon))
            in options.entries)
          ChoiceChip(
            showCheckmark: false,
            avatar: icon == null
                ? null
                : Icon(
                    icon,
                    color: value == selected
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                  ),
            label: Text(
              label,
              style: TextStyle(
                color: value == selected
                    ? colors.onPrimaryContainer
                    : colors.onSurface,
              ),
            ),
            selected: value == selected,
            side: value == selected ? BorderSide(color: colors.primary) : null,
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
  });

  final String label;
  final String value;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 104,
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: SelectableText(value)),
          ?trailing,
        ],
      ),
    );
  }
}

IconData platformIcon(String? platform) => switch (platform) {
  'windows' => Icons.computer,
  'android' => Icons.android,
  'ios' => Icons.phone_iphone,
  _ => Icons.devices_other,
};
