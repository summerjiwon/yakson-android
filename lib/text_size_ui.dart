import 'package:flutter/material.dart';

import 'tokens.dart';

/// The three text sizes, each written at its own size so the person can see
/// which one reads best. Used in settings and when 부기 first asks.
class TextSizeChoices extends StatelessWidget {
  const TextSizeChoices({
    super.key,
    required this.selected,
    required this.onPick,
  });

  /// The size in use now, marked with a tick.
  final TextSize selected;
  final ValueChanged<TextSize> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final size in TextSize.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Choice(
            size: size,
            on: size == selected,
            onTap: () => onPick(size),
          ),
        ),
    ],
  );
}

class _Choice extends StatelessWidget {
  const _Choice({required this.size, required this.on, required this.onTap});

  final TextSize size;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    label: '글씨 ${size.label}',
    excludeSemantics: true,
    child: Material(
      color: on ? YaksonColor.brandSubtle : YaksonColor.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: on ? YaksonColor.brandStrong : YaksonColor.line,
          width: on ? 3 : 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
            child: Row(
              children: [
                Expanded(
                  // Each choice shows its own size, whatever is in use now.
                  child: MediaQuery.withClampedTextScaling(
                    minScaleFactor: size.factor,
                    maxScaleFactor: size.factor,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          size.label,
                          style: type(
                            20,
                            w: FontWeight.w800,
                            c: on
                                ? YaksonColor.brandStrong
                                : YaksonColor.primary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          keepWords('약 드실 시간이에요'),
                          style: type(17, c: YaksonColor.secondary),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  on ? Icons.check_circle : Icons.circle_outlined,
                  size: 32,
                  color: on ? YaksonColor.brandStrong : YaksonColor.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Asks which text size reads best. The dialog itself is drawn at the usual
/// size so it fits on any phone. Returns null when put off.
Future<TextSize?> askTextSize(BuildContext context, TextSize suggested) =>
    showDialog<TextSize>(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        var picked = suggested;
        return MediaQuery.withNoTextScaling(
          child: StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
              insetPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 24,
              ),
              title: Text('글씨 크기를 골라 주세요', style: type(24, w: FontWeight.w800)),
              content: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '휴대폰 글씨가 크게 되어 있어요. 이 앱은 글씨가 원래 커서, '
                      '제일 잘 보이는 크기를 골라 주시면 글씨가 겹치지 않아요.',
                      style: type(18, c: YaksonColor.secondary, height: 1.4),
                    ),
                    const SizedBox(height: 14),
                    TextSizeChoices(
                      selected: picked,
                      onPick: (size) => refresh(() => picked = size),
                    ),
                    Text(
                      '나중에 내 약통 > 설정 > 글씨 크기에서 바꿀 수 있어요.',
                      style: type(16, c: YaksonColor.tertiary, height: 1.4),
                    ),
                  ],
                ),
              ),
              actions: [
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    backgroundColor: YaksonColor.brandStrong,
                  ),
                  onPressed: () => Navigator.pop(context, picked),
                  child: Text(
                    '이 크기로 할게요',
                    style: type(20, w: FontWeight.w800, c: YaksonColor.onColor),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
