import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';

class RodinInteractionSettings {
  const RodinInteractionSettings._();

  static const int _motionModelVersion = 6;

  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static double motionSpeed = 1.00;
  static bool hapticsEnabled = true;
  static bool _loaded = false;

  static File get _file {
    final Directory parent = Directory.systemTemp.parent;

    return File('${parent.path}/files/rodin-interaction.json');
  }

  static double get motionProgress {
    return ((motionSpeed.clamp(0.75, 1.35) - 0.75) / 0.60).toDouble();
  }

  static String get motionLabel {
    if (motionSpeed < 0.90) return 'Relaxed and cinematic';
    if (motionSpeed > 1.15) return 'Direct and responsive';
    return 'Balanced and fluid';
  }

  static double _mix(double relaxed, double direct) {
    return relaxed + (direct - relaxed) * motionProgress;
  }

  static Curve get pressCurve =>
      Cubic(_mix(0.16, 0.28), _mix(1.00, 0.00), _mix(0.30, 0.18), 1.00);

  static Curve get transitionCurve =>
      Cubic(_mix(0.16, 0.26), _mix(1.00, 0.00), _mix(0.30, 0.16), 1.00);

  static double get pressScale => _mix(0.985, 0.965);

  static double get pressOpacity => _mix(0.975, 0.935);

  static double get detailSlideDistance => _mix(0.035, 0.065);

  static double get pageScale => _mix(0.985, 0.992);

  static SpringDescription get interactionSpring =>
      SpringDescription.withDampingRatio(
        mass: 0.8,
        stiffness: _mix(430, 560),
        ratio: 0.78,
      );

  static Duration motionDuration(int baseMilliseconds) {
    final double speed = motionSpeed.clamp(0.75, 1.35).toDouble();
    final int milliseconds = (baseMilliseconds / speed).round().clamp(70, 900);

    return Duration(milliseconds: milliseconds);
  }

  static Future<void> load() async {
    if (_loaded) {
      return;
    }

    _loaded = true;

    try {
      final File file = _file;

      if (!await file.exists()) {
        revision.value += 1;
        return;
      }

      final Object? decoded = jsonDecode(await file.readAsString());

      if (decoded is! Map<String, dynamic>) {
        revision.value += 1;
        return;
      }

      final int version = (decoded['motionModelVersion'] as num?)?.toInt() ?? 0;

      if (version >= _motionModelVersion) {
        final num? raw = decoded['motionSpeed'] as num?;
        motionSpeed = (raw?.toDouble() ?? 1.00).clamp(0.75, 1.35).toDouble();
      } else {
        motionSpeed = 1.00;
      }

      final Object? hapticRaw = decoded['hapticsEnabled'];

      if (hapticRaw is bool) {
        hapticsEnabled = hapticRaw;
      }

      revision.value += 1;

      if (version != _motionModelVersion) {
        await _persist();
      }
    } catch (_) {
      revision.value += 1;
    }
  }

  static void previewMotionSpeed(double value) {
    motionSpeed = value.clamp(0.75, 1.35).toDouble();
  }

  static Future<void> commitMotionSpeed(double value) async {
    previewMotionSpeed(value);
    revision.value += 1;
    await _persist();
  }

  static Future<void> resetMotion() async {
    motionSpeed = 1.00;
    revision.value += 1;
    await _persist();
  }

  static Future<void> setHaptics(bool enabled) async {
    hapticsEnabled = enabled;
    revision.value += 1;
    await _persist();
  }

  static Future<void> _persist() async {
    try {
      final File file = _file;

      await file.parent.create(recursive: true);

      await file.writeAsString(
        jsonEncode(<String, Object>{
          'motionModelVersion': _motionModelVersion,
          'motionSpeed': motionSpeed,
          'hapticsEnabled': hapticsEnabled,
        }),
        flush: false,
      );
    } catch (_) {}
  }
}
