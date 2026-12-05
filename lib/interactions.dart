import 'dose.dart';

/// Ingredient groups found by name. Product names are common Korean brands.
enum _Group {
  warfarin(['와파린', '쿠마딘']),
  aspirin(['아스피린', '아스트릭스']),
  clopidogrel(['클로피도그렐', '플라빅스']),
  nsaid([
    '이부프로펜',
    '부루펜',
    '애드빌',
    '이지엔',
    '덱시부프로펜',
    '맥시부펜',
    '나프록센',
    '탁센',
    '디클로페낙',
    '아세클로페낙',
    '에어탈',
    '록소프로펜',
    '록소닌',
    '셀레콕시브',
    '쎄레브렉스',
    '멜록시캄',
  ]),
  acetaminophen(['아세트아미노펜', '타이레놀', '펜잘', '게보린', '판피린', '판콜', '테라플루', '써스펜']),
  nitrate(['니트로글리세린', '이소소르비드', '이소켓', '니코란딜', '시그마트']),
  pde5(['실데나필', '비아그라', '팔팔', '타다라필', '시알리스', '유데나필', '자이데나']),
  pressure([
    '혈압',
    '로사르탄',
    '코자',
    '발사르탄',
    '디오반',
    '텔미사르탄',
    '미카르디스',
    '올메사르탄',
    '올메텍',
    '칸데사르탄',
    '아타칸',
    '이르베사르탄',
    '아프로벨',
    '라미프릴',
    '트리테이스',
  ]);

  const _Group(this.words);

  final List<String> words;

  bool matches(String name) {
    final plain = name.replaceAll(' ', '');
    return words.any(plain.contains);
  }
}

/// A combination worth asking a pharmacist about.
class Caution {
  const Caution(this.names, this.title, this.detail, {this.serious = false});

  final List<String> names;
  final String title;
  final String detail;

  /// A combination that is usually not allowed together.
  final bool serious;
}

/// Checks the active medicines against well-known risky combinations.
///
/// It only knows the names above, so an empty result never means the
/// combination is safe; the screen always says to ask a pharmacist.
List<Caution> checkInteractions(Iterable<Medicine> medicines) {
  final active = medicines.where((medicine) => medicine.active).toList();
  List<String> named(_Group group) => [
    for (final medicine in active)
      if (group.matches(medicine.name)) medicine.name,
  ];
  final found = {for (final group in _Group.values) group: named(group)};
  final cautions = <Caution>[];

  void pair(
    List<_Group> first,
    List<_Group> second,
    String title,
    String detail, {
    bool serious = false,
  }) {
    final a = {for (final group in first) ...found[group]!};
    final b = {for (final group in second) ...found[group]!}.difference(a);
    if (a.isEmpty || b.isEmpty) return;
    cautions.add(Caution([...a, ...b], title, detail, serious: serious));
  }

  void twice(_Group group, String title, String detail) {
    final names = found[group]!.toSet();
    if (names.length >= 2) cautions.add(Caution([...names], title, detail));
  }

  pair(
    [_Group.nitrate],
    [_Group.pde5],
    '함께 드시면 안 되는 조합이에요',
    '혈압이 갑자기 크게 떨어질 수 있어요. 드시기 전에 꼭 의사·약사와 상의해 주세요.',
    serious: true,
  );
  pair(
    [_Group.warfarin],
    [_Group.aspirin, _Group.clopidogrel, _Group.nsaid],
    '피가 잘 멈추지 않을 수 있어요',
    '함께 드시면 출혈 위험이 커져요. 멍이나 잇몸 출혈이 있으면 바로 알려 주세요.',
    serious: true,
  );
  pair(
    [_Group.aspirin, _Group.clopidogrel],
    [_Group.nsaid],
    '위장 출혈에 주의가 필요해요',
    '혈전 예방약과 진통소염제를 함께 드시면 위가 상하거나 출혈이 생길 수 있어요.',
  );
  pair(
    [_Group.pressure],
    [_Group.nsaid],
    '혈압약 효과가 약해질 수 있어요',
    '진통소염제를 오래 함께 드시면 혈압이 오르거나 콩팥에 부담이 될 수 있어요.',
  );
  twice(_Group.nsaid, '비슷한 진통소염제가 겹쳐요', '같은 계열 약을 함께 드시면 위장과 콩팥에 부담이 커져요.');
  twice(
    _Group.acetaminophen,
    '해열진통제 성분이 겹쳐요',
    '아세트아미노펜이 든 약을 여러 개 드시면 간이 상할 수 있어요.',
  );

  final seen = <String, String>{};
  for (final medicine in active) {
    final key = medicine.name.replaceAll(' ', '');
    final first = seen[key];
    if (first != null) {
      cautions.add(
        Caution(
          [first, medicine.name],
          '같은 약이 두 번 등록됐어요',
          '한 번에 두 배를 드시지 않도록 하나를 정리해 주세요.',
        ),
      );
    } else {
      seen[key] = medicine.name;
    }
  }
  return cautions;
}
