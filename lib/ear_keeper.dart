import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// How starting "부기야" listening went.
enum EarStart {
  /// Listening (or getting its speech model ready first).
  started,

  /// The speech model (about 75MB) is still to come and the phone is on
  /// mobile data: it waits for Wi-Fi unless asked to use data.
  wifi,

  /// The microphone is not allowed.
  denied,

  /// This phone cannot listen this way.
  off,
}

/// Listens for "부기야" on the phone itself, like a phone assistant. On
/// Android a Korean speech model runs on the phone with a quiet ongoing
/// notification ("부기가 듣고 있어요"), so nothing beeps and it goes on with
/// the screen off and after the app is closed. Elsewhere nothing is kept, and the app listens with the
/// phone's speech recognizer while the home screen is open.
abstract class EarKeeper {
  /// The keeper of this phone.
  factory EarKeeper.platform() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? AndroidEarKeeper()
      : const NoEarKeeper();

  /// Whether this keeper hears by itself and passes the words on
  /// ([onHeard]) instead of the app listening.
  bool get hears;

  /// Starts listening; [useData] lets the speech model come over mobile
  /// data.
  Future<EarStart> start({bool useData = false});

  /// Stops listening and takes the notification away.
  Future<void> stop();

  /// Stops hearing while 부기 talks, so it does not hear itself.
  Future<void> quiet(bool quiet);

  /// What was heard while the app was closed, once, when that opened it.
  Future<String?> takeLaunched();

  /// Called when the person stopped listening from the notification.
  set onStopped(VoidCallback? callback);

  /// Called with the words of each thing said.
  set onHeard(ValueChanged<String>? callback);

  /// Called with "fetching" (and how much of the model has come, 0..1),
  /// "listening", "failed" or "off".
  set onState(void Function(String state, double? progress)? callback);
}

/// Phones where the app listens with the speech recognizer instead.
class NoEarKeeper implements EarKeeper {
  const NoEarKeeper();

  @override
  bool get hears => false;

  @override
  Future<EarStart> start({bool useData = false}) async => EarStart.off;

  @override
  Future<void> stop() async {}

  @override
  Future<void> quiet(bool quiet) async {}

  @override
  Future<String?> takeLaunched() async => null;

  @override
  set onStopped(VoidCallback? callback) {}

  @override
  set onHeard(ValueChanged<String>? callback) {}

  @override
  set onState(void Function(String state, double? progress)? callback) {}
}

/// A foreground service of the microphone type with sherpa-onnx
/// (MainActivity, EarService, EarModel).
class AndroidEarKeeper implements EarKeeper {
  AndroidEarKeeper() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'stopped':
          _onStopped?.call();
        case 'heard':
          if (call.arguments case final String words) _onHeard?.call(words);
        case 'state':
          final args = call.arguments as Map<Object?, Object?>;
          _onState?.call(
            args['state'] as String? ?? 'off',
            (args['progress'] as num?)?.toDouble(),
          );
      }
    });
  }

  static const _channel = MethodChannel('yaksoncare/ear');
  VoidCallback? _onStopped;
  ValueChanged<String>? _onHeard;
  void Function(String state, double? progress)? _onState;

  @override
  bool get hears => true;

  @override
  Future<EarStart> start({bool useData = false}) async {
    try {
      final started = await _channel.invokeMethod<String>('start', {
        'useData': useData,
      });
      return EarStart.values.asNameMap()[started] ?? EarStart.off;
    } on Object {
      return EarStart.off;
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
  Future<void> quiet(bool quiet) async {
    try {
      await _channel.invokeMethod<void>('quiet', quiet);
    } on Object {
      // Not listening.
    }
  }

  @override
  Future<String?> takeLaunched() async {
    try {
      return await _channel.invokeMethod<String>('launched');
    } on Object {
      return null;
    }
  }

  @override
  set onStopped(VoidCallback? callback) => _onStopped = callback;

  @override
  set onHeard(ValueChanged<String>? callback) => _onHeard = callback;

  @override
  set onState(void Function(String state, double? progress)? callback) =>
      _onState = callback;
}
