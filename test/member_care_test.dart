import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/envelope_photo.dart';
import 'package:yakson_care/family_care.dart';
import 'package:yakson_care/member.dart';
import 'package:yakson_care/phone_setup.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  final now = DateTime(2026, 12, 17, 13, 5);

  /// 혈압약 at 8:00 and 저녁약 at 19:00 since three days ago.
  DoseBook book() {
    final start = DateTime(2026, 12, 14, 6);
    return const DoseBook()
        .saveMedicine((
          name: '혈압약',
          note: '',
          times: [(id: null, minute: 8 * 60)],
          refill: null,
        ), start)
        .saveMedicine((
          name: '저녁약',
          note: '',
          times: [(id: null, minute: 19 * 60)],
          refill: null,
        ), start);
  }

  test('the care records hold every dose of two weeks, today\'s count, the '
      'alarms and the phone\'s alarm settings', () {
    var doses = book();
    final today = doses.onDay(now);
    final yesterday = doses.onDay(DateTime(2026, 12, 16));
    doses = doses
        .record(today.first.key, DateTime(2026, 12, 17, 8, 4), via: 'call')
        .record(
          yesterday.first.key,
          DateTime(2026, 12, 16, 8, 10),
          via: 'alarm',
          proof: true,
        )
        .markUnsure(yesterday.last.key, DateTime(2026, 12, 16, 20));
    final alarms = const AlarmLog()
        .add(
          AlarmEvent(
            'ring',
            DateTime(2026, 11, 30, 8),
            DateTime(2026, 11, 30, 8),
          ),
        )
        .add(
          AlarmEvent(
            'ring',
            DateTime(2026, 12, 17, 8),
            DateTime(2026, 12, 17, 8),
            phone: true,
          ),
        )
        .add(
          AlarmEvent(
            'answer',
            DateTime(2026, 12, 17, 8),
            DateTime(2026, 12, 17, 8, 3, 20),
          ),
        );
    final payload = carePayload(
      participant: 'BG-TEST01',
      secret: 'secret',
      book: doses,
      alarms: alarms,
      setup: const SetupState(exactAlarms: false),
      call: true,
      now: now,
      version: '0.3.7',
    );
    expect(payload['p_participant'], 'BG-TEST01');
    final care = payload['p_care'] as Map<String, Object?>;
    expect(care['day'], '2026-12-17');
    expect(care['appVersion'], '0.3.7');
    expect(care['call'], isTrue);
    expect(care['setup'], {
      'notifications': true,
      'exactAlarms': false,
      'fullScreen': true,
      'battery': true,
    });
    // Today: 혈압약 taken, 저녁약 still to come.
    expect(care['today'], {'total': 2, 'taken': 1, 'missed': 0, 'unsure': 0});

    final list = care['doses'] as List<Map<String, Object?>>;
    // 14, 15, 16 and 17 December, two a day.
    expect(list, hasLength(8));
    expect(list.first, {
      'due': '2026-12-14T08:00:00',
      'medicine': '혈압약',
      'status': 'missed',
    });
    expect(list[4], {
      'due': '2026-12-16T08:00:00',
      'medicine': '혈압약',
      'status': 'taken',
      'takenAt': '2026-12-16T08:10:00',
      'via': 'alarm',
      'proof': true,
    });
    expect(list[5], {
      'due': '2026-12-16T19:00:00',
      'medicine': '저녁약',
      'status': 'unsure',
      'unsureAt': '2026-12-16T20:00:00',
    });
    expect(list[6]['via'], 'call');
    expect(list.last['status'], 'scheduled');

    // Only the last two weeks of alarms go.
    expect(care['alarms'], [
      {
        'kind': 'ring',
        'due': '2026-12-17T08:00:00',
        'at': '2026-12-17T08:00:00',
        'phone': true,
      },
      {
        'kind': 'answer',
        'due': '2026-12-17T08:00:00',
        'at': '2026-12-17T08:03:20',
      },
    ]);
  });

  test('the alarm log keeps two weeks and skips what it cannot read', () {
    var log = const AlarmLog();
    for (var day = 1; day <= 20; day++) {
      final at = DateTime(2026, 12, day, 8);
      log = log.add(AlarmEvent('ring', at, at, call: day.isEven));
    }
    expect(log.events, hasLength(AlarmLog.keepDays));
    expect(log.events.first.at, DateTime(2026, 12, 7, 8));

    final read = AlarmLog.fromJson([
      ...log.toJson(),
      {'kind': 'dance', 'due': '2026-12-20T08:00:00', 'at': '2026-12-20T08:00'},
      {'kind': 'ring'},
      'nonsense',
    ]);
    expect(read.events, hasLength(AlarmLog.keepDays));
    expect(read.events.last.call, isTrue);
    expect(read.events[read.events.length - 2].call, isFalse);
    expect(AlarmLog.fromJson('nonsense').events, isEmpty);
  });

  test('the phone keeps the log and the photos already sent', () async {
    final store = CareStore();
    expect((await store.alarms()).events, isEmpty);
    final at = DateTime(2026, 12, 17, 8);
    await store.writeAlarms(const AlarmLog().add(AlarmEvent('later', at, at)));
    expect((await store.alarms()).events.single.kind, 'later');

    await store.writeSent({
      '2026-11-01T08:00:00',
      '2026-12-16T08:00:00',
      '2026-12-17T08:00:00',
    }, now);
    expect(await store.sent(), {'2026-12-16T08:00:00', '2026-12-17T08:00:00'});
    await store.clearSent();
    expect(await store.sent(), isEmpty);
  });

  test('every proof photo kept is listed by its dose time', () async {
    final photos = ProofPhotos();
    final one = Uint8List.fromList([1, 2, 3]);
    final two = Uint8List.fromList([4, 5, 6]);
    await photos.write(DateTime(2026, 12, 16, 8), one);
    await photos.write(DateTime(2026, 12, 17, 19, 30), two);
    expect(await photos.all(), {
      DateTime(2026, 12, 16, 8): one,
      DateTime(2026, 12, 17, 19, 30): two,
    });
  });

  test('the 약봉투 photos wait on the phone, newest three at most, until the '
      'server has them', () async {
    final store = CareStore();
    expect(await store.envelopes(), isEmpty);
    Envelope bag(int day) => Envelope(DateTime(2026, 12, day, 10, 5), [
      '약 $day',
    ], Uint8List.fromList([0xff, 0xd8, 0xff, day]));
    // Added at once, they still all reach the list in order.
    await Future.wait([
      for (var day = 10; day <= 13; day++) store.addEnvelope(bag(day)),
    ]);
    final waiting = await store.envelopes();
    expect(
      [for (final envelope in waiting) envelope.names.single],
      ['약 11', '약 12', '약 13'],
    );
    expect(waiting.last.at, DateTime(2026, 12, 13, 10, 5));
    expect(waiting.last.jpeg, [0xff, 0xd8, 0xff, 13]);
    await store.removeEnvelope(DateTime(2026, 12, 12, 10, 5));
    expect(
      [for (final envelope in await store.envelopes()) envelope.names.single],
      ['약 11', '약 13'],
    );
    await store.clearEnvelopes();
    expect(await store.envelopes(), isEmpty);
  });

  test('an envelope that cannot be read back is skipped', () {
    expect(Envelope.fromJson(null), isNull);
    expect(Envelope.fromJson({'at': 'soon', 'names': [], 'jpeg': ''}), isNull);
    expect(
      Envelope.fromJson({
        'at': '2026-12-17T10:00:00',
        'names': [],
        'jpeg': '%%',
      }),
      isNull,
    );
    final back = Envelope.fromJson(
      Envelope(DateTime(2026, 12, 17, 10), [
        '혈압약',
      ], Uint8List.fromList([1, 2])).toJson(),
    )!;
    expect(back.at, DateTime(2026, 12, 17, 10));
    expect(back.names, ['혈압약']);
    expect(back.jpeg, [1, 2]);
  });

  test('a 약봉투 photo that fits is sent as it is; others become a smaller '
      'JPEG', () {
    final small = img.encodeJpg(img.Image(width: 40, height: 30), quality: 80);
    expect(identical(shrinkEnvelopeNow(small), small), isTrue);

    final wide = img.encodePng(img.Image(width: 2400, height: 1000));
    final shrunk = shrinkEnvelopeNow(wide)!;
    expect(shrunk.sublist(0, 3), [0xff, 0xd8, 0xff]);
    final back = img.decodeJpg(shrunk)!;
    expect(back.width, envelopeSide);
    expect(back.height, 667);

    final tall = img.encodePng(img.Image(width: 900, height: 2000));
    final upright = img.decodeJpg(shrinkEnvelopeNow(tall)!)!;
    expect(upright.height, envelopeSide);
    expect(upright.width, 720);

    expect(shrinkEnvelopeNow(Uint8List.fromList([1, 2, 3, 4])), isNull);
  });
}
