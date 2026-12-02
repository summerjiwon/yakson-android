import 'dart:math' as math;

enum MedicationIntent { schedule, history, course, other }

// Local nearest-example classifier over Korean character bigrams.
const _examples = {
  MedicationIntent.schedule: [
    '다음 복약은 언제예요',
    '다음 약은 몇 시예요',
    '오늘 약 먹을 시간',
    '다음 복약 일정 알려 줘',
    '언제 약 먹어',
    '약 알람 몇 시야',
  ],
  MedicationIntent.history: [
    '오늘 복약 기록',
    '약 먹었다고 기록했어',
    '오늘 내가 약 먹었나',
    '오늘 몇 번 복약했어요',
    '오늘 약 챙겨 먹었어',
    '복약 기록 알려 줘',
  ],
  MedicationIntent.course: [
    '마지막 복약일',
    '약을 언제까지 먹어요',
    '복약 종료일',
    '복약 기간 알려 줘',
    '약 받으러 가는 날',
    '복약 기간이 언제 끝나요',
  ],
};
Set<String> _grams(String text) {
  final letters = text.replaceAll(RegExp('[^가-힣0-9]'), '');
  return {
    for (var i = 1; i < letters.length; i++) letters.substring(i - 1, i + 1),
  };
}

MedicationIntent recognizeMedicationQuestion(String input) {
  if (input.length > 300 ||
      !RegExp('약|복용').hasMatch(input) ||
      RegExp(
        '부작용|용량|더 먹|같이 먹|두 배|몇 알|몇알|빼먹|놓쳤|두통|통증|추가로|한 알 더|임신',
      ).hasMatch(input)) {
    return MedicationIntent.other;
  }
  final query = _grams(input);
  var best = .47;
  var result = MedicationIntent.other;
  for (final entry in _examples.entries) {
    for (final example in entry.value) {
      final sample = _grams(example);
      final score =
          query.intersection(sample).length /
          math.sqrt(query.length * sample.length);
      if (score > best) {
        best = score;
        result = entry.key;
      }
    }
  }
  return result;
}
