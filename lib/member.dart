import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'boogi.dart';
import 'dose.dart';
import 'phone_setup.dart';
import 'preferences.dart';
import 'ranking.dart';

/// What a senior who agreed shares with the operator's admin site: her
/// name, the one family member matched to her, and her coins. Her doses and
/// photos go separately, only with [AppSettings.shareCare] (see
/// [carePayload]). No health records, voice or place.
Map<String, Object?> memberPayload({
  required String participant,
  required String secret,
  required String name,
  required Guardian? family,
  required BoogiState boogi,
  required DoseBook book,
  required DateTime now,
  required String version,
  required String os,
}) {
  var taken = 0;
  var settled = 0;
  for (var offset = -6; offset <= 0; offset++) {
    final tally = book.tally(calendarDay(now, offset), now);
    taken += tally.taken;
    settled += tally.settled;
  }
  String cut(String text, int length) =>
      text.length <= length ? text : text.substring(0, length);
  return {
    'p_participant': participant,
    'p_secret': secret,
    'p_member': {
      'name': cut(name.trim(), 20),
      'familyRelation': family == null ? null : cut(family.label, 10),
      'familyName': family == null || family.name.isEmpty
          ? null
          : cut(family.name, 20),
      'familyPhone': family?.number,
      'coins': min(boogi.coins, 1000000),
      'weekPoints': min(boogi.weekPoints(now), 100000),
      'totalPoints': min(boogi.points, 1000000),
      'level': min(boogi.level, 1000),
      'title': boogi.title,
      'rate7': settled == 0 ? null : (taken * 100 / settled).round(),
      'appVersion': version,
      'os': os,
    },
  };
}

/// What the care agreement sends, as asked on the phone (the sentence
/// follows "...할 수 있게,").
const careConsent =
    '최근 2주 동안 약 드신 기록(약 이름·드신 시각), 부기 전화·알림에 '
    '답하셨는지, "사진 찍고 먹었어요" 사진과 약을 등록할 때 찍은 약봉투 '
    '사진을 보내도 될까요? 먹었어요 사진은 4주, 약봉투 사진은 최근 10장만 '
    '두고 지워요.';

String _two(int value) => value.toString().padLeft(2, '0');

/// Korean local time as the operator's server keeps it, to the second.
String localStamp(DateTime time) =>
    '${dayKey(time)}T${_two(time.hour)}:${_two(time.minute)}:'
    '${_two(time.second)}';

/// One thing that happened with 부기's call or a reminder, so the operator
/// can see whether the alarms reach her and how she answers them.
class AlarmEvent {
  const AlarmEvent(
    this.kind,
    this.due,
    this.at, {
    this.phone = false,
    this.call = true,
  });

  /// 'ring': 부기's call (or the reminder) showed on the screen;
  /// 'answer': she answered it; 'later': she put it off ten minutes;
  /// 'quiet': she turned calls into quiet notifications;
  /// 'open': she tapped a quiet notification.
  static const kinds = {'ring', 'answer', 'later', 'quiet', 'open'};

  final String kind;

  /// The dose time it was about.
  final DateTime due;
  final DateTime at;

  /// It came through the phone's own notification (the app was closed or
  /// in the background), not the open app.
  final bool phone;

  /// 부기's call (true) or a quiet reminder.
  final bool call;

  factory AlarmEvent.fromJson(Map<String, dynamic> json) {
    final kind = json['kind'] as String;
    if (!kinds.contains(kind)) throw const FormatException('alarm');
    return AlarmEvent(
      kind,
      DateTime.parse(json['due'] as String),
      DateTime.parse(json['at'] as String),
      phone: json['phone'] == true,
      call: json['call'] != false,
    );
  }

  Map<String, Object> toJson() => {
    'kind': kind,
    'due': localStamp(due),
    'at': localStamp(at),
    if (phone) 'phone': true,
    if (!call) 'call': false,
  };
}

/// The last two weeks of [AlarmEvent]s, kept on the phone.
class AlarmLog {
  const AlarmLog([this.events = const []]);

  final List<AlarmEvent> events;

  static const keepDays = 14;
  static const most = 300;

  AlarmLog add(AlarmEvent event) {
    final oldest = calendarDay(event.at, -(keepDays - 1));
    final kept = [
      for (final entry in events)
        if (!entry.at.isBefore(oldest)) entry,
      event,
    ];
    return AlarmLog(
      kept.length > most ? kept.sublist(kept.length - most) : kept,
    );
  }

  /// Reads what it can: a damaged entry is dropped, not the whole log.
  factory AlarmLog.fromJson(Object? json) => AlarmLog([
    if (json is List)
      for (final item in json)
        if (item is Map<String, dynamic>)
          if (_tryEvent(item) case final AlarmEvent event) event,
  ]);

  List<Map<String, Object>> toJson() => [
    for (final event in events) event.toJson(),
  ];
}

AlarmEvent? _tryEvent(Map<String, dynamic> json) {
  try {
    return AlarmEvent.fromJson(json);
  } on Object {
    return null;
  }
}

/// Keeps the [AlarmLog] and which proof photos reached the operator.
class CareStore {
  CareStore([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const alarmsKey = 'yakson.alarms';
  static const sentKey = 'yakson.proofSent';

  Future<AlarmLog> alarms() async {
    try {
      final text = await _prefs.getString(alarmsKey);
      return text == null
          ? const AlarmLog()
          : AlarmLog.fromJson(jsonDecode(text));
    } on Object {
      return const AlarmLog();
    }
  }

  Future<void> writeAlarms(AlarmLog log) =>
      _prefs.setString(alarmsKey, jsonEncode(log.toJson()));

  /// Dose times ([localStamp]) whose photo was sent.
  Future<Set<String>> sent() async =>
      (await _prefs.getStringList(sentKey) ?? const []).toSet();

  /// Keeps the last [AlarmLog.keepDays] days of [sent] times.
  Future<void> writeSent(Set<String> sent, DateTime now) {
    final oldest = localStamp(calendarDay(now, -AlarmLog.keepDays));
    return _prefs.setStringList(
      sentKey,
      [
        for (final key in sent)
          if (key.compareTo(oldest) >= 0) key,
      ]..sort(),
    );
  }

  Future<void> clearSent() => _prefs.remove(sentKey);

  static const envelopesKey = 'yakson.envelopes';

  /// 약봉투 photos from registering medicines, waiting to reach the
  /// operator (oldest first).
  Future<List<Envelope>> envelopes() async {
    try {
      final text = await _prefs.getString(envelopesKey);
      if (text == null) return const [];
      final list = jsonDecode(text);
      if (list is! List) return const [];
      return [
        for (final item in list)
          if (Envelope.fromJson(item) case final Envelope envelope) envelope,
      ];
    } on Object {
      return const [];
    }
  }

  // Adding and removing read, change and write the list: one at a time.
  Future<void> _envelopesBusy = Future.value();

  Future<void> _change(List<Envelope> Function(List<Envelope>) change) {
    final done = _envelopesBusy.then(
      (_) async => writeEnvelopes(change(await envelopes())),
    );
    _envelopesBusy = done.catchError((Object _) {});
    return done;
  }

  /// Adds a photo to wait for the server (the oldest goes past
  /// [Envelope.waitMost]).
  Future<void> addEnvelope(Envelope envelope) =>
      _change((waiting) => [...waiting, envelope]);

  /// Takes away the photo taken at [at], once the server has it.
  Future<void> removeEnvelope(DateTime at) => _change(
    (waiting) => [
      for (final envelope in waiting)
        if (envelope.at != at) envelope,
    ],
  );

  /// Keeps the newest [Envelope.waitMost] waiting photos.
  Future<void> writeEnvelopes(List<Envelope> envelopes) {
    if (envelopes.isEmpty) return _prefs.remove(envelopesKey);
    final kept = envelopes.length > Envelope.waitMost
        ? envelopes.sublist(envelopes.length - Envelope.waitMost)
        : envelopes;
    return _prefs.setString(
      envelopesKey,
      jsonEncode([for (final envelope in kept) envelope.toJson()]),
    );
  }

  Future<void> clearEnvelopes() => _change((_) => const []);
}

/// A 약봉투 (prescription bag) photo taken to register medicines, and the
/// names registered from it, for the operator to see what she takes.
class Envelope {
  const Envelope(this.at, this.names, this.jpeg);

  /// At most this many wait on the phone for the server.
  static const waitMost = 3;

  final DateTime at;
  final List<String> names;
  final Uint8List jpeg;

  Map<String, Object?> toJson() => {
    'at': localStamp(at),
    'names': names,
    'jpeg': base64Encode(jpeg),
  };

  /// Null for anything that is not a saved envelope.
  static Envelope? fromJson(Object? json) {
    if (json is! Map) return null;
    final at = DateTime.tryParse('${json['at']}');
    final names = json['names'];
    final jpeg = json['jpeg'];
    if (at == null || names is! List || jpeg is! String) return null;
    try {
      return Envelope(at, [
        for (final name in names) '$name',
      ], base64Decode(jpeg));
    } on FormatException {
      return null;
    }
  }
}

/// What a senior who also agreed to share her medicine care sends, for the
/// operator to look after her: every dose of the last [days] days (name,
/// time, whether and how she took it, whether a photo was taken), what
/// happened with 부기's calls and reminders, and whether the phone lets
/// them ring. The photos themselves go one by one ([MemberServer.putPhoto],
/// [MemberServer.putEnvelope]).
Map<String, Object?> carePayload({
  required String participant,
  required String secret,
  required DoseBook book,
  required AlarmLog alarms,
  required SetupState? setup,
  required bool call,
  required DateTime now,
  required String version,
  int days = 14,
}) {
  final first = calendarDay(now, -(days - 1));
  final doses = <Map<String, Object?>>[];
  for (var offset = -(days - 1); offset <= 0; offset++) {
    for (final dose in book.onDay(calendarDay(now, offset))) {
      final status = dose.status(now);
      doses.add({
        'due': localStamp(dose.due),
        'medicine': dose.name,
        'status': status.name,
        if (dose.takenAt case final DateTime taken)
          'takenAt': localStamp(taken),
        if (dose.unsureAt case final DateTime unsure)
          'unsureAt': localStamp(unsure),
        if (status == DoseStatus.taken) 'via': dose.via ?? 'app',
        if (dose.proof) 'proof': true,
      });
    }
  }
  final today = book.onDay(now).map((dose) => dose.status(now)).toList();
  int count(DoseStatus status) => today.where((s) => s == status).length;
  return {
    'p_participant': participant,
    'p_secret': secret,
    'p_care': {
      'day': dayKey(now),
      'appVersion': version,
      'call': call,
      'setup': setup == null
          ? null
          : {
              'notifications': setup.notifications,
              'exactAlarms': setup.exactAlarms,
              'fullScreen': setup.fullScreen,
              'battery': setup.battery,
            },
      'today': {
        'total': today.length,
        'taken': count(DoseStatus.taken),
        'missed': count(DoseStatus.missed),
        'unsure': count(DoseStatus.unsure),
      },
      'doses': doses,
      'alarms': [
        for (final event in alarms.events)
          if (!event.at.isBefore(first)) event.toJson(),
      ],
    },
  };
}

class MemberException implements Exception {
  const MemberException(this.message, {this.invalid = false});

  /// Korean text that can be shown as is.
  final String message;

  /// The server read the request and refused what was in it, so sending
  /// the same again will not help.
  final bool invalid;

  @override
  String toString() => message;
}

/// The operator's list of seniors (the same Supabase project as the
/// ranking). The table is closed; the app only calls boogi_member_sync and
/// boogi_member_leave, and the phone's random secret guards its row.
class MemberServer {
  MemberServer({http.Client? client}) : _client = client ?? http.Client();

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
      throw const MemberException('인터넷 연결을 확인해 주세요.');
    }
    if (response.statusCode >= 300) {
      throw MemberException(
        '운영 기관 서버에 잠시 보내지 못했어요.',
        invalid:
            response.statusCode == 400 &&
            response.body.contains('invalid data'),
      );
    }
  }

  /// Saves (or updates) this senior's row; see [memberPayload].
  Future<void> sync(Map<String, Object?> payload) =>
      _call('boogi_member_sync', payload);

  /// Deletes this senior's row, and with it her care records and photos.
  Future<void> leave({required String participant, required String secret}) =>
      _call('boogi_member_leave', {
        'p_participant': participant,
        'p_secret': secret,
      });

  /// Saves her care records; see [carePayload]. Needs her row first.
  Future<void> syncCare(Map<String, Object?> payload) =>
      _call('boogi_member_care_sync', payload);

  /// Saves one "사진 찍고 먹었어요" photo (JPEG) for the dose time [due].
  Future<void> putPhoto({
    required String participant,
    required String secret,
    required DateTime due,
    required DateTime? takenAt,
    required Uint8List photo,
  }) => _call('boogi_member_photo_put', {
    'p_participant': participant,
    'p_secret': secret,
    'p_due': localStamp(due),
    'p_taken': takenAt == null ? '' : localStamp(takenAt),
    'p_photo': base64Encode(photo),
  });

  /// Saves one 약봉투 photo; see [Envelope].
  Future<void> putEnvelope({
    required String participant,
    required String secret,
    required Envelope envelope,
  }) => _call('boogi_member_envelope_put', {
    'p_participant': participant,
    'p_secret': secret,
    'p_taken': localStamp(envelope.at),
    'p_names': envelope.names,
    'p_photo': base64Encode(envelope.jpeg),
  });

  /// Deletes her care records and photos; her row stays.
  Future<void> leaveCare({
    required String participant,
    required String secret,
  }) => _call('boogi_member_care_leave', {
    'p_participant': participant,
    'p_secret': secret,
  });
}
