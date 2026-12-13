import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'ai.dart';
import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'family_ui.dart';
import 'interactions.dart';
import 'medicine_group.dart';
import 'ranking.dart';
import 'tokens.dart';
import 'voice.dart';

/// What the person did with 부기's call.
enum CallAnswer {
  answer,
  later,

  /// Answer, and from now on get quiet notifications instead of calls.
  quiet,
}

/// Rings like an incoming call from 부기. Pops a [CallAnswer].
class BoogiCallScreen extends StatefulWidget {
  const BoogiCallScreen({
    super.key,
    required this.name,
    required this.medicines,
    required this.time,
    this.onRing,
    this.photos = const [],
    this.noteLabel,
  });

  final String name;
  final String medicines;
  final String time;

  /// Photos of the medicines to take, with their names.
  final List<(String, Uint8List)> photos;

  /// Who left a voice message that plays after answering.
  final String? noteLabel;

  /// Called when the screen opens and every few seconds while it rings.
  final VoidCallback? onRing;

  @override
  State<BoogiCallScreen> createState() => _BoogiCallScreenState();
}

class _BoogiCallScreenState extends State<BoogiCallScreen>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  Timer? _ring;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      unawaited(_pulse.repeat(reverse: true));
    }
  }

  @override
  void initState() {
    super.initState();
    widget.onRing?.call();
    _ring = Timer.periodic(
      const Duration(seconds: 8),
      (_) => widget.onRing?.call(),
    );
  }

  @override
  void dispose() {
    _ring?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Widget _round({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
  }) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(32),
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: SizedBox.square(
                dimension: 88,
                child: Icon(icon, size: 44, color: YaksonColor.onColor),
              ),
            ),
            const SizedBox(height: 8),
            Text(label, style: type(20, w: FontWeight.w800)),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: Scaffold(
      backgroundColor: YaksonColor.boogiSubtle,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - 48),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '부기에게서 전화가 왔어요',
                          maxLines: 1,
                          style: type(20, c: YaksonColor.boogiText),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text('부기', style: type(44, w: FontWeight.w800)),
                    ],
                  ),
                  ScaleTransition(
                    scale: Tween(begin: .94, end: 1.04).animate(
                      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                    ),
                    // Smaller on short screens, so the buttons stay in view.
                    child: boogiPicture(
                      BoogiArt.hello.asset,
                      (box.maxHeight * .3).clamp(120, 220),
                    ),
                  ),
                  Column(
                    children: [
                      Text(
                        keepWords('${widget.name}, ${widget.time}'),
                        textAlign: TextAlign.center,
                        style: type(22, w: FontWeight.w800),
                      ),
                      Text(
                        keepWords('${widget.medicines} 드실 시간이에요.'),
                        textAlign: TextAlign.center,
                        style: type(20, c: YaksonColor.secondary),
                      ),
                      if (widget.photos.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            for (final (name, photo) in widget.photos)
                              MedicinePhoto(
                                photo,
                                name: name,
                                height: widget.photos.length == 1 ? 150 : 110,
                                width: widget.photos.length == 1 ? 220 : 130,
                                zoom: false,
                              ),
                          ],
                        ),
                      ],
                      if (widget.noteLabel case final String label) ...[
                        const SizedBox(height: 10),
                        Text(
                          '받으면 $label의 목소리도 들려 드려요',
                          textAlign: TextAlign.center,
                          style: type(
                            19,
                            w: FontWeight.w700,
                            c: YaksonColor.boogiText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 32),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 56,
                        runSpacing: 16,
                        children: [
                          _round(
                            label: '나중에',
                            icon: Icons.call_end_rounded,
                            color: YaksonColor.danger,
                            onPressed: () =>
                                Navigator.pop(context, CallAnswer.later),
                          ),
                          _round(
                            label: '받기',
                            icon: Icons.call_rounded,
                            color: YaksonColor.brand,
                            onPressed: () =>
                                Navigator.pop(context, CallAnswer.answer),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 56),
                        ),
                        onPressed: () =>
                            Navigator.pop(context, CallAnswer.quiet),
                        child: Text(
                          // Two lines, never broken inside a word.
                          '전화가 번거로우면\n알림으로 받기',
                          textAlign: TextAlign.center,
                          style: type(18, c: YaksonColor.boogiText),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Listens once while showing the words heard so far.
class VoiceSheet extends StatefulWidget {
  const VoiceSheet({super.key, required this.listen});

  final Listen listen;

  @override
  State<VoiceSheet> createState() => _VoiceSheetState();
}

class _VoiceSheetState extends State<VoiceSheet> {
  String _words = '';
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    setState(() {
      _failed = false;
      _words = '';
    });
    String? heard;
    try {
      heard = await widget.listen((words) {
        if (mounted) setState(() => _words = words);
      });
    } on Object {
      heard = null;
    }
    if (!mounted) return;
    if (heard == null || heard.trim().isEmpty) {
      setState(() => _failed = true);
    } else {
      Navigator.pop(context, heard.trim());
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BoogiSays(
            line: BoogiLine(
              _failed ? BoogiArt.confused.asset : BoogiArt.teacher.asset,
              _failed
                  ? '잘 못 들었어요. 한 번 더 말씀해 주세요.'
                  : _words.isEmpty
                  ? '듣고 있어요. "약 먹었어", "다음 약 뭐야"처럼 말씀해 주세요.'
                  : _words,
            ),
            size: 96,
          ),
          const SizedBox(height: 12),
          if (_failed)
            YaksonButton('다시 말하기', minHeight: 60, size: 20, onPressed: _start)
          else
            const Center(
              child: Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.mic_rounded,
                  size: 48,
                  color: YaksonColor.danger,
                ),
              ),
            ),
          const SizedBox(height: 8),
          YaksonButton(
            '닫기',
            minHeight: 56,
            size: 18,
            background: YaksonColor.neutral,
            foreground: YaksonColor.primary,
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    ),
  );
}

/// Free conversation with 부기, answered by Gemini.
class ChatPage extends StatefulWidget {
  const ChatPage({
    super.key,
    required this.name,
    required this.reply,
    this.listen,
    this.speak,
    this.first,
  });

  final String name;
  final Future<String> Function(List<ChatTurn> turns) reply;
  final Listen? listen;
  final void Function(String text)? speak;

  /// Something the person already said, for example by voice.
  final String? first;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <ChatTurn>[];
  bool _waiting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.first case final String first) unawaited(_send(first));
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final words = text.trim();
    if (words.isEmpty || _waiting) return;
    _input.clear();
    setState(() {
      _turns.add((fromUser: true, text: words));
      _waiting = true;
      _error = null;
    });
    try {
      final answer = await widget.reply(List.of(_turns));
      if (!mounted) return;
      setState(() => _turns.add((fromUser: false, text: answer)));
      widget.speak?.call(answer);
    } on AiException catch (error) {
      if (mounted) {
        setState(() {
          _turns.removeLast();
          _error = error.message;
        });
        _input.text = words;
      }
    } finally {
      if (mounted) setState(() => _waiting = false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        unawaited(
          _scroll.animateTo(
            _scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      }
    });
  }

  Future<void> _voice() async {
    final listen = widget.listen;
    if (listen == null) return;
    final heard = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => VoiceSheet(listen: listen),
    );
    if (heard != null) await _send(heard);
  }

  Widget _bubble(ChatTurn turn) => Align(
    alignment: turn.fromUser ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: turn.fromUser ? YaksonColor.brandSubtle : YaksonColor.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Text(turn.text, style: type(20)),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
        onPressed: () => Navigator.maybePop(context),
        child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
      ),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              children: [
                BoogiSays(
                  title: '부기와 이야기하기',
                  line: BoogiLine(
                    BoogiArt.hello.asset,
                    '${widget.name}, 오늘 어떻게 지내셨어요? 무엇이든 편하게 말씀해 주세요.',
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '부기 AI는 약을 바꾸라고 하지 않아요. 약에 대한 결정은 의사·약사와 해 주세요.',
                  style: type(16, c: YaksonColor.secondary),
                ),
                for (final turn in _turns) _bubble(turn),
                if (_waiting)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      '부기가 생각하고 있어요...',
                      style: type(18, c: YaksonColor.boogiText),
                    ),
                  ),
                if (_error case final String error)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error,
                      style: type(18, c: YaksonColor.dangerText),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              children: [
                if (widget.listen != null) ...[
                  IconButton.filledTonal(
                    tooltip: '말로 하기',
                    iconSize: 30,
                    constraints: const BoxConstraints.tightFor(
                      width: 60,
                      height: 60,
                    ),
                    onPressed: _waiting ? null : _voice,
                    icon: const Icon(Icons.mic_rounded),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    style: type(20),
                    decoration: const InputDecoration(hintText: '부기에게 말하기'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: '보내기',
                  iconSize: 30,
                  constraints: const BoxConstraints.tightFor(
                    width: 60,
                    height: 60,
                  ),
                  onPressed: _waiting ? null : () => _send(_input.text),
                  icon: const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Lets the family check medicines read from a photo before saving them.
class PrescriptionReview extends StatefulWidget {
  const PrescriptionReview({super.key, required this.read});

  final List<ReadMedicine> read;

  @override
  State<PrescriptionReview> createState() => _PrescriptionReviewState();
}

class _PrescriptionReviewState extends State<PrescriptionReview> {
  late final _picked = List.filled(widget.read.length, true);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
        onPressed: () => Navigator.maybePop(context),
        child: Text('취소', style: type(18, c: YaksonColor.brandStrong)),
      ),
    ),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text('읽은 약 확인', style: type(32, w: FontWeight.w800)),
          ),
          CardSurface(
            color: YaksonColor.warningSubtle,
            child: Text(
              '사진에서 읽은 내용이에요. 약 이름과 시간이 처방전·약 봉투와 같은지 꼭 확인해 주세요. '
              '등록한 뒤에도 내 약통에서 고칠 수 있어요.',
              style: type(18, c: YaksonColor.warningText),
            ),
          ),
          const SizedBox(height: 12),
          if (widget.read.isEmpty)
            CardSurface(
              child: Text(
                '사진에서 약을 찾지 못했어요. 밝은 곳에서 글자가 잘 보이게 다시 찍어 주세요.',
                style: type(19),
              ),
            ),
          for (var index = 0; index < widget.read.length; index++) ...[
            CardSurface(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 8),
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _picked[index],
                onChanged: (value) =>
                    setState(() => _picked[index] = value ?? false),
                title: Text(
                  widget.read[index].name,
                  style: type(21, w: FontWeight.w800),
                ),
                subtitle: Text(
                  [
                    if (widget.read[index].group case final MedicineGroup group)
                      group.label,
                    widget.read[index].minutes.map(timeText).join(', '),
                    if (widget.read[index].note.isNotEmpty)
                      widget.read[index].note,
                    if (widget.read[index].days case final int days) '$days일분',
                  ].join(' · '),
                  style: type(18, c: YaksonColor.secondary),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (widget.read.isNotEmpty)
            YaksonButton(
              '선택한 약 등록하기',
              onPressed: _picked.contains(true)
                  ? () => Navigator.pop(context, [
                      for (var index = 0; index < widget.read.length; index++)
                        if (_picked[index]) widget.read[index],
                    ])
                  : null,
            ),
        ],
      ),
    ),
  );
}

/// Medicines that need a pharmacist's look when taken together.
class CautionCard extends StatelessWidget {
  const CautionCard({super.key, required this.cautions, this.onAskAi});

  final List<Caution> cautions;
  final VoidCallback? onAskAi;

  @override
  Widget build(BuildContext context) {
    final serious = cautions.any((caution) => caution.serious);
    return CardSurface(
      color: cautions.isEmpty
          ? YaksonColor.surface
          : serious
          ? YaksonColor.dangerSubtle
          : YaksonColor.warningSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('함께 먹는 약 확인', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 8),
          if (cautions.isEmpty)
            Text(
              '부기가 아는 주의 조합은 없어요. 그래도 새 약을 받으면 약사에게 같이 먹어도 되는지 물어봐 주세요.',
              style: type(18, c: YaksonColor.secondary),
            ),
          for (final caution in cautions) ...[
            Text(
              caution.title,
              style: type(
                19,
                w: FontWeight.w800,
                c: caution.serious
                    ? YaksonColor.dangerText
                    : YaksonColor.warningText,
              ),
            ),
            Text(caution.names.join(' + '), style: type(18)),
            Text(caution.detail, style: type(17, c: YaksonColor.secondary)),
            const SizedBox(height: 10),
          ],
          if (cautions.isNotEmpty)
            Text(
              '정확한 내용은 약사에게 꼭 확인해 주세요. 약을 마음대로 끊지 마세요.',
              style: type(17, w: FontWeight.w700),
            ),
          if (onAskAi != null) ...[
            const SizedBox(height: 10),
            YaksonButton(
              '부기 AI에게 더 물어보기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.boogiSubtle,
              foreground: YaksonColor.boogiText,
              onPressed: onAskAi,
            ),
          ],
        ],
      ),
    );
  }
}

/// The online living-lab ranking: this week or all time.
class RankingPage extends StatefulWidget {
  const RankingPage({
    super.key,
    required this.me,
    required this.load,
    required this.onJoin,
  });

  /// This phone's participant code, when it takes part.
  final String? me;
  final Future<List<RankRow>> Function(String period) load;
  final VoidCallback onJoin;

  @override
  State<RankingPage> createState() => _RankingPageState();
}

class _RankingPageState extends State<RankingPage> {
  var _period = 'week';
  late Future<List<RankRow>> _rows = widget.load(_period);

  void _show(String period) => setState(() {
    _period = period;
    _rows = widget.load(period);
  });

  @override
  void didUpdateWidget(RankingPage old) {
    super.didUpdateWidget(old);
    if (old.me != widget.me) _rows = widget.load(_period);
  }

  Widget _tab(String period, String label) {
    final on = _period == period;
    return Expanded(
      child: Semantics(
        selected: on,
        child: YaksonButton(
          label,
          minHeight: 56,
          size: 18,
          background: on ? YaksonColor.boogi : YaksonColor.surface,
          foreground: YaksonColor.primary,
          onPressed: () => _show(period),
        ),
      ),
    );
  }

  Widget _row(RankRow row) {
    final mine = row.participant == widget.me;
    final medal = switch (row.rank) {
      1 => '🥇',
      2 => '🥈',
      3 => '🥉',
      _ => '${row.rank}위',
    };
    // The server lists only rows with a name; never show a code.
    final name = row.nickname.isEmpty ? '부기 친구' : row.nickname;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        label:
            '${row.rank}위 ${mine ? '나, ' : ''}$name, ${row.points}점, '
            '레벨 ${row.level} ${BoogiState.titleAt(row.level)}',
        excludeSemantics: true,
        child: CardSurface(
          color: mine ? YaksonColor.boogiSubtle : YaksonColor.surface,
          child: Row(
            children: [
              SizedBox(
                width: 56,
                child: Text(
                  medal,
                  style: type(row.rank <= 3 ? 30 : 20, w: FontWeight.w800),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mine ? '$name (나)' : name,
                      style: type(20, w: FontWeight.w800),
                    ),
                    Text(
                      '레벨 ${row.level} · ${BoogiState.titleAt(row.level)}',
                      style: type(16, c: YaksonColor.secondary),
                    ),
                  ],
                ),
              ),
              Text(
                '${row.points}점',
                style: type(22, w: FontWeight.w800, c: YaksonColor.boogiText),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      automaticallyImplyLeading: false,
      title: TextButton(
        style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
        onPressed: () => Navigator.maybePop(context),
        child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
      ),
    ),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          _show(_period);
          await _rows.catchError((_) => <RankRow>[]);
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('부기 순위', style: type(32, w: FontWeight.w800)),
            ),
            if (widget.me == null) ...[
              CardSurface(
                color: YaksonColor.boogiSubtle,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '아직 순위에 참여하지 않았어요',
                      style: type(22, w: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '참여하면 내 부기의 리워드 포인트가 순위에 올라가요. '
                      '이름과 전화번호는 올라가지 않아요.',
                      style: type(17, c: YaksonColor.secondary),
                    ),
                    const SizedBox(height: 12),
                    YaksonButton(
                      '순위에 참여하기',
                      minHeight: 56,
                      size: 18,
                      onPressed: widget.onJoin,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                _tab('week', '이번 주'),
                const SizedBox(width: 8),
                _tab('all', '전체'),
              ],
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<RankRow>>(
              future: _rows,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snapshot.hasError) {
                  final error = snapshot.error;
                  return CardSurface(
                    color: YaksonColor.neutral,
                    child: Text(
                      error is RankException
                          ? error.message
                          : '순위를 잠시 불러오지 못했어요.',
                      style: type(18),
                    ),
                  );
                }
                final rows = snapshot.data ?? const [];
                if (rows.isEmpty) {
                  return CardSurface(
                    color: YaksonColor.neutral,
                    child: Text(
                      _period == 'week'
                          ? '이번 주에는 아직 점수가 없어요. 오늘 약을 먹고 1등이 되어 보세요!'
                          : '아직 순위가 없어요.',
                      style: type(18),
                    ),
                  );
                }
                final me = rows.where((row) => row.participant == widget.me);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (me.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          '나는 ${rows.length}명 중 ${me.first.rank}등이에요!',
                          style: type(22, w: FontWeight.w800),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final row in rows) _row(row),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              '포인트는 약을 제때 먹고 건강 미션을 할 때만 쌓여요. '
              '순위를 위해 약을 더 드시면 안 돼요.',
              style: type(16, c: YaksonColor.tertiary),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What the coins on 부기's stage open: the coins, today's quests and where
/// the person stands this week, on one page.
class CoinPage extends StatefulWidget {
  const CoinPage({
    super.key,
    required this.state,
    required this.now,
    required this.steps,
    required this.me,
    required this.load,
    required this.onJoin,
    required this.onRanking,
    required this.onShop,
  });

  final BoogiState state;
  final DateTime now;
  final Map<Mission, MissionStep> steps;

  /// This phone's participant code, when it takes part in the ranking.
  final String? me;
  final Future<List<RankRow>> Function(String period) load;
  final VoidCallback onJoin;
  final VoidCallback onRanking;
  final VoidCallback onShop;

  @override
  State<CoinPage> createState() => _CoinPageState();
}

class _CoinPageState extends State<CoinPage> {
  Future<List<RankRow>>? _rows;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _rows = widget.me == null ? null : widget.load('week');

  @override
  void didUpdateWidget(CoinPage old) {
    super.didUpdateWidget(old);
    if (old.me != widget.me) _load();
  }

  Widget _rank() {
    final rows = _rows;
    if (rows == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('아직 순위에 참여하지 않았어요', style: type(20, w: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            '참여하면 다른 분들과 함께 순위를 볼 수 있어요. '
            '이름과 전화번호는 올라가지 않아요.',
            style: type(17, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 12),
          YaksonButton(
            '순위에 참여하고 내 등수 보기',
            minHeight: 56,
            size: 18,
            onPressed: widget.onJoin,
          ),
        ],
      );
    }
    return FutureBuilder<List<RankRow>>(
      future: rows,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Row(
            children: [
              const SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text('내 순위를 보고 있어요', style: type(19))),
            ],
          );
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('순위를 잠시 불러오지 못했어요.', style: type(19, w: FontWeight.w700)),
              const SizedBox(height: 8),
              YaksonButton(
                '다시 불러오기',
                minHeight: 56,
                size: 18,
                background: YaksonColor.surface,
                foreground: YaksonColor.primary,
                onPressed: () => setState(_load),
              ),
            ],
          );
        }
        final all = snapshot.data ?? const <RankRow>[];
        final mine = all.where((row) => row.participant == widget.me);
        if (mine.isEmpty) {
          return Text(
            keepWords('이번 주에는 아직 점수가 없어요. 약을 먹고 퀘스트를 하면 순위에 올라요.'),
            style: type(19, w: FontWeight.w700),
          );
        }
        final me = mine.first;
        return Semantics(
          label: '이번 주 ${all.length}명 중 ${me.rank}등, ${me.points}점',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${me.rank}',
                      style: type(56, w: FontWeight.w800, height: 1.05),
                    ),
                    TextSpan(
                      text: '등',
                      style: type(28, w: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Text(
                '이번 주 ${all.length}명 중 · ${me.points}점',
                style: type(18, c: YaksonColor.secondary),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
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
              child: Text('코인과 순위', style: type(32, w: FontWeight.w800)),
            ),
            CardSurface(
              color: YaksonColor.boogiSubtle,
              child: Row(
                children: [
                  boogiPicture(BoogiArt.proud.asset, 72),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '코인 ${state.coins}개',
                            style: type(30, w: FontWeight.w800),
                          ),
                        ),
                        Text(
                          keepWords('Lv.${state.level} ${state.title}'),
                          style: type(
                            18,
                            w: FontWeight.w700,
                            c: YaksonColor.boogiText,
                          ),
                        ),
                      ],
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
                  Text('이번 주 내 순위', style: type(22, w: FontWeight.w800)),
                  const SizedBox(height: 12),
                  _rank(),
                  const SizedBox(height: 12),
                  YaksonButton(
                    '전체 순위 보기',
                    minHeight: 56,
                    size: 18,
                    background: YaksonColor.surface,
                    foreground: YaksonColor.primary,
                    onPressed: widget.onRanking,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            QuestCard(state: state, now: widget.now, steps: widget.steps),
            const SizedBox(height: 12),
            YaksonButton(
              '부기 옷 가게',
              subtitle: '코인으로 부기 옷을 사요',
              minHeight: 64,
              size: 19,
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              onPressed: widget.onShop,
            ),
          ],
        ),
      ),
    );
  }
}
