import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'dose.dart';
import 'family_ui.dart';
import 'medicine_group.dart';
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

/// A change to a medicine's photo: null keeps it, `(bytes: null)` removes it.
typedef PhotoEdit = ({Uint8List? bytes});

class MedicineForm extends StatefulWidget {
  const MedicineForm({
    super.key,
    this.medicine,
    required this.now,
    required this.onSave,
    this.photo,
    this.pickPhoto,
  });

  final Medicine? medicine;
  final DateTime Function() now;

  /// Saves the medicine; the group is null unless the person chose one.
  final Future<bool> Function(
    MedicineDraft draft,
    PhotoEdit? photo,
    MedicineGroup? group,
  )
  onSave;

  /// The saved photo of this medicine, if there is one.
  final Uint8List? photo;

  /// Takes or chooses a photo. Without it the photo section is hidden.
  final Future<Uint8List?> Function(ImageSource source)? pickPhoto;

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
  // A stopped medicine started again does not keep a day that has passed,
  // or 부기 would ask at once whether it is finished.
  late DateTime? _refill = switch (widget.medicine) {
    final Medicine medicine
        when !medicine.active &&
            (medicine.daysLeftOn(widget.now()) ?? 1) <= 0 =>
      null,
    final medicine => medicine?.refill,
  };
  late MedicineGroup? _group = widget.medicine?.group;
  late Uint8List? _photo = widget.photo;
  bool _photoChanged = false;
  String? _photoError;
  String? _timeError;
  bool _saving = false;

  Future<void> _takePhoto(ImageSource source) async {
    final pick = widget.pickPhoto;
    if (pick == null) return;
    final Uint8List? photo;
    try {
      photo = await pick(source);
    } on Object {
      if (mounted) {
        setState(() => _photoError = '사진을 열 수 없어요. 카메라·사진 권한을 확인해 주세요.');
      }
      return;
    }
    if (photo == null || !mounted) return;
    setState(() {
      _photo = photo;
      _photoChanged = true;
      _photoError = null;
    });
  }

  /// The group shown: the person's choice, or a guess from the name.
  MedicineGroup get _shownGroup =>
      _group ?? guessGroup(_name.text) ?? MedicineGroup.other;

  Future<void> _pickGroup() async {
    final picked = await showModalBottomSheet<MedicineGroup>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('어떤 약이에요?', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              '약 봉투나 약사님 설명을 보고 골라 주세요. 같은 종류끼리 묶어서 보여 드려요.',
              style: type(17, c: YaksonColor.secondary),
            ),
            const SizedBox(height: 8),
            for (final group in MedicineGroup.values)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: YaksonButton(
                  group.label,
                  minHeight: 54,
                  size: 19,
                  background: group == _shownGroup
                      ? YaksonColor.brandSubtle
                      : YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () => Navigator.pop(context, group),
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _group = picked);
  }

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
    final saved = await widget.onSave(
      (
        name: _name.text.trim(),
        note: _note.text.trim(),
        times: List.of(_times),
        refill: _refill,
      ),
      _photoChanged ? (bytes: _photo) : null,
      _group,
    );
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
            onChanged: (_) {
              if (_group == null) setState(() {});
            },
            validator: (value) =>
                (value ?? '').trim().isEmpty ? '약 이름을 적어 주세요.' : null,
          ),
          const SizedBox(height: 4),
          Text('약 종류', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            _group != null
                ? _shownGroup.label
                : _name.text.trim().isEmpty
                ? '약 이름을 적으면 부기가 종류를 찾아요.'
                : guessGroup(_name.text) == null
                ? '그 밖의 약 (종류를 고르면 같은 약끼리 묶어요)'
                : '${_shownGroup.label} (이름으로 찾았어요)',
            style: type(19, c: YaksonColor.body),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
              onPressed: _saving ? null : _pickGroup,
              child: const Text('종류 고르기'),
            ),
          ),
          const SizedBox(height: 10),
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
          if (widget.pickPhoto != null) ...[
            const SizedBox(height: 18),
            Text('약 사진 (선택)', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              '알약이나 약 봉투를 찍어 두면 약 먹을 때 크게 보여 드려요.',
              style: type(18, c: YaksonColor.secondary),
            ),
            const SizedBox(height: 8),
            if (_photo case final Uint8List photo)
              MedicinePhoto(
                photo,
                name: _name.text.trim().isEmpty ? '약' : _name.text.trim(),
                height: 180,
              ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: _saving
                      ? null
                      : () => _takePhoto(ImageSource.camera),
                  child: Text(_photo == null ? '사진 찍기' : '다시 찍기'),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: _saving
                      ? null
                      : () => _takePhoto(ImageSource.gallery),
                  child: const Text('앨범에서 고르기'),
                ),
                if (_photo != null)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(56, 56),
                    ),
                    onPressed: _saving
                        ? null
                        : () => setState(() {
                            _photo = null;
                            _photoChanged = true;
                          }),
                    child: const Text('사진 지우기'),
                  ),
              ],
            ),
            if (_photoError case final String error)
              Text(error, style: type(18, c: YaksonColor.dangerText)),
          ],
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

/// Who the one matched family member is to her.
const familyRelations = ['딸', '아들', '며느리', '사위', '손주', '배우자', '형제·자매'];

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
  late final _name = TextEditingController(text: widget.guardian?.name);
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
        Guardian(
          label.isEmpty ? '딸' : label,
          normalizedPhone(_number.text)!,
          name: _name.text.trim(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _label.dispose();
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: '연결한 가족 (1명)',
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '어르신과 1:1로 연결할 가족 한 명을 등록해 주세요. '
            '부기가 이 번호로 전화를 걸어 드려요.',
            style: type(18, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final relation in familyRelations)
                ChoiceChip(
                  label: Text(relation, style: type(17)),
                  selected: _label.text.trim() == relation,
                  onSelected: (_) => setState(() => _label.text = relation),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _label,
            maxLength: 10,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: '어르신이 부르는 호칭',
              hintText: '딸',
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _name,
            maxLength: 20,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '가족 이름 (선택)',
              hintText: '김지원',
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
            _saving ? '저장 중…' : '가족 연결 저장',
            onPressed: _saving ? null : _save,
          ),
          if (widget.guardian != null) ...[
            const SizedBox(height: 10),
            YaksonButton(
              '연결 끊기',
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

class VisitForm extends StatefulWidget {
  const VisitForm({
    super.key,
    this.visit,
    required this.now,
    required this.onSave,
    this.onDelete,
  });

  final Visit? visit;
  final DateTime Function() now;
  final Future<bool> Function(VisitDraft) onSave;
  final Future<bool> Function()? onDelete;

  @override
  State<VisitForm> createState() => _VisitFormState();
}

class _VisitFormState extends State<VisitForm> {
  final _form = GlobalKey<FormState>();
  late final _place = TextEditingController(text: widget.visit?.place);
  late final _memo = TextEditingController(text: widget.visit?.memo);
  late DateTime? _day = widget.visit == null
      ? null
      : calendarDay(widget.visit!.at);
  late int? _minute = widget.visit == null
      ? null
      : widget.visit!.at.hour * 60 + widget.visit!.at.minute;
  String? _error;
  bool _saving = false;

  Future<void> _pickDay() async {
    final today = calendarDay(widget.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? calendarDay(today, 1),
      firstDate: today,
      lastDate: calendarDay(today, 365),
      helpText: '병원 가는 날',
    );
    if (picked != null && mounted) {
      setState(() {
        _day = picked;
        _error = null;
      });
    }
  }

  Future<void> _pickTime() async {
    final minute = _minute ?? 10 * 60;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      helpText: '진료 시간',
    );
    if (picked != null && mounted) {
      setState(() {
        _minute = picked.hour * 60 + picked.minute;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final valid = _form.currentState!.validate();
    final day = _day;
    final minute = _minute;
    final at = day == null || minute == null
        ? null
        : DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);
    setState(
      () => _error = at == null
          ? '날짜와 시간을 정해 주세요.'
          : at.isBefore(widget.now())
          ? '이미 지난 시간이에요. 다시 정해 주세요.'
          : null,
    );
    if (!valid || _error != null) return;
    setState(() => _saving = true);
    final saved = await widget.onSave((
      at: at!,
      place: _place.text.trim(),
      memo: _memo.text.trim(),
    ));
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final delete = widget.onDelete;
    if (_saving || delete == null) return;
    setState(() => _saving = true);
    final done = await delete();
    if (!mounted) return;
    if (done) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _place.dispose();
    _memo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final day = _day;
    final minute = _minute;
    return FormPage(
      title: widget.visit == null ? '병원 가는 날 등록' : '병원 가는 날 수정',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _place,
              maxLength: 40,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: '병원 이름',
                hintText: '예: 동네 내과, 부산대병원 심장내과',
              ),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? '병원 이름을 적어 주세요.' : null,
            ),
            const SizedBox(height: 14),
            Text('날짜와 시간', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              day == null
                  ? '전날 저녁 7시와 두 시간 전에 부기가 알려 드려요.'
                  : '${day.year}년 ${day.month}월 ${day.day}일 '
                        '${weekdayNames[day.weekday - 1]}요일'
                        '${minute == null ? '' : ' ${timeText(minute)}'}',
              style: type(
                day == null ? 18 : 20,
                w: day == null ? FontWeight.w400 : FontWeight.w700,
                c: day == null ? YaksonColor.secondary : YaksonColor.primary,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: _saving ? null : _pickDay,
                  child: Text(day == null ? '날짜 정하기' : '날짜 바꾸기'),
                ),
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: _saving ? null : _pickTime,
                  child: Text(minute == null ? '시간 정하기' : '시간 바꾸기'),
                ),
              ],
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: type(18, c: YaksonColor.dangerText),
                ),
              ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _memo,
              maxLength: 80,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '챙길 것 (선택)',
                hintText: '예: 공복으로 가기, 혈압 수첩',
              ),
            ),
            const SizedBox(height: 12),
            YaksonButton(
              _saving ? '저장 중…' : '저장',
              onPressed: _saving ? null : _save,
            ),
            if (widget.onDelete != null) ...[
              const SizedBox(height: 8),
              YaksonButton(
                '이 날 지우기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.surface,
                foreground: YaksonColor.dangerText,
                onPressed: _saving ? null : _delete,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
