import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/ai.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/family_care.dart';
import 'package:yakson_care/health.dart';
import 'package:yakson_care/lab.dart';
import 'package:yakson_care/medicine_group.dart';
import 'package:yakson_care/outing.dart';

MedicineDraft draft(String name, {List<int> minutes = const [510]}) => (
  name: name,
  note: '',
  times: [for (final minute in minutes) (id: null, minute: minute)],
  refill: null,
);

void main() {
  final now = DateTime(2026, 12, 2, 8, 30);

  group('medicine groups', () {
    test('names from a pill bag find their group', () {
      expect(guessGroup('슈가메트서방정 50/1000mg'), MedicineGroup.diabetes);
      expect(guessGroup('듀비메트서방정'), MedicineGroup.diabetes);
      expect(guessGroup('다이크로질정'), MedicineGroup.pressure);
      expect(guessGroup('리피토정 10mg'), MedicineGroup.lipid);
      expect(guessGroup('아스피린프로텍트정'), MedicineGroup.heart);
      expect(guessGroup('알마겔정'), MedicineGroup.stomach);
      expect(guessGroup('애니코프캡슐'), MedicineGroup.cold);
      expect(guessGroup('소론도정'), MedicineGroup.allergy);
      expect(guessGroup('메트포르민'), MedicineGroup.diabetes);
      expect(guessGroup('암로디핀'), MedicineGroup.pressure);
      expect(guessGroup('처음 보는 약'), isNull);
    });

    test('medicines are put together by group, in a fixed order', () {
      final groups = groupBy<String>([
        '다이크로질정',
        '슈가메트서방정',
        '처음 보는 약',
        '듀비메트서방정',
      ], (name) => guessGroup(name) ?? MedicineGroup.other);
      expect(groups.map((entry) => entry.$1), [
        MedicineGroup.diabetes,
        MedicineGroup.pressure,
        MedicineGroup.other,
      ]);
      expect(groups.first.$2, ['슈가메트서방정', '듀비메트서방정']);
      expect(groupSummary(groups), '당뇨약 2개 · 혈압약 1개 · 그 밖의 약 1개');
    });

    test('a group picked by hand wins over the name and is kept', () {
      final book = const DoseBook().saveMedicine(
        draft('처음 보는 약'),
        now,
        group: MedicineGroup.pressure,
      );
      final medicine = book.medicines.single;
      expect(medicine.kind, MedicineGroup.pressure);
      // Saving again without a group keeps the one picked.
      final edited = book.saveMedicine(
        draft('처음 보는 약', minutes: [540]),
        now,
        previous: medicine,
      );
      expect(edited.medicines.single.kind, MedicineGroup.pressure);
      final again = DoseBook.fromJson(
        jsonDecode(jsonEncode(edited.toJson())) as Map<String, dynamic>,
      );
      expect(again.medicines.single.group, MedicineGroup.pressure);
      expect(again.groupOf(again.onDay(now).single), MedicineGroup.pressure);

      final guessed = const DoseBook().saveMedicine(draft('리피토정'), now);
      expect(guessed.medicines.single.group, isNull);
      expect(guessed.medicines.single.kind, MedicineGroup.lipid);
      final named = guessed.withGroups({
        guessed.medicines.single.id: MedicineGroup.heart,
      });
      expect(named.medicines.single.kind, MedicineGroup.heart);
    });

    test('부기 AI answers are kept only for the names asked', () {
      const text =
          '{"medicines":[{"name":"처음 보는 약","group":"pressure"},'
          '{"name":"다른 약","group":"diabetes"},'
          '{"name":"모르는 약","group":"nonsense"}]}';
      expect(parseGroups(text, ['처음 보는 약', '모르는 약']), {
        '처음 보는 약': MedicineGroup.pressure,
      });
      expect(parseGroups('not json', ['처음 보는 약']), isEmpty);
    });
  });

  group('coins for a dose', () {
    test('one time slot pays once: 10 coins, or 20 with a photo', () {
      final due = DateTime(2026, 12, 2, 8, 30);
      final key = slotKey(due);
      expect(key, slotKey(DateTime(2026, 12, 2, 8, 30, 20)));
      expect(key, isNot(slotKey(DateTime(2026, 12, 3, 8, 30))));

      final plain = const BoogiState().rewardDose(key, now);
      expect(plain.coins, BoogiState.dosePay);
      expect(BoogiState.dosePay, 10);
      expect(plain.rewardDose(key, now, photo: true).coins, plain.coins);

      final photo = const BoogiState().rewardDose(key, now, photo: true);
      expect(photo.coins, BoogiState.photoPay);
      expect(BoogiState.photoPay, 20);
      expect(photo.xp, greaterThan(plain.xp));
    });

    test('a photo-proved dose keeps the mark', () {
      final book = const DoseBook().saveMedicine(draft('혈압약'), now);
      final key = book.onDay(now).single.key;
      final taken = book.record(key, now, via: 'call', proof: true);
      final again = DoseBook.fromJson(
        jsonDecode(jsonEncode(taken.toJson())) as Map<String, dynamic>,
      );
      final dose = again.onDay(now).single;
      expect(dose.proof, isTrue);
      expect(dose.via, 'call');
      expect(book.record(key, now).onDay(now).single.proof, isFalse);
    });

    test('proof photos stay a week on the phone', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final photos = ProofPhotos();
      final photo = Uint8List.fromList([1, 2, 3]);
      await photos.write(DateTime(2026, 11, 20, 8, 30), photo);
      await photos.write(DateTime(2026, 12, 2, 8, 30), photo);
      expect(await photos.on(now), {510: photo});
      expect(await photos.on(DateTime(2026, 11, 20)), isEmpty);
      final keys = await SharedPreferencesAsync().getKeys();
      expect(keys.where((key) => key.startsWith(ProofPhotos.prefix)), [
        '${ProofPhotos.prefix}2026-12-02.510',
      ]);
    });
  });

  group('outing quest', () {
    const home = (lat: 35.1796, lon: 129.0756);
    // About 110 m and 330 m north of home.
    const near = (lat: 35.1806, lon: 129.0756);
    const far = (lat: 35.1826, lon: 129.0756);

    test('metres between two spots', () {
      expect(metresBetween(home, near), closeTo(111, 2));
      expect(metresBetween(home, far), closeTo(334, 3));
      expect(metresBetween(home, home), 0);
    });

    test('leaving 200 m from where the day started completes it', () {
      final start = const OutingCheck(on: true).add(home, now);
      expect(start.start, home);
      expect(start.doneOn(now), isFalse);
      expect(start.endsAt(now), now.add(OutingCheck.window));

      final short = start.add(near, now.add(const Duration(hours: 1)));
      expect(short.doneOn(now), isFalse);
      expect(short.farthest, closeTo(111, 2));

      final out = short.add(far, now.add(const Duration(hours: 3)));
      expect(out.doneOn(now), isTrue);
      expect(out.doneAt, now.add(const Duration(hours: 3)));
      // Coming home does not undo it.
      expect(
        out.add(home, now.add(const Duration(hours: 4))).doneOn(now),
        true,
      );

      final saved = OutingCheck.fromJson(
        jsonDecode(jsonEncode(out.toJson())) as Map<String, dynamic>,
      );
      expect(saved.start, home);
      expect(saved.doneOn(now), isTrue);
    });

    test('only within ten hours, and each day starts again', () {
      final start = const OutingCheck(on: true).add(home, now);
      final late = start.add(far, now.add(const Duration(hours: 11)));
      expect(late.doneOn(now), isFalse);

      final tomorrow = DateTime(2026, 12, 3, 9);
      final next = late.add(far, tomorrow);
      expect(next.start, far, reason: 'a new day has a new start');
      expect(next.doneOn(tomorrow), isFalse);
      expect(late.forDay(tomorrow).start, isNull);
    });

    test('turning it off forgets the place', () {
      final start = const OutingCheck(on: true).add(home, now);
      final off = start.turned(false);
      expect(off.on, isFalse);
      expect(off.start, isNull);
      expect(off.toJson().containsKey('start'), isFalse);
    });
  });

  group('living-lab records', () {
    final lab = LabProfile(
      joined: DateTime(2026, 11, 30, 10),
      ageBand: '70-74',
      sex: 'female',
      alone: true,
      conditions: const {'bp', 'diabetes'},
      phoneSkill: 'some',
      pre: LabSurvey(
        missedDays: 3,
        forget: 2,
        confidence: 2,
        at: DateTime(2026, 11, 30, 10),
      ),
    );

    test('the profile and survey keep their answers', () {
      final again = LabProfile.fromJson(
        jsonDecode(jsonEncode(lab.toJson())) as Map<String, dynamic>,
      );
      expect(again.ageBand, '70-74');
      expect(again.alone, isTrue);
      expect(again.conditions, {'bp', 'diabetes'});
      expect(again.pre!.missedDays, 3);
      expect(again.described, isTrue);
      expect(
        () => LabSurvey.fromJson({
          'missedDays': 9,
          'forget': 0,
          'confidence': 1,
          'at': '2026-12-01T00:00:00.000',
        }),
        throwsFormatException,
      );
      final odd = LabProfile.fromJson({
        'ageBand': 'old',
        'conditions': ['x'],
      });
      expect(odd.ageBand, isEmpty);
      expect(odd.conditions, isEmpty);
      expect(odd.taking, isFalse);
    });

    test('the end survey comes after four weeks', () {
      expect(lab.dayOf(DateTime(2026, 11, 30, 23)), 1);
      expect(lab.dayOf(now), 3);
      expect(lab.endDue(DateTime(2026, 12, 27)), isFalse);
      expect(lab.endDue(DateTime(2026, 12, 28)), isTrue);
      expect(const LabProfile().endDue(DateTime(2027)), isFalse);
      final opened = lab.opened(now).opened(now);
      expect(opened.opens['2026-12-02'], 2);
    });

    test('the app version matches pubspec.yaml', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(
        r'^version: (\S+)\+',
        multiLine: true,
      ).firstMatch(pubspec)!.group(1);
      expect(appVersion, version);
    });

    test('records carry group, photo proof and outing, never a place', () {
      final book = const DoseBook()
          .saveMedicine(draft('슈가메트서방정'), DateTime(2026, 11, 29))
          .saveMedicine(draft('혈압약', minutes: [480]), DateTime(2026, 11, 29));
      final yesterday = DateTime(2026, 12, 1, 8, 40);
      var taken = book;
      for (final dose in book.onDay(yesterday)) {
        taken = taken.record(
          dose.key,
          yesterday,
          via: 'call',
          proof: dose.name == '혈압약',
        );
      }
      final health = const HealthLog().put(
        DateTime(2026, 12, 1),
        const HealthDay(outing: true),
      );
      Map<String, Object?> payload({required bool outing}) => labPayload(
        participant: 'BG-TEST01',
        secret: 's' * 40,
        lab: lab,
        district: '해운대구',
        book: taken,
        health: health,
        boogi: const BoogiState(),
        now: now,
        os: 'android',
        outing: outing,
      );
      final sent = payload(outing: true);
      final doses = sent['p_doses']! as List<Map<String, Object?>>;
      final takenDoses = doses
          .where((dose) => dose['status'] == 'taken')
          .toList();
      expect(takenDoses, hasLength(2));
      final pressure = takenDoses.firstWhere(
        (dose) => dose['medicine'] == '혈압약',
      );
      expect(pressure['via'], 'call');
      expect(pressure['proof'], isTrue);
      expect(pressure['group'], 'pressure');
      final sugar = takenDoses.firstWhere(
        (dose) => dose['medicine'] == '슈가메트서방정',
      );
      expect(sugar.containsKey('proof'), isFalse);
      expect(sugar['group'], 'diabetes');

      final days = sent['p_days']! as List<Map<String, Object?>>;
      expect(days.map((day) => day['day']), [
        '2026-11-30',
        '2026-12-01',
        '2026-12-02',
      ]);
      expect(days.map((day) => day['outing']), [false, true, false]);
      final off =
          payload(outing: false)['p_days']! as List<Map<String, Object?>>;
      expect(off.map((day) => day['outing']), [null, true, null]);

      final profile = sent['p_profile']! as Map<String, Object?>;
      final medicines = profile['medicines']! as List<Map<String, Object?>>;
      expect(medicines.map((medicine) => medicine['group']), [
        'diabetes',
        'pressure',
      ]);
      expect(profile['appVersion'], appVersion);
      final text = jsonEncode(sent);
      expect(text, isNot(contains('"lat"')));
      expect(text, isNot(contains('"lon"')));
    });
  });
}
