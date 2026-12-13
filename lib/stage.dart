import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'tokens.dart';
import 'weather.dart';

/// A place 부기 can stand in: a background cut, unchanged, from 부산시's
/// 「부기 구군 응용동작」.
class StageScene {
  const StageScene(
    this.file,
    this.name, {
    this.align = Alignment.bottomLeft,
    this.night = false,
  });

  final String file;
  final String name;

  /// Which part of the picture stays on screen on a tall phone.
  final Alignment align;

  /// The picture is already a night scene, so no night sky goes over it.
  final bool night;

  String get asset => 'assets/scenes/$file.webp';
}

const stageScenes = [
  StageScene('nampo', '남포동 골목'),
  StageScene('jeonpo', '전포 카페거리'),
  StageScene('songdo', '송도 바다'),
  StageScene('gijang', '기장 바닷가 성당', align: Alignment.bottomCenter),
  StageScene('yeongdo', '영도 바다 열차', align: Alignment.bottomCenter),
  StageScene('buk', '구포 국수', align: Alignment.bottomCenter),
  StageScene('geumjeong', '금정산성', align: Alignment.bottomCenter),
  StageScene('dongnae', '동래 옛길', align: Alignment.bottomCenter),
  StageScene('yeonje', '연제 운동장', align: Alignment.bottomCenter),
  StageScene('donggu', '동구 바다 노을', align: Alignment.bottomCenter),
  StageScene('saha', '다대포 분수', align: Alignment.bottomCenter, night: true),
];

/// The sky at this hour: a tint over the picture, and whether stars show.
enum SkyPhase {
  dawn('새벽', [Color(0x66FFB38A), Color(0x22FFD6A5), Color(0x00000000)]),
  day('낮', [Color(0x00000000), Color(0x00000000), Color(0x00000000)]),
  evening('저녁 노을', [Color(0x88FF7A45), Color(0x55FF9E7A), Color(0x00000000)]),
  night('밤', [Color(0xCC0B1846), Color(0x882B1B4F), Color(0x00000000)]);

  const SkyPhase(this.label, this.colors);

  final String label;
  final List<Color> colors;

  static SkyPhase at(DateTime time) {
    final minute = time.hour * 60 + time.minute;
    if (minute < 5 * 60 || minute >= 19 * 60 + 30) return night;
    if (minute < 7 * 60) return dawn;
    if (minute >= 17 * 60 + 30) return evening;
    return day;
  }
}

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// Whole-picture poses and how tall each draws, so 부기 keeps one size while
/// the pictures switch. The pictures themselves are never changed.
const _poseScale = {
  'base': .82,
  'hello': .96,
  'love': .98,
  'good': .96,
  'proud': .94,
  'confused': .96,
  'cheer': .86,
  'dizzy': .74,
  'tired': .64,
  'hero': .88,
  'teacher': .9,
};

/// Pictures in assets/boogi/dress/ have room above (for hats) and at the
/// sides: 20% of the pose's height on top and 10% of its width each side.
const _dressPadTop = .2;

/// The strip at the bottom of the stage where the bowl and the place sign
/// stand, in front of 부기, so 부기's feet never cover them.
const _front = 48.0;

/// Things 부기 says on its own when nothing else is going on.
const _idleLines = [
  '물 한 잔 드셨어요? 저도 한 모금!',
  '저를 옆으로 살살 쓰다듬어 주세요.',
  '제 배를 세 번 톡톡 누르면 춤을 춰요.',
  '바닥을 누르면 그쪽으로 걸어가요.',
  '"부기야"를 누르고 말씀해 보세요.',
];

/// Late at night 부기 stays up with the person instead of going to bed.
const _nightLines = [
  '늦게까지 계시네요. 부기가 옆에 있을게요.',
  '잠이 안 오세요? 부기랑 조금 더 놀아요!',
  '따뜻한 물 한 잔 어떠세요? 저도 한 모금!',
  '제 배를 세 번 톡톡 누르면 춤을 춰요.',
  '심심하면 "부기야"를 누르고 말씀해 보세요.',
  '밤하늘에 별이 반짝반짝, 예쁘네요.',
];

/// The home screen: 부기 stands in a 부산 street, talks in a speech bubble
/// and reacts to touch. Small buttons sit at the bottom.
class BoogiStage extends StatefulWidget {
  const BoogiStage({
    super.key,
    required this.height,
    required this.now,
    required this.boogi,
    required this.line,
    required this.onVoice,
    required this.onToday,
    required this.onTab,
    required this.onPet,
    required this.onFeed,
    required this.onCoins,
    this.next,
    this.onRecord,
    this.onScan,
    this.onScene,
    this.listening = false,
    this.speak,
    this.talking,
    this.weather,
    this.onWeather,
    this.onClockTaps,
    this.onCoinTaps,
  });

  final double height;
  final DateTime now;
  final BoogiState boogi;

  /// What 부기 has to tell: due doses, praise, the next dose.
  final BoogiLine line;

  /// The next dose, such as "다음 약 8:30".
  final String? next;

  /// Records the doses that are due now, or null when none are.
  final VoidCallback? onRecord;
  final VoidCallback onVoice;
  final VoidCallback onToday;
  final ValueChanged<int> onTab;

  /// 부기 was petted: stroked, patted on the head or body, or hugged.
  final VoidCallback onPet;

  /// The coins were tapped: today's quests and the ranking.
  final VoidCallback onCoins;

  /// Feeds 부기; false when it cannot eat now.
  final bool Function() onFeed;

  /// Reads a line aloud. [repeat] is set for a line 부기 says again on its
  /// own (the line it comes back to, a dose that is still due): that one is
  /// not read again soon after it was.
  final void Function(String text, {bool repeat})? speak;

  /// Whether 부기 is talking now, so it does not start a new line over it.
  final bool Function()? talking;

  /// Opens the camera to register medicines from a medicine bag or
  /// prescription. Shown as a big button while no medicine is registered.
  final VoidCallback? onScan;

  /// Saves the place 부기 stands in.
  final ValueChanged<int>? onScene;

  /// The phone is listening for "부기야".
  final bool listening;

  /// Today's weather: rain or snow falls on the stage, and the clock row
  /// shows it. Tapping it has 부기 read the weather.
  final Weather? weather;
  final VoidCallback? onWeather;

  /// The clock was tapped ten times quickly: a way into the settings for
  /// the family or a helper, without a button the person may press by
  /// mistake.
  final VoidCallback? onClockTaps;

  /// The coins were tapped five times in a row: the family's screen. With
  /// it set, one tap waits a moment before opening the coins.
  final VoidCallback? onCoinTaps;

  @override
  State<BoogiStage> createState() => _BoogiStageState();
}

class _Fx {
  _Fx(this.kind, this.at, this.dx, this.motion);

  final String kind;
  final Offset at;
  final double dx;
  final AnimationController motion;
}

class _BoogiStageState extends State<BoogiStage> with TickerProviderStateMixin {
  final _random = math.Random();
  late final _breathe = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  late final _talk = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final _hop = AnimationController(vsync: this);
  late final _squash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  late final _wobble = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  late final _walk = AnimationController(vsync: this);
  late final _sky = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 60),
  );
  late final _gull = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  double _hopHeight = 0;
  double _walkFrom = 0;
  double _walkTo = 0;
  double _tilt = 0;
  double _gullTop = .15;
  double _width = 300;
  double _figure = 300;
  double _groundHeight = 300;
  double _scale = .82;

  late String _pose = _rest;
  late String _text = widget.line.text;
  late int _shown = _text.length;
  bool _busy = false;
  bool _asleep = false;
  bool _started = false;

  /// Whether the first line has been read out. With animations off the
  /// stage stays still but still reads it.
  bool _readFirst = false;
  late int _scene = widget.boogi.scene % stageScenes.length;
  int _idle = 0;
  final _pokes = <DateTime>[];
  double _rub = 0;
  bool _petted = false;
  final _taps = <DateTime>[];
  final _fx = <_Fx>[];
  DateTime _lastTouch = DateTime.now();

  /// Quick taps on the clock in a row, and when the last one was.
  int _clockTaps = 0;
  DateTime? _clockTapAt;

  void _tapClock() {
    final now = DateTime.now();
    final last = _clockTapAt;
    _clockTapAt = now;
    _clockTaps =
        last != null && now.difference(last) < const Duration(milliseconds: 800)
        ? _clockTaps + 1
        : 1;
    if (_clockTaps >= 10) {
      _clockTaps = 0;
      _clockTapAt = null;
      widget.onClockTaps?.call();
    }
  }

  int _coinTaps = 0;
  Timer? _coinWait;

  void _tapCoins() {
    final family = widget.onCoinTaps;
    if (family == null) return widget.onCoins();
    _coinWait?.cancel();
    _coinTaps++;
    if (_coinTaps >= 5) {
      _coinTaps = 0;
      _coinWait = null;
      family();
      return;
    }
    _coinWait = Timer(const Duration(milliseconds: 450), () {
      _coinWait = null;
      _coinTaps = 0;
      if (mounted) widget.onCoins();
    });
  }

  DateTime _lastTalk = DateTime.now();

  Timer? _typing;
  Timer? _hold;
  Timer? _back;
  Timer? _life;
  Timer? _gulls;

  bool get _reduce => MediaQuery.disableAnimationsOf(context);
  bool get _night => widget.now.hour >= 21 || widget.now.hour < 6;
  double get _x => lerpDouble(_walkFrom, _walkTo, _walk.value)!;

  String get _rest {
    if (_asleep) return 'tired';
    final outfit = outfitById(widget.boogi.outfit);
    return outfit.id == 'base' ? 'base' : outfit.file;
  }

  /// 부기 is wearing an outfit. The artwork may not be changed, and the
  /// other poses show 부기 without it, so a dressed 부기 keeps its outfit
  /// picture and shows feelings with motion, effects and words instead.
  bool get _dressed => widget.boogi.outfit != 'base';

  /// Poses that have a picture of 부기 in the outfit, named like
  /// `hanbok_cheer`, found in assets/boogi/dress/.
  Set<String> _dressPoses = const {};

  Future<void> _findDressPoses() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final found = {
        for (final asset in manifest.listAssets())
          if (asset.startsWith('assets/boogi/dress/') && asset.endsWith('.png'))
            asset.substring(19, asset.length - 4),
      };
      if (mounted && found.isNotEmpty) {
        setState(() => _dressPoses = found);
        _precacheDress();
      }
    } on Object {
      // Without them a dressed 부기 shows feelings with motion.
    }
  }

  /// Loads the current outfit's poses ahead, so they show without a gap.
  void _precacheDress() {
    final outfit = widget.boogi.outfit;
    for (final name in _dressPoses) {
      if (name.startsWith('${outfit}_')) {
        unawaited(precacheImage(AssetImage(_asset('dress/$name')), context));
      }
    }
  }

  bool _hasDress(String pose) =>
      _dressPoses.contains('${widget.boogi.outfit}_$pose');

  /// The picture on screen for the current pose: the outfit's own drawing
  /// of the pose when there is one, otherwise the outfit picture.
  String get _picture {
    if (!_dressed) return _pose;
    if (_hasDress(_pose)) return 'dress/${widget.boogi.outfit}_$_pose';
    return outfitById(widget.boogi.outfit).file;
  }

  /// What a pose means, shown on a dressed 부기 without changing the picture.
  void _mood(String pose) {
    if (!_dressed || _reduce || _hasDress(pose)) return;
    final head = _head.translate(36, -10);
    switch (pose) {
      case 'confused':
        _burst('?', head);
        unawaited(_play(_wobble));
      case 'dizzy':
        _burst('@', head, count: 3);
      case 'love':
        _burst('heart', head, count: 2);
        unawaited(_play(_squash));
      case 'good' || 'proud' || 'cheer' || 'hero':
        _burst('spark', head, count: 2);
        unawaited(_hop2(36, 520));
      case 'tired':
        _burst('Zzz', head);
      case 'hello':
        unawaited(_sway(2));
    }
  }

  /// Leans left and right, the dressed 부기's wave and dance.
  Future<void> _sway(int times) async {
    for (var i = 0; i < times * 2; i++) {
      if (!mounted) return;
      setState(() => _tilt = i.isEven ? 7 : -7);
      await _pause(240);
    }
    if (mounted) setState(() => _tilt = 0);
  }

  /// The full-body pose that goes with the picture of a line.
  String _poseFor(String art) {
    final file = art.split('/').last.replaceAll('.png', '');
    if (_poseScale.containsKey(file) && file != 'base') return file;
    return switch (file) {
      'face_sleep' => 'tired',
      'face_sad' || 'face_surprised' || 'face_angry' => 'confused',
      'face_wink' || 'face_pleased' => 'good',
      'face_eating' => 'proud',
      _ => _rest,
    };
  }

  @override
  void initState() {
    super.initState();
    _pose = _poseFor(widget.line.art);
    unawaited(_findDressPoses());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final pose in [..._poseScale.keys, _rest]) {
      unawaited(precacheImage(AssetImage(_asset(pose)), context));
    }
    if (_reduce) {
      _stopLife();
      if (!_readFirst) widget.speak?.call(_text, repeat: true);
    } else if (!_started) {
      _startLife();
    }
    _readFirst = true;
  }

  void _startLife() {
    _started = true;
    unawaited(_breathe.repeat(reverse: true));
    unawaited(_sky.repeat());
    _life = Timer.periodic(const Duration(milliseconds: 2500), (_) => _live());
    _gulls = Timer.periodic(const Duration(seconds: 7), (_) => _flyGull());
    _say(_text, repeat: true);
    Timer(const Duration(milliseconds: 900), () {
      if (mounted && !_reduce) unawaited(_wave());
    });
  }

  void _stopLife() {
    _started = false;
    _life?.cancel();
    _gulls?.cancel();
    _typing?.cancel();
    for (final motion in [_breathe, _talk, _sky, _gull]) {
      motion.stop();
    }
    _shown = _text.length;
  }

  @override
  void didUpdateWidget(BoogiStage old) {
    super.didUpdateWidget(old);
    if (old.boogi.outfit != widget.boogi.outfit) _precacheDress();
    if (old.line.text != widget.line.text) {
      _hold?.cancel();
      _busy = false;
      _asleep = false;
      _pose = _poseFor(widget.line.art);
      _say(widget.line.text, repeat: true);
      if (widget.onRecord != null || _pose == 'hero' || _pose == 'love') {
        unawaited(_hop2(60, 600));
      }
    } else if (old.boogi.outfit != widget.boogi.outfit && !_busy) {
      _pose = _rest;
    }
  }

  @override
  void dispose() {
    for (final timer in [_typing, _hold, _back, _life, _gulls, _coinWait]) {
      timer?.cancel();
    }
    for (final fx in _fx) {
      fx.motion.dispose();
    }
    for (final motion in [
      _breathe,
      _talk,
      _hop,
      _squash,
      _wobble,
      _walk,
      _sky,
      _gull,
    ]) {
      motion.dispose();
    }
    super.dispose();
  }

  String _asset(String pose) => 'assets/boogi/$pose.png';

  /// Shows [text] in the bubble a letter at a time, bobbing while talking,
  /// and reads it aloud: every word in the bubble is heard too.
  void _say(String text, {bool aloud = true, bool repeat = false}) {
    _typing?.cancel();
    _back?.cancel();
    _lastTalk = DateTime.now();
    // The same words again (a dose that is still due) stay in the bubble
    // instead of blanking and typing out once more; 부기 just bobs.
    final shownAlready = text == _text && _shown >= _text.length;
    setState(() {
      _text = text;
      if (!shownAlready) _shown = _reduce ? text.length : 0;
    });
    if (aloud) widget.speak?.call(text, repeat: repeat);
    if (shownAlready && !_reduce) {
      unawaited(_talk.repeat(reverse: true));
      _typing = Timer(const Duration(milliseconds: 900), () {
        if (!mounted) return;
        unawaited(
          _talk.animateTo(0, duration: const Duration(milliseconds: 120)),
        );
      });
    } else if (!_reduce) {
      unawaited(_talk.repeat(reverse: true));
      _typing = Timer.periodic(const Duration(milliseconds: 55), (timer) {
        if (!mounted) return timer.cancel();
        setState(() => _shown++);
        if (_shown >= _text.length) {
          timer.cancel();
          unawaited(
            _talk.animateTo(0, duration: const Duration(milliseconds: 120)),
          );
        }
      });
    }
    if (text != widget.line.text) {
      // 부기 comes back to what matters, such as a dose that is due.
      _back = Timer(const Duration(seconds: 9), _comeBack);
    }
  }

  /// Back to what matters once 부기 has finished what it is saying.
  void _comeBack() {
    if (!mounted) return;
    if (widget.talking?.call() ?? false) {
      _back = Timer(const Duration(seconds: 2), _comeBack);
      return;
    }
    _say(widget.line.text, repeat: true);
  }

  void _react(String pose, String? text, {int hold = 1800, bool aloud = true}) {
    _hold?.cancel();
    setState(() {
      _busy = true;
      _asleep = false;
      _pose = pose;
    });
    _mood(pose);
    if (text != null) _say(text, aloud: aloud);
    _hold = Timer(Duration(milliseconds: hold), () {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pose = _rest;
      });
    });
  }

  Future<void> _play(AnimationController motion, {int? ms}) async {
    if (_reduce) return;
    if (ms != null) motion.duration = Duration(milliseconds: ms);
    await motion.forward(from: 0);
  }

  Future<void> _hop2(double height, int ms) {
    _hopHeight = height;
    return _play(_hop, ms: ms);
  }

  Future<void> _pause(int ms) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  /// Waves by switching between two whole pictures.
  Future<void> _wave() async {
    if (_reduce) {
      _react('hello', null, hold: 1200);
      return;
    }
    _busy = true;
    if (_dressed && !_hasDress('hello')) {
      await _sway(2);
      if (mounted) setState(() => _busy = false);
      return;
    }
    for (final pose in ['hello', _rest, 'hello', _rest, 'hello']) {
      if (!mounted) return;
      setState(() => _pose = pose);
      await _pause(260);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _pose = _rest;
    });
  }

  Future<void> _dance() async {
    _hold?.cancel();
    _busy = true;
    for (var i = 0; i < 4; i++) {
      if (!mounted) return;
      setState(() {
        _pose = i.isEven ? 'cheer' : 'proud';
        if (_dressed) _tilt = i.isEven ? 8 : -8;
      });
      if (_reduce) break;
      if (_dressed && i.isEven) _burst('spark', _head.translate(30, -10));
      await _hop2(40, 420);
    }
    _hold = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pose = _rest;
        if (_dressed) _tilt = 0;
      });
    });
  }

  Future<void> _walkToward(double to) async {
    final limit = _width * .26;
    final target = to.clamp(-limit, limit);
    final from = _x;
    final distance = (target - from).abs();
    if (distance < 20) return;
    if (_reduce) {
      setState(() => _walkFrom = _walkTo = target);
      return;
    }
    _busy = true;
    final seconds = math.max(.8, distance / 90);
    setState(() {
      _walkFrom = from;
      _walkTo = target;
      _tilt = target > from ? 4 : -4;
    });
    _walk.duration = Duration(milliseconds: (seconds * 1000).round());
    final walking = _walk.forward(from: 0);
    final steps = (seconds / .38).round();
    for (var i = 0; i < steps && mounted; i++) {
      await _hop2(14, 380);
    }
    await walking;
    if (!mounted) return;
    setState(() {
      _tilt = 0;
      _busy = false;
    });
  }

  void _burst(String kind, Offset at, {int count = 1}) {
    if (_reduce) return;
    for (var i = 0; i < count; i++) {
      final motion = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1100),
      );
      final fx = _Fx(kind, at, (_random.nextDouble() - .5) * 80, motion);
      setState(() => _fx.add(fx));
      Timer(Duration(milliseconds: i * 90), () {
        if (!mounted) return;
        motion.forward().whenComplete(() {
          if (!mounted) return;
          setState(() => _fx.remove(fx));
          motion.dispose();
        });
      });
    }
  }

  /// Where the top of 부기's picture is, in the ground area.
  double get _figureTop => _groundHeight - _front - 18 - _figure * _scale;

  /// The empty room above 부기 in a dressed picture, in pixels.
  double get _roomAbove =>
      _picture.startsWith('dress/') ? _figure * _scale * _dressPadTop : 0;

  Offset get _head => Offset(_width / 2 + _x, _figureTop + _figure * .1);

  Offset _on(Offset local) =>
      Offset(_width / 2 + _x, _figureTop + local.dy - _roomAbove);

  /// Wakes a dozing 부기. Returns true when the touch only woke it.
  bool _touched() {
    _lastTouch = DateTime.now();
    if (!_asleep) return false;
    _asleep = false;
    if (_dressed) _tilt = 0;
    _react('confused', '앗, 깜짝이야! 깜빡 졸았어요.', hold: 1600);
    unawaited(_play(_squash));
    return true;
  }

  DateTime? _pattedAt;

  /// Counts a touch as petting, at most once every few seconds, so a
  /// pat on the head ticks off today's petting quest like a stroke does.
  void _pat() {
    final now = DateTime.now();
    if (_pattedAt case final DateTime last
        when now.difference(last).inSeconds < 3) {
      return;
    }
    _pattedAt = now;
    widget.onPet();
  }

  void _onTap(TapUpDetails details, Offset at) {
    if (_touched()) return;
    final y = (details.localPosition.dy - _roomAbove) / _figure;
    final zone = y < .36
        ? 'head'
        : y > .84
        ? 'feet'
        : 'body';
    if (zone != 'feet') _pat();
    final now = DateTime.now();
    _taps
      ..removeWhere((tap) => now.difference(tap).inMilliseconds > 900)
      ..add(now);
    _pokes
      ..removeWhere((poke) => now.difference(poke).inSeconds >= 5)
      ..add(now);
    if (_pokes.length >= 8) {
      _pokes.clear();
      _react('dizzy', '아이고 어지러워요… 살살 해 주세요.', hold: 2600);
      unawaited(_play(_wobble, ms: 1200));
      return;
    }
    if (_taps.length >= 3 && zone == 'body') {
      _taps.clear();
      _say('히히히, 간지러워요!');
      _burst('spark', at, count: 4);
      unawaited(_dance());
      return;
    }
    switch (zone) {
      case 'head':
        _react('confused', '네…? 부르셨어요?', hold: 1500);
        _burst('콩!', at.translate(0, -10));
        unawaited(_play(_squash));
      case 'feet':
        _say('깡충! 오늘도 반가워요.');
        unawaited(_hop2(70, 650));
        unawaited(_wave());
      default:
        _react('good', '배를 누르시니 웃음이 나요!', hold: 1500);
        unawaited(_play(_squash));
    }
  }

  void _onHug(Offset at) {
    if (_touched()) return;
    _pat();
    _react('love', '꼭 안아 주셨네요. 따뜻해요!', hold: 2400);
    _burst('heart', at.translate(0, -40), count: 6);
    unawaited(_play(_squash, ms: 700));
  }

  void _onRub(DragUpdateDetails details, Offset at) {
    _rub += details.delta.dx.abs();
    final tilt = details.delta.dx > 0 ? 5.0 : -5.0;
    if (tilt != _tilt) setState(() => _tilt = tilt);
    if (_rub < 120) return;
    _rub = 0;
    _burst('heart', at);
    if (_pose != 'love') {
      _react('love', '아이 좋아라. 더 쓰다듬어 주세요!', hold: 2000);
      if (!_petted) {
        _petted = true;
        _pat();
      }
    }
  }

  void _onGround(TapUpDetails details) {
    if (_touched() || _busy) return;
    unawaited(
      _walkToward(details.localPosition.dx - _width / 2).then((_) {
        if (mounted && _random.nextBool()) _say('여기요? 좋아요!');
      }),
    );
  }

  Future<void> _feed() async {
    _touched();
    if (!widget.onFeed()) {
      _react('confused', '오늘은 배불러요! 내일 또 주세요.', hold: 2200);
      return;
    }
    await _walkToward(-_width);
    if (!mounted) return;
    _react('proud', '냠냠, 맛있어요! 식사 꼭 챙기세요.', hold: 2400);
    _burst('냠', _head.translate(0, 40), count: 3);
    for (var i = 0; i < 3; i++) {
      await _play(_squash, ms: 360);
    }
  }

  void _changeScene() {
    _touched();
    setState(() => _scene = (_scene + 1) % stageScenes.length);
    widget.onScene?.call(_scene);
    _say('${stageScenes[_scene].name}에 놀러 왔어요!');
    unawaited(_hop2(50, 600));
  }

  void _flyGull() {
    if (!mounted || _night || _gull.isAnimating) return;
    _gullTop = .06 + _random.nextDouble() * .14;
    unawaited(_gull.forward(from: 0));
  }

  void _live() {
    // Nothing new starts while 부기 is still saying something.
    if (!mounted || _busy || (widget.talking?.call() ?? false)) return;
    final quiet = DateTime.now().difference(_lastTouch);
    if (_asleep) {
      if (_random.nextBool()) _burst('Zzz', _head.translate(30, 0));
      return;
    }
    if (quiet > const Duration(seconds: 45) && widget.onRecord == null) {
      setState(() {
        _asleep = true;
        _pose = 'tired';
        if (_dressed) _tilt = 6;
      });
      _say('하암… 잠깐 눈 좀 붙일게요. 저를 누르면 깨어나요.');
      return;
    }
    if (DateTime.now().difference(_lastTalk) < const Duration(seconds: 7)) {
      return;
    }
    if (widget.onRecord != null) {
      // A dose is due: keep reminding instead of chatting.
      _say(widget.line.text, repeat: true);
      unawaited(_wave());
      return;
    }
    final roll = _random.nextDouble();
    if (roll < .35) {
      unawaited(_walkToward((_random.nextDouble() - .5) * _width * .5));
    } else if (roll < .55) {
      unawaited(_wave());
    } else if (roll < .7) {
      unawaited(_play(_wobble));
      unawaited(_hop2(30, 500));
    } else {
      unawaited(_play(_wobble));
      _say(_idleLine());
    }
  }

  /// Something to say while nothing is going on, fitting the hour and the
  /// weather.
  String _idleLine() {
    final turn = _idle++;
    if (_night) return _nightLines[turn % _nightLines.length];
    if (turn % (_idleLines.length + 1) == 0) {
      return switch (widget.weather?.kind) {
        WeatherKind.rain ||
        WeatherKind.storm => '비가 오네요. 오늘은 집 안에서 가볍게 몸을 움직여요.',
        WeatherKind.snow => '눈이 와요! 밖은 미끄러우니 창밖으로 구경해요.',
        _ when (widget.weather?.high ?? 20) >= 31 => '더운 날이에요. 시원한 물 한 잔 드세요.',
        _ when (widget.weather?.low ?? 10) <= -3 => '추운 날이에요. 따뜻하게 입고 계세요.',
        _ => '오늘 산책 10분 어떠세요? 부기도 따라갈게요.',
      };
    }
    return _idleLines[turn % (_idleLines.length + 1) - 1];
  }

  @override
  Widget build(BuildContext context) {
    final scene = stageScenes[_scene];
    final phase = SkyPhase.at(widget.now);
    final night = phase == SkyPhase.night || scene.night;
    return SizedBox(
      height: widget.height,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              scene.asset,
              fit: BoxFit.cover,
              alignment: scene.align,
              gaplessPlayback: true,
              excludeFromSemantics: true,
            ),
            IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 800),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: scene.night ? SkyPhase.day.colors : phase.colors,
                    stops: const [0, .6, 1],
                  ),
                ),
              ),
            ),
            if (widget.weather?.kind case final WeatherKind kind
                when kind != WeatherKind.clear)
              IgnorePointer(
                child: ColoredBox(
                  color: switch (kind) {
                    WeatherKind.storm => const Color(0x5532404F),
                    WeatherKind.rain => const Color(0x40566573),
                    WeatherKind.snow => const Color(0x33DCE6F0),
                    WeatherKind.fog => const Color(0x55E8ECEF),
                    _ => const Color(0x26707C88),
                  },
                ),
              ),
            IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([_sky, _gull]),
                builder: (context, _) => CustomPaint(
                  painter: _SkyPainter(
                    time: _sky.value,
                    night: night,
                    gull: _gull.isAnimating ? _gull.value : null,
                    gullTop: _gullTop,
                    weather: widget.weather?.kind,
                  ),
                ),
              ),
            ),
            SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _top(night),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              // Words before 부기: on a short screen the
                              // bubble may take most of the room.
                              maxHeight: box.maxHeight * .75,
                            ),
                            child: _bubble(),
                          ),
                          Expanded(child: _ground()),
                        ],
                      ),
                    ),
                  ),
                  if (widget.onRecord case final VoidCallback record)
                    _bigButton('약 먹었어요', figmaIcon('home_imgicon', 32), record)
                  else if (widget.onScan case final VoidCallback scan)
                    _bigButton(
                      '약 봉지 찍어서 등록',
                      const Icon(
                        Icons.photo_camera_rounded,
                        size: 32,
                        color: YaksonColor.onColor,
                      ),
                      scan,
                    ),
                  _dock(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pill({
    required Widget child,
    required VoidCallback onTap,
    required String label,
    Color color = const Color(0xE6FFFFFF),
  }) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: color,
      shape: const StadiumBorder(),
      elevation: 2,
      shadowColor: const Color(0x33000000),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Center(widthFactor: 1, child: child),
          ),
        ),
      ),
    ),
  );

  /// The top of the stage in one card: the time and date with the weather
  /// and the coins beside them, and under them the next medicine, which
  /// opens today's medicines.
  Widget _top(bool night) {
    final now = widget.now;
    final ink = night ? Colors.white : YaksonColor.primary;
    final soft = night ? const Color(0xD9FFFFFF) : YaksonColor.secondary;
    final weather = widget.weather;
    final date = '${now.month}월 ${now.day}일 ${_weekdays[now.weekday - 1]}요일';
    Widget chip({
      required String label,
      required VoidCallback onTap,
      required Color color,
      required Widget child,
    }) => Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: color,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [child]),
            ),
          ),
        ),
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Material(
          // See-through, so the scene still shows, yet the words stay easy
          // to read over a busy picture such as a steeple or a fountain.
          color: night ? const Color(0xB3121A24) : const Color(0xEBFFFFFF),
          borderRadius: BorderRadius.circular(22),
          elevation: 2,
          shadowColor: const Color(0x33000000),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        label: '지금 ${clockText(now)}, $date',
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: widget.onClockTaps == null ? null : _tapClock,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  clockText(now),
                                  maxLines: 1,
                                  style: type(24, w: FontWeight.w800, c: ink),
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  date,
                                  maxLines: 1,
                                  style: type(15, w: FontWeight.w700, c: soft),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (weather != null) ...[
                      chip(
                        label:
                            '오늘 날씨 ${weather.kind.label}, '
                            '${weather.temp.round()}도. 누르면 부기가 알려 줘요',
                        onTap: () {
                          _lastTouch = DateTime.now();
                          widget.onWeather?.call();
                        },
                        color: night
                            ? const Color(0x33FFFFFF)
                            : const Color(0xFFF2F4F6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _weatherIcon(weather.kind, night),
                              size: 22,
                              color: _weatherColor(weather.kind),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              weather.short,
                              style: type(16, w: FontWeight.w800, c: ink),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    chip(
                      label: '코인 ${widget.boogi.coins}개. 오늘의 퀘스트와 순위',
                      onTap: _tapCoins,
                      color: const Color(0xFFFFF3BF),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.monetization_on_rounded,
                            size: 22,
                            color: Color(0xFFB08A00),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${widget.boogi.coins}',
                            style: type(
                              16,
                              w: FontWeight.w800,
                              c: YaksonColor.boogiText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: 1,
                indent: 16,
                endIndent: 16,
                color: night ? const Color(0x33FFFFFF) : YaksonColor.line,
              ),
              Semantics(
                button: true,
                label: widget.next == null
                    ? '오늘 약 보기'
                    : '${widget.next}. 오늘 약 보기',
                excludeSemantics: true,
                child: InkWell(
                  onTap: widget.onToday,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
                      child: Row(
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 22,
                            color: night
                                ? const Color(0xFF8FE3BC)
                                : YaksonColor.brandStrong,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.next ?? '오늘 약 보기',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: type(17, w: FontWeight.w800, c: ink),
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 26,
                            color: soft,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _weatherIcon(WeatherKind kind, bool night) => switch (kind) {
    WeatherKind.clear =>
      night ? Icons.nightlight_round : Icons.wb_sunny_rounded,
    WeatherKind.cloudy => Icons.cloud_rounded,
    WeatherKind.fog => Icons.foggy,
    WeatherKind.rain => Icons.umbrella_rounded,
    WeatherKind.snow => Icons.ac_unit_rounded,
    WeatherKind.storm => Icons.thunderstorm_rounded,
  };

  static Color _weatherColor(WeatherKind kind) => switch (kind) {
    WeatherKind.clear => const Color(0xFFF2A100),
    WeatherKind.rain || WeatherKind.storm => const Color(0xFF2F6FD6),
    WeatherKind.snow => const Color(0xFF5AA9E6),
    _ => const Color(0xFF6B7785),
  };

  Widget _bubble() {
    final text = _text;
    final shown = math.min(_shown, text.length);
    // Words stay whole on a line; the joiners are not counted while typing.
    final words = keepWords(text);
    final cut = keepWords(text.substring(0, shown)).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: widget.height * .36),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.6,
          child: Semantics(
            liveRegion: true,
            label: '부기: $text',
            excludeSemantics: true,
            child: CustomPaint(
              painter: _BubblePainter(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    width: _width - 68,
                    child: shown >= text.length
                        ? Text(
                            words,
                            textAlign: TextAlign.center,
                            style: type(21, w: FontWeight.w800, height: 1.4),
                          )
                        : Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: words.substring(0, cut)),
                                TextSpan(
                                  text: words.substring(cut),
                                  style: const TextStyle(
                                    color: Color(0x00000000),
                                  ),
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                            style: type(21, w: FontWeight.w800, height: 1.4),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _ground() => LayoutBuilder(
    builder: (context, box) {
      _width = box.maxWidth;
      _groundHeight = box.maxHeight;
      // As tall as the room allows, but never wider than the stage, so
      // 부기 keeps the same size and place in every scene and on every
      // phone.
      // Never taller than the room: with large words on a short phone the
      // bubble takes the room first, and 부기 must not cover its words.
      _figure = math.max(
        40,
        math.min((box.maxHeight - _front) * .92, box.maxWidth * .95),
      );
      final roomy = box.maxHeight - _front >= 56;
      final picture = _picture;
      final scale = _scale = picture.startsWith('dress/')
          ? _poseScale[_pose] ?? .82
          : _poseScale[picture] ?? (picture.startsWith('outfit_') ? .85 : .82);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: _onGround,
            ),
          ),
          AnimatedBuilder(
            animation: Listenable.merge([
              _walk,
              _hop,
              _squash,
              _wobble,
              _breathe,
              _talk,
            ]),
            builder: (context, _) => Positioned(
              left: 0,
              right: 0,
              bottom: _front,
              child: Transform.translate(
                offset: Offset(_x, 0),
                child: Center(
                  child: roomy ? _figureWidget(scale) : const SizedBox(),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 8,
            child: _Bowl(onTap: () => unawaited(_feed())),
          ),
          Positioned(
            right: 12,
            bottom: 8,
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: _pill(
                label: '배경 바꾸기. 지금은 ${stageScenes[_scene].name}',
                onTap: _changeScene,
                color: const Color(0xC8FFFFFF),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.place_rounded,
                      size: 18,
                      color: YaksonColor.brandStrong,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      stageScenes[_scene].name,
                      style: type(16, w: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.listening)
            Positioned(
              top: 4,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xD9FFFFFF),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.hearing_rounded,
                              size: 18,
                              color: YaksonColor.boogiText,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '"부기야" 하고 불러 보세요',
                              style: type(
                                15,
                                w: FontWeight.w800,
                                c: YaksonColor.boogiText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          for (final fx in _fx)
            AnimatedBuilder(
              animation: fx.motion,
              builder: (context, _) {
                final t = fx.motion.value;
                return Positioned(
                  left: fx.at.dx + fx.dx * t - 16,
                  top: fx.at.dy - 90 * t,
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: t < .15 ? t / .15 : 1 - t,
                      child: Transform.scale(
                        scale: .6 + .5 * t,
                        child: _fxPicture(fx.kind),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    },
  );

  Widget _fxPicture(String kind) => switch (kind) {
    'heart' => const Icon(
      Icons.favorite_rounded,
      color: Color(0xFFFF4D6D),
      size: 32,
    ),
    'spark' => const Icon(
      Icons.auto_awesome_rounded,
      color: Color(0xFFFFD400),
      size: 32,
    ),
    _ => Text(
      kind,
      style: type(
        kind.length == 1 ? 34 : 26,
        w: FontWeight.w800,
        c: switch (kind) {
          '콩!' || '?' => const Color(0xFFE53950),
          '@' => const Color(0xFF8A5BD6),
          _ => const Color(0xFF5B6BD6),
        },
      ),
    ),
  };

  Widget _figureWidget(double scale) {
    final height =
        _figure *
        scale *
        (_picture.startsWith('dress/') ? 1 + _dressPadTop : 1);
    final hop = _hop.value;
    final rise = hop < .45
        ? math.sin(hop / .45 * math.pi / 2)
        : hop < .75
        ? math.cos((hop - .45) / .3 * math.pi / 2)
        : 0.0;
    final land = hop >= .6 && hop < 1 && _hop.isAnimating
        ? math.sin((hop - .6) / .4 * math.pi) * .1
        : 0.0;
    final squash = _squashScale(_squash.value);
    final breathe = Curves.easeInOut.transform(_breathe.value);
    final talk = _talk.value;
    final sx = squash.$1 * (1 + .014 * breathe + .03 * talk) * (1 + land);
    final sy = squash.$2 * (1 + .026 * breathe - .025 * talk) * (1 - land);
    final wobble = _wobbleAngle(_wobble.value);
    final shadowScale = 1 - .45 * rise;
    return Stack(
      alignment: Alignment.bottomCenter,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          bottom: 0,
          child: IgnorePointer(
            child: CustomPaint(
              size: Size(_figure * scale * .6 * shadowScale, 22),
              painter: const _ShadowPainter(),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _gestures(height, sx, sy, rise, wobble),
        ),
      ],
    );
  }

  Widget _gestures(
    double height,
    double sx,
    double sy,
    double rise,
    double wobble,
  ) {
    return GestureDetector(
      onTapUp: (details) => _onTap(details, _on(details.localPosition)),
      onLongPressStart: (details) => _onHug(_on(details.localPosition)),
      onHorizontalDragStart: (_) {
        _touched();
        _rub = 0;
        _petted = false;
      },
      onHorizontalDragUpdate: (details) =>
          _onRub(details, _on(details.localPosition)),
      onHorizontalDragEnd: (_) => setState(() => _tilt = 0),
      child: Semantics(
        label: '부기. 옆으로 쓰다듬거나 머리·배·발을 눌러 보세요',
        image: true,
        child: AnimatedRotation(
          turns: _tilt / 360,
          duration: const Duration(milliseconds: 350),
          alignment: Alignment.bottomCenter,
          child: Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.identity()
              ..translateByDouble(0.0, -_hopHeight * rise, 0.0, 1.0)
              ..rotateZ(wobble)
              ..scaleByDouble(sx, sy, 1.0, 1.0),
            child: Image.asset(
              _asset(_picture),
              height: height,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    );
  }

  (double, double) _squashScale(double t) {
    if (t <= 0 || t >= 1) return (1, 1);
    const keys = [(1.0, 1.0), (1.12, .86), (.94, 1.08), (1.0, 1.0)];
    final at = t * (keys.length - 1);
    final i = at.floor().clamp(0, keys.length - 2);
    final f = Curves.easeOut.transform(at - i);
    return (
      lerpDouble(keys[i].$1, keys[i + 1].$1, f)!,
      lerpDouble(keys[i].$2, keys[i + 1].$2, f)!,
    );
  }

  double _wobbleAngle(double t) {
    if (t <= 0 || t >= 1) return 0;
    const keys = [0.0, -6.0, 5.0, -3.0, 0.0];
    final at = t * (keys.length - 1);
    final i = at.floor().clamp(0, keys.length - 2);
    return lerpDouble(keys[i], keys[i + 1], at - i)! * math.pi / 180;
  }

  Widget _bigButton(String label, Widget icon, VoidCallback onTap) =>
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AnimatedBuilder(
            animation: _breathe,
            builder: (context, child) => Transform.scale(
              scale: 1 + .03 * Curves.easeInOut.transform(_breathe.value),
              child: child,
            ),
            child: Material(
              color: YaksonColor.brand,
              borderRadius: BorderRadius.circular(24),
              elevation: 4,
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 68),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            label,
                            textAlign: TextAlign.center,
                            style: type(
                              26,
                              w: FontWeight.w800,
                              c: YaksonColor.onColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

  Widget _dock() => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        10,
        14,
        10,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xB8FFFFFF),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _DockButton(
                label: '오늘 약',
                // The white check is drawn on green so it shows on the
                // light dock.
                icon: Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: YaksonColor.brand,
                    shape: BoxShape.circle,
                  ),
                  child: figmaIcon('home_imgicon', 20),
                ),
                onTap: widget.onToday,
              ),
              _DockButton(
                label: '건강',
                icon: const Icon(
                  Icons.monitor_heart_rounded,
                  size: 30,
                  color: YaksonColor.danger,
                ),
                onTap: () => widget.onTab(2),
              ),
              _DockButton(
                label: '부기야',
                icon: Transform.translate(
                  offset: const Offset(0, -12),
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: YaksonColor.boogi,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                      boxShadow: const [
                        BoxShadow(color: Color(0x44000000), blurRadius: 10),
                      ],
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 30,
                      color: YaksonColor.boogiText,
                    ),
                  ),
                ),
                onTap: () {
                  _touched();
                  setState(() => _pose = 'good');
                  widget.onVoice();
                },
                strong: true,
              ),
              _DockButton(
                label: '부기',
                icon: boogiPicture(BoogiArt.facePleased.asset, 28),
                onTap: () => widget.onTab(1),
              ),
              _DockButton(
                label: '내 약통',
                icon: figmaIcon('home_imgicon2', 28),
                onTap: () => widget.onTab(3),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.strong = false,
  });

  final String label;
  final Widget icon;
  final VoidCallback onTap;
  final bool strong;

  @override
  Widget build(BuildContext context) => Expanded(
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            icon,
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: type(
                  15,
                  w: FontWeight.w800,
                  c: strong ? YaksonColor.boogiText : YaksonColor.body,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A food bowl on the ground: tap it to feed 부기.
class _Bowl extends StatelessWidget {
  const _Bowl({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: Semantics(
      button: true,
      label: '부기 밥 주기',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CustomPaint(size: Size(58, 34), painter: _BowlPainter()),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xD9FFFFFF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  child: Text('밥 주기', style: type(16, w: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _BowlPainter extends CustomPainter {
  const _BowlPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rice = Paint()..color = Colors.white;
    for (final (x, y, r) in [(.3, .42, .2), (.5, .32, .24), (.7, .42, .2)]) {
      canvas.drawCircle(Offset(w * x, h * y), h * r, rice);
    }
    final bowl = Path()
      ..moveTo(0, h * .45)
      ..lineTo(w, h * .45)
      ..quadraticBezierTo(w * .95, h, w * .5, h)
      ..quadraticBezierTo(w * .05, h, 0, h * .45)
      ..close();
    canvas.drawPath(bowl, Paint()..color = const Color(0xFF2F7DD1));
    canvas.drawRect(
      Rect.fromLTWH(w * .08, h * .52, w * .84, h * .08),
      Paint()..color = const Color(0xFFFFD400),
    );
  }

  @override
  bool shouldRepaint(_BowlPainter old) => false;
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawOval(
    Offset.zero & size,
    Paint()
      ..color = const Color(0x40000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
  );

  @override
  bool shouldRepaint(_ShadowPainter old) => false;
}

class _BubblePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const tail = 14.0;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - tail),
      const Radius.circular(22),
    );
    final path = Path()
      ..addRRect(body)
      ..moveTo(size.width / 2 - 12, size.height - tail)
      ..lineTo(size.width / 2, size.height)
      ..lineTo(size.width / 2 + 12, size.height - tail)
      ..close();
    canvas.drawShadow(path, const Color(0x55000000), 6, false);
    canvas.drawPath(path, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_BubblePainter old) => false;
}

/// Clouds, a passing gull, and stars at night, drawn over the background.
class _SkyPainter extends CustomPainter {
  _SkyPainter({
    required this.time,
    required this.night,
    required this.gull,
    required this.gullTop,
    this.weather,
  });

  final double time;
  final bool night;
  final double? gull;
  final double gullTop;
  final WeatherKind? weather;

  static final _drops = List.generate(70, (i) {
    final random = math.Random(i * 104729);
    return (random.nextDouble(), random.nextDouble(), .7 + random.nextDouble());
  });

  static final _stars = List.generate(26, (i) {
    final random = math.Random(i * 7919);
    return (random.nextDouble(), random.nextDouble() * .4, random.nextDouble());
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final grey =
        weather != null &&
        weather != WeatherKind.clear &&
        weather != WeatherKind.snow;
    final cloud = Paint()
      ..color = grey
          ? const Color(0xFFB8C2CC).withValues(alpha: night ? .45 : .95)
          : Colors.white.withValues(alpha: night ? .3 : .92);
    for (final (top, width, speed, offset) in [
      (.012, 70.0, 1.25, .0),
      (.05, 110.0, .85, .4),
      (.028, 52.0, 1.6, .7),
    ]) {
      final x = ((time * speed + offset) % 1) * (w + 2 * width) - width;
      _cloud(canvas, Offset(x, h * top), width, cloud);
    }
    if (night && (weather == null || weather == WeatherKind.clear)) {
      final star = Paint()..color = Colors.white;
      for (final (x, y, phase) in _stars) {
        star.color = Colors.white.withValues(
          alpha: .35 + .65 * (.5 + .5 * math.sin((time * 40 + phase) * 6.28)),
        );
        canvas.drawCircle(Offset(x * w, y * h), 1.5, star);
      }
      final moon = Offset(w - 48, h * .2);
      canvas.saveLayer(Rect.fromCircle(center: moon, radius: 30), Paint());
      canvas.drawCircle(moon, 22, Paint()..color = const Color(0xFFFFF3B0));
      canvas.drawCircle(
        moon.translate(10, -6),
        20,
        Paint()..blendMode = BlendMode.clear,
      );
      canvas.restore();
    }
    switch (weather) {
      case WeatherKind.rain || WeatherKind.storm:
        final rain = Paint()
          ..color = const Color(0xFFDDE8F5).withValues(alpha: .75)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        for (final (x, y, speed) in _drops) {
          final fall = (y + time * 60 * speed * 1.1) % 1;
          final top = Offset(x * w + fall * 18, fall * (h + 40) - 20);
          canvas.drawLine(top, top.translate(-4, 16), rain);
        }
      case WeatherKind.snow:
        final snow = Paint()..color = Colors.white.withValues(alpha: .9);
        for (final (x, y, speed) in _drops) {
          final fall = (y + time * 6 * speed) % 1;
          final sway = math.sin((time * 20 + x) * 6.28) * 10;
          canvas.drawCircle(
            Offset(x * w + sway, fall * (h + 20) - 10),
            1.6 + speed,
            snow,
          );
        }
      default:
        break;
    }
    final g = gull;
    if (g != null && !night && !(weather?.wet ?? false)) {
      final at = Offset(-60 + g * (w + 120), h * gullTop - 70 * g);
      final flap = math.sin(g * 120) * 4;
      final wing = Path()
        ..moveTo(at.dx, at.dy)
        ..quadraticBezierTo(at.dx + 8, at.dy - 9 + flap, at.dx + 16, at.dy)
        ..quadraticBezierTo(at.dx + 24, at.dy - 9 + flap, at.dx + 32, at.dy);
      canvas.drawPath(
        wing,
        Paint()
          ..color = const Color(0xFF3D4A5C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _cloud(Canvas canvas, Offset at, double width, Paint paint) {
    final s = width / 120;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(at.dx + 8 * s, at.dy + 24 * s, 104 * s, 20 * s),
        Radius.circular(10 * s),
      ),
      paint,
    );
    canvas.drawCircle(at.translate(40 * s, 24 * s), 16 * s, paint);
    canvas.drawCircle(at.translate(70 * s, 18 * s), 22 * s, paint);
    canvas.drawCircle(at.translate(96 * s, 28 * s), 14 * s, paint);
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.time != time ||
      old.night != night ||
      old.gull != gull ||
      old.weather != weather;
}
