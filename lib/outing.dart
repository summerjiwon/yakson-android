import 'dart:math';

import 'boogi.dart';

/// Where the phone is, in degrees.
typedef Spot = ({double lat, double lon});

/// Reads where the phone is, or null when it cannot (no permission, no
/// signal). Only called while the app is open.
typedef Locate = Future<Spot?> Function({bool ask});

/// Metres between two spots on the earth.
double metresBetween(Spot a, Spot b) {
  const earth = 6371000.0;
  double rad(double degrees) => degrees * pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h =
      pow(sin(dLat / 2), 2) +
      cos(rad(a.lat)) * cos(rad(b.lat)) * pow(sin(dLon / 2), 2);
  return 2 * earth * asin(min(1, sqrt(h)));
}

/// The outing quest: did the person leave where the day started?
///
/// The first place the phone is seen each day is where the day started
/// (home, for most). If the phone is 200 m or more from there within ten
/// hours, the quest is done. Positions are read only while the app is
/// open (when it opens, when 부기 calls, every 15 minutes on screen), kept
/// on the phone for the day and never sent anywhere; the research records
/// get only whether the person went out.
class OutingCheck {
  const OutingCheck({
    this.on = false,
    this.day = '',
    this.start,
    this.at,
    this.farthest = 0,
    this.doneAt,
  });

  static const distance = 200;
  static const window = Duration(hours: 10);

  /// The person agreed to the check.
  final bool on;

  /// The day ([dayKey]) the fields below belong to.
  final String day;
  final Spot? start;
  final DateTime? at;

  /// The farthest the phone has been from [start] within the window, in
  /// metres.
  final int farthest;
  final DateTime? doneAt;

  bool doneOn(DateTime now) => day == dayKey(now) && doneAt != null;

  /// The check for [now]'s day: yesterday's start does not count today.
  OutingCheck forDay(DateTime now) =>
      day == dayKey(now) ? this : OutingCheck(on: on, day: dayKey(now));

  /// When the window for today ends, or null before the day has a start.
  DateTime? endsAt(DateTime now) {
    final today = forDay(now);
    return today.at?.add(window);
  }

  /// Adds where the phone is at [now].
  OutingCheck add(Spot spot, DateTime now) {
    final today = forDay(now);
    final start = today.start;
    final at = today.at;
    if (start == null || at == null) {
      return OutingCheck(on: on, day: today.day, start: spot, at: now);
    }
    if (today.doneAt != null || now.difference(at) > window) return today;
    final metres = metresBetween(start, spot).round();
    return OutingCheck(
      on: on,
      day: today.day,
      start: start,
      at: at,
      farthest: max(today.farthest, metres),
      doneAt: metres >= distance ? now : null,
    );
  }

  OutingCheck turned(bool value) => OutingCheck(
    on: value,
    day: value ? day : '',
    start: value ? start : null,
    at: value ? at : null,
    farthest: value ? farthest : 0,
    doneAt: value ? doneAt : null,
  );

  factory OutingCheck.fromJson(Map<String, dynamic> json) {
    final start = json['start'];
    return OutingCheck(
      on: json['on'] as bool,
      day: json['day'] as String? ?? '',
      start: start is Map<String, dynamic>
          ? (
              lat: (start['lat'] as num).toDouble(),
              lon: (start['lon'] as num).toDouble(),
            )
          : null,
      at: switch (json['at']) {
        final String at => DateTime.parse(at),
        _ => null,
      },
      farthest: json['farthest'] as int? ?? 0,
      doneAt: switch (json['doneAt']) {
        final String at => DateTime.parse(at),
        _ => null,
      },
    );
  }

  Map<String, Object> toJson() => {
    'on': on,
    'day': day,
    if (start case final Spot spot) 'start': {'lat': spot.lat, 'lon': spot.lon},
    'at': ?at?.toIso8601String(),
    'farthest': farthest,
    'doneAt': ?doneAt?.toIso8601String(),
  };
}
