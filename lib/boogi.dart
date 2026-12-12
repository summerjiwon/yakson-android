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
  pet('부기 쓰다듬어 주기', 5),
  feed('부기 밥 주기', 5),
  health('건강 기록 남기기', 5),
  walk('30분 걷기', 10),
  water('물 6컵 마시기', 5),
  outing('바깥 나들이 다녀오기', 10);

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
    this.ear = true,
    this.scene = 0,
    this.points = 0,
    this.earned = const {},
  });

  /// Coins for saying the medicine was taken, once per time of day.
  static const dosePay = 10;

  /// Coins when a photo of the medicine shows it.
  static const photoPay = 20;
  static const doseXp = 20;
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

  /// 부기's title, which grows with the level: something to be proud of and
  /// to show the family. A person who takes every dose moves up one title
  /// about every week.
  String get title => titleAt(level);

  /// The next title and the level it comes at, or null at the top.
  ({String title, int level})? get nextTitle {
    for (final (from, name) in titles) {
      if (from > level) return (title: name, level: from);
    }
    return null;
  }

  static const titles = [
    (1, '새내기 부기'),
    (5, '단골 부기'),
    (10, '든든 부기'),
    (20, '으뜸 부기'),
    (30, '부산 명예 부기'),
  ];

  static String titleAt(int level) =>
      titles.lastWhere((entry) => entry.$1 <= level).$2;

  /// What 부기 says when [next] is a level above this state, or null.
  /// A new title is announced along with the level.
  String? levelUp(BoogiState next, {String lead = ''}) {
    if (next.level <= level) return null;
    final title = next.title != this.title ? ' 이제 「${next.title}」예요!' : '';
    // 레벨 2가, 레벨 3이: the particle follows how the number is read.
    final particle = const {2, 4, 5, 9}.contains(next.level % 10) ? '가' : '이';
    return '두두등장! $lead부기가 레벨 ${next.level}$particle 됐어요!$title';
  }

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

  /// Pays a time of day ([slotKey]) recorded inside its window, more with a
  /// photo. Returns `this` when it already paid.
  BoogiState rewardDose(String key, DateTime now, {bool photo = false}) {
    if (rewarded.contains(key)) return this;
    final state = on(now);
    final cutoff = dayKey(calendarDay(now, -60));
    return state
        ._earn(photo ? photoPay : dosePay, now)
        .copyWith(
          xp: state.xp + doseXp + (photo ? 10 : 0),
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
    return state.meals < mealLimit;
  }

  /// Petting 부기 on the stage also ticks off today's petting quest.
  BoogiState pet(DateTime now) {
    final state = on(now);
    if (state.affection >= affectionLimit) return this;
    return state
        .copyWith(affection: state.affection + 1, xp: state.xp + 2)
        .claim(Mission.pet, now);
  }

  BoogiState feed(DateTime now) {
    final state = on(now);
    if (!state.canFeed(now)) return this;
    return state
        .copyWith(meals: state.meals + 1, xp: state.xp + 10)
        .claim(Mission.feed, now);
  }

  BoogiState buy(Outfit item) {
    if (owned.contains(item.id) || coins < item.price) return this;
    return copyWith(
      coins: coins - item.price,
      owned: {...owned, item.id},
      outfit: item.id,
    );
  }

  /// Puts on an outfit 부기 owns.
  BoogiState wear(Outfit item) =>
      owned.contains(item.id) ? copyWith(outfit: item.id) : this;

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
      // Saved under a new key each time listening changed a lot, so a
      // phone that turned off the old beeping listening (0.2.8 and before)
      // hears "부기야" again after the update.
      ear: json['hear'] as bool? ?? true,
      scene: max(0, json['scene'] as int? ?? 0),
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
    'hear': ear,
    'scene': scene,
    'points': points,
    'earned': earned,
  };
}
