import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/app/rodin_app.dart';
import 'package:rodin_essential_ui/app/rodin_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _RodinLaunchFrame());

  unawaited(RodinThemeController.bootstrap());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // Native startup is already connecting asynchronously. Read that cache
    // before building the dashboard, without delaying the initial white frame.
    RodinBackend.instance.start();
    runApp(const RodinEssentialApp());
  });
}

class _RodinLaunchFrame extends StatelessWidget {
  const _RodinLaunchFrame();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(color: Colors.white);
  }
}
