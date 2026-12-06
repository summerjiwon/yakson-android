import 'dart:math' as math;
import 'dart:typed_data';

/// A 3D model of 부기, built from 부산시's 2025 3D guide so that the
/// proportions stay as drawn: body height is 1, the head-top-to-sole height
/// is 1.18, the widest point (about three quarters down) is 0.53 wide, and
/// the eyes, beak, red glasses, wings, legs, sneakers and tail sit where
/// they sit in the guide's front, side and back views.
///
/// Coordinates: x to 부기's left (the viewer's right), y up, z out of
/// 부기's front. Pure Dart, so tools can export the same model.

/// Pieces that move on their own in animations.
enum BoogiPart {
  body,
  eyeLeft,
  eyeRight,
  beakUpper,
  beakLower,
  armLeft,
  armRight,
  legLeft,
  legRight,
  hat,
}

/// Where the moving pieces turn.
class BoogiJoints {
  static const bodyBottom = .18;
  static const bodyTop = bodyBottom + 1;
  static const eyeY = bodyTop - .209;
  static const beakY = bodyTop - .294;
  static const shoulderY = bodyTop - .62;
  static const hipY = .2;
  static const legX = .088;

  /// x of each shoulder, on the body's surface.
  static double get shoulderX => bodyRadius(.62) - .01;
}

/// Half-width of 부기's body at [t] (0 = top of the head, 1 = bottom),
/// measured from the guide's front view.
double bodyRadius(double t) {
  const profile = [
    (0.000, 0.000),
    (0.004, 0.058),
    (0.012, 0.098),
    (0.026, 0.132),
    (0.052, 0.150),
    (0.078, 0.166),
    (0.104, 0.176),
    (0.130, 0.186),
    (0.156, 0.192),
    (0.180, 0.197),
    (0.234, 0.201),
    (0.310, 0.204),
    (0.390, 0.209),
    (0.440, 0.216),
    (0.490, 0.225),
    (0.545, 0.236),
    (0.597, 0.250),
    (0.650, 0.259),
    (0.700, 0.264),
    (0.753, 0.266),
    (0.780, 0.264),
    (0.805, 0.260),
    (0.830, 0.253),
    (0.857, 0.243),
    (0.883, 0.231),
    (0.909, 0.214),
    (0.935, 0.190),
    (0.960, 0.158),
    (0.980, 0.120),
    (0.993, 0.072),
    (1.000, 0.000),
  ];
  if (t <= 0) return 0;
  if (t >= 1) return 0;
  for (var i = 1; i < profile.length; i++) {
    final (t1, r1) = profile[i];
    if (t <= t1) {
      final (t0, r0) = profile[i - 1];
      final p0 = i > 1 ? profile[i - 2].$2 : r0;
      final p3 = i + 1 < profile.length ? profile[i + 1].$2 : r1;
      final u = (t - t0) / (t1 - t0);
      // Catmull-Rom between the measured points, for a smooth outline.
      final u2 = u * u, u3 = u2 * u;
      final r =
          .5 *
          (2 * r0 +
              (-p0 + r1) * u +
              (2 * p0 - 5 * r0 + 4 * r1 - p3) * u2 +
              (-p0 + 3 * r0 - 3 * r1 + p3) * u3);
      return math.max(0, r);
    }
  }
  return 0;
}

/// Front-to-back depth of the body compared with its width.
const bodyDepth = .95;

/// A colour as 0xAARRGGBB.
typedef Argb = int;

const _white = 0xFFFAFAF7;
const _black = 0xFF1E1E22;
const _beak = 0xFFF4C21C;
const _beakUnder = 0xFFF7B347;
const _mouth = 0xFF8C3B2E;
const _red = 0xFFE23A48;
const _leg = 0xFFB89156;
const _sole = 0xFFF2F2F0;
const _outline = boogiOutlineColor;

/// The colour of 부기's edges; the renderer does not light it.
const boogiOutlineColor = 0xFF2C3036;

/// What 부기 wears on the body: a colour for a point of the body at height
/// [t] and angle [a] (radians, 0 at the front, positive towards 부기's
/// left), or null for bare white.
typedef Garment = Argb? Function(double t, double a);

/// The 3D look of each outfit in the shop (ids from boogi.dart).
class Outfit3D {
  const Outfit3D({this.garment, this.extras, this.glassesOnEyes = false});

  final Garment? garment;
  final void Function(MeshBuilder b)? extras;
  final bool glassesOnEyes;
}

Outfit3D outfit3D(String id) => switch (id) {
  'hanbok' => Outfit3D(garment: _hanbok, extras: _goreum),
  'farmer' => Outfit3D(garment: _overalls, extras: _strawHat),
  'green' => Outfit3D(garment: _greenVest, extras: _greenScarf),
  'pink' => const Outfit3D(garment: _pinkShirt),
  'headset' => Outfit3D(garment: _beigeVest, extras: _headset),
  'suit' => const Outfit3D(garment: _suit),
  'orange' => const Outfit3D(garment: _orangeVest),
  'helmet' => Outfit3D(garment: _hiVis, extras: _helmet, glassesOnEyes: true),
  'uniform' => const Outfit3D(garment: _uniform),
  'lifejacket' => const Outfit3D(garment: _lifejacket),
  _ => const Outfit3D(),
};

double _deg(double a) => a * 180 / math.pi;

Argb? _hanbok(double t, double a) {
  final d = _deg(a).abs();
  if (t < .47 || t > .80) return null;
  // White collar (동정) along the crossed front.
  final cross = (_deg(a) + 40 - (t - .47) * 220).abs();
  if (t < .62 && cross < 7) return 0xFFFFFFFF;
  if (t < .5 && d > 120) return 0xFFFFFFFF;
  if (t > .77) return 0xFF1F6FAD;
  return 0xFF2E88CB;
}

void _goreum(MeshBuilder b) {
  final p = b.surface(.6, -.12, out: .012);
  b.ellipsoid(p, (.03, .022, .014), color: (_) => 0xFFF6D10C);
  b.capsule(p, p + const V3(-.01, -.14, .02), .011, color: (_) => 0xFFF6D10C);
  b.capsule(p, p + const V3(.03, -.12, .02), .011, color: (_) => 0xFFF6D10C);
}

Argb? _overalls(double t, double a) {
  final d = _deg(a).abs();
  if (t > .66) return 0xFF2B86C8;
  // Bib in front and straps over the shoulders.
  if (t > .5 && d < 28) return 0xFF2B86C8;
  if (t > .44 && (d - 32).abs() < 6) return 0xFF2B86C8;
  if (t > .44 && t < .54 && d < 50) return 0xFFFFFFFF; // towel at the neck
  return null;
}

void _strawHat(MeshBuilder b) {
  const y = BoogiJoints.bodyTop;
  b.cylinder(const V3(0, y - .02, 0), .29, .012, color: (_) => 0xFFE6BC66);
  b.ellipsoid(const V3(0, y + .03, 0), (
    .175,
    .085,
    .17,
  ), color: (p) => p.y < y - .005 ? 0xFFB27A3A : 0xFFE6BC66);
}

Argb? _greenVest(double t, double a) {
  final d = _deg(a).abs();
  if (t < .5 || t > .92) return null;
  if (t < .55) return 0xFFF6D10C;
  if (t < .6 && d < 30) return 0xFFF6D10C;
  return 0xFF3BB64A;
}

void _greenScarf(MeshBuilder b) {
  final p = b.surface(.6, 0, out: .01);
  b.ellipsoid(p, (.022, .022, .012), color: (_) => 0xFFE53238);
}

Argb? _pinkShirt(double t, double a) {
  final d = _deg(a).abs();
  if (t < .48 || t > .86) return null;
  if (t < .53 && d < 60) return 0xFFFFFFFF; // collar
  if (d < 2 && t > .55) return 0xFFC79AB0; // button line
  return 0xFFF7D9E6;
}

Argb? _beigeVest(double t, double a) {
  final d = _deg(a).abs();
  if (t < .5 || t > .88) return null;
  if (t < .56) return 0xFFAED8F6;
  if (d < 14 && t < .7) return 0xFFAED8F6;
  return 0xFFD9B98A;
}

void _headset(MeshBuilder b) {
  const t = .26;
  final r = bodyRadius(t);
  final y = BoogiJoints.bodyTop - t;
  for (final s in [-1.0, 1.0]) {
    b.cylinder(
      V3(s * (r + .012), y, 0),
      .055,
      .03,
      axis: const V3(1, 0, 0),
      color: (_) => 0xFF3A3A3E,
    );
  }
  b.arc(
    V3(0, y, 0),
    r + .03,
    .012,
    from: 0,
    to: math.pi,
    plane: (const V3(1, 0, 0), const V3(0, 1, 0)),
    radiusY: BoogiJoints.bodyTop - y + .03,
    color: (_) => 0xFF3A3A3E,
  );
  final start = V3(-(r + .02), y - .03, .02);
  final end = b.surface(.33, -.35, out: .03);
  b.capsule(start, end, .008, color: (_) => 0xFF3A3A3E);
  b.ellipsoid(end, (.02, .016, .016), color: (_) => 0xFF2A2A2E);
}

Argb? _suit(double t, double a) {
  final d = _deg(a).abs();
  if (t < .46 || t > .93) return null;
  final open = 34 - (t - .46) * 70;
  if (t < .72 && d < open) {
    if (d < 4 && t > .5) return 0xFFE5282D; // tie
    return 0xFFFFFFFF;
  }
  return 0xFF262E6A;
}

Argb? _orangeVest(double t, double a) {
  final d = _deg(a).abs();
  if (t > .82) return 0xFF262A4A;
  if (t < .5) return null;
  if (d < 6) return 0xFF262A4A;
  return 0xFFF7983A;
}

Argb? _hiVis(double t, double a) {
  if (t < .55 || t > .86) return null;
  final band = ((t - .55) / .31 * 6).floor();
  return band.isOdd ? 0xFFFFFFFF : 0xFFF5E52C;
}

void _helmet(MeshBuilder b) {
  const y = BoogiJoints.bodyTop;
  b.ellipsoid(const V3(0, y - .04, 0), (
    .17,
    .12,
    .165,
  ), color: (p) => p.y < y - .045 ? 0xFFE8E8E8 : 0xFFFFFFFF);
  b.cylinder(const V3(0, y - .05, .02), .19, .01, color: (_) => 0xFFF0F0F0);
  final c = b.surfaceOf(const V3(0, y + .03, .2), const V3(0, y - .04, 0), (
    .17,
    .12,
    .165,
  ));
  b.ellipsoid(c, (.02, .02, .006), color: (_) => 0xFF1E9A48);
}

Argb? _uniform(double t, double a) {
  if (t < .5) return null;
  if (t > .8) return 0xFF262A4A;
  if (t > .77) return 0xFF1A1A1A;
  final d = _deg(a).abs();
  if (t < .55 && d < 70) return 0xFF7EB4E6;
  return 0xFF5A9AD8;
}

Argb? _lifejacket(double t, double a) {
  if (t < .5 || t > .86) return null;
  for (final s in [.6, .7, .8]) {
    if ((t - s).abs() < .012) return 0xFF2A2A2A;
  }
  return 0xFFE72A2A;
}

/// A small 3D vector.
class V3 {
  const V3(this.x, this.y, this.z);

  final double x, y, z;

  V3 operator +(V3 o) => V3(x + o.x, y + o.y, z + o.z);
  V3 operator -(V3 o) => V3(x - o.x, y - o.y, z - o.z);
  V3 operator *(double s) => V3(x * s, y * s, z * s);
  double dot(V3 o) => x * o.x + y * o.y + z * o.z;
  V3 cross(V3 o) => V3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x);
  double get length => math.sqrt(dot(this));
  V3 get unit {
    final l = length;
    return l == 0 ? this : this * (1 / l);
  }

  @override
  String toString() => 'V3($x, $y, $z)';
}

/// Collects triangles for [BoogiMesh].
class MeshBuilder {
  final _pos = <double>[];
  final _nrm = <double>[];
  final _col = <int>[];
  final _part = <int>[];
  final _tri = <int>[];
  final _outlined = <bool>[];

  BoogiPart part = BoogiPart.body;

  /// Whether new pieces get a dark edge.
  bool outline = true;

  int get vertexCount => _part.length;

  int _vertex(V3 p, V3 n, Argb c) {
    _pos
      ..add(p.x)
      ..add(p.y)
      ..add(p.z);
    final u = n.unit;
    _nrm
      ..add(u.x)
      ..add(u.y)
      ..add(u.z);
    _col.add(c);
    _part.add(part.index);
    return _part.length - 1;
  }

  V3 _p(int i) => V3(_pos[i * 3], _pos[i * 3 + 1], _pos[i * 3 + 2]);
  V3 _n(int i) => V3(_nrm[i * 3], _nrm[i * 3 + 1], _nrm[i * 3 + 2]);

  /// Adds a triangle facing the way the vertex normals point.
  void _face(int a, int b, int c) {
    final pa = _p(a), pb = _p(b), pc = _p(c);
    final n = (pb - pa).cross(pc - pa);
    if (n.length < 1e-12) return;
    final avg = _n(a) + _n(b) + _n(c);
    if (n.dot(avg) < 0) {
      _tri
        ..add(a)
        ..add(c)
        ..add(b);
    } else {
      _tri
        ..add(a)
        ..add(b)
        ..add(c);
    }
    _outlined.add(outline);
  }

  /// A grid of rows × columns of vertices, joined into a surface. Columns
  /// wrap around when [wrap].
  void _grid(List<List<int>> rows, {bool wrap = true}) {
    for (var i = 0; i + 1 < rows.length; i++) {
      final a = rows[i], b = rows[i + 1];
      final n = wrap ? a.length : a.length - 1;
      for (var j = 0; j < n; j++) {
        final j1 = (j + 1) % a.length;
        _face(a[j], b[j], b[j1]);
        _face(a[j], b[j1], a[j1]);
      }
    }
  }

  /// A point on the body at height [t] and angle [a], pushed [out] along
  /// the surface normal.
  V3 surface(double t, double a, {double out = 0}) {
    final r = bodyRadius(t);
    final y = BoogiJoints.bodyTop - t;
    final p = V3(r * math.sin(a), y, bodyDepth * r * math.cos(a));
    return p + bodyNormal(t, a) * out;
  }

  /// The outward normal of the body at height [t] and angle [a].
  V3 bodyNormal(double t, double a) {
    const e = .002;
    final r = bodyRadius(t);
    final dr =
        (bodyRadius(math.min(1, t + e)) - bodyRadius(math.max(0, t - e))) /
        (2 * e);
    // Surface (r sin a, top - t, d r cos a): tangents along a and along t.
    final ta = V3(r * math.cos(a), 0, -bodyDepth * r * math.sin(a));
    final tt = V3(dr * math.sin(a), -1, bodyDepth * dr * math.cos(a));
    var n = ta.cross(tt);
    if (n.length < 1e-9) return const V3(0, 1, 0);
    n = n.unit;
    final p = V3(r * math.sin(a), 0, bodyDepth * r * math.cos(a));
    return n.dot(p) < 0 && t > .02 && t < .98 ? n * -1 : n;
  }

  /// Where a ray from [from] towards [center] meets an ellipsoid.
  V3 surfaceOf(V3 from, V3 center, (double, double, double) radii) {
    final d = (center - from).unit;
    final o = from - center;
    final (rx, ry, rz) = radii;
    final dd = V3(d.x / rx, d.y / ry, d.z / rz);
    final oo = V3(o.x / rx, o.y / ry, o.z / rz);
    final a = dd.dot(dd), b = 2 * oo.dot(dd), c = oo.dot(oo) - 1;
    final disc = math.max(0.0, b * b - 4 * a * c);
    final t = (-b - math.sqrt(disc)) / (2 * a);
    return from + d * t;
  }

  /// 부기's body as a surface of revolution, dressed by [garment].
  void body(Garment? garment, {int columns = 64, int rows = 72}) {
    final grid = <List<int>>[];
    for (var i = 0; i <= rows; i++) {
      // More rows near the round top and bottom.
      final u = i / rows;
      final t = .5 - .5 * math.cos(u * math.pi);
      final row = <int>[];
      for (var j = 0; j < columns; j++) {
        final a = j / columns * 2 * math.pi - math.pi;
        final p = surface(t, a);
        final n = i == 0
            ? const V3(0, 1, 0)
            : i == rows
            ? const V3(0, -1, 0)
            : bodyNormal(t, a);
        row.add(_vertex(p, n, garment?.call(t, a) ?? _white));
      }
      grid.add(row);
    }
    _grid(grid);
  }

  /// An ellipsoid with axes [u], [v], [w] (default x, y, z) scaled by
  /// [radii].
  void ellipsoid(
    V3 c,
    (double, double, double) radii, {
    required Argb Function(V3 local) color,
    V3 u = const V3(1, 0, 0),
    V3 v = const V3(0, 1, 0),
    V3 w = const V3(0, 0, 1),
    int rings = 14,
    int segments = 20,
    double from = 0,
    double to = math.pi,
  }) {
    final (rx, ry, rz) = radii;
    final grid = <List<int>>[];
    for (var i = 0; i <= rings; i++) {
      final th = from + (to - from) * i / rings;
      final row = <int>[];
      for (var j = 0; j < segments; j++) {
        final ph = j / segments * 2 * math.pi;
        final lx = math.sin(th) * math.sin(ph);
        final ly = math.cos(th);
        final lz = math.sin(th) * math.cos(ph);
        final p = c + u * (lx * rx) + v * (ly * ry) + w * (lz * rz);
        final n = u * (lx / rx) + v * (ly / ry) + w * (lz / rz);
        row.add(_vertex(p, n, color(V3(lx * rx, ly * ry, lz * rz) + c)));
      }
      grid.add(row);
    }
    _grid(grid);
    if (to < math.pi - 1e-6) {
      // Close a cut ellipsoid with a flat cap.
      final last = grid.last;
      // The kept part lies towards +v, so the cap faces -v.
      final capC = c + v * (math.cos(to) * ry);
      final down = v * -1;
      final ci = _vertex(capC, down, color(capC));
      final ring = [
        for (var j = 0; j < segments; j++)
          _vertex(_p(last[j]), down, color(_p(last[j]))),
      ];
      for (var j = 0; j < segments; j++) {
        _face(ci, ring[j], ring[(j + 1) % segments]);
      }
    }
  }

  /// A rounded tube from [a] to [b].
  void capsule(
    V3 a,
    V3 b,
    double radius, {
    required Argb Function(V3 p) color,
    double radiusB = -1,
    int segments = 14,
  }) {
    final rb = radiusB < 0 ? radius : radiusB;
    final axis = (b - a).unit;
    final side =
        (axis.cross(const V3(0, 0, 1)).length > .1
                ? axis.cross(const V3(0, 0, 1))
                : axis.cross(const V3(1, 0, 0)))
            .unit;
    final up = side.cross(axis).unit;
    final grid = <List<int>>[];
    const caps = 5;
    for (var i = 0; i <= caps * 2 + 1; i++) {
      // Half sphere at a, straight part, half sphere at b.
      final atB = i > caps;
      final k = atB ? i - caps - 1 : i;
      final th = atB
          ? math.pi / 2 + k / caps * math.pi / 2
          : k / caps * math.pi / 2;
      final r = atB ? rb : radius;
      final centre = atB ? b : a;
      final along = -math.cos(th) * r;
      final ring = math.sin(th) * r;
      final row = <int>[];
      for (var j = 0; j < segments; j++) {
        final ph = j / segments * 2 * math.pi;
        final dir = side * math.cos(ph) + up * math.sin(ph);
        final p = centre + axis * along + dir * ring;
        final n = axis * -math.cos(th) + dir * math.sin(th);
        row.add(_vertex(p, n, color(p)));
      }
      grid.add(row);
    }
    _grid(grid);
  }

  /// A short closed cylinder (a disc when thin) around [axis].
  void cylinder(
    V3 c,
    double radius,
    double height, {
    required Argb Function(V3 p) color,
    V3 axis = const V3(0, 1, 0),
    int segments = 32,
  }) {
    final ax = axis.unit;
    final side =
        (ax.cross(const V3(0, 0, 1)).length > .1
                ? ax.cross(const V3(0, 0, 1))
                : ax.cross(const V3(1, 0, 0)))
            .unit;
    final up = side.cross(ax).unit;
    final top = c + ax * (height / 2), bottom = c - ax * (height / 2);
    V3 at(V3 base, int j) {
      final ph = j / segments * 2 * math.pi;
      return base + (side * math.cos(ph) + up * math.sin(ph)) * radius;
    }

    final wall = <List<int>>[
      for (final base in [top, bottom])
        [
          for (var j = 0; j < segments; j++)
            _vertex(at(base, j), at(base, j) - base, color(at(base, j))),
        ],
    ];
    _grid(wall);
    for (final (base, n) in [(top, ax), (bottom, ax * -1)]) {
      final ci = _vertex(base, n, color(base));
      final ring = [
        for (var j = 0; j < segments; j++)
          _vertex(at(base, j), n, color(at(base, j))),
      ];
      for (var j = 0; j < segments; j++) {
        _face(ci, ring[j], ring[(j + 1) % segments]);
      }
    }
  }

  /// A ring of tube (like a glasses rim) in the plane of [plane], from
  /// angle [from] to [to]. With [radiusY] the ring is an ellipse.
  void arc(
    V3 c,
    double radius,
    double tube, {
    required Argb Function(V3 p) color,
    (V3, V3) plane = const (V3(1, 0, 0), V3(0, 1, 0)),
    double from = 0,
    double to = 2 * math.pi,
    double radiusY = -1,
    int segments = 40,
    int sides = 8,
  }) {
    final (pu, pv) = plane;
    final ry = radiusY < 0 ? radius : radiusY;
    final closed = (to - from - 2 * math.pi).abs() < 1e-6;
    final normal = pu.cross(pv).unit;
    final grid = <List<int>>[];
    final count = closed ? segments : segments + 1;
    for (var i = 0; i < count; i++) {
      final th = from + (to - from) * i / segments;
      final centre =
          c + pu * (math.cos(th) * radius) + pv * (math.sin(th) * ry);
      final out =
          (pu * (math.cos(th) / radius) + pv * (math.sin(th) / ry)).unit;
      final row = <int>[];
      for (var j = 0; j < sides; j++) {
        final ph = j / sides * 2 * math.pi;
        final dir = out * math.cos(ph) + normal * math.sin(ph);
        final p = centre + dir * tube;
        row.add(_vertex(p, dir, color(p)));
      }
      grid.add(row);
    }
    if (closed) grid.add(grid.first);
    // Rows run along the ring, so the tube wraps across columns.
    for (var i = 0; i + 1 < grid.length; i++) {
      final a = grid[i], b = grid[i + 1];
      for (var j = 0; j < sides; j++) {
        final j1 = (j + 1) % sides;
        _face(a[j], b[j], b[j1]);
        _face(a[j], b[j1], a[j1]);
      }
    }
  }

  /// Copies every outlined triangle, pushed out along its normals and
  /// turned inside out, so the back of the copy shows as a dark edge.
  void addOutlines(double width) {
    final count = _tri.length ~/ 3;
    final copy = <int, int>{};
    int dup(int i) => copy.putIfAbsent(i, () {
      final p = _p(i) + _n(i) * width;
      final j = _vertex(p, _n(i) * -1, _outline);
      _part[j] = _part[i];
      return j;
    });
    for (var k = 0; k < count; k++) {
      if (!_outlined[k]) continue;
      final a = dup(_tri[k * 3]), b = dup(_tri[k * 3 + 1]);
      final c = dup(_tri[k * 3 + 2]);
      _tri
        ..add(a)
        ..add(c)
        ..add(b);
    }
  }

  BoogiMesh build() => BoogiMesh(
    positions: Float32List.fromList(_pos),
    normals: Float32List.fromList(_nrm),
    colors: Uint32List.fromList(_col),
    parts: Uint8List.fromList(_part),
    triangles: Uint16List.fromList(_tri),
  );
}

/// Triangles of 부기, ready to draw or export.
class BoogiMesh {
  const BoogiMesh({
    required this.positions,
    required this.normals,
    required this.colors,
    required this.parts,
    required this.triangles,
  });

  final Float32List positions;
  final Float32List normals;
  final Uint32List colors;
  final Uint8List parts;
  final Uint16List triangles;

  int get vertexCount => parts.length;
  int get triangleCount => triangles.length ~/ 3;

  /// Lowest and highest corner of the model.
  (V3, V3) get bounds {
    var lo = const V3(1e9, 1e9, 1e9), hi = const V3(-1e9, -1e9, -1e9);
    for (var i = 0; i < vertexCount; i++) {
      final x = positions[i * 3], y = positions[i * 3 + 1];
      final z = positions[i * 3 + 2];
      lo = V3(math.min(lo.x, x), math.min(lo.y, y), math.min(lo.z, z));
      hi = V3(math.max(hi.x, x), math.max(hi.y, y), math.max(hi.z, z));
    }
    return (lo, hi);
  }
}

final _meshes = <String, BoogiMesh>{};

/// 부기 in [outfit] (an id from boogi.dart), built once and kept.
BoogiMesh boogiMesh(String outfit, {bool outlines = true}) =>
    _meshes.putIfAbsent(
      '$outfit/$outlines',
      () => buildBoogi(outfit, outlines: outlines),
    );

BoogiMesh buildBoogi(String outfit, {bool outlines = true}) {
  final look = outfit3D(outfit);
  final b = MeshBuilder();

  b
    ..part = BoogiPart.body
    ..body(look.garment);

  // Tail: a black oval low on the back.
  b.ellipsoid(b.surface(.72, math.pi, out: -.01), (
    .095,
    .038,
    .045,
  ), color: (_) => _black);

  // Eyes, a little sunk into the face, with a shine.
  for (final (side, part) in [
    (1.0, BoogiPart.eyeLeft),
    (-1.0, BoogiPart.eyeRight),
  ]) {
    b.part = part;
    const t = .209;
    final a = side * math.asin(.069 / bodyRadius(t));
    final n = b.bodyNormal(t, a);
    final c = b.surface(t, a, out: -.004);
    const up = V3(0, 1, 0);
    final u = up.cross(n).unit;
    final v = n.cross(u).unit;
    b.ellipsoid(c, (.021, .023, .012), u: u, v: v, w: n, color: (_) => _black);
    b.outline = false;
    b.ellipsoid(
      c + n * .011 + v * .008 + u * -.006,
      (.0055, .0055, .003),
      u: u,
      v: v,
      w: n,
      rings: 6,
      segments: 8,
      color: (_) => 0xFFFFFFFF,
    );
    b.outline = true;
  }

  // Beak: an upper and a lower half, so 부기 can talk.
  final beakC = b.surface(.294, 0, out: .018);
  const beakR = (.08, .046, .062);
  b.part = BoogiPart.beakUpper;
  b.ellipsoid(beakC, beakR, to: math.pi / 2, color: (_) => _beak);
  // Inside of the mouth, seen when the lower half drops.
  b.outline = false;
  b.ellipsoid(beakC + const V3(0, -.004, -.012), (
    beakR.$1 * .82,
    beakR.$2 * .7,
    beakR.$3 * .8,
  ), color: (_) => _mouth);
  b.outline = true;
  b.part = BoogiPart.beakLower;
  b.ellipsoid(
    beakC,
    (beakR.$1 * .96, beakR.$2 * .9, beakR.$3 * .96),
    v: const V3(0, -1, 0),
    w: const V3(0, 0, 1),
    u: const V3(-1, 0, 0),
    to: math.pi / 2,
    color: (_) => _beakUnder,
  );

  // Wings: short white arms with black paddle tips.
  for (final (side, part) in [
    (1.0, BoogiPart.armLeft),
    (-1.0, BoogiPart.armRight),
  ]) {
    b.part = part;
    final s = V3(side * BoogiJoints.shoulderX, BoogiJoints.shoulderY, 0);
    final dir = V3(side * .8, -.58, .1).unit;
    final tip = s + dir * .16;
    b.capsule(s - dir * .03, tip, .036, radiusB: .027, color: (_) => _white);
    final flat = dir.cross(const V3(0, 0, 1)).unit;
    b.ellipsoid(
      tip + dir * .03,
      (.056, .02, .04),
      u: dir,
      v: flat.cross(dir).unit,
      w: flat,
      color: (_) => _black,
    );
  }

  // Legs and sneakers with a red camellia on the outside.
  for (final (side, part) in [
    (1.0, BoogiPart.legLeft),
    (-1.0, BoogiPart.legRight),
  ]) {
    b.part = part;
    final x = side * BoogiJoints.legX;
    b.capsule(V3(x, .24, -.01), V3(x, .1, .0), .024, color: (_) => _leg);
    final turn = side * .25;
    final fwd = V3(math.sin(turn), 0, math.cos(turn));
    final sideways = V3(math.cos(turn), 0, -math.sin(turn));
    final shoe = V3(x + side * .01, .062, .03);
    b.ellipsoid(
      shoe,
      (.068, .048, .102),
      u: sideways,
      w: fwd,
      color: (p) =>
          p.y > shoe.y + .03 && (p - shoe).dot(fwd) > .02 ? 0xFFFFFFFF : _black,
    );
    b.ellipsoid(
      shoe - const V3(0, .04, 0) + fwd * .004,
      (.074, .018, .108),
      u: sideways,
      w: fwd,
      color: (_) => _sole,
    );
    final flower = shoe + sideways * (side * .066) + const V3(0, .004, 0);
    b.outline = false;
    b.ellipsoid(
      flower,
      (.004, .02, .02),
      u: sideways,
      w: fwd,
      rings: 6,
      segments: 10,
      color: (p) => (p - flower).length < .007 ? 0xFFF6D10C : _red,
    );
    b.outline = true;
  }

  // Red glasses: on top of the head, or over the eyes with a helmet on.
  b.part = BoogiPart.body;
  if (look.glassesOnEyes) {
    const y = BoogiJoints.eyeY;
    for (final s in [-1.0, 1.0]) {
      final c = b.surface(
        .209,
        s * math.asin(.069 / bodyRadius(.209)),
        out: .03,
      );
      b.arc(c, .036, .006, color: (_) => _red);
    }
    b.capsule(
      V3(-.032, y + .006, b.surface(.209, 0).z + .035),
      V3(.032, y + .006, b.surface(.209, 0).z + .035),
      .005,
      color: (_) => _red,
    );
  } else {
    const y = BoogiJoints.bodyTop + .014;
    const tilt = -.35;
    final pv = V3(0, math.cos(tilt), math.sin(tilt));
    const pu = V3(1, 0, 0);
    for (final s in [-1.0, 1.0]) {
      b.arc(
        V3(s * .088, y, .035),
        .04,
        .0075,
        plane: (pu, pv),
        color: (_) => _red,
      );
      // Temples hug the head on the way back.
      final hinge = V3(s * .128, y - .004, .03);
      final mid = b.surface(.035, s * 1.45, out: .008);
      final end = b.surface(.085, s * 2.4, out: .006);
      b.capsule(hinge, mid, .006, color: (_) => _red);
      b.capsule(mid, end, .006, color: (_) => _red);
    }
    b.arc(
      V3(0, y + .006, .036),
      .03,
      .0065,
      plane: (pu, pv),
      from: math.pi * .25,
      to: math.pi * .75,
      color: (_) => _red,
    );
  }

  if (look.extras case final extras?) {
    b.part = BoogiPart.hat;
    extras(b);
  }

  if (outlines) b.addOutlines(.007);
  return b.build();
}
