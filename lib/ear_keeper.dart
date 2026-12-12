import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps "부기야" listening allowed while the app is in the background.
/// On Android this is a quiet ongoing notification ("부기가 듣고 있어요")
/// that lets the app keep the microphone; elsewhere nothing is kept and
/// listening pauses while the app is put away.
abstract class EarKeeper {
  /// The keeper of this phone.
  factory EarKeeper.platform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidEarKeeper()
      : const NoEarKeeper();

  /// Starts keeping. True when listening can go on in the background.
  Future<bool> start();

  /// Stops keeping and takes the notification away.
  Future<void> stop();

  /// Called when the person stopped listening from the notification.
  set onStopped(VoidCallback? callback);
}

/// Phones where the app cannot listen in the background.
class NoEarKeeper implements EarKeeper {
  const NoEarKeeper();

  @override
  Future<bool> start() async => false;

  @override
  Future<void> stop() async {}

  @override
  set onStopped(VoidCallback? callback) {}
}

/// A foreground service of the microphone type (MainActivity, EarService).
class AndroidEarKeeper implements EarKeeper {
  AndroidEarKeeper() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'stopped') _onStopped?.call();
    });
  }

  static const _channel = MethodChannel('yaksoncare/ear');
  VoidCallback? _onStopped;

  @override
  Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      // Nothing was kept.
    }
  }

  @override
  set onStopped(VoidCallback? callback) => _onStopped = callback;
}
