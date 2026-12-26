import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rodin_essential_ui/backend/backend_connection.dart';
import 'package:rodin_essential_ui/backend/backend_snapshot.dart';
import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/features/charging/charging_screen.dart';

void main() {
  testWidgets('bypass uses injected command and verified snapshot readback', (
    tester,
  ) async {
    final backend = _ChargingBackend();
    addTearDown(backend.updates.close);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChargingScreen(
            onBack: () {},
            backend: backend,
            focusRequest: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(backend.refreshes, 1);

    final toggle = find.byType(Switch).first;
    expect(tester.widget<Switch>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pump();
    expect(backend.requests, [true]);
    expect(find.text('APPLYING'), findsOneWidget);
    await tester.tap(toggle);
    await tester.pump();
    expect(backend.requests, [true]);

    backend.bypassChargingEnabled = true;
    backend.updates.add(backend.latest);
    await tester.pumpAndSettle();

    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(find.text('APPLYING'), findsNothing);
    expect(backend.requests, [true]);
  });
}

class _ChargingBackend implements ChargingBackend {
  final updates = StreamController<RodinBackendSnapshot>.broadcast();
  final requests = <bool>[];
  int refreshes = 0;

  @override
  Stream<RodinBackendSnapshot> get snapshots => updates.stream;

  @override
  final latest = const RodinBackendSnapshot(
    connection: RodinConnectionState.online,
    actionState: 0,
    chargingWriteState: 0,
    chargingMode: 0,
    batteryCapacity: 70,
    batteryTempTenthsC: 300,
    batteryVoltageUv: 4000000,
    batteryCurrentUa: 0,
    batteryStatus: 1,
    batteryHealth: 1,
    usbOnline: 1,
    usbType: 0,
    cpuOnlineMask: 0,
    cpuFreqKhz: [],
    cpuGovernor0: 0,
    cpuGovernor4: 0,
    cpuGovernor7: 0,
    gpuGovernor: 0,
    ufsScheduler: 0,
    touchHal: 0,
    displayHal: 0,
    touchState: 0,
    displayColor: 0,
    displayTemp: 0,
    sunlight: 0,
    silky: 0,
    video: 0,
    dolby: 0,
    performanceProfile: 0,
  );

  @override
  bool bypassChargingEnabled = false;
  @override
  bool get bypassChargingSupported => true;
  @override
  bool get bypassHardwareActive => false;
  @override
  int get bypassPhase => 0;
  @override
  int get bypassThreshold => 80;
  @override
  int get chargingAdapterWatts => 0;
  @override
  bool get chargingControlSupported => true;
  @override
  int get chargingLiveMilliwatts => 0;

  @override
  void refresh() => refreshes++;

  @override
  bool setBypassCharging(bool enabled) {
    requests.add(enabled);
    return true;
  }

  @override
  bool setBypassThreshold(int percent) => false;

  @override
  bool setChargingProfile(int watts) => false;
}
