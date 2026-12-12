import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/report.dart';
import 'package:yakson_care/speech.dart';
import 'package:yakson_care/voice_lines.dart';

/// Lines whose name, medicine or number changes, as the app says them,
/// and the words 부기 says aloud with the recordings.
const _changing = {
  '따르릉, 따르릉. 보라님, 부기예요. 혈압약, 당뇨약 드실 시간이에요.': '따르릉, 따르릉. 부기 전화예요. 드실 시간이에요.',
  '보라님, 무엇이든 말씀해 주세요.': '무엇이든 말씀해 주세요.',
  '보라님, 오늘 어떻게 지내셨어요? 무엇이든 편하게 말씀해 주세요.': '오늘 어떻게 지내셨어요? 무엇이든 편하게 말씀해 주세요.',
  '괜찮아요. 혈압약, 한 번 더 드시지 마세요. 남은 약을 세어 보거나 약사·보호자에게 확인해요.':
      '괜찮아요. 한 번 더 드시지 마세요. 남은 약을 세어 보거나 약사·보호자에게 확인해요.',
  '건강 미션 성공! 코인 10개를 받았어요.': '건강 미션 성공!',
  '오늘 물 마시기 미션 성공! 코인 5개를 받았어요.': '미션 성공!',
  '알려 주셔서 고마워요. 어지러움, 두통 증상은 약사나 보호자에게 꼭 이야기해 주세요.':
      '알려 주셔서 고마워요. 증상은 약사나 보호자에게 꼭 이야기해 주세요.',
  '"약 줘"라고 들었어요. "약 먹었어", "다음 약 뭐야", "딸한테 전화해 줘"처럼 말씀해 주세요.':
      '"약 먹었어", "다음 약 뭐야", "딸한테 전화해 줘"처럼 말씀해 주세요.',
  '약 3개를 등록했어요. 시간이 되면 부기가 전화할게요.': '시간이 되면 부기가 전화할게요.',
  '한복 옷으로 갈아입었어요!': '옷으로 갈아입었어요!',
  '혈압약, 당뇨약 드실 시간이에요. 드시고 "약 먹었어요"를 눌러 주세요.': '드실 시간이에요. 드시고 "약 먹었어요"를 눌러 주세요.',
  '늦게까지 계시네요. 부기가 옆에 있을게요. 다음 약은 내일 아침 8시 혈압약.': '늦게까지 계시네요. 부기가 옆에 있을게요.',
  '다음 약: 오후 1시 혈압약. 시간이 되면 부기가 알려 드릴게요.': '시간이 되면 부기가 알려 드릴게요.',
  '오늘 오후 2시 부산의원 가는 날이에요. 피검사. 약 봉투와 신분증 챙기세요.': '병원 가는 날이에요. 약 봉투와 신분증 챙기세요.',
  '부산의원 11월 3일, 부기가 기억할게요. 전날 저녁에 알려 드릴게요.': '부기가 기억할게요. 전날 저녁에 알려 드릴게요.',
  '오늘 아주 더워요. 최고 33도예요. 물 자주 드시고 한낮에는 시원한 곳에 계세요.':
      '오늘 아주 더워요. 물 자주 드시고 한낮에는 시원한 곳에 계세요.',
  '오늘 많이 추워요. 아침 -3도예요. 따뜻하게 입고, 새벽 산책은 쉬어요.':
      '오늘 많이 추워요. 따뜻하게 입고, 새벽 산책은 쉬어요.',
  '바깥 나들이 다녀오셨네요! 퀘스트 성공, 코인 30개를 받았어요.': '바깥 나들이 다녀오셨네요! 퀘스트 성공!',
  '아직 가까이 계세요. 지금까지 120미터 다녀오셨어요.': '아직 가까이 계세요.',
  '보라님, 혈압약 드실 시간이에요.': '드실 시간이에요.',
  '사진 인증 고마워요! 혈압약 잘 드셨어요! 코인 20개를 받았어요. 오늘 약을 모두 드셨어요!':
      '사진 인증 고마워요! 잘 드셨어요! 오늘 약을 모두 드셨어요!',
  '혈압약 잘 드셨어요! 코인 10개를 받았어요.': '잘 드셨어요!',
  '혈압약 잘 드셨어요!': '잘 드셨어요!',
  '바깥 나들이 다녀오셨네요! 퀘스트 성공이에요.': '바깥 나들이 다녀오셨네요! 퀘스트 성공!',
  '출석 코인 10개를 드렸어요. 보라님, 무엇이든 말씀해 주세요.': '출석 코인 10개를 드렸어요. 무엇이든 말씀해 주세요.',
  '오늘 비 올 확률이 70%예요. 나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.':
      '나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.',
  '아침저녁으로 쌀쌀해요. 아침 4도, 낮 15도예요. 따뜻하게 입고 계세요.': '따뜻하게 입고 계세요.',
  '남포동 골목에 놀러 왔어요!': '놀러 왔어요!',
  '물 한 잔 기록했어요. 오늘 3컵이에요.': '정말 잘하셨어요.',
  '잘하셨어요! 오늘 20분 걸었어요.': '정말 잘하셨어요.',
  '오늘 맑음, 지금 3도예요. 낮 최고 9도, 아침 최저 -1도예요.': '오늘도 부기랑 건강 챙겨요.',
  '오늘 비, 지금 9도예요. 낮 최고 11도, 아침 최저 7도예요. '
          '비가 와요. 나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.':
      '비가 와요. 나가실 땐 우산 챙기시고 미끄러지지 않게 조심하세요.',
  '오늘 흐림, 지금 30도예요. 낮 최고 34도, 아침 최저 26도예요. '
          '오늘 아주 더워요. 최고 34도예요. 물 자주 드시고 한낮에는 시원한 곳에 계세요.':
      '오늘 아주 더워요. 물 자주 드시고 한낮에는 시원한 곳에 계세요.',
};

/// Lines whose recorded words are missing in the takes: "내일" runs into
/// the next word, and some lines are newer than the takes. The phone's voice
/// reads them until tools/voice_extra.csv's lines are recorded.
const _notRecorded = {
  '내일 오전 10시 부산의원 가는 날이에요.': '내일 병원 가는 날이에요.',
  '오늘 드실 약을 보여 드릴게요.': '오늘 드실 약을 보여 드릴게요.',
  '음, 생각하고 있어요...': '음, 생각하고 있어요...',
  '코인 120개예요. 오늘의 퀘스트와 순위를 보여 드릴게요.': '오늘의 퀘스트와 순위를 보여 드릴게요.',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final recorded =
      jsonDecode(File('tools/voice_lines.json').readAsStringSync())
          as Map<String, dynamic>;
  Map<String, String> filesOf(PackVoice voice) => {
    for (final MapEntry(:key, :value)
        in (recorded[voice.name] as Map<String, dynamic>).entries)
      key: (value as Map<String, dynamic>)['file'] as String,
  };

  test('each recording is named as the app looks it up, none is stray', () {
    for (final voice in PackVoice.values) {
      final files = filesOf(voice);
      expect(files, isNotEmpty, reason: voice.name);
      for (final MapEntry(key: text, value: file) in files.entries) {
        expect(file, '${stableHash(voiceKey(text))}.m4a', reason: text);
        expect(File('${voice.folder}$file').existsSync(), isTrue, reason: text);
      }
      final onDisk = Directory(voice.folder).listSync().whereType<File>();
      expect(onDisk.length, files.length, reason: 'stray ${voice.name} files');
    }
  });

  test('both voices recorded the same lines', () {
    expect(
      filesOf(PackVoice.male).keys.toSet(),
      filesOf(PackVoice.female).keys.toSet(),
    );
  });

  test('a recorded line is said with its own recording', () async {
    for (final voice in PackVoice.values) {
      for (final MapEntry(key: line, value: file) in filesOf(voice).entries) {
        expect(await voicePackClips(line, voice), [
          '${voice.folder}$file',
        ], reason: line);
      }
    }
  });

  test('a line that changes is said without its name or number', () {
    for (final MapEntry(key: line, value: said) in {
      ..._changing,
      ..._notRecorded,
    }.entries) {
      expect(spokenCandidates(line), contains(said), reason: line);
    }
    expect(spokenCandidates('예정된 약이 없어요.'), ['예정된 약이 없어요.']);
  });

  test('both voices have the words of the lines that change', () async {
    for (final voice in PackVoice.values) {
      final files = filesOf(voice);
      for (final MapEntry(key: line, value: said) in _changing.entries) {
        final clips = await voicePackClips(line, voice);
        expect(clips, isNotNull, reason: '${voice.name}: $line');
        expect(
          clips,
          coverWithRecordings(said, (key) {
            for (final MapEntry(key: text, value: file) in files.entries) {
              if (voiceKey(text) == key) return '${voice.folder}$file';
            }
            return null;
          }),
          reason: '${voice.name} says "$said" for $line',
        );
      }
      for (final line in _notRecorded.keys) {
        expect(await voicePackClips(line, voice), isNull, reason: line);
      }
      expect(await voicePackClips('보라님 생일 축하해요!', voice), isNull);
    }
  });

  test('부기 answers its name in its own voice', () async {
    for (final voice in PackVoice.values) {
      final clips = await voicePackClips('네, 부기예요!', voice);
      expect(clips, hasLength(2), reason: voice.name);
    }
  });

  test('recordings are joined with as few as possible', () {
    const files = {'안녕하세요': 'a', '부기예요': 'b', '안녕하세요부기예요': 'ab'};
    String? file(String key) => files[key];
    expect(coverWithRecordings('안녕하세요! 부기예요.', file), ['ab']);
    expect(coverWithRecordings('부기예요. 안녕하세요?', file), ['b', 'a']);
    expect(coverWithRecordings('안녕하세요, 보라님', file), isNull);
    expect(coverWithRecordings('...', file), isNull);
    expect(voiceKey('"약 먹었어요"를 눌러 주세요.'), '약먹었어요를눌러주세요');
  });

  test('the recorded voice is chosen in the settings and kept', () {
    expect(const AppSettings().voice.pack, PackVoice.female);
    expect(const AppSettings(voicePack: 'male').voice.pack, PackVoice.male);
    expect(const AppSettings(voicePack: 'off').voice.usesPack, isFalse);
    for (final name in ['female', 'male', 'off']) {
      final saved = AppSettings(voicePack: name).toJson();
      expect(AppSettings.fromJson(saved).voicePack, name);
    }
    final json = const AppSettings().toJson();
    expect(
      AppSettings.fromJson({...json, 'voicePack': false}).voicePack,
      'off',
    );
    expect(
      AppSettings.fromJson({...json, 'voicePack': true}).voicePack,
      'female',
    );
    expect(
      AppSettings.fromJson({...json, 'voicePack': 'x'}).voicePack,
      'female',
    );
    expect(AppSettings.fromJson(json..remove('voicePack')).voicePack, 'female');
  });

  test('lines that were not recorded sound like the chosen voice', () {
    expect(const AppSettings().voice.aiVoiceName, aiVoices.first.name);
    expect(const AppSettings(voicePack: 'male').voice.aiVoiceName, 'Achird');
    expect(
      const AppSettings(voicePack: 'male', aiVoice: 'Puck').voice.aiVoiceName,
      'Puck',
    );
    final voices = [
      {'name': 'ko-kr-x-ism-network', 'locale': 'ko-KR'},
      {'name': 'ko-kr-x-koc-network', 'locale': 'ko-KR'},
    ];
    expect(bestKoreanVoice(voices)!['name'], 'ko-kr-x-ism-network');
    expect(bestKoreanVoice(voices, male: true)!['name'], 'ko-kr-x-koc-network');
    expect(maleVoice({'name': 'Korean Female'}), isFalse);
    expect(maleVoice({'name': 'Korean Male'}), isTrue);
  });
}
