import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'voice_lines.dart';

export 'voice_lines.dart' show PackVoice;

/// How 부기 sounds on the phone's own speech engine.
enum VoiceStyle {
  cute('귀여운 부기', '조금 높고 밝게', 1.15, .47),
  clear('또박또박', '보통 높이로 또박또박', 1.0, .42),
  calm('차분하게', '낮고 느리게', .9, .38);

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

/// A Gemini voice offered for 부기. Gemini reads 부기's words with the
/// family's 부기 AI key, so no extra setup is needed.
class AiVoice {
  const AiVoice(this.name, this.label, this.hint);

  final String name;
  final String label;
  final String hint;
}

const aiVoices = [
  AiVoice('Leda', '어린 부기', '밝고 어린 목소리 (추천)'),
  AiVoice('Puck', '신난 부기', '명랑하고 통통 튀는 목소리'),
  AiVoice('Achird', '친근한 부기', '다정한 이웃 같은 목소리'),
  AiVoice('Sulafat', '따뜻한 부기', '포근하고 차분한 목소리'),
  AiVoice('Kore', '또렷한 부기', '또박또박 분명한 목소리'),
];

AiVoice aiVoiceByName(String name) => aiVoices.firstWhere(
  (voice) => voice.name == name,
  orElse: () => aiVoices.first,
);

/// Gemini speech models, tried in order until one answers, so a renamed
/// model or one whose free daily allowance is used up does not silence
/// 부기. The first one also recorded the voice that comes with the app.
const geminiSpeechModels = [
  'gemini-3.8-flash-tts',
  'gemini-3.1-flash-tts-preview',
  'gemini-2.5-flash-preview-tts',
  'gemini-3.8-flash-lite-tts',
  'gemini-2.5-pro-preview-tts',
];

/// How 부기 sounds, as a style tag that newer Gemini voices follow without
/// reading it out.
const boogiVoiceStyle =
    '[cheerful, warm, a little slow and very clear, like a cute young '
    'seagull talking to a grandparent she loves]';

/// How Gemini is asked to sound like 부기.
String boogiSpeechPrompt(String text, {String model = ''}) =>
    model.startsWith('gemini-2.')
    ? 'Read this aloud in Korean as 부기, a cute and cheerful young seagull '
          'character from Busan. Speak warmly, a little slowly and very '
          'clearly, as if to a grandparent you love: $text'
    : '$boogiVoiceStyle $text';

/// Everything that decides how 부기's words are read aloud.
class VoiceSettings {
  const VoiceSettings({
    this.style = VoiceStyle.cute,
    this.deviceVoice = '',
    this.cloud = false,
    this.cloudKey = '',
    this.cloudVoice = '',
    this.ai = false,
    this.aiKey = '',
    this.aiVoice = '',
    this.pack = PackVoice.female,
  });

  final VoiceStyle style;

  /// "name|locale" of the phone voice to use, or empty for the default.
  final String deviceVoice;

  /// Uses Google Cloud voices when a key is set.
  final bool cloud;
  final String cloudKey;
  final String cloudVoice;

  /// Reads with a Gemini voice using the 부기 AI key.
  final bool ai;
  final String aiKey;
  final String aiVoice;

  /// The recorded 부기 voice for the lines that come with the app, or null
  /// to read every line with the voices above.
  final PackVoice? pack;

  bool get usesCloud => cloud && cloudKey.trim().isNotEmpty;
  bool get usesAi => ai && aiKey.trim().isNotEmpty;
  bool get usesPack => pack != null;

  /// The Gemini voice for lines that were not recorded: the one the family
  /// chose, or one close to the recorded voice.
  String get aiVoiceName => aiVoice.isNotEmpty
      ? aiVoiceByName(aiVoice).name
      : pack == PackVoice.male
      ? 'Achird'
      : aiVoices.first.name;
}

Set<String>? _packAssets;

/// The recorded voices' files that come with the app.
Future<Set<String>> _recordings(AssetBundle? bundle) async =>
    _packAssets ??= await () async {
      try {
        final manifest = await AssetManifest.loadFromAssetBundle(
          bundle ?? rootBundle,
        );
        return {
          for (final asset in manifest.listAssets())
            if (asset.startsWith('assets/voice/')) asset,
        };
      } on Object {
        return <String>{};
      }
    }();

/// The recordings that say [text] in [voice], one after another, or null
/// when it was not recorded. A line whose name, medicine or number changes
/// is said without that part (see spokenCandidates).
Future<List<String>?> voicePackClips(
  String text,
  PackVoice voice, {
  AssetBundle? bundle,
}) async {
  final assets = await _recordings(bundle);
  for (final say in spokenCandidates(text)) {
    final clips = coverWithRecordings(say, (key) {
      final asset = '${voice.folder}${stableHash(key)}.m4a';
      return assets.contains(asset) ? asset : null;
    });
    if (clips != null) return clips;
  }
  return null;
}

/// [text] as a voice should read it: without emoji, laughter written as
/// letters (ㅎㅎ), "~" and other marks a voice would read out by name or
/// stumble on.
String speakable(String text) => text
    .replaceAll(
      RegExp(
        r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}'
        r'\u{FE0F}\u{200D}\u{20E3}]',
        unicode: true,
      ),
      '',
    )
    .replaceAll(RegExp(r'[ㄱ-ㅎㅏ-ㅣ]{2,}'), '')
    .replaceAll(RegExp(r'^\s*[-•*]\s+', multiLine: true), '')
    .replaceAll(RegExp(r'[~*#_`^]+'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Scores a phone voice: natural, premium and high-quality voices first.
int voiceScore(Map<dynamic, dynamic> voice) {
  final name = '${voice['name']}'.toLowerCase();
  final quality = '${voice['quality'] ?? ''}'.toLowerCase();
  var score = 0;
  for (final (word, points) in const [
    ('natural', 6),
    ('neural', 6),
    ('online', 4),
    ('premium', 5),
    ('enhanced', 4),
    ('wavenet', 5),
    ('google', 2),
    ('yuna', 1),
    ('compact', -4),
    ('eloquence', -3),
  ]) {
    if (name.contains(word)) score += points;
  }
  score += switch (quality) {
    'very high' || '500' => 4,
    'high' || '400' => 2,
    'low' || 'very low' || '200' || '100' => -2,
    _ => 0,
  };
  return score;
}

/// Whether a phone voice is a man's, as far as its name tells: Google's
/// Korean voices koc and kod are men's, and some engines say "male".
bool maleVoice(Map<dynamic, dynamic> voice) {
  final name = '${voice['name']}'.toLowerCase();
  if (name.contains('female')) return false;
  return name.contains('male') ||
      name.contains('-koc') ||
      name.contains('-kod') ||
      name.contains('minsu');
}

/// The best Korean voice among [voices], or null when there is none. With
/// [male], a man's voice comes first when the phone has one, so the lines
/// that were not recorded sound like the male 부기.
Map<dynamic, dynamic>? bestKoreanVoice(
  List<dynamic> voices, {
  bool male = false,
}) {
  final korean = [
    for (final voice in voices)
      if (voice is Map && '${voice['locale']}'.toLowerCase().startsWith('ko'))
        voice,
  ];
  if (korean.isEmpty) return null;
  int score(Map<dynamic, dynamic> voice) =>
      voiceScore(voice) + (male && maleVoice(voice) ? 20 : 0);
  korean.sort((a, b) => score(b).compareTo(score(a)));
  return korean.first;
}

/// Gemini answered with an HTTP error.
class SpeechHttpError implements Exception {
  const SpeechHttpError(this.status);

  final int status;

  @override
  String toString() => 'Speech $status';
}

/// Reads 부기's words aloud: with a Google Cloud voice when the family set
/// one up, otherwise with the phone's own voice, tuned to sound like 부기.
/// Cloud audio is kept on the phone, so a line is only paid for once.
class BoogiVoice {
  BoogiVoice({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  FlutterTts? _tts;
  AudioPlayer? _player;
  String? _appliedVoice;

  /// The Gemini speech model that answered last.
  String? _aiModel;

  /// After Gemini says the daily allowance is used up, 부기 speaks with the
  /// phone's voice for a while instead of waiting each time.
  DateTime? _aiPausedUntil;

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

  /// Counts what was asked to be said, so a line that is still being
  /// prepared gives way to a newer one instead of playing over it.
  int _turn = 0;

  /// Completes when the sound playing now ends or is stopped.
  Completer<void>? _playing;

  /// Stops 부기 talking, whichever voice it was using.
  Future<void> stop() async {
    _turn++;
    await _hush();
  }

  /// The recorded lines, the online voices and the phone's voice are
  /// different players, so each line silences every one of them first.
  Future<void> _hush() async {
    final playing = _playing;
    _playing = null;
    if (playing != null && !playing.isCompleted) playing.complete();
    try {
      await _tts?.stop();
    } on Object {
      // Nothing is playing.
    }
    try {
      await _player?.stop();
    } on Object {
      // Nothing is playing.
    }
  }

  /// Speaks [text] and returns once it has been read out. A newer line
  /// stops this one, so two voices never talk at once.
  Future<void> say(String text, VoiceSettings settings) async {
    final turn = ++_turn;
    bool stale() => turn != _turn;
    await _hush();
    if (stale()) return;
    if (settings.pack case final PackVoice voice) {
      final clips = await voicePackClips(text, voice);
      if (stale()) return;
      if (clips != null) {
        try {
          for (final clip in clips) {
            if (stale()) return;
            await _playAsset(clip);
          }
          return;
        } on Object {
          // Falls back to the voices below.
        }
      }
    }
    // Words without a recording are read by a voice, without marks it
    // would read out.
    final spoken = speakable(text);
    if (spoken.isEmpty) return;
    final paused = _aiPausedUntil;
    if (settings.usesAi && (paused == null || DateTime.now().isAfter(paused))) {
      try {
        final audio = await aiAudio(spoken, settings);
        if (stale()) return;
        await _play(audio, wav: true);
        return;
      } on SpeechHttpError catch (error) {
        if (error.status == 429) {
          _aiPausedUntil = DateTime.now().add(const Duration(minutes: 30));
        }
      } on Object {
        // Falls back below.
      }
    }
    if (settings.usesCloud) {
      try {
        final audio = await cloudAudio(spoken, settings);
        if (stale()) return;
        await _play(audio);
        return;
      } on Object {
        // Falls back to the phone's voice below.
      }
    }
    if (stale()) return;
    await _device(spoken, settings, stale);
  }

  /// Speaks with the Google Cloud voice only, and throws when it fails, so
  /// the settings screen can say what went wrong.
  Future<void> sayCloud(String text, VoiceSettings settings) async {
    await stop();
    await _play(await cloudAudio(text, settings));
  }

  /// Speaks with the Gemini voice only, and throws when it fails.
  Future<void> sayAi(String text, VoiceSettings settings) async {
    _aiPausedUntil = null;
    await stop();
    await _play(await aiAudio(text, settings), wav: true);
  }

  /// WAV of [text] in the chosen Gemini voice, from the phone's cache when
  /// it was made before.
  Future<Uint8List> aiAudio(String text, VoiceSettings settings) async {
    final voice = aiVoiceByName(settings.aiVoiceName);
    final cache = await _cacheFile('gemini:${voice.name}:$text', 'wav');
    if (cache != null && await cache.exists()) return cache.readAsBytes();
    Object? last;
    final models = [
      ?_aiModel,
      ...geminiSpeechModels.where((model) => model != _aiModel),
    ];
    for (final model in models) {
      try {
        final audio = await geminiSpeech(
          _client,
          key: settings.aiKey.trim(),
          voice: voice.name,
          text: text,
          model: model,
        );
        _aiModel = model;
        if (cache != null) {
          await cache.parent.create(recursive: true);
          await cache.writeAsBytes(audio, flush: true);
        }
        return audio;
      } on SpeechHttpError catch (error) {
        // A missing or renamed model, or one whose daily allowance is used
        // up: try the next one, and say "busy" if every one was.
        if (error.status != 404 && error.status != 400 && error.status != 429) {
          rethrow;
        }
        if (last is! SpeechHttpError || last.status != 429) last = error;
      }
    }
    throw last ?? const SpeechHttpError(404);
  }

  Future<void> _device(
    String text,
    VoiceSettings settings, [
    bool Function()? stale,
  ]) async {
    final tts = _tts ??= FlutterTts();
    await tts.awaitSpeakCompletion(true);
    await tts.setLanguage('ko-KR');
    final wanted = '${settings.deviceVoice}/${settings.pack?.name}';
    if (wanted != _appliedVoice) {
      _appliedVoice = wanted;
      final parts = settings.deviceVoice.split('|');
      if (parts.length == 2) {
        await tts.setVoice({'name': parts[0], 'locale': parts[1]});
      } else {
        // No voice chosen: use the most natural Korean voice on the phone.
        try {
          final voices = await tts.getVoices as List<dynamic>?;
          final best = bestKoreanVoice(
            voices ?? const [],
            male: settings.pack == PackVoice.male,
          );
          if (best != null) {
            await tts.setVoice({
              'name': '${best['name']}',
              'locale': '${best['locale']}',
            });
          }
        } on Object {
          // Keeps the engine's default voice.
        }
      }
    }
    await tts.setPitch(settings.style.pitch);
    await tts.setSpeechRate(settings.style.rate);
    if (stale?.call() ?? false) return;
    await tts.stop();
    final done = Completer<void>();
    _playing = done;
    // A stopped utterance may never report that it finished.
    await Future.any([tts.speak(text), done.future]);
    if (identical(_playing, done)) _playing = null;
  }

  Future<void> _playAsset(String asset) => _playSource(
    AssetSource(asset.replaceFirst('assets/', ''), mimeType: 'audio/mp4'),
  );

  Future<void> _play(Uint8List audio, {bool wav = false}) async {
    final mime = wav ? 'audio/wav' : 'audio/mpeg';
    if (kIsWeb) return _playSource(BytesSource(audio, mimeType: mime));
    final file = File(
      '${(await getTemporaryDirectory()).path}/boogi.${wav ? 'wav' : 'mp3'}',
    );
    await file.writeAsBytes(audio, flush: true);
    await _playSource(DeviceFileSource(file.path, mimeType: mime));
  }

  /// Plays [source] and returns when it ends, fails to finish in time, or
  /// is stopped by a newer line.
  Future<void> _playSource(Source source) async {
    final player = _player ??= AudioPlayer();
    await player.stop();
    final done = Completer<void>();
    _playing = done;
    final ended = player.onPlayerComplete.listen((_) {
      if (!done.isCompleted) done.complete();
    });
    try {
      await player.play(source);
      await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
    } finally {
      await ended.cancel();
      if (identical(_playing, done)) _playing = null;
    }
  }

  /// MP3 of [text] in the chosen Google Cloud voice, from the phone's cache
  /// when it was made before.
  Future<Uint8List> cloudAudio(String text, VoiceSettings settings) async {
    final voice = cloudVoiceByName(settings.cloudVoice);
    final cache = await _cacheFile('${voice.name}:${voice.pitch}:$text', 'mp3');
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

  Future<File?> _cacheFile(String id, String extension) async {
    if (kIsWeb) return null;
    try {
      final base = await getApplicationSupportDirectory();
      return File('${base.path}/boogi_voice/${stableHash(id)}.$extension');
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

/// Asks Gemini to read [text] in [voice] like 부기, and returns a WAV file.
Future<Uint8List> geminiSpeech(
  http.Client client, {
  required String key,
  required String voice,
  required String text,
  String model = 'gemini-2.5-flash-preview-tts',
}) async {
  final response = await client
      .post(
        Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models/${Uri.encodeComponent(model)}:generateContent',
        ),
        headers: {'Content-Type': 'application/json', 'x-goog-api-key': key},
        body: jsonEncode({
          'contents': [
            {
              'parts': [
                {'text': boogiSpeechPrompt(text, model: model)},
              ],
            },
          ],
          'generationConfig': {
            'responseModalities': ['AUDIO'],
            'speechConfig': {
              'voiceConfig': {
                'prebuiltVoiceConfig': {'voiceName': voice},
              },
            },
          },
        }),
      )
      .timeout(const Duration(seconds: 30));
  if (response.statusCode != 200) throw SpeechHttpError(response.statusCode);
  final body = jsonDecode(utf8.decode(response.bodyBytes));
  final parts = switch (body) {
    {'candidates': [{'content': {'parts': final List<dynamic> parts}}, ...]} =>
      parts,
    _ => const <dynamic>[],
  };
  for (final part in parts) {
    if (part case {
      'inlineData': {'data': final String data, 'mimeType': final String mime},
    } when data.isNotEmpty) {
      final audio = base64Decode(data);
      if (mime.contains('wav')) return audio;
      final rate = int.tryParse(
        RegExp(r'rate=(\d+)').firstMatch(mime)?.group(1) ?? '',
      );
      return pcmToWav(audio, rate: rate ?? 24000);
    }
  }
  throw const FormatException('No audio');
}

/// Wraps 16-bit mono PCM in a WAV header so every player can play it.
Uint8List pcmToWav(Uint8List pcm, {int rate = 24000}) {
  final header = ByteData(44);
  void text(int at, String value) {
    for (var i = 0; i < value.length; i++) {
      header.setUint8(at + i, value.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  header.setUint32(4, 36 + pcm.length, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, rate, Endian.little);
  header.setUint32(28, rate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  text(36, 'data');
  header.setUint32(40, pcm.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...pcm]);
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
