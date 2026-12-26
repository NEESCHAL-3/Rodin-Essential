import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class TouchBoostScreen extends StatefulWidget {
  const TouchBoostScreen({this.backend, required this.onBack, super.key});

  final TouchBackend? backend;

  final VoidCallback onBack;

  @override
  State<TouchBoostScreen> createState() => _TouchBoostScreenState();
}

class _TouchBoostScreenState extends State<TouchBoostScreen> {
  late final TouchBackend _backend = widget.backend ?? RodinBackend.instance;

  int? _pendingProfile;
  Timer? _pendingTimer;

  @override
  void initState() {
    super.initState();
    _backend.refresh();
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    super.dispose();
  }

  bool _selectProfile(int profile) {
    final bool accepted = _backend.setTouchProfile(profile);
    if (!accepted) {
      return false;
    }

    setState(() => _pendingProfile = profile);
    _pendingTimer?.cancel();
    _pendingTimer = Timer(const Duration(milliseconds: 3400), () {
      if (!mounted) return;
      setState(() => _pendingProfile = null);
      _backend.refresh();
    });
    return true;
  }

  String _profileTitle(int profile) => switch (profile) {
    1 => '250 Hz Mode',
    2 => '500 Hz Mode',
    3 => '1000 Hz Output',
    _ => 'OEM Control',
  };

  String _profileRate(int profile) => switch (profile) {
    1 => '240 Hz native timing · simple testers display about 250',
    2 => '480 Hz native timing · simple testers display about 500',
    3 => 'Precise 1 ms Android output · native source remains 480 Hz',
    _ => 'Rodin Essential override released · ROM-managed timing',
  };

  Color _profileAccent(int profile) => switch (profile) {
    1 => const Color(0xFFFFB84D),
    2 => const Color(0xFFFF6B57),
    3 => const Color(0xFFE95CFF),
    _ => const Color(0xFFFFB84D),
  };

  IconData _profileIcon(int profile) => switch (profile) {
    1 => Icons.sports_esports_rounded,
    2 => Icons.speed_rounded,
    3 => Icons.whatshot_rounded,
    _ => Icons.auto_awesome_rounded,
  };

  @override
  Widget build(BuildContext context) {
    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final TouchBackend backend = _backend;
        final int savedProfile =
            (1 <= snapshot.touchState && snapshot.touchState <= 3)
            ? snapshot.touchState
            : 0;
        final int activeProfile = _pendingProfile ?? savedProfile;
        final Color accent = _profileAccent(activeProfile);
        final int touchAck = backend.extendedValue(29);
        final int panelCode = backend.extendedValue(62);
        final int controlPath = backend.extendedValue(63);
        final String panel = switch (panelCode) {
          1 => 'Goodix GT9916',
          2 => 'FocalTech',
          _ => 'Panel auto-detect',
        };
        final String engine = switch (controlPath) {
          1 => 'Vendor HAL',
          2 => 'Direct driver fallback',
          3 => 'Rodin Essential 1 ms output scheduler',
          _ => snapshot.touchHal == 1 ? 'Vendor HAL ready' : 'Unavailable',
        };
        final bool applying =
            _pendingProfile != null && savedProfile != _pendingProfile;
        final bool oemManaged = activeProfile == 0 && !applying;
        final bool controlsEnabled =
            snapshot.controlsAvailable &&
            snapshot.touchHal == 1 &&
            !snapshot.busy;

        return RodinScrollPage(
          children: <Widget>[
            DetailHeader(title: 'Touch Response', onBack: widget.onBack),
            const SizedBox(height: 4),
            Text(
              'OEM Control leaves touch timing to your ROM by default. Choose an override to save it across restarts.',
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            HeroCard(
              icon: _profileIcon(activeProfile),
              accent: accent,
              title: _profileTitle(activeProfile),
              subtitle: snapshot.touchHal == 1
                  ? '${_profileRate(activeProfile)} · $panel · $engine'
                  : 'Rodin Essential touch engine unavailable on this vendor stack',
            ),
            const SizedBox(height: 12),
            _TouchProfileGrid(
              selectedProfile: activeProfile,
              enabled: controlsEnabled,
              onSelected: _selectProfile,
            ),
            const SizedBox(height: 12),
            SurfaceCard(
              accent: accent,
              child: Row(
                children: <Widget>[
                  IconTile(
                    icon: oemManaged
                        ? Icons.auto_awesome_rounded
                        : !applying && touchAck == 1
                        ? Icons.verified_rounded
                        : Icons.sync_rounded,
                    accent: oemManaged
                        ? Theme.of(context).colorScheme.primary
                        : !applying && touchAck == 1
                        ? const Color(0xFF41C98A)
                        : const Color(0xFFFFB84D),
                    size: 44,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          oemManaged
                              ? 'OEM-managed touch'
                              : !applying && touchAck == 1
                              ? 'Profile persisted'
                              : 'Applying touch pipeline',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          oemManaged
                              ? 'No Rodin Essential fixed-rate profile is active. Your ROM manages touch timing.'
                              : !applying && touchAck == 1
                              ? 'Reasserted after boot, screen wake, and vendor resets'
                              : 'Waiting for the panel HAL to confirm every required mode',
                          style: TextStyle(
                            fontSize: 11.5,
                            height: 1.25,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const SurfaceCard(
              child: InfoBlock(
                title: 'Tester values',
                text:
                    '250 uses the native 240 Hz panel target and 500 uses the native 480 Hz target; simple tester apps round those values to about 250 and 500. The 1000 option delivers a one-millisecond Android event stream from the 480 Hz native source. OEM Control releases the fixed profile and returns timing to vendor management.',
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TouchProfileGrid extends StatelessWidget {
  const _TouchProfileGrid({
    required this.selectedProfile,
    required this.enabled,
    required this.onSelected,
  });

  final int selectedProfile;
  final bool enabled;
  final bool Function(int) onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'TOUCH MODES',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.65,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 9),
        _TouchProfileTile(
          profile: 0,
          title: 'OEM Control',
          rate: 'ROM-managed touch timing',
          detail: 'Default · No fixed-rate override',
          icon: Icons.auto_awesome_rounded,
          accent: Theme.of(context).colorScheme.primary,
          selected: selectedProfile == 0,
          enabled: enabled,
          onSelected: onSelected,
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _TouchProfileTile(
                profile: 1,
                title: '250 Hz',
                rate: '240 Hz native target',
                detail: 'Tester display ≈250',
                icon: Icons.sports_esports_rounded,
                accent: const Color(0xFFFFB84D),
                selected: selectedProfile == 1,
                enabled: enabled,
                onSelected: onSelected,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _TouchProfileTile(
                profile: 2,
                title: '500 Hz',
                rate: '480 Hz native target',
                detail: 'Tester display ≈500',
                icon: Icons.speed_rounded,
                accent: const Color(0xFFFF6B57),
                selected: selectedProfile == 2,
                enabled: enabled,
                onSelected: onSelected,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _TouchProfileTile(
          profile: 3,
          title: '1000 Hz',
          rate: '1 ms Android event output',
          detail: 'Resampled from the native 480 Hz source',
          icon: Icons.whatshot_rounded,
          accent: const Color(0xFFE95CFF),
          selected: selectedProfile == 3,
          enabled: enabled,
          onSelected: onSelected,
        ),
      ],
    );
  }
}

class _TouchProfileTile extends StatelessWidget {
  const _TouchProfileTile({
    required this.profile,
    required this.title,
    required this.rate,
    required this.detail,
    required this.icon,
    required this.accent,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  final int profile;
  final String title;
  final String rate;
  final String detail;
  final IconData icon;
  final Color accent;
  final bool selected;
  final bool enabled;
  final bool Function(int) onSelected;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: enabled && !selected
            ? () {
                final bool accepted = onSelected(profile);
                if (accepted) {
                  RodinHaptics.segment();
                } else {
                  RodinHaptics.reject();
                }
              }
            : null,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(13),
          constraints: const BoxConstraints(minHeight: 132),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: dark ? 0.15 : 0.10)
                : (dark ? const Color(0xFF151A24) : const Color(0xFFF4F7FA)),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.88)
                  : colors.outline.withValues(alpha: 0.38),
              width: selected ? 1.6 : 1.0,
            ),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.10),
                      blurRadius: 16,
                      spreadRadius: -4,
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: selected ? 0.20 : 0.10),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(icon, size: 19, color: accent),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? accent : colors.onSurfaceVariant,
                        width: selected ? 5.5 : 2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.2,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                rate,
                style: TextStyle(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: TextStyle(
                  fontSize: 10.4,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
