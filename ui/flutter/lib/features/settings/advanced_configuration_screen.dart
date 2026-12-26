import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/backend/per_app_backend.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class AdvancedConfigurationScreen extends StatefulWidget {
  const AdvancedConfigurationScreen({
    this.backend,
    required this.onBack,
    super.key,
  });

  final HardwareTelemetry? backend;

  final VoidCallback onBack;

  @override
  State<AdvancedConfigurationScreen> createState() =>
      _AdvancedConfigurationScreenState();
}

class _AdvancedConfigurationScreenState
    extends State<AdvancedConfigurationScreen> {
  late final HardwareTelemetry _backend =
      widget.backend ?? RodinBackend.instance;

  Map<String, dynamic>? _tuningCapabilities;
  String? _tuningError;
  bool _tuningLoading = false;
  bool _tuningApplying = false;

  @override
  void initState() {
    super.initState();
    _backend.refresh();
    _loadTuningCapabilities();
  }

  Future<void> _loadTuningCapabilities() async {
    if (_tuningLoading) return;

    setState(() {
      _tuningLoading = true;
      _tuningError = null;
    });

    try {
      final dynamic response = await PerAppBackend.instance.command(
        'GET tuning.capabilities',
      );

      if (response is! Map) {
        throw const FormatException('Invalid tuning capabilities response');
      }

      if (!mounted) return;

      setState(() {
        _tuningCapabilities = Map<String, dynamic>.from(response);
        _tuningError = null;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _tuningCapabilities = null;
        _tuningError = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _tuningLoading = false;
        });
      }
    }
  }

  List<String> _availableGovernors(int policy) {
    final dynamic cpu = _tuningCapabilities?['cpu'];
    if (cpu is! Map) return <String>[];

    final dynamic values = cpu['$policy'];
    if (values is! List) return <String>[];

    return values.whereType<String>().toList(growable: false);
  }

  List<String> _availableSchedulers() {
    final dynamic values = _tuningCapabilities?['io'];
    if (values is! List) return <String>[];

    return values.whereType<String>().toList(growable: false);
  }

  String _activeGovernor(int policy) {
    final dynamic active = _tuningCapabilities?['active'];
    if (active is! Map) return '';

    final dynamic cpu = active['cpu'];
    if (cpu is! Map) return '';

    final dynamic value = cpu['$policy'];
    return value is String ? value : '';
  }

  String _activeScheduler() {
    final dynamic active = _tuningCapabilities?['active'];
    if (active is! Map) return '';

    final dynamic value = active['io'];
    return value is String ? value : '';
  }

  Future<void> _applyTuningOption({int? policy, required String name}) async {
    if (_tuningApplying || _tuningLoading || _tuningCapabilities == null) {
      return;
    }

    final bool isCpu = policy != null;
    final List<String> available = isCpu
        ? _availableGovernors(policy)
        : _availableSchedulers();

    if (!available.contains(name)) {
      RodinHaptics.reject();
      return;
    }

    final String command = isCpu
        ? 'SET cpu.gov $policy $name'
        : 'SET io.scheduler $name';

    setState(() {
      _tuningApplying = true;
      _tuningError = null;
    });

    try {
      final dynamic response = await PerAppBackend.instance.command(command);

      if (response is! Map || response['applied'] != true) {
        throw const FormatException('Tuning operation was not confirmed');
      }

      final dynamic refreshed = await PerAppBackend.instance.command(
        'GET tuning.capabilities',
      );

      if (refreshed is! Map) {
        throw const FormatException('Invalid tuning verification response');
      }

      final Map<String, dynamic> capabilities = Map<String, dynamic>.from(
        refreshed,
      );

      final dynamic active = capabilities['active'];
      if (active is! Map) {
        throw const FormatException('Missing active tuning state');
      }

      String actual = '';

      if (isCpu) {
        final dynamic cpu = active['cpu'];
        if (cpu is Map) {
          final dynamic value = cpu['$policy'];
          if (value is String) actual = value;
        }
      } else {
        final dynamic value = active['io'];
        if (value is String) actual = value;
      }

      if (actual != name) {
        throw StateError('Kernel reported "$actual" instead of "$name"');
      }

      if (!mounted) return;

      setState(() {
        _tuningCapabilities = capabilities;
        _tuningError = null;
      });

      _backend.refresh();
      RodinHaptics.confirm();
    } catch (error) {
      RodinHaptics.reject();

      if (!mounted) return;

      setState(() {
        _tuningCapabilities = null;
        _tuningError = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _tuningApplying = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final HardwareTelemetry backend = _backend;
        final int drift0 = backend.extendedValue(14);
        final int drift4 = backend.extendedValue(15);
        final int drift7 = backend.extendedValue(16);
        final int ioDrift = backend.extendedValue(18);

        return RodinScrollPage(
          children: <Widget>[
            DetailHeader(
              title: 'Advanced Configuration',
              onBack: widget.onBack,
            ),
            const SizedBox(height: 4),
            Text(
              'Processor governors, graphics scaling, and storage queue policies',
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            const HeroCard(
              icon: Icons.tune_rounded,
              accent: Color(0xFFFF9F68),
              title: 'Persistent System Tuning',
              subtitle:
                  'Settings are saved securely and automatically maintained in the background',
            ),
            const SizedBox(height: 12),
            if (_tuningLoading || _tuningApplying)
              const LinearProgressIndicator(),
            if (_tuningError != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Unable to read or apply kernel tuning',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(_tuningError!),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: _tuningLoading || _tuningApplying
                            ? null
                            : _loadTuningCapabilities,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            const SectionLabel('CPU governors'),
            const SizedBox(height: 8),
            NamedChoiceCard(
              title: 'Efficiency cluster',
              subtitle: 'Efficiency cores (Cores 0–3)',
              icon: Icons.memory_rounded,
              accent: const Color(0xFF46CFA1),
              loading: _tuningLoading,
              unavailable: _tuningCapabilities == null && !_tuningLoading,
              selectedName: _activeGovernor(0),
              options: _availableGovernors(0),
              enabled:
                  snapshot.controlsAvailable &&
                  !snapshot.busy &&
                  !_tuningLoading &&
                  !_tuningApplying &&
                  _tuningCapabilities != null,
              onSelected: (String name) {
                _applyTuningOption(policy: 0, name: name);
              },
            ),
            const SizedBox(height: 9),
            NamedChoiceCard(
              title: 'Performance cluster',
              subtitle: 'Performance cores (Cores 4–6)',
              icon: Icons.memory_rounded,
              accent: const Color(0xFFB087FF),
              loading: _tuningLoading,
              unavailable: _tuningCapabilities == null && !_tuningLoading,
              selectedName: _activeGovernor(4),
              options: _availableGovernors(4),
              enabled:
                  snapshot.controlsAvailable &&
                  !snapshot.busy &&
                  !_tuningLoading &&
                  !_tuningApplying &&
                  _tuningCapabilities != null,
              onSelected: (String name) {
                _applyTuningOption(policy: 4, name: name);
              },
            ),
            const SizedBox(height: 9),
            NamedChoiceCard(
              title: 'Prime cluster',
              subtitle: 'Prime core (Core 7)',
              icon: Icons.memory_rounded,
              accent: const Color(0xFFFF9F68),
              loading: _tuningLoading,
              unavailable: _tuningCapabilities == null && !_tuningLoading,
              selectedName: _activeGovernor(7),
              options: _availableGovernors(7),
              enabled:
                  snapshot.controlsAvailable &&
                  !snapshot.busy &&
                  !_tuningLoading &&
                  !_tuningApplying &&
                  _tuningCapabilities != null,
              onSelected: (String name) {
                _applyTuningOption(policy: 7, name: name);
              },
            ),
            const SizedBox(height: 9),
            SurfaceCard(
              child: Column(
                children: <Widget>[
                  PersistenceStatusRow(
                    label: 'Efficiency governor persistence',
                    state: drift0,
                  ),
                  const Divider(height: 14),
                  PersistenceStatusRow(
                    label: 'Performance governor persistence',
                    state: drift4,
                  ),
                  const Divider(height: 14),
                  PersistenceStatusRow(
                    label: 'Prime governor persistence',
                    state: drift7,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const SectionLabel('Storage scheduler'),
            const SizedBox(height: 8),
            NamedChoiceCard(
              title: 'UFS storage scheduler',
              subtitle: 'Queue policy across every detected UFS LUN',
              icon: Icons.storage_rounded,
              accent: Theme.of(context).colorScheme.primary,
              loading: _tuningLoading,
              unavailable: _tuningCapabilities == null && !_tuningLoading,
              selectedName: _activeScheduler(),
              options: _availableSchedulers(),
              enabled:
                  snapshot.controlsAvailable &&
                  !snapshot.busy &&
                  !_tuningLoading &&
                  !_tuningApplying &&
                  _tuningCapabilities != null,
              onSelected: (String name) {
                _applyTuningOption(name: name);
              },
            ),
            const SizedBox(height: 9),
            SurfaceCard(
              child: PersistenceStatusRow(
                label: 'UFS scheduler persistence',
                state: ioDrift,
              ),
            ),
          ],
        );
      },
    );
  }
}
