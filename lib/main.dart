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
import 'ear_keeper.dart';
import 'envelope_photo.dart';
import 'phone_setup.dart';
import 'extras_ui.dart';
import 'family_care.dart';
import 'family_device.dart';
import 'family_ui.dart';
import 'forms.dart';
import 'health.dart';
import 'health_ui.dart';
import 'interactions.dart';
import 'lab.dart';
import 'lab_ui.dart';
import 'medicine_group.dart';
import 'member.dart';
import 'outing.dart';
import 'outing_device.dart';
import 'preferences.dart';
import 'ranking.dart';
import 'reminders.dart';
import 'report.dart';
import 'senior.dart';
import 'speech.dart';
import 'stage.dart';
import 'text_size_ui.dart';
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
    this.shrinkPhoto,
    this.share,
    this.rankingClient,
    this.weatherClient,
    this.careClient,
    this.voiceNotes,
    this.locate,
    this.earKeeper,
    this.phoneSetup,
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

  /// Makes a 약봉투 photo fit the operator's server. Defaults to
  /// [shrinkEnvelope].
  final ShrinkPhoto? shrinkPhoto;
  final ShareReport? share;

  /// Talks to the ranking server. Defaults to a plain HTTP client.
  final http.Client? rankingClient;

  /// Reads the weather. Defaults to a plain HTTP client.
  final http.Client? weatherClient;

  /// Sends family alerts. Defaults to a plain HTTP client.
  final http.Client? careClient;

  /// Records and plays family voice messages. Defaults to the device.
  final VoiceNoteDevice? voiceNotes;

  /// Reads where the phone is, for the outing quest.
  final Locate? locate;

  /// Keeps "부기야" listening in the background. Defaults to the phone's.
  final EarKeeper? earKeeper;
  final PhoneSetup? phoneSetup;

  @override
  Widget build(BuildContext context) => _TextSizeHost(
    child: MaterialApp(
      title: '부기야, 부탁해!',
      // The app's words are already large, so the phone's text size is
      // followed only up to the largest of the three sizes the person can
      // pick in settings; past that, words spill over one another.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: appTextScaler(
              media.textScaler,
              _TextSizeHost.chosenOf(context),
            ),
          ),
          child: child!,
        );
      },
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
        // Narrow margins, so large words in dialogs keep whole on small phones.
        dialogTheme: const DialogThemeData(
          insetPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 24),
        ),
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
        shrinkPhoto: shrinkPhoto,
        share: share,
        rankingClient: rankingClient,
        weatherClient: weatherClient,
        careClient: careClient,
        voiceNotes: voiceNotes,
        locate: locate,
        earKeeper: earKeeper,
        phoneSetup: phoneSetup,
      ),
    ),
  );
}

/// Holds the text size the person picked, above the whole app.
class _TextSizeHost extends StatefulWidget {
  const _TextSizeHost({required this.child});

  final Widget child;

  /// The picked size, rebuilding [context] when it changes.
  static TextSize? chosenOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_TextSizeScope>()
      ?.notifier
      ?.value;

  /// Applies [size] to the whole app.
  static void choose(BuildContext context, TextSize? size) {
    final notifier = context
        .getInheritedWidgetOfExactType<_TextSizeScope>()
        ?.notifier;
    if (notifier != null) notifier.value = size;
  }

  @override
  State<_TextSizeHost> createState() => _TextSizeHostState();
}

class _TextSizeHostState extends State<_TextSizeHost> {
  final _chosen = ValueNotifier<TextSize?>(null);

  @override
  void dispose() {
    _chosen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _TextSizeScope(notifier: _chosen, child: widget.child);
}

class _TextSizeScope extends InheritedNotifier<ValueNotifier<TextSize?>> {
  const _TextSizeScope({required super.notifier, required super.child});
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
    required this.shrinkPhoto,
    required this.share,
    required this.rankingClient,
    required this.weatherClient,
    required this.careClient,
    required this.voiceNotes,
    required this.locate,
    required this.earKeeper,
    required this.phoneSetup,
  });

  final DateTime Function() now;
  final DialPhone? dial;
  final Speak? speak;
  final Reminders? reminders;
  final Listen? listen;
  final http.Client? aiClient;
  final PickImage? pickImage;
  final ShrinkPhoto? shrinkPhoto;
  final ShareReport? share;
  final http.Client? rankingClient;
  final http.Client? weatherClient;
  final http.Client? careClient;
  final VoiceNoteDevice? voiceNotes;
  final Locate? locate;
  final EarKeeper? earKeeper;
  final PhoneSetup? phoneSetup;

  @override
  State<_Home> createState() => _HomeState();
}

enum _Answer { taken, photo, some, unsure, notYet }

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

  /// The day's attendance thanks, shown for a moment ahead of 부기's line.
  String? _greeting;
  Timer? _greetingTimer;
  bool _earListening = false;
  bool _resumed = true;

  /// Hears "부기야" on the phone itself, also in the background (Android).
  late final EarKeeper _earKeeper = widget.earKeeper ?? EarKeeper.platform();
  late final PhoneSetup _phoneSetup =
      widget.phoneSetup ?? PhoneSetup.platform();

  /// "부기 준비하기" is going on: the phone's windows and pages it opens
  /// bring the app back without starting anything else.
  bool _settingUp = false;
  Completer<void>? _back;
  bool _earKept = false;
  bool _earStarting = false;

  /// How the phone's own listening is doing: "fetching" the speech model,
  /// "listening", "failed" or "off"; and how starting it went.
  String? _earState;
  double? _earProgress;
  EarStart? _earStart;

  /// What the "부기야" setting says about the listening, as it changes.
  final _earNote = ValueNotifier<String?>(null);

  /// After "네, 부기예요!" in the background, what is said next is the
  /// request.
  DateTime? _askUntil;

  /// Whether 부기 already asked, since the app was last opened, to fetch
  /// its speech model over mobile data.
  bool _earOffered = false;

  /// Takes the next words heard, while the "부기야" sheet is open.
  ValueChanged<String>? _nextHeard;

  /// What was asked from the background that needs the screen, done when
  /// the app is opened.
  Future<void> Function()? _onReturn;

  /// Bumped on every setState, so pages pushed over the home (오늘 약, the
  /// coins) rebuild with it.
  final _changed = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changed.value++;
  }

  /// Today's weather, read every 30 minutes while the app is open.
  Weather? _weather;
  DateTime? _weatherTried;
  bool _weatherBusy = false;
  late final http.Client _weatherHttp = widget.weatherClient ?? http.Client();

  /// Medicine photos by medicine id, kept on the phone.
  final _photoStore = MedicinePhotos();
  Map<int, Uint8List> _photos = {};

  /// Today's proof photos by minute of the day, for the family screen.
  final _proofs = ProofPhotos();
  Map<int, Uint8List> _proofPhotos = {};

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
    _earKeeper
      ..onStopped = _earStoppedOutside
      ..onHeard = _earHeard
      ..onState = _earChanged;
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _resumed = false;
        // With the notification on, "부기야" is still heard in the
        // background; otherwise listening stops with the app.
        if (!(_earKept && _boogi.ear)) {
          _earTimer?.cancel();
          unawaited(_device?.stop());
        }
        // 부기 stops talking when the app is put away.
        _speakTurn++;
        _speaking = false;
        unawaited(_voiceEngine?.stop());
        unawaited(_earKeeper.quiet(false));
        _earOffered = false;
        _supplyAsked.clear();
      },
      onResume: () {
        _resumed = true;
        final back = _back;
        _back = null;
        if (back != null && !back.isCompleted) back.complete();
        _earNext();
        _refresh();
        unawaited(_openedLab());
        unawaited(_keepEar(again: true));
        final asked = _onReturn;
        _onReturn = null;
        if (_awayForTask) {
          _awayForTask = false;
        } else if (asked != null) {
          unawaited(asked());
        } else {
          _listenOnOpen();
        }
      },
    );
    _reminders =
        widget.reminders ??
        (kIsWeb ? const NoReminders() : DeviceReminders(onTap: _openedByCall));
    unawaited(_load());
  }

  void _refresh() {
    if (!_loaded || !mounted) return;
    setState(() {});
    unawaited(_syncReminders());
    unawaited(_syncCare());
    unawaited(_syncLab());
    unawaited(_syncMember());
    unawaited(_syncWatch());
    // The rest is for someone looking at the app. In the background (where
    // the app only stays awake to hear "부기야") the phone's own alarm
    // rings 부기's call, and attendance waits for the app to be opened.
    if (!_resumed) return;
    _callWhenDue();
    unawaited(_askFinished());
    unawaited(_pushRank());
    unawaited(_readWeather());
    unawaited(_attendToday());
    unawaited(_checkOuting());
  }

  /// Opening the app is the attendance: its coins come on their own, once a
  /// day, without looking for a button.
  Future<void> _attendToday() async {
    final now = widget.now();
    if (!_loaded || _busy || _boogi.claimedToday(Mission.attendance, now)) {
      return;
    }
    final next = _boogi.claim(Mission.attendance, now);
    final up = _boogi.levelUp(next);
    if (!await _saveBoogi(next) || !mounted) return;
    if (up != null) {
      _say(BoogiLine(BoogiArt.hero.asset, up), aloud: !_dialogOpen);
      return;
    }
    // Said for a moment in front of what matters now (a dose that is due,
    // rain, a visit), which stays in the bubble.
    final thanks = BoogiLine(
      BoogiArt.proud.asset,
      '오늘도 와 주셨네요! 출석 코인 ${Mission.attendance.coins}개를 드렸어요.',
    );
    _greetingTimer?.cancel();
    setState(() => _greeting = thanks.text);
    _greetingTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _greeting = null);
    });
    // On the home screen the stage reads it, in front of its line.
    if (!_dialogOpen && _recordable(now).isEmpty && (_family || _tab != 0)) {
      unawaited(_speak(thanks.text));
    }
  }

  /// Looks where the phone is, at most every 15 minutes unless [ask], and
  /// completes the outing quest when the person has gone out. [ask] also
  /// asks for the location permission and says what it found.
  Future<void> _checkOuting({bool ask = false}) async {
    final now = widget.now();
    if (!_loaded || !_outing.on || _outingBusy) return;
    if (_outing.doneOn(now)) {
      if (ask) _say(BoogiLine(BoogiArt.love.asset, '오늘은 벌써 나들이를 다녀오셨어요!'));
      return;
    }
    final last = _outingAt;
    if (!ask &&
        last != null &&
        now.difference(last) < const Duration(minutes: 15)) {
      return;
    }
    _outingBusy = true;
    _outingAt = now;
    try {
      final spot = await (widget.locate ?? deviceLocate)(ask: ask);
      if (!mounted) return;
      if (spot == null) {
        if (ask) _notice('위치를 확인할 수 없어요. 위치 권한과 GPS를 켜 주세요.');
        return;
      }
      final next = _outing.add(spot, widget.now());
      final went = next.doneOn(now) && !_outing.doneOn(now);
      final saved = await _write(
        () => _prefs.writeOuting(next),
        () => _outing = next,
      );
      if (!saved || !mounted) return;
      if (went) {
        final gained = await _saveHealth(
          _health.on(widget.now()).copyWith(outing: true),
          announce: false,
        );
        if (gained == null || !mounted) return;
        _say(
          BoogiLine(
            BoogiArt.hero.asset,
            '바깥 나들이 다녀오셨네요! 퀘스트 성공'
            '${gained > 0 ? ', 코인 $gained개를 받았어요.' : '이에요.'}',
          ),
        );
      } else if (ask) {
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            next.farthest == 0
                ? '지금 계신 곳을 기억했어요. 여기서 200미터 넘게 다녀오시면 퀘스트 성공이에요.'
                : '아직 가까이 계세요. 지금까지 ${next.farthest}미터 다녀오셨어요.',
          ),
        );
      }
    } finally {
      _outingBusy = false;
    }
  }

  /// Turns the outing quest on after saying what it looks at.
  Future<void> _turnOutingOn() async {
    final agreed = await _ask(
      '바깥 나들이 퀘스트를 켤까요?',
      '앱을 열 때와 부기가 전화할 때 휴대폰 위치를 잠깐 봐요. '
          '하루 처음 본 곳(보통 집)에서 10시간 안에 200미터 넘게 다녀오시면 '
          '퀘스트 성공이에요. 위치는 이 휴대폰에만 오늘 하루 두고 어디에도 보내지 않아요. '
          '연구에 참여하셨다면 나들이를 다녀왔는지만 보내요.',
      '켤게요',
    );
    if (!agreed || !mounted) return;
    final next = _outing.turned(true);
    if (!await _write(() => _prefs.writeOuting(next), () => _outing = next) ||
        !mounted) {
      return;
    }
    await _checkOuting(ask: true);
  }

  Future<void> _turnOutingOff() async {
    final next = _outing.turned(false);
    await _write(() => _prefs.writeOuting(next), () => _outing = next);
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
    unawaited(_earKeeper.quiet(true));
    try {
      await _voiceEngine?.stop();
      await _noteDevice.play(note.path);
    } on Object {
      // A missing file just means no message this time.
    } finally {
      if (turn == _speakTurn) {
        _speaking = false;
        unawaited(_earKeeper.quiet(false));
      }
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

  /// Sends points to the online ranking when they changed, under the name
  /// she gave when the app first started. Without a name nothing is sent:
  /// the ranking lists names, never codes.
  Future<void> _pushRank() async {
    final settings = _settings;
    if (!_loaded || !settings.ranking || _rankBusy) return;
    if (settings.participant.isEmpty || settings.rankSecret.isEmpty) return;
    final name = _name.trim();
    if (name.isEmpty) return;
    final now = widget.now();
    final key = [
      settings.participant,
      name,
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
        nickname: name,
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
    if (_name.trim().isEmpty) {
      await _editName();
      if (!mounted) return false;
      if (_name.trim().isEmpty) {
        _notice('순위표에 나올 성함을 먼저 적어 주세요.');
        return false;
      }
    }
    if (!await _ask(
          '온라인 순위에 참여할까요?',
          '순위표에 성함(${_name.trim()}), 리워드 포인트, 부기 레벨이 올라가 '
              '함께하는 분들이 서로 볼 수 있어요. 전화번호, 약과 건강 기록은 '
              '올라가지 않아요. 언제든 그만둘 수 있어요.',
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

  LabProfile _lab = const LabProfile();

  /// The outing quest's check of where the day started.
  OutingCheck _outing = const OutingCheck();
  DateTime? _outingAt;
  bool _outingBusy = false;
  late final _labServer = LabServer(client: widget.rankingClient);
  late final _memberServer = MemberServer(client: widget.rankingClient);
  String? _memberSent;
  DateTime? _memberSentAt;
  DateTime? _memberTried;
  bool _memberBusy = false;

  /// What happened with 부기's calls and reminders, and which proof photos
  /// reached the operator, for the admin site's care view.
  final _careStore = CareStore();
  AlarmLog _alarms = const AlarmLog();
  SetupState? _setupSeen;
  DateTime? _setupAt;
  String? _watchSent;
  DateTime? _watchSentAt;
  DateTime? _watchTried;
  DateTime? _photosTried;
  bool _watchBusy = false;
  bool _photosPending = true;

  /// Notes what happened with 부기's call or reminder for the doses due at
  /// [due]: kept on the phone, and sent with her care records if she agreed.
  void _logAlarm(String kind, DateTime due, {bool phone = false}) {
    final log = _alarms.add(
      AlarmEvent(kind, due, widget.now(), phone: phone, call: _boogi.call),
    );
    _alarms = log;
    unawaited(_careStore.writeAlarms(log).catchError((Object _) {}));
  }

  /// Sends her doses, alarms and new proof photos to the operator, when she
  /// agreed to share her care: when they change (at most once a minute) and
  /// at least every three hours. Her member row has to reach the server
  /// first.
  Future<void> _syncWatch({bool force = false}) async {
    final settings = _settings;
    if (!_loaded ||
        !settings.shareMember ||
        !settings.shareCare ||
        _watchBusy ||
        _memberSentAt == null) {
      return;
    }
    final now = widget.now();
    _watchBusy = true;
    try {
      final seen = _setupAt;
      if (seen == null || now.difference(seen) > const Duration(minutes: 10)) {
        _setupSeen = await _phoneSetup.state();
        _setupAt = now;
      }
      final payload = carePayload(
        participant: settings.participant,
        secret: settings.rankSecret,
        book: _book,
        alarms: _alarms,
        setup: _setupSeen,
        call: _boogi.call,
        now: now,
        version: appVersion,
      );
      final key = jsonEncode(payload);
      final sentAt = _watchSentAt;
      final stale =
          sentAt == null || now.difference(sentAt) > const Duration(hours: 3);
      final tried = _watchTried;
      final waiting =
          tried != null && now.difference(tried) < const Duration(minutes: 1);
      if ((key != _watchSent || stale) && (force || !waiting)) {
        _watchTried = now;
        await _memberServer.syncCare(payload);
        _watchSent = key;
        _watchSentAt = now;
      }
      final photosTried = _photosTried;
      if (_photosPending &&
          (force ||
              photosTried == null ||
              now.difference(photosTried) > const Duration(minutes: 1))) {
        _photosTried = now;
        if (await _sendPhotos(settings, now) &&
            await _sendEnvelopes(settings)) {
          _photosPending = false;
        }
      }
    } on Object {
      // Sent again on a later refresh.
    } finally {
      _watchBusy = false;
    }
  }

  /// Sends the proof photos the operator does not have yet, one by one.
  /// False when some have to wait for the next try.
  Future<bool> _sendPhotos(AppSettings settings, DateTime now) async {
    final photos = await _proofs.all();
    final sent = await _careStore.sent();
    final times = photos.keys.toList()..sort();
    for (final due in times) {
      final key = localStamp(due);
      if (sent.contains(key)) continue;
      final photo = photos[due]!;
      // Too big for the operator's server: kept on the phone only.
      if (photo.length <= 300000) {
        try {
          await _memberServer.putPhoto(
            participant: settings.participant,
            secret: settings.rankSecret,
            due: due,
            takenAt: _book
                .onDay(due)
                .where((dose) => dose.due == due && dose.takenAt != null)
                .firstOrNull
                ?.takenAt,
            photo: photo,
          );
        } on MemberException catch (error) {
          // Refused photos are not sent again; the rest wait for the next try.
          if (!error.invalid) return false;
        }
      }
      sent.add(key);
      await _careStore.writeSent(sent, now);
    }
    return true;
  }

  /// Sends the 약봉투 photos waiting on the phone, oldest first. False when
  /// some have to wait for the next try.
  Future<bool> _sendEnvelopes(AppSettings settings) async {
    for (final envelope in await _careStore.envelopes()) {
      try {
        await _memberServer.putEnvelope(
          participant: settings.participant,
          secret: settings.rankSecret,
          envelope: envelope,
        );
      } on MemberException catch (error) {
        // A refused photo is dropped; the rest wait for the next try.
        if (!error.invalid) return false;
      }
      await _careStore.removeEnvelope(envelope.at);
    }
    return true;
  }

  /// Keeps the 약봉투 photo she registered [names] from, for the operator,
  /// when she agreed to share her care; it is sent with her care records.
  Future<void> _keepEnvelope(
    Uint8List photo,
    List<String> names,
    DateTime at,
  ) async {
    if (!_settings.shareMember || !_settings.shareCare) return;
    try {
      final jpeg = await (widget.shrinkPhoto ?? shrinkEnvelope)(photo);
      if (jpeg == null) return;
      await _careStore.addEnvelope(Envelope(at, names, jpeg));
    } on Object {
      // Only the operator misses this photo.
      return;
    }
    _photosPending = true;
    if (mounted) unawaited(_syncWatch(force: true));
  }

  /// Forgets what was sent, so agreeing again sends everything anew. When
  /// she [stop]s sharing, the 약봉투 photos still waiting go too.
  Future<void> _forgetWatch({bool stop = false}) async {
    _watchSent = null;
    _watchSentAt = null;
    _watchTried = null;
    _photosTried = null;
    _photosPending = true;
    try {
      await _careStore.clearSent();
      if (stop) await _careStore.clearEnvelopes();
    } on Object {
      // Only means a photo may be sent twice.
    }
  }

  /// Sends her name, the one matched family member and her coins to the
  /// operator's admin site, when she agreed: when they change (at most
  /// once a minute) and at least every six hours. Quiet unless [report].
  Future<bool> _syncMember({bool report = false}) async {
    final settings = _settings;
    if (!_loaded || !settings.shareMember || _memberBusy) return false;
    if (_name.trim().isEmpty ||
        settings.participant.isEmpty ||
        settings.rankSecret.isEmpty) {
      return false;
    }
    final now = widget.now();
    final payload = memberPayload(
      participant: settings.participant,
      secret: settings.rankSecret,
      name: _name,
      family: _guardian,
      boogi: _boogi,
      book: _book,
      now: now,
      version: appVersion,
      os: _os,
    );
    final key = jsonEncode(payload);
    final sentAt = _memberSentAt;
    final stale =
        sentAt == null || now.difference(sentAt) > const Duration(hours: 6);
    if (!report) {
      if (key == _memberSent && !stale) return true;
      final tried = _memberTried;
      if (tried != null && now.difference(tried) < const Duration(minutes: 1)) {
        return false;
      }
    }
    _memberBusy = true;
    _memberTried = now;
    try {
      await _memberServer.sync(payload);
      _memberSent = key;
      _memberSentAt = now;
      if (report) _notice('운영 기관에 보냈어요.');
      return true;
    } on MemberException catch (error) {
      if (report) _notice('${error.message} 인터넷이 되면 자동으로 다시 보내요.');
      return false;
    } finally {
      _memberBusy = false;
    }
  }

  /// The first time: her name, so 부기 can call her by it, and whether the
  /// operator may see it with her coins and the one matched family member.
  /// [again] opens it from the settings.
  Future<void> _askName({bool again = false}) async {
    if (!mounted || _dialogOpen || (_settings.nameAsked && !again)) return;
    var draft = _name;
    String? error;
    _dialogOpen = true;
    final bool? agreed;
    try {
      agreed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, setLocal) => AlertDialog(
            scrollable: true,
            title: Text(again ? '운영 기관에 보내기' : '성함을 알려 주세요'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  initialValue: draft,
                  maxLength: 20,
                  style: type(22),
                  onChanged: (value) {
                    draft = value;
                    if (error != null) setLocal(() => error = null);
                  },
                  decoration: InputDecoration(
                    labelText: '성함',
                    hintText: '김순자',
                    errorText: error,
                  ),
                ),
                Text(
                  again ? '부기가 이 이름으로 불러 드려요.' : '처음 오셨네요! 부기가 이 이름으로 불러 드려요.',
                  style: type(18, c: YaksonColor.secondary),
                ),
                const SizedBox(height: 12),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: YaksonColor.brandSubtle,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '운영 기관(부기 관리자)이 누가 함께하시는지 보고 약을 잘 챙겨 '
                      '드릴 수 있게, 이름·코인·연결한 가족 한 명(호칭·이름·전화번호)과 '
                      '$careConsent 부기 순위표에도 이 이름과 포인트가 나와 함께하는 '
                      '분들이 서로 볼 수 있어요. 건강 기록, 목소리, 위치는 보내지 '
                      '않아요. 설정에서 언제든 그만 보낼 수 있어요.',
                      style: type(17, c: YaksonColor.body, height: 1.4),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              YaksonButton(
                '동의하고 시작',
                minHeight: 60,
                size: 19,
                onPressed: () {
                  if (draft.trim().isEmpty) {
                    setLocal(() => error = '성함을 적어 주세요.');
                    return;
                  }
                  Navigator.pop(context, true);
                },
              ),
              const SizedBox(height: 8),
              YaksonButton(
                '보내지 않고 시작',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, false),
              ),
            ],
          ),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted) return;
    final name = draft.trim();
    if (name.isNotEmpty && name != _name) {
      await _write(() => _prefs.writeName(name), () => _name = name);
    }
    var settings = _settings.copyWith(
      nameAsked: true,
      shareMember: agreed == true,
      // The same agreement covers her medicine care.
      shareCare: agreed == true,
      careAsked: agreed == true ? true : null,
    );
    if (agreed == true) {
      // The same agreement puts her name on 부기's ranking.
      settings = settings
          .withParticipant(Random.secure())
          .copyWith(ranking: true);
      if (settings.rankSecret.isEmpty) {
        settings = settings.copyWith(rankSecret: newRankSecret());
      }
    }
    await _saveSettings(settings);
    if (agreed == true) {
      await _forgetWatch();
      unawaited(
        _syncMember(report: again).then((_) => _syncWatch(force: true)),
      );
      _rankSent = null;
      unawaited(_pushRank());
    }
  }

  /// Asks once, after the update, someone who already sends her name to the
  /// operator whether her medicine care may go too. [again] asks from the
  /// settings.
  Future<void> _askCare({bool again = false}) async {
    final settings = _settings;
    if (!mounted ||
        _dialogOpen ||
        !settings.shareMember ||
        settings.shareCare ||
        (settings.careAsked && !again)) {
      return;
    }
    _dialogOpen = true;
    final bool? agreed;
    try {
      agreed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('약 챙김 기록도 보낼까요?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: boogiPicture(BoogiArt.hello.asset, 96)),
              const SizedBox(height: 8),
              Text(
                '운영 기관 관리자 선생님이 약을 제때 드셨는지 살피고 챙겨 드릴 수 '
                '있게, $careConsent 설정에서 언제든 그만 보낼 수 있어요.',
                style: type(18, c: YaksonColor.body, height: 1.45),
              ),
            ],
          ),
          actions: [
            YaksonButton(
              '네, 보낼게요',
              minHeight: 60,
              size: 19,
              onPressed: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 8),
            YaksonButton(
              '보내지 않을래요',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: () => Navigator.pop(context, false),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted) return;
    await _saveSettings(
      _settings.copyWith(careAsked: true, shareCare: agreed == true),
    );
    if (agreed == true) {
      await _forgetWatch();
      unawaited(_syncWatch(force: true));
      if (again) _notice('약 챙김 기록을 운영 기관에 보낼게요.');
    }
  }

  /// Stops sending her medicine care and deletes what was sent; her name
  /// and coins still go.
  Future<void> _stopCare() async {
    final settings = _settings;
    if (settings.participant.isNotEmpty && settings.rankSecret.isNotEmpty) {
      try {
        await _memberServer.leaveCare(
          participant: settings.participant,
          secret: settings.rankSecret,
        );
      } on MemberException catch (error) {
        _notice('${error.message} 잠시 뒤에 다시 해 주세요.');
        return;
      }
    }
    await _forgetWatch(stop: true);
    await _saveSettings(_settings.copyWith(shareCare: false));
    _notice('운영 기관에 보낸 약 챙김 기록과 사진을 지웠어요.');
  }

  /// Turns sending to the operator on (asks first) or off (deletes the
  /// row on the server).
  Future<void> _toggleShare() async {
    if (!_settings.shareMember) return _askName(again: true);
    final settings = _settings;
    if (settings.participant.isNotEmpty && settings.rankSecret.isNotEmpty) {
      try {
        await _memberServer.leave(
          participant: settings.participant,
          secret: settings.rankSecret,
        );
      } on MemberException catch (error) {
        _notice('${error.message} 잠시 뒤에 다시 해 주세요.');
        return;
      }
    }
    _memberSent = null;
    _memberSentAt = null;
    await _forgetWatch(stop: true);
    await _saveSettings(
      _settings.copyWith(shareMember: false, shareCare: false),
    );
    _notice('운영 기관에 보낸 이름과 기록, 사진을 지웠어요.');
  }

  /// The family's screen, from five quick taps on the coins.
  void _openFamily() {
    if (!mounted || _dialogOpen) return;
    setState(() => _family = true);
  }

  /// Back to 부기's stage from the family screen.
  void _leaveFamily() => setState(() {
    _family = false;
    _tab = 0;
  });

  String? _labSent;
  DateTime? _labTried;
  bool _labBusy = false;

  String get _os => kIsWeb ? 'web' : defaultTargetPlatform.name;

  Future<void> _saveLab(LabProfile lab) async {
    try {
      await _prefs.writeLab(lab);
    } on Object {
      return;
    }
    if (mounted) setState(() => _lab = lab);
  }

  /// Counts an opening of the app for the research records.
  Future<void> _openedLab() async {
    if (!_loaded || !_lab.taking) return;
    await _saveLab(_lab.opened(widget.now()));
    unawaited(_syncLab());
  }

  /// Sends the research records of the last two weeks when they changed
  /// (at most once a minute) and at least every six hours. Quiet unless
  /// [report]: it simply tries again on a later refresh.
  Future<bool> _syncLab({bool report = false}) async {
    final lab = _lab;
    final settings = _settings;
    if (!_loaded || !lab.taking || _labBusy) return false;
    if (settings.participant.isEmpty || settings.rankSecret.isEmpty) {
      return false;
    }
    final now = widget.now();
    final payload = labPayload(
      participant: settings.participant,
      secret: settings.rankSecret,
      lab: lab,
      district: settings.district,
      book: _book,
      health: _health,
      boogi: _boogi,
      now: now,
      os: _os,
      outing: _outing.on,
    );
    final key = jsonEncode(payload);
    final sentAt = lab.sentAt;
    final stale =
        sentAt == null || now.difference(sentAt) > const Duration(hours: 6);
    if (!report) {
      if (key == _labSent && !stale) return true;
      final tried = _labTried;
      if (tried != null && now.difference(tried) < const Duration(minutes: 1)) {
        return false;
      }
    }
    _labBusy = true;
    _labTried = now;
    try {
      await _labServer.sync(payload);
      _labSent = key;
      await _saveLab(_lab.copyWith(sentAt: now));
      if (report) _notice('연구 기록을 보냈어요.');
      return true;
    } on LabException catch (error) {
      if (report) _notice('${error.message} 인터넷이 되면 자동으로 다시 보내요.');
      return false;
    } finally {
      _labBusy = false;
    }
  }

  /// Agreeing to the research: a consent page, the questions about the
  /// person and the starting survey. Records then go on their own.
  Future<void> _joinLab() async {
    final agreed = await Navigator.of(
      context,
    ).push<bool>(MaterialPageRoute(builder: (_) => const LabConsentPage()));
    if (agreed != true || !mounted) return;
    var settings = _settings.withParticipant(Random.secure());
    if (settings.rankSecret.isEmpty) {
      settings = settings.copyWith(rankSecret: newRankSecret());
    }
    if (!await _write(
      () => _prefs.writeSettings(settings),
      () => _settings = settings,
    )) {
      return;
    }
    await _saveLab(LabProfile(joined: widget.now()).opened(widget.now()));
    await _editLabProfile();
    if (mounted && _lab.pre == null) await _labSurvey(end: false);
    if (!mounted) return;
    await _syncLab(report: true);
    _say(BoogiLine(BoogiArt.love.asset, '연구에 함께해 주셔서 고마워요! 약 챙기는 건 부기가 도울게요.'));
  }

  Future<void> _editLabProfile() async {
    final lab = await Navigator.of(context).push<LabProfile>(
      MaterialPageRoute(builder: (_) => LabProfilePage(initial: _lab)),
    );
    if (lab == null || !mounted) return;
    await _saveLab(lab);
    unawaited(_syncLab());
  }

  Future<void> _labSurvey({required bool end}) async {
    final survey = await Navigator.of(context).push<LabSurvey>(
      MaterialPageRoute(
        builder: (_) => LabSurveyPage(end: end, now: widget.now),
      ),
    );
    if (survey == null || !mounted) return;
    await _saveLab(
      end ? _lab.copyWith(post: survey) : _lab.copyWith(pre: survey),
    );
    unawaited(_syncLab());
    if (end) _notice('끝 설문을 저장했어요. 고마워요!');
  }

  Future<void> _leaveLab() async {
    if (!await _ask(
          '연구 참여를 그만할까요?',
          '그때까지 보낸 기록도 연구 서버에서 지워요. 앱은 그대로 쓸 수 있어요.',
          '그만하기',
        ) ||
        !mounted) {
      return;
    }
    try {
      await _labServer.leave(
        participant: _settings.participant,
        secret: _settings.rankSecret,
      );
    } on LabException catch (error) {
      _notice('${error.message} 인터넷이 될 때 다시 눌러 주세요.');
      return;
    }
    await _write(
      () => _prefs.reset(DataSection.lab),
      () => _lab = const LabProfile(),
    );
    _labSent = null;
    _notice('연구 참여를 그만했어요. 보낸 기록도 지웠어요.');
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
      ...planReminders(
        _book,
        now,
        call: _boogi.call,
        snoozed: {
          for (final MapEntry(:key, :value) in _snoozed.entries)
            if (value.isAfter(now)) key,
        },
      ),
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

  /// Opened by 부기's call notification. "받기" goes straight to asking
  /// about the medicine; otherwise (the lock screen showed the call, or it
  /// was tapped) 부기's call screen asks to answer, as a phone call would.
  void _openedByCall(CallLaunch how) {
    if (!_loaded || !mounted) return;
    final due = _recordable(widget.now());
    if (due.isEmpty) return;
    final group = due.where((dose) => dose.due == due.first.due).toList();
    _seen.addAll(group.map((dose) => dose.key));
    unawaited(_stopRinging());
    if (how == CallLaunch.ringing && _boogi.call) {
      unawaited(_ring(group, via: 'call', phone: true));
    } else {
      _logAlarm(
        how == CallLaunch.answered ? 'answer' : 'open',
        group.first.due,
        phone: true,
      );
      unawaited(
        _record(
          group,
          call: true,
          via: how == CallLaunch.answered ? 'call' : 'alarm',
        ),
      );
    }
  }

  /// The app shows the call now, so the phone's ringing stops, and the
  /// daily alarms are planned again.
  Future<void> _stopRinging() async {
    try {
      await _reminders.stopRinging();
    } on Object {
      return;
    }
    _planned = null;
    await _syncReminders();
  }

  @override
  void dispose() {
    _clock.cancel();
    _lifecycle.dispose();
    _changed.dispose();
    unawaited(_voiceEngine?.stop());
    _earTimer?.cancel();
    _greetingTimer?.cancel();
    unawaited(_device?.stop());
    _earKeeper
      ..onStopped = null
      ..onHeard = null
      ..onState = null;
    if (_earKept) unawaited(_earKeeper.stop());
    _earNote.dispose();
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
    if (!_boogi.call) _logAlarm('ring', group.first.due);
    unawaited(
      _boogi.call ? _ring(group) : _record(group, call: true, via: 'alarm'),
    );
  }

  /// Shows 부기's incoming call. Answering asks about the medicine; later
  /// rings again in ten minutes; "알림으로" turns calls into quiet
  /// notifications from now on.
  Future<void> _ring(
    List<Dose> doses, {
    String via = 'call',
    bool phone = false,
  }) async {
    if (_dialogOpen) return;
    final names = _doseWords(doses);
    _dialogOpen = true;
    _logAlarm('ring', doses.first.due, phone: phone);
    unawaited(_stopRinging());
    var rings = 0;
    final CallAnswer? answered;
    try {
      answered = await Navigator.of(context).push<CallAnswer>(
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
    _logAlarm(switch (answered) {
      CallAnswer.answer => 'answer',
      CallAnswer.quiet => 'quiet',
      _ => 'later',
    }, doses.first.due);
    if (answered == CallAnswer.quiet) {
      await _saveBoogi(_boogi.copyWith(call: false));
      if (!mounted) return;
      _notice('이제부터 전화 대신 조용한 알림으로 알려 드려요. 설정에서 다시 바꿀 수 있어요.');
      await _record(doses, via: 'alarm');
      return;
    }
    if (answered == CallAnswer.answer) {
      await _record(doses, call: true, via: via);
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
      final alarms = await _careStore.alarms();
      if (!mounted) return;
      setState(() {
        _alarms = alarms;
        _book = saved.book;
        _guardian = saved.guardian;
        _name = saved.name;
        _boogi = saved.boogi;
        _health = saved.health;
        _settings = saved.settings;
        _lab = saved.lab;
        _outing = saved.outing;
        _loaded = true;
      });
      _TextSizeHost.choose(context, TextSize.byName(_settings.textSize));
      _seen.addAll(_due(widget.now()).map((dose) => dose.key));
      unawaited(_loadFamily());
      unawaited(_syncReminders());
      unawaited(_pushRank());
      unawaited(_readWeather());
      unawaited(_openedLab());
      unawaited(_syncMember());
      unawaited(_classifyUnknown());
      unawaited(_attendToday());
      unawaited(_checkOuting());
      switch (await _reminders.callLaunch()) {
        case CallLaunch.none:
          await _askName();
          await _askCare();
          await _prepare();
          await _askTextSize();
          _listenOnOpen();
          unawaited(_askFinished());
        case final how:
          _openedByCall(how);
      }
      _earNext();
      unawaited(_keepEar());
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
    final proofs = await _proofs
        .on(widget.now())
        .catchError((_) => <int, Uint8List>{});
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _notes = notes;
      _careLink = care;
      _proofPhotos = proofs;
    });
    unawaited(_syncCare());
  }

  /// When each line was last read aloud.
  final _saidAt = <String, DateTime>{};

  /// The line on the stage that is shown without being read.
  String? _quiet;

  /// Reads [text] aloud. The stage shows a line the app has just said, so
  /// a line is read once, not twice; one 부기 says again on its own
  /// ([repeat]) waits a couple of minutes before it is read again. Words
  /// just read as part of another line are not read again: when the day's
  /// thanks comes in front of the line 부기 is saying, only the thanks is
  /// added, after it.
  Future<void> _speak(String text, {bool repeat = false}) async {
    if (!_boogi.voice || text.trim().isEmpty) return;
    if (repeat && text == _quiet) return;
    // In the background 부기 only answers when it is called.
    if (repeat && !_resumed) return;
    final now = DateTime.now();
    final gap = repeat
        ? const Duration(minutes: 2)
        : const Duration(seconds: 3);
    final line = text.trim();
    final rest = _unsaid(line, now, gap);
    if (rest == null) return;
    _saidAt[line] = now;
    if (_saidAt.length > 100) _saidAt.remove(_saidAt.keys.first);
    if (rest != line) await _afterSpeaking();
    if (!mounted) return;
    await _speakNow(rest, _settings.voice);
  }

  /// What is left to read of [line] after what was read in the last [gap]:
  /// nothing when it was just read, alone or inside a longer line; without
  /// its first or last sentences when they were.
  String? _unsaid(String line, DateTime now, Duration gap) {
    var from = 0;
    var to = line.length;
    bool space(int at) => at >= 0 && at < line.length && line[at] == ' ';
    for (final MapEntry(key: said, value: at) in _saidAt.entries) {
      if (now.difference(at) >= gap) continue;
      if (said == line) return null;
      if (said.length > line.length &&
          (said.endsWith(' $line') || said.startsWith('$line '))) {
        return null;
      }
      if (said.length < 8 || said.length >= line.length) continue;
      if (line.endsWith(said) && space(line.length - said.length - 1)) {
        to = min(to, line.length - said.length);
      } else if (line.startsWith(said) && space(said.length)) {
        from = max(from, said.length);
      }
    }
    final rest = from < to ? line.substring(from, to).trim() : '';
    return rest.isEmpty ? null : rest;
  }

  /// Waits (up to 15 seconds) for 부기 to finish what it is saying.
  Future<void> _afterSpeaking() async {
    for (var i = 0; i < 150 && _speaking && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  /// Starts (or, [again], restarts) the phone's own "부기야" listening while
  /// it is on, and stops it when it is turned off. [useData] lets its
  /// speech model come over mobile data.
  Future<void> _keepEar({
    bool again = false,
    bool useData = false,
    bool retry = false,
  }) async {
    if (!_loaded || !mounted || !_earKeeper.hears) return;
    if (!_boogi.ear) {
      if (_earKept) {
        _earKept = false;
        await _earKeeper.stop();
      }
      _showEar();
      return;
    }
    if ((_earKept && !again && !useData && !retry) ||
        _earStarting ||
        _settingUp ||
        !_resumed) {
      return;
    }
    _earStarting = true;
    try {
      final started = await _earKeeper.start(useData: useData, retry: retry);
      _earKept = started == EarStart.started;
      _earStart = started;
      _showEar();
      if (started == EarStart.wifi) unawaited(_offerEar());
    } finally {
      _earStarting = false;
    }
  }

  /// Asks, once each time the app is opened, to fetch the speech model
  /// over mobile data: without it "부기야" is not heard at all.
  Future<void> _offerEar() async {
    if (_earOffered || _dialogOpen || !_resumed || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _earOffered = true;
    _dialogOpen = true;
    final bool? now;
    try {
      now = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('부기 귀를 받을까요?'),
          content: const Text(
            '"부기야" 하고 부르면 부기가 대답하려면 부기 귀(약 75MB)를 '
            '한 번 받아야 해요. 지금은 와이파이가 아니라서 데이터가 쓰여요. '
            '와이파이에서 앱을 열면 저절로 받아요.',
          ),
          actions: [
            _dialogCancel(context, label: '와이파이에서'),
            YaksonButton(
              '지금 받기',
              minHeight: 56,
              size: 18,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (now == true && mounted) await _keepEar(useData: true);
  }

  /// Medicines asked about since the app was opened: a question put aside
  /// with the back key waits for the next opening, not the next tick.
  final _supplyAsked = <int>{};

  /// When a supply has run out, asks whether the medicine is finished.
  /// "다 먹었어요" stops its calls; "더 먹어요" keeps them for the days the
  /// person picks. Until then 부기 keeps calling, so a medicine taken every
  /// day is never dropped because nobody changed a date.
  Future<void> _askFinished() async {
    if (_dialogOpen || _family || !_resumed || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final now = widget.now();
    final group = _book
        .finished(now)
        .where(
          (item) => item.medicines.any((m) => !_supplyAsked.contains(m.id)),
        )
        .firstOrNull;
    if (group == null) return;
    final ids = {for (final medicine in group.medicines) medicine.id};
    _supplyAsked.addAll(ids);
    final names = _shortNames(group.medicines.map((item) => item.name));
    final today = calendarDay(now) == group.day;
    final when = today
        ? '오늘 떨어지는 약이에요.'
        : '${group.day.month}월 ${group.day.day}일에 떨어진 약이에요.';
    _dialogOpen = true;
    final bool? done;
    try {
      done = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('약을 다 드셨어요?'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(names, style: type(21, w: FontWeight.w800)),
              const SizedBox(height: 10),
              Text('$when 다 드셨으면 부기가 이 약은 더 알려 드리지 않을게요.'),
            ],
          ),
          actions: [
            YaksonButton(
              '아직 더 먹어요',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: () => Navigator.pop(context, false),
            ),
            YaksonButton(
              '다 먹었어요',
              minHeight: 56,
              size: 18,
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (done == null || !mounted) return;
    if (done) {
      var book = _book;
      for (final medicine in group.medicines) {
        book = book.stop(medicine, widget.now());
      }
      if (!await _saveBook(book) || !mounted) return;
      _say(
        BoogiLine(
          BoogiArt.proud.asset,
          '$names 다 드셨네요. 고생 많으셨어요! 이 약은 이제 알려 드리지 않을게요.',
        ),
      );
      return;
    }
    final days = await _askMoreDays();
    if (days == null || !mounted) return;
    final refill = days.days == null
        ? null
        : calendarDay(widget.now(), days.days!);
    if (!await _saveBook(_book.withRefill(ids, refill)) || !mounted) return;
    _say(
      BoogiLine(
        BoogiArt.good.asset,
        refill == null
            ? '알겠어요! $names 계속 알려 드릴게요.'
            : '알겠어요! $names ${refill.month}월 ${refill.day}일까지 '
                  '알려 드리고, 그날 다시 여쭤볼게요.',
      ),
    );
  }

  /// A few names for a sentence: "감기약, 기침약 외 2개".
  String _shortNames(Iterable<String> names) {
    final list = names.toSet().toList();
    if (list.length <= 3) return list.join(', ');
    return '${list.take(3).join(', ')} 외 ${list.length - 3}개';
  }

  /// How many more days the medicine is taken: leftover pills or a new
  /// supply. Null when put aside; days null keeps it going with no date.
  Future<({int? days})?> _askMoreDays() async {
    _dialogOpen = true;
    try {
      return await showDialog<({int? days})>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('며칠 더 드세요?'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('남은 약이나 새로 받은 약이 며칠치인지 골라 주세요. 그날 다시 여쭤볼게요.'),
              for (final days in const [1, 3, 7, 30, 90]) ...[
                const SizedBox(height: 10),
                YaksonButton(
                  '$days일',
                  minHeight: 56,
                  size: 20,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () => Navigator.pop(context, (days: days)),
                ),
              ],
              const SizedBox(height: 10),
              YaksonButton(
                '날짜 없이 계속',
                minHeight: 56,
                size: 18,
                background: YaksonColor.surface,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, (days: null)),
              ),
            ],
          ),
          actions: [_dialogCancel(context, label: '나중에')],
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  /// "그만 듣기" on the notification turns "부기야" listening off.
  void _earStoppedOutside() {
    _earKept = false;
    if (!mounted) return;
    _earTimer?.cancel();
    if (!_resumed) unawaited(_device?.stop());
    unawaited(_saveBoogi(_boogi.copyWith(ear: false)));
    _showEar();
  }

  void _earChanged(String state, double? progress) {
    if (!mounted) return;
    final was = _earState;
    _earState = state;
    _earProgress = progress;
    if (state == 'off' || state == 'failed') _earKept = false;
    _showEar();
    setState(() {});
    // While the speech model comes, and once it has, 부기 says so.
    if (state == 'fetching' && was != 'fetching' && _resumed) {
      _say(
        BoogiLine(
          BoogiArt.teacher.asset,
          '부기 귀를 받고 있어요. 다 받으면 "부기야"를 들을 수 있어요.',
        ),
        aloud: false,
      );
    }
    if (state == 'listening') unawaited(_answerLaunched());
    if (state == 'listening' && was == 'fetching' && _resumed) {
      _say(BoogiLine(BoogiArt.hello.asset, '이제 "부기야" 하고 부르면 대답할게요!'));
    }
    if (state == 'failed' && was == 'fetching' && _resumed) {
      _notice('부기 귀를 받지 못했어요. 인터넷을 확인하고 앱을 다시 열어 주세요.');
    }
  }

  /// "부기야" heard while the app was closed opened it: 부기 answers now,
  /// over whatever it was saying on opening.
  Future<void> _answerLaunched() async {
    final words = await _earKeeper.takeLaunched();
    if (words == null || !mounted) return;
    _speakTurn++;
    _speaking = false;
    unawaited(_voiceEngine?.stop());
    _earHeard(words);
  }

  /// Whether the phone's own listening is hearing now.
  bool get _earHears =>
      _earKeeper.hears && _earKept && _earState == 'listening';

  void _showEar() {
    _earNote.value = !_earKeeper.hears || !_boogi.ear
        ? null
        : switch ((_earStart, _earState)) {
            (EarStart.denied, _) =>
              '마이크를 허용해야 들을 수 있어요. 휴대폰 설정 > 애플리케이션 > '
                  '부기야, 부탁해! > 권한에서 마이크를 허용해 주세요.',
            (EarStart.wifi, _) => '와이파이에 연결되면 부기 귀(약 75MB)를 한 번 받고 듣기 시작해요.',
            (_, 'fetching') =>
              '부기 귀를 받는 중이에요 '
                  '(${((_earProgress ?? 0) * 100).round()}%). 처음 한 번만 받아요.',
            (_, 'listening') => '지금 듣고 있어요.',
            (_, 'failed') => '부기 귀를 받지 못했어요. 인터넷을 확인하고 다시 받아 주세요.',
            (EarStart.off, _) => '이 휴대폰에서는 "부기야"를 들을 수 없어요.',
            _ => null,
          };
  }

  /// "부기 귀 점검": where listening is, live, so the person (or whoever
  /// helps them) can see what is wrong and send a picture of it.
  Future<void> _checkEar() async {
    var check = await _earKeeper.check();
    if (!mounted) return;
    Timer? tick;
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) {
            tick ??= Timer.periodic(const Duration(milliseconds: 400), (
              _,
            ) async {
              final next = await _earKeeper.check();
              if (context.mounted) refresh(() => check = next);
            });
            return AlertDialog(
              scrollable: true,
              title: const Text('부기 귀 점검'),
              content: _earCheckView(check),
              actions: [
                YaksonButton(
                  '다시 켜기',
                  minHeight: 56,
                  size: 18,
                  onPressed: () async {
                    if (!_boogi.ear) {
                      await _saveBoogi(_boogi.copyWith(ear: true));
                    }
                    await _keepEar(again: true, useData: true, retry: true);
                  },
                ),
                _dialogCancel(context, label: '닫기'),
              ],
            );
          },
        ),
      );
    } finally {
      tick?.cancel();
      _dialogOpen = false;
    }
  }

  Widget _earCheckView(EarCheck? check) {
    if (check == null) {
      return Text('이 휴대폰에서는 점검할 수 없어요.', style: type(18));
    }
    Widget row(bool good, String title, String detail, [Widget? action]) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                good ? Icons.check_circle : Icons.error,
                color: good ? YaksonColor.brandStrong : YaksonColor.warning,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: type(18, w: FontWeight.w800)),
                    Text(detail, style: type(16, c: YaksonColor.secondary)),
                    ?action,
                  ],
                ),
              ),
            ],
          ),
        );
    Widget open(String label, {bool notifications = false}) => Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(56, 48)),
        onPressed: () =>
            unawaited(_earKeeper.openSettings(notifications: notifications)),
        child: Text(label, style: type(17, c: YaksonColor.brandStrong)),
      ),
    );
    final percent = check.modelTotal == 0
        ? 0
        : (check.modelBytes * 100 / check.modelTotal).floor();
    final listening = check.running && check.state == 'listening';
    final heard = check.heard;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '"부기야" 하고 불러 보세요. 부기가 알아들은 말이 아래에 나와요. '
          '안 되면 이 화면을 캡처해서 보내 주세요.',
          style: type(17),
        ),
        const SizedBox(height: 16),
        if (!check.supported) row(false, '이 휴대폰', '부기 귀가 돌아가지 않는 휴대폰이에요.'),
        row(
          check.mic,
          '마이크',
          check.mic ? '허용됨' : '허용 안 됨. 권한에서 마이크를 허용해 주세요.',
          check.mic ? null : open('권한 설정 열기'),
        ),
        row(
          check.notifications && !check.channelOff,
          '알림',
          check.notifications && !check.channelOff
              ? '켜짐'
              : '꺼짐. 그래서 알림 줄에 "부기가 듣고 있어요"가 안 보여요.',
          check.notifications && !check.channelOff
              ? null
              : open('알림 켜기', notifications: true),
        ),
        row(
          check.model,
          '부기 귀 (음성 모델)',
          check.model
              ? '받았어요'
              : check.state == 'fetching'
              ? '받는 중 $percent%'
              : '아직 다 못 받았어요 ($percent%)',
        ),
        row(listening, '듣기', switch ((check.running, check.state)) {
          (true, 'listening') when check.muted => '부기가 말하는 동안 잠깐 쉬어요',
          (true, 'listening') => '듣고 있어요',
          (true, 'fetching') => '부기 귀를 받는 중이에요',
          (true, _) => '켜는 중이에요',
          (false, 'failed') => '멈췄어요',
          _ => '꺼져 있어요',
        }),
        Padding(
          padding: const EdgeInsets.only(left: 38, bottom: 4),
          child: Text('마이크 소리', style: type(16, w: FontWeight.w700)),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 38, bottom: 12),
          child: LinearProgressIndicator(
            value: (check.level * 3).clamp(0.0, 1.0),
            minHeight: 12,
            color: YaksonColor.brandStrong,
            backgroundColor: YaksonColor.neutral,
          ),
        ),
        row(
          heard != null && heard.isNotEmpty,
          '알아들은 말',
          heard == null
              ? '아직 없어요'
              : heard.isEmpty
              ? '말소리는 들었는데 글자로 못 바꿨어요 (${check.heardAgo ?? 0}초 전)'
              : '"$heard" (${check.heardAgo ?? 0}초 전)',
        ),
        if (check.problem case final problem?)
          Text(
            '문제: $problem${check.crashes > 0 ? ' · 꺼짐 ${check.crashes}번' : ''}',
            style: type(14, c: YaksonColor.warningText),
          ),
        const SizedBox(height: 8),
        Text(
          '$appVersion · ${check.phone} · 안드로이드 API ${check.android} · '
          '말소리 ${check.segments}번'
          '${check.battery ? '' : ' · 배터리 절약 대상'}',
          style: type(14, c: YaksonColor.secondary),
        ),
      ],
    );
  }

  /// Words heard by the phone's own listening: "부기야" and what follows.
  void _earHeard(String words) {
    if (!_loaded || !mounted || !_boogi.ear) return;
    if (_nextHeard case final take?) return take(words);
    if (_speaking) return;
    if (_resumed &&
        (_dialogOpen || ModalRoute.of(context)?.isCurrent == false)) {
      return;
    }
    final request = afterWakeWord(words);
    if (request == null) {
      final asked = _askUntil;
      if (asked != null && DateTime.now().isBefore(asked)) {
        _askUntil = null;
        unawaited(_command(words));
      }
      return;
    }
    _askUntil = null;
    unawaited(request.isEmpty ? _answerCall() : _command(request));
  }

  /// The next words the phone's own listening hears, or null after a
  /// while: for the "부기야" sheet, without the speech recognizer's beep.
  Future<String?> _hearNext(ValueChanged<String> onWords) {
    final heard = Completer<String?>();
    final wait = Timer(const Duration(seconds: 10), () {
      if (!heard.isCompleted) heard.complete(null);
    });
    _nextHeard = (words) {
      if (heard.isCompleted) return;
      onWords(words);
      heard.complete(words);
    };
    return heard.future.whenComplete(() {
      wait.cancel();
      _nextHeard = null;
    });
  }

  /// Reads [text] in [voice] and returns when it has been read out, so
  /// "부기야" listening does not hear 부기 itself.
  Future<void> _speakNow(String text, VoiceSettings voice) async {
    // A newer line takes over from one still playing, and only the newest
    // one decides when 부기 has stopped talking.
    final turn = ++_speakTurn;
    _speaking = true;
    unawaited(_earKeeper.quiet(true));
    // 부기 does not listen to itself: "부기야" listening stops while it
    // talks and starts again after.
    if (_earListening && widget.listen == null) {
      unawaited(_device?.stop().catchError((_) {}));
    }
    try {
      unawaited(_noteDevice.stopPlaying().catchError((_) {}));
      final speak = widget.speak;
      if (speak != null) return await speak(text);
      await (_voiceEngine ??= BoogiVoice()).say(text, voice);
    } on Object {
      // Speech is a convenience; the words are always on screen.
    } finally {
      if (turn == _speakTurn) {
        _speaking = false;
        unawaited(_earKeeper.quiet(false));
      }
    }
  }

  void _say(BoogiLine line, {bool aloud = true}) {
    setState(() {
      _event = line;
      _eventAt = widget.now();
    });
    // A line meant to stay quiet (such as "thinking") is not read by the
    // stage either.
    _quiet = aloud ? null : line.text;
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

  /// A short notice at the bottom. On 부기's stage it floats above the big
  /// button and the dock, so both can still be pressed while it shows.
  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: !_family && _tab == 0 ? SnackBarBehavior.floating : null,
        margin: !_family && _tab == 0
            ? const EdgeInsets.fromLTRB(16, 0, 16, 216)
            : null,
      ),
    );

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

  /// Names already asked about in this run, so a failure is not retried on
  /// every refresh.
  final _classifyTried = <String>{};

  /// Asks 부기 AI what the medicines the name table does not know are for,
  /// once the person has agreed to use 부기 AI. Nothing is asked otherwise.
  Future<void> _classifyUnknown() async {
    if (!_settings.hasAi &&
        !(_settings.aiAgreed && _settings.participant.isNotEmpty)) {
      return;
    }
    final names = {
      for (final medicine in _book.medicines)
        if (medicine.active &&
            medicine.group == null &&
            guessGroup(medicine.name) == null &&
            !_classifyTried.contains(medicine.name) &&
            !_settings.askedKinds.contains(medicine.name))
          medicine.name,
    }.toList();
    if (names.isEmpty) return;
    _classifyTried.addAll(names);
    final Map<String, MedicineGroup> found;
    try {
      found = await _ai.classify(names);
    } on Object {
      return;
    }
    if (!mounted) return;
    // Once answered, a name is not asked again every time the app opens, to
    // keep within the free allowance. The kind can still be picked by hand.
    final asked = [..._settings.askedKinds, ...names];
    await _saveSettings(
      _settings.copyWith(
        askedKinds: asked.length > 200
            ? asked.sublist(asked.length - 200)
            : asked,
      ),
    );
    if (!mounted || found.isEmpty) return;
    await _saveBook(
      _book.withGroups({
        for (final medicine in _book.medicines)
          if (medicine.group == null)
            if (found[medicine.name] case final MedicineGroup group)
              medicine.id: group,
      }),
    );
  }

  /// "부기 준비하기": right after the app is put on a phone (from the NFC
  /// tag), one button asks for everything 부기 needs, one after another.
  /// A phone never lets an app allow itself, so the person taps "허용" on
  /// each window, and two are switches on a settings page. Offered once by
  /// itself; [again] from the settings.
  Future<void> _prepare({bool again = false}) async {
    if (!mounted || _dialogOpen || (_settings.prepared && !again)) return;
    var state = await _phoneSetup.state();
    if (state == null || !mounted) return;
    if (state.done && !again) {
      await _saveSettings(_settings.copyWith(prepared: true));
      return;
    }
    var busy = false;
    var finished = false;
    String? step;

    /// Opens a window or page of the phone and waits until the app is back.
    Future<void> away(Future<bool> Function() open) async {
      final back = _back = Completer<void>();
      if (!await open()) {
        _back = null;
        return;
      }
      await back.future.timeout(const Duration(minutes: 3), onTimeout: () {});
      // The phone writes the change a moment after.
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }

    _dialogOpen = true;
    _settingUp = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, refresh) {
            Future<void> check() async {
              final now = await _phoneSetup.state();
              if (now != null && context.mounted) refresh(() => state = now);
            }

            Future<void> say(String text, [int wait = 0]) async {
              if (context.mounted) refresh(() => step = text);
              if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
            }

            Future<void> run() async {
              refresh(() => busy = true);
              if (!state!.mic || !state!.notifications) {
                await say('휴대폰이 묻는 창마다 "허용"을 눌러 주세요.');
                await _phoneSetup.askBasics();
                await check();
              }
              if (!state!.battery) {
                await say('"배터리 사용량 최적화를 중지할까요?" 하고 물으면 "허용"을 눌러 주세요.', 2);
                await away(_phoneSetup.askBattery);
                await check();
              }
              if (!state!.exactAlarms) {
                await say(
                  '"알람 및 리마인더" 화면이 열려요. 스위치를 켜고 '
                  '뒤로 가기를 눌러 주세요.',
                  3,
                );
                await away(_phoneSetup.askExactAlarms);
                await check();
              }
              if (!state!.fullScreen) {
                await say(
                  '"전체 화면 알림" 화면이 열려요. 스위치를 켜고 '
                  '뒤로 가기를 눌러 주세요.',
                  3,
                );
                await away(_phoneSetup.askFullScreen);
                await check();
              }
              if (!context.mounted) return;
              refresh(() {
                busy = false;
                finished = true;
                step = state!.done
                    ? '준비가 끝났어요! 약 시간에 부기가 전화하고, "부기야" 하고 부르면 대답해요.'
                    : '아직 안 된 것이 있어요. 설정 > "부기 준비하기"에서 다시 할 수 있어요.';
              });
            }

            Widget row(bool good, String title, String detail) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    good ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: good
                        ? YaksonColor.brandStrong
                        : YaksonColor.tertiary,
                    size: 28,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: type(18, w: FontWeight.w800)),
                        Text(detail, style: type(16, c: YaksonColor.secondary)),
                      ],
                    ),
                  ),
                ],
              ),
            );
            final now = state!;
            return AlertDialog(
              scrollable: true,
              title: const Text('부기 준비하기'),
              content: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '부기가 약 시간에 전화하고 "부기야" 부르는 소리를 들으려면 '
                    '휴대폰의 허락이 필요해요. "준비 시작"을 누르고, 나오는 '
                    '창마다 "허용"을 눌러 주세요.',
                    style: type(17),
                  ),
                  const SizedBox(height: 14),
                  row(now.mic, '마이크', '"부기야" 부르는 소리 듣기'),
                  row(now.notifications, '알림', '약 시간 전화와 알림'),
                  row(now.exactAlarms, '알람 및 리마인더', '약 시간에 딱 맞춰 전화하기'),
                  row(now.fullScreen, '전체 화면 알림', '화면이 꺼져 있어도 전화 화면 띄우기'),
                  row(now.battery, '배터리', '배터리 절약 때문에 멈추지 않기'),
                  if (step case final step?) ...[
                    const SizedBox(height: 6),
                    Text(
                      step,
                      style: type(
                        18,
                        w: FontWeight.w800,
                        c: YaksonColor.brandStrong,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                if (finished || (now.done && !busy))
                  YaksonButton(
                    '확인',
                    minHeight: 56,
                    size: 18,
                    onPressed: () => Navigator.pop(context),
                  )
                else ...[
                  if (!busy) _dialogCancel(context, label: '나중에'),
                  YaksonButton(
                    busy ? '준비하는 중' : '준비 시작',
                    minHeight: 56,
                    size: 18,
                    onPressed: busy ? null : () => unawaited(run()),
                  ),
                ],
              ],
            );
          },
        ),
      );
    } finally {
      _dialogOpen = false;
      _settingUp = false;
      _back = null;
    }
    if (!mounted) return;
    await _saveSettings(_settings.copyWith(prepared: true));
    _planned = null;
    unawaited(_syncReminders());
    unawaited(_keepEar(again: true));
  }

  /// When the phone shows words larger than usual and no size was picked
  /// yet, 부기 asks once which size reads best.
  Future<void> _askTextSize() async {
    if (!mounted || _settings.textSize.isNotEmpty || _dialogOpen) return;
    final suggested = TextSize.nearest(_phoneText);
    if (suggested == TextSize.normal) return;
    _dialogOpen = true;
    final TextSize? picked;
    try {
      picked = await askTextSize(context, suggested);
    } finally {
      _dialogOpen = false;
    }
    if (mounted && picked != null) await _pickTextSize(picked);
  }

  /// The phone's own text size, before the app's limit.
  TextScaler get _phoneText =>
      MediaQueryData.fromView(View.of(context)).textScaler;

  Future<void> _pickTextSize(TextSize size) async {
    _TextSizeHost.choose(context, size);
    await _saveSettings(_settings.copyWith(textSize: size.name));
  }

  Future<bool> _saveBoogi(BoogiState boogi) =>
      _write(() => _prefs.writeBoogi(boogi), () => _boogi = boogi);

  /// Saves 부기 and announces a level-up when it happens.
  Future<void> _grow(BoogiState next, BoogiLine line) async {
    final up = _boogi.levelUp(next);
    if (!await _saveBoogi(next) || !mounted) return;
    _say(up != null ? BoogiLine(BoogiArt.hero.asset, up) : line);
  }

  /// Saves care given on 부기's stage. The stage itself shows how 부기
  /// feels, so only a level-up is announced here.
  Future<void> _care(BoogiState next) async {
    final up = _boogi.levelUp(next);
    if (!await _saveBoogi(next) || !mounted) return;
    if (up != null) _say(BoogiLine(BoogiArt.hero.asset, up));
  }

  void _openTab(int index) => setState(() {
    _tab = index;
    _event = null;
  });

  /// The first screen: 부기's stage and nothing else. 오늘 약 and the
  /// coins open their own pages.
  Widget _home(DateTime now, List<Dose> upcoming, BoogiLine line) {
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
      builder: (context, box) => BoogiStage(
        height: box.maxHeight,
        now: now,
        boogi: _boogi,
        line: line,
        next: nextLabel,
        onRecord: due.isEmpty ? null : () => _record(due),
        onToday: _openToday,
        onCoins: _openCoins,
        onTab: _openTab,
        onPet: () => unawaited(_care(_boogi.pet(widget.now()))),
        onFeed: () {
          final now = widget.now();
          if (!_boogi.canFeed(now)) return false;
          unawaited(_care(_boogi.feed(now)));
          return true;
        },
        speak: (text, {repeat = false}) =>
            unawaited(_speak(text, repeat: repeat)),
        // Nothing new starts while 부기 talks or listens for "부기야".
        talking: () => _speaking || _earListening,
        onScan: _book.medicines.isEmpty ? _scan : null,
        onScene: (scene) =>
            unawaited(_saveBoogi(_boogi.copyWith(scene: scene))),
        weather: _weather,
        onWeather: () =>
            _say(BoogiLine(BoogiArt.teacher.asset, _weather?.report ?? '')),
        onClockTaps: () => unawaited(_openSettings()),
        onCoinTaps: _openFamily,
      ),
    );
  }

  /// A page over the home that rebuilds whenever the home does, so what it
  /// shows stays true while it is open.
  Future<void> _openLive(Widget Function(DateTime now) page) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: _changed,
            builder: (context, _, _) => page(widget.now()),
          ),
        ),
      );

  /// Back to 부기's stage from any page, for what is done there.
  void _backToBoogi() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _family = false;
      _tab = 0;
    });
  }

  Future<void> _openToday() => _openLive((now) {
    final guardian = _guardian;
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
        child: SeniorHome(
          now: now,
          today: _book.onDay(now),
          upcoming: _book
              .near(now)
              .where((dose) => dose.status(now) == DoseStatus.scheduled)
              .toList(),
          hasMedicine: _book.medicines.isNotEmpty,
          guardianLabel: guardian == null
              ? '보호자 번호 등록'
              : '${guardian.label}에게 전화',
          onAdd: _scan,
          onGuardian: _guardianAction,
          onEmergency: () {
            unawaited(_alertFamily(CareAlert.help));
            unawaited(_call(_emergencyNumber));
          },
          onRecord: _record,
          refills: [
            for (final medicine in _book.medicines)
              if (medicine.daysLeft(now) case final int days
                  when days <= 3 && !medicine.shortCourse)
                medicine,
          ],
          groupOf: _book.groupOf,
        ),
      ),
    );
  });

  Future<void> _openCoins() => _openLive(
    (now) => CoinPage(
      state: _boogi,
      now: now,
      steps: _missionSteps(now),
      me: _settings.ranking ? _settings.participant : null,
      load: (period) async {
        await _pushRank();
        return _rankingServer.leaderboard(period);
      },
      onJoin: () => unawaited(_joinRanking()),
      onRanking: _openRanking,
      onShop: _openShop,
    ),
  );

  Future<void> _editMedicine([Medicine? medicine]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => MedicineForm(
            medicine: medicine,
            now: widget.now,
            photo: medicine == null ? null : _photos[medicine.id],
            pickPhoto: _pickPhoto,
            onSave: (draft, photo, group) async {
              final before = checkInteractions(_book.medicines).length;
              final id = medicine?.id ?? _book.nextId;
              final saved = await _saveBook(
                _book.saveMedicine(
                  draft,
                  widget.now(),
                  previous: medicine,
                  group: group,
                ),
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
                unawaited(_classifyUnknown());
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
        onSave: (guardian) async {
          final saved = await _write(
            () => _prefs.writeGuardian(guardian),
            () => _guardian = guardian,
          );
          unawaited(_syncMember());
          return saved;
        },
        onDelete: () async {
          final saved = await _write(
            () => _prefs.writeGuardian(null),
            () => _guardian = null,
          );
          unawaited(_syncMember());
          return saved;
        },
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
      unawaited(_syncMember());
      unawaited(_pushRank());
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

  /// The medicines of [doses] in a few words: their names when there are
  /// one or two, otherwise how many of each kind ("당뇨약 2개 · 혈압약 1개").
  String _doseWords(List<Dose> doses) => doses.length <= 2
      ? doses.map((dose) => dose.name).join(', ')
      : groupSummary(groupBy<Dose>(doses, _book.groupOf));

  /// Asks whether the medicine was taken: all of it with one tap (with a
  /// photo for more coins), some of it, not yet, or can't remember.
  /// [via] says how the dose came to be recorded, for the research records.
  Future<void> _record(
    List<Dose> doses, {
    bool call = false,
    String via = 'app',
  }) async {
    if (_dialogOpen) return;
    final words = _doseWords(doses);
    final note = call ? _notes.current : null;
    if (call) {
      unawaited(
        _speak('$_displayName, $words 드실 시간이에요.').then((_) async {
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
    final groups = groupBy<Dose>(doses, _book.groupOf);
    final single = doses.length == 1;
    _dialogOpen = true;
    final _Answer? answer;
    try {
      answer = await showDialog<_Answer>(
        context: context,
        barrierDismissible: !call,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(call ? '부기의 복약 알림' : '복약 기록 확인'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_dosePhotos(doses).isEmpty)
                Center(child: boogiPicture(BoogiArt.hello.asset, 110))
              else
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (name, photo) in _dosePhotos(doses))
                      MedicinePhoto(
                        photo,
                        name: name,
                        height: single ? 170 : 100,
                        width: single ? null : 120,
                      ),
                  ],
                ),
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
              const SizedBox(height: 8),
              if (single) ...[
                Text(doses.single.name, style: type(22, w: FontWeight.w800)),
                if (doses.single.note.isNotEmpty) Text(doses.single.note),
              ] else ...[
                Text('약 ${doses.length}개', style: type(22, w: FontWeight.w800)),
                for (final (group, list) in groups)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      groupLine(group, [for (final dose in list) dose.name]),
                      style: type(19, c: YaksonColor.body),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              YaksonButton(
                single ? '먹었어요' : '모두 먹었어요',
                subtitle: '코인 ${BoogiState.dosePay}개',
                minHeight: 64,
                size: 20,
                onPressed: () => Navigator.pop(context, _Answer.taken),
              ),
              const SizedBox(height: 8),
              YaksonButton(
                '사진 찍고 먹었어요',
                subtitle: '약 사진으로 인증하면 코인 ${BoogiState.photoPay}개',
                minHeight: 64,
                size: 20,
                background: YaksonColor.boogi,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, _Answer.photo),
              ),
              if (!single) ...[
                const SizedBox(height: 8),
                YaksonButton(
                  '일부만 먹었어요',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () => Navigator.pop(context, _Answer.some),
                ),
              ],
              const SizedBox(height: 8),
              YaksonButton(
                '기억이 안 나요',
                minHeight: 56,
                size: 18,
                background: YaksonColor.warningSubtle,
                foreground: YaksonColor.warningText,
                onPressed: () => Navigator.pop(context, _Answer.unsure),
              ),
              // In the list, not pinned under it: with large words a pinned
              // button sat over the half-scrolled one above and the two
              // labels ran together.
              const SizedBox(height: 8),
              YaksonButton(
                '아직 안 먹었어요',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, _Answer.notYet),
              ),
            ],
          ),
        ),
      );
    } finally {
      _dialogOpen = false;
    }
    if (!mounted || answer == null) return;
    switch (answer) {
      case _Answer.some:
        final picked = await _pickSome(doses);
        if (picked == null || picked.isEmpty || !mounted) return;
        await _apply(picked, _Answer.taken, via: via);
      case _Answer.photo:
        final Uint8List? photo;
        try {
          photo = await _pickProof();
        } on Object {
          if (mounted) _notice('사진을 열 수 없어요. 카메라 권한을 확인해 주세요.');
          return;
        }
        if (!mounted) return;
        if (photo == null) {
          _notice('사진을 찍지 않았어요. 다시 눌러서 기록해 주세요.');
          return;
        }
        await _apply(doses, _Answer.taken, via: via, proof: photo);
      case _:
        await _apply(doses, answer, via: via);
    }
  }

  /// Lets the person tick the medicines they took out of [doses].
  Future<List<Dose>?> _pickSome(List<Dose> doses) {
    final picked = <String>{};
    return showDialog<List<Dose>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          scrollable: true,
          title: const Text('먹은 약을 골라 주세요'),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (group, list) in groupBy<Dose>(
                doses,
                _book.groupOf,
              )) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(group.label, style: type(19, w: FontWeight.w800)),
                ),
                for (final dose in list)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: picked.contains(dose.key),
                    onChanged: (on) => update(
                      () => on == true
                          ? picked.add(dose.key)
                          : picked.remove(dose.key),
                    ),
                    title: Text(dose.name, style: type(19)),
                  ),
              ],
            ],
          ),
          actions: [
            _dialogCancel(context),
            YaksonButton(
              '고른 약 먹었어요',
              minHeight: 56,
              size: 18,
              onPressed: picked.isEmpty
                  ? null
                  : () => Navigator.pop(context, [
                      for (final dose in doses)
                        if (picked.contains(dose.key)) dose,
                    ]),
            ),
          ],
        ),
      ),
    );
  }

  /// A small photo of the medicine in hand, as proof for the coins.
  Future<Uint8List?> _pickProof() async {
    final pick = widget.pickImage;
    if (pick != null) return pick(ImageSource.camera);
    _awayForTask = true;
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 720,
      maxHeight: 720,
      imageQuality: 60,
    );
    return file?.readAsBytes();
  }

  /// Saves one answer about [doses] (all due at the same time) and lets
  /// 부기 respond. A time of day pays coins once, more with a [proof] photo.
  Future<void> _apply(
    List<Dose> doses,
    _Answer choice, {
    String via = 'app',
    Uint8List? proof,
  }) async {
    final now = widget.now();
    final words = _doseWords(doses);
    switch (choice) {
      case _Answer.notYet || _Answer.some || _Answer.photo:
        _say(
          BoogiLine(BoogiArt.hello.asset, '괜찮아요. 물과 함께 드시고 "약 먹었어요"를 눌러 주세요.'),
        );
      case _Answer.taken:
        var book = _book;
        for (final dose in doses) {
          book = book.record(dose.key, now, via: via, proof: proof != null);
        }
        if (identical(book, _book)) {
          _notice('이미 기록했거나 기록 가능 시간이 지났어요.');
          return;
        }
        var boogi = _boogi.rewardDose(
          slotKey(doses.first.due),
          now,
          photo: proof != null,
        );
        final tally = book.tally(now, now);
        final allDone = tally.total > 0 && tally.taken == tally.total;
        if (allDone) boogi = boogi.claim(Mission.allDoses, now);
        final gained = boogi.coins - _boogi.coins;
        final up = _boogi.levelUp(
          boogi,
          lead: doses.length == 1 ? '${doses.single.name} 기록 완료, ' : '',
        );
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
        if (proof != null) {
          try {
            await _proofs.write(doses.first.due, proof);
            final photos = await _proofs.on(now);
            if (mounted) setState(() => _proofPhotos = photos);
            _photosPending = true;
            unawaited(_syncWatch(force: true));
          } on Object {
            // The record and the coins are saved; the photo is a bonus.
          }
        }
        if (!mounted) return;
        _say(
          up != null
              ? BoogiLine(BoogiArt.hero.asset, up)
              : BoogiLine(
                  allDone ? BoogiArt.love.asset : BoogiArt.cheer.asset,
                  '${proof != null ? '사진 인증 고마워요! ' : ''}'
                  '$words 잘 드셨어요! '
                  '${gained > 0 ? '코인 $gained개를 받았어요. ' : ''}'
                  '${allDone ? '오늘 약을 모두 드셨어요!' : ''}',
                ),
        );
      case _Answer.unsure:
        var book = _book;
        for (final dose in doses) {
          book = book.markUnsure(dose.key, now);
        }
        if (identical(book, _book)) {
          _notice('이미 기록했거나 기록 가능 시간이 지났어요.');
          return;
        }
        if (!await _saveBook(book) || !mounted) return;
        unawaited(
          _alertFamily(CareAlert.unsure, detail: clockText(doses.first.due)),
        );
        await _unsureAdvice(words);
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
    if (day.outing) boogi = boogi.claim(Mission.outing, now);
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
        onDo: _openToday,
      ),
      Mission.attendance: (progress: '앱을 열면 저절로 받아요', action: null, onDo: null),
      Mission.pet: (
        progress:
            '오늘 ${_boogi.on(now).affection}/${BoogiState.affectionLimit}번 · '
            '첫 화면에서 쓰다듬어요',
        action: '부기에게 가기',
        onDo: _backToBoogi,
      ),
      Mission.feed: (
        progress:
            '오늘 ${_boogi.on(now).meals}/${BoogiState.mealLimit}번 · '
            '첫 화면에서 밥 줘요',
        action: '부기에게 가기',
        onDo: _backToBoogi,
      ),
      Mission.health: (
        progress: '물·걷기·혈압 중 하나만 적어도 돼요',
        action: '건강 기록하러 가기',
        onDo: () {
          _backToBoogi();
          setState(() => _tab = 2);
        },
      ),
      Mission.walk: (
        progress: '오늘 ${day.walk}/30분',
        action: '10분 걸었어요',
        onDo: () => _addHealth(
          (day) => day.copyWith(walk: day.walk + 10),
          (day) => '잘하셨어요! 오늘 ${day.walk}분 걸었어요.',
        ),
      ),
      Mission.outing: !_outing.on
          ? (
              progress: '위치 확인을 켜면 다녀왔는지 부기가 알아서 봐요',
              action: '위치 확인 켜기',
              onDo: _turnOutingOn,
            )
          : (
              progress: _outing.doneOn(now)
                  ? '다녀오셨어요'
                  : switch (_outing.endsAt(now)) {
                      final DateTime end when end.isAfter(now) =>
                        '처음 본 곳에서 200m 넘게 · ${clockText(end)}까지',
                      final DateTime _ => '오늘 확인 시간이 지났어요. 내일 또 해요',
                      null => '앱을 열면 지금 계신 곳을 기억해요',
                    },
              action: _outing.doneOn(now) ? null : '지금 확인하기',
              onDo: _outing.doneOn(now) ? null : () => _checkOuting(ask: true),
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

  Listen? get _listener => _earHears
      ? _hearNext
      : widget.listen ?? (kIsWeb ? null : (_device ??= DeviceListener()).call);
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

  /// Whether "부기야" is listened for now: on the home screen, or in the
  /// background while the notification keeps the microphone.
  bool get _earReady {
    if (!_loaded || !mounted || !_boogi.ear || _speaking || _awayForTask) {
      return false;
    }
    if (!_resumed) return false;
    return !_family &&
        _tab == 0 &&
        !_dialogOpen &&
        ModalRoute.of(context)?.isCurrent != false;
  }

  /// Listens again after [wait] while "부기야" listening is on.
  void _earNext([Duration wait = const Duration(milliseconds: 700)]) {
    _earTimer?.cancel();
    // Where the phone listens by itself, the speech recognizer (which
    // beeps each time) is not used over and over.
    if (!mounted || !_boogi.ear || _listener == null || _earKeeper.hears) {
      return;
    }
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
    // Once the microphone is allowed, listening can go on in the background.
    if (_resumed) unawaited(_keepEar());
    final request = heard == null ? null : afterWakeWord(heard);
    if (request != null && _boogi.ear) {
      if (request.isEmpty) {
        await _answerCall();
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

  static const _here = '네, 부기예요!';

  /// 부기 answers its name, then hears the request: with the words shown on
  /// the screen, or straight away when the app is in the background.
  Future<void> _answerCall() async {
    _say(BoogiLine(BoogiArt.hello.asset, _here), aloud: false);
    await _speak(_here);
    if (!mounted) return;
    if (_resumed) return _voice();
    if (_earKeeper.hears) {
      _askUntil = DateTime.now().add(const Duration(seconds: 10));
      return;
    }
    final listen = _listener;
    if (listen == null) return;
    setState(() => _earListening = true);
    String? heard;
    try {
      heard = await listen((_) {});
    } on Object {
      heard = null;
    }
    if (!mounted) return;
    setState(() => _earListening = false);
    if (heard == null || heard.trim().isEmpty) return;
    await _command(afterWakeWord(heard) ?? heard);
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
    // 부기 answers on its stage, where the words can be read.
    if (_tab != 0 && !_family) setState(() => _tab = 0);
    await _command(heard);
  }

  /// 부기야's short memory of the conversation, forgotten after 10 quiet
  /// minutes.
  final _assistTurns = <ChatTurn>[];
  DateTime? _assistAt;
  bool _assistAsked = false;

  /// 부기 AI's reading of a request, like an assistant's, or null to go by
  /// keywords: when the person has not agreed to 부기 AI or it cannot
  /// answer now. Agreement is asked for only when the keywords did not
  /// understand ([ask]), once a session.
  Future<Assist?> _understand(String heard, {required bool ask}) async {
    final ready =
        _settings.hasAi ||
        _settings.aiAgreed && _settings.participant.isNotEmpty;
    if (!ready) {
      if (!ask || _assistAsked) return null;
      _assistAsked = true;
      if (!await _needAi('부기야 AI 비서') || !mounted) return null;
    }
    final now = widget.now();
    if (_assistAt case final DateTime at
        when now.difference(at) > const Duration(minutes: 10)) {
      _assistTurns.clear();
    }
    _assistAt = now;
    final thinking = BoogiLine(BoogiArt.teacher.asset, '음, 생각하고 있어요...');
    _say(thinking, aloud: false);
    try {
      final assist = await _ai
          .assist([
            ..._assistTurns,
            (fromUser: true, text: heard),
          ], today: _todayInfo())
          .timeout(const Duration(seconds: 25));
      _assistTurns
        ..add((fromUser: true, text: heard))
        ..add((fromUser: false, text: assist.reply));
      if (_assistTurns.length > 6) {
        _assistTurns.removeRange(0, _assistTurns.length - 6);
      }
      return assist;
    } on Object {
      return null;
    } finally {
      if (mounted && identical(_event, thinking)) {
        setState(() => _event = null);
      }
    }
  }

  Future<void> _command(String heard) async {
    var action = parseVoice(heard);
    String? reply;
    var amount = voiceAmount(heard, action);
    // Clear requests are done at once: an emergency is never left waiting
    // on the network, and "약 먹었어", "물 먹었어", "걷고 있어" count
    // right away. 부기 AI reads the rest.
    final plain = switch (action) {
      VoiceCommand.emergency ||
      VoiceCommand.water ||
      VoiceCommand.walk ||
      VoiceCommand.unsure ||
      VoiceCommand.notYet => true,
      VoiceCommand.taken => heard.contains('약'),
      _ => false,
    };
    if (!plain) {
      if (await _understand(heard, ask: action == VoiceCommand.chat)
          case final Assist assist) {
        action = VoiceCommand.values.asNameMap()[assist.action] ?? action;
        reply = assist.reply.isEmpty ? null : assist.reply;
        amount = assist.amount ?? amount;
      }
      if (!mounted) return;
    }
    // From the background, what needs the screen waits for the app to be
    // opened; doses, water and walks are counted right away.
    if (!_resumed &&
        switch (action) {
          VoiceCommand.today ||
          VoiceCommand.coins ||
          VoiceCommand.scan ||
          VoiceCommand.unwell ||
          VoiceCommand.callGuardian => true,
          _ => false,
        }) {
      _onReturn = () => _command(heard);
      _say(BoogiLine(BoogiArt.hello.asset, '알겠어요. 휴대폰에서 부기를 열면 바로 해 드릴게요.'));
      return;
    }
    final now = widget.now();
    final due = _recordable(now);
    final group = due
        .where((dose) => dose.due == due.firstOrNull?.due)
        .toList();
    switch (action) {
      case VoiceCommand.taken || VoiceCommand.unsure when group.isEmpty:
        _say(
          BoogiLine(
            BoogiArt.teacher.asset,
            '지금 기록할 약이 없어요. 약 시간 한 시간 전부터 두 시간 뒤까지 기록할 수 있어요.',
          ),
        );
      // Said aloud, it counts for all the medicines of that time; 부기
      // names them back.
      case VoiceCommand.taken:
        await _apply(group, _Answer.taken, via: 'voice');
      case VoiceCommand.unsure:
        await _apply(group, _Answer.unsure, via: 'voice');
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
      case VoiceCommand.today:
        _say(BoogiLine(BoogiArt.teacher.asset, '오늘 드실 약을 보여 드릴게요.'));
        await _openToday();
      case VoiceCommand.coins:
        _say(
          BoogiLine(
            BoogiArt.proud.asset,
            '코인 ${_boogi.coins}개예요. 오늘의 퀘스트와 순위를 보여 드릴게요.',
          ),
        );
        await _openCoins();
      case VoiceCommand.emergency:
        unawaited(
          _alertFamily(
            CareAlert.pain,
            detail: heard.trim().characters.take(30).toString(),
          ),
        );
        if (!_resumed) {
          _onReturn = () => _offer119(heard);
          _say(
            BoogiLine(
              BoogiArt.confused.asset,
              '가족에게 알렸어요. 위급하면 바로 119에 전화하세요.',
            ),
          );
          return;
        }
        await _offer119(heard);
      case VoiceCommand.unwell:
        await _checkSymptoms();
      case VoiceCommand.callGuardian:
        _guardianAction();
      case VoiceCommand.water:
        final cups = (amount ?? 1).clamp(1, 6);
        final said = const ['한', '두', '세', '네', '다섯', '여섯'][cups - 1];
        await _addHealth(
          (day) => day.copyWith(water: min(day.water + cups, 20)),
          (day) => '물 $said 잔 기록했어요. 오늘 ${day.water}컵이에요.',
        );
      // Without minutes, a walk counts as the quest's 10 minutes.
      case VoiceCommand.walk:
        final minutes = (amount != null && amount > 0 ? amount : 10).clamp(
          1,
          300,
        );
        await _addHealth(
          (day) => day.copyWith(walk: min(day.walk + minutes, 300)),
          (day) => '잘하셨어요! 오늘 ${day.walk}분 걸었어요.',
        );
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
        if (reply != null) {
          _say(BoogiLine(BoogiArt.hello.asset, reply));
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

  /// Asks whether to call 119, after hearing [heard].
  Future<void> _offer119(String heard) async {
    unawaited(_speak('119에 전화할까요?'));
    if (await _ask(
          '119에 전화할까요?',
          '"$heard"라고 들었어요. 위급하면 바로 119에 전화하세요.',
          '119 전화',
        ) &&
        mounted) {
      await _call(_emergencyNumber);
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
      '부기 레벨: ${_boogi.level} (${_boogi.title}), 코인: ${_boogi.coins}',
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
    final choice = await showModalBottomSheet<Object>(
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
              const SizedBox(height: 8),
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: () => Navigator.pop(context, 'manual'),
                child: Text(
                  '사진 없이 직접 입력하기',
                  style: type(18, c: YaksonColor.brandStrong),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'manual') return _editMedicine();
    if (choice is! ImageSource) return;
    final source = choice;
    if (!await _needAi('약 봉지·처방전 사진 읽기') || !mounted) return;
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
      book = book.saveMedicine(
        (
          name: item.name,
          note: item.note,
          times: [
            for (final minute in item.minutes) (id: null, minute: minute),
          ],
          refill: item.days == null ? null : calendarDay(now, item.days!),
        ),
        now,
        group: item.group,
      );
    }
    if (!await _saveBook(book) || !mounted) return;
    unawaited(
      _keepEnvelope(image, [for (final item in chosen) item.name], now),
    );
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

  static const _voiceSample = '안녕하세요! 저는 부기예요. 드시는 약을 등록하면 시간마다 알려 드릴게요.';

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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('녹음한 부기 목소리', style: type(22, w: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          '인사·칭찬·약 안내처럼 자주 하는 말은 미리 녹음한 부기 목소리로 '
                          '들려 드려요. 키도 인터넷도 필요 없어요. 누르면 바로 들어 볼 수 '
                          '있어요.',
                          style: type(17, c: YaksonColor.secondary),
                        ),
                        const SizedBox(height: 12),
                        for (final pack in PackVoice.values)
                          choice(
                            title: pack.label,
                            subtitle: pack.hint,
                            selected: voice.pack == pack,
                            onTap: () =>
                                save(_settings.copyWith(voicePack: pack.name)),
                          ),
                        choice(
                          title: '녹음 목소리 쓰지 않기',
                          subtitle: '모든 말을 아래에서 고른 목소리로 읽어요',
                          selected: voice.pack == null,
                          onTap: () =>
                              save(_settings.copyWith(voicePack: 'off')),
                        ),
                      ],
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
              onTextSize: (size) async {
                await _pickTextSize(size);
                if (context.mounted) refresh(() {});
              },
              onGuardian: () async {
                await _editGuardian();
                if (context.mounted) refresh(() {});
              },
              onName: () async {
                await _editName();
                if (context.mounted) refresh(() {});
              },
              onShare: () async {
                await _toggleShare();
                if (context.mounted) refresh(() {});
              },
              onCare: () async {
                await (_settings.shareCare
                    ? _stopCare()
                    : _askCare(again: true));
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
              onOuting: (on) async {
                if (on) {
                  await _turnOutingOn();
                } else {
                  await _turnOutingOff();
                }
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
                await _keepEar();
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
              onRanking: (on) async {
                if (on) {
                  await _joinRanking();
                } else {
                  await _leaveRanking();
                }
                if (context.mounted) refresh(() {});
              },
              onLabJoin: () async {
                await _joinLab();
                if (context.mounted) refresh(() {});
              },
              onLabProfile: () async {
                await _editLabProfile();
                if (context.mounted) refresh(() {});
              },
              onLabSurvey: (end) async {
                await _labSurvey(end: end);
                if (context.mounted) refresh(() {});
              },
              onLabSend: () async {
                await _syncLab(report: true);
                if (context.mounted) refresh(() {});
              },
              onLabLeave: () async {
                await _leaveLab();
                if (context.mounted) refresh(() {});
              },
            ),
          ),
        ),
      ),
    ),
  );

  Widget _settingsList({
    required ValueChanged<TextSize> onTextSize,
    required VoidCallback onGuardian,
    required VoidCallback onName,
    required VoidCallback onShare,
    required VoidCallback onCare,
    required ValueChanged<bool> onVoice,
    required ValueChanged<bool> onCall,
    required ValueChanged<bool> onOuting,
    required ValueChanged<bool> onWake,
    required ValueChanged<bool> onEar,
    required ValueChanged<bool> onWeather,
    required VoidCallback onDistrict,
    required VoidCallback onAiKey,
    required VoidCallback onClearAi,
    required VoidCallback onStopAi,
    required ValueChanged<bool> onRanking,
    required VoidCallback onLabJoin,
    required VoidCallback onLabProfile,
    required ValueChanged<bool> onLabSurvey,
    required VoidCallback onLabSend,
    required VoidCallback onLabLeave,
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
            Text('글씨 크기', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(
              _settings.textSize.isEmpty
                  ? '지금은 휴대폰 글씨 크기를 따라가요. 글씨가 겹쳐 보이면 '
                        '한 단계 작게 골라 주세요.'
                  : '글씨가 겹쳐 보이면 한 단계 작게 골라 주세요.',
              style: type(18, c: YaksonColor.secondary, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextSizeChoices(
              selected:
                  TextSize.byName(_settings.textSize) ??
                  TextSize.nearest(_phoneText),
              onPick: onTextSize,
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('연결한 가족 (1:1)', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 6),
            Text(switch (_guardian) {
              null => '아직 연결한 가족이 없어요.',
              final family when family.name.isNotEmpty =>
                '${family.label} ${family.name} · 번호 등록됨',
              final family => '${family.label} · 번호 등록됨',
            }, style: type(18, c: YaksonColor.secondary)),
            const SizedBox(height: 12),
            YaksonButton(
              _guardian == null ? '가족 연결하기' : '연결한 가족 바꾸기',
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
            const SizedBox(height: 10),
            Text(
              !_settings.shareMember
                  ? '운영 기관에 보내지 않아요(이 휴대폰에만 있어요).'
                  : _settings.shareCare
                  ? '운영 기관에 이름·코인·연결한 가족과 약 챙김 기록'
                        '(약 드신 기록·부기 전화·사진)을 보내고 있어요.'
                  : '운영 기관에 이름·코인·연결한 가족을 보내고 있어요. '
                        '약 챙김 기록과 사진은 보내지 않아요.',
              style: type(17, c: YaksonColor.secondary, height: 1.4),
            ),
            if (_settings.shareMember) ...[
              const SizedBox(height: 8),
              YaksonButton(
                _settings.shareCare ? '약 챙김 기록은 그만 보내기' : '약 챙김 기록도 보내기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: onCare,
              ),
            ],
            const SizedBox(height: 8),
            YaksonButton(
              _settings.shareMember ? '운영 기관에 그만 보내기' : '운영 기관에 보내기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: onShare,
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
              subtitle: ValueListenableBuilder(
                valueListenable: _earNote,
                builder: (context, note, _) => Text(
                  [
                    '부르면 "네, 부기예요!" 하고 대답해요. "물 먹었어", "걷고 있어", '
                        '"약 먹었어"처럼 말하면 미션과 약이 바로 기록돼요.',
                    if (_earKeeper.hears)
                      '안드로이드는 빅스비처럼 휴대폰 안에서 띠링 소리 없이 듣고(소리를 밖으로 '
                          '보내지 않아요), 화면을 끄거나 앱을 닫아도 알림 줄에 "부기가 듣고 있어요"가 '
                          '뜨고 계속 들어요. 배터리를 조금 더 써요.',
                    ?note,
                  ].join(' '),
                  style: type(17, c: YaksonColor.secondary),
                ),
              ),
              value: _boogi.ear,
              onChanged: onEar,
            ),
            // The speech model waits for Wi-Fi, or did not come whole.
            ValueListenableBuilder(
              valueListenable: _earNote,
              builder: (context, _, _) =>
                  _boogi.ear &&
                      (_earStart == EarStart.wifi || _earState == 'failed')
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: YaksonButton(
                        '부기 귀 지금 받기 (데이터 약 75MB)',
                        minHeight: 56,
                        size: 18,
                        background: YaksonColor.neutral,
                        foreground: YaksonColor.primary,
                        onPressed: () => unawaited(_keepEar(useData: true)),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            if (_earKeeper.hears)
              Padding(
                padding: const EdgeInsets.only(bottom: 8, right: 12),
                child: YaksonButton(
                  '부기 귀 점검',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () => unawaited(_checkEar()),
                ),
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
                _boogi.call
                    ? '약 먹을 시간에 앱이 꺼져 있어도 부기가 전화처럼 울려요. '
                          '전화가 번거로우면 끄세요. 조용한 알림으로 바뀌어요.'
                    : '지금은 조용한 알림으로 알려 드려요. 켜면 부기가 전화처럼 울려요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _boogi.call,
              onChanged: onCall,
            ),
            Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 8),
              child: YaksonButton(
                '부기 준비하기 (권한 확인)',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () async {
                  if (await _phoneSetup.state() != null) {
                    return _prepare(again: true);
                  }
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
        padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: 64,
          title: Text('바깥 나들이 퀘스트', style: type(20, w: FontWeight.w800)),
          subtitle: Text(
            '앱을 열 때 휴대폰 위치를 잠깐 봐서, 10시간 안에 200m 넘게 '
            '다녀오시면 코인을 드려요. 위치는 이 휴대폰에만 오늘 하루 둬요.',
            style: type(17, c: YaksonColor.secondary),
          ),
          value: _outing.on,
          onChanged: onOuting,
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
      _labCard(
        onJoin: onLabJoin,
        onProfile: onLabProfile,
        onSurvey: onLabSurvey,
        onSend: onLabSend,
        onLeave: onLabLeave,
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
                '성함·포인트·레벨이 올라가요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              value: _settings.ranking,
              onChanged: onRanking,
            ),
            Text(
              _name.trim().isEmpty
                  ? '순위표에 나올 성함이 아직 없어요. 성함을 적으면 그 이름으로 나와요.'
                  : '순위표에 "${_name.trim()}"(으)로 나와요.',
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
              _name.trim().isEmpty ? '성함 적기' : '성함 바꾸기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.boogiSubtle,
              foreground: YaksonColor.boogiText,
              onPressed: onName,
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

  /// Taking part in the research: how far along, when records last went,
  /// and what is still to answer.
  Widget _labCard({
    required VoidCallback onJoin,
    required VoidCallback onProfile,
    required ValueChanged<bool> onSurvey,
    required VoidCallback onSend,
    required VoidCallback onLeave,
  }) {
    final lab = _lab;
    final now = widget.now();
    final sent = lab.sentAt;
    final day = lab.dayOf(now);
    return CardSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('리빙랩 연구 참여', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 6),
          if (!lab.taking) ...[
            Text(
              '부기와 함께 약을 잘 챙겨 드시는지 알아보는 연구예요. '
              '동의하면 약 먹은 기록이 연구 서버로 저절로 가요. 이름은 가지 않아요.',
              style: type(18, c: YaksonColor.secondary, height: 1.4),
            ),
            const SizedBox(height: 12),
            YaksonButton('연구 참여하기', minHeight: 56, size: 18, onPressed: onJoin),
          ] else ...[
            Text(
              '참여 중 · $day일째',
              style: type(20, w: FontWeight.w800, c: YaksonColor.brandStrong),
            ),
            const SizedBox(height: 4),
            Text(
              '참여 코드 ${_settings.participant}',
              style: type(18, w: FontWeight.w700),
            ),
            Text(
              sent == null
                  ? '아직 보내지 못했어요. 인터넷이 되면 저절로 보내요.'
                  : '마지막으로 보낸 때: ${sent.month}월 ${sent.day}일 ${clockText(sent)}',
              style: type(17, c: YaksonColor.secondary),
            ),
            if (!lab.described || lab.pre == null) ...[
              const SizedBox(height: 8),
              Text(
                !lab.described ? '참여 정보를 입력해 주세요.' : '시작 설문을 해 주세요.',
                style: type(18, w: FontWeight.w700, c: YaksonColor.dangerText),
              ),
            ] else if (lab.endDue(now)) ...[
              const SizedBox(height: 8),
              Text(
                '4주가 지났어요. 끝 설문을 해 주세요.',
                style: type(18, w: FontWeight.w700, c: YaksonColor.dangerText),
              ),
            ],
            const SizedBox(height: 12),
            YaksonButton(
              lab.described ? '참여 정보 고치기' : '참여 정보 입력',
              minHeight: 56,
              size: 18,
              background: YaksonColor.boogiSubtle,
              foreground: YaksonColor.boogiText,
              onPressed: onProfile,
            ),
            const SizedBox(height: 8),
            if (lab.pre == null)
              YaksonButton(
                '시작 설문 하기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.boogiSubtle,
                foreground: YaksonColor.boogiText,
                onPressed: () => onSurvey(false),
              )
            else
              YaksonButton(
                lab.post == null ? '끝 설문 하기' : '끝 설문 고치기',
                subtitle: lab.post == null && !lab.endDue(now)
                    ? '참여 4주가 지나면 해 주세요'
                    : null,
                minHeight: 56,
                size: 18,
                background: YaksonColor.boogiSubtle,
                foreground: YaksonColor.boogiText,
                onPressed: () => onSurvey(true),
              ),
            const SizedBox(height: 8),
            YaksonButton(
              '지금 보내기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              onPressed: onSend,
            ),
            const SizedBox(height: 8),
            YaksonButton(
              '연구 참여 그만하기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.surface,
              foreground: YaksonColor.dangerText,
              onPressed: onLeave,
            ),
          ],
        ],
      ),
    );
  }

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
      // Three or more medicines are told by kind, so the bubble stays short.
      final names = _doseWords(
        due.where((dose) => dose.due == due.first.due).toList(),
      );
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
    final homeLine = switch ((_homeLine(now, today, upcoming), _greeting)) {
      // With medicine to take, only the coins are mentioned, so the
      // medicine line stays big enough to read.
      (final line, final String hello) when _recentEvent(now) == null =>
        BoogiLine(
          line.art,
          _recordable(now).isEmpty
              ? '$hello ${line.text}'
              : '출석 코인 ${Mission.attendance.coins}개를 드렸어요. ${line.text}',
        ),
      (final line, _) => line,
    };
    final roomLine = _roomLine(now);

    final stage = !_family && _tab == 0;
    return PopScope(
      // The phone's back key leaves the family screen for 부기's stage
      // instead of closing the app.
      canPop: !_family,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _family) _leaveFamily();
      },
      child: Scaffold(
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
                      // The family screen opens only from five quick taps on
                      // the coins, so the senior's screens carry no button
                      // to it. Inside, this leads back to 부기's stage.
                      if (_family)
                        TextButton(
                          style: TextButton.styleFrom(
                            minimumSize: const Size(56, 56),
                          ),
                          onPressed: _leaveFamily,
                          child: Text(
                            '어르신 화면',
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
                        proofs: _proofPhotos,
                        family: _guardian,
                        onFamily: _editGuardian,
                      )
                    : switch (_tab) {
                        0 => _home(now, upcoming, homeLine),
                        1 => BoogiRoom(
                          now: now,
                          state: _boogi,
                          line: roomLine,
                          onVoice: _boogi.voice
                              ? () => _speak(roomLine.text)
                              : null,
                          steps: _missionSteps(now),
                          onTalk: _talk,
                          onShop: _openShop,
                          onRanking: _openRanking,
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
                          onAdd: _scan,
                          onEdit: _editMedicine,
                          onStop: _stopMedicine,
                          onSettings: _openSettings,
                          caution: _book.medicines.any((item) => item.active)
                              ? CautionCard(
                                  cautions: checkInteractions(_book.medicines),
                                  onAskAi: _askAiAboutMedicines,
                                )
                              : null,
                          extra: [
                            VisitCard(
                              now: now,
                              visits: _book.upcomingVisits(now),
                              hint: visitHint(_book, now),
                              onAdd: _editVisit,
                              onEdit: _editVisit,
                            ),
                          ],
                        ),
                      },
              ),
            ],
          ),
        ),
        bottomNavigationBar: _family || stage ? null : _navigation(),
      ),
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
