import 'dart:convert';
import 'dart:math';

import 'ai.dart';
import 'boogi.dart';
import 'dose.dart';
import 'health.dart';
import 'interactions.dart';
import 'speech.dart';

/// Settings that are not part of 부기 or the medicine book.
/// A Gemini key put in when the app is built, never kept in the code:
/// flutter build apk --dart-define=GEMINI_KEY=...
const builtInAiKey = String.fromEnvironment('GEMINI_KEY');

class AppSettings {
  const AppSettings({
    this.aiKey = '',
    this.aiModel = '',
    this.participant = '',
    this.nickname = '',
    this.ranking = false,
    this.rankSecret = '',
    this.voiceStyle = 'cute',
    this.deviceVoice = '',
    this.voiceCloud = false,
    this.cloudKey = '',
    this.cloudVoice = '',
    this.weather = true,
    this.district = '',
    this.voiceAi = true,
    this.aiVoice = '',
    this.voicePack = 'female',
    this.aiAgreed = false,
    this.textSize = '',
    this.askedKinds = const [],
    this.prepared = false,
    this.nameAsked = false,
    this.shareMember = false,
    this.shareCare = false,
    this.careAsked = false,
  });

  /// The family's own Google AI Studio (Gemini) API key, kept only on this
  /// phone.
  final String aiKey;

  /// Gemini model to call; empty means [BoogiAi.defaultModel].
  final String aiModel;

  /// Random living-lab code that stands in for the person's name in reports.
  final String participant;

  /// Optional name shown on the living-lab ranking instead of the code.
  final String nickname;

  /// Takes part in the online living-lab ranking.
  final bool ranking;

  /// Random secret that proves this phone owns its ranking row. Never put
  /// in reports.
  final String rankSecret;

  /// How 부기 sounds: a style for the phone's voice, and optionally a
  /// Google Cloud voice with the family's own key, kept only on this phone.
  final String voiceStyle;
  final String deviceVoice;
  final bool voiceCloud;
  final String cloudKey;
  final String cloudVoice;

  /// Reads 부기's words with a Gemini voice when the 부기 AI key is set.
  final bool voiceAi;
  final String aiVoice;

  /// The recorded 부기 voice: 'female', 'male' or 'off'.
  final String voicePack;

  PackVoice? get packVoice => PackVoice.byName(voicePack);

  /// The family agreed that, without a key of their own, photos and talk
  /// go through the 부기 server to Google's Gemini.
  final bool aiAgreed;

  /// The size of the app's words the person picked (a [TextSize] name), or
  /// empty to follow the phone up to the largest size.
  final String textSize;

  /// Medicine names 부기 AI was already asked about, so a name it could not
  /// place is not asked again every time the app opens.
  final List<String> askedKinds;

  /// "부기 준비하기" (the phone's permissions) was offered once on this
  /// phone; later it is in the settings.
  final bool prepared;

  /// Whether the first-launch "성함" screen was shown (asked once).
  final bool nameAsked;

  /// Whether the person agreed to send their name, coins and the one
  /// matched family member to the operator's admin site.
  final bool shareMember;

  /// Whether she also agreed to send her doses, how she answered 부기's
  /// calls and her "사진 찍고 먹었어요" photos, so the operator can look
  /// after her (needs [shareMember]).
  final bool shareCare;

  /// Whether she was asked about [shareCare], so it is asked once only.
  final bool careAsked;

  /// 부기 tells today's weather in [district], read from Open-Meteo.
  final bool weather;

  /// The Busan district the person lives in, for the weather.
  final String district;

  /// The person's own key, or else the one built into this copy of the app.
  String get key => aiKey.trim().isNotEmpty ? aiKey.trim() : builtInAiKey;

  bool get hasAi => key.isNotEmpty;

  /// True when 부기 AI works with the key built into the app.
  bool get usesBuiltInKey => aiKey.trim().isEmpty && builtInAiKey.isNotEmpty;

  VoiceSettings get voice => VoiceSettings(
    style: VoiceStyle.byName(voiceStyle),
    deviceVoice: deviceVoice,
    cloud: voiceCloud,
    cloudKey: cloudKey,
    cloudVoice: cloudVoice,
    ai: voiceAi,
    aiKey: key,
    aiVoice: aiVoice,
    pack: packVoice,
  );

  String get model =>
      aiModel.trim().isEmpty ? BoogiAi.defaultModel : aiModel.trim();

  AppSettings copyWith({
    String? aiKey,
    String? aiModel,
    String? participant,
    String? nickname,
    bool? ranking,
    String? rankSecret,
    String? voiceStyle,
    String? deviceVoice,
    bool? voiceCloud,
    String? cloudKey,
    String? cloudVoice,
    bool? weather,
    String? district,
    bool? voiceAi,
    String? aiVoice,
    String? voicePack,
    bool? aiAgreed,
    String? textSize,
    List<String>? askedKinds,
    bool? prepared,
    bool? nameAsked,
    bool? shareMember,
    bool? shareCare,
    bool? careAsked,
  }) => AppSettings(
    aiKey: aiKey ?? this.aiKey,
    aiModel: aiModel ?? this.aiModel,
    participant: participant ?? this.participant,
    nickname: nickname ?? this.nickname,
    ranking: ranking ?? this.ranking,
    rankSecret: rankSecret ?? this.rankSecret,
    voiceStyle: voiceStyle ?? this.voiceStyle,
    deviceVoice: deviceVoice ?? this.deviceVoice,
    voiceCloud: voiceCloud ?? this.voiceCloud,
    cloudKey: cloudKey ?? this.cloudKey,
    cloudVoice: cloudVoice ?? this.cloudVoice,
    weather: weather ?? this.weather,
    district: district ?? this.district,
    voiceAi: voiceAi ?? this.voiceAi,
    aiVoice: aiVoice ?? this.aiVoice,
    voicePack: voicePack ?? this.voicePack,
    aiAgreed: aiAgreed ?? this.aiAgreed,
    textSize: textSize ?? this.textSize,
    askedKinds: askedKinds ?? this.askedKinds,
    prepared: prepared ?? this.prepared,
    nameAsked: nameAsked ?? this.nameAsked,
    shareMember: shareMember ?? this.shareMember,
    shareCare: shareCare ?? this.shareCare,
    careAsked: careAsked ?? this.careAsked,
  );

  /// Gives the phone a participant code the first time it is needed.
  AppSettings withParticipant(Random random) {
    if (participant.isNotEmpty) return this;
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final code = List.generate(
      6,
      (_) => letters[random.nextInt(letters.length)],
    ).join();
    return copyWith(participant: 'BG-$code');
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final key = json['aiKey'] as String;
    return AppSettings(
      // Keys from the earlier Claude version do not work with Gemini.
      aiKey: key.trim().startsWith('sk-ant-') ? '' : key,
      aiModel: json['aiModel'] as String? ?? '',
      participant: json['participant'] as String,
      nickname: json['nickname'] as String? ?? '',
      ranking: json['ranking'] as bool? ?? false,
      rankSecret: json['rankSecret'] as String? ?? '',
      voiceStyle: json['voiceStyle'] as String? ?? 'cute',
      deviceVoice: json['deviceVoice'] as String? ?? '',
      voiceCloud: json['voiceCloud'] as bool? ?? false,
      cloudKey: json['cloudKey'] as String? ?? '',
      cloudVoice: json['cloudVoice'] as String? ?? '',
      weather: json['weather'] as bool? ?? true,
      district: json['district'] as String? ?? '',
      voiceAi: json['voiceAi'] as bool? ?? true,
      aiVoice: json['aiVoice'] as String? ?? '',
      voicePack: switch (json['voicePack']) {
        final String name
            when name == 'off' || PackVoice.byName(name) != null =>
          name,
        false => 'off',
        _ => 'female',
      },
      aiAgreed: json['aiAgreed'] as bool? ?? false,
      textSize: json['textSize'] as String? ?? '',
      askedKinds: [
        for (final name in json['askedKinds'] as List? ?? const [])
          if (name is String) name,
      ],
      prepared: json['prepared'] as bool? ?? false,
      nameAsked: json['nameAsked'] as bool? ?? false,
      shareMember: json['shareMember'] as bool? ?? false,
      shareCare: json['shareCare'] as bool? ?? false,
      careAsked: json['careAsked'] as bool? ?? false,
    );
  }

  Map<String, Object> toJson() => {
    'aiKey': aiKey,
    'aiModel': aiModel,
    'participant': participant,
    'nickname': nickname,
    'ranking': ranking,
    'rankSecret': rankSecret,
    'voiceStyle': voiceStyle,
    'deviceVoice': deviceVoice,
    'voiceCloud': voiceCloud,
    'cloudKey': cloudKey,
    'cloudVoice': cloudVoice,
    'weather': weather,
    'district': district,
    'voiceAi': voiceAi,
    'aiVoice': aiVoice,
    'voicePack': voicePack,
    'aiAgreed': aiAgreed,
    'textSize': textSize,
    'askedKinds': askedKinds,
    'prepared': prepared,
    'nameAsked': nameAsked,
    'shareMember': shareMember,
    'shareCare': shareCare,
    'careAsked': careAsked,
  };
}

/// What one participant shares with the living-lab operator.
///
/// It holds no name, phone number or AI key: only the participant code,
/// adherence, health numbers, reward points and cautions, plus a nickname
/// only if the family chose one.
Map<String, Object?> buildReport({
  required String participant,
  String nickname = '',
  required DateTime now,
  required DoseBook book,
  required HealthLog health,
  required BoogiState boogi,
  int days = 28,
}) {
  final daily = <Map<String, Object?>>[];
  for (var offset = -(days - 1); offset <= 0; offset++) {
    final day = calendarDay(now, offset);
    final tally = book.tally(day, now);
    final record = health.on(day);
    final unsure = book
        .onDay(day)
        .where((dose) => dose.status(now) == DoseStatus.unsure)
        .length;
    daily.add({
      'day': dayKey(day),
      'taken': tally.taken,
      'settled': tally.settled,
      'total': tally.total,
      'unsure': unsure,
      'water': record.water,
      'walk': record.walk,
      'sleep': record.sleep,
      'systolic': record.systolic,
      'diastolic': record.diastolic,
      'glucose': record.glucose,
      'weight': record.weight,
      'symptoms': record.symptoms.map((item) => item.label).toList(),
      'points': boogi.earned[dayKey(day)] ?? 0,
    });
  }
  var taken = 0;
  var settled = 0;
  for (final row in daily) {
    taken += row['taken']! as int;
    settled += row['settled']! as int;
  }
  return {
    'format': 'boogi-report-v1',
    'participant': participant,
    if (nickname.trim().isNotEmpty) 'nickname': nickname.trim(),
    'createdAt': now.toIso8601String(),
    'adherence': settled == 0 ? null : (taken * 100 / settled).round(),
    'medicines': [
      for (final medicine in book.medicines.where((entry) => entry.active))
        {
          'name': medicine.name,
          'times': medicine.schedules
              .map((schedule) => timeText(schedule.minute))
              .toList(),
          'daysLeft': medicine.daysLeft(now),
        },
    ],
    'cautions': [
      for (final caution in checkInteractions(book.medicines))
        {
          'title': caution.title,
          'names': caution.names,
          'serious': caution.serious,
        },
    ],
    'boogi': {
      'level': boogi.level,
      'title': boogi.title,
      'coins': boogi.coins,
      'points': boogi.points,
      'weekPoints': boogi.weekPoints(now),
      'outfits': boogi.owned.length,
    },
    'daily': daily,
  };
}

String reportText(Map<String, Object?> report) =>
    const JsonEncoder.withIndent('  ').convert(report);
