import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/service_confirmation.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';

class ServiceSettingsCard extends StatefulWidget {
  const ServiceSettingsCard({this.backend, required this.onResetAppearance});

  final ServiceSettingsBackend? backend;
  final VoidCallback onResetAppearance;

  @override
  State<ServiceSettingsCard> createState() => _ServiceSettingsCardState();
}

class _ServiceSettingsCardState extends State<ServiceSettingsCard> {
  late final ServiceSettingsBackend _backend =
      widget.backend ?? RodinBackend.instance;

  bool _pending = false;
  bool _reset = false;
  String? _message;
  StreamSubscription<RodinBackendSnapshot>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = _backend.snapshots.listen((_) {
      if (!mounted) return;
      final int state = _backend.serviceActionState;
      if (_pending && state != 1 && state != 0) {
        if (state == 2 && _reset) {
          widget.onResetAppearance();
          RodinInteractionSettings.resetMotion();
          RodinInteractionSettings.setHaptics(true);
        }
        setState(() {
          _pending = false;
          _message = state == 2
              ? (_reset
                    ? 'All device controls reset.'
                    : _backend.serviceEnabled
                    ? 'Rodin Essential enabled.'
                    : 'Rodin Essential disabled. Your preferences are saved.')
              : 'Some settings could not be restored. Rodin Essential control remains paused. Retry or check backend diagnostics.';
        });
      }
    });
  }

  Future<void> _change({required bool reset, bool enable = false}) async {
    if (_pending) return;
    RodinHaptics.tap();
    if (reset || !enable) {
      final RodinAppearanceConfig appearance = RodinAppearanceScope.of(context);
      final bool confirmed =
          await showRodinDialog<bool>(
            context: context,
            builder: (BuildContext context) => RodinAppearanceScope(
              config: appearance,
              child: RodinServiceConfirmation(
                reset: reset,
                cornerRadius: appearance.cardRadius,
                accent: appearance.activeAccent,
                onConfirmHaptic: RodinHaptics.confirm,
                onCancelHaptic: RodinHaptics.back,
                surfaceBuilder: (Widget child) => SurfaceCard(
                  padding: const EdgeInsets.all(22),
                  accent: appearance.activeAccent,
                  child: child,
                ),
              ),
            ),
          ) ??
          false;
      if (!confirmed || !mounted) return;
    }
    final ServiceSettingsBackend backend = _backend;
    final bool accepted = reset
        ? backend.resetAllSettings()
        : backend.setServiceEnabled(enable);
    setState(() {
      _reset = reset;
      _pending = accepted;
      _message = accepted
          ? null
          : 'Backend unavailable or another operation is in progress.';
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final ServiceSettingsBackend backend = _backend;
    return StreamBuilder<RodinBackendSnapshot>(
      stream: backend.snapshots,
      initialData: backend.latest,
      builder: (BuildContext context, AsyncSnapshot<RodinBackendSnapshot> snapshot) {
        final Color accent = RodinAppearanceScope.of(context).activeAccent;
        final bool connected = snapshot.data?.ready ?? false;
        final bool known = backend.extendedValue(116) >= 0;
        final bool enabled = backend.serviceEnabled;
        final bool busy = _pending || backend.serviceActionState == 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SectionLabel('Service & reset'),
            const SizedBox(height: 9),
            SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.power_settings_new_rounded,
                        color: accent,
                        size: 25,
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Enable Rodin Essential',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: enabled,
                        activeTrackColor: accent,
                        onChanged: connected && known && !busy
                            ? (bool value) =>
                                  _change(reset: false, enable: value)
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    !connected
                        ? 'Connect to the backend to manage device controls.'
                        : !known
                        ? 'Update the backend to use service controls.'
                        : enabled
                        ? 'Device controls are available. Your saved selections are restored after reboot.'
                        : 'Background device control is paused. Open this page to enable it again.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 15),
                  const Divider(height: 1),
                  const SizedBox(height: 13),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Reset all device settings',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Restore captured originals and vendor defaults. Clear all saved device overrides.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.45,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      IconButton.filledTonal(
                        style: IconButton.styleFrom(
                          foregroundColor: accent,
                          backgroundColor: accent.withValues(alpha: 0.12),
                        ),
                        tooltip: 'Reset all device settings',
                        onPressed: connected && known && !busy
                            ? () => _change(reset: true)
                            : null,
                        icon: const Icon(Icons.restart_alt_rounded),
                      ),
                    ],
                  ),
                  if (busy) ...<Widget>[
                    const SizedBox(height: 14),
                    LinearProgressIndicator(color: accent),
                    const SizedBox(height: 7),
                    Text(
                      'Applying service change…',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (_message != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(
                      _message!,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
