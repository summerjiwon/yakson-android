import 'dart:convert';

import 'package:http/http.dart' as http;

import 'boogi.dart';
import 'dose.dart';
import 'health.dart';
import 'ranking.dart';

/// This copy of the app, sent with research records so a problem can be
/// traced to a version. Kept the same as pubspec.yaml (a test checks it).
const appVersion = '0.2.6';

/// Answers that describe a participant, stored by id and shown in Korean.
const labAgeBands = {
  'under60': '60세 미만',
  '60-64': '60~64세',
  '65-69': '65~69세',
  '70-74': '70~74세',
  '75-79': '75~79세',
  '80+': '80세 이상',
};
const labSexes = {'female': '여자', 'male': '남자', 'none': '말하지 않을래요'};
const labConditions = {
  'bp': '고혈압',
  'diabetes': '당뇨',
  'lipid': '고지혈증',
  'joint': '관절·통증',
  'heart': '심장',
  'other': '그 밖의 병',
};
const labPhoneSkills = {'good': '잘 써요', 'some': '조금 써요', 'hard': '어려워요'};

/// How each dose was recorded, for "which reminder works".
const labVia = {'call': '부기 전화', 'alarm': '알림', 'app': '앱에서 직접', 'voice': '말로'};

/// The questions asked when taking part starts and again at the end, so
/// the two can be compared. The end adds how 부기 helped.
class LabSurvey {
  const LabSurvey({
    required this.missedDays,
    required this.forget,
    required this.confidence,
    required this.at,
    this.easier,
    this.satisfied,
    this.keepUsing,
    this.familyCalm,
  });

  /// Days in the last week a dose was left out, 0 to 7.
  final int missedDays;

  /// How often the dose time is forgotten: 0 never to 3 often.
  final int forget;

  /// How sure the person is of taking medicine on time: 1 to 5.
  final int confidence;

  /// End only: whether 부기 made it easier (1 to 5), how satisfied they are
  /// (1 to 5), whether they want to keep using it (yes, unsure, no) and
  /// whether the family feels more at ease (1 to 5, null when not asked).
  final int? easier;
  final int? satisfied;
  final String? keepUsing;
  final int? familyCalm;

  final DateTime at;

  static const forgetLabels = {
    3: '자주 있어요',
    2: '가끔 있어요',
    1: '거의 없어요',
    0: '전혀 없어요',
  };
  static const keepLabels = {'yes': '네', 'unsure': '잘 모르겠어요', 'no': '아니요'};

  factory LabSurvey.fromJson(Map<String, dynamic> json) {
    int score(String key, int low, int high) {
      final value = json[key] as int;
      if (value < low || value > high) throw const FormatException('survey');
      return value;
    }

    int? optional(String key) => json[key] == null ? null : score(key, 1, 5);
    final keep = json['keepUsing'] as String?;
    if (keep != null && !keepLabels.containsKey(keep)) {
      throw const FormatException('survey');
    }
    return LabSurvey(
      missedDays: score('missedDays', 0, 7),
      forget: score('forget', 0, 3),
      confidence: score('confidence', 1, 5),
      at: DateTime.parse(json['at'] as String),
      easier: optional('easier'),
      satisfied: optional('satisfied'),
      keepUsing: keep,
      familyCalm: optional('familyCalm'),
    );
  }

  Map<String, Object> toJson() => {
    'missedDays': missedDays,
    'forget': forget,
    'confidence': confidence,
    'at': at.toIso8601String(),
    'easier': ?easier,
    'satisfied': ?satisfied,
    'keepUsing': ?keepUsing,
    'familyCalm': ?familyCalm,
  };
}

/// Taking part in the 리빙랩 research: what the person agreed to and the
/// answers that describe them. Kept on this phone; sent with [labPayload].
class LabProfile {
  const LabProfile({
    this.joined,
    this.ageBand = '',
    this.sex = '',
    this.alone,
    this.conditions = const {},
    this.phoneSkill = '',
    this.pre,
    this.post,
    this.sentAt,
    this.opens = const {},
  });

  /// When the person agreed to take part; null when they do not.
  final DateTime? joined;
  final String ageBand;
  final String sex;

  /// Lives alone (true) or with family (false).
  final bool? alone;
  final Set<String> conditions;
  final String phoneSkill;
  final LabSurvey? pre;
  final LabSurvey? post;

  /// The last time the records reached the server.
  final DateTime? sentAt;

  /// How many times the app was opened each day ([dayKey]), last 60 days.
  final Map<String, int> opens;

  static const endAfterDays = 28;

  bool get taking => joined != null;

  /// Every question about the person is answered.
  bool get described =>
      ageBand.isNotEmpty &&
      sex.isNotEmpty &&
      alone != null &&
      phoneSkill.isNotEmpty;

  /// Day of taking part, 1 on the day they joined.
  int dayOf(DateTime now) => joined == null
      ? 0
      : (calendarDay(now).difference(calendarDay(joined!)).inHours / 24)
                .round() +
            1;

  /// The end survey is asked after four weeks.
  bool endDue(DateTime now) =>
      taking && post == null && dayOf(now) > endAfterDays;

  /// Counts one more opening of the app today.
  LabProfile opened(DateTime now) {
    if (!taking) return this;
    final today = dayKey(now);
    final cutoff = dayKey(calendarDay(now, -59));
    return copyWith(
      opens: {
        for (final entry in opens.entries)
          if (entry.key.compareTo(cutoff) >= 0) entry.key: entry.value,
        today: (opens[today] ?? 0) + 1,
      },
    );
  }

  LabProfile copyWith({
    DateTime? joined,
    String? ageBand,
    String? sex,
    bool? alone,
    Set<String>? conditions,
    String? phoneSkill,
    LabSurvey? pre,
    LabSurvey? post,
    DateTime? sentAt,
    Map<String, int>? opens,
  }) => LabProfile(
    joined: joined ?? this.joined,
    ageBand: ageBand ?? this.ageBand,
    sex: sex ?? this.sex,
    alone: alone ?? this.alone,
    conditions: conditions ?? this.conditions,
    phoneSkill: phoneSkill ?? this.phoneSkill,
    pre: pre ?? this.pre,
    post: post ?? this.post,
    sentAt: sentAt ?? this.sentAt,
    opens: opens ?? this.opens,
  );

  factory LabProfile.fromJson(Map<String, dynamic> json) {
    String pick(String key, Map<String, String> allowed) {
      final value = json[key] as String? ?? '';
      return allowed.containsKey(value) ? value : '';
    }

    final joined = json['joined'] as String?;
    final sent = json['sentAt'] as String?;
    final pre = json['pre'] as Map<String, dynamic>?;
    final post = json['post'] as Map<String, dynamic>?;
    return LabProfile(
      joined: joined == null ? null : DateTime.parse(joined),
      ageBand: pick('ageBand', labAgeBands),
      sex: pick('sex', labSexes),
      alone: json['alone'] as bool?,
      conditions: {
        for (final item in json['conditions'] as List? ?? const [])
          if (labConditions.containsKey(item)) item as String,
      },
      phoneSkill: pick('phoneSkill', labPhoneSkills),
      pre: pre == null ? null : LabSurvey.fromJson(pre),
      post: post == null ? null : LabSurvey.fromJson(post),
      sentAt: sent == null ? null : DateTime.parse(sent),
      opens: {
        for (final entry
            in (json['opens'] as Map<String, dynamic>? ?? const {}).entries)
          entry.key: entry.value as int,
      },
    );
  }

  Map<String, Object> toJson() => {
    'joined': ?joined?.toIso8601String(),
    'ageBand': ageBand,
    'sex': sex,
    'alone': ?alone,
    'conditions': conditions.toList(),
    'phoneSkill': phoneSkill,
    'pre': ?pre?.toJson(),
    'post': ?post?.toJson(),
    'sentAt': ?sentAt?.toIso8601String(),
    'opens': opens,
  };
}

String _two(int value) => value.toString().padLeft(2, '0');

/// Local time as the server keeps it (all participants are in Korea).
String _local(DateTime time) =>
    '${dayKey(time)}T${_two(time.hour)}:${_two(time.minute)}:00';

String _clock(int minute) => '${_two(minute ~/ 60)}:${_two(minute % 60)}';

/// What one participant sends: who they are (no name, phone number,
/// address, photo, recording, AI talk or place), the medicines they take,
/// every dose of the last [days] days since they joined, and each day's
/// app use and health numbers.
Map<String, Object?> labPayload({
  required String participant,
  required String secret,
  required LabProfile lab,
  required String district,
  required DoseBook book,
  required HealthLog health,
  required BoogiState boogi,
  required DateTime now,
  required String os,
  bool outing = false,
  int days = 14,
}) {
  final first = calendarDay(lab.joined ?? now);
  final doses = <Map<String, Object?>>[];
  final daily = <Map<String, Object?>>[];
  for (var offset = -(days - 1); offset <= 0; offset++) {
    final day = calendarDay(now, offset);
    if (day.isBefore(first)) continue;
    for (final dose in book.onDay(day)) {
      final status = dose.status(now);
      if (status == DoseStatus.scheduled) continue;
      doses.add({
        'scheduleId': dose.scheduleId,
        'day': dayKey(day),
        'due': _local(dose.due),
        'medicineId': dose.medicineId,
        'medicine': dose.name,
        'status': status.name,
        if (dose.takenAt case final DateTime taken) 'takenAt': _local(taken),
        if (status == DoseStatus.taken) 'via': dose.via ?? 'app',
        if (dose.proof) 'proof': true,
        'group': book.groupOf(dose).name,
      });
    }
    final record = health.on(day);
    daily.add({
      'day': dayKey(day),
      'opens': lab.opens[dayKey(day)] ?? 0,
      'water': record.water,
      'walk': record.walk,
      'sleep': record.sleep,
      'systolic': record.systolic,
      'diastolic': record.diastolic,
      'glucose': record.glucose,
      'weight': record.weight,
      'points': boogi.earned[dayKey(day)] ?? 0,
      // Unknown (null) on days the outing quest was off.
      'outing': record.outing ? true : (outing ? false : null),
    });
  }
  return {
    'p_participant': participant,
    'p_secret': secret,
    'p_profile': {
      'joinedOn': dayKey(first),
      'ageBand': lab.ageBand,
      'sex': lab.sex,
      'district': district,
      'alone': lab.alone,
      'conditions': lab.conditions.toList()..sort(),
      'phoneSkill': lab.phoneSkill,
      'medicines': [
        for (final medicine in book.medicines.where((entry) => entry.active))
          {
            'id': medicine.id,
            'name': medicine.name,
            'group': medicine.kind.name,
            'times': [
              for (final schedule in medicine.schedules)
                _clock(schedule.minute),
            ],
          },
      ],
      'pre': lab.pre?.toJson(),
      'post': lab.post?.toJson(),
      'level': boogi.level,
      'appVersion': appVersion,
      'os': os,
    },
    'p_doses': doses,
    'p_days': daily,
  };
}

class LabException implements Exception {
  const LabException(this.message);

  /// Korean text that can be shown as is.
  final String message;

  @override
  String toString() => message;
}

/// The 리빙랩 research server (the same Supabase project as the ranking).
/// The tables are closed; the app only calls boogi_lab_sync and
/// boogi_lab_leave, and the phone's random secret guards its records.
class LabServer {
  LabServer({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<void> _call(String function, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(RankingServer.host, '/rest/v1/rpc/$function'),
            headers: {
              'content-type': 'application/json',
              'apikey': RankingServer.publishableKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 30));
    } on Object {
      throw const LabException('인터넷 연결을 확인해 주세요.');
    }
    if (response.statusCode >= 300) {
      throw const LabException('연구 기록을 잠시 보내지 못했어요.');
    }
  }

  /// Saves the records in [payload] (see [labPayload]). Sending the same
  /// days again only updates them.
  Future<void> sync(Map<String, Object?> payload) =>
      _call('boogi_lab_sync', payload);

  /// Deletes everything this participant sent.
  Future<void> leave({required String participant, required String secret}) =>
      _call('boogi_lab_leave', {
        'p_participant': participant,
        'p_secret': secret,
      });
}
