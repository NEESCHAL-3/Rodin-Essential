import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';

class RodinScrollPage extends StatefulWidget {
  const RodinScrollPage({
    this.children = const <Widget>[],
    this.slivers,
    this.header,
    this.topPadding = 10,
    super.key,
  });

  final List<Widget> children;
  final List<Widget>? slivers;
  final Widget? header;
  final double topPadding;

  @override
  State<RodinScrollPage> createState() => _RodinScrollPageState();
}

class _RodinScrollPageState extends State<RodinScrollPage> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollPixels = ValueNotifier<double>(0);
  final ValueNotifier<double> _scrollVelocity = ValueNotifier<double>(0);
  final Stopwatch _scrollClock = Stopwatch()..start();
  int _lastScrollMicros = 0;
  double _lastScrollOffset = 0;
  bool _edgeLatched = false;

  static const double _rodinPhysicalWidth = 1220;
  static const double _rodinPhysicalHeight = 2712;
  static const double _rodinPhysicalCutoutTop = 130;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateScrollPixels);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // PageStorage can restore an offset without issuing a scroll event.
      if (mounted && _scrollController.hasClients) {
        _scrollController.position.isScrollingNotifier.addListener(
          _scrollingChanged,
        );
        _updateScrollPixels();
      }
    });
  }

  void _scrollingChanged() {
    if (_scrollController.hasClients &&
        !_scrollController.position.isScrollingNotifier.value) {
      _scrollVelocity.value = 0;
    }
  }

  @override
  void dispose() {
    if (_scrollController.hasClients)
      _scrollController.position.isScrollingNotifier.removeListener(
        _scrollingChanged,
      );
    _scrollController.dispose();
    _scrollPixels.dispose();
    _scrollVelocity.dispose();
    _scrollClock.stop();
    super.dispose();
  }

  double _resolvedTopInset(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);

    final double frameworkInset = media.viewPadding.top > media.padding.top
        ? media.viewPadding.top
        : media.padding.top;

    if (frameworkInset > 0.5) {
      return frameworkInset;
    }

    final double dpr = media.devicePixelRatio;
    final double physicalWidth = media.size.width * dpr;
    final double physicalHeight = media.size.height * dpr;

    final bool rodinPortrait =
        (physicalWidth - _rodinPhysicalWidth).abs() < 8 &&
        (physicalHeight - _rodinPhysicalHeight).abs() < 8;

    final bool rodinLandscape =
        (physicalWidth - _rodinPhysicalHeight).abs() < 8 &&
        (physicalHeight - _rodinPhysicalWidth).abs() < 8;

    if ((rodinPortrait || rodinLandscape) && dpr > 0) {
      return _rodinPhysicalCutoutTop / dpr;
    }

    return 24;
  }

  Widget? _firstHeader() {
    if (widget.header != null) {
      return widget.header;
    }

    if (widget.children.isEmpty) {
      return null;
    }

    final Widget first = widget.children.first;

    if (first is RodinHeader || first is DetailHeader) {
      return first;
    }

    return null;
  }

  String? _titleOf(Widget? header) {
    if (header is RodinHeader) {
      return header.title;
    }

    if (header is DetailHeader) {
      return header.title;
    }

    return null;
  }

  double _titleStartFont(Widget? header) {
    if (header is RodinHeader) {
      return header.large ? 28 : 24;
    }

    if (header is DetailHeader) {
      return 23;
    }

    return 18;
  }

  double _titleStartX(Widget? header) {
    if (header is DetailHeader) {
      return 68;
    }

    return 16;
  }

  VoidCallback? _backOf(Widget? header) {
    if (header is DetailHeader) {
      return header.onBack;
    }

    return null;
  }

  Widget _headerPlaceholder(Widget? header) {
    if (header is RodinHeader) {
      final double titleHeight = header.large ? 38 : 32;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(height: titleHeight),
          const SizedBox(height: 6),
          Text(
            header.subtitle,
            style: TextStyle(
              fontSize: 13.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      );
    }

    if (header is DetailHeader) {
      return const SizedBox(height: 44);
    }

    return const SizedBox.shrink();
  }

  void _updateScrollPixels() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    final now = _scrollClock.elapsedMicroseconds;
    final dt = now - _lastScrollMicros;
    if (_lastScrollMicros > 0 && dt > 0) {
      _scrollVelocity.value =
          ((position.pixels - _lastScrollOffset) * 1000000 / dt).clamp(
            -6500.0,
            6500.0,
          );
    }
    _lastScrollMicros = now;
    _lastScrollOffset = position.pixels;
    final outside =
        position.pixels < position.minScrollExtent - 14 ||
        position.pixels > position.maxScrollExtent + 14;
    if (outside && !_edgeLatched) RodinHaptics.frequentSegment();
    _edgeLatched = outside;
    final double next = _scrollController.offset.clamp(0.0, 96.0).toDouble();

    if ((_scrollPixels.value - next).abs() > 0.10) {
      _scrollPixels.value = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final double safeTop = _resolvedTopInset(context);
    final Widget? header = _firstHeader();

    final Widget scrollChild;
    if (widget.slivers != null) {
      scrollChild = CustomScrollView(
        controller: _scrollController,
        primary: false,
        scrollCacheExtent: ScrollCacheExtent.pixels(
          RodinMotionViewportScope.scrollCacheExtentOf(context),
        ),
        physics: const RodinScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: <Widget>[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              safeTop + widget.topPadding,
              16,
              0,
            ),
            sliver: SliverToBoxAdapter(
              child: header == null
                  ? const SizedBox.shrink()
                  : _headerPlaceholder(header),
            ),
          ),
          ...widget.slivers!,
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: RodinBottomLayout.contentClearance(context),
            ),
          ),
        ],
      );
    } else {
      final List<Widget> effectiveChildren = header == null
          ? widget.children
          : <Widget>[_headerPlaceholder(header), ...widget.children.skip(1)];

      scrollChild = ListView(
        controller: _scrollController,
        primary: false,
        scrollCacheExtent: ScrollCacheExtent.pixels(
          RodinMotionViewportScope.scrollCacheExtentOf(context),
        ),
        physics: const RodinScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.fromLTRB(
          16,
          safeTop + widget.topPadding,
          16,
          RodinBottomLayout.contentClearance(context),
        ),
        // One page transition is enough. Replaying a spring on every card adds
        // independent opacity layers and makes Back look unsettled.
        children: effectiveChildren,
      );
    }

    final Widget motionChild = RodinScrollMotionScope(
      velocity: _scrollVelocity,
      child: scrollChild,
    );
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        header == null
            ? motionChild
            : ValueListenableBuilder<double>(
                valueListenable: _scrollPixels,
                child: motionChild,
                builder: (BuildContext context, double pixels, Widget? child) {
                  final double morph = Curves.easeInOutCubic.transform(
                    (pixels / 58).clamp(0.0, 1.0).toDouble(),
                  );
                  return RodinHeaderHitRegion(
                    key: const ValueKey<String>('rodin-header-content-clip'),
                    top:
                        safeTop +
                        (ui.lerpDouble(widget.topPadding + 44, 42, morph) ??
                            42),
                    child: child,
                  );
                },
              ),
        if (header != null)
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            height: safeTop + 58,
            child: ValueListenableBuilder<double>(
              valueListenable: _scrollPixels,
              builder: (BuildContext context, double pixels, Widget? child) {
                return _RodinChromaticGlassMorph(
                  scrollPixels: pixels,
                  safeTop: safeTop,
                  title: _titleOf(header)!,
                  startFont: _titleStartFont(header),
                  startX: _titleStartX(header),
                  topPadding: widget.topPadding,
                  onBack: _backOf(header),
                );
              },
            ),
          ),
      ],
    );
  }
}

// Let the header sample scrolling pixels for its glass, while keeping covered
// controls out of touch and accessibility navigation.
class RodinHeaderHitRegion extends SingleChildRenderObjectWidget {
  const RodinHeaderHitRegion({
    required this.top,
    required super.child,
    super.key,
  });
  final double top;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RodinHeaderHitBox(top);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RodinHeaderHitBox).top = top;
}

/// Paint underneath the frosted header, but never let a hidden control receive
/// the header's taps. Clipping the paint here would remove the blur's backdrop.
class _RodinHeaderHitBox extends RenderProxyBox {
  _RodinHeaderHitBox(this._top);
  double _top;
  double get top => _top;
  set top(double value) {
    if (_top == value) return;
    _top = value;
    markNeedsSemanticsUpdate();
  }

  @override
  Rect? describeSemanticsClip(RenderObject? child) =>
      Rect.fromLTRB(0, top.clamp(0.0, size.height), size.width, size.height);
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      position.dy >= top && super.hitTest(result, position: position);
}

class _RodinChromaticGlassMorph extends StatelessWidget {
  const _RodinChromaticGlassMorph({
    required this.scrollPixels,
    required this.safeTop,
    required this.title,
    required this.startFont,
    required this.startX,
    required this.topPadding,
    required this.onBack,
  });

  final double scrollPixels;
  final double safeTop;
  final String title;
  final double startFont;
  final double startX;
  final double topPadding;
  final VoidCallback? onBack;

  double _clamp01(double value) => value.clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    final double rawMorph = _clamp01(scrollPixels / 58.0);
    final double morph = Curves.easeInOutCubic.transform(rawMorph);

    final double rawGlass = _clamp01((scrollPixels - 7) / 39.0);
    final double glass = Curves.easeOutCubic.transform(rawGlass);

    final double titleFont = ui.lerpDouble(startFont, 17.5, morph) ?? 17.5;

    final double titleX =
        ui.lerpDouble(startX, onBack == null ? 14 : 52, morph) ?? startX;

    final double titleY =
        ui.lerpDouble(safeTop + topPadding, safeTop + 6, morph) ??
        (safeTop + topPadding);

    final double titleWidthRight = onBack == null ? 14 : 12;

    // Preserve frost without the old high-radius sampling cost on each frame.
    const double blurSigma = 14;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (glass > 0.001)
          Positioned(
            left: 0,
            top: 0,
            right: 0,
            height: safeTop + 42,
            child: IgnorePointer(
              child: ClipRect(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                    tileMode: TileMode.clamp,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          (dark ? const Color(0xFF1D2735) : Colors.white)
                              .withValues(alpha: 0.48 * glass),
                          colors.surfaceContainer.withValues(
                            alpha: 0.40 * glass,
                          ),
                          colors.surface.withValues(alpha: 0.28 * glass),
                        ],
                        stops: const <double>[0, 0.58, 1],
                      ),
                      border: Border(
                        bottom: BorderSide(
                          color: colors.outline.withValues(alpha: 0.08 * glass),
                          width: 0.55,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

        if (glass > 0.001)
          Positioned(
            left: 0,
            right: 0,
            top: safeTop + 34,
            height: 8,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      colors.primary.withValues(alpha: 0.028 * glass),
                      colors.secondary.withValues(alpha: 0.016 * glass),
                      colors.surface.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),

        if (glass > 0.001)
          Positioned(
            left: 18 + (12 * (1 - morph)),
            right: 28 - (10 * morph),
            top: safeTop + 41,
            height: 0.8,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.15 * glass,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0),
                        colors.primary.withValues(alpha: 0.34),
                        Colors.white.withValues(alpha: dark ? 0.22 : 0.36),
                        colors.secondary.withValues(alpha: 0.24),
                        Colors.white.withValues(alpha: 0),
                      ],
                      stops: const <double>[0, 0.26, 0.48, 0.72, 1],
                    ),
                  ),
                ),
              ),
            ),
          ),

        if (onBack != null)
          Positioned(
            left: ui.lerpDouble(12, 10, morph) ?? 10,
            top:
                ui.lerpDouble(safeTop + topPadding - 2, safeTop + 3, morph) ??
                (safeTop + 3),
            width: ui.lerpDouble(44, 36, morph) ?? 36,
            height: ui.lerpDouble(44, 36, morph) ?? 36,
            child: PressScale(
              onTap: onBack!,
              child: Center(
                child: Icon(
                  Icons.arrow_back_rounded,
                  size: ui.lerpDouble(22, 20, morph) ?? 20,
                  color: colors.onSurface,
                ),
              ),
            ),
          ),

        Positioned(
          left: titleX,
          right: titleWidthRight,
          top: titleY,
          height: ui.lerpDouble(36, 30, morph) ?? 30,
          child: IgnorePointer(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: titleFont,
                  height: 1,
                  fontWeight: FontWeight.w900,
                  letterSpacing: ui.lerpDouble(-0.85, -0.25, morph),
                  color: colors.onSurface,
                  shadows: glass > 0.15
                      ? <Shadow>[
                          Shadow(
                            color: colors.surface.withValues(
                              alpha: dark ? 0.22 : 0.28,
                            ),
                            blurRadius: 5 * glass,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class RodinHeader extends StatelessWidget {
  const RodinHeader({
    required this.title,
    required this.subtitle,
    this.large = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            fontSize: large ? 30 : 25,
            fontWeight: FontWeight.w900,
            letterSpacing: large ? -0.85 : -0.5,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class DetailHeader extends StatelessWidget {
  const DetailHeader({
    required this.title,
    required this.onBack,
    this.trailing,
    super.key,
  });

  final String title;
  final VoidCallback onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        PressScale(
          onTap: onBack,
          child: const SizedBox(
            width: 44,
            height: 44,
            child: Icon(Icons.arrow_back_rounded),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
