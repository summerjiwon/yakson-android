import 'dart:convert';
import 'dart:math';

import 'boogi.dart';
import 'dose.dart';
import 'health.dart';
import 'interactions.dart';

/// Settings that are not part of 부기 or the medicine book.
class AppSettings {
  const AppSettings({this.aiKey = '', this.participant = ''});

  /// The family's own Anthropic API key, kept only on this phone.
  final String aiKey;

  /// Random living-lab code that stands in for the person's name in reports.
  final String participant;

  bool get hasAi => aiKey.trim().isNotEmpty;

  AppSettings copyWith({String? aiKey, String? participant}) => AppSettings(
    aiKey: aiKey ?? this.aiKey,
    participant: participant ?? this.participant,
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

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    aiKey: json['aiKey'] as String,
    participant: json['participant'] as String,
  );

  Map<String, String> toJson() => {'aiKey': aiKey, 'participant': participant};
}

/// What one participant shares with the living-lab operator.
///
/// It holds no name, phone number or AI key: only the participant code,
/// adherence, health numbers, cautions and 동백전 requests.
Map<String, Object?> buildReport({
  required String participant,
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
      'coins': boogi.coins,
      'outfits': boogi.owned.length,
    },
    'exchanges': boogi.exchanges.map((item) => item.toJson()).toList(),
    'daily': daily,
  };
}

String reportText(Map<String, Object?> report) =>
    const JsonEncoder.withIndent('  ').convert(report);
