import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';

class HubControlDivider extends StatelessWidget {
  const HubControlDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 52),
      child: Divider(
        height: 1,
        thickness: 0.8,
        color: RodinSurfaceLines.divider(Theme.of(context).colorScheme),
      ),
    );
  }
}

class HubControlRow extends StatelessWidget {
  const HubControlRow({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
    this.value,
    this.emphasized = false,
    this.wrapSubtitle = false,
  });

  final String title;
  final String subtitle;
  final String? value;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
  final bool emphasized;
  final bool wrapSubtitle;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    return PressScale(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 62),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 7),
        decoration: BoxDecoration(
          gradient: emphasized
              ? LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: <Color>[
                    accent.withValues(alpha: dark ? 0.095 : 0.060),
                    accent.withValues(alpha: 0.012),
                  ],
                )
              : null,
          borderRadius: BorderRadius.circular(15),
          border: emphasized
              ? Border.all(
                  color: accent.withValues(alpha: dark ? 0.16 : 0.12),
                  width: 0.7,
                )
              : null,
        ),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    accent.withValues(alpha: dark ? 0.18 : 0.13),
                    accent.withValues(alpha: dark ? 0.08 : 0.055),
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: dark ? 0.24 : 0.18),
                  width: 0.75,
                ),
              ),
              child: Icon(icon, size: 20, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.16,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: wrapSubtitle ? null : 1,
                    overflow: wrapSubtitle
                        ? TextOverflow.visible
                        : TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.4,
                      height: 1.12,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (value != null) ...<Widget>[
              const SizedBox(width: 7),
              Container(
                constraints: const BoxConstraints(maxWidth: 78),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: dark ? 0.13 : 0.09),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 5),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: colors.onSurfaceVariant.withValues(alpha: 0.65),
            ),
          ],
        ),
      ),
    );
  }
}
