import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// What the phone allows 부기, for the "부기 준비하기" setup.
class SetupState {
  const SetupState({
    this.mic = true,
    this.notifications = true,
    this.exactAlarms = true,
    this.fullScreen = true,
    this.battery = true,
  });

  factory SetupState.fromMap(Map<Object?, Object?> map) => SetupState(
    mic: map['mic'] as bool? ?? true,
    notifications: map['notifications'] as bool? ?? true,
    exactAlarms: map['exactAlarms'] as bool? ?? true,
    fullScreen: map['fullScreen'] as bool? ?? true,
    battery: map['battery'] as bool? ?? true,
  );

  /// Hearing "부기야".
  final bool mic;

  /// 부기's calls and reminders.
  final bool notifications;

  /// Calls right on the minute instead of a few minutes late.
  final bool exactAlarms;

  /// The call filling the screen when the phone is locked.
  final bool fullScreen;

  /// Not put to sleep by battery saving, so calls and listening go on.
  final bool battery;

  bool get done => mic && notifications && exactAlarms && fullScreen && battery;
}

/// Asks the phone for what 부기 needs, one after another. A phone never
/// lets an app allow itself: the person taps "허용" on each, and two of them
/// are switches on a settings page.
abstract class PhoneSetup {
  factory PhoneSetup.platform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidPhoneSetup()
      : const NoPhoneSetup();

  /// What is allowed now, or null where there is nothing to set up.
  Future<SetupState?> state();

  /// The microphone and notifications, in the phone's own windows.
  Future<void> askBasics();

  /// The phone's "battery saving off for this app?" window.
  Future<bool> askBattery();

  /// The settings page with the "알람 및 리마인더" switch.
  Future<bool> askExactAlarms();

  /// The settings page with the full-screen notification switch.
  Future<bool> askFullScreen();
}

class NoPhoneSetup implements PhoneSetup {
  const NoPhoneSetup();

  @override
  Future<SetupState?> state() async => null;

  @override
  Future<void> askBasics() async {}

  @override
  Future<bool> askBattery() async => false;

  @override
  Future<bool> askExactAlarms() async => false;

  @override
  Future<bool> askFullScreen() async => false;
}

/// MainActivity's "yaksoncare/setup" channel.
class AndroidPhoneSetup implements PhoneSetup {
  static const _channel = MethodChannel('yaksoncare/setup');

  Future<bool> _open(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<SetupState?> state() async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>('state');
      return map == null ? null : SetupState.fromMap(map);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> askBasics() => _open('basics');

  @override
  Future<bool> askBattery() => _open('battery');

  @override
  Future<bool> askExactAlarms() => _open('exactAlarms');

  @override
  Future<bool> askFullScreen() => _open('fullScreen');
}
