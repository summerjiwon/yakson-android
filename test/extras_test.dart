import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yakson_care/ai.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/health.dart';
import 'package:yakson_care/interactions.dart';
import 'package:yakson_care/ranking.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/speech.dart';
import 'package:yakson_care/tokens.dart';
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
      ).where((item) => !item.daily && item.title.contains('여쭤')).toList();
      expect(follow.map((item) => item.at), [
        DateTime(2026, 12, 2, 9, 0),
        DateTime(2026, 12, 3, 9, 0),
      ]);
      // An unanswered call rings again ten minutes later.
      final recall = planReminders(
        book,
        now,
      ).where((item) => item.title.contains('다시 전화')).toList();
      expect(recall.map((item) => item.at), [
        DateTime(2026, 12, 2, 8, 40),
        DateTime(2026, 12, 3, 8, 40),
      ]);
      expect(recall.every((item) => item.call), isTrue);
      expect(
        planReminders(
          book,
          now,
          call: false,
        ).where((item) => item.title.contains('다시 전화')),
        isEmpty,
      );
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

    test('cold medicine and antibiotics end instead of a pharmacy trip', () {
      final book = const DoseBook()
          .saveMedicine(
            draft('종합감기약', [510], refill: DateTime(2026, 12, 4)),
            now,
          )
          .saveMedicine(
            draft('아목시실린캡슐', [510], refill: DateTime(2026, 12, 4)),
            now,
          );
      expect(book.medicines.every((item) => item.shortCourse), isTrue);
      expect(
        planReminders(book, now).where((item) => item.title == '약이 곧 떨어져요'),
        isEmpty,
      );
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
    expect(parseVoice('노래 불러 줘'), VoiceCommand.chat);
    expect(parseVoice('오늘 날씨 어때?'), VoiceCommand.weather);
    expect(parseVoice('우산 가져가야 돼?'), VoiceCommand.weather);
    expect(parseVoice('병원 언제 가?'), VoiceCommand.visit);
    expect(parseVoice('오늘 약 보여 줘'), VoiceCommand.today);
    expect(parseVoice('나 이번 주 몇 등이야'), VoiceCommand.coins);
    expect(parseVoice('30분 걸었어'), VoiceCommand.walk);
    expect(parseVoice('물 먹었어'), VoiceCommand.water);
    expect(parseVoice('물 마셨어'), VoiceCommand.water);
    expect(parseVoice('물 다섯 잔 마셨어'), VoiceCommand.water);
    expect(parseVoice('물을 2컵 먹었어'), VoiceCommand.water);
    expect(parseVoice('물 한 잔'), VoiceCommand.water);
    expect(parseVoice('약물 먹었어'), VoiceCommand.taken);
    expect(parseVoice('산책 왔어'), VoiceCommand.walk);
    expect(parseVoice('산책 다녀왔어'), VoiceCommand.walk);
    expect(parseVoice('걷고 있어'), VoiceCommand.walk);
    expect(parseVoice('운동했어'), VoiceCommand.walk);
    expect(parseVoice('약 먹었어'), VoiceCommand.taken);
  });

  test('how many cups or minutes are heard', () {
    expect(voiceAmount('물 두 잔 마셨어', VoiceCommand.water), 2);
    expect(voiceAmount('물 3컵 먹었어', VoiceCommand.water), 3);
    expect(voiceAmount('물 먹었어', VoiceCommand.water), isNull);
    expect(voiceAmount('30분 걸었어', VoiceCommand.walk), 30);
    expect(voiceAmount('한 시간 산책했어', VoiceCommand.walk), 60);
    expect(voiceAmount('산책 왔어', VoiceCommand.walk), isNull);
    expect(voiceAmount('두 잔', VoiceCommand.walk), isNull);
  });

  test('everyday talk is not taken for a command', () {
    // Talk about family, meals or fruit is no call and no dose.
    expect(parseVoice('딸기 먹고 싶다'), VoiceCommand.chat);
    expect(parseVoice('딸이 어제 왔다 갔어'), VoiceCommand.chat);
    expect(parseVoice('전화기 어디 뒀지'), VoiceCommand.chat);
    expect(parseVoice('점심 밥 먹었어'), VoiceCommand.chat);
    expect(parseVoice('밥 먹고 약 먹었어'), VoiceCommand.taken);
    expect(parseVoice('아직 다음 약 멀었어?'), isNot(VoiceCommand.notYet));
    expect(parseVoice('배고프다'), VoiceCommand.chat);
  });

  test('부기 AI answers are read as an action and a reply', () {
    expect(
      parseAssist(
        jsonEncode({'action': 'walk', 'reply': ' 잘하셨어요! ', 'amount': 30}),
      ),
      (action: 'walk', reply: '잘하셨어요!', amount: 30),
    );
    expect(parseAssist('```json\n{"action":"chat","reply":"안녕하세요"}\n```'), (
      action: 'chat',
      reply: '안녕하세요',
      amount: null,
    ));
    expect(parseAssist('{"action":"dance","reply":"춤!"}'), isNull);
    expect(parseAssist('그냥 글'), isNull);
    expect(assistActions, contains('callGuardian'));
    expect(
      assistActions.where(
        (name) => VoiceCommand.values.asNameMap()[name] == null,
      ),
      isEmpty,
      reason: 'every action 부기 AI may pick is one the app can do',
    );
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

  test('부기 state keeps the call setting and old saves still load', () {
    final state = const BoogiState(coins: 250, call: false);
    expect(BoogiState.fromJson(state.toJson()).call, isFalse);
    final legacy = Map<String, dynamic>.of(state.toJson())..remove('call');
    expect(BoogiState.fromJson(legacy).call, isTrue);
  });

  test('AI settings default to the free Flash-Lite model', () {
    expect(const AppSettings(aiKey: 'k').model, BoogiAi.defaultModel);
    expect(const AppSettings(aiModel: ' gemini-x ').model, 'gemini-x');
    final copy = AppSettings.fromJson(
      const AppSettings(aiKey: 'k', aiModel: 'm', participant: 'BG-1').toJson(),
    );
    expect((copy.aiKey, copy.aiModel, copy.participant), ('k', 'm', 'BG-1'));
    final old = AppSettings.fromJson({
      'aiKey': 'sk-ant-old',
      'participant': '',
    });
    expect(old.hasAi, isFalse);
    expect(old.aiModel, '');
  });

  test('parsePrescription accepts a fenced JSON answer', () {
    final read = parsePrescription(
      '```json\n{"medicines":[{"name":"혈압약","note":"","times":["09:00"]}]}\n```',
    );
    expect(read.single.minutes, [540]);
  });

  test('times written in words, as on pill bags, still become times', () {
    final read = parsePrescription(
      jsonEncode({
        'medicines': [
          {
            'name': '혈압약',
            'note': '',
            'times': ['아침', '저녁 식후', '자기 전'],
          },
          {
            'name': '위장약',
            'note': '',
            'times': ['오후 7시 30분', '점심', '오전 9시', '낮 1시반'],
          },
        ],
      }),
    );
    expect(read.first.minutes, [480, 1110, 1290]);
    expect(read.last.minutes, [540, 750, 810, 1170]);
    final heic = Uint8List.fromList([
      0, 0, 0, 24, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63, //
    ]);
    expect(imageType(heic), 'image/heic');
  });

  test('Gemini errors become plain Korean messages', () async {
    Future<String> fail(int status, String error) => BoogiAi(
      'k',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {'status': error, 'message': 'x'},
          }),
          status,
        ),
      ),
    ).chat([(fromUser: true, text: '안녕')], today: '');
    await expectLater(
      fail(400, 'API_KEY_INVALID'),
      throwsA(predicate((e) => '$e'.contains('AI 키가 맞지 않아요'))),
    );
    await expectLater(
      fail(429, 'RESOURCE_EXHAUSTED'),
      throwsA(predicate((e) => '$e'.contains('무료 사용량'))),
    );
    await expectLater(
      fail(404, 'NOT_FOUND'),
      throwsA(predicate((e) => '$e'.contains('모델'))),
    );
    final blocked = BoogiAi(
      'k',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'promptFeedback': {'blockReason': 'SAFETY'},
          }),
          200,
        ),
      ),
    ).chat([(fromUser: true, text: '안녕')], today: '');
    await expectLater(blocked, throwsA(isA<AiException>()));
  });

  test('reward points only grow and count from Monday', () {
    final monday = DateTime(2026, 11, 30, 9);
    var state = const BoogiState()
        .claim(Mission.attendance, monday.subtract(const Duration(days: 1)))
        .claim(Mission.attendance, monday)
        .rewardDose('a/2026-12-02', now);
    expect(state.points, 30);
    expect(state.coins, 30);
    expect(state.weekPoints(now), 20, reason: 'Sunday is last week');
    state = state.feed(now).feed(now);
    // Meals cost nothing; the feeding quest pays once a day.
    expect(state.coins, 30 + Mission.feed.coins);
    expect(state.points, 35);
    final copy = BoogiState.fromJson(state.copyWith(wake: true).toJson());
    expect((copy.points, copy.weekPoints(now), copy.wake), (35, 25, true));
    final legacy = Map<String, dynamic>.of(state.toJson())
      ..remove('points')
      ..remove('earned')
      ..remove('wake');
    final old = BoogiState.fromJson(legacy);
    expect(old.points, 0);
    expect(old.earned, isEmpty);
    expect(old.wake, isFalse);
  });

  test('a busy Gemini model is retried, then the fallback is used', () async {
    final hits = <String>[];
    final waits = <Duration>[];
    var busy = 2;
    final ai = BoogiAi(
      'k',
      wait: (delay) async => waits.add(delay),
      client: MockClient((request) async {
        hits.add(request.url.path);
        if (busy-- > 0) return http.Response('{"error":{}}', 503);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {'text': '안녕하세요'},
                    ],
                  },
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    expect(await ai.chat([(fromUser: true, text: '안녕')], today: ''), '안녕하세요');
    expect(hits, hasLength(3));
    expect(waits, [const Duration(seconds: 1), const Duration(seconds: 3)]);

    hits.clear();
    final down = BoogiAi(
      'k',
      wait: (_) async {},
      client: MockClient((request) async {
        hits.add(request.url.path);
        return http.Response('<html>busy</html>', 503);
      }),
    );
    await expectLater(
      down.chat([(fromUser: true, text: '안녕')], today: ''),
      throwsA(predicate((e) => '$e'.contains('바빠요'))),
    );
    expect(hits, hasLength(4));
    expect(hits.last, contains(BoogiAi.fallbackModel));
  });

  test('ranking settings keep the secret out of reports', () async {
    final secret = newRankSecret(Random(1));
    expect(secret, hasLength(40));
    expect(newRankSecret(Random(2)), isNot(secret));
    final settings = AppSettings.fromJson(
      AppSettings(
        participant: 'BG-ABCDEF',
        ranking: true,
        rankSecret: secret,
      ).toJson(),
    );
    expect((settings.ranking, settings.rankSecret), (true, secret));
    expect(
      AppSettings.fromJson({'aiKey': '', 'participant': ''}).ranking,
      isFalse,
    );
    expect(weekStart(now), DateTime(2026, 11, 30));
    final report = reportText(
      buildReport(
        participant: 'BG-ABCDEF',
        now: now,
        book: const DoseBook(),
        health: const HealthLog(),
        boogi: const BoogiState(),
      ),
    );
    expect(report, isNot(contains(secret)));

    final server = RankingServer(
      client: MockClient(
        (request) async => http.Response.bytes(
          utf8.encode(
            jsonEncode([
              {
                'rank': 1,
                'participant': 'BG-ABCDEF',
                'nickname': null,
                'points': 30,
                'level': 2,
              },
              {'rank': 'bad'},
            ]),
          ),
          200,
        ),
      ),
    );
    final rows = await server.leaderboard('week');
    expect(rows.single.nickname, '');
    expect(rows.single.points, 30);
    final down = RankingServer(
      client: MockClient((_) async => http.Response('', 500)),
    );
    await expectLater(down.leaderboard('all'), throwsA(isA<RankException>()));
  });

  test('saves from the 3D days still load, clothes and all', () {
    var state = const BoogiState(coins: 100).buy(outfits[1]);
    expect(state.outfit, outfits[1].id);
    final legacy = {...state.toJson(), 'view3d': true};
    final loaded = BoogiState.fromJson(legacy);
    expect(loaded.outfit, outfits[1].id);
    expect(loaded.toJson(), isNot(contains('view3d')));
    state = loaded.wear(outfits.first);
    expect(state.outfit, 'base');
  });

  test('the report carries a code and adherence only', () {
    final book = const DoseBook().saveMedicine(draft('혈압약', [510]), now);
    final key = book.onDay(now).single.key;
    final report = buildReport(
      participant: 'BG-TEST01',
      now: now,
      book: book.record(key, now),
      health: const HealthLog().put(now, const HealthDay(water: 3)),
      boogi: const BoogiState(coins: 120).rewardDose('x/2026-12-02', now),
      nickname: ' 해운대 부기 ',
      days: 7,
    );
    expect(report['participant'], 'BG-TEST01');
    expect(report['adherence'], 100);
    expect(report['daily'], hasLength(7));
    expect((report['daily']! as List).last['water'], 3);
    expect(report.containsKey('exchanges'), isFalse);
    expect(report['nickname'], '해운대 부기');
    expect((report['boogi']! as Map)['points'], 10);
    expect((report['boogi']! as Map)['weekPoints'], 10);
    expect((report['daily']! as List).last['points'], 10);
    expect(reportText(report), contains('"format": "boogi-report-v1"'));
  });

  test('"부기야" is found even when written another way', () {
    expect(afterWakeWord('부기야 약 먹었어'), '약 먹었어');
    expect(afterWakeWord('북이야, 다음 약 뭐야?'), '다음 약 뭐야?');
    expect(afterWakeWord('어 부귀야'), '');
    expect(afterWakeWord('오늘 날씨 좋다'), isNull);
    expect(afterWakeWord('어제 텔레비전에서 부기 봤어'), isNull);
    // How the phone's own Korean model writes the call.
    expect(afterWakeWord('붓기야'), '');
    expect(afterWakeWord('붓기야. 물 먹었어'), '물 먹었어');
    expect(afterWakeWord('부기하'), '');
    expect(afterWakeWord('부기 물 한 잔 마셨어'), '물 한 잔 마셨어');
    expect(afterWakeWord('붓기 빠졌어'), isNull);
    expect(afterWakeWord('부기가 귀엽다'), isNull);
    expect(afterWakeWord('붓기알을 누르고'), isNull);
    // The phone's model sometimes hears a quick "부기야" as "국기야".
    expect(afterWakeWord('국기야?'), '');
    expect(afterWakeWord('국기야 약 먹었어'), '약 먹었어');
    expect(afterWakeWord('국기 달았어'), isNull);
    expect(afterWakeWord('국기하고 태극기'), isNull);
    // Exactly as the phone's model (sherpa-onnx 2.0.4) wrote recordings.
    expect(afterWakeWord('부기야 약 먹었어.'), '약 먹었어.');
    expect(parseVoice('약 먹었어.'), VoiceCommand.taken);
    expect(afterWakeWord('부기야 약 먹었어?'), '약 먹었어?');
    expect(afterWakeWord('괜찮아요. 물고 한 끼 드시고 약 먹었어.'), isNull);
    expect(speakable('점심으로 국수 어떠세요? 😊 든든해요~ ㅎㅎ'), '점심으로 국수 어떠세요? 든든해요');
    expect(speakable('- 비빔밥\n- **된장찌개**'), '비빔밥 된장찌개');
    expect(parseVoice('약 봉지 찍어 줘'), VoiceCommand.scan);
    expect(topicMarker('처방전 사진 읽기'), '는');
    expect(topicMarker('부기 AI 대화'), '는');
    expect(topicMarker('약 확인'), '은');
  });

  test('Google Cloud voices ask for pitch only where it works', () async {
    final sent = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      expect(request.headers['X-Goog-Api-Key'], 'cloud-key');
      sent.add(jsonDecode(request.body) as Map<String, dynamic>);
      return http.Response(
        jsonEncode({
          'audioContent': base64Encode([1, 2, 3]),
        }),
        200,
      );
    });
    final audio = await synthesize(
      client,
      key: 'cloud-key',
      voice: cloudVoiceByName('ko-KR-Wavenet-A'),
      text: '안녕하세요',
    );
    expect(audio, [1, 2, 3]);
    expect(sent.single['voice'], {
      'languageCode': 'ko-KR',
      'name': 'ko-KR-Wavenet-A',
    });
    expect(sent.single['audioConfig']['pitch'], 5);
    await synthesize(
      client,
      key: 'cloud-key',
      voice: cloudVoiceByName('ko-KR-Chirp3-HD-Leda'),
      text: '안녕하세요',
    );
    expect((sent.last['audioConfig'] as Map).containsKey('pitch'), isFalse);
    await expectLater(
      synthesize(
        MockClient((_) async => http.Response('{}', 403)),
        key: 'bad',
        voice: cloudVoices.first,
        text: '안녕',
      ),
      throwsA(anything),
    );
    expect(stableHash('부기'), stableHash('부기'));
    expect(stableHash('부기'), isNot(stableHash('부기야')));
    expect(stableHash(''), 'cbf29ce484222325');
  });

  test('voice settings stay on the phone and out of reports', () {
    const settings = AppSettings(
      participant: 'BG-TEST01',
      voiceStyle: 'clear',
      voiceCloud: true,
      cloudKey: 'cloud-secret',
      cloudVoice: 'ko-KR-Neural2-A',
    );
    final again = AppSettings.fromJson(settings.toJson());
    expect(again.voice.style, VoiceStyle.clear);
    expect(again.voice.usesCloud, isTrue);
    expect(again.cloudVoice, 'ko-KR-Neural2-A');
    expect(
      AppSettings.fromJson({'aiKey': '', 'participant': ''}).voice.style,
      VoiceStyle.cute,
    );
  });

  test('words stay whole when a line wraps', () {
    const j = '\u2060';
    expect(keepWords('드시지 말고'), '드$j시$j지 말$j고');
    expect(keepWords('오후 7:00, 2알'), '오$j후 7:0${j}0, 2$j알');
    expect(keepWords('좋아요👍!'), '좋$j아$j요👍!');
    expect(keepWords('좋아요 👍').replaceAll(j, ''), '좋아요 👍');
  });
}
