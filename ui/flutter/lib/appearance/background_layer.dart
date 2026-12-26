import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';

class RodinBackgroundLayer extends StatelessWidget {
  const RodinBackgroundLayer({required this.config});

  final RodinAppearanceConfig config;

  Widget _midnight(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    if (dark) {
      return const Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: Color(0xFF05080D)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.82, -0.88),
                radius: 1.08,
                colors: <Color>[
                  Color(0x2E3B82C6),
                  Color(0x141B416A),
                  Color(0x0005080D),
                ],
                stops: <double>[0, 0.47, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  Color(0x00000000),
                  Color(0x08000000),
                  Color(0x26000000),
                ],
                stops: <double>[0, 0.58, 1],
              ),
            ),
          ),
        ],
      );
    }

    return const Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: Color(0xFFF3F6FA)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.78, -0.90),
              radius: 1.14,
              colors: <Color>[
                Color(0x244F8FC7),
                Color(0x10346D9F),
                Color(0x00F3F6FA),
              ],
              stops: <double>[0, 0.48, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0x00FFFFFF),
                Color(0x10FFFFFF),
                Color(0x2AEEF3F8),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _aurora(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    if (dark) {
      return const Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: Color(0xFF060910)),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-0.92, -0.82),
                radius: 1.20,
                colors: <Color>[
                  Color(0x383E87F5),
                  Color(0x162D5DA7),
                  Color(0x00060910),
                ],
                stops: <double>[0, 0.44, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(1.02, 0.72),
                radius: 1.12,
                colors: <Color>[
                  Color(0x2A35BE9F),
                  Color(0x12368783),
                  Color(0x00060910),
                ],
                stops: <double>[0, 0.43, 1],
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0.68, -0.70),
                radius: 0.92,
                colors: <Color>[Color(0x1E8D65D8), Color(0x00060910)],
              ),
            ),
          ),
        ],
      );
    }

    return const Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: Color(0xFFF7F9FC)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(-0.92, -0.82),
              radius: 1.18,
              colors: <Color>[
                Color(0x2A579CF0),
                Color(0x105F8EC4),
                Color(0x00F7F9FC),
              ],
              stops: <double>[0, 0.46, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(1.0, 0.72),
              radius: 1.08,
              colors: <Color>[
                Color(0x2439BDA2),
                Color(0x0D65A995),
                Color(0x00F7F9FC),
              ],
              stops: <double>[0, 0.44, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.65, -0.72),
              radius: 0.88,
              colors: <Color>[Color(0x188B67D3), Color(0x00F7F9FC)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _custom(BuildContext context) {
    if (config.customPath.isEmpty) {
      return _aurora(context);
    }

    return Image.file(
      key: ValueKey<String>('rodin-custom-${config.customPath}'),
      File(config.customPath),
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder:
          (BuildContext context, Object error, StackTrace? stackTrace) {
            return _aurora(context);
          },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    Widget visual = dark
        ? const ColoredBox(color: Color(0xFF000000))
        : switch (config.backgroundStyle) {
            RodinBackgroundStyle.system => ColoredBox(
              color: theme.scaffoldBackgroundColor,
            ),
            RodinBackgroundStyle.midnight => _midnight(context),
            RodinBackgroundStyle.aurora => _aurora(context),
            RodinBackgroundStyle.custom => _custom(context),
          };

    if (!dark && config.backgroundBlur > 0.05) {
      visual = ClipRect(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: config.backgroundBlur,
            sigmaY: config.backgroundBlur,
            tileMode: TileMode.clamp,
          ),
          child: Transform.scale(scale: 1.06, child: visual),
        ),
      );
    }

    final bool decorated =
        !dark && config.backgroundStyle != RodinBackgroundStyle.system;

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        visual,
        if (decorated)
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: dark
                      ? <Color>[
                          colors.surface.withValues(alpha: 0.09),
                          Colors.transparent,
                          colors.surface.withValues(alpha: 0.16),
                        ]
                      : <Color>[
                          colors.surface.withValues(alpha: 0.20),
                          Colors.white.withValues(alpha: 0.035),
                          colors.surface.withValues(alpha: 0.24),
                        ],
                  stops: const <double>[0, 0.52, 1],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
