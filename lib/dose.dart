import 'medicine_group.dart';

String clockText(DateTime time) => timeText(time.hour * 60 + time.minute);

String timeText(int minute) {
  final hour = minute ~/ 60;
  final period = hour < 12 ? '오전' : '오후';
  final hour12 = hour % 12 == 0 ? 12 : hour % 12;
  return '$period $hour12:${(minute % 60).toString().padLeft(2, '0')}';
}

DateTime calendarDay(DateTime time, [int offset = 0]) =>
    DateTime(time.year, time.month, time.day + offset);

DateTime _at(DateTime day, int minute) =>
    DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

typedef TimeDraft = ({int? id, int minute});
typedef MedicineDraft = ({
  String name,
  String note,
  List<TimeDraft> times,
  DateTime? refill,
});

class MedicationSchedule {
  const MedicationSchedule(this.id, this.minute, this.firstDay);

  final int id;
  final int minute;
  final DateTime firstDay;

  factory MedicationSchedule.fromJson(Map<String, dynamic> json) {
    final minute = json['minute'] as int;
    if (minute < 0 || minute >= 1440) {
      throw const FormatException('Invalid medication time');
    }
    return MedicationSchedule(
      json['id'] as int,
      minute,
      DateTime.parse(json['firstDay'] as String),
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'minute': minute,
    'firstDay': firstDay.toIso8601String(),
  };
}

class Medicine {
  const Medicine(
    this.id,
    this.name,
    this.note,
    this.schedules, {
    this.active = true,
    this.refill,
    this.group,
  });

  final int id;
  final String name;
  final String note;
  final List<MedicationSchedule> schedules;
  final bool active;

  /// The day the current supply runs out, for refill and revisit reminders.
  final DateTime? refill;

  /// What the medicine is for, when the photo reading or the person said
  /// so. Null means the app guesses from the name ([kind]).
  final MedicineGroup? group;

  /// The group to show the medicine in.
  MedicineGroup get kind => group ?? guessGroup(name) ?? MedicineGroup.other;

  /// Cold medicine and antibiotics are taken for a few days and then end,
  /// so 부기 does not send the person to the pharmacy for more; it asks on
  /// the last day whether they are finished instead.
  bool get shortCourse =>
      kind == MedicineGroup.cold || kind == MedicineGroup.antibiotic;

  /// Days of supply left, or null when no refill day is set.
  int? daysLeft(DateTime now) => active ? daysLeftOn(now) : null;

  /// Days from [now] to the refill day, stopped or not; null with no day.
  int? daysLeftOn(DateTime now) {
    final day = refill;
    if (day == null) return null;
    return calendarDay(day).difference(calendarDay(now)).inHours ~/ 24;
  }

  factory Medicine.fromJson(Map<String, dynamic> json) => Medicine(
    json['id'] as int,
    json['name'] as String,
    json['note'] as String,
    (json['schedules'] as List<dynamic>)
        .map(
          (value) => MedicationSchedule.fromJson(value as Map<String, dynamic>),
        )
        .toList(),
    active: json['active'] as bool,
    refill: switch (json['refill']) {
      final String day => DateTime.parse(day),
      _ => null,
    },
    group: MedicineGroup.byName(json['group'] as String?),
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'note': note,
    'schedules': schedules.map((item) => item.toJson()).toList(),
    'active': active,
    'refill': ?refill?.toIso8601String(),
    'group': ?group?.name,
  };
}

enum DoseStatus { scheduled, taken, missed, unsure }

class Dose {
  const Dose(
    this.medicineId,
    this.scheduleId,
    this.name,
    this.note,
    this.due, {
    this.takenAt,
    this.unsureAt,
    this.closed = false,
    this.via,
    this.proof = false,
  });

  final int medicineId;
  final int scheduleId;
  final String name;
  final String note;
  final DateTime due;
  final DateTime? takenAt;

  /// When the person said they could not remember taking it.
  final DateTime? unsureAt;
  final bool closed;

  /// How the dose was recorded: 'call' (answering 부기's call), 'alarm' (a
  /// reminder), 'app' (a button) or 'voice'. Null for older records.
  final String? via;

  /// Recorded with a photo of the medicine as proof.
  final bool proof;

  // A daily schedule retains its identity when its time is edited.
  String get key => '$scheduleId/${calendarDay(due).toIso8601String()}';
  DateTime get start => due.subtract(const Duration(minutes: 60));
  DateTime get end => due.add(const Duration(minutes: 120));

  DoseStatus status(DateTime now) {
    if (takenAt != null) return DoseStatus.taken;
    if (unsureAt != null) return DoseStatus.unsure;
    if (closed || now.isAfter(end)) return DoseStatus.missed;
    return DoseStatus.scheduled;
  }

  bool canRecord(DateTime now) =>
      status(now) == DoseStatus.scheduled && !now.isBefore(start);

  Dose recorded(DateTime now, {String? via, bool proof = false}) => Dose(
    medicineId,
    scheduleId,
    name,
    note,
    due,
    takenAt: now,
    via: via,
    proof: proof,
  );

  Dose markedUnsure(DateTime now) =>
      Dose(medicineId, scheduleId, name, note, due, unsureAt: now);

  Dose archiveMiss() =>
      Dose(medicineId, scheduleId, name, note, due, closed: true);

  factory Dose.fromJson(Map<String, dynamic> json) {
    final taken = json['recordedAt'] as String?;
    final unsure = json['unsureAt'] as String?;
    return Dose(
      json['medicineId'] as int,
      json['scheduleId'] as int,
      json['name'] as String,
      json['note'] as String,
      DateTime.parse(json['scheduledAt'] as String),
      takenAt: taken == null ? null : DateTime.parse(taken),
      unsureAt: unsure == null ? null : DateTime.parse(unsure),
      closed: json['closed'] as bool,
      via: switch (json['via']) {
        final String via
            when const {'call', 'alarm', 'app', 'voice'}.contains(via) =>
          via,
        _ => null,
      },
      proof: json['proof'] == true,
    );
  }

  Map<String, Object?> toJson() => {
    'medicineId': medicineId,
    'scheduleId': scheduleId,
    'name': name,
    'note': note,
    'scheduledAt': due.toIso8601String(),
    'recordedAt': takenAt?.toIso8601String(),
    'unsureAt': ?unsureAt?.toIso8601String(),
    'closed': closed,
    'via': ?via,
    if (proof) 'proof': true,
  };
}

/// One key for all the doses due at the same time on the same day, so a
/// time of day pays its coins once however many medicines it has.
String slotKey(DateTime due) =>
    'at${due.hour * 60 + due.minute}/${calendarDay(due).toIso8601String()}';

/// A day to see the doctor, such as a check-up or getting a new
/// prescription before the medicine runs out.
class Visit {
  const Visit(this.id, this.at, this.place, {this.memo = ''});

  final int id;
  final DateTime at;

  /// The hospital or clinic, such as "OO내과".
  final String place;

  /// What to bring or remember, such as "공복으로 가기".
  final String memo;

  /// "내일 오전 10:00", "12월 9일 화요일 오후 2:00".
  String when(DateTime now) {
    final days = calendarDay(at).difference(calendarDay(now)).inHours ~/ 24;
    final day = switch (days) {
      0 => '오늘',
      1 => '내일',
      2 => '모레',
      _ => '${at.month}월 ${at.day}일 ${weekdayNames[at.weekday - 1]}요일',
    };
    return '$day ${clockText(at)}';
  }

  factory Visit.fromJson(Map<String, dynamic> json) {
    final place = (json['place'] as String).trim();
    if (place.isEmpty) throw const FormatException('Invalid visit');
    return Visit(
      json['id'] as int,
      DateTime.parse(json['at'] as String),
      place,
      memo: json['memo'] as String? ?? '',
    );
  }

  Map<String, Object> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    'place': place,
    'memo': memo,
  };
}

const weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];

typedef VisitDraft = ({DateTime at, String place, String memo});

class DoseBook {
  const DoseBook({
    this.medicines = const [],
    this.history = const {},
    this.nextId = 1,
    this.visits = const [],
  });

  final List<Medicine> medicines;
  final Map<String, Dose> history;
  final int nextId;

  /// Hospital visits, soonest first.
  final List<Visit> visits;

  /// Visits still ahead, including one that started up to three hours ago.
  List<Visit> upcomingVisits(DateTime now) => [
    for (final visit in visits)
      if (visit.at.add(const Duration(hours: 3)).isAfter(now)) visit,
  ];

  DoseBook saveVisit(VisitDraft draft, DateTime now, {Visit? previous}) {
    final id = previous?.id ?? nextId;
    final saved = Visit(id, draft.at, draft.place, memo: draft.memo);
    final cutoff = calendarDay(now, -60);
    return DoseBook(
      medicines: medicines,
      history: history,
      nextId: previous == null ? nextId + 1 : nextId,
      visits: [
        for (final visit in visits)
          if (visit.id != id && visit.at.isAfter(cutoff)) visit,
        saved,
      ]..sort((a, b) => a.at.compareTo(b.at)),
    );
  }

  DoseBook removeVisit(Visit visit) => DoseBook(
    medicines: medicines,
    history: history,
    nextId: nextId,
    visits: [
      for (final entry in visits)
        if (entry.id != visit.id) entry,
    ],
  );

  factory DoseBook.fromJson(Map<String, dynamic> json) {
    final logs = (json['history'] as List<dynamic>).map(
      (row) => Dose.fromJson(row as Map<String, dynamic>),
    );
    return DoseBook(
      medicines: (json['medicines'] as List<dynamic>)
          .map((row) => Medicine.fromJson(row as Map<String, dynamic>))
          .toList(),
      history: {for (final row in logs) row.key: row},
      nextId: json['nextId'] as int,
      visits:
          (json['visits'] as List<dynamic>? ?? const [])
              .map((row) => Visit.fromJson(row as Map<String, dynamic>))
              .toList()
            ..sort((a, b) => a.at.compareTo(b.at)),
    );
  }

  Map<String, Object> toJson() => {
    'medicines': medicines.map((medicine) => medicine.toJson()).toList(),
    'history': history.values.map((dose) => dose.toJson()).toList(),
    'nextId': nextId,
    if (visits.isNotEmpty)
      'visits': visits.map((visit) => visit.toJson()).toList(),
  };

  List<Dose> onDay(DateTime day) {
    final date = calendarDay(day);
    final entries = {
      for (final dose in history.values)
        if (calendarDay(dose.due) == date) dose.key: dose,
    };
    final preservedTimes = {
      for (final dose in entries.values) (dose.medicineId, dose.due),
    };
    for (final medicine in medicines.where((entry) => entry.active)) {
      for (final schedule in medicine.schedules) {
        if (date.isBefore(schedule.firstDay)) continue;
        final dose = Dose(
          medicine.id,
          schedule.id,
          medicine.name,
          medicine.note,
          _at(date, schedule.minute),
        );
        if (!preservedTimes.contains((medicine.id, dose.due))) {
          entries.putIfAbsent(dose.key, () => dose);
        }
      }
    }
    return entries.values.toList()..sort((a, b) {
      final order = a.due.compareTo(b.due);
      return order == 0 ? a.scheduleId.compareTo(b.scheduleId) : order;
    });
  }

  List<Dose> near(DateTime now) => [
    ...onDay(calendarDay(now, -1)).where((dose) => dose.canRecord(now)),
    ...onDay(now),
    ...onDay(calendarDay(now, 1)),
  ];

  /// Adds or updates a medicine. [group] null keeps the group it had.
  DoseBook saveMedicine(
    MedicineDraft draft,
    DateTime now, {
    Medicine? previous,
    MedicineGroup? group,
  }) {
    var id = nextId;
    final medicineId = previous?.id ?? id++;
    final existing = {
      for (final schedule in previous?.schedules ?? <MedicationSchedule>[])
        schedule.id: schedule,
    };
    final schedules = <MedicationSchedule>[];
    for (final time in draft.times) {
      final old = existing[time.id];
      final firstDay =
          old != null && old.minute == time.minute && previous!.active
          ? old.firstDay
          : _firstDay(now, time.minute);
      schedules.add(MedicationSchedule(old?.id ?? id++, time.minute, firstDay));
    }
    schedules.sort((a, b) => a.minute.compareTo(b.minute));
    final updated = Medicine(
      medicineId,
      draft.name,
      draft.note,
      schedules,
      refill: draft.refill,
      group: group ?? previous?.group,
    );
    return DoseBook(
      medicines: [
        for (final medicine in medicines)
          if (medicine.id == medicineId) updated else medicine,
        if (previous == null) updated,
      ],
      history: _preserveMissed(medicineId, now),
      nextId: id,
      visits: visits,
    );
  }

  DoseBook stop(Medicine medicine, DateTime now) => DoseBook(
    medicines: [
      for (final entry in medicines)
        if (entry.id == medicine.id)
          Medicine(
            entry.id,
            entry.name,
            entry.note,
            entry.schedules,
            active: false,
            refill: entry.refill,
            group: entry.group,
          )
        else
          entry,
    ],
    history: _preserveMissed(medicine.id, now),
    nextId: nextId,
    visits: visits,
  );

  /// Active medicines whose supply ran out on or before today, grouped by
  /// that day (oldest first): a bag from one visit is asked about at once.
  List<({DateTime day, List<Medicine> medicines})> finished(DateTime now) {
    final byDay = <DateTime, List<Medicine>>{};
    for (final medicine in medicines) {
      final left = medicine.daysLeft(now);
      if (left == null || left > 0) continue;
      byDay.putIfAbsent(calendarDay(medicine.refill!), () => []).add(medicine);
    }
    final days = byDay.keys.toList()..sort();
    return [for (final day in days) (day: day, medicines: byDay[day]!)];
  }

  /// Sets the day the supply of the medicines in [ids] runs out; null
  /// keeps them going with no day.
  DoseBook withRefill(Set<int> ids, DateTime? refill) => DoseBook(
    medicines: [
      for (final entry in medicines)
        if (ids.contains(entry.id))
          Medicine(
            entry.id,
            entry.name,
            entry.note,
            entry.schedules,
            active: entry.active,
            refill: refill,
            group: entry.group,
          )
        else
          entry,
    ],
    history: history,
    nextId: nextId,
    visits: visits,
  );

  /// The group of the medicine [dose] belongs to.
  MedicineGroup groupOf(Dose dose) {
    for (final medicine in medicines) {
      if (medicine.id == dose.medicineId) return medicine.kind;
    }
    return guessGroup(dose.name) ?? MedicineGroup.other;
  }

  /// Sets the groups of the medicines in [groups] (by id), keeping the rest.
  DoseBook withGroups(Map<int, MedicineGroup> groups) => DoseBook(
    medicines: [
      for (final entry in medicines)
        if (groups[entry.id] case final MedicineGroup group)
          Medicine(
            entry.id,
            entry.name,
            entry.note,
            entry.schedules,
            active: entry.active,
            refill: entry.refill,
            group: group,
          )
        else
          entry,
    ],
    history: history,
    nextId: nextId,
    visits: visits,
  );

  DoseBook record(
    String key,
    DateTime now, {
    String? via,
    bool proof = false,
  }) => _resolve(key, now, true, via: via, proof: proof);

  /// Keeps an honest "I can't remember" answer instead of guessing.
  DoseBook markUnsure(String key, DateTime now) => _resolve(key, now, false);

  DoseBook _resolve(
    String key,
    DateTime now,
    bool taken, {
    String? via,
    bool proof = false,
  }) {
    final dose = near(now).where((item) => item.key == key).firstOrNull;
    if (dose == null || !dose.canRecord(now)) return this;
    return DoseBook(
      medicines: medicines,
      history: {
        ...history,
        key: taken
            ? dose.recorded(now, via: via, proof: proof)
            : dose.markedUnsure(now),
      },
      nextId: nextId,
      visits: visits,
    );
  }

  /// Taken doses out of the doses already settled on [day].
  ({int taken, int settled, int total}) tally(DateTime day, DateTime now) {
    var taken = 0;
    var settled = 0;
    final doses = onDay(day);
    for (final dose in doses) {
      switch (dose.status(now)) {
        case DoseStatus.taken:
          taken++;
          settled++;
        case DoseStatus.missed || DoseStatus.unsure:
          settled++;
        case DoseStatus.scheduled:
          break;
      }
    }
    return (taken: taken, settled: settled, total: doses.length);
  }

  Map<String, Dose> _preserveMissed(int medicineId, DateTime now) => {
    ...history,
    for (final dose in onDay(now))
      if (dose.medicineId == medicineId &&
          dose.status(now) == DoseStatus.missed)
        dose.key: dose.archiveMiss(),
  };

  DateTime _firstDay(DateTime now, int minute) {
    final end = _at(now, minute).add(const Duration(minutes: 120));
    return calendarDay(now, now.isAfter(end) ? 1 : 0);
  }
}
