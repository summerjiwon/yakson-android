import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'health.dart';
import 'tokens.dart';

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

class HealthPage extends StatelessWidget {
  const HealthPage({
    super.key,
    required this.now,
    required this.book,
    required this.log,
    required this.onChange,
    required this.onCheck,
  });

  final DateTime now;
  final DoseBook book;
  final HealthLog log;
  final ValueChanged<HealthDay> onChange;
  final VoidCallback onCheck;

  @override
  Widget build(BuildContext context) {
    final day = log.on(now);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('건강 기록', style: type(32, w: FontWeight.w800)),
        ),
        DoseCalendar(now: now, book: book),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘 기록', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '버튼을 누르면 바로 저장돼요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              const SizedBox(height: 12),
              _Stepper(
                label: '물',
                value: '${day.water}컵',
                onMinus: day.water > 0
                    ? () => onChange(day.copyWith(water: day.water - 1))
                    : null,
                onPlus: day.water < 20
                    ? () => onChange(day.copyWith(water: day.water + 1))
                    : null,
              ),
              const Divider(height: 28),
              _Stepper(
                label: '걷기',
                value: '${day.walk}분',
                onMinus: day.walk > 0
                    ? () => onChange(day.copyWith(walk: day.walk - 10))
                    : null,
                onPlus: day.walk < 300
                    ? () => onChange(day.copyWith(walk: day.walk + 10))
                    : null,
              ),
              const Divider(height: 28),
              _Stepper(
                label: '잠',
                value: day.sleep == null ? '—' : '${day.sleep}시간',
                onMinus: (day.sleep ?? 0) > 0
                    ? () => onChange(day.copyWith(sleep: () => day.sleep! - 1))
                    : null,
                onPlus: (day.sleep ?? 0) < 16
                    ? () => onChange(
                        day.copyWith(sleep: () => (day.sleep ?? 6) + 1),
                      )
                    : null,
              ),
              const Divider(height: 28),
              Text('식사', style: type(20, w: FontWeight.w800)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final meal in Meal.values)
                    FilterChip(
                      label: Text(meal.label, style: type(20)),
                      selected: day.meals.contains(meal),
                      showCheckmark: true,
                      padding: const EdgeInsets.all(10),
                      selectedColor: YaksonColor.brandSubtle,
                      onSelected: (on) => onChange(
                        day.copyWith(
                          meals: on
                              ? {...day.meals, meal}
                              : ({...day.meals}..remove(meal)),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('건강 수치', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 12),
              _Measure(
                label: '혈압',
                value: day.systolic == null
                    ? '기록 없음'
                    : '${day.systolic}/${day.diastolic} mmHg',
                onTap: () async {
                  final values = await _askNumbers(context, '혈압', [
                    ('높은 혈압(수축기)', 60, 260),
                    ('낮은 혈압(이완기)', 30, 160),
                  ]);
                  if (values != null) {
                    onChange(
                      day.copyWith(
                        systolic: () => values[0].round(),
                        diastolic: () => values[1].round(),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 10),
              _Measure(
                label: '혈당',
                value: day.glucose == null ? '기록 없음' : '${day.glucose} mg/dL',
                onTap: () async {
                  final values = await _askNumbers(context, '혈당', [
                    ('혈당 (mg/dL)', 20, 600),
                  ]);
                  if (values != null) {
                    onChange(day.copyWith(glucose: () => values[0].round()));
                  }
                },
              ),
              const SizedBox(height: 10),
              _Measure(
                label: '체중',
                value: day.weight == null ? '기록 없음' : '${day.weight} kg',
                onTap: () async {
                  final values = await _askNumbers(context, '체중', [
                    ('체중 (kg)', 20, 250),
                  ], decimal: true);
                  if (values != null) {
                    final rounded = (values[0] * 10).round() / 10;
                    onChange(day.copyWith(weight: () => rounded));
                  }
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CardSurface(
          color: day.symptoms.isEmpty
              ? YaksonColor.surface
              : YaksonColor.warningSubtle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('불편한 곳 체크', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                !day.checked
                    ? '부기가 몇 가지 여쭤볼게요.'
                    : day.symptoms.isEmpty
                    ? '오늘은 불편한 곳이 없다고 답했어요.'
                    : '오늘 불편한 곳: ${day.symptoms.map((s) => s.label).join(', ')}\n'
                          '약사나 보호자에게 꼭 알려 주세요.',
                style: type(
                  18,
                  c: day.symptoms.isEmpty
                      ? YaksonColor.secondary
                      : YaksonColor.warningText,
                  w: day.symptoms.isEmpty ? FontWeight.w500 : FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              YaksonButton(
                day.checked ? '다시 체크하기' : '불편한 곳 체크하기',
                minHeight: 60,
                size: 20,
                background: YaksonColor.brandSubtle,
                foreground: YaksonColor.brandStrong,
                onPressed: onCheck,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: type(20, w: FontWeight.w800)),
            Text(
              value,
              style: type(22, w: FontWeight.w800, c: YaksonColor.brandStrong),
            ),
          ],
        ),
      ),
      _round(Icons.remove_rounded, '$label 줄이기', onMinus),
      const SizedBox(width: 8),
      _round(Icons.add_rounded, '$label 늘리기', onPlus),
    ],
  );

  Widget _round(IconData icon, String tooltip, VoidCallback? action) =>
      IconButton.filledTonal(
        tooltip: tooltip,
        constraints: const BoxConstraints(minWidth: 60, minHeight: 60),
        iconSize: 30,
        onPressed: action,
        icon: Icon(icon),
      );
}

class _Measure extends StatelessWidget {
  const _Measure({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: YaksonColor.neutral,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Semantics(
        button: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(label, style: type(20, w: FontWeight.w800)),
                      Text(value, style: type(19, c: YaksonColor.secondary)),
                    ],
                  ),
                ),
                Text(
                  '입력',
                  style: type(
                    18,
                    w: FontWeight.w800,
                    c: YaksonColor.brandStrong,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<List<double>?> _askNumbers(
  BuildContext context,
  String title,
  List<(String, double, double)> fields, {
  bool decimal = false,
}) {
  final drafts = List.filled(fields.length, '');
  final form = GlobalKey<FormState>();
  return showDialog<List<double>>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text('$title 입력'),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, (label, low, high)) in fields.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  autofocus: index == 0,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: decimal,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                      RegExp(decimal ? r'[0-9.]' : r'[0-9]'),
                    ),
                  ],
                  style: type(24, w: FontWeight.w700),
                  decoration: InputDecoration(labelText: label),
                  onChanged: (value) => drafts[index] = value,
                  validator: (value) {
                    final number = double.tryParse(value ?? '');
                    return number == null || number < low || number > high
                        ? '${low.round()}~${high.round()} 사이로 적어 주세요.'
                        : null;
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        YaksonButton(
          '취소',
          minHeight: 56,
          size: 18,
          background: YaksonColor.neutral,
          foreground: YaksonColor.primary,
          onPressed: () => Navigator.pop(context),
        ),
        YaksonButton(
          '저장',
          minHeight: 56,
          size: 18,
          onPressed: () {
            if (!form.currentState!.validate()) return;
            Navigator.pop(context, drafts.map(double.parse).toList());
          },
        ),
      ],
    ),
  );
}

/// Sunday first, as on the paper calendars at home.
const _calendarHead = ['일', '월', '화', '수', '목', '금', '토'];
const _saturday = Color(0xFF1B64DA);

/// The month view of medication, made to read like a wall calendar: big
/// dates, a pleased 부기 on days with every dose taken, an orange mark on
/// days with a missed dose. Tapping a day shows that day's doses.
class DoseCalendar extends StatefulWidget {
  const DoseCalendar({super.key, required this.now, required this.book});

  final DateTime now;
  final DoseBook book;

  @override
  State<DoseCalendar> createState() => _DoseCalendarState();
}

class _DoseCalendarState extends State<DoseCalendar> {
  /// Months back from this month: 0 is this month.
  int _back = 0;

  static const _furthest = 12;

  void _showDay(DateTime date) {
    final now = widget.now;
    final doses = [...widget.book.onDay(date)]
      ..sort((a, b) => a.due.compareTo(b.due));
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            '${date.month}월 ${date.day}일 ${_weekdays[date.weekday - 1]}요일',
            style: type(24, w: FontWeight.w800),
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (doses.isEmpty)
                Text('이날은 먹을 약이 없었어요.', style: type(19))
              else
                for (final dose in doses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _DoseLine(dose: dose, now: now),
                  ),
            ],
          ),
          actions: [
            YaksonButton(
              '닫기',
              minHeight: 56,
              size: 18,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now;
    final today = calendarDay(now);
    final first = DateTime(now.year, now.month - _back);
    final days = DateTime(first.year, first.month + 1, 0).day;
    var full = 0;
    var missedDays = 0;
    var counted = 0;
    final cells = <Widget>[
      for (var blank = 0; blank < first.weekday % 7; blank++) const SizedBox(),
    ];
    for (var day = 1; day <= days; day++) {
      final date = DateTime(first.year, first.month, day);
      final future = date.isAfter(today);
      final tally = future
          ? (taken: 0, settled: 0, total: 0)
          : widget.book.tally(date, now);
      final perfect =
          tally.total > 0 &&
          tally.settled == tally.total &&
          tally.taken == tally.total;
      final missed = tally.settled > tally.taken;
      // Today counts once its doses are all settled, so the month does not
      // read as missed before the medicine time has come.
      if (tally.total > 0 &&
          !future &&
          (date.isBefore(today) || tally.settled == tally.total)) {
        counted++;
        if (perfect) full++;
        if (missed) missedDays++;
      }
      final isToday = date == today;
      final dayColor = future
          ? YaksonColor.muted
          : date.weekday == DateTime.sunday
          ? YaksonColor.dangerText
          : date.weekday == DateTime.saturday
          ? _saturday
          : YaksonColor.primary;
      final cell = DecoratedBox(
        decoration: BoxDecoration(
          color: perfect
              ? YaksonColor.brandSubtle
              : missed
              ? YaksonColor.warningSubtle
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: isToday
              ? Border.all(color: YaksonColor.brand, width: 3)
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$day',
                  textScaler: TextScaler.noScaling,
                  style: type(
                    20,
                    w: isToday ? FontWeight.w800 : FontWeight.w700,
                    c: dayColor,
                  ),
                ),
                SizedBox.square(
                  dimension: 26,
                  child: perfect
                      ? boogiPicture(BoogiArt.facePleased.asset, 26)
                      : missed
                      ? const Icon(
                          Icons.error_rounded,
                          size: 24,
                          color: YaksonColor.warning,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      );
      final label =
          '${first.month}월 $day일'
          '${isToday ? ', 오늘' : ''}, '
          '${future
              ? '아직 오지 않은 날'
              : tally.total == 0
              ? '먹을 약 없음'
              : perfect
              ? '약을 모두 먹음'
              : missed
              ? '${tally.total}번 중 ${tally.taken}번 먹음'
              : '${tally.total}번 중 ${tally.taken}번 먹음, 아직 남음'}';
      cells.add(
        Semantics(
          button: !future,
          label: label,
          excludeSemantics: true,
          child: future
              ? cell
              : InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showDay(date),
                  child: cell,
                ),
        ),
      );
    }
    final thisMonth = _back == 0;
    final summary = counted == 0
        ? '이 달에는 아직 기록이 없어요.'
        : full == counted
        ? '$counted일 모두 약을 다 드셨어요. 정말 잘하셨어요!'
        : '$counted일 중 $full일 약을 다 드셨어요.'
              '${missedDays > 0 ? ' 놓친 날은 $missedDays일이에요.' : ''}';
    return CardSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${first.year == now.year ? '' : '${first.year}년 '}'
            '${first.month}월 복약 달력',
            style: type(26, w: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            keepWords(summary),
            style: type(20, w: FontWeight.w700, c: YaksonColor.brandStrong),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: YaksonButton(
                  '지난달',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: _back >= _furthest
                      ? null
                      : () => setState(() => _back++),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: YaksonButton(
                  '다음달',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: thisMonth ? null : () => setState(() => _back--),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: .74,
            children: [
              for (final (index, name) in _calendarHead.indexed)
                Center(
                  child: Text(
                    name,
                    textScaler: TextScaler.noScaling,
                    style: type(
                      18,
                      w: FontWeight.w800,
                      c: index == 0
                          ? YaksonColor.dangerText
                          : index == 6
                          ? _saturday
                          : YaksonColor.secondary,
                    ),
                  ),
                ),
              ...cells,
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _Legend(
                color: YaksonColor.brandSubtle,
                mark: boogiPicture(BoogiArt.facePleased.asset, 22),
                label: '다 먹은 날',
              ),
              const _Legend(
                color: YaksonColor.warningSubtle,
                mark: Icon(
                  Icons.error_rounded,
                  size: 20,
                  color: YaksonColor.warning,
                ),
                label: '놓친 약이 있는 날',
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            keepWords('날짜를 누르면 그날 먹은 약을 볼 수 있어요.'),
            style: type(17, c: YaksonColor.secondary),
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.mark, required this.label});

  final Color color;
  final Widget mark;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
        child: SizedBox.square(dimension: 32, child: Center(child: mark)),
      ),
      const SizedBox(width: 8),
      Text(label, style: type(17)),
    ],
  );
}

/// One dose of a day: its time, its name and what happened.
class _DoseLine extends StatelessWidget {
  const _DoseLine({required this.dose, required this.now});

  final Dose dose;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (dose.status(now)) {
      DoseStatus.taken => ('먹었어요', YaksonColor.brandStrong),
      DoseStatus.missed => ('놓쳤어요', YaksonColor.dangerText),
      DoseStatus.unsure => ('먹었는지 모름', YaksonColor.warningText),
      DoseStatus.scheduled => ('아직이에요', YaksonColor.tertiary),
    };
    return Semantics(
      label: '${clockText(dose.due)} ${dose.name}, $text',
      excludeSemantics: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clockText(dose.due),
                  style: type(17, c: YaksonColor.secondary),
                ),
                Text(dose.name, style: type(19, w: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: type(18, w: FontWeight.w800, c: color),
          ),
        ],
      ),
    );
  }
}

/// 부기 asks one question at a time and returns the answers.
class SymptomCheck extends StatefulWidget {
  const SymptomCheck({super.key, required this.onDone, this.speak});

  final Future<bool> Function(Set<Symptom>) onDone;
  final ValueChanged<String>? speak;

  @override
  State<SymptomCheck> createState() => _SymptomCheckState();
}

class _SymptomCheckState extends State<SymptomCheck> {
  final _answers = <Symptom>{};
  int _index = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.speak?.call(Symptom.values.first.question);
  }

  Future<void> _answer(bool yes) async {
    if (_saving) return;
    final symptom = Symptom.values[_index];
    if (yes) _answers.add(symptom);
    if (_index + 1 < Symptom.values.length) {
      setState(() => _index++);
      widget.speak?.call(Symptom.values[_index].question);
      return;
    }
    setState(() => _saving = true);
    final saved = await widget.onDone(_answers);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final symptom = Symptom.values[_index];
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: () => Navigator.maybePop(context),
                child: Text(
                  '그만하기',
                  style: type(18, c: YaksonColor.brandStrong),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                '불편한 곳 체크 ${_index + 1}/${Symptom.values.length}',
                style: type(24, w: FontWeight.w800),
              ),
            ),
            BoogiSays(
              line: BoogiLine(BoogiArt.faceCalm.asset, symptom.question),
              size: 110,
            ),
            const SizedBox(height: 16),
            YaksonButton(
              '예',
              minHeight: 80,
              size: 28,
              background: YaksonColor.warningSubtle,
              foreground: YaksonColor.warningText,
              onPressed: _saving ? null : () => _answer(true),
            ),
            const SizedBox(height: 12),
            YaksonButton(
              '아니요',
              minHeight: 80,
              size: 28,
              onPressed: _saving ? null : () => _answer(false),
            ),
            const SizedBox(height: 16),
            Text(
              '부기의 질문은 진단이 아니에요. 불편하면 약사나 의사와 상담해 주세요.',
              style: type(16, c: YaksonColor.secondary),
            ),
          ],
        ),
      ),
    );
  }
}
