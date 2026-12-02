import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'dose.dart';
import 'boogi_room.dart';
import 'boogi_services.dart';
import 'forms.dart';
import 'preferences.dart';
import 'senior.dart';
import 'tokens.dart';

typedef DialPhone = Future<bool> Function(String number);

void main() => runApp(const YaksonApp());

class YaksonApp extends StatelessWidget {
  const YaksonApp({super.key, this.now = DateTime.now, this.dial});

  final DateTime Function() now;
  final DialPhone? dial;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '약손케어',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: YaksonColor.brandStrong,
        surface: YaksonColor.surface,
      ),
      scaffoldBackgroundColor: YaksonColor.canvas,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['Noto Sans KR'],
      textTheme: TextTheme(
        bodyMedium: type(18),
        bodyLarge: type(20),
        labelLarge: type(18),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        constraints: BoxConstraints(minHeight: 56),
      ),
    ),
    home: _Home(now: now, dial: dial),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.now, required this.dial});

  final DateTime Function() now;
  final DialPhone? dial;

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  static const _phone = MethodChannel('yaksoncare/phone');
  static const _emergencyNumber = '119';

  final _prefs = YaksonPreferences();
  final _alarms = BoogiAlarms();
  final _announced = <String>{};
  bool _showingAlarm = false;

  Future<void> _schedule({bool ask = false}) async {
    final note = await _alarms.sync(_book, widget.now(), ask: ask);
    if (mounted && note != null) _notice(note);
  }

  void _remind() {
    if (_showingAlarm ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) {
      return;
    }
    final now = widget.now();
    final due = _book
        .onDay(now)
        .where(
          (d) =>
              d.takenAt == null &&
              !d.closed &&
              now.difference(d.due).inSeconds >= 0 &&
              now.difference(d.due).inSeconds < 60 &&
              !_announced.contains(d.key),
        )
        .toList();
    if (due.isEmpty) return;
    _announced.addAll(due.map((d) => d.key));
    final refill = due.any(
      (d) => _book.medicines.any(
        (m) =>
            m.id == d.medicineId &&
            m.lastDay == calendarDay(now) &&
            m.schedules.last.minute == d.due.hour * 60 + d.due.minute,
      ),
    );
    final message = refill ? '$doseMessage $refillMessage' : doseMessage;
    _showingAlarm = true;
    unawaited(say(message));
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('부기의 복약 알람'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            boogiArtwork('hello', height: 155),
            Text(message),
            Text(due.map((d) => d.name).join(', ')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('확인'),
          ),
        ],
      ),
    ).whenComplete(() {
      _showingAlarm = false;
      stopVoice();
    });
  }

  late final Timer _clock;
  late final AppLifecycleListener _lifecycle;
  DoseBook _book = const DoseBook();
  Guardian? _guardian;
  String _name = '';
  String? _recordedMedicine;
  DataSection? _damaged;
  bool _loaded = false;
  bool _loadFailed = false;
  bool _busy = false;
  bool _openingPhone = false;
  bool _family = false;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _refresh();
        if (_loaded) unawaited(_schedule());
      },
    );
    unawaited(_load());
  }

  void _refresh() {
    if (_loaded && mounted) {
      setState(() {});
      _remind();
    }
  }

  @override
  void dispose() {
    _clock.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadFailed || _damaged != null) {
      setState(() {
        _loadFailed = false;
        _damaged = null;
      });
    }
    try {
      final saved = await _prefs.read();
      if (!mounted) return;
      setState(() {
        _book = saved.book;
        _guardian = saved.guardian;
        _name = saved.name;
        _loaded = true;
      });
      unawaited(_schedule());
    } on DamagedSection catch (error) {
      if (mounted) setState(() => _damaged = error.section);
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<bool> _ask(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(title),
          content: Text(body),
          actions: [
            _dialogCancel(context),
            YaksonButton(
              action,
              minHeight: 56,
              size: 18,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ) ==
      true;

  Widget _dialogCancel(BuildContext context, {String label = '취소'}) =>
      YaksonButton(
        label,
        minHeight: 56,
        size: 18,
        background: YaksonColor.neutral,
        foreground: YaksonColor.primary,
        onPressed: () => Navigator.pop(context),
      );

  Future<void> _reset(DataSection section) async {
    final reset = await _ask(
      '저장 데이터를 초기화할까요?',
      '${section.label}만 이 기기에서 삭제돼요.',
      '초기화',
    );
    if (!reset || !mounted) return;
    final saved = await _write(() => _prefs.reset(section), () {});
    if (saved && mounted) await _load();
  }

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<bool> _write(Future<void> Function() save, VoidCallback apply) async {
    if (_busy) return false;
    setState(() => _busy = true);
    try {
      await save();
      if (!mounted) return false;
      setState(apply);
      return true;
    } on Object {
      if (mounted) _notice('저장할 수 없어요. 다시 시도해 주세요.');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _saveBook(DoseBook book) =>
      _write(() => _prefs.writeBook(book), () {
        _book = book;
      });

  Future<void> _editMedicine([Medicine? medicine]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MedicineForm(
            medicine: medicine,
            now: widget.now,
            onSave: (draft, lastDay) async {
              final saved = await _saveBook(
                _book.saveMedicine(
                  draft,
                  widget.now(),
                  previous: medicine,
                  lastDay: lastDay,
                ),
              );
              if (saved) await _schedule(ask: true);
              return saved;
            },
          ),
        ),
      );

  Future<void> _stopMedicine(Medicine medicine) async {
    final stop = await _ask(
      '복용 일정을 중지할까요?',
      '${medicine.name}의 예정 일정을 중지해요. 지금까지 기록은 보관해요.',
      '일정 중지',
    );
    if (stop &&
        mounted &&
        await _saveBook(_book.stop(medicine, widget.now()))) {
      await _schedule();
    }
  }

  Future<void> _editGuardian() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => GuardianForm(
        guardian: _guardian,
        onSave: (guardian) => _write(
          () => _prefs.writeGuardian(guardian),
          () => _guardian = guardian,
        ),
        onDelete: () =>
            _write(() => _prefs.writeGuardian(null), () => _guardian = null),
      ),
    ),
  );

  Future<void> _editName() async {
    var draft = _name;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('내 이름·호칭'),
        content: TextFormField(
          initialValue: draft,
          maxLength: 20,
          onChanged: (value) => draft = value,
          decoration: const InputDecoration(
            labelText: '이름 또는 호칭',
            helperText: '비워 두면 기본 호칭을 사용해요.',
            helperMaxLines: 2,
          ),
        ),
        actions: [
          _dialogCancel(context),
          YaksonButton(
            '저장',
            minHeight: 56,
            size: 18,
            onPressed: () => Navigator.pop(context, draft.trim()),
          ),
        ],
      ),
    );
    if (name != null && mounted) {
      await _write(() => _prefs.writeName(name), () => _name = name);
    }
  }

  Future<void> _call(String number) async {
    if (_openingPhone) return;
    _openingPhone = true;
    try {
      final dial = widget.dial;
      if (kIsWeb && dial == null) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(number == _emergencyNumber ? '119 전화 예시' : '보호자 전화 예시'),
            content: Text('$number\n휴대폰에서는 시스템 전화 화면이 열려요.'),
            actions: [_dialogCancel(context, label: '닫기')],
          ),
        );
        return;
      }
      final opened = dial == null
          ? await _phone.invokeMethod<bool>('openDialer', number) == true
          : await dial(number);
      if (!opened && mounted) _dialUnavailable(number);
    } on PlatformException {
      if (mounted) _dialUnavailable(number);
    } on MissingPluginException {
      if (mounted) _dialUnavailable(number);
    } finally {
      _openingPhone = false;
    }
  }

  void _dialUnavailable(String number) {
    _notice(
      number == _emergencyNumber
          ? '이 기기에서 전화를 열 수 없어요. 전화가 가능한 기기에서 119를 눌러 주세요.'
          : '이 기기에서 전화 화면을 열 수 없어요.',
    );
  }

  void _guardianAction() {
    final guardian = _guardian;
    if (guardian == null) {
      unawaited(_editGuardian());
    } else {
      unawaited(_call(guardian.number));
    }
  }

  Future<void> _record(List<Dose> doses) async {
    final selected = await showDialog<Dose>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(doses.length == 1 ? '복약 기록 확인' : '먹은 약을 선택해 주세요'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              clockText(doses.first.due),
              style: type(18, c: YaksonColor.secondary),
            ),
            for (final dose in doses) ...[
              const SizedBox(height: 12),
              Text(dose.name, style: type(22, w: FontWeight.w800)),
              if (dose.note.isNotEmpty) Text(dose.note),
              const SizedBox(height: 8),
              YaksonButton(
                doses.length == 1 ? '복약 기록 저장' : '${dose.name} 기록',
                minHeight: 56,
                size: 18,
                onPressed: () => Navigator.pop(context, dose),
              ),
            ],
          ],
        ),
        actions: [_dialogCancel(context)],
      ),
    );
    if (!mounted || selected == null) return;
    final updated = _book.record(selected.key, widget.now());
    if (identical(updated, _book)) {
      _notice('이미 기록했거나 기록 가능 시간이 지났어요.');
      return;
    }
    if (await _saveBook(updated) && mounted) {
      setState(() => _recordedMedicine = selected.name);
      unawaited(_schedule());
    }
  }

  Future<void> _openSettings() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) => Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            title: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
              onPressed: () => Navigator.maybePop(context),
              child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
            ),
          ),
          body: SafeArea(
            child: _settings(
              onGuardian: () async {
                await _editGuardian();
                if (context.mounted) refresh(() {});
              },
              onName: () async {
                await _editName();
                if (context.mounted) refresh(() {});
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _settings({
    required VoidCallback onGuardian,
    required VoidCallback onName,
  }) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('설정', style: type(32, w: FontWeight.w800)),
      ),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('대표 보호자', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              _guardian == null
                  ? '등록된 번호가 없어요.'
                  : '${_guardian!.label} · 번호 등록됨',
              style: type(18, c: YaksonColor.secondary),
            ),
            const SizedBox(height: 12),
            YaksonButton(
              '보호자 전화번호',
              minHeight: 56,
              size: 18,
              background: YaksonColor.brandSubtle,
              foreground: YaksonColor.brandStrong,
              onPressed: onGuardian,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _name.isEmpty ? '기본 호칭 사용 중' : _name,
              style: type(20, w: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            YaksonButton(
              '내 이름·호칭',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: onName,
            ),
          ],
        ),
      ),
    ],
  );

  Widget _loadPage() {
    final section = _damaged;
    return Center(
      child: !_loadFailed && section == null
          ? const CircularProgressIndicator()
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    section == null
                        ? '저장 데이터를 불러올 수 없어요.'
                        : '${section.label} 데이터가 손상됐어요.',
                    style: type(22, w: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  YaksonButton('다시 불러오기', onPressed: _busy ? null : _load),
                  if (section != null) ...[
                    const SizedBox(height: 12),
                    YaksonButton(
                      '손상된 데이터 초기화',
                      minHeight: 56,
                      size: 18,
                      background: YaksonColor.surface,
                      foreground: YaksonColor.dangerText,
                      onPressed: _busy ? null : () => _reset(section),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  @override
  @override
  Widget build(BuildContext context) {
    if (!_loaded) return Scaffold(body: SafeArea(child: _loadPage()));

    final now = widget.now();
    final today = _book.onDay(now);
    final upcoming = _book
        .near(now)
        .where((dose) => dose.status(now) == DoseStatus.scheduled)
        .toList();
    final guardian = _guardian;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    '약손케어   /   부기',
                    style: type(15, c: YaksonColor.secondary),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(56, 56),
                    ),
                    onPressed: () => setState(() => _family = !_family),
                    child: Text(
                      _family ? '어르신 화면' : '가족 화면',
                      style: type(
                        17,
                        w: FontWeight.w700,
                        c: YaksonColor.brandStrong,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _family
                  ? FamilyPage(
                      name: _name.isEmpty ? '엄마' : _name,
                      now: now,
                      doses: today,
                      onSettings: _openSettings,
                    )
                  : _tab == 0
                  ? SeniorHome(
                      room: BoogiRoom(
                        now: now,
                        book: _book,
                        name: _name,
                        onSettings: _openSettings,
                        onMedicine: () => setState(() => _tab = 1),
                      ),
                      now: now,
                      name: _name,
                      today: today,
                      upcoming: upcoming,
                      hasMedicine: _book.medicines.isNotEmpty,
                      recordedMedicine: _recordedMedicine,
                      guardianLabel: guardian == null
                          ? '보호자 번호 등록'
                          : '${guardian.label}에게 전화',
                      onAdd: _editMedicine,
                      onGuardian: _guardianAction,
                      onEmergency: () => _call(_emergencyNumber),
                      onRecord: _record,
                    )
                  : MedicineList(
                      medicines: _book.medicines,
                      onAdd: _editMedicine,
                      onEdit: _editMedicine,
                      onStop: _stopMedicine,
                      onSettings: _openSettings,
                    ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _family ? null : _navigation(),
    );
  }

  Widget _navigation() => ColoredBox(
    color: YaksonColor.surface,
    child: SafeArea(
      top: false,
      child: Row(
        children: [
          _tabButton(0, '홈', _tab == 0 ? 'home_imgicon1' : 'cabinet_imgicon1'),
          _tabButton(
            1,
            '내 약통',
            _tab == 1 ? 'cabinet_imgicon2' : 'home_imgicon2',
          ),
        ],
      ),
    ),
  );

  Widget _tabButton(int index, String label, String image) => Expanded(
    child: Semantics(
      selected: _tab == index,
      child: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(56, 64)),
        onPressed: () => setState(() => _tab = index),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            figmaIcon(image, 24),
            Text(
              label,
              style: type(
                18,
                w: FontWeight.w800,
                c: _tab == index ? YaksonColor.primary : YaksonColor.tertiary,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
