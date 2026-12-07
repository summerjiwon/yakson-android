import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'family_care.dart';
import 'forms.dart';
import 'tokens.dart';

/// A medicine photo with rounded corners. Tapping it shows it full screen.
class MedicinePhoto extends StatelessWidget {
  const MedicinePhoto(
    this.photo, {
    super.key,
    required this.name,
    this.height = 160,
    this.width,
    this.zoom = true,
  });

  final Uint8List photo;
  final String name;
  final double height;
  final double? width;
  final bool zoom;

  @override
  Widget build(BuildContext context) {
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(height < 100 ? 12 : 20),
      // No infinite width here: dialogs measure their content first.
      child: SizedBox(
        height: height,
        width: width,
        child: Image.memory(
          photo,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) =>
              const ColoredBox(color: YaksonColor.neutral),
        ),
      ),
    );
    return Semantics(
      image: true,
      button: zoom,
      label: '$name 사진${zoom ? ', 누르면 크게 보여요' : ''}',
      excludeSemantics: true,
      child: zoom
          ? GestureDetector(
              onTap: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (_) => _PhotoPage(photo: photo, name: name),
                ),
              ),
              child: image,
            )
          : image,
    );
  }
}

class _PhotoPage extends StatelessWidget {
  const _PhotoPage({required this.photo, required this.name});

  final Uint8List photo;
  final String name;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              name,
              style: type(28, w: FontWeight.w800, c: YaksonColor.onColor),
            ),
          ),
          Expanded(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.memory(photo, fit: BoxFit.contain),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: YaksonButton(
              '닫기',
              onPressed: () => Navigator.pop(context),
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
            ),
          ),
        ],
      ),
    ),
  );
}

/// The family sets up alerts to their own phones here.
class CarePage extends StatefulWidget {
  const CarePage({
    super.key,
    required this.link,
    required this.onConnect,
    required this.onTest,
    required this.onDisconnect,
    required this.onShare,
  });

  final CareLink? link;

  /// Turns alerts on with what the family calls her. Returns the saved link,
  /// or null when it could not be saved.
  final Future<CareLink?> Function(String callName) onConnect;
  final Future<bool> Function(CareLink link) onTest;
  final Future<bool> Function(CareLink link) onDisconnect;
  final Future<void> Function(String text) onShare;

  @override
  State<CarePage> createState() => _CarePageState();
}

class _CarePageState extends State<CarePage> {
  late CareLink? _link = widget.link;
  late final _callName = TextEditingController(
    text: widget.link?.callName ?? '어머니',
  );
  bool _busy = false;
  String? _status;

  @override
  void dispose() {
    _callName.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _invite(CareLink link) =>
      '부기 안심 알림 받는 방법\n'
      '1. 휴대폰에 ntfy 앱을 설치해요. (플레이 스토어·앱 스토어에서 "ntfy" 검색)\n'
      '2. 앱에서 + 를 누르고 아래 이름을 그대로 넣어 구독해요.\n'
      '${link.topic}\n'
      '앱 없이 보려면: ${link.url}\n'
      '${link.callName}께서 약을 2시간 넘게 못 드시거나, 하루 종일 앱을 안 여시거나, '
      '도와주세요를 누르시면 알림이 와요.';

  Widget _step(int number, String text) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: YaksonColor.brandStrong,
          child: Text(
            '$number',
            style: type(16, w: FontWeight.w800, c: YaksonColor.onColor),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: type(18))),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final link = _link;
    return FormPage(
      title: '가족 안심 알림',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('이럴 때 가족 휴대폰으로 알림이 가요', style: type(21, w: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            '· 약 시간이 2시간 넘게 지났는데 안 드셨을 때\n'
            '· 저녁 6시까지 부기 앱을 한 번도 안 여셨을 때\n'
            '· 도와주세요를 누르거나 "가슴이 아파"처럼 말씀하셨을 때\n'
            '· 약을 드셨는지 기억이 안 난다고 하셨을 때',
            style: type(18),
          ),
          const SizedBox(height: 8),
          Text(
            '알림에는 약 이름 없이 시간만 들어가요. 알림은 무료 공개 서비스 ntfy를 거쳐 가요.',
            style: type(16, c: YaksonColor.secondary),
          ),
          const SizedBox(height: 16),
          if (link == null) ...[
            TextField(
              controller: _callName,
              maxLength: 20,
              enabled: !_busy,
              decoration: const InputDecoration(
                labelText: '가족이 부르는 호칭',
                hintText: '어머니, 할머니',
              ),
            ),
            const SizedBox(height: 8),
            YaksonButton(
              _busy ? '켜는 중…' : '안심 알림 켜기',
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final name = _callName.text.trim();
                      final saved = await widget.onConnect(
                        name.isEmpty ? '어머니' : name,
                      );
                      if (!mounted || saved == null) return;
                      setState(() {
                        _link = saved;
                        _status = saved.watched
                            ? '켰어요. 아래 방법으로 가족 휴대폰에서 받아 주세요.'
                            : '켰어요. 놓친 약 확인은 인터넷이 될 때 다시 연결할게요.';
                      });
                    }),
            ),
          ] else ...[
            CardSurface(
              color: YaksonColor.brandSubtle,
              radius: 20,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '켜져 있어요 · ${link.callName}',
                    style: type(
                      20,
                      w: FontWeight.w800,
                      c: YaksonColor.brandStrong,
                    ),
                  ),
                  if (!link.watched)
                    Text(
                      '놓친 약 확인은 아직 연결 중이에요. 인터넷이 되면 자동으로 다시 연결해요.',
                      style: type(16, c: YaksonColor.secondary),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text('가족 휴대폰에서 받는 방법', style: type(21, w: FontWeight.w800)),
            _step(1, '가족 휴대폰에 ntfy 앱을 설치해요. 플레이 스토어나 앱 스토어에서 "ntfy"를 찾아요.'),
            _step(2, '앱에서 + 를 누르고 아래 이름을 그대로 넣어 구독해요.'),
            const SizedBox(height: 8),
            SelectableText(
              link.topic,
              style: type(20, w: FontWeight.w800, c: YaksonColor.brandStrong),
            ),
            _step(3, '아래 "시험 알림 보내기"를 눌러 알림이 오는지 확인해요.'),
            const SizedBox(height: 14),
            YaksonButton(
              '받는 방법 보내기 (카톡·문자)',
              minHeight: 60,
              size: 19,
              onPressed: _busy ? null : () => widget.onShare(_invite(link)),
            ),
            const SizedBox(height: 8),
            YaksonButton(
              '구독 이름 복사',
              minHeight: 56,
              size: 18,
              background: YaksonColor.brandSubtle,
              foreground: YaksonColor.brandStrong,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link.topic));
                if (mounted) setState(() => _status = '복사했어요.');
              },
            ),
            const SizedBox(height: 8),
            YaksonButton(
              _busy ? '보내는 중…' : '시험 알림 보내기',
              minHeight: 56,
              size: 18,
              background: YaksonColor.neutral,
              foreground: YaksonColor.primary,
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      final sent = await widget.onTest(link);
                      if (mounted) {
                        setState(
                          () => _status = sent
                              ? '보냈어요. 가족 휴대폰에 알림이 왔는지 확인해 주세요.'
                              : '보내지 못했어요. 인터넷을 확인하고 다시 눌러 주세요.',
                        );
                      }
                    }),
            ),
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                      if (await widget.onDisconnect(link) && mounted) {
                        setState(() {
                          _link = null;
                          _status = '안심 알림을 껐어요.';
                        });
                      }
                    }),
              child: Text(
                '안심 알림 끄기',
                style: type(18, c: YaksonColor.dangerText),
              ),
            ),
          ],
          if (_status case final String status)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(status, style: type(18, w: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Family members record short messages that play after 부기's call.
class VoiceNotesPage extends StatefulWidget {
  const VoiceNotesPage({
    super.key,
    required this.book,
    required this.device,
    required this.now,
    required this.onChange,
  });

  final VoiceNoteBook book;
  final VoiceNoteDevice device;
  final DateTime Function() now;

  /// Saves the messages. Returns false when it could not be saved.
  final Future<bool> Function(VoiceNoteBook book) onChange;

  @override
  State<VoiceNotesPage> createState() => _VoiceNotesPageState();
}

class _VoiceNotesPageState extends State<VoiceNotesPage> {
  late VoiceNoteBook _book = widget.book;
  late final _label = TextEditingController(text: '딸');
  bool _recording = false;
  bool _busy = false;
  String? _playing;
  String? _status;
  Timer? _limit;
  int _seconds = 0;

  @override
  void dispose() {
    _limit?.cancel();
    if (_recording) unawaited(widget.device.stop());
    unawaited(widget.device.stopPlaying());
    _label.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    if (_busy || _book.full) return;
    setState(() => _busy = true);
    final bool started;
    try {
      started = await widget.device.start();
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '녹음을 시작하지 못했어요. 마이크 권한을 확인해 주세요.';
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _recording = started;
      _seconds = 0;
      _status = started ? null : '마이크를 쓸 수 없어요. 설정에서 마이크를 허용해 주세요.';
    });
    if (!started) return;
    _limit = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _seconds++);
      if (_seconds >= 30) unawaited(_stop());
    });
  }

  Future<void> _stop() async {
    if (!_recording) return;
    _limit?.cancel();
    setState(() {
      _recording = false;
      _busy = true;
    });
    String? path;
    try {
      path = await widget.device.stop();
    } on Object {
      path = null;
    }
    if (!mounted) return;
    if (path == null) {
      setState(() {
        _busy = false;
        _status = '녹음이 너무 짧아요. 버튼을 누르고 말한 뒤 다시 눌러 주세요.';
      });
      return;
    }
    final label = _label.text.trim().isEmpty ? '가족' : _label.text.trim();
    final now = widget.now();
    final next = _book.add(
      VoiceNote('${now.millisecondsSinceEpoch}', label, path, now),
    );
    final saved = await widget.onChange(next);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (saved) _book = next;
      _status = saved
          ? '저장했어요. 부기 전화를 받으면 이 목소리가 나와요.'
          : '저장하지 못했어요. 다시 해 주세요.';
    });
  }

  Future<void> _play(VoiceNote note) async {
    setState(() => _playing = note.id);
    try {
      await widget.device.play(note.path);
    } on Object {
      if (mounted) setState(() => _status = '재생하지 못했어요.');
    } finally {
      if (mounted) setState(() => _playing = null);
    }
  }

  Future<void> _remove(VoiceNote note) async {
    final next = _book.remove(note.id);
    if (!await widget.onChange(next) || !mounted) return;
    unawaited(widget.device.delete(note.path).catchError((_) {}));
    setState(() {
      _book = next;
      _status = '지웠어요.';
    });
  }

  @override
  Widget build(BuildContext context) => FormPage(
    title: '가족 목소리 남기기',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '"엄마, 약 드실 시간이에요. 사랑해요"처럼 짧게 남겨 주세요. '
          '부기 전화를 받으면 부기 말 다음에 하나씩 돌아가며 나와요.',
          style: type(18),
        ),
        const SizedBox(height: 6),
        Text(
          '녹음은 이 휴대폰에만 저장돼요. 최대 ${VoiceNoteBook.limit}개, 하나에 30초까지예요.',
          style: type(16, c: YaksonColor.secondary),
        ),
        const SizedBox(height: 14),
        if (!widget.device.available)
          Text('이 기기에서는 녹음할 수 없어요. 휴대폰 앱에서 해 주세요.', style: type(18))
        else if (_book.full)
          Text(
            '${VoiceNoteBook.limit}개를 모두 채웠어요. 새로 남기려면 하나를 지워 주세요.',
            style: type(18),
          )
        else ...[
          TextField(
            controller: _label,
            maxLength: 12,
            enabled: !_recording && !_busy,
            decoration: const InputDecoration(
              labelText: '누구 목소리인가요?',
              hintText: '딸, 아들, 손녀 지민',
            ),
          ),
          const SizedBox(height: 8),
          YaksonButton(
            _recording ? '녹음 끝내기 ($_seconds초)' : '녹음 시작',
            subtitle: _recording ? '다 말했으면 눌러 주세요' : null,
            background: _recording
                ? YaksonColor.danger
                : YaksonColor.brandStrong,
            icon: Icon(
              _recording ? Icons.stop_rounded : Icons.mic_rounded,
              color: YaksonColor.onColor,
            ),
            onPressed: _busy ? null : (_recording ? _stop : _start),
          ),
        ],
        if (_status case final String status)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(status, style: type(18, w: FontWeight.w700)),
            ),
          ),
        const SizedBox(height: 18),
        Text(
          '남긴 목소리 ${_book.notes.length}개',
          style: type(21, w: FontWeight.w800),
        ),
        if (_book.notes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('아직 없어요.', style: type(18, c: YaksonColor.secondary)),
          ),
        for (final note in _book.notes)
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
                    '${note.label}의 목소리',
                    style: type(20, w: FontWeight.w700),
                  ),
                  Text(
                    '${note.at.month}월 ${note.at.day}일에 남김',
                    style: type(16, c: YaksonColor.secondary),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 56),
                        ),
                        onPressed: _playing != null || _recording
                            ? null
                            : () => _play(note),
                        child: Text(_playing == note.id ? '듣는 중…' : '들어 보기'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 56),
                        ),
                        onPressed: _recording || _busy
                            ? null
                            : () => _remove(note),
                        child: const Text('지우기'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
