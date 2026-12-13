import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'boogi.dart';
import 'dose.dart';
import 'family_ui.dart';
import 'health.dart';
import 'interactions.dart';
import 'medicine_group.dart';
import 'preferences.dart';
import 'tokens.dart';

const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

/// 오늘 약: the medicines for today, opened from 부기's stage. 부기 stays on
/// the first screen, so this page only lists, records and helps.
class SeniorHome extends StatelessWidget {
  const SeniorHome({
    super.key,
    required this.now,
    required this.today,
    required this.upcoming,
    required this.hasMedicine,
    required this.guardianLabel,
    required this.onAdd,
    required this.onGuardian,
    required this.onEmergency,
    required this.onRecord,
    this.refills = const [],
    this.groupOf = guessDoseGroup,
  });

  final DateTime now;
  final List<Dose> today;
  final List<Dose> upcoming;
  final bool hasMedicine;
  final String guardianLabel;

  /// Registers medicines, from a photo of a medicine bag or prescription.
  final VoidCallback onAdd;
  final VoidCallback onGuardian;
  final VoidCallback onEmergency;
  final ValueChanged<List<Dose>> onRecord;

  /// Medicines running out in three days or less.
  final List<Medicine> refills;

  /// What each dose's medicine is for, to show doses in groups.
  final MedicineGroup Function(Dose dose) groupOf;

  @override
  Widget build(BuildContext context) {
    final next = upcoming.firstOrNull;
    final group = next == null
        ? const <Dose>[]
        : upcoming.where((dose) => dose.due == next.due).toList();
    final recordable = group.where((dose) => dose.canRecord(now)).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Text(
            '${now.month}월 ${now.day}일 ${_weekdays[now.weekday - 1]}요일',
            style: type(18, c: YaksonColor.secondary),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Text('오늘 약', style: type(32, w: FontWeight.w800)),
        ),
        if (refills.isNotEmpty) ...[
          RefillCard(medicines: refills, now: now),
          const SizedBox(height: 12),
        ],
        _NextCard(
          now: now,
          doses: group,
          hasMedicine: hasMedicine,
          action: next == null
              ? onAdd
              : recordable.isEmpty
              ? null
              : () => onRecord(recordable),
          groupOf: groupOf,
        ),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘 먹을 약', style: type(20, w: FontWeight.w800)),
              const SizedBox(height: 12),
              if (today.isEmpty)
                Text(
                  '오늘 등록된 복약 일정이 없어요.',
                  style: type(18, c: YaksonColor.secondary),
                )
              else
                for (final (index, slot) in doseSlots(today).indexed)
                  Padding(
                    padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                    child: DoseSlotRow(
                      doses: slot,
                      now: now,
                      index: index + 1,
                      groupOf: groupOf,
                      isNext: slot.any(
                        (dose) =>
                            recordable.any((next) => next.key == dose.key),
                      ),
                      onRecord: slot.any((dose) => dose.canRecord(now))
                          ? () => onRecord([
                              for (final dose in slot)
                                if (dose.canRecord(now)) dose,
                            ])
                          : null,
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
              guardianLabel,
              onPressed: onGuardian,
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
            );
            final help = YaksonButton(
              '도와주세요',
              subtitle: '119 전화',
              onPressed: onEmergency,
              background: YaksonColor.dangerSubtle,
              foreground: YaksonColor.dangerText,
            );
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

class _NextCard extends StatelessWidget {
  const _NextCard({
    required this.now,
    required this.doses,
    required this.hasMedicine,
    required this.action,
    this.groupOf = guessDoseGroup,
  });

  final DateTime now;
  final List<Dose> doses;
  final MedicineGroup Function(Dose dose) groupOf;
  final bool hasMedicine;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) {
    final dose = doses.firstOrNull;
    final minutes = dose == null
        ? 0
        : math.max(0, (dose.due.difference(now).inSeconds / 60).ceil());
    final largeText = MediaQuery.textScalerOf(context).scale(24) > 30;
    final label = dose == null || minutes > 0 && action != null
        ? '다음 약까지'
        : action != null
        ? '지금은 복약 시간'
        : '다음 약';
    final dayLabel = dose == null || calendarDay(dose.due) == calendarDay(now)
        ? ''
        : dose.due.isBefore(calendarDay(now))
        ? '어제 '
        : '내일 ';
    final names = doses.length <= 2
        ? doses.map((item) => item.name).join(' · ')
        : groupSummary(groupBy<Dose>(doses, groupOf));
    final countDown = dose != null && minutes > 0 && action != null;
    final face = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: type(20, w: FontWeight.w800, c: YaksonColor.brandStrong),
              ),
              const SizedBox(height: 4),
              if (dose == null)
                Text('—', style: type(76, w: FontWeight.w800, height: 1.06))
              else if (countDown)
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
                  '$dayLabel${clockText(dose.due)}',
                  style: type(
                    largeText ? 44 : 60,
                    w: FontWeight.w800,
                    height: 1.08,
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                dose == null
                    ? (hasMedicine ? '예정된 약이 없어요' : '등록한 약이 없어요')
                    : names,
                style: type(22, c: YaksonColor.body),
              ),
            ],
          ),
        ),
        if (action != null)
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
                  runSpacing: 4,
                  children: [
                    if (dose != null) figmaIcon('home_imgicon', 36),
                    Text(
                      dose == null ? '약 등록하기' : '약 먹었어요',
                      textAlign: TextAlign.center,
                      style: type(
                        32,
                        w: FontWeight.w800,
                        c: YaksonColor.onColor,
                      ),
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
      child: action == null ? face : InkWell(onTap: action, child: face),
    );
  }
}

String _runOut(int days) => days < 0
    ? '약이 떨어졌어요.'
    : days == 0
    ? '오늘 약이 떨어져요.'
    : '$days일 뒤 약이 떨어져요.';

/// The group of a dose when only its name is known.
MedicineGroup guessDoseGroup(Dose dose) =>
    guessGroup(dose.name) ?? MedicineGroup.other;

/// Doses taken at the same time, in time order.
List<List<Dose>> doseSlots(Iterable<Dose> doses) {
  final slots = <DateTime, List<Dose>>{};
  for (final dose in doses) {
    slots.putIfAbsent(dose.due, () => []).add(dose);
  }
  final times = slots.keys.toList()..sort();
  return [for (final time in times) slots[time]!];
}

/// "당뇨약: 슈가메트서방정, 듀비메트서방정", or just the name when the
/// name already says what it is.
String groupLine(MedicineGroup group, List<String> names) {
  final unique = names.toSet().toList();
  if (unique.length == 1 && unique.first.replaceAll(' ', '') == group.label) {
    return unique.first;
  }
  return '${group.label}: ${unique.join(', ')}';
}

/// Medicines running out soon, in one card: grouped by the day they run
/// out and by what they are for.
class RefillCard extends StatelessWidget {
  const RefillCard({super.key, required this.medicines, required this.now});

  final List<Medicine> medicines;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final byDays = <int, List<Medicine>>{};
    for (final medicine in medicines) {
      if (medicine.daysLeft(now) case final int days) {
        byDays.putIfAbsent(days, () => []).add(medicine);
      }
    }
    final days = byDays.keys.toList()..sort();
    return CardSurface(
      radius: 22,
      color: YaksonColor.warningSubtle,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '약이 곧 떨어져요',
            style: type(21, w: FontWeight.w800, c: YaksonColor.warningText),
          ),
          for (final left in days) ...[
            const SizedBox(height: 10),
            Text(
              left < 0
                  ? '이미 떨어진 약'
                  : left == 0
                  ? '오늘 떨어지는 약'
                  : '$left일 뒤 떨어지는 약',
              style: type(19, w: FontWeight.w800, c: YaksonColor.warningText),
            ),
            for (final (group, list) in groupBy(
              byDays[left]!,
              (Medicine medicine) => medicine.kind,
            ))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '· ${groupLine(group, [for (final item in list) item.name])}',
                  style: type(18, c: YaksonColor.body),
                ),
              ),
          ],
          const SizedBox(height: 10),
          Text(
            days.first <= 0 ? '재처방을 챙겨 주세요.' : '병원·약국 방문을 챙겨 주세요.',
            style: type(18, w: FontWeight.w700, c: YaksonColor.warningText),
          ),
        ],
      ),
    );
  }
}

/// The doses of one time of day, with their medicines put in groups.
class DoseSlotRow extends StatelessWidget {
  const DoseSlotRow({
    super.key,
    required this.doses,
    required this.now,
    required this.index,
    this.groupOf = guessDoseGroup,
    this.isNext = false,
    this.onRecord,
  });

  final List<Dose> doses;
  final DateTime now;
  final int index;
  final MedicineGroup Function(Dose dose) groupOf;
  final bool isNext;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final due = doses.first.due;
    final statuses = [for (final dose in doses) dose.status(now)];
    final taken = statuses.where((status) => status == DoseStatus.taken).length;
    final allTaken = taken == doses.length;
    final last = allTaken
        ? doses
              .map((dose) => dose.takenAt!)
              .reduce((a, b) => a.isAfter(b) ? a : b)
        : null;
    final scheduled = statuses.contains(DoseStatus.scheduled);
    final (background, label, statusColor) = switch (null) {
      _ when allTaken => (
        YaksonColor.brandSubtle,
        '${_shortTime(last!)} 먹음',
        YaksonColor.brandStrong,
      ),
      _ when statuses.contains(DoseStatus.unsure) => (
        YaksonColor.warningSubtle,
        '기억 안 남 · 확인 필요',
        YaksonColor.warningText,
      ),
      _ when taken > 0 => (
        YaksonColor.brandSubtle,
        '${doses.length}개 중 $taken개 먹음',
        YaksonColor.brandStrong,
      ),
      _ when !scheduled => (
        YaksonColor.warningSubtle,
        '놓침',
        YaksonColor.warningText,
      ),
      _ => (
        isNext ? YaksonColor.brand : YaksonColor.neutral,
        doses.length == 1 ? '예정' : '${doses.length}개',
        YaksonColor.secondary,
      ),
    };
    final groups = groupBy(doses, groupOf);
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: background,
          child: allTaken
              ? figmaIcon(
                  'saved_imgiconcheck',
                  22,
                  color: YaksonColor.brandStrong,
                )
              : Text(
                  '$index',
                  textScaler: TextScaler.noScaling,
                  style: type(
                    index < 100 ? 18 : 14,
                    c: isNext ? YaksonColor.onColor : statusColor,
                    w: FontWeight.w800,
                  ),
                ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(_shortTime(due), style: type(20, w: FontWeight.w800)),
                  Text(
                    label,
                    style: type(18, w: FontWeight.w700, c: statusColor),
                  ),
                ],
              ),
              for (final (group, list) in groups)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    groupLine(group, [for (final dose in list) dose.name]),
                    style: type(18, c: YaksonColor.body),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return onRecord == null
        ? content
        : Semantics(
            button: true,
            hint: '복약 기록을 열어요.',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onRecord,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: content,
                ),
              ),
            ),
          );
  }

  String _shortTime(DateTime time) => clockText(time);
}

class DoseRow extends StatelessWidget {
  const DoseRow({
    super.key,
    required this.dose,
    required this.now,
    required this.index,
    this.isNext = false,
    this.onRecord,
  });

  final Dose dose;
  final DateTime now;
  final int index;
  final bool isNext;
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final taken = dose.takenAt;
    final status = dose.status(now);
    final (background, label, statusColor) = switch (status) {
      DoseStatus.taken => (
        YaksonColor.brandSubtle,
        '${_shortTime(taken!)} 먹음',
        YaksonColor.brandStrong,
      ),
      DoseStatus.missed => (
        YaksonColor.warningSubtle,
        '놓침 · ${_shortTime(dose.due)}',
        YaksonColor.warningText,
      ),
      DoseStatus.unsure => (
        YaksonColor.warningSubtle,
        '기억 안 남 · 확인 필요',
        YaksonColor.warningText,
      ),
      DoseStatus.scheduled => (
        isNext ? YaksonColor.brand : YaksonColor.neutral,
        _shortTime(dose.due),
        YaksonColor.secondary,
      ),
    };
    final content = Row(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: background,
          child: taken != null
              ? figmaIcon(
                  'saved_imgiconcheck',
                  22,
                  color: YaksonColor.brandStrong,
                )
              : Text(
                  '$index',
                  textScaler: TextScaler.noScaling,
                  style: type(
                    index < 100 ? 18 : 14,
                    c: isNext ? YaksonColor.onColor : statusColor,
                    w: FontWeight.w800,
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
              Text(dose.name, style: type(20, w: FontWeight.w700)),
              Semantics(
                label: status == DoseStatus.scheduled ? '예정 $label' : null,
                excludeSemantics: status == DoseStatus.scheduled,
                child: Text(
                  label,
                  style: type(18, w: FontWeight.w700, c: statusColor),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return onRecord == null
        ? content
        : Semantics(
            button: true,
            hint: '복약 기록을 열어요.',
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onRecord,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: content,
                ),
              ),
            ),
          );
  }

  String _shortTime(DateTime time) => clockText(time).substring(3);
}

class MedicineList extends StatelessWidget {
  const MedicineList({
    super.key,
    required this.medicines,
    required this.onAdd,
    required this.onEdit,
    required this.onStop,
    required this.onSettings,
    this.caution,
    this.extra = const [],
    this.photos = const {},
  });

  final List<Medicine> medicines;

  /// Photos by medicine id.
  final Map<int, Uint8List> photos;

  /// Registers medicines from a photo of a prescription or medicine bag.
  final VoidCallback onAdd;
  final ValueChanged<Medicine> onEdit;
  final ValueChanged<Medicine> onStop;
  final VoidCallback onSettings;

  /// 함께 먹는 약 확인, right under the register button.
  final Widget? caution;

  /// More cards under the medicines, such as hospital visits.
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final active = medicines.where((medicine) => medicine.active).toList();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('내 약', style: type(32, w: FontWeight.w800)),
        ),
        if (active.isNotEmpty) ...[
          CardSurface(
            color: YaksonColor.brandSubtle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '지금 먹는 약 ${active.length}개',
                  style: type(24, w: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  keepWords(
                    groupSummary(
                      groupBy<Medicine>(
                        active,
                        (Medicine medicine) => medicine.kind,
                      ),
                    ),
                  ),
                  style: type(
                    19,
                    w: FontWeight.w800,
                    c: YaksonColor.brandStrong,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        YaksonButton(
          '처방전 사진으로 등록',
          subtitle: '약 봉지나 처방전을 찍으면 부기 AI가 읽어요',
          minHeight: 72,
          size: 21,
          background: YaksonColor.boogiSubtle,
          foreground: YaksonColor.boogiText,
          onPressed: onAdd,
        ),
        const SizedBox(height: 12),
        if (caution case final Widget caution) ...[
          caution,
          const SizedBox(height: 12),
        ],
        if (medicines.isEmpty)
          CardSurface(child: Text('등록한 약이 없어요.', style: type(20))),
        for (final (title, list) in [
          for (final (group, list) in groupBy(
            medicines.where((medicine) => medicine.active),
            (Medicine medicine) => medicine.kind,
          ))
            ('${group.label} ${list.length}개', list),
          if (medicines.where((medicine) => !medicine.active).toList()
              case final List<Medicine> stopped when stopped.isNotEmpty)
            ('일정 중지한 약 ${stopped.length}개', stopped),
        ]) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Semantics(
              header: true,
              child: Text(title, style: type(22, w: FontWeight.w800)),
            ),
          ),
          for (final medicine in list) ...[
            CardSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (photos[medicine.id] case final Uint8List photo) ...[
                    MedicinePhoto(photo, name: medicine.name, height: 140),
                    const SizedBox(height: 10),
                  ],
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
                  if (medicine.refill case final DateTime refill)
                    Text(
                      '약 떨어지는 날 ${refill.month}월 ${refill.day}일',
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
        for (final card in extra) ...[card, const SizedBox(height: 12)],
        YaksonButton(
          '설정',
          onPressed: onSettings,
          minHeight: 56,
          size: 18,
          background: YaksonColor.surface,
          foreground: YaksonColor.primary,
        ),
      ],
    );
  }
}

/// A Korean mobile number as people write it: 010-1234-5678.
String phoneText(String number) {
  if (RegExp(r'^01[0-9]{8,9}$').hasMatch(number)) {
    final middle = number.length == 11 ? 7 : 6;
    return '${number.substring(0, 3)}-${number.substring(3, middle)}-'
        '${number.substring(middle)}';
  }
  return number;
}

class FamilyPage extends StatelessWidget {
  const FamilyPage({
    super.key,
    required this.name,
    required this.now,
    required this.book,
    required this.health,
    required this.onSettings,
    this.cautions = const [],
    this.onReport,
    this.careOn = false,
    this.notes = 0,
    this.onCare,
    this.onNotes,
    this.proofs = const {},
    this.family,
    this.onFamily,
  });

  final String name;

  /// The one family member matched to her (1:1), if any.
  final Guardian? family;

  /// Opens the form that connects (or changes) that family member.
  final VoidCallback? onFamily;
  final DateTime now;
  final DoseBook book;
  final HealthLog health;
  final VoidCallback onSettings;

  /// Today's proof photos by minute of the day: medicine shown before
  /// taking it, for coins.
  final Map<int, Uint8List> proofs;

  /// Whether alerts to the family's phones are on.
  final bool careOn;

  /// How many family voice messages are saved.
  final int notes;

  /// Opens the family alert setup.
  final VoidCallback? onCare;

  /// Opens the family voice messages.
  final VoidCallback? onNotes;

  /// Medicines taken together that a pharmacist should look at.
  final List<Caution> cautions;

  /// Sends the living-lab report to the operator.
  final VoidCallback? onReport;

  @override
  Widget build(BuildContext context) {
    final doses = book.onDay(now);
    final taken = doses
        .where((dose) => dose.status(now) == DoseStatus.taken)
        .length;
    final unsure = [
      for (var offset = -6; offset <= 0; offset++)
        ...book
            .onDay(calendarDay(now, offset))
            .where((dose) => dose.status(now) == DoseStatus.unsure),
    ];
    var weekTaken = 0;
    var weekSettled = 0;
    for (var offset = -6; offset <= 0; offset++) {
      final tally = book.tally(calendarDay(now, offset), now);
      weekTaken += tally.taken;
      weekSettled += tally.settled;
    }
    final symptoms = health.latest(
      now,
      (day) => day.symptoms.isEmpty ? null : day.symptoms,
      range: 7,
    );
    final pressure = health.latest(
      now,
      (day) => day.systolic == null ? null : '${day.systolic}/${day.diastolic}',
    );
    final glucose = health.latest(now, (day) => day.glucose);
    final weight = health.latest(now, (day) => day.weight);
    final refills = [
      for (final medicine in book.medicines)
        if (medicine.daysLeft(now) case final int days
            when days <= 3 && !medicine.shortCourse)
          medicine,
    ];
    String when(String key) => key == dayKey(now)
        ? '오늘'
        : '${int.parse(key.substring(5, 7))}월 ${int.parse(key.substring(8))}일';
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text('$name · 가족 화면', style: type(28, w: FontWeight.w800)),
        ),
        if (onFamily case final VoidCallback connect) ...[
          CardSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('연결한 가족 (1:1)', style: type(22, w: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(switch (family) {
                  null => '아직 연결한 가족이 없어요. $name과 1:1로 연결할 가족 한 명을 등록해 주세요.',
                  final who =>
                    '${who.label}${who.name.isEmpty ? '' : ' ${who.name}'} · ${phoneText(who.number)}',
                }, style: type(19, c: YaksonColor.body)),
                const SizedBox(height: 10),
                YaksonButton(
                  family == null ? '가족 연결하기' : '연결한 가족 바꾸기',
                  minHeight: 60,
                  size: 19,
                  onPressed: connect,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (unsure.isNotEmpty ||
            symptoms != null ||
            refills.isNotEmpty ||
            visitHint(book, now) != null ||
            cautions.isNotEmpty) ...[
          CardSurface(
            color: YaksonColor.warningSubtle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '확인이 필요해요',
                  style: type(
                    22,
                    w: FontWeight.w800,
                    c: YaksonColor.warningText,
                  ),
                ),
                for (final dose in unsure)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${when(dayKey(dose.due))} ${clockText(dose.due)} '
                      '${dose.name}: 먹었는지 기억이 안 난다고 했어요. '
                      '약 개수로 확인하고, 더 먹지 않도록 도와주세요.',
                      style: type(18, c: YaksonColor.body),
                    ),
                  ),
                if (symptoms case (final key, final list))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${when(key)} 불편한 곳: '
                      '${list.map((item) => item.label).join(', ')}. '
                      '약사와 상담을 권해 주세요.',
                      style: type(18, c: YaksonColor.body),
                    ),
                  ),
                for (final caution in cautions)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${caution.names.join(' + ')}: ${caution.title}. '
                      '약사에게 함께 먹어도 되는지 확인해 주세요.',
                      style: type(18, c: YaksonColor.body),
                    ),
                  ),
                if (visitHint(book, now) case final String hint)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(hint, style: type(18, c: YaksonColor.body)),
                  ),
                for (final (group, list) in groupBy(
                  refills,
                  (Medicine medicine) => medicine.kind,
                ))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '${groupLine(group, [for (final item in list) item.name])} — '
                      '${_runOut(list.map((item) => item.daysLeft(now)!).reduce(math.min))}',
                      style: type(18, c: YaksonColor.body),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (onCare != null || onNotes != null) ...[
          CardSurface(
            color: YaksonColor.brandSubtle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('멀리서도 함께해요', style: type(22, w: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                  careOn
                      ? '안심 알림 켜짐: 약을 놓치거나 도움이 필요하면 가족 휴대폰으로 알려요.'
                      : '안심 알림을 켜면 약을 2시간 넘게 놓치거나 도와주세요를 누를 때 가족 휴대폰으로 알려요.',
                  style: type(18, c: YaksonColor.body),
                ),
                if (onCare case final VoidCallback care) ...[
                  const SizedBox(height: 10),
                  YaksonButton(
                    careOn ? '안심 알림 설정' : '안심 알림 켜기',
                    minHeight: 60,
                    size: 19,
                    onPressed: care,
                  ),
                ],
                if (onNotes case final VoidCallback open) ...[
                  const SizedBox(height: 8),
                  YaksonButton(
                    notes == 0 ? '가족 목소리 남기기' : '가족 목소리 $notes개 · 듣기·추가',
                    subtitle: '부기 전화 때 들려 드려요',
                    minHeight: 60,
                    size: 19,
                    background: YaksonColor.surface,
                    foreground: YaksonColor.brandStrong,
                    onPressed: open,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (book.upcomingVisits(now).firstOrNull case final Visit visit) ...[
          CardSurface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('다음 병원 가는 날', style: type(22, w: FontWeight.w800)),
                Text(
                  visit.when(now),
                  style: type(
                    24,
                    w: FontWeight.w800,
                    c: YaksonColor.brandStrong,
                  ),
                ),
                Text(
                  visit.memo.isEmpty
                      ? visit.place
                      : '${visit.place} · ${visit.memo}',
                  style: type(19),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘 복약', style: type(22, w: FontWeight.w800)),
              Text(
                '$taken / ${doses.length}회',
                style: type(40, w: FontWeight.w800),
              ),
              if (weekSettled > 0)
                Text(
                  '최근 7일 복약률 ${(weekTaken * 100 / weekSettled).round()}%',
                  style: type(
                    19,
                    w: FontWeight.w700,
                    c: YaksonColor.brandStrong,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                '이 기기에 저장한 기록이에요.',
                style: type(18, c: YaksonColor.secondary),
              ),
              for (final (index, slot) in doseSlots(doses).indexed) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DoseSlotRow(
                    doses: slot,
                    now: now,
                    index: index + 1,
                    groupOf: book.groupOf,
                  ),
                ),
                if (proofs[slot.first.due.hour * 60 + slot.first.due.minute]
                    case final Uint8List photo)
                  Padding(
                    padding: const EdgeInsets.only(top: 8, left: 56),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '사진으로 인증했어요',
                          style: type(
                            17,
                            w: FontWeight.w700,
                            c: YaksonColor.brandStrong,
                          ),
                        ),
                        const SizedBox(height: 4),
                        MedicinePhoto(
                          photo,
                          name: '${clockText(slot.first.due)} 인증 사진',
                          height: 120,
                          width: 160,
                        ),
                      ],
                    ),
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
              Text('최근 건강 수치', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final (label, value) in [
                (
                  '혈압',
                  pressure == null
                      ? null
                      : '${pressure.$2} mmHg (${when(pressure.$1)})',
                ),
                (
                  '혈당',
                  glucose == null
                      ? null
                      : '${glucose.$2} mg/dL (${when(glucose.$1)})',
                ),
                (
                  '체중',
                  weight == null
                      ? null
                      : '${weight.$2} kg (${when(weight.$1)})',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '$label  ${value ?? '기록 없음'}',
                    style: type(19, c: YaksonColor.body),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (onReport != null) ...[
          YaksonButton(
            '리빙랩 리포트 보내기',
            subtitle: '이름·전화번호 없이 기록만 보내요',
            onPressed: onReport,
            minHeight: 64,
            size: 19,
            background: YaksonColor.brandSubtle,
            foreground: YaksonColor.brandStrong,
          ),
          const SizedBox(height: 12),
        ],
        YaksonButton(
          '설정',
          onPressed: onSettings,
          minHeight: 56,
          size: 18,
          background: YaksonColor.surface,
          foreground: YaksonColor.primary,
        ),
      ],
    );
  }
}

/// Upcoming hospital visits, with a button to add one.
class VisitCard extends StatelessWidget {
  const VisitCard({
    super.key,
    required this.now,
    required this.visits,
    required this.onAdd,
    required this.onEdit,
    this.hint,
  });

  final DateTime now;
  final List<Visit> visits;
  final VoidCallback onAdd;
  final ValueChanged<Visit> onEdit;

  /// Why a visit is needed soon, such as a medicine running out.
  final String? hint;

  @override
  Widget build(BuildContext context) => CardSurface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('병원 가는 날', style: type(22, w: FontWeight.w800)),
        const SizedBox(height: 4),
        if (hint case final String hint)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              hint,
              style: type(18, w: FontWeight.w700, c: YaksonColor.warningText),
            ),
          ),
        if (visits.isEmpty)
          Text(
            '진료 예약을 적어 두면 전날 저녁과 당일에 부기가 알려 드려요.',
            style: type(18, c: YaksonColor.secondary),
          ),
        for (final visit in visits)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              color: YaksonColor.neutral,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => onEdit(visit),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          visit.when(now),
                          style: type(
                            20,
                            w: FontWeight.w800,
                            c: YaksonColor.brandStrong,
                          ),
                        ),
                        Text(visit.place, style: type(20, w: FontWeight.w700)),
                        if (visit.memo.isNotEmpty)
                          Text(
                            visit.memo,
                            style: type(18, c: YaksonColor.secondary),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        YaksonButton(
          '병원 가는 날 등록',
          minHeight: 56,
          size: 18,
          background: YaksonColor.brandSubtle,
          foreground: YaksonColor.brandStrong,
          onPressed: onAdd,
        ),
      ],
    ),
  );
}

/// Asks for a visit when a medicine runs out within a week and no visit
/// is set before that day. Cold medicine and antibiotics end instead.
String? visitHint(DoseBook book, DateTime now) {
  for (final medicine in book.medicines.where((entry) => entry.active)) {
    if (medicine.shortCourse) continue;
    final left = medicine.daysLeft(now);
    final refill = medicine.refill;
    if (left == null || refill == null || left > 7) continue;
    final covered = book
        .upcomingVisits(now)
        .any((visit) => !calendarDay(visit.at).isAfter(calendarDay(refill)));
    if (covered) continue;
    return left < 0
        ? '${medicine.name}이(가) 떨어졌어요. 병원 가는 날을 정해 주세요.'
        : '${medicine.name}이(가) ${refill.month}월 ${refill.day}일에 떨어져요. '
              '그 전에 병원 가는 날을 정해 두세요.';
  }
  return null;
}
