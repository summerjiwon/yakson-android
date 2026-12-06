import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'boogi_mesh.dart';

/// What 3D 부기 is doing.
enum BoogiMove {
  idle(0),
  wave(2.6),
  dance(3.2),
  cheer(2.4),
  wink(1.8),
  think(2.6),
  hop(1.1),
  spin(1.7),
  tickle(1.8),
  nod(1.4);

  const BoogiMove(this.seconds);

  /// How long the move lasts before 부기 goes back to standing.
  final double seconds;
}

/// The body angles of one moment of a move.
class BoogiFrame {
  double twist = 0, lean = 0, rise = 0, bow = 0;
  double squashX = 1, squashY = 1;
  double armLeft = 0, armRight = 0, swingLeft = 0, swingRight = 0;
  double legLeft = 0, legRight = 0;
  double blinkLeft = 0, blinkRight = 0;
  double mouth = 0;
}

double _ease(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// In and out of a held pose over [t] seconds of a [length]-second move.
double _hold(double t, double length, {double edge = .3}) =>
    _ease(t / edge) * _ease((length - t) / edge);

/// 부기's body at [t] seconds into [move]; [clock] keeps running for
/// breathing and blinking.
BoogiFrame boogiFrame(
  BoogiMove move,
  double t,
  double clock, {
  bool talk = false,
}) {
  final f = BoogiFrame();
  // Breathing, a slow look around, arms resting, and a blink now and then.
  final breathe = math.sin(clock * 2.2);
  f.squashY = 1 + .012 * breathe;
  f.squashX = 1 - .006 * breathe;
  f.armLeft = .04 * math.sin(clock * 1.3);
  f.armRight = .04 * math.sin(clock * 1.3 + 1);
  f.twist = .18 * math.sin(clock * .37);
  final blinkAt = clock % 3.7;
  f.blinkLeft = f.blinkRight = blinkAt < .14
      ? math.sin(blinkAt / .14 * math.pi)
      : 0;
  if (talk) f.mouth = .5 + .5 * math.sin(clock * 15).abs();

  final len = move.seconds;
  final h = _hold(t, len);
  switch (move) {
    case BoogiMove.idle:
      break;
    case BoogiMove.wave:
      f.armRight = h * (1.45 + .3 * math.sin(t * 11));
      f.lean = -.06 * h;
      f.twist *= 1 - h;
      f.mouth = math.max(f.mouth, h * (.4 + .4 * math.sin(t * 9).abs()));
    case BoogiMove.dance:
      final beat = t * 6.2;
      f.lean = h * .16 * math.sin(beat);
      f.rise = h * .045 * math.sin(beat).abs();
      f.armLeft = h * (1.15 + .55 * math.sin(beat));
      f.armRight = h * (1.15 - .55 * math.sin(beat));
      f.legLeft = h * .35 * math.max(0, math.sin(beat));
      f.legRight = h * .35 * math.max(0, -math.sin(beat));
      f.twist = h * .35 * math.sin(t * 3.1);
      f.mouth = h * .6;
    case BoogiMove.cheer:
      f.armLeft = f.armRight = h * (1.6 + .15 * math.sin(t * 16));
      final hop = (t / .6) % 2 < 1 ? math.sin((t % .6) / .6 * math.pi) : 0.0;
      f.rise = h * .12 * hop;
      f.squashY *= 1 + .05 * hop * h;
      f.twist *= 1 - h;
      f.mouth = h * .8;
    case BoogiMove.wink:
      f.blinkLeft = h;
      f.lean = .1 * h;
      f.armRight = h * .9;
      f.twist *= 1 - h;
    case BoogiMove.think:
      f.lean = -.11 * h;
      f.armLeft = h * 1.55;
      f.swingLeft = -h * .9;
      f.twist = h * -.25 + (1 - h) * f.twist;
    case BoogiMove.hop:
      final up = t < .25
          ? 0.0
          : t < .8
          ? math.sin((t - .25) / .55 * math.pi)
          : 0.0;
      final squat = t < .25
          ? math.sin(t / .25 * math.pi)
          : t > .8
          ? math.sin((t - .8) / .3 * math.pi).clamp(0.0, 1.0)
          : 0.0;
      f.rise = .22 * up;
      f.squashY *= 1 - .12 * squat + .06 * up;
      f.squashX *= 1 + .08 * squat;
      f.armLeft = f.armRight = .9 * up;
      f.mouth = .6 * up;
    case BoogiMove.spin:
      f.twist = 2 * math.pi * _ease(t / len);
      f.armLeft = f.armRight = .7 * h;
    case BoogiMove.tickle:
      final shake = math.sin(t * 26) * h;
      f.lean = .12 * shake;
      f.squashY *= 1 + .03 * shake;
      f.armLeft = h * (1 + .6 * math.sin(t * 22));
      f.armRight = h * (1 - .6 * math.sin(t * 22));
      f.blinkLeft = f.blinkRight = .85 * h;
      f.mouth = h;
      f.twist *= 1 - h;
    case BoogiMove.nod:
      f.bow = h * .12 * math.sin(t * 9).abs();
      f.lean = .05 * h;
      f.mouth = h * .4;
  }
  return f;
}

/// A 3x4 affine matrix, rows of (r r r t).
class _M {
  _M(this.m);

  final Float64List m;

  factory _M.translate(double x, double y, double z) =>
      _M(Float64List.fromList([1, 0, 0, x, 0, 1, 0, y, 0, 0, 1, z]));

  factory _M.scale(double x, double y, double z) =>
      _M(Float64List.fromList([x, 0, 0, 0, 0, y, 0, 0, 0, 0, z, 0]));

  factory _M.rotX(double a) {
    final c = math.cos(a), s = math.sin(a);
    return _M(Float64List.fromList([1, 0, 0, 0, 0, c, -s, 0, 0, s, c, 0]));
  }

  factory _M.rotY(double a) {
    final c = math.cos(a), s = math.sin(a);
    return _M(Float64List.fromList([c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0]));
  }

  factory _M.rotZ(double a) {
    final c = math.cos(a), s = math.sin(a);
    return _M(Float64List.fromList([c, -s, 0, 0, s, c, 0, 0, 0, 0, 1, 0]));
  }

  /// This, then [o] applied first: (this × o).
  _M operator *(_M o) {
    final a = m, b = o.m;
    final r = Float64List(12);
    for (var i = 0; i < 3; i++) {
      for (var j = 0; j < 4; j++) {
        var v =
            a[i * 4] * b[j] + a[i * 4 + 1] * b[4 + j] + a[i * 4 + 2] * b[8 + j];
        if (j == 3) v += a[i * 4 + 3];
        r[i * 4 + j] = v;
      }
    }
    return _M(r);
  }

  /// Turning or scaling about [p] instead of the origin.
  _M about(double x, double y, double z) =>
      _M.translate(x, y, z) * this * _M.translate(-x, -y, -z);
}

/// Draws [mesh] posed by [frame], turned by [yaw].
class BoogiPainter extends CustomPainter {
  BoogiPainter({
    required this.mesh,
    required this.frame,
    required this.yaw,
    this.shadow = true,
  });

  final BoogiMesh mesh;
  final BoogiFrame frame;
  final double yaw;
  final bool shadow;

  static const _camera = 6.0;
  static const _pitch = .1;

  List<_M> _partMatrices() {
    final f = frame;
    final root =
        _M.translate(0, f.rise, 0) *
        _M.rotY(f.twist) *
        _M.rotZ(f.lean).about(0, .05, 0) *
        _M.rotX(f.bow).about(0, .3, 0) *
        _M.scale(f.squashX, f.squashY, f.squashX);
    final sx = BoogiJoints.shoulderX, sy = BoogiJoints.shoulderY;
    final eyeY = BoogiJoints.eyeY;
    final beakZ = bodyRadius(.294) * bodyDepth - .02;
    return [
      for (final part in BoogiPart.values)
        switch (part) {
          BoogiPart.body || BoogiPart.hat => root,
          BoogiPart.eyeLeft =>
            root * _M.scale(1, 1 - .92 * f.blinkLeft, 1).about(0, eyeY, 0),
          BoogiPart.eyeRight =>
            root * _M.scale(1, 1 - .92 * f.blinkRight, 1).about(0, eyeY, 0),
          BoogiPart.beakUpper => root,
          BoogiPart.beakLower =>
            root *
                _M.rotX(.38 * f.mouth).about(0, BoogiJoints.beakY, beakZ - .03),
          BoogiPart.armLeft =>
            root * (_M.rotZ(f.armLeft) * _M.rotX(f.swingLeft)).about(sx, sy, 0),
          BoogiPart.armRight =>
            root *
                (_M.rotZ(-f.armRight) * _M.rotX(f.swingRight)).about(
                  -sx,
                  sy,
                  0,
                ),
          BoogiPart.legLeft =>
            _M.translate(0, f.rise, 0) *
                _M.rotY(f.twist) *
                _M
                    .rotX(-f.legLeft)
                    .about(BoogiJoints.legX, BoogiJoints.hipY, 0),
          BoogiPart.legRight =>
            _M.translate(0, f.rise, 0) *
                _M.rotY(f.twist) *
                _M
                    .rotX(-f.legRight)
                    .about(-BoogiJoints.legX, BoogiJoints.hipY, 0),
        },
    ];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = mesh.vertexCount;
    final view = _M.rotX(_pitch).about(0, .6, 0) * _M.rotY(yaw);
    final parts = [for (final m in _partMatrices()) view * m];

    final scale = size.height / 1.5;
    final cx = size.width / 2;
    final ground = size.height * .96;
    // Camera looks at height .65; points nearer the camera grow a little.
    const lookY = .65;
    final cy = ground - lookY * scale;

    if (shadow) {
      final lift = (1 - frame.rise * 2.5).clamp(.4, 1.0);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(cx, ground - .01 * scale),
          width: .62 * scale * lift,
          height: .1 * scale * lift,
        ),
        Paint()..color = const Color(0x33000000),
      );
    }

    final xs = Float32List(n), ys = Float32List(n), zs = Float32List(n);
    final screen = Float32List(n * 2);
    final colors = Int32List(n);
    const lx = -.45, ly = .72, lz = .53;
    final pos = mesh.positions, nrm = mesh.normals, col = mesh.colors;
    final part = mesh.parts;
    for (var i = 0; i < n; i++) {
      final m = parts[part[i]].m;
      final x = pos[i * 3], y = pos[i * 3 + 1], z = pos[i * 3 + 2];
      final vx = m[0] * x + m[1] * y + m[2] * z + m[3];
      final vy = m[4] * x + m[5] * y + m[6] * z + m[7];
      final vz = m[8] * x + m[9] * y + m[10] * z + m[11];
      xs[i] = vx;
      ys[i] = vy;
      zs[i] = vz;
      final p = _camera / (_camera - vz);
      screen[i * 2] = cx + vx * scale * p;
      screen[i * 2 + 1] = cy - (vy - lookY) * scale * p;

      final c = col[i];
      if (c == boogiOutlineColor) {
        colors[i] = c;
        continue;
      }
      final ax = nrm[i * 3], ay = nrm[i * 3 + 1], az = nrm[i * 3 + 2];
      var nx = m[0] * ax + m[1] * ay + m[2] * az;
      var ny = m[4] * ax + m[5] * ay + m[6] * az;
      var nz = m[8] * ax + m[9] * ay + m[10] * az;
      final len = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (len > 0) {
        nx /= len;
        ny /= len;
        nz /= len;
      }
      final d = nx * lx + ny * ly + nz * lz;
      final wrap = ((d + .4) / 1.4).clamp(0.0, 1.0);
      final sky = .5 + .5 * ny;
      final light = .6 + .36 * wrap + .06 * sky;
      final rim = math.pow((1 - nz.clamp(0.0, 1.0)), 4) * .1;
      // Shadows lean a little blue, as in the guide's renders.
      final shadeR = light * (.93 + .07 * wrap) + rim;
      final shadeG = light * (.95 + .05 * wrap) + rim;
      final shadeB = light + rim;
      int ch(int v, double s) => (v * s).round().clamp(0, 255);
      colors[i] =
          (0xFF << 24) |
          (ch((c >> 16) & 0xFF, shadeR) << 16) |
          (ch((c >> 8) & 0xFF, shadeG) << 8) |
          ch(c & 0xFF, shadeB);
    }

    // Keep the triangles that face the camera, far ones first.
    final tri = mesh.triangles;
    final count = tri.length ~/ 3;
    const buckets = 2048;
    final key = Int32List(count);
    final visible = Uint8List(count);
    final camY = lookY, camZ = _camera;
    var zMin = 1e9, zMax = -1e9;
    for (var k = 0; k < count; k++) {
      final a = tri[k * 3], b = tri[k * 3 + 1], c = tri[k * 3 + 2];
      final abx = xs[b] - xs[a], aby = ys[b] - ys[a], abz = zs[b] - zs[a];
      final acx = xs[c] - xs[a], acy = ys[c] - ys[a], acz = zs[c] - zs[a];
      final fx = aby * acz - abz * acy;
      final fy = abz * acx - abx * acz;
      final fz = abx * acy - aby * acx;
      final toCam = fx * -xs[a] + fy * (camY - ys[a]) + fz * (camZ - zs[a]);
      if (toCam <= 0) continue;
      visible[k] = 1;
      final depth = zs[a] + zs[b] + zs[c];
      zMin = math.min(zMin, depth);
      zMax = math.max(zMax, depth);
    }
    final span = math.max(1e-6, zMax - zMin);
    final counts = Int32List(buckets + 1);
    var shown = 0;
    for (var k = 0; k < count; k++) {
      if (visible[k] == 0) continue;
      final a = tri[k * 3], b = tri[k * 3 + 1], c = tri[k * 3 + 2];
      final depth = zs[a] + zs[b] + zs[c];
      final bucket = ((depth - zMin) / span * (buckets - 1)).floor();
      key[k] = bucket;
      counts[bucket + 1]++;
      shown++;
    }
    for (var i = 1; i <= buckets; i++) {
      counts[i] += counts[i - 1];
    }
    final order = Int32List(shown);
    for (var k = 0; k < count; k++) {
      if (visible[k] == 0) continue;
      order[counts[key[k]]++] = k;
    }
    final indices = Uint16List(shown * 3);
    for (var i = 0; i < shown; i++) {
      final k = order[i];
      indices[i * 3] = tri[k * 3];
      indices[i * 3 + 1] = tri[k * 3 + 1];
      indices[i * 3 + 2] = tri[k * 3 + 2];
    }
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      screen,
      colors: colors,
      indices: indices,
    );
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }

  @override
  bool shouldRepaint(BoogiPainter old) => true;
}

/// Real-time 3D 부기 that breathes, blinks, turns when dragged sideways and
/// moves when touched.
class BoogiModelView extends StatefulWidget {
  const BoogiModelView({
    super.key,
    required this.outfit,
    this.move = BoogiMove.idle,
    this.height = 260,
    this.talking = false,
    this.onTouch,
  });

  /// An outfit id from boogi.dart.
  final String outfit;

  /// Plays whenever it changes.
  final BoogiMove move;
  final double height;

  /// Moves the beak as if speaking.
  final bool talking;

  /// Told which move a touch started, so words can go with it.
  final ValueChanged<BoogiMove>? onTouch;

  @override
  State<BoogiModelView> createState() => BoogiModelViewState();
}

class BoogiModelViewState extends State<BoogiModelView>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  double _clock = 0;
  double _moveTime = 0;
  late BoogiMove _move = widget.move;
  double _yaw = 0;
  double _spinSpeed = 0;
  bool _still = false;
  int _touches = 0;

  BoogiMove get move => _move;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _ticker.stop();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      unawaited(_ticker.start());
    }
  }

  @override
  void didUpdateWidget(BoogiModelView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.move != widget.move) play(widget.move);
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    final dt = _last == Duration.zero
        ? 0.0
        : (now - _last).inMicroseconds / 1e6;
    _last = now;
    setState(() {
      _clock += dt;
      _moveTime += dt;
      if (_move != BoogiMove.idle && _moveTime > _move.seconds) {
        _move = BoogiMove.idle;
      }
      if (_spinSpeed.abs() > .01) {
        _yaw += _spinSpeed * dt;
        _spinSpeed *= math.pow(.04, dt).toDouble();
      } else {
        // Drift back to facing the front.
        final front = (_yaw / (2 * math.pi)).roundToDouble() * 2 * math.pi;
        _yaw += (front - _yaw) * math.min(1, dt * 1.5);
      }
    });
  }

  /// Starts [move] from its beginning.
  void play(BoogiMove move) => setState(() {
    _move = move;
    _moveTime = _still ? move.seconds * .45 : 0;
  });

  void _onTap(TapUpDetails details) {
    final y = details.localPosition.dy / widget.height;
    final move = y < .38
        ? (_touches.isEven ? BoogiMove.nod : BoogiMove.wink)
        : y > .82
        ? BoogiMove.hop
        : const [
            BoogiMove.tickle,
            BoogiMove.dance,
            BoogiMove.wave,
            BoogiMove.cheer,
          ][_touches % 4];
    _touches++;
    play(move);
    widget.onTouch?.call(move);
  }

  @override
  Widget build(BuildContext context) {
    final mesh = boogiMesh(widget.outfit);
    final frame = boogiFrame(
      _move,
      _still ? _move.seconds * .45 : _moveTime,
      _still ? 0 : _clock,
      talk: widget.talking,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: _onTap,
      onHorizontalDragStart: (_) => _spinSpeed = 0,
      onHorizontalDragUpdate: (details) =>
          setState(() => _yaw += details.delta.dx * .014),
      onHorizontalDragEnd: (details) {
        _spinSpeed = details.velocity.pixelsPerSecond.dx * .006;
        if (_still) setState(() => _spinSpeed = 0);
      },
      child: SizedBox(
        height: widget.height,
        width: widget.height * .9,
        child: CustomPaint(
          painter: BoogiPainter(mesh: mesh, frame: frame, yaw: _yaw),
        ),
      ),
    );
  }
}
