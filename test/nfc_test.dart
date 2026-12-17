import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

typedef NdefRecord = ({int tnf, String type, List<int> payload});

/// The records of an NDEF message made of short records.
List<NdefRecord> records(List<int> bytes) {
  final found = <NdefRecord>[];
  var at = 0;
  while (at < bytes.length) {
    final header = bytes[at];
    expect(header & 0x10, 0x10, reason: 'short record');
    expect(header & 0x08, 0, reason: 'no id');
    final typeLength = bytes[at + 1];
    final payloadLength = bytes[at + 2];
    final typeStart = at + 3;
    final payloadStart = typeStart + typeLength;
    found.add((
      tnf: header & 0x07,
      type: String.fromCharCodes(bytes.sublist(typeStart, payloadStart)),
      payload: bytes.sublist(payloadStart, payloadStart + payloadLength),
    ));
    at = payloadStart + payloadLength;
    // Message Begin on the first record only, Message End on the last only.
    expect(header & 0x80 != 0, found.length == 1, reason: 'MB');
    expect(header & 0x40 != 0, at == bytes.length, reason: 'ME');
  }
  return found;
}

/// The link in a well-known URI record.
Uri link(NdefRecord record) {
  expect(record.tnf, 1);
  expect(record.type, 'U');
  const prefixes = {
    1: 'http://www.',
    2: 'https://www.',
    3: 'http://',
    4: 'https://',
  };
  final prefix = prefixes[record.payload.first] ?? '';
  return Uri.parse(prefix + String.fromCharCodes(record.payload.sublist(1)));
}

/// The install tag, the keyring and the Android app must agree: both tags
/// hold the download link, the keyring adds an Android Application Record so
/// a phone with the app opens it (Chrome also takes every http(s) tag), and
/// the app claims the link. The iPhone repository has none of these files.
void main() {
  const installTag = 'store/nfc/boogi-app.ndef';
  const keyring = 'store/nfc/boogi-keyring.ndef';
  const adminTag = 'store/nfc/boogi-admin.ndef';
  const manifest = 'android/app/src/main/AndroidManifest.xml';
  const gradle = 'android/app/build.gradle.kts';
  final android = [
    installTag,
    keyring,
    adminTag,
    manifest,
    gradle,
  ].every((path) => File(path).existsSync());
  const download =
      'https://github.com/summerjiwon/yakson-android/raw/app-download/boogi-app.apk';

  test('the install tag holds only the app download link', () {
    final message = records(File(installTag).readAsBytesSync());
    expect(message, hasLength(1));
    expect(link(message.single).toString(), download);
  }, skip: !android);

  test('the keyring holds the link, then the app record', () {
    final bytes = File(keyring).readAsBytesSync();
    final message = records(bytes);
    expect(message, hasLength(2));
    expect(link(message.first).toString(), download);
    final aar = message.last;
    expect(aar.tnf, 4, reason: 'external type');
    expect(aar.type, 'android.com:pkg');
    final id = RegExp(
      r'applicationId = "([^"]+)"',
    ).firstMatch(File(gradle).readAsStringSync())!.group(1);
    expect(String.fromCharCodes(aar.payload), id);
    // NTAG213 holds 144 bytes; the message plus its TLV must fit.
    expect(bytes.length + 3, lessThanOrEqualTo(144));
  }, skip: !android);

  test('a tap with the link opens the installed app, not a page', () {
    final text = File(manifest).readAsStringSync();
    final filter = RegExp(
      r'<intent-filter>((?:(?!</intent-filter>).)*?android\.nfc\.action\.NDEF_DISCOVERED.*?)</intent-filter>',
      dotAll: true,
    ).firstMatch(text);
    expect(filter, isNotNull, reason: 'NDEF_DISCOVERED filter');
    final body = filter!.group(1)!;
    expect(body, contains('android.intent.category.DEFAULT'));
    String attribute(String name) =>
        RegExp('android:$name="([^"]*)"').firstMatch(body)!.group(1)!;
    final tagLink = Uri.parse(download);
    expect(attribute('scheme'), tagLink.scheme);
    expect(attribute('host'), tagLink.host);
    expect(tagLink.path, startsWith(attribute('pathPrefix')));
    // The old-phone file comes from the same folder.
    expect(
      '/summerjiwon/yakson-android/raw/app-download/boogi-app-old.apk',
      startsWith(attribute('pathPrefix')),
    );
    // Flutter would push the link as a route; the app has none to show.
    expect(
      RegExp(
        r'android:name="flutter_deeplinking_enabled"\s+android:value="false"',
      ).hasMatch(text),
      isTrue,
    );
  }, skip: !android);

  test('the admins\' smart tok holds only the admin site, opened in the '
      'browser', () {
    final bytes = File(adminTag).readAsBytesSync();
    final message = records(bytes);
    expect(message, hasLength(1), reason: 'no app record');
    final admin = link(message.single);
    expect(admin.toString(), 'https://summerjiwon.github.io/yakson-android/');
    expect(bytes.length + 3, lessThanOrEqualTo(144));
    // The 부기 app does not take the admin site's link.
    final filter = RegExp(
      r'android\.nfc\.action\.NDEF_DISCOVERED.*?android:host="([^"]*)"',
      dotAll: true,
    ).firstMatch(File(manifest).readAsStringSync())!;
    expect(admin.host, isNot(filter.group(1)));
    // The same address is written down for typing into NFC Tools.
    expect(
      File('store/nfc/README.md').readAsStringSync(),
      contains(admin.toString()),
    );
  }, skip: !android);
}
