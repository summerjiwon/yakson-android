import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/health.dart';

MedicineDraft draft(String name, int minute, {DateTime? refill}) =>
    (name: name, note: '', times: [(id: null, minute: minute)], refill: refill);

void main() {
  final now = DateTime(2026, 12, 2, 8, 30);

  test('a dose pays coins once and missions pay once a day', () {
    final key = '3/${calendarDay(now).toIso8601String()}';
    final paid = const BoogiState().rewardDose(key, now);
    expect(paid.coins, BoogiState.dosePay);
    expect(paid.xp, BoogiState.doseXp);
    expect(paid.rewardDose(key, now), same(paid));

    final attended = paid.claim(Mission.attendance, now);
    expect(attended.coins, paid.coins + Mission.attendance.coins);
    expect(attended.claim(Mission.attendance, now), same(attended));

    final tomorrow = now.add(const Duration(days: 1));
    expect(attended.claimedToday(Mission.attendance, tomorrow), isFalse);
    expect(
      attended.claim(Mission.attendance, tomorrow).coins,
      attended.coins + Mission.attendance.coins,
    );
  });

  test('petting and feeding have daily limits and feeding is free', () {
    var state = const BoogiState(coins: 100);
    for (var i = 0; i < BoogiState.affectionLimit; i++) {
      state = state.pet(now);
    }
    expect(state.canPet(now), isFalse);
    expect(state.pet(now), same(state));

    for (var i = 0; i < BoogiState.mealLimit; i++) {
      state = state.feed(now);
    }
    expect(state.coins, 100);
    expect(state.canFeed(now), isFalse);
    expect(state.canFeed(now.add(const Duration(days: 1))), isTrue);
    // No coins are needed to feed 부기.
    expect(const BoogiState().canFeed(now), isTrue);
    expect(const BoogiState().feed(now).coins, 0);
  });

  test('outfits are bought once with enough coins, then worn', () {
    final hanbok = outfitById('hanbok');
    expect(const BoogiState(coins: 10).buy(hanbok).owned, {'base'});
    final bought = BoogiState(coins: hanbok.price).buy(hanbok);
    expect(bought.coins, 0);
    expect(bought.outfit, 'hanbok');
    expect(bought.buy(hanbok), same(bought));
    expect(bought.wear(outfits.first).outfit, 'base');
    expect(bought.wear(outfitById('suit')).outfit, 'hanbok');
  });

  test('level grows every 100 points and state survives a round trip', () {
    final state = const BoogiState(
      coins: 42,
      xp: 230,
      owned: {'base', 'farmer'},
      outfit: 'farmer',
      voice: false,
    ).claim(Mission.water, now);
    expect(state.level, 3);
    final copy = BoogiState.fromJson(state.toJson());
    expect(copy.coins, state.coins);
    expect(copy.level, 3);
    expect(copy.outfit, 'farmer');
    expect(copy.voice, isFalse);
    expect(copy.claimedToday(Mission.water, now), isTrue);
    expect(
      () => BoogiState.fromJson({...state.toJson(), 'coins': -1}),
      throwsFormatException,
    );
  });

  test('an unsure answer is kept, never counted as taken', () {
    final book = const DoseBook().saveMedicine(draft('혈압약', 510), now);
    final dose = book.onDay(now).single;
    final unsure = book.markUnsure(dose.key, now);
    final saved = DoseBook.fromJson(unsure.toJson()).onDay(now).single;
    expect(saved.status(now), DoseStatus.unsure);
    expect(saved.canRecord(now), isFalse);
    expect(unsure.record(dose.key, now), same(unsure));
    expect(unsure.tally(now, now), (taken: 0, settled: 1, total: 1));
  });

  test('refill day counts down and survives a round trip', () {
    final book = const DoseBook().saveMedicine(
      draft('당뇨약', 510, refill: DateTime(2026, 12, 4)),
      now,
    );
    final medicine = DoseBook.fromJson(book.toJson()).medicines.single;
    expect(medicine.daysLeft(now), 2);
    expect(medicine.daysLeft(DateTime(2026, 12, 5, 9)), -1);
    expect(book.stop(medicine, now).medicines.single.daysLeft(now), isNull);
  });

  test('health days round trip and the latest value is found', () {
    final log = const HealthLog()
        .put(
          now.subtract(const Duration(days: 2)),
          const HealthDay(systolic: 130, diastolic: 85),
        )
        .put(
          now,
          const HealthDay(
            water: 3,
            meals: {Meal.breakfast},
            weight: 58.5,
            checked: true,
            symptoms: {Symptom.dizzy},
          ),
        );
    final copy = HealthLog.fromJson(log.toJson());
    expect(copy.on(now).water, 3);
    expect(copy.on(now).meals, {Meal.breakfast});
    expect(copy.on(now).symptoms, {Symptom.dizzy});
    expect(copy.latest(now, (day) => day.systolic)?.$2, 130);
    expect(copy.latest(now, (day) => day.weight), (dayKey(now), 58.5));
    expect(copy.latest(now, (day) => day.glucose), isNull);
  });
}
