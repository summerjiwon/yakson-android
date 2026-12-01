import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dose.dart';
import 'senior.dart';
import 'tag_scan.dart';
import 'tokens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final links = AppLinks();
  runApp(YaksonApp(links: links.uriLinkStream));
}

class YaksonApp extends StatelessWidget {
  const YaksonApp({super.key, required this.links});

  final Stream<Uri> links;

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
    ),
    home: _Home(links: links),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.links});

  final Stream<Uri> links;

  @override
  State<_Home> createState() => _HomeState();
}

enum _LoadIssue { unavailable, corrupted }

class _HomeState extends State<_Home> {
  static const _storageKey = 'yakson.demo.dose_logs.v1';
  static const _displayNameKey = 'yakson.demo.display_name';
  final _prefs = SharedPreferencesAsync();
  final _saved = <String, DoseLog>{};
  late final StreamSubscription<Uri> _links;
  bool _loaded = false;
  _LoadIssue? _loadIssue;
  bool _saving = false;
  bool _family = false;
  int _tab = 0;
  int _previewHour = 8;
  int _previewMinute = 12;
  String _guardian = '딸';
  String _displayName = '';
  Dose? _confirm;
  DoseMethod _method = DoseMethod.button;
  BannerData? _banner;
  Uri? _pending;
  MaterialPageRoute<void>? _scanRoute;

  DateTime get _now {
    final today = DateTime.now();
    return DateTime(
      today.year,
      today.month,
      today.day,
      _previewHour,
      _previewMinute,
    );
  }

  DosePlan get _plan {
    final now = _now;
    final dawn = Dose(now, DoseSlot.dawn);
    return DosePlan(now, {
      dawn.id: DoseLog(
        dawn.due.add(const Duration(minutes: 4)),
        DoseMethod.button,
      ),
      ..._saved,
    });
  }

  @override
  void initState() {
    super.initState();
    _links = widget.links.listen(
      (tag) {
        if (!_loaded || _saving) {
          _pending = tag;
        } else {
          _onTag(tag);
        }
      },
      onError: (Object error) {
        if (mounted && _loaded && !_saving) _onTag(null);
      },
    );
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loadIssue != null) setState(() => _loadIssue = null);
    try {
      final values = await _prefs.getAll(
        allowList: {_storageKey, _displayNameKey},
      );
      final loaded = _decodeLogs(values[_storageKey]);
      final name = values[_displayNameKey];
      if (!mounted) return;
      setState(() {
        _saved
          ..clear()
          ..addAll(loaded);
        _loaded = true;
        _displayName = name is String ? name.trim() : '';
      });
      _receivePending();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loadIssue = error is FormatException
            ? _LoadIssue.corrupted
            : _LoadIssue.unavailable;
      });
    }
  }

  Map<String, DoseLog> _decodeLogs(Object? raw) {
    if (raw == null) return {};
    if (raw is! String) throw const FormatException('Invalid log storage type');
    final rows = jsonDecode(raw);
    if (rows is! Map<String, dynamic>) {
      throw const FormatException('Invalid log collection');
    }

    final logs = <String, DoseLog>{};
    final methods = DoseMethod.values.asNameMap();
    for (final row in rows.entries) {
      if (row.value case {
        'at': final String at,
        'method': final String method,
      }) {
        final timestamp = DateTime.tryParse(at);
        final source = methods[method];
        if (timestamp != null && source != null) {
          logs[row.key] = DoseLog(timestamp, source);
          continue;
        }
      }
      throw const FormatException('Invalid dose log');
    }
    return logs;
  }

  Future<void> _resetCorruptLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('체험 복약 기록을 초기화할까요?'),
        content: const Text('이 기기에 저장된 체험 복약 기록이 삭제돼요.'),
        actions: [
          YaksonButton(
            '취소',
            minHeight: 56,
            background: YaksonColor.neutral,
            foreground: YaksonColor.primary,
            onPressed: () => Navigator.pop(context),
          ),
          YaksonButton(
            '기록 초기화',
            minHeight: 56,
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;

    setState(() => _loadIssue = null);
    try {
      await _prefs.remove(_storageKey);
    } on Object {
      if (!mounted) return;
      setState(() => _loadIssue = _LoadIssue.corrupted);
      _notice('기록을 초기화할 수 없어요. 다시 시도해 주세요.');
      return;
    }
    if (mounted) await _load();
  }

  void _receivePending() {
    final pending = _pending;
    _pending = null;
    if (pending != null) _onTag(pending);
  }

  void _onTag(Uri? tag) {
    final scan = _scanRoute;
    if (scan != null && scan.isActive) {
      scan.navigator?.removeRoute(scan);
    }
    final plan = _plan;
    final result = plan.read(tag, tagHost);
    final dose = result.dose;
    setState(() {
      _family = false;
      _tab = 0;
      _confirm = null;
      _banner = switch (result.state) {
        TagState.unknown => (
          title: '등록되지 않은 약통이에요',
          detail: '체험용 약통의 스티커를 확인해 주세요.',
          state: result.state,
        ),
        TagState.outsideWindow => (
          title: '아직 ${dose!.slot.label} 약 시간이 아니에요',
          detail: clockText(dose.due, period: true),
          state: result.state,
        ),
        TagState.alreadyRecorded => (
          title:
              '${dose!.slot.label} 약은 ${clockText(plan.records[dose.id]!.at)}에 드셨어요',
          detail:
              '다음 약 · ${plan.next.slot.label} ${clockText(plan.next.due, period: true)}',
          state: result.state,
        ),
        TagState.ready => null,
      };
      if (result.state == TagState.ready) {
        _confirm = dose;
        _method = DoseMethod.nfc;
      }
    });
  }

  void _open(Dose dose) => setState(() {
    _confirm = dose;
    _method = DoseMethod.button;
  });

  Future<void> _save() async {
    final dose = _confirm;
    if (dose == null || _saving) return;
    final plan = _plan;
    if (plan.records.containsKey(dose.id) || !dose.isOpen(plan.now)) {
      _onTag(demoTag);
      return;
    }

    setState(() => _saving = true);
    final log = DoseLog(plan.now, _method);
    final updated = {..._saved, dose.id: log}
      ..removeWhere(
        (key, value) =>
            value.at.isBefore(plan.now.subtract(const Duration(days: 30))),
      );
    try {
      await _prefs.setString(
        _storageKey,
        jsonEncode(updated.map((key, value) => MapEntry(key, value.toJson()))),
      );
      if (!mounted) return;
      setState(() {
        _saved
          ..clear()
          ..addAll(updated);
        _confirm = null;
        _saving = false;
        _banner = (
          title: '${dose.slot.label} 약 기록했어요',
          detail: '이 기기의 가족 체험 화면에서도 볼 수 있어요.',
          state: TagState.ready,
        );
      });
      _receivePending();
    } on Object {
      if (!mounted) return;
      setState(() => _saving = false);
      _notice('기록을 저장할 수 없어요. 다시 시도해 주세요.');
    }
  }

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _startScan() async {
    final route = MaterialPageRoute<void>(
      builder: (_) => ScanPage(onScan: _onTag),
    );
    _scanRoute = route;
    await Navigator.of(context).push(route);
    if (_scanRoute == route) _scanRoute = null;
  }

  Future<void> _startHelp() async {
    final rehearsed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _HelpDialog(),
    );
    if (rehearsed == true && mounted) {
      _notice('긴급 요청 연습이 끝났어요. 발신이나 메시지 전송은 없었어요.');
    }
  }

  Future<void> _settings() async {
    final editName = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('체험 설정', style: type(28, w: FontWeight.w800)),
              const SizedBox(height: 12),
              Text('표시 이름, 예시 시간, 보호자 호칭을 바꿀 수 있어요.', style: type(18)),
              const SizedBox(height: 12),
              YaksonButton(
                '표시 이름·호칭 바꾸기',
                minHeight: 56,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () => Navigator.pop(context, true),
              ),
              const SizedBox(height: 16),
              for (final entry in [
                (8, 12, '오전 8:12'),
                (12, 0, '오후 12:00'),
                (18, 12, '오후 6:12'),
              ]) ...[
                YaksonButton(
                  entry.$3,
                  minHeight: 56,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () {
                    setState(() {
                      _previewHour = entry.$1;
                      _previewMinute = entry.$2;
                      _banner = null;
                    });
                    Navigator.pop(context);
                  },
                ),
                const SizedBox(height: 8),
              ],
              for (final name in ['딸', '아들', '손주', '약사님']) ...[
                YaksonButton(
                  '보호자 호칭 · $name',
                  minHeight: 56,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () {
                    setState(() => _guardian = name);
                    Navigator.pop(context);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),
      ),
    );
    if (mounted && editName == true) await _editDisplayName();
  }

  Future<void> _editDisplayName() async {
    var draft = _displayName;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('표시 이름·호칭'),
        content: TextFormField(
          initialValue: draft,
          maxLength: 20,
          textCapitalization: TextCapitalization.words,
          onChanged: (value) => draft = value,
          decoration: const InputDecoration(
            labelText: '이름 또는 호칭',
            helperText: '비워두면 기본 호칭을 사용해요.',
            helperMaxLines: 2,
          ),
        ),
        actions: [
          YaksonButton(
            '취소',
            minHeight: 56,
            background: YaksonColor.neutral,
            foreground: YaksonColor.primary,
            onPressed: () => Navigator.pop(context),
          ),
          YaksonButton(
            '저장',
            minHeight: 56,
            onPressed: () => Navigator.pop(context, draft.trim()),
          ),
        ],
      ),
    );
    if (!mounted || name == null) return;
    try {
      await _prefs.setString(_displayNameKey, name);
      if (mounted) setState(() => _displayName = name);
    } on Object {
      if (mounted) _notice('표시 이름을 저장할 수 없어요. 다시 시도해 주세요.');
    }
  }

  @override
  void dispose() {
    unawaited(_links.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      final issue = _loadIssue;
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: issue == null
                ? const CircularProgressIndicator()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          issue == _LoadIssue.corrupted
                              ? '체험 복약 기록이 손상됐어요.'
                              : '체험 복약 기록을 불러올 수 없어요.',
                          style: type(22, w: FontWeight.w800),
                        ),
                        const SizedBox(height: 16),
                        YaksonButton('다시 불러오기', onPressed: _load),
                        if (issue == _LoadIssue.corrupted) ...[
                          const SizedBox(height: 12),
                          YaksonButton(
                            '체험 기록 초기화',
                            background: YaksonColor.surface,
                            foreground: YaksonColor.dangerText,
                            onPressed: _resetCorruptLogs,
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      );
    }
    final dose = _confirm;
    return Scaffold(
      body: SafeArea(
        child: dose != null
            ? DoseConfirm(
                dose: dose,
                onSave: _saving ? null : _save,
                onCancel: _saving
                    ? null
                    : () => setState(() => _confirm = null),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text(
                          '약손케어 체험판',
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
                        ? _Family(
                            plan: _plan,
                            guardian: _guardian,
                            displayName: _displayName.isEmpty
                                ? '엄마'
                                : _displayName,
                            onSettings: _settings,
                          )
                        : _tab == 0
                        ? SeniorHome(
                            plan: _plan,
                            banner: _banner,
                            guardian: _guardian,
                            displayName: _displayName.isEmpty
                                ? '어머님'
                                : _displayName,
                            onConfirm: _open,
                            onCall: () => _notice(
                              '$_guardian에게 전화하는 기능은 체험판에서 연결되지 않아요.',
                            ),
                            onHelp: _startHelp,
                          )
                        : _Cabinet(onScan: _startScan, onSettings: _settings),
                  ),
                ],
              ),
      ),
      bottomNavigationBar: dose != null || _family ? null : _navigation(),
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

class _Cabinet extends StatelessWidget {
  const _Cabinet({required this.onScan, required this.onSettings});

  final VoidCallback onScan;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('내 약통', style: type(32, w: FontWeight.w800)),
            Text('체험용 약통 1개', style: type(18, c: YaksonColor.secondary)),
          ],
        ),
      ),
      CardSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('초록 스티커 약통', style: type(22, w: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              '약통의 NFC 스티커로 오늘 복약 기록을 남기는 흐름을 체험할 수 있어요.',
              style: type(20, c: YaksonColor.secondary),
            ),
            const SizedBox(height: 20),
            YaksonButton('약통 태그 읽기', onPressed: onScan),
          ],
        ),
      ),
      const SizedBox(height: 12),
      CardSurface(
        child: Text(
          '약사가 확인한 약 정보가 등록되면 여기에 표시돼요.',
          style: type(20, c: YaksonColor.secondary),
        ),
      ),
      const SizedBox(height: 12),
      YaksonButton(
        '체험 설정',
        minHeight: 56,
        onPressed: onSettings,
        background: YaksonColor.surface,
        foreground: YaksonColor.primary,
      ),
    ],
  );
}

class _Family extends StatelessWidget {
  const _Family({
    required this.plan,
    required this.guardian,
    required this.displayName,
    required this.onSettings,
  });

  final DosePlan plan;
  final String guardian;
  final String displayName;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final doses = plan.today;
    final count = doses
        .where((dose) => plan.records.containsKey(dose.id))
        .length;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
          child: Text(
            '$displayName · 가족 화면',
            style: type(24, w: FontWeight.w800),
          ),
        ),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '오늘 복약',
                style: type(18, w: FontWeight.w800, c: YaksonColor.secondary),
              ),
              Text(
                '$count / ${doses.length}회',
                style: type(44, w: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (final dose in doses)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: plan.records.containsKey(dose.id)
                                ? YaksonColor.brand
                                : plan.isMissed(dose)
                                ? YaksonColor.warning
                                : YaksonColor.line,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const SizedBox(height: 8),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              for (final dose in doses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: DoseRow(dose: dose, plan: plan),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('대표 보호자 · $guardian', style: type(20, w: FontWeight.w800)),
              const SizedBox(height: 8),
              Text('현재 이 기기의 예시 복약 기록을 보고 있어요.', style: type(18)),
              const SizedBox(height: 12),
              YaksonButton(
                '체험 설정',
                onPressed: onSettings,
                minHeight: 56,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HelpDialog extends StatefulWidget {
  const _HelpDialog();

  @override
  State<_HelpDialog> createState() => _HelpDialogState();
}

class _HelpDialogState extends State<_HelpDialog> {
  late final Timer _timer;
  int _remaining = 5;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remaining == 1) {
        _close(true);
      } else {
        setState(() => _remaining--);
      }
    });
  }

  void _close(bool completed) {
    _timer.cancel();
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(completed);
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _timer.cancel();
    },
    child: AlertDialog(
      backgroundColor: YaksonColor.dangerText,
      scrollable: true,
      title: Text(
        '긴급 요청 연습',
        style: type(28, w: FontWeight.w800, c: YaksonColor.onColor),
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              '$_remaining초',
              textAlign: TextAlign.center,
              style: type(56, w: FontWeight.w800, c: YaksonColor.onColor),
            ),
          ),
          Text(
            '체험판에서는 실제 연락이 전송되지 않아요.',
            style: type(18, c: YaksonColor.onColor),
          ),
          const SizedBox(height: 16),
          YaksonButton(
            '취소',
            onPressed: () => _close(false),
            background: YaksonColor.surface,
            foreground: YaksonColor.dangerText,
          ),
          const SizedBox(height: 8),
          YaksonButton(
            '연습 완료',
            onPressed: () => _close(true),
            minHeight: 56,
            background: YaksonColor.dangerText,
          ),
        ],
      ),
    ),
  );
}
