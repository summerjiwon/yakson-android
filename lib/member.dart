import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import 'boogi.dart';
import 'dose.dart';
import 'preferences.dart';
import 'ranking.dart';

/// What a senior who agreed shares with the operator's admin site: her
/// name, the one family member matched to her, and her coins. No medicine
/// names, health records, photos, voice or place.
Map<String, Object?> memberPayload({
  required String participant,
  required String secret,
  required String name,
  required Guardian? family,
  required BoogiState boogi,
  required DoseBook book,
  required DateTime now,
  required String version,
  required String os,
}) {
  var taken = 0;
  var settled = 0;
  for (var offset = -6; offset <= 0; offset++) {
    final tally = book.tally(calendarDay(now, offset), now);
    taken += tally.taken;
    settled += tally.settled;
  }
  String cut(String text, int length) =>
      text.length <= length ? text : text.substring(0, length);
  return {
    'p_participant': participant,
    'p_secret': secret,
    'p_member': {
      'name': cut(name.trim(), 20),
      'familyRelation': family == null ? null : cut(family.label, 10),
      'familyName': family == null || family.name.isEmpty
          ? null
          : cut(family.name, 20),
      'familyPhone': family?.number,
      'coins': min(boogi.coins, 1000000),
      'weekPoints': min(boogi.weekPoints(now), 100000),
      'totalPoints': min(boogi.points, 1000000),
      'level': min(boogi.level, 1000),
      'title': boogi.title,
      'rate7': settled == 0 ? null : (taken * 100 / settled).round(),
      'appVersion': version,
      'os': os,
    },
  };
}

class MemberException implements Exception {
  const MemberException(this.message);

  /// Korean text that can be shown as is.
  final String message;

  @override
  String toString() => message;
}

/// The operator's list of seniors (the same Supabase project as the
/// ranking). The table is closed; the app only calls boogi_member_sync and
/// boogi_member_leave, and the phone's random secret guards its row.
class MemberServer {
  MemberServer({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  Future<void> _call(String function, Map<String, Object?> body) async {
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(RankingServer.host, '/rest/v1/rpc/$function'),
            headers: {
              'content-type': 'application/json',
              'apikey': RankingServer.publishableKey,
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on Object {
      throw const MemberException('인터넷 연결을 확인해 주세요.');
    }
    if (response.statusCode >= 300) {
      throw const MemberException('운영 기관 서버에 잠시 보내지 못했어요.');
    }
  }

  /// Saves (or updates) this senior's row; see [memberPayload].
  Future<void> sync(Map<String, Object?> payload) =>
      _call('boogi_member_sync', payload);

  /// Deletes this senior's row.
  Future<void> leave({required String participant, required String secret}) =>
      _call('boogi_member_leave', {
        'p_participant': participant,
        'p_secret': secret,
      });
}
