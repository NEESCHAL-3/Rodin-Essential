import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';

class RodinHaptics {
  const RodinHaptics._();

  static final NativeHaptics _backend = RodinBackend.instance;

  static void nativeFeedback(int kind) => _backend.haptic(kind);

  static void _send(int kind) {
    if (!RodinInteractionSettings.hapticsEnabled) return;
    nativeFeedback(kind);
  }

  static void tap() => _send(1);
  static void context() => _send(2);
  static void toggle(bool enabled) => _send(enabled ? 3 : 4);
  static void segment() => _send(5);
  static void frequentSegment() => _send(6);
  static void confirm() => _send(7);
  static void reject() => _send(8);
  static void back() => _send(9);

  static ValueChanged<bool>? toggleCallback(ValueChanged<bool>? callback) {
    if (callback == null) return null;
    return (bool enabled) {
      toggle(enabled);
      callback(enabled);
    };
  }
}
