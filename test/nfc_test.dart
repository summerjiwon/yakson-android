import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The NFC keyring and the Android app must agree on one link: the tag holds
/// it (store/nfc/boogi-app.ndef), and the app claims it so a tap opens 부기
/// where the app is installed. The iPhone repository has neither file.
void main() {
  const tag = 'store/nfc/boogi-app.ndef';
  const manifest = 'android/app/src/main/AndroidManifest.xml';
  final android = File(tag).existsSync() && File(manifest).existsSync();

  /// The link in a one-record NDEF message holding a URI record.
  Uri tagLink() {
    final bytes = File(tag).readAsBytesSync();
    // Short record, type 'U', one byte of type, payload length in byte 2.
    expect(bytes[0] & 0x10, 0x10, reason: 'short record');
    expect(String.fromCharCode(bytes[3]), 'U');
    final payload = bytes.sublist(4, 4 + bytes[2]);
    const prefixes = {
      1: 'http://www.',
      2: 'https://www.',
      3: 'http://',
      4: 'https://',
    };
    final prefix = prefixes[payload.first] ?? '';
    return Uri.parse(prefix + String.fromCharCodes(payload.sublist(1)));
  }

  test('the keyring holds the app download link', () {
    expect(
      tagLink().toString(),
      'https://github.com/summerjiwon/yakson-android/raw/app-download/boogi-app.apk',
    );
  }, skip: !android);

  test('a keyring tap opens the installed app, not a page', () {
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
    final link = tagLink();
    expect(attribute('scheme'), link.scheme);
    expect(attribute('host'), link.host);
    expect(link.path, startsWith(attribute('pathPrefix')));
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
}
