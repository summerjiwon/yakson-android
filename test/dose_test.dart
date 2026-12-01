import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/dose.dart';

void main() {
  final day = DateTime(2026, 11, 30);
  final morning = Dose(day, DoseSlot.morning);
  const host = 'yakson.example';
  final tag = Uri.https(host, '/tag/demo-pillbox');
  final log = DoseLog(DateTime(2026, 11, 30, 8, 34), DoseMethod.nfc);

  test(
    'a registered tag opens the selected dose on both window boundaries',
    () {
      for (final time in [morning.start, morning.due, morning.end]) {
        final result = DosePlan(time, {}).read(tag, host);
        expect(result.state, TagState.ready);
        expect(result.dose?.id, morning.id);
      }
    },
  );

  test('repeat tags preserve the record within and after the time window', () {
    for (final time in [log.at, DateTime(2026, 11, 30, 12)]) {
      final plan = DosePlan(time, {morning.id: log});
      final result = plan.read(tag, host);
      expect(result.state, TagState.alreadyRecorded);
      expect(result.dose?.id, morning.id);
      expect(plan.next.slot, DoseSlot.evening);
    }
  });

  test('an unlogged afternoon tap cannot record an expired morning dose', () {
    final plan = DosePlan(DateTime(2026, 11, 30, 12), {});
    final result = plan.read(tag, host);
    expect(result.state, TagState.outsideWindow);
    expect(result.dose?.slot, DoseSlot.evening);
  });

  test('only an unrecorded dose past the end of its window is missed', () {
    final afterEnd = morning.end.add(const Duration(milliseconds: 1));
    expect(DosePlan(morning.end, {}).isMissed(morning), isFalse);
    expect(DosePlan(afterEnd, {}).isMissed(morning), isTrue);
    expect(DosePlan(afterEnd, {morning.id: log}).isMissed(morning), isFalse);
  });

  test('unregistered and malformed links never select a dose', () {
    final plan = DosePlan(log.at, {});
    for (final invalid in [
      null,
      Uri.parse('https://other.example/tag/demo-pillbox'),
      Uri.parse('http://yakson.example/tag/demo-pillbox'),
      Uri.parse('https://yakson.example/tag/unregistered'),
      Uri.parse('https://yakson.example/tag/demo-pillbox?user=1'),
    ]) {
      expect(plan.read(invalid, host).state, TagState.unknown);
    }
  });

  test('next dose rolls across the month boundary', () {
    final plan = DosePlan(DateTime(2026, 11, 30, 23), {});
    expect(plan.next.id, '2026-12-1/dawn');
  });
}
