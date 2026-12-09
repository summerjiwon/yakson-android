import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/ai.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/boogi_3d.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/family_care.dart';
import 'package:yakson_care/family_ui.dart';
import 'package:yakson_care/health.dart';
import 'package:yakson_care/main.dart';
import 'package:yakson_care/preferences.dart';
import 'package:yakson_care/ranking.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';

class FakeReminders implements Reminders {
  final plans = <List<Reminder>>[];
  bool asked = false;
  bool launched = false;

  List<Reminder> get last => plans.isEmpty ? const [] : plans.last;

  @override
  Future<void> sync(List<Reminder> plan) async => plans.add(plan);

  @override
  Future<void> requestPermission() async => asked = true;

  @override
  Future<bool> openedFromCall() async => launched;
}

/// Records into memory and remembers what was played.
class FakeVoiceNotes implements VoiceNoteDevice {
  final played = <String>[];
  final deleted = <String>[];
  bool recording = false;
  int made = 0;

  @override
  bool get available => true;

  @override
  Future<bool> start() async => recording = true;

  @override
  Future<String?> stop() async {
    recording = false;
    return '/notes/${++made}.m4a';
  }

  @override
  Future<void> play(String path) async => played.add(path);

  @override
  Future<void> stopPlaying() async {}

  @override
  Future<void> delete(String path) async => deleted.add(path);
}

/// A 1x1 PNG, so photos decode in tests.
final png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

http.Response gemini(String text) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': text},
            ],
          },
          'finishReason': 'STOP',
        },
      ],
    }),
  ),
  200,
  headers: {'content-type': 'application/json'},
);

/// An Open-Meteo answer: weather code, temperature now, high, low and
/// chance of rain.
Map<String, Object> forecast(int code, num temp, num high, num low, int rain) =>
    {
      'current': {'temperature_2m': temp, 'weather_code': code},
      'daily': {
        'temperature_2m_max': [high],
        'temperature_2m_min': [low],
        'precipitation_probability_max': [rain],
      },
    };

/// Text on screen as a person reads it. 부기's bubble keeps words whole with
/// invisible word joiners (U+2060), which are left out here.
Finder seen(Pattern text, {bool exact = false}) =>
    find.byWidgetPredicate((widget) {
      final data = switch (widget) {
        Text(:final data?) => data,
        Text(:final textSpan?) => textSpan.toPlainText(),
        EditableText(:final controller) => controller.text,
        _ => null,
      };
      if (data == null) return false;
      final plain = data.replaceAll('\u2060', '');
      return exact ? plain == text : plain.contains(text);
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 2, 8, 30);
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
    await (FontLoader('KoddiUD OnGothic')
          ..addFont(rootBundle.load('assets/fonts/KoddiUDOnGothic-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/KoddiUDOnGothic-Bold.ttf'))
          ..addFont(
            rootBundle.load('assets/fonts/KoddiUDOnGothic-ExtraBold.ttf'),
          ))
        .load();
  });
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  final spoken = <String>[];
  setUp(spoken.clear);
  var reminders = FakeReminders();
  setUp(() => reminders = FakeReminders());
  final heard = <String>[];
  setUp(heard.clear);
  final requests = <http.Request>[];
  setUp(requests.clear);
  var answer = (http.Request request) async => gemini('');
  setUp(() => answer = (request) async => gemini(''));
  final shared = <String>[];
  setUp(shared.clear);
  final ranked = <http.Request>[];
  setUp(ranked.clear);
  var board = <Map<String, Object?>>[];
  setUp(() => board = []);
  final weatherAsked = <Uri>[];
  setUp(weatherAsked.clear);
  var sky = forecast(1, 8, 12, 4, 10);
  setUp(() => sky = forecast(1, 8, 12, 4, 10));
  final cared = <http.Request>[];
  setUp(cared.clear);
  var notes = FakeVoiceNotes();
  setUp(() => notes = FakeVoiceNotes());
  http.Response careAnswer(http.Request request) => http.Response.bytes(
    utf8.encode(
      request.url.path.endsWith('boogi_care_link')
          ? jsonEncode({'id': 'row-1', 'secret': 'phone-secret'})
          : request.url.path.endsWith('boogi_care_sync')
          ? 'true'
          : '{"id":"n1"}',
    ),
    200,
  );

  Future<void> open(
    WidgetTester tester, {
    DialPhone? dial,
    bool useCurrentView = false,
    DateTime Function()? clock,
    PickImage? pick,
  }) async {
    if (!useCurrentView) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
    }
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      YaksonApp(
        now: clock ?? () => now,
        dial: dial,
        speak: (text) async => spoken.add(text),
        reminders: reminders,
        listen: (onWords) async {
          if (heard.isEmpty) return null;
          final words = heard.removeAt(0);
          onWords(words);
          return words;
        },
        aiClient: MockClient((request) async {
          requests.add(request);
          return answer(request);
        }),
        pickImage:
            pick ??
            (_) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1]),
        careClient: MockClient((request) async {
          cared.add(request);
          return careAnswer(request);
        }),
        voiceNotes: notes,
        share: (file, json) async => shared.add(json),
        rankingClient: MockClient((request) async {
          ranked.add(request);
          final body = request.url.path.endsWith('boogi_leaderboard')
              ? jsonEncode(board)
              : '';
          return http.Response.bytes(utf8.encode(body), 200);
        }),
        weatherClient: MockClient((request) async {
          weatherAsked.add(request.url);
          return http.Response(jsonEncode(sky), 200);
        }),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isNotEmpty) return;
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }

  Future<void> top(WidgetTester tester) async {
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
    await reveal(tester, button);
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('first start offers registration and independent 119 dialing', (
    tester,
  ) async {
    final calls = <String>[];
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    expect(find.text('등록한 약이 없어요'), findsOneWidget);
    expect(find.text('약 등록하기'), findsOneWidget);
    await reveal(tester, find.text('보호자 번호 등록'));
    expect(find.text('보호자 번호 등록'), findsOneWidget);
    expect(find.text('가족 화면'), findsOneWidget);
    expect(find.text('내 약통'), findsOneWidget);
    expect(find.text('설정'), findsNothing);
    expect(
      tester.getTopLeft(find.text('오늘 먹을 약')).dy,
      greaterThan(tester.getBottomLeft(find.text('약 등록하기')).dy),
    );
    expect(
      tester.getTopLeft(find.text('보호자 번호 등록')).dy,
      greaterThan(tester.getBottomLeft(find.text('오늘 먹을 약')).dy),
    );
    await tap(tester, '도와주세요\n119 전화');
    expect(calls, ['119']);
  });

  testWidgets('save, replace and delete a guardian number', (tester) async {
    final calls = <String>[];
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    await tap(tester, '보호자 번호 등록');
    final number = find.byType(TextFormField).last;
    await tester.enterText(number, '119');
    await tap(tester, '번호 저장');
    expect(find.text('전화번호를 확인해 주세요.'), findsOneWidget);

    await tester.enterText(number, '010-0000-0000');
    await tap(tester, '번호 저장');
    await tap(tester, '딸에게 전화');
    expect(calls, ['01000000000']);

    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '보호자 전화번호');
    await tester.enterText(find.byType(TextFormField).first, '아들');
    await tester.enterText(find.byType(TextFormField).last, '010-0000-0001');
    await tap(tester, '번호 저장');
    await tester.pumpWidget(const SizedBox.shrink());
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    await tap(tester, '아들에게 전화');
    expect(calls, ['01000000000', '01000000001']);

    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '보호자 전화번호');
    await tap(tester, '번호 지우기');
    await tap(tester, '뒤로');
    await tap(tester, '홈');
    await reveal(tester, find.text('보호자 번호 등록'));
    expect(find.text('보호자 번호 등록'), findsOneWidget);
  });

  testWidgets('registration forms write the schedule to the home screen', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, '약 등록하기');
    await tap(tester, '약 저장');
    expect(find.text('약 이름을 적어 주세요.'), findsOneWidget);
    expect(find.text('복용 시간을 한 개 이상 추가해 주세요.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '등록 테스트 약');
    await tap(tester, '복용 시간 추가');
    await tap(tester, '확인');
    await tap(tester, '약 저장');
    expect(find.text('약 먹었어요'), findsOneWidget);
    expect(find.text('등록 테스트 약'), findsWidgets);
  });

  testWidgets('pick and record one of two medicines at the same time', (
    tester,
  ) async {
    MedicineDraft draft(String name) =>
        (name: name, note: '', times: [(id: null, minute: 510)], refill: null);
    final book = const DoseBook()
        .saveMedicine(draft('예시 가'), now)
        .saveMedicine(draft('예시 나'), now);
    final prefs = YaksonPreferences();
    await prefs.writeBook(book);
    await open(tester);

    await tap(tester, '약 먹었어요');
    expect(find.text('먹은 약을 선택해 주세요'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    final one = find.descendant(of: dialog, matching: find.text('예시 가 먹었어요'));
    await tester.ensureVisible(one);
    await tester.tap(one);
    await tester.pumpAndSettle();

    final saved = (await prefs.read()).book;
    expect(saved.history.values.map((dose) => dose.name), ['예시 가']);
    expect(saved.onDay(now).map((dose) => dose.status(now)), [
      DoseStatus.taken,
      DoseStatus.scheduled,
    ]);
  });

  testWidgets(
    'corruption recovery clears only medicine data after confirmation',
    (tester) async {
      final legacy = SharedPreferencesAsync();
      await legacy.setString(DataSection.name.key, '보라님');
      await legacy.setString(DataSection.medication.key, '{invalid');
      final prefs = YaksonPreferences();
      await prefs.writeGuardian(const Guardian('딸', '01000000000'));
      await open(tester);
      expect(find.text('등록한 약과 복약 기록 데이터가 손상됐어요.'), findsOneWidget);
      await tap(tester, '손상된 데이터 초기화');
      await tap(tester, '취소');
      expect(await legacy.getString(DataSection.medication.key), '{invalid');
      await tap(tester, '손상된 데이터 초기화');
      await tap(tester, '초기화');
      expect(find.text('보라님, 좋은 아침이에요'), findsOneWidget);
      await reveal(tester, find.text('딸에게 전화'));
      expect(find.text('딸에게 전화'), findsOneWidget);
      expect(await legacy.getString(DataSection.medication.key), isNull);
    },
  );

  testWidgets('restore settings and reach actions with large text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 560);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final calls = <String>[];
    await open(
      tester,
      useCurrentView: true,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );

    final emergency = find.text('도와주세요\n119 전화');
    await tester.scrollUntilVisible(emergency.hitTestable(), 130);
    await tester.tap(emergency);
    await tester.pumpAndSettle();
    expect(calls, ['119']);
    expect(tester.takeException(), isNull);
  });

  Future<YaksonPreferences> oneMedicine({int minute = 510}) async {
    final prefs = YaksonPreferences();
    await prefs.writeBook(
      const DoseBook().saveMedicine((
        name: '혈압약',
        note: '',
        times: [(id: null, minute: minute)],
        refill: null,
      ), now),
    );
    return prefs;
  }

  testWidgets(
    'a medicine photo shows when registering, in the pillbox and at dose time',
    (tester) async {
      await open(tester, pick: (_) async => png);
      await tap(tester, '약 등록하기');
      await tester.enterText(find.byType(TextFormField).first, '사진 약');
      await tap(tester, '복용 시간 추가');
      await tap(tester, '확인');
      await tap(tester, '사진 찍기');
      expect(find.byType(MedicinePhoto), findsOneWidget);
      expect(find.text('다시 찍기'), findsOneWidget);
      await tap(tester, '약 저장');

      final saved = await MedicinePhotos().read();
      expect(saved.values.single, png);

      await tap(tester, '약 먹었어요');
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.byType(MedicinePhoto)),
        findsOneWidget,
      );
      final taken = find.descendant(of: dialog, matching: find.text('먹었어요'));
      await tester.ensureVisible(taken);
      await tester.tap(taken);
      await tester.pumpAndSettle();

      await tap(tester, '내 약통');
      await reveal(tester, find.byType(MedicinePhoto));
      expect(find.byType(MedicinePhoto), findsOneWidget);
      await tester.tap(find.byType(MedicinePhoto));
      await tester.pumpAndSettle();
      expect(find.text('닫기'), findsOneWidget);
      await tap(tester, '닫기');

      await tap(tester, '약 정보 수정');
      await tap(tester, '사진 지우기');
      await tap(tester, '약 저장');
      expect(await MedicinePhotos().read(), isEmpty);
    },
  );

  testWidgets('a family voice message plays after 부기 calls', (tester) async {
    await oneMedicine(minute: 600);
    var clock = now;
    await open(tester, clock: () => clock);
    await tap(tester, '가족 화면');
    await tap(tester, '가족 목소리 남기기\n부기 전화 때 들려 드려요');
    await tester.enterText(find.byType(TextField).first, '손녀 지민');
    await tap(tester, '녹음 시작');
    expect(notes.recording, isTrue);
    await tester.pump(const Duration(seconds: 2));
    await tap(tester, '녹음 끝내기 (2초)\n다 말했으면 눌러 주세요');
    expect(find.text('손녀 지민의 목소리'), findsOneWidget);
    await tap(tester, '들어 보기');
    expect(notes.played, ['/notes/1.m4a']);
    await tap(tester, '뒤로');
    await reveal(tester, find.text('가족 목소리 1개 · 듣기·추가\n부기 전화 때 들려 드려요'));
    await tap(tester, '어르신 화면');

    clock = DateTime(2026, 12, 2, 10, 0);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('받으면 손녀 지민의 목소리도 들려 드려요'), findsOneWidget);
    await tap(tester, '받기');
    expect(notes.played, ['/notes/1.m4a', '/notes/1.m4a']);
    expect(find.text('손녀 지민의 목소리 메시지'), findsOneWidget);
    await tap(tester, '다시 듣기');
    expect(notes.played.length, 3);
    await tap(tester, '먹었어요');
    expect((await VoiceNoteBook.read()).turn, 1);
  });

  testWidgets('family alerts: set up, test, help, pain words and unsure', (
    tester,
  ) async {
    final calls = <String>[];
    await oneMedicine();
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    await tap(tester, '도와주세요\n119 전화');
    expect(
      cared,
      isEmpty,
      reason: 'nothing is sent before the family turns it on',
    );

    await tap(tester, '가족 화면');
    await tap(tester, '안심 알림 켜기');
    await tester.enterText(find.byType(TextField).first, '할머니');
    await tap(tester, '안심 알림 켜기');
    final link = await CareLink.read();
    expect(link!.callName, '할머니');
    expect(link.watched, isTrue);
    expect(validCareTopic(link.topic), isTrue);
    expect(find.text(link.topic), findsOneWidget);
    expect(cared.first.url.path, '/rest/v1/rpc/boogi_care_link');

    await tap(tester, '시험 알림 보내기');
    final test = cared.lastWhere((request) => request.url.host == 'ntfy.sh');
    final sent = jsonDecode(test.body) as Map<String, dynamic>;
    expect(sent['topic'], link.topic);
    expect(sent['title'], '부기 안심 알림이 연결됐어요');
    expect(find.text('보냈어요. 가족 휴대폰에 알림이 왔는지 확인해 주세요.'), findsOneWidget);
    await tap(tester, '뒤로');
    expect(find.text('안심 알림 설정'), findsOneWidget);
    await tap(tester, '어르신 화면');

    final syncs = cared.where((r) => r.url.path.endsWith('boogi_care_sync'));
    expect(syncs, isNotEmpty);
    final body = jsonDecode(syncs.last.body) as Map<String, dynamic>;
    expect(body['p_secret'], 'phone-secret');
    expect(jsonEncode(body), isNot(contains('혈압약')));
    expect((body['p_slots'] as List).first, containsPair('label', '오전 8:30'));

    cared.clear();
    await tap(tester, '도와주세요\n119 전화');
    expect(calls, ['119', '119']);
    final help = jsonDecode(cared.single.body) as Map<String, dynamic>;
    expect(help['title'], '할머니께서 도와주세요를 누르셨어요');
    expect(help['priority'], 5);

    cared.clear();
    heard.add('부기야 가슴이 아파');
    await tap(tester, '부기야');
    final pain =
        jsonDecode(cared.firstWhere((r) => r.url.host == 'ntfy.sh').body)
            as Map<String, dynamic>;
    expect(pain['title'], '할머니께서 아프다고 하셨어요');
    expect(pain['message'], contains('가슴이 아파'));
    await tap(tester, '취소');

    cared.clear();
    await tap(tester, '약 먹었어요');
    await tap(tester, '기억이 안 나요');
    final unsure =
        jsonDecode(cared.firstWhere((r) => r.url.host == 'ntfy.sh').body)
            as Map<String, dynamic>;
    expect(unsure['message'], startsWith('오전 8:30 약이에요'));
    expect(jsonEncode(unsure), isNot(contains('혈압약')));
    await tap(tester, '확인');

    await tap(tester, '가족 화면');
    await tap(tester, '안심 알림 설정');
    await tap(tester, '안심 알림 끄기');
    expect(await CareLink.read(), isNull);
    expect(cared.last.url.path, '/rest/v1/rpc/boogi_care_unlink');
  });

  testWidgets('taking a dose pays coins and 부기 praises aloud', (tester) async {
    final prefs = await oneMedicine();
    await open(tester);
    expect(find.text('Lv.1 · 코인 0'), findsOneWidget);

    await tap(tester, '약 먹었어요');
    expect(find.text('기억이 안 나요'), findsOneWidget);
    await tap(tester, '먹었어요');

    final saved = await prefs.read();
    expect(saved.book.onDay(now).single.status(now), DoseStatus.taken);
    final paid = BoogiState.dosePay + Mission.allDoses.coins;
    expect(saved.boogi.coins, paid);
    expect(saved.boogi.claimedToday(Mission.allDoses, now), isTrue);
    await top(tester);
    expect(find.text('Lv.1 · 코인 $paid'), findsOneWidget);
    expect(spoken.last, contains('혈압약 잘 드셨어요'));
    expect(seen('오늘 약을 모두 드셨어요'), findsOneWidget);
  });

  testWidgets('an unsure answer warns against an extra dose and pays nothing', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await prefs.writeGuardian(const Guardian('딸', '01000000000'));
    final calls = <String>[];
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    await tap(tester, '약 먹었어요');
    await tap(tester, '기억이 안 나요');
    expect(find.text('약을 더 드시지 마세요'), findsOneWidget);
    await tap(tester, '딸에게 확인 전화');
    expect(calls, ['01000000000']);

    final saved = await prefs.read();
    expect(saved.book.onDay(now).single.status(now), DoseStatus.unsure);
    expect(saved.boogi.coins, 0);
    await tap(tester, '가족 화면');
    expect(find.text('확인이 필요해요'), findsOneWidget);
    expect(find.text('기억 안 남 · 확인 필요'), findsOneWidget);
  });

  testWidgets('not yet keeps the dose open', (tester) async {
    final prefs = await oneMedicine();
    await open(tester);
    await tap(tester, '약 먹었어요');
    await tap(tester, '아직 안 먹었어요');
    final saved = await prefs.read();
    expect(saved.book.onDay(now).single.status(now), DoseStatus.scheduled);
    expect(find.text('약 먹었어요'), findsOneWidget);
  });

  testWidgets('부기 calls when a dose time arrives with the app open', (
    tester,
  ) async {
    await oneMedicine(minute: 600);
    var clock = now;
    await open(tester, clock: () => clock);
    expect(find.text('부기의 복약 알림'), findsNothing);
    clock = DateTime(2026, 12, 2, 9, 30);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기에게서 전화가 왔어요'), findsNothing);
    clock = DateTime(2026, 12, 2, 10, 0);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기에게서 전화가 왔어요'), findsOneWidget);
    expect(spoken.last, contains('따르릉'));
    expect(spoken.last, contains('혈압약 드실 시간이에요'));

    await tap(tester, '나중에');
    expect(find.text('부기에게서 전화가 왔어요'), findsNothing);
    expect(spoken.last, contains('10분 뒤에 다시 전화할게요'));
    expect(reminders.last.where((item) => item.title == '부기가 다시 전화했어요'), [
      isA<Reminder>().having(
        (item) => item.at,
        'at',
        DateTime(2026, 12, 2, 10, 10),
      ),
    ]);
    clock = DateTime(2026, 12, 2, 10, 5);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기에게서 전화가 왔어요'), findsNothing);
    clock = DateTime(2026, 12, 2, 10, 11);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기에게서 전화가 왔어요'), findsOneWidget);

    await tap(tester, '받기');
    expect(find.text('부기의 복약 알림'), findsOneWidget);
    await tap(tester, '먹었어요');
    expect(find.text('부기의 복약 알림'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기의 복약 알림'), findsNothing);
  });

  testWidgets('grow 부기 with attendance, care and a new outfit', (tester) async {
    final prefs = YaksonPreferences();
    await prefs.writeBoogi(const BoogiState(coins: 65));
    await open(tester);
    await tap(tester, '부기');
    await tap(tester, '출석 체크\n코인 ${Mission.attendance.coins}개');
    expect(find.text('출석 완료'), findsOneWidget);
    await tap(tester, '쓰다듬기\n오늘 0/5');
    await top(tester);
    expect(find.text('헤헤, 기분 좋아요!'), findsOneWidget);
    await tap(tester, '밥 주기\n오늘 0/3');
    await top(tester);
    expect(find.text('냠냠, 맛있어요! 고마워요.'), findsOneWidget);

    await tap(tester, '부기 옷 가게');
    await tap(tester, '한복 사기');
    expect(find.text('입는 중'), findsOneWidget);
    final saved = (await prefs.read()).boogi;
    expect(saved.outfit, 'hanbok');
    expect(
      saved.coins,
      65 + Mission.attendance.coins - 60,
      reason: 'meals are free',
    );
    expect(saved.on(now).affection, 1);
    expect(saved.view3d, isTrue, reason: '3D 부기 wears the new outfit too');

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await top(tester);
    expect(find.bySemanticsLabel('한복 옷을 입은 3D 부기'), findsOneWidget);
    await tap(tester, '그림 부기');
    expect((await prefs.read()).boogi.view3d, isFalse);
    expect(find.bySemanticsLabel('한복 옷을 입은 부기'), findsOneWidget);
    await tap(tester, '3D 부기');
    expect((await prefs.read()).boogi.view3d, isTrue);
    expect(find.bySemanticsLabel('한복 옷을 입은 3D 부기'), findsOneWidget);
  });

  testWidgets('3D 부기 moves with what it says, when touched and when asked', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, '부기');
    expect(find.byType(BoogiModelView), findsOneWidget);
    expect(find.bySemanticsLabel('3D 부기'), findsWidgets);
    BoogiMove move() =>
        tester.state<BoogiModelViewState>(find.byType(BoogiModelView)).move;
    expect(move(), BoogiMove.idle);
    await tap(tester, '쓰다듬기\n오늘 0/5');
    await top(tester);
    expect(move(), BoogiMove.wink, reason: 'a pat makes 부기 wink');

    await tester.drag(find.byType(BoogiModelView), const Offset(80, 0));
    await tester.pumpAndSettle();
    final model = tester.getTopLeft(find.byType(BoogiModelView));
    await tester.tapAt(model + const Offset(110, 160));
    await tester.pump();
    expect(move(), BoogiMove.tickle, reason: 'a poke in the belly tickles');
    await tester.tapAt(model + const Offset(110, 30));
    await tester.pump();
    expect(move(), BoogiMove.wink, reason: 'a second touch on the head');

    await tap(tester, '춤 보기');
    expect(move(), BoogiMove.dance);
    await tap(tester, '한 바퀴 돌기');
    expect(move(), BoogiMove.spin);
  });

  testWidgets('the online ranking asks first, then shows my place', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await prefs.writeBoogi(const BoogiState().rewardDose('a/2026-12-02', now));
    await prefs.writeSettings(const AppSettings(nickname: '해운대 부기'));
    await open(tester);
    await tap(tester, '부기');
    await tap(tester, '순위 보기');
    expect(find.text('아직 순위에 참여하지 않았어요'), findsOneWidget);
    expect(ranked.where((r) => r.url.path.endsWith('boogi_submit')), isEmpty);

    await tap(tester, '순위에 참여하기');
    expect(find.text('온라인 순위에 참여할까요?'), findsOneWidget);
    final settings = (await prefs.read()).settings;
    expect(settings.ranking, isFalse, reason: 'not before agreeing');
    board = [
      {
        'rank': 1,
        'participant': 'BG-OTHER1',
        'nickname': '광안리 할매',
        'points': 40,
        'level': 2,
      },
    ];
    await tap(tester, '참여하기');
    final saved = (await prefs.read()).settings;
    expect(saved.ranking, isTrue);
    expect(saved.participant, startsWith('BG-'));
    expect(saved.rankSecret, hasLength(40));
    board.add({
      'rank': 2,
      'participant': saved.participant,
      'nickname': '해운대 부기',
      'points': 10,
      'level': 1,
    });

    final submit = ranked.lastWhere((r) => r.url.path.endsWith('boogi_submit'));
    expect(submit.url.host, RankingServer.host);
    expect(submit.headers['apikey'], RankingServer.publishableKey);
    final body = jsonDecode(submit.body) as Map<String, dynamic>;
    expect(body['p_participant'], saved.participant);
    expect(body['p_nickname'], '해운대 부기');
    expect(body['p_week_start'], '2026-11-30');
    expect(body['p_week_points'], 10);
    expect(body.keys, isNot(contains('p_name')));
    expect(submit.body, isNot(contains('01000000000')));

    await tap(tester, '전체');
    await tap(tester, '이번 주');
    expect(find.text('나는 2명 중 2등이에요!'), findsOneWidget);
    expect(find.text('해운대 부기 (나)'), findsOneWidget);
    expect(find.text('광안리 할매'), findsOneWidget);
  });

  testWidgets('daily missions are done from the mission list and pay coins', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await open(tester);
    await tap(tester, '부기');
    await reveal(tester, find.text('오늘 0/6컵'));
    expect(find.text('오늘 0/6컵'), findsOneWidget);
    expect(find.text('오늘 0/30분'), findsOneWidget);

    await tap(tester, '출석하기');
    for (var cup = 0; cup < 6; cup++) {
      await tap(tester, '물 한 컵 마셨어요');
    }
    expect(find.text('물 한 컵 마셨어요'), findsNothing, reason: 'done for today');
    for (var walk = 0; walk < 3; walk++) {
      await tap(tester, '10분 걸었어요');
    }
    expect(find.text('10분 걸었어요'), findsNothing);

    final saved = await prefs.read();
    expect(saved.health.on(now).water, 6);
    expect(saved.health.on(now).walk, 30);
    for (final mission in [
      Mission.attendance,
      Mission.health,
      Mission.water,
      Mission.walk,
    ]) {
      expect(
        saved.boogi.claimedToday(mission, now),
        isTrue,
        reason: '$mission',
      );
    }
    final paid =
        Mission.attendance.coins +
        Mission.health.coins +
        Mission.water.coins +
        Mission.walk.coins;
    expect(saved.boogi.coins, paid);
    await top(tester);
    expect(seen('$paid'), findsWidgets);
    expect(seen('미션 성공!'), findsOneWidget);
  });

  testWidgets('health records save and pay the health missions', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await open(tester);
    await tap(tester, '건강');
    expect(find.text('12월 복약 달력'), findsOneWidget);
    for (var cup = 0; cup < 6; cup++) {
      final plus = find.byTooltip('물 늘리기');
      await tester.ensureVisible(plus);
      await tester.tap(plus);
      await tester.pumpAndSettle();
    }
    expect(find.text('6컵'), findsOneWidget);
    final saved = await prefs.read();
    expect(saved.health.on(now).water, 6);
    expect(saved.boogi.claimedToday(Mission.water, now), isTrue);
    expect(saved.boogi.claimedToday(Mission.health, now), isTrue);

    await tap(tester, '불편한 곳 체크하기');
    await tap(tester, '예');
    for (var i = 1; i < Symptom.values.length; i++) {
      await tap(tester, '아니요');
    }
    expect(seen('오늘 불편한 곳: 어지러움'), findsOneWidget);
    expect((await prefs.read()).health.on(now).symptoms, {Symptom.dizzy});
  });

  testWidgets('부기 stands on the home stage and answers touch', (tester) async {
    final prefs = await oneMedicine();
    await prefs.writeBoogi(const BoogiState(coins: 15));
    await open(tester);
    expect(find.text('지금 드실 약 오전 8:30'), findsOneWidget);
    expect(find.text('약 먹었어요'), findsOneWidget);
    expect(seen('혈압약 드실 시간이에요'), findsOneWidget);

    final boogi = find.bySemanticsLabel(RegExp('^부기. 옆으로'));
    final body = tester.getRect(boogi);
    await tester.tapAt(body.topCenter + Offset(0, body.height * .2));
    await tester.pumpAndSettle();
    expect(seen('네…? 부르셨어요?', exact: true), findsOneWidget);

    await tester.dragFrom(body.center, const Offset(260, 0));
    await tester.pumpAndSettle();
    expect(seen('아이 좋아라. 더 쓰다듬어 주세요!', exact: true), findsOneWidget);
    expect((await prefs.read()).boogi.on(now).affection, 1);

    for (var meal = 0; meal < BoogiState.mealLimit; meal++) {
      await tap(tester, '밥 주기');
      expect(seen('냠냠, 맛있어요! 식사 꼭 챙기세요.', exact: true), findsOneWidget);
    }
    expect((await prefs.read()).boogi.coins, 15, reason: 'meals are free');
    expect((await prefs.read()).boogi.on(now).meals, BoogiState.mealLimit);
    await tap(tester, '밥 주기');
    expect(seen('오늘은 배불러요'), findsOneWidget);

    // 부기 comes back to the dose that is due.
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(seen('혈압약 드실 시간이에요'), findsOneWidget);

    await tap(tester, '남포동 골목');
    expect(find.text('전포 카페거리'), findsOneWidget);

    await tap(tester, '오늘 약');
    expect(tester.getTopLeft(find.text('오늘 먹을 약')).dy, lessThan(844));
    expect(find.text('도와주세요\n119 전화'), findsOneWidget);
  });

  testWidgets('at night 부기 still plays and the dock opens every tab', (
    tester,
  ) async {
    await oneMedicine(minute: 1425);
    await open(tester, clock: () => DateTime(2026, 12, 2, 22, 30));
    expect(seen('부기가 옆에 있을게요. 다음 약은 오후 11:45 혈압약이에요.'), findsOneWidget);
    expect(seen('주무세요'), findsNothing);
    final boogi = find.bySemanticsLabel(RegExp('^부기. 옆으로'));
    await tester.tap(boogi);
    await tester.pumpAndSettle();
    expect(seen('졸려요'), findsNothing);
    expect(seen('배를 누르시니 웃음이 나요!', exact: true), findsOneWidget);
    for (final (label, shown) in [
      ('건강', '건강'),
      ('내 약통', '설정'),
      ('부기', '부기 옷 가게'),
    ]) {
      await tap(tester, label);
      await reveal(tester, find.text(shown));
      expect(find.text(shown), findsWidgets, reason: label);
      await tap(tester, '홈');
      expect(find.text('밥 주기'), findsOneWidget);
    }
    await tap(tester, '가족 화면');
    expect(find.text('어르신 화면'), findsOneWidget);
  });

  testWidgets('a dressed 부기 reacts without taking its outfit off', (
    tester,
  ) async {
    await YaksonPreferences().writeBoogi(
      const BoogiState(owned: {'base', 'hanbok'}, outfit: 'hanbok'),
    );
    await open(tester);
    Finder picture(String file) =>
        find.image(AssetImage('assets/boogi/$file.png'));
    final boogi = find.bySemanticsLabel(RegExp('^부기. 옆으로'));
    // The picture of 부기 on the stage.
    String shown() {
      final names = [
        for (final image in tester.widgetList<Image>(
          find.descendant(of: boogi, matching: find.byType(Image)),
        ))
          if (image.image case AssetImage(
            :final assetName,
          ) when assetName.startsWith('assets/boogi/'))
            assetName.substring(13),
      ];
      expect(names, hasLength(1));
      return names.single;
    }

    final dressed = RegExp(r'^(outfit_9|dress/hanbok_\w+)\.png$');
    expect(shown(), matches(dressed));
    await tester.pumpAndSettle();
    // Pictures decode outside the test clock.
    await tester.runAsync(() async {
      for (final file in Directory('assets/boogi/dress').listSync()) {
        final name = file.uri.pathSegments.last;
        if (!name.startsWith('hanbok_')) continue;
        await precacheImage(
          AssetImage('assets/boogi/dress/$name'),
          tester.element(boogi),
        );
      }
      await precacheImage(
        const AssetImage('assets/boogi/outfit_9.png'),
        tester.element(boogi),
      );
    });
    await tester.pumpAndSettle();
    final body = tester.getCenter(boogi);
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(body);
      await tester.pump(const Duration(milliseconds: 100));
      expect(shown(), matches(dressed));
    }
    await tester.pumpAndSettle();
    expect(seen('히히히, 간지러워요!', exact: true), findsOneWidget);
    expect(shown(), matches(dressed));
    for (final pose in ['cheer', 'proud', 'good', 'base']) {
      expect(picture(pose), findsNothing, reason: pose);
    }

    await tester.tapAt(tester.getTopLeft(boogi).translate(80, 50));
    await tester.pump(const Duration(milliseconds: 300));
    expect(seen('네…? 부르셨어요?', exact: true), findsOneWidget);
    expect(shown(), 'dress/hanbok_confused.png');
    await tester.pumpAndSettle();
    expect(picture('confused'), findsNothing);
    expect(shown(), matches(dressed));
  });

  testWidgets('saying "부기야" on the home screen works without a touch', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await prefs.writeBoogi(const BoogiState(ear: true));
    heard
      ..add('오늘 날씨 좋다')
      ..add('부기야 물 한 잔 마셨어');
    await open(tester);
    expect(find.text('"부기야" 하고 불러 보세요'), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }
    expect(heard, isEmpty);
    final saved = await prefs.read();
    expect(saved.health.on(now).water, 1, reason: 'only the call to 부기 acts');
    expect(spoken.last, contains('물 한 잔 기록했어요'));

    heard.add('부기야');
    heard.add('약 먹었어');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(spoken, contains('네! 말씀하세요.'));
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );
  });

  testWidgets('the stage keeps time, changes place and offers the camera', (
    tester,
  ) async {
    await open(tester, clock: () => DateTime(2026, 12, 2, 18, 5));
    expect(find.text('오후 6:05'), findsOneWidget);
    expect(find.text('12월 2일 수요일'), findsWidgets);
    expect(find.text('맑음 8°'), findsOneWidget);
    expect(find.text('약 봉지 찍어서 등록'), findsOneWidget);

    await tap(tester, '남포동 골목');
    expect(find.text('전포 카페거리'), findsOneWidget);
    expect((await YaksonPreferences().read()).boogi.scene, 1);

    await tap(tester, '약 봉지 찍어서 등록');
    expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    await tap(tester, '나중에');

    heard.add('부기야 약 봉지 찍어줘');
    await tap(tester, '부기야');
    expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
  });

  testWidgets('rain falls on the stage and 부기 tells to take an umbrella', (
    tester,
  ) async {
    sky = forecast(61, 9, 11, 7, 90);
    await oneMedicine(minute: 1200);
    await open(tester, clock: () => DateTime(2026, 12, 2, 13));
    expect(weatherAsked.single.queryParameters['latitude'], '35.163');
    expect(find.text('비 9°'), findsOneWidget);
    expect(seen('우산 챙기시고'), findsOneWidget);

    await tester.tap(find.text('비 9°'));
    await tester.pumpAndSettle();
    expect(spoken.last, startsWith('오늘 비, 지금 9도예요.'));

    heard.add('부기야 오늘 날씨 어때');
    await tap(tester, '부기야');
    expect(spoken.last, contains('낮 최고 11도'));

    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '사는 곳 고르기\n부산 부산진구 · 비 9°');
    sky = forecast(0, 10, 13, 5, 0);
    await tap(tester, '해운대구');
    expect((await YaksonPreferences().read()).settings.district, '해운대구');
    expect(weatherAsked.last.queryParameters['latitude'], '35.1631');
    expect(find.text('사는 곳 고르기\n부산 해운대구 · 맑음 10°'), findsOneWidget);

    await tap(tester, '부기가 날씨 알려 주기');
    expect((await YaksonPreferences().read()).settings.weather, isFalse);
    expect(seen('사는 곳 고르기'), findsNothing);
  });

  testWidgets('a hospital visit is registered, reminded and told', (
    tester,
  ) async {
    await oneMedicine();
    await open(tester);
    await tap(tester, '내 약통');
    expect(seen('진료 예약을 적어 두면'), findsOneWidget);
    await tap(tester, '병원 가는 날 등록');
    await tap(tester, '저장');
    expect(find.text('병원 이름을 적어 주세요.'), findsOneWidget);
    expect(find.text('날짜와 시간을 정해 주세요.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, '병원 이름'),
      '동네 내과',
    );
    await tap(tester, '날짜 정하기');
    await tap(tester, '확인');
    await tap(tester, '시간 정하기');
    await tap(tester, '확인');
    expect(find.text('2026년 12월 3일 목요일 오전 10:00'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, '챙길 것 (선택)'),
      '공복으로 가기',
    );
    await tap(tester, '저장');

    final visit = (await YaksonPreferences().read()).book.visits.single;
    expect(visit.at, DateTime(2026, 12, 3, 10));
    expect(visit.memo, '공복으로 가기');
    expect(spoken.last, contains('내일 오전 10:00 동네 내과, 부기가 기억할게요'));
    expect(
      reminders.last
          .where((reminder) => reminder.title.contains('병원'))
          .map((reminder) => reminder.at),
      [DateTime(2026, 12, 2, 19), DateTime(2026, 12, 3, 8)],
    );
    expect(find.text('내일 오전 10:00'), findsOneWidget);

    await tap(tester, '홈');
    heard.add('부기야 병원 언제 가');
    await tap(tester, '부기야');
    expect(spoken.last, '다음 병원은 내일 오전 10:00 동네 내과예요. 공복으로 가기.');

    await tap(tester, '가족 화면');
    expect(find.text('다음 병원 가는 날'), findsOneWidget);
    expect(find.text('동네 내과 · 공복으로 가기'), findsOneWidget);
  });

  testWidgets('the day before a visit 부기 reminds from the afternoon', (
    tester,
  ) async {
    final prefs = await oneMedicine(minute: 1200);
    final book = (await prefs.read()).book;
    await prefs.writeBook(
      book.saveVisit((
        at: DateTime(2026, 12, 3, 10),
        place: '동네 내과',
        memo: '',
      ), now),
    );
    await open(tester, clock: () => DateTime(2026, 12, 2, 15));
    expect(seen('내일 오전 10:00 동네 내과 가는 날이에요'), findsOneWidget);
  });

  testWidgets('a visit later today comes before a missed dose', (tester) async {
    final prefs = await oneMedicine(minute: 420);
    final book = (await prefs.read()).book;
    await prefs.writeBook(
      book.saveVisit((
        at: DateTime(2026, 12, 3, 10),
        place: '동네 내과',
        memo: '',
      ), now),
    );
    await open(tester, clock: () => DateTime(2026, 12, 3, 9, 30));
    expect(seen('오늘 오전 10:00 동네 내과 가는 날이에요'), findsOneWidget);
  });

  testWidgets('choose how 부기 sounds and hear it right away', (tester) async {
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '부기 목소리 고르기\n귀여운 부기');
    await tap(tester, '차분하게');
    expect((await YaksonPreferences().read()).settings.voiceStyle, 'calm');
    expect(spoken.last, contains('저는 부기예요'));
    expect(find.text('Google Cloud 키 넣기'), findsOneWidget);
    expect(find.text('아기 갈매기 (높은 목소리)'), findsNothing);
  });

  testWidgets('with the 부기 AI key, 부기 speaks in a Gemini voice', (
    tester,
  ) async {
    await YaksonPreferences().writeSettings(
      const AppSettings(aiKey: 'test-key', participant: 'BG-TEST01'),
    );
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '부기 목소리 고르기\nAI 목소리 · 어린 부기');
    expect(find.text('부기 AI 목소리 (추천)'), findsOneWidget);
    await tap(tester, '신난 부기');
    var settings = (await YaksonPreferences().read()).settings;
    expect(settings.voice.usesAi, isTrue);
    expect(settings.aiVoice, 'Puck');
    expect(spoken.last, contains('저는 부기예요'));

    await tap(tester, '또박또박');
    settings = (await YaksonPreferences().read()).settings;
    expect(settings.voice.usesAi, isFalse);
    expect(settings.voiceStyle, 'clear');
  });

  testWidgets('every tab lays out with large text on a small screen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 560);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await oneMedicine();
    await YaksonPreferences().writeBoogi(const BoogiState(coins: 500));
    await open(tester, useCurrentView: true);
    for (final tab in ['부기', '건강', '내 약통', '홈']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -400));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tap(tester, '부기');
    await tap(tester, '부기 옷 가게');
    for (var i = 0; i < 12; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('가족 화면'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('부기 keeps phone alarms in step with the medicine book', (
    tester,
  ) async {
    await oneMedicine();
    await open(tester);
    expect(reminders.asked, isTrue);
    final daily = reminders.last.singleWhere((item) => item.daily);
    expect(daily.call, isTrue);
    expect(daily.at, DateTime(2026, 12, 3, 8, 30));
    expect(daily.body, contains('혈압약'));
    expect(
      reminders.last.where((item) => item.title == '부기가 다시 여쭤봐요'),
      hasLength(2),
    );

    await tap(tester, '약 먹었어요');
    await tap(tester, '먹었어요');
    expect(
      reminders.last
          .where((item) => item.title == '부기가 다시 여쭤봐요')
          .map((item) => item.at),
      [DateTime(2026, 12, 3, 9)],
    );

    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '부기 전화로 알림');
    expect(reminders.last.singleWhere((item) => item.daily).call, isFalse);
  });

  testWidgets('a tapped 부기 notification opens the dose question', (
    tester,
  ) async {
    await oneMedicine();
    reminders.launched = true;
    await open(tester);
    expect(find.text('부기의 복약 알림'), findsOneWidget);
  });

  testWidgets('"부기야" voice requests record doses and answer questions', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await open(tester);
    heard.add('부기야 다음 약 뭐야');
    await tap(tester, '부기야');
    expect(spoken.last, contains('다음 약은 오전 8:30 혈압약'));

    heard.add('부기야 약 먹었어');
    await tap(tester, '부기야');
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );
    expect(spoken.last, contains('혈압약 잘 드셨어요'));

    heard.add('물 한 잔 마셨어');
    await tap(tester, '부기야');
    expect((await prefs.read()).health.on(now).water, 1);

    heard.add('노래 불러 줘');
    await tap(tester, '부기야');
    expect(spoken.last, contains('"노래 불러 줘"라고 들었어요'));
  });

  testWidgets('"부기야" mode listens as soon as the app opens', (tester) async {
    final prefs = await oneMedicine();
    heard.add('부기야 약 먹었어');
    await open(tester);
    expect(heard, hasLength(1), reason: 'off by default');
    heard.clear();
    await tester.pumpWidget(const SizedBox());

    await prefs.writeBoogi(const BoogiState(wake: true));
    heard.add('부기야 약 먹었어');
    await open(tester);
    expect(heard, isEmpty);
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    heard.add('물 한 잔 마셨어');
    await tester.pumpAndSettle();
    expect((await prefs.read()).health.on(now).water, 1);
  });

  testWidgets('부기 AI chat sends a safe, short request with the saved key', (
    tester,
  ) async {
    await oneMedicine();
    await YaksonPreferences().writeSettings(
      const AppSettings(aiKey: 'test-key'),
    );
    answer = (request) async => gemini('반가워요! 물 한 잔 드셨어요?');
    await open(tester);
    await tap(tester, '부기');
    await tap(tester, '부기와 대화');
    await tap(tester, '자유롭게 이야기하기');
    await tester.enterText(find.byType(TextField), '심심해');
    await tester.tap(find.byTooltip('보내기'));
    await tester.pumpAndSettle();
    expect(find.text('반가워요! 물 한 잔 드셨어요?'), findsOneWidget);
    expect(spoken.last, '반가워요! 물 한 잔 드셨어요?');

    final request = requests.single;
    expect(request.url.host, 'generativelanguage.googleapis.com');
    expect(
      request.url.path,
      '/v1beta/models/gemini-3.5-flash-lite:generateContent',
    );
    expect(request.headers['x-goog-api-key'], 'test-key');
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    final system = body['systemInstruction']['parts'].single['text'] as String;
    expect(system, contains('119'));
    expect(system, contains('혈압약'));
    expect(system, isNot(contains('0100')));
    expect(body['contents'], [
      {
        'role': 'user',
        'parts': [
          {'text': '심심해'},
        ],
      },
    ]);
  });

  testWidgets(
    'without a key, the shared 부기 AI reads the photo after a notice',
    (tester) async {
      answer = (request) async => gemini(
        jsonEncode({
          'medicines': [
            {
              'name': '혈압약',
              'note': '아침 식후',
              'times': ['아침'],
              'days': 30,
            },
          ],
        }),
      );
      await open(tester);
      await tap(tester, '내 약통');
      await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
      expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
      expect(seen('부기 서버에는 내용이 남지 않아요'), findsOneWidget);
      expect(requests, isEmpty);

      await tap(tester, '쓸게요');
      final settings = (await YaksonPreferences().read()).settings;
      expect(settings.aiAgreed, isTrue);
      expect(settings.participant, startsWith('BG-'));
      await tap(tester, '사진 찍기');
      expect(find.text('읽은 약 확인'), findsOneWidget);
      expect(find.text('혈압약'), findsOneWidget);

      final request = requests.single;
      expect(request.url.host, BoogiAi.sharedHost);
      expect(request.url.path, '/functions/v1/boogi-ai');
      expect(request.headers['apikey'], BoogiAi.sharedKey);
      expect(request.headers['x-boogi-device'], settings.participant);
      expect(request.headers.keys, isNot(contains('x-goog-api-key')));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['model'], BoogiAi.defaultModel);
      expect(body['request']['generationConfig']['responseSchema'], isNotNull);
      await tap(tester, '취소');

      // Asked once: the next time it goes straight on.
      await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
      expect(find.text('부기 AI를 쓸까요?'), findsNothing);
      expect(find.text('처방전이나 약 봉투의 글자가 잘 보이게 찍어 주세요.'), findsOneWidget);
      Navigator.of(tester.element(find.text('사진 찍기'))).pop();
      await tester.pumpAndSettle();

      // Turning it off in settings asks again next time.
      await tap(tester, '설정');
      await tap(tester, '부기 AI 그만 쓰기');
      expect((await YaksonPreferences().read()).settings.aiAgreed, isFalse);
      expect(find.text('부기 AI 그만 쓰기'), findsNothing);
      await tap(tester, '뒤로');
      await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
      expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    },
  );

  testWidgets('when the shared server is down, a family key can go in', (
    tester,
  ) async {
    await YaksonPreferences().writeSettings(
      const AppSettings(aiAgreed: true, participant: 'BG-TEST01'),
    );
    answer = (request) async => http.Response(
      jsonEncode({
        'error': {'status': 'NOT_CONFIGURED'},
      }),
      403,
    );
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
    await tap(tester, '사진 찍기');
    expect(find.text('약 봉지·처방전 사진 읽기는 지금 쓸 수 없어요'), findsOneWidget);

    await tap(tester, '키 넣기');
    expect(find.text('부기 AI 키'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Gemini API 키'),
      'test-key',
    );
    await tap(tester, '저장');
    expect((await YaksonPreferences().read()).settings.aiKey, 'test-key');
  });

  testWidgets('a prescription photo becomes medicines after a check', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await prefs.writeSettings(const AppSettings(aiKey: 'test-key'));
    answer = (request) async => gemini(
      jsonEncode({
        'medicines': [
          {
            'name': '와파린정 2mg',
            'note': '저녁 식후 1정',
            'times': ['18:30'],
            'days': 28,
          },
          {
            'name': '아스피린프로텍트정',
            'note': '아침 식후',
            'times': ['08:00'],
            'days': null,
          },
        ],
      }),
    );
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
    await tap(tester, '사진 찍기');
    expect(find.text('읽은 약 확인'), findsOneWidget);
    expect(find.text('와파린정 2mg'), findsOneWidget);
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    final parts = (body['contents'] as List).single['parts'] as List;
    expect(parts.first['inlineData']['mimeType'], 'image/jpeg');
    expect(body['generationConfig']['responseMimeType'], 'application/json');
    expect(body['generationConfig']['responseSchema'], isNotNull);

    await tap(tester, '선택한 약 등록하기');
    expect(find.text('약사에게 확인해 주세요'), findsOneWidget);
    expect(find.text('피가 잘 멈추지 않을 수 있어요'), findsWidgets);
    await tap(tester, '확인');
    final saved = (await prefs.read()).book.medicines;
    expect(saved.map((item) => item.name), ['와파린정 2mg', '아스피린프로텍트정']);
    expect(saved.first.schedules.single.minute, 18 * 60 + 30);
    expect(saved.first.refill, DateTime(2026, 12, 30));
  });

  testWidgets('the living-lab report hides identity', (tester) async {
    final prefs = await oneMedicine();
    await prefs.writeGuardian(const Guardian('딸', '01000000000'));
    await prefs.writeName('보라님');
    await prefs.writeSettings(const AppSettings(aiKey: 'secret-key'));
    await open(tester);
    await tap(tester, '가족 화면');
    await tap(tester, '리빙랩 리포트 보내기\n이름·전화번호 없이 기록만 보내요');
    final report = jsonDecode(shared.single) as Map<String, dynamic>;
    expect(report['format'], 'boogi-report-v1');
    expect(report['participant'], startsWith('BG-'));
    expect(shared.single, isNot(contains('secret-key')));
    expect(report['boogi']['points'], 0);
    expect(report['nickname'], isNull);
    expect(shared.single, isNot(contains('보라')));
    expect(shared.single, isNot(contains('01000000000')));
    expect((await prefs.read()).settings.participant, report['participant']);
  });
}
