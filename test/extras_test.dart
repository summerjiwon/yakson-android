import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/ai.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/health.dart';
import 'package:yakson_care/interactions.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/voice.dart';

MedicineDraft draft(String name, List<int> minutes, {DateTime? refill}) => (
  name: name,
  note: '',
  times: [for (final minute in minutes) (id: null, minute: minute)],
  refill: refill,
);

void main() {
  final now = DateTime(2026, 12, 2, 8, 30);

  group('reminders', () {
    test('dose times repeat daily and share one call per time', () {
      final book = const DoseBook()
          .saveMedicine(draft('혈압약', [510, 1110]), now)
          .saveMedicine(draft('당뇨약', [510]), now);
      final plan = planReminders(book, now);
      final daily = plan.where((item) => item.daily).toList();
      expect(daily, hasLength(2));
      expect(daily.first.at, DateTime(2026, 12, 3, 8, 30));
      expect(daily.first.body, startsWith('혈압약, 당뇨약 드실 시간'));
      expect(daily.first.call, isTrue);
      expect(daily.last.at, DateTime(2026, 12, 2, 18, 30));
      expect({for (final item in plan) item.id}, hasLength(plan.length));
    });

    test('follow-ups only for open doses within a day', () {
      final book = const DoseBook().saveMedicine(draft('혈압약', [510]), now);
      final follow = planReminders(
        book,
        now,
      ).where((item) => !item.daily && item.title.contains('다시')).toList();
      expect(follow.map((item) => item.at), [
        DateTime(2026, 12, 2, 9, 0),
        DateTime(2026, 12, 3, 9, 0),
      ]);
      final key = book.onDay(now).single.key;
      final taken = book.record(key, now);
      expect(
        planReminders(
          taken,
          now,
        ).where((item) => item.at == DateTime(2026, 12, 2, 9)),
        isEmpty,
      );
      expect(planReminders(book, now, call: false).first.call, isFalse);
    });

    test('a supply running out gets a morning warning', () {
      final book = const DoseBook().saveMedicine(
        draft('당뇨약', [510], refill: DateTime(2026, 12, 4)),
        now,
      );
      final refill = planReminders(
        book,
        now,
      ).singleWhere((item) => item.title == '약이 곧 떨어져요');
      expect(refill.at, DateTime(2026, 12, 2, 9));
      expect(refill.body, contains('2일 뒤'));
      final far = const DoseBook().saveMedicine(
        draft('당뇨약', [510], refill: DateTime(2026, 12, 20)),
        now,
      );
      expect(
        planReminders(far, now).where((item) => item.title == '약이 곧 떨어져요'),
        isEmpty,
      );
    });
  });

  test('voice requests are understood in everyday Korean', () {
    expect(parseVoice('부기야 약 먹었어'), VoiceCommand.taken);
    expect(parseVoice('아직 안 먹었어'), VoiceCommand.notYet);
    expect(parseVoice('먹었는지 기억이 안 나'), VoiceCommand.unsure);
    expect(parseVoice('다음 약 뭐야?'), VoiceCommand.nextDose);
    expect(parseVoice('딸한테 전화해 줘'), VoiceCommand.callGuardian);
    expect(parseVoice('가슴이 아파'), VoiceCommand.emergency);
    expect(parseVoice('머리가 어지러워'), VoiceCommand.unwell);
    expect(parseVoice('물 한잔 마셨어'), VoiceCommand.water);
    expect(parseVoice('오늘 날씨 좋다'), VoiceCommand.chat);
  });

  group('interactions', () {
    List<Caution> check(List<String> names) {
      var book = const DoseBook();
      for (final name in names) {
        book = book.saveMedicine(draft(name, [510]), now);
      }
      return checkInteractions(book.medicines);
    }

    test('well-known risky pairs are flagged', () {
      final bleeding = check(['와파린정', '아스피린프로텍트정']);
      expect(bleeding.single.serious, isTrue);
      expect(bleeding.single.names, ['와파린정', '아스피린프로텍트정']);
      expect(check(['니트로글리세린', '비아그라']).single.serious, isTrue);
      expect(check(['타이레놀', '판콜에이']).single.title, '해열진통제 성분이 겹쳐요');
      expect(check(['혈압약', '부루펜']).single.title, contains('혈압약'));
      expect(check(['혈압약 ', '혈압약']).last.title, '같은 약이 두 번 등록됐어요');
    });

    test('unrelated or stopped medicines raise nothing', () {
      expect(check(['당뇨약', '관절약']), isEmpty);
      var book = const DoseBook()
          .saveMedicine(draft('와파린', [510]), now)
          .saveMedicine(draft('아스피린', [510]), now);
      book = book.stop(book.medicines.last, now);
      expect(checkInteractions(book.medicines), isEmpty);
    });
  });

  test('prescription answers are cleaned before anyone sees them', () {
    final read = parsePrescription(
      jsonEncode({
        'medicines': [
          {
            'name': ' 아모디핀정 ',
            'note': '식후',
            'times': ['08:00', '8:00', '25:00', 'x'],
            'days': 30,
          },
          {'name': '', 'note': '', 'times': [], 'days': null},
          {'name': '메트포르민', 'note': '', 'times': [], 'days': 999},
        ],
      }),
    );
    expect(read.map((item) => item.name), ['아모디핀정', '메트포르민']);
    expect(read.first.minutes, [480]);
    expect(read.first.days, 30);
    expect(read.last.minutes, [480]);
    expect(read.last.days, isNull);
    expect(() => parsePrescription('not json'), throwsA(isA<AiException>()));
    expect(imageType(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0])), 'image/jpeg');
    expect(
      imageType(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
      'image/png',
    );
    expect(imageType(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('동백전 requests take whole units and survive a round trip', () {
    final state = const BoogiState(coins: 250).requestExchange(now);
    expect(state.coins, 50);
    expect(state.exchanges.single.coins, 200);
    expect(state.requestExchange(now), same(state));
    final copy = BoogiState.fromJson(state.toJson());
    expect(copy.exchanges.single.at, now);
    expect(copy.call, isTrue);
    final legacy = Map<String, dynamic>.of(state.toJson())
      ..remove('exchanges')
      ..remove('call');
    expect(BoogiState.fromJson(legacy).exchanges, isEmpty);
  });

  test('the report carries a code, adherence and requests only', () {
    final book = const DoseBook().saveMedicine(draft('혈압약', [510]), now);
    final key = book.onDay(now).single.key;
    final report = buildReport(
      participant: 'BG-TEST01',
      now: now,
      book: book.record(key, now),
      health: const HealthLog().put(now, const HealthDay(water: 3)),
      boogi: const BoogiState(coins: 120).requestExchange(now),
      days: 7,
    );
    expect(report['participant'], 'BG-TEST01');
    expect(report['adherence'], 100);
    expect(report['daily'], hasLength(7));
    expect((report['daily']! as List).last['water'], 3);
    expect(report['exchanges'], hasLength(1));
    expect(reportText(report), contains('"format": "boogi-report-v1"'));
  });
}
