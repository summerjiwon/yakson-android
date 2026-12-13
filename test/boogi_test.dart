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

  test('petting and feeding have daily limits and check their quests', () {
    var state = const BoogiState(coins: 100);
    for (var i = 0; i < BoogiState.affectionLimit; i++) {
      state = state.pet(now);
    }
    expect(state.canPet(now), isFalse);
    expect(state.pet(now), same(state));
    expect(state.claimedToday(Mission.pet, now), isTrue);
    expect(state.coins, 100 + Mission.pet.coins);

    for (var i = 0; i < BoogiState.mealLimit; i++) {
      state = state.feed(now);
    }
    // Each quest pays once a day, however often 부기 is fed or patted.
    expect(state.coins, 100 + Mission.pet.coins + Mission.feed.coins);
    expect(state.claimedToday(Mission.feed, now), isTrue);
    expect(state.canFeed(now), isFalse);
    expect(state.canFeed(now.add(const Duration(days: 1))), isTrue);
    // No coins are needed to feed 부기.
    expect(const BoogiState().canFeed(now), isTrue);
    expect(const BoogiState().feed(now).coins, Mission.feed.coins);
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

  test('titles grow with the level and a new one is announced', () {
    const start = BoogiState(xp: 380);
    expect(start.level, 4);
    expect(start.title, '새내기 부기');
    expect(start.nextTitle, (title: '단골 부기', level: 5));
    const next = BoogiState(xp: 400);
    expect(next.title, '단골 부기');
    expect(start.levelUp(next), '두두등장! 부기가 레벨 5가 됐어요! 이제 「단골 부기」예요!');
    expect(
      next.levelUp(const BoogiState(xp: 500), lead: '혈압약 기록 완료, '),
      '두두등장! 혈압약 기록 완료, 부기가 레벨 6이 됐어요!',
    );
    expect(next.levelUp(const BoogiState(xp: 450)), isNull);
    expect(BoogiState.titleAt(10), '든든 부기');
    expect(BoogiState.titleAt(20), '으뜸 부기');
    expect(BoogiState.titleAt(99), '부산 명예 부기');
    expect(const BoogiState(xp: 2900).nextTitle, isNull);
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

  test('listening comes back for phones that turned the beeping one off', () {
    final saved = const BoogiState(ear: false).toJson();
    expect(BoogiState.fromJson(saved).ear, isFalse);
    // 0.2.8 kept it as "listen"; that "off" was for the beeping recognizer.
    final old = {...saved}..remove('hear');
    old['listen'] = false;
    expect(BoogiState.fromJson(old).ear, isTrue);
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

  test('finished supplies come grouped by the day they ran out', () {
    var book = const DoseBook()
        .saveMedicine(draft('감기약', 510, refill: DateTime(2026, 12, 1)), now)
        .saveMedicine(draft('기침약', 600, refill: DateTime(2026, 12, 1)), now)
        .saveMedicine(draft('소화제', 700, refill: DateTime(2026, 12, 2)), now)
        .saveMedicine(draft('혈압약', 800, refill: DateTime(2026, 12, 3)), now)
        .saveMedicine(draft('영양제', 900), now);
    final finished = book.finished(now);
    expect(finished.map((item) => item.day), [
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 2),
    ]);
    expect(finished.first.medicines.map((item) => item.name), ['감기약', '기침약']);

    final ids = {for (final item in finished.first.medicines) item.id};
    book = book.withRefill(ids, DateTime(2026, 12, 9));
    expect(book.finished(now).single.medicines.single.name, '소화제');
    expect(
      book.medicines
          .where((item) => ids.contains(item.id))
          .map((item) => item.refill),
      everyElement(DateTime(2026, 12, 9)),
    );

    final stopped = book.stop(book.medicines[2], now);
    expect(stopped.finished(now), isEmpty);
    expect(stopped.medicines[2].daysLeft(now), isNull);
    expect(stopped.medicines[2].daysLeftOn(now), 0);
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
