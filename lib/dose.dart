String clockText(DateTime time) => timeText(time.hour * 60 + time.minute);

String timeText(int minute) =>
    '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

DateTime calendarDay(DateTime time, [int offset = 0]) =>
    DateTime(time.year, time.month, time.day + offset);

DateTime _at(DateTime day, int minute) =>
    DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);

typedef TimeDraft = ({int? id, int minute});
typedef MedicineDraft = ({String name, String note, List<TimeDraft> times});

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
    this.lastDay,
  });

  final int id;
  final String name;
  final String note;
  final List<MedicationSchedule> schedules;
  final bool active;
  final DateTime? lastDay;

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
    lastDay: DateTime.tryParse(json['lastDay'] as String? ?? ''),
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'note': note,
    'schedules': schedules.map((item) => item.toJson()).toList(),
    'active': active,
    if (lastDay != null) 'lastDay': lastDay!.toIso8601String(),
  };
}

enum DoseStatus { scheduled, taken, missed }

class Dose {
  const Dose(
    this.medicineId,
    this.scheduleId,
    this.name,
    this.note,
    this.due, {
    this.takenAt,
    this.closed = false,
  });

  final int medicineId;
  final int scheduleId;
  final String name;
  final String note;
  final DateTime due;
  final DateTime? takenAt;
  final bool closed;

  // A daily schedule retains its identity when its time is edited.
  String get key => '$scheduleId/${calendarDay(due).toIso8601String()}';
  DateTime get start => due.subtract(const Duration(minutes: 60));
  DateTime get end => due.add(const Duration(minutes: 120));

  DoseStatus status(DateTime now) {
    if (takenAt != null) return DoseStatus.taken;
    if (closed || now.isAfter(end)) return DoseStatus.missed;
    return DoseStatus.scheduled;
  }

  bool canRecord(DateTime now) =>
      status(now) == DoseStatus.scheduled && !now.isBefore(start);

  Dose recorded(DateTime now) =>
      Dose(medicineId, scheduleId, name, note, due, takenAt: now);

  Dose archiveMiss() =>
      Dose(medicineId, scheduleId, name, note, due, closed: true);

  factory Dose.fromJson(Map<String, dynamic> json) {
    final taken = json['recordedAt'] as String?;
    return Dose(
      json['medicineId'] as int,
      json['scheduleId'] as int,
      json['name'] as String,
      json['note'] as String,
      DateTime.parse(json['scheduledAt'] as String),
      takenAt: taken == null ? null : DateTime.parse(taken),
      closed: json['closed'] as bool,
    );
  }

  Map<String, Object?> toJson() => {
    'medicineId': medicineId,
    'scheduleId': scheduleId,
    'name': name,
    'note': note,
    'scheduledAt': due.toIso8601String(),
    'recordedAt': takenAt?.toIso8601String(),
    'closed': closed,
    if (takenAt != null) 'method': 'manual',
  };
}

class DoseBook {
  const DoseBook({
    this.medicines = const [],
    this.history = const {},
    this.nextId = 1,
  });

  final List<Medicine> medicines;
  final Map<String, Dose> history;
  final int nextId;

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
    );
  }

  Map<String, Object> toJson() => {
    'medicines': medicines.map((medicine) => medicine.toJson()).toList(),
    'history': history.values.map((dose) => dose.toJson()).toList(),
    'nextId': nextId,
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
        if (date.isBefore(schedule.firstDay) ||
            (medicine.lastDay != null && date.isAfter(medicine.lastDay!))) {
          continue;
        }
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

  DoseBook saveMedicine(
    MedicineDraft draft,
    DateTime now, {
    Medicine? previous,
    DateTime? lastDay,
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
      lastDay: lastDay,
    );
    return DoseBook(
      medicines: [
        for (final medicine in medicines)
          if (medicine.id == medicineId) updated else medicine,
        if (previous == null) updated,
      ],
      history: _preserveMissed(medicineId, now),
      nextId: id,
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
            lastDay: entry.lastDay,
          )
        else
          entry,
    ],
    history: _preserveMissed(medicine.id, now),
    nextId: nextId,
  );

  DoseBook record(String key, DateTime now) {
    final dose = near(now).where((item) => item.key == key).firstOrNull;
    if (dose == null || !dose.canRecord(now)) return this;
    return DoseBook(
      medicines: medicines,
      history: {...history, key: dose.recorded(now)},
      nextId: nextId,
    );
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
