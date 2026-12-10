import 'package:flutter/material.dart';

import 'lab.dart';
import 'tokens.dart';

/// What taking part in the research means, in plain words, before anything
/// is sent. Returns true when the person agrees.
class LabConsentPage extends StatelessWidget {
  const LabConsentPage({super.key});

  static const sent = [
    '참여 코드(무작위 글자, 이름 대신)',
    '나이대, 성별, 사는 구·군, 혼자 사시는지',
    '앓고 계신 병(고른 것만), 휴대폰이 익숙한 정도',
    '드시는 약 이름, 무슨 약인지(혈압약·당뇨약 같은 종류)와 먹는 시간',
    '약을 먹었는지, 몇 시에 먹었는지, 부기 전화·알림·버튼·말 중 무엇으로 기록했는지, '
        '사진으로 인증했는지(사진은 보내지 않아요)',
    '건강 기록 숫자(혈압·혈당·몸무게·걸음·물·잠)와 앱을 연 횟수',
    '나들이 퀘스트를 켰다면 그날 바깥에 다녀왔는지만(위치는 보내지 않아요)',
    '시작할 때와 끝날 때 설문 답',
  ];

  static const notSent = '이름, 전화번호, 주소, 사진, 녹음, 부기 AI 대화, 위치';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('리빙랩 연구 참여', style: type(22, w: FontWeight.w800)),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '부기와 함께 약을 잘 챙겨 드시는지 알아보는 연구예요.',
            style: type(22, w: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            '모은 기록은 그래프로 만들어 연구 발표에 써요. 누구인지는 알 수 없게 참여 코드로만 구분해요.',
            style: type(19, c: YaksonColor.secondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          CardSurface(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('보내는 것', style: type(20, w: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final line in sent)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('· $line', style: type(18, height: 1.4)),
                  ),
                const SizedBox(height: 10),
                Text('보내지 않는 것', style: type(20, w: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(notSent, style: type(18, height: 1.4)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CardSurface(
            color: YaksonColor.neutral,
            padding: const EdgeInsets.all(18),
            child: Text(
              '기록은 연구 운영자의 서버(Supabase)에 보관하고, 연구가 끝나면 지워요. '
              '약과 건강 기록은 민감한 정보라 따로 동의를 받아요. '
              '설정에서 "연구 참여 그만하기"를 누르면 그때까지 보낸 기록도 바로 지워요. '
              '참여하지 않아도 앱은 똑같이 쓸 수 있어요.',
              style: type(18, c: YaksonColor.secondary, height: 1.4),
            ),
          ),
          const SizedBox(height: 16),
          YaksonButton(
            '동의하고 참여할게요',
            onPressed: () => Navigator.of(context).pop(true),
          ),
          const SizedBox(height: 8),
          YaksonButton(
            '참여하지 않을래요',
            minHeight: 56,
            size: 18,
            background: YaksonColor.surface,
            foreground: YaksonColor.primary,
            onPressed: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    ),
  );
}

/// One question with big choices; tapping a choice picks it.
class LabChoices<T> extends StatelessWidget {
  const LabChoices({
    super.key,
    required this.title,
    required this.choices,
    required this.selected,
    required this.onSelected,
  });

  final String title;
  final Map<T, String> choices;
  final bool Function(T) selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: type(20, w: FontWeight.w800, height: 1.35)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in choices.entries)
              ChoiceChip(
                label: Text(entry.value, style: type(19)),
                selected: selected(entry.key),
                showCheckmark: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
                selectedColor: YaksonColor.brandSubtle,
                onSelected: (_) => onSelected(entry.key),
              ),
          ],
        ),
      ],
    ),
  );
}

/// The questions about the person. Returns the answered profile.
class LabProfilePage extends StatefulWidget {
  const LabProfilePage({super.key, required this.initial});

  final LabProfile initial;

  @override
  State<LabProfilePage> createState() => _LabProfilePageState();
}

class _LabProfilePageState extends State<LabProfilePage> {
  late var _lab = widget.initial;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('참여 정보', style: type(22, w: FontWeight.w800)),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '연구에 쓸 정보예요. 이름은 묻지 않아요.',
            style: type(19, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 16),
          LabChoices(
            title: '나이',
            choices: labAgeBands,
            selected: (value) => _lab.ageBand == value,
            onSelected: (value) =>
                setState(() => _lab = _lab.copyWith(ageBand: value)),
          ),
          LabChoices(
            title: '성별',
            choices: labSexes,
            selected: (value) => _lab.sex == value,
            onSelected: (value) =>
                setState(() => _lab = _lab.copyWith(sex: value)),
          ),
          LabChoices(
            title: '혼자 사세요?',
            choices: const {true: '혼자 살아요', false: '가족과 살아요'},
            selected: (value) => _lab.alone == value,
            onSelected: (value) =>
                setState(() => _lab = _lab.copyWith(alone: value)),
          ),
          LabChoices(
            title: '앓고 계신 병 (여러 개 골라도 돼요, 없으면 넘어가세요)',
            choices: labConditions,
            selected: _lab.conditions.contains,
            onSelected: (value) => setState(
              () => _lab = _lab.copyWith(
                conditions: _lab.conditions.contains(value)
                    ? ({..._lab.conditions}..remove(value))
                    : {..._lab.conditions, value},
              ),
            ),
          ),
          LabChoices(
            title: '휴대폰은 얼마나 익숙하세요?',
            choices: labPhoneSkills,
            selected: (value) => _lab.phoneSkill == value,
            onSelected: (value) =>
                setState(() => _lab = _lab.copyWith(phoneSkill: value)),
          ),
          const SizedBox(height: 8),
          YaksonButton(
            _lab.described ? '저장' : '위 질문에 모두 답해 주세요',
            onPressed: _lab.described
                ? () => Navigator.of(context).pop(_lab)
                : null,
          ),
        ],
      ),
    ),
  );
}

/// The survey at the start, or at the end ([end]) with a few more
/// questions about 부기. Returns the answers.
class LabSurveyPage extends StatefulWidget {
  const LabSurveyPage({super.key, required this.end, required this.now});

  final bool end;
  final DateTime Function() now;

  @override
  State<LabSurveyPage> createState() => _LabSurveyPageState();
}

class _LabSurveyPageState extends State<LabSurveyPage> {
  int? _missed;
  int? _forget;
  int? _confidence;
  int? _easier;
  int? _satisfied;
  String? _keep;
  int? _calm;
  bool _noFamily = false;

  static const _days = {
    0: '0일',
    1: '1일',
    2: '2일',
    3: '3일',
    4: '4일',
    5: '5일',
    6: '6일',
    7: '7일',
  };

  static const _sure = {
    1: '전혀 자신 없어요',
    2: '조금 자신 없어요',
    3: '보통이에요',
    4: '꽤 자신 있어요',
    5: '아주 자신 있어요',
  };

  static const _agree = {
    1: '전혀 아니에요',
    2: '아니에요',
    3: '보통이에요',
    4: '그래요',
    5: '아주 그래요',
  };

  bool get _done =>
      _missed != null &&
      _forget != null &&
      _confidence != null &&
      (!widget.end ||
          (_easier != null &&
              _satisfied != null &&
              _keep != null &&
              (_calm != null || _noFamily)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.end ? '끝 설문' : '시작 설문',
        style: type(22, w: FontWeight.w800),
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            widget.end
                ? '부기와 지낸 뒤를 여쭤봐요. 시작할 때와 비교해요.'
                : '부기를 쓰기 전을 여쭤봐요. 끝날 때 한 번 더 여쭤보고 비교해요.',
            style: type(19, c: YaksonColor.secondary, height: 1.4),
          ),
          const SizedBox(height: 16),
          LabChoices(
            title: '지난 1주일 동안 약을 빠뜨린 날은 며칠인가요?',
            choices: _days,
            selected: (value) => _missed == value,
            onSelected: (value) => setState(() => _missed = value),
          ),
          LabChoices(
            title: '약 먹을 시간을 잊어버릴 때가 있나요?',
            choices: LabSurvey.forgetLabels,
            selected: (value) => _forget == value,
            onSelected: (value) => setState(() => _forget = value),
          ),
          LabChoices(
            title: '약을 제때 챙겨 먹을 자신이 얼마나 있나요?',
            choices: _sure,
            selected: (value) => _confidence == value,
            onSelected: (value) => setState(() => _confidence = value),
          ),
          if (widget.end) ...[
            LabChoices(
              title: '부기와 함께하니 약 챙기기가 쉬워졌나요?',
              choices: _agree,
              selected: (value) => _easier == value,
              onSelected: (value) => setState(() => _easier = value),
            ),
            LabChoices(
              title: '부기 앱이 마음에 드세요?',
              choices: _agree,
              selected: (value) => _satisfied == value,
              onSelected: (value) => setState(() => _satisfied = value),
            ),
            LabChoices(
              title: '앞으로도 계속 쓰고 싶으세요?',
              choices: LabSurvey.keepLabels,
              selected: (value) => _keep == value,
              onSelected: (value) => setState(() => _keep = value),
            ),
            LabChoices(
              title: '가족이 전보다 마음을 놓는 것 같나요?',
              choices: {..._agree, 0: '가족이 안 봐요'},
              selected: (value) => value == 0 ? _noFamily : _calm == value,
              onSelected: (value) => setState(() {
                _noFamily = value == 0;
                _calm = value == 0 ? null : value;
              }),
            ),
          ],
          const SizedBox(height: 8),
          YaksonButton(
            _done ? '저장' : '모든 질문에 답해 주세요',
            onPressed: _done
                ? () => Navigator.of(context).pop(
                    LabSurvey(
                      missedDays: _missed!,
                      forget: _forget!,
                      confidence: _confidence!,
                      at: widget.now(),
                      easier: widget.end ? _easier : null,
                      satisfied: widget.end ? _satisfied : null,
                      keepUsing: widget.end ? _keep : null,
                      familyCalm: widget.end ? _calm : null,
                    ),
                  )
                : null,
          ),
        ],
      ),
    ),
  );
}
