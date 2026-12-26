import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:rodin_essential_ui/touch_light.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';

class PressScale extends StatefulWidget {
  const PressScale({
    required this.child,
    this.onTap,
    this.enableHaptics = true,
    this.enableLight = true,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enableHaptics;
  final bool enableLight;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  Offset _pressPoint = Offset.zero;
  final GlobalKey<RodinTouchLightState> _lightKey =
      GlobalKey<RodinTouchLightState>();
  late final AnimationController _depth;
  @override
  void initState() {
    super.initState();
    _depth = AnimationController.unbounded(vsync: this, value: 0);
  }

  void _press(TapDownDetails details) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final size = context.size;
    if (size != null && size.width > 0 && size.height > 0) {
      setState(
        () => _pressPoint = Offset(
          (details.localPosition.dx / size.width * 2 - 1).clamp(-1.0, 1.0),
          (details.localPosition.dy / size.height * 2 - 1).clamp(-1.0, 1.0),
        ),
      );
    }
    _depth.animateWith(
      SpringSimulation(
        RodinInteractionSettings.interactionSpring,
        _depth.value,
        1,
        _depth.velocity.clamp(-4.0, 4.0) + 5,
      ),
    );
  }

  void _release() {
    _lightKey.currentState?.cancel();
    if (MediaQuery.disableAnimationsOf(context)) {
      _depth.value = 0;
      return;
    }
    final double start = _depth.value;
    _depth.animateWith(
      SpringSimulation(
        RodinInteractionSettings.interactionSpring,
        start,
        0,
        _depth.velocity.clamp(-4.0, 4.0),
      ),
    );
  }

  @override
  void dispose() {
    _depth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) {
      return widget.child;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: _press,
      onTapCancel: _release,
      onTapUp: (_) {
        _release();
        if (widget.enableHaptics) RodinHaptics.tap();
        widget.onTap?.call();
      },
      child: AnimatedBuilder(
        animation: _depth,
        child: widget.enableLight
            ? RodinTouchLight(
                key: _lightKey,
                enabled: widget.enableLight,
                accent: RodinAppearanceScope.of(context).activeAccent,
                radius: RodinAppearanceScope.of(context).cardRadius,
                child: widget.child,
              )
            : widget.child,
        builder: (BuildContext context, Widget? child) {
          final double depth = MediaQuery.disableAnimationsOf(context)
              ? 0
              : _depth.value.clamp(-0.08, 1.04).toDouble();
          final double scale = ui.lerpDouble(
            1,
            RodinInteractionSettings.pressScale,
            depth,
          )!;
          final double opacity = ui
              .lerpDouble(
                1,
                RodinInteractionSettings.pressOpacity,
                depth.clamp(0, 1).toDouble(),
              )!
              .clamp(0, 1)
              .toDouble();

          return Transform.scale(
            scale: scale,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.001)
                ..rotateX(-_pressPoint.dy * depth * 0.006)
                ..rotateY(_pressPoint.dx * depth * 0.006),
              child: Opacity(opacity: opacity, child: child),
            ),
          );
        },
      ),
    );
  }
}
