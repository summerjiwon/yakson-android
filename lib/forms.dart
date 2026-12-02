import 'package:flutter/material.dart';

import 'dose.dart';
import 'boogi_services.dart';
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
  final Future<bool> Function(MedicineDraft, DateTime?) onSave;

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
  late DateTime? _lastDay = widget.medicine?.lastDay;
  String? _scanNote;
  bool _scanning = false;

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      final text = await scanPrescription();
      if (!mounted || text == null) return;
      final days = prescriptionDays(text);
      setState(() {
        _scanNote = text.isEmpty ? '글자를 읽지 못했어요. 직접 입력해 주세요.' : text;
        final label = RegExp(
          r'(?:약품명|의약품명|제품명)\s*[:：]\s*([^\r\n]{1,60})',
        ).firstMatch(text);
        if (label != null && _name.text.trim().isEmpty) {
          _name.text = label.group(1)!.trim();
        }
        if (days != null) _lastDay = calendarDay(widget.now(), days - 1);
      });
    } catch (_) {
      if (mounted) {
        setState(() => _scanNote = '카메라로 읽을 수 없어요. 약 봉투를 보고 직접 입력해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  String? _timeError;
  bool _saving = false;

  Future<void> _pick([int? index]) async {
    final previous = index == null ? null : _times[index].minute;
    final initial = previous == null
        ? TimeOfDay.fromDateTime(widget.now())
        : TimeOfDay(hour: previous ~/ 60, minute: previous % 60);
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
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
    ), _lastDay);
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
          if (supportsDeviceFeatures)
            OutlinedButton.icon(
              onPressed: _scanning ? null : _scan,
              icon: const Icon(Icons.document_scanner_outlined),
              label: Text(_scanning ? '처방전 읽는 중…' : '처방전 촬영'),
            ),
          if (_scanNote != null) ...[
            const Text(
              '약 이름과 인식 결과를 처방전과 확인해 주세요. 기간은 오늘부터 계산해요. 종료일은 아래에서 수정할 수 있어요.',
            ),
            SelectableText(_scanNote!),
          ],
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
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            onPressed: () async {
              final today = calendarDay(widget.now());
              final last = _lastDay;
              final day = await showDatePicker(
                context: context,
                initialDate: last != null && !last.isBefore(today)
                    ? last
                    : today,
                firstDate: today,
                lastDate: DateTime(today.year + 10, 12, 31),
              );
              if (mounted && day != null) setState(() => _lastDay = day);
            },
            label: Text(
              _lastDay == null
                  ? '복약 종료일 선택 (선택)'
                  : '마지막 복약일 ${_lastDay!.year}.${_lastDay!.month}.${_lastDay!.day}',
            ),
          ),
          if (_lastDay != null)
            TextButton(
              onPressed: () => setState(() => _lastDay = null),
              child: const Text('종료일 지우기'),
            ),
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
            onPressed: _saving || _scanning ? null : _save,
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
