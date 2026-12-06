import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/senior.dart';
import 'package:yakson_care/voice.dart';
import 'package:yakson_care/weather.dart';

MedicineDraft draft(String name, List<int> minutes, {DateTime? refill}) => (
  name: name,
  note: '',
  times: [for (final minute in minutes) (id: null, minute: minute)],
  refill: refill,
);

void main() {
  final now = DateTime(2026, 12, 2, 8, 30);

  group('weather', () {
    Weather weather(
      WeatherKind kind, {
      double high = 12,
      double low = 6,
      int rain = 0,
    }) => Weather(
      kind: kind,
      temp: 9,
      high: high,
      low: low,
      rainChance: rain,
      at: now,
    );

    test('reads weather codes and gives one piece of advice', () {
      expect(WeatherKind.fromCode(0), WeatherKind.clear);
      expect(WeatherKind.fromCode(3), WeatherKind.cloudy);
      expect(WeatherKind.fromCode(45), WeatherKind.fog);
      expect(WeatherKind.fromCode(61), WeatherKind.rain);
      expect(WeatherKind.fromCode(81), WeatherKind.rain);
      expect(WeatherKind.fromCode(73), WeatherKind.snow);
      expect(WeatherKind.fromCode(86), WeatherKind.snow);
      expect(WeatherKind.fromCode(95), WeatherKind.storm);

      expect(weather(WeatherKind.clear).advice, isNull);
      expect(weather(WeatherKind.rain).advice, contains('우산'));
      expect(weather(WeatherKind.snow).advice, contains('미끄러우니'));
      expect(weather(WeatherKind.storm).advice, contains('집에 계세요'));
      expect(
        weather(WeatherKind.clear, high: 34, low: 26).advice,
        contains('최고 34도'),
      );
      expect(
        weather(WeatherKind.clear, high: 1, low: -7).advice,
        contains('아침 -7도'),
      );
      expect(
        weather(WeatherKind.cloudy, rain: 70).advice,
        contains('비 올 확률이 70%'),
      );
      expect(
        weather(WeatherKind.clear, high: 18, low: 6).advice,
        contains('겉옷'),
      );
      expect(weather(WeatherKind.rain).short, '비 9°');
      expect(
        weather(WeatherKind.clear).report,
        '오늘 맑음, 지금 9도예요. 낮 최고 12도, 아침 최저 6도예요.',
      );
    });

    test('asks Open-Meteo for the chosen district only', () async {
      late Uri asked;
      final client = MockClient((request) async {
        asked = request.url;
        return http.Response(
          jsonEncode({
            'current': {'temperature_2m': 7.6, 'weather_code': 63},
            'daily': {
              'temperature_2m_max': [9.1],
              'temperature_2m_min': [4.4],
              'precipitation_probability_max': [80],
            },
          }),
          200,
        );
      });
      final read = await fetchWeather(client, districtByName('해운대구'), now);
      expect(asked.host, 'api.open-meteo.com');
      expect(asked.queryParameters['latitude'], '35.1631');
      expect(asked.queryParameters['timezone'], 'Asia/Seoul');
      expect(asked.queryParameters.keys, isNot(contains('apikey')));
      expect(read.kind, WeatherKind.rain);
      expect(read.temp, 7.6);
      expect(read.rainChance, 80);
      expect(read.short, '비 8°');

      expect(districtByName('없는 구').name, '부산진구');
      expect(busanDistricts, hasLength(16));
      await expectLater(
        fetchWeather(
          MockClient((_) async => http.Response('', 500)),
          busanDistricts.first,
          now,
        ),
        throwsA(isA<http.ClientException>()),
      );
    });

    test('weather settings are kept and on by default', () {
      final fresh = AppSettings.fromJson({'aiKey': '', 'participant': ''});
      expect(fresh.weather, isTrue);
      expect(fresh.district, '');
      final saved = AppSettings.fromJson(
        const AppSettings(weather: false, district: '사하구').toJson(),
      );
      expect(saved.weather, isFalse);
      expect(saved.district, '사하구');
    });
  });

  group('hospital visits', () {
    test('are kept in order, edited, removed and stored', () {
      final soon = DateTime(2026, 12, 3, 10);
      final later = DateTime(2026, 12, 9, 14);
      var book = const DoseBook().saveMedicine(draft('혈압약', [510]), now);
      book = book
          .saveVisit((at: later, place: '부산대병원', memo: ''), now)
          .saveVisit((at: soon, place: '동네 내과', memo: '공복으로 가기'), now);
      expect(book.visits.map((visit) => visit.place), ['동네 내과', '부산대병원']);
      expect(book.visits.first.when(now), '내일 오전 10:00');
      expect(book.visits.last.when(now), '12월 9일 수요일 오후 2:00');

      final more = book.saveMedicine(draft('당뇨약', [480]), now);
      final ids = [
        ...more.medicines.map((medicine) => medicine.id),
        ...more.visits.map((visit) => visit.id),
      ];
      expect(ids.toSet(), hasLength(ids.length));
      final dose = book.onDay(now).single;
      expect(book.record(dose.key, now).visits, hasLength(2));
      expect(book.stop(book.medicines.single, now).visits, hasLength(2));

      final restored = DoseBook.fromJson(
        jsonDecode(jsonEncode(book.toJson())) as Map<String, dynamic>,
      );
      expect(restored.visits.first.at, soon);
      expect(restored.visits.first.memo, '공복으로 가기');

      final edited = restored.saveVisit(
        (at: DateTime(2026, 12, 3, 11), place: '동네 내과', memo: ''),
        now,
        previous: restored.visits.first,
      );
      expect(edited.visits, hasLength(2));
      expect(edited.visits.first.at.hour, 11);
      expect(
        edited.upcomingVisits(DateTime(2026, 12, 3, 13, 30)),
        hasLength(2),
      );
      expect(
        edited.upcomingVisits(DateTime(2026, 12, 3, 14, 30)),
        hasLength(1),
      );
      expect(
        edited.removeVisit(edited.visits.first).visits.single.place,
        '부산대병원',
      );

      expect(
        DoseBook.fromJson({
          'medicines': <Object>[],
          'history': <Object>[],
          'nextId': 1,
        }).visits,
        isEmpty,
      );
    });

    test('ring the evening before and two hours before', () {
      final book = const DoseBook()
          .saveVisit((
            at: DateTime(2026, 12, 4, 14),
            place: '동네 내과',
            memo: '혈압 수첩',
          ), now)
          .saveVisit((at: DateTime(2026, 12, 5, 8), place: '치과', memo: ''), now)
          .saveVisit((at: DateTime(2027, 3, 1, 9), place: '안과', memo: ''), now);
      final visits = planReminders(
        book,
        now,
      ).where((reminder) => reminder.title.contains('병원')).toList();
      expect(visits.map((reminder) => reminder.at), [
        DateTime(2026, 12, 3, 19),
        DateTime(2026, 12, 4, 12),
        DateTime(2026, 12, 4, 19),
        DateTime(2026, 12, 5, 7),
      ]);
      expect(visits.first.body, contains('내일 오후 2:00 동네 내과. 혈압 수첩'));
      expect(visits.map((reminder) => reminder.id).toSet(), hasLength(4));
      expect(
        visits.every((reminder) => !reminder.daily && !reminder.call),
        true,
      );

      final evening = DateTime(2026, 12, 4, 13);
      expect(planVisitReminders(book, evening).map((reminder) => reminder.at), [
        DateTime(2026, 12, 4, 19),
        DateTime(2026, 12, 5, 7),
      ]);
    });

    test('a medicine running out asks for a visit before that day', () {
      final book = const DoseBook().saveMedicine(
        draft('혈압약', [510], refill: DateTime(2026, 12, 6)),
        now,
      );
      expect(visitHint(book, now), contains('12월 6일에 떨어져요'));
      expect(
        visitHint(
          book.saveVisit((
            at: DateTime(2026, 12, 5, 10),
            place: '내과',
            memo: '',
          ), now),
          now,
        ),
        isNull,
      );
      expect(
        visitHint(
          book.saveVisit((
            at: DateTime(2026, 12, 8, 10),
            place: '내과',
            memo: '',
          ), now),
          now,
        ),
        isNotNull,
      );
    });

    test('Korean endings follow the last letter', () {
      expect(copula('혈압약'), '이에요');
      expect(copula('동네 내과'), '예요');
    });
  });
}
