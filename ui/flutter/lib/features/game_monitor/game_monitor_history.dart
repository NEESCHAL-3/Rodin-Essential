import 'game_monitor_app_icon.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';

class GameMonitorHistory extends StatefulWidget {
  const GameMonitorHistory({required this.directory});
  final Directory directory;
  @override
  State<GameMonitorHistory> createState() => _GameMonitorHistoryState();
}

class _GameMonitorHistoryState extends State<GameMonitorHistory> {
  late final Future<List<(File, List)>> sessions = _index();
  Future<List<(File, List)>> _index() async {
    if (!await widget.directory.exists()) return [];
    final files = await widget.directory
        .list()
        .where((e) => e is File && e.path.endsWith('.jsonl'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    final result = <(File, List)>[];
    for (final f in files) {
      try {
        final line = await f
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .first;
        final row = jsonDecode(line);
        if (row is List && row.length >= 4 && row.first == 'start')
          result.add((f, row));
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      } on StateError {
        continue;
      }
    }
    return result;
  }

  String? package;
  File? selected;
  Future<_GameSummary>? summary;
  String stamp(List row) {
    final date = DateTime.fromMillisecondsSinceEpoch(row[1] as int);
    return '${MaterialLocalizations.of(context).formatMediumDate(date)} · ${TimeOfDay.fromDateTime(date).format(context)}';
  }

  void open((File, List) entry) => setState(() {
    package = entry.$2[2] as String;
    selected = entry.$1;
    summary = _GameSummary.read(entry.$1);
  });
  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .9,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
      child: FutureBuilder<List<(File, List)>>(
        future: sessions,
        builder: (context, snap) {
          if (snap.hasError)
            return const Center(child: Text('Couldn’t read session history.'));
          if (!snap.hasData)
            return const Center(child: CircularProgressIndicator());
          final groups = <String, List<(File, List)>>{};
          for (final entry in snap.data!) {
            (groups[entry.$2[2] as String] ??= []).add(entry);
          }
          final group = groups[package];
          return ListView(
            key: ValueKey(package),
            children: [
              if (group == null) ...[
                Text(
                  'Performance history',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  groups.isEmpty
                      ? 'Play a selected app to record your first session.'
                      : 'Last 50 sessions, grouped by app',
                ),
                const SizedBox(height: 14),
                for (final g in groups.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SurfaceCard(
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        leading: GameMonitorAppIcon(package: g.key),
                        title: Text(g.value.first.$2[3] as String),
                        subtitle: Text(
                          '${g.value.length} ${g.value.length == 1 ? "session" : "sessions"} · ${stamp(g.value.first.$2)}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => open(g.value.first),
                      ),
                    ),
                  ),
              ] else ...[
                Row(
                  children: [
                    IconButton(
                      tooltip: 'All apps',
                      icon: const Icon(Icons.arrow_back_rounded),
                      onPressed: () => setState(() => package = null),
                    ),
                    GameMonitorAppIcon(package: package!),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        group.first.$2[3] as String,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<File>(
                  key: ValueKey(selected!.path),
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Recorded session',
                  ),
                  items: [
                    for (final e in group)
                      DropdownMenuItem(value: e.$1, child: Text(stamp(e.$2))),
                  ],
                  onChanged: (f) {
                    if (f != null) open(group.firstWhere((e) => e.$1 == f));
                  },
                ),
                const SizedBox(height: 12),
                FutureBuilder<_GameSummary>(
                  key: ValueKey(selected!.path),
                  future: summary,
                  builder: (context, s) {
                    if (s.hasError)
                      return const Text('Couldn’t read this session.');
                    if (!s.hasData) return const LinearProgressIndicator();
                    return s.data!.view(context);
                  },
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class _GameSummary {
  final fps = <Offset>[],
      temperatures = <Offset>[],
      cpu = <Offset>[],
      gpu = <Offset>[];
  double duration = 0;
  static Future<_GameSummary> read(File file) async {
    final result = _GameSummary();
    await for (final line
        in file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      dynamic row;
      try {
        row = jsonDecode(line);
      } on FormatException {
        continue;
      }
      if (row is! List || row.length < 2 || row[1] is! num) continue;
      final seconds = (row[1] as num).toDouble() / 1000;
      if (row[0] == 'end' || row[0] == 'sample')
        result.duration = math.max(result.duration, seconds);
      if (row[0] != 'sample' || row.length < 4) continue;
      result.fps.add(
        Offset(seconds, (row[2] as num?)?.toDouble() ?? double.nan),
      );
      for (final metric in [(4, result.cpu), (5, result.gpu)]) {
        final value = row.length > metric.$1 ? row[metric.$1] : null;
        metric.$2.add(
          Offset(
            seconds,
            value is num && value >= 0 && value <= 100
                ? value.toDouble()
                : double.nan,
          ),
        );
      }
      result.temperatures.add(
        Offset(
          seconds,
          row[3] == null ? double.nan : (row[3] as num).toDouble() / 10,
        ),
      );
    }
    return result;
  }

  double _average(List<Offset> points) {
    final valid = points.where((p) => p.dy.isFinite);
    return valid.isEmpty
        ? double.nan
        : valid.fold<double>(0, (s, p) => s + p.dy) / valid.length;
  }

  Widget view(BuildContext context) {
    final f = fps.map((v) => v.dy).where((v) => v.isFinite).toList();
    final t = temperatures.map((v) => v.dy).where((v) => v.isFinite).toList();
    final avg = f.isEmpty ? double.nan : f.reduce((a, b) => a + b) / f.length;
    final deviation = f.isEmpty
        ? double.nan
        : math.sqrt(
            f.fold<double>(0, (s, v) => s + (v - avg) * (v - avg)) / f.length,
          );
    String number(double v, String unit) =>
        v.isFinite ? '${v.toStringAsFixed(1)}$unit' : '—';
    final metrics = {
      'Average FPS': number(avg, ''),
      'Max FPS': number(f.isEmpty ? double.nan : f.reduce(math.max), ''),
      'Min FPS': number(f.isEmpty ? double.nan : f.reduce(math.min), ''),
      'FPS stability': number(
        avg > 0 && f.length >= 2
            ? (100 * (1 - deviation / avg)).clamp(0, 100)
            : double.nan,
        '%',
      ),
      for (final metric in [('Avg device CPU', cpu), ('Avg device GPU', gpu)])
        metric.$1: number(_average(metric.$2), '%'),
      'Peak battery': number(
        t.isEmpty ? double.nan : t.reduce(math.max),
        ' °C',
      ),
      'Rise from start': number(
        t.isEmpty ? double.nan : t.reduce(math.max) - t.first,
        ' °C',
      ),
    };
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Session · ${duration.toInt() ~/ 60}m ${duration.toInt() % 60}s',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              for (final m in metrics.entries)
                SizedBox(
                  width: 116,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.key, style: Theme.of(context).textTheme.bodySmall),
                      Text(
                        m.value,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          _SessionChart(summary: this),
          Text('FPS stability measures how much the sampled FPS varied.'),
        ],
      ),
    );
  }
}

class _SessionChart extends StatefulWidget {
  const _SessionChart({required this.summary});
  final _GameSummary summary;
  @override
  State<_SessionChart> createState() => _SessionChartState();
}

class _SessionChartState extends State<_SessionChart> {
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final s = widget.summary,
        colors = Theme.of(context).colorScheme,
        theme = Theme.of(context).textTheme;
    final options = [
      ('FPS', 'FPS', s.fps, colors.primary),
      ('CPU', 'Device CPU %', s.cpu, colors.secondary),
      ('GPU', 'Device GPU %', s.gpu, colors.tertiary),
      ('Battery', 'Battery °C', s.temperatures, colors.primary),
    ];
    final metric = options[selected];
    final values = metric.$3.where((p) => p.dy.isFinite).map((p) => p.dy);
    final bounds = values.isEmpty
        ? ''
        : '${values.reduce(math.min).toStringAsFixed(1)} – ${values.reduce(math.max).toStringAsFixed(1)}';
    String time(double seconds) =>
        '${seconds.toInt() ~/ 60}:${(seconds.toInt() % 60).toString().padLeft(2, "0")}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Session timeline', style: theme.titleMedium),
        Wrap(
          spacing: 6,
          children: [
            for (int i = 0; i < options.length; i++)
              ChoiceChip(
                label: Text(options[i].$1),
                selected: i == selected,
                showCheckmark: false,
                onSelected: (_) => setState(() => selected = i),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: Text(metric.$2, style: theme.labelLarge)),
            Text(bounds, style: theme.labelMedium),
          ],
        ),
        if (values.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 22),
            child: Text('No readings available'),
          )
        else ...[
          RepaintBoundary(
            child: SizedBox(
              width: double.infinity,
              height: 108,
              child: CustomPaint(
                painter: _SessionTrace(metric.$3, s.duration, metric.$4),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('0:00', style: theme.labelSmall),
              Text(time(s.duration), style: theme.labelSmall),
            ],
          ),
        ],
        const SizedBox(height: 12),
      ],
    );
  }
}

class _SessionTrace extends CustomPainter {
  _SessionTrace(this.data, this.duration, this.color);
  final List<Offset> data;
  final double duration;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final valid = data.where((p) => p.dy.isFinite);
    if (valid.isEmpty) return;
    final low = valid.map((p) => p.dy).reduce(math.min),
        high = valid.map((p) => p.dy).reduce(math.max);
    final grid = Paint()
      ..color = color.withValues(alpha: .18)
      ..strokeWidth = 1;
    for (final y in [4.0, size.height / 2, size.height - 4]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final path = Path();
    var connected = false;
    double last = 0;
    final pen = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final point in data) {
      if (!point.dy.isFinite) {
        connected = false;
        continue;
      }
      final x = point.dx / math.max(duration, 1) * size.width;
      final y = high == low
          ? size.height / 2
          : 4 + (high - point.dy) / (high - low) * (size.height - 8);
      if (!connected || point.dx - last > 3) {
        path.moveTo(x, y);
        canvas.drawCircle(Offset(x, y), 1, Paint()..color = color);
      } else {
        path.lineTo(x, y);
      }
      connected = true;
      last = point.dx;
    }
    canvas.drawPath(path, pen);
  }

  @override
  bool shouldRepaint(_SessionTrace old) =>
      old.data != data || old.color != color || old.duration != duration;
}
