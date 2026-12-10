import 'boogi.dart';

enum Meal {
  breakfast('아침'),
  lunch('점심'),
  dinner('저녁');

  const Meal(this.label);

  final String label;
}

/// Questions 부기 asks to spot possible side effects. Answers are not a diagnosis.
enum Symptom {
  dizzy('어지럽거나 휘청거린 적이 있나요?', '어지러움'),
  stomach('속이 쓰리거나 메스꺼운가요?', '속 불편'),
  heart('가슴이 두근거리거나 답답한가요?', '두근거림'),
  swelling('손발이 붓거나 무거운가요?', '붓기'),
  skin('피부가 가렵거나 두드러기가 났나요?', '가려움·발진'),
  sleepy('낮에 너무 졸리거나 기운이 없나요?', '졸림·무기력');

  const Symptom(this.question, this.label);

  final String question;
  final String label;
}

class HealthDay {
  const HealthDay({
    this.water = 0,
    this.walk = 0,
    this.sleep,
    this.meals = const {},
    this.systolic,
    this.diastolic,
    this.glucose,
    this.weight,
    this.checked = false,
    this.symptoms = const {},
    this.outing = false,
  });

  final int water;

  /// Minutes walked.
  final int walk;

  /// Hours slept last night.
  final int? sleep;
  final Set<Meal> meals;
  final int? systolic;
  final int? diastolic;
  final int? glucose;
  final double? weight;

  /// Whether the symptom check was answered today.
  final bool checked;
  final Set<Symptom> symptoms;

  /// Went out today: the phone was 200 m or more away from where the day
  /// started, within ten hours.
  final bool outing;

  bool get hasRecord =>
      water > 0 ||
      walk > 0 ||
      sleep != null ||
      meals.isNotEmpty ||
      systolic != null ||
      glucose != null ||
      weight != null ||
      checked;

  HealthDay copyWith({
    int? water,
    int? walk,
    int? Function()? sleep,
    Set<Meal>? meals,
    int? Function()? systolic,
    int? Function()? diastolic,
    int? Function()? glucose,
    double? Function()? weight,
    bool? checked,
    Set<Symptom>? symptoms,
    bool? outing,
  }) => HealthDay(
    water: water ?? this.water,
    walk: walk ?? this.walk,
    sleep: sleep == null ? this.sleep : sleep(),
    meals: meals ?? this.meals,
    systolic: systolic == null ? this.systolic : systolic(),
    diastolic: diastolic == null ? this.diastolic : diastolic(),
    glucose: glucose == null ? this.glucose : glucose(),
    weight: weight == null ? this.weight : weight(),
    checked: checked ?? this.checked,
    symptoms: symptoms ?? this.symptoms,
    outing: outing ?? this.outing,
  );

  factory HealthDay.fromJson(Map<String, dynamic> json) => HealthDay(
    water: json['water'] as int,
    walk: json['walk'] as int,
    sleep: json['sleep'] as int?,
    meals: {
      for (final name in (json['meals'] as List<dynamic>).cast<String>())
        ...Meal.values.where((meal) => meal.name == name),
    },
    systolic: json['systolic'] as int?,
    diastolic: json['diastolic'] as int?,
    glucose: json['glucose'] as int?,
    weight: (json['weight'] as num?)?.toDouble(),
    checked: json['checked'] as bool,
    symptoms: {
      for (final name in (json['symptoms'] as List<dynamic>).cast<String>())
        ...Symptom.values.where((symptom) => symptom.name == name),
    },
    outing: json['outing'] == true,
  );

  Map<String, Object?> toJson() => {
    'water': water,
    'walk': walk,
    'sleep': sleep,
    'meals': meals.map((meal) => meal.name).toList(),
    'systolic': systolic,
    'diastolic': diastolic,
    'glucose': glucose,
    'weight': weight,
    'checked': checked,
    'symptoms': symptoms.map((symptom) => symptom.name).toList(),
    if (outing) 'outing': true,
  };
}

class HealthLog {
  const HealthLog([this.days = const {}]);

  final Map<String, HealthDay> days;

  HealthDay on(DateTime time) => days[dayKey(time)] ?? const HealthDay();

  HealthLog put(DateTime time, HealthDay day) =>
      HealthLog({...days, dayKey(time): day});

  /// The newest day, within [range] days of [now], that has a value.
  (String, T)? latest<T>(
    DateTime now,
    T? Function(HealthDay) pick, {
    int range = 30,
  }) {
    final keys = days.keys.toList()..sort();
    final oldest = dayKey(now.subtract(Duration(days: range)));
    for (final key in keys.reversed) {
      if (key.compareTo(dayKey(now)) > 0 || key.compareTo(oldest) < 0) {
        continue;
      }
      final value = pick(days[key]!);
      if (value != null) return (key, value);
    }
    return null;
  }

  factory HealthLog.fromJson(Map<String, dynamic> json) => HealthLog({
    for (final entry in json.entries)
      entry.key: HealthDay.fromJson(entry.value as Map<String, dynamic>),
  });

  Map<String, Object> toJson() => {
    for (final entry in days.entries) entry.key: entry.value.toJson(),
  };
}
