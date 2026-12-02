import 'package:flutter/material.dart';

import 'dose.dart';
import 'tokens.dart';

class SeniorHome extends StatelessWidget {
  const SeniorHome({
    super.key,
    required this.now,
    required this.name,
    required this.today,
    required this.upcoming,
    required this.hasMedicine,
    required this.guardianLabel,
    required this.onAdd,
    required this.onGuardian,
    required this.onEmergency,
    required this.onRecord,
  });

  final DateTime now;
  final String name;
  final List<Dose> today;
  final List<Dose> upcoming;
  final bool hasMedicine;
  final String guardianLabel;
  final VoidCallback onAdd;
  final VoidCallback onGuardian;
  final VoidCallback onEmergency;
  final ValueChanged<List<Dose>> onRecord;

  @override
  Widget build(BuildContext context) {
    final next = upcoming.firstOrNull;
    final group = next == null
        ? const <Dose>[]
        : upcoming.where((dose) => dose.due == next.due).toList();
    final recordable = group.where((dose) => dose.canRecord(now)).toList();
    final suffix = next == null || calendarDay(next.due) == calendarDay(now)
        ? ''
        : next.due.isBefore(calendarDay(now))
        ? '어제 '
        : '내일 ';
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${now.month}월 ${now.day}일 ${weekdays[now.weekday - 1]}요일',
                style: type(18, c: YaksonColor.secondary),
              ),
              Text(
                '$name, ${now.hour < 12 ? '좋은 아침이에요' : '안녕하세요'}',
                style: type(30, w: FontWeight.w800),
              ),
            ],
          ),
        ),
        CardSurface(
          color: YaksonColor.brandSubtle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (next == null) ...[
                Text(
                  hasMedicine ? '예정된 약이 없어요' : '등록한 약이 없어요',
                  style: type(28, w: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                Text(
                  '약 이름과 복용 시간을 등록하면 여기에 보여요.',
                  style: type(18, c: YaksonColor.body),
                ),
                const SizedBox(height: 16),
                YaksonButton('약 등록하기', onPressed: onAdd),
              ] else ...[
                Text(
                  next.canRecord(now) ? '기록할 수 있는 약' : '다음 약',
                  style: type(
                    20,
                    w: FontWeight.w800,
                    c: YaksonColor.brandStrong,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '$suffix${clockText(next.due)}',
                  style: type(44, w: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  group.map((dose) => dose.name).join(' · '),
                  style: type(22),
                ),
                if (recordable.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  YaksonButton(
                    '약 먹었어요',
                    onPressed: () => onRecord(recordable),
                    icon: figmaIcon('home_imgicon', 24),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, size) {
            final stacked =
                size.maxWidth < 320 ||
                MediaQuery.textScalerOf(context).scale(20) > 30;
            final guardian = YaksonButton(
              guardianLabel,
              onPressed: onGuardian,
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              size: 20,
            );
            final emergency = YaksonButton(
              '도와주세요\n119 전화',
              onPressed: onEmergency,
              background: YaksonColor.dangerSubtle,
              foreground: YaksonColor.dangerText,
              size: 20,
            );
            return stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [guardian, const SizedBox(height: 10), emergency],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: guardian),
                      const SizedBox(width: 10),
                      Expanded(child: emergency),
                    ],
                  );
          },
        ),
        const SizedBox(height: 12),
        if (today.isNotEmpty)
          CardSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('오늘 먹을 약', style: type(22, w: FontWeight.w800)),
                const SizedBox(height: 8),
                for (final dose in today)
                  DoseRow(
                    dose: dose,
                    now: now,
                    onRecord: dose.canRecord(now)
                        ? () => onRecord([dose])
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class DoseRow extends StatelessWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.now,
    this.onRecord,
  });

  final Dose dose;
  final DateTime now;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final (label, color, background) = switch (dose.status(now)) {
      DoseStatus.taken => (
        '먹음',
        YaksonColor.brandStrong,
        YaksonColor.brandSubtle,
      ),
      DoseStatus.missed => (
        '놓침',
        YaksonColor.warningText,
        YaksonColor.warningSubtle,
      ),
      DoseStatus.scheduled => (
        '예정',
        YaksonColor.secondary,
        YaksonColor.neutral,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(dose.name, style: type(20, w: FontWeight.w700)),
              CardSurface(
                color: background,
                radius: 14,
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                child: Text(
                  label,
                  style: type(18, c: color, w: FontWeight.w700),
                ),
              ),
            ],
          ),
          Text(clockText(dose.due), style: type(18, c: YaksonColor.secondary)),
          if (onRecord != null) ...[
            const SizedBox(height: 8),
            YaksonButton(
              '${dose.name} 기록',
              minHeight: 56,
              size: 18,
              background: YaksonColor.brandSubtle,
              foreground: YaksonColor.brandStrong,
              onPressed: onRecord,
            ),
          ],
        ],
      ),
    );
  }
}

class MedicineList extends StatelessWidget {
  const MedicineList({
    super.key,
    required this.medicines,
    required this.onAdd,
    required this.onEdit,
    required this.onStop,
  });

  final List<Medicine> medicines;
  final VoidCallback onAdd;
  final ValueChanged<Medicine> onEdit;
  final ValueChanged<Medicine> onStop;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Text('내 약', style: type(32, w: FontWeight.w800)),
      ),
      YaksonButton('약 등록하기', onPressed: onAdd),
      const SizedBox(height: 12),
      if (medicines.isEmpty)
        CardSurface(child: Text('등록한 약이 없어요.', style: type(20))),
      for (final medicine in medicines) ...[
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(medicine.name, style: type(24, w: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                medicine.active
                    ? medicine.schedules
                          .map((schedule) => timeText(schedule.minute))
                          .join(' · ')
                    : '일정 중지됨',
                style: type(18, c: YaksonColor.secondary),
              ),
              if (medicine.note.isNotEmpty)
                Text(medicine.note, style: type(18)),
              const SizedBox(height: 12),
              YaksonButton(
                medicine.active ? '약 정보 수정' : '수정하고 일정 시작',
                minHeight: 56,
                size: 18,
                background: YaksonColor.neutral,
                foreground: YaksonColor.primary,
                onPressed: () => onEdit(medicine),
              ),
              if (medicine.active) ...[
                const SizedBox(height: 8),
                YaksonButton(
                  '일정 중지',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.surface,
                  foreground: YaksonColor.dangerText,
                  onPressed: () => onStop(medicine),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    ],
  );
}

class FamilyPage extends StatelessWidget {
  const FamilyPage({
    super.key,
    required this.name,
    required this.now,
    required this.doses,
  });

  final String name;
  final DateTime now;
  final List<Dose> doses;

  @override
  Widget build(BuildContext context) {
    final taken = doses
        .where((dose) => dose.status(now) == DoseStatus.taken)
        .length;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('$name · 가족 화면', style: type(28, w: FontWeight.w800)),
        ),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘 복약', style: type(22, w: FontWeight.w800)),
              Text(
                '$taken / ${doses.length}회',
                style: type(40, w: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                '이 기기에 저장한 기록이에요.',
                style: type(18, c: YaksonColor.secondary),
              ),
              for (final dose in doses) DoseRow(dose: dose, now: now),
            ],
          ),
        ),
      ],
    );
  }
}
