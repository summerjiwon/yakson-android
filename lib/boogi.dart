import 'dart:math';

import 'dose.dart';

/// Artwork of 부산시 소통캐릭터 부기 under 공공누리 제4유형. Only the dressed
/// poses in assets/boogi/dress/ combine an outfit picture with a pose.
const boogiCopyright =
    '부기 캐릭터 ©2021. Busan Metropolitan City All Rights Reserved.\n'
    '공공누리 제4유형(출처표시·상업적 이용금지·변경금지)에 따라 원본 그대로 사용했어요. '
    '옷 입은 동작 그림만 원본 옷 그림과 동작 그림을 합쳤어요.';

enum BoogiArt {
  base('base'),
  hello('hello'),
  love('love'),
  hero('hero'),
  cheer('cheer'),
  proud('proud'),
  confused('confused'),
  good('good'),
  tired('tired'),
  dizzy('dizzy'),
  teacher('teacher'),
  faceSad('face_sad'),
  faceWink('face_wink'),
  faceSurprised('face_surprised'),
  faceEating('face_eating'),
  facePleased('face_pleased'),
  faceCalm('face_calm'),
  faceAngry('face_angry'),
  faceSleep('face_sleep');

  const BoogiArt(this.file);

  final String file;
  String get asset => 'assets/boogi/$file.png';
}

class Outfit {
  const Outfit(this.id, this.name, this.price, this.file);

  final String id;
  final String name;
  final int price;
  final String file;

  String get asset => 'assets/boogi/$file.png';
}

const outfits = [
  Outfit('base', '기본 부기', 0, 'base'),
  Outfit('hanbok', '한복', 60, 'outfit_9'),
  Outfit('farmer', '밀짚모자 농부', 60, 'outfit_6'),
  Outfit('green', '초록 조끼', 80, 'outfit_5'),
  Outfit('pink', '분홍 셔츠', 80, 'outfit_8'),
  Outfit('headset', '헤드셋', 100, 'outfit_7'),
  Outfit('suit', '정장', 100, 'outfit_2'),
  Outfit('orange', '주황 조끼', 120, 'outfit_1'),
  Outfit('helmet', '안전모', 120, 'outfit_3'),
  Outfit('uniform', '파란 제복', 150, 'outfit_0'),
  Outfit('lifejacket', '구명조끼', 150, 'outfit_4'),
];

Outfit outfitById(String id) =>
    outfits.firstWhere((item) => item.id == id, orElse: () => outfits.first);

/// Daily health missions. Each one pays coins once per day.
enum Mission {
  allDoses('오늘 약 모두 먹기', 20),
  attendance('부기와 출석 체크', 10),
  health('건강 기록 남기기', 5),
  walk('30분 걷기', 10),
  water('물 6컵 마시기', 5);

  const Mission(this.label, this.coins);

  final String label;
  final int coins;
}

String dayKey(DateTime time) {
  final day = calendarDay(time);
  return '${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

class BoogiState {
  const BoogiState({
    this.coins = 0,
    this.xp = 0,
    this.owned = const {'base'},
    this.outfit = 'base',
    this.voice = true,
    this.day = '',
    this.claimed = const {},
    this.affection = 0,
    this.meals = 0,
    this.rewarded = const {},
    this.call = true,
    this.wake = false,
    this.ear = false,
    this.scene = 0,
    this.view3d = true,
    this.points = 0,
    this.earned = const {},
  });

  static const dosePay = 10;
  static const doseXp = 20;
  static const mealPrice = 10;
  static const affectionLimit = 5;
  static const mealLimit = 3;

  final int coins;
  final int xp;
  final Set<String> owned;
  final String outfit;
  final bool voice;

  /// The day the daily counters below belong to.
  final String day;
  final Set<Mission> claimed;
  final int affection;
  final int meals;

  /// Dose keys that already paid coins, so a dose never pays twice.
  final Set<String> rewarded;

  /// Rings like a phone call from 부기 at dose time.
  final bool call;

  /// Starts listening for "부기야" requests as soon as the app opens, so
  /// "시리야/헤이 구글, 부기 열어 줘" works hands-free.
  final bool wake;

  /// Keeps listening while the home screen is open, and answers when
  /// someone says "부기야".
  final bool ear;

  /// The place 부기 stands in on the home stage.
  final int scene;

  /// Shows 3D 부기 in the room; otherwise the drawn 부기 in its outfit.
  final bool view3d;

  /// Reward points ever earned. Spending coins never lowers them, so they
  /// can rank participants.
  final int points;

  /// Points earned per day ([dayKey]), kept for the last 60 days.
  final Map<String, int> earned;

  /// Points earned since Monday of this week.
  int weekPoints(DateTime now) {
    final today = calendarDay(now);
    final monday = calendarDay(today, -(today.weekday - 1));
    return [
      for (var day = monday; !day.isAfter(today); day = calendarDay(day, 1))
        earned[dayKey(day)] ?? 0,
    ].fold(0, (sum, value) => sum + value);
  }

  BoogiState _earn(int amount, DateTime now) {
    final today = dayKey(now);
    final cutoff = dayKey(calendarDay(now, -60));
    return copyWith(
      coins: coins + amount,
      points: points + amount,
      earned: {
        for (final entry in earned.entries)
          if (entry.key.compareTo(cutoff) >= 0) entry.key: entry.value,
        today: (earned[today] ?? 0) + amount,
      },
    );
  }

  int get level => 1 + xp ~/ 100;
  int get levelXp => xp % 100;

  BoogiState copyWith({
    int? coins,
    int? xp,
    Set<String>? owned,
    String? outfit,
    bool? voice,
    String? day,
    Set<Mission>? claimed,
    int? affection,
    int? meals,
    Set<String>? rewarded,
    bool? call,
    bool? wake,
    bool? ear,
    int? scene,
    bool? view3d,
    int? points,
    Map<String, int>? earned,
  }) => BoogiState(
    coins: coins ?? this.coins,
    xp: xp ?? this.xp,
    owned: owned ?? this.owned,
    outfit: outfit ?? this.outfit,
    voice: voice ?? this.voice,
    day: day ?? this.day,
    claimed: claimed ?? this.claimed,
    affection: affection ?? this.affection,
    meals: meals ?? this.meals,
    rewarded: rewarded ?? this.rewarded,
    call: call ?? this.call,
    wake: wake ?? this.wake,
    ear: ear ?? this.ear,
    scene: scene ?? this.scene,
    view3d: view3d ?? this.view3d,
    points: points ?? this.points,
    earned: earned ?? this.earned,
  );

  /// Daily counters reset when the day changes.
  BoogiState on(DateTime now) {
    final today = dayKey(now);
    if (today == day) return this;
    return copyWith(day: today, claimed: {}, affection: 0, meals: 0);
  }

  bool claimedToday(Mission mission, DateTime now) =>
      on(now).claimed.contains(mission);

  /// Pays a mission once per day. Returns `this` when already paid.
  BoogiState claim(Mission mission, DateTime now) {
    final state = on(now);
    if (state.claimed.contains(mission)) return this;
    return state
        ._earn(mission.coins, now)
        .copyWith(xp: state.xp + 5, claimed: {...state.claimed, mission});
  }

  /// Pays a dose recorded inside its window. Returns `this` when it already paid.
  BoogiState rewardDose(String key, DateTime now) {
    if (rewarded.contains(key)) return this;
    final state = on(now);
    final cutoff = dayKey(calendarDay(now, -60));
    return state
        ._earn(dosePay, now)
        .copyWith(
          xp: state.xp + doseXp,
          rewarded: {
            for (final item in rewarded)
              if (item.split('/').last.compareTo(cutoff) >= 0) item,
            key,
          },
        );
  }

  bool canPet(DateTime now) => on(now).affection < affectionLimit;
  bool canFeed(DateTime now) {
    final state = on(now);
    return state.meals < mealLimit && state.coins >= mealPrice;
  }

  BoogiState pet(DateTime now) {
    final state = on(now);
    if (state.affection >= affectionLimit) return this;
    return state.copyWith(affection: state.affection + 1, xp: state.xp + 2);
  }

  BoogiState feed(DateTime now) {
    final state = on(now);
    if (!state.canFeed(now)) return this;
    return state.copyWith(
      coins: state.coins - mealPrice,
      meals: state.meals + 1,
      xp: state.xp + 10,
    );
  }

  BoogiState buy(Outfit item) {
    if (owned.contains(item.id) || coins < item.price) return this;
    return copyWith(
      coins: coins - item.price,
      owned: {...owned, item.id},
      outfit: item.id,
      view3d: false,
    );
  }

  /// Wearing an outfit shows the drawn 부기; the plain one shows 3D 부기.
  BoogiState wear(Outfit item) => owned.contains(item.id)
      ? copyWith(outfit: item.id, view3d: item.id == 'base')
      : this;

  factory BoogiState.fromJson(Map<String, dynamic> json) {
    final coins = json['coins'] as int;
    final xp = json['xp'] as int;
    if (coins < 0 || xp < 0) throw const FormatException('Invalid boogi');
    final owned = {
      'base',
      ...(json['owned'] as List<dynamic>).cast<String>().where(
        (id) => outfits.any((item) => item.id == id),
      ),
    };
    final outfit = json['outfit'] as String;
    return BoogiState(
      coins: coins,
      xp: xp,
      owned: owned,
      outfit: owned.contains(outfit) ? outfit : 'base',
      voice: json['voice'] as bool,
      day: json['day'] as String,
      claimed: {
        for (final name in (json['claimed'] as List<dynamic>).cast<String>())
          ...Mission.values.where((mission) => mission.name == name),
      },
      affection: json['affection'] as int,
      meals: json['meals'] as int,
      rewarded: (json['rewarded'] as List<dynamic>).cast<String>().toSet(),
      call: json['call'] as bool? ?? true,
      wake: json['wake'] as bool? ?? false,
      ear: json['ear'] as bool? ?? false,
      scene: max(0, json['scene'] as int? ?? 0),
      view3d: json['view3d'] as bool? ?? true,
      points: max(0, json['points'] as int? ?? 0),
      earned: {
        for (final entry
            in (json['earned'] as Map<String, dynamic>? ?? const {}).entries)
          if (entry.value case final int value when value > 0) entry.key: value,
      },
    );
  }

  Map<String, Object> toJson() => {
    'coins': coins,
    'xp': xp,
    'owned': owned.toList(),
    'outfit': outfit,
    'voice': voice,
    'day': day,
    'claimed': claimed.map((mission) => mission.name).toList(),
    'affection': affection,
    'meals': meals,
    'rewarded': rewarded.toList(),
    'call': call,
    'wake': wake,
    'ear': ear,
    'scene': scene,
    'view3d': view3d,
    'points': points,
    'earned': earned,
  };
}
