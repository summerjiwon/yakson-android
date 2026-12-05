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
  emergency,
  unwell,
  callGuardian,
  water,
  walk,
  attend,
  feed,
  chat,
}

/// Understands short spoken Korean requests. "부기야" in front is optional.
VoiceCommand parseVoice(String heard) {
  final words = heard.replaceAll(RegExp(r'[\s.,!?~]+'), '');
  bool has(List<String> parts) => parts.any(words.contains);

  if (has(['119', '살려', '구급차', '응급', '숨이안', '숨쉬기', '가슴이아파', '쓰러'])) {
    return VoiceCommand.emergency;
  }
  if (has(['기억이안', '기억안', '먹었는지모르', '먹었나', '헷갈'])) {
    return VoiceCommand.unsure;
  }
  if (has(['안먹었', '아직', '이따', '나중에'])) return VoiceCommand.notYet;
  if (has(['먹었어', '먹었다', '먹었음', '먹었습니다', '먹었지', '복용했', '다먹었'])) {
    return VoiceCommand.taken;
  }
  if (has(['보호자', '딸', '아들', '며느리', '사위', '가족', '전화'])) {
    return VoiceCommand.callGuardian;
  }
  if (has(['아파', '아프', '어지러', '불편', '메스꺼', '속이안좋', '두근'])) {
    return VoiceCommand.unwell;
  }
  if (has(['무슨약', '다음약', '약언제', '약뭐', '약시간', '오늘약', '약알려'])) {
    return VoiceCommand.nextDose;
  }
  if (has(['물마셨', '물한잔', '물먹었', '물을마셨'])) return VoiceCommand.water;
  if (has(['걸었', '산책', '운동했'])) return VoiceCommand.walk;
  if (has(['출석'])) return VoiceCommand.attend;
  if (has(['밥줄', '밥먹자', '배고프', '밥줘'])) return VoiceCommand.feed;
  return VoiceCommand.chat;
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
