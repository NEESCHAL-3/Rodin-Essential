import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/backend_snapshot.dart';

class HomeLiveBadge extends StatelessWidget {
  const HomeLiveBadge({required this.snapshot});

  final RodinBackendSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool online = snapshot.controlsAvailable;
    final Color accent = online
        ? const Color(0xFF41C98A)
        : colors.onSurfaceVariant;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              snapshot.serviceStatusBadgeLabel,
              style: TextStyle(
                fontSize: 8.8,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.48,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
