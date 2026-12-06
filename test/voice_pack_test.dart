import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/speech.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final lines =
      (jsonDecode(File('tools/voice_lines.json').readAsStringSync())
              as Map<String, dynamic>)
          .cast<String, String>();

  test('every recorded line has its file, named as the app looks it up', () {
    expect(lines, isNotEmpty);
    for (final MapEntry(key: text, value: file) in lines.entries) {
      expect(file, '${stableHash(text)}.m4a', reason: text);
      expect(File('assets/voice/$file').existsSync(), isTrue, reason: text);
    }
    final files = Directory('assets/voice').listSync().whereType<File>();
    expect(files.length, lines.length, reason: 'no stray recordings');
  });

  test('the app finds the recording of a fixed line only', () async {
    for (final MapEntry(key: line, value: file) in lines.entries) {
      expect(await voicePackAsset(line), 'assets/voice/$file');
    }
    expect(await voicePackAsset('보라님, 혈압약 드실 시간이에요.'), isNull);
  });

  test('recordings play unless another voice was chosen', () {
    expect(const AppSettings().voice.usesPack, isTrue);
    expect(const AppSettings(voicePack: false).voice.usesPack, isFalse);
    const ai = AppSettings(aiKey: 'k', voiceAi: true);
    expect(ai.voice.usesPack, isTrue, reason: 'the same voice as the pack');
    expect(ai.copyWith(aiVoice: 'Puck').voice.usesPack, isFalse);
    expect(
      const AppSettings(voiceCloud: true, cloudKey: 'k').voice.usesPack,
      isFalse,
    );
    final saved = AppSettings.fromJson(
      const AppSettings(voicePack: false).toJson(),
    );
    expect(saved.voicePack, isFalse);
    final legacy = const AppSettings().toJson()..remove('voicePack');
    expect(AppSettings.fromJson(legacy).voicePack, isTrue);
  });
}
