import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// How 부기 sounds on the phone's own speech engine.
enum VoiceStyle {
  cute('귀여운 부기', '높고 밝게, 조금 천천히', 1.4, .48),
  clear('또박또박', '보통 높이로 또박또박', 1.12, .42),
  calm('차분하게', '낮고 느리게', .95, .38);

  const VoiceStyle(this.label, this.hint, this.pitch, this.rate);

  final String label;
  final String hint;

  /// flutter_tts pitch, 0.5–2.0 (1 is the voice's own).
  final double pitch;

  /// flutter_tts rate, 0–1 (0.5 is normal on Android).
  final double rate;

  static VoiceStyle byName(String name) => values.firstWhere(
    (style) => style.name == name,
    orElse: () => VoiceStyle.cute,
  );
}

/// A Google Cloud Text-to-Speech voice offered for 부기.
class CloudVoice {
  const CloudVoice(this.name, this.label, {this.pitch = 0});

  final String name;
  final String label;

  /// Semitones up. Chirp 3: HD voices do not take a pitch.
  final double pitch;

  bool get chirp => name.contains('Chirp3');
}

const cloudVoices = [
  CloudVoice('ko-KR-Wavenet-A', '아기 갈매기 (높은 목소리)', pitch: 5),
  CloudVoice('ko-KR-Neural2-A', '명랑한 부기 (조금 높게)', pitch: 3),
  CloudVoice('ko-KR-Chirp3-HD-Leda', '자연스러운 여자 목소리'),
  CloudVoice('ko-KR-Chirp3-HD-Puck', '자연스러운 남자 목소리'),
  CloudVoice('ko-KR-Chirp3-HD-Aoede', '부드러운 여자 목소리'),
];

CloudVoice cloudVoiceByName(String name) => cloudVoices.firstWhere(
  (voice) => voice.name == name,
  orElse: () => cloudVoices.first,
);

/// Everything that decides how 부기's words are read aloud.
class VoiceSettings {
  const VoiceSettings({
    this.style = VoiceStyle.cute,
    this.deviceVoice = '',
    this.cloud = false,
    this.cloudKey = '',
    this.cloudVoice = '',
  });

  final VoiceStyle style;

  /// "name|locale" of the phone voice to use, or empty for the default.
  final String deviceVoice;

  /// Uses Google Cloud voices when a key is set.
  final bool cloud;
  final String cloudKey;
  final String cloudVoice;

  bool get usesCloud => cloud && cloudKey.trim().isNotEmpty;
}

/// Reads 부기's words aloud: with a Google Cloud voice when the family set
/// one up, otherwise with the phone's own voice, tuned to sound like 부기.
/// Cloud audio is kept on the phone, so a line is only paid for once.
class BoogiVoice {
  BoogiVoice({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  FlutterTts? _tts;
  AudioPlayer? _player;
  String _appliedVoice = '';

  /// Korean voices installed on the phone, as "name|locale".
  Future<List<String>> deviceVoices() async {
    try {
      final voices = await (_tts ??= FlutterTts()).getVoices as List<dynamic>?;
      return [
        for (final voice in voices ?? const [])
          if (voice is Map &&
              '${voice['locale']}'.toLowerCase().startsWith('ko'))
            '${voice['name']}|${voice['locale']}',
      ]..sort();
    } on Object {
      return const [];
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
      await _player?.stop();
    } on Object {
      // Nothing is playing.
    }
  }

  /// Speaks [text] and returns once it has been read out.
  Future<void> say(String text, VoiceSettings settings) async {
    if (settings.usesCloud) {
      try {
        final audio = await cloudAudio(text, settings);
        await _play(audio);
        return;
      } on Object {
        // Falls back to the phone's voice below.
      }
    }
    await _device(text, settings);
  }

  /// Speaks with the Google Cloud voice only, and throws when it fails, so
  /// the settings screen can say what went wrong.
  Future<void> sayCloud(String text, VoiceSettings settings) async =>
      _play(await cloudAudio(text, settings));

  Future<void> _device(String text, VoiceSettings settings) async {
    final tts = _tts ??= FlutterTts();
    await tts.awaitSpeakCompletion(true);
    await tts.setLanguage('ko-KR');
    if (settings.deviceVoice != _appliedVoice) {
      final parts = settings.deviceVoice.split('|');
      if (parts.length == 2) {
        await tts.setVoice({'name': parts[0], 'locale': parts[1]});
      }
      _appliedVoice = settings.deviceVoice;
    }
    await tts.setPitch(settings.style.pitch);
    await tts.setSpeechRate(settings.style.rate);
    await tts.stop();
    await tts.speak(text);
  }

  Future<void> _play(Uint8List audio) async {
    final player = _player ??= AudioPlayer();
    await player.stop();
    final done = player.onPlayerComplete.first;
    if (kIsWeb) {
      await player.play(BytesSource(audio, mimeType: 'audio/mpeg'));
    } else {
      final file = File('${(await getTemporaryDirectory()).path}/boogi.mp3');
      await file.writeAsBytes(audio, flush: true);
      await player.play(DeviceFileSource(file.path, mimeType: 'audio/mpeg'));
    }
    await done.timeout(const Duration(seconds: 30), onTimeout: () {});
  }

  /// MP3 of [text] in the chosen Google Cloud voice, from the phone's cache
  /// when it was made before.
  Future<Uint8List> cloudAudio(String text, VoiceSettings settings) async {
    final voice = cloudVoiceByName(settings.cloudVoice);
    final cache = await _cacheFile('${voice.name}:${voice.pitch}:$text');
    if (cache != null && await cache.exists()) return cache.readAsBytes();
    final audio = await synthesize(
      _client,
      key: settings.cloudKey.trim(),
      voice: voice,
      text: text,
    );
    if (cache != null) {
      await cache.parent.create(recursive: true);
      await cache.writeAsBytes(audio, flush: true);
    }
    return audio;
  }

  Future<File?> _cacheFile(String id) async {
    if (kIsWeb) return null;
    try {
      final base = await getApplicationSupportDirectory();
      return File('${base.path}/boogi_voice/${stableHash(id)}.mp3');
    } on Object {
      return null;
    }
  }
}

/// Asks Google Cloud Text-to-Speech for an MP3 of [text].
Future<Uint8List> synthesize(
  http.Client client, {
  required String key,
  required CloudVoice voice,
  required String text,
}) async {
  final response = await client
      .post(
        Uri.https('texttospeech.googleapis.com', '/v1/text:synthesize'),
        headers: {'Content-Type': 'application/json', 'X-Goog-Api-Key': key},
        body: jsonEncode({
          'input': {'text': text},
          'voice': {'languageCode': 'ko-KR', 'name': voice.name},
          'audioConfig': {
            'audioEncoding': 'MP3',
            'speakingRate': .92,
            if (!voice.chirp) 'pitch': voice.pitch,
          },
        }),
      )
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw HttpException('Text-to-Speech ${response.statusCode}');
  }
  final body = jsonDecode(utf8.decode(response.bodyBytes));
  final audio = body is Map ? body['audioContent'] : null;
  if (audio is! String || audio.isEmpty) {
    throw const FormatException('No audio');
  }
  return base64Decode(audio);
}

/// A 64-bit FNV-1a hash in hex: the same on every phone and every run.
String stableHash(String text) {
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final byte in utf8.encode(text)) {
    hash = ((hash ^ BigInt.from(byte)) * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0');
}
