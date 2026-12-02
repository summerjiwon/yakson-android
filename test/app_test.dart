import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/main.dart';
import 'package:yakson_care/preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 2, 8, 30);
  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/Inter.ttf'))).load();
    await (FontLoader(
      'Noto Sans KR',
    )..addFont(rootBundle.load('assets/fonts/NotoSansKR.ttf'))).load();
  });
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<void> open(
    WidgetTester tester, {
    DialPhone? dial,
    bool useCurrentView = false,
  }) async {
    if (!useCurrentView) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
    }
    await tester.pumpWidget(YaksonApp(now: () => now, dial: dial));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final button = find.text(label);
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
        (name: name, note: '', times: [(id: null, minute: 510)]);
    final book = const DoseBook()
        .saveMedicine(draft('예시 가'), now)
        .saveMedicine(draft('예시 나'), now);
    final prefs = YaksonPreferences();
    await prefs.writeBook(book);
    await open(tester);

    await tap(tester, '약 먹었어요');
    expect(find.text('먹은 약을 선택해 주세요'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    final one = find.descendant(of: dialog, matching: find.text('예시 가 기록'));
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
}
