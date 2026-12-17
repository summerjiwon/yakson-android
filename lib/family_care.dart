import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'dose.dart';

/// Pictures of each medicine, so she can match the pill in her hand to the
/// one 부기 is asking about. They stay on the phone only.
class MedicinePhotos {
  MedicinePhotos([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const prefix = 'yakson.photo.';

  /// Large photos are refused rather than slowing every start.
  static const maxBytes = 1500000;

  static String keyFor(int medicineId) => '$prefix$medicineId';

  Future<Map<int, Uint8List>> read() async {
    final keys = (await _prefs.getKeys()).where(
      (key) => key.startsWith(prefix),
    );
    if (keys.isEmpty) return {};
    final values = await _prefs.getAll(allowList: keys.toSet());
    final photos = <int, Uint8List>{};
    for (final MapEntry(:key, :value) in values.entries) {
      final id = int.tryParse(key.substring(prefix.length));
      if (id == null || value is! String) continue;
      try {
        photos[id] = base64Decode(value);
      } on FormatException {
        continue;
      }
    }
    return photos;
  }

  Future<void> write(int medicineId, Uint8List? photo) async {
    if (photo == null) return _prefs.remove(keyFor(medicineId));
    if (photo.length > maxBytes) throw const FormatException('Photo too big');
    await _prefs.setString(keyFor(medicineId), base64Encode(photo));
  }
}

/// Photos taken to show a medicine was taken, kept on the phone for a week
/// so the family screen can show them. They reach the operator's admin
/// site only when she agreed to share her medicine care (see carePayload).
class ProofPhotos {
  ProofPhotos([SharedPreferencesAsync? prefs])
    : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  static const prefix = 'yakson.proof.';
  static const keepDays = 7;

  /// Today's photos by the minute of the day they were for.
  Future<Map<int, Uint8List>> on(DateTime day) async {
    final today = '$prefix${_day(day)}.';
    final keys = (await _prefs.getKeys()).where((key) => key.startsWith(today));
    if (keys.isEmpty) return {};
    final values = await _prefs.getAll(allowList: keys.toSet());
    final photos = <int, Uint8List>{};
    for (final MapEntry(:key, :value) in values.entries) {
      final minute = int.tryParse(key.substring(today.length));
      if (minute == null || value is! String) continue;
      try {
        photos[minute] = base64Decode(value);
      } on FormatException {
        continue;
      }
    }
    return photos;
  }

  /// Every photo kept, by the dose time it was for.
  Future<Map<DateTime, Uint8List>> all() async {
    final keys = (await _prefs.getKeys()).where(
      (key) => key.startsWith(prefix),
    );
    if (keys.isEmpty) return {};
    final values = await _prefs.getAll(allowList: keys.toSet());
    final photos = <DateTime, Uint8List>{};
    for (final MapEntry(:key, :value) in values.entries) {
      final parts = key.substring(prefix.length).split('.');
      final day = parts.length == 2 ? DateTime.tryParse(parts[0]) : null;
      final minute = parts.length == 2 ? int.tryParse(parts[1]) : null;
      if (day == null || minute == null || value is! String) continue;
      try {
        photos[DateTime(
          day.year,
          day.month,
          day.day,
          minute ~/ 60,
          minute % 60,
        )] = base64Decode(
          value,
        );
      } on FormatException {
        continue;
      }
    }
    return photos;
  }

  /// Saves the photo for the doses due at [due] and drops old ones.
  Future<void> write(DateTime due, Uint8List photo) async {
    if (photo.length > MedicinePhotos.maxBytes) {
      throw const FormatException('Photo too big');
    }
    await _prefs.setString(
      '$prefix${_day(due)}.${due.hour * 60 + due.minute}',
      base64Encode(photo),
    );
    final oldest = _day(due.subtract(const Duration(days: keepDays)));
    for (final key in await _prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final day = key.substring(prefix.length).split('.').first;
      if (day.compareTo(oldest) < 0) await _prefs.remove(key);
    }
  }

  static String _day(DateTime time) =>
      '${time.year}-${time.month.toString().padLeft(2, '0')}-'
      '${time.day.toString().padLeft(2, '0')}';
}

/// One message a family member recorded for 부기's medicine call.
class VoiceNote {
  const VoiceNote(this.id, this.label, this.path, this.at);

  final String id;

  /// Who is speaking, as she knows them: "딸", "손녀 지민".
  final String label;
  final String path;
  final DateTime at;

  factory VoiceNote.fromJson(Map<String, dynamic> json) {
    final label = (json['label'] as String).trim();
    final path = json['path'] as String;
    if (label.isEmpty || path.isEmpty) {
      throw const FormatException('Invalid voice note');
    }
    return VoiceNote(
      json['id'] as String,
      label,
      path,
      DateTime.parse(json['at'] as String),
    );
  }

  Map<String, String> toJson() => {
    'id': id,
    'label': label,
    'path': path,
    'at': at.toIso8601String(),
  };
}

/// The family's recorded messages, played in turn after 부기's call.
class VoiceNoteBook {
  const VoiceNoteBook({this.notes = const [], this.turn = 0});

  static const key = 'yakson.voicenotes.v1';
  static const limit = 5;

  final List<VoiceNote> notes;

  /// How many calls have played a message, so each call picks the next one.
  final int turn;

  bool get full => notes.length >= limit;

  /// The message for this call, or null when there is none.
  VoiceNote? get current => notes.isEmpty ? null : notes[turn % notes.length];

  VoiceNoteBook played() => VoiceNoteBook(notes: notes, turn: turn + 1);

  VoiceNoteBook add(VoiceNote note) =>
      full ? this : VoiceNoteBook(notes: [...notes, note], turn: turn);

  VoiceNoteBook remove(String id) => VoiceNoteBook(
    notes: [
      for (final note in notes)
        if (note.id != id) note,
    ],
    turn: turn,
  );

  factory VoiceNoteBook.fromJson(Map<String, dynamic> json) => VoiceNoteBook(
    notes: [
      for (final value in json['notes'] as List<dynamic>)
        VoiceNote.fromJson(value as Map<String, dynamic>),
    ].take(limit).toList(),
    turn: json['turn'] as int? ?? 0,
  );

  Map<String, Object> toJson() => {
    'notes': [for (final note in notes) note.toJson()],
    'turn': turn,
  };

  static Future<VoiceNoteBook> read([SharedPreferencesAsync? prefs]) async {
    final raw = await (prefs ?? SharedPreferencesAsync()).getString(key);
    if (raw == null) return const VoiceNoteBook();
    try {
      return VoiceNoteBook.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      return const VoiceNoteBook();
    } on TypeError {
      return const VoiceNoteBook();
    }
  }

  Future<void> write([SharedPreferencesAsync? prefs]) =>
      (prefs ?? SharedPreferencesAsync()).setString(key, jsonEncode(toJson()));
}

/// Records and plays family messages. The app passes a device one; tests
/// pass a fake.
abstract class VoiceNoteDevice {
  /// Whether this phone can record at all.
  bool get available;

  /// Starts recording a new message. False when the microphone is not
  /// allowed.
  Future<bool> start();

  /// Stops recording and returns the saved file, or null when nothing was
  /// recorded.
  Future<String?> stop();

  /// Plays a saved message and returns when it has finished.
  Future<void> play(String path);

  Future<void> stopPlaying();

  /// Removes a message file from the phone.
  Future<void> delete(String path);
}

/// The family's alert channel and, once linked, the server row that watches
/// for missed doses.
class CareLink {
  const CareLink({
    required this.topic,
    required this.callName,
    this.id,
    this.secret,
  });

  static const key = 'yakson.care.v1';

  /// The ntfy topic the family subscribes to. It is long and random, so it
  /// works like a private address.
  final String topic;

  /// What the family calls her in alerts: "어머니", "할머니".
  final String callName;

  /// The server row that checks missed doses, when it could be made.
  final String? id;
  final String? secret;

  bool get watched => id != null && secret != null;

  String get url => 'https://ntfy.sh/$topic';

  CareLink copyWith({String? callName, String? id, String? secret}) => CareLink(
    topic: topic,
    callName: callName ?? this.callName,
    id: id ?? this.id,
    secret: secret ?? this.secret,
  );

  factory CareLink.fromJson(Map<String, dynamic> json) {
    final topic = json['topic'] as String;
    final callName = (json['callName'] as String).trim();
    if (!validCareTopic(topic) || callName.isEmpty) {
      throw const FormatException('Invalid care link');
    }
    return CareLink(
      topic: topic,
      callName: callName,
      id: json['id'] as String?,
      secret: json['secret'] as String?,
    );
  }

  Map<String, String> toJson() => {
    'topic': topic,
    'callName': callName,
    'id': ?id,
    'secret': ?secret,
  };

  static Future<CareLink?> read([SharedPreferencesAsync? prefs]) async {
    final raw = await (prefs ?? SharedPreferencesAsync()).getString(key);
    if (raw == null) return null;
    try {
      return CareLink.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  static Future<void> write(CareLink? link, [SharedPreferencesAsync? prefs]) {
    final store = prefs ?? SharedPreferencesAsync();
    return link == null
        ? store.remove(key)
        : store.setString(key, jsonEncode(link.toJson()));
  }
}

bool validCareTopic(String topic) =>
    RegExp(r'^boogi-[a-z0-9]{20,40}$').hasMatch(topic);

/// A fresh, hard-to-guess ntfy topic.
String newCareTopic([Random? random]) {
  final source = random ?? Random.secure();
  const letters = 'abcdefghijkmnpqrstuvwxyz23456789';
  return 'boogi-${List.generate(22, (_) => letters[source.nextInt(letters.length)]).join()}';
}

/// One dose time the server watches: when it is, how it reads, and whether
/// every medicine at that time is settled (taken, or "기억이 안 나요").
typedef CareSlot = ({String key, DateTime at, String label, bool done});

/// Dose times for today and the next two days, so the server can still
/// notice missed doses if the app is not opened again.
List<CareSlot> careSlots(DoseBook book, DateTime now) {
  final slots = <DateTime, bool>{};
  for (var offset = 0; offset <= 2; offset++) {
    for (final dose in book.onDay(calendarDay(now, offset))) {
      final status = dose.status(now);
      final done = status == DoseStatus.taken || status == DoseStatus.unsure;
      slots[dose.due] = (slots[dose.due] ?? true) && done;
    }
  }
  final times = slots.keys.toList()..sort();
  return [
    for (final at in times)
      (
        key: at.toIso8601String().substring(0, 16),
        at: at,
        label: clockText(at),
        done: slots[at]!,
      ),
  ];
}

class CareException implements Exception {
  const CareException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Kinds of alerts the app sends the family straight away.
enum CareAlert { help, pain, unsure, test }

/// Words for one alert. Medicine names are never sent: only times and what
/// she asked for.
({String title, String message, int priority, List<String> tags}) careMessage(
  CareAlert alert,
  String callName, {
  String detail = '',
}) => switch (alert) {
  CareAlert.help => (
    title: '$callName께서 도와주세요를 누르셨어요',
    message: '부기 앱에서 119 전화 화면을 여셨어요. 바로 전화해 보세요.',
    priority: 5,
    tags: ['rotating_light'],
  ),
  CareAlert.pain => (
    title: '$callName께서 아프다고 하셨어요',
    message: '부기에게 "$detail"라고 말씀하셨어요. 바로 전화해 보세요.',
    priority: 5,
    tags: ['rotating_light'],
  ),
  CareAlert.unsure => (
    title: '$callName께서 약을 드셨는지 기억이 안 나신대요',
    message: '$detail 약이에요. 한 번 더 드시지 않게, 남은 약 개수를 같이 확인해 주세요.',
    priority: 3,
    tags: ['pill'],
  ),
  CareAlert.test => (
    title: '부기 안심 알림이 연결됐어요',
    message:
        '$callName께서 약을 2시간 넘게 못 드시거나, 하루 종일 앱을 안 여시거나, '
        '도와주세요를 누르시면 여기로 알려 드려요.',
    priority: 3,
    tags: ['white_check_mark'],
  ),
};

/// Sends alerts to the family's phones through ntfy, and keeps the server
/// copy of today's dose times up to date so it can notice a missed dose
/// even while the app is closed.
class CareAlerts {
  CareAlerts(
    this._client, {
    this.ntfyHost = 'ntfy.sh',
    this.serverHost = 'dmvalavdmwcbiolffrof.supabase.co',
    this.publishableKey = 'sb_publishable_PNaF5Y3GUznceaxcNtAeIg_MYWK9vaq',
  });

  final http.Client _client;
  final String ntfyHost;
  final String serverHost;

  /// Public by design: the tables are closed and every function checks the
  /// phone's own secret.
  final String publishableKey;

  Future<void> send(
    CareLink link,
    CareAlert alert, {
    String detail = '',
  }) async {
    final words = careMessage(alert, link.callName, detail: detail);
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(ntfyHost, '/'),
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'topic': link.topic,
              'title': words.title,
              'message': words.message,
              'priority': words.priority,
              'tags': words.tags,
            }),
          )
          .timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const CareException('가족에게 알림을 보내지 못했어요. 인터넷을 확인해 주세요.');
    } on http.ClientException {
      throw const CareException('가족에게 알림을 보내지 못했어요. 인터넷을 확인해 주세요.');
    }
    if (response.statusCode != 200) {
      throw const CareException('가족 알림 서버가 바빠요. 잠시 뒤에 다시 해 주세요.');
    }
  }

  Future<Object?> _call(String function, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(serverHost, '/rest/v1/rpc/$function'),
            headers: {
              'content-type': 'application/json',
              'apikey': publishableKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const CareException('약 시간 확인 서버에 연결하지 못했어요.');
    } on http.ClientException {
      throw const CareException('약 시간 확인 서버에 연결하지 못했어요.');
    }
    if (response.statusCode >= 300) {
      throw const CareException('약 시간 확인 서버가 바빠요. 잠시 뒤에 다시 해 주세요.');
    }
    return response.body.isEmpty ? null : jsonDecode(response.body);
  }

  /// Makes the server row that watches for missed doses.
  Future<CareLink> watch(CareLink link) async {
    final row = await _call('boogi_care_link', {
      'p_topic': link.topic,
      'p_name': link.callName,
    });
    if (row case {'id': final String id, 'secret': final String secret}) {
      return link.copyWith(id: id, secret: secret);
    }
    throw const CareException('약 시간 확인 서버의 답을 읽지 못했어요.');
  }

  /// Sends today's dose times and says the app was opened.
  Future<void> sync(CareLink link, List<CareSlot> slots, DateTime now) async {
    if (!link.watched) return;
    await _call('boogi_care_sync', {
      'p_id': link.id,
      'p_secret': link.secret,
      'p_name': link.callName,
      'p_offset': now.timeZoneOffset.inMinutes,
      'p_slots': [
        for (final slot in slots)
          {
            'k': slot.key,
            'at': slot.at.toUtc().toIso8601String(),
            'label': slot.label,
            'done': slot.done,
          },
      ],
    });
  }

  /// Removes the server row, so nothing more is sent.
  Future<void> unwatch(CareLink link) async {
    if (!link.watched) return;
    await _call('boogi_care_unlink', {
      'p_id': link.id,
      'p_secret': link.secret,
    });
  }
}
