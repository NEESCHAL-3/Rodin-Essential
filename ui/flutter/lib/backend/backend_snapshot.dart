import 'backend_connection.dart';

final class RodinBackendSnapshot {
  const RodinBackendSnapshot({
    this.serviceEnabled = true,
    required this.connection,
    required this.actionState,
    required this.chargingWriteState,
    required this.chargingMode,
    required this.batteryCapacity,
    required this.batteryTempTenthsC,
    required this.batteryVoltageUv,
    required this.batteryCurrentUa,
    required this.batteryStatus,
    required this.batteryHealth,
    required this.usbOnline,
    required this.usbType,
    required this.cpuOnlineMask,
    required this.cpuFreqKhz,
    required this.cpuGovernor0,
    required this.cpuGovernor4,
    required this.cpuGovernor7,
    required this.gpuGovernor,
    required this.ufsScheduler,
    required this.touchHal,
    required this.displayHal,
    required this.touchState,
    required this.displayColor,
    required this.displayTemp,
    required this.sunlight,
    required this.silky,
    required this.video,
    required this.dolby,
    required this.performanceProfile,
  });

  final RodinConnectionState connection;
  final bool serviceEnabled;
  bool get controlsAvailable => ready && serviceEnabled;
  String get serviceStatusLabel =>
      connection.serviceLabel(enabled: serviceEnabled);
  String get serviceStatusBadgeLabel => serviceStatusLabel.toUpperCase();
  bool get ready => connection == RodinConnectionState.online;
  final int actionState;
  final int chargingWriteState;
  final int chargingMode;
  final int batteryCapacity;
  final int batteryTempTenthsC;
  final int batteryVoltageUv;
  final int batteryCurrentUa;
  final int batteryStatus;
  final int batteryHealth;
  final int usbOnline;
  final int usbType;
  final int cpuOnlineMask;
  final List<int> cpuFreqKhz;
  final int cpuGovernor0;
  final int cpuGovernor4;
  final int cpuGovernor7;
  final int gpuGovernor;
  final int ufsScheduler;
  final int touchHal;
  final int displayHal;
  final int touchState;
  final int displayColor;
  final int displayTemp;
  final int sunlight;
  final int silky;
  final int video;
  final int dolby;
  final int performanceProfile;

  bool get chargingBoost => chargingMode == 90;
  bool get busy => actionState == 1;
  double? get batteryTempC =>
      batteryTempTenthsC >= 0 ? batteryTempTenthsC / 10.0 : null;
  double? get batteryVoltageV =>
      batteryVoltageUv >= 0 ? batteryVoltageUv / 1000000.0 : null;
  double? get batteryCurrentA => batteryCurrentUa != -9223372036854775808
      ? batteryCurrentUa / 1000000.0
      : null;

  bool cpuOnline(int cpu) =>
      cpu >= 0 && cpu < 32 && (cpuOnlineMask & (1 << cpu)) != 0;
}
