import 'backend_snapshot.dart';
import 'system_colors_state.dart';

/// Read-only feed of complete snapshots from the native cache.
abstract interface class SnapshotSource {
  RodinBackendSnapshot get latest;
  Stream<RodinBackendSnapshot> get snapshots;
}

/// Common diagnostics used by the UI while older FFI fields still use numeric keys.
abstract interface class HardwareTelemetry implements SnapshotSource {
  int extendedValue(int key);
  void refresh();
}

abstract interface class NavigationBackend {
  int consumeBackGesture();
  bool consumeBackRequest();
  bool consumeBypassSettingsRequest();
  bool listenBackGesture(void Function(int) onEvent);
  bool setBackIntercept(bool enabled);
  void stopBackGesture();
}

abstract interface class PhotoPermissionBackend {
  int photoPermissionState();
  bool requestPhotoPermission();
}

abstract interface class ServiceSettingsBackend implements SnapshotSource {
  int extendedValue(int key);
  bool resetAllSettings();
  int get serviceActionState;
  bool get serviceEnabled;
  bool setServiceEnabled(bool enabled);
}

abstract interface class DisplayBackend implements HardwareTelemetry {
  bool resetExpertDisplay();
  bool setDisplayColor(int mode);
  bool setDisplayTemperature(int mode);
  bool setDolbyVision(bool enabled);
  bool setExpertChannel(int channel, int value);
  bool setExpertGamut(int gamut);
  bool setSilky(bool enabled);
  bool setSunlight(bool enabled);
  bool setVideoEnhancement(bool enabled);
}

abstract interface class ResolutionBackend implements HardwareTelemetry {
  bool haptic(int kind);
  bool resetDisplayResolution();
  bool setDisplayResolution(int width, int height, [int density = 0]);
}

abstract interface class TouchBackend implements HardwareTelemetry {
  bool setTouchProfile(int profile);
}

abstract interface class CpuBackend implements HardwareTelemetry {
  List<int> cpuAvailableFrequencies(int policy);
  int cpuFrequencyDrift(int policy);
  int cpuLiveMaxFrequency(int policy);
  int cpuLiveMinFrequency(int policy);
  int cpuTargetMaxFrequency(int policy);
  int cpuTargetMinFrequency(int policy);
  bool resetCpuClusterFreqRange(int policy);
  bool setCpuClusterFreqRange(int policy, int minMhz, int maxMhz);
  bool setCpuCoreOnline(int cpu, bool online);
  bool setCpuManualMode(bool enabled);
}

abstract interface class GpuBackend implements HardwareTelemetry {
  bool setGpuDevfreqGovernor(int code);
  bool setGpuPowerPolicy(int policyCode);
  bool setPerformanceProfile(int profile);
}

abstract interface class ZramBackend implements HardwareTelemetry {
  bool compactZram();
  bool setZramAlgorithm(int algCode);
  bool setZramSize(int sizeMb);
  bool setZramSwappiness(int swappiness);
}

abstract interface class ChargingBackend implements SnapshotSource {
  bool get bypassChargingEnabled;
  bool get bypassChargingSupported;
  bool get bypassHardwareActive;
  int get bypassPhase;
  int get bypassThreshold;
  int get chargingAdapterWatts;
  bool get chargingControlSupported;
  int get chargingLiveMilliwatts;
  void refresh();
  bool setBypassCharging(bool enabled);
  bool setBypassThreshold(int percent);
  bool setChargingProfile(int watts);
}

abstract interface class SystemColorsBackend implements SnapshotSource {
  bool refreshSystemColorContrast();
  bool refreshSystemColors();
  bool setSystemColorContrast(int level);
  bool setSystemColors(int seed, int style);
  RodinSystemColorsState get systemColors;
  RodinSystemColorsSelection? get systemColorsSelection;
  bool useWallpaperSystemColors();
}

abstract interface class SupportLinks {
  bool openSupportLink(int code);
}

abstract interface class NativeHaptics {
  bool haptic(int kind);
}
