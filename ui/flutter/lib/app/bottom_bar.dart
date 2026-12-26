import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show Drag;
import 'package:flutter/physics.dart';
import 'package:rodin_essential_ui/touch_light.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/app/rodin_screen.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';

class RodinBottomBar extends StatefulWidget {
  const RodinBottomBar({
    required this.controller,
    required this.currentRoot,
    required this.onSelect,
    this.onDragStart,
    super.key,
  });

  final PageController controller;
  final RodinScreen currentRoot;
  final ValueChanged<RodinScreen> onSelect;
  final VoidCallback? onDragStart;

  @override
  State<RodinBottomBar> createState() => _RodinBottomBarState();
}

class _RodinBottomBarState extends State<RodinBottomBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _elasticity = AnimationController.unbounded(
    vsync: this,
    value: 0,
  );

  double _dragPage = 0;
  Drag? _dockDrag;
  int? _lastDragIndex;
  bool _dragging = false;

  static const List<RodinScreen> _screens = <RodinScreen>[
    RodinScreen.home,
    RodinScreen.hubs,
    RodinScreen.support,
    RodinScreen.settings,
  ];

  static const List<String> _labels = <String>[
    'Home',
    'Hubs',
    'Support',
    'Settings',
  ];

  static const List<IconData> _icons = <IconData>[
    Icons.home_rounded,
    Icons.grid_view_rounded,
    Icons.favorite_rounded,
    Icons.settings_rounded,
  ];

  static const List<Color> _sectionColors = <Color>[
    Color(0xFF2563EB), // Home: Electric Azure
    Color(0xFF10B981), // Hubs: Vivid Emerald
    Color(0xFFF43F5E), // Support: Neon Rose
    Color(0xFF8B5CF6), // Settings: Cyber Violet
  ];

  int _selectedIndex() {
    final int index = _screens.indexOf(widget.currentRoot);
    return index < 0 ? 0 : index;
  }

  double _pageForPosition(double dx, double width) {
    final double itemWidth = width / _screens.length;
    return ((dx / itemWidth) - 0.5)
        .clamp(0.0, _screens.length - 1.0)
        .toDouble();
  }

  void _beginDrag(double dx, double width) {
    widget.onDragStart?.call();
    if (!widget.controller.hasClients) return;
    _dragging = true;
    _lastDragIndex = null;
    _elasticity
      ..stop()
      ..value = 0;
    RodinHaptics.segment();
    // Keep one real drag activity alive until release. jumpTo() starts a
    // ballistic page snap after EVERY update, fighting a stationary finger.
    _dockDrag = widget.controller.position.drag(
      DragStartDetails(localPosition: Offset(dx, 0)),
      () => _dockDrag = null,
    );
    _updateDrag(dx, width, 0);
  }

  void _updateDrag(double dx, double width, double delta) {
    if (!widget.controller.hasClients) {
      return;
    }

    final double page = _pageForPosition(dx, width);
    final int index = page.round().clamp(0, _screens.length - 1);
    final ScrollPosition position = widget.controller.position;
    final double pixels = (page * position.viewportDimension)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();

    _dragPage = page;
    final double targetElasticity = (delta / 13).clamp(-1.0, 1.0).toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _elasticity.value = 0;
    } else {
      // Ease the decorative stretch, never the finger-owned page position.
      _elasticity.animateTo(
        targetElasticity,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
      );
    }
    final reversed =
        position.axisDirection == AxisDirection.left ||
        position.axisDirection == AxisDirection.up;
    final offset = (position.pixels - pixels) * (reversed ? -1 : 1);
    _dockDrag?.update(
      DragUpdateDetails(
        delta: Offset(offset, 0),
        primaryDelta: offset,
        globalPosition: Offset(dx, 0),
      ),
    );

    if (_lastDragIndex != index) {
      if (_lastDragIndex != null) {
        RodinHaptics.frequentSegment();
      }
      _lastDragIndex = index;
    }
  }

  void _settleDrag([double velocity = 0, double width = 1]) {
    if (!_dragging) {
      return;
    }

    final double projected =
        _dragPage +
        (velocity / (width / _screens.length) * 0.06).clamp(-0.5, 0.5);
    final int target = projected.round().clamp(0, _screens.length - 1);
    _dragging = false;
    _lastDragIndex = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      _elasticity.value = 0;
    } else {
      _elasticity.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 360, damping: 26),
          _elasticity.value,
          0,
          -_elasticity.value * 0.8,
        ),
      );
    }
    RodinHaptics.confirm();
    // onSelect replaces the drag activity with exactly one target animation;
    // cancelling it first would start a second, competing ballistic snap.
    widget.onSelect(_screens[target]);
  }

  @override
  void dispose() {
    _dockDrag?.cancel();
    _elasticity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    return Padding(
      // Keep an actual gap above both gesture and three-button navigation.
      // SafeArea.minimum uses max(), rather than adding this floating gap.
      padding: EdgeInsets.fromLTRB(
        10 + MediaQuery.viewPaddingOf(context).left,
        0,
        10 + MediaQuery.viewPaddingOf(context).right,
        RodinBottomLayout.navigationClearance(context) +
            RodinBottomLayout.dockGap,
      ),
      child: RepaintBoundary(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.34 : 0.16),
                blurRadius: 30,
                spreadRadius: -10,
                offset: const Offset(0, 11),
              ),
              BoxShadow(
                color: colors.primary.withValues(alpha: dark ? 0.06 : 0.04),
                blurRadius: 18,
                spreadRadius: -10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: 12,
                sigmaY: 12,
                tileMode: TileMode.clamp,
              ),
              child: RodinTouchLight(
                accent: _sectionColors[_selectedIndex()],
                radius: 22,
                child: Container(
                  height: RodinBottomLayout.dockHeight,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Colors.white.withValues(alpha: dark ? 0.13 : 0.80),
                        colors.surface.withValues(alpha: dark ? 0.66 : 0.64),
                        colors.surfaceContainerHighest.withValues(
                          alpha: dark ? 0.50 : 0.42,
                        ),
                      ],
                      stops: const <double>[0, 0.50, 1],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.19)
                          : Colors.white.withValues(alpha: 0.88),
                      width: 0.9,
                    ),
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(
                          alpha: dark ? 0.12 : 0.62,
                        ),
                        width: 0.7,
                      ),
                    ),
                  ),
                  child: AnimatedBuilder(
                    animation: Listenable.merge(<Listenable>[
                      widget.controller,
                      _elasticity,
                    ]),
                    builder: (BuildContext context, Widget? child) {
                      double page = _selectedIndex().toDouble();

                      if (widget.controller.hasClients) {
                        try {
                          page = widget.controller.page ?? page;
                        } catch (_) {}
                      }

                      page = page.clamp(0.0, _screens.length - 1.0).toDouble();
                      final int lower = page.floor().clamp(
                        0,
                        _screens.length - 1,
                      );
                      final int upper = page.ceil().clamp(
                        0,
                        _screens.length - 1,
                      );
                      final Color indicatorColor = Color.lerp(
                        _sectionColors[lower],
                        _sectionColors[upper],
                        page - lower,
                      )!;

                      return LayoutBuilder(
                        builder:
                            (BuildContext context, BoxConstraints constraints) {
                              final double itemWidth =
                                  constraints.maxWidth / _screens.length;

                              Widget navItem(int index) {
                                final double rawFocus =
                                    (1 - (page - index).abs()).clamp(0.0, 1.0);
                                final double focus = RodinInteractionSettings
                                    .transitionCurve
                                    .transform(rawFocus);
                                final Color itemColor = _sectionColors[index];
                                final Color foreground = Color.lerp(
                                  colors.onSurfaceVariant.withValues(
                                    alpha: 0.72,
                                  ),
                                  itemColor,
                                  focus,
                                )!;

                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    child: PressScale(
                                      enableLight: false,
                                      onTap: () =>
                                          widget.onSelect(_screens[index]),
                                      child: SizedBox(
                                        height: 56,
                                        child: Center(
                                          child: Transform.scale(
                                            scale: 0.96 + (0.04 * focus),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                Icon(
                                                  _icons[index],
                                                  size: 21,
                                                  color: foreground,
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _labels[index],
                                                  maxLines: 1,
                                                  softWrap: false,
                                                  overflow: TextOverflow.fade,
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    height: 1,
                                                    fontWeight: focus > 0.5
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    letterSpacing: -0.08,
                                                    color: foreground,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }

                              return GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onHorizontalDragStart:
                                    (DragStartDetails details) {
                                      _beginDrag(
                                        details.localPosition.dx,
                                        constraints.maxWidth,
                                      );
                                    },
                                onHorizontalDragUpdate:
                                    (DragUpdateDetails details) {
                                      _updateDrag(
                                        details.localPosition.dx,
                                        constraints.maxWidth,
                                        details.delta.dx,
                                      );
                                    },
                                onHorizontalDragEnd: (details) => _settleDrag(
                                  details.primaryVelocity ?? 0,
                                  constraints.maxWidth,
                                ),
                                onHorizontalDragCancel: _settleDrag,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: <Widget>[
                                    Positioned(
                                      left:
                                          (itemWidth * page) +
                                          3 -
                                          (_elasticity.value < 0
                                              ? _elasticity.value.abs() * 11
                                              : 0),
                                      top: 1,
                                      width:
                                          itemWidth -
                                          6 +
                                          (_elasticity.value.abs() * 11),
                                      height: 54,
                                      child: Transform.scale(
                                        scaleY:
                                            1 -
                                            (_elasticity.value.abs() * 0.028),
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: <Color>[
                                                Colors.white.withValues(
                                                  alpha: dark ? 0.13 : 0.48,
                                                ),
                                                indicatorColor.withValues(
                                                  alpha: dark ? 0.14 : 0.10,
                                                ),
                                                colors.surface.withValues(
                                                  alpha: dark ? 0.28 : 0.34,
                                                ),
                                              ],
                                              stops: const <double>[0, 0.52, 1],
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              17 -
                                                  (_elasticity.value.abs() *
                                                      1.0),
                                            ),
                                            border: Border.all(
                                              color: Color.lerp(
                                                Colors.white.withValues(
                                                  alpha: dark ? 0.14 : 0.52,
                                                ),
                                                indicatorColor.withValues(
                                                  alpha: dark ? 0.24 : 0.20,
                                                ),
                                                0.45,
                                              )!,
                                              width: 0.7,
                                            ),
                                            boxShadow: <BoxShadow>[
                                              BoxShadow(
                                                color: indicatorColor
                                                    .withValues(
                                                      alpha: dark ? 0.10 : 0.07,
                                                    ),
                                                blurRadius: 12,
                                                spreadRadius: -5,
                                                offset: const Offset(0, 4),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    Row(
                                      children: List<Widget>.generate(
                                        _screens.length,
                                        navItem,
                                        growable: false,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class BottomBarItem extends StatelessWidget {
  const BottomBarItem({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color foreground = selected
        ? colors.primary
        : colors.onSurfaceVariant;

    return PressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: 0.11)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(17),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, color: foreground, size: 21),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: foreground,
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
