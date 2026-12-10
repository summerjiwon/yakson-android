import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

abstract final class YaksonColor {
  static const canvas = Color(0xFFF2F4F6);
  static const surface = Color(0xFFFFFFFF);
  static const neutral = canvas;
  static const line = Color(0xFFE5E8EB);
  static const muted = Color(0xFFB0B8C1);
  static const brand = Color(0xFF0B8A5B);
  static const brandSubtle = Color(0xFFE6F6EF);
  static const brandMuted = Color(0xFF9ED9BF);
  static const brandStrong = Color(0xFF076B46);
  static const danger = Color(0xFFD92D2D);
  static const dangerText = Color(0xFFC4271F);
  static const dangerSubtle = Color(0xFFFDECEC);
  static const warning = Color(0xFFE08A00);
  static const warningText = Color(0xFF8A5200);
  static const warningSubtle = Color(0xFFFFF4E0);
  static const primary = Color(0xFF191F28);
  static const body = Color(0xFF333D4B);
  static const secondary = Color(0xFF4E5968);
  static const tertiary = Color(0xFF6B7684);
  static const onColor = surface;

  // 부기 brand accents.
  static const boogi = Color(0xFFFFD400);
  static const boogiSubtle = Color(0xFFFFF7CC);
  static const boogiText = Color(0xFF6B5600);
}

/// KoddiUD 온고딕: 한국장애인개발원이 고령자·저시력자도 읽기 쉽게 만든 서체.
/// 한글과 숫자·영문 모두 이 서체로 쓰고, 없는 기호만 Inter로 채운다.
const uiFont = 'KoddiUD OnGothic';
const uiFontFallback = 'Inter';

/// How big the app's words are.
///
/// The app's own sizes are already large for older eyes, so the phone's
/// text size (often set to the largest) would make words spill over one
/// another. The person picks one of these three instead, and before they
/// pick, the phone's size is followed only up to [huge].
enum TextSize {
  normal(1.0, '보통'),
  large(1.15, '크게'),
  huge(1.3, '아주 크게');

  const TextSize(this.factor, this.label);

  final double factor;
  final String label;

  static TextSize? byName(String name) {
    for (final size in values) {
      if (size.name == name) return size;
    }
    return null;
  }

  /// How much bigger the phone shows words than usual.
  static double phoneFactor(TextScaler phone) => phone.scale(18) / 18;

  /// The size nearest to how the phone shows words.
  static TextSize nearest(TextScaler phone) {
    final factor = phoneFactor(phone);
    if (factor >= (large.factor + huge.factor) / 2) return huge;
    if (factor >= (normal.factor + large.factor) / 2) return large;
    return normal;
  }
}

/// The text scale the whole app uses: the [chosen] size, or else the
/// [phone]'s own, kept between [TextSize.normal] and [TextSize.huge].
///
/// Always a plain (linear) scale: the date picker and other parts clamp it
/// again, which a clamped scale cannot always take.
TextScaler appTextScaler(TextScaler phone, TextSize? chosen) =>
    TextScaler.linear(
      chosen?.factor ??
          TextSize.phoneFactor(
            phone,
          ).clamp(TextSize.normal.factor, TextSize.huge.factor),
    );

TextStyle type(
  double size, {
  FontWeight w = FontWeight.w500,
  Color c = YaksonColor.primary,
  double height = 1.25,
}) => TextStyle(
  fontFamily: uiFont,
  fontFamilyFallback: const [uiFontFallback],
  fontSize: size,
  fontWeight: w,
  color: c,
  height: height,
);

/// [text] with a word joiner (U+2060) between the letters of each word, so
/// lines break only at spaces: "드시지" never ends up split as "드 / 시지".
/// Only 한글, Latin letters and digits are joined; emoji stay as they are.
String keepWords(String text) {
  bool letter(int c) =>
      (c >= 0xAC00 && c <= 0xD7A3) ||
      (c >= 0x1100 && c <= 0x11FF) ||
      (c >= 0x3130 && c <= 0x318F) ||
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x5A) ||
      (c >= 0x61 && c <= 0x7A);
  final out = StringBuffer();
  var last = 0;
  for (final c in text.runes) {
    if (letter(last) && letter(c)) out.write('\u2060');
    out.writeCharCode(c);
    last = c;
  }
  return out.toString();
}

Widget figmaIcon(String file, double size, {Color? color}) => SvgPicture.asset(
  'assets/figma/$file.svg',
  width: size,
  height: size,
  excludeFromSemantics: true,
  colorFilter: color == null ? null : ColorFilter.mode(color, BlendMode.srcIn),
);

class CardSurface extends StatelessWidget {
  const CardSurface({
    super.key,
    required this.child,
    this.color = YaksonColor.surface,
    this.radius = 32,
    this.padding = const EdgeInsets.all(24),
  });

  final Widget child;
  final Color color;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Padding(padding: padding, child: child),
  );
}

class YaksonButton extends StatelessWidget {
  const YaksonButton(
    this.label, {
    super.key,
    required this.onPressed,
    this.icon,
    this.subtitle,
    this.minHeight = 72,
    this.background = YaksonColor.brandStrong,
    this.foreground = YaksonColor.onColor,
    this.radius = 22,
    this.size = 22,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final String? subtitle;
  final double minHeight;
  final Color background;
  final Color foreground;
  final double radius;
  final double size;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: background,
      foregroundColor: foreground,
      minimumSize: Size(56, minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        ?icon,
        Text.rich(
          TextSpan(
            text: label,
            children: [
              if (subtitle case final String detail)
                TextSpan(
                  text: '\n$detail',
                  style: type(
                    16,
                    c: onPressed == null ? YaksonColor.secondary : foreground,
                  ),
                ),
            ],
          ),
          textAlign: TextAlign.center,
          style: type(
            size,
            w: FontWeight.w800,
            c: onPressed == null ? YaksonColor.secondary : foreground,
          ),
        ),
      ],
    ),
  );
}
