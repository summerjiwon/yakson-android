/// Which recorded 부기 voice says a line, and how a line whose name, medicine
/// or number changes is said with the recorded words only.
///
/// The recordings (assets/voice/female/, assets/voice/male/) were read from
/// the script in tools/voice_script.csv and cut at the pauses: whole fixed
/// lines, and the fixed words of lines that change. Each file is named by
/// [voiceKey] of its words, hashed with stableHash.
library;

/// A recorded 부기 voice that comes with the app.
enum PackVoice {
  female('여자 부기', '또박또박 다정한 여자 목소리'),
  male('남자 부기', '밝고 따뜻한 남자 목소리');

  const PackVoice(this.label, this.hint);

  final String label;
  final String hint;

  /// Where its recordings are.
  String get folder => 'assets/voice/$name/';

  /// The saved setting: 'female', 'male' or 'off'.
  static PackVoice? byName(String name) {
    for (final voice in values) {
      if (voice.name == name) return voice;
    }
    return null;
  }
}

/// The words of [text] without spaces or punctuation, so a recording is
/// found however the line is spaced or punctuated.
String voiceKey(String text) => text.replaceAll(_notWord, '');

final _notWord = RegExp(r'[^가-힣0-9A-Za-z]');

/// A line whose { } part changes, and what 부기 says instead with the
/// recorded words: the name, medicine or number stays on the screen.
class _Spoken {
  const _Spoken(this.pattern, this.say);

  final RegExp pattern;
  final List<String> Function(RegExpMatch match) say;
}

List<String> _fixed(String line) => [line];

final _spoken = <_Spoken>[
  // Line 012: the call rings. The name and medicines are on the call screen.
  _Spoken(
    RegExp(r'^따르릉, 따르릉\. .+, 부기예요\. .+ 드실 시간이에요\.$'),
    (_) => ['따르릉, 따르릉. 부기 전화예요. 드실 시간이에요.', '따르릉, 따르릉. 부기 전화예요.'],
  ),
  // 001
  _Spoken(RegExp(r'^.+, 무엇이든 말씀해 주세요\.$'), (_) => _fixed('무엇이든 말씀해 주세요.')),
  // 004
  _Spoken(RegExp(r'^.+, (오늘 어떻게 지내셨어요\? 무엇이든 편하게 말씀해 주세요\.)$'), (m) => [m[1]!]),
  // 018
  _Spoken(
    RegExp(
      r'^괜찮아요\. .+, (한 번 더 드시지 마세요\. '
      r'남은 약을 세어 보거나 약사·보호자에게 확인해요\.)$',
    ),
    (m) => ['괜찮아요. ${m[1]}'],
  ),
  // 102: the call is answered; the medicines are on the screen.
  _Spoken(RegExp(r'^.+, .+ 드실 시간이에요\.$'), (_) => _fixed('드실 시간이에요.')),
  // 046
  _Spoken(RegExp(r'^.+ (드실 시간이에요\. 드시고 "약 먹었어요"를 눌러 주세요\.)$'), (m) => [m[1]!]),
  // 103: taken. The coins are on the screen.
  _Spoken(
    RegExp(
      r'^(사진 인증 고마워요! )?.+ 잘 드셨어요!'
      r'(?: 코인 \d+개를 받았어요\.)?(?: (오늘 약을 모두 드셨어요!))?$',
    ),
    (m) {
      final thanks = m[1] == null ? '' : '사진 인증 고마워요! ';
      final all = m[2] == null ? '' : ' 오늘 약을 모두 드셨어요!';
      return [
        '$thanks잘 드셨어요!$all',
        '$thanks정말 잘하셨어요.$all',
        '$thanks$all'.trim(),
      ];
    },
  ),
  // 019 and 020
  _Spoken(RegExp(r'^건강 미션 성공! 코인 \d+개를 받았어요\.$'), (_) => _fixed('건강 미션 성공!')),
  _Spoken(RegExp(r'^.*미션 성공! 코인 \d+개를 받았어요\.$'), (_) => _fixed('미션 성공!')),
  // 023
  _Spoken(
    RegExp(r'^알려 주셔서 고마워요\. .+ (증상은 약사나 보호자에게 꼭 이야기해 주세요\.)$'),
    (m) => ['알려 주셔서 고마워요. ${m[1]}', '알려 주셔서 고마워요.'],
  ),
  // 041
  _Spoken(
    RegExp(
      r'^".*"라고 들었어요\. ("약 먹었어", "다음 약 뭐야", '
      r'"딸한테 전화해 줘"처럼 말씀해 주세요\.)$',
    ),
    (m) => [m[1]!],
  ),
  // 042
  _Spoken(RegExp(r'^약 \d+개를 등록했어요\. (시간이 되면 부기가 전화할게요\.)$'), (m) => [m[1]!]),
  // 045
  _Spoken(RegExp(r'^.+ 옷으로 갈아입었어요!$'), (_) => _fixed('옷으로 갈아입었어요!')),
  // 073: the place is on the screen.
  _Spoken(RegExp(r'^.+에 놀러 왔어요!$'), (_) => _fixed('놀러 왔어요!')),
  // 052
  _Spoken(RegExp(r'^(늦게까지 계시네요\. 부기가 옆에 있을게요\.) 다음 약은 .+$'), (m) => [m[1]!]),
  // 054
  _Spoken(RegExp(r'^다음 약: .+\. (시간이 되면 부기가 알려 드릴게요\.)$'), (m) => [m[1]!]),
  // 056 and 057: the time, place and memo are on the screen.
  _Spoken(
    RegExp(r'^오늘 .+ 가는 날이에요\..* (약 봉투와 신분증 챙기세요\.)$'),
    (m) => ['오늘 병원 가는 날이에요. ${m[1]}', '병원 가는 날이에요. ${m[1]}'],
  ),
  _Spoken(RegExp(r'^내일 .+ 가는 날이에요\..*$'), (_) => _fixed('내일 병원 가는 날이에요.')),
  // 058
  _Spoken(RegExp(r'^.+, (부기가 기억할게요\. 전날 저녁에 알려 드릴게요\.)$'), (m) => [m[1]!]),
  // 093 to 096: the weather's numbers are on the screen. Asked about the
  // weather, 부기 says its advice, or on an ordinary day a cheerful word.
  _Spoken(
    RegExp(
      r'^오늘 [^,.]+, 지금 -?\d+도예요\. 낮 최고 -?\d+도, '
      r'아침 최저 -?\d+도예요\.(?: (.+))?$',
    ),
    (m) => m[1] == null ? ['오늘도 부기랑 건강 챙겨요.'] : spokenCandidates(m[1]!),
  ),
  _Spoken(
    RegExp(r'^(오늘 아주 더워요\.) 최고 -?\d+도예요\. (.+)$'),
    (m) => ['${m[1]} ${m[2]}'],
  ),
  _Spoken(
    RegExp(r'^(오늘 많이 추워요\.) 아침 -?\d+도예요\. (.+)$'),
    (m) => ['${m[1]} ${m[2]}'],
  ),
  _Spoken(RegExp(r'^오늘 비 올 확률이 \d+%예요\. (.+)$'), (m) => [m[1]!]),
  _Spoken(
    RegExp(r'^(아침저녁으로 쌀쌀해요\.) 아침 -?\d+도, 낮 -?\d+도예요\. (.+)$'),
    (m) => ['${m[1]} ${m[2]}', m[2]!],
  ),
  // The water and walking records: the count is on the screen.
  _Spoken(RegExp(r'^물 한 잔 기록했어요\. 오늘 \d+컵이에요\.$'), (_) => _fixed('정말 잘하셨어요.')),
  _Spoken(RegExp(r'^잘하셨어요! 오늘 \d+분 걸었어요\.$'), (_) => _fixed('정말 잘하셨어요.')),
  // 109
  _Spoken(RegExp(r'^코인 \d+개예요\. (오늘의 퀘스트와 순위를 보여 드릴게요\.)$'), (m) => [m[1]!]),
  // 099 and 101
  _Spoken(
    RegExp(r'^바깥 나들이 다녀오셨네요! 퀘스트 성공.*$'),
    (_) => _fixed('바깥 나들이 다녀오셨네요! 퀘스트 성공!'),
  ),
  _Spoken(RegExp(r'^(아직 가까이 계세요\.) 지금까지 \d+미터 다녀오셨어요\.$'), (m) => [m[1]!]),
];

/// What 부기 can say for [text] with the recorded words, best first: the
/// line itself, then the same line without its changing part.
List<String> spokenCandidates(String text) {
  final line = text.trim();
  final out = [line];
  // 106: the attendance coins, then whatever 부기 was saying.
  const attendance = '출석 코인 10개를 드렸어요. ';
  if (line.startsWith(attendance) && line.length > attendance.length) {
    for (final rest in spokenCandidates(line.substring(attendance.length))) {
      out.add('$attendance$rest');
    }
    return out;
  }
  for (final rule in _spoken) {
    final match = rule.pattern.firstMatch(line);
    if (match != null) {
      out.addAll(rule.say(match).where((say) => say.isNotEmpty));
      break;
    }
  }
  return out;
}

/// Recordings that say [text] one after another, fewest first, or null when
/// some of its words were not recorded. [file] gives the recording of the
/// words with that [voiceKey], or null.
List<String>? coverWithRecordings(
  String text,
  String? Function(String key) file,
) {
  final words = [
    for (final word in text.split(RegExp(r'\s+')))
      if (voiceKey(word).isNotEmpty) voiceKey(word),
  ];
  if (words.isEmpty) return null;
  final n = words.length;
  // best[i]: fewest recordings for words i.. and the first of them.
  final best = List<List<String>?>.filled(n + 1, null);
  best[n] = const [];
  for (var i = n - 1; i >= 0; i--) {
    var key = '';
    for (var j = i; j < n; j++) {
      key += words[j];
      final rest = best[j + 1];
      if (rest == null) continue;
      final found = file(key);
      if (found == null) continue;
      if (best[i] == null || rest.length + 1 < best[i]!.length) {
        best[i] = [found, ...rest];
      }
    }
  }
  return best[0];
}
