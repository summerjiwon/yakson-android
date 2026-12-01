import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'dose.dart';
import 'tokens.dart';

typedef BannerData = ({String title, String detail, TagState state});

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

class SeniorHome extends StatelessWidget {
  const SeniorHome({
    super.key,
    required this.plan,
    required this.banner,
    required this.onConfirm,
    required this.onCall,
    required this.onHelp,
    required this.guardian,
    required this.displayName,
  });

  final DosePlan plan;
  final BannerData? banner;
  final ValueChanged<Dose> onConfirm;
  final VoidCallback onCall;
  final VoidCallback onHelp;
  final String guardian;
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final today = plan.now;
    final greeting = today.hour < 12 ? '좋은 아침이에요' : '안녕하세요';
    final doses = plan.today;
    final next = plan.next;
    final isOpen = plan.active?.id == next.id;
    final notice = banner;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${today.month}월 ${today.day}일 ${_weekdays[today.weekday - 1]}요일',
                style: type(18, c: YaksonColor.secondary),
              ),
              Text(
                '$displayName, $greeting',
                style: type(28, w: FontWeight.w800),
              ),
            ],
          ),
        ),
        if (notice != null) ...[
          _HomeBanner(notice),
          const SizedBox(height: 12),
        ],
        _NextCard(
          plan: plan,
          dose: next,
          isOpen: isOpen,
          onTap: () => onConfirm(next),
        ),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘 먹을 약', style: type(20, w: FontWeight.w800)),
              const SizedBox(height: 12),
              for (final dose in doses)
                Padding(
                  padding: EdgeInsets.only(bottom: dose == doses.last ? 0 : 12),
                  child: DoseRow(
                    dose: dose,
                    plan: plan,
                    isNext: dose.id == next.id,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, limits) {
            final stacked =
                MediaQuery.textScalerOf(context).scale(22) >
                limits.maxWidth / 13;
            final call = YaksonButton(
              '$guardian에게 전화',
              onPressed: onCall,
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
            );
            final help = HoldHelpButton(onHeld: onHelp);
            return stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [call, const SizedBox(height: 12), help],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: call),
                      const SizedBox(width: 12),
                      Expanded(child: help),
                    ],
                  );
          },
        ),
      ],
    );
  }
}

class _HomeBanner extends StatelessWidget {
  const _HomeBanner(this.data);

  final BannerData data;

  @override
  Widget build(BuildContext context) {
    final success = data.state == TagState.ready;
    final repeat = data.state == TagState.alreadyRecorded;
    return Semantics(
      liveRegion: true,
      child: CardSurface(
        color: repeat ? YaksonColor.warningSubtle : YaksonColor.surface,
        radius: 22,
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            if (success)
              CircleAvatar(
                radius: 18,
                backgroundColor: YaksonColor.brand,
                child: figmaIcon('saved_imgiconcheck', 22),
              )
            else if (repeat)
              figmaIcon('repeat_imgwarningicon', 32)
            else
              const Icon(Icons.info_outline, color: YaksonColor.secondary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(data.title, style: type(18, w: FontWeight.w800)),
                  if (data.detail.isNotEmpty)
                    Text(
                      data.detail,
                      style: type(
                        18,
                        c: repeat
                            ? YaksonColor.warningText
                            : YaksonColor.secondary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.plan,
    required this.dose,
    required this.isOpen,
    required this.onTap,
  });

  final DosePlan plan;
  final Dose dose;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final minutes = math.max(0, dose.due.difference(plan.now).inMinutes);
    final countdown = minutes >= 60
        ? '${minutes ~/ 60}시간 ${minutes % 60}분'
        : '$minutes분';
    final clock = clockText(dose.due, period: true);
    final largerText = MediaQuery.textScalerOf(context).scale(24) > 30;
    final face = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isOpen
                    ? (minutes == 0 ? '지금은 복약 시간' : '다음 약까지')
                    : '다음 약 · ${dose.slot.label}',
                style: type(20, w: FontWeight.w800, c: YaksonColor.brandStrong),
              ),
              const SizedBox(height: 4),
              if (isOpen && minutes > 0)
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$minutes',
                        style: type(76, w: FontWeight.w800, height: 1.06),
                      ),
                      TextSpan(
                        text: '분',
                        style: type(36, w: FontWeight.w800),
                      ),
                    ],
                  ),
                )
              else
                Text(
                  clock,
                  style: type(
                    largerText ? 44 : 60,
                    w: FontWeight.w800,
                    height: 1.08,
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                isOpen
                    ? '${dose.slot.label} 약 · 예시 일정'
                    : '$countdown 뒤 · 예시 일정',
                style: type(22, c: YaksonColor.body),
              ),
            ],
          ),
        ),
        if (isOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: YaksonColor.brand,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 18,
                ),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    figmaIcon('home_imgicon', 36),
                    Text(
                      '약 먹었어요',
                      style: type(
                        32,
                        w: FontWeight.w800,
                        c: YaksonColor.onColor,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
    return Material(
      color: YaksonColor.brandSubtle,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: isOpen
          ? Semantics(
              button: true,
              label: '${dose.slot.label} 약 먹었어요',
              child: InkWell(onTap: onTap, child: face),
            )
          : face,
    );
  }
}

class DoseRow extends StatelessWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.plan,
    this.isNext = false,
  });

  final Dose dose;
  final DosePlan plan;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final record = plan.records[dose.id];
    final missed = plan.isMissed(dose);
    final (color, status, statusColor) = switch ((record, missed, isNext)) {
      (final DoseLog taken, _, _) => (
        YaksonColor.brandSubtle,
        '${clockText(taken.at)} 먹음',
        YaksonColor.brandStrong,
      ),
      (_, true, _) => (
        YaksonColor.warningSubtle,
        '놓침 · ${clockText(dose.due)}',
        YaksonColor.warningText,
      ),
      (_, _, final next) => (
        next ? YaksonColor.brand : YaksonColor.neutral,
        clockText(dose.due),
        YaksonColor.secondary,
      ),
    };
    return Row(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: color,
          child: record != null
              ? figmaIcon(
                  'saved_imgiconcheck',
                  22,
                  color: YaksonColor.brandStrong,
                )
              : Text(
                  '${dose.slot.index + 1}',
                  textScaler: TextScaler.noScaling,
                  style: type(
                    18,
                    w: FontWeight.w800,
                    c: isNext ? YaksonColor.onColor : YaksonColor.secondary,
                  ),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('${dose.slot.label} 약', style: type(20, w: FontWeight.w700)),
              Text(
                status,
                style: type(18, w: FontWeight.w700, c: statusColor),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class HoldHelpButton extends StatefulWidget {
  const HoldHelpButton({super.key, required this.onHeld});

  final VoidCallback onHeld;

  @override
  State<HoldHelpButton> createState() => _HoldHelpButtonState();
}

class _HoldHelpButtonState extends State<HoldHelpButton> {
  Timer? _hold;
  int? _pointer;
  Offset? _origin;
  bool _completed = false;

  void _onStart(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _origin = event.position;
    _completed = false;
    setState(() {});
    _hold = Timer(const Duration(seconds: 3), _finish);
  }

  void _finish() {
    _completed = true;
    _reset();
    if (mounted) widget.onHeld();
  }

  void _reset() {
    _hold?.cancel();
    _hold = null;
    _origin = null;
    _pointer = null;
    if (mounted) setState(() {});
  }

  void _hint() => ScaffoldMessenger.of(
    context,
  ).showSnackBar(const SnackBar(content: Text('3초 동안 꾹 눌러 주세요')));

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '도와주세요',
    hint: '3초 꾹 누르기',
    onTap: _hint,
    onLongPress: widget.onHeld,
    child: ExcludeSemantics(
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _onStart,
        onPointerMove: (event) {
          if (event.pointer == _pointer &&
              (event.position - _origin!).distance > 20) {
            _reset();
          }
        },
        onPointerCancel: (_) => _reset(),
        onPointerUp: (event) {
          if (event.pointer != _pointer) return;
          _reset();
          if (!_completed) _hint();
        },
        child: CardSurface(
          color: YaksonColor.dangerSubtle,
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '도와주세요',
                  textAlign: TextAlign.center,
                  style: type(
                    22,
                    w: FontWeight.w800,
                    c: YaksonColor.dangerText,
                  ),
                ),
                if (_hold == null)
                  Text(
                    '3초 꾹 누르기',
                    textAlign: TextAlign.center,
                    style: type(16, c: YaksonColor.dangerText),
                  )
                else
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(seconds: 3),
                    builder: (context, value, child) => LinearProgressIndicator(
                      value: value,
                      color: YaksonColor.dangerText,
                      backgroundColor: YaksonColor.surface,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class DoseConfirm extends StatelessWidget {
  const DoseConfirm({
    super.key,
    required this.dose,
    required this.onSave,
    required this.onCancel,
  });

  final Dose dose;
  final VoidCallback? onSave;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: YaksonColor.surface,
    child: LayoutBuilder(
      builder: (context, limits) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 40, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${dose.slot.label} 약 시간 · ${clockText(dose.due)}',
                      style: type(
                        20,
                        w: FontWeight.w800,
                        c: YaksonColor.brandStrong,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '예시 복약 기록을\n남겨 주세요',
                      style: type(34, w: FontWeight.w800),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final pill in dose.slot.pills)
                          CardSurface(
                            color: YaksonColor.line,
                            radius: 999,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            child: Text(
                              pill,
                              style: type(
                                18,
                                w: FontWeight.w700,
                                c: YaksonColor.body,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: onSave,
                style: FilledButton.styleFrom(
                  backgroundColor: YaksonColor.brand,
                  foregroundColor: YaksonColor.onColor,
                  minimumSize: Size(56, math.max(280, limits.maxHeight - 322)),
                  padding: const EdgeInsets.all(24),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(36),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 66,
                      backgroundColor: YaksonColor.onColor.withValues(
                        alpha: .18,
                      ),
                      child: figmaIcon('confirm_imgiconcheck', 80),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      onSave == null ? '기록 중…' : '약 먹었어요',
                      textAlign: TextAlign.center,
                      style: type(
                        44,
                        w: FontWeight.w800,
                        c: YaksonColor.onColor,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '아무 곳이나 눌러도 돼요',
                      textAlign: TextAlign.center,
                      style: type(18, c: YaksonColor.onColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              YaksonButton(
                '나중에 먹을게요',
                onPressed: onCancel,
                minHeight: 56,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                size: 18,
                radius: 12,
              ),
            ],
          ),
        );
      },
    ),
  );
}
