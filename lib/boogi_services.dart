import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:health/health.dart';
import 'package:image_picker/image_picker.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;
import 'dose.dart';

bool get supportsDeviceFeatures =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

int? prescriptionDays(String input) {
  final matches = RegExp(
    r'(?:총\s*투약\s*일수|복약\s*기간|투약\s*기간|투약\s*일수)\s*[:：]?\s*(\d{1,3})\s*일(?![가-힣])',
  ).allMatches(input).map((m) => int.parse(m.group(1)!)).toSet();
  if (matches.length != 1 || matches.first < 1 || matches.first > 365) {
    return null;
  }
  return matches.first;
}

Future<String?> scanPrescription() async {
  final image = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 2400,
    imageQuality: 94,
  );
  if (image == null) return null;
  return const MethodChannel(
    'boogi/vision',
  ).invokeMethod<String>('read', image.path);
}

final _voice = FlutterTts();
Future<void> say(String words) async {
  try {
    await _voice.stop();
    await _voice.setLanguage('ko-KR');
    await _voice.setSpeechRate(.45);
    await _voice.speak(words);
  } catch (_) {
    /* The visual message is always shown. */
  }
}

Future<void> stopVoice() async {
  try {
    await _voice.stop();
  } catch (_) {}
}

Future<int?> readSteps(DateTime now) async {
  if (!supportsDeviceFeatures) return null;
  final health = Health();
  await health.configure();
  if (!await health.requestAuthorization(
    [HealthDataType.STEPS],
    permissions: [HealthDataAccess.READ],
  )) {
    return null;
  }
  return health.getTotalStepsInInterval(
    calendarDay(now),
    now,
    includeManualEntry: false,
  );
}

const doseMessage = '약 드실 시간이에요!';
const refillMessage = '오늘은 약 받으러 가는 날이에요!';

class BoogiAlarms {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void> _queue = Future.value();
  bool _ready = false;
  Future<String?> sync(DoseBook book, DateTime now, {bool ask = false}) {
    final job = _queue.then((_) => _sync(book, now, ask));
    _queue = job.then<void>((_) {}, onError: (Object _) {});
    return job;
  }

  Future<String?> _sync(DoseBook book, DateTime now, bool ask) async {
    if (!supportsDeviceFeatures) return null;
    try {
      if (!_ready) {
        zones.initializeTimeZones();
        await _plugin.initialize(
          const InitializationSettings(
            android: AndroidInitializationSettings('boogi_alarm'),
            iOS: DarwinInitializationSettings(
              requestSoundPermission: false,
              requestAlertPermission: false,
              requestBadgePermission: false,
            ),
          ),
        );
        _ready = true;
      }
      final zone = tz.getLocation(
        (await FlutterTimezone.getLocalTimezone()).identifier,
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      if (ask &&
          (await android?.requestNotificationsPermission() == false ||
              await ios?.requestPermissions(
                    alert: true,
                    sound: true,
                    badge: false,
                  ) ==
                  false)) {
        return '복약 일정은 저장했어요. 알림을 받으려면 기기 설정에서 허용해 주세요.';
      }
      final exact = await android?.canScheduleExactNotifications() ?? true;
      final reminders = <DateTime, bool>{};
      // iOS accepts 64 pending notifications. Refill the nearest 60 on launch and resume.
      for (var day = 0; day < 365 && reminders.length < 60; day++) {
        final date = calendarDay(now, day);
        for (final dose in book.onDay(date)) {
          if (!dose.due.isAfter(now) || dose.takenAt != null || dose.closed) {
            continue;
          }
          final med = book.medicines.firstWhere((m) => m.id == dose.medicineId);
          final finalTime =
              med.lastDay == date &&
              med.schedules.last.minute == dose.due.hour * 60 + dose.due.minute;
          reminders.update(
            dose.due,
            (v) => v || finalTime,
            ifAbsent: () => finalTime,
          );
        }
      }
      final valid = <int>{};
      final entries = reminders.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final e in entries.take(60)) {
        final id = e.key.millisecondsSinceEpoch ~/ 60000;
        valid.add(id);
        await _plugin.zonedSchedule(
          id,
          '복약 도우미 부기',
          e.value ? '$doseMessage $refillMessage' : doseMessage,
          tz.TZDateTime.from(e.key, zone),
          NotificationDetails(
            android: AndroidNotificationDetails(
              e.value ? 'boogi_refill_v1' : 'boogi_dose_v1',
              e.value ? '부기 종료일 알림' : '부기 복약 알람',
              sound: RawResourceAndroidNotificationSound(
                e.value ? 'boogi_refill' : 'boogi_dose',
              ),
              importance: Importance.max,
              priority: Priority.high,
            ),
            iOS: DarwinNotificationDetails(
              presentSound: true,
              sound: e.value ? 'boogi_refill.wav' : 'boogi_dose.wav',
            ),
          ),
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      for (final old in await _plugin.pendingNotificationRequests()) {
        if (!valid.contains(old.id)) await _plugin.cancel(old.id);
      }
      if (ask && !exact) return '일정은 저장했어요. 기기 설정에서 정확한 알람을 허용하면 정시에 울려요.';
      return null;
    } catch (_) {
      return ask ? '복약 일정은 저장했어요. 기기 알림 설정을 확인해 주세요.' : null;
    }
  }
}
