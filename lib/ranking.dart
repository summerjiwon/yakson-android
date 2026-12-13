import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'boogi.dart';
import 'dose.dart';

/// One line of the living-lab ranking.
typedef RankRow = ({
  int rank,
  String participant,
  String nickname,
  int points,
  int level,
});

class RankException implements Exception {
  const RankException(this.message);

  /// Korean text that can be shown as is.
  final String message;

  @override
  String toString() => message;
}

/// The living-lab ranking server (Supabase).
///
/// Only the participant code, her name (the one she gave when the app
/// first started, shown to the others on the ranking), reward points and
/// 부기's level are sent. The tables are closed; the app can only call the
/// three functions below, and a random secret kept on the phone stops
/// anyone else from changing this participant's row.
class RankingServer {
  RankingServer({http.Client? client}) : _client = client ?? http.Client();

  static const host = 'dmvalavdmwcbiolffrof.supabase.co';

  /// Supabase's publishable key: meant to ship inside apps, it only reaches
  /// what the database grants to everyone (here, the three functions).
  static const publishableKey =
      'sb_publishable_PNaF5Y3GUznceaxcNtAeIg_MYWK9vaq';

  final http.Client _client;

  Future<Object?> _call(String function, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(host, '/rest/v1/rpc/$function'),
            headers: {
              'content-type': 'application/json',
              'apikey': publishableKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on Object {
      throw const RankException('인터넷 연결을 확인해 주세요.');
    }
    if (response.statusCode >= 300) {
      throw const RankException('순위를 잠시 불러오지 못했어요.');
    }
    if (response.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      return null;
    }
  }

  /// Saves this phone's points.
  Future<void> submit({
    required String participant,
    required String secret,
    required String nickname,
    required BoogiState boogi,
    required DateTime now,
  }) => _call('boogi_submit', {
    'p_participant': participant,
    'p_secret': secret,
    'p_nickname': nickname.trim(),
    'p_week_start': dayKey(weekStart(now)),
    'p_week_points': min(boogi.weekPoints(now), 2000),
    'p_total_points': min(boogi.points, 1000000),
    'p_level': min(boogi.level, 10000),
  });

  /// Removes this phone from the ranking.
  Future<void> leave({required String participant, required String secret}) =>
      _call('boogi_leave', {'p_participant': participant, 'p_secret': secret});

  /// Top 100 for this week (`week`) or all time (`all`).
  Future<List<RankRow>> leaderboard(String period) async {
    final rows = await _call('boogi_leaderboard', {'p_period': period});
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row case {
          'rank': final int rank,
          'participant': final String participant,
          'nickname': final String? nickname,
          'points': final int points,
          'level': final int level,
        })
          (
            rank: rank,
            participant: participant,
            nickname: nickname ?? '',
            points: points,
            level: level,
          ),
    ];
  }
}

/// Monday of the week [now] falls in.
DateTime weekStart(DateTime now) {
  final day = calendarDay(now);
  return calendarDay(day, -(day.weekday - 1));
}

/// A long random secret that proves a ranking row belongs to this phone.
String newRankSecret([Random? random]) {
  final source = random ?? Random.secure();
  const letters =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  return List.generate(
    40,
    (_) => letters[source.nextInt(letters.length)],
  ).join();
}
