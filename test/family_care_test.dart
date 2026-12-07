import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yakson_care/dose.dart';
import 'package:yakson_care/family_care.dart';

void main() {
  final now = DateTime(2026, 12, 2, 12, 0);
  MedicineDraft draft(String name, List<int> minutes) => (
    name: name,
    note: '',
    times: [for (final minute in minutes) (id: null, minute: minute)],
    refill: null,
  );

  test(
    'care slots join medicines at one time and settle only when all are',
    () {
      final book = const DoseBook()
          .saveMedicine(draft('혈압약', [480, 1140]), DateTime(2026, 12, 1))
          .saveMedicine(draft('당뇨약', [480]), DateTime(2026, 12, 1));
      final morning = book.onDay(now).where((dose) => dose.due.hour == 8);
      final one = book.record(morning.first.key, DateTime(2026, 12, 2, 8, 10));
      var slots = careSlots(one, now);
      expect(slots.length, 6);
      expect(slots.first.label, '오전 8:00');
      expect(slots.first.done, isFalse);
      final both = one.record(morning.last.key, DateTime(2026, 12, 2, 8, 20));
      slots = careSlots(both, now);
      expect(slots.first.done, isTrue);
      expect(slots[1].label, '오후 7:00');
      expect(slots[1].done, isFalse);
      expect(slots.map((slot) => slot.key).toSet().length, slots.length);
    },
  );

  test('an unsure answer settles the slot so no missed alert follows', () {
    final book = const DoseBook().saveMedicine(
      draft('혈압약', [480]),
      DateTime(2026, 12, 1),
    );
    final dose = book.onDay(now).single;
    final unsure = book.markUnsure(dose.key, DateTime(2026, 12, 2, 8, 30));
    expect(careSlots(unsure, now).first.done, isTrue);
  });

  test('alert words carry times only, never medicine names', () {
    for (final alert in CareAlert.values) {
      final words = careMessage(alert, '어머니', detail: '오전 8:00');
      expect('${words.title}${words.message}', contains('어머니'));
      expect('${words.title}${words.message}', isNot(contains('약통')));
    }
    expect(careMessage(CareAlert.help, '어머니').priority, 5);
    expect(careMessage(CareAlert.unsure, '어머니').priority, 3);
  });

  test('topics are long, random and checked', () {
    final topic = newCareTopic(Random(1));
    expect(validCareTopic(topic), isTrue);
    expect(topic.length, 'boogi-'.length + 22);
    expect(newCareTopic(Random(2)), isNot(topic));
    expect(validCareTopic('boogi-short'), isFalse);
    expect(validCareTopic('mytopic-abcdefghijklmnopqrstuv'), isFalse);
  });

  test('a care link round-trips and refuses a bad topic', () {
    const link = CareLink(
      topic: 'boogi-abcdefghijkmnpqrstuvwx',
      callName: '할머니',
      id: 'row',
      secret: 'secret',
    );
    final back = CareLink.fromJson(
      jsonDecode(jsonEncode(link.toJson())) as Map<String, dynamic>,
    );
    expect(back.topic, link.topic);
    expect(back.watched, isTrue);
    expect(back.url, 'https://ntfy.sh/boogi-abcdefghijkmnpqrstuvwx');
    expect(
      () => CareLink.fromJson({'topic': 'other', 'callName': '어머니'}),
      throwsFormatException,
    );
  });

  test('alerts go to ntfy as JSON and the server gets times only', () async {
    final sent = <http.Request>[];
    final alerts = CareAlerts(
      MockClient((request) async {
        sent.add(request);
        if (request.url.path.endsWith('boogi_care_link')) {
          return http.Response('{"id":"row-9","secret":"s3"}', 200);
        }
        return http.Response('true', 200);
      }),
    );
    const plain = CareLink(
      topic: 'boogi-abcdefghijkmnpqrstuvwx',
      callName: '어머니',
    );
    await alerts.send(plain, CareAlert.help);
    expect(sent.single.url.toString(), 'https://ntfy.sh/');
    final body = jsonDecode(sent.single.body) as Map<String, dynamic>;
    expect(body['topic'], plain.topic);
    expect(body['title'], '어머니께서 도와주세요를 누르셨어요');

    await alerts.sync(plain, const [], now);
    expect(sent.length, 1, reason: 'no server row yet, nothing to sync');

    final watched = await alerts.watch(plain);
    expect(watched.id, 'row-9');
    expect(sent.last.headers['apikey'], startsWith('sb_publishable_'));

    final book = const DoseBook().saveMedicine(
      draft('혈압약', [480]),
      DateTime(2026, 12, 1),
    );
    await alerts.sync(watched, careSlots(book, now), now);
    final sync = jsonDecode(sent.last.body) as Map<String, dynamic>;
    expect(sync['p_id'], 'row-9');
    expect(sync['p_secret'], 's3');
    expect(sync['p_offset'], now.timeZoneOffset.inMinutes);
    expect((sync['p_slots'] as List).length, 3);
    expect(sent.last.body, isNot(contains('혈압약')));
  });

  test('a failed alert says so in plain words', () async {
    final alerts = CareAlerts(
      MockClient((request) async => http.Response('busy', 429)),
    );
    expect(
      () => alerts.send(
        const CareLink(topic: 'boogi-abcdefghijkmnpqrstuvwx', callName: '어머니'),
        CareAlert.test,
      ),
      throwsA(isA<CareException>()),
    );
  });

  test('family voice messages take turns and stop at five', () {
    var book = const VoiceNoteBook();
    expect(book.current, isNull);
    for (var i = 0; i < 6; i++) {
      book = book.add(VoiceNote('$i', '딸', '/n/$i.m4a', now));
    }
    expect(book.notes.length, VoiceNoteBook.limit);
    expect(book.full, isTrue);
    expect(book.current!.id, '0');
    book = book.played();
    expect(book.current!.id, '1');
    book = book.remove('1');
    expect(book.current!.id, '2');
    final back = VoiceNoteBook.fromJson(
      jsonDecode(jsonEncode(book.toJson())) as Map<String, dynamic>,
    );
    expect(back.notes.map((note) => note.id), ['0', '2', '3', '4']);
    expect(back.turn, 1);
  });
}
