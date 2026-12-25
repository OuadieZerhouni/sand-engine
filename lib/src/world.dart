import 'dart:math' as math;
import 'dart:typed_data';

import 'elements.dart';
import 'events.dart';
import 'reactions.dart';
import 'rng.dart';

part 'world_move.dart';
part 'world_heat.dart';
part 'world_react.dart';
part 'world_air.dart';
part 'world_elec.dart';
part 'world_render.dart';
part 'world_codec.dart';
part 'world_struct.dart';

/// Feature stages. A world runs the cumulative set given at construction;
/// used by the benchmark to measure each stage's cost.
abstract final class Stage {
  static const int movement = 1;
  static const int heat = 2;
  static const int reactions = 4;
  static const int air = 8;
  static const int electricity = 16;
  static const int all = 31;
}

/// The simulation grid. Row-major, (0,0) top-left, y grows downward.
class World {
  World(this.width, this.height, {int seed = 1, this.stages = Stage.all})
      : assert(width > 0 && height > 0 && width <= 4096 && height <= 4096),
        el = Uint16List(width * height),
        temp = Float32List(width * height),
        life = Int16List(width * height),
        shade = Uint8List(width * height),
        flags = Uint8List(width * height),
        chunksX = (width + 15) >> 4,
        chunksY = (height + 15) >> 4,
        airW = (width + 3) >> 2,
        airH = (height + 3) >> 2,
        rng = Rng(seed) {
    temp.fillRange(0, temp.length, ambient);
    final nc = chunksX * chunksY;
    _timer = Uint8List(nc);
    _active = Uint8List(nc);
    final na = airW * airH;
    pressure = Float32List(na);
    vx = Float32List(na);
    vy = Float32List(na);
    _p2 = Float32List(na);
    _vx2 = Float32List(na);
    _vy2 = Float32List(na);
    _airBlocked = Uint8List(na);
    _reactionSeen = Uint8List(Reactions.table.length);
    _buildRenderLuts();
  }

  /// Restore a world saved with [WorldCodec.encode]. Throws
  /// [FormatException] on a bad/unknown save.
  factory World.decode(Uint8List bytes) => _decodeWorld(bytes);

  // ---- constants -----------------------------------------------------------

  /// Ambient temperature, °C.
  static const double ambient = 22.0;
  static const double minTemp = -273.0;
  static const double maxTemp = 6000.0;

  /// Steps without change before a chunk sleeps.
  static const int sleepDelay = 10;

  /// Temperature change that counts as "activity" for chunk sleep.
  static const double wakeEps = 0.1;

  /// Max cells a powder/liquid falls per step through empty space.
  static const int maxFall = 3;

  /// Explosions executed per step; extra detonations degrade to fire.
  static const int explosionBudget = 48;

  /// Steps between a wood ignition and the structure pass that lets wood
  /// left hanging cave in (see world_struct.dart).
  static const int structureDelay = 6;

  static const int _kMoved = 1;

  // ---- state ---------------------------------------------------------------

  final int width;
  final int height;

  /// Enabled [Stage] bits.
  final int stages;

  /// Element id per cell.
  final Uint16List el;

  /// Temperature per cell, °C.
  final Float32List temp;

  /// Per-cell timer/state (lifetime, acid charges, plant growth, clone
  /// source, electric state for conductors).
  final Int16List life;

  /// Random per-cell colour variation, set at spawn.
  final Uint8List shade;

  /// Bit 0: moved this step.
  final Uint8List flags;

  final int chunksX;
  final int chunksY;
  late final Uint8List _timer;
  late final Uint8List _active;

  /// Coarse air grid (4×4 cells per air cell).
  final int airW;
  final int airH;
  late final Float32List pressure;
  late final Float32List vx;
  late final Float32List vy;
  late final Float32List _p2;
  late final Float32List _vx2;
  late final Float32List _vy2;
  late final Uint8List _airBlocked;
  bool _airActive = false;
  bool _airBlockedValid = false;
  bool _fanSeen = false;
  bool _fanSeenPrev = false;

  final Rng rng;
  int stepCount = 0;

  final List<SimEvent> _events = [];
  late final Uint8List _reactionSeen;

  /// Structure pass state (allocated on the first wood fire).
  Uint8List? _held;
  Uint8List? _structSeen;
  Int32List? _structQueue;
  int _structDue = -1;
  int _evExplosion = 0, _evIgnite = 0, _evPhase = 0, _explosionsThisStep = 0;

  static final ElementTable _t = ElementTable.t;

  // ---- public API ----------------------------------------------------------

  int index(int x, int y) => y * width + x;
  bool inBounds(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;

  /// Advance one fixed step (designed for 60 Hz).
  void step() {
    // Snapshot active chunks, count timers down.
    final t = _timer, a = _active;
    for (var c = 0; c < t.length; c++) {
      final v = t[c];
      if (v > 0) {
        a[c] = 1;
        t[c] = v - 1;
      } else {
        a[c] = 0;
      }
    }
    flags.fillRange(0, flags.length, 0);
    _evExplosion = 0;
    _evIgnite = 0;
    _evPhase = 0;
    _explosionsThisStep = 0;
    _fanSeenPrev = _fanSeen;
    _fanSeen = false;

    if ((stages & Stage.air) != 0) _airStep();
    if ((stages & Stage.heat) != 0) _heatPass();
    _updatePass();
    _structureTick();
    stepCount++;
  }

  /// Paint a filled circle. Without [replace] only empty cells are filled.
  /// Painting [El.spark] onto a conductor energises it instead.
  void paintCircle(int cx, int cy, int r, int elementId, {bool replace = false}) {
    if (elementId < 0 || elementId >= El.count) {
      throw ArgumentError.value(elementId, 'elementId');
    }
    _forCircle(cx, cy, r, (x, y, i) {
      final cur = el[i];
      if (elementId == El.spark && _t.conductive[cur] != 0) {
        _energize(i);
        _touch(x, y);
        return;
      }
      if (cur != El.empty && !replace) return;
      if (cur == elementId) return;
      _spawn(i, x, y, elementId);
    });
  }

  /// Clear cells to empty at ambient temperature.
  void erase(int cx, int cy, int r) {
    _forCircle(cx, cy, r, (x, y, i) {
      if (el[i] == El.empty && temp[i] == ambient) return;
      el[i] = El.empty;
      temp[i] = ambient;
      life[i] = 0;
      _touch(x, y);
    });
  }

  /// Add [delta] °C to every cell in the circle.
  void heatCircle(int cx, int cy, int r, double delta) {
    _forCircle(cx, cy, r, (x, y, i) {
      temp[i] = _clampT(temp[i] + delta);
      _touch(x, y);
    });
  }

  /// What a fire brush does to what it touches: every flammable cell within
  /// [r] + 1 of (cx, cy) is raised just past its ignition point, so a single
  /// tap of fire on wood catches within a few steps instead of the painted
  /// flame drifting up and away before it can light anything. Cells already
  /// hotter keep their temperature. Returns how many cells were kindled.
  int kindle(int cx, int cy, int r) {
    final t = _t;
    var n = 0;
    _forCircle(cx, cy, r + 1, (x, y, i) {
      final e = el[i];
      if (t.flam[e] <= 0) return;
      final ign = t.ignT[e];
      if (!ign.isFinite) return;
      final want = ign + 20;
      if (temp[i] >= want) return;
      temp[i] = _clampT(want);
      _touch(x, y);
      n++;
    });
    return n;
  }

  /// Re-arm every reaction's one-time `reactionFirst` event in this world
  /// (the app calls it when discoveries start counting again, e.g. on the
  /// player's first stroke after a starter scene loaded).
  void rearmReactions() => _reactionSeen.fillRange(0, _reactionSeen.length, 0);

  /// Blow air at a point (velocity in cells/step-ish units).
  void pushAir(int x, int y, double dx, double dy) {
    final ax = x >> 2, ay = y >> 2;
    for (var j = ay - 1; j <= ay + 1; j++) {
      if (j < 0 || j >= airH) continue;
      for (var k = ax - 1; k <= ax + 1; k++) {
        if (k < 0 || k >= airW) continue;
        final f = (j == ay && k == ax) ? 1.0 : 0.5;
        final ai = j * airW + k;
        vx[ai] = _clampV(vx[ai] + dx * f);
        vy[ai] = _clampV(vy[ai] + dy * f);
      }
    }
    _airActive = true;
  }

  /// Events since the last drain.
  List<SimEvent> drainEvents() {
    final out = List<SimEvent>.of(_events);
    _events.clear();
    return out;
  }

  /// Whether chunk (cx, cy) will be simulated next step.
  bool isChunkAwake(int cx, int cy) => _timer[cy * chunksX + cx] > 0;

  int get awakeChunkCount {
    var n = 0;
    for (final v in _timer) {
      if (v > 0) n++;
    }
    return n;
  }

  /// Wake every chunk (e.g. after bulk edits through the raw arrays).
  void wakeAll() => _timer.fillRange(0, _timer.length, sleepDelay);

  /// Deterministic 32-bit FNV-1a hash of el, temp bits and life.
  int stateHash() {
    var h = 0x811C9DC5;
    final tb = temp.buffer.asUint32List(temp.offsetInBytes, temp.length);
    for (var i = 0; i < el.length; i++) {
      h = ((h ^ el[i]) * 0x01000193) & 0xFFFFFFFF;
      h = ((h ^ tb[i]) * 0x01000193) & 0xFFFFFFFF;
      h = ((h ^ (life[i] & 0xFFFF)) * 0x01000193) & 0xFFFFFFFF;
    }
    return h;
  }

  /// Count cells holding [id].
  int count(int id) {
    var n = 0;
    for (final e in el) {
      if (e == id) n++;
    }
    return n;
  }

  // ---- internals shared by the parts --------------------------------------

  void _forCircle(int cx, int cy, int r, void Function(int x, int y, int i) f) {
    final r2 = r * r + r; // slightly rounder small brushes
    for (var y = math.max(0, cy - r); y <= math.min(height - 1, cy + r); y++) {
      final dy = y - cy;
      for (var x = math.max(0, cx - r); x <= math.min(width - 1, cx + r); x++) {
        final dx = x - cx;
        if (dx * dx + dy * dy <= r2) f(x, y, y * width + x);
      }
    }
  }

  @pragma('vm:prefer-inline')
  static double _clampT(double t) =>
      t < minTemp ? minTemp : (t > maxTemp ? maxTemp : t);

  @pragma('vm:prefer-inline')
  static double _clampV(double v) => v < -8 ? -8 : (v > 8 ? 8 : v);

  @pragma('vm:prefer-inline')
  int _spawnLife(int e) {
    final span = _t.lifeSpan[e];
    final mn = _t.lifeMin[e];
    if (span <= 1) return mn;
    return mn + rng.below(span);
  }

  /// Create a fresh element at i with its default temperature.
  void _spawn(int i, int x, int y, int e) {
    el[i] = e;
    temp[i] = _t.defaultTemp[e];
    life[i] = e == El.empty ? 0 : _spawnLife(e);
    shade[i] = rng.byte();
    flags[i] |= _kMoved;
    _touch(x, y);
  }

  /// Change element at i keeping temperature (phase change).
  void _transform(int i, int x, int y, int e) {
    el[i] = e;
    life[i] = e == El.empty ? 0 : _spawnLife(e);
    flags[i] |= _kMoved;
    _touch(x, y);
  }

  /// Mark (x,y) as changed: keeps its chunk awake and wakes the neighbouring
  /// chunk(s) when the cell lies on a chunk border.
  @pragma('vm:prefer-inline')
  void _touch(int x, int y) {
    final cw = chunksX;
    final cx = x >> 4, cy = y >> 4;
    final t = _timer;
    t[cy * cw + cx] = sleepDelay;
    final lx = x & 15, ly = y & 15;
    if (lx != 0 && lx != 15 && ly != 0 && ly != 15) return;
    final x0 = (lx == 0 && cx > 0) ? cx - 1 : cx;
    final x1 = (lx == 15 && cx < cw - 1) ? cx + 1 : cx;
    final y0 = (ly == 0 && cy > 0) ? cy - 1 : cy;
    final y1 = (ly == 15 && cy < chunksY - 1) ? cy + 1 : cy;
    for (var j = y0; j <= y1; j++) {
      for (var k = x0; k <= x1; k++) {
        t[j * cw + k] = sleepDelay;
      }
    }
  }

  void _emit(SimEvent e) {
    if (_events.length >= 512 && e.type != SimEventType.reactionFirst) return;
    switch (e.type) {
      case SimEventType.explosion:
        if (_evExplosion++ >= 8) return;
      case SimEventType.ignite:
        if (_evIgnite++ >= 8) return;
      case SimEventType.phaseChange:
        if (_evPhase++ >= 16) return;
      case SimEventType.reactionFirst:
        break; // never rate-limited: the discovery book must not drop entries
    }
    _events.add(e);
  }
}
