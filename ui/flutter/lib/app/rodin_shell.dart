import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/root_pager.dart';
import 'package:rodin_essential_ui/motion_diagnostics.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/app/bottom_bar.dart';
import 'package:rodin_essential_ui/app/nested_back_controller.dart';
import 'package:rodin_essential_ui/app/rodin_screen.dart';
import 'package:rodin_essential_ui/app/rodin_theme.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/appearance/background_layer.dart';
import 'package:rodin_essential_ui/features/audio/audio_screen.dart';
import 'package:rodin_essential_ui/features/charging/charging_screen.dart';
import 'package:rodin_essential_ui/features/cpu/cpu_screen.dart';
import 'package:rodin_essential_ui/features/diagnostics/diagnostics_screen.dart';
import 'package:rodin_essential_ui/features/display/display_screen.dart';
import 'package:rodin_essential_ui/features/display/resolution_screen.dart';
import 'package:rodin_essential_ui/features/game_monitor/game_monitor_screen.dart';
import 'package:rodin_essential_ui/features/gpu/gpu_screen.dart';
import 'package:rodin_essential_ui/features/home/control_hubs_screen.dart';
import 'package:rodin_essential_ui/features/home/home_screen.dart';
import 'package:rodin_essential_ui/features/memory/subsystem_clocks_screen.dart';
import 'package:rodin_essential_ui/features/memory/zram_screen.dart';
import 'package:rodin_essential_ui/features/per_app/per_app_controls_screen.dart';
import 'package:rodin_essential_ui/features/settings/advanced_configuration_screen.dart';
import 'package:rodin_essential_ui/features/settings/settings_screen.dart';
import 'package:rodin_essential_ui/features/support/support_screen.dart';
import 'package:rodin_essential_ui/features/system_colors/system_colors_screen.dart';
import 'package:rodin_essential_ui/features/touch/touch_screen.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class RodinShell extends StatefulWidget {
  const RodinShell({this.backend, super.key});

  final NavigationBackend? backend;

  @override
  State<RodinShell> createState() => _RodinShellState();
}

class _RodinShellState extends State<RodinShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final NavigationBackend _backend =
      widget.backend ?? RodinBackend.instance;

  static const List<RodinScreen> _rootOrder = <RodinScreen>[
    RodinScreen.home,
    RodinScreen.hubs,
    RodinScreen.support,
    RodinScreen.settings,
  ];

  final PageController _rootController = PageController(initialPage: 0);
  final GlobalKey<RodinRootPagerState> _rootPagerKey =
      GlobalKey<RodinRootPagerState>();
  final ValueNotifier<RodinAppearanceConfig> _appearance =
      ValueNotifier<RodinAppearanceConfig>(
        const RodinAppearanceConfig.defaults(),
      );

  RodinScreen _screen = RodinScreen.home;
  RodinScreen _detailBackTarget = RodinScreen.home;
  RodinScreen? _nestedDetailBackTarget;
  bool _rootSwipeLocked = false;
  bool _rootNavAnimating = false;
  RodinScreen? _rootNavTarget;
  int _rootNavRevision = 0;
  int _bypassFocusRevision = 0;
  late final VoidCallback _interactionRevisionListener;
  Timer? _nativeBackPoll;
  late final AnimationController _backSettle;

  File get _appearanceFile {
    final Directory parent = Directory.systemTemp.parent;
    return File('${parent.path}/files/rodin-appearance.json');
  }

  int _rootIndex(RodinScreen screen) {
    final int index = _rootOrder.indexOf(screen);
    return index < 0 ? 0 : index;
  }

  RodinScreen _visualRoot() {
    return _screen.isRoot ? _screen : _detailBackTarget;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _backSettle = AnimationController.unbounded(vsync: this, value: 0)
      ..addListener(
        () =>
            RodinBackMotion.progress.value = _backSettle.value.clamp(0.0, 1.0),
      );

    _interactionRevisionListener = () {
      if (!mounted) {
        return;
      }

      setState(() {});
    };

    RodinInteractionSettings.revision.addListener(_interactionRevisionListener);

    RodinInteractionSettings.load();
    _backend.setBackIntercept(false);
    _backend.listenBackGesture(_handleBackGesture);
    _startBackPolling();

    _loadAppearance();
  }

  void _startBackPolling() {
    _nativeBackPoll?.cancel();
    _nativeBackPoll = Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted) return;
      final backend = _backend;
      if (backend.consumeBypassSettingsRequest()) {
        _backSettle.stop();
        _backSettle.value = 0;
        _openDetail(RodinScreen.charging);
        setState(() => _bypassFocusRevision++);
        return;
      }
      final packet = backend.consumeBackGesture();
      final requested = backend.consumeBackRequest();
      if (packet != 0) {
        _handleBackGesture(packet);
      } else if (requested && _screen != RodinScreen.home) {
        RodinBackMotion.committedProgress = 0;
        _back();
      }
    });
  }

  void _handleBackGesture(int packet) {
    if (!mounted) return;
    final phase = packet >> 16;
    if (phase == 1 || phase == 2) {
      if (phase == 1) RodinMotionDiagnostics.begin((packet & 32768) != 0);
      _backSettle.stop();
      RodinBackMotion.committedProgress = 0;
      RodinBackMotion.nested = RodinNestedBackController.canPreview;
      RodinBackMotion.rightEdge = (packet & 32768) != 0;
      if (!Navigator.of(context).canPop())
        _backSettle.value = (packet & 32767) / 10000.0;
    } else if (phase == 3) {
      RodinMotionDiagnostics.end();
      _backSettle.animateWith(RodinMotion.cancelBack(_backSettle.value));
    } else if (phase == 4 && _screen != RodinScreen.home) {
      RodinMotionDiagnostics.end();
      _backSettle.stop();
      RodinBackMotion.rightEdge = (packet & 32768) != 0;
      RodinBackMotion.committedProgress = _backSettle.value.clamp(0.0, 1.0);
      _back();
      _backSettle.value = 0;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startBackPolling();
    } else {
      _nativeBackPoll?.cancel();
      _nativeBackPoll = null;
      // An interrupted edge gesture must not keep a frozen page on resume.
      _backSettle.stop();
      _backSettle.value = 0;
      RodinBackMotion.committedProgress = 0;
    }
  }

  Future<void> _loadAppearance() async {
    try {
      final File file = _appearanceFile;
      if (!await file.exists()) {
        return;
      }

      final String raw = await file.readAsString();
      final Object? decoded = jsonDecode(raw);
      final RodinAppearanceConfig config = RodinAppearanceConfig.fromJson(
        decoded,
      );

      if (!mounted) {
        return;
      }

      _appearance.value = config;
      RodinThemeController.setPreference(config.themePreference);
    } catch (_) {
      // Appearance must never block app boot.
    }
  }

  Future<void> _persistAppearance() async {
    try {
      final File file = _appearanceFile;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode(_appearance.value.toJson()),
        flush: false,
      );
    } catch (_) {
      // Appearance persistence is non-critical.
    }
  }

  void _setThemePreference(RodinThemePreference preference) {
    RodinThemeController.setPreference(preference);

    _appearance.value = _appearance.value.copyWith(themePreference: preference);

    _persistAppearance();
  }

  void _setAccentIndex(int index) {
    _appearance.value = _appearance.value.copyWith(accentIndex: index);
    _persistAppearance();
  }

  void _setCardRadius(double radius) {
    _appearance.value = _appearance.value.copyWith(cardRadius: radius);
    _persistAppearance();
  }

  void _setCardStyle(int style) {
    _appearance.value = _appearance.value.copyWith(cardStyle: style);
    _persistAppearance();
  }

  void _setHeroGlow(bool glow) {
    _appearance.value = _appearance.value.copyWith(heroGlow: glow);
    _persistAppearance();
  }

  void _setCoreVisualizerStyle(int style) {
    _appearance.value = _appearance.value.copyWith(coreVisualizerStyle: style);
    _persistAppearance();
  }

  void _setCustomBackgroundPath(String path) {
    _appearance.value = _appearance.value.copyWith(
      backgroundStyle: RodinBackgroundStyle.custom,
      customPath: path,
    );

    _persistAppearance();
  }

  void _setBackgroundStyle(RodinBackgroundStyle style) {
    _appearance.value = _appearance.value.copyWith(backgroundStyle: style);
    _persistAppearance();
  }

  void _setBackgroundBlur(double value) {
    _appearance.value = _appearance.value.copyWith(
      backgroundBlur: value.clamp(0.0, 28.0).toDouble(),
    );
  }

  void _commitBackgroundBlur(double value) {
    _setBackgroundBlur(value);
    _persistAppearance();
  }

  void _resetAppearance() {
    const RodinAppearanceConfig defaults = RodinAppearanceConfig.defaults();

    RodinThemeController.setPreference(defaults.themePreference);

    _appearance.value = defaults;
    _persistAppearance();
  }

  void _setRootSwipeLocked(bool locked) {
    if (_rootSwipeLocked == locked) {
      return;
    }
    setState(() => _rootSwipeLocked = locked);
  }

  void _syncNativeBackInterception() {
    _backend.setBackIntercept(_screen != RodinScreen.home);
  }

  void _selectRoot(RodinScreen screen) {
    if (!screen.isRoot) {
      return;
    }

    final int target = _rootIndex(screen);
    final revision = ++_rootNavRevision;
    _rootPagerKey.currentState?.prepareJump(target);
    RodinMotionDiagnostics.begin(false, label: 'tab-${screen.name}');
    RodinMotionDiagnostics.end();

    setState(() {
      _screen = screen;
      _detailBackTarget = screen;
      _nestedDetailBackTarget = null;
      _rootNavAnimating = _rootController.hasClients;
      _rootNavTarget = screen;
    });

    if (_rootController.hasClients && MediaQuery.disableAnimationsOf(context)) {
      _rootController.jumpToPage(target);
      _rootPagerKey.currentState?.finishJump();
      _rootNavAnimating = false;
      _rootNavTarget = null;
    } else if (_rootController.hasClients) {
      unawaited(
        _rootController
            .animateToPage(
              target,
              duration: RodinInteractionSettings.motionDuration(260),
              curve: Curves.easeOutCubic,
            )
            .whenComplete(() {
              if (!mounted || _rootNavRevision != revision) return;
              _rootPagerKey.currentState?.finishJump();
              setState(() {
                _screen = screen;
                _rootNavAnimating = false;
                _rootNavTarget = null;
              });
            }),
      );
    } else {
      _rootNavAnimating = false;
      _rootNavTarget = null;
    }

    _syncNativeBackInterception();
  }

  void _interruptRootTap() {
    // Dock/page dragging takes ownership; a completed old A→B→A future must
    // never clear a newer transition merely because its target matches again.
    ++_rootNavRevision;
    if (!_rootNavAnimating) return;
    final visible =
        _rootPagerKey.currentState?.visibleIndex ??
        _rootController.page?.round() ??
        _rootIndex(_visualRoot());
    _rootNavAnimating = false;
    _rootNavTarget = null;
    _rootPagerKey.currentState?.finishJump();
    _rootController.jumpToPage(visible);
    setState(() {
      if (_screen.isRoot) {
        _screen = _rootOrder[visible];
        _detailBackTarget = _screen;
      }
    });
    _syncNativeBackInterception();
  }

  void _onRootPageChanged(int index) {
    if (index < 0 || index >= _rootOrder.length) {
      return;
    }

    final RodinScreen next = _rootOrder[index];

    if (_rootNavAnimating && _rootNavTarget != null && next != _rootNavTarget) {
      return;
    }

    if (_screen == next) {
      return;
    }

    setState(() {
      _screen = next;
      _detailBackTarget = next;
      _nestedDetailBackTarget = null;
    });

    _syncNativeBackInterception();
  }

  void _openDetail(RodinScreen screen) {
    if (screen.isRoot) {
      _selectRoot(screen);
      return;
    }

    RodinBackMotion.committedProgress = 0;
    RodinMotionDiagnostics.begin(false, label: 'open-${screen.name}');
    RodinMotionDiagnostics.end();

    setState(() {
      if (_screen.isRoot) {
        _detailBackTarget = _screen;
      }
      _nestedDetailBackTarget = null;
      _screen = screen;
    });

    _syncNativeBackInterception();
  }

  // ignore: unused_element
  void _openNestedDetail(RodinScreen screen) {
    if (screen.isRoot || _screen.isRoot) {
      _openDetail(screen);
      return;
    }

    final RodinScreen parent = _screen;

    setState(() {
      _nestedDetailBackTarget = parent;
      _screen = screen;
    });

    _syncNativeBackInterception();
  }

  void _back() {
    // A confirmation/sheet owns Back before a nested hardware page does.
    final NavigatorState navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
      return;
    }
    if (RodinNestedBackController.handleBack()) {
      return;
    }

    final RodinScreen? nestedTarget = _nestedDetailBackTarget;

    if (nestedTarget != null && !_screen.isRoot) {
      setState(() {
        _screen = nestedTarget;
        _nestedDetailBackTarget = null;
      });

      _syncNativeBackInterception();
      return;
    }

    if (_screen.isRoot) {
      if (_screen != RodinScreen.home) {
        _selectRoot(RodinScreen.home);
      }
      return;
    }

    final RodinScreen target = _detailBackTarget;

    if (_rootController.hasClients) {
      _rootController.jumpToPage(_rootIndex(target));
    }

    setState(() {
      _screen = target;
      _nestedDetailBackTarget = null;
    });

    _syncNativeBackInterception();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _backend.setBackIntercept(false);
    _backend.stopBackGesture();
    _nativeBackPoll?.cancel();
    _nativeBackPoll = null;
    _backSettle.dispose();
    RodinBackMotion.progress.value = 0;
    _rootController.dispose();
    _appearance.dispose();
    RodinInteractionSettings.revision.removeListener(
      _interactionRevisionListener,
    );

    super.dispose();
  }

  Widget _rootPage(RodinScreen screen) {
    switch (screen) {
      case RodinScreen.home:
        return HomeScreen(
          onOpen: _openDetail,
          onHubs: () => _selectRoot(RodinScreen.hubs),
          onSupport: () => _selectRoot(RodinScreen.support),
        );
      case RodinScreen.hubs:
        return HubsScreen(onOpen: _openDetail);
      case RodinScreen.support:
        return const SupportScreen();
      case RodinScreen.settings:
        return ValueListenableBuilder<RodinAppearanceConfig>(
          valueListenable: _appearance,
          builder:
              (
                BuildContext context,
                RodinAppearanceConfig config,
                Widget? child,
              ) {
                return SettingsScreen(
                  config: config,
                  onThemePreferenceChanged: _setThemePreference,
                  onBackgroundStyleChanged: _setBackgroundStyle,
                  onCustomBackgroundSelected: _setCustomBackgroundPath,
                  onBlurChanged: _setBackgroundBlur,
                  onBlurChangeEnd: _commitBackgroundBlur,
                  onHorizontalControlActive: _setRootSwipeLocked,
                  onResetAppearance: _resetAppearance,
                  onAccentChanged: _setAccentIndex,
                  onCardRadiusChanged: _setCardRadius,
                  onCardStyleChanged: _setCardStyle,
                  onHeroGlowChanged: _setHeroGlow,
                  onCoreVisualizerStyleChanged: _setCoreVisualizerStyle,
                );
              },
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // Keep destination widgets stable while detail pages enter and leave.
  // Appearance/telemetry still update through their inherited scopes/streams.
  late final List<Widget> _rootPages = _rootOrder
      .map(
        (RodinScreen screen) => RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ValueListenableBuilder<RodinAppearanceConfig>(
                valueListenable: _appearance,
                builder: (_, config, _) => RodinBackgroundLayer(config: config),
              ),
              _rootPage(screen),
            ],
          ),
        ),
      )
      .toList(growable: false);

  Widget _rootPager() {
    return RodinRootPager(
      key: _rootPagerKey,
      controller: _rootController,
      physics: const PageScrollPhysics(parent: RodinScrollPhysics()),
      swipeEnabled: !_rootSwipeLocked,
      onDragStart: _interruptRootTap,
      onPageChanged: _onRootPageChanged,
      children: _rootPages,
    );
  }

  Widget _detailBody(RodinScreen screen) {
    switch (screen) {
      case RodinScreen.charging:
        return ChargingScreen(
          onBack: _back,
          focusRequest: _bypassFocusRevision,
        );
      case RodinScreen.touchBoost:
        return TouchBoostScreen(onBack: _back);
      case RodinScreen.displayStudio:
        return DisplayStudioScreen(onBack: _back);
      case RodinScreen.cpuControl:
        return CpuControlScreen(onBack: _back);
      case RodinScreen.advancedConfiguration:
        return AdvancedConfigurationScreen(onBack: _back);
      case RodinScreen.resolution:
        return ResolutionScreen(onBack: _back);
      case RodinScreen.diagnostics:
        return DiagnosticsScreen(onBack: _back);
      case RodinScreen.zramSwap:
        return ZramSwapScreen(onBack: _back);
      case RodinScreen.maliGpu:
        return MaliGpuScreen(onBack: _back);
      case RodinScreen.systemColors:
        return SystemColorsScreen(onBack: _back);
      case RodinScreen.perAppControls:
        return PerAppControlsScreen(onBack: _back);
      case RodinScreen.subsystemClocks:
        return SubsystemClocksScreen(onBack: _back);
      case RodinScreen.gameMonitor:
        return GameMonitorScreen(onBack: _back);
      case RodinScreen.audioHub:
        return AudioHubScreen(onBack: _back);
      default:
        return _rootPager();
    }
  }

  @override
  Widget build(BuildContext context) {
    final RodinScreen current = _screen;
    final RodinScreen navRoot = _visualRoot();
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    return ValueListenableBuilder<RodinAppearanceConfig>(
      valueListenable: _appearance,
      builder:
          (BuildContext context, RodinAppearanceConfig config, Widget? child) {
            return RodinAppearanceScope(
              config: config,
              child: PopScope(
                canPop: current == RodinScreen.home,
                onPopInvokedWithResult: (bool didPop, Object? result) {
                  if (!didPop && current != RodinScreen.home) {
                    _back();
                  }
                },
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  extendBody: true,
                  body: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      RodinBackgroundLayer(config: config),
                      SafeArea(
                        bottom: false,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            TickerMode(
                              enabled: current.isRoot,
                              child: IgnorePointer(
                                ignoring: !current.isRoot,
                                child: _rootPager(),
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : RodinInteractionSettings.motionDuration(
                                      320,
                                    ),
                              reverseDuration:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : RodinInteractionSettings.motionDuration(
                                      220,
                                    ),
                              switchInCurve: Curves.linear,
                              switchOutCurve: Curves.linear,
                              transitionBuilder:
                                  (Widget child, Animation<double> animation) {
                                    if (child.key ==
                                        const ValueKey<String>(
                                          'no-detail-overlay',
                                        )) {
                                      return child;
                                    }
                                    return RodinDetailTransition(
                                      animation: animation,
                                      previewThrough: true,
                                      forward: !current.isRoot,
                                      active:
                                          child.key ==
                                          ValueKey<RodinScreen>(current),
                                      child: RodinPredictivePlane(child: child),
                                    );
                                  },
                              child: current.isRoot
                                  ? const SizedBox.shrink(
                                      key: ValueKey<String>(
                                        'no-detail-overlay',
                                      ),
                                    )
                                  : Container(
                                      key: ValueKey<RodinScreen>(current),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF090C11)
                                            : const Color(0xFFF3F6FA),
                                        boxShadow: <BoxShadow>[
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: isDark ? 0.50 : 0.12,
                                            ),
                                            blurRadius: 18,
                                            offset: const Offset(-4, 0),
                                          ),
                                        ],
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: <Widget>[
                                          RodinBackgroundLayer(config: config),
                                          _detailBody(current),
                                        ],
                                      ),
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  bottomNavigationBar: Stack(
                    children: <Widget>[
                      Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  Theme.of(
                                    context,
                                  ).colorScheme.surface.withValues(alpha: 0),
                                  Theme.of(context).colorScheme.surface
                                      .withValues(alpha: isDark ? 0.74 : 0.86),
                                  Theme.of(context).colorScheme.surface,
                                ],
                                stops: const <double>[0, 0.55, 1],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(
                          top: RodinBottomLayout.dockFade,
                        ),
                        child: RodinBottomBar(
                          controller: _rootController,
                          currentRoot: navRoot,
                          onSelect: _selectRoot,
                          onDragStart: _interruptRootTap,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
    );
  }
}

class DetailScreen extends StatelessWidget {
  const DetailScreen({
    required this.screen,
    required this.icon,
    required this.accent,
    required this.subtitle,
    required this.onBack,
    super.key,
  });

  final RodinScreen screen;
  final IconData icon;
  final Color accent;
  final String subtitle;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return RodinScrollPage(
      children: <Widget>[
        DetailHeader(title: screen.title, onBack: onBack),
        const SizedBox(height: 9),
        HeroCard(
          icon: icon,
          accent: accent,
          title: screen.title,
          subtitle: subtitle,
        ),
        const SizedBox(height: 9),
        const SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Native backend migration',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              SizedBox(height: 6),
              Text(
                'UI structure is active. Hardware controls remain intentionally disconnected until their Rust daemon/backend path is migrated.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
