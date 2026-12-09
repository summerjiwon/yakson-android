import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import 'ai.dart';

import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'extras_ui.dart';
import 'family_care.dart';
import 'family_device.dart';
import 'family_ui.dart';
import 'forms.dart';
import 'health.dart';
import 'health_ui.dart';
import 'interactions.dart';
import 'preferences.dart';
import 'ranking.dart';
import 'reminders.dart';
import 'report.dart';
import 'senior.dart';
import 'speech.dart';
import 'stage.dart';
import 'tokens.dart';
import 'voice.dart';
import 'weather.dart';

typedef DialPhone = Future<bool> Function(String number);
typedef Speak = Future<void> Function(String text);

/// Picks a photo and returns its bytes, or null when cancelled.
typedef PickImage = Future<Uint8List?> Function(ImageSource source);

/// Hands a finished report to the phone's share sheet.
typedef ShareReport = Future<void> Function(String fileName, String json);

void main() => runApp(const YaksonApp());

class YaksonApp extends StatelessWidget {
  const YaksonApp({
    super.key,
    this.now = DateTime.now,
    this.dial,
    this.speak,
    this.reminders,
    this.listen,
    this.aiClient,
    this.pickImage,
    this.share,
    this.rankingClient,
    this.weatherClient,
    this.careClient,
    this.voiceNotes,
  });

  final DateTime Function() now;
  final DialPhone? dial;

  /// Reads 부기's words aloud. Defaults to the device text-to-speech engine.
  final Speak? speak;

  /// Schedules phone notifications. Defaults to the device's own alarms.
  final Reminders? reminders;

  /// Hears one spoken request. Defaults to the device speech recognizer.
  final Listen? listen;

  /// Sends requests to Gemini. Defaults to a plain HTTP client.
  final http.Client? aiClient;
  final PickImage? pickImage;
  final ShareReport? share;

  /// Talks to the ranking server. Defaults to a plain HTTP client.
  final http.Client? rankingClient;

  /// Reads the weather. Defaults to a plain HTTP client.
  final http.Client? weatherClient;

  /// Sends family alerts. Defaults to a plain HTTP client.
  final http.Client? careClient;

  /// Records and plays family voice messages. Defaults to the device.
  final VoiceNoteDevice? voiceNotes;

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
      fontFamily: uiFont,
      fontFamilyFallback: const [uiFontFallback],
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
    home: _Home(
      now: now,
      dial: dial,
      speak: speak,
      reminders: reminders,
      listen: listen,
      aiClient: aiClient,
      pickImage: pickImage,
      share: share,
      rankingClient: rankingClient,
      weatherClient: weatherClient,
      careClient: careClient,
      voiceNotes: voiceNotes,
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({
    required this.now,
    required this.dial,
    required this.speak,
    required this.reminders,
    required this.listen,
    required this.aiClient,
    required this.pickImage,
    required this.share,
    required this.rankingClient,
    required this.weatherClient,
    required this.careClient,
    required this.voiceNotes,
  });

  final DateTime Function() now;
  final DialPhone? dial;
  final Speak? speak;
  final Reminders? reminders;
  final Listen? listen;
  final http.Client? aiClient;
  final PickImage? pickImage;
  final ShareReport? share;
  final http.Client? rankingClient;
  final http.Client? weatherClient;
  final http.Client? careClient;
  final VoiceNoteDevice? voiceNotes;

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
  AppSettings _settings = const AppSettings();
  late final Reminders _reminders;
  String? _planned;
  bool _askedPermission = false;

  /// Dose keys 부기 should ring again for, and when.
  final _snoozed = <String, DateTime>{};
  Guardian? _guardian;
  String _name = '';
  DataSection? _damaged;
  bool _loaded = false;
  bool _loadFailed = false;
  bool _busy = false;
  bool _openingPhone = false;

  /// Set while the phone app, camera or share sheet is open, so coming back
  /// from them does not start listening.
  bool _awayForTask = false;
  bool _family = false;
  bool _dialogOpen = false;
  int _tab = 0;
  BoogiVoice? _voiceEngine;
  bool _speaking = false;
  int _speakTurn = 0;

  /// "부기야" listening while the home screen is open.
  Timer? _earTimer;
  bool _earListening = false;
  bool _resumed = true;
  final _homeScroll = ScrollController();
  double _stageHeight = 600;

  /// Today's weather, read every 30 minutes while the app is open.
  Weather? _weather;
  DateTime? _weatherTried;
  bool _weatherBusy = false;
  late final http.Client _weatherHttp = widget.weatherClient ?? http.Client();

  /// Medicine photos by medicine id, kept on the phone.
  final _photoStore = MedicinePhotos();
  Map<int, Uint8List> _photos = {};

  /// Family voice messages that play after 부기's call.
  VoiceNoteBook _notes = const VoiceNoteBook();
  late final VoiceNoteDevice _noteDevice =
      widget.voiceNotes ?? DeviceVoiceNotes();

  /// Alerts to the family's phones, when they turned them on.
  CareLink? _careLink;
  late final _careAlerts = CareAlerts(widget.careClient ?? http.Client());

  /// What the server was last told, and when, so it is told only changes
  /// and a heartbeat every 15 minutes.
  String? _careSent;
  DateTime? _careSentAt;
  bool _careBusy = false;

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
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _resumed = false;
        _earTimer?.cancel();
        unawaited(_device?.stop());
        // 부기 stops talking when the app is put away.
        _speakTurn++;
        _speaking = false;
        unawaited(_voiceEngine?.stop());
      },
      onResume: () {
        _resumed = true;
        _earNext();
        _refresh();
        if (_awayForTask) {
          _awayForTask = false;
        } else {
          _listenOnOpen();
        }
      },
    );
    _reminders =
        widget.reminders ??
        (kIsWeb ? const NoReminders() : DeviceReminders(onTap: _answerNow));
    unawaited(_load());
  }

  void _refresh() {
    if (!_loaded || !mounted) return;
    setState(() {});
    _callWhenDue();
    unawaited(_syncReminders());
    unawaited(_pushRank());
    unawaited(_readWeather());
    unawaited(_syncCare());
  }

  /// Tells the server today's dose times when they changed, and that the
  /// app is open every 15 minutes, so it can tell the family about a missed
  /// dose or a quiet day. Never shows an error: it tries again later.
  Future<void> _syncCare() async {
    var link = _careLink;
    if (link == null || _careBusy || !_loaded) return;
    final now = widget.now();
    final slots = careSlots(_book, now);
    final sent =
        '${link.callName}|${slots.map((slot) => '${slot.key}${slot.done ? 1 : 0}').join(',')}';
    final fresh =
        _careSentAt != null &&
        now.difference(_careSentAt!) < const Duration(minutes: 15);
    if (link.watched && sent == _careSent && (fresh || !_resumed)) return;
    if (!link.watched && fresh) return;
    _careBusy = true;
    try {
      if (!link.watched) {
        _careSentAt = now;
        link = await _careAlerts.watch(link);
        await CareLink.write(link);
        if (!mounted) return;
        setState(() => _careLink = link);
      }
      await _careAlerts.sync(link, slots, now);
      _careSent = sent;
      _careSentAt = now;
    } on Object {
      _careSentAt = now;
    } finally {
      _careBusy = false;
    }
  }

  /// Sends one alert to the family straight away, when alerts are on.
  Future<void> _alertFamily(CareAlert alert, {String detail = ''}) async {
    final link = _careLink;
    if (link == null) return;
    try {
      await _careAlerts.send(link, alert, detail: detail);
    } on Object {
      // The call to 119 or the guardian matters more; say nothing.
    }
  }

  /// Plays the next family voice message, if any.
  Future<void> _playNote(VoiceNote note) async {
    final turn = ++_speakTurn;
    _speaking = true;
    try {
      await _voiceEngine?.stop();
      await _noteDevice.play(note.path);
    } on Object {
      // A missing file just means no message this time.
    } finally {
      if (turn == _speakTurn) _speaking = false;
    }
  }

  /// Reads the weather when it is older than 30 minutes. A failure keeps
  /// the last reading for up to three hours and says nothing.
  Future<void> _readWeather({bool now = false}) async {
    if (!_settings.weather || _weatherBusy) {
      if (!_settings.weather && _weather != null) {
        setState(() => _weather = null);
      }
      return;
    }
    final at = widget.now();
    final tried = _weatherTried;
    if (!now &&
        tried != null &&
        at.difference(tried) < const Duration(minutes: 30) &&
        !at.isBefore(tried)) {
      return;
    }
    _weatherBusy = true;
    _weatherTried = at;
    try {
      final weather = await fetchWeather(
        _weatherHttp,
        districtByName(_settings.district),
        at,
      );
      if (mounted) setState(() => _weather = weather);
    } on Object {
      final old = _weather;
      if (mounted &&
          old != null &&
          at.difference(old.at) > const Duration(hours: 3)) {
        setState(() => _weather = null);
      }
    } finally {
      _weatherBusy = false;
    }
  }

  late final _rankingServer = RankingServer(client: widget.rankingClient);
  String? _rankSent;
  bool _rankBusy = false;

  /// Sends points to the online ranking when they changed.
  Future<void> _pushRank() async {
    final settings = _settings;
    if (!_loaded || !settings.ranking || _rankBusy) return;
    if (settings.participant.isEmpty || settings.rankSecret.isEmpty) return;
    final now = widget.now();
    final key = [
      settings.participant,
      settings.nickname,
      dayKey(weekStart(now)),
      _boogi.weekPoints(now),
      _boogi.points,
      _boogi.level,
    ].join('|');
    if (key == _rankSent) return;
    _rankBusy = true;
    try {
      await _rankingServer.submit(
        participant: settings.participant,
        secret: settings.rankSecret,
        nickname: settings.nickname,
        boogi: _boogi,
        now: now,
      );
      _rankSent = key;
    } on RankException {
      // Tried again on the next refresh.
    } finally {
      _rankBusy = false;
    }
  }

  Future<bool> _joinRanking() async {
    if (!await _ask(
          '온라인 순위에 참여할까요?',
          '참여 코드, 별명, 리워드 포인트, 부기 레벨만 순위 서버에 올라가요. '
              '이름, 전화번호, 약과 건강 기록은 올라가지 않아요. 언제든 그만둘 수 있어요.',
          '참여하기',
        ) ||
        !mounted) {
      return false;
    }
    var settings = _settings.withParticipant(Random.secure());
    settings = settings.copyWith(
      ranking: true,
      rankSecret: settings.rankSecret.isEmpty
          ? newRankSecret()
          : settings.rankSecret,
    );
    if (!await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    )) {
      return false;
    }
    _rankSent = null;
    await _pushRank();
    return true;
  }

  Future<void> _leaveRanking() async {
    final settings = _settings.copyWith(ranking: false);
    try {
      await _rankingServer.leave(
        participant: settings.participant,
        secret: settings.rankSecret,
      );
    } on RankException catch (error) {
      _notice('${error.message} 순위에서 빠지는 것은 다음에 다시 해 주세요.');
      return;
    }
    await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    );
    _rankSent = null;
  }

  Future<void> _openRanking() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) => RankingPage(
          me: _settings.ranking ? _settings.participant : null,
          load: (period) async {
            await _pushRank();
            return _rankingServer.leaderboard(period);
          },
          onJoin: () async {
            if (await _joinRanking() && context.mounted) refresh(() {});
          },
        ),
      ),
    ),
  );

  /// Keeps the phone's alarms in step with the medicine book.
  Future<void> _syncReminders() async {
    final now = widget.now();
    final plan = [
      ...planReminders(_book, now, call: _boogi.call),
      for (final MapEntry(:key, :value) in _snoozed.entries)
        if (value.isAfter(now))
          Reminder(
            id: 40000 + value.hour * 60 + value.minute,
            at: value,
            title: '부기가 다시 전화했어요',
            body: '${_nameOf(key)} 드실 시간이에요.',
            call: _boogi.call,
          ),
    ];
    final key = plan.join('|');
    if (key == _planned) return;
    _planned = key;
    try {
      if (!_askedPermission && plan.isNotEmpty) {
        _askedPermission = true;
        await _reminders.requestPermission();
      }
      await _reminders.sync(plan);
    } on Object {
      _planned = null;
    }
  }

  String _nameOf(String key) =>
      _book
          .near(widget.now())
          .where((dose) => dose.key == key)
          .firstOrNull
          ?.name ??
      '약';

  /// Opened from a 부기 notification: the ring already happened, so go
  /// straight to asking about the medicine.
  void _answerNow() {
    if (!_loaded || !mounted) return;
    final due = _recordable(widget.now());
    if (due.isEmpty) return;
    final group = due.where((dose) => dose.due == due.first.due).toList();
    _seen.addAll(group.map((dose) => dose.key));
    unawaited(_record(group, call: true));
  }

  @override
  void dispose() {
    _clock.cancel();
    _lifecycle.dispose();
    _homeScroll.dispose();
    unawaited(_voiceEngine?.stop());
    _earTimer?.cancel();
    unawaited(_device?.stop());
    super.dispose();
  }

  List<Dose> _recordable(DateTime now) =>
      _book.near(now).where((dose) => dose.canRecord(now)).toList();

  /// Doses whose time has come and that are still open, so 부기 rings at the
  /// dose time rather than when the recording window opens.
  List<Dose> _due(DateTime now) =>
      _recordable(now).where((dose) => !now.isBefore(dose.due)).toList();

  /// When a dose time arrives while the app is open, 부기 calls like a video call.
  void _callWhenDue() {
    // Checked first, so a dose that comes due while something is being
    // saved or asked still rings on the next tick instead of being skipped.
    if (_dialogOpen || _busy || _family) return;
    final now = widget.now();
    final due = _due(now);
    final fresh = due.where((dose) => !_seen.contains(dose.key)).toList();
    _seen.addAll(due.map((dose) => dose.key));
    final again = due
        .where((dose) => !(_snoozed[dose.key]?.isAfter(now) ?? true))
        .toList();
    final first = fresh.firstOrNull ?? again.firstOrNull;
    if (first == null) return;
    final group = due.where((dose) => dose.due == first.due).toList();
    for (final dose in group) {
      _snoozed.remove(dose.key);
    }
    unawaited(_boogi.call ? _ring(group) : _record(group, call: true));
  }

  /// Shows 부기's incoming call. Answering asks about the medicine; later
  /// rings again in ten minutes.
  Future<void> _ring(List<Dose> doses) async {
    if (_dialogOpen) return;
    final names = doses.map((dose) => dose.name).join(', ');
    _dialogOpen = true;
    var rings = 0;
    final bool? answered;
    try {
      answered = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => BoogiCallScreen(
            name: _displayName,
            medicines: names,
            time: clockText(doses.first.due),
            photos: _dosePhotos(doses),
            noteLabel: _notes.current?.label,
            onRing: () {
              // A long first ring is not cut off by the next one.
              if (rings > 0 && _speaking) return;
              unawaited(
                _speak(
                  rings++ == 0
                      ? '따르릉, 따르릉. $_displayName, 부기예요. $names 드실 시간이에요.'
                      : '따르릉, 따르릉. 부기 전화예요.',
                ),
              );
            },
          ),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted) return;
    if (answered == true) {
      await _record(doses, call: true);
      return;
    }
    final at = widget.now().add(const Duration(minutes: 10));
    setState(() {
      for (final dose in doses) {
        _snoozed[dose.key] = at;
      }
    });
    _say(BoogiLine(BoogiArt.hello.asset, '알겠어요. 10분 뒤에 다시 전화할게요.'));
    unawaited(_syncReminders());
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
        _settings = saved.settings;
        _loaded = true;
      });
      _seen.addAll(_due(widget.now()).map((dose) => dose.key));
      unawaited(_loadFamily());
      unawaited(_syncReminders());
      unawaited(_pushRank());
      unawaited(_readWeather());
      if (await _reminders.openedFromCall()) {
        _answerNow();
      } else {
        _listenOnOpen();
      }
      _earNext();
    } on DamagedSection catch (error) {
      if (mounted) setState(() => _damaged = error.section);
    } on Object {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  /// Photos, voice messages and family alerts live outside the main data,
  /// so a problem with them never stops the app from opening.
  Future<void> _loadFamily() async {
    final photos = await _photoStore.read().catchError(
      (_) => <int, Uint8List>{},
    );
    final notes = await VoiceNoteBook.read().catchError(
      (_) => const VoiceNoteBook(),
    );
    final care = await CareLink.read().catchError((_) => null);
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _notes = notes;
      _careLink = care;
    });
    unawaited(_syncCare());
  }

  Future<void> _speak(String text) async {
    if (!_boogi.voice) return;
    await _speakNow(text, _settings.voice);
  }

  /// Reads [text] in [voice] and returns when it has been read out, so
  /// "부기야" listening does not hear 부기 itself.
  Future<void> _speakNow(String text, VoiceSettings voice) async {
    // A newer line takes over from one still playing, and only the newest
    // one decides when 부기 has stopped talking.
    final turn = ++_speakTurn;
    _speaking = true;
    try {
      unawaited(_noteDevice.stopPlaying().catchError((_) {}));
      final speak = widget.speak;
      if (speak != null) return await speak(text);
      await (_voiceEngine ??= BoogiVoice()).say(text, voice);
    } on Object {
      // Speech is a convenience; the words are always on screen.
    } finally {
      if (turn == _speakTurn) _speaking = false;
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
    final saved = await _write(() async {
      await _prefs.reset(section);
      if (section == DataSection.medication) {
        for (final id in _photos.keys.toList()) {
          await _photoStore.write(id, null);
        }
      }
    }, () {});
    if (saved && mounted) await _load();
  }

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  /// The save running now. A new save waits for it instead of being
  /// dropped, so a quick second tap (or a dose answered while 부기 is being
  /// fed) is never lost.
  Future<void> _writing = Future.value();

  Future<bool> _write(Future<void> Function() save, VoidCallback apply) {
    final run = _writing.then((_) => _writeNow(save, apply));
    _writing = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<bool> _writeNow(
    Future<void> Function() save,
    VoidCallback apply,
  ) async {
    if (!mounted) return false;
    setState(() => _busy = true);
    try {
      await save();
      if (!mounted) return false;
      setState(apply);
      unawaited(_syncReminders());
      unawaited(_syncCare());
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

  /// Saves care given on 부기's stage. The stage itself shows how 부기
  /// feels, so only a level-up is announced here.
  Future<void> _care(BoogiState next) async {
    final before = _boogi.level;
    if (!await _saveBoogi(next) || !mounted) return;
    if (next.level > before) {
      _say(BoogiLine(BoogiArt.hero.asset, '두두등장! 부기가 레벨 ${next.level}이 됐어요!'));
    }
  }

  void _showToday() {
    if (!_homeScroll.hasClients) return;
    final to = min(_stageHeight - 8, _homeScroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _homeScroll.jumpTo(to);
    } else {
      unawaited(
        _homeScroll.animateTo(
          to,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  void _openTab(int index) => setState(() {
    _tab = index;
    _event = null;
  });

  Widget _home(
    DateTime now,
    List<Dose> today,
    List<Dose> upcoming,
    BoogiLine line,
    Guardian? guardian,
  ) {
    final next = upcoming.firstOrNull;
    final due = next == null
        ? const <Dose>[]
        : upcoming
              .where((dose) => dose.due == next.due && dose.canRecord(now))
              .toList();
    final nextLabel = next == null
        ? null
        : due.isNotEmpty
        ? '지금 드실 약 ${clockText(next.due)}'
        : calendarDay(next.due) == calendarDay(now)
        ? '다음 약 ${clockText(next.due)}'
        : '다음 약 내일 ${clockText(next.due)}';
    return LayoutBuilder(
      builder: (context, box) {
        _stageHeight = max(box.maxHeight, 520);
        return SeniorHome(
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
          onEmergency: () {
            unawaited(_alertFamily(CareAlert.help));
            unawaited(_call(_emergencyNumber));
          },
          onRecord: _record,
          boogi: _boogi,
          line: line,
          refills: [
            for (final medicine in _book.medicines)
              if (medicine.daysLeft(now) case final int days when days <= 3)
                (medicine.name, days),
          ],
          controller: _homeScroll,
          onScan: _scan,
          stage: BoogiStage(
            height: _stageHeight,
            now: now,
            boogi: _boogi,
            line: line,
            next: nextLabel,
            onRecord: due.isEmpty ? null : () => _record(due),
            onVoice: _voice,
            onToday: _showToday,
            onTab: _openTab,
            onFamily: () => setState(() => _family = true),
            onPet: () => unawaited(_care(_boogi.pet(now))),
            onFeed: () {
              if (!_boogi.canFeed(now)) return false;
              unawaited(_care(_boogi.feed(now)));
              return true;
            },
            speak: (text) => unawaited(_speak(text)),
            onScan: _book.medicines.isEmpty ? _scan : null,
            onScene: (scene) =>
                unawaited(_saveBoogi(_boogi.copyWith(scene: scene))),
            listening: _boogi.ear && _listener != null,
            weather: _weather,
            onWeather: () =>
                _say(BoogiLine(BoogiArt.teacher.asset, _weather?.report ?? '')),
          ),
        );
      },
    );
  }

  Future<void> _editMedicine([Medicine? medicine]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MedicineForm(
            medicine: medicine,
            now: widget.now,
            photo: medicine == null ? null : _photos[medicine.id],
            pickPhoto: _pickPhoto,
            onSave: (draft, photo) async {
              final before = checkInteractions(_book.medicines).length;
              final id = medicine?.id ?? _book.nextId;
              final saved = await _saveBook(
                _book.saveMedicine(draft, widget.now(), previous: medicine),
              );
              if (saved && photo != null) {
                try {
                  await _photoStore.write(id, photo.bytes);
                  if (mounted) {
                    setState(() {
                      if (photo.bytes case final Uint8List bytes) {
                        _photos = {..._photos, id: bytes};
                      } else {
                        _photos = {..._photos}..remove(id);
                      }
                    });
                  }
                } on Object {
                  if (mounted) _notice('약은 저장했지만 사진은 저장하지 못했어요.');
                }
              }
              if (saved) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => unawaited(_warnInteractions(before)),
                );
              }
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
    _awayForTask = true;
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

  /// Photos of the medicines in [doses], once each.
  List<(String, Uint8List)> _dosePhotos(List<Dose> doses) => [
    for (final id in {for (final dose in doses) dose.medicineId})
      if (_photos[id] case final Uint8List photo)
        (doses.firstWhere((dose) => dose.medicineId == id).name, photo),
  ];

  /// Asks whether the medicine was taken: yes, not yet, or can't remember.
  Future<void> _record(List<Dose> doses, {bool call = false}) async {
    if (_dialogOpen) return;
    final names = doses.map((dose) => dose.name).join(', ');
    final note = call ? _notes.current : null;
    if (call) {
      unawaited(
        _speak('$_displayName, $names 드실 시간이에요.').then((_) async {
          // Not over a newer line that is still being said.
          if (note != null && !_speaking) await _playNote(note);
        }),
      );
    }
    if (note != null) {
      final next = _notes.played();
      _notes = next;
      unawaited(next.write().catchError((_) {}));
    }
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
              if (_dosePhotos(doses).isEmpty)
                Center(child: boogiPicture(BoogiArt.hello.asset, 110)),
              const SizedBox(height: 8),
              Text(
                call
                    ? '$_displayName, ${clockText(doses.first.due)} 약 드실 시간이에요.'
                    : clockText(doses.first.due),
                style: type(18, c: YaksonColor.secondary),
              ),
              if (note != null) ...[
                const SizedBox(height: 8),
                CardSurface(
                  color: YaksonColor.boogiSubtle,
                  radius: 18,
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${note.label}의 목소리 메시지',
                          style: type(
                            18,
                            w: FontWeight.w700,
                            c: YaksonColor.boogiText,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 56),
                        ),
                        onPressed: () => unawaited(_playNote(note)),
                        child: const Text('다시 듣기'),
                      ),
                    ],
                  ),
                ),
              ],
              for (final dose in doses) ...[
                const SizedBox(height: 12),
                if (_photos[dose.medicineId] case final Uint8List photo) ...[
                  MedicinePhoto(photo, name: dose.name, height: 170),
                  const SizedBox(height: 8),
                ],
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
    await _apply(selected, choice);
  }

  /// Saves one answer about one dose and lets 부기 respond.
  Future<void> _apply(Dose selected, _Answer choice) async {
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
        unawaited(
          _alertFamily(CareAlert.unsure, detail: clockText(selected.due)),
        );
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

  /// Saves today's health record and pays the missions it completes.
  /// Returns the coins paid, or null when nothing was saved.
  Future<int?> _saveHealth(HealthDay day, {bool announce = true}) async {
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
    if (!saved) return null;
    if (announce && gained > 0 && mounted) {
      _say(BoogiLine(BoogiArt.good.asset, '건강 미션 성공! 코인 $gained개를 받았어요.'));
    }
    return gained;
  }

  /// Taps on the mission buttons, one after another, so a quick second
  /// tap counts from the first one's result.
  Future<void> _healthTurn = Future.value();

  /// Adds to today's record from the latest saved day, then says one line
  /// that also tells about any mission it completed.
  Future<void> _addHealth(
    HealthDay Function(HealthDay day) change,
    String Function(HealthDay day) said,
  ) {
    final run = _healthTurn.then((_) => _addHealthNow(change, said));
    _healthTurn = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _addHealthNow(
    HealthDay Function(HealthDay day) change,
    String Function(HealthDay day) said,
  ) async {
    if (!mounted) return;
    final day = change(_health.on(widget.now()));
    final gained = await _saveHealth(day, announce: false);
    if (gained == null || !mounted) return;
    _say(
      gained > 0
          ? BoogiLine(
              BoogiArt.good.asset,
              '${said(day)} 미션 성공! 코인 $gained개를 받았어요.',
            )
          : BoogiLine(BoogiArt.cheer.asset, said(day)),
    );
  }

  Future<void> _attend() => _grow(
    _boogi.claim(Mission.attendance, widget.now()),
    BoogiLine(
      BoogiArt.proud.asset,
      '출석 완료! 코인 ${Mission.attendance.coins}개를 드렸어요.',
    ),
  );

  /// What each daily mission needs today, with a button that does it.
  Map<Mission, MissionStep> _missionSteps(DateTime now) {
    final day = _health.on(now);
    final tally = _book.tally(now, now);
    return {
      Mission.allDoses: (
        progress: tally.total == 0
            ? '오늘 드실 약이 없어요'
            : '오늘 ${tally.taken}/${tally.total}번 먹었어요',
        action: tally.total == 0 ? null : '오늘 약 보기',
        onDo: () {
          setState(() => _tab = 0);
          WidgetsBinding.instance.addPostFrameCallback((_) => _showToday());
        },
      ),
      Mission.attendance: (progress: null, action: '출석하기', onDo: _attend),
      Mission.health: (
        progress: '물·걷기·혈압 중 하나만 적어도 돼요',
        action: '건강 기록하러 가기',
        onDo: () => setState(() => _tab = 2),
      ),
      Mission.walk: (
        progress: '오늘 ${day.walk}/30분',
        action: '10분 걸었어요',
        onDo: () => _addHealth(
          (day) => day.copyWith(walk: day.walk + 10),
          (day) => '잘하셨어요! 오늘 ${day.walk}분 걸었어요.',
        ),
      ),
      Mission.water: (
        progress: '오늘 ${day.water}/6컵',
        action: '물 한 컵 마셨어요',
        onDo: () => _addHealth(
          (day) => day.copyWith(water: day.water + 1),
          (day) => '물 한 잔 기록했어요. 오늘 ${day.water}컵이에요.',
        ),
      ),
    };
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
      case Talk.free:
        await _openChat();
      case Talk.forgot:
        _say(
          BoogiLine(
            BoogiArt.confused.asset,
            '약을 한 번 더 드시지 마세요. 남은 약을 세어 보거나 약사·보호자에게 확인해요.',
          ),
        );
    }
  }

  Listen? get _listener =>
      widget.listen ?? (kIsWeb ? null : (_device ??= DeviceListener()).call);
  DeviceListener? _device;

  /// The family's own key when there is one, else the shared 부기 AI.
  BoogiAi get _ai => _settings.hasAi
      ? BoogiAi(_settings.key, model: _settings.model, client: widget.aiClient)
      : BoogiAi.shared(
          device: _settings.participant,
          model: _settings.model,
          client: widget.aiClient,
        );

  /// "부기야" button: hears one request and acts on it.
  Future<void> _wakeHelp() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: const Text('목소리로 부기 부르기'),
      content: const Text(
        '아이폰\n'
        '1. "단축어" 앱 > + > "앱 열기" > 부기야, 부탁해! 선택\n'
        '2. 단축어 이름을 "부기야"로 저장\n'
        '3. "시리야, 부기야" 하고 말하면 앱이 열려요.\n\n'
        '안드로이드\n'
        '"헤이 구글, 부기야 부탁해 열어 줘" 하고 말하면 앱이 열려요.\n\n'
        '위의 "앱을 열면 부기가 바로 듣기"를 켜 두면, 앱이 열리자마자 '
        '"약 먹었어", "다음 약 뭐야"처럼 바로 말할 수 있어요.',
      ),
      actions: [_dialogCancel(context, label: '확인')],
    ),
  );

  /// "부기야" mode: listens right away when the app opens on the home screen.
  void _listenOnOpen() {
    if (!_loaded || !mounted || !_boogi.wake || _family || _dialogOpen) return;
    if (_listener == null || ModalRoute.of(context)?.isCurrent == false) return;
    unawaited(_voice());
  }

  bool get _earReady =>
      _loaded &&
      mounted &&
      _boogi.ear &&
      _resumed &&
      !_family &&
      _tab == 0 &&
      !_dialogOpen &&
      !_speaking &&
      !_awayForTask &&
      ModalRoute.of(context)?.isCurrent != false;

  /// Listens again after [wait] while "부기야" listening is on.
  void _earNext([Duration wait = const Duration(milliseconds: 700)]) {
    _earTimer?.cancel();
    if (!mounted || !_boogi.ear || _listener == null) return;
    _earTimer = Timer(wait, () => unawaited(_earOnce()));
  }

  Future<void> _earOnce() async {
    final listen = _listener;
    if (listen == null || !_boogi.ear || !mounted) return;
    if (!_earReady) return _earNext(const Duration(seconds: 2));
    setState(() => _earListening = true);
    String? heard;
    try {
      heard = await listen((_) {});
    } on Object {
      heard = null;
    }
    if (!mounted) return;
    setState(() => _earListening = false);
    final request = heard == null ? null : afterWakeWord(heard);
    if (request != null && _boogi.ear) {
      if (request.isEmpty) {
        _say(BoogiLine(BoogiArt.hello.asset, '네! 말씀하세요.'), aloud: false);
        await _speak('네! 말씀하세요.');
        if (mounted) await _voice();
      } else {
        await _command(request);
      }
    }
    _earNext(
      heard == null
          ? const Duration(seconds: 1)
          : const Duration(milliseconds: 400),
    );
  }

  Future<void> _voice() async {
    _earTimer?.cancel();
    if (_earListening && widget.listen == null) await _device?.stop();
    if (!mounted) return;
    final listen = _listener;
    if (listen == null) {
      _notice('이 기기에서는 음성 인식을 쓸 수 없어요.');
      return;
    }
    final heard = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => VoiceSheet(listen: listen),
    );
    if (heard == null || !mounted) return;
    await _command(heard);
  }

  Future<void> _command(String heard) async {
    final now = widget.now();
    final due = _recordable(now);
    final group = due
        .where((dose) => dose.due == due.firstOrNull?.due)
        .toList();
    switch (parseVoice(heard)) {
      case VoiceCommand.taken || VoiceCommand.unsure when group.isEmpty:
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            '지금 기록할 약이 없어요. 약 시간 한 시간 전부터 두 시간 뒤까지 기록할 수 있어요.',
          ),
        );
      case VoiceCommand.taken:
        if (group.length == 1) {
          await _apply(group.single, _Answer.taken);
        } else {
          await _record(group);
        }
      case VoiceCommand.unsure:
        if (group.length == 1) {
          await _apply(group.single, _Answer.unsure);
        } else {
          await _record(group);
        }
      case VoiceCommand.notYet:
        _say(
          BoogiLine(BoogiArt.hello.asset, '괜찮아요. 물과 함께 드시고 "약 먹었어"라고 말씀해 주세요.'),
        );
      case VoiceCommand.nextDose:
        final next = _book
            .near(now)
            .where((dose) => dose.status(now) == DoseStatus.scheduled)
            .firstOrNull;
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            next == null
                ? '예정된 약이 없어요.'
                : '다음 약은 ${clockText(next.due)} '
                      '${next.name}${copula(next.name)}.',
          ),
        );
      case VoiceCommand.emergency:
        unawaited(
          _alertFamily(
            CareAlert.pain,
            detail: heard.trim().characters.take(30).toString(),
          ),
        );
        unawaited(_speak('119에 전화할까요?'));
        if (await _ask(
              '119에 전화할까요?',
              '"$heard"라고 들었어요. 위급하면 바로 119에 전화하세요.',
              '119 전화',
            ) &&
            mounted) {
          await _call(_emergencyNumber);
        }
      case VoiceCommand.unwell:
        await _checkSymptoms();
      case VoiceCommand.callGuardian:
        _guardianAction();
      case VoiceCommand.water:
        await _addHealth(
          (day) => day.copyWith(water: day.water + 1),
          (day) => '물 한 잔 기록했어요. 오늘 ${day.water}컵이에요.',
        );
      case VoiceCommand.walk:
        setState(() => _tab = 2);
        _say(BoogiLine(BoogiArt.cheer.asset, '잘하셨어요! 건강 탭에서 걸은 시간을 눌러 주세요.'));
      case VoiceCommand.attend:
        await _attend();
      case VoiceCommand.feed:
        if (_boogi.canFeed(now)) {
          await _grow(
            _boogi.feed(now),
            BoogiLine(BoogiArt.faceEating.asset, '냠냠, 맛있어요! 고마워요.'),
          );
        } else {
          _say(BoogiLine(BoogiArt.faceCalm.asset, '오늘은 배불러요. 고마워요!'));
        }
      case VoiceCommand.scan:
        await _scan();
      case VoiceCommand.weather:
        if (!_settings.weather) {
          _say(
            BoogiLine(
              BoogiArt.confused.asset,
              '날씨 알림이 꺼져 있어요. 설정에서 "부기가 날씨 알려 주기"를 켜 주세요.',
            ),
          );
          return;
        }
        await _readWeather(now: _weather == null);
        if (!mounted) return;
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            _weather?.report ?? '지금은 날씨를 못 읽었어요. 인터넷이 되는지 봐 주세요.',
          ),
        );
      case VoiceCommand.visit:
        final visit = _book.upcomingVisits(now).firstOrNull;
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            visit == null
                ? '정해 둔 병원 가는 날이 없어요. 내 약통에서 등록할 수 있어요.'
                : '다음 병원은 ${visit.when(now)} '
                      '${visit.place}${copula(visit.place)}.'
                      '${visit.memo.isEmpty ? '' : ' ${visit.memo}.'}',
          ),
        );
      case VoiceCommand.chat:
        if (_settings.hasAi) {
          await _openChat(first: heard);
        } else {
          _say(
            BoogiLine(
              BoogiArt.confused.asset,
              '"$heard"라고 들었어요. "약 먹었어", "다음 약 뭐야", "딸한테 전화해 줘"처럼 말씀해 주세요.',
            ),
          );
        }
    }
  }

  /// What 부기 AI may know about today. No phone numbers are included.
  String _todayInfo() {
    final now = widget.now();
    final doses = _book.onDay(now);
    final status = {
      DoseStatus.taken: '먹음',
      DoseStatus.scheduled: '예정',
      DoseStatus.missed: '놓침',
      DoseStatus.unsure: '기억 안 남',
    };
    return [
      '호칭: $_displayName',
      '지금: ${now.month}월 ${now.day}일 ${clockText(now)}',
      if (doses.isEmpty) '오늘 약: 없음',
      for (final dose in doses)
        '오늘 약: ${clockText(dose.due)} ${dose.name} (${status[dose.status(now)]})',
      '부기 레벨: ${_boogi.level}, 코인: ${_boogi.coins}',
      if (_weather case final Weather weather) '오늘 날씨: ${weather.report}',
      if (_book.upcomingVisits(now).firstOrNull case final Visit visit)
        '다음 병원: ${visit.when(now)} ${visit.place}',
    ].join('\n');
  }

  /// Without a key of the family's own, 부기 AI goes through the shared
  /// server: the first time, says where photos and talk go and asks once.
  Future<bool> _needAi(String feature) async {
    if (_settings.hasAi) return true;
    if (_settings.aiAgreed && _settings.participant.isNotEmpty) return true;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('부기 AI를 쓸까요?'),
        content: Text(
          '$feature${topicMarker(feature)} 부기 AI가 도와드려요. '
          '사진과 대화는 부기 서버를 거쳐 구글 Gemini로 보내 읽고, '
          '부기 서버에는 내용이 남지 않아요. '
          '무료 서비스라 구글이 내용을 서비스 개선에 쓸 수 있어요. '
          '이름과 전화번호는 보내지 않아요.',
        ),
        actions: [
          _dialogCancel(context, label: '나중에'),
          YaksonButton(
            '쓸게요',
            minHeight: 56,
            size: 18,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return false;
    final settings = _settings
        .withParticipant(Random.secure())
        .copyWith(aiAgreed: true);
    return _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    );
  }

  /// When the shared server cannot be used, offers to put in a key of the
  /// family's own.
  Future<void> _offerKey(String feature) async {
    final enter = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('$feature${topicMarker(feature)} 지금 쓸 수 없어요'),
        content: const Text(
          '부기 AI 서버에 문제가 있어요. 잠시 뒤 다시 해 주세요. '
          '가족에게 Google AI Studio의 무료 Gemini 키가 있으면 넣어서 바로 쓸 수 있어요. '
          '키는 이 휴대폰에만 저장돼요.',
        ),
        actions: [
          _dialogCancel(context, label: '나중에'),
          YaksonButton(
            '키 넣기',
            minHeight: 56,
            size: 18,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (enter != true || !mounted) return;
    await _editAiKey();
  }

  Future<void> _openChat({String? first}) async {
    if (!await _needAi('부기 AI 대화') || !mounted) return;
    final ai = _ai;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ChatPage(
          name: _displayName,
          first: first,
          listen: _listener,
          speak: (text) => unawaited(_speak(text)),
          reply: (turns) => ai.chat(turns, today: _todayInfo()),
        ),
      ),
    );
  }

  /// A smaller photo of one medicine, enough to recognise the pill.
  Future<Uint8List?> _pickPhoto(ImageSource source) async {
    final pick = widget.pickImage;
    if (pick != null) return pick(source);
    _awayForTask = true;
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 900,
      maxHeight: 900,
      imageQuality: 70,
    );
    return file?.readAsBytes();
  }

  Future<Uint8List?> _pick(ImageSource source) async {
    final pick = widget.pickImage;
    if (pick != null) return pick(source);
    _awayForTask = true;
    final file = await ImagePicker().pickImage(
      source: source,
      maxWidth: 2000,
      maxHeight: 2000,
      imageQuality: 85,
    );
    return file?.readAsBytes();
  }

  /// Reads medicines from a prescription photo, then lets the family check
  /// every one before it is saved.
  Future<void> _scan() async {
    if (!await _needAi('약 봉지·처방전 사진 읽기') || !mounted) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('처방전이나 약 봉투의 글자가 잘 보이게 찍어 주세요.', style: type(19)),
              const SizedBox(height: 12),
              YaksonButton(
                '사진 찍기',
                minHeight: 60,
                size: 20,
                onPressed: () => Navigator.pop(context, ImageSource.camera),
              ),
              const SizedBox(height: 8),
              YaksonButton(
                '앨범에서 고르기',
                minHeight: 60,
                size: 20,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, ImageSource.gallery),
              ),
            ],
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    final Uint8List? image;
    try {
      image = await _pick(source);
    } on Object {
      if (mounted) _notice('사진을 열 수 없어요. 카메라·사진 권한을 확인해 주세요.');
      return;
    }
    if (image == null || !mounted) return;
    final mediaType = imageType(image);
    if (mediaType == null) {
      _notice('이 사진은 읽을 수 없어요. 카메라로 다시 찍어 주세요.');
      return;
    }
    final ai = _ai;
    final reading = ai.readPrescription(image, mediaType);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text('부기가 처방전을 읽고 있어요...', style: type(19))),
            ],
          ),
        ),
      ),
    );
    List<ReadMedicine>? read;
    String? error;
    var server = false;
    try {
      read = await reading;
    } on AiException catch (failure) {
      error = failure.message;
      server = failure.server;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    if (server) {
      await _offerKey('약 봉지·처방전 사진 읽기');
      return;
    }
    if (error != null || read == null) {
      _notice(error ?? '처방전을 읽지 못했어요.');
      return;
    }
    final chosen = await Navigator.of(context).push<List<ReadMedicine>>(
      MaterialPageRoute(builder: (_) => PrescriptionReview(read: read!)),
    );
    if (chosen == null || chosen.isEmpty || !mounted) return;
    final now = widget.now();
    final before = checkInteractions(_book.medicines).length;
    var book = _book;
    for (final item in chosen) {
      book = book.saveMedicine((
        name: item.name,
        note: item.note,
        times: [for (final minute in item.minutes) (id: null, minute: minute)],
        refill: item.days == null ? null : calendarDay(now, item.days!),
      ), now);
    }
    if (!await _saveBook(book) || !mounted) return;
    _say(
      BoogiLine(
        BoogiArt.good.asset,
        '약 ${chosen.length}개를 등록했어요. 시간이 되면 부기가 전화할게요.',
      ),
    );
    await _warnInteractions(before);
  }

  /// After a medicine is added, points out new risky combinations.
  Future<void> _warnInteractions(int before) async {
    final cautions = checkInteractions(_book.medicines);
    if (cautions.length <= before || !mounted) return;
    unawaited(_speak('함께 드시는 약 중에 약사에게 확인할 조합이 있어요.'));
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('약사에게 확인해 주세요'),
        content: CautionCard(cautions: cautions),
        actions: [_dialogCancel(context, label: '확인')],
      ),
    );
  }

  Future<void> _askAiAboutMedicines() async {
    if (!await _needAi('부기 AI 약 확인') || !mounted) return;
    final names = [
      for (final medicine in _book.medicines)
        if (medicine.active) medicine.name,
    ];
    if (names.isEmpty) {
      _notice('등록한 약이 없어요.');
      return;
    }
    final answer = _ai.reviewMedicines(names);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('부기 AI의 약 확인'),
        content: FutureBuilder<String>(
          future: answer,
          builder: (context, snapshot) => switch (snapshot) {
            AsyncSnapshot(hasData: true, :final data?) => Text(
              data,
              style: type(19),
            ),
            AsyncSnapshot(:final AiException error) => Text(
              error.message,
              style: type(19, c: YaksonColor.dangerText),
            ),
            AsyncSnapshot(hasError: true) => Text(
              '부기 AI가 잠시 대답하지 못했어요.',
              style: type(19, c: YaksonColor.dangerText),
            ),
            _ => const Center(child: CircularProgressIndicator()),
          },
        ),
        actions: [_dialogCancel(context, label: '닫기')],
      ),
    );
  }

  /// Shares the living-lab report: no name, phone number or AI key.
  Future<void> _sendReport() async {
    var settings = _settings;
    if (settings.participant.isEmpty) {
      settings = settings.withParticipant(Random.secure());
      if (!await _write(
            () => _prefs.writeSettings(settings),
            () => _settings = settings,
          ) ||
          !mounted) {
        return;
      }
    }
    final now = widget.now();
    final json = reportText(
      buildReport(
        participant: settings.participant,
        nickname: settings.nickname,
        now: now,
        book: _book,
        health: _health,
        boogi: _boogi,
      ),
    );
    final file = 'boogi-${settings.participant}-${dayKey(now)}.json';
    try {
      final share = widget.share;
      if (share != null) {
        await share(file, json);
      } else {
        _awayForTask = true;
        await SharePlus.instance.share(
          ShareParams(
            subject: '부기야, 부탁해! 리빙랩 리포트 ${settings.participant}',
            files: [
              XFile.fromData(
                Uint8List.fromList(utf8.encode(json)),
                mimeType: 'application/json',
                name: file,
              ),
            ],
            fileNameOverrides: [file],
          ),
        );
      }
    } on Object {
      await Clipboard.setData(ClipboardData(text: json));
      if (mounted) _notice('공유할 수 없어 리포트를 복사했어요. 메시지에 붙여 넣어 주세요.');
    }
  }

  static const _voiceSample = '안녕하세요! 저는 부기예요. 약 드실 시간이에요. 같이 챙겨요!';

  Future<bool> _saveSettings(AppSettings settings) =>
      _write(() => _prefs.writeSettings(settings), () => _settings = settings);

  Future<void> _pickDistrict() async {
    final current = districtByName(_settings.district).name;
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('어느 구에 사세요?'),
        children: [
          for (final district in busanDistricts)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, district.name),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    district.name == current
                        ? '${district.name} (지금)'
                        : district.name,
                    style: type(
                      20,
                      w: district.name == current
                          ? FontWeight.w800
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted || picked == current) return;
    await _saveSettings(_settings.copyWith(district: picked));
    setState(() => _weather = null);
    await _readWeather(now: true);
  }

  /// Picks how 부기 sounds and lets the family hear it first.
  Future<void> _openVoice() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => StatefulBuilder(
        builder: (context, refresh) {
          final voice = _settings.voice;
          Future<void> save(
            AppSettings next, {
            bool cloud = false,
            bool ai = false,
          }) async {
            if (!await _saveSettings(next) || !context.mounted) return;
            refresh(() {});
            if (ai) {
              await _previewAi();
            } else if (cloud) {
              await _previewCloud();
            } else {
              await _speakNow(_voiceSample, next.voice);
            }
          }

          Widget choice({
            required String title,
            String? subtitle,
            required bool selected,
            required VoidCallback onTap,
          }) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: selected ? YaksonColor.boogiSubtle : YaksonColor.neutral,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: selected
                              ? YaksonColor.boogiText
                              : YaksonColor.tertiary,
                          size: 28,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: type(19, w: FontWeight.w800)),
                              if (subtitle != null)
                                Text(
                                  subtitle,
                                  style: type(16, c: YaksonColor.secondary),
                                ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.volume_up_rounded,
                          color: YaksonColor.tertiary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );

          final engine = _voiceEngine ??= BoogiVoice();
          return Scaffold(
            appBar: AppBar(
              automaticallyImplyLeading: false,
              title: TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: () => Navigator.maybePop(context),
                child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
              ),
            ),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('부기 목소리', style: type(32, w: FontWeight.w800)),
                  ),
                  CardSurface(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      minTileHeight: 64,
                      title: Text(
                        '녹음한 부기 목소리',
                        style: type(22, w: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '인사·칭찬·약 안내처럼 자주 하는 말은 미리 녹음한 귀여운 부기 '
                        '목소리로 들려 드려요. 키도 인터넷도 필요 없어요. 이름·약 이름이 '
                        '들어간 말은 아래에서 고른 목소리로 말해요.',
                        style: type(17, c: YaksonColor.secondary),
                      ),
                      value: _settings.voicePack,
                      onChanged: (on) =>
                          save(_settings.copyWith(voicePack: on)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  CardSurface(
                    color: YaksonColor.boogiSubtle,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '부기 AI 목소리 (추천)',
                          style: type(22, w: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _settings.hasAi
                              ? '부기 AI 키로 사람처럼 자연스럽고 귀여운 부기 목소리를 만들어요. '
                                    '한 번 들은 말은 휴대폰에 저장해 다시 받지 않아요. '
                                    '무료 사용량을 다 쓰거나 인터넷이 안 되면 잠시 휴대폰 목소리로 말해요.'
                              : '부기 AI 키(무료 Gemini 키)를 넣으면 기계 소리 대신 사람처럼 '
                                    '자연스럽고 귀여운 부기 목소리로 말해요.',
                          style: type(17, c: YaksonColor.secondary),
                        ),
                        const SizedBox(height: 12),
                        if (!_settings.hasAi)
                          YaksonButton(
                            '부기 AI 키 넣기',
                            minHeight: 56,
                            size: 18,
                            onPressed: () async {
                              await _editAiKey();
                              if (context.mounted) refresh(() {});
                            },
                          )
                        else
                          for (final item in aiVoices)
                            choice(
                              title: item.label,
                              subtitle: item.hint,
                              selected:
                                  voice.usesAi &&
                                  aiVoiceByName(voice.aiVoice).name ==
                                      item.name,
                              onTap: () => save(
                                _settings.copyWith(
                                  voiceAi: true,
                                  aiVoice: item.name,
                                ),
                                ai: true,
                              ),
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
                          '휴대폰 목소리 (무료)',
                          style: type(22, w: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '누르면 바로 들어 볼 수 있어요.',
                          style: type(17, c: YaksonColor.secondary),
                        ),
                        const SizedBox(height: 12),
                        for (final style in VoiceStyle.values)
                          choice(
                            title: style.label,
                            subtitle: style.hint,
                            selected:
                                !voice.usesAi &&
                                !voice.usesCloud &&
                                voice.style == style,
                            onTap: () => save(
                              _settings.copyWith(
                                voiceStyle: style.name,
                                voiceCloud: false,
                                voiceAi: false,
                              ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          '휴대폰에 있는 목소리',
                          style: type(19, w: FontWeight.w800),
                        ),
                        const SizedBox(height: 8),
                        FutureBuilder<List<String>>(
                          future: widget.speak == null
                              ? engine.deviceVoices()
                              : Future.value(const <String>[]),
                          builder: (context, found) {
                            final voices = found.data ?? const <String>[];
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                choice(
                                  title: '가장 자연스러운 목소리 (자동)',
                                  selected: voice.deviceVoice.isEmpty,
                                  onTap: () => save(
                                    _settings.copyWith(
                                      deviceVoice: '',
                                      voiceCloud: false,
                                      voiceAi: false,
                                    ),
                                  ),
                                ),
                                for (final (index, item) in voices.indexed)
                                  choice(
                                    title: '목소리 ${index + 1}',
                                    subtitle: item.split('|').first,
                                    selected: voice.deviceVoice == item,
                                    onTap: () => save(
                                      _settings.copyWith(
                                        deviceVoice: item,
                                        voiceCloud: false,
                                        voiceAi: false,
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '더 자연스러운 목소리를 받으려면\n'
                          '· 아이폰: 설정 > 손쉬운 사용 > 읽기 및 말하기 > 음성 > 한국어에서 '
                          '"향상된" 또는 "프리미엄" 목소리를 내려받아요.\n'
                          '· 안드로이드: 설정 > 텍스트 음성 변환 > Google 음성 엔진 > '
                          '음성 데이터 설치 > 한국어에서 고음질 목소리를 받아요.',
                          style: type(16, c: YaksonColor.secondary),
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
                          '고급 목소리 (Google 클라우드)',
                          style: type(22, w: FontWeight.w800),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '사람처럼 자연스러운 목소리예요. 가족의 Google Cloud 키가 필요하고, '
                          '한 달에 100만 자(부기 말 약 2만 번)까지 무료예요. 결제 계정을 '
                          '등록해야 하며, 한 번 들은 말은 휴대폰에 저장해 다시 받지 않아요. '
                          '인터넷이 안 되면 휴대폰 목소리로 말해요.',
                          style: type(17, c: YaksonColor.secondary),
                        ),
                        const SizedBox(height: 12),
                        YaksonButton(
                          _settings.cloudKey.trim().isEmpty
                              ? 'Google Cloud 키 넣기'
                              : 'Google Cloud 키 바꾸기',
                          minHeight: 56,
                          size: 18,
                          background: YaksonColor.neutral,
                          foreground: YaksonColor.primary,
                          onPressed: () async {
                            await _editCloudKey();
                            if (context.mounted) refresh(() {});
                          },
                        ),
                        if (_settings.cloudKey.trim().isNotEmpty) ...[
                          const SizedBox(height: 12),
                          for (final item in cloudVoices)
                            choice(
                              title: item.label,
                              subtitle: item.name,
                              selected:
                                  !voice.usesAi &&
                                  voice.usesCloud &&
                                  cloudVoiceByName(voice.cloudVoice).name ==
                                      item.name,
                              onTap: () => save(
                                _settings.copyWith(
                                  voiceCloud: true,
                                  cloudVoice: item.name,
                                  voiceAi: false,
                                ),
                                cloud: true,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );

  Future<void> _previewAi() async {
    final speak = widget.speak;
    if (speak != null) return speak(_voiceSample);
    try {
      _speaking = true;
      await (_voiceEngine ??= BoogiVoice()).sayAi(
        _voiceSample,
        _settings.voice,
      );
    } on SpeechHttpError catch (error) {
      if (mounted) {
        _notice(
          error.status == 429
              ? '오늘 무료 AI 목소리 사용량을 다 썼어요. 그동안은 휴대폰 목소리로 말하고, '
                    '한 번 들은 말은 계속 AI 목소리로 나와요.'
              : 'AI 목소리를 받지 못했어요. 부기 AI 키를 확인해 주세요.',
        );
      }
    } on Object {
      if (mounted) _notice('AI 목소리를 받지 못했어요. 인터넷 연결을 확인해 주세요.');
    } finally {
      _speaking = false;
    }
  }

  Future<void> _previewCloud() async {
    final speak = widget.speak;
    if (speak != null) return speak(_voiceSample);
    try {
      _speaking = true;
      await (_voiceEngine ??= BoogiVoice()).sayCloud(
        _voiceSample,
        _settings.voice,
      );
    } on Object {
      if (mounted) {
        _notice(
          '고급 목소리를 받지 못했어요. 키, 결제 계정, Text-to-Speech API 사용 설정을 확인해 주세요.',
        );
      }
    } finally {
      _speaking = false;
    }
  }

  Future<void> _editCloudKey() async {
    var draft = '';
    final key = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Google Cloud 키'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'console.cloud.google.com에서 프로젝트를 만들고 결제 계정을 연결한 뒤, '
              '"Cloud Text-to-Speech API"를 사용 설정하고 "사용자 인증 정보 > API 키"를 '
              '만들어 붙여 넣어요. 키는 Text-to-Speech API만 쓰도록 제한해 두세요.',
            ),
            const SizedBox(height: 12),
            TextField(
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (value) => draft = value,
              decoration: const InputDecoration(
                labelText: 'Google Cloud API 키',
                helperText: '키는 이 기기에만 저장돼요. 비워서 저장하면 지워져요.',
              ),
            ),
          ],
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
    if (key == null || !mounted) return;
    await _saveSettings(
      _settings.copyWith(
        cloudKey: key,
        voiceCloud: key.isNotEmpty && _settings.voiceCloud,
      ),
    );
  }

  Future<void> _editAiKey() async {
    var draft = '';
    var model = _settings.aiModel;
    final key = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('부기 AI 키'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'aistudio.google.com에서 구글 계정으로 로그인한 뒤 '
              '"Get API key"를 누르면 무료 키를 받을 수 있어요.',
            ),
            const SizedBox(height: 12),
            TextField(
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (value) => draft = value,
              decoration: const InputDecoration(
                labelText: 'Gemini API 키',
                helperText: '키는 이 기기에만 저장돼요.',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: model,
              autocorrect: false,
              enableSuggestions: false,
              onChanged: (value) => model = value,
              decoration: const InputDecoration(
                labelText: '모델 (보통은 비워 두세요)',
                hintText: BoogiAi.defaultModel,
                helperText: '비워 두면 ${BoogiAi.defaultModel}을 써요.',
              ),
            ),
          ],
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
    if (key == null || !mounted) return;
    if (key.isEmpty && !_settings.hasAi) return;
    final settings = _settings.copyWith(
      aiKey: key.isEmpty ? null : key,
      aiModel: model.trim(),
    );
    await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    );
  }

  Future<void> _editNickname() async {
    var draft = _settings.nickname;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('순위표 별명'),
        content: TextFormField(
          initialValue: draft,
          maxLength: 10,
          onChanged: (value) => draft = value,
          decoration: const InputDecoration(
            labelText: '별명',
            hintText: '예: 해운대 부기',
            helperText: '실명이나 전화번호는 넣지 마세요. 비우면 참여 코드로 나와요.',
            helperMaxLines: 3,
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
    if (name == null || !mounted) return;
    final settings = _settings.copyWith(nickname: name);
    await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    );
  }

  Future<void> _clearAiKey() async {
    final settings = _settings.copyWith(aiKey: '');
    await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    );
  }

  /// The family turns alerts to their phones on or off.
  Future<void> _openCare() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => CarePage(
        link: _careLink,
        onConnect: (callName) async {
          var link = CareLink(topic: newCareTopic(), callName: callName);
          try {
            link = await _careAlerts.watch(link);
          } on Object {
            // Alerts sent from the phone still work; the server row is
            // made later.
          }
          try {
            await CareLink.write(link);
          } on Object {
            if (mounted) _notice('저장할 수 없어요. 다시 시도해 주세요.');
            return null;
          }
          if (!mounted) return null;
          setState(() {
            _careLink = link;
            _careSent = null;
            _careSentAt = null;
          });
          unawaited(_syncCare());
          return link;
        },
        onTest: (link) async {
          try {
            await _careAlerts.send(link, CareAlert.test);
            return true;
          } on Object {
            return false;
          }
        },
        onDisconnect: (link) async {
          try {
            await _careAlerts.unwatch(link);
          } on Object {
            // The server forgets rows the app stops talking to.
          }
          try {
            await CareLink.write(null);
          } on Object {
            if (mounted) _notice('저장할 수 없어요. 다시 시도해 주세요.');
            return false;
          }
          if (mounted) setState(() => _careLink = null);
          return true;
        },
        onShare: (text) async {
          _awayForTask = true;
          try {
            await SharePlus.instance.share(ShareParams(text: text));
          } on Object {
            await Clipboard.setData(ClipboardData(text: text));
            if (mounted) _notice('받는 방법을 복사했어요. 카톡에 붙여 넣어 보내 주세요.');
          }
        },
      ),
    ),
  );

  /// The family records messages for 부기's call.
  Future<void> _openNotes() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => VoiceNotesPage(
        book: _notes,
        device: _noteDevice,
        now: widget.now,
        onChange: (book) async {
          try {
            await book.write();
          } on Object {
            return false;
          }
          if (mounted) setState(() => _notes = book);
          return true;
        },
      ),
    ),
  );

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
            child: _settingsList(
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
              onCall: (on) async {
                await _saveBoogi(_boogi.copyWith(call: on));
                if (context.mounted) refresh(() {});
              },
              onWake: (on) async {
                await _saveBoogi(_boogi.copyWith(wake: on));
                if (context.mounted) refresh(() {});
              },
              onEar: (on) async {
                await _saveBoogi(_boogi.copyWith(ear: on));
                if (context.mounted) refresh(() {});
                _earNext();
              },
              onWeather: (on) async {
                await _saveSettings(_settings.copyWith(weather: on));
                if (context.mounted) refresh(() {});
                unawaited(_readWeather(now: true));
              },
              onDistrict: () async {
                await _pickDistrict();
                if (context.mounted) refresh(() {});
              },
              onAiKey: () async {
                await _editAiKey();
                if (context.mounted) refresh(() {});
              },
              onClearAi: () async {
                await _clearAiKey();
                if (context.mounted) refresh(() {});
              },
              onStopAi: () async {
                await _saveSettings(_settings.copyWith(aiAgreed: false));
                _notice('부기 AI를 껐어요. 다시 쓰면 그때 한 번 더 여쭤볼게요.');
                if (context.mounted) refresh(() {});
              },
              onNickname: () async {
                await _editNickname();
                if (context.mounted) refresh(() {});
              },
              onRanking: (on) async {
                if (on) {
                  await _joinRanking();
                } else {
                  await _leaveRanking();
                }
                if (context.mounted) refresh(() {});
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _settingsList({
    required VoidCallback onGuardian,
    required VoidCallback onName,
    required ValueChanged<bool> onVoice,
    required ValueChanged<bool> onCall,
    required ValueChanged<bool> onWake,
    required ValueChanged<bool> onEar,
    required ValueChanged<bool> onWeather,
    required VoidCallback onDistrict,
    required VoidCallback onAiKey,
    required VoidCallback onClearAi,
    required VoidCallback onStopAi,
    required VoidCallback onNickname,
    required ValueChanged<bool> onRanking,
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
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
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: YaksonButton(
                '부기 목소리 고르기',
                subtitle: _settings.voice.usesAi
                    ? 'AI 목소리 · ${aiVoiceByName(_settings.aiVoice).label}'
                    : _settings.voice.usesCloud
                    ? '고급 목소리 · ${cloudVoiceByName(_settings.cloudVoice).label}'
                    : _settings.voice.style.label,
                minHeight: 56,
                size: 18,
                background: YaksonColor.boogiSubtle,
                foreground: YaksonColor.boogiText,
                onPressed: _openVoice,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 64,
              title: Text('부기가 날씨 알려 주기', style: type(20, w: FontWeight.w800)),
              subtitle: Text(
                '사는 곳의 날씨를 30분마다 받아 비·눈·더위·추위를 알려 줘요. '
                '위치 권한은 쓰지 않고, 고른 구의 좌표만 날씨 서비스에 보내요. '
                '날씨 정보: Open-Meteo.com (CC BY 4.0)',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _settings.weather,
              onChanged: onWeather,
            ),
            if (_settings.weather)
              Padding(
                padding: const EdgeInsets.only(right: 12, bottom: 8),
                child: YaksonButton(
                  '사는 곳 고르기',
                  subtitle:
                      '부산 ${districtByName(_settings.district).name}'
                      '${_weather == null ? '' : ' · ${_weather!.short}'}',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: onDistrict,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 64,
              title: Text(
                '"부기야" 하고 부르면 대답하기',
                style: type(20, w: FontWeight.w800),
              ),
              subtitle: Text(
                '홈 화면이 켜져 있는 동안 계속 들어요. 손대지 않고 "부기야, 약 먹었어"처럼 '
                '말하면 돼요. 배터리를 더 쓰고, 일부 휴대폰은 들을 때마다 작은 소리가 나요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _boogi.ear,
              onChanged: onEar,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 64,
              title: Text(
                '앱을 열면 부기가 바로 듣기',
                style: type(20, w: FontWeight.w800),
              ),
              subtitle: Text(
                '시리나 구글 어시스턴트로 앱을 열면 바로 "부기야" 하고 말할 수 있어요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _boogi.wake,
              onChanged: onWake,
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: YaksonButton(
                '시리·구글로 부르는 방법',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: _wakeHelp,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 64,
              title: Text('부기 전화로 알림', style: type(20, w: FontWeight.w800)),
              subtitle: Text(
                '약 먹을 시간에 앱이 꺼져 있어도 부기가 전화처럼 울려요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _boogi.call,
              onChanged: onCall,
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: YaksonButton(
                '알림 권한 확인',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () async {
                  await _reminders.requestPermission();
                  if (_reminders case final DeviceReminders device) {
                    await device.requestExactAlarms();
                  }
                  _planned = null;
                  await _syncReminders();
                },
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('부기 AI', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              _settings.hasAi
                  ? '${_settings.usesBuiltInKey ? '앱에 들어 있는 키로 ' : ''}연결됨 (${_settings.model}) · 자유 대화, 처방전 사진 읽기, 약 확인, AI 목소리를 쓸 수 있어요.'
                  : '키가 없어도 부기 AI 서버로 자유 대화, 처방전 사진 읽기, 약 확인을 쓸 수 있어요(휴대폰마다 하루 60번까지). '
                        '가족의 Gemini 키를 넣으면 횟수 걱정 없이 쓰고 AI 목소리도 들을 수 있어요.',
              style: type(18, c: YaksonColor.secondary),
            ),
            const SizedBox(height: 6),
            Text(
              '대화 내용, 호칭, 약 이름과 처방전 사진이 Google로 보내져요. '
              '키가 없으면 부기 서버를 거쳐 가고, 부기 서버에는 내용이 남지 않아요. '
              '무료 등급으로 보낸 내용은 Google이 서비스 개선에 쓰고 사람이 볼 수도 있어요. '
              '보호자 전화번호는 보내지 않아요.',
              style: type(16, c: YaksonColor.tertiary),
            ),
            const SizedBox(height: 12),
            YaksonButton(
              _settings.hasAi ? 'AI 키·모델 바꾸기' : 'AI 키 넣기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.brandSubtle,
              foreground: YaksonColor.brandStrong,
              onPressed: onAiKey,
            ),
            if (_settings.aiKey.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              YaksonButton(
                'AI 키 지우기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.surface,
                foreground: YaksonColor.dangerText,
                onPressed: onClearAi,
              ),
            ],
            if (_settings.aiAgreed && !_settings.hasAi) ...[
              const SizedBox(height: 8),
              YaksonButton(
                '부기 AI 그만 쓰기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.surface,
                foreground: YaksonColor.dangerText,
                onPressed: onStopAi,
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('리빙랩 순위', style: type(22, w: FontWeight.w800)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 64,
              title: Text('온라인 순위 참여', style: type(20, w: FontWeight.w800)),
              subtitle: Text(
                '참여 코드·별명·포인트·레벨만 올라가요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _settings.ranking,
              onChanged: onRanking,
            ),
            Text(
              _settings.nickname.trim().isEmpty
                  ? '순위표에는 참여 코드로 나와요. 별명을 정하면 별명으로 나와요.'
                  : '순위표에 "${_settings.nickname.trim()}"(으)로 나와요.',
              style: type(18, c: YaksonColor.secondary),
            ),
            if (_settings.participant.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '리빙랩 참여 코드 ${_settings.participant}',
                style: type(18, w: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 12),
            YaksonButton(
              _settings.nickname.trim().isEmpty ? '별명 정하기' : '별명 바꾸기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.boogiSubtle,
              foreground: YaksonColor.boogiText,
              onPressed: onNickname,
            ),
          ],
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
    // A visit later today matters more than an earlier missed dose.
    if (_book.upcomingVisits(now).firstOrNull case final Visit visit
        when calendarDay(visit.at) == calendarDay(now) &&
            now.isBefore(visit.at)) {
      return _visitLine(now)!;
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
    if (_visitLine(now) case final BoogiLine line) return line;
    if (today.isNotEmpty && statuses.every((s) => s == DoseStatus.taken)) {
      return BoogiLine(BoogiArt.love.asset, '오늘 약을 모두 드셨어요! 정말 잘하셨어요.');
    }
    if (now.hour >= 22 || now.hour < 6) {
      final next = upcoming.firstOrNull;
      return BoogiLine(
        BoogiArt.facePleased.asset,
        next == null
            ? '늦게까지 계시네요. 부기가 옆에 있을게요. 심심하면 저를 눌러 주세요.'
            : '늦게까지 계시네요. 부기가 옆에 있을게요. '
                  '다음 약은 ${calendarDay(next.due) == calendarDay(now) ? '' : '내일 '}'
                  '${clockText(next.due)} ${next.name}${copula(next.name)}.',
      );
    }
    if (_weather?.advice case final String advice when now.hour < 21) {
      return BoogiLine(BoogiArt.teacher.asset, advice);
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

  /// Tells of a hospital visit today, or tomorrow from the afternoon on.
  BoogiLine? _visitLine(DateTime now) {
    final visit = _book.upcomingVisits(now).firstOrNull;
    if (visit == null) return null;
    final days =
        calendarDay(visit.at).difference(calendarDay(now)).inHours ~/ 24;
    final memo = visit.memo.isEmpty ? '' : ' ${visit.memo}.';
    if (days == 0) {
      return BoogiLine(
        BoogiArt.teacher.asset,
        now.isAfter(visit.at)
            ? '병원 잘 다녀오셨어요? 약이 바뀌었으면 내 약통에서 고쳐 주세요.'
            : '오늘 ${clockText(visit.at)} ${visit.place} 가는 날이에요.$memo '
                  '약 봉투와 신분증 챙기세요.',
      );
    }
    if (days == 1 && now.hour >= 12) {
      return BoogiLine(
        BoogiArt.teacher.asset,
        '내일 ${clockText(visit.at)} ${visit.place} 가는 날이에요.$memo',
      );
    }
    return null;
  }

  Future<void> _editVisit([Visit? visit]) => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => VisitForm(
        visit: visit,
        now: widget.now,
        onSave: (draft) async {
          final saved = await _saveBook(
            _book.saveVisit(draft, widget.now(), previous: visit),
          );
          if (saved && mounted) {
            _say(
              BoogiLine(
                BoogiArt.good.asset,
                '${Visit(0, draft.at, draft.place).when(widget.now())} '
                '${draft.place}, 부기가 기억할게요. 전날 저녁에 알려 드릴게요.',
              ),
            );
          }
          return saved;
        },
        onDelete: visit == null
            ? null
            : () => _saveBook(_book.removeVisit(visit)),
      ),
    ),
  );

  BoogiLine _roomLine(DateTime now) {
    if (_recentEvent(now) case final BoogiLine line) return line;
    final today = _boogi.on(now);
    if (today.meals == 0) {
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

    final stage = !_family && _tab == 0;
    return Scaffold(
      body: SafeArea(
        top: !stage,
        child: Column(
          children: [
            if (!stage)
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
                    if (!_family)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 56),
                          backgroundColor: YaksonColor.boogiSubtle,
                        ),
                        onPressed: _voice,
                        icon: const Icon(
                          Icons.mic_rounded,
                          color: YaksonColor.boogiText,
                        ),
                        label: Text(
                          '부기야',
                          style: type(
                            17,
                            w: FontWeight.w800,
                            c: YaksonColor.boogiText,
                          ),
                        ),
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
                      cautions: checkInteractions(_book.medicines),
                      onReport: _sendReport,
                      careOn: _careLink != null,
                      notes: _notes.notes.length,
                      onCare: _openCare,
                      onNotes: _openNotes,
                    )
                  : switch (_tab) {
                      0 => _home(now, today, upcoming, homeLine, guardian),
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
                        onAttend: _attend,
                        steps: _missionSteps(now),
                        onTalk: _talk,
                        onShop: _openShop,
                        onRanking: _openRanking,
                        onView: (three) =>
                            _saveBoogi(_boogi.copyWith(view3d: three)),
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
                        photos: _photos,
                        onAdd: _editMedicine,
                        onEdit: _editMedicine,
                        onStop: _stopMedicine,
                        onSettings: _openSettings,
                        extra: [
                          YaksonButton(
                            '처방전 사진으로 등록',
                            subtitle: '약 봉지나 처방전을 찍으면 부기 AI가 읽어요',
                            minHeight: 64,
                            size: 19,
                            background: YaksonColor.boogiSubtle,
                            foreground: YaksonColor.boogiText,
                            onPressed: _scan,
                          ),
                          VisitCard(
                            now: now,
                            visits: _book.upcomingVisits(now),
                            hint: visitHint(_book, now),
                            onAdd: _editVisit,
                            onEdit: _editVisit,
                          ),
                          if (_book.medicines.any((item) => item.active))
                            CautionCard(
                              cautions: checkInteractions(_book.medicines),
                              onAskAi: _askAiAboutMedicines,
                            ),
                        ],
                      ),
                    },
            ),
          ],
        ),
      ),
      bottomNavigationBar: _family || stage ? null : _navigation(),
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
              Icons.monitor_heart_rounded,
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
        onPressed: () => _openTab(index),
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
