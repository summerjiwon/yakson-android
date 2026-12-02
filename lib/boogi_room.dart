import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'boogi_services.dart';
import 'boogi_intent.dart';
import 'dose.dart';

const _ink = Color(0xff173f42);
const _teal = Color(0xff066b69);
const _looks = {'hello': '평상복', 'golf': '골프복', 'picnic': '앞치마'};
String dayKey(DateTime date) =>
    calendarDay(date).toIso8601String().split('T').first;
int medicinePoints(DoseBook book) {
  final taken = book.history.values.where((d) => d.takenAt != null).toList();
  final days = taken.map((d) => calendarDay(d.due)).toSet().toList()..sort();
  var bonus = 0, streak = 0;
  DateTime? previous;
  for (final day in days) {
    streak = previous != null && calendarDay(previous, 1) == day
        ? streak + 1
        : 1;
    if (streak % 7 == 0) bonus += 10;
    previous = day;
  }
  return taken.length * 5 + bonus;
}

Widget boogiArtwork(String pose, {double? height, double? width}) {
  return Image.asset(
    'assets/boogi/$pose.webp',
    height: height,
    width: width,
    fit: BoxFit.contain,
    errorBuilder: (context, error, stack) => SizedBox(
      width: width,
      height: height,
      child: const Center(
        child: Icon(Icons.pets_outlined, size: 38, color: _teal),
      ),
    ),
  );
}

class BoogiRoom extends StatefulWidget {
  const BoogiRoom({
    super.key,
    required this.now,
    required this.book,
    required this.onSettings,
    required this.onMedicine,
    required this.name,
  });
  final DateTime now;
  final DoseBook book;
  final String name;
  final VoidCallback onSettings, onMedicine;
  @override
  State<BoogiRoom> createState() => _BoogiRoomState();
}

class _BoogiRoomState extends State<BoogiRoom> {
  final prefs = SharedPreferencesAsync();
  String look = 'hello', line = '오늘도 만나서 반가워요!', pose = '';
  Set<String> rewards = {};
  bool ready = false, busy = false;
  int taps = 0;
  Timer? reset, rest;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final stored = await prefs.getString('boogi.look');
      final earned = await prefs.getStringList('boogi.reward.days');
      if (mounted) {
        setState(() {
          look = _looks.containsKey(stored) ? stored! : 'hello';
          rewards = earned?.toSet() ?? {};
          ready = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => line = '게임 기록을 열 수 없어요. 앱을 다시 열어 주세요.');
    }
  }

  @override
  void dispose() {
    reset?.cancel();
    rest?.cancel();
    super.dispose();
  }

  void react(String words, String action) {
    rest?.cancel();
    setState(() {
      line = words;
      pose = action;
    });
    rest = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => pose = '');
    });
  }

  void touch() {
    reset?.cancel();
    taps++;
    if (taps == 5) {
      taps = 0;
      widget.onSettings();
      return;
    }
    reset = Timer(const Duration(milliseconds: 950), () => taps = 0);
    react(taps.isOdd ? '반가워요!' : '오늘도 함께해요!', taps.isOdd ? 'dance' : 'happy');
  }

  int get points =>
      medicinePoints(widget.book) +
      rewards.fold(0, (n, k) => n + (k.startsWith('walk/') ? 10 : 5));
  Future<void> reward(bool walk) async {
    if (!ready || busy) return;
    final key = "${walk ? 'walk' : 'feed'}/${dayKey(widget.now)}";
    if (rewards.contains(key)) {
      react(walk ? '오늘 걷기 보상을 받았어요.' : '배불러요! 내일 또 같이 먹어요.', 'happy');
      return;
    }
    setState(() => busy = true);
    try {
      if (walk) {
        final steps = await readSteps(widget.now);
        if (!mounted) return;
        if (steps == null || steps < 10000) {
          react(
            steps == null
                ? '휴대폰 건강 앱에서 걸음 수 읽기를 허용해 주세요.'
                : '오늘 $steps보 걸었어요. 만 보를 채우면 10P예요.',
            '',
          );
          return;
        }
      }
      final next = {...rewards, key};
      await prefs.setStringList('boogi.reward.days', next.toList());
      if (!mounted) return;
      setState(() => rewards = next);
      react(walk ? '만 보 달성! 10P 받았어요.' : '냠냠, 잘 먹었어요! +5P', 'happy');
    } catch (_) {
      if (mounted) react('기록을 확인할 수 없어요. 잠시 후 다시 시도해 주세요.', '');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> wardrobe() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '부기의 옷장',
              style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold),
            ),
            for (final entry in _looks.entries)
              ListTile(
                leading: boogiArtwork(entry.key, width: 52),
                title: Text(entry.value),
                trailing: look == entry.key
                    ? const Icon(Icons.check_circle, color: _teal)
                    : null,
                onTap: () => Navigator.pop(c, entry.key),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      await prefs.setString('boogi.look', choice);
      if (mounted) {
        setState(() {
          look = choice;
          pose = '';
          line = '${_looks[choice]} 입고 나왔어요!';
        });
      }
    } catch (_) {
      if (mounted) react('옷을 저장할 수 없어요. 다시 시도해 주세요.', '');
    }
  }

  void rewardsSheet() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        children: [
          Text(
            '내 포인트  ${points}P',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const ListTile(title: Text('복약 기록'), trailing: Text('회당 5P')),
          const ListTile(title: Text('7일 연속 복약 기록'), trailing: Text('10P')),
          const ListTile(title: Text('부기 밥 주기'), trailing: Text('하루 5P')),
          const ListTile(title: Text('하루 10,000보'), trailing: Text('10P')),
          FilledButton(
            onPressed: () {
              Navigator.pop(c);
              reward(true);
            },
            child: const Text('오늘 걸음 수 확인'),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final image = pose.isNotEmpty && look == 'hello' ? pose : look;
    final size = MediaQuery.sizeOf(context);
    final next = widget.book
        .near(widget.now)
        .where((d) => d.status(widget.now) == DoseStatus.scheduled)
        .firstOrNull;
    final actions = [
      (
        Icons.rice_bowl_outlined,
        '밥 주기',
        () => reward(false),
        const Color(0xffffe9c0),
      ),
      (Icons.checkroom_outlined, '옷장', wardrobe, const Color(0xffffddce)),
      (
        Icons.headset_mic_outlined,
        '복약 통화',
        () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => BoogiCall(book: widget.book, now: widget.now),
          ),
        ),
        const Color(0xffd5eadf),
      ),
      (
        Icons.medication_outlined,
        '내 약',
        widget.onMedicine,
        const Color(0xffdce9fa),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 12, 10),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                '부기의 방',
                style: TextStyle(
                  fontSize: 30,
                  letterSpacing: -1.7,
                  fontWeight: FontWeight.w900,
                  color: _ink,
                ),
              ),
              TextButton.icon(
                onPressed: rewardsSheet,
                icon: const Icon(Icons.stars_rounded, color: Color(0xffa66808)),
                label: Text(
                  '${points}P',
                  style: const TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(26),
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: double.infinity,
                height: (size.height * .49).clamp(285, 500).toDouble(),
                child: Image.asset('assets/boogi/room.webp', fit: BoxFit.cover),
              ),
              Positioned(
                top: 16,
                left: 10,
                right: 10,
                child: Center(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .96),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    child: Text(
                      line,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: _ink,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 31,
                child: Semantics(
                  button: true,
                  label: '부기',
                  hint: '다섯 번 연속 누르면 설정을 열어요',
                  child: GestureDetector(
                    key: const Key('pet'),
                    onTap: touch,
                    child: AnimatedSlide(
                      offset: pose.isEmpty
                          ? Offset.zero
                          : const Offset(0, -.035),
                      duration: const Duration(milliseconds: 180),
                      child: boogiArtwork(
                        image,
                        height: (size.height * .28).clamp(155, 295).toDouble(),
                        width: (size.width * .65).clamp(120, 300).toDouble(),
                      ),
                    ),
                  ),
                ),
              ),
              const Positioned(
                bottom: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xfffaf5eb),
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(
                      'BOOGI ©2021. Busan Metropolitan City All Rights Reserved.',
                      style: TextStyle(fontSize: 9, color: _ink),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            spacing: 4,
            runSpacing: 8,
            children: [
              for (final act in actions)
                TextButton(
                  onPressed: ready ? act.$3 : null,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        backgroundColor: act.$4,
                        radius: 25,
                        child: Icon(act.$1, color: _ink),
                      ),
                      Text(
                        act.$2,
                        style: const TextStyle(
                          color: _ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (next != null)
          Text(
            '다음 복약  ·  ${clockText(next.due)}  ${next.name}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: _teal, fontWeight: FontWeight.bold),
          ),
      ],
    );
  }
}

class BoogiCall extends StatefulWidget {
  const BoogiCall({super.key, required this.book, required this.now});
  final DoseBook book;
  final DateTime now;
  @override
  State<BoogiCall> createState() => _BoogiCallState();
}

class _BoogiCallState extends State<BoogiCall> {
  final speech = SpeechToText(), input = TextEditingController();
  String reply = '등록한 복약 일정이나 오늘의 기록을 물어보세요.';
  bool listening = false;
  @override
  void dispose() {
    speech.cancel();
    stopVoice();
    input.dispose();
    super.dispose();
  }

  void answer(String q) {
    final doses = widget.book.onDay(widget.now);
    final next = widget.book
        .near(widget.now)
        .where((d) => d.status(widget.now) == DoseStatus.scheduled)
        .firstOrNull;
    final intent = recognizeMedicationQuestion(q);
    final words = intent == MedicationIntent.history
        ? '오늘 ${doses.length}건 중 ${doses.where((d) => d.takenAt != null).length}건을 기록했어요.'
        : intent == MedicationIntent.schedule
        ? next == null
              ? '예정된 복약 일정이 없어요.'
              : '다음 일정은 ${next.due.month}월 ${next.due.day}일 ${clockText(next.due)}, ${next.name}이에요.'
        : intent == MedicationIntent.course
        ? widget.book.medicines
              .where((m) => m.active && m.lastDay != null)
              .map(
                (m) =>
                    '${m.name}의 마지막 복약일은 ${m.lastDay!.month}월 ${m.lastDay!.day}일이에요.',
              )
              .join(' ')
        : '저는 등록한 일정과 기록을 알려드려요. 약의 용량이나 복용 방법은 약사에게 확인해 주세요.';
    setState(() => reply = words.isEmpty ? '등록한 종료일이 없어요.' : words);
    say(reply);
  }

  Future<void> listen() async {
    if (listening) {
      await speech.stop();
      return;
    }
    try {
      final ok = await speech.initialize(
        onStatus: (s) {
          if (mounted) setState(() => listening = s == 'listening');
        },
        onError: (_) {
          if (mounted) {
            setState(() => reply = '음성 인식을 마쳤어요. 아래에서 질문을 선택할 수 있어요.');
          }
        },
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => reply = '마이크를 사용할 수 없어요. 아래에서 질문을 선택해 주세요.');
        return;
      }
      await stopVoice();
      await speech.listen(
        listenOptions: SpeechListenOptions(localeId: 'ko_KR'),
        onResult: (r) {
          if (mounted && r.finalResult && r.recognizedWords.isNotEmpty) {
            input.text = r.recognizedWords;
            answer(r.recognizedWords);
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => reply = '음성 입력을 사용할 수 없어요. 질문을 선택해 주세요.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('부기와 복약 통화')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          boogiArtwork('hello', height: 165),
          const SizedBox(height: 20),
          Text(
            reply,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 20),
          for (final q in ['다음 복약은 언제예요?', '오늘 복약 기록', '마지막 복약일'])
            OutlinedButton(onPressed: () => answer(q), child: Text(q)),
          TextField(
            controller: input,
            decoration: const InputDecoration(labelText: '질문 입력'),
            onSubmitted: answer,
          ),
          FilledButton.icon(
            onPressed: listen,
            icon: const Icon(Icons.mic),
            label: Text(listening ? '듣는 중 · 마치기' : '말로 물어보기'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('통화 마치기'),
          ),
        ],
      ),
    ),
  );
}
