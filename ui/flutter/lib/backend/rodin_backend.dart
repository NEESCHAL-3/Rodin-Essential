import 'dart:async';
import 'dart:ffi' as ffi;

import 'backend_connection.dart';
import 'backend_snapshot.dart';
import 'feature_backends.dart';
import 'system_colors_state.dart';
import 'system_colors_preferences.dart';
import 'system_colors_monitor.dart';
export 'backend_connection.dart';
export 'backend_snapshot.dart';
export 'system_colors_state.dart';

typedef _BackendGetNative = ffi.Int32 Function(ffi.Int32);
typedef _BackendGetDart = int Function(int);
typedef _BackendSetNative = ffi.Int32 Function(ffi.Int32, ffi.Int32, ffi.Int32);
typedef _BackendSetDart = int Function(int, int, int);
typedef _BackEventNative = ffi.Void Function(ffi.Int32);
typedef _BackListenerNative =
    ffi.Void Function(ffi.Pointer<ffi.NativeFunction<_BackEventNative>>);
typedef _BackListenerDart =
    void Function(ffi.Pointer<ffi.NativeFunction<_BackEventNative>>);

typedef _I32Native = ffi.Int32 Function();
typedef _I32Dart = int Function();
typedef _I64Native = ffi.Int64 Function();
typedef _I64Dart = int Function();
typedef _U32Native = ffi.Uint32 Function();
typedef _U32Dart = int Function();
typedef _U32ToI64Native = ffi.Int64 Function(ffi.Uint32);
typedef _U32ToI64Dart = int Function(int);
typedef _SetI32Native = ffi.Int32 Function(ffi.Int32);
typedef _SetI32Dart = int Function(int);
typedef _I32ToI32Native = ffi.Int32 Function(ffi.Int32);
typedef _I32ToI32Dart = int Function(int);
typedef _SetTwoI32Native = ffi.Int32 Function(ffi.Int32, ffi.Int32);
typedef _SetTwoI32Dart = int Function(int, int);

final class RodinBackend
    implements
        HardwareTelemetry,
        NavigationBackend,
        PhotoPermissionBackend,
        ServiceSettingsBackend,
        DisplayBackend,
        ResolutionBackend,
        TouchBackend,
        CpuBackend,
        GpuBackend,
        ZramBackend,
        ChargingBackend,
        SystemColorsBackend,
        SupportLinks,
        NativeHaptics {
  RodinBackend._();
  static final RodinBackend instance = RodinBackend._();

  ffi.DynamicLibrary? _lib;
  Timer? _timer;
  RodinSystemColorsMonitor? _paletteMonitor;
  RodinSystemColorsMonitor? _contrastMonitor;
  bool _started = false;

  final StreamController<RodinBackendSnapshot> _controller =
      StreamController<RodinBackendSnapshot>.broadcast(sync: true);
  final Map<int, List<int>> _cpuFrequencyTables = <int, List<int>>{};

  late _I32Dart _startNative;
  late _I32Dart _refreshNative;
  late _I32Dart _readyNative;
  late _I32Dart _actionStateNative;
  late _I32Dart _chargingWriteStateNative;
  late _I32Dart _chargingModeNative;
  late _SetI32Dart _setChargingModeNative;
  late _SetI32Dart _setBypassChargingNative;
  late _I32Dart _batteryCapacityNative;
  late _I32Dart _batteryTempNative;
  late _I64Dart _batteryVoltageNative;
  late _I64Dart _batteryCurrentNative;
  late _I32Dart _batteryStatusNative;
  late _I32Dart _batteryHealthNative;
  late _I32Dart _usbOnlineNative;
  late _I32Dart _usbTypeNative;
  late _U32Dart _cpuOnlineMaskNative;
  late _U32ToI64Dart _cpuFreqNative;
  late _I32ToI32Dart _cpuGovernorNative;
  late _SetTwoI32Dart _setCpuGovernorNative;
  late _I32ToI32Dart _cpuAvailableCountNative;
  late _SetTwoI32Dart _cpuAvailableFreqNative;
  late _I32Dart _gpuGovernorNative;
  late _SetI32Dart _setGpuGovernorNative;
  late _I32Dart _ufsSchedulerNative;
  late _SetI32Dart _setUfsSchedulerNative;
  late _I32Dart _touchHalNative;
  late _I32Dart _displayHalNative;
  late _I32Dart _touchStateNative;
  late _SetI32Dart _setTouchStateNative;
  late _I32Dart _displayColorNative;
  late _SetI32Dart _setDisplayColorNative;
  late _I32Dart _displayTempNative;
  late _SetI32Dart _setDisplayTempNative;
  late _I32Dart _sunlightNative;
  late _SetI32Dart _setSunlightNative;
  late _I32Dart _silkyNative;
  late _SetI32Dart _setSilkyNative;
  late _I32Dart _videoNative;
  late _SetI32Dart _setVideoNative;
  late _I32Dart _dolbyNative;
  late _SetI32Dart _setDolbyNative;
  late _I32Dart _performanceNative;
  late _SetI32Dart _setPerformanceNative;
  late _SetI32Dart _openSupportLinkNative;
  late _I32Dart _photoPermissionStateNative;
  late _I32Dart _requestPhotoPermissionNative;
  late _SetI32Dart _hapticNative;
  late _BackendGetDart _backendGetNative;
  late _BackendSetDart _backendSetNative;
  late _SetI32Dart _setBackInterceptNative;
  late _I32Dart _consumeBackRequestNative;
  _I32Dart? _consumeBackGestureNative;
  _I32Dart? _consumeBypassSettingsNative;
  _BackListenerDart? _setBackListenerNative;
  ffi.NativeCallable<_BackEventNative>? _backListener;

  RodinBackendSnapshot _latest = const RodinBackendSnapshot(
    connection: RodinConnectionState.connecting,
    actionState: 0,
    chargingWriteState: 0,
    chargingMode: -1,
    batteryCapacity: -1,
    batteryTempTenthsC: -1,
    batteryVoltageUv: -1,
    batteryCurrentUa: -9223372036854775808,
    batteryStatus: -1,
    batteryHealth: -1,
    usbOnline: -1,
    usbType: -1,
    cpuOnlineMask: 0,
    cpuFreqKhz: <int>[-1, -1, -1, -1, -1, -1, -1, -1],
    cpuGovernor0: -1,
    cpuGovernor4: -1,
    cpuGovernor7: -1,
    gpuGovernor: -1,
    ufsScheduler: -1,
    touchHal: 0,
    displayHal: 0,
    touchState: -1,
    displayColor: -1,
    displayTemp: -1,
    sunlight: -1,
    silky: -1,
    video: -1,
    dolby: -1,
    performanceProfile: -1,
  );

  @override
  RodinBackendSnapshot get latest => _latest;
  @override
  Stream<RodinBackendSnapshot> get snapshots => _controller.stream;
  bool get started => _started;

  RodinSystemColorsSelection? _systemColorsSelection;
  @override
  RodinSystemColorsSelection? get systemColorsSelection =>
      _systemColorsSelection;
  int _systemColorsRevision = 0;
  Future<void> _systemColorsSave = Future<void>.value();

  Future<void> _loadSystemColorsSelection() async {
    final RodinSystemColorsSelection? selection =
        await RodinSystemColorsPreferences.read();
    // An actual readback that finished meanwhile always wins over the hint.
    if (_systemColorsRevision == 0 && selection != _systemColorsSelection) {
      _systemColorsSelection = selection;
      _controller.add(_latest);
    }
  }

  void _rememberSystemColors() {
    final RodinSystemColorsState palette = systemColors;
    if (!palette.ready ||
        !palette.hasReadback ||
        palette.revision == _systemColorsRevision)
      return;
    final bool firstRead = _systemColorsRevision == 0;
    _systemColorsRevision = palette.revision;
    final RodinSystemColorsSelection? selection =
        RodinSystemColorsSelection.fromNative(palette);
    if (selection == _systemColorsSelection && !firstRead) return;
    _systemColorsSelection = selection;
    // Serialize these small writes so an older completion cannot replace a
    // newer confirmed selection. This is not a background system reapply.
    _systemColorsSave = _systemColorsSave.then(
      (_) => RodinSystemColorsPreferences.write(selection),
    );
  }

  bool start() {
    if (_started) return true;
    try {
      final ffi.DynamicLibrary lib = ffi.DynamicLibrary.open(
        'librodin_essential_host.so',
      );
      _startNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_start',
      );
      _refreshNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_refresh',
      );
      _readyNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_ready',
      );
      _actionStateNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_action_state',
      );
      _chargingWriteStateNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_charging_write_state',
      );
      _chargingModeNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_charging_mode',
      );
      _setChargingModeNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_charging_mode',
      );
      _setBypassChargingNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_bypass_charging',
      );
      _batteryCapacityNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_battery_capacity',
      );
      _batteryTempNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_battery_temp_tenths_c',
      );
      _batteryVoltageNative = lib.lookupFunction<_I64Native, _I64Dart>(
        'rodin_backend_get_battery_voltage_uv',
      );
      _batteryCurrentNative = lib.lookupFunction<_I64Native, _I64Dart>(
        'rodin_backend_get_battery_current_ua',
      );
      _batteryStatusNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_battery_status',
      );
      _batteryHealthNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_battery_health',
      );
      _usbOnlineNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_usb_online',
      );
      _usbTypeNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_usb_type',
      );
      _cpuOnlineMaskNative = lib.lookupFunction<_U32Native, _U32Dart>(
        'rodin_backend_get_cpu_online_mask',
      );
      _cpuFreqNative = lib.lookupFunction<_U32ToI64Native, _U32ToI64Dart>(
        'rodin_backend_get_cpu_freq_khz',
      );
      _cpuGovernorNative = lib.lookupFunction<_I32ToI32Native, _I32ToI32Dart>(
        'rodin_backend_get_cpu_governor',
      );
      _setCpuGovernorNative = lib
          .lookupFunction<_SetTwoI32Native, _SetTwoI32Dart>(
            'rodin_backend_set_cpu_governor',
          );
      _cpuAvailableCountNative = lib
          .lookupFunction<_I32ToI32Native, _I32ToI32Dart>(
            'rodin_backend_get_cpu_available_count',
          );
      _cpuAvailableFreqNative = lib
          .lookupFunction<_SetTwoI32Native, _SetTwoI32Dart>(
            'rodin_backend_get_cpu_available_freq',
          );
      _gpuGovernorNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_gpu_governor',
      );
      _setGpuGovernorNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_gpu_governor',
      );
      _ufsSchedulerNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_ufs_scheduler',
      );
      _setUfsSchedulerNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_ufs_scheduler',
      );
      _touchHalNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_touch_hal',
      );
      _displayHalNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_display_hal',
      );
      _touchStateNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_touch_state',
      );
      _setTouchStateNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_touch_state',
      );
      _displayColorNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_display_color',
      );
      _setDisplayColorNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_display_color',
      );
      _displayTempNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_display_temp',
      );
      _setDisplayTempNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_display_temp',
      );
      _sunlightNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_sunlight',
      );
      _setSunlightNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_sunlight',
      );
      _silkyNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_silky',
      );
      _setSilkyNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_silky',
      );
      _videoNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_video',
      );
      _setVideoNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_video',
      );
      _dolbyNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_dolby',
      );
      _setDolbyNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_dolby',
      );
      _performanceNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_backend_get_performance_profile',
      );
      _setPerformanceNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_set_performance_profile',
      );
      _openSupportLinkNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_backend_open_support_link',
      );
      _hapticNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_host_haptic',
      );
      _backendGetNative = lib
          .lookupFunction<_BackendGetNative, _BackendGetDart>(
            'rodin_backend_extended_get',
          );
      _backendSetNative = lib
          .lookupFunction<_BackendSetNative, _BackendSetDart>(
            'rodin_backend_extended_set',
          );

      _setBackInterceptNative = lib.lookupFunction<_SetI32Native, _SetI32Dart>(
        'rodin_host_set_back_intercept',
      );
      _consumeBackRequestNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_host_consume_back_request',
      );
      if (lib.providesSymbol('rodin_host_consume_bypass_settings_request')) {
        _consumeBypassSettingsNative = lib.lookupFunction<_I32Native, _I32Dart>(
          'rodin_host_consume_bypass_settings_request',
        );
      }
      if (lib.providesSymbol('rodin_host_consume_back_gesture')) {
        _consumeBackGestureNative = lib.lookupFunction<_I32Native, _I32Dart>(
          'rodin_host_consume_back_gesture',
        );
      }
      if (lib.providesSymbol('rodin_host_set_back_listener')) {
        _setBackListenerNative = lib
            .lookupFunction<_BackListenerNative, _BackListenerDart>(
              'rodin_host_set_back_listener',
            );
      }

      _photoPermissionStateNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_host_photo_permission_state',
      );
      _requestPhotoPermissionNative = lib.lookupFunction<_I32Native, _I32Dart>(
        'rodin_host_request_photo_permission',
      );

      _lib = lib;
      _started = _startNative() == 1;
      if (_started) {
        unawaited(_loadSystemColorsSelection());
        _refreshNative();
        _poll();
        _timer = Timer.periodic(
          const Duration(milliseconds: 500),
          (_) => _poll(),
        );
      }
      return _started;
    } catch (_) {
      _started = false;
      return false;
    }
  }

  void _poll() {
    if (!_started || _lib == null) return;
    _rememberSystemColors();
    final RodinBackendSnapshot next = RodinBackendSnapshot(
      serviceEnabled: _backendGetNative(116) != 0,
      connection: RodinConnectionState.fromNative(_readyNative()),
      actionState: _actionStateNative(),
      chargingWriteState: _chargingWriteStateNative(),
      chargingMode: _chargingModeNative(),
      batteryCapacity: _batteryCapacityNative(),
      batteryTempTenthsC: _batteryTempNative(),
      batteryVoltageUv: _batteryVoltageNative(),
      batteryCurrentUa: _batteryCurrentNative(),
      batteryStatus: _batteryStatusNative(),
      batteryHealth: _batteryHealthNative(),
      usbOnline: _usbOnlineNative(),
      usbType: _usbTypeNative(),
      cpuOnlineMask: _cpuOnlineMaskNative(),
      cpuFreqKhz: List<int>.generate(8, _cpuFreqNative, growable: false),
      cpuGovernor0: _cpuGovernorNative(0),
      cpuGovernor4: _cpuGovernorNative(4),
      cpuGovernor7: _cpuGovernorNative(7),
      gpuGovernor: _gpuGovernorNative(),
      ufsScheduler: _ufsSchedulerNative(),
      touchHal: _touchHalNative(),
      displayHal: _displayHalNative(),
      touchState: _touchStateNative(),
      displayColor: _displayColorNative(),
      displayTemp: _displayTempNative(),
      sunlight: _sunlightNative(),
      silky: _silkyNative(),
      video: _videoNative(),
      dolby: _dolbyNative(),
      performanceProfile: _performanceNative(),
    );
    _latest = next;
    _controller.add(next);
  }

  bool _queue(int rc) {
    final bool accepted = _started && rc == 1;
    if (!accepted) return false;

    Timer(const Duration(milliseconds: 24), _poll);
    Timer(const Duration(milliseconds: 64), _poll);
    Timer(const Duration(milliseconds: 120), _poll);
    Timer(const Duration(milliseconds: 220), _poll);

    return true;
  }

  @override
  bool setChargingProfile(int watts) {
    if (!const <int>{0, 25, 33, 65, 85, 90}.contains(watts)) return false;
    return _queue(_setChargingModeNative(watts));
  }

  bool setChargingBoost(bool enabled) => setChargingProfile(enabled ? 90 : 0);

  @override
  bool get chargingControlSupported => extendedValue(105) == 1;
  int get chargingFccUa => extendedValue(106);
  @override
  int get chargingAdapterWatts => extendedValue(107);
  bool get chargingPdAuthenticated => extendedValue(108) == 1;
  int get chargingQuickType => extendedValue(109);
  int get chargingSicMode => extendedValue(110);
  @override
  int get chargingLiveMilliwatts => extendedValue(111);
  @override
  bool get bypassChargingSupported => extendedValue(112) == 1;
  int get bypassChargingState => extendedValue(113);
  @override
  bool get bypassChargingEnabled => bypassChargingSaved == 1;
  int get bypassChargingSaved => extendedValue(114);
  @override
  bool get bypassHardwareActive => extendedValue(115) == 1;
  @override
  int get bypassThreshold => extendedValue(119);
  @override
  int get bypassPhase => extendedValue(120);
  @override
  bool setBypassThreshold(int percent) =>
      const <int>{0, 20, 40, 80, 90}.contains(percent) &&
      setExtendedOperation(31, percent);
  @override
  bool setBypassCharging(bool enabled) =>
      _queue(_setBypassChargingNative(enabled ? 1 : 0));
  @override
  bool setTouchProfile(int profile) {
    if (profile < 0 || profile > 7) return false;
    return _queue(_setTouchStateNative(profile));
  }

  // Kept for older call sites outside the Flutter screen bundle. Enabled maps
  // to Rodin's sustained 480 Hz profile; disabled restores OEM Dynamic.
  bool setTouchBoost(bool enabled) => setTouchProfile(enabled ? 2 : 0);
  @override
  bool setDisplayColor(int mode) => _queue(_setDisplayColorNative(mode));
  @override
  bool setDisplayTemperature(int mode) => _queue(_setDisplayTempNative(mode));
  @override
  bool setSunlight(bool enabled) => _queue(_setSunlightNative(enabled ? 1 : 0));
  @override
  bool setSilky(bool enabled) => _queue(_setSilkyNative(enabled ? 1 : 0));
  @override
  bool setVideoEnhancement(bool enabled) =>
      _queue(_setVideoNative(enabled ? 1 : 0));
  @override
  bool setDolbyVision(bool enabled) => _queue(_setDolbyNative(enabled ? 1 : 0));
  @override
  bool setPerformanceProfile(int profile) {
    if (_latest.performanceProfile != profile) {
      _latest = RodinBackendSnapshot(
        connection: _latest.connection,
        serviceEnabled: _latest.serviceEnabled,
        actionState: _latest.actionState,
        chargingWriteState: _latest.chargingWriteState,
        chargingMode: _latest.chargingMode,
        batteryCapacity: _latest.batteryCapacity,
        batteryTempTenthsC: _latest.batteryTempTenthsC,
        batteryVoltageUv: _latest.batteryVoltageUv,
        batteryCurrentUa: _latest.batteryCurrentUa,
        batteryStatus: _latest.batteryStatus,
        batteryHealth: _latest.batteryHealth,
        usbOnline: _latest.usbOnline,
        usbType: _latest.usbType,
        cpuOnlineMask: _latest.cpuOnlineMask,
        cpuFreqKhz: _latest.cpuFreqKhz,
        cpuGovernor0: _latest.cpuGovernor0,
        cpuGovernor4: _latest.cpuGovernor4,
        cpuGovernor7: _latest.cpuGovernor7,
        gpuGovernor: switch (profile) {
          0 => 0, // OEM dummy
          1 => 3, // simple_ondemand
          2 => 1, // powersave
          3 => 2, // performance
          _ => _latest.gpuGovernor,
        },
        ufsScheduler: _latest.ufsScheduler,
        touchHal: _latest.touchHal,
        displayHal: _latest.displayHal,
        touchState: _latest.touchState,
        displayColor: _latest.displayColor,
        displayTemp: _latest.displayTemp,
        sunlight: _latest.sunlight,
        silky: _latest.silky,
        video: _latest.video,
        dolby: _latest.dolby,
        performanceProfile: profile,
      );
      if (!_controller.isClosed) {
        _controller.add(_latest);
      }
    }
    return _queue(_setPerformanceNative(profile));
  }

  bool setCpuGovernor(int policy, int code) =>
      _queue(_setCpuGovernorNative(policy, code));
  bool setGpuGovernor(int code) => _queue(_setGpuGovernorNative(code));
  bool setUfsScheduler(int code) => _queue(_setUfsSchedulerNative(code));
  @override
  bool openSupportLink(int code) {
    if (!_started) return false;
    return _openSupportLinkNative(code) == 1;
  }

  @override
  bool setBackIntercept(bool enabled) {
    if (!_started) return false;
    return _setBackInterceptNative(enabled ? 1 : 0) == 1;
  }

  @override
  bool consumeBackRequest() {
    if (!_started) return false;
    return _consumeBackRequestNative() == 1;
  }

  @override
  int consumeBackGesture() => _consumeBackGestureNative?.call() ?? 0;
  @override
  bool consumeBypassSettingsRequest() =>
      _consumeBypassSettingsNative?.call() == 1;

  @override
  bool listenBackGesture(void Function(int) onEvent) {
    stopBackGesture();
    if (!_started || _setBackListenerNative == null) return false;
    final callback = ffi.NativeCallable<_BackEventNative>.listener(onEvent);
    _backListener = callback;
    _setBackListenerNative!(callback.nativeFunction);
    return true;
  }

  @override
  void stopBackGesture() {
    _setBackListenerNative?.call(ffi.nullptr);
    _backListener?.close();
    _backListener = null;
  }

  @override
  int extendedValue(int key) {
    if (!_started || _lib == null) return -1;
    return _backendGetNative(key);
  }

  bool setExtendedOperation(int op, int a, [int b = 0]) {
    if (!_started || _lib == null) return false;
    final bool res = _queue(_backendSetNative(op, a, b));
    refresh();
    return res;
  }

  @override
  RodinSystemColorsState get systemColors => _started
      ? RodinSystemColorsState.fromNative(extendedValue)
      : const RodinSystemColorsState();

  // Palette transactions have their own result and revision in the native
  // cache. Do not trigger hardware refresh/reapply operations from this screen.
  bool _queueSystemColors(int operation, [int seed = 0, int style = 0]) {
    if (!_started || _lib == null) return false;
    if (_backendSetNative(operation, seed, style) != 1) return false;
    // The normal dashboard cadence is 500 ms. Palette completions must not
    // sit behind it while the user is choosing the next color. Read only two
    // atomic cache fields until completion, then stop completely.
    (_paletteMonitor ??= RodinSystemColorsMonitor(
      readStamp: () => (extendedValue(81), extendedValue(94)),
      onChanged: () {
        _rememberSystemColors();
        _controller.add(_latest);
      },
    )).watch();
    return true;
  }

  @override
  bool refreshSystemColors() => _queueSystemColors(26);

  @override
  bool refreshSystemColorContrast() => _queueSystemColorContrast(27);

  bool _queueSystemColorContrast(int operation, [int level = 0]) {
    if (!_started || _lib == null) return false;
    if (_backendSetNative(operation, level, 0) != 1) return false;
    (_contrastMonitor ??= RodinSystemColorsMonitor(
      readStamp: () => (extendedValue(96), extendedValue(104)),
      onChanged: () => _controller.add(_latest),
    )).watch();
    return true;
  }

  @override
  bool setSystemColorContrast(int level) {
    if (level < -1000 || level > 1000) return false;
    return _queueSystemColorContrast(28, level);
  }

  @override
  bool useWallpaperSystemColors() => _queueSystemColors(25);

  @override
  bool setSystemColors(int seed, int style) {
    if (seed < 0 || seed > 0xffffff || style < 0 || style > 6) return false;
    return _queueSystemColors(24, seed, style);
  }

  @override
  bool setExpertGamut(int gamut) => setExtendedOperation(2, gamut);

  @override
  bool setExpertChannel(int channel, int value) =>
      setExtendedOperation(3, channel, value);

  @override
  bool resetExpertDisplay() => setExtendedOperation(4, 0);

  @override
  bool get serviceEnabled => extendedValue(116) == 1;
  @override
  int get serviceActionState => extendedValue(118);
  @override
  bool setServiceEnabled(bool enabled) =>
      setExtendedOperation(29, enabled ? 1 : 0);
  @override
  bool resetAllSettings() => setExtendedOperation(30, 0);

  @override
  bool setCpuManualMode(bool enabled) =>
      setExtendedOperation(7, enabled ? 1 : 0);

  @override
  bool setCpuCoreOnline(int cpu, bool online) {
    if (cpu < 1 || cpu > 7) return false;
    return setExtendedOperation(8, cpu, online ? 1 : 0);
  }

  @override
  bool setDisplayResolution(int width, int height, [int density = 0]) {
    if (width <= 0 || height <= 0 || (width == 1220 && height == 2712)) {
      return resetDisplayResolution();
    }
    final int detectedDensity = extendedValue(78);
    final int nativeDensity = detectedDensity > 0 ? detectedDensity : 520;
    final int safeDensity = density > 0
        ? density
        : ((nativeDensity * width + 610) ~/ 1220);
    return setExtendedOperation(
      9,
      width,
      (height << 16) | (safeDensity & 0xFFFF),
    );
  }

  @override
  bool resetDisplayResolution() => setExtendedOperation(9, 0, 0);

  @override
  bool setZramSize(int sizeMb) => setExtendedOperation(10, sizeMb);

  @override
  bool setZramAlgorithm(int algCode) => setExtendedOperation(11, algCode);

  @override
  bool setZramSwappiness(int swappiness) =>
      setExtendedOperation(12, swappiness);

  @override
  bool compactZram() => setExtendedOperation(13, 0);

  bool setGpuUncap(bool uncap) => setExtendedOperation(14, uncap ? 1 : 0);

  bool setGpuMinFreq(int mhz) => setExtendedOperation(15, mhz);

  bool setGpuMaxFreq(int mhz) => setExtendedOperation(16, mhz);

  @override
  bool setGpuDevfreqGovernor(int code) => setExtendedOperation(17, code);

  bool setGpuGedBoost(bool boost) => setExtendedOperation(18, boost ? 1 : 0);

  bool setCpuClusterMinFreq(int policy, int mhz) =>
      setExtendedOperation(19, policy, mhz);

  bool setCpuClusterMaxFreq(int policy, int mhz) =>
      setExtendedOperation(20, policy, mhz);

  @override
  bool setCpuClusterFreqRange(int policy, int minMhz, int maxMhz) {
    return setExtendedOperation(21, policy, (minMhz << 16) | (maxMhz & 0xFFFF));
  }

  @override
  bool resetCpuClusterFreqRange(int policy) => setExtendedOperation(23, policy);

  @override
  List<int> cpuAvailableFrequencies(int policy) {
    if (!_started || _lib == null || !const <int>{0, 4, 7}.contains(policy)) {
      return const <int>[];
    }

    final List<int>? cached = _cpuFrequencyTables[policy];
    if (cached != null && cached.isNotEmpty) return cached;

    final int count = _cpuAvailableCountNative(policy).clamp(0, 128).toInt();
    final List<int> frequencies = <int>[];
    for (int index = 0; index < count; index++) {
      final int mhz = _cpuAvailableFreqNative(policy, index);
      if (mhz > 0) frequencies.add(mhz);
    }
    final List<int> immutable = List<int>.unmodifiable(frequencies);
    if (immutable.isNotEmpty) _cpuFrequencyTables[policy] = immutable;
    return immutable;
  }

  @override
  int cpuTargetMinFrequency(int policy) => switch (policy) {
    0 => extendedValue(53),
    4 => extendedValue(55),
    7 => extendedValue(57),
    _ => -1,
  };

  @override
  int cpuTargetMaxFrequency(int policy) => switch (policy) {
    0 => extendedValue(54),
    4 => extendedValue(56),
    7 => extendedValue(58),
    _ => -1,
  };

  @override
  int cpuLiveMinFrequency(int policy) => switch (policy) {
    0 => extendedValue(68),
    4 => extendedValue(70),
    7 => extendedValue(72),
    _ => -1,
  };

  @override
  int cpuLiveMaxFrequency(int policy) => switch (policy) {
    0 => extendedValue(69),
    4 => extendedValue(71),
    7 => extendedValue(73),
    _ => -1,
  };

  @override
  int cpuFrequencyDrift(int policy) => switch (policy) {
    0 => extendedValue(75),
    4 => extendedValue(76),
    7 => extendedValue(77),
    _ => -1,
  };

  @override
  bool setGpuPowerPolicy(int policyCode) =>
      setExtendedOperation(22, policyCode);

  @override
  int photoPermissionState() {
    if (!_started) return 0;
    return _photoPermissionStateNative();
  }

  @override
  bool requestPhotoPermission() {
    if (!_started) return false;
    return _requestPhotoPermissionNative() == 1;
  }

  @override
  void refresh() {
    if (_started) _refreshNative();
  }

  void dispose() {
    stopBackGesture();
    _paletteMonitor?.dispose();
    _contrastMonitor?.dispose();
    _timer?.cancel();
    _timer = null;
  }

  @override
  bool haptic(int kind) {
    if (!_started || kind < 1 || kind > 9) {
      return false;
    }

    return _hapticNative(kind) == 1;
  }
}
