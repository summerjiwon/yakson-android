import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'ai.dart';

/// Largest side of a 약봉투 photo sent to the operator.
const envelopeSide = 1600;

/// Largest 약봉투 photo the operator's server keeps (it allows 900000).
const envelopeBytes = 850000;

/// Shrinks a photo for the operator; see [shrinkEnvelopeNow].
typedef ShrinkPhoto = Future<Uint8List?> Function(Uint8List photo);

bool _fits(Uint8List photo) =>
    imageType(photo) == 'image/jpeg' && photo.length <= envelopeBytes;

/// [shrinkEnvelopeNow], off the main thread when it has work to do.
Future<Uint8List?> shrinkEnvelope(Uint8List photo) async {
  if (_fits(photo)) return photo;
  return compute(shrinkEnvelopeNow, photo);
}

/// Makes a 약봉투 photo fit the operator's server. A JPEG that already fits
/// is kept as it is, so the writing reads as well as on the phone; anything
/// else is turned upright, shrunk to [envelopeSide] and saved as a JPEG.
/// Null if it cannot be read or made small enough.
Uint8List? shrinkEnvelopeNow(Uint8List photo) {
  if (_fits(photo)) return photo;
  try {
    final decoded = img.decodeImage(photo);
    if (decoded == null) return null;
    var upright = img.bakeOrientation(decoded);
    if (max(upright.width, upright.height) > envelopeSide) {
      upright = upright.width >= upright.height
          ? img.copyResize(
              upright,
              width: envelopeSide,
              interpolation: img.Interpolation.average,
            )
          : img.copyResize(
              upright,
              height: envelopeSide,
              interpolation: img.Interpolation.average,
            );
    }
    for (final quality in const [82, 70, 55]) {
      final jpeg = img.encodeJpg(upright, quality: quality);
      if (jpeg.length <= envelopeBytes) return jpeg;
    }
    return null;
  } on Object {
    return null;
  }
}
