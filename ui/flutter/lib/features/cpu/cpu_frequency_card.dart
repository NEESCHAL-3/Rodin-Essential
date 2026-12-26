import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/frequency_controls.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';

class CpuFrequencyCard extends StatefulWidget {
  const CpuFrequencyCard({
    required this.backend,
    required this.policy,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.currentMhz,
    required this.targetMinMhz,
    required this.targetMaxMhz,
    required this.liveMinMhz,
    required this.liveMaxMhz,
    required this.availableMhz,
    required this.governorCode,
    required this.writeAck,
    required this.drift,
    required this.enabled,
    required this.onFeedback,
  });

  final CpuBackend backend;
  final int policy;
  final String title;
  final String subtitle;
  final Color accent;
  final int currentMhz;
  final int targetMinMhz;
  final int targetMaxMhz;
  final int liveMinMhz;
  final int liveMaxMhz;
  final List<int> availableMhz;
  final int governorCode;
  final int writeAck;
  final int drift;
  final bool enabled;
  final void Function(String, String, IconData, Color) onFeedback;

  @override
  State<CpuFrequencyCard> createState() => _CpuFrequencyCardState();
}

class _CpuFrequencyCardState extends State<CpuFrequencyCard> {
  int _minimumMhz = -1;
  int _maximumMhz = -1;
  bool _exactLock = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _syncFromBackend(force: true);
  }

  @override
  void didUpdateWidget(covariant CpuFrequencyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncFromBackend();
  }

  int _nearestAvailable(int requested) {
    final List<int> available = widget.availableMhz;
    if (available.isEmpty) return -1;
    if (requested <= 0) return available.first;

    int nearest = available.first;
    int distance = (nearest - requested).abs();
    for (final int frequency in available.skip(1)) {
      final int nextDistance = (frequency - requested).abs();
      if (nextDistance < distance) {
        nearest = frequency;
        distance = nextDistance;
      }
    }
    return nearest;
  }

  void _syncFromBackend({bool force = false}) {
    if (widget.availableMhz.isEmpty || (_dirty && !force)) return;

    final bool custom = widget.targetMinMhz > 0 && widget.targetMaxMhz > 0;
    final int requestedMin = custom ? widget.targetMinMhz : widget.liveMinMhz;
    final int requestedMax = custom ? widget.targetMaxMhz : widget.liveMaxMhz;
    _minimumMhz = _nearestAvailable(requestedMin);
    _maximumMhz = _nearestAvailable(requestedMax);

    if (_minimumMhz > _maximumMhz) {
      final int swap = _minimumMhz;
      _minimumMhz = _maximumMhz;
      _maximumMhz = swap;
    }
    _exactLock = custom && _minimumMhz == _maximumMhz;
  }

  int _frequencyIndex(int frequency) {
    final int exact = widget.availableMhz.indexOf(frequency);
    if (exact >= 0) return exact;
    return widget.availableMhz.indexOf(_nearestAvailable(frequency));
  }

  String _frequencyLabel(int mhz) {
    if (mhz <= 0) return '—';
    if (mhz >= 1000) {
      final int hundredths = (mhz * 100) ~/ 1000;
      final String value = (hundredths / 100).toStringAsFixed(
        hundredths % 10 == 0 ? 1 : 2,
      );
      return '$value GHz';
    }
    return '$mhz MHz';
  }

  String _governorLabel() => switch (widget.governorCode) {
    0 => 'sugov_ext',
    1 => 'conservative',
    2 => 'powersave',
    3 => 'performance',
    4 => 'schedutil',
    _ => 'Detecting',
  };

  void _setExactLock(bool lock) {
    if (_exactLock == lock || widget.availableMhz.isEmpty) return;
    RodinHaptics.segment();
    setState(() {
      _exactLock = lock;
      if (lock) {
        final int target = _maximumMhz > 0
            ? _maximumMhz
            : widget.availableMhz.last;
        _minimumMhz = target;
        _maximumMhz = target;
      } else if (_minimumMhz == _maximumMhz) {
        _minimumMhz = widget.availableMhz.first;
      }
      _dirty = true;
    });
  }

  void _apply() {
    if (!widget.enabled ||
        widget.availableMhz.isEmpty ||
        _minimumMhz <= 0 ||
        _maximumMhz <= 0) {
      RodinHaptics.reject();
      return;
    }

    final bool accepted = widget.backend.setCpuClusterFreqRange(
      widget.policy,
      _minimumMhz,
      _maximumMhz,
    );
    if (!accepted) {
      RodinHaptics.reject();
      return;
    }

    RodinHaptics.confirm();
    setState(() => _dirty = false);
    widget.onFeedback(
      _exactLock ? 'EXACT LOCK REQUESTED' : 'FREQUENCY RANGE REQUESTED',
      _exactLock
          ? '${widget.title} · ${_frequencyLabel(_maximumMhz)}'
          : '${widget.title} · ${_frequencyLabel(_minimumMhz)} – ${_frequencyLabel(_maximumMhz)}',
      _exactLock ? Icons.lock_rounded : Icons.tune_rounded,
      widget.accent,
    );
  }

  void _reset() {
    if (!widget.enabled) {
      RodinHaptics.reject();
      return;
    }

    final bool accepted = widget.backend.resetCpuClusterFreqRange(
      widget.policy,
    );
    if (!accepted) {
      RodinHaptics.reject();
      return;
    }

    RodinHaptics.confirm();
    setState(() {
      _dirty = false;
      _exactLock = false;
      if (widget.availableMhz.isNotEmpty) {
        _minimumMhz = widget.availableMhz.first;
        _maximumMhz = widget.availableMhz.last;
      }
    });
    widget.onFeedback(
      'OEM RANGE REQUESTED',
      '${widget.title} returned to OEM-managed limits',
      Icons.restart_alt_rounded,
      widget.accent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool custom = widget.targetMinMhz > 0 && widget.targetMaxMhz > 0;
    final bool tableReady = widget.availableMhz.isNotEmpty;
    final int maxIndex = tableReady ? widget.availableMhz.length - 1 : 0;
    final int minIndex = tableReady
        ? _frequencyIndex(_minimumMhz).clamp(0, maxIndex)
        : 0;
    final int selectedMaxIndex = tableReady
        ? _frequencyIndex(_maximumMhz).clamp(0, maxIndex)
        : 0;
    final String stateLabel = _dirty
        ? 'EDITING'
        : !custom
        ? 'OEM'
        : widget.targetMinMhz == widget.targetMaxMhz
        ? 'LOCKED'
        : 'RANGE';
    final String verification = !custom
        ? 'OEM managed'
        : widget.drift == 0
        ? 'Target verified'
        : widget.writeAck == 0
        ? 'Write not verified'
        : 'Saved target · live limit differs';

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: widget.accent,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.45),
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontSize: 10.8,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(label: stateLabel, accent: widget.accent),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: widget.accent.withValues(alpha: 0.075),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: widget.accent.withValues(alpha: 0.22)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: CpuFrequencyMetric(
                    label: 'CURRENT',
                    value: _frequencyLabel(widget.currentMhz),
                    accent: widget.accent,
                  ),
                ),
                Container(
                  width: 1,
                  height: 35,
                  color: colors.outline.withValues(alpha: 0.28),
                ),
                Expanded(
                  child: CpuFrequencyMetric(
                    label: 'LIVE LIMITS',
                    value:
                        '${_frequencyLabel(widget.liveMinMhz)} – ${_frequencyLabel(widget.liveMaxMhz)}',
                    accent: widget.accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Live governor: ${_governorLabel()}',
                  style: TextStyle(
                    fontSize: 10.8,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Text(
                tableReady
                    ? '${widget.availableMhz.length} supported clocks'
                    : 'Reading clock table',
                style: TextStyle(
                  fontSize: 10.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: CpuModeButton(
                  label: 'Dynamic Range',
                  icon: Icons.swap_horiz_rounded,
                  selected: !_exactLock,
                  accent: widget.accent,
                  enabled: widget.enabled && tableReady,
                  onTap: () => _setExactLock(false),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CpuModeButton(
                  label: 'Exact Lock',
                  icon: Icons.lock_rounded,
                  selected: _exactLock,
                  accent: widget.accent,
                  enabled: widget.enabled && tableReady,
                  onTap: () => _setExactLock(true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: !tableReady
                ? SizedBox(
                    key: const ValueKey<String>('loading'),
                    height: 54,
                    child: Center(
                      child: Text(
                        'Waiting for the kernel frequency table…',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    ),
                  )
                : _exactLock
                ? Column(
                    key: const ValueKey<String>('lock'),
                    children: <Widget>[
                      CpuRangeLabels(
                        leftLabel: 'LOCK TARGET',
                        leftValue: _frequencyLabel(_maximumMhz),
                        rightLabel: 'MIN = MAX',
                        rightValue: '${_maximumMhz} MHz',
                        accent: widget.accent,
                      ),
                      Slider(
                        value: selectedMaxIndex.toDouble(),
                        min: 0,
                        max: maxIndex.toDouble(),
                        divisions: maxIndex > 0 ? maxIndex : null,
                        label: _frequencyLabel(_maximumMhz),
                        activeColor: widget.accent,
                        onChangeStart: widget.enabled
                            ? (_) => RodinHaptics.segment()
                            : null,
                        onChanged: widget.enabled
                            ? (double value) {
                                final int target =
                                    widget.availableMhz[value.round()];
                                if (target == _maximumMhz) return;
                                setState(() {
                                  _minimumMhz = target;
                                  _maximumMhz = target;
                                  _dirty = true;
                                });
                                RodinHaptics.frequentSegment();
                              }
                            : null,
                        onChangeEnd: widget.enabled
                            ? (_) => RodinHaptics.confirm()
                            : null,
                      ),
                    ],
                  )
                : Column(
                    key: const ValueKey<String>('range'),
                    children: <Widget>[
                      CpuRangeLabels(
                        leftLabel: 'MINIMUM',
                        leftValue: _frequencyLabel(_minimumMhz),
                        rightLabel: 'MAXIMUM',
                        rightValue: _frequencyLabel(_maximumMhz),
                        accent: widget.accent,
                      ),
                      RangeSlider(
                        values: RangeValues(
                          minIndex.toDouble(),
                          selectedMaxIndex.toDouble(),
                        ),
                        min: 0,
                        max: maxIndex.toDouble(),
                        divisions: maxIndex > 0 ? maxIndex : null,
                        labels: RangeLabels(
                          _frequencyLabel(_minimumMhz),
                          _frequencyLabel(_maximumMhz),
                        ),
                        activeColor: widget.accent,
                        onChangeStart: widget.enabled
                            ? (_) => RodinHaptics.segment()
                            : null,
                        onChanged: widget.enabled
                            ? (RangeValues values) {
                                final int minimum =
                                    widget.availableMhz[values.start.round()];
                                final int maximum =
                                    widget.availableMhz[values.end.round()];
                                if (minimum == _minimumMhz &&
                                    maximum == _maximumMhz) {
                                  return;
                                }
                                setState(() {
                                  _minimumMhz = minimum;
                                  _maximumMhz = maximum;
                                  _dirty = true;
                                });
                                RodinHaptics.frequentSegment();
                              }
                            : null,
                        onChangeEnd: widget.enabled
                            ? (_) => RodinHaptics.confirm()
                            : null,
                      ),
                    ],
                  ),
          ),
          Row(
            children: [
              Icon(
                widget.drift == 1 ? Icons.sync_rounded : Icons.verified_rounded,
                size: 14,
                color: widget.drift == 1
                    ? colors.onSurfaceVariant
                    : widget.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  verification,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                TextButton.icon(
                  onPressed: widget.enabled ? _reset : null,
                  icon: const Icon(Icons.restart_alt_rounded, size: 17),
                  label: const Text('OEM Reset'),
                ),
                FilledButton.tonalIcon(
                  onPressed: widget.enabled && tableReady && _dirty
                      ? _apply
                      : null,
                  icon: Icon(
                    _exactLock ? Icons.lock_rounded : Icons.check_rounded,
                    size: 17,
                  ),
                  label: const Text('Apply'),
                  style: FilledButton.styleFrom(
                    foregroundColor: widget.accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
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
