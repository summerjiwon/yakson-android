import 'dart:async';

import 'package:flutter/material.dart';

import 'ai.dart';
import 'boogi.dart';
import 'boogi_ui.dart';
import 'dose.dart';
import 'interactions.dart';
import 'tokens.dart';
import 'voice.dart';

/// Rings like an incoming call from 부기. Pops true when answered.
class BoogiCallScreen extends StatefulWidget {
  const BoogiCallScreen({
    super.key,
    required this.name,
    required this.medicines,
    required this.time,
    this.onRing,
  });

  final String name;
  final String medicines;
  final String time;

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
                      Text(
                        '부기에게서 전화가 왔어요',
                        textAlign: TextAlign.center,
                        style: type(20, c: YaksonColor.boogiText),
                      ),
                      const SizedBox(height: 4),
                      Text('부기', style: type(44, w: FontWeight.w800)),
                    ],
                  ),
                  ScaleTransition(
                    scale: Tween(begin: .94, end: 1.04).animate(
                      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
                    ),
                    child: boogiPicture(BoogiArt.hello.asset, 220),
                  ),
                  Column(
                    children: [
                      Text(
                        '${widget.name}, ${widget.time}',
                        textAlign: TextAlign.center,
                        style: type(22, w: FontWeight.w800),
                      ),
                      Text(
                        '${widget.medicines} 드실 시간이에요.',
                        textAlign: TextAlign.center,
                        style: type(20, c: YaksonColor.secondary),
                      ),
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
                            onPressed: () => Navigator.pop(context, false),
                          ),
                          _round(
                            label: '받기',
                            icon: Icons.call_rounded,
                            color: YaksonColor.brand,
                            onPressed: () => Navigator.pop(context, true),
                          ),
                        ],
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

/// Free conversation with 부기, answered by Claude.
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

/// Coins set aside for 동백전, paid by the living-lab operator.
class ExchangeCard extends StatelessWidget {
  const ExchangeCard({super.key, required this.state, required this.onRequest});

  final BoogiState state;
  final VoidCallback? onRequest;

  @override
  Widget build(BuildContext context) {
    final units = state.coins ~/ BoogiState.exchangeUnit;
    final requested = state.exchanges.fold(0, (sum, item) => sum + item.coins);
    return CardSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('동백전으로 바꾸기', style: type(22, w: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            '코인 ${BoogiState.exchangeUnit}개 단위로 신청하면, 리빙랩 운영팀이 확인한 뒤 동백전으로 넣어 드려요.',
            style: type(17, c: YaksonColor.secondary),
          ),
          if (requested > 0) ...[
            const SizedBox(height: 6),
            Text(
              '지금까지 신청: 코인 $requested개 (${state.exchanges.length}번)',
              style: type(18, w: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 12),
          YaksonButton(
            units == 0
                ? '코인 ${BoogiState.exchangeUnit}개부터 신청할 수 있어요'
                : '코인 ${units * BoogiState.exchangeUnit}개 신청하기',
            minHeight: 56,
            size: 18,
            background: units == 0
                ? YaksonColor.neutral
                : YaksonColor.brandStrong,
            foreground: units == 0 ? YaksonColor.tertiary : YaksonColor.onColor,
            onPressed: units == 0 ? null : onRequest,
          ),
        ],
      ),
    );
  }
}
