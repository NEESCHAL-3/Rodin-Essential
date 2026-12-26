import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';

class HeroCard extends StatelessWidget {
  const HeroCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    this.leading,
    super.key,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.alphaBlend(
              accent.withValues(alpha: dark ? 0.20 : 0.12),
              colors.surface,
            ),
            colors.surface,
            Color.alphaBlend(
              colors.secondary.withValues(alpha: dark ? 0.05 : 0.03),
              colors.surface,
            ),
          ],
          stops: const <double>[0, 0.60, 1],
        ),
        border: Border.all(color: accent.withValues(alpha: 0.23)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.10),
            blurRadius: 24,
            spreadRadius: -7,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          leading ?? IconTile(icon: icon, accent: accent, size: 54),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    height: 1.25,
                    fontSize: 12.3,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class FeatureCard extends StatelessWidget {
  const FeatureCard({
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
    this.icon,
    this.customIcon,
    super.key,
  });

  final String title;
  final String subtitle;
  final IconData? icon;
  final Widget? customIcon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: onTap,
      child: SurfaceCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 13, 12),
        child: Row(
          children: <Widget>[
            IconTile(icon: icon, child: customIcon, accent: accent, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 31,
              height: 31,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.075),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.arrow_forward_ios_rounded,
                size: 13,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class HubRow extends StatelessWidget {
  const HubRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(17)),
        child: Row(
          children: <Widget>[
            IconTile(icon: icon, accent: accent, size: 42),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: colors.onSurfaceVariant.withValues(alpha: 0.72),
            ),
          ],
        ),
      ),
    );
  }
}

class SurfaceCard extends StatelessWidget {
  const SurfaceCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.accent,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool dark = theme.brightness == Brightness.dark;
    final ColorScheme colors = theme.colorScheme;
    final RodinAppearanceConfig config = RodinAppearanceScope.of(context);
    final Color activeAccent = accent ?? config.activeAccent;
    final double radius = config.cardRadius;

    final BoxDecoration decoration = switch (config.cardStyle) {
      1 => BoxDecoration(
        // Frosted Glass
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.surface.withValues(alpha: dark ? 0.68 : 0.80),
            Color.alphaBlend(
              activeAccent.withValues(alpha: dark ? 0.075 : 0.045),
              colors.surface.withValues(alpha: dark ? 0.64 : 0.76),
            ),
            colors.surface.withValues(alpha: dark ? 0.48 : 0.66),
          ],
          stops: const <double>[0, 0.56, 1],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: RodinSurfaceLines.border(colors),
          width: 0.85,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: dark
                ? Colors.black.withValues(alpha: 0.24)
                : const Color(0x1A0C2943),
            blurRadius: 24,
            spreadRadius: -8,
            offset: const Offset(0, 11),
          ),
        ],
      ),
      2 => BoxDecoration(
        // Neon Ambient Edge
        color: dark ? const Color(0xFF000000) : null,
        gradient: dark
            ? null
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFFFFFFFF), Color(0xFFF7FAFE)],
              ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: dark
              ? activeAccent.withValues(alpha: 0.45)
              : activeAccent.withValues(alpha: 0.35),
          width: 1.1,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: activeAccent.withValues(alpha: dark ? 0.10 : 0.06),
            blurRadius: 14,
            spreadRadius: 0.5,
          ),
        ],
      ),
      3 => BoxDecoration(
        // Minimal Slate
        color: dark ? const Color(0xFF101419) : const Color(0xFFF0F4F8),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: RodinSurfaceLines.border(colors)),
        boxShadow: dark
            ? const <BoxShadow>[]
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x140C2943),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
      ),
      _ => BoxDecoration(
        // AMOLED Deep (Default)
        color: dark ? const Color(0xFF000000) : null,
        gradient: dark
            ? null
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[Color(0xFFFFFFFF), Color(0xFFF7FAFE)],
              ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: RodinSurfaceLines.border(colors)),
        boxShadow: dark
            ? const <BoxShadow>[]
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x140C2943),
                  blurRadius: 18,
                  offset: Offset(0, 7),
                ),
              ],
      ),
    };

    final Widget card = Container(
      width: double.infinity,
      padding: padding,
      decoration: decoration,
      child: child,
    );

    return card;
  }
}

class IconTile extends StatelessWidget {
  const IconTile({
    required this.accent,
    this.icon,
    this.child,
    this.size = 46,
    super.key,
  });

  final IconData? icon;
  final Widget? child;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color.alphaBlend(accent.withValues(alpha: 0.30), colors.surface),
            Color.alphaBlend(accent.withValues(alpha: 0.12), colors.surface),
          ],
        ),
        borderRadius: BorderRadius.circular(size * 0.30),
        border: Border.all(color: accent.withValues(alpha: 0.32), width: 0.85),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 10,
            spreadRadius: -6,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      alignment: Alignment.center,
      child:
          child ??
          (icon != null
              ? Icon(icon, color: accent, size: size * 0.49)
              : const SizedBox.shrink()),
    );
  }
}

class SummaryChip extends StatelessWidget {
  const SummaryChip({
    required this.title,
    required this.subtitle,
    required this.accent,
    this.onTap,
    super.key,
  });

  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    Widget chip = Container(
      constraints: const BoxConstraints(minHeight: 58),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            colors.surface.withValues(alpha: dark ? 0.74 : 0.94),
            accent.withValues(alpha: dark ? 0.055 : 0.035),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: colors.outline.withValues(alpha: dark ? 0.58 : 0.44),
          width: 0.7,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            title,
            maxLines: 1,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );

    if (onTap != null) {
      chip = PressScale(onTap: onTap, child: chip);
    }

    return chip;
  }
}

class StatusPill extends StatelessWidget {
  const StatusPill({required this.label, required this.accent, super.key});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.82,
          color: Theme.of(
            context,
          ).colorScheme.onSurfaceVariant.withValues(alpha: 0.78),
        ),
      ),
    );
  }
}
