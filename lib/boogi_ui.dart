import 'dart:async';

import 'package:flutter/material.dart';

import 'boogi.dart';
import 'boogi_3d.dart';
import 'tokens.dart';

Widget boogiPicture(String asset, double height, {String? label}) =>
    Image.asset(
      asset,
      height: height,
      fit: BoxFit.contain,
      semanticLabel: label,
      excludeFromSemantics: label == null,
    );

/// What 부기 is saying on a screen, with the art that goes with it.
class BoogiLine {
  const BoogiLine(this.art, this.text);

  final String art;
  final String text;
}

/// The move 3D 부기 makes for what it is saying.
BoogiMove moveFor(String art) {
  var file = art.split('/').last.replaceAll('.png', '');
  // Dressed pictures are named outfit_pose, like hanbok_cheer.
  if (art.contains('/dress/')) file = file.substring(file.indexOf('_') + 1);
  return switch (file) {
    'hello' => BoogiMove.wave,
    'proud' || 'face_happy' => BoogiMove.dance,
    'cheer' || 'hero' => BoogiMove.cheer,
    'love' || 'good' || 'face_wink' => BoogiMove.wink,
    'confused' ||
    'teacher' ||
    'tired' ||
    'dizzy' ||
    'face_sad' ||
    'face_surprised' => BoogiMove.think,
    _ => BoogiMove.idle,
  };
}

/// 3D 부기 in its outfit: moves with what it says and when touched, and
/// turns when dragged sideways or when "한 바퀴 돌기" is pressed.
class Boogi3D extends StatefulWidget {
  const Boogi3D({
    super.key,
    required this.outfit,
    this.move = BoogiMove.idle,
    this.height = 260,
  });

  /// An outfit id from [outfits].
  final String outfit;
  final BoogiMove move;
  final double height;

  @override
  State<Boogi3D> createState() => _Boogi3DState();
}

class _Boogi3DState extends State<Boogi3D> {
  final _model = GlobalKey<BoogiModelViewState>();

  void _play(BoogiMove move) => _model.currentState?.play(move);

  @override
  Widget build(BuildContext context) {
    final outfit = outfitById(widget.outfit);
    final button = TextButton.styleFrom(minimumSize: const Size(48, 48));
    final words = type(17, w: FontWeight.w700, c: YaksonColor.brandStrong);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: outfit.id == 'base' ? '3D 부기' : '${outfit.name} 옷을 입은 3D 부기',
          hint: '누르면 움직이고, 옆으로 밀면 돌아요',
          image: true,
          child: Center(
            child: BoogiModelView(
              key: _model,
              outfit: outfit.id,
              move: widget.move,
              height: widget.height,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '누르면 움직이고, 옆으로 밀면 돌아요',
          style: type(16, c: YaksonColor.secondary),
          textAlign: TextAlign.center,
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            TextButton.icon(
              style: button,
              onPressed: () => _play(BoogiMove.spin),
              icon: const Icon(Icons.threesixty),
              label: Text('한 바퀴 돌기', style: words),
            ),
            TextButton.icon(
              style: button,
              onPressed: () => _play(BoogiMove.dance),
              icon: const Icon(Icons.music_note),
              label: Text('춤 보기', style: words),
            ),
          ],
        ),
      ],
    );
  }
}

/// Lets 부기 bob gently, unless the phone asks for less motion.
///
/// Only the position moves; the artwork itself is never changed.
class BoogiBounce extends StatefulWidget {
  const BoogiBounce({super.key, required this.child});

  final Widget child;

  @override
  State<BoogiBounce> createState() => _BoogiBounceState();
}

class _BoogiBounceState extends State<BoogiBounce>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      unawaited(_motion.repeat(reverse: true));
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _motion,
    builder: (context, child) => Transform.translate(
      offset: Offset(0, -8 * Curves.easeInOut.transform(_motion.value)),
      child: child,
    ),
    child: widget.child,
  );
}

class BoogiSays extends StatelessWidget {
  const BoogiSays({
    super.key,
    required this.line,
    this.title,
    this.onVoice,
    this.size = 104,
    this.color = YaksonColor.boogiSubtle,
  });

  final BoogiLine line;

  /// A heading shown above 부기's words, such as the greeting.
  final String? title;
  final VoidCallback? onVoice;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CardSurface(
    color: color,
    padding: const EdgeInsets.all(14),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: size * .8,
          child: boogiPicture(line.art, size, label: '부기'),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: YaksonColor.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (title case final String heading)
                    Padding(
                      padding: const EdgeInsets.only(right: 8, bottom: 4),
                      child: Text(heading, style: type(23, w: FontWeight.w800)),
                    ),
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        line.text,
                        style: type(19, w: FontWeight.w700, height: 1.35),
                      ),
                    ),
                  ),
                  if (onVoice == null)
                    const SizedBox(height: 8)
                  else
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(56, 48),
                          foregroundColor: YaksonColor.boogiText,
                        ),
                        onPressed: onVoice,
                        icon: const Icon(Icons.volume_up_rounded, size: 24),
                        label: Text(
                          '듣기',
                          style: type(
                            17,
                            w: FontWeight.w800,
                            c: YaksonColor.boogiText,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class CoinChip extends StatelessWidget {
  const CoinChip({super.key, required this.state});

  final BoogiState state;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '부기 레벨 ${state.level}, 코인 ${state.coins}개',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: YaksonColor.boogiSubtle,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          'Lv.${state.level} · 코인 ${state.coins}',
          style: type(17, w: FontWeight.w800, c: YaksonColor.boogiText),
        ),
      ),
    ),
  );
}

/// The 부기 키우기 tab: grow 부기 with healthy habits and dress it up.
class BoogiRoom extends StatelessWidget {
  const BoogiRoom({
    super.key,
    required this.now,
    required this.state,
    required this.line,
    required this.onPet,
    required this.onFeed,
    required this.onTalk,
    required this.onAttend,
    required this.onShop,
    this.onVoice,
    this.onRanking,
    this.onView,
    this.steps = const {},
  });

  /// How far each mission has got today, and a button that does it.
  final Map<Mission, MissionStep> steps;

  /// Switches between 3D 부기 and the drawn 부기, both in its outfit.
  final ValueChanged<bool>? onView;

  final DateTime now;
  final BoogiState state;

  /// Opens the online ranking.
  final VoidCallback? onRanking;
  final BoogiLine line;
  final VoidCallback onPet;
  final VoidCallback onFeed;
  final VoidCallback onTalk;
  final VoidCallback onAttend;
  final VoidCallback onShop;
  final VoidCallback? onVoice;

  @override
  Widget build(BuildContext context) {
    final today = state.on(now);
    final attended = today.claimed.contains(Mission.attendance);
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text('부기 키우기', style: type(32, w: FontWeight.w800)),
              CoinChip(state: state),
            ],
          ),
        ),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onView case final onView?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      for (final (three, label) in [
                        (true, '3D 부기'),
                        (false, '그림 부기'),
                      ]) ...[
                        if (!three) const SizedBox(width: 8),
                        Expanded(
                          child: Semantics(
                            selected: state.view3d == three,
                            child: YaksonButton(
                              label,
                              minHeight: 48,
                              size: 17,
                              background: state.view3d == three
                                  ? YaksonColor.boogi
                                  : YaksonColor.neutral,
                              foreground: YaksonColor.primary,
                              onPressed: () => onView(three),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (state.view3d)
                Boogi3D(
                  outfit: state.outfit,
                  move: moveFor(line.art),
                  height: 260,
                )
              else
                Center(
                  child: BoogiBounce(
                    child: boogiPicture(
                      outfitById(state.outfit).asset,
                      220,
                      label: '${outfitById(state.outfit).name} 옷을 입은 부기',
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '레벨 ${state.level}',
                style: type(24, w: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: YaksonColor.boogiSubtle,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    state.title,
                    style: type(
                      19,
                      w: FontWeight.w800,
                      c: YaksonColor.boogiText,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Semantics(
                label: '다음 레벨까지 ${100 - state.levelXp}점',
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: state.levelXp / 100,
                    minHeight: 16,
                    color: YaksonColor.boogi,
                    backgroundColor: YaksonColor.neutral,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '다음 레벨까지 ${100 - state.levelXp}점',
                style: type(17, c: YaksonColor.secondary),
                textAlign: TextAlign.center,
              ),
              if (state.nextTitle case final next?) ...[
                const SizedBox(height: 4),
                Text(
                  '레벨 ${next.level}이 되면 「${next.title}」',
                  style: type(17, c: YaksonColor.secondary),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        BoogiSays(line: line, onVoice: onVoice, size: 110),
        const SizedBox(height: 12),
        _ActionGrid(
          children: [
            YaksonButton(
              '쓰다듬기',
              subtitle: '오늘 ${today.affection}/${BoogiState.affectionLimit}',
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              onPressed: state.canPet(now) ? onPet : null,
            ),
            YaksonButton(
              '밥 주기',
              subtitle: '오늘 ${today.meals}/${BoogiState.mealLimit}',
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              onPressed: state.canFeed(now) ? onFeed : null,
            ),
            YaksonButton(
              '부기와 대화',
              background: YaksonColor.surface,
              foreground: YaksonColor.primary,
              onPressed: onTalk,
            ),
            YaksonButton(
              attended ? '출석 완료' : '출석 체크',
              subtitle: attended ? null : '코인 ${Mission.attendance.coins}개',
              background: attended ? YaksonColor.neutral : YaksonColor.boogi,
              foreground: YaksonColor.primary,
              onPressed: attended ? null : onAttend,
            ),
          ],
        ),
        const SizedBox(height: 12),
        YaksonButton(
          '부기 옷 가게',
          onPressed: onShop,
          background: YaksonColor.brandStrong,
        ),
        const SizedBox(height: 12),
        CardSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('오늘의 건강 미션', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                '버튼을 눌러 미션을 하면 바로 코인을 받아요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              for (final (index, mission) in Mission.values.indexed) ...[
                if (index > 0) const Divider(height: 24),
                if (index == 0) const SizedBox(height: 12),
                _MissionRow(
                  mission: mission,
                  done: today.claimed.contains(mission),
                  step: steps[mission],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        CardSurface(
          color: YaksonColor.boogiSubtle,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('리워드 포인트', style: type(22, w: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                '이번 주 ${state.weekPoints(now)}점 · 모두 ${state.points}점',
                style: type(24, w: FontWeight.w800, c: YaksonColor.boogiText),
              ),
              const SizedBox(height: 6),
              Text(
                '약을 제때 먹고 미션을 하면 쌓여요. 코인으로 옷을 사도 포인트는 줄지 않아요. '
                '순위에 참여하면 다른 어르신들과 이번 주 점수를 견줘 볼 수 있어요.',
                style: type(17, c: YaksonColor.secondary),
              ),
              if (onRanking != null) ...[
                const SizedBox(height: 12),
                YaksonButton(
                  '순위 보기',
                  minHeight: 56,
                  size: 18,
                  background: YaksonColor.boogi,
                  foreground: YaksonColor.primary,
                  onPressed: onRanking,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(boogiCopyright, style: type(14, c: YaksonColor.tertiary)),
        ),
      ],
    );
  }
}

class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final single =
          MediaQuery.textScalerOf(context).scale(22) > limits.maxWidth / 12;
      if (single) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) const SizedBox(height: 12),
              child,
            ],
          ],
        );
      }
      return Column(
        children: [
          for (var row = 0; row < children.length; row += 2) ...[
            if (row > 0) const SizedBox(height: 12),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: children[row]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: row + 1 < children.length
                        ? children[row + 1]
                        : const SizedBox(),
                  ),
                ],
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Today's progress on a mission and the button that does the next bit.
typedef MissionStep = ({String? progress, String? action, VoidCallback? onDo});

/// Today's quests on the home screen, each one done right there: coins come
/// the moment a quest is done, with no button to look for elsewhere.
class QuestCard extends StatelessWidget {
  const QuestCard({
    super.key,
    required this.state,
    required this.now,
    required this.steps,
  });

  static const missions = [
    Mission.water,
    Mission.walk,
    Mission.outing,
    Mission.allDoses,
    Mission.attendance,
  ];

  final BoogiState state;
  final DateTime now;
  final Map<Mission, MissionStep> steps;

  @override
  Widget build(BuildContext context) {
    final today = state.on(now);
    final done = missions.where(today.claimed.contains).length;
    return CardSurface(
      color: YaksonColor.boogiSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text('오늘의 퀘스트', style: type(22, w: FontWeight.w800)),
              Text(
                '${missions.length}개 중 $done개 완료',
                style: type(18, w: FontWeight.w800, c: YaksonColor.boogiText),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text('하면 바로 코인을 받아요.', style: type(17, c: YaksonColor.secondary)),
          for (final mission in missions) ...[
            const Divider(height: 24),
            _MissionRow(
              mission: mission,
              done: today.claimed.contains(mission),
              step: steps[mission],
            ),
          ],
        ],
      ),
    );
  }
}

class _MissionRow extends StatelessWidget {
  const _MissionRow({required this.mission, required this.done, this.step});

  final Mission mission;
  final bool done;
  final MissionStep? step;

  @override
  Widget build(BuildContext context) {
    final progress = step?.progress;
    final action = step?.action;
    final onDo = step?.onDo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label:
              '${mission.label}, '
              '${progress == null ? '' : '$progress, '}'
              '${done ? '완료' : '코인 ${mission.coins}개'}',
          excludeSemantics: true,
          child: Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: done ? YaksonColor.brand : YaksonColor.neutral,
                child: Icon(
                  done ? Icons.check_rounded : Icons.flag_rounded,
                  color: done ? YaksonColor.onColor : YaksonColor.tertiary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      keepWords(mission.label),
                      style: type(19, w: FontWeight.w700),
                    ),
                    if (progress != null)
                      Text(
                        keepWords(progress),
                        style: type(17, c: YaksonColor.secondary),
                      ),
                  ],
                ),
              ),
              Text(
                done ? '완료' : '+${mission.coins}',
                style: type(
                  18,
                  w: FontWeight.w800,
                  c: done ? YaksonColor.brandStrong : YaksonColor.boogiText,
                ),
              ),
            ],
          ),
        ),
        if (!done && action != null && onDo != null) ...[
          const SizedBox(height: 8),
          YaksonButton(
            action,
            minHeight: 52,
            size: 18,
            background: YaksonColor.boogi,
            foreground: YaksonColor.primary,
            onPressed: onDo,
          ),
        ],
      ],
    );
  }
}

class OutfitShop extends StatelessWidget {
  const OutfitShop({
    super.key,
    required this.state,
    required this.onBuy,
    required this.onWear,
  });

  final BoogiState state;
  final ValueChanged<Outfit> onBuy;
  final ValueChanged<Outfit> onWear;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
              onPressed: () => Navigator.maybePop(context),
              child: Text('뒤로', style: type(18, c: YaksonColor.brandStrong)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text('부기 옷 가게', style: type(30, w: FontWeight.w800)),
                CoinChip(state: state),
              ],
            ),
          ),
          for (final item in outfits) ...[
            CardSurface(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  SizedBox(
                    width: 96,
                    child: boogiPicture(item.asset, 120, label: item.name),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(item.name, style: type(22, w: FontWeight.w800)),
                        Text(
                          item.price == 0 ? '무료' : '코인 ${item.price}개',
                          style: type(18, c: YaksonColor.secondary),
                        ),
                        const SizedBox(height: 8),
                        _shopButton(item),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    ),
  );

  Widget _shopButton(Outfit item) {
    if (state.outfit == item.id) {
      return const YaksonButton(
        '입는 중',
        minHeight: 56,
        size: 18,
        background: YaksonColor.brandSubtle,
        foreground: YaksonColor.brandStrong,
        onPressed: null,
      );
    }
    if (state.owned.contains(item.id)) {
      return YaksonButton(
        '입히기',
        minHeight: 56,
        size: 18,
        background: YaksonColor.brandSubtle,
        foreground: YaksonColor.brandStrong,
        onPressed: () => onWear(item),
      );
    }
    return YaksonButton(
      state.coins >= item.price ? '${item.name} 사기' : '코인이 모자라요',
      minHeight: 56,
      size: 18,
      background: YaksonColor.boogi,
      foreground: YaksonColor.primary,
      onPressed: state.coins >= item.price ? () => onBuy(item) : null,
    );
  }
}

/// Topics for the scripted conversation with 부기.
enum Talk {
  good('기분 좋아요'),
  soso('그저 그래요'),
  unwell('몸이 불편해요'),
  nextDose('다음 약이 뭐예요?'),
  forgot('약 먹었는지 기억이 안 나요'),
  free('자유롭게 이야기하기');

  const Talk(this.label);

  final String label;
}

Future<Talk?> showBoogiTalk(BuildContext context, String name) =>
    showModalBottomSheet<Talk>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BoogiSays(
                line: BoogiLine(BoogiArt.hello.asset, '$name, 무엇이든 말씀해 주세요.'),
                size: 100,
              ),
              for (final talk in Talk.values) ...[
                const SizedBox(height: 10),
                YaksonButton(
                  talk.label,
                  minHeight: 60,
                  size: 20,
                  background: YaksonColor.neutral,
                  foreground: YaksonColor.primary,
                  onPressed: () => Navigator.pop(context, talk),
                ),
              ],
            ],
          ),
        ),
      ),
    );
