import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

  testWidgets('cold link, record, then repeat after app restart', (
    tester,
  ) async {
    final links = StreamController<Uri>();
    addTearDown(links.close);
    final tag = Uri.parse('https://yakson.example/tag/demo-pillbox');

    links.add(tag);
    await tester.pumpWidget(YaksonApp(links: links.stream));
    await tester.pumpAndSettle();
    expect(find.text('예시 복약 기록을\n남겨 주세요'), findsOneWidget);

    await tester.tap(find.text('약 먹었어요'));
    await tester.pumpAndSettle();
    expect(find.text('아침 약 기록했어요'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    final restarted = StreamController<Uri>();
    addTearDown(restarted.close);
    restarted.add(tag);
    await tester.pumpWidget(YaksonApp(links: restarted.stream));
    await tester.pumpAndSettle();
    expect(find.text('아침 약은 8:12에 드셨어요'), findsOneWidget);
    expect(find.text('약 먹었어요'), findsNothing);

    await tester.tap(find.text('가족 화면'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3회'), findsOneWidget);
  });

  testWidgets(
    'small screen and large text can still reach the confirm action',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 560);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('약 먹었어요').hitTestable(), 110);
      await tester.pumpAndSettle();
      await tester.tap(find.text('약 먹었어요'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('나중에 먹을게요').hitTestable(), 120);
      await tester.pumpAndSettle();
      await tester.tap(find.text('나중에 먹을게요'));
      await tester.pumpAndSettle();
      expect(find.text('다음 약까지'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('emergency rehearsal requires a hold and offers cancellation', (
    tester,
  ) async {
    await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
    await tester.pumpAndSettle();

    final help = find.text('도와주세요');
    await tester.scrollUntilVisible(help, 160);
    await tester.tap(help);
    await tester.pumpAndSettle();
    expect(find.text('긴급 요청 연습'), findsNothing);
    expect(find.text('3초 동안 꾹 눌러 주세요'), findsOneWidget);

    final gesture = await tester.startGesture(tester.getCenter(help));
    await tester.pump(const Duration(seconds: 3));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('5초'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();
    expect(find.text('긴급 요청 연습'), findsNothing);
  });

  for (final action in ['취소', '연습 완료', '뒤로']) {
    testWidgets('$action closes the dialog just before timeout', (
      tester,
    ) async {
      await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
      await tester.pumpAndSettle();
      final help = find.text('도와주세요');
      await tester.scrollUntilVisible(help, 160);
      final gesture = await tester.startGesture(tester.getCenter(help));
      await tester.pump(const Duration(seconds: 3));
      await gesture.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 4700));
      expect(find.text('1초'), findsOneWidget);

      if (action == '뒤로') {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.text(action));
      }
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();

      expect(find.text('약손케어 체험판'), findsOneWidget);
      expect(find.text('긴급 요청 연습'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(
        find.text('긴급 요청 연습이 끝났어요. 발신이나 메시지 전송은 없었어요.'),
        action == '연습 완료' ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('both screens mark an expired, unrecorded dose as missed', (
    tester,
  ) async {
    await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
    await tester.pumpAndSettle();
    expect(find.textContaining('놓침'), findsNothing);
    await tester.tap(find.text('내 약통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('체험 설정'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('오후 12:00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('홈'));
    await tester.pumpAndSettle();
    expect(find.text('놓침 · 8:30'), findsOneWidget);
    await tester.tap(find.text('가족 화면'));
    await tester.pumpAndSettle();
    expect(find.text('놓침 · 8:30'), findsOneWidget);
  });

  testWidgets(
    'corruption recovery requires confirmation and preserves settings',
    (tester) async {
      const recordKey = 'yakson.demo.dose_logs.v1';
      const displayNameKey = 'yakson.demo.display_name';
      final prefs = SharedPreferencesAsync();
      await prefs.setString(recordKey, '{invalid');
      await prefs.setString(displayNameKey, '보라님');
      await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
      await tester.pumpAndSettle();
      expect(find.text('체험 복약 기록이 손상됐어요.'), findsOneWidget);

      await tester.tap(find.text('체험 기록 초기화'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(await prefs.getString(recordKey), '{invalid');

      await tester.tap(find.text('체험 기록 초기화'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('기록 초기화'));
      await tester.pumpAndSettle();
      expect(await prefs.getString(recordKey), isNull);
      expect(find.text('보라님, 좋은 아침이에요'), findsOneWidget);
    },
  );

  testWidgets('changing the display name updates both screens after restart', (
    tester,
  ) async {
    const app = YaksonApp(links: Stream.empty());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    await tester.tap(find.text('내 약통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('체험 설정'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('표시 이름·호칭 바꾸기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '  보라님  ');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('홈'));
    await tester.pumpAndSettle();
    expect(find.text('보라님, 좋은 아침이에요'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app);
    await tester.pumpAndSettle();
    expect(find.text('보라님, 좋은 아침이에요'), findsOneWidget);
    await tester.tap(find.text('가족 화면'));
    await tester.pumpAndSettle();
    expect(find.text('보라님 · 가족 화면'), findsOneWidget);
  });

  testWidgets('the demo-tag button returns from the reader to confirmation', (
    tester,
  ) async {
    await tester.pumpWidget(const YaksonApp(links: Stream.empty()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('내 약통'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('약통 태그 읽기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('예시 태그로 체험').hitTestable(), 150);
    await tester.tap(find.text('예시 태그로 체험'));
    await tester.pumpAndSettle();
    expect(find.text('예시 복약 기록을\n남겨 주세요'), findsOneWidget);
    expect(find.text('예시 태그로 체험'), findsNothing);
  });

  testWidgets(
    'a system link dismisses the reader before opening confirmation',
    (tester) async {
      final links = StreamController<Uri>();
      addTearDown(links.close);
      await tester.pumpWidget(YaksonApp(links: links.stream));
      await tester.pumpAndSettle();
      await tester.tap(find.text('내 약통'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('약통 태그 읽기'));
      await tester.pumpAndSettle();
      links.add(Uri.parse('https://yakson.example/tag/demo-pillbox'));
      await tester.pumpAndSettle();
      expect(find.text('예시 복약 기록을\n남겨 주세요'), findsOneWidget);
      expect(find.text('예시 태그로 체험'), findsNothing);
    },
  );
}
