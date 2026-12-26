import 'dart:ffi' as ffi;
import 'dart:typed_data';

import 'per_app_backend.dart';

Future<List<Map<String, dynamic>>> loadGameMonitorApps() async =>
    (await PerAppBackend.instance.command('GET app.list') as List)
        .map((app) => Map<String, dynamic>.from(app as Map))
        .toList();

Future<Map<String, Uint8List>> loadGameMonitorIcons(List<String> packages) =>
    PerAppBackend.instance.icons(packages);

void openGameMonitorAccess() {
  ffi.DynamicLibrary.open(
    'librodin_essential_host.so',
  ).lookupFunction<ffi.Int32 Function(), int Function()>(
    'rodin_host_open_game_monitor_access',
  )();
}
