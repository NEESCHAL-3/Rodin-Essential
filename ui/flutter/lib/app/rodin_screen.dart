enum RodinScreen {
  home,
  hubs,
  support,
  settings,
  charging,
  touchBoost,
  displayStudio,
  cpuControl,
  advancedConfiguration,
  resolution,
  diagnostics,
  zramSwap,
  maliGpu,
  systemColors,
  perAppControls,
  subsystemClocks,
  audioHub,
  gameMonitor,
}

extension RodinScreenName on RodinScreen {
  String get title {
    switch (this) {
      case RodinScreen.home:
        return 'Rodin Essential';
      case RodinScreen.hubs:
        return 'Control Hubs';
      case RodinScreen.support:
        return 'Community & Support';
      case RodinScreen.settings:
        return 'Settings';
      case RodinScreen.charging:
        return 'Charging';
      case RodinScreen.touchBoost:
        return 'Touch Response';
      case RodinScreen.displayStudio:
        return 'Display Studio';
      case RodinScreen.cpuControl:
        return 'CPU Core & Frequency';
      case RodinScreen.advancedConfiguration:
        return 'Advanced Configuration';
      case RodinScreen.resolution:
        return 'Resolution';
      case RodinScreen.diagnostics:
        return 'Diagnostics';
      case RodinScreen.zramSwap:
        return 'ZRAM & Swap Manager';
      case RodinScreen.maliGpu:
        return 'MediaTek Mali GPU & GED';
      case RodinScreen.systemColors:
        return 'System Colors';
      case RodinScreen.perAppControls:
        return 'Per-App Controls';
      case RodinScreen.subsystemClocks:
        return 'Memory DVFS & UFS';
      case RodinScreen.gameMonitor:
        return 'Game Monitor';
      case RodinScreen.audioHub:
        return 'Audio Hub';
    }
  }

  bool get isRoot =>
      this == RodinScreen.home ||
      this == RodinScreen.hubs ||
      this == RodinScreen.support ||
      this == RodinScreen.settings;
}
