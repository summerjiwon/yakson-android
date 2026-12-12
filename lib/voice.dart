import 'dart:async';

import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Listens once and returns what was heard, or null when nothing was.
/// [onWords] receives the words so far while the person is speaking.
typedef Listen = Future<String?> Function(void Function(String words) onWords);

/// What the person asked 부기 to do.
enum VoiceCommand {
  taken,
  unsure,
  notYet,
  nextDose,
  today,
  coins,
  emergency,
  unwell,
  callGuardian,
  water,
  walk,
  attend,
  feed,
  scan,
  weather,
  visit,
  chat,
}

/// Understands short spoken Korean requests. "부기야" in front is optional.
/// Used when 부기 AI cannot be: every word list asks for a whole phrase, so
/// that talk about a daughter or lunch is not taken for a call or a dose.
VoiceCommand parseVoice(String heard) {
  final words = heard.replaceAll(RegExp(r'[\s.,!?~]+'), '');
  bool has(List<String> parts) => parts.any(words.contains);

  if (has(['119', '살려', '구급차', '응급', '숨이안', '숨쉬기', '가슴이아파', '쓰러'])) {
    return VoiceCommand.emergency;
  }
  if (has(['기억이안', '기억안', '먹었는지모르', '먹었나', '헷갈'])) {
    return VoiceCommand.unsure;
  }
  if (has(['안먹었', '아직안', '이따먹', '이따가먹', '나중에먹'])) {
    return VoiceCommand.notYet;
  }
  if (has(['물마셨', '물한잔', '물먹었', '물을마셨', '물을먹었'])) {
    return VoiceCommand.water;
  }
  final ate = has(['먹었어', '먹었다', '먹었음', '먹었습니다', '먹었지', '복용했', '다먹었']);
  // "밥 먹었어" is about a meal, not a dose.
  if (ate &&
      (words.contains('약') || !has(['밥', '식사', '국', '반찬', '간식', '과일']))) {
    return VoiceCommand.taken;
  }
  if (has([
    '보호자',
    '딸한테',
    '딸에게',
    '딸이랑',
    '아들한테',
    '아들에게',
    '며느리한테',
    '사위한테',
    '가족한테',
    '전화해',
    '전화걸',
    '전화좀',
    '전화줘',
    '통화',
  ])) {
    return VoiceCommand.callGuardian;
  }
  if (has(['아파', '아프', '어지러', '메스꺼', '속이안좋', '두근'])) {
    return VoiceCommand.unwell;
  }
  if (has(['오늘약', '오늘먹을약', '약보여', '약목록'])) return VoiceCommand.today;
  if (has(['무슨약', '다음약', '약언제', '약뭐', '약시간', '약알려'])) {
    return VoiceCommand.nextDose;
  }
  if (has(['코인', '순위', '등수', '몇등', '퀘스트', '미션'])) {
    return VoiceCommand.coins;
  }
  if (has(['날씨', '비와', '비오', '눈와', '눈오', '우산', '덥나', '춥나', '기온'])) {
    return VoiceCommand.weather;
  }
  if (has(['병원', '진료', '예약'])) return VoiceCommand.visit;
  if (has(['걸었', '산책했', '운동했'])) return VoiceCommand.walk;
  if (has(['출석'])) return VoiceCommand.attend;
  if (has(['밥줄', '밥주자', '밥먹자', '밥줘'])) return VoiceCommand.feed;
  if (has(['약봉지', '약봉투', '처방전', '사진찍', '찍어줘', '찍을래', '카메라'])) {
    return VoiceCommand.scan;
  }
  return VoiceCommand.chat;
}

/// What was said after "부기야", or null when 부기 was not called.
/// Speech recognizers also write the name as 북이야, 부귀야 or 뿌기야.
String? afterWakeWord(String heard) {
  final call = RegExp(
    r'(부\s*기|북\s*이|부\s*귀|뿌\s*기)\s*(야|아|씨|님)?',
  ).firstMatch(heard);
  if (call == null || call.start > 6) return null;
  return heard
      .substring(call.end)
      .replaceFirst(RegExp(r'^[\s,.!?~]+'), '')
      .trim();
}

/// Uses the phone's speech recognizer in Korean.
class DeviceListener {
  final _speech = SpeechToText();
  bool? _ready;
  void Function()? _finish;

  Future<String?> call(void Function(String words) onWords) async {
    final done = Completer<String?>();
    var last = '';
    void finish() {
      if (!done.isCompleted) done.complete(last.trim().isEmpty ? null : last);
    }

    _finish = finish;

    _ready ??= await _speech.initialize(
      onStatus: (status) {
        if (status == SpeechToText.doneStatus ||
            status == SpeechToText.notListeningStatus) {
          _finish?.call();
        }
      },
      onError: (_) => _finish?.call(),
    );
    if (_ready != true) return null;
    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        last = result.recognizedWords;
        onWords(last);
        if (result.finalResult) finish();
      },
      listenOptions: SpeechListenOptions(
        localeId: 'ko_KR',
        listenFor: const Duration(seconds: 15),
        pauseFor: const Duration(seconds: 3),
        partialResults: true,
        cancelOnError: true,
      ),
    );
    return done.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () {
        unawaited(_speech.stop());
        return last.trim().isEmpty ? null : last;
      },
    );
  }

  Future<void> stop() => _speech.stop();
}

/// 은 after a final consonant, 는 after a vowel.
String topicMarker(String word) {
  if (word.isEmpty) return '는';
  final code = word.codeUnitAt(word.length - 1) - 0xAC00;
  return code >= 0 && code < 11172 && code % 28 != 0 ? '은' : '는';
}

/// "이에요" after a final consonant, otherwise "예요": 혈압약이에요, 내과예요.
String copula(String word) => topicMarker(word) == '은' ? '이에요' : '예요';
