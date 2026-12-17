import 'dart:async';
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
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/ear_keeper.dart';
import 'package:yakson_care/extras_ui.dart';
import 'package:yakson_care/family_care.dart';
import 'package:yakson_care/family_ui.dart';
import 'package:yakson_care/health.dart';
import 'package:yakson_care/main.dart';
import 'package:yakson_care/medicine_group.dart';
import 'package:yakson_care/member.dart';
import 'package:yakson_care/outing.dart';
import 'package:yakson_care/phone_setup.dart';
import 'package:yakson_care/preferences.dart';
import 'package:yakson_care/ranking.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/tokens.dart';

class FakeReminders implements Reminders {
  final plans = <List<Reminder>>[];
  bool asked = false;
  CallLaunch launch = CallLaunch.none;
  int stopped = 0;

  List<Reminder> get last => plans.isEmpty ? const [] : plans.last;

  @override
  Future<void> sync(List<Reminder> plan) async => plans.add(plan);

  @override
  Future<void> requestPermission() async => asked = true;

  @override
  Future<CallLaunch> callLaunch() async => launch;

  @override
  Future<void> stopRinging() async => stopped++;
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

/// A 2x2 JPEG, as the camera gives one (the operator's server takes only
/// JPEG photos).
final jpeg = base64Decode(
  '/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDABALDA4MChAODQ4SERATGCgaGBYWGDEjJR0oOj'
  'M9PDkzODdASFxOQERXRTc4UG1RV19iZ2hnPk1xeXBkeFxlZ2P/2wBDARESEhgVGC8aGi9j'
  'QjhCY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2NjY2'
  'P/wAARCAACAAIDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL'
  '/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0f'
  'AkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1'
  'dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1N'
  'XW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQF'
  'BgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRob'
  'HBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVm'
  'Z2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExc'
  'bHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDpaKKK+KPS'
  'P//Z',
);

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
  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    // The first-launch name screen has its own test; elsewhere it was
    // already answered.
    await YaksonPreferences().writeSettings(const AppSettings(nameAsked: true));
  });

  final spoken = <String>[];
  setUp(spoken.clear);
  var reminders = FakeReminders();
  setUp(() => reminders = FakeReminders());
  final heard = <String>[];
  setUp(heard.clear);
  var ears = FakeEarKeeper();
  setUp(() => ears = FakeEarKeeper());
  var setup = FakePhoneSetup();
  setUp(() => setup = FakePhoneSetup());
  var listened = 0;
  setUp(() => listened = 0);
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
    Locate? locate,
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
        earKeeper: ears,
        phoneSetup: setup,
        listen: (onWords) async {
          listened++;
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
        locate: locate ?? ({bool ask = false}) async => null,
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

  /// The family screen: five quick taps on the coins of 부기's stage. No
  /// other screen has a button to it.
  Future<void> family(WidgetTester tester) async {
    final home = find.widgetWithText(TextButton, '홈');
    if (home.evaluate().isNotEmpty) {
      await tester.tap(home);
      await tester.pumpAndSettle();
    }
    final coins = find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트'));
    for (var i = 0; i < 5; i++) {
      await tester.tap(coins);
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('· 가족 화면'), findsOneWidget);
  }

  /// "부기야" by hand: 부기's stage has no button for it, the screens past it
  /// do. 부기 answers back on the stage.
  Future<void> voice(WidgetTester tester) async {
    if (find.widgetWithText(TextButton, '홈').evaluate().isEmpty) {
      await tap(tester, '내 약통');
    }
    await tap(tester, '부기야');
  }

  /// The coins on 부기's stage open today's quests and the ranking.
  Future<void> coinPage(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트')));
    // One tap waits a moment: five quick ones open the family screen.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  /// Registering by hand: the pillbox's photo button, then typing instead.
  Future<void> typeMedicine(WidgetTester tester) async {
    await tap(tester, '내 약통');
    await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
    await tap(tester, '사진 없이 직접 입력하기');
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
    // The first screen is 부기 alone; today's medicines are a page away and
    // the family screen is behind the pillbox.
    expect(find.text('밥 주기'), findsOneWidget);
    expect(find.text('가족 화면'), findsNothing);
    expect(find.text('내 약통'), findsOneWidget);
    expect(find.text('등록한 약이 없어요'), findsNothing);
    await tap(tester, '오늘 약');
    expect(find.text('등록한 약이 없어요'), findsOneWidget);
    expect(find.text('약 등록하기'), findsOneWidget);
    await reveal(tester, find.text('보호자 번호 등록'));
    expect(find.text('보호자 번호 등록'), findsOneWidget);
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
    await tap(tester, '뒤로');
    expect(find.text('밥 주기'), findsOneWidget);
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
    await tap(tester, '오늘 약');
    await tap(tester, '보호자 번호 등록');
    final number = find.byType(TextFormField).last;
    await tester.enterText(number, '119');
    await tap(tester, '가족 연결 저장');
    expect(find.text('전화번호를 확인해 주세요.'), findsOneWidget);

    await tester.enterText(number, '010-0000-0000');
    await tap(tester, '가족 연결 저장');
    await tap(tester, '딸에게 전화');
    expect(calls, ['01000000000']);

    await tap(tester, '뒤로');
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '연결한 가족 바꾸기');
    await tester.enterText(find.byType(TextFormField).first, '아들');
    await tester.enterText(find.byType(TextFormField).last, '010-0000-0001');
    await tap(tester, '가족 연결 저장');
    await tester.pumpWidget(const SizedBox.shrink());
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    await tap(tester, '오늘 약');
    await tap(tester, '아들에게 전화');
    expect(calls, ['01000000000', '01000000001']);

    await tap(tester, '뒤로');
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '연결한 가족 바꾸기');
    await tap(tester, '연결 끊기');
    await tap(tester, '뒤로');
    await tap(tester, '홈');
    await tap(tester, '오늘 약');
    await reveal(tester, find.text('보호자 번호 등록'));
    expect(find.text('보호자 번호 등록'), findsOneWidget);
  });

  testWidgets('registration forms write the schedule to the home screen', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, '오늘 약');
    await tap(tester, '약 등록하기');
    // Registering starts from a photo; typing is the way around it.
    expect(find.text('사진 찍기'), findsOneWidget);
    await tap(tester, '사진 없이 직접 입력하기');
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
    expect(find.text('약 2개'), findsOneWidget);
    await tap(tester, '일부만 먹었어요');
    expect(find.text('먹은 약을 골라 주세요'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    final one = find.descendant(of: dialog, matching: find.text('예시 가'));
    await tester.ensureVisible(one);
    await tester.tap(one);
    await tester.pumpAndSettle();
    await tap(tester, '고른 약 먹었어요');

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
      expect(await legacy.getString(DataSection.name.key), '보라님');
      await tap(tester, '오늘 약');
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

    // The phone's words are at their largest, so 부기 first asks which size
    // reads best and suggests the largest the app has.
    expect(find.text('글씨 크기를 골라 주세요'), findsOneWidget);
    await tester.tap(find.text('이 크기로 할게요'));
    await tester.pumpAndSettle();
    expect(
      MediaQuery.textScalerOf(tester.element(find.text('내 약통').first)),
      const TextScaler.linear(1.3),
    );

    await tap(tester, '오늘 약');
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
      await tap(tester, '내 약통');
      await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
      await tap(tester, '사진 없이 직접 입력하기');
      await tester.enterText(find.byType(TextFormField).first, '사진 약');
      await tap(tester, '복용 시간 추가');
      await tap(tester, '확인');
      await tap(tester, '사진 찍기');
      expect(find.byType(MedicinePhoto), findsOneWidget);
      expect(find.text('다시 찍기'), findsOneWidget);
      await tap(tester, '약 저장');

      final saved = await MedicinePhotos().read();
      expect(saved.values.single, png);

      await tap(tester, '홈');
      await tap(tester, '약 먹었어요');
      final dialog = find.byType(AlertDialog);
      expect(
        find.descendant(of: dialog, matching: find.byType(MedicinePhoto)),
        findsOneWidget,
      );
      final taken = find.descendant(
        of: dialog,
        matching: find.text('먹었어요\n코인 10개'),
      );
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
    await family(tester);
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
    await tap(tester, '먹었어요\n코인 10개');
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
    await tap(tester, '오늘 약');
    await tap(tester, '도와주세요\n119 전화');
    expect(
      cared,
      isEmpty,
      reason: 'nothing is sent before the family turns it on',
    );
    await tap(tester, '뒤로');

    await family(tester);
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
    await tap(tester, '오늘 약');
    await tap(tester, '도와주세요\n119 전화');
    expect(calls, ['119', '119']);
    final help = jsonDecode(cared.single.body) as Map<String, dynamic>;
    expect(help['title'], '할머니께서 도와주세요를 누르셨어요');
    expect(help['priority'], 5);
    await tap(tester, '뒤로');

    cared.clear();
    heard.add('부기야 가슴이 아파');
    await voice(tester);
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

    await family(tester);
    await tap(tester, '안심 알림 설정');
    await tap(tester, '안심 알림 끄기');
    expect(await CareLink.read(), isNull);
    expect(cared.last.url.path, '/rest/v1/rpc/boogi_care_unlink');
  });

  testWidgets('taking a dose pays coins and 부기 praises aloud', (tester) async {
    final prefs = await oneMedicine();
    await open(tester);
    // Opening the app pays the day's attendance straight away.
    final attended = Mission.attendance.coins;
    Finder coins(int count) => find.bySemanticsLabel('코인 $count개. 오늘의 퀘스트와 순위');
    expect(coins(attended), findsOneWidget);

    await tap(tester, '약 먹었어요');
    expect(find.text('기억이 안 나요'), findsOneWidget);
    await tap(tester, '먹었어요\n코인 10개');

    final saved = await prefs.read();
    expect(saved.book.onDay(now).single.status(now), DoseStatus.taken);
    final paid = attended + BoogiState.dosePay + Mission.allDoses.coins;
    expect(saved.boogi.coins, paid);
    expect(saved.boogi.claimedToday(Mission.allDoses, now), isTrue);
    expect(coins(paid), findsOneWidget);
    expect(spoken.last, contains('혈압약 잘 드셨어요'));
    expect(seen('오늘 약을 모두 드셨어요'), findsOneWidget);

    // The coins open today's quests and where the person stands.
    await tester.tap(coins(paid));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('코인 $paid개'), findsOneWidget);
    expect(find.text('오늘의 퀘스트'), findsOneWidget);
    expect(find.text('아직 순위에 참여하지 않았어요'), findsOneWidget);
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
    expect(saved.boogi.coins, Mission.attendance.coins);
    await family(tester);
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
    expect(
      reminders.last.where(
        (item) => item.title == '부기가 다시 전화했어요' && item.at.day == 2,
      ),
      [
        isA<Reminder>().having(
          (item) => item.at,
          'at',
          DateTime(2026, 12, 2, 10, 10),
        ),
      ],
    );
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
    await tap(tester, '먹었어요\n코인 10개');
    expect(find.text('부기의 복약 알림'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기의 복약 알림'), findsNothing);
  });

  testWidgets('부기 checks attendance, petting and feeding by itself', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await prefs.writeBoogi(const BoogiState(coins: 65));
    await open(tester);
    // Attendance is paid on opening; nobody has to find the button.
    expect(seen('출석 코인 ${Mission.attendance.coins}개를 드렸어요'), findsOneWidget);

    // Touching and feeding 부기 on the first screen check their quests.
    await tester.tap(find.bySemanticsLabel(RegExp('^부기. 옆으로')));
    await tester.pumpAndSettle();
    await tap(tester, '밥 주기');
    var saved = (await prefs.read()).boogi;
    expect(saved.claimedToday(Mission.pet, now), isTrue);
    expect(saved.claimedToday(Mission.feed, now), isTrue);
    const paid =
        65 +
        // Attendance, petting and feeding each pay once a day.
        10 +
        5 +
        5;
    expect(
      Mission.attendance.coins + Mission.pet.coins + Mission.feed.coins,
      20,
    );
    expect(saved.coins, paid);

    await tap(tester, '부기');
    await reveal(tester, find.text('오늘 부기 돌보기'));
    expect(find.text('완료'), findsNWidgets(3), reason: 'all three done');
    expect(find.text('3D 부기'), findsNothing);
    expect(find.text('쓰다듬기\n오늘 0/5'), findsNothing);

    await tap(tester, '부기 옷 가게');
    await tap(tester, '한복 사기');
    expect(find.text('입는 중'), findsOneWidget);
    saved = (await prefs.read()).boogi;
    expect(saved.outfit, 'hanbok');
    expect(saved.coins, paid - 60);
  });

  testWidgets('the online ranking asks first, then shows my place', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await prefs.writeBoogi(const BoogiState().rewardDose('a/2026-12-02', now));
    // An old nickname is no longer used: the ranking shows her name.
    await prefs.writeSettings(
      const AppSettings(nameAsked: true, nickname: '해운대 부기'),
    );
    await prefs.writeName('김순자');
    await open(tester);
    await tap(tester, '부기');
    await tap(tester, '순위 보기');
    expect(find.text('아직 순위에 참여하지 않았어요'), findsOneWidget);
    expect(ranked.where((r) => r.url.path.endsWith('boogi_submit')), isEmpty);

    await tap(tester, '순위에 참여하기');
    expect(find.text('온라인 순위에 참여할까요?'), findsOneWidget);
    expect(seen('순위표에 성함(김순자)'), findsOneWidget);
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
      'nickname': '김순자',
      'points': 10,
      'level': 1,
    });

    final submit = ranked.lastWhere((r) => r.url.path.endsWith('boogi_submit'));
    expect(submit.url.host, RankingServer.host);
    expect(submit.headers['apikey'], RankingServer.publishableKey);
    final body = jsonDecode(submit.body) as Map<String, dynamic>;
    expect(body['p_participant'], saved.participant);
    expect(body['p_nickname'], '김순자');
    expect(body['p_week_start'], '2026-11-30');
    expect(
      body['p_week_points'],
      BoogiState.dosePay + Mission.attendance.coins,
    );
    expect(body.keys, isNot(contains('p_name')));
    expect(submit.body, isNot(contains('01000000000')));

    await tap(tester, '전체');
    await tap(tester, '이번 주');
    expect(find.text('나는 2명 중 2등이에요!'), findsOneWidget);
    expect(find.text('김순자 (나)'), findsOneWidget);
    expect(find.textContaining('BG-'), findsNothing);
    expect(find.text('광안리 할매'), findsOneWidget);
  });

  testWidgets('daily missions are done from the mission list and pay coins', (
    tester,
  ) async {
    final prefs = YaksonPreferences();
    await open(tester);
    await tap(tester, '부기');
    await reveal(tester, seen('오늘 0/6컵', exact: true));
    expect(seen('오늘 0/6컵', exact: true), findsOneWidget);
    expect(seen('오늘 0/30분', exact: true), findsOneWidget);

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
    // Months turn with big buttons, never past this month.
    await tap(tester, '지난달');
    expect(find.text('11월 복약 달력'), findsOneWidget);
    await tap(tester, '다음달');
    expect(find.text('12월 복약 달력'), findsOneWidget);
    final next = tester.widget<YaksonButton>(
      find.ancestor(of: find.text('다음달'), matching: find.byType(YaksonButton)),
    );
    expect(next.onPressed, isNull);
    // A day shows what was taken on it.
    await tester.tap(find.bySemanticsLabel(RegExp(r'^12월 1일, ')));
    await tester.pumpAndSettle();
    expect(find.text('12월 1일 화요일'), findsOneWidget);
    expect(find.text('이날은 먹을 약이 없었어요.'), findsOneWidget);
    await tap(tester, '닫기');
    for (var cup = 0; cup < 6; cup++) {
      final plus = find.byTooltip('물 늘리기');
      await reveal(tester, plus);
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
    // The attendance thanks shows only for a moment in front of the dose.
    expect(seen('출석 코인 ${Mission.attendance.coins}개를 드렸어요'), findsOneWidget);
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    expect(seen('출석 코인'), findsNothing);
    expect(seen('혈압약 드실 시간이에요'), findsOneWidget);

    // Touch needs the picture's real size, so let it finish loading, and
    // aim at where 부기 has walked to.
    final boogi = find.descendant(
      of: find.bySemanticsLabel(RegExp('^부기. 옆으로')),
      matching: find.byType(Image),
    );
    await tester.runAsync(() async {
      final picture = boogi.evaluate().first;
      await precacheImage((picture.widget as Image).image, picture);
    });
    await tester.pumpAndSettle();
    final body = tester.getRect(boogi.first);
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
    expect(
      (await prefs.read()).boogi.coins,
      15 + Mission.attendance.coins + Mission.pet.coins + Mission.feed.coins,
      reason: 'meals are free and each quest pays once',
    );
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
    await family(tester);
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
    // 부기 listens without a "call me" sign: dialects vary too much for it
    // to promise anything.
    expect(find.textContaining('하고 불러 보세요'), findsNothing);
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
    expect(spoken, contains('네, 부기예요!'));
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );
  });

  /// Lets "부기야" listening hear everything in [heard].
  Future<void> hearAll(WidgetTester tester) async {
    for (var i = 0; i < 12 && heard.isNotEmpty; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(heard, isEmpty);
  }

  testWidgets('"부기야" answers and spoken water and walks fill the missions', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    heard
      ..add('부기야')
      ..add('산책 왔어');
    await open(tester);
    await hearAll(tester);
    expect(spoken, contains('네, 부기예요!'));
    expect((await prefs.read()).health.on(now).walk, 10);

    heard.add('부기야 걷고 있어');
    await hearAll(tester);
    heard.add('부기야 10분 더 걸었어');
    await hearAll(tester);
    var saved = await prefs.read();
    expect(saved.health.on(now).walk, 30);
    expect(saved.boogi.claimed, contains(Mission.walk));
    expect(spoken.last, contains('미션 성공'));

    heard.add('부기야 물 먹었어');
    await hearAll(tester);
    heard.add('부기야 물 다섯 잔 마셨어');
    await hearAll(tester);
    saved = await prefs.read();
    expect(saved.health.on(now).water, 6);
    expect(saved.boogi.claimed, contains(Mission.water));
  });

  testWidgets('the first greeting is read once, also when the thanks go', (
    tester,
  ) async {
    await open(tester, clock: () => DateTime(2026, 12, 2, 18, 5));
    expect(spoken, hasLength(1));
    expect(spoken.single, startsWith('오늘도 와 주셨네요!'));
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    expect(find.textContaining('오늘도 와 주셨네요'), findsNothing);
    expect(spoken, hasLength(1), reason: 'the line left is the one just read');
  });

  testWidgets('부기 hears "부기야" by itself, without the beeping recognizer', (
    tester,
  ) async {
    ears = FakeEarKeeper(hears: true);
    final prefs = await oneMedicine();
    await open(tester);
    expect(ears.starts, greaterThan(0));
    await tester.pump(const Duration(seconds: 5));
    expect(
      listened,
      0,
      reason: 'the speech recognizer is not used over and over',
    );
    spoken.clear();

    // Talk that does not call 부기 is let go.
    ears.hear('오늘 날씨 좋다');
    await tester.pumpAndSettle();
    expect(spoken, isEmpty);

    // "부기야", as the Korean model writes it; then the request.
    ears.hear('붓기야');
    await tester.pumpAndSettle();
    expect(spoken, ['네, 부기예요!']);
    expect(ears.quiets, containsAllInOrder([true, false]));
    expect(find.byType(VoiceSheet), findsOneWidget);
    ears.hear('산책 왔어');
    await tester.pumpAndSettle();
    expect(find.byType(VoiceSheet), findsNothing);
    expect((await prefs.read()).health.on(now).walk, 10);

    ears.hear('부기야 물 먹었어');
    await tester.pumpAndSettle();
    expect((await prefs.read()).health.on(now).water, 1);
    expect(listened, 0);
  });

  testWidgets('in the background "부기야" is still heard', (tester) async {
    ears = FakeEarKeeper(hears: true);
    final prefs = await oneMedicine();
    await open(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    spoken.clear();

    ears.hear('부기야');
    await tester.pumpAndSettle();
    expect(spoken, ['네, 부기예요!']);
    ears.hear('물 먹었어');
    await tester.pumpAndSettle();
    expect((await prefs.read()).health.on(now).water, 1);

    ears.hear('부기야 약 먹었어');
    await tester.pumpAndSettle();
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );

    // What needs the screen waits for the app to be opened.
    ears.hear('부기야 오늘 약 보여 줘');
    await tester.pumpAndSettle();
    expect(spoken.last, '알겠어요. 휴대폰에서 부기를 열면 바로 해 드릴게요.');
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(spoken, contains('오늘 드실 약을 보여 드릴게요.'));

    // "그만 듣기" on the notification turns listening off.
    ears.stopped!();
    await tester.pumpAndSettle();
    expect((await prefs.read()).boogi.ear, isFalse);
  });

  testWidgets('부기 asks to fetch its ear over mobile data', (tester) async {
    ears = FakeEarKeeper(hears: true)..answer = EarStart.wifi;
    await open(tester);
    expect(find.text('부기 귀를 받을까요?'), findsOneWidget);
    ears.answer = EarStart.started;
    await tap(tester, '지금 받기');
    expect(ears.usedData, isTrue);
    ears.state!('fetching', .1);
    await tester.pumpAndSettle();
    expect(seen('부기 귀를 받고 있어요'), findsOneWidget);
    ears.state!('listening', null);
    await tester.pumpAndSettle();
    expect(seen('이제 "부기야" 하고 부르면'), findsOneWidget);
  });

  testWidgets('"부기야" heard with the app closed is answered on opening', (
    tester,
  ) async {
    ears = FakeEarKeeper(hears: true)..launched = '부기야 물 한 잔 마셨어';
    final prefs = await oneMedicine();
    await open(tester);
    await tester.pumpAndSettle();
    expect((await prefs.read()).health.on(now).water, 1);
    expect(ears.launched, isNull);
  });

  testWidgets('a new phone is set up with one button, once', (tester) async {
    setup.now = const SetupState(
      mic: false,
      notifications: false,
      exactAlarms: false,
      fullScreen: false,
      battery: false,
    );
    final prefs = YaksonPreferences();
    await open(tester);
    expect(find.text('부기 준비하기'), findsOneWidget);
    await tap(tester, '준비 시작');
    // Each settings page is opened a moment after its words show.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 4));
    }
    await tester.pumpAndSettle();
    expect(setup.asked, ['basics', 'battery', 'exactAlarms', 'fullScreen']);
    expect(find.textContaining('준비가 끝났어요!'), findsOneWidget);
    await tap(tester, '확인');
    expect(find.text('부기 준비하기'), findsNothing);
    expect((await prefs.read()).settings.prepared, isTrue);

    // Not offered by itself again, but there in the settings.
    await open(tester);
    expect(find.text('부기 준비하기'), findsNothing);
    setup.now = const SetupState(battery: false);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await reveal(tester, find.text('부기 준비하기 (권한 확인)'));
    await tap(tester, '부기 준비하기 (권한 확인)');
    expect(find.text('부기 준비하기'), findsOneWidget);
    await tap(tester, '준비 시작');
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(setup.asked.last, 'battery');
    await tap(tester, '확인');
  });

  testWidgets('a phone that allows everything skips the setup', (tester) async {
    setup.now = const SetupState();
    final prefs = YaksonPreferences();
    await open(tester);
    expect(find.text('부기 준비하기'), findsNothing);
    expect((await prefs.read()).settings.prepared, isTrue);
  });

  testWidgets('seven taps on the clock or the weather open the settings', (
    tester,
  ) async {
    sky = forecast(0, 3, 6, 1, 0);
    await open(tester, clock: () => DateTime(2026, 12, 2, 18, 5));
    final clock = find.text('오후 6:05');
    // An unhurried pace still counts, and the countdown shows what is left.
    for (var i = 0; i < 6; i++) {
      await tester.tap(clock);
      await tester.pump(const Duration(milliseconds: 900));
    }
    expect(find.text('설정까지 1번 더'), findsOneWidget);
    expect(find.text('설정'), findsNothing);
    await tester.tap(clock);
    await tester.pumpAndSettle();
    expect(find.text('설정'), findsOneWidget);
    await tap(tester, '뒤로');

    // A pause starts over, and the countdown goes away.
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('설정까지'), findsNothing);

    // The weather counts too; 부기 reads it out once, not on every tap.
    final weather = find.text('맑음 3°');
    final said = spoken.length;
    for (var i = 0; i < 3; i++) {
      await tester.tap(weather);
      await tester.pump(const Duration(milliseconds: 300));
    }
    for (var i = 0; i < 4; i++) {
      await tester.tap(clock);
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.pumpAndSettle();
    expect(find.text('설정'), findsOneWidget);
    expect(spoken.length - said, 1);
  });

  testWidgets('the first start asks the name and whether to send it', (
    tester,
  ) async {
    await YaksonPreferences().writeSettings(const AppSettings());
    await open(tester);
    expect(find.text('성함을 알려 주세요'), findsOneWidget);
    await tester.tap(find.text('동의하고 시작'));
    await tester.pumpAndSettle();
    expect(find.text('성함을 적어 주세요.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '김순자');
    await tester.tap(find.text('동의하고 시작'));
    await tester.pumpAndSettle();
    expect(find.text('성함을 알려 주세요'), findsNothing);
    final saved = await YaksonPreferences().read();
    expect(saved.name, '김순자');
    expect(saved.settings.nameAsked, isTrue);
    expect(saved.settings.shareMember, isTrue);
    // The same agreement covers her medicine care, asked about once only.
    expect(saved.settings.shareCare, isTrue);
    expect(saved.settings.careAsked, isTrue);
    expect(saved.settings.participant, startsWith('BG-'));
    final sync = ranked.lastWhere(
      (request) => request.url.path.endsWith('boogi_member_sync'),
    );
    final body = jsonDecode(sync.body) as Map<String, dynamic>;
    expect(body['p_participant'], saved.settings.participant);
    final member = body['p_member'] as Map<String, dynamic>;
    expect(member['name'], '김순자');
    expect(member['familyPhone'], isNull);
    expect(member.keys, isNot(contains('medicines')));
    // The same agreement puts her name on 부기's ranking.
    expect(saved.settings.ranking, isTrue);
    final rank = ranked.lastWhere(
      (request) => request.url.path.endsWith('boogi_submit'),
    );
    expect(
      (jsonDecode(rank.body) as Map<String, dynamic>)['p_nickname'],
      '김순자',
    );

    // Asked once only.
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester);
    expect(find.text('성함을 알려 주세요'), findsNothing);

    // Stopping deletes the row on the server.
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    expect(
      find.text(
        '운영 기관에 이름·코인·연결한 가족과 약 챙김 기록(약 드신 기록·부기 전화·사진)을 '
        '보내고 있어요.',
      ),
      findsOneWidget,
    );
    await tap(tester, '운영 기관에 그만 보내기');
    expect(
      ranked.where(
        (request) => request.url.path.endsWith('boogi_member_leave'),
      ),
      hasLength(1),
    );
    final stopped = (await YaksonPreferences().read()).settings;
    expect(stopped.shareMember, isFalse);
    expect(stopped.shareCare, isFalse);
    // The list is built as it scrolls: back up to the sharing card.
    await top(tester);
    await reveal(tester, find.text('운영 기관에 보내지 않아요(이 휴대폰에만 있어요).'));
    expect(find.text('운영 기관에 보내지 않아요(이 휴대폰에만 있어요).'), findsOneWidget);
    expect(find.text('약 챙김 기록도 보내기'), findsNothing);
  });

  testWidgets('a name kept on the phone is never sent', (tester) async {
    await YaksonPreferences().writeSettings(const AppSettings());
    await open(tester);
    await tester.enterText(find.byType(TextFormField), '박말순');
    await tester.tap(find.text('보내지 않고 시작'));
    await tester.pumpAndSettle();
    final saved = await YaksonPreferences().read();
    expect(saved.name, '박말순');
    expect(saved.settings.shareMember, isFalse);
    expect(saved.settings.ranking, isFalse);
    expect(
      ranked.where(
        (request) =>
            request.url.path.contains('boogi_member') ||
            request.url.path.endsWith('boogi_submit'),
      ),
      isEmpty,
    );
  });

  testWidgets('someone already sending her name is asked once about her '
      'care, and the operator then gets her doses, calls and photos', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await prefs.writeSettings(
      const AppSettings(
        nameAsked: true,
        prepared: true,
        shareMember: true,
        participant: 'BG-TEST01',
        rankSecret: 'abcdefghijklmnopqrstuvwxyz012345',
      ),
    );
    await prefs.writeName('김순자');
    // The phone does not let 부기's call fill a locked screen.
    setup.now = const SetupState(fullScreen: false);
    var time = now;
    await open(tester, clock: () => time, pick: (_) async => jpeg);
    expect(find.text('약 챙김 기록도 보낼까요?'), findsOneWidget);
    expect(seen('약을 등록할 때 찍은 약봉투 사진을 보내도 될까요?'), findsOneWidget);
    await tap(tester, '네, 보낼게요');
    final agreed = (await prefs.read()).settings;
    expect(agreed.shareCare, isTrue);
    expect(agreed.careAsked, isTrue);

    // She takes the medicine with a photo.
    time = now.add(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    await tap(tester, '약 먹었어요');
    await tap(tester, '사진 찍고 먹었어요\n약 사진으로 인증하면 코인 ${BoogiState.photoPay}개');
    time = time.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();

    final care =
        (jsonDecode(
                  ranked
                      .lastWhere(
                        (request) =>
                            request.url.path.endsWith('boogi_member_care_sync'),
                      )
                      .body,
                )
                as Map<String, dynamic>)['p_care']
            as Map<String, dynamic>;
    expect(care['day'], '2026-12-02');
    expect(care['setup'], {
      'notifications': true,
      'exactAlarms': true,
      'fullScreen': false,
      'battery': true,
    });
    expect(care['today'], {'total': 1, 'taken': 1, 'missed': 0, 'unsure': 0});
    final dose = (care['doses'] as List).single as Map<String, dynamic>;
    expect(dose['medicine'], '혈압약');
    expect(dose['due'], '2026-12-02T08:30:00');
    expect(dose['status'], 'taken');
    expect(dose['proof'], isTrue);
    final photo =
        jsonDecode(
              ranked
                  .singleWhere(
                    (request) =>
                        request.url.path.endsWith('boogi_member_photo_put'),
                  )
                  .body,
            )
            as Map<String, dynamic>;
    expect(photo['p_participant'], 'BG-TEST01');
    expect(photo['p_due'], '2026-12-02T08:30:00');
    expect(base64Decode(photo['p_photo'] as String), jpeg);

    // A photo goes once, even after more refreshes.
    time = time.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 16));
    expect(
      ranked.where(
        (request) => request.url.path.endsWith('boogi_member_photo_put'),
      ),
      hasLength(1),
    );

    // Asked once only.
    await tester.pumpWidget(const SizedBox.shrink());
    await open(tester, clock: () => time);
    expect(find.text('약 챙김 기록도 보낼까요?'), findsNothing);

    // The care records can stop on their own; her name still goes.
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '약 챙김 기록은 그만 보내기');
    expect(
      ranked.where(
        (request) => request.url.path.endsWith('boogi_member_care_leave'),
      ),
      hasLength(1),
    );
    final stopped = (await prefs.read()).settings;
    expect(stopped.shareCare, isFalse);
    expect(stopped.shareMember, isTrue);
    expect(
      find.text('운영 기관에 이름·코인·연결한 가족을 보내고 있어요. 약 챙김 기록과 사진은 보내지 않아요.'),
      findsOneWidget,
    );
    expect(find.text('약 챙김 기록도 보내기'), findsOneWidget);
  });

  testWidgets('the 약봉투 photo she registers medicines from reaches the '
      'operator with her care records', (tester) async {
    final prefs = YaksonPreferences();
    await prefs.writeSettings(
      const AppSettings(
        nameAsked: true,
        prepared: true,
        aiKey: 'test-key',
        shareMember: true,
        shareCare: true,
        careAsked: true,
        participant: 'BG-TEST01',
        rankSecret: 'abcdefghijklmnopqrstuvwxyz012345',
      ),
    );
    await prefs.writeName('김순자');
    answer = (request) async => gemini(
      jsonEncode({
        'medicines': [
          {
            'name': '노바스크정 5mg',
            'note': '아침 식후 1정',
            'times': ['08:00'],
            'days': 28,
          },
          {
            'name': '가스모틴정',
            'note': '아침 식후',
            'times': ['08:00'],
            'days': 28,
          },
        ],
      }),
    );
    var time = now;
    await open(tester, clock: () => time, pick: (_) async => jpeg);
    await tap(tester, '내 약통');
    await tap(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
    await tap(tester, '사진 찍기');
    await tap(tester, '선택한 약 등록하기');
    if (find.text('확인').evaluate().isNotEmpty) await tap(tester, '확인');
    time = time.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();

    final puts = ranked.where(
      (request) => request.url.path.endsWith('boogi_member_envelope_put'),
    );
    final bag = jsonDecode(puts.single.body) as Map<String, dynamic>;
    expect(bag['p_participant'], 'BG-TEST01');
    expect(bag['p_taken'], '2026-12-02T08:30:00');
    expect(bag['p_names'], ['노바스크정 5mg', '가스모틴정']);
    expect(base64Decode(bag['p_photo'] as String), jpeg);
    expect(await CareStore().envelopes(), isEmpty);

    // Sent once.
    time = time.add(const Duration(minutes: 5));
    await tester.pump(const Duration(seconds: 16));
    expect(
      ranked.where(
        (request) => request.url.path.endsWith('boogi_member_envelope_put'),
      ),
      hasLength(1),
    );
  });

  testWidgets('saying no to the care question sends no care records', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await prefs.writeSettings(
      const AppSettings(
        nameAsked: true,
        shareMember: true,
        participant: 'BG-TEST01',
        rankSecret: 'abcdefghijklmnopqrstuvwxyz012345',
      ),
    );
    await prefs.writeName('김순자');
    await open(tester);
    await tap(tester, '보내지 않을래요');
    expect((await prefs.read()).settings.careAsked, isTrue);
    await tester.pump(const Duration(seconds: 16));
    expect(
      ranked.where(
        (request) =>
            request.url.path.contains('boogi_member_care') ||
            request.url.path.contains('boogi_member_photo'),
      ),
      isEmpty,
    );
    expect(
      ranked.where((request) => request.url.path.endsWith('boogi_member_sync')),
      isNotEmpty,
    );
  });

  testWidgets('what she does with 부기\'s call is kept for the operator', (
    tester,
  ) async {
    await oneMedicine();
    reminders.launch = CallLaunch.ringing;
    await open(tester);
    expect(find.text('부기에게서 전화가 왔어요'), findsOneWidget);
    await tap(tester, '나중에');
    final log = await CareStore().alarms();
    expect([for (final event in log.events) event.kind], ['ring', 'later']);
    expect(log.events.first.phone, isTrue);
    expect(log.events.first.due, DateTime(2026, 12, 2, 8, 30));
    expect(log.events.last.phone, isFalse);
  });

  testWidgets('five quick coin taps open the family screen to match one '
      'family member', (tester) async {
    await YaksonPreferences().writeSettings(
      const AppSettings(
        nameAsked: true,
        shareMember: true,
        careAsked: true,
        participant: 'BG-TEST01',
        rankSecret: 'abcdefghijklmnopqrstuvwxyz012345',
      ),
    );
    await YaksonPreferences().writeName('김순자');
    var time = now;
    await open(tester, clock: () => time);
    final coins = find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트'));

    // One tap still opens the coins.
    await tester.tap(coins);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('오늘의 퀘스트'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    for (var i = 0; i < 5; i++) {
      await tester.tap(coins);
      await tester.pump(const Duration(milliseconds: 150));
    }
    await tester.pumpAndSettle();
    expect(find.text('김순자 · 가족 화면'), findsOneWidget);
    expect(find.text('오늘의 퀘스트'), findsNothing);
    expect(find.text('연결한 가족 (1:1)'), findsOneWidget);
    await tap(tester, '가족 연결하기');
    await tester.tap(find.widgetWithText(ChoiceChip, '아들'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, '가족 이름 (선택)'),
      '김민수',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '전화번호'),
      '010-1234-5678',
    );
    await tap(tester, '가족 연결 저장');
    expect(find.text('아들 김민수 · 010-1234-5678'), findsOneWidget);
    expect(find.text('연결한 가족 바꾸기'), findsOneWidget);
    final saved = await YaksonPreferences().read();
    expect(saved.guardian?.label, '아들');
    expect(saved.guardian?.name, '김민수');

    // The operator sees the same pair on the next refresh.
    time = time.add(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 16));
    final member =
        (jsonDecode(
                  ranked
                      .lastWhere(
                        (request) =>
                            request.url.path.endsWith('boogi_member_sync'),
                      )
                      .body,
                )
                as Map<String, dynamic>)['p_member']
            as Map<String, dynamic>;
    expect(member['name'], '김순자');
    expect(member['familyRelation'], '아들');
    expect(member['familyName'], '김민수');
    expect(member['familyPhone'], '01012345678');

    // The phone's back key leads back to 부기's stage, and the pillbox has
    // no button to the family screen any more.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('김순자 · 가족 화면'), findsNothing);
    expect(find.text('밥 주기'), findsOneWidget);
    await tap(tester, '내 약통');
    expect(find.text('가족 화면'), findsNothing);
    expect(find.text('어르신 화면'), findsNothing);
  });

  testWidgets('the ear check shows what was heard and why it stopped', (
    tester,
  ) async {
    ears = FakeEarKeeper(hears: true)
      ..checked = const EarCheck(
        phone: 'samsung SM-S921N',
        android: 34,
        supported: true,
        mic: true,
        notifications: false,
        model: true,
        modelBytes: 10,
        modelTotal: 10,
        running: true,
        state: 'listening',
        heard: '부기야 약 먹었어',
        heardAgo: 3,
        segments: 2,
        level: .2,
      );
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await reveal(tester, find.text('부기 귀 점검'));
    await tap(tester, '부기 귀 점검');
    expect(find.text('듣고 있어요'), findsOneWidget);
    expect(find.textContaining('"부기야 약 먹었어" (3초 전)'), findsOneWidget);
    expect(find.textContaining('알림 줄에 "부기가 듣고 있어요"가 안 보여요'), findsOneWidget);
    await tap(tester, '알림 켜기');
    expect(ears.settingsOpened, 1);
    ears.checked = const EarCheck(
      supported: true,
      mic: true,
      notifications: true,
      state: 'failed',
      problem: 'engine: boom',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.textContaining('문제: engine: boom'), findsOneWidget);
    await tap(tester, '다시 켜기');
    expect(ears.starts, greaterThan(1));
    await tap(tester, '닫기');
  });

  testWidgets('the speech model waits for Wi-Fi unless data is chosen', (
    tester,
  ) async {
    ears = FakeEarKeeper(hears: true)..answer = EarStart.wifi;
    await open(tester);
    // On mobile data 부기 asks first, once each time the app is opened.
    expect(find.text('부기 귀를 받을까요?'), findsOneWidget);
    await tap(tester, '와이파이에서');
    expect(ears.usedData, isFalse);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await reveal(tester, find.textContaining('와이파이에 연결되면 부기 귀'));
    expect(find.textContaining('와이파이에 연결되면 부기 귀'), findsOneWidget);
    ears.answer = EarStart.started;
    await tap(tester, '부기 귀 지금 받기 (데이터 약 75MB)');
    expect(ears.usedData, isTrue);
    ears.state!('fetching', .4);
    await tester.pump();
    expect(find.textContaining('부기 귀를 받는 중이에요 (40%)'), findsOneWidget);
  });

  testWidgets('the stage keeps time, changes place and offers the camera', (
    tester,
  ) async {
    await open(tester, clock: () => DateTime(2026, 12, 2, 18, 5));
    expect(find.text('오후 6:05'), findsOneWidget);
    expect(find.text('12월 2일 수요일'), findsWidgets);
    expect(find.text('맑음 8°'), findsOneWidget);
    expect(find.text('약 봉지 찍어서 등록'), findsOneWidget);

    // Every word in 부기's bubble is heard too, and only once.
    expect(spoken, hasLength(1));
    final first = spoken.single;
    await tap(tester, '남포동 골목');
    expect(find.text('전포 카페거리'), findsOneWidget);
    expect((await YaksonPreferences().read()).boogi.scene, 1);
    expect(spoken.last, '전포 카페거리에 놀러 왔어요!');
    // 부기 comes back to its line, which was said a moment ago.
    await tester.pump(const Duration(seconds: 10));
    expect(spoken.where((line) => line == first), hasLength(1));

    await tap(tester, '약 봉지 찍어서 등록');
    await tap(tester, '사진 찍기');
    expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    await tap(tester, '나중에');

    heard.add('부기야 약 봉지 찍어줘');
    await voice(tester);
    expect(find.text('사진 없이 직접 입력하기'), findsOneWidget);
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
    await voice(tester);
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
    await reveal(tester, seen('진료 예약을 적어 두면'));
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
    await voice(tester);
    expect(spoken.last, '다음 병원은 내일 오전 10:00 동네 내과예요. 공복으로 가기.');

    await family(tester);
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
      const AppSettings(
        nameAsked: true,
        aiKey: 'test-key',
        participant: 'BG-TEST01',
      ),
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
    await tester.tap(find.text('이 크기로 할게요'));
    await tester.pumpAndSettle();
    // 부기's stage has nothing to scroll; 오늘 약 and the coins are pages.
    Future<void> scrollPage(String reason) async {
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -400));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: reason);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('오늘 약'));
    await tester.pumpAndSettle();
    await scrollPage('오늘 약');
    await coinPage(tester);
    await scrollPage('코인');
    for (final tab in ['부기', '건강', '내 약통']) {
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
    await tester.tap(find.text('홈'));
    await tester.pumpAndSettle();
    await family(tester);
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
    await tap(tester, '먹었어요\n코인 10개');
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
    reminders.launch = CallLaunch.answered;
    await open(tester);
    expect(find.text('부기의 복약 알림'), findsOneWidget);
    expect(reminders.stopped, greaterThan(0));
  });

  testWidgets('a call that rang on the lock screen opens 부기\'s call screen', (
    tester,
  ) async {
    await oneMedicine();
    reminders.launch = CallLaunch.ringing;
    await open(tester);
    expect(find.text('부기에게서 전화가 왔어요'), findsOneWidget);
    expect(reminders.stopped, greaterThan(0));
  });

  testWidgets('"부기야" voice requests record doses and answer questions', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await open(tester);
    heard.add('부기야 다음 약 뭐야');
    await voice(tester);
    expect(spoken.last, contains('다음 약은 오전 8:30 혈압약'));

    heard.add('부기야 약 먹었어');
    await voice(tester);
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );
    expect(spoken.last, contains('혈압약 잘 드셨어요'));

    heard.add('물 한 잔 마셨어');
    await voice(tester);
    expect((await prefs.read()).health.on(now).water, 1);

    // What the keywords do not understand goes to 부기 AI, asked once.
    heard.add('노래 불러 줘');
    await voice(tester);
    expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    await tap(tester, '나중에');
    expect(spoken.last, contains('"노래 불러 줘"라고 들었어요'));
    heard.add('딸기 먹고 싶다');
    await voice(tester);
    expect(find.text('부기 AI를 쓸까요?'), findsNothing);
    expect(
      spoken.last,
      contains('"딸기 먹고 싶다"라고 들었어요'),
      reason: 'a word with 딸 in it is no call',
    );
    expect(requests, isEmpty);
  });

  testWidgets('"부기야" answers like an assistant with 부기 AI', (tester) async {
    final prefs = await oneMedicine();
    final calls = <String>[];
    answer = (request) async {
      final sent = jsonDecode(request.body) as Map<String, dynamic>;
      final body = sent['request'] as Map<String, dynamic>;
      final said = (body['contents'] as List).last['parts'][0]['text'];
      return gemini(switch (said) {
        '딸 생각이 나네' => jsonEncode({
          'action': 'chat',
          'reply': '따님 생각이 나셨군요. 이따 전화 한번 드려 볼까요?',
        }),
        '아까 아침 거 챙겨 먹었어' => jsonEncode({'action': 'taken', 'reply': '잘하셨어요!'}),
        '공원 한 바퀴 30분 돌고 왔지' => jsonEncode({
          'action': 'walk',
          'reply': '좋아요!',
          'amount': 30,
        }),
        _ => 'not json',
      });
    };
    await open(
      tester,
      dial: (number) async {
        calls.add(number);
        return true;
      },
    );
    heard.add('딸 생각이 나네');
    await voice(tester);
    expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    await tap(tester, '쓸게요');
    expect(spoken.last, '따님 생각이 나셨군요. 이따 전화 한번 드려 볼까요?');
    expect(seen('이따 전화 한번 드려 볼까요?'), findsOneWidget);
    expect(calls, isEmpty, reason: 'talk about a daughter is not a call');

    heard.add('아까 아침 거 챙겨 먹었어');
    await voice(tester);
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.taken,
    );

    heard.add('공원 한 바퀴 30분 돌고 왔지');
    await voice(tester);
    expect((await prefs.read()).health.on(now).walk, 30);
    final last = jsonDecode(requests.last.body)['request'] as Map;
    expect(
      (last['contents'] as List).length,
      5,
      reason: 'the talk so far goes along',
    );
    expect(last['systemInstruction'].toString(), contains('오늘 약: 오전 8:30 혈압약'));
    expect(
      last['generationConfig']['responseSchema']['properties']['action']['enum'],
      contains('callGuardian'),
    );

    // When 부기 AI cannot answer, the keywords still work.
    heard.add('물 한 잔 마셨어');
    await voice(tester);
    expect((await prefs.read()).health.on(now).water, 1);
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
      const AppSettings(nameAsked: true, aiKey: 'test-key'),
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
      await tap(tester, '사진 찍기');
      expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
      expect(seen('부기 서버에는 내용이 남지 않아요'), findsOneWidget);
      expect(requests, isEmpty);

      await tap(tester, '쓸게요');
      final settings = (await YaksonPreferences().read()).settings;
      expect(settings.aiAgreed, isTrue);
      expect(settings.participant, startsWith('BG-'));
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
      await tap(tester, '사진 찍기');
      expect(find.text('부기 AI를 쓸까요?'), findsOneWidget);
    },
  );

  testWidgets('when the shared server is down, a family key can go in', (
    tester,
  ) async {
    await YaksonPreferences().writeSettings(
      const AppSettings(
        nameAsked: true,
        aiAgreed: true,
        participant: 'BG-TEST01',
      ),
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
    await prefs.writeSettings(
      const AppSettings(nameAsked: true, aiKey: 'test-key'),
    );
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
    // Without her agreement the photo stays out of the operator's reach.
    await tester.pump(const Duration(seconds: 16));
    expect(await CareStore().envelopes(), isEmpty);
    expect(
      ranked.where((request) => request.url.path.contains('envelope')),
      isEmpty,
    );
  });

  testWidgets('the living-lab report hides identity', (tester) async {
    final prefs = await oneMedicine();
    await prefs.writeGuardian(const Guardian('딸', '01000000000'));
    await prefs.writeName('보라님');
    await prefs.writeSettings(
      const AppSettings(nameAsked: true, aiKey: 'secret-key'),
    );
    await open(tester);
    await family(tester);
    await tap(tester, '리빙랩 리포트 보내기\n이름·전화번호 없이 기록만 보내요');
    final report = jsonDecode(shared.single) as Map<String, dynamic>;
    expect(report['format'], 'boogi-report-v1');
    expect(report['participant'], startsWith('BG-'));
    expect(shared.single, isNot(contains('secret-key')));
    expect(report['boogi']['points'], Mission.attendance.coins);
    expect(report['nickname'], isNull);
    expect(shared.single, isNot(contains('보라')));
    expect(shared.single, isNot(contains('01000000000')));
    expect((await prefs.read()).settings.participant, report['participant']);
  });

  testWidgets('a photo of the medicine pays 20 coins and shows to family', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    PickImage pick = (_) async => null;
    await open(tester, pick: (source) => pick(source));
    final photoButton = '사진 찍고 먹었어요\n약 사진으로 인증하면 코인 ${BoogiState.photoPay}개';

    await tap(tester, '약 먹었어요');
    await tap(tester, photoButton);
    expect(find.text('사진을 찍지 않았어요. 다시 눌러서 기록해 주세요.'), findsOneWidget);
    expect(
      (await prefs.read()).book.onDay(now).single.status(now),
      DoseStatus.scheduled,
    );

    pick = (_) async => png;
    await tap(tester, '약 먹었어요');
    await tap(tester, photoButton);
    final saved = await prefs.read();
    final dose = saved.book.onDay(now).single;
    expect(dose.status(now), DoseStatus.taken);
    expect(dose.proof, isTrue);
    expect(
      saved.boogi.coins,
      Mission.attendance.coins + BoogiState.photoPay + Mission.allDoses.coins,
    );
    expect(await ProofPhotos().on(now), {510: png});
    expect(spoken.last, contains('사진 인증 고마워요'));
    expect(
      spoken.last,
      contains('코인 ${BoogiState.photoPay + Mission.allDoses.coins}개'),
    );

    await family(tester);
    await reveal(tester, find.text('사진으로 인증했어요'));
    expect(find.text('사진으로 인증했어요'), findsOneWidget);
  });

  testWidgets('medicines show in groups, not one card each', (tester) async {
    final prefs = YaksonPreferences();
    final refill = DateTime(2026, 12, 4);
    MedicineDraft draft(String name) => (
      name: name,
      note: '',
      times: [(id: null, minute: 600)],
      refill: refill,
    );
    await prefs.writeBook(
      const DoseBook()
          .saveMedicine(draft('슈가메트서방정'), now)
          .saveMedicine(draft('다이크로질정'), now)
          .saveMedicine(draft('듀비메트서방정'), now),
    );
    await open(tester);
    await tap(tester, '오늘 약');
    expect(find.text('약이 곧 떨어져요'), findsOneWidget);
    expect(find.text('2일 뒤 떨어지는 약'), findsOneWidget);
    expect(find.text('· 당뇨약: 슈가메트서방정, 듀비메트서방정'), findsOneWidget);
    expect(find.text('· 혈압약: 다이크로질정'), findsOneWidget);
    expect(find.text('병원·약국 방문을 챙겨 주세요.'), findsOneWidget);
    await reveal(tester, find.text('당뇨약: 슈가메트서방정, 듀비메트서방정'));
    expect(find.text('혈압약: 다이크로질정'), findsOneWidget);

    await tap(tester, '뒤로');
    await tap(tester, '내 약통');
    // The green summary is the first thing in the pillbox, then the photo
    // button and the check of medicines taken together.
    expect(find.text('지금 먹는 약 3개'), findsOneWidget);
    expect(seen('당뇨약 2개 · 혈압약 1개'), findsOneWidget);
    final scan = find.text('처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
    expect(
      tester.getTopLeft(scan).dy,
      greaterThan(tester.getBottomLeft(find.text('지금 먹는 약 3개')).dy),
    );
    expect(find.text('약 등록하기'), findsNothing);
    expect(seen('함께 먹는 약'), findsWidgets);
    await reveal(tester, find.text('당뇨약 2개'));
    expect(find.text('당뇨약 2개'), findsOneWidget);
    await reveal(tester, find.text('혈압약 1개'));
    expect(find.text('혈압약 1개'), findsOneWidget);
  });

  Future<YaksonPreferences> seedFinished() async {
    final prefs = YaksonPreferences();
    MedicineDraft draft(String name, DateTime? refill) => (
      name: name,
      note: '',
      times: [(id: null, minute: 1200)],
      refill: refill,
    );
    final start = DateTime(2026, 11, 29, 9);
    await prefs.writeBook(
      const DoseBook()
          .saveMedicine(draft('종합감기약', DateTime(2026, 12, 2)), start)
          .saveMedicine(draft('아목시실린캡슐', DateTime(2026, 12, 2)), start)
          .saveMedicine(draft('아모디핀정', null), start)
          .saveMedicine(draft('슈가메트서방정', DateTime(2026, 12, 20)), start),
    );
    return prefs;
  }

  testWidgets('a supply that ran out asks once, and 다 먹었어요 ends it', (
    tester,
  ) async {
    final prefs = await seedFinished();
    await open(tester);
    expect(find.text('약을 다 드셨어요?'), findsOneWidget);
    expect(seen('종합감기약, 아목시실린캡슐'), findsOneWidget);
    expect(seen('오늘 떨어지는 약이에요.'), findsOneWidget);
    // Until it is answered, 부기 still calls for it.
    expect(
      reminders.last.where((item) => item.daily).single.body,
      contains('종합감기약'),
    );

    await tap(tester, '다 먹었어요');
    expect(find.text('약을 다 드셨어요?'), findsNothing);
    final book = (await prefs.read()).book;
    final active = {
      for (final medicine in book.medicines) medicine.name: medicine.active,
    };
    expect(active, {
      '종합감기약': false,
      '아목시실린캡슐': false,
      '아모디핀정': true,
      '슈가메트서방정': true,
    });
    final call = reminders.last.where((item) => item.daily).single;
    expect(call.body, isNot(contains('감기약')));
    expect(call.body, contains('아모디핀정'));
    expect(seen('다 드셨네요'), findsOneWidget);
    expect(spoken.last, contains('이 약은 이제 알려 드리지 않을게요'));

    // Answered: the next refresh does not ask again.
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('약을 다 드셨어요?'), findsNothing);
  });

  testWidgets('더 먹어요 keeps the medicine for the days picked', (tester) async {
    final prefs = await seedFinished();
    await open(tester);
    await tap(tester, '아직 더 먹어요');
    expect(find.text('며칠 더 드세요?'), findsOneWidget);
    await tap(tester, '3일');
    final book = (await prefs.read()).book;
    for (final name in ['종합감기약', '아목시실린캡슐']) {
      final medicine = book.medicines.singleWhere((item) => item.name == name);
      expect(medicine.active, isTrue);
      expect(medicine.refill, DateTime(2026, 12, 5));
    }
    expect(seen('12월 5일까지'), findsOneWidget);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('약을 다 드셨어요?'), findsNothing);
  });

  testWidgets('a question put aside waits for the next opening', (
    tester,
  ) async {
    final prefs = await seedFinished();
    await open(tester);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('약을 다 드셨어요?'), findsNothing);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('약을 다 드셨어요?'), findsNothing);
    expect(
      (await prefs.read()).book.medicines.every((item) => item.active),
      isTrue,
    );

    // Put away and opened again: 부기 asks again.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('약을 다 드셨어요?'), findsOneWidget);
    await tap(tester, '아직 더 먹어요');
    await tap(tester, '날짜 없이 계속');
    final book = (await prefs.read()).book;
    expect(
      book.medicines.singleWhere((item) => item.name == '종합감기약').refill,
      isNull,
    );
    expect(seen('계속 알려 드릴게요'), findsOneWidget);
  });

  testWidgets('a medicine group can be picked by hand', (tester) async {
    await open(tester);
    await typeMedicine(tester);
    await tester.enterText(find.byType(TextFormField).first, '처음 보는 약');
    await tester.pumpAndSettle();
    expect(seen('그 밖의 약 (종류를 고르면'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, '리피토정');
    await tester.pumpAndSettle();
    expect(find.text('고지혈증약 (이름으로 찾았어요)'), findsOneWidget);
    await tap(tester, '종류 고르기');
    expect(find.text('어떤 약이에요?'), findsOneWidget);
    await tap(tester, '심장·혈전약');
    expect(find.text('심장·혈전약'), findsOneWidget);
    expect(seen('이름으로 찾았어요'), findsNothing);
    await tap(tester, '복용 시간 추가');
    await tap(tester, '확인');
    await tap(tester, '약 저장');
    final saved = (await YaksonPreferences().read()).book;
    expect(saved.medicines.single.group, MedicineGroup.heart);
  });

  testWidgets('today\'s quests are done from the home screen', (tester) async {
    final prefs = YaksonPreferences();
    await open(tester);
    await coinPage(tester);
    expect(find.text('오늘의 퀘스트'), findsOneWidget);
    await reveal(tester, seen('앱을 열면 저절로 받아요', exact: true));
    expect(seen('앱을 열면 저절로 받아요', exact: true), findsOneWidget);
    await tap(tester, '물 한 컵 마셨어요');
    await tap(tester, '10분 걸었어요');
    final saved = await prefs.read();
    expect(saved.health.on(now).water, 1);
    expect(saved.health.on(now).walk, 10);
    expect(saved.boogi.coins, Mission.attendance.coins + Mission.health.coins);

    // Petting is done on 부기's stage: the quest sends the person there.
    final go = find.text('부기에게 가기');
    await reveal(tester, go);
    await tester.ensureVisible(go.first);
    await tester.pumpAndSettle();
    await tester.tap(go.first);
    await tester.pumpAndSettle();
    expect(find.text('밥 주기'), findsOneWidget);
  });

  testWidgets('the outing quest looks at the place only after agreeing', (
    tester,
  ) async {
    var clock = now;
    Spot? here = (lat: 35.1796, lon: 129.0756);
    final asked = <bool>[];
    await open(
      tester,
      clock: () => clock,
      locate: ({bool ask = false}) async {
        asked.add(ask);
        return here;
      },
    );
    expect(asked, isEmpty, reason: 'nothing is looked at before agreeing');
    await coinPage(tester);
    await tap(tester, '위치 확인 켜기');
    expect(find.text('바깥 나들이 퀘스트를 켤까요?'), findsOneWidget);
    await tap(tester, '켤게요');
    expect(asked, [true]);
    await tap(tester, '뒤로');
    expect(seen('지금 계신 곳을 기억했어요'), findsOneWidget);
    var outing = (await YaksonPreferences().read()).outing;
    expect(outing.on, isTrue);
    expect(outing.start, here);

    // Two hours later, 330 m away.
    here = (lat: 35.1826, lon: 129.0756);
    clock = now.add(const Duration(hours: 2));
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(asked.last, isFalse, reason: 'no permission prompt on its own');
    final saved = await YaksonPreferences().read();
    expect(saved.outing.doneOn(clock), isTrue);
    expect(saved.health.on(clock).outing, isTrue);
    expect(saved.boogi.claimedToday(Mission.outing, clock), isTrue);
    expect(spoken.last, contains('바깥 나들이 다녀오셨네요'));

    await tap(tester, '내 약통');
    await tap(tester, '설정');
    final toggle = find.widgetWithText(SwitchListTile, '바깥 나들이 퀘스트');
    await reveal(tester, toggle);
    // Into the middle of the screen, clear of the dock.
    await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    outing = (await YaksonPreferences().read()).outing;
    expect(outing.on, isFalse);
    expect(outing.start, isNull, reason: 'the place is forgotten');
  });

  testWidgets('a call can be switched to a quiet notification', (tester) async {
    final prefs = await oneMedicine(minute: 600);
    var clock = now;
    await open(tester, clock: () => clock);
    clock = DateTime(2026, 12, 2, 10, 0);
    await tester.pump(const Duration(seconds: 16));
    await tester.pumpAndSettle();
    expect(find.text('부기에게서 전화가 왔어요'), findsOneWidget);
    await tap(tester, '전화가 번거로우면\n알림으로 받기');
    expect(find.text('복약 기록 확인'), findsOneWidget);
    expect((await prefs.read()).boogi.call, isFalse);
    await tap(tester, '먹었어요\n코인 10개');
    final plan = reminders.plans.last;
    expect(plan.where((item) => item.daily).single.call, isFalse);
    expect(plan.where((item) => item.title.contains('다시 전화')), isEmpty);
  });

  testWidgets('joining the living lab asks first, then sends on its own', (
    tester,
  ) async {
    final prefs = await oneMedicine();
    await prefs.writeGuardian(const Guardian('딸', '01000000000'));
    await open(tester);
    await tap(tester, '내 약통');
    await tap(tester, '설정');
    await tap(tester, '연구 참여하기');
    expect(seen('위치는 보내지 않아요'), findsOneWidget);
    expect(ranked.where((r) => r.url.path.contains('boogi_lab')), isEmpty);
    await tap(tester, '동의하고 참여할게요');

    expect(find.text('참여 정보'), findsOneWidget);
    for (final answer in ['70~74세', '여자', '혼자 살아요', '고혈압', '당뇨', '조금 써요']) {
      await tap(tester, answer);
    }
    await tap(tester, '저장');
    expect(find.text('시작 설문'), findsOneWidget);
    for (final answer in ['3일', '가끔 있어요', '조금 자신 없어요']) {
      await tap(tester, answer);
    }
    await tap(tester, '저장');

    await reveal(tester, find.text('참여 중 · 1일째'));
    expect(find.text('참여 중 · 1일째'), findsOneWidget);
    final sync = ranked.lastWhere((r) => r.url.path.endsWith('boogi_lab_sync'));
    expect(sync.headers['apikey'], RankingServer.publishableKey);
    final body = jsonDecode(sync.body) as Map<String, dynamic>;
    final settings = (await prefs.read()).settings;
    expect(body['p_participant'], settings.participant);
    expect(body['p_secret'], settings.rankSecret);
    final profile = body['p_profile'] as Map<String, dynamic>;
    expect(profile['ageBand'], '70-74');
    expect(profile['alone'], isTrue);
    expect(profile['conditions'], ['bp', 'diabetes']);
    expect(profile['pre'], containsPair('missedDays', 3));
    expect(profile['medicines'], [
      containsPair('group', MedicineGroup.pressure.name),
    ]);
    expect(sync.body, isNot(contains('01000000000')));
    expect(sync.body, isNot(contains('어머님')));

    await reveal(tester, find.text('연구 참여 그만하기'));
    await tap(tester, '연구 참여 그만하기');
    await tap(tester, '그만하기');
    expect(ranked.last.url.path, endsWith('boogi_lab_leave'));
    expect((await prefs.read()).lab.taking, isFalse);
    expect(find.text('연구 참여를 그만했어요. 보낸 기록도 지웠어요.'), findsOneWidget);
  });
}

/// Stands in for the phone's own listening (the Android notification
/// service with its speech model).
class FakePhoneSetup implements PhoneSetup {
  /// What the phone allows; null where nothing is set up (most tests).
  SetupState? now;
  final asked = <String>[];

  @override
  Future<SetupState?> state() async => now;

  @override
  Future<void> askBasics() async {
    asked.add('basics');
    now = SetupState(
      exactAlarms: now!.exactAlarms,
      fullScreen: now!.fullScreen,
      battery: now!.battery,
    );
  }

  @override
  Future<bool> askBattery() async {
    asked.add('battery');
    now = SetupState(
      mic: now!.mic,
      notifications: now!.notifications,
      exactAlarms: now!.exactAlarms,
      fullScreen: now!.fullScreen,
    );
    return false;
  }

  @override
  Future<bool> askExactAlarms() async {
    asked.add('exactAlarms');
    now = SetupState(
      mic: now!.mic,
      notifications: now!.notifications,
      fullScreen: now!.fullScreen,
      battery: now!.battery,
    );
    return false;
  }

  @override
  Future<bool> askFullScreen() async {
    asked.add('fullScreen');
    now = SetupState(
      mic: now!.mic,
      notifications: now!.notifications,
      exactAlarms: now!.exactAlarms,
      battery: now!.battery,
    );
    return false;
  }
}

class FakeEarKeeper implements EarKeeper {
  FakeEarKeeper({this.hears = false});

  @override
  final bool hears;
  EarStart answer = EarStart.started;
  int starts = 0;
  int stops = 0;
  bool usedData = false;
  final quiets = <bool>[];
  VoidCallback? stopped;
  ValueChanged<String>? heard;
  void Function(String state, double? progress)? state;

  /// Something said near the phone.
  void hear(String words) => heard?.call(words);

  /// What the check screen shows.
  EarCheck? checked;
  int settingsOpened = 0;

  @override
  Future<EarCheck?> check() async => checked;

  @override
  Future<void> openSettings({bool notifications = false}) async =>
      settingsOpened++;

  @override
  Future<EarStart> start({bool useData = false, bool retry = false}) async {
    starts++;
    usedData = usedData || useData;
    if (hears && answer == EarStart.started) {
      scheduleMicrotask(() => state?.call('listening', null));
    }
    return answer;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> quiet(bool quiet) async => quiets.add(quiet);

  /// What was heard while the app was closed, if that opened it.
  String? launched;

  @override
  Future<String?> takeLaunched() async {
    final words = launched;
    launched = null;
    return words;
  }

  @override
  set onStopped(VoidCallback? callback) => stopped = callback;

  @override
  set onHeard(ValueChanged<String>? callback) => heard = callback;

  @override
  set onState(void Function(String state, double? progress)? callback) =>
      state = callback;
}
