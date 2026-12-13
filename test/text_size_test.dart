// Words stay apart at every text size, on small phones too.
//
// Many older people set the phone's text to the largest size. The app's own
// sizes are already large, so it follows the phone only up to "아주 크게"
// and lets the person pick one of three sizes. This walks every main screen
// at each size on small phones and fails on any overflow.
//
// To look at the screens, save them as pictures:
//   SHOTS=/some/folder flutter test test/text_size_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/family_care.dart';
import 'package:yakson_care/main.dart';
import 'package:yakson_care/phone_setup.dart';
import 'package:yakson_care/preferences.dart';
import 'package:yakson_care/reminders.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/tokens.dart';

class _Reminders implements Reminders {
  CallLaunch launch = CallLaunch.none;

  @override
  Future<void> sync(List<Reminder> plan) async {}

  @override
  Future<void> requestPermission() async {}

  @override
  Future<CallLaunch> callLaunch() async {
    final how = launch;
    launch = CallLaunch.none;
    return how;
  }

  @override
  Future<void> stopRinging() async {}
}

class _Notes implements VoiceNoteDevice {
  @override
  bool get available => true;

  @override
  Future<bool> start() async => true;

  @override
  Future<String?> stop() async => null;

  @override
  Future<void> play(String path) async {}

  @override
  Future<void> stopPlaying() async {}

  @override
  Future<void> delete(String path) async {}
}

final now = DateTime(2026, 12, 2, 8, 30);

/// Four medicines an older person might take, one running out soon.
Future<void> seed({String textSize = ''}) async {
  final prefs = YaksonPreferences();
  var book = const DoseBook();
  for (final (name, minutes, refill) in [
    ('아모디핀정 5mg', [480], null),
    ('슈가메트서방정', [480, 1080], now.add(const Duration(days: 2))),
    ('듀비메트서방정', [480], now.add(const Duration(days: 2))),
    ('리피토정 10mg', [1260], null),
  ]) {
    book = book.saveMedicine((
      name: name,
      note: '',
      times: [for (final minute in minutes) (id: null, minute: minute)],
      refill: refill,
    ), now);
  }
  await prefs.writeBook(book);
  await prefs.writeName('순자 어머님');
  await prefs.writeGuardian(const Guardian('딸', '01012345678'));
  await prefs.writeBoogi(const BoogiState(coins: 120, xp: 260));
  await prefs.writeSettings(
    AppSettings(textSize: textSize, weather: false, nameAsked: true),
  );
}

Future<void> open(
  WidgetTester tester,
  Size size, {
  double phone = 1,
  CallLaunch launch = CallLaunch.none,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  tester.platformDispatcher.textScaleFactorTestValue = phone;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final reminders = _Reminders()..launch = launch;
  http.Client quiet() => MockClient((_) async => http.Response('', 200));
  await tester.pumpWidget(
    YaksonApp(
      now: () => now,
      speak: (_) async {},
      reminders: reminders,
      listen: (_) async => null,
      aiClient: quiet(),
      pickImage: (_) async => null,
      careClient: quiet(),
      voiceNotes: _Notes(),
      locate: ({bool ask = false}) async => null,
      share: (_, _) async {},
      rankingClient: quiet(),
      weatherClient: quiet(),
      phoneSetup: NoPhoneSetup(),
    ),
  );
  await tester.pumpAndSettle();
}

/// The text scale words are drawn with right now.
double scaleOf(WidgetTester tester, Finder finder) =>
    MediaQuery.textScalerOf(tester.element(finder)).scale(10) / 10;

/// Saves what is on screen as a picture when SHOTS names a folder.
Future<void> shot(WidgetTester tester, String name) async {
  final folder = Platform.environment['SHOTS'];
  if (folder == null) return;
  // Pictures in the app load in the background; let them finish first.
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      final image = element.widget as Image;
      await precacheImage(image.image, element, onError: (_, _) {});
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  final bytes = await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  File('$folder/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!);
}

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label).first;
  if (find.text(label).evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      find.text(label),
      300,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> back(WidgetTester tester) async {
  tester.state<NavigatorState>(find.byType(Navigator).first).pop();
  await tester.pumpAndSettle();
}

Future<void> scrollDown(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -4000));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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
    // Icons too, when the screens are saved as pictures.
    final icons = File(
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/flutter'}'
      '/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final data = icons.readAsBytesSync();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(Future.value(ByteData.sublistView(data)))).load();
    }
  });
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('the phone size is followed up to the largest of the three', () {
    expect(
      appTextScaler(const TextScaler.linear(2), null).scale(10),
      closeTo(13, .001),
    );
    expect(
      appTextScaler(const TextScaler.linear(.85), null).scale(10),
      closeTo(10, .001),
    );
    expect(
      appTextScaler(const TextScaler.linear(1.1), null).scale(10),
      closeTo(11, .001),
    );
    expect(
      appTextScaler(const TextScaler.linear(2), TextSize.normal).scale(10),
      closeTo(10, .001),
    );
    expect(TextSize.nearest(const TextScaler.linear(1)), TextSize.normal);
    expect(TextSize.nearest(const TextScaler.linear(1.1)), TextSize.large);
    expect(TextSize.nearest(const TextScaler.linear(2)), TextSize.huge);
    expect(TextSize.byName('large'), TextSize.large);
    expect(TextSize.byName(''), isNull);
  });

  test('the picked size is kept', () {
    final settings = AppSettings.fromJson(
      const AppSettings(textSize: 'huge', askedKinds: ['가나정']).toJson(),
    );
    expect(settings.textSize, 'huge');
    expect(settings.askedKinds, ['가나정']);
    final old = AppSettings.fromJson(const {'aiKey': '', 'participant': ''});
    expect(old.textSize, '');
    expect(old.askedKinds, isEmpty);
  });

  testWidgets('big phone text asks once which size reads best', (tester) async {
    await seed();
    await open(tester, const Size(360, 780), phone: 2);
    expect(find.text('글씨 크기를 골라 주세요'), findsOneWidget);
    // Until a size is picked, the phone's size is followed up to the cap.
    expect(scaleOf(tester, find.text('글씨 크기를 골라 주세요')), 1);
    expect(scaleOf(tester, find.text('내 약통').first), closeTo(1.3, .001));
    await shot(tester, 'ask_text_size');
    await tester.tap(find.bySemanticsLabel('글씨 크게'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이 크기로 할게요'));
    await tester.pumpAndSettle();
    expect(find.text('글씨 크기를 골라 주세요'), findsNothing);
    expect(scaleOf(tester, find.text('내 약통').first), closeTo(1.15, .001));
    final saved = await YaksonPreferences().read();
    expect(saved.settings.textSize, 'large');

    // Not asked again.
    await tester.pumpWidget(const SizedBox());
    await open(tester, const Size(360, 780), phone: 2);
    expect(find.text('글씨 크기를 골라 주세요'), findsNothing);
    expect(scaleOf(tester, find.text('내 약통').first), closeTo(1.15, .001));
  });

  testWidgets('usual phone text is not asked about', (tester) async {
    await seed();
    await open(tester, const Size(360, 780));
    expect(find.text('글씨 크기를 골라 주세요'), findsNothing);
    expect(scaleOf(tester, find.text('내 약통').first), closeTo(1, .001));
  });

  testWidgets('the size can be changed in settings and applies at once', (
    tester,
  ) async {
    await seed(textSize: 'normal');
    await open(tester, const Size(360, 780), phone: 2);
    expect(scaleOf(tester, find.text('내 약통').first), closeTo(1, .001));
    await tapText(tester, '내 약통');
    await tapText(tester, '설정');
    expect(find.text('글씨 크기'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('글씨 아주 크게'));
    await tester.pumpAndSettle();
    expect(scaleOf(tester, find.text('글씨 크기')), closeTo(1.3, .001));
    final saved = await YaksonPreferences().read();
    expect(saved.settings.textSize, 'huge');
  });

  for (final size in TextSize.values) {
    for (final screen in const [Size(360, 780), Size(320, 640)]) {
      final where = '${size.name}_${screen.width.toInt()}';
      testWidgets('every screen fits: ${size.label}, ${screen.width.toInt()} '
          'wide', (tester) async {
        final problems = <String>[];
        final report = FlutterError.onError;
        FlutterError.onError = (details) {
          problems.add(details.exceptionAsString().split('\n').first);
        };
        try {
          await seed(textSize: size.name);
          await open(tester, screen);
          await shot(tester, '${where}_01_home');
          // The day's thanks goes after a while, leaving the medicine line.
          await tester.pump(const Duration(seconds: 13));
          await tester.pumpAndSettle();
          await shot(tester, '${where}_01b_home_later');

          // 오늘 약 is its own page now.
          await tapText(tester, '오늘 약');
          await shot(tester, '${where}_02_today');
          await scrollDown(tester);
          await shot(tester, '${where}_02b_today_bottom');
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 4000),
          );
          await tester.pumpAndSettle();
          await tapText(tester, '약 먹었어요');
          await shot(tester, '${where}_03_record');
          await back(tester);
          await back(tester);

          // The coins open today's quests and the ranking.
          await tester.tap(find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트')));
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pumpAndSettle();
          await shot(tester, '${where}_03b_coins');
          await scrollDown(tester);
          await shot(tester, '${where}_03c_coins_bottom');
          await back(tester);

          await tapText(tester, '부기');
          await shot(tester, '${where}_04_boogi');
          await scrollDown(tester);
          await shot(tester, '${where}_05_boogi_bottom');

          await tapText(tester, '건강');
          await shot(tester, '${where}_06_health');
          await scrollDown(tester);
          await shot(tester, '${where}_07_health_bottom');

          await tapText(tester, '내 약통');
          await shot(tester, '${where}_08_pillbox');
          await tapText(tester, '처방전 사진으로 등록\n약 봉지나 처방전을 찍으면 부기 AI가 읽어요');
          await shot(tester, '${where}_09_add_sheet');
          await tapText(tester, '사진 없이 직접 입력하기');
          await shot(tester, '${where}_09b_add_medicine');
          await back(tester);

          await tapText(tester, '설정');
          await shot(tester, '${where}_10_settings');
          await back(tester);

          // The family screen opens only from five quick coin taps.
          await tapText(tester, '홈');
          for (var i = 0; i < 5; i++) {
            await tester.tap(
              find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트')),
            );
            await tester.pump(const Duration(milliseconds: 150));
          }
          await tester.pumpAndSettle();
          await shot(tester, '${where}_11_family');
          await scrollDown(tester);
          await shot(tester, '${where}_12_family_bottom');
        } finally {
          FlutterError.onError = report;
        }
        expect(problems, isEmpty, reason: problems.toSet().join('\n'));
      });
    }

    testWidgets('부기 call fits: ${size.label}', (tester) async {
      await seed(textSize: size.name);
      for (final screen in const [Size(360, 780), Size(320, 640)]) {
        await tester.pumpWidget(const SizedBox());
        await open(tester, screen, launch: CallLaunch.ringing);
        await shot(tester, '${size.name}_${screen.width.toInt()}_13_call');
        expect(find.text('받기'), findsWidgets);
      }
    });

    testWidgets('finished-supply question fits: ${size.label}', (tester) async {
      await seed(textSize: size.name);
      var book = const DoseBook();
      for (final name in ['코대원포르테시럽', '아목시실린캡슐500mg', '록소프로펜나트륨정', '레바미피드정']) {
        book = book.saveMedicine((
          name: name,
          note: '',
          times: [(id: null, minute: 1200)],
          refill: calendarDay(now),
        ), now);
      }
      await YaksonPreferences().writeBook(book);
      await open(tester, const Size(320, 640));
      expect(find.text('약을 다 드셨어요?'), findsOneWidget);
      await shot(tester, '${size.name}_320_16_finished');
      await tester.tap(find.text('아직 더 먹어요'));
      await tester.pumpAndSettle();
      expect(find.text('며칠 더 드세요?'), findsOneWidget);
      await shot(tester, '${size.name}_320_17_more_days');
      await tester.tap(find.text('30일'));
      await tester.pumpAndSettle();
      expect(find.text('며칠 더 드세요?'), findsNothing);
    });

    testWidgets('first-start name and family screen fit: ${size.label}', (
      tester,
    ) async {
      await seed(textSize: size.name);
      await YaksonPreferences().writeSettings(
        AppSettings(textSize: size.name, weather: false),
      );
      await open(tester, const Size(320, 640));
      expect(find.text('성함을 알려 주세요'), findsOneWidget);
      await shot(tester, '${size.name}_320_14_name');
      await tester.tap(find.text('보내지 않고 시작'));
      await tester.pumpAndSettle();
      final coins = find.bySemanticsLabel(RegExp(r'^코인 \d+개. 오늘의 퀘스트'));
      for (var i = 0; i < 5; i++) {
        await tester.tap(coins);
        await tester.pump(const Duration(milliseconds: 150));
      }
      await tester.pumpAndSettle();
      expect(find.text('연결한 가족 (1:1)'), findsOneWidget);
      expect(find.text('딸 · 010-1234-5678'), findsOneWidget);
      await shot(tester, '${size.name}_320_15_family');
    });
  }
}
