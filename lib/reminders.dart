import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'dose.dart';

/// One phone notification the app asks the system to show later.
class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    this.daily = false,
    this.call = false,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// Repeats every day at the same time.
  final bool daily;

  /// Rings like an incoming call from 부기 instead of a quiet notification.
  final bool call;

  @override
  String toString() =>
      'Reminder($id, $at, $body${daily ? ', daily' : ''}${call ? ', call' : ''})';
}

/// Payload put on dose notifications so a tap opens 부기's call screen.
const reminderPayload = 'boogi-call';

/// The "받기" button on 부기's call notification.
const answerAction = 'answer';

/// How the app was opened.
enum CallLaunch {
  /// Not by 부기's call.
  none,

  /// By 부기's call ringing (the lock screen showed it, or it was tapped):
  /// the call screen still asks to answer.
  ringing,

  /// By "받기" on the call notification: straight to the medicine.
  answered,
}

const _doseBase = 10000;
const _followBase = 20000;
const _refillBase = 30000;
const _recallBase = 45000;
const _visitBase = 50000;

/// Minutes after the dose time when 부기 checks again.
const followUpMinutes = 30;

/// Minutes after an unanswered call when 부기 calls once more.
const recallMinutes = 10;

String _names(Iterable<String> names) {
  final list = names.toSet().toList();
  return list.join(', ');
}

/// Works out every notification the phone should hold for [book].
///
/// Dose times repeat daily, so the app does not need to be open for them.
/// A follow-up is added only for open doses in the next two days,
/// and refill warnings start three days before a supply runs out (not for
/// cold medicine or antibiotics, which end rather than get refilled).
///
/// [snoozed] holds the doses the person put off with "나중에": their own
/// snooze call replaces the automatic call-back.
List<Reminder> planReminders(
  DoseBook book,
  DateTime now, {
  bool call = true,
  Set<String> snoozed = const {},
}) {
  final plan = <Reminder>[];

  final byMinute = <int, List<(Medicine, MedicationSchedule)>>{};
  for (final medicine in book.medicines.where((entry) => entry.active)) {
    for (final schedule in medicine.schedules) {
      byMinute.putIfAbsent(schedule.minute, () => []).add((medicine, schedule));
    }
  }
  final minutes = byMinute.keys.toList()..sort();
  for (final minute in minutes) {
    final entries = byMinute[minute]!;
    var at = DateTime(now.year, now.month, now.day, minute ~/ 60, minute % 60);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    final first = entries
        .map((entry) => entry.$2.firstDay)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    while (calendarDay(at).isBefore(first)) {
      at = at.add(const Duration(days: 1));
    }
    final names = _names(entries.map((entry) => entry.$1.name));
    plan.add(
      Reminder(
        id: _doseBase + minute,
        at: at,
        title: call ? '부기에게서 전화가 왔어요' : '부기의 복약 알림',
        body: '$names 드실 시간이에요. 드시고 "먹었어요"를 눌러 주세요.',
        daily: true,
        call: call,
      ),
    );
  }

  // An unanswered call rings once more ten minutes later, like a person
  // calling back.
  if (call) {
    final recall = <DateTime, List<String>>{};
    for (final dose in book.near(now)) {
      if (dose.status(now) != DoseStatus.scheduled) continue;
      if (snoozed.contains(dose.key)) continue;
      final at = dose.due.add(const Duration(minutes: recallMinutes));
      if (!at.isAfter(now) || at.difference(now) > const Duration(days: 2)) {
        continue;
      }
      recall.putIfAbsent(at, () => []).add(dose.name);
    }
    for (final at in recall.keys.toList()..sort()) {
      final offset = calendarDay(at).difference(calendarDay(now)).inHours ~/ 24;
      plan.add(
        Reminder(
          id: _recallBase + offset * 1440 + at.hour * 60 + at.minute,
          at: at,
          title: '부기가 다시 전화했어요',
          body: '${_names(recall[at]!)} 드실 시간이에요. 받아서 "먹었어요"를 눌러 주세요.',
          call: true,
        ),
      );
    }
  }

  final open = <DateTime, List<String>>{};
  for (final dose in book.near(now)) {
    if (dose.status(now) != DoseStatus.scheduled) continue;
    final at = dose.due.add(const Duration(minutes: followUpMinutes));
    if (!at.isAfter(now) || at.difference(now) > const Duration(days: 2)) {
      continue;
    }
    open.putIfAbsent(at, () => []).add(dose.name);
  }
  final times = open.keys.toList()..sort();
  for (final at in times) {
    final offset = calendarDay(at).difference(calendarDay(now)).inHours ~/ 24;
    plan.add(
      Reminder(
        id: _followBase + offset * 1440 + at.hour * 60 + at.minute,
        at: at,
        title: '부기가 다시 여쭤봐요',
        body:
            '${_names(open[at]!)} 기록이 아직 없어요. '
            '드셨으면 "먹었어요", 기억이 안 나면 "기억이 안 나요"를 눌러 주세요.',
      ),
    );
  }

  for (final medicine in book.medicines) {
    if (medicine.shortCourse) continue;
    final left = medicine.daysLeft(now);
    if (left == null || left < 0 || left > 3) continue;
    var at = DateTime(now.year, now.month, now.day, 9);
    if (!at.isAfter(now)) at = at.add(const Duration(days: 1));
    final days = left - calendarDay(at).difference(calendarDay(now)).inDays;
    plan.add(
      Reminder(
        id: _refillBase + medicine.id,
        at: at,
        title: '약이 곧 떨어져요',
        body: days <= 0
            ? '${medicine.name}이(가) 오늘 떨어져요. 병원·약국에 들러 주세요.'
            : '${medicine.name}이(가) $days일 뒤 떨어져요. 병원·약국 방문을 챙겨 주세요.',
      ),
    );
  }

  plan.addAll(planVisitReminders(book, now));
  return plan;
}

/// Reminds of each hospital visit in the next 60 days: the evening
/// before at 7 and two hours before (not earlier than 7 in the morning).
List<Reminder> planVisitReminders(DoseBook book, DateTime now) {
  final plan = <Reminder>[];
  final end = now.add(const Duration(days: 60));
  for (final visit in book.visits) {
    if (!visit.at.isAfter(now) || visit.at.isAfter(end)) continue;
    final memo = visit.memo.isEmpty ? '' : ' ${visit.memo}';
    final eve = calendarDay(visit.at, -1).add(const Duration(hours: 19));
    if (eve.isAfter(now)) {
      plan.add(
        Reminder(
          id: _visitBase + (visit.id % 5000) * 2,
          at: eve,
          title: '내일은 병원 가는 날이에요',
          body:
              '내일 ${clockText(visit.at)} ${visit.place}.$memo '
              '약 봉투와 신분증을 챙겨 두세요.',
        ),
      );
    }
    var before = visit.at.subtract(const Duration(hours: 2));
    final morning = calendarDay(visit.at).add(const Duration(hours: 7));
    if (before.isBefore(morning)) before = morning;
    if (before.isAfter(visit.at)) before = visit.at;
    if (before.isAfter(now)) {
      plan.add(
        Reminder(
          id: _visitBase + (visit.id % 5000) * 2 + 1,
          at: before,
          title: '오늘 병원 가는 날이에요',
          body: '${clockText(visit.at)} ${visit.place}.$memo 늦지 않게 챙겨요.',
        ),
      );
    }
  }
  return plan;
}

/// Hands planned notifications to the phone.
abstract interface class Reminders {
  /// Replaces every scheduled notification with [plan].
  Future<void> sync(List<Reminder> plan);

  /// Asks for the notification permissions the plan needs.
  Future<void> requestPermission();

  /// Whether the app was opened by 부기's call, and how.
  Future<CallLaunch> callLaunch();

  /// Stops a call notification that is still ringing, once the app is open
  /// and shows the call itself.
  Future<void> stopRinging();
}

/// Uses the phone's own notification and alarm system, so 부기 calls even
/// when the app is closed.
class DeviceReminders implements Reminders {
  DeviceReminders({void Function(CallLaunch how)? onTap}) : _onTap = onTap;

  final void Function(CallLaunch how)? _onTap;
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;

  Future<bool> _init() => _ready ??= () async {
    if (kIsWeb) return false;
    tz_data.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Seoul'));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != reminderPayload) return;
        _onTap?.call(
          response.actionId == answerAction
              ? CallLaunch.answered
              : CallLaunch.ringing,
        );
      },
    );
    return true;
  }();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> requestPermission() async {
    if (!await _init()) return;
    await _android?.requestNotificationsPermission();
    await _android?.requestFullScreenIntentPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: false, sound: true);
  }

  Future<void> requestExactAlarms() async {
    if (!await _init()) return;
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<CallLaunch> callLaunch() async {
    if (!await _init()) return CallLaunch.none;
    final details = await _plugin.getNotificationAppLaunchDetails();
    final response = details?.notificationResponse;
    if (details?.didNotificationLaunchApp != true ||
        response?.payload != reminderPayload) {
      return CallLaunch.none;
    }
    return response?.actionId == answerAction
        ? CallLaunch.answered
        : CallLaunch.ringing;
  }

  @override
  Future<void> stopRinging() async {
    if (!await _init()) return;
    final android = _android;
    if (android == null) return;
    for (final shown in await android.getActiveNotifications()) {
      if (shown.channelId == _callChannel && shown.id != null) {
        // This also drops the daily schedule; the app plans again right
        // after (see the caller).
        await _plugin.cancel(id: shown.id!);
      }
    }
  }

  @override
  Future<void> sync(List<Reminder> plan) async {
    if (!await _init()) return;
    final exact = await _android?.canScheduleExactNotifications() ?? true;
    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    await _plugin.cancelAll();
    for (final reminder in plan) {
      await _plugin.zonedSchedule(
        id: reminder.id,
        scheduledDate: tz.TZDateTime.from(reminder.at, tz.local),
        title: reminder.title,
        body: reminder.body,
        payload: reminder.call || reminder.id < _refillBase
            ? reminderPayload
            : null,
        androidScheduleMode: mode,
        matchDateTimeComponents: reminder.daily
            ? DateTimeComponents.time
            : null,
        notificationDetails: NotificationDetails(
          android: reminder.call
              ? AndroidNotificationDetails(
                  _callChannel,
                  '부기 전화',
                  channelDescription: '약 먹을 시간에 부기가 전화처럼 계속 울려요.',
                  importance: Importance.max,
                  priority: Priority.max,
                  category: AndroidNotificationCategory.call,
                  fullScreenIntent: true,
                  sound: const UriAndroidNotificationSound(
                    'content://settings/system/ringtone',
                  ),
                  audioAttributesUsage:
                      AudioAttributesUsage.notificationRingtone,
                  enableVibration: true,
                  vibrationPattern: Int64List.fromList([0, 1000, 1000, 1000]),
                  // FLAG_INSISTENT: the ringtone repeats until answered, like
                  // a phone call, for at most a minute.
                  additionalFlags: Int32List.fromList([4]),
                  timeoutAfter: 60000,
                  actions: const [
                    AndroidNotificationAction(
                      answerAction,
                      '받기',
                      showsUserInterface: true,
                    ),
                    AndroidNotificationAction('later', '나중에'),
                  ],
                )
              : const AndroidNotificationDetails(
                  'boogi_reminder',
                  '부기 알림',
                  channelDescription: '복약 확인과 약 떨어짐 알림이에요.',
                  importance: Importance.high,
                  priority: Priority.high,
                  category: AndroidNotificationCategory.reminder,
                ),
          iOS: const DarwinNotificationDetails(presentSound: true),
        ),
      );
    }
  }
}

/// A new channel id: Android keeps a channel's sound once it is made, and
/// the first channel had a short notification sound.
const _callChannel = 'boogi_call_ring';

/// Does nothing; used where the phone has no notification system.
class NoReminders implements Reminders {
  const NoReminders();

  @override
  Future<void> sync(List<Reminder> plan) async {}

  @override
  Future<void> requestPermission() async {}

  @override
  Future<CallLaunch> callLaunch() async => CallLaunch.none;

  @override
  Future<void> stopRinging() async {}
}
