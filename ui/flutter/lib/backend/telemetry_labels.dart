import 'package:rodin_essential_ui/backend/backend_snapshot.dart';

int rodinOnlineCoreCount(RodinBackendSnapshot snapshot) {
  int count = 0;

  for (int cpu = 0; cpu < 8; cpu += 1) {
    if (snapshot.cpuOnline(cpu)) {
      count += 1;
    }
  }

  return count;
}

String rodinPerformanceLabel(int profile) {
  return switch (profile) {
    0 => 'Stock Balanced',
    1 => 'Gaming Dynamic',
    2 => 'Battery Saver',
    3 => 'Extreme Beast',
    _ => 'Stock Balanced',
  };
}

String rodinTouchLabel(int profile) {
  return switch (profile) {
    1 => '240 Hz',
    2 => '480 Hz',
    3 => 'Super Touch',
    _ => 'OEM Control',
  };
}
