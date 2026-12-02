import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/boogi_room.dart';
import 'package:yakson_care/boogi_services.dart';
import 'package:yakson_care/boogi_intent.dart';
import 'package:yakson_care/dose.dart';

void main() {
  final now = DateTime(2026, 12, 2, 9);
  test('course ends inclusively, rewards survive a round trip', () {
    var book = const DoseBook().saveMedicine(
      (name: '예시', note: '', times: [(id: null, minute: 540)]),
      now,
      lastDay: calendarDay(now, 6),
    );
    for (var i = 0; i < 7; i++) {
      final day = DateTime(2026, 12, 2 + i, 9);
      final dose = book.onDay(day).single;
      book = book.record(dose.key, day);
      book = book.record(dose.key, day);
    }
    final saved = DoseBook.fromJson(book.toJson());
    expect(saved.onDay(calendarDay(now, 7)), isEmpty);
    expect(medicinePoints(saved), 45);
    expect(prescriptionDays('투약기간: 7일'), 7);
    expect(prescriptionDays('접수일 5일'), isNull);
    expect(prescriptionDays('복약기간 3일\n복약기간 7일'), isNull);
    expect(recognizeMedicationQuestion('마지막 복약일'), MedicationIntent.course);
    expect(recognizeMedicationQuestion('약 두 배로 먹어도 돼'), MedicationIntent.other);
    expect(recognizeMedicationQuestion('오늘 날씨는 어때'), MedicationIntent.other);
  });
  testWidgets(
    'fifth touch opens settings and feeding is credited once per day',
    (t) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      int settings = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BoogiRoom(
                now: now,
                book: const DoseBook(),
                name: '',
                onSettings: () => settings++,
                onMedicine: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await t.tap(find.byKey(const Key('pet')));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(settings, 0);
      await t.tap(find.byKey(const Key('pet')));
      expect(settings, 1);
      for (var i = 0; i < 2; i++) {
        await t.ensureVisible(find.text('밥 주기'));
        await t.pumpAndSettle();
        await t.tap(find.text('밥 주기'));
        await t.pumpAndSettle();
      }
      expect(find.text('5P'), findsOneWidget);
      await t.tap(find.text('옷장'));
      await t.pumpAndSettle();
      await t.tap(find.text('골프복'));
      await t.pumpAndSettle();
      expect(find.text('골프복 입고 나왔어요!'), findsOneWidget);
    },
  );
}
