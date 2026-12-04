import 'package:flutter/material.dart';

import 'dose.dart';
import 'preferences.dart';
import 'tokens.dart';

class FormPage extends StatelessWidget {
  const FormPage({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
              onPressed: () => Navigator.maybePop(context),
              child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                  child: Text(title, style: type(30, w: FontWeight.w800)),
                ),
                CardSurface(child: child),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class MedicineForm extends StatefulWidget {
  const MedicineForm({
    super.key,
    this.medicine,
    required this.now,
    required this.onSave,
  });

  final Medicine? medicine;
  final DateTime Function() now;
  final Future<bool> Function(MedicineDraft) onSave;

  @override
  State<MedicineForm> createState() => _MedicineFormState();
}

class _MedicineFormState extends State<MedicineForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.medicine?.name);
  late final _note = TextEditingController(text: widget.medicine?.note);
  late final List<TimeDraft> _times = [
    for (final schedule in widget.medicine?.schedules ?? <MedicationSchedule>[])
      (id: schedule.id, minute: schedule.minute),
  ];
  late DateTime? _refill = widget.medicine?.refill;
  String? _timeError;
  bool _saving = false;

  Future<void> _pickRefill() async {
    final today = calendarDay(widget.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _refill ?? calendarDay(today, 30),
      firstDate: calendarDay(today, -30),
      lastDate: calendarDay(today, 365),
      helpText: '약이 떨어지는 날',
    );
    if (picked != null && mounted) setState(() => _refill = picked);
  }

  Future<void> _pick([int? index]) async {
    final previous = index == null ? null : _times[index].minute;
    final initial = previous == null
        ? TimeOfDay.fromDateTime(widget.now())
        : TimeOfDay(hour: previous ~/ 60, minute: previous % 60);
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (!mounted || selected == null) return;
    final minute = selected.hour * 60 + selected.minute;
    if (_times.indexWhere((item) => item.minute == minute) case final duplicate
        when duplicate != -1 && duplicate != index) {
      setState(() => _timeError = '이미 등록한 시간이에요. 다른 시간을 선택해 주세요.');
      return;
    }
    setState(() {
      if (index == null) {
        _times.add((id: null, minute: minute));
      } else {
        _times[index] = (id: _times[index].id, minute: minute);
      }
      _times.sort((a, b) => a.minute.compareTo(b.minute));
      _timeError = null;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final fieldsValid = _form.currentState!.validate();
    setState(
      () => _timeError = _times.isEmpty ? '복용 시간을 한 개 이상 추가해 주세요.' : null,
    );
    if (!fieldsValid || _timeError != null) return;
    setState(() => _saving = true);
    final saved = await widget.onSave((
      name: _name.text.trim(),
      note: _note.text.trim(),
      times: List.of(_times),
      refill: _refill,
    ));
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: widget.medicine == null ? '약 등록하기' : '약 정보 수정',
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextFormField(
            controller: _name,
            maxLength: 60,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '약 이름',
              hintText: '약 봉투에 적힌 이름',
            ),
            validator: (value) =>
                (value ?? '').trim().isEmpty ? '약 이름을 적어 주세요.' : null,
          ),
          const SizedBox(height: 14),
          Text('복용 시간', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('매일 같은 시간에 표시돼요.', style: type(18, c: YaksonColor.secondary)),
          for (final (index, time) in _times.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: CardSurface(
                color: YaksonColor.neutral,
                radius: 18,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      timeText(time.minute),
                      style: type(20, w: FontWeight.w700),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(56, 56),
                          ),
                          onPressed: _saving ? null : () => _pick(index),
                          child: const Text('시간 변경'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(56, 56),
                          ),
                          onPressed: _saving
                              ? null
                              : () => setState(() {
                                  _times.removeAt(index);
                                  _timeError = null;
                                }),
                          child: const Text('시간 삭제'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (_timeError != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _timeError!,
                  style: type(18, c: YaksonColor.dangerText),
                ),
              ),
            ),
          const SizedBox(height: 12),
          YaksonButton(
            '복용 시간 추가',
            minHeight: 56,
            size: 18,
            background: YaksonColor.brandSubtle,
            foreground: YaksonColor.brandStrong,
            onPressed: _saving ? null : _pick,
          ),
          const SizedBox(height: 18),
          Text('약 떨어지는 날 (선택)', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            _refill == null
                ? '정하면 3일 전부터 재처방을 알려 드려요.'
                : '${_refill!.year}년 ${_refill!.month}월 ${_refill!.day}일',
            style: type(18, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: _saving ? null : _pickRefill,
                child: Text(_refill == null ? '날짜 정하기' : '날짜 바꾸기'),
              ),
              if (_refill != null)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: _saving
                      ? null
                      : () => setState(() => _refill = null),
                  child: const Text('날짜 지우기'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _note,
            maxLength: 120,
            maxLines: 2,
            decoration: const InputDecoration(labelText: '복용량 또는 메모 (선택)'),
          ),
          const SizedBox(height: 12),
          YaksonButton(
            _saving ? '저장 중…' : '약 저장',
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
    ),
  );
}

class GuardianForm extends StatefulWidget {
  const GuardianForm({
    super.key,
    this.guardian,
    required this.onSave,
    required this.onDelete,
  });

  final Guardian? guardian;
  final Future<bool> Function(Guardian) onSave;
  final Future<bool> Function() onDelete;

  @override
  State<GuardianForm> createState() => _GuardianFormState();
}

class _GuardianFormState extends State<GuardianForm> {
  final _form = GlobalKey<FormState>();
  late final _label = TextEditingController(text: widget.guardian?.label);
  late final _number = TextEditingController(text: widget.guardian?.number);
  bool _saving = false;

  Future<void> _submit(Future<bool> Function() save) async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await save();
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final label = _label.text.trim();
    _submit(
      () => widget.onSave(
        Guardian(label.isEmpty ? '딸' : label, normalizedPhone(_number.text)!),
      ),
    );
  }

  @override
  void dispose() {
    _label.dispose();
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: '보호자 전화번호',
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '전화할 보호자 한 명을 등록해 주세요.',
            style: type(18, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _label,
            maxLength: 20,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '보호자 호칭',
              hintText: '딸',
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _number,
            maxLength: 24,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: '전화번호'),
            validator: (value) =>
                normalizedPhone(value ?? '') == null ? '전화번호를 확인해 주세요.' : null,
          ),
          const SizedBox(height: 16),
          YaksonButton(
            _saving ? '저장 중…' : '번호 저장',
            onPressed: _saving ? null : _save,
          ),
          if (widget.guardian != null) ...[
            const SizedBox(height: 10),
            YaksonButton(
              '번호 지우기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.dangerText,
              onPressed: _saving ? null : () => _submit(widget.onDelete),
            ),
          ],
        ],
      ),
    ),
  );
}
