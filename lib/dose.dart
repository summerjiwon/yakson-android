enum DoseSlot {
  dawn('새벽', 5, 30, ['흰색 1알']),
  morning('아침', 8, 30, ['흰색 1알', '노란색 2알']),
  evening('저녁', 18, 30, ['분홍색 2알']);

  const DoseSlot(this.label, this.hour, this.minute, this.pills);

  final String label;
  final int hour;
  final int minute;
  final List<String> pills;
}

enum DoseMethod { nfc, button }

class Dose {
  Dose(DateTime day, this.slot)
    : due = DateTime(day.year, day.month, day.day, slot.hour, slot.minute);

  final DoseSlot slot;
  final DateTime due;

  String get id => '${due.year}-${due.month}-${due.day}/${slot.name}';
  DateTime get start => due.subtract(const Duration(minutes: 60));
  DateTime get end => due.add(const Duration(minutes: 120));

  bool isOpen(DateTime time) => !time.isBefore(start) && !time.isAfter(end);
}

class DoseLog {
  const DoseLog(this.at, this.method);

  final DateTime at;
  final DoseMethod method;

  Map<String, String> toJson() => {
    'at': at.toIso8601String(),
    'method': method.name,
  };
}

enum TagState { unknown, outsideWindow, alreadyRecorded, ready }

typedef TagResult = ({TagState state, Dose? dose});

class DosePlan {
  DosePlan(this.now, this.records);

  final DateTime now;
  final Map<String, DoseLog> records;

  List<Dose> _on(int offset) {
    final date = DateTime(now.year, now.month, now.day + offset);
    return DoseSlot.values.map((slot) => Dose(date, slot)).toList();
  }

  List<Dose> get today => _on(0);

  bool isMissed(Dose dose) =>
      now.isAfter(dose.end) && !records.containsKey(dose.id);

  Dose? get active {
    final open = [
      ..._on(-1),
      ...today,
      ..._on(1),
    ].where((dose) => dose.isOpen(now)).toList();
    open.sort(
      (a, b) =>
          now.difference(a.due).abs().compareTo(now.difference(b.due).abs()),
    );
    return open.firstOrNull;
  }

  Dose get next {
    for (var offset = 0; ; offset++) {
      for (final dose in _on(offset)) {
        if (!dose.end.isBefore(now) && !records.containsKey(dose.id)) {
          return dose;
        }
      }
    }
  }

  TagResult read(Uri? uri, String host) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != host ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/tag/demo-pillbox') {
      return (state: TagState.unknown, dose: null);
    }
    final dose = active;
    if (dose != null && !records.containsKey(dose.id)) {
      return (state: TagState.ready, dose: dose);
    }
    if (dose != null) return (state: TagState.alreadyRecorded, dose: dose);
    final latest = [
      ..._on(-1),
      ...today,
    ].where((entry) => !entry.start.isAfter(now)).lastOrNull;
    if (latest != null && records.containsKey(latest.id)) {
      return (state: TagState.alreadyRecorded, dose: latest);
    }
    return (state: TagState.outsideWindow, dose: next);
  }
}

String clockText(DateTime time, {bool period = false}) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  if (!period) return '$hour:$minute';
  return '${time.hour < 12 ? '오전' : '오후'} $hour:$minute';
}
