import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/app_emblem.dart';
import 'package:rodin_essential_ui/widgets/disclaimer_card.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/release_identity.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/features/settings/easter_eggs.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({this.links, super.key});

  final SupportLinks? links;

  void _openLink(int code) {
    RodinHaptics.confirm();
    (links ?? RodinBackend.instance).openSupportLink(code);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    return RodinScrollPage(
      topPadding: 16,
      children: <Widget>[
        const RodinHeader(
          title: 'Support',
          subtitle: 'Community, source and system information',
        ),
        const SizedBox(height: 14),
        // Hero Header Card with Redesigned Flagship OEM Logo
        SurfaceCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Align(
                    alignment: Alignment.topCenter,
                    child: RodinAppEmblem(size: 60, color: colors.primary),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Rodin Essential',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Built-in System Performance Studio',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: <Widget>[
                            const RodinVersionSecret(
                              version: 'v$rodinVersionName',
                            ),
                            const StatusPill(
                              label: 'Native Service',
                              accent: Color(0xFF41C98A),
                            ),
                            StatusPill(
                              label: 'Native AOT',
                              accent: colors.secondary,
                            ),
                            const StatusPill(
                              label: '16KB Page',
                              accent: Color(0xFF41C98A),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 14,
                              color: colors.primary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  children: <InlineSpan>[
                                    TextSpan(
                                      text: 'Codename · ',
                                      style: TextStyle(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    TextSpan(
                                      text: rodinReleaseCodename,
                                      style: TextStyle(
                                        color: colors.primary,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                style: const TextStyle(
                                  fontSize: 12,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Psst… try four taps on the version.',
                          style: TextStyle(
                            fontSize: 10,
                            height: 1.4,
                            color: colors.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer.withValues(
                    alpha: dark ? 0.35 : 0.45,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: colors.outline.withValues(alpha: 0.10),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.bolt_rounded, size: 16, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Engineered exclusively for Dimensity 8400-Ultra (MT6899 / rodin)',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),
        const SectionLabel('Official Community & Source'),
        const SizedBox(height: 8),

        // GitHub Card
        _CommunityCard(
          title: 'GitHub Repository',
          subtitle: 'Star, fork, and inspect the open-source code',
          badge: 'NEESCHAL-3',
          iconWidget: GithubIcon(color: colors.primary, size: 22),
          accent: colors.primary,
          onTap: () => _openLink(0),
        ),
        const SizedBox(height: 8),

        // Telegram Card
        _CommunityCard(
          title: 'Telegram Community',
          subtitle: 'Join device discussions, chat & get instant support',
          badge: '@PocoX7ProNepalChat',
          iconWidget: const Icon(
            Icons.send_rounded,
            size: 20,
            color: Color(0xFF26A5E4),
          ),
          accent: const Color(0xFF26A5E4),
          onTap: () => _openLink(1),
        ),

        const SizedBox(height: 16),
        const SectionLabel('System Integration Architecture'),
        const SizedBox(height: 8),

        const DisclaimerCard(),

        const SizedBox(height: 20),

        // Sleek Developer / Community Footer
        Center(
          child: Column(
            children: <Widget>[
              Wrap(
                alignment: WrapAlignment.center,
                children: <Widget>[
                  Text(
                    'Crafted for the community by ',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    'NEESCHAL 🇳🇵',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Built-in System Component for Rodin ROMs • Zero Telemetry',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.65),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _CommunityCard extends StatelessWidget {
  const _CommunityCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.iconWidget,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String badge;
  final Widget iconWidget;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: onTap,
      child: SurfaceCard(
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[
                    accent.withValues(alpha: 0.18),
                    accent.withValues(alpha: 0.05),
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: accent.withValues(alpha: 0.20)),
              ),
              alignment: Alignment.center,
              child: iconWidget,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5.5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.16),
                          ),
                        ),
                        child: Text(
                          badge,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    subtitle,
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(Icons.arrow_outward_rounded, size: 14, color: accent),
            ),
          ],
        ),
      ),
    );
  }
}

class GithubIcon extends StatelessWidget {
  const GithubIcon({required this.color, this.size = 23, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GithubPainter(color: color)),
    );
  }
}

class _GithubPainter extends CustomPainter {
  const _GithubPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final double scale = size.width / 16.0;
    canvas.save();
    canvas.scale(scale, scale);

    final Path path = Path();
    path.moveTo(8, 0);
    path.cubicTo(3.58, 0, 0, 3.58, 0, 8);
    path.cubicTo(0, 11.54, 2.29, 14.53, 5.47, 15.59);
    path.cubicTo(5.87, 15.66, 6.02, 15.42, 6.02, 15.21);
    path.cubicTo(6.02, 15.02, 6.01, 14.39, 6.01, 13.72);
    path.cubicTo(4, 14.09, 3.48, 13.23, 3.32, 12.78);
    path.cubicTo(3.23, 12.55, 2.84, 11.84, 2.5, 11.65);
    path.cubicTo(2.22, 11.5, 1.82, 11.13, 2.49, 11.12);
    path.cubicTo(3.12, 11.11, 3.57, 11.7, 3.72, 11.94);
    path.cubicTo(4.44, 13.15, 5.59, 12.81, 6.05, 12.6);
    path.cubicTo(6.12, 12.08, 6.33, 11.73, 6.56, 11.53);
    path.cubicTo(4.78, 11.33, 2.92, 10.64, 2.92, 7.58);
    path.cubicTo(2.92, 6.71, 3.23, 5.99, 3.74, 5.43);
    path.cubicTo(3.66, 5.23, 3.38, 4.41, 3.82, 3.31);
    path.cubicTo(3.82, 3.31, 4.49, 3.1, 6.02, 4.13);
    path.cubicTo(6.66, 3.95, 7.34, 3.86, 8.02, 3.86);
    path.cubicTo(8.7, 3.86, 9.38, 3.95, 10.02, 4.13);
    path.cubicTo(11.55, 3.1, 12.22, 3.31, 12.22, 3.31);
    path.cubicTo(12.66, 4.41, 12.38, 5.23, 12.3, 5.43);
    path.cubicTo(12.81, 5.99, 13.12, 6.71, 13.12, 7.58);
    path.cubicTo(13.12, 10.65, 11.25, 11.33, 9.47, 11.53);
    path.cubicTo(9.76, 11.78, 10.01, 12.26, 10.01, 13.01);
    path.cubicTo(10.01, 14.08, 10, 14.94, 10, 15.21);
    path.cubicTo(10, 15.42, 10.15, 15.67, 10.55, 15.59);
    path.cubicTo(13.71, 14.53, 16, 11.54, 16, 8);
    path.cubicTo(16, 3.58, 12.42, 0, 8, 0);
    path.close();

    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GithubPainter oldDelegate) =>
      oldDelegate.color != color;
}
