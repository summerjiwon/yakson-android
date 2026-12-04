import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'forms.dart';
import 'health.dart';
import 'health_ui.dart';
import 'preferences.dart';
import 'senior.dart';
import 'tokens.dart';

typedef DialPhone = Future<bool> Function(String number);
typedef Speak = Future<void> Function(String text);

void main() => runApp(const YaksonApp());

class YaksonApp extends StatelessWidget {
  const YaksonApp({super.key, this.now = DateTime.now, this.dial, this.speak});

  final DateTime Function() now;
  final DialPhone? dial;

  /// Reads 부기's words aloud. Defaults to the device text-to-speech engine.
  final Speak? speak;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '부기야, 부탁해!',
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
    home: _Home(now: now, dial: dial, speak: speak),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.now, required this.dial, required this.speak});

  final DateTime Function() now;
  final DialPhone? dial;
  final Speak? speak;

  @override
  State<_Home> createState() => _HomeState();
}

enum _Answer { taken, unsure, notYet }

class _HomeState extends State<_Home> {
  static const _phone = MethodChannel('yaksoncare/phone');
  static const _emergencyNumber = '119';

  final _prefs = YaksonPreferences();
  late final Timer _clock;
  late final AppLifecycleListener _lifecycle;
  DoseBook _book = const DoseBook();
  BoogiState _boogi = const BoogiState();
  HealthLog _health = const HealthLog();
  Guardian? _guardian;
  String _name = '';
  DataSection? _damaged;
  bool _loaded = false;
  bool _loadFailed = false;
  bool _busy = false;
  bool _openingPhone = false;
  bool _family = false;
  bool _dialogOpen = false;
  int _tab = 0;
  FlutterTts? _tts;

  /// Dose keys whose time already arrived, so 부기 calls only once per dose.
  final _seen = <String>{};

  /// What 부기 said last, shown until it is stale.
  BoogiLine? _event;
  DateTime? _eventAt;

  String get _displayName => _name.isEmpty ? '어머님' : _name;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    unawaited(_load());
  }

  void _refresh() {
    if (!_loaded || !mounted) return;
    setState(() {});
    _callWhenDue();
  }

  @override
  void dispose() {
    _clock.cancel();
    _lifecycle.dispose();
    unawaited(_tts?.stop());
    super.dispose();
  }

  List<Dose> _recordable(DateTime now) =>
      _book.near(now).where((dose) => dose.canRecord(now)).toList();

  /// When a dose time arrives while the app is open, 부기 calls like a video call.
  void _callWhenDue() {
    final now = widget.now();
    final due = _recordable(now);
    final fresh = due.where((dose) => !_seen.contains(dose.key)).toList();
    _seen.addAll(due.map((dose) => dose.key));
    if (fresh.isEmpty || _dialogOpen || _busy || _family) return;
    final group = due.where((dose) => dose.due == fresh.first.due).toList();
    unawaited(_record(group, call: true));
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
        _boogi = saved.boogi;
        _health = saved.health;
        _loaded = true;
      });
      _seen.addAll(_recordable(widget.now()).map((dose) => dose.key));
    } on DamagedSection catch (error) {
      if (mounted) setState(() => _damaged = error.section);
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<void> _speak(String text) async {
    if (!_boogi.voice) return;
    try {
      final speak = widget.speak;
      if (speak != null) return await speak(text);
      final tts = _tts ??= FlutterTts();
      await tts.setLanguage('ko-KR');
      await tts.setSpeechRate(.45);
      await tts.stop();
      await tts.speak(text);
    } on Object {
      // Speech is a convenience; the words are always on screen.
    }
  }

  void _say(BoogiLine line, {bool aloud = true}) {
    setState(() {
      _event = line;
      _eventAt = widget.now();
    });
    if (aloud) unawaited(_speak(line.text));
  }

  BoogiLine? _recentEvent(DateTime now) {
    final at = _eventAt;
    if (at == null || now.difference(at) > const Duration(minutes: 10)) {
      return null;
    }
    return _event;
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

  Future<bool> _saveBoogi(BoogiState boogi) =>
      _write(() => _prefs.writeBoogi(boogi), () => _boogi = boogi);

  /// Saves 부기 and announces a level-up when it happens.
  Future<void> _grow(BoogiState next, BoogiLine line) async {
    final before = _boogi.level;
    if (!await _saveBoogi(next) || !mounted) return;
    _say(
      next.level > before
          ? BoogiLine(BoogiArt.hero.asset, '두두등장! 부기가 레벨 ${next.level}이 됐어요!')
          : line,
    );
  }

  Future<void> _editMedicine([Medicine? medicine]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MedicineForm(
            medicine: medicine,
            now: widget.now,
            onSave: (draft) => _saveBook(
              _book.saveMedicine(draft, widget.now(), previous: medicine),
            ),
          ),
        ),
      );

  Future<void> _stopMedicine(Medicine medicine) async {
    final stop = await _ask(
      '복용 일정을 중지할까요?',
      '${medicine.name}의 예정 일정을 중지해요. 지금까지 기록은 보관해요.',
      '일정 중지',
    );
    if (stop && mounted) await _saveBook(_book.stop(medicine, widget.now()));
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

  /// Asks whether the medicine was taken: yes, not yet, or can't remember.
  Future<void> _record(List<Dose> doses, {bool call = false}) async {
    if (_dialogOpen) return;
    final names = doses.map((dose) => dose.name).join(', ');
    if (call) unawaited(_speak('$_displayName, $names 드실 시간이에요.'));
    _dialogOpen = true;
    final (Dose, _Answer)? answer;
    try {
      answer = await showDialog<(Dose, _Answer)>(
        context: context,
        barrierDismissible: !call,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(
            call
                ? '부기의 복약 알림'
                : doses.length == 1
                ? '복약 기록 확인'
                : '먹은 약을 선택해 주세요',
          ),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(child: boogiPicture(BoogiArt.hello.asset, 110)),
              const SizedBox(height: 8),
              Text(
                call
                    ? '$_displayName, ${clockText(doses.first.due)} 약 드실 시간이에요.'
                    : clockText(doses.first.due),
                style: type(18, c: YaksonColor.secondary),
              ),
              for (final dose in doses) ...[
                const SizedBox(height: 12),
                Text(dose.name, style: type(22, w: FontWeight.w800)),
                if (dose.note.isNotEmpty) Text(dose.note),
                const SizedBox(height: 8),
                YaksonButton(
                  doses.length == 1 ? '먹었어요' : '${dose.name} 먹었어요',
                  minHeight: 60,
                  size: 20,
                  onPressed: () =>
                      Navigator.pop(context, (dose, _Answer.taken)),
                ),
                const SizedBox(height: 8),
                YaksonButton(
                  doses.length == 1 ? '기억이 안 나요' : '${dose.name} 기억이 안 나요',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.warningSubtle,
                  foreground: YaksonColor.warningText,
                  onPressed: () =>
                      Navigator.pop(context, (dose, _Answer.unsure)),
                ),
              ],
            ],
          ),
          actions: [
            YaksonButton(
              '아직 안 먹었어요',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: () =>
                  Navigator.pop(context, (doses.first, _Answer.notYet)),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted || answer == null) return;
    final (selected, choice) = answer;
    final now = widget.now();
    switch (choice) {
      case _Answer.notYet:
        _say(
          BoogiLine(BoogiArt.hello.asset, '괜찮아요. 물과 함께 드시고 "약 먹었어요"를 눌러 주세요.'),
        );
      case _Answer.taken:
        final book = _book.record(selected.key, now);
        if (identical(book, _book)) {
          _notice('이미 기록했거나 기록 가능 시간이 지났어요.');
          return;
        }
        var boogi = _boogi.rewardDose(selected.key, now);
        final tally = book.tally(now, now);
        final allDone = tally.total > 0 && tally.taken == tally.total;
        if (allDone) boogi = boogi.claim(Mission.allDoses, now);
        final gained = boogi.coins - _boogi.coins;
        final before = _boogi.level;
        final saved = await _write(
          () async {
            await _prefs.writeBook(book);
            await _prefs.writeBoogi(boogi);
          },
          () {
            _book = book;
            _boogi = boogi;
          },
        );
        if (!saved || !mounted) return;
        _say(
          boogi.level > before
              ? BoogiLine(
                  BoogiArt.hero.asset,
                  '두두등장! ${selected.name} 기록 완료, 부기가 레벨 ${boogi.level}이 됐어요!',
                )
              : BoogiLine(
                  allDone ? BoogiArt.love.asset : BoogiArt.cheer.asset,
                  '${selected.name} 잘 드셨어요! '
                  '${gained > 0 ? '코인 $gained개를 받았어요. ' : ''}'
                  '${allDone ? '오늘 약을 모두 드셨어요!' : ''}',
                ),
        );
      case _Answer.unsure:
        final book = _book.markUnsure(selected.key, now);
        if (identical(book, _book)) {
          _notice('이미 기록했거나 기록 가능 시간이 지났어요.');
          return;
        }
        if (!await _saveBook(book) || !mounted) return;
        await _unsureAdvice(selected.name);
    }
  }

  /// Never guess a dose: no extra pill, ask a pharmacist or the guardian.
  Future<void> _unsureAdvice(String medicine) async {
    final line = BoogiLine(
      BoogiArt.confused.asset,
      '괜찮아요. $medicine, 한 번 더 드시지 마세요. '
      '남은 약을 세어 보거나 약사·보호자에게 확인해요.',
    );
    _say(line);
    final guardian = _guardian;
    final callGuardian = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('약을 더 드시지 마세요'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(child: boogiPicture(BoogiArt.confused.asset, 110)),
            const SizedBox(height: 8),
            Text(line.text, style: type(19)),
            const SizedBox(height: 8),
            Text(
              '기억 안 남으로 기록했어요. 가족 화면에서 확인할 수 있어요.',
              style: type(17, c: YaksonColor.secondary),
            ),
          ],
        ),
        actions: [
          if (guardian != null)
            YaksonButton(
              '${guardian.label}에게 확인 전화',
              minHeight: 56,
              size: 18,
              onPressed: () => Navigator.pop(context, true),
            ),
          _dialogCancel(context, label: '확인'),
        ],
      ),
    );
    if (callGuardian == true && guardian != null && mounted) {
      await _call(guardian.number);
    }
  }

  Future<void> _saveHealth(HealthDay day) async {
    final now = widget.now();
    final health = _health.put(now, day);
    var boogi = _boogi;
    if (day.hasRecord) boogi = boogi.claim(Mission.health, now);
    if (day.walk >= 30) boogi = boogi.claim(Mission.walk, now);
    if (day.water >= 6) boogi = boogi.claim(Mission.water, now);
    final gained = boogi.coins - _boogi.coins;
    final saved = await _write(
      () async {
        await _prefs.writeHealth(health);
        if (gained > 0) await _prefs.writeBoogi(boogi);
      },
      () {
        _health = health;
        _boogi = boogi;
      },
    );
    if (saved && gained > 0 && mounted) {
      _say(BoogiLine(BoogiArt.good.asset, '건강 미션 성공! 코인 $gained개를 받았어요.'));
    }
  }

  Future<void> _checkSymptoms() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SymptomCheck(
        speak: (text) => unawaited(_speak(text)),
        onDone: (symptoms) async {
          final now = widget.now();
          final day = _health
              .on(now)
              .copyWith(checked: true, symptoms: symptoms);
          final health = _health.put(now, day);
          final boogi = _boogi.claim(Mission.health, now);
          final saved = await _write(
            () async {
              await _prefs.writeHealth(health);
              await _prefs.writeBoogi(boogi);
            },
            () {
              _health = health;
              _boogi = boogi;
            },
          );
          if (saved && mounted) {
            _say(
              symptoms.isEmpty
                  ? BoogiLine(BoogiArt.facePleased.asset, '불편한 곳이 없다니 다행이에요!')
                  : BoogiLine(
                      BoogiArt.faceSad.asset,
                      '알려 주셔서 고마워요. '
                      '${symptoms.map((item) => item.label).join(', ')} 증상은 '
                      '약사나 보호자에게 꼭 이야기해 주세요.',
                    ),
            );
          }
          return saved;
        },
      ),
    ),
  );

  Future<void> _talk() async {
    final talk = await showBoogiTalk(context, _displayName);
    if (talk == null || !mounted) return;
    final now = widget.now();
    switch (talk) {
      case Talk.good:
        _say(BoogiLine(BoogiArt.love.asset, '다행이에요! 오늘도 같이 건강 챙겨요.'));
      case Talk.soso:
        _say(
          BoogiLine(
            BoogiArt.faceCalm.asset,
            '물 한 잔 마시고 잠깐 걸어 볼까요? 건강 기록에 남기면 코인도 받아요.',
          ),
        );
      case Talk.unwell:
        await _checkSymptoms();
      case Talk.nextDose:
        final next = _book
            .near(now)
            .where((dose) => dose.status(now) == DoseStatus.scheduled)
            .firstOrNull;
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            next == null
                ? '예정된 약이 없어요.'
                : '다음 약: ${clockText(next.due)} ${next.name}',
          ),
        );
      case Talk.forgot:
        _say(
          BoogiLine(
            BoogiArt.confused.asset,
            '약을 한 번 더 드시지 마세요. 남은 약을 세어 보거나 약사·보호자에게 확인해요.',
          ),
        );
    }
  }

  Future<void> _openShop() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) => OutfitShop(
          state: _boogi,
          onBuy: (item) async {
            final next = _boogi.buy(item);
            if (identical(next, _boogi)) return;
            await _grow(next, BoogiLine(item.asset, '새 옷 고마워요! 잘 어울려요?'));
            if (context.mounted) refresh(() {});
          },
          onWear: (item) async {
            await _grow(
              _boogi.wear(item),
              BoogiLine(item.asset, '${item.name} 옷으로 갈아입었어요!'),
            );
            if (context.mounted) refresh(() {});
          },
        ),
      ),
    ),
  );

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
              onVoice: (on) async {
                await _saveBoogi(_boogi.copyWith(voice: on));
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
    required ValueChanged<bool> onVoice,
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
      const SizedBox(height: 12),
      CardSurface(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: 64,
          title: Text('부기 목소리 안내', style: type(20, w: FontWeight.w800)),
          subtitle: Text(
            '복약 시간과 칭찬을 소리로 알려 줘요.',
            style: type(17, c: YaksonColor.secondary),
          ),
          value: _boogi.voice,
          onChanged: onVoice,
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        color: YaksonColor.neutral,
        child: Text(boogiCopyright, style: type(15, c: YaksonColor.secondary)),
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

  BoogiLine _homeLine(DateTime now, List<Dose> today, List<Dose> upcoming) {
    if (_recentEvent(now) case final BoogiLine line) return line;
    final due = _recordable(now);
    if (due.isNotEmpty) {
      final names = due
          .where((dose) => dose.due == due.first.due)
          .map((dose) => dose.name)
          .join(', ');
      return BoogiLine(
        BoogiArt.hello.asset,
        '$names 드실 시간이에요. 드시고 "약 먹었어요"를 눌러 주세요.',
      );
    }
    if (_book.medicines.isEmpty) {
      return BoogiLine(
        BoogiArt.hello.asset,
        '안녕하세요! 저는 부기예요. 드시는 약을 등록하면 시간마다 알려 드릴게요.',
      );
    }
    final statuses = today.map((dose) => dose.status(now)).toList();
    if (statuses.contains(DoseStatus.unsure)) {
      return BoogiLine(
        BoogiArt.confused.asset,
        '기억 안 나는 약이 있어요. 더 드시지 말고 약사·보호자에게 확인해요.',
      );
    }
    if (statuses.contains(DoseStatus.missed)) {
      return BoogiLine(
        BoogiArt.faceSad.asset,
        '놓친 약이 있어요. 한꺼번에 드시지 말고, 다음 약은 부기랑 꼭 챙겨요.',
      );
    }
    if (today.isNotEmpty && statuses.every((s) => s == DoseStatus.taken)) {
      return BoogiLine(BoogiArt.love.asset, '오늘 약을 모두 드셨어요! 정말 잘하셨어요.');
    }
    if (now.hour >= 22 || now.hour < 6) {
      return BoogiLine(BoogiArt.faceSleep.asset, '푹 주무세요. 내일 만나요.');
    }
    final next = upcoming.firstOrNull;
    final outfit = outfitById(_boogi.outfit).asset;
    return BoogiLine(
      outfit,
      next == null
          ? '오늘도 부기랑 건강 챙겨요.'
          : '다음 약: ${clockText(next.due)} ${next.name}. 시간이 되면 부기가 알려 드릴게요.',
    );
  }

  BoogiLine _roomLine(DateTime now) {
    if (_recentEvent(now) case final BoogiLine line) return line;
    final today = _boogi.on(now);
    if (today.meals == 0 && _boogi.coins >= BoogiState.mealPrice) {
      return BoogiLine(BoogiArt.faceCalm.asset, '배가 조금 고파요. 밥 주실래요?');
    }
    return BoogiLine(BoogiArt.facePleased.asset, '오늘도 같이 있어 줘서 고마워요!');
  }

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
    final homeLine = _homeLine(now, today, upcoming);
    final roomLine = _roomLine(now);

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
                    '부기야, 부탁해! 체험판',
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
                      book: _book,
                      health: _health,
                      onSettings: _openSettings,
                    )
                  : switch (_tab) {
                      0 => SeniorHome(
                        now: now,
                        name: _displayName,
                        today: today,
                        upcoming: upcoming,
                        hasMedicine: _book.medicines.isNotEmpty,
                        guardianLabel: guardian == null
                            ? '보호자 번호 등록'
                            : '${guardian.label}에게 전화',
                        onAdd: _editMedicine,
                        onGuardian: _guardianAction,
                        onEmergency: () => _call(_emergencyNumber),
                        onRecord: _record,
                        boogi: _boogi,
                        line: homeLine,
                        onVoice: _boogi.voice
                            ? () => _speak(homeLine.text)
                            : null,
                        refills: [
                          for (final medicine in _book.medicines)
                            if (medicine.daysLeft(now) case final int days
                                when days <= 3)
                              (medicine.name, days),
                        ],
                      ),
                      1 => BoogiRoom(
                        now: now,
                        state: _boogi,
                        line: roomLine,
                        onVoice: _boogi.voice
                            ? () => _speak(roomLine.text)
                            : null,
                        onPet: () => _grow(
                          _boogi.pet(now),
                          BoogiLine(BoogiArt.faceWink.asset, '헤헤, 기분 좋아요!'),
                        ),
                        onFeed: () => _grow(
                          _boogi.feed(now),
                          BoogiLine(
                            BoogiArt.faceEating.asset,
                            '냠냠, 맛있어요! 고마워요.',
                          ),
                        ),
                        onAttend: () => _grow(
                          _boogi.claim(Mission.attendance, now),
                          BoogiLine(
                            BoogiArt.proud.asset,
                            '출석 완료! 코인 ${Mission.attendance.coins}개를 드렸어요.',
                          ),
                        ),
                        onTalk: _talk,
                        onShop: _openShop,
                      ),
                      2 => HealthPage(
                        now: now,
                        book: _book,
                        log: _health,
                        onChange: _saveHealth,
                        onCheck: _checkSymptoms,
                      ),
                      _ => MedicineList(
                        medicines: _book.medicines,
                        onAdd: _editMedicine,
                        onEdit: _editMedicine,
                        onStop: _stopMedicine,
                        onSettings: _openSettings,
                      ),
                    },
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
          _tabButton(
            0,
            '홈',
            figmaIcon(_tab == 0 ? 'home_imgicon1' : 'cabinet_imgicon1', 26),
          ),
          _tabButton(1, '부기', boogiPicture(BoogiArt.facePleased.asset, 26)),
          _tabButton(
            2,
            '건강',
            Icon(
              Icons.favorite_rounded,
              size: 26,
              color: _tab == 2 ? YaksonColor.danger : YaksonColor.tertiary,
            ),
          ),
          _tabButton(
            3,
            '내 약통',
            figmaIcon(_tab == 3 ? 'cabinet_imgicon2' : 'home_imgicon2', 26),
          ),
        ],
      ),
    ),
  );

  Widget _tabButton(int index, String label, Widget icon) => Expanded(
    child: Semantics(
      selected: _tab == index,
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 72),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        ),
        onPressed: () => setState(() {
          _tab = index;
          _event = null;
        }),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.visible,
              softWrap: false,
              style: type(
                17,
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
