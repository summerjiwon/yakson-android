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

const _doseBase = 10000;
const _followBase = 20000;
const _refillBase = 30000;
const _visitBase = 50000;

/// Minutes after the dose time when 부기 checks again.
const followUpMinutes = 30;

String _names(Iterable<String> names) {
  final list = names.toSet().toList();
  return list.join(', ');
}

/// Works out every notification the phone should hold for [book].
///
/// Dose times repeat daily, so the app does not need to be open for them.
/// A follow-up is added only for open doses in the next two days,
/// and refill warnings start three days before a supply runs out.
List<Reminder> planReminders(DoseBook book, DateTime now, {bool call = true}) {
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

  /// Whether the app was opened by tapping a 부기 call notification.
  Future<bool> openedFromCall();
}

/// Uses the phone's own notification and alarm system, so 부기 calls even
/// when the app is closed.
class DeviceReminders implements Reminders {
  DeviceReminders({void Function()? onTap}) : _onTap = onTap;

  final void Function()? _onTap;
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
        if (response.payload == reminderPayload) _onTap?.call();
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
  Future<bool> openedFromCall() async {
    if (!await _init()) return false;
    final details = await _plugin.getNotificationAppLaunchDetails();
    return details?.didNotificationLaunchApp == true &&
        details?.notificationResponse?.payload == reminderPayload;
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
              ? const AndroidNotificationDetails(
                  'boogi_call',
                  '부기 전화',
                  channelDescription: '약 먹을 시간에 부기가 전화처럼 울려요.',
                  importance: Importance.max,
                  priority: Priority.max,
                  category: AndroidNotificationCategory.call,
                  fullScreenIntent: true,
                  audioAttributesUsage:
                      AudioAttributesUsage.notificationRingtone,
                  timeoutAfter: 60000,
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

/// Does nothing; used where the phone has no notification system.
class NoReminders implements Reminders {
  const NoReminders();

  @override
  Future<void> sync(List<Reminder> plan) async {}

  @override
  Future<void> requestPermission() async {}

  @override
  Future<bool> openedFromCall() async => false;
}
