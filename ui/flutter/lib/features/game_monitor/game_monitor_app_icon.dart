import 'dart:io';
import 'dart:typed_data';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/game_monitor_backend.dart';

class GameMonitorAppIcon extends StatelessWidget {
  const GameMonitorAppIcon({super.key, required this.package});
  final String package;
  static final _cache = <String, Future<Uint8List?>>{};
  static final _pending = <String, Completer<Uint8List?>>{};
  static Timer? _timer;
  static Future<Uint8List?> _load(String pkg) {
    final existing = _cache[pkg];
    if (existing != null) return existing;
    final c = Completer<Uint8List?>();
    _pending[pkg] = c;
    _cache[pkg] = c.future;
    _timer ??= Timer(Duration.zero, () async {
      _timer = null;
      final pending = Map.of(_pending);
      _pending.clear();
      final keys = pending.keys.toList();
      for (int i = 0; i < keys.length; i += 24) {
        final batch = keys.skip(i).take(24).toList();
        Map<String, Uint8List> icons = {};
        try {
          icons = await loadGameMonitorIcons(batch);
        } catch (_) {}
        for (final key in batch) {
          pending[key]!.complete(icons[key]);
          if (icons[key] == null) _cache.remove(key);
        }
      }
      while (_cache.length > 256) {
        _cache.remove(_cache.keys.first);
      }
    });
    return c.future;
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    height: 40,
    child: FutureBuilder<Uint8List?>(
      future: Platform.isAndroid ? _load(package) : null,
      builder: (context, s) => s.data == null
          ? Icon(
              Icons.apps_rounded,
              color: Theme.of(context).colorScheme.primary,
            )
          : Image.memory(s.data!, fit: BoxFit.contain),
    ),
  );
}
