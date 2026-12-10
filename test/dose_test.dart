import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/preferences.dart';

MedicineDraft draft(String name, int minute, {int? scheduleId}) => (
  name: name,
  note: '',
  times: [(id: scheduleId, minute: minute)],
  refill: null,
);

void main() {
  final due = DateTime(2026, 12, 2, 8, 30);
  const minute = 510;
  final start = due.subtract(const Duration(hours: 1));
  final end = due.add(const Duration(hours: 2));

  test('records are accepted at both window boundaries', () {
    final book = const DoseBook().saveMedicine(draft('예시 약', minute), start);
    final dose = book.onDay(due).single;
    expect(dose.canRecord(start.subtract(const Duration(seconds: 1))), isFalse);
    expect(dose.canRecord(start), isTrue);
    expect(dose.canRecord(end), isTrue);
    final afterEnd = end.add(const Duration(seconds: 1));
    expect(dose.canRecord(afterEnd), isFalse);
    expect(dose.status(afterEnd), DoseStatus.missed);
  });

  test('same-time medicines are independent and a dose gets one record', () {
    final book = const DoseBook()
        .saveMedicine(draft('A', minute), start)
        .saveMedicine(draft('B', minute), start);
    final doses = book.onDay(due);
    final updated = book.record(doses.first.key, due, via: 'call');
    expect(updated.onDay(due).map((dose) => dose.status(due)), [
      DoseStatus.taken,
      DoseStatus.scheduled,
    ]);
    expect(updated.record(doses.first.key, due), same(updated));
    expect(updated.history.values.single.toJson()['via'], 'call');
    final read = DoseBook.fromJson(updated.toJson()).onDay(due).first;
    expect(read.takenAt, due);
    expect(read.via, 'call');
  });

  test('editing a completed schedule preserves today and changes tomorrow', () {
    final book = const DoseBook().saveMedicine(draft('이전 이름', minute), start);
    final dose = book.onDay(due).single;
    final recorded = book.record(dose.key, due);
    final changed = recorded.saveMedicine(
      draft('새 이름', 540, scheduleId: dose.scheduleId),
      due,
      previous: recorded.medicines.single,
    );
    expect(changed.onDay(due).single.name, '이전 이름');
    expect(changed.onDay(due).single.due, due);
    final future = changed.onDay(calendarDay(due, 1)).single;
    expect(future.name, '새 이름');
    expect(future.due.hour, 9);
  });

  test('recreating a completed time cannot create a second same-time dose', () {
    final book = const DoseBook().saveMedicine(draft('예시 약', minute), start);
    final recorded = book.record(book.onDay(due).single.key, due);
    final changed = recorded.saveMedicine(
      draft('예시 약', minute),
      due,
      previous: recorded.medicines.single,
    );
    expect(changed.onDay(due).single.status(due), DoseStatus.taken);
  });

  test('an expired dose remains visible after stopping its schedule', () {
    final book = const DoseBook().saveMedicine(draft('예시 약', minute), start);
    final late = end.add(const Duration(minutes: 1));
    final stopped = book.stop(book.medicines.single, late);
    expect(stopped.onDay(late).single.status(late), DoseStatus.missed);
    expect(stopped.onDay(calendarDay(late, 1)), isEmpty);
  });

  test(
    'an open window crosses midnight without changing the scheduled day',
    () {
      final atNight = DateTime(2026, 12, 2, 23, 30);
      final afterMidnight = DateTime(2026, 12, 3, 0, 30);
      final book = const DoseBook().saveMedicine(draft('예시 약', 1410), atNight);
      final yesterday = book.near(afterMidnight).first;
      expect(yesterday.due, atNight);
      final updated = book.record(yesterday.key, afterMidnight);
      expect(updated.onDay(atNight).single.takenAt, afterMidnight);
    },
  );

  test('phone validation normalizes separators and rejects dial controls', () {
    expect(normalizedPhone(' 010-0000-0000 '), '01000000000');
    expect(normalizedPhone('+82 10 0000 0000'), '+821000000000');
    for (final bad in [
      '',
      '119',
      '112',
      '01012345678#',
      '*01012345678',
      '010,1234;5678',
    ]) {
      expect(normalizedPhone(bad), isNull);
    }
  });
}
