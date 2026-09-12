import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

/// Haptic feedback utility for enhanced UX.
/// Provides consistent vibration feedback across the app.
class HapticService {
  const HapticService._();

  /// Light impact feedback - for selections, toggles
  static Future<void> lightImpact() async {
    try {
      await HapticFeedback.lightImpact();
    } catch (e) {
      if (kDebugMode) {
        print('Haptic feedback error: $e');
      }
    }
  }

  /// Medium impact feedback - for button presses
  static Future<void> mediumImpact() async {
    try {
      await HapticFeedback.mediumImpact();
    } catch (e) {
      if (kDebugMode) {
        print('Haptic feedback error: $e');
      }
    }
  }

  /// Heavy impact feedback - for important actions, errors
  static Future<void> heavyImpact() async {
    try {
      await HapticFeedback.heavyImpact();
    } catch (e) {
      if (kDebugMode) {
        print('Haptic feedback error: $e');
      }
    }
  }

  /// Selection feedback - for tab changes, picker scrolls
  static Future<void> selectionClick() async {
    try {
      await HapticFeedback.selectionClick();
    } catch (e) {
      if (kDebugMode) {
        print('Haptic feedback error: $e');
      }
    }
  }

  /// Vibrate feedback - for notifications, alerts
  static Future<void> vibrate() async {
    try {
      await HapticFeedback.vibrate();
    } catch (e) {
      if (kDebugMode) {
        print('Haptic feedback error: $e');
      }
    }
  }

  /// Success pattern - double light impact
  static Future<void> success() async {
    await lightImpact();
    await Future.delayed(const Duration(milliseconds: 100));
    await lightImpact();
  }

  /// Error pattern - heavy impact
  static Future<void> error() async {
    await heavyImpact();
  }

  /// Warning pattern - medium impact
  static Future<void> warning() async {
    await mediumImpact();
  }
}
