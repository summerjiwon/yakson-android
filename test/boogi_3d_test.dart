import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yakson_care/boogi.dart';
import 'package:yakson_care/boogi_3d.dart';
import 'package:yakson_care/boogi_mesh.dart';

void main() {
  test("3D 부기 keeps the guide's size in every outfit", () {
    for (final outfit in outfits) {
      final mesh = buildBoogi(outfit.id);
      expect(mesh.vertexCount, lessThan(65536), reason: outfit.id);
      expect(mesh.triangles.every((i) => i < mesh.vertexCount), isTrue);
      final (low, high) = buildBoogi(outfit.id, outlines: false).bounds;
      expect(
        low.y,
        closeTo(0, .02),
        reason: '${outfit.id} stands on the floor',
      );
      // Only hats may reach above the glasses.
      if (outfit3D(outfit.id).extras == null) {
        expect(high.y, closeTo(1.27, .05), reason: outfit.id);
      }
    }
    // The body itself: 1 tall, widest (0.53) about three quarters down.
    expect(BoogiJoints.bodyTop - BoogiJoints.bodyBottom, closeTo(1, 1e-9));
    var widest = 0.0, at = 0.0;
    for (var t = 0.0; t <= 1; t += .01) {
      if (bodyRadius(t) > widest) (widest, at) = (bodyRadius(t), t);
    }
    expect(widest * 2, closeTo(.53, .01));
    expect(at, closeTo(.75, .05));
  });

  test('every move ends back at a resting pose', () {
    for (final move in BoogiMove.values) {
      final end = boogiFrame(move, move.seconds, 0);
      final rest = boogiFrame(BoogiMove.idle, 0, 0);
      expect(end.armRight, closeTo(rest.armRight, .05), reason: move.name);
      expect(end.rise, closeTo(0, .02), reason: move.name);
    }
    final wave = boogiFrame(BoogiMove.wave, 1.3, 0);
    expect(wave.armRight, greaterThan(1.1), reason: 'the arm goes up');
    final wink = boogiFrame(BoogiMove.wink, .9, 0);
    expect(wink.blinkLeft, closeTo(1, .01));
    expect(wink.blinkRight, 0);
  });

  testWidgets('3D 부기 draws in every outfit and holds still when asked', (
    tester,
  ) async {
    for (final outfit in outfits) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(child: BoogiModelView(outfit: outfit.id)),
        ),
      );
      expect(tester.takeException(), isNull);
    }
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
