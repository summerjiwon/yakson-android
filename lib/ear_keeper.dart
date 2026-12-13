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

/// Where "부기야" listening is on this phone, for the check screen.
class EarCheck {
  const EarCheck({
    this.phone = '',
    this.android = 0,
    this.supported = false,
    this.mic = false,
    this.notifications = false,
    this.channelOff = false,
    this.model = false,
    this.modelBytes = 0,
    this.modelTotal = 0,
    this.running = false,
    this.state = 'off',
    this.problem,
    this.crashes = 0,
    this.heard,
    this.heardAgo,
    this.segments = 0,
    this.level = 0,
    this.muted = false,
    this.battery = false,
  });

  factory EarCheck.fromMap(Map<Object?, Object?> map) => EarCheck(
    phone: map['phone'] as String? ?? '',
    android: (map['android'] as num?)?.toInt() ?? 0,
    supported: map['supported'] as bool? ?? false,
    mic: map['mic'] as bool? ?? false,
    notifications: map['notifications'] as bool? ?? false,
    channelOff: map['channelOff'] as bool? ?? false,
    model: map['model'] as bool? ?? false,
    modelBytes: (map['modelBytes'] as num?)?.toInt() ?? 0,
    modelTotal: (map['modelTotal'] as num?)?.toInt() ?? 0,
    running: map['running'] as bool? ?? false,
    state: map['state'] as String? ?? 'off',
    problem: map['problem'] as String?,
    crashes: (map['crashes'] as num?)?.toInt() ?? 0,
    heard: map['heard'] as String?,
    heardAgo: (map['heardAgo'] as num?)?.toInt(),
    segments: (map['segments'] as num?)?.toInt() ?? 0,
    level: (map['level'] as num?)?.toDouble() ?? 0,
    muted: map['muted'] as bool? ?? false,
    battery: map['battery'] as bool? ?? false,
  );

  /// Maker and model, e.g. "samsung SM-S921N".
  final String phone;

  /// The Android version number (API level).
  final int android;

  /// Whether the speech engine is built for this phone.
  final bool supported;

  /// Whether the microphone is allowed.
  final bool mic;

  /// Whether the app may show notifications.
  final bool notifications;

  /// Whether the listening notification itself was turned off.
  final bool channelOff;

  /// Whether the speech model is all on the phone.
  final bool model;

  final int modelBytes;
  final int modelTotal;

  /// Whether the listening service is there.
  final bool running;

  /// "fetching", "listening", "failed" or "off".
  final String state;

  /// Why it stopped or did not start, in the engine's words.
  final String? problem;

  /// How many times in a row the engine ended the app.
  final int crashes;

  /// The last words made out of speech, and how many seconds ago.
  final String? heard;
  final int? heardAgo;

  /// How many times speech was noticed since the app started.
  final int segments;

  /// How loud the microphone is now, 0..1.
  final double level;

  /// Whether it is not hearing now because 부기 talks.
  final bool muted;

  /// Whether the phone lets it run without battery saving.
  final bool battery;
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
  /// data, and [retry] tries again after the engine failed.
  Future<EarStart> start({bool useData = false, bool retry = false});

  /// Where listening is now, or null where the phone has no such check.
  Future<EarCheck?> check();

  /// Opens the phone's settings for the app ([notifications]: its
  /// notification settings).
  Future<void> openSettings({bool notifications = false});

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
  Future<EarStart> start({bool useData = false, bool retry = false}) async =>
      EarStart.off;

  @override
  Future<EarCheck?> check() async => null;

  @override
  Future<void> openSettings({bool notifications = false}) async {}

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
  Future<EarStart> start({bool useData = false, bool retry = false}) async {
    try {
      final started = await _channel.invokeMethod<String>('start', {
        'useData': useData,
        'retry': retry,
      });
      return EarStart.values.asNameMap()[started] ?? EarStart.off;
    } on Object {
      return EarStart.off;
    }
  }

  @override
  Future<EarCheck?> check() async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>('check');
      return map == null ? null : EarCheck.fromMap(map);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> openSettings({bool notifications = false}) async {
    try {
      await _channel.invokeMethod<bool>(
        'settings',
        notifications ? 'notifications' : 'app',
      );
    } on Object {
      // No settings page to open.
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
