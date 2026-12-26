import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/diagnostic_row.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/backend/backend_snapshot.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';

class _SliderCard extends StatefulWidget {
  const _SliderCard({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.enabled,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final int value;
  final int min;
  final int max;
  final int defaultValue;
  final bool enabled;
  final bool Function(int) onChanged;

  @override
  State<_SliderCard> createState() => _SliderCardState();
}

class _SliderCardState extends State<_SliderCard> {
  late double _preview;
  bool _dragging = false;
  int? _lastHapticBucket;

  int _safeValue() {
    if (widget.value >= widget.min && widget.value <= widget.max) {
      return widget.value;
    }
    return widget.defaultValue;
  }

  int _hapticBucket(double value) {
    final int span = widget.max - widget.min;
    final int stride = span <= 24 ? 1 : (span / 24).ceil();
    return (value.round() - widget.min) ~/ stride;
  }

  @override
  void initState() {
    super.initState();
    _preview = _safeValue().toDouble();
  }

  @override
  void didUpdateWidget(covariant _SliderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_dragging &&
        (oldWidget.value != widget.value ||
            oldWidget.min != widget.min ||
            oldWidget.max != widget.max)) {
      _preview = _safeValue().toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool known = widget.value >= widget.min && widget.value <= widget.max;

    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                known ? '${_preview.round()}' : '—',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          Slider(
            value: _preview.clamp(widget.min.toDouble(), widget.max.toDouble()),
            min: widget.min.toDouble(),
            max: widget.max.toDouble(),
            divisions: widget.max - widget.min,
            onChangeStart: widget.enabled
                ? (double value) {
                    _lastHapticBucket = _hapticBucket(value);
                    setState(() => _dragging = true);
                  }
                : null,
            onChanged: widget.enabled
                ? (double value) {
                    final int bucket = _hapticBucket(value);
                    if (_lastHapticBucket != bucket) {
                      _lastHapticBucket = bucket;
                      RodinHaptics.frequentSegment();
                    }
                    setState(() => _preview = value);
                  }
                : null,
            onChangeEnd: widget.enabled
                ? (double value) {
                    final int selected = value.round();
                    final bool accepted = widget.onChanged(selected);

                    if (accepted) {
                      RodinHaptics.segment();
                    } else {
                      RodinHaptics.reject();
                    }

                    setState(() {
                      _preview = selected.toDouble();
                      _dragging = false;
                      _lastHapticBucket = null;
                    });
                  }
                : null,
          ),
        ],
      ),
    );
  }
}

class PersistenceStatusRow extends StatelessWidget {
  const PersistenceStatusRow({required this.label, required this.state});

  final String label;
  final int state;

  @override
  Widget build(BuildContext context) {
    return DiagnosticRow(
      label: label,
      good: state == 0,
      detail: state == 0
          ? 'Verified'
          : state == 1
          ? 'Vendor drift detected · guard will reassert'
          : 'No persisted selection yet',
    );
  }
}

class BackendSnapshotBuilder extends StatelessWidget {
  const BackendSnapshotBuilder({required this.source, required this.builder});

  final SnapshotSource source;
  final Widget Function(RodinBackendSnapshot snapshot) builder;

  @override
  Widget build(BuildContext context) {
    return RodinMotionStreamBuilder<RodinBackendSnapshot>(
      stream: source.snapshots,
      readLatest: () => source.latest,
      builder: builder,
    );
  }
}

class InfoBlock extends StatelessWidget {
  const InfoBlock({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.35,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class SwitchCard extends StatelessWidget {
  const SwitchCard({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.stateKnown,
    this.unknownLabel = 'SESSION',
    required this.onChanged,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final bool value;
  final bool enabled;
  final bool stateKnown;
  final String unknownLabel;
  final bool Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 8, 12),
      child: Row(
        children: <Widget>[
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: <Color>[
                  accent.withValues(alpha: value ? 0.24 : 0.13),
                  accent.withValues(alpha: 0.055),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: accent.withValues(alpha: value ? 0.27 : 0.13),
              ),
            ),
            child: Icon(icon, color: accent, size: 21),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!stateKnown) ...<Widget>[
                      const SizedBox(width: 6),
                      StatusPill(
                        label: unknownLabel,
                        accent: colors.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    height: 1.2,
                    fontSize: 11.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            onChanged: enabled
                ? (bool v) {
                    final bool accepted = onChanged(v);
                    if (accepted) {
                      RodinHaptics.toggle(v);
                    } else {
                      RodinHaptics.reject();
                    }
                  }
                : null,
            activeThumbColor: accent,
            activeTrackColor: accent.withValues(alpha: 0.34),
          ),
        ],
      ),
    );
  }
}

class ChoiceOption {
  const ChoiceOption(this.code, this.label);
  final int code;
  final String label;
}

class ChoiceCard extends StatelessWidget {
  const ChoiceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.selectedCode,
    required this.options,
    required this.enabled,
    required this.onSelected,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final int selectedCode;
  final List<ChoiceOption> options;
  final bool enabled;
  final bool Function(int) onSelected;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    ChoiceOption? selected;

    for (final ChoiceOption option in options) {
      if (option.code == selectedCode) {
        selected = option;
      }
    }

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconTile(icon: icon, accent: accent, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.2,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: selected?.label ?? 'UNSET',
                accent: selected == null ? colors.onSurfaceVariant : accent,
              ),
            ],
          ),
          const SizedBox(height: 11),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: <Widget>[
              for (final ChoiceOption option in options)
                ChoiceChip(
                  label: Text(option.label),
                  selected: option.code == selectedCode,
                  onSelected: enabled
                      ? (bool selected) {
                          if (selected) {
                            final bool accepted = onSelected(option.code);
                            if (accepted) {
                              RodinHaptics.segment();
                            } else {
                              RodinHaptics.reject();
                            }
                          }
                        }
                      : null,
                  showCheckmark: false,
                  visualDensity: VisualDensity.compact,
                  selectedColor: accent.withValues(alpha: 0.15),
                  backgroundColor: colors.surfaceContainer.withValues(
                    alpha: 0.46,
                  ),
                  side: BorderSide(
                    color: option.code == selectedCode
                        ? accent.withValues(alpha: 0.38)
                        : colors.outline.withValues(alpha: 0.56),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class NamedChoiceCard extends StatelessWidget {
  const NamedChoiceCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.selectedName,
    required this.options,
    required this.enabled,
    required this.onSelected,
    this.loading = false,
    this.unavailable = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String selectedName;
  final List<String> options;
  final bool enabled;
  final ValueChanged<String> onSelected;
  final bool loading;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool known = options.contains(selectedName);
    final String status = loading
        ? 'LOADING'
        : unavailable
        ? 'UNAVAILABLE'
        : options.isEmpty
        ? 'NO OPTIONS'
        : selectedName.isEmpty
        ? 'UNSET'
        : selectedName;

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              IconTile(icon: icon, accent: accent, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.2,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              StatusPill(
                label: status,
                accent: known ? accent : colors.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 11),
          if (loading || unavailable || options.isEmpty)
            Text(
              loading
                  ? 'Reading kernel capabilities...'
                  : unavailable
                  ? 'Kernel capabilities unavailable'
                  : 'No compatible options detected',
              style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
            )
          else
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: <Widget>[
                for (final String option in options)
                  ChoiceChip(
                    label: Text(option),
                    selected: option == selectedName,
                    onSelected: enabled
                        ? (bool selected) {
                            if (selected) {
                              onSelected(option);
                            }
                          }
                        : null,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selectedColor: accent.withValues(alpha: 0.15),
                    backgroundColor: colors.surfaceContainer.withValues(
                      alpha: 0.46,
                    ),
                    side: BorderSide(
                      color: option == selectedName
                          ? accent.withValues(alpha: 0.38)
                          : colors.outline.withValues(alpha: 0.56),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
