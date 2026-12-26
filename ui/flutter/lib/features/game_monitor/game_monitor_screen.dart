import 'game_monitor_app_icon.dart';
import 'game_monitor_history.dart';
import 'package:rodin_essential_ui/widgets/hub_controls.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:rodin_essential_ui/backend/game_monitor_backend.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class GameMonitorScreen extends StatefulWidget {
  const GameMonitorScreen({
    super.key,
    required this.onBack,
    this.configFile,
    this.loadApps,
    this.openAccess,
  });
  final VoidCallback onBack;
  final File? configFile;
  final Future<List<Map<String, dynamic>>> Function()? loadApps;
  final VoidCallback? openAccess;
  @override
  State<GameMonitorScreen> createState() => _GameMonitorScreenState();
}

class _GameMonitorScreenState extends State<GameMonitorScreen>
    with WidgetsBindingObserver {
  bool locked = false;
  bool dragging = false;
  double scale = 1;
  bool details = false;
  bool landscape = true;
  bool loaded = false;
  String? error;
  Map<String, bool> apps = {};
  Map<String, double> positions = {};
  File get file =>
      widget.configFile ??
      File('${Directory.systemTemp.parent.path}/files/game-monitor.json');
  String get orientation => landscape ? 'landscape' : 'portrait';
  double coord(String axis) =>
      positions['$orientation$axis'] ?? (axis == 'x' ? .03 : .05);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      if (await file.exists()) {
        final data = jsonDecode(await file.readAsString()) as Map;
        scale = ((data['scale'] as num?)?.toDouble() ?? 1).clamp(.75, 1.5);
        details = data['details'] == true;
        locked = data['locked'] == true;
        apps = Map<String, bool>.from(data['apps'] ?? {});
        positions = {
          for (final entry in (data['positions'] as Map? ?? {}).entries)
            entry.key as String: (entry.value as num).toDouble().clamp(0, 1),
        };
      }
      loaded = true;
    } catch (_) {
      error = 'Couldn’t read the saved overlay settings.';
    }
    if (mounted) setState(() {});
  }

  void _save() {
    try {
      final temp = File('${file.path}.tmp');
      file.parent.createSync(recursive: true);
      temp.writeAsStringSync(
        jsonEncode({
          'scale': scale,
          'details': details,
          'locked': locked,
          'apps': apps,
          'positions': positions,
        }),
      );
      temp.renameSync(file.path);
      error = null;
    } on FileSystemException {
      error = 'Couldn’t save the overlay settings.';
    }
    setState(() {});
  }

  Future<void> _choose() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _MonitorAppPicker(
        selected: apps.keys.where((k) => apps[k] == true).toSet(),
        load: widget.loadApps ?? loadGameMonitorApps,
        onChange: (pkg, on) {
          if (on) {
            apps[pkg] = true;
          } else {
            apps.remove(pkg);
          }
          _save();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final selected = apps.values.where((v) => v).length;
    return RodinScrollPage(
      children: [
        DetailHeader(title: 'Game Monitor', onBack: widget.onBack),
        const SizedBox(height: 14),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.open_with_rounded,
                    color: colors.primary,
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Overlay position', style: text.titleMedium),
                  ),
                  Text('${(scale * 100).round()}%', style: text.labelMedium),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                'Sample readings · Drag to move. Pinch to resize.',
                style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: landscape ? 480 : 125),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(21),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          colors.outlineVariant,
                          colors.surfaceContainerHighest,
                          colors.outlineVariant,
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: colors.shadow.withValues(alpha: .14),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: AspectRatio(
                        aspectRatio: landscape ? 2.17 : 1 / 2.17,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final chipWidth = math.min(
                              (details ? 115.0 : 64.0) * scale,
                              constraints.maxWidth,
                            );
                            final chipHeight = (details ? 44.0 : 28.0) * scale;
                            final dx = math.max(
                              0.0,
                              constraints.maxWidth - chipWidth,
                            );
                            final dy = math.max(
                              0.0,
                              constraints.maxHeight - chipHeight,
                            );
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: _OverlayGestures(
                                enabled: loaded,
                                scale: scale,
                                onScale: (value) =>
                                    setState(() => scale = value),
                                onMove: (delta) => setState(() {
                                  dragging = true;
                                  if (dx > 0)
                                    positions['${orientation}x'] =
                                        (coord('x') + delta.dx / dx).clamp(
                                          0,
                                          1,
                                        );
                                  if (dy > 0)
                                    positions['${orientation}y'] =
                                        (coord('y') + delta.dy / dy).clamp(
                                          0,
                                          1,
                                        );
                                }),
                                onEnd: () {
                                  dragging = false;
                                  _save();
                                },
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: CustomPaint(
                                        painter: _FrostedPreview(
                                          colors.brightness,
                                        ),
                                      ),
                                    ),
                                    if (dragging) ...[
                                      Positioned(
                                        left: dx * coord('x') + chipWidth / 2,
                                        top: 0,
                                        bottom: 0,
                                        width: 1,
                                        child: ColoredBox(
                                          color: Colors.white.withValues(
                                            alpha: .5,
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        top: dy * coord('y') + chipHeight / 2,
                                        left: 0,
                                        right: 0,
                                        height: 1,
                                        child: ColoredBox(
                                          color: Colors.white.withValues(
                                            alpha: .5,
                                          ),
                                        ),
                                      ),
                                    ],
                                    Positioned(
                                      left: dx * coord('x'),
                                      top: dy * coord('y'),
                                      width: chipWidth,
                                      height: chipHeight,
                                      child: Semantics(
                                        label: 'Overlay position preview',
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              colors: [
                                                Color(0x61334551),
                                                Color(0x59212C37),
                                              ],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              7 * scale,
                                            ),
                                            border: Border.all(
                                              color: const Color(0x47FFFFFF),
                                              width: .6,
                                            ),
                                          ),
                                          child: DefaultTextStyle.merge(
                                            style: const TextStyle(
                                              shadows: [
                                                Shadow(
                                                  color: Color(0xdd000000),
                                                  blurRadius: 1.5,
                                                  offset: Offset(0, .75),
                                                ),
                                              ],
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 2,
                                                  ),
                                              child: FittedBox(
                                                fit: BoxFit.contain,
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .baseline,
                                                      textBaseline: TextBaseline
                                                          .alphabetic,
                                                      children: [
                                                        const Text(
                                                          '60',
                                                          style: TextStyle(
                                                            fontSize: 17,
                                                            height: 1.1,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 4,
                                                        ),
                                                        const Text(
                                                          'FPS',
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            letterSpacing: .4,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: Color(
                                                              0xffa9dfd2,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    if (details)
                                                      const Text(
                                                        'CPU 32%   GPU 68%',
                                                        style: TextStyle(
                                                          fontFamily:
                                                              'monospace',
                                                          fontSize: 10,
                                                          height: 1.4,
                                                          color: Color(
                                                            0xffdce6e6,
                                                          ),
                                                        ),
                                                      ),
                                                  ],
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
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                      value: true,
                      label: Text('Landscape'),
                      icon: Icon(Icons.stay_current_landscape_rounded),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Portrait'),
                      icon: Icon(Icons.stay_current_portrait_rounded),
                    ),
                  ],
                  selected: {landscape},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) =>
                      setState(() => landscape = v.first),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              SwitchListTile.adaptive(
                value: locked,
                onChanged: loaded
                    ? (v) {
                        locked = v;
                        _save();
                      }
                    : null,
                title: const Text('Lock overlay'),
                subtitle: Text(
                  locked
                      ? 'Touches pass through the counter'
                      : 'Drag to move. Hold the counter, lift, then pinch anywhere to resize.',
                ),
              ),
              const HubControlDivider(),
              SwitchListTile.adaptive(
                value: details,
                onChanged: loaded
                    ? (v) {
                        details = v;
                        _save();
                      }
                    : null,
                title: const Text('Detailed view'),
                subtitle: const Text('Device CPU and GPU usage below FPS'),
              ),
              const HubControlDivider(),
              HubControlRow(
                title: 'Selected apps',
                subtitle: selected == 0
                    ? 'Choose where the counter appears'
                    : '$selected selected',
                icon: Icons.sports_esports_rounded,
                accent: colors.primary,
                onTap: () {
                  if (loaded) _choose();
                },
              ),
              const HubControlDivider(),
              HubControlRow(
                title: 'Overlay access',
                subtitle: 'Enable Rodin Game Monitor in Accessibility',
                icon: Icons.layers_outlined,
                accent: colors.secondary,
                onTap: widget.openAccess ?? openGameMonitorAccess,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          padding: const EdgeInsets.all(10),
          child: HubControlRow(
            title: 'Performance history',
            subtitle: 'Session FPS, stability and battery temperature',
            icon: Icons.timeline_rounded,
            accent: colors.primary,
            onTap: () => showModalBottomSheet<void>(
              context: context,
              useSafeArea: true,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => GameMonitorHistory(
                directory: Directory('${file.parent.path}/game-history'),
              ),
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(error!, style: TextStyle(color: colors.error)),
          ),
      ],
    );
  }
}

class _MonitorAppPicker extends StatefulWidget {
  const _MonitorAppPicker({
    required this.selected,
    required this.load,
    required this.onChange,
  });
  final Set<String> selected;
  final Future<List<Map<String, dynamic>>> Function() load;
  final void Function(String, bool) onChange;
  @override
  State<_MonitorAppPicker> createState() => _MonitorAppPickerState();
}

class _MonitorAppPickerState extends State<_MonitorAppPicker> {
  late Future<List<Map<String, dynamic>>> apps;
  String query = '';
  bool system = false;
  @override
  void initState() {
    super.initState();
    apps = widget.load();
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .85,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Selected apps', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            onChanged: (v) => setState(() => query = v.toLowerCase().trim()),
            decoration: const InputDecoration(
              hintText: 'Search installed apps',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show system apps'),
            value: system,
            onChanged: (v) => setState(() => system = v),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: apps,
              builder: (context, snap) {
                if (snap.hasError)
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(() => apps = widget.load()),
                      child: const Text('Retry app list'),
                    ),
                  );
                if (!snap.hasData)
                  return const Center(child: CircularProgressIndicator());
                final list =
                    snap.data!
                        .where(
                          (a) =>
                              (system ||
                                  a['system'] != true ||
                                  widget.selected.contains(a['package'])) &&
                              '${a['label']} ${a['package']}'
                                  .toLowerCase()
                                  .contains(query),
                        )
                        .toList()
                      ..sort(
                        (a, b) => '${a['label']}'.toLowerCase().compareTo(
                          '${b['label']}'.toLowerCase(),
                        ),
                      );
                if (list.isEmpty)
                  return const Center(child: Text('No matching apps'));
                final selected = list
                    .where((app) => widget.selected.contains(app['package']))
                    .toList();
                final available = list
                    .where((app) => !widget.selected.contains(app['package']))
                    .toList();
                final rows = <Object>[
                  if (selected.isNotEmpty) 'Monitoring · ${selected.length}',
                  ...selected,
                  if (available.isNotEmpty) 'Available · ${available.length}',
                  ...available,
                ];
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    if (row is String)
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(0, 16, 0, 4),
                        child: Text(
                          row,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      );
                    final app = row as Map<String, dynamic>,
                        pkg = app['package'] as String;
                    return CheckboxListTile(
                      secondary: GameMonitorAppIcon(
                        key: ValueKey(pkg),
                        package: pkg,
                      ),
                      contentPadding: EdgeInsets.zero,
                      title: Text('${app['label'] ?? pkg}'),
                      subtitle: Text(
                        pkg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      value: widget.selected.contains(pkg),
                      onChanged: (v) {
                        final on = v == true;
                        setState(() {
                          if (on) {
                            widget.selected.add(pkg);
                          } else {
                            widget.selected.remove(pkg);
                          }
                        });
                        widget.onChange(pkg, on);
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class _OverlayGestures extends StatefulWidget {
  const _OverlayGestures({
    required this.enabled,
    required this.scale,
    required this.onScale,
    required this.onMove,
    required this.onEnd,
    required this.child,
  });
  final bool enabled;
  final double scale;
  final ValueChanged<double> onScale;
  final ValueChanged<Offset> onMove;
  final VoidCallback onEnd;
  final Widget child;
  @override
  State<_OverlayGestures> createState() => _OverlayGesturesState();
}

class _OverlayGesturesState extends State<_OverlayGestures> {
  final points = <int, Offset>{};
  double span = 0, base = 1;
  bool pinched = false, changed = false;
  double get distance => (points.values.first - points.values.last).distance;
  void finish(int id) {
    points.remove(id);
    if (points.length == 2) {
      span = distance;
      base = widget.scale;
    }
    if (points.isEmpty) {
      if (changed) widget.onEnd();
      pinched = false;
      changed = false;
    }
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      EagerGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            EagerGestureRecognizer.new,
            (_) {},
          ),
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (!widget.enabled) return;
        points[e.pointer] = e.position;
        if (points.length == 2) {
          pinched = true;
          span = distance;
          base = widget.scale;
        }
      },
      onPointerMove: (e) {
        if (!points.containsKey(e.pointer)) return;
        points[e.pointer] = e.position;
        if (points.length == 2 && span > 0) {
          changed = true;
          widget.onScale((base * distance / span).clamp(.75, 1.5));
        } else if (points.length == 1 && !pinched) {
          changed = true;
          widget.onMove(e.delta);
        }
      },
      onPointerUp: (e) => finish(e.pointer),
      onPointerCancel: (e) => finish(e.pointer),
      child: widget.child,
    ),
  );
}

class _FrostedPreview extends CustomPainter {
  const _FrostedPreview(this.brightness);
  final Brightness brightness;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = brightness == Brightness.dark;
    final rect = Offset.zero & size;
    final base = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [Color(0xff25364b), Color(0xff183e47), Color(0xff272b45)]
            : const [Color(0xffd8e6ee), Color(0xffaccdcf), Color(0xffb8bfd9)],
      ).createShader(rect);
    canvas.drawRect(rect, base);
    final radius = size.shortestSide;
    void glow(Offset center, double scale, Color color) {
      final area = Rect.fromCircle(center: center, radius: radius * scale);
      canvas.drawOval(
        area,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withAlpha(0)],
          ).createShader(area),
      );
    }

    glow(
      Offset(size.width * .25, size.height * .25),
      .95,
      const Color(0x8876d8bc),
    );
    glow(
      Offset(size.width * .88, size.height * .76),
      .85,
      const Color(0x887787d0),
    );
    final fold = Path()
      ..moveTo(-size.width * .1, size.height * .88)
      ..cubicTo(
        size.width * .34,
        size.height * .92,
        size.width * .46,
        size.height * .05,
        size.width * 1.1,
        size.height * .16,
      );
    canvas.drawPath(
      fold,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * .18
        ..color = Colors.white.withAlpha(dark ? 46 : 115)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * .09),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(.6), const Radius.circular(16)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Colors.white.withAlpha(dark ? 48 : 136),
    );
  }

  @override
  bool shouldRepaint(_FrostedPreview old) => old.brightness != brightness;
}
