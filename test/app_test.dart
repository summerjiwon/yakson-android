import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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
